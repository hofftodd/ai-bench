#!/bin/bash
# 2026-12-04 evening, after stopping the first Qwen4 tbench2 run (its agent requests hit the OpenAI client`s 600 s
# timeout): Qwen4 tbench2 again with request_timeout 3600, the Qwen4 LCB-64k retry (the first run lost 18 of 30
# samples to a libamdhip64 segfault), then thinkingcap-qwen3.8-27b on tbench2 as a baseline.
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"   # a detached shell lacks it
log() { echo "$(date "+%F %T") $*" >> logs/r9700-queue.log; }
sleep 5
run() {   # model suite [log-suffix]
  log "start $1 $2"
  uv run aibench run -m $1 -s $2 > logs/r9700-$1-$2$3.log 2>&1
  log "$1 $2 exit $? ($(grep -a -o -E "(pass@1|pass)=[0-9.]+%" logs/r9700-$1-$2$3.log | tail -1))"
}
run qwen4-35b-a3b tbench2 -rerun
run qwen4-35b-a3b livecodebench-64k -retry
run thinkingcap-qwen3.8-27b tbench2
log "evening queue done"
