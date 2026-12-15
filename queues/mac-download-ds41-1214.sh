#!/bin/zsh
# DeepSeek V4.1 Flash 1214 (2026-12-14), mlx-community's oQ2.5e-mtp (343 GB), the same quant level as the 1017
# oQ2.5h-mtp we ran on Nov 20. Linked into ~/models/omlx-085 (oMLX 0.8.5, aibench only, not ai-swap) together
# with the 1017 build, for queues/vacation-mac.sh step 8. Run it before leaving: the 1017 download (342 GB) took
# 51 minutes on Nov 19.
cd "${0:A:h}/.."   # the ai-bench checkout this script is in
mkdir -p logs ~/models/omlx-085
R=mlx-community/DeepSeek-V4.1-Flash-1214-oQ2.5e-mtp
D=~/models/deepseek-v4.1-flash/1214-oQ2.5e-mtp
OLD=~/models/deepseek-v4.1-flash/oQ2.5h-mtp
log() { echo "$(date '+%F %T') $*" >> logs/mac-queue.log; }
log "start download $R"
if uvx --from huggingface_hub hf download $R --local-dir $D > logs/mac-download-ds41-1214.log 2>&1; then
  log "download $R done ($(du -sh $D | cut -f1))"
  ln -sfn $D ~/models/omlx-085/deepseek-v4.1-flash-1214-oq25e
else
  log "download $R FAILED"
fi
if [[ -d $OLD ]]; then ln -sfn $OLD ~/models/omlx-085/deepseek-v4.1-flash-oq25h
else log "1017 oQ2.5h-mtp not found at $OLD"; fi
ls -l ~/models/omlx-085 | grep deepseek
