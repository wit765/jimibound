#!/usr/bin/env bash
# 等新卡组 BC 数据导出完成后：训练 → 导出 JSON → 三方对账。
set -u
cd .
PY=.venv/Scripts/python.exe
LOG=data/bc/bc_new_20261126.log
: > "$LOG"
while ! grep -q "export done" data/bc/new_std_20261126/export.log 2>/dev/null; do sleep 10; done
echo "=== export ready $(date '+%F %T')" >> "$LOG"
$PY tools/train_bc.py \
  --data "data/bc/new_std_20261126/*.jsonl.gz,data/bc/new_wild_20261126/*.jsonl.gz" \
  --max-rows 500000 --epochs 12 --batch 256 --lr 1e-3 --lr-sched cos \
  --device cuda --out data/bc/bc_model_new_20261126.pt >> "$LOG" 2>&1
rc=$?
echo "=== train rc=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then exit $rc; fi
$PY tools/export_bc_weights.py \
  --ckpt data/bc/bc_model_new_20261126.pt \
  --out data/policy_bc/model_bc_new_20261126.json >> "$LOG" 2>&1
echo "=== export rc=$? $(date '+%F %T')" >> "$LOG"
$PY tools/check_bc_weights.py \
  --ckpt data/bc/bc_model_new_20261126.pt \
  --json data/policy_bc/model_bc_new_20261126.json \
  --data "data/bc/new_*_20261126/*.jsonl.gz" --samples 24 \
  --out data/bc/_infer_sample_new.json >> "$LOG" 2>&1
echo "=== check rc=$? $(date '+%F %T')" >> "$LOG"
echo "BC_NEW_TRAIN_DONE $(date '+%F %T')" >> "$LOG"
