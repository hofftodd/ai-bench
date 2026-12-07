#!/bin/zsh
# Qwen4-35B-A3B on the Mac (2026-12-04): Unsloth's UD-Q8_K_XL on llama.cpp master with the MTP draft, then
# mlx-community's oQ8e-mtp on oMLX 0.8.5 with MTP. Waits for each download (~/models/qwen4-35b-a3b/setup.log).
cd "${0:A:h}/.."
SL=~/models/qwen4-35b-a3b/setup.log
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
run() {   # model suite...
  local m=$1; shift
  for s in "$@"; do
    tag=mac; [[ $s == *64k ]] && tag=mac-64k
    log "start $m $s"
    uv run aibench -c bench-mac.yaml run -m $m -s $s --tag $tag > logs/mac-$m-$s.log 2>&1
    log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%|tg@[0-9k]+=[0-9.]+tok/s' logs/mac-$m-$s.log | tail -1))"
  done
}
smoke() {
  uv run aibench -c bench-mac.yaml run -m $1 -s humaneval-quick -n 2 --no-dashboard > logs/mac-$1-smoke.log 2>&1 \
    && ! grep -q -E "✗|failed to load|exited with|Error" logs/mac-$1-smoke.log
}
SUITES=(speed-quick-eos speed-code-eos speed-concurrent-eos terminal-x3 livecodebench-64k)
log "queue qwen4 start"
N0=${N0:-$(wc -l < $SL)}   # earlier lines are from a failed first try (N0=0 to rerun after the downloads)
new() { tail -n +$((N0 + 1)) $SL; }
for pair in "download exit:qwen4-35b-a3b-q8kxl" "oq8e download exit:omlx085-qwen4-35b-a3b-oq8e-mtp"; do
  key=${pair%%:*}; m=${pair#*:}
  until new | grep -q -E "^.{20}($key|${key% exit} FAILED)"; do sleep 60; done
  if ! new | grep -q "^.\{20\}$key 0"; then log "$m download failed"; continue; fi
  if smoke $m; then log "$m smoke ok"; run $m $SUITES
  else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi
done
log "queue qwen4 done"
