#!/bin/zsh
# Terminal-Bench 2 (suite tbench2, containers on mini-ubuntu2) on the Qwen4-35B-A3B setups, after the Qwen4 queue:
# first the two-task smoke suite, which checks Harbor end to end.
cd "${0:A:h}/.."
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
run() {   # model suite
  log "start $1 $2"
  uv run aibench -c bench-mac.yaml run -m $1 -s $2 --tag mac > logs/mac-$1-$2.log 2>&1
  log "$1 $2 exit $? ($(grep -a -o -E 'pass=[0-9.]+%' logs/mac-$1-$2.log | tail -1))"
}
log "queue tbench2 start"
until (( $(grep -c "queue qwen4 done" logs/mac-queue.log) >= 2 )); do sleep 60; done
run qwen4-35b-a3b-q8kxl tbench2-smoke
if grep -q -E "pass=[0-9.]+%" logs/mac-qwen4-35b-a3b-q8kxl-tbench2-smoke.log; then
  run qwen4-35b-a3b-q8kxl tbench2
  run omlx085-qwen4-35b-a3b-oq8e-mtp tbench2
else log "tbench2 smoke FAILED (see logs/mac-qwen4-35b-a3b-q8kxl-tbench2-smoke.log)"; fi
log "queue tbench2 done"
