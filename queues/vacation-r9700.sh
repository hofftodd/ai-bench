#!/bin/bash
# Everything queued for the R9700, unattended over Todd's vacation (Dec 16 noon to Jan 4 8 pm). Start it any time
# before leaving, e.g. `nohup queues/vacation-r9700.sh &`: it waits for START, then runs each step in order. A failed
# step is logged and skipped; a step that would end after DEADLINE (by its estimate) is not started; a step that runs
# past three times its estimate is interrupted (Ctrl-C, so aibench releases its ai-swap reservation).
# No Terminal-Bench 2 here, so it shares mini-ubuntu2's Docker with nothing. Progress: logs/r9700-queue.log.
#
# 1. GPQA (4 passes, +-2 points) and AIME on the picks: ThinkingCap, strata, flint             ~80 h
# 2. GPQA and AIME on the other picks: qwen3.8-27b at medium effort, gemma-4-26b              ~15 h
# 3. Gaps: gpt-oss-20b (never run); the `full` profile and terminal-text (never run);
#    flint on livecodebench-60-64k (only 30 problems so far)                                   ~30 h
# 4. Tuning: KV cache f16 vs q8_0 (llama-bench at depth); Qwen4 without the MTP draft,
#    on the long run that crashed with it                                                      ~17 h
cd "$(dirname "$0")/.."
mkdir -p logs
UV=~/.local/bin/uv
export PATH="$HOME/.local/bin:$PATH"
START=${START:-"2026-12-16 12:00"}
DEADLINE=${DEADLINE:-"2027-01-04 18:00"}   # two hours' margin before Todd is back
log() { echo "$(date '+%F %T') $*" >> logs/r9700-queue.log; }

run() {   # model suite est_hours
  local m=$1 s=$2 est=$3 f=logs/r9700-$1-$2.log
  if (( $(date +%s) + est * 3600 > $(date -d "$DEADLINE" +%s) )); then log "skip $m $s (~$est h would pass $DEADLINE)"; return; fi
  log "start $m $s (~$est h)"
  $UV run aibench run -m $m -s $s > $f 2>&1 &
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

log "queue vacation start (waiting for $START)"
while (( $(date +%s) < $(date -d "$START" +%s) )); do sleep 300; done
log "queue vacation running"

for m in thinkingcap-qwen3.8-27b strata flint; do
  run $m gpqa-x4 20; run $m aime 7
done
for m in qwen3.8-27b-medium gemma-4-26b; do
  run $m gpqa 3; run $m aime 4
done
# 3
m=gpt-oss-20b
$UV run aibench run -m $m -s humaneval-quick -n 2 --no-dashboard > logs/r9700-$m-smoke.log 2>&1
if [ $? -eq 0 ] && ! grep -q -E "✗|failed to load|exited with|Error" logs/r9700-$m-smoke.log; then
  log "$m smoke ok"; run $m speed-quick 1; run $m terminal-x3 1; run $m livecodebench 4
else log "$m smoke FAILED (see logs/r9700-$m-smoke.log)"; fi
for m in thinkingcap-qwen3.8-27b flint; do
  for s in speed speed-concurrent humaneval mbpp terminal; do run $m $s 2; done
done
for m in thinkingcap-qwen3.8-27b flint strata; do run $m terminal-text 1; done
run flint livecodebench-60-64k 8
# 4 (llama-bench suites unload the served model, so each runs on its own)
for m in thinkingcap-qwen3.8-27b flint gemma-4-26b; do run $m kernels-kv-f16 1; run $m kernels-kv-q8 1; done
run qwen4-35b-a3b-nomtp livecodebench-64k 8
run qwen4-35b-a3b-nomtp terminal-x3 1
log "queue vacation done"
