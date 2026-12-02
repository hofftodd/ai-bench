#!/bin/zsh
# DeepSeek V4 Flash on DwarfStar (2026-12-01), from the DeepSeek Flash Mac optimization report:
# DSpark on a non-batched server (prose vs code, greedy-accept vs exact sampling) against the same server without
# it, then antirez's MXFP4-experts GGUF against the Q4K in use. Each model runs alone under the reservation.
cd "${0:A:h}/.."
DL=${1:?path to the download task output}
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
run() {   # model suite...
  local m=$1; shift
  for s in "$@"; do
    tag=mac; [[ $s == *64k ]] && tag=mac-64k
    log "start $m $s"
    uv run aibench -c bench-mac.yaml run -m $m -s $s --tag $tag > logs/mac-$m-$s.log 2>&1
    log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%|tg@512=[0-9.]+tok/s' logs/mac-$m-$s.log | tail -1))"
  done
}
smoke() {
  uv run aibench -c bench-mac.yaml run -m $1 -s humaneval-quick -n 2 --no-dashboard > logs/mac-$1-smoke.log 2>&1 \
    && ! grep -q -E "✗|failed to load|exited with|Error" logs/mac-$1-smoke.log
}
log "queue ds4-exp start"
until grep -q 'dspark exit' $DL; do sleep 30; done
grep -q 'dspark exit 0' $DL || { log "DSpark download failed"; }

run ds4-q4 speed-prose-eos speed-code-eos speed-concurrent-eos
run ds4-q4-single speed-prose-eos speed-code-eos
for m in ds4-q4-dspark ds4-q4-dspark-exact; do
  if smoke $m; then log "$m smoke ok"; run $m speed-prose-eos speed-code-eos
  else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi
done
run ds4-q4-dspark humaneval-quick

log "waiting for the MXFP4 download"
until grep -q 'mxfp4 exit' $DL; do sleep 60; done
if grep -q 'mxfp4 exit 0' $DL; then
  m=ds4-mxfp4
  if smoke $m; then log "$m smoke ok"; run $m speed-prose-eos speed-code-eos speed-quick-eos speed-concurrent-eos livecodebench-64k terminal-x3
  else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi
else log "MXFP4 download failed"; fi
log "queue ds4-exp done"
