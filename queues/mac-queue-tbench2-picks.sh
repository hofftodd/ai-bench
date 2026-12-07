#!/bin/zsh
# Terminal-Bench 2 baselines for the Mac's current picks (2026-12-04), so Qwen4 and GLM-5.3-Flash have something to
# compare against. Runs after the GLM queue. First reruns Qwen4 q8kxl: its 09:09 run hit the OpenAI client's 600 s
# request timeout (fixed with request_timeout 3600). Then the same at reasoning_effort low.
cd "${0:A:h}/.."
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
until grep -q "queue glm53-q4 done" logs/mac-queue.log; do sleep 60; done
log "queue tbench2-picks start"
for m in qwen4-35b-a3b-q8kxl qwen4-35b-a3b-q8kxl-low omlx-qwen3.8-flash-next-budget-greedy splash-flint-bf16 ds4-q4; do
  f=logs/mac-$m-tbench2.log; [[ $m == qwen4-35b-a3b-q8kxl ]] && f=logs/mac-$m-tbench2-rerun.log
  log "start $m tbench2"
  uv run aibench -c bench-mac.yaml run -m $m -s tbench2 --tag mac > $f 2>&1
  log "$m tbench2 exit $? ($(grep -a -o -E 'pass=[0-9.]+%' $f | tail -1))"
done
log "queue tbench2-picks done"
