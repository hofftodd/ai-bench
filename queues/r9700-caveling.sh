#!/bin/bash
# Caveling-2-Mini (Inkling 2 Mini fine-tuned for shorter reasoning) against Inkling 2 Mini, both on llama.cpp 9fcc40d, no drafter
# same flags, medium effort and sampling.
cd "$(dirname "$0")/.."
log() { echo "$(date '+%F %T') $*" >> logs/r9700-queue.log; }
UV=~/.local/bin/uv
log "caveling start (b12679)"
for m in caveling-2-mini-medium inkling-2-mini-ggml-medium; do
  $UV run aibench run -m $m -s humaneval-quick -n 2 --no-dashboard > logs/r9700-$m-smoke.log 2>&1
  if [ $? -ne 0 ] || grep -q -E "✗|failed to load|exited with|Error" logs/r9700-$m-smoke.log; then
    log "$m smoke FAILED (see logs/r9700-$m-smoke.log)"; continue
  fi
  log "$m smoke ok"
  for s in speed terminal-x3 livecodebench-64k; do
    log "start $m $s"
    $UV run aibench run -m $m -s $s > logs/r9700-$m-$s.log 2>&1
    log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%|tg@[0-9k]+=[0-9.]+tok/s' logs/r9700-$m-$s.log | tail -1))"
  done
done
log "caveling done"
