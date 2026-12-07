#!/bin/bash
# Qwen4 tbench2 at reasoning_effort low (2026-12-05), after the evening queue.
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"   # a detached shell lacks it
log() { echo "$(date "+%F %T") $*" >> logs/r9700-queue.log; }
until tail -5 logs/r9700-queue.log | grep -q "evening queue done"; do sleep 60; done
m=qwen4-35b-a3b-low
log "start $m tbench2"
uv run aibench run -m $m -s tbench2 > logs/r9700-$m-tbench2.log 2>&1
log "$m tbench2 exit $? ($(grep -a -o -E "pass=[0-9.]+%" logs/r9700-$m-tbench2.log | tail -1))"
log "qwen4 low done"
