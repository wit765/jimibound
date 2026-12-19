#!/usr/bin/env bash
# 新卡组 v2 老师重导：标准 3 套（双向 vs 标准 10 + 彼此）+ 狂野放逐之刃（双向 vs 狂野 8）。
# 老师 = 默认档（2026-11-26 起为启发式 v2），观测 1071 维。
set -u
cd .
GODOT="${GODOT:-godot}"
STD=data/bc/new_v2_20261126
WILD=data/bc/wild_v2_20261126
mkdir -p "$STD" "$WILD"
rm -f "$STD"/* "$WILD"/*
LOG="$STD/export.log"
echo "=== new-deck v2 BC export $(date '+%F %T')" > "$LOG"

NEW3=("沙漠皇帝" "愁云使者" "痛苦之拥")
STD10=("腕豪" "虚空遁地兽" "沙漠死神" "皎月女神" "虚空掠夺者" "荒漠屠夫" "傲之追猎者" "山隐之焰" "含羞蓓蕾" "虚空之女")
WILD8=("虚空之女" "腕豪" "无极剑圣" "诡术妖姬" "虚空遁地兽" "刀锋舞者" "沙漠死神" "虚空掠夺者")

run_pair() { # $1=a $2=b $3=format $4=outdir $5=index
  local out="res://data/bc/${4#data/bc/}/p${5}.jsonl.gz"
  "$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
    --a="$1" --b="$2" --games=60 --seed=$((320000 + $5 * 37)) \
    --out="$out" --gzip=1 --pending=1 --format="$3" > "$4/p${5}.log" 2>&1
  echo "done p${5} [$3] $1 vs $2" >> "$LOG"
}

i=0
for a in "${NEW3[@]}"; do
  for b in "${STD10[@]}" "${NEW3[@]}"; do
    [ "$a" = "$b" ] && continue
    i=$((i+1)); run_pair "$a" "$b" normal "$STD" "$i" &
    while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n; done
    i=$((i+1)); run_pair "$b" "$a" normal "$STD" "$i" &
    while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n; done
  done
done
j=0
for b in "${WILD8[@]}"; do
  j=$((j+1)); run_pair "放逐之刃" "$b" wild "$WILD" "$j" &
  while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n; done
  j=$((j+1)); run_pair "$b" "放逐之刃" wild "$WILD" "$j" &
  while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n; done
done
wait
echo "=== export done $(date '+%F %T') std=$(ls "$STD"/*.jsonl.gz 2>/dev/null | wc -l) wild=$(ls "$WILD"/*.jsonl.gz 2>/dev/null | wc -l)" >> "$LOG"