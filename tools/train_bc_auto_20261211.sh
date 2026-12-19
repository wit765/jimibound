#!/usr/bin/env bash
# 2026-12-11 修后 BC 重训（一次性的固定配方；可在冻结树里直接跑）。
# 数据：data/bc/std17_auto_20261211（17 套 × 272 对位 × 80 局，修后老师）。
set -u
cd "$(dirname "$0")/.."

OUT="${OUT:-data/bc/bc_model_auto_20261211.pt}"
JSON="${JSON:-data/policy_bc/model_bc_std_auto_20261211.json}"
DATA="${DATA:-data/bc/std17_auto_20261211/*.jsonl.gz}"

.venv/Scripts/python.exe tools/train_bc.py \
  --data "$DATA" \
  --max-rows 760000 --max-per-shard 700 --shuffle-files \
  --epochs 36 --batch 1024 --lr 1e-3 --lr-sched cos \
  --state-dim 384 --board-dim 384 --score-hidden 192 \
  --device cuda --out "$OUT"

rc=$?
if [ "$rc" -ne 0 ]; then
  echo "BC_TRAIN_FAILED rc=$rc" >&2
  exit "$rc"
fi

.venv/Scripts/python.exe tools/export_bc_weights.py \
  --ckpt "$OUT" --out "$JSON" --belief-features 0
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "BC_EXPORT_FAILED rc=$rc" >&2
  exit "$rc"
fi

COUT="$(.venv/Scripts/python.exe tools/check_bc_weights.py \
  --ckpt "$OUT" --json "$JSON" --data "$DATA" --samples 16 2>&1)"
printf '%s\n' "$COUT"
if ! printf '%s\n' "$COUT" | grep -q "mismatch=0"; then
  echo "BC_CHECK_MISMATCH" >&2
  exit 4
fi
echo "BC_AUTO_DONE out=$OUT json=$JSON"