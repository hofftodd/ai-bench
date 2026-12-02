#!/usr/bin/env python3
"""Time the first token of ~8k-token prompts against an OpenAI-compatible server.

Sends prompt A, A again (prefix-cache hit), then a fresh prompt B, and prints the client-side
time to the first streamed token (content or reasoning) next to the server's usage/timing fields.
Usage: ttft_probe.py BASE_URL MODEL [LABEL]
"""
import json, os, random, sys, time, urllib.request

base, model = sys.argv[1].rstrip("/"), sys.argv[2]
label = sys.argv[3] if len(sys.argv) > 3 else ""
words = ("river stone lantern copper meadow signal harbor quiet ember orchard violet canyon "
         "thunder pilot marble cedar falcon glacier ribbon summit whisper anchor velvet comet").split()

def prompt(seed):
    rnd = random.Random(seed)
    body = " ".join(rnd.choice(words) for _ in range(7600))
    return f"Here is a long list of words:\n{body}\n\nIn one sentence, which word seems most common?"

def ask(text):
    req = urllib.request.Request(base + "/chat/completions", method="POST", headers={"Content-Type": "application/json",
        **({"Authorization": "Bearer " + os.environ["API_KEY"]} if os.environ.get("API_KEY") else {})},
        data=json.dumps({"model": model, "messages": [{"role": "user", "content": text}], "max_tokens": 32,
                         "temperature": 1.0, "stream": True, "stream_options": {"include_usage": True}}).encode())
    t0 = time.perf_counter(); ttft = None; usage = {}
    with urllib.request.urlopen(req, timeout=900) as r:
        for line in r:
            line = line.strip()
            if not line.startswith(b"data:") or line == b"data: [DONE]":
                continue
            ev = json.loads(line[5:])
            for c in ev.get("choices") or []:
                d = c.get("delta") or {}
                if ttft is None and (d.get("content") or d.get("reasoning_content") or d.get("reasoning")):
                    ttft = time.perf_counter() - t0
            if ev.get("usage"):
                usage = ev["usage"]
            for k in ("timings", "x_omlx", "metrics"):
                if ev.get(k):
                    usage[k] = ev[k]
    return ttft, time.perf_counter() - t0, usage

for name, seed in (("A", 1), ("A again", 1), ("B", 2)):
    ttft, total, usage = ask(prompt(seed))
    pt = usage.get("prompt_tokens")
    print(f"{label:12} {name:8} prompt={pt} ttft={ttft:.2f}s total={total:.2f}s "
          f"client_pp={pt / ttft if pt and ttft else 0:.0f} tok/s usage={json.dumps(usage)}", flush=True)
