#!/usr/bin/env bash
# 2026-11-30 最终版 BC 重导（标准 17 套，含新版皎月）+ 长训 + 锚点。
# 卡效修复后使用新目录，避免复用被中断的旧分片。
set -u
cd .
PY=.venv/Scripts/python.exe
STD=data/bc/std17c_fix_20261130
WILD=data/bc/wild_fixc_20261130
LOG=data/bc/bc_fix17c_20261130_pipeline.log

mkdir -p "$STD" "$WILD"
: > "$LOG"
echo "=== pipeline start $(date '+%F %T')" >> "$LOG"

echo "=== std17 export start $(date '+%F %T')" >> "$LOG"
STD17=1 STRENGTH=easy FORMAT=normal PENDING=1 GAMES_PER_PAIR=80 SHARDS=4 \
  WORKERS=8 SEED=20261130 OUTDIR="$STD" \
  node tools/export_bc_multi.js > data/bc/std17c_fix_20261130_export.log 2>&1
rc=$?
echo "STD17_EXPORT_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "STD17 EXPORT FAILED" >> "$LOG"; exit 1; fi

echo "=== wild export start $(date '+%F %T')" >> "$LOG"
WILD_OUT="$WILD" bash data/bc/reexport_wild_v2_20261126.sh \
  >> data/bc/wild_fixc_20261130_export.log 2>&1
rc=$?
echo "WILD_EXPORT_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "WILD EXPORT FAILED" >> "$LOG"; exit 1; fi

echo "=== train start $(date '+%F %T')" >> "$LOG"
$PY tools/train_bc.py \
  --data "$STD/*.jsonl.gz,$WILD/*.jsonl.gz" \
  --max-rows 1250000 --max-per-shard 1100,3000 --epochs 36 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out data/bc/bc_model_fix17c_20261130.pt >> "$LOG" 2>&1
rc=$?
echo "TRAIN_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "TRAIN FAILED" >> "$LOG"; exit 1; fi

$PY tools/export_bc_weights.py --ckpt data/bc/bc_model_fix17c_20261130.pt \
  --out data/policy_bc/model_bc_fix17c_20261130.json >> "$LOG" 2>&1
echo "EXPORT_WEIGHTS_EXIT=$? $(date '+%F %T')" >> "$LOG"
$PY tools/check_bc_weights.py --ckpt data/bc/bc_model_fix17c_20261130.pt \
  --json data/policy_bc/model_bc_fix17c_20261130.json \
  --data "$STD/*.jsonl.gz,$WILD/*.jsonl.gz" \
  --samples 24 --out data/bc/_infer_sample_fix17c_20261130.json >> "$LOG" 2>&1
echo "CHECK_WEIGHTS_EXIT=$? $(date '+%F %T')" >> "$LOG"

echo "=== anchor eval start $(date '+%F %T')" >> "$LOG"
BC_POLICY=res://data/policy_bc/model_bc_fix17c_20261130.json FORMAT=normal \
  node tools/eval_policy.js --cand=bc --base=easy --games=60 --workers=8 \
  --format=normal --seed=880000 --report=reports/anchor_bc_fix17c_20261130.json \
  >> "$LOG" 2>&1
rc=$?
echo "ANCHOR_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -eq 0 ] && [ -f reports/anchor_bc_fix17c_20261130.json ]; then
  $PY -c "import json;d=json.load(open('reports/anchor_bc_fix17c_20261130.json',encoding='utf-8'));w=sum(r['win'] for r in d['rows']);g=sum(r['games'] for r in d['rows']);print('ANCHOR_VS_EASY=%.4f (%d/%d)'%(w/g,w,g))" >> "$LOG"
fi
echo "=== pipeline done $(date '+%F %T')" >> "$LOG"
echo "PIPELINE_DONE" >> "$LOG"