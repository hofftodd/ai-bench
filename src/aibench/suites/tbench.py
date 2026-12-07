"""Terminal-Bench 2 tasks through Harbor (https://github.com/harbor-framework/harbor), the benchmark's own
harness: Harbor's `terminus-2` agent drives a tmux shell in each task's container and calls the model under
test on the server aibench started; the task's own tests then score the container (reward 1.0 = pass).

Harbor runs on this machine (`uv tool install harbor`); the containers run wherever `docker_context` points,
so both machines can use one x86 Docker host with the tasks' official amd64 images (a Mac would otherwise
emulate them). Task definitions are downloaded once to ~/.cache/aibench/tbench/<dataset>/.

Options:
    dataset: terminal-bench@2.0     # Harbor registry name@version
    tasks: [fix-git, regex-log]     # task names (default: every task in the dataset)
    repeats: 1                      # trials per task (Harbor's -k)
    concurrency: 4                  # trials at once (Harbor's -n)
    docker_context: mini-ubuntu2    # `docker context` that runs the containers (default: the current one)
    timeout_multiplier: 3.0         # the tasks' agent time limits assume frontier API speeds
    context_tokens: 65536           # the agent summarizes its history before it outgrows this
    max_turns: null                 # agent turns per trial (default: Harbor's, effectively unlimited)
    request_timeout: 3600           # seconds per model request (the OpenAI client's default, 600, cuts off long thinking)
"""

from __future__ import annotations

import asyncio
import json
import os
import shutil
import time
import tomllib
from pathlib import Path
from typing import Any

from ..registry import suite
from .base import RunContext, Suite, SuiteResult

CACHE = Path.home() / ".cache/aibench/tbench"
STANDARD = ("temperature", "top_p", "presence_penalty", "frequency_penalty", "seed")   # LiteLLM passes these through


@suite("tbench")
class TerminalBench(Suite):
    description = "Terminal-Bench 2 tasks in Docker through Harbor's terminus-2 agent"

    def __init__(self, key: str, dataset: str = "terminal-bench@2.0", tasks: list[str] | None = None,
                 repeats: int = 1, concurrency: int = 4, docker_context: str | None = None,
                 agent: str = "terminus-2", timeout_multiplier: float = 3.0, context_tokens: int = 65536,
                 max_turns: int | None = None, request_timeout: float = 3600, harbor: str = "harbor",
                 **options: Any):
        super().__init__(key, **options)
        self.dataset, self.task_names = dataset, list(tasks or [])
        self.repeats, self.concurrency = int(repeats), int(concurrency)
        self.docker_context, self.agent, self.harbor = docker_context, agent, harbor
        self.timeout_multiplier, self.context_tokens = float(timeout_multiplier), int(context_tokens)
        self.max_turns, self.request_timeout = max_turns, float(request_timeout)

    def _harbor(self) -> str:
        exe = shutil.which(os.path.expanduser(self.harbor)) or shutil.which(str(Path.home() / ".local/bin/harbor"))
        if not exe:
            raise RuntimeError("harbor not found; install it with `uv tool install harbor`")
        return exe

    async def _tasks_dir(self, ctx: RunContext) -> Path:
        name = self.dataset.split("@")[0].split("/")[-1]
        root = CACHE / self.dataset.replace("/", "_")
        if not (root / name).is_dir():
            ctx.console.print(f"    downloading {self.dataset} task definitions")
            proc = await asyncio.create_subprocess_exec(self._harbor(), "datasets", "download", self.dataset,
                                                        "-o", str(root), stdout=asyncio.subprocess.PIPE,
                                                        stderr=asyncio.subprocess.STDOUT)
            out, _ = await proc.communicate()
            if proc.returncode or not (root / name).is_dir():
                raise RuntimeError(f"harbor datasets download {self.dataset} failed:\n{out.decode()[-1500:]}")
        return root / name

    def _agent_kwargs(self, ctx: RunContext) -> dict[str, Any]:
        from ..reserve import auth_headers, token_headers
        p = ctx.model.params
        call = {k: p[k] for k in STANDARD if k in p and k != "temperature"}
        # The OpenAI client gives up on a request after 600 s and LiteLLM retries it from scratch; a long thinking
        # turn at local speeds takes longer than that, so the agent sat through 10-minute cancel-and-retry loops.
        call["timeout"] = self.request_timeout
        extra = {k: p[k] for k in ("top_k", "min_p", "repeat_penalty") if k in p}
        extra.update(getattr(ctx.backend, "extra_body", {}) or {})
        extra.update(p.get("extra_body", {}))
        if extra:
            call["extra_body"] = extra
        if headers := token_headers():   # ai-swap's reservation lock, when the model is served through it
            call["extra_headers"] = headers
        kw: dict[str, Any] = {
            "api_base": ctx.backend.base_url,
            "model_info": {"max_input_tokens": self.context_tokens,
                           "max_output_tokens": ctx.model.max_tokens or 32768,
                           "input_cost_per_token": 0, "output_cost_per_token": 0},
            "llm_call_kwargs": call,
        }
        if "temperature" in p:
            kw["temperature"] = p["temperature"]
        if self.max_turns:
            kw["max_turns"] = int(self.max_turns)
        key = (auth_headers().get("Authorization") or "").removeprefix("Bearer ").strip()
        kw["_api_key"] = key or "none"
        return kw

    async def run(self, ctx: RunContext) -> SuiteResult:
        base = await self._tasks_dir(ctx)
        names = self.task_names or sorted(d.name for d in base.iterdir() if (d / "task.toml").is_file())
        if missing := [n for n in names if not (base / n / "task.toml").is_file()]:
            raise RuntimeError(f"not in {self.dataset}: {', '.join(missing)}")
        if ctx.limit:
            names = names[: int(ctx.limit)]
        meta = {n: tomllib.loads((base / n / "task.toml").read_text()).get("metadata", {}) for n in names}

        kw = self._agent_kwargs(ctx)
        api_key = kw.pop("_api_key")
        jobs_dir = ctx.out_dir / "tbench"
        job = f"{self.key}-{ctx.model.key}"
        cmd = [self._harbor(), "run", "-p", str(base), "-a", self.agent, "-m", f"openai/{ctx.model.id}",
               "-k", str(self.repeats), "-n", str(self.concurrency), "-o", str(jobs_dir), "--job-name", job,
               "--agent-timeout-multiplier", str(self.timeout_multiplier), "-q", "-y"]
        for n in names:
            cmd += ["-i", n]
        for k, v in kw.items():
            cmd += ["--ak", f"{k}={json.dumps(v)}"]
        env = dict(os.environ, OPENAI_API_KEY=api_key)
        if self.docker_context:
            env["DOCKER_CONTEXT"] = self.docker_context
            env.pop("DOCKER_HOST", None)

        ctx.console.print(f"    {len(names)} tasks x {self.repeats} on {self.docker_context or 'local docker'}, "
                          f"{self.concurrency} at a time")
        t0 = time.perf_counter()
        log = (ctx.out_dir / f"tbench-{self.key}.log").open("wb")
        proc = await asyncio.create_subprocess_exec(*cmd, env=env, stdout=log, stderr=asyncio.subprocess.STDOUT)
        total = len(names) * self.repeats
        last = -1
        while proc.returncode is None:
            try:
                await asyncio.wait_for(proc.wait(), timeout=60)
            except asyncio.TimeoutError:
                pass
            done = len(list((jobs_dir / job).glob("*/result.json")))
            if done != last:
                ctx.console.print(f"    {done}/{total} trials done ({(time.perf_counter() - t0) / 60:.0f} min)")
                last = done
        log.close()
        wall = (time.perf_counter() - t0) / 60

        rows = []
        for f in sorted((jobs_dir / job).glob("*/result.json")):
            r = json.loads(f.read_text())
            reward = ((r.get("verifier_result") or {}).get("rewards") or {}).get("reward")
            exc = r.get("exception_info") or {}
            ar = r.get("agent_result") or {}
            name = r.get("task_name")
            rows.append({"task": name, "trial": r.get("trial_name"), "difficulty": meta.get(name, {}).get("difficulty"),
                         "category": meta.get(name, {}).get("category"), "reward": reward,
                         "passed": reward is not None and reward >= 1.0,
                         "exception": exc.get("exception_type"), "exception_message": (exc.get("exception_message") or "")[:500],
                         "in_tokens": ar.get("n_input_tokens"), "out_tokens": ar.get("n_output_tokens"),
                         "started": r.get("started_at"), "finished": r.get("finished_at")})
        if not rows:
            raise RuntimeError(f"harbor produced no trial results (exit {proc.returncode}); "
                               f"see {ctx.out_dir / f'tbench-{self.key}.log'}")

        # Trials that never reached the agent (image pull, container start) are the harness's fault, not the model's.
        harness = [r for r in rows if r["reward"] is None and r["exception"] and "Environment" in r["exception"]]
        scored = [r for r in rows if r not in harness]
        res = SuiteResult()
        n = len(scored)
        res.add("pass", 100 * sum(r["passed"] for r in scored) / n, "%", headline=True)
        p = sum(r["passed"] for r in scored) / n
        res.add("pass ±", 100 * (p * (1 - p) / n) ** 0.5, "%", higher_is_better=False)
        for level in ("easy", "medium", "hard"):
            sub = [r for r in scored if r["difficulty"] == level]
            if sub:
                res.add(f"pass {level}", 100 * sum(r["passed"] for r in sub) / len(sub), "%")
        res.add("timeouts", sum("Timeout" in (r["exception"] or "") for r in scored), "", higher_is_better=False)
        res.add("agent errors", sum(bool(r["exception"]) and "Timeout" not in r["exception"] for r in scored), "",
                higher_is_better=False)
        outs = [r["out_tokens"] for r in scored if r["out_tokens"]]
        if outs:
            res.add("avg output", sum(outs) / len(outs), "tok", higher_is_better=False)
        res.add("wall", wall, "min", higher_is_better=False, headline=True)
        res.details["per_task"] = {t: f"{sum(r['passed'] for r in scored if r['task'] == t)}/"
                                      f"{sum(r['task'] == t for r in scored)}" for t in names}
        res.details.update(dataset=self.dataset, tasks=len(names), repeats=self.repeats, trials=len(rows),
                           scored=n, harness_errors=len(harness), concurrency=self.concurrency,
                           agent=self.agent, docker_context=self.docker_context,
                           timeout_multiplier=self.timeout_multiplier, harbor_exit=proc.returncode,
                           exceptions={k: sum(r["exception"] == k for r in rows) for k in {r["exception"] for r in rows} if k})
        for r in harness:
            ctx.console.print(f"    [red]harness error in {r['task']}: {r['exception']}: {r['exception_message'][:200]}[/]")
        res.samples = rows
        return res
