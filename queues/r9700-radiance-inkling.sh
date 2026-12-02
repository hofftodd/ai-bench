#!/bin/bash
# Inkling 2 Mini on Radiance 2.3.0 (one R9700): speed, batching, LCB-64k and terminal-x3 at medium effort,
# to compare with strata-inkling-2-mini-medium and inkling-2-mini-medium (llama.cpp). Waits out other reservations.
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"
source ~/.config/ai-swap/env
H="Authorization: Bearer $AI_SWAP_API_KEY"
log() { echo "$(date "+%F %T") $*" >> logs/r9700-queue.log; }
locked() { curl -s -H "$H" localhost:8080/api/lock | grep -q "\"owner\""; }
wait_free() { local n=0; while (( n < 3 )); do if locked; then n=0; else n=$((n+1)); fi; sleep 60; done; }
m=radiance-inkling-2-mini-medium tag=radiance-2.3.0
for s in speed-quick speed-concurrent-wide livecodebench-64k terminal-x3; do
  while :; do
    wait_free; log "start $m $s ($tag)"
    uv run aibench run -m $m -s $s --tag $tag --hardware r9700-radiance --no-dashboard > logs/r9700-$m-$s.log 2>&1; rc=$?
    grep -q "already reserved by" logs/r9700-$m-$s.log && { log "$m $s: ai-swap taken, waiting"; continue; }
    break
  done
  log "$m $s ($tag) exit $rc ($(grep -a -o -E "pass@1=[0-9.]+%" logs/r9700-$m-$s.log | tail -1))"
done
log "radiance-inkling queue done"
echo QUEUE-DONE
