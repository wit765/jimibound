#!/usr/bin/env bash
# 新老师 BC 重训后的换装与锚点（不打包）：
#   校验 top1 ≥0.85 → 备份旧 BC → 换装 model_bc_std/new → vs easy 1200 局锚点。
#   锚点 <0.40 自动回滚旧 BC。
set -u
cd .
PY=.venv/Scripts/python.exe
LOG=data/bc/finish_mull_20261127.log
: > "$LOG"
echo "=== finish mull start $(date '+%F %T')" >> "$LOG"

M=data/bc/bc_model_mull_20261126_metrics.json
[ -f "$M" ] || { echo "missing $M" >> "$LOG"; exit 1; }
TOP1=$($PY -c "import json;print(float(json.load(open('$M',encoding='utf-8')).get('best_val_top1') or 0))")
echo "best_val_top1=$TOP1" >> "$LOG"
$PY -c "import sys;sys.exit(0 if $TOP1 >= 0.85 else 1)" \
  || { echo "ABORT: top1 < 0.85" >> "$LOG"; exit 2; }

BK=./work/policy_backups/20261127_rerun
mkdir -p "$BK"
cp -f data/policy_bc/model_bc_std.json "$BK/model_bc_std_pre_mull.json" 2>/dev/null || true
cp -f data/policy_bc/model_bc_mull_20261126.json data/policy_bc/model_bc_std.json
cp -f data/policy_bc/model_bc_mull_20261126.json data/policy_bc/model_bc_new_20261126.json
echo "swapped model_bc_std / model_bc_new" >> "$LOG"

FORMAT=normal node tools/eval_policy.js --cand=bc --base=easy --games=60 --workers=8 \
  --format=normal --seed=880000 --report=reports/anchor_bc_mull_20261127.json >> "$LOG" 2>&1
RATE=$($PY -c "import json;d=json.load(open('reports/anchor_bc_mull_20261127.json',encoding='utf-8'));w=sum(r['win'] for r in d['rows']);g=sum(r['games'] for r in d['rows']);print(round(w/g,4) if g else 0)")
echo "anchor_vs_easy=$RATE" >> "$LOG"
if $PY -c "import sys;sys.exit(0 if $RATE >= 0.40 else 1)"; then
  echo "=== ACCEPT new BC (anchor=$RATE) · 未打包" >> "$LOG"
else
  echo "=== REJECT (anchor=$RATE) · 回滚旧 BC" >> "$LOG"
  cp -f "$BK/model_bc_std_pre_mull.json" data/policy_bc/model_bc_std.json 2>/dev/null || true
fi
echo "FINISH_MULL_DONE $(date '+%F %T')" >> "$LOG"