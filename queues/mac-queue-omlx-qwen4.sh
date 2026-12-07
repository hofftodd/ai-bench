#!/bin/zsh
# Retry of oMLX oQ8e-mtp's Qwen4 suites (first try failed: its tokenizer needed xgrammar). Runs after the tbench2
# queue; the GLM queue waits for this one.
cd "${0:A:h}/.."
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
m=omlx085-qwen4-35b-a3b-oq8e-mtp
until grep -q "queue tbench2 done" logs/mac-queue.log; do sleep 60; done
log "queue omlx-qwen4 start"
if uv run aibench -c bench-mac.yaml run -m $m -s humaneval-quick -n 2 --no-dashboard > logs/mac-$m-smoke.log 2>&1 \
   && ! grep -q -E "✗|failed to load|exited with|Error" logs/mac-$m-smoke.log; then
  log "$m smoke ok"
  for s in speed-quick-eos speed-code-eos speed-concurrent-eos terminal-x3 livecodebench-64k; do
    tag=mac; [[ $s == *64k ]] && tag=mac-64k
    log "start $m $s"
    uv run aibench -c bench-mac.yaml run -m $m -s $s --tag $tag > logs/mac-$m-$s.log 2>&1
    log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%|tg@[0-9k]+=[0-9.]+tok/s' logs/mac-$m-$s.log | tail -1))"
  done
else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi
log "queue omlx-qwen4 done"
