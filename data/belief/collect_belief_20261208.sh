#!/usr/bin/env bash
# Stage 3 信念数据采集（2026-12-08）：公共信息 → 对手真实手牌标签。
#
# 用 BC 导出器的 --belief=1 跑固定对位；每行额外写 opp_hand（仅训练标签，
# 不进模型输入），供 tools/train_belief.py 训练多标签手牌预测。
#
#   bash data/belief/collect_belief_20261208.sh
set -u
cd .
GODOT="godot"
A='导入 · 铁铠冥魂'
OUT=data/belief/shards_20261208
mkdir -p "$OUT"

OPPS=('腕豪' '虚空遁地兽' '沙漠死神' '标准 · 皎月女神' '山隐之焰' '标准 · 无极剑圣')
for i in "${!OPPS[@]}"; do
  n=$((i + 1))
  seed=$((20261208 + i * 1000))
  "$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
    --a="$A" --b="${OPPS[$i]}" --games=100 --seed="$seed" \
    --out="res://$OUT/shard_$n.jsonl" --gzip=1 --pending=1 --belief=1 \
    --format=normal --strength=easy --move-noise=0 \
    > "$OUT/export_${n}.log" 2>&1 &
done
wait
echo "belief shards done"
.venv/Scripts/python.exe tools/train_belief.py \
  --data "$OUT/*.jsonl.gz" --max-rows 200000 --epochs 8 --batch 256 \
  --device cuda --out data/belief/belief_model_20261208.pt \
  > data/belief/train_belief_20261208.log 2>&1
echo "belief train rc=$?"