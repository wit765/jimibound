#!/usr/bin/env bash
# 2026-12-04 更大一版 BC（6 点前收工）：复用 rerun2 的 std-only 数据集，
# 用 150 万行（上一版只取了 120 万）+ 48 epochs 重训；不重新导出。
# 只产出候选，不自动换装。
set -u
cd .
PY=.venv/Scripts/python.exe
TAG=big_20261204
STD=data/bc/std_rerun2_20261204
CKPT=data/bc/bc_model_$TAG.pt
BCJSON=data/policy_bc/model_bc_std_$TAG.json
PLOG=data/bc/bc_${TAG}_pipeline.log
: > "$PLOG"
say() { echo "[$(date '+%F %T')] $*" >> "$PLOG"; }
say "=== big BC start pid=$$ (rows=1.5M, epochs=48)"

say "=== bc train start"
$PY tools/train_bc.py \
  --data "$STD/*.jsonl.gz" \
  --max-rows 1500000 --max-per-shard 0 --epochs 48 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out "$CKPT" >> "$PLOG" 2>&1
rc=$?
say "TRAIN_EXIT=$rc"
if [ "$rc" -ne 0 ]; then say "=== ABORT train"; exit 1; fi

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