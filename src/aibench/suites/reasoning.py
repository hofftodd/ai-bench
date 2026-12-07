"""Answer-only reasoning suites: GPQA Diamond (graduate science, multiple choice) and AIME (competition math,
integer answers). No code runs; the model's final answer is compared with the key.

gpqa options:
    repeats: 1            # passes over the 198 questions; each pass shuffles the choices differently
    subset: diamond       # diamond (198) | main (448) | extended (546)
aime options:
    years: [2025, 2026]   # MathArena's copies of AIME I + II, 30 problems a year
    repeats: 4            # 30 problems are noisy; repeats average out sampling luck
both:
    concurrency: 4
    max_tokens_override: 65536   # thinking budget, over the model's own max_tokens
    limit: null                  # first N questions (for smoke tests)

GPQA is gated on Hugging Face (accept the terms at huggingface.co/datasets/Idavidrein/gpqa); the CSV is fetched
with the token in HF_TOKEN or ~/.cache/huggingface/token, or copied to ~/.cache/aibench/datasets/ by hand.
The `pass ±` metric is one standard error, computed over questions (a question's repeats are averaged first).
"""

from __future__ import annotations

import asyncio
import csv
import io
import os
import random
import re
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import httpx
from rich.progress import BarColumn, MofNCompleteColumn, Progress, TextColumn, TimeElapsedColumn

from ..backends.base import GenRequest
from ..registry import suite
from .base import RunContext, Suite, SuiteResult, median
from .code_eval import CACHE, strip_thinking


@dataclass
class Item:
    id: str
    prompt: str
    answer: str
    group: str                      # GPQA domain, AIME year: reported separately
    extra: dict[str, Any] = field(default_factory=dict)


def _hf_token() -> str | None:
    if tok := os.environ.get("HF_TOKEN"):
        return tok
    path = Path.home() / ".cache/huggingface/token"
    return path.read_text().strip() if path.exists() else None


def _fetch(url: str, name: str, token: str | None = None) -> Path:
    dest = CACHE / "datasets" / name
    if not dest.exists():
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        r = httpx.get(url, headers=headers, follow_redirects=True, timeout=120)
        if r.status_code in (401, 403):
            raise RuntimeError(f"{url} refused access ({r.status_code}): accept the dataset's terms on Hugging Face "
                               f"and log in with `hf auth login`, or copy the file to {dest}")
        r.raise_for_status()
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(r.content)
    return dest


class AnswerSuite(Suite):
    """Generate once per (item, repeat), extract a final answer, compare it with the key."""

    def __init__(self, key, repeats=1, concurrency=None, max_tokens_override=None, max_tokens=32768,
                 temperature=0.6, limit=None, seed=0, **options):
        super().__init__(key, **options)
        self.repeats, self.concurrency, self.limit, self.seed = int(repeats), concurrency, limit, int(seed)
        self.max_tokens_override = int(max_tokens_override) if max_tokens_override else None
        self.max_tokens, self.temperature = int(max_tokens), temperature

    def load(self) -> list[Item]:
        raise NotImplementedError

    def render(self, item: Item, rep: int) -> tuple[str, str]:
        """The prompt for this repeat, and the answer that is correct for it."""
        return item.prompt, item.answer

    def extract(self, text: str) -> str | None:
        raise NotImplementedError

    async def run(self, ctx: RunContext) -> SuiteResult:
        items = self.load()
        if limit := ctx.limit or self.limit:
            items = items[: int(limit)]
        conc = int(self.concurrency or min(4, ctx.model_info.get("slots") or 1))
        max_tokens = self.max_tokens_override or ctx.model.max_tokens or self.max_tokens
        sem = asyncio.Semaphore(conc)
        rows: list[dict[str, Any]] = []
        t0 = time.perf_counter()
        jobs = [(it, rep) for rep in range(self.repeats) for it in items]   # whole passes first

        with Progress(TextColumn("    {task.description}"), BarColumn(), MofNCompleteColumn(),
                      TextColumn("correct {task.fields[ok]}"), TimeElapsedColumn(),
                      console=ctx.console, transient=False) as bar:
            task = bar.add_task(f"{self.key} (x{conc})", total=len(jobs), ok=0)
            ok = 0

            async def one(it: Item, rep: int):
                nonlocal ok
                prompt, key = self.render(it, rep)
                async with sem:
                    g = await ctx.backend.generate(ctx.model, GenRequest(
                        messages=[{"role": "user", "content": prompt}], max_tokens=max_tokens,
                        temperature=self.temperature))
                # A model that never closes its thinking still may have reached an answer in it.
                got = None if g.error else (self.extract(strip_thinking(g.text or "")) or
                                            self.extract(g.reasoning or ""))
                correct = got is not None and got == key
                ok += correct
                bar.update(task, advance=1, ok=ok)
                rows.append({"id": it.id, "repeat": rep, "group": it.group, "key": key, "answer": got,
                             "correct": correct, "error": g.error, "finish_reason": g.finish_reason,
                             "prompt_tokens": g.prompt_tokens, "completion_tokens": g.completion_tokens,
                             "gen_s": round(g.total_s, 2), "decode_tps": g.decode_tps, **it.extra,
                             "response": g.text, "reasoning": g.reasoning})

            await asyncio.gather(*[one(it, rep) for it, rep in jobs])

        rows.sort(key=lambda r: (r["repeat"], r["id"]))
        res = SuiteResult(samples=rows)
        per_item: dict[str, list[bool]] = {}
        for r in rows:
            per_item.setdefault(r["id"], []).append(r["correct"])
        means = [sum(v) / len(v) for v in per_item.values()]
        n = len(means)
        acc = sum(means) / n
        sd = (sum((m - acc) ** 2 for m in means) / (n - 1)) ** 0.5 if n > 1 else 0.0
        res.add("pass", 100 * acc, "%", headline=True)
        res.add("pass ±", 100 * sd / n ** 0.5, "%", higher_is_better=False)
        for grp in sorted({r["group"] for r in rows}):
            sub = [r["correct"] for r in rows if r["group"] == grp]
            res.add(f"pass {grp}", 100 * sum(sub) / len(sub), "%")
        if self.repeats > 1:   # questions right on every repeat: how consistent the model is
            res.add("all repeats", 100 * sum(m == 1 for m in means) / n, "%")
        toks = [r["completion_tokens"] for r in rows if r["completion_tokens"]]
        res.add("avg output", sum(toks) / len(toks) if toks else None, "tok", higher_is_better=False)
        res.add("decode", median([r["decode_tps"] for r in rows]), "tok/s")
        truncated = sum(r["finish_reason"] == "length" for r in rows)
        res.add("truncated", truncated, "", higher_is_better=False)
        res.add("no answer", sum(r["answer"] is None for r in rows), "", higher_is_better=False)
        res.add("wall", (time.perf_counter() - t0) / 60, "min", higher_is_better=False, headline=True)
        res.details.update(items=n, repeats=self.repeats, concurrency=conc, max_tokens=max_tokens,
                           generation_errors=sum(bool(r["error"]) for r in rows))
        if truncated:
            ctx.console.print(f"    [yellow]{truncated} responses hit max_tokens={max_tokens}[/]")
        return res


@suite("gpqa")
class GPQA(AnswerSuite):
    description = "GPQA (Diamond by default): graduate-level physics, chemistry and biology multiple choice"
    URL = "https://huggingface.co/datasets/Idavidrein/gpqa/resolve/main/gpqa_{subset}.csv"
    # OpenAI simple-evals' prompt, the one most published GPQA numbers use.
    TEMPLATE = ("Answer the following multiple choice question. The last line of your response should be of the "
                "following format: 'Answer: $LETTER' (without quotes) where LETTER is one of ABCD. Think step by "
                "step before answering.\n\n{question}\n\nA) {A}\nB) {B}\nC) {C}\nD) {D}")
    _ANSWER = re.compile(r"(?i:answer)\s*(?:is)?\s*[:：]?\s*\**\s*(?:(?i:option|choice)\s*)?\$?\(?\\?(?:text|textbf|boxed)?\{?([ABCD])\b")
    _BOXED = re.compile(r"\\boxed\{\s*(?:\\text\{)?([ABCD])\b")

    def __init__(self, key, subset="diamond", **options):
        super().__init__(key, **options)
        self.subset = subset

    def load(self) -> list[Item]:
        path = _fetch(self.URL.format(subset=self.subset), f"gpqa_{self.subset}.csv", _hf_token())
        items = []
        for r in csv.DictReader(io.StringIO(path.read_text(encoding="utf-8"))):
            choices = [r["Correct Answer"]] + [r[f"Incorrect Answer {i}"] for i in (1, 2, 3)]
            items.append(Item(id=r["Record ID"], prompt=r["Question"].strip(), answer="",
                              group=r["High-level domain"].strip().lower(),
                              extra={"subdomain": r["Subdomain"].strip(),
                                     "choices": [c.strip() for c in choices]}))
        return items

    def render(self, item: Item, rep: int) -> tuple[str, str]:
        order = list(range(4))
        random.Random(f"{self.seed}:{item.id}:{rep}").shuffle(order)   # same order for every model
        letters = dict(zip("ABCD", (item.extra["choices"][i] for i in order)))
        return self.TEMPLATE.format(question=item.prompt, **letters), "ABCD"[order.index(0)]

    def extract(self, text: str) -> str | None:
        m = self._ANSWER.findall(text) or self._BOXED.findall(text)
        return m[-1].upper() if m else None


@suite("aime")
class AIME(AnswerSuite):
    description = "AIME competition math (MathArena's copies): integer answers 0-999"
    ROWS = "https://datasets-server.huggingface.co/rows?dataset=MathArena/aime_{year}&config=default&split=train&offset=0&length=100"
    SUFFIX = "\n\nPlease reason step by step, and put your final answer within \\boxed{}."   # MathArena's

    def __init__(self, key, years=(2025, 2026), repeats=4, **options):
        super().__init__(key, repeats=repeats, **options)
        self.years = [years] if isinstance(years, int) else list(years)

    def load(self) -> list[Item]:
        import json
        items = []
        for year in self.years:
            data = json.loads(_fetch(self.ROWS.format(year=year), f"aime_{year}.json").read_text())
            for row in sorted((x["row"] for x in data["rows"]), key=lambda r: r["problem_idx"]):
                items.append(Item(id=f"{year}-{row['problem_idx']:02d}", prompt=row["problem"] + self.SUFFIX,
                                  answer=str(int(row["answer"])), group=str(year)))
        return items

    @staticmethod
    def _boxed(text: str) -> list[str]:
        """Contents of every \\boxed{...}, braces balanced."""
        out, i = [], 0
        while (i := text.find("\\boxed", i)) >= 0:
            j = text.find("{", i)
            if j < 0:
                break
            depth, k = 0, j
            while k < len(text):
                depth += {"{": 1, "}": -1}.get(text[k], 0)
                if depth == 0:
                    break
                k += 1
            out.append(text[j + 1:k])
            i = k
        return out

    def extract(self, text: str) -> str | None:
        cands = self._boxed(text) or re.findall(r"(?i)final answer\s*(?:is)?\s*[:：]?\s*\$?(\d[\d,]*)", text)
        for c in reversed(cands):
            c = re.sub(r"\\text\{[^}]*\}|\\,|,|\$|\s", "", c)
            if re.fullmatch(r"\d+", c):
                return str(int(c))
        return None
