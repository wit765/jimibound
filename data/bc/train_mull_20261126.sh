#!/usr/bin/env bash
# 等新调度数据导出完成 → 重训 BC（400k / 16 epoch）→ 导出 JSON → 对账。
set -u
cd .
PY=.venv/Scripts/python.exe
LOG=data/bc/bc_mull_20261126.log
: > "$LOG"
while ! grep -q "BC_MULTI" data/bc/std13_mull_export.log 2>/dev/null; do sleep 15; done
while ! grep -q "=== export done" data/bc/wild_mull_20261126/export.log 2>/dev/null; do sleep 15; done
echo "=== exports ready $(date '+%F %T')" >> "$LOG"
$PY tools/train_bc.py \
  --data "data/bc/std13_mull_20261126/*.jsonl.gz,data/bc/wild_mull_20261126/*.jsonl.gz" \
  --max-rows 400000 --max-per-shard 600,1200 --epochs 16 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out data/bc/bc_model_mull_20261126.pt >> "$LOG" 2>&1
rc=$?
echo "TRAIN_EXIT=$rc $(date '+%F %T')" >> "$LOG"
[ $rc -eq 0 ] || exit $rc
$PY tools/export_bc_weights.py --ckpt data/bc/bc_model_mull_20261126.pt \
  --out data/policy_bc/model_bc_mull_20261126.json >> "$LOG" 2>&1
$PY tools/check_bc_weights.py --ckpt data/bc/bc_model_mull_20261126.pt \
  --json data/policy_bc/model_bc_mull_20261126.json \
  --data "data/bc/std13_mull_20261126/*.jsonl.gz,data/bc/wild_mull_20261126/*.jsonl.gz" \
  --samples 24 --out data/bc/_infer_sample_mull.json >> "$LOG" 2>&1
echo "MULL_TRAIN_DONE $(date '+%F %T')" >> "$LOG"