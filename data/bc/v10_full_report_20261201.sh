#!/usr/bin/env bash
# v10 正式全矩阵报告：17 套 136 无序对位 × 双向 × 20 局 × 3 seed。
set -u
cd .
PY=.venv/Scripts/python.exe
CKPT=data/ppo_std/v10_20261130/long/ppo_std_best.pt
PORT=8899
OUT=data/ppo_std/v10_20261130/full_report
mkdir -p "$OUT"
SLOG="$OUT/server.log"
"$PY" -u tools/ppo_server.py --init "$CKPT" --eval --device cpu --port "$PORT" > "$SLOG" 2>&1 &
SPID=$!
trap 'kill "$SPID" 2>/dev/null' EXIT
for _i in $(seq 1 120); do
  grep -q "listening" "$SLOG" 2>/dev/null && break
  sleep 1
done
for seed in 996000 996001 996002; do
  echo "=== seed $seed $(date '+%F %T')"
  FORMAT=normal OPP=easy node tools/eval_ppo.js --port="$PORT" --games=20 --workers=8 \
    --pairs="$(seq -s, 0 135)" --report="reports/ppo_v10_full_$seed.json" \
    > "$OUT/seed_$seed.log" 2>&1
  echo "seed $seed rc=$? $(grep -o 'policy_winrate=[0-9.]*' "$OUT/seed_$seed.log" | head -1)"
done
echo "FULL_REPORT_DONE $(date '+%F %T')"