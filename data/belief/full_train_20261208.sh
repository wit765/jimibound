#!/usr/bin/env bash
# 夜间信念 v2：全卡组采集 + 训练。采集与 PPO 补训并行（3 个导出进程）。
# 训练完写 data/belief/belief_model_full_20261208.pt 与 .metrics.json。
set -u
cd .
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }

log "full belief collection start"
bash data/belief/collect_belief_full_20261208.sh \
  >> reports/belief_full_collect_20261208.log 2>&1
log "full belief collection done rc=$?"

log "train belief v2 start"
.venv/Scripts/python.exe tools/train_belief.py \
  --data "data/belief/shards_full_20261208/*.jsonl.gz" \
  --max-rows 150000 --epochs 10 --batch 256 --device cuda \
  --out data/belief/belief_model_full_20261208.pt \
  > data/belief/train_belief_full_20261208.log 2>&1
log "train belief v2 done rc=$?"