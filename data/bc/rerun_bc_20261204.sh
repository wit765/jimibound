#!/usr/bin/env bash
# 2026-12-04 再次重跑 BC：用当前老师重新导出标准 17 套（wild 不参与 AI 训练），
# 重训 BC、导出权重并对账；只产出候选，不自动换装。
set -u
cd .
PY=.venv/Scripts/python.exe
TAG=rerun2_20261204
STD=data/bc/std_$TAG
CKPT=data/bc/bc_model_$TAG.pt
BCJSON=data/policy_bc/model_bc_std_$TAG.json
PLOG=data/bc/bc_${TAG}_pipeline.log
mkdir -p "$STD"
: > "$PLOG"
say() { echo "[$(date '+%F %T')] $*" >> "$PLOG"; }
say "=== BC rerun start pid=$$"

say "=== std17 export start"
STD17=1 STRENGTH=easy FORMAT=normal PENDING=1 GAMES_PER_PAIR=80 SHARDS=4 WORKERS=8 \
  SEED=20261205 OUTDIR="$STD" \
  node tools/export_bc_multi.js > "data/bc/std_${TAG}_export.log" 2>&1
rc=$?
say "STD17_EXPORT_EXIT=$rc"
if [ "$rc" -ne 0 ]; then say "=== ABORT std17 export"; exit 1; fi


say "=== bc train start"
$PY tools/train_bc.py \
  --data "$STD/*.jsonl.gz" \
  --max-rows 1250000 --max-per-shard 1100,3000 --epochs 36 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out "$CKPT" >> "$PLOG" 2>&1
rc=$?
say "TRAIN_EXIT=$rc"
if [ "$rc" -ne 0 ]; then say "=== ABORT bc train"; exit 1; fi

say "=== export bc weights"
$PY tools/export_bc_weights.py --ckpt "$CKPT" --out "$BCJSON" >> "$PLOG" 2>&1
say "EXPORT_BC_WEIGHTS_EXIT=$?"
$PY tools/check_bc_weights.py --ckpt "$CKPT" --json "$BCJSON" \
  --data "$STD/*.jsonl.gz" --samples 24 \
  --out "data/bc/_infer_sample_${TAG}.json" >> "$PLOG" 2>&1
say "CHECK_BC_WEIGHTS_EXIT=$?"

say "=== anchor eval start"
BC_POLICY="res://$BCJSON" FORMAT=normal \
  node tools/eval_policy.js --cand=bc --base=easy --games=60 --workers=8 \
  --format=normal --seed=880000 --report="reports/anchor_bc_${TAG}.json" \
  >> "$PLOG" 2>&1
rc=$?
say "ANCHOR_EXIT=$rc"
if [ "$rc" -eq 0 ] && [ -f "reports/anchor_bc_${TAG}.json" ]; then
  $PY -c "import json;d=json.load(open('reports/anchor_bc_${TAG}.json',encoding='utf-8'));w=sum(r['win'] for r in d['rows']);g=sum(r['games'] for r in d['rows']);print('ANCHOR_VS_EASY=%.4f (%d/%d)'%(w/g,w,g))" >> "$PLOG"
fi
say "=== PIPELINE_DONE candidate=$BCJSON"
echo "PIPELINE_DONE" >> "$PLOG"