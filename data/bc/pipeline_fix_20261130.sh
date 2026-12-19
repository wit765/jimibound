#!/usr/bin/env bash
# 2026-11-30 新老师 BC 重导 + 长训（1.05M 行 / 36 epoch）+ 锚点。
# 老师规则变化：权能顺序、战斗开环翻待命、小 buff 反制、装配宿主、Lillia 0 分覆盖。
# 不换装 model_bc_std；只产出 checkpoint + JSON + 锚点报告，人工/后续脚本决定。
set -u
cd .
PY=.venv/Scripts/python.exe
STD=data/bc/std13_fix_20261130
WILD=data/bc/wild_fix_20261130
LOG=data/bc/bc_fix_20261130_pipeline.log

mkdir -p "$STD" "$WILD"
: > "$LOG"
echo "=== pipeline start $(date '+%F %T')" >> "$LOG"

# 1) 标准 13 套 × 120 局/对位（18,720 局，约 2.06M 行）
echo "=== std export start $(date '+%F %T')" >> "$LOG"
STD13=1 STRENGTH=easy FORMAT=normal PENDING=1 GAMES_PER_PAIR=120 SHARDS=4 \
  WORKERS=8 SEED=20261121 OUTDIR="$STD" \
  node tools/export_bc_multi.js > data/bc/std13_fix_20261130_export.log 2>&1
rc=$?
echo "STD_EXPORT_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "STD EXPORT FAILED" >> "$LOG"; exit 1; fi

# 2) 狂野放逐之刃（双向 vs 狂野 8 套）
echo "=== wild export start $(date '+%F %T')" >> "$LOG"
WILD_OUT="$WILD" bash data/bc/reexport_wild_v2_20261126.sh \
  >> data/bc/wild_fix_20261130_export.log 2>&1
rc=$?
echo "WILD_EXPORT_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "WILD EXPORT FAILED" >> "$LOG"; exit 1; fi

# 3) 长训：1.05M 行 / 36 epoch，best val top1 存盘
echo "=== train start $(date '+%F %T')" >> "$LOG"
$PY tools/train_bc.py \
  --data "$STD/*.jsonl.gz,$WILD/*.jsonl.gz" \
  --max-rows 0 --max-per-shard 1600,3000 --epochs 36 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out data/bc/bc_model_fix_20261130.pt >> "$LOG" 2>&1
rc=$?
echo "TRAIN_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -ne 0 ]; then echo "TRAIN FAILED" >> "$LOG"; exit 1; fi

# 4) 导出 GDScript 权重 + 对账
$PY tools/export_bc_weights.py --ckpt data/bc/bc_model_fix_20261130.pt \
  --out data/policy_bc/model_bc_fix_20261130.json >> "$LOG" 2>&1
echo "EXPORT_WEIGHTS_EXIT=$? $(date '+%F %T')" >> "$LOG"
$PY tools/check_bc_weights.py --ckpt data/bc/bc_model_fix_20261130.pt \
  --json data/policy_bc/model_bc_fix_20261130.json \
  --data "$STD/*.jsonl.gz,$WILD/*.jsonl.gz" \
  --samples 24 --out data/bc/_infer_sample_fix_20261130.json >> "$LOG" 2>&1
echo "CHECK_WEIGHTS_EXIT=$? $(date '+%F %T')" >> "$LOG"

# 5) 固定锚点：不换装，BC_POLICY 指向新 JSON
echo "=== anchor eval start $(date '+%F %T')" >> "$LOG"
BC_POLICY=res://data/policy_bc/model_bc_fix_20261130.json FORMAT=normal \
  node tools/eval_policy.js --cand=bc --base=easy --games=60 --workers=8 \
  --format=normal --seed=880000 --report=reports/anchor_bc_fix_20261130.json \
  >> "$LOG" 2>&1
rc=$?
echo "ANCHOR_EXIT=$rc $(date '+%F %T')" >> "$LOG"
if [ $rc -eq 0 ] && [ -f reports/anchor_bc_fix_20261130.json ]; then
  $PY -c "import json;d=json.load(open('reports/anchor_bc_fix_20261130.json',encoding='utf-8'));w=sum(r['win'] for r in d['rows']);g=sum(r['games'] for r in d['rows']);print('ANCHOR_VS_EASY=%.4f (%d/%d)'%(w/g,w,g))" >> "$LOG"
fi
echo "=== pipeline done $(date '+%F %T')" >> "$LOG"
echo "PIPELINE_DONE" >> "$LOG"