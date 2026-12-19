#!/usr/bin/env bash
# BC 训练完成后全自动收尾：指标校验 → 换装/登记 → 锚点 → 打包。
set -u
cd .
PY=.venv/Scripts/python.exe
LOG=data/bc/finish_v2_20261126.log
: > "$LOG"
echo "=== finish start $(date '+%F %T')" >> "$LOG"

M=data/bc/bc_model_v2_20261126_metrics.json
[ -f "$M" ] || { echo "missing metrics $M" >> "$LOG"; exit 1; }
TOP1=$($PY -c "import json;print(float(json.load(open('$M',encoding='utf-8')).get('best_val_top1') or 0))")
echo "best_val_top1=$TOP1" >> "$LOG"
$PY -c "import sys;sys.exit(0 if $TOP1 >= 0.85 else 1)" \
  || { echo "ABORT: top1 < 0.85" >> "$LOG"; exit 2; }

$PY data/bc/register_v2_20261126.py --apply >> "$LOG" 2>&1 || { echo "register failed" >> "$LOG"; exit 3; }
cp data/policy_bc/model_bc_v2_20261126.json data/policy_bc/model_bc_new_20261126.json
echo "copied preset model" >> "$LOG"

FORMAT=normal node tools/eval_policy.js --cand=bc --base=easy --games=60 --workers=8 \
  --format=normal --seed=880000 --report=reports/anchor_bc_v2_20261126.json >> "$LOG" 2>&1
RATE=$($PY -c "import json;d=json.load(open('reports/anchor_bc_v2_20261126.json',encoding='utf-8'));w=sum(r['win'] for r in d['rows']);g=sum(r['games'] for r in d['rows']);print(round(w/g,4) if g else 0)")
echo "anchor_vs_easy=$RATE" >> "$LOG"
$PY -c "import sys;sys.exit(0 if $RATE >= 0.40 else 1)" \
  || { echo "ABORT: anchor < 0.40, restoring old BC" >> "$LOG"
       cp data/policy_bc/_backup_bc_20261126/model_bc_std_1063.json data/policy_bc/model_bc_std.json
       exit 4; }

bash tools/build_android.sh >> "$LOG" 2>&1
rc=$?
echo "=== FINISH_DONE rc=$rc $(date '+%F %T')" >> "$LOG"
ls -lh build/*.apk >> "$LOG" 2>&1 || true
exit $rc