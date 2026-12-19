#!/usr/bin/env bash
# 2026-12-03 螳螂策略 + 引擎修复后的 BC 重导/重训/锚点。
# 老师新增：卡兹克基地走位对「敌方落单」加权；传奇增益优先给战场/交战中单位。
set -u
cd .
PY=.venv/Scripts/python.exe
GODOT="godot"
STD=data/bc/std_khazix_20261203
CKPT=data/bc/bc_model_khazix_20261203.pt
JSON=data/policy_bc/model_bc_std_khazix_20261203.json
LOG=data/bc/bc_khazix_20261203_pipeline.log

mkdir -p "$STD"
: > "$LOG"
echo "=== pipeline start $(date '+%F %T')" >> "$LOG"

echo "=== std17 export start $(date '+%F %T')" >> "$LOG"
STD17=1 STRENGTH=easy FORMAT=normal PENDING=1 GAMES_PER_PAIR=80 SHARDS=4 \
  WORKERS=8 SEED=20261203 OUTDIR="$STD" \
  node tools/export_bc_multi.js > data/bc/std_khazix_20261203_export.log 2>&1
rc=$?
echo "STD17_EXPORT_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "STD17 EXPORT FAILED" >> "$LOG"; exit 1; fi


echo "=== train start $(date '+%F %T')" >> "$LOG"
$PY tools/train_bc.py \
  --data "$STD/*.jsonl.gz" \
  --max-rows 1250000 --max-per-shard 1100,3000 --epochs 36 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out "$CKPT" >> "$LOG" 2>&1
rc=$?
echo "TRAIN_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "TRAIN FAILED" >> "$LOG"; exit 1; fi

echo "=== export weights $(date '+%F %T')" >> "$LOG"
$PY tools/export_bc_weights.py --ckpt "$CKPT" --out "$JSON" >> "$LOG" 2>&1
echo "EXPORT_WEIGHTS_EXIT=$? $(date '+%F %T')" >> "$LOG"
$PY tools/check_bc_weights.py --ckpt "$CKPT" --json "$JSON" \
  --data "$STD/*.jsonl.gz" \
  --samples 24 --out data/bc/_infer_sample_khazix_20261203.json >> "$LOG" 2>&1
echo "CHECK_WEIGHTS_EXIT=$? $(date '+%F %T')" >> "$LOG"

echo "=== anchor eval start $(date '+%F %T')" >> "$LOG"
BC_POLICY=res://$JSON FORMAT=normal \
  node tools/eval_policy.js --cand=bc --base=easy --games=60 --workers=8 \
  --format=normal --seed=880000 --report=reports/anchor_bc_khazix_20261203.json \
  >> "$LOG" 2>&1
rc=$?
echo "ANCHOR_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -eq 0 ] && [ -f reports/anchor_bc_khazix_20261203.json ]; then
  $PY -c "import json;d=json.load(open('reports/anchor_bc_khazix_20261203.json',encoding='utf-8'));w=sum(r['win'] for r in d['rows']);g=sum(r['games'] for r in d['rows']);print('ANCHOR_VS_EASY=%.4f (%d/%d)'%(w/g,w,g))" >> "$LOG"
fi
echo "=== pipeline done $(date '+%F %T')" >> "$LOG"
echo "PIPELINE_DONE" >> "$LOG"