#!/usr/bin/env bash
# 铁铠冥魂（导入 · 铁铠冥魂）BC 重采/重训（2026-12-08）。
#
# 触发原因：铁男专法「轮回绝境」（rad-144-167）补上两段真实选择窗口。
# 旧 BC 数据里这张牌是自动取 e2[0]/a2[0]，没有 pending 决策；
# 动作空间变了 → 旧 BC 模型不能继续代表「强化」档，必须用新窗口重采。
#
#   bash data/bc/run_bc_morde_20261208.sh
set -u
cd .

PY=.venv/Scripts/python.exe
GODOT="godot"
A='导入 · 铁铠冥魂'
OUTDIR=data/bc/std_morde_20261208b
CKPT=data/bc/bc_model_morde_20261208.pt
JSON=data/policy_bc/model_bc_std_morde_20261208.json
LOGNAME=bc_morde_20261208_pipeline.log

mkdir -p "$OUTDIR"
: > "$LOGNAME"
echo "=== morde BC pipeline start $(date '+%F %T')" >> "$LOGNAME"

OPPS=('腕豪' '虚空遁地兽' '沙漠死神' '标准 · 皎月女神' '山隐之焰' '标准 · 无极剑圣')
for i in "${!OPPS[@]}"; do
  n=$((i + 1))
  seed=$((20261208 + i * 1000))
  "$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
    --a="$A" --b="${OPPS[$i]}" --games=200 --seed="$seed" \
    --out="res://$OUTDIR/morde_$n.jsonl" --gzip=1 --pending=1 \
    --format=normal --strength=easy --move-noise=0 \
    > "$OUTDIR/export_${n}_${OPPS[$i]}.log" 2>&1 &
  echo "export $n ${OPPS[$i]} pid=$!" >> "$LOGNAME"
done
wait
echo "=== exports done $(date '+%F %T')" >> "$LOGNAME"

for f in "$OUTDIR"/*.jsonl.gz; do
  [ -f "$f" ] || { echo "missing shard" >> "$LOGNAME"; exit 1; }
done

"$PY" tools/train_bc.py \
  --data "$OUTDIR/*.jsonl.gz" \
  --max-rows 120000 --epochs 12 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out "$CKPT" >> "$LOGNAME" 2>&1
rc=$?
echo "TRAIN_EXIT=$rc $(date '+%F %T')" >> "$LOGNAME"
[ $rc -eq 0 ] || exit 1

"$PY" tools/export_bc_weights.py --ckpt "$CKPT" --out "$JSON" >> "$LOGNAME" 2>&1
echo "EXPORT_WEIGHTS_EXIT=$?" >> "$LOGNAME"

"$PY" tools/register_deck_model.py --format normal \
  --signature a77af764a5e54d42 --kind bc --path "res://$JSON" \
  --legend rad-170-167 --label "$A" >> "$LOGNAME" 2>&1
echo "REGISTER_EXIT=$?" >> "$LOGNAME"
echo "=== morde BC pipeline end $(date '+%F %T')" >> "$LOGNAME"