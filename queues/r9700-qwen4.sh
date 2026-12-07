#!/bin/bash
# Qwen4-35B-A3B on the R9700 (2026-12-04): Unsloth's UD-Q4_K_XL core on the card, the Q8_0 n-gram table in RAM,
# the MTP draft, on llama.cpp master. Waits for the download (~/models/qwen4-35b-a3b/setup.log).
cd "$(dirname "$0")/.."
log() { echo "$(date '+%F %T') $*" >> logs/r9700-queue.log; }
UV=~/.local/bin/uv
SL=~/models/qwen4-35b-a3b/setup.log
log "qwen4 start"
until grep -q -E "^.{20}download exit 0" $SL; do sleep 60; done
m=qwen4-35b-a3b
$UV run aibench run -m $m -s humaneval-quick -n 2 --no-dashboard > logs/r9700-$m-smoke.log 2>&1
if [ $? -ne 0 ] || grep -q -E "✗|failed to load|exited with|Error" logs/r9700-$m-smoke.log; then
  log "$m smoke FAILED (see logs/r9700-$m-smoke.log)"; log "qwen4 done"; exit 1
fi
log "$m smoke ok"
for s in speed speed-concurrent terminal-x3 livecodebench-64k; do
  log "start $m $s"
  $UV run aibench run -m $m -s $s > logs/r9700-$m-$s.log 2>&1
  log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%|tg@[0-9k]+=[0-9.]+tok/s' logs/r9700-$m-$s.log | tail -1))"
done
log "qwen4 done"
