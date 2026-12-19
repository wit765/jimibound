#!/usr/bin/env bash
# 全卡组信念数据（2026-12-08 夜）：23 套牌轮换对位，双方决策都采，
# 标签 = 对手当前手牌（仅训练用）。目标：让信念模型见过卡池里的每套牌，
# 而不是只有铁男 vs 6 套的聚焦版。
#
#   23 套 × 5 个对手 × 15 局 = 1725 局，3 个导出进程并行。
#   与 PPO 补训并行时故意压低并发，避免把训练 actor 挤爆。
#
#   bash data/belief/collect_belief_full_20261208.sh
set -u
cd .
GODOT="godot"
OUT=data/belief/shards_std_20261208
mkdir -p "$OUT"

# 维护者口径：wild 不参与任何 AI 训练。这里只保留 normal 注册表里的 18 套
# （signature 已用 tools/classify_decks.gd 核对）；wild 4 套 + 无限龙杰斯不采。
PYTHONIOENCODING=utf-8 .venv/Scripts/python.exe - "$OUT/pairs.txt" <<'PY'
import json, sys
NORMAL = [
    "标准 · 皎月女神", "导入 · 虚空掠夺者", "导入 · 虚空遁地兽", "导入 · 沙漠死神",
    "导入 · 荒漠屠夫", "标准 · 傲之追猎者", "标准 · 山隐之焰", "标准 · 含羞蓓蕾",
    "标准 · 虚空之女", "导入 · 沙漠皇帝", "导入 · 愁云使者", "导入 · 痛苦之拥",
    "标准 · 无极剑圣", "导入 · 黑暗之女", "导入 · 无双剑姬", "标准 · 诡术妖姬",
    "导入 · 腕豪", "导入 · 铁铠冥魂",
]
have = {d["name"] for d in json.load(open("data/seed_decks.json", encoding="utf-8"))["ALL"]}
missing = [n for n in NORMAL if n not in have]
if missing:
    raise SystemExit(f"normal 名单里有卡组不在 seed_decks: {missing}")
names = NORMAL
rows = []
for i, a in enumerate(names):
    for k in range(1, 6):
        rows.append((a, names[(i + k * 7) % len(names)]))
with open(sys.argv[1], "w", encoding="utf-8") as f:
    for a, b in rows:
        f.write(f"{a}\t{b}\n")
print(f"pairs={len(rows)} decks={len(names)}")
PY

run_worker() {
  local wid=$1 n=0 a b seed f
  while IFS=$'\t' read -r a b; do
    n=$((n + 1))
    [ $((n % 3)) -ne "$wid" ] && continue
    seed=$((20261210 + n * 1000))
    f="$OUT/w${wid}_$(printf '%03d' "$n").jsonl"
    "$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
      --a="$a" --b="$b" --games=15 --seed="$seed" \
      --out="res://$f" --gzip=1 --pending=1 --belief=1 \
      --format=normal --strength=normal --move-noise=0 \
      >> "$OUT/worker_${wid}.log" 2>&1
  done < "$OUT/pairs.txt"
}

run_worker 0 & P0=$!
run_worker 1 & P1=$!
run_worker 2 & P2=$!
wait $P0 $P1 $P2
echo "full belief collection done shards=$(ls "$OUT"/*.jsonl.gz 2>/dev/null | wc -l)"