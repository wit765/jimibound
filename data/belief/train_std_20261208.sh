#!/usr/bin/env bash
# normal-only 信念模型：训练 → 导出运行时权重 → PyTorch/GDScript 对账 → 采样质量。
# 前置：data/belief/shards_std_20261208/ 已由 collect_belief_full_20261208.sh 采完。
set -u
cd .
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }
CKPT=data/belief/belief_set_std_20261208.pt

log "train belief std start"
.venv/Scripts/python.exe -u tools/train_belief_set.py \
  --data "data/belief/shards_std_20261208/*.jsonl.gz" \
  --max-rows 250000 --epochs 20 --batch 256 --device cuda \
  --out "$CKPT" > data/belief/train_belief_set_std_20261208.log 2>&1
log "train belief std done rc=$?"

if [ ! -f "$CKPT" ]; then
  log "std checkpoint missing; abort export"
  exit 1
fi

.venv/Scripts/python.exe tools/export_belief_weights.py --ckpt "$CKPT" \
  --bin data/belief/belief_set_runtime.bin --json data/belief/belief_set_runtime.json \
  | tee -a "$J"
SHARD="$(ls data/belief/shards_std_20261208/*.jsonl.gz | head -1)"
.venv/Scripts/python.exe tools/belief_parity.py --ckpt "$CKPT" --shard "$SHARD" \
  --rows 4 --out tests/fixtures/belief_parity.json | tee -a "$J"
log "sample eval start"
.venv/Scripts/python.exe tools/eval_belief_sample.py --ckpt "$CKPT" \
  --data "data/belief/shards_std_20261208/*.jsonl.gz" --rows 3000 \
  >> data/belief/eval_sample_std_20261208.log 2>&1
tail -20 data/belief/eval_sample_std_20261208.log | tee -a "$J"
log "belief std pipeline done"