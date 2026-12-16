#!/bin/zsh
# Everything queued for the Mac, unattended over Todd's vacation (Dec 16 noon to Jan 4 8 pm). Start it any time
# before leaving, e.g. `nohup queues/vacation-mac.sh &`: it waits for START, then runs each step in order. A failed
# step is logged and skipped; a step that would end after DEADLINE (by its estimate) is not started; a step that runs
# past three times its estimate is interrupted (Ctrl-C, so aibench releases its ai-swap reservation).
# Progress: logs/mac-queue.log. Plan: "ai-bench queue plan, Dec 2026".
#
# 1. GPQA (4 passes, +-2 points) and AIME on the picks: tuned Flash-Next, flint, ds4-q4          ~44 h
# 2. Terminal-Bench 2, GPQA and AIME on the picks never run on tbench2: Inkling 2 Mini, qwen3.8-27b ~35 h
# 3. tbench2 reruns of GLM 4-bit and oMLX Qwen4 (may predate the request_timeout fix)            ~14 h
# 4. tbench2-all (58 tasks) on tuned Flash-Next and ds4-q4                                         ~27 h
# 5. GLM-5.3-Flash at reasoning_effort high and low: livecodebench + terminal-x3                   ~10 h
# 6. Tuning: KV cache f16 vs q8_0 (llama-bench at depth); MTP draft length 2/4/6 on qwen3.8-27b    ~12 h
# 7. Gaps: Flash-Next on Splash with 4-8 agents at once (speed-concurrent-eos)                     ~1 h
# 8. DeepSeek V4.1 Flash 1214 against 1017, the same 2.5-bit quant on oMLX 0.8.5: speed, LCB-60 at
#    64k, terminal-x3, tbench2. Each is smoke-tested first and skipped if it won't load.            ~30 h
#    Needs queues/mac-download-ds41-1214.sh run before leaving.
cd "${0:A:h}/.."
mkdir -p logs
START=${START:-"2026-12-16 12:00"}
DEADLINE=${DEADLINE:-"2027-01-04 18:00"}   # two hours' margin before Todd is back
epoch() { date -j -f "%Y-%m-%d %H:%M" "$1" +%s }
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }

run() {   # model suite est_hours [log suffix]
  local m=$1 s=$2 est=$3 f=logs/mac-$1-$2${4:+-$4}.log tag=mac
  [[ $s == *64k ]] && tag=mac-64k; [[ $s == *128k ]] && tag=mac-128k
  if (( $(date +%s) + est * 3600 > $(epoch $DEADLINE) )); then log "skip $m $s (~${est} h would pass $DEADLINE)"; return; fi
  log "start $m $s (~${est} h)"
  uv run aibench -c bench-mac.yaml run -m $m -s $s --tag $tag > $f 2>&1 &
  local pid=$! t0=$(date +%s)
  while kill -0 $pid 2> /dev/null; do
    sleep 60
    if (( $(date +%s) - t0 > est * 3 * 3600 )); then
      log "$m $s over 3x its estimate, interrupting"; kill -INT $pid; sleep 120; kill $pid 2> /dev/null
    fi
  done
  wait $pid
  log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%' $f | tail -1))"
}
setting() {   # model-id key=json... in ~/.omlx/model_settings.json (shared by every oMLX install)
  python3 - "$@" <<'PY'
import json, sys, os
p = os.path.expanduser("~/.omlx/model_settings.json")
d = json.load(open(p)); m = d["models"].setdefault(sys.argv[1], {})
for kv in sys.argv[2:]:
    k, v = kv.split("=", 1); m[k] = json.loads(v)
json.dump(d, open(p, "w"), indent=2)
PY
}
smoke() {
  uv run aibench -c bench-mac.yaml run -m $1 -s humaneval-quick -n 2 --no-dashboard > logs/mac-$1-smoke.log 2>&1 \
    && ! grep -q -E "✗|failed to load|exited with|Error" logs/mac-$1-smoke.log
}

log "queue vacation start (waiting for $START)"
while (( $(date +%s) < $(epoch $START) )); do sleep 300; done
log "queue vacation running"

FN=omlx-qwen3.8-flash-next-budget-greedy
INK=splash172-inkling-2-mini-medium
Q27=omlx-qwen3.8-27b
GLM=omlx085-glm-5.3-flash-oq4e-mtp

# 1
run $FN gpqa-x4 8;  run $FN aime 3
run splash-flint-bf16 gpqa-x4 4;  run splash-flint-bf16 aime 2
run ds4-q4 gpqa-x4 20;  run ds4-q4 aime 7
# 2
run $INK tbench2 7;  run $INK gpqa-x4 8;  run $INK aime 3
run $Q27 tbench2 7;  run $Q27 gpqa-x4 12;  run $Q27 aime 4
# 3
run $GLM tbench2 7 rerun
run omlx085-qwen4-35b-a3b-oq8e-mtp tbench2 7 rerun
# 4
run $FN tbench2-all 12
run ds4-q4 tbench2-all 15
# 5
for m in $GLM-high $GLM-low; do
  if smoke $m; then log "$m smoke ok"; run $m livecodebench 4; run $m terminal-x3 1
  else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi
done
# 6 (llama-bench suites unload the served model, so each runs on its own)
for m in qwen3.8-27b flint; do run $m kernels-kv-f16 1; run $m kernels-kv-q8 1; done
for m in qwen3.8-27b qwen3.8-27b-mtp2 qwen3.8-27b-mtp4 qwen3.8-27b-mtp6; do
  run $m speed-code-eos 1; run $m speed-prose-eos 1
done
# 7
run splash-qwen3.8-flash-next speed-concurrent-eos 1
# 8 (1214 first, as it's the new one; Engram tables on the SSD and MTP off, as in the Nov 20 runs of 1017)
for v in 1214 1017; do
  m=omlx085-deepseek-v4.1-flash-$v
  if [[ $v == 1214 ]]; then id=deepseek-v4.1-flash-1214-oq25e; else id=deepseek-v4.1-flash-oq25h; fi
  if [[ ! -e ~/models/omlx-085/$id ]]; then log "skip $m (~/models/omlx-085/$id missing)"; continue; fi
  setting $id deepseek_v41_engram_ssd_offload=true mtp_enabled=false
  if smoke $m; then
    log "$m smoke ok"
    run $m speed-quick-eos 1;  run $m livecodebench-60-64k 4;  run $m terminal-x3 1;  run $m tbench2 9
  else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi
done
log "queue vacation done"
