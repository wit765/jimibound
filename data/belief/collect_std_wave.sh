#!/usr/bin/env bash
# normal-only 信念数据单波采集。
#   bash collect_std_wave.sh <out_dir> <seed_base> <games_per_pair>
# 18 套 normal × 5 对手；3 进程并行。
set -u
cd .
OUT="${1:?usage: collect_std_wave.sh <out_dir> <seed_base> <games>}"
SEED_BASE="${2:-20261211}"
GAMES="${3:-25}"
GODOT="godot"
mkdir -p "$OUT"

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
rows = []
for i, a in enumerate(NORMAL):
    for k in range(1, 6):
        rows.append((a, NORMAL[(i + k * 7) % len(NORMAL)]))
with open(sys.argv[1], "w", encoding="utf-8") as f:
    for a, b in rows:
        f.write(f"{a}\t{b}\n")
print(f"pairs={len(rows)} decks={len(NORMAL)}")
PY

run_worker() {
  local wid=$1 n=0 a b seed f
  while IFS=$'\t' read -r a b; do
    n=$((n + 1))
    [ $((n % 3)) -ne "$wid" ] && continue
    seed=$((SEED_BASE + n))
    f="$OUT/w${wid}_$(printf '%03d' "$n").jsonl"
    "$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
      --a="$a" --b="$b" --games="$GAMES" --seed="$seed" \
      --out="res://$f" --gzip=1 --pending=1 --belief=1 \
      --format=normal --strength=normal --move-noise=0 \
      >> "$OUT/worker_${wid}.log" 2>&1
  done < "$OUT/pairs.txt"
}

run_worker 0 & P0=$!
run_worker 1 & P1=$!
run_worker 2 & P2=$!
wait $P0 $P1 $P2
echo "wave done shards=$(ls "$OUT"/*.jsonl.gz 2>/dev/null | wc -l)"