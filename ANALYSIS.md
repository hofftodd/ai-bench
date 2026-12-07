# Analysis of the October 2026 runs

An analysis of the first full sweep: 10 models on the R9700 (32 GB, llama.cpp b11850 on Vulkan), quick profile on Oct 23 and overnight profile (terminal-x3 + LiveCodeBench) on Oct 23–24, plus the follow-up runs of Oct 25–26 (fixed terminal task, ROCm comparison, baselines, LiveCodeBench at 64k, a Strata re-run and qwen3.8 at medium reasoning effort), DeepSeek V4 Flash on Oct 27–30, and ThinkingCap at its base model's quant on Oct 30–31. Last updated 2026-12-07; Qwen4-35B-A3B and Terminal-Bench 2 (Dec 4–6), Caveling-2-Mini (Dec 1–2), the Nov 20–21 runs, Inkling 2 Mini (Nov 21–22, retuned Nov 23–24, on Strata Nov 24–25) and the Radiance evaluation (Nov 21–22) are in their own sections below. The numbers are in [RESULTS.md](RESULTS.md). Open work is tracked in [TODO.md](TODO.md).

**In short:**

- **Terminal-Bench 2 is too long for this card** (Dec 4–6). ThinkingCap, the main-agent pick, passed 11 of 30 tasks (36.7%), with 13 out of time at ~53 tok/s; Qwen4-35B-A3B passed 15–16. On the Mac, tuned Flash-Next passes 26. Keep ThinkingCap for interactive work and send long, multi-hour agent tasks to the Mac.
- **Qwen4-35B-A3B is not a pick here.** 92.6% terminal-x3 and 60.0% on LiveCodeBench at 64k, against ThinkingCap's 98.1% and 80%, and its llama.cpp ROCm build crashed twice near the end of long runs.
- The rankings are mostly what we expected.
- Two benchmark problems distorted the top of the table, and both are now dealt with:
  - One terminal task was broken, capping everyone at 94.4%. With it fixed, **Strata and qwen3.8-27b score 100%** on terminal-x3 and ThinkingCap 98.1%. The suite is now saturated at the top and needs harder tasks.
  - LiveCodeBench at 32k mostly measured who finishes thinking in time. At 64k most reasoning models land at 63–67%, within noise of each other, while **ThinkingCap (80%)** and **Strata (83.3%)** pull clear.
- **ThinkingCap is the best model that fits in VRAM:** 98.1% terminal-x3, 80% LiveCodeBench at 64k (88.3% on the 60-problem sample), and 28% fewer tokens than its base on hard problems. Rebuilt at the base's exact quant it scores the same 80%, so the gain comes from the fine-tune, not the quant. It's the new main-agent pick. **Strata** (83.3% on the 60) is level with it on quality and finishes in half the time, but it's too slow to read prompts for interactive work.
- **Qwen3.8 thinks at maximum effort by default.** Its chat template defaults to `reasoning_effort: xhigh`. At `medium`, qwen3.8-27b finished terminal-x3 twice as fast with 62% fewer tokens (92.6% vs 100%), but LiveCodeBench didn't change at all.
- **Give reasoning models at least 64k output tokens.** At 32k, a third or more of hard answers are cut off.
- **Stay on Vulkan.** ROCm is 13–25% slower at generation for most models.
- **DeepSeek V4 Flash is accurate but very slow here, and doesn't beat Strata.** 96.3% terminal-x3 and 97.5% HumanEval+, but at ~9 tok/s it took 250 minutes for terminal-x3 (14× ThinkingCap). LiveCodeBench: 60.0% at 32k and **80.0% at 64k**, level with ThinkingCap and within noise of Strata's 83.3%. But the 64k run took 27 hours, against 1.9 hours for Strata.
- **Inkling 2 Mini runs at reasoning effort medium now, and is about qwen3.8-27b's equal there, but not faster.** Its default (high) writes 3.7× qwen3.8-27b's tokens: 100% terminal-x3 in 147 min and 17 of 30 LCB problems at 64k. At medium: 96.3% in 38.5 min and 22 of 30, against qwen3.8-27b's 20 and ThinkingCap's 24 on the same problems. Every engine decodes it at 31–35 tok/s, so the 54–90 tok/s reported elsewhere doesn't reproduce here. **Strata's new Inkling engine doubles that** (64.6 tok/s at 8k, Nov 24–25) with 100% terminal-x3 and 20 of 30 LCB, once its default thinking cap is off. ThinkingCap stays the pick.
- **Radiance, a second engine, runs the 27B 2–4× faster at the same or better quality, and batches.** Its own IQ4R container generates 78.7 tok/s at 8k (llama.cpp 52.5), reads prompts 3× faster, decodes 246 tok/s in total across 8 requests (llama.cpp barely gains from parallel requests), and scores 80% on LiveCodeBench-60 at 64k in 145 min. Flash-Next on Radiance is 5× slower than strata (13.5 tok/s against 67.8 at 8k); the experts it streams over the x4 link hold it back.

---

## Dec 4–6: Qwen4-35B-A3B and Terminal-Bench 2

Queues `queues/r9700-qwen4.sh`, `r9700-tbench2.sh`, `r9700-evening.sh` and `r9700-qwen4-low.sh`. Qwen4-35B-A3B (MoE, 3B active, with a 20.5B per-layer n-gram table and an MTP head) ran as Unsloth's UD-Q4_K_XL on llama.cpp with the n-gram table in system RAM (`--ple`) and the MTP draft on.

| | qwen4-35b-a3b | thinkingcap-qwen3.8-27b |
|---|---|---|
| terminal-x3 | 92.6% in 7 min | 98.1% in 17.5 min |
| LiveCodeBench at 64k | 60.0% (6 cut off) | 80.0% |
| Terminal-Bench 2 (30 tasks) | 50.0% (high), 53.3% (low) | 36.7% |
| Terminal-Bench 2 timeouts | 14 / 13 | 13 |
| Speed | 58 tok/s with a 64k prompt; 81 tok/s in total with 4 in flight | 53 tok/s at 8k |

- **Terminal-Bench 2** is the new `tbench2` suite: 30 medium and hard tasks from the official benchmark, run through its Harbor harness with containers on mini-ubuntu2 and 3× the tasks' time limits ([ANALYSIS-mac.md](ANALYSIS-mac.md#dec-37-qwen4-glm-53-flash-at-4-bits-terminal-bench-2) has the setup). Each score is ±9 points. Most failures here are timeouts: the tasks take hours, and at 50–60 tok/s with four running at once, both models run out of time.
- **Qwen4 crashed llama.cpp twice** (a segfault in `libamdhip64.so.7`), both near the end of long default-effort runs. The first LiveCodeBench run lost 18 of 30 answers and was rerun; the Terminal-Bench 2 run lost 4 tasks, scored as failures (15 of the 26 that finished passed). The low-effort run didn't crash.
- **Low effort makes no difference** on Terminal-Bench 2 (16 against 15 passes), as on the Mac.
- **Qwen4 isn't a pick:** faster than ThinkingCap but 20 points lower on LiveCodeBench, and the Mac's runs on two other engines put it in the same place, so it's the model.

## Dec 1–2: Caveling-2-Mini

Queue `queues/r9700-caveling.sh`. [Caveling-2-Mini](https://huggingface.co/caveman-so) is Inkling 2 Mini with its attention retrained to reason about 43% shorter at the same accuracy (the authors' claim). Its GGUFs use the `inkling2_loop` arch, which Unsloth's b12588 (ai-swap's) can't load, so both models ran on llama.cpp 9fcc40d3d4 without a drafter: Caveling's official Q4_K_M against ggml-org's base IQ4_NL, both at medium effort and temperature 1.0.

| | caveling-2-mini-medium | inkling-2-mini-ggml-medium |
|---|---|---|
| LiveCodeBench at 64k | **46.7%** (60% medium, 33% hard) | **73.3%** (87% medium, 60% hard) |
| Cut off at 32k | 4 | 6 |
| Average output | 18.6k tokens | 26.7k tokens |
| LCB time | 191 min | 247 min |
| terminal-x3 | 100% in 28 min (1,040 tokens/task) | 100% in 48 min (2,352) |
| Decode at 64k | 29.8 tok/s | 35.6 tok/s |

- **The shorter reasoning costs 8 of 30 problems** on LiveCodeBench, so the "same accuracy" claim doesn't hold here. It decodes 16–20% slower (the retrained attention stays in BF16).
- **On terminal tasks it matched the base and finished 42% sooner,** with less than half the output. A narrower agent-only trial could still be worth it; for coding it isn't. Its model files were deleted and its `bench.yaml` entry removed.
- **The base scored the same 73.3% on 9fcc40d** as on Unsloth's quant and b12588 with a drafter in November, in 247 minutes against 344.

## Nov 24–25: Inkling 2 Mini on Strata

Queues `queues/r9700-inkling-strata.sh` and `queues/r9700-inkling-strata-nocap.sh`. Strata 0.2.19 added a separate engine for Inkling 2 Mini (`strata-inkling`). We updated Strata to 0.2.21, which moves the engine from 0.1.48 to 0.1.67 (the old one is kept for rollback), and ran Strata's own SQ-20 pack (19.35 GB, bit-exact with the official weights in Strata's tests) with its built-in DSpark drafter. Settings: 3 requests at 80k context (4 at 128k needs 34.6 GB for the KV cache alone), and effort medium sent explicitly, because Strata's default for Inkling is `none`.

| | llama.cpp fork through ai-swap (Nov 21–24) | **Strata SQ-20** |
|---|---:|---:|
| generation @512 | 31.6 tok/s | **76.2** |
| generation @8k | 25.3 (31–35 in the engine check) | **64.6** |
| prompt @8k | 521 tok/s | 795 |
| first token @8k | 16.0 s | 10.2 s |
| terminal-x3, medium | 96.3% in 38.5 min | **100%** in 48.4 min |
| LCB, the 30 at 64k, medium | 22/30 (73.3%) in 344 min | 20/30 (66.7%) in 111 min |

- **Strata doubles Inkling's speed on this card.** It's the 2× that no llama.cpp build gave, from Strata's kernels: the whole model is in VRAM, so expert offload doesn't come into it. That matches Strata's own 7900 XT figure (66 tok/s).
- **Strata caps thinking by default.** At medium it stops thinking at 4,096 tokens and forces the answer; the first LCB run scored **43.3%** that way, with 12 of 30 answers cut at 4,127 tokens. `reasoning_budget_tokens: 0` turns the cap off, as llama.cpp and Splash run it. With the cap off: 20 of 30, two problems under llama.cpp's 22, within noise at temperature 1.0, in a third of the time.
- **terminal-x3 took longer despite the faster decode** (48 against 38.5 min). Likely the long-context prompt reading (10 s to the first token at 8k) adding up over many turns, but not investigated.
- **Flash-Next on the new engine:** the update also moved the R9700's `strata` pick. Generation at 8k went from 67.8 to **77.2 tok/s** (`speed-quick`), and LiveCodeBench on the 30 at 32k gave the same **83.3%** with none cut off, in 104 min against 115 (`queues/r9700-strata-0167-recheck.sh`). The update is safe to keep.

**Verdict: Inkling is worth keeping in mind on Strata, but it's still not a pick.** ThinkingCap scores 24 of 30 and finishes terminal-x3 in 17.5 min. On the Mac, Splash 1.7.2 runs the same model at twice Strata's speed ([ANALYSIS-mac.md, Nov 24–25](ANALYSIS-mac.md#nov-2425-splash-172-and-inkling-2-mini)).

---

## Nov 23–24: Inkling 2 Mini, retuned

Queue `queues/r9700-inkling2-tune.sh`. Two checks after outside claims that Inkling 2 Mini matches qwen3.8-27b and outruns it: are newer engines faster, and does a lower reasoning effort help? (The Nov 21–22 runs below used the template's default, `high`, effort 0.9.)

**Engines.** Direct llama-server, 64k context, q8_0 KV, one slot, under an ai-swap lock; three runs per prompt. Fork variants use the root-layout GGUF, mainline ones the Mainline_Support layout.

| engine | decode, 11k-token code prompt | decode, 6k story prompt | prompt, 11k | llama-bench tg128 / pp512 @16k |
|---|---:|---:|---:|---:|
| Unsloth fork b12588, ROCm + DSpark (ai-swap) | 32.5–38.1 tok/s | 27.1–31.9 | 692 tok/s | |
| Unsloth fork, ROCm | 31.6 | 31.9 | 727 | |
| **mainline af5c58347, Vulkan** | 32.3 | 32.6 | **910** | 35.2 / **738** |
| mainline + #32898 (Vulkan FA compact bias), Vulkan | 32.3 | 32.6 | 906 | 35.2 / 736 |
| mainline, ROCm | 31.0 | 31.2 | 600 | 32.3 / 428 |

- **Decode is 31–35 tok/s on every engine.** Mainline Vulkan has caught up with ROCm (it ran at half speed in b12622), but nothing beats the fork. The outside reports of 54–90 tok/s on this card don't reproduce; our Nov 21–22 numbers were right. The Nov 23 settings check below wrongly called them in line with outside results.
- **DSpark is close to a wash:** 3–20% faster on code, 9% slower on prose.
- **#32898 changes nothing.** Mainline Vulkan reads long prompts 25% faster than the fork (and 72% faster than mainline ROCm at 16k depth), but it needs the other GGUF and has no DSpark. Worth switching only if Inkling takes long-context jobs.

**Reasoning effort medium** (`inkling-2-mini-medium`, through ai-swap's entry with `chat_template_kwargs: {reasoning_effort: medium}`, effort 0.7):

| | high (Nov 21–22) | **medium** | qwen3.8-27b | ThinkingCap |
|---|---:|---:|---:|---:|
| terminal-x3 | 100% | 96.3% | 100% | 98.1% |
| terminal-x3 time | 147 min | **38.5 min** | 25.1 min | 17.5 min |
| tokens per episode | 6,633 | 1,610 | 1,787 | |
| LCB, the 30 at 64k | 17/30 (from the LCB-60 run) | **22/30** | 20/30 | 24/30 |
| cut off at 64k | 13 of 60 | 5 of 30 | 9 of 30 | |
| LCB time, 30 problems | | 344 min | 391 min | |

- **Medium is better on both suites' cost and no worse on code.** Problem by problem, medium solved 7 that high missed and high 2 that medium missed. Against qwen3.8-27b it is 5 to 3, against ThinkingCap 2 to 4. Single runs at temperature 1.0, so these are within noise of each other, except that medium clearly isn't worse than high.
- **So the outside claim half holds:** at medium, Inkling is level with qwen3.8-27b on quality. It is not faster: same decode speed, and it still took 1.5× qwen3.8-27b's time on terminal-x3.
- **ai-swap now defaults Inkling to medium** (`--chat-template-kwargs '{"reasoning_effort":"medium"}'` in llama-config's `models.conf`; the template renders effort 0.7, and a request that sends `reasoning_effort` still overrides it).

**Verdict: still not a pick.** ThinkingCap is faster (17.5 min on terminal-x3) and a little stronger on the same problems. Inkling at medium is a fair second opinion that fits in 16 GiB.

---

## Nov 21–22: Inkling 2 Mini

Queue `queues/r9700-inkling.sh`. Inkling 2 Mini (Thinking Machines, Apache-2.0) is a 26.4B MoE with 3.4B active parameters. Its middle 12 of 24 layers run three times, so each token costs about 5.4B active. We ran Unsloth's UD-Q4_K_XL (16.4 GiB) with its DSpark draft head, on Unsloth's llama.cpp fork (b12588) through ai-swap, at 262k context. Sampling follows the model card: temperature 1.0 and no truncation.

**Engine: ROCm, not Vulkan, for this model.** This reverses the rule for every other model here. Decode on a 600-token answer at 16k context:

| build | decode | DSpark drafts accepted |
|---|---:|---:|
| Unsloth fork, Vulkan | 17.0 tok/s | |
| Unsloth fork, Vulkan + DSpark | 14.6 tok/s | 46% |
| Unsloth fork, ROCm | 33.4 tok/s | |
| Unsloth fork, ROCm + DSpark | **37–46 tok/s** | 44% |

Mainline llama.cpp (b12622) is no faster than the fork on Vulkan, and needs a different GGUF layout. Why Vulkan runs at half the speed wasn't investigated. At 262k context the ROCm build's default ubatch runs out of VRAM, so the model runs with `-ub 128`. That takes 27.8 GiB of VRAM in all and costs about 5% of prompt speed: 382 tok/s on a 29k-token prompt, against 400 tok/s at ubatch 512 and 196k context. The ai-swap entry comes from llama-config's `--server-bin`.

**Results:**

| | Inkling 2 Mini | ThinkingCap | qwen3.8-27b | strata |
|---|---:|---:|---:|---:|
| terminal-x3 | **100%** | 98.1% | 100% | 100% |
| terminal-x3 time | 147 min | 17.5 min | 25.1 min | 50.8 min |
| terminal-x3 avg turns | 9.1 | 5.6 | | |
| LCB-60 at 64k | 68.3% (41/60, 56–79) | **88.3%** (78–94) | | 83.3% (32k) |
| medium / hard solved | 23 / 18 | 29 / 24 | | 28 / 22 |
| cut off | 13 | 4 | | 0 |
| LCB-60 time | 725 min | 465 min | | 218 min |
| generation @512 / @8k | 31.6 / 25.3 tok/s | 56.8 / 53.2 | 69.1 / 52.5 | 63.5 / 67.8 |
| prompt @8k, time to first token | 521 tok/s, 16.0 s | 902, 9.5 s | 907, 9.5 s | 780, 10.5 s |

- **It solves the agent tasks, slowly.** 100% on terminal-x3 with no bad tool calls, but 8× ThinkingCap's time. It takes more turns (9.1 against 5.6) and writes about 6,600 tokens per episode, as much as Gemma 4. Three episodes (`backup-rotation` twice, `fix-c-build` once) used all 30 turns and still passed.
- **LiveCodeBench is well behind the 27Bs.** At 68.3% it is 20 points under ThinkingCap on the same 60 problems, and outside its interval. Every problem Inkling solved, ThinkingCap and strata also solved. 13 answers ran out of the 64k budget, 10 of them on hard problems. That fits the model card's warning about long reasoning loops. Its solved answers are short (median 11.4k tokens, against 13.5k for ThinkingCap), so the loss comes from the problems it never finishes.
- **The speed advantage of a small active set doesn't show up here.** With 5.4B effective active parameters it should outrun the dense 27Bs. On this box it generates at about 35 tok/s on code (25 in the table, see below), against ThinkingCap's 53, and reads prompts at 60% of their speed.
- **The table's 25 tok/s understates it.** The speed suite's prompt is random words plus "write a story". DSpark accepts only ~35% of its drafts on that, so it runs *slower* than no draft head at all (24–27 against 31 tok/s). On an 11k-token code-review prompt DSpark accepts 51–65% and the model generates at 31–43 tok/s. ThinkingCap's speed number also uses its draft head on the same prompt, so the gap on real work may be a little smaller than the table shows, but not closed.
- **Energy:** LCB-60 used 9.6 MJ, against ThinkingCap's 8.0 MJ, for 12 fewer solved problems.

**Settings check (Nov 23).** To rule out a bad ai-swap entry, we ran direct llama-server variants on the 11k-token code prompt (256 generated tokens, three runs each):

| settings | generation | prompt |
|---|---:|---:|
| ai-swap entry: 262k, `-ub 128`, q8_0 KV, DSpark, 4 slots | 31–35 tok/s | 459–465 tok/s |
| same, 1 slot | 33–38 | 527–533 |
| 64k, q8_0 KV, 1 slot | 33–40 | **691** |
| 64k, F16 KV, 1 slot | 37–43 | 509 |
| 64k, F16 KV, `-b 2048 -ub 1024` | 34–39 | 530 |
| 128k, F16 KV | 33–39 | 510 |
| 64k, F16 KV, no DSpark | 32 | 528 |

Generation is the same within noise in every variant. Only prompt speed moves: 64k context with q8_0 KV reads ~30% faster than the 262k entry, and 4 slots cost ~13%. The F16 KV cache recommended for the RX 7900 XTX buys nothing here. (This paragraph first said our speed lined up with outside results. It doesn't: reports of 54–90 tok/s on the R9700 don't reproduce on any engine; see the Nov 23–24 section.) The model is set up correctly; at the default effort it's just slower and weaker than ThinkingCap. The ai-swap entry was left as is.

**Verdict: not adopted** (Nov 23–24: still true at reasoning effort medium, see above). It is slower and weaker than ThinkingCap at every job tested, and doesn't fit any role in section 3. The ai-swap entry and files stay for now (16.4 GiB plus the draft head). Look at it again if the Vulkan build catches up with ROCm, or if a fine-tune fixes the reasoning loops.

---

## Nov 21–22: Radiance, a second engine on the R9700

[Radiance](https://codeberg.org/StillDeadcode/radiance) 2.2.0 is a C++/HIP inference server with its own kernels for RDNA4 (gfx1201). It serves its own `.rad` containers, batches requests (up to `max-num-seqs`), and ships speculative drafters inside the container. The question was whether it fixes the two weak spots: concurrency (four agents share one agent's throughput on llama.cpp) and Flash-Next's speed under strata. Runs are labeled `--hardware r9700-radiance` (backend `radiance` in `bench.yaml`, one card, `tp: 1`, ai-swap emptied first).

**On the 27B it is a clear win, at the same or better quality. On Flash-Next it loses to strata by a wide margin** (below).

**Setup:**

- **Build:** from source in `~/src/radiance` (commit 689f5545) against the box's Ubuntu ROCm 7.1.1 (hipcc 7.1, clang 21), with `-DRAD_GPU_TARGETS=gfx1201`. The README asks for ROCm 7.2 or 10.1, but 7.1.1 built and ran everything tried. No Docker, no system ROCm change. It skips the 780M iGPU on its own.
- **Tests:** three of the fast tests failed: an io_uring negative test, a hash of a generated header, and `r4d_emu_attn`, the CPU emulation of the attention kernel, which hit general-protection faults (`journalctl -k`, 09:18–09:20; CPU code, not the GPU). The GPU self-tests (`r4d_selftest`, `kbench`) passed.
- **Startup warning:** at every start, Radiance warns that the card's link runs at 8 GT/s x4 (see [TODO.md](TODO.md#pcie-link)).
- **Containers:** they come from Hugging Face, not GGUF. They live in `~/models-test/radiance/`, outside `~/models`, with one Radiance YAML per model.
- **Downloads:** the box is on WiFi (1.5–4 MB/s from Hugging Face). Flash-Next's 113 GiB container took most of the day, split between the box and a relay through the wired Mac.
- **What it can't run:** GGUF files, and block-FP8 and MXFP4 checkpoints. It has no Gemma 4 26B-A4B (only 31B and 12B), so there is no Gemma comparison.
- **Kernel log:** no amdgpu timeouts, resets or MES errors through about 6 h of GPU runs, only "workqueue … hogged CPU" warnings.

**Qwen3.8-27B, IQ4R-V4 (16.4 GiB, `StillDeadcode/qwen3.8-27b-iqr-v4`):** it carries a DFlash2 drafter (speculation depth 7) and serves up to 32 sequences in a 200k context, with an int8 KV cache.

| | Radiance 27B IQ4R | llama.cpp qwen3.8-27b UD-Q4_K_XL | ThinkingCap Q4_K_M |
|---|---|---|---|
| prompt 512 / 8k tok/s | 2373 / 2874 | 476 / 907 | 551 / 902 |
| generation @512 / @8k tok/s | 166 / 78.7 | 69.1 / 52.5 | 56.8 / 53.2 |
| time to first token @8k | 2.86 s | 9.46 s | 9.53 s |

Generation varies with how many drafted tokens are accepted: the same 1k-prompt test gave 192 tok/s at 74.5% acceptance and 127 tok/s at 42.6%.

**Concurrency** (total decode across requests, 1k prompts, 256 tokens each):

| requests | 1 | 2 | 4 | 8 | 16 |
|---|---|---|---|---|---|
| Radiance 27B | 127–192 | 150–164 | 206–213 | **246** | 210 |
| llama.cpp ThinkingCap | 44.7 | | 48.3 | | |
| llama.cpp flint | 83.5 | | 101 | | |

Batching does what llama.cpp's slots don't. At 4 requests each one still gets about 52 tok/s, the same as a single request on llama.cpp. At 8 the total peaks at 246 tok/s, about 31 each. At 16, prompt processing falls to 184 tok/s and time to first token rises to 8.7 s, so 8 is the useful limit. Several executors on the R9700 is now a real option, at least for the 27B.

**LiveCodeBench:**

| run | Radiance 27B | llama.cpp qwen3.8-27b | reference |
|---|---|---|---|
| 30 problems, 32k | 56.7% (12 cut off), **42.6 min** | 56.7% (12 cut off), 181 min | |
| 30 problems, 64k | **73.3%** (7 cut off), 82.9 min | 66.7% (9 cut off) | ThinkingCap 80% |
| 60 problems, 64k | 80.0% (48/60: 28 medium, 20 hard; 10 cut off), **145 min** | not run | ThinkingCap 88.3% in 465 min; strata 83.3% (32k) in 218 min |

At 32k the score is identical to llama.cpp's, at 4.3× the speed. At 64k it is 2 problems ahead on 30 (well within noise). On the 60, it is 5 problems behind ThinkingCap (4 of them hard) and 2 behind strata. The intervals overlap, but ThinkingCap's fine-tune keeps its lead. In time, Radiance runs the 60 problems at 64k in a third of ThinkingCap's time and two-thirds of strata's.

**What this means:**

- **For batch LiveCodeBench-style jobs and parallel executors,** Radiance's 27B is the fastest good option on this box: 80% on the 60 in 2.4 h.
- **No Radiance ThinkingCap yet:** Radiance doesn't read GGUF. `rad-convert` builds containers from Hugging Face safetensors checkpoints, so a ThinkingCap container would need its safetensors release (not tried).
- **ai-swap is unchanged:** Radiance has an OpenAI-compatible API, but it holds the whole card and serves its own containers. Putting it behind ai-swap is a separate decision (TODO.md).

**Flash-Next (`StillDeadcode/qwen3.8-next-flash-iqr-v4`, 113 GiB): it runs, but at a fifth of strata's speed.**

- **Load bug and fix:** build 689f5545 refused the container on one card. In every layer, the rotated-int8 down-projections (`ssm_out`, `attn_output`, `ffn_down_shexp`, 96 weights in all) got only the CPU kernel, which can't join their two planes: "startup stopped: shape this kernel does not serve". Listing libr4d first and the shipped `tp1` settings failed the same way. Upstream main 5a80ee2f (Nov 22, built in `~/src/radiance-main`, backend `radiance-main` in `bench.yaml`) loads it and serves after 40 s.
- **Config:** the README's one-card row (`~/models-test/radiance/flashnext-radiance.yaml`, with `prefix-cache-mib: 4096`):
  - 42 GiB of experts pinned in RAM (`placement: expert_tiered`, `host-pool-mib: 43000`)
  - 4 sequences, int8 KV, MTP depth 3, 4096-token prefill steps

| | Radiance Flash-Next IQR-V4 | strata (same model, IQ3_S) |
|---|---|---|
| prompt 512 / 8k tok/s | 99.2 / 378 | 158 / 780 |
| generation @512 / @8k tok/s | 10.5 / 13.5 | 63.5 / 67.8 |
| time to first token @8k | 21.7 s | 10.5 s |
| MTP draft acceptance | 51% | |
| total decode, 1 / 2 / 4 requests (1k prompts) | 23.6 / 23.4 / 28.0 tok/s | |
| GPU power, average | 120–141 W | |

**What the numbers show:**

- **Concurrency:** batching doesn't help here. 4 requests give 28 tok/s in total. At 8 (beyond the row's 4 sequences, so they queue) it's 19.5, with first tokens at 26.7 s, and at 16 it's 17.1, with first tokens at 97 s.
- **Where the time goes:** the card draws about 120 W against 299 W on the 27B, so it mostly waits. The likely cause is the link. Experts not resident in VRAM cross the x4 Gen3 link (about 3.9 GB/s) on every step, while strata runs the RAM-side experts on the CPU and avoids it. The README's own note says a one-card prefill step copies every pooled expert across the link once.

**The answer:** Radiance can't run Flash-Next faster than strata on this box. It is 2–5× slower at everything measured, and it doesn't batch it either. That would change only with a faster link (see [TODO.md](TODO.md#pcie-link)) or a second card (the README's `tp: 2` row keeps more experts in VRAM).

**LiveCodeBench-60 was stopped by choice.** It started at about 06:50 Nov 22, right after the 16-request test (17.1 tok/s in total, first tokens at 97 s), and was stopped at 09:08 after about 2 h 20 min, before it had written any results, so there's no partial count. At about 13 tok/s per request it would have taken about 12 h, against strata's 83.3% in 218 min. The speed results already settle the strata question, so a score wouldn't change the answer.

---

## Nov 20–21: terminal-hard, LCB-60 and concurrency

Queue `queues/r9700-queue-gaps.sh` and an earlier terminal-hard queue.

**terminal-hard is saturated on arrival.** The six multi-step tasks (three runs each) were meant to separate the models that max out terminal-x3. Every model that finished scored 100%:

| model | terminal-hard | time |
|---|---|---|
| flint | 100% | 42.2 min |
| ThinkingCap | 100% | 45.8 min |
| qwen3.8-27b | 100% | 49.3 min |
| strata | not run | |

Only the times differ. Strata's first attempt didn't start (strata wasn't on the queue's PATH). On the retry, Nov 21 06:37, about 5 minutes in, the GPU's scheduler (MES) stopped answering, the driver's GPU reset failed, a CPU locked up and the machine rebooted. Strata had run the 3.6-hour LiveCodeBench job the day before without trouble, so it's likely the combination of a RAM-offloaded model and the task containers. Not retried: with the other three at 100%, strata's score couldn't rank anything. The suite needs harder tasks ([TODO.md](TODO.md#caveats-in-the-current-results)).

**LiveCodeBench-60, the hard-problem role:**

| model | budget | score | medium | hard | cut off | median answer | time |
|---|---|---|---|---|---|---|---|
| ThinkingCap | 64k | **88.3%** (53/60, 78–94) | 29/30 | 24/30 | 4 | 14.7k tokens | 465 min |
| strata | 32k (its own thinking budget) | 83.3% (50/60, 72–91) | 28/30 | 22/30 | 0 | 18.2k tokens | 218 min |

ThinkingCap is three problems ahead (two of them hard), but the intervals overlap almost entirely, so it's a tie, and it took over twice as long. The 30-problem runs said the same (80% vs 83.3%). Strata stays the pick for batch hard problems because of the time; ThinkingCap at 64k is an equal on quality, and it's the main agent anyway, so a hard problem doesn't need a model swap. For reference, the Mac's tuned Flash-Next (Strata's model on oMLX) scored 88.3% on the same 60 in 87 minutes ([ANALYSIS-mac.md](ANALYSIS-mac.md)).

**Concurrency** (`speed-concurrent`, total decode across requests):

| model | 1 request | 4 at once |
|---|---|---|
| flint | 83.5 tok/s | 101 tok/s |
| ThinkingCap | 44.7 tok/s | 48.3 tok/s |

On this GPU four agents share roughly one agent's throughput: each gets about a quarter. Running several executors at once on the R9700 doesn't add capacity; use the Mac for that.

**qwen3.8-27b at medium** decodes at 53.3 tok/s at 8k, the same as at its default effort (the setting changes how much it writes, not how fast).

---

## 1. Did we get the results we expected?

### Mostly yes

| expectation | result | verdict |
|---|---|---|
| The biggest model wins on quality. Strata runs Qwen3.8-Flash-Next with ~50 GB of experts in RAM, much larger than anything that fits in VRAM. | Best LiveCodeBench (83.3%, the only reasoning model with no cut-offs) and tied best terminal-x3 (100%). A second run on Oct 26 gave exactly the same scores. ThinkingCap at 64k comes within 3.3 points. | ✅ as expected |
| A dense 27B reasoning model beats ~3B-active MoEs on agentic work. | qwen3.8-27b ties Strata on terminal-x3 (100%) with the fewest turns (6.0) and no bad tool calls. The ~3B-active MoEs score 74–94%. | ✅ |
| Older non-reasoning coders fall behind. | qwen3-coder-30b: 10% LCB, 51.9% terminal-x3 (0/3 on the fixed task too), and it ran out of turns in 12 of 54 episodes. | ✅ It's a 2025 instruct model with no thinking, so this was expected. |
| ThinkingCap matches the base model with ~37% fewer reasoning tokens. | Terminal is the same within noise (98.1 vs 100). It used **31% fewer** output tokens there (1,229 vs 1,787) and finished 30% faster. At a 32k budget LCB showed only 9% fewer tokens, because both were cut off so often. At 64k the gap is **28%** (24.1k vs 33.3k), and ThinkingCap scores *higher*: 80% vs 66.7%, with 5 cut-offs vs 9. | ✅ The claim holds once the budget is big enough to see it. It also holds at the same quant: rebuilt at the base's UD-Q4_K_XL, ThinkingCap again scored 80% at 64k, with 21% fewer tokens (26.3k vs 33.3k). |
| Nemotron Bolt (74B-A9B) beats Lightning (30B-A3B). | Terminal: 92.6 vs 74.1, as expected. LCB at 64k: 63.3 vs 66.7, still a tie; Bolt still had 10 cut-offs, Lightning only 2. | ✅ on terminal, ❌ on LCB |
| Speculative decoding helps the models that ship a drafter. | Draft acceptance is 63–77% (Strata 77%, qwen3.8 70%, Lightning 68%, Bolt 63%). Lightning has the fastest generation of any model (131 tok/s at 8k). | ✅ |
| Laguna XS 2.1 (poolside, 33B-A3B coder) is competitive with the other ~3B-active coders. | The weakest of the 2026 models: 33.3% LCB, 77.8% terminal-x3. Only 10 of its 23 LCB answers that weren't cut off passed. All the other thinking models passed at least 79%, and most passed 93% or more. Its failures are mostly plain wrong answers. | ❌ below expectations |

### Two things we did *not* expect, and they change how to read the table

**1. LiveCodeBench mostly measures who finishes inside 32k tokens.** Among answers that weren't cut off at `max_tokens`, the thinking models are nearly perfect:

| model | LCB pass@1 | cut off | passed when not cut off |
|---|---:|---:|---:|
| thinkingcap-qwen3.8-27b | 63.3 | 11 | 18/19 (95%) |
| qwen3.8-27b | 56.7 | 12 | 17/18 (94%) |
| nemotron-lightning | 50.0 | 16 | 13/14 (93%) |
| qwen3.6-35b-a3b | 50.0 | 16 | 13/14 (93%) |
| nemotron-bolt | 46.7 | 17 | 12/13 (92%) |
| flint | 63.3 | 7 | 19/23 (83%) |
| gemma-4-26b | 73.3 | 2 | 22/28 (79%) |
| strata | 83.3 | 0 | 25/30 (83%) |
| deepseek-v4-flash | 60.0 | 9 | 18/21 (86%) |
| laguna-xs-2.1 | 33.3 | 7 | 10/23 (43%) |

Most cut-offs are on the hard problems, so not every cut-off answer would pass with more room. Still, the 32k LCB ranking among the reasoning models was mostly a ranking of **token efficiency**, not problem-solving ability.

**The 64k re-run confirms it.** The same 30 problems with `max_tokens: 65536` (3 requests at a time):

| model | 32k | cut off | 64k | cut off | avg output at 64k | 64k run time |
|---|---:|---:|---:|---:|---:|---:|
| thinkingcap-qwen3.8-27b | 63.3 | 11 | **80.0** | 5 | 24.1k | 4.5 h |
| nemotron-lightning | 50.0 | 16 | 66.7 | 2 | 36.7k | 2.8 h |
| qwen3.6-35b-a3b | 50.0 | 16 | 66.7 | 7 | 40.9k | 2.9 h |
| qwen3.8-27b | 56.7 | 12 | 66.7 | 9 | 33.3k | 6.5 h |
| flint | 63.3 | 7 | 66.7 | 1 | 20.5k | 1.6 h |
| gemma-4-26b | 73.3 | 2 | 66.7 | 1 | 17.1k | 1.4 h |
| nemotron-bolt | 46.7 | 17 | 63.3 | 10 | 34.3k | 3.5 h |
| thinkingcap at UD-Q4_K_XL (Oct 30–31) | 60.0 | 11 | **80.0** | 5 | 26.3k | 5.1 h |
| deepseek-v4-flash (Oct 29–30) | 60.0 | 9 | **80.0** | 3 | 26.0k | 26.9 h |
| strata (32k only, for reference) | 83.3 | 0 | | | 16.5k | 1.9 h |

- **The models that were cut off most gained 10–17 points.** Six of the seven now sit at 63–67%. With 30 problems that spread is noise, so they're effectively tied.
- **Gemma shows the noise level.** It barely needed more room (2 → 1 cut-off), yet scored 6.7 points lower than at 32k. A re-run of the same problems can therefore move a score by about ±7 points.
- **ThinkingCap and Strata are the real outliers.** ThinkingCap gained 17 points by finishing more hard problems (67% of the hard half, against 40% for its base). Strata matched its earlier 83.3% exactly on a second run. DeepSeek V4 Flash later joined them at 80%, with the biggest gain of any model (20 points).
- **qwen3.8-27b and Bolt still need more than 64k on hard problems** at their default effort (9 and 10 cut-offs).

**2. One terminal task was broken, which capped terminal-x3 at 94.4%.**
- `backup-rotation` failed in 29 of 30 runs across all models. Its instructions say "Test it", but every test run leaves another today-dated archive. The checker then ran the script twice more and expected the 2024-01-05 archive to survive, which is impossible once three newer archives exist.
- So a model that followed the instructions failed. The only pass (one Laguna run) was a model that didn't test its script, or cleaned up afterwards.
- **Fixed and re-run on Oct 25.** The checker now restores the starting archives first. The fixed task separates the models:

  | backup-rotation (fixed) | models |
  |---|---|
  | 3/3 | qwen3.8-27b, ThinkingCap, Strata, Flint, Nemotron Bolt, Laguna |
  | 2/3 | Nemotron Lightning |
  | 1/3 | qwen3.6-35b-a3b |
  | 0/3 | gemma-4-26b, qwen3-coder-30b |

  Every failure checked was the model's own: deleting `README.keep` or the whole backups directory while testing, leaving a stray file behind, or archiving the wrong paths.
- With the new result substituted, terminal-x3 is **100% for Strata and qwen3.8-27b**, 98.1% for ThinkingCap and 94.4% for Flint. Bolt (+5.6), Flint (+5.6) and ThinkingCap (+5.5) gain the most; Gemma and qwen3-coder don't move. Strata's Oct 26 re-run, which included the fixed task, also scored 100%.
- **The top of terminal-x3 is now saturated.** Strata, qwen3.8 and ThinkingCap can't be separated by this suite.

### A third finding: qwen3.8 runs at maximum reasoning effort by default

Qwen3.8's chat template takes `reasoning_effort` (`xhigh`, `medium` or `low`) and defaults to `xhigh`, which adds an instruction to "think carefully through the task, validate key assumptions, consider plausible alternatives…". Nothing in aibench or llama-swap set it, so every qwen3.8 and ThinkingCap result above is at `xhigh`. A run at `medium` (`qwen3.8-27b-medium`, sent per request as `chat_template_kwargs`) on Oct 26:

| qwen3.8-27b | xhigh (default) | medium |
|---|---:|---:|
| terminal-x3 pass | 100% | 92.6% |
| terminal-x3 avg output per episode | 1,787 tok | **686 tok** (−62%) |
| terminal-x3 avg turns | 6.0 | 4.8 |
| terminal-x3 wall time | 25.1 min | **11.7 min** |
| LiveCodeBench pass@1 (32k) | 56.7% | 56.7% |
| LiveCodeBench cut off | 12 | 12 |
| LiveCodeBench avg output | 20.3k tok | 19.6k tok |

- **On agentic work, medium halves the time** for a small loss. It failed `backup-rotation` three times: each time it left its own test files (`keepme.txt`, `other.tar.gz`…) in the backups directory, the kind of cleanup that `xhigh`'s "validate key assumptions" catches. It also failed one `fix-c-build` run.
- **On hard problems it changes nothing.** The model thinks just as long, so the instruction matters for routine work but not when the problem itself demands thought.
- So `medium` is a good setting for quick, routine agent tasks: qwen3.8 at medium is as fast end-to-end as qwen3.6-35b-a3b (11.7 vs 11.3 min) and scores 11 points higher. Keep `xhigh` for hard problems.

### DeepSeek V4 Flash: first results

DeepSeek V4 Flash (284B total, 13B active) at Unsloth UD-Q2_K_XL (91 GB) runs through llama-swap with the experts of 34 of its 43 layers in system RAM (`--n-cpu-moe 34`, `--threads 8`). It ran `quick` and terminal-x3 on Oct 27–28:

| | deepseek-v4-flash | thinkingcap-qwen3.8-27b | strata |
|---|---:|---:|---:|
| terminal-x3 | 96.3% | 98.1% | 100% |
| terminal-x3 wall time | **250 min** | 17.5 min | 50.8 min |
| terminal-x3 avg turns | 7.5 | 5.6 | |
| terminal-x3 avg output per episode | 1,643 tok | 1,229 tok | |
| HumanEval / HumanEval+ (quick) | 97.5 / 97.5 | 100 / 95 | |
| generation @8k | 9.0 tok/s | 53.2 tok/s | |
| prompt processing @8k | 42 tok/s | 902 tok/s | 780 tok/s |
| time to first token @8k | 197 s | 9.5 s | 10.5 s |

- **Quality is in the top group.** It passed all 6 quick terminal tasks and 52 of 54 terminal-x3 episodes; it lost one run each of `git-bisect` and `log-error-report`. It passed the fixed `backup-rotation` 3/3. Tool calls were clean (0 bad calls), and it never ran out of turns.
- **Speed rules it out for interactive work.** Prompt processing at 42 tok/s is the real problem: an agent turn that re-reads 8k tokens of context waits over 3 minutes before it writes anything. Generation is also ~6× slower than the 27B dense models.
- **LiveCodeBench: 60.0% at 32k, 80.0% at 64k.** The overnight run's LCB was lost to a power outage on Oct 28, so it was re-run alone at 32k on Oct 28–29 (run `20261028-205421-247e`), then at 64k on Oct 29–30 (run `20261029-204848-6228`, with the server context raised to 200,704 so that 3 × 64k fit):

  | LCB | deepseek 32k | deepseek 64k | strata 32k | thinkingcap 64k |
  |---|---:|---:|---:|---:|
  | pass@1 | 60.0% | 80.0% | **83.3%** | 80.0% |
  | medium / hard | 12/15 · 6/15 | 13/15 · **11/15** | | 14/15 · 10/15 |
  | cut off | 9 (7 hard) | 3 (2 hard) | 0 | 5 |
  | passed when not cut off | 18/21 (86%) | 24/27 (89%) | 25/30 (83%) | 23/25 (92%) |
  | avg output | 18.2k tok | 26.0k tok | 16.5k tok | 24.1k tok |
  | run time | 15.2 h | **26.9 h** | 1.9 h | 4.5 h |

  - At 32k the token cap held it back: 7 of its 12 misses were hard problems cut off at 32,768 tokens, each after 3.4–3.7 hours.
  - With twice the room it gained 20 points, more than any other model, and solved 11 of 15 hard problems; Strata solved 11 and 12 in its two runs. 80% vs 83.3% is well inside the ±9-point noise of 30 problems.
  - It's far too slow to use for this, though. It decodes at ~3 tok/s per request with 3 in flight, so the 64k run took 14× as long as Strata's and 6× as long as ThinkingCap's for the same score.

### ThinkingCap at the base model's quant

ThinkingCap beat its base by 13 points at 64k (80% vs 66.7%), but the two ran at different quants: ThinkingCap at Q4_K_M and the base at Unsloth's UD-Q4_K_XL. Nobody publishes a UD-Q4_K_XL of ThinkingCap, so on Oct 30 we made one. We took bottlecap's f16 and quantized it with the exact type of each of the base file's 866 tensors and Unsloth's imatrix for the base. The result is the same size as the base file (16,735 MiB), and every tensor type matches. It's a local rebuild of Unsloth's mix, not Unsloth's own file; it shows as `thinkingcap-qwen3.8-27b-udq4kxl` in RESULTS.md.

| | ThinkingCap Q4_K_M | ThinkingCap UD-Q4_K_XL | qwen3.8-27b UD-Q4_K_XL |
|---|---:|---:|---:|
| LCB at 64k | 80.0% | **80.0%** | 66.7% |
| hard problems at 64k | 10/15 | 10/15 | 6/15 |
| cut off at 64k | 5 | 5 | 9 |
| avg output at 64k | 24.1k | 26.3k | 33.3k |
| LCB at 32k | 63.3% | 60.0% | 56.7% |
| terminal-x3 | 98.1% | 94.4% | 100% |
| terminal-x3 avg turns | 5.6 | 5.7 | |
| generation @8k | 53.2 tok/s | 48.2 tok/s | 52.5 tok/s |

- **The 64k advantage is the fine-tune, not the quant.** At the base's quant ThinkingCap scores the same 80%, solves 10 of 15 hard problems as at Q4_K_M (9 of them the same; the base solved 6), and writes 21% fewer tokens than the base. The two ThinkingCap quants gave the same answer on 28 of 30 problems.
- **The other differences are noise.** At 32k it scored 3.3 points lower than the Q4_K_M. On terminal-x3 it lost 3 of 54 episodes (`large-files` twice, `log-error-report` once), where the Q4_K_M lost 1. Both are within run-to-run variation.
- **The Q4_K_M is the one to keep.** It's as good, 0.1 GB smaller, and ~10% faster at generation (53.2 vs 48.2 tok/s at 8k).

### Avalon: Strata's model on a different engine

[Avalon](https://github.com/freriadoc/Avalon) is a llama.cpp fork built for Qwen3.8-Flash-Next, the model Strata serves. It keeps the experts mmap'd in RAM and a cache of the hottest ones in VRAM, lets the CPU compute the experts the GPU doesn't have, streams experts over PCIe during prefill, and adds an MTP draft head. Its README claims ~47% faster generation than Strata on a 7900 XT. On Oct 31 – Nov 1 we built it for gfx1201 (no code changes: the R9700's first-request hang was fixed upstream in `2d16e18cc`) and ran `quick` on two quants:

- `avalon-iq3ks`: Avalon's own 89 GiB GGUF. It keeps ISTA's IQ3_S experts (the ones Strata runs) and requantizes the up/gate tensors of 27 layers from BF16. Avalon's README puts its perplexity between Strata's IQ3_S and Unsloth's UD-IQ4_XS.
- `avalon-udq4kxl`: Unsloth's UD-Q4_K_XL (104 GiB, the best quality that fits RAM + VRAM here), repacked with Avalon's `scripts/pack-experts.py`. `check-packed-experts.py` found 0 mismatches.

| | avalon-iq3ks | avalon-udq4kxl | strata |
|---|---:|---:|---:|
| generation @512 | **68.7 tok/s** | 40.5 | 63.5 |
| generation @8k | 44.9 | 30.5 | **67.8** |
| prompt processing @512 | **262 tok/s** | 166 | 158 |
| prompt processing @8k | 721 | 461 | **780** |
| time to first token @8k | 11.6 s | 17.8 s | **10.5 s** |
| HumanEval / HumanEval+ (quick) | 100 / 95 | 100 / 97.5 | 95 / 95 |
| terminal-quick | 100% (5.8 min) | 100% (30.0 min) | 100% |

- **On this box it's no faster than Strata.** It's ahead on short prompts but behind at 8k context, where agent loops spend their time. Its generation falls by a third once the context holds 8k tokens; Strata's doesn't.
- **The PCIe link is the likely reason.** Avalon moves experts to the GPU over PCIe, and the R9700's link here is x4 at 8 GT/s (~3.9 GB/s, see section 2, item 12). Avalon's author has ~14 GB/s, and another R9700 owner on PCIe 5.0 x16 reports ~1,000 tok/s prefill and 68 tok/s generation after a 19k prompt ([Avalon issue #10](https://github.com/freriadoc/Avalon/issues/10)). Avalon is also HIP-only, and ROCm is slower than Vulkan on this card (below).
- **The README's batch size hangs here.** With `-b 9536 -ub 9536` (tuned on RDNA3) the server deadlocked on its first 8k prompt and spun overnight. `-b 8192` works and is what issue #10 found fastest on gfx1201. The aibench backend now uses 8192.
- **Its MTP numbers assume greedy decoding.** With Qwen's recommended sampling (temperature 1.0), draft acceptance falls from ~70% to ~55% and generation by ~10%.
- **UD-Q4_K_XL costs 35–40% of the speed** for no visible gain on the quick suites. Each expert is ~35% larger, and both the CPU's RAM reads and the PCIe link scale with that. Its files were deleted on Nov 1 (`bench.yaml` says how to bring it back).
- **It's stable otherwise.** 91 agent-loop requests with prompt-cache reuse (the trigger of Avalon issues #5 and #7) ran without an error, and tool calls were clean.

Quality on the overnight profile isn't measured yet. With one slot (`--parallel 1`) the runs queue, so expect it to take longer than Strata's.

### Other observations

- **Tool calling is clean everywhere.** There were zero malformed tool calls and zero tool calls written as plain text, across all 540 terminal episodes. llama-swap's chat templates and tool parsers work for every model tested, so `terminal-text` isn't urgent.
- **Gemma 4 is verbose in agentic loops.** It used 6,455 output tokens per episode (3.6× qwen3.8) and 12.7 turns, ran out of turns 4 times, and took 80 minutes for terminal-x3. It's the opposite in LCB, where it was among the most concise.
- **Strata had the GPU to itself after all.** Its "VRAM already in use" warning was a measurement bug: the llama-swap unload ran after aibench recorded the VRAM baseline, so the baseline still counted the previous model. Fixed on Oct 25. Strata simply fills the card (31.5 of 31.9 GiB) by design.
- **Strata's prompt processing is slow.** 158 tok/s at 512 tokens and 780 tok/s at 8k, with 10.5 s to the first token at 8k. That's 4–20× slower than the llama.cpp models, and it hurts agent loops, which re-read growing context on every turn.
- **Laguna's decode speed in terminal-x3 was 12 tok/s, against 34 tok/s in LCB.** No other model shows a gap that large. It isn't the server: `speed-quick` measured 131 tok/s at 512 tokens and 122 tok/s at 8k, among the fastest of any model. The cause is something about how Laguna behaves in the agent loop, and isn't worth chasing for a model we recommend retiring.
- **Nemotron Bolt's IQ2_XXS is the official release, not a cut-down quant.** The Quant column shows it at a much lower precision than the other models (mostly 4–6 bit). NVIDIA built the 24 GB version to run at 2 bits: it quantized the experts to 2-bit and then trained further (quantization-aware distillation) to recover the accuracy, and reports little to no loss. NVIDIA's own benchmarks are for this file. Higher quants exist (Unsloth's, up to Q8_0), but they're made from the full-precision weights without that training, and from Q3 up they no longer fit in VRAM. We didn't test them: Bolt is already the slowest llama.cpp model here, and the retire recommendation stands.
- **ROCm is slower than Vulkan on this card.** Same GGUFs, same llama.cpp release, built with HIP for gfx1201:

  | model | gen @8k Vulkan → ROCm | prompt 8k Vulkan → ROCm |
  |---|---|---|
  | qwen3.6-35b-a3b | 95 → 72 (−25%) | 3,559 → 3,113 (−13%) |
  | flint | 79 → 62 (−21%) | 3,391 → 3,057 (−10%) |
  | thinkingcap-qwen3.8-27b | 53 → 44 (−18%) | 902 → 910 (+1%) |
  | qwen3.8-27b | 53 → 46 (−13%) | 907 → 857 (−6%) |
  | gemma-4-26b | 76 → 66 (−13%) | 3,482 → 1,969 (−43%) |
  | nemotron-lightning | 131 → 142 (+8%) | 3,023 → 2,774 (−8%) |

  Raw llama-bench numbers agree. The build has no rocWMMA, which mainly affects prompt processing, but generation is where ROCm loses most. No reason to switch.
- **Energy:** qwen3.8-27b's 32k LCB run used 2.9 MJ in 3 hours at 271 W, and its 64k run 6.5 MJ. Gemma solved as many problems with about a sixth of that (1.1 MJ).

---

## 2. Should we run more tuning experiments?

Yes. These are in priority order, by value per GPU-hour:

1. ~~**Fix `backup-rotation` and re-run just that task.**~~ *Done Oct 25; see section 1.*
2. ~~**Raise LiveCodeBench's `max_tokens` to 65,536.**~~ *Done Oct 25–26; see section 1.* ThinkingCap rose to 80%; most others converged at 63–67%.
3. **Make terminal harder.** This is now the top priority: two models score 100% and a third 98.1%.
   - Add longer-horizon tasks: multi-file refactors, debugging a failing test suite, tasks that need 20+ turns.
   - Or report `avg turns` and tokens per task alongside pass rate as the tie-breakers.
4. ~~**Re-run Strata on a clean GPU.**~~ *Done Oct 26:* VRAM before loading was 0.06 GiB, confirming the earlier warning was the measurement bug. The scores repeated exactly: 100% terminal-x3, 83.3% LCB.
5. **Compare ThinkingCap and its base on the same quant.** We have ThinkingCap at Q4_K_M and the base at UD-Q4_K_XL. Its 80% vs 66.7% at 64k makes this more interesting: is it the fine-tune or the quant? *Done Oct 30–31; see section 1.* At the same quant ThinkingCap still scores 80% at 64k, so the gain is the fine-tune's.
6. **Measure single-user server settings.** llama-swap runs every model with 4 slots. Generation drops from ~52 tok/s alone to ~15–20 tok/s per request with 4 in flight (qwen3.8). For one person driving one agent, `--parallel 1` gives each request the full context and maximum speed. Run `speed-concurrent` to put numbers on it.
7. **Sample more LCB problems for the top contenders.** With 30 problems, the standard error is about ±9 points, and the Gemma re-run moved 6.7 points with no real change. ThinkingCap (80) vs Strata (83.3) and the 63–67% cluster need 60–90 problems to settle.
8. ~~**Benchmark `gemma-4-e4b`.**~~ *Done Oct 25:* 100% HumanEval (95% HumanEval+), 3 of 6 quick terminal tasks, 85 tok/s generation and the fastest prompt processing measured (4,349 tok/s at 8k, 2.0 s to first token).
9. ~~**Compare ROCm and Vulkan.**~~ *Done Oct 25:* Vulkan wins (see above).
10. ~~**Try a lower reasoning effort.**~~ *Done Oct 26 for qwen3.8-27b at `medium`; see section 1.* Next: ThinkingCap at `medium` on terminal-x3 (~20 min) to see whether the two savings stack.
11. ~~**Finish DeepSeek V4 Flash.**~~ *Done Oct 30:* 80.0% LCB at 64k, but in 27 hours (see section 1).
12. **Find out why the PCIe link runs at half speed.** The R9700's x4 link trains at 8 GT/s even under full load, against 16 GT/s supported. It matters most for model loading and RAM-offloaded models (Strata, DeepSeek V4 Flash), and most of all for Avalon, which streams experts over PCIe during prefill. It's a BIOS or cable check, not a benchmark. Once it's fixed, re-run `speed-quick` on `avalon-iq3ks` before deciding on Avalon's overnight run.

Not worth the time: more HumanEval+ (every model scores 95–100%), and more runs of qwen3-coder-30b or Laguna.

---

## 3. Which models to use, and for what

Recommendations for this machine (R9700 32 GB, 90 GB RAM, ai-swap), based on the current numbers and the caveats above. Updated Nov 22 with the 60-problem LiveCodeBench runs, Radiance and Inkling 2 Mini (Inkling retuned Nov 24), and Dec 7 with Terminal-Bench 2:

| role | recommendation | why | runner-up |
|---|---|---|---|
| **Main coding agent** (Claude Code via `claude-local`, opencode, pi) | **ThinkingCap** (thinkingcap-qwen3.8-27b) | 98.1% terminal-x3 with the fewest turns (5.6), 88.3% on LCB-60 at 64k (80% on the 30), level with Strata, no bad tool calls, and ~30% fewer tokens than its base. Set the client's max output to 64k or more. Only 36.7% on Terminal-Bench 2, mostly out of time: send long, multi-hour agent tasks to the Mac's tuned Flash-Next (86.7%). | qwen3.8-27b |
| **Hard algorithmic problems, "think harder" escalation** | **strata** | 83.3% on both the 30 and the 60, never cut off, and the 60 in 218 min against ThinkingCap's 465: level on quality, so the case for it is time. But it's slow to read prompts and needs ~60 GB RAM and the whole GPU, so use it for batch jobs or stubborn problems, not as the always-on agent. | ThinkingCap with a 64k budget |
| **One-shot code generation** (write this function or script, no tool loop) | **gemma-4-26b** | 67–73% LCB with the shortest answers (17k tokens) and the fastest runs (1.4 h for 30 problems at 64k, vs 4.5 h for ThinkingCap). Use ThinkingCap instead when the problem is hard. | flint |
| **Fast all-round coder** (good quality, high throughput) | **flint** | Good at everything: 94.4% terminal, 63.3% LCB, 2,650 tok/s prompt processing, 79 tok/s generation, never ran out of turns. The best choice when qwen3.8's ~52 tok/s feels slow. | qwen3.6-35b-a3b |
| **Quick edits, short agent tasks** | **qwen3.8-27b at `reasoning_effort: medium`** | 92.6% terminal-x3 in 11.7 minutes, as fast end-to-end as qwen3.6 and 11 points better, because it writes 62% fewer tokens. Needs the client to send `chat_template_kwargs: {"reasoning_effort": "medium"}`, or an ai-swap alias that sets it. | qwen3.6-35b-a3b (11.3 min, 81.5%, 95 tok/s, smaller VRAM footprint) |
| **Several agents at once, batch jobs** (outside ai-swap) | **qwen3.8-27b IQ4R on Radiance** | Radiance batches: 246 tok/s in total with 8 requests (about 31 each), where llama.cpp gives four agents 48 tok/s between them. 80.0% on LCB-60 at 64k in 145 min. It takes the whole card and isn't behind ai-swap, so it has to be started on purpose (Radiance section above). | the Mac (flint on oMLX) |
| **Long-context reading** (big logs, whole-repo questions) | **nemotron-lightning** | The only model fitted to a 786k context. Fastest generation (131 tok/s), with fast prompt processing (3,000 tok/s at 8k). Weaker on hard agentic tasks (74.1%), so use it for reading, not multi-step changes. | — |
| **Small, background model** (titles, summaries, classification) | **gemma-4-e4b** (keep) | Fastest prompt processing measured (2.0 s to first token at 8k) and 85 tok/s, with 100% on HumanEval. Too weak for agent work (3 of 6 quick terminal tasks), which isn't its job. | — |

**Retire or skip:**
- **qwen4-35b-a3b**: 92.6% terminal-x3 and 60.0% LCB at 64k, below ThinkingCap on both, and its llama.cpp build crashes on long runs ([Dec 4–6](#dec-46-qwen4-35b-a3b-and-terminal-bench-2)).
- **qwen3-coder-30b**: superseded on every metric except raw prompt speed.
- **laguna-xs-2.1**: the weakest of the 2026 models, even when it finishes thinking. Revisit only if poolside ships an update.
- **nemotron-bolt**: a good agent (92.6%), but it's the slowest llama.cpp model (45.7 tok/s at 8k) and took twice as long as Flint on terminal-x3 (85 vs 44 minutes) for a slightly lower score.
- **Flash-Next on Radiance**: 13.5 tok/s at 8k and 22 s to the first token, against strata's 67.8 tok/s and 10.5 s. Bound by the card's PCIe link. Strata stays.
- **inkling-2-mini**: at reasoning effort medium (now ai-swap's default for it) 96.3% terminal-x3 in 38.5 min and 22 of 30 LCB problems at 64k: level with qwen3.8-27b, below ThinkingCap (24, and 17.5 min), and no faster at 31–35 tok/s on any llama.cpp engine ([Nov 23–24 section](#nov-2324-inkling-2-mini-retuned)). Strata's engine runs it at 64.6 tok/s with 100% terminal-x3 and 20 of 30, still behind ThinkingCap ([Nov 24–25](#nov-2425-inkling-2-mini-on-strata)).

**Backend:** keep ai-swap on the Vulkan build. Radiance is the exception for batched work, run outside ai-swap; whether to give ai-swap a Radiance engine is open ([TODO.md](TODO.md)).

**Waiting on:**
- **DeepSeek V4 Flash (284B-A13B)** scores near the top on terminal-x3 (96.3%) but runs at ~9 tok/s with 197 s to first token at 8k, so it can't be an interactive agent. With a 64k budget it reaches 80.0% on LiveCodeBench, close to Strata's 83.3%, but the run took 27 hours against Strata's 1.9. **Not recommended on this machine:** Strata is as good and over 10× faster. It would only make sense on hardware that holds it in VRAM.
- **Inkling Small (276B-A12B)** still needs llama.cpp support here. On the Mac (oMLX) it scored 70% at 32k and 64k, below flint, so it isn't worth a RAM-offloaded run on this box.
- **gpt-oss-20b** is configured but hasn't been run.
