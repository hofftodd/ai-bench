#!/bin/zsh
# GLM-5.3-Flash oQ4e-mtp on oMLX 0.8.5 (2026-12-04). Downloads once the Qwen4 downloads are done (so they don't share
# the bandwidth), then benches once the Qwen4 queue is done.
cd "${0:A:h}/.."
SL=~/models/qwen4-35b-a3b/setup.log
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
# Restarted 07:45: the first copy's download keeps running; wait for it, then let hf verify the files.
while pgrep -f "hf download Jundot/GLM-5.3-Flash" > /dev/null; do sleep 60; done
hf download Jundot/GLM-5.3-Flash-oQ4e-mtp --local-dir ~/models/glm-5.3-flash/oQ4e-mtp >> ~/models/glm-5.3-flash/download.log 2>&1
rc=$?; log "glm53-q4 download exit $rc"; [[ $rc == 0 ]] || exit 1
# After the Qwen4 rerun (its first try ended at once on two config mistakes) and its Terminal-Bench 2 runs.
until grep -q "queue omlx-qwen4 done" logs/mac-queue.log; do sleep 60; done
m=omlx085-glm-5.3-flash-oq4e-mtp
uv run aibench -c bench-mac.yaml run -m $m -s humaneval-quick -n 2 --no-dashboard > logs/mac-$m-smoke.log 2>&1
if [[ $? != 0 ]] || grep -q -E "✗|failed to load|exited with|Error" logs/mac-$m-smoke.log; then
  log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; exit 1; fi
log "$m smoke ok"
for s in speed-quick-eos speed-code-eos speed-concurrent-eos terminal-x3 tbench2 livecodebench-128k; do
  tag=mac; [[ $s == *64k ]] && tag=mac-64k; [[ $s == *128k ]] && tag=mac-128k
  log "start $m $s"
  uv run aibench -c bench-mac.yaml run -m $m -s $s --tag $tag > logs/mac-$m-$s.log 2>&1
  log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%|tg@[0-9k]+=[0-9.]+tok/s' logs/mac-$m-$s.log | tail -1))"
done
log "queue glm53-q4 done"
