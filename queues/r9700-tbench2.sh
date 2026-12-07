#!/bin/bash
# Terminal-Bench 2 (suite tbench2, containers on mini-ubuntu2) on Qwen4-35B-A3B, after the Qwen4 queue;
# first the two-task smoke suite, which checks Harbor end to end.
cd "$(dirname "$0")/.."
log() { echo "$(date '+%F %T') $*" >> logs/r9700-queue.log; }
UV=~/.local/bin/uv
export PATH="$HOME/.local/bin:$PATH"
log "tbench2 start"
until grep -q "qwen4 done" logs/r9700-queue.log; do sleep 60; done
m=qwen4-35b-a3b
for s in tbench2-smoke tbench2; do
  log "start $m $s"
  $UV run aibench run -m $m -s $s > logs/r9700-$m-$s.log 2>&1
  log "$m $s exit $? ($(grep -a -o -E 'pass=[0-9.]+%' logs/r9700-$m-$s.log | tail -1))"
  grep -q -E "pass=[0-9.]+%" logs/r9700-$m-$s.log || { log "$s FAILED (see logs/r9700-$m-$s.log)"; break; }
done
log "tbench2 done"
