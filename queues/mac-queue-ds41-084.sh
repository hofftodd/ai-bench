#!/bin/zsh
# DeepSeek V4.1 Flash on oMLX 0.8.4 (2026-11-28): MTP off vs on vs on + INT8 prefill, then a first-token probe
# (same 8k prompt twice, then a new one; SSD prompt cache on and off). Each model runs alone under the reservation.
cd "${0:A:h}/.."
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
run() {   # model suite...
  local m=$1; shift
  for s in "$@"; do
    log "start $m $s"
    uv run aibench -c bench-mac.yaml run -m $m -s $s --tag mac > logs/mac-$m-$s.log 2>&1
    log "$m $s exit $? ($(grep -a -o -E '(pass@1|pass)=[0-9.]+%|tg@512=[0-9.]+tok/s' logs/mac-$m-$s.log | tail -1))"
  done
}
smoke() {
  uv run aibench -c bench-mac.yaml run -m $1 -s humaneval-quick -n 2 --no-dashboard > logs/mac-$1-smoke.log 2>&1 \
    && ! grep -q -E "✗|failed to load|exited with|Error" logs/mac-$1-smoke.log
}
setting() {
  python3 - "$@" <<'PY'
import json, sys, os
p = os.path.expanduser("~/.omlx/model_settings.json")
d = json.load(open(p)); m = d["models"].setdefault(sys.argv[1], {})
for kv in sys.argv[2:]:
    k, v = kv.split("="); m[k] = json.loads(v)
json.dump(d, open(p, "w"), indent=2)
PY
}
log "queue ds41-084 start"
setting deepseek-v4.1-flash-oq25h deepseek_v41_engram_ssd_offload=true mtp_enabled=false
setting deepseek-v4.1-flash-oq25h-mtp deepseek_v41_engram_ssd_offload=true mtp_enabled=true
setting deepseek-v4.1-flash-oq25h-mtp-a8 deepseek_v41_engram_ssd_offload=true mtp_enabled=true a8_prefill_enabled=true

for m in omlx084-deepseek-v4.1-flash-mtp omlx084-deepseek-v4.1-flash; do
  if smoke $m; then log "$m smoke ok"; run $m speed-quick-eos speed-concurrent-eos
  else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi
done
m=omlx084-deepseek-v4.1-flash-mtp-a8
if smoke $m; then log "$m smoke ok"; run $m speed-quick-eos
else log "$m smoke FAILED (see logs/mac-$m-smoke.log)"; fi

# First-token probe on the MTP model, oMLX 0.8.4 started by hand on its own port.
probe() {   # label extra-args...
  local label=$1; shift
  ~/src/omlx-0.8.4/.venv/bin/omlx serve --model-dir ~/models/omlx --host 127.0.0.1 --port 8012 --headless \
    --memory-guard aggressive --paged-ssd-cache-dir ~/.omlx/cache/probe-084 --paged-ssd-cache-max-size 50GB "$@" \
    > logs/mac-ds41-084-probe-$label-server.log 2>&1 &
  local pid=$!
  until curl -sf localhost:8012/v1/models >/dev/null; do sleep 5; kill -0 $pid 2>/dev/null || return 1; done
  python3 scripts/ttft_probe.py http://127.0.0.1:8012/v1 deepseek-v4.1-flash-oq25h-mtp $label >> logs/mac-ds41-084-probe.log 2>&1
  kill $pid; wait $pid 2>/dev/null
}
log "start ttft probe"
rm -rf ~/.omlx/cache/probe-084
uv run python scripts/reserved.py "V4.1 first-token probe" -- zsh -c "$(typeset -f probe); probe ssd-cache; probe no-cache --no-cache"
log "ttft probe exit $?"
log "queue ds41-084 done"
