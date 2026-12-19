#!/usr/bin/env bash
# 2026-12-04 起：wild 不参与任何 AI 训练；本脚本仅保留历史用途，不要接入新管线。
# 狂野放逐之刃 v2 老师重导（标准 13 套矩阵之外的野生卡组）。
set -u
cd .
GODOT="${GODOT:-godot}"
WILD="${WILD_OUT:-data/bc/wild_v2_20261126}"
mkdir -p "$WILD"
rm -f "$WILD"/*
LOG="$WILD/export.log"
echo "=== wild v2 BC export $(date '+%F %T')" > "$LOG"
cat > "$WILD/_export_manifest.json" <<EOF
{"kind":"wild","dir":"${WILD}","total_shards":16,"games_per_shard":60,"strength":"easy","format":"wild","pending":1,"started_at":$(date +%s)}
EOF

WILD8=("虚空之女" "腕豪" "无极剑圣" "诡术妖姬" "虚空遁地兽" "刀锋舞者" "沙漠死神" "虚空掠夺者")

run_pair() { # $1=a $2=b $3=index
  local out="res://${WILD}/p${3}.jsonl.gz"
  "$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
    --a="$1" --b="$2" --games=60 --seed=$((520000 + $3 * 37)) \
    --out="$out" --gzip=1 --pending=1 --format=wild --strength=easy \
    > "$WILD/p${3}.log" 2>&1
  echo "done p${3} [wild] $1 vs $2" >> "$LOG"
}

j=0
for b in "${WILD8[@]}"; do
  j=$((j+1)); run_pair "放逐之刃" "$b" "$j" &
  while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n; done
  j=$((j+1)); run_pair "$b" "放逐之刃" "$j" &
  while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n; done
done
wait
echo "=== export done $(date '+%F %T') wild=$(ls "$WILD"/*.jsonl.gz 2>/dev/null | wc -l)" >> "$LOG"