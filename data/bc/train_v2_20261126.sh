#!/usr/bin/env bash
# 等标准 13 套 + 狂野放逐之刃的 BC 数据导出完成 → 训练（400k 行）→ 导出 JSON → 对账。
set -u
cd .
PY=.venv/Scripts/python.exe
LOG=data/bc/bc_v2_20261126.log
: > "$LOG"
echo "=== wait exports $(date '+%F %T')" >> "$LOG"
while ! grep -q "BC_MULTI" data/bc/std13_v2_export.log 2>/dev/null; do sleep 15; done
echo "=== std13 export ready $(date '+%F %T')" >> "$LOG"
while ! grep -q "=== export done" data/bc/wild_v2_20261126/export.log 2>/dev/null; do sleep 15; done
echo "=== wild export ready $(date '+%F %T')" >> "$LOG"

$PY tools/train_bc.py \
  --data "data/bc/std13_v2_20261126/*.jsonl.gz,data/bc/wild_v2_20261126/*.jsonl.gz" \
  --max-rows 400000 --max-per-shard 600,1200 --epochs 16 --batch 256 --lr 1e-3 --lr-sched cos \
  --device cuda --out data/bc/bc_model_v2_20261126.pt >> "$LOG" 2>&1
rc=$?
echo "=== train rc=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then exit $rc; fi

$PY tools/export_bc_weights.py \
  --ckpt data/bc/bc_model_v2_20261126.pt \
  --out data/policy_bc/model_bc_v2_20261126.json >> "$LOG" 2>&1
echo "=== export rc=$? $(date '+%F %T')" >> "$LOG"

$PY tools/check_bc_weights.py \
  --ckpt data/bc/bc_model_v2_20261126.pt \
  --json data/policy_bc/model_bc_v2_20261126.json \
  --data "data/bc/std13_v2_20261126/*.jsonl.gz,data/bc/wild_v2_20261126/*.jsonl.gz" \
  --samples 24 --out data/bc/_infer_sample_v2.json >> "$LOG" 2>&1
echo "=== check rc=$? $(date '+%F %T')" >> "$LOG"
echo "BC_V2_TRAIN_DONE $(date '+%F %T')" >> "$LOG"