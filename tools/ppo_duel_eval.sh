#!/usr/bin/env bash
# PPO vs PPO 对打评估（2026-12-11）
#
# A 坐策略侧（side1），B 作为冻结对手池坐 side0；同卡组镜像、先手交替，
# 抵消卡组强度与座位偏差。输出 A 的胜率与总局数，并追加到 reports/ppo_duel.tsv。
#
#   bash tools/ppo_duel_eval.sh <A.pt> <B.pt> [games=200] [seed=889000] [port=8850] [deck=腕豪] [format=normal]
#
# 前置：ppo_server.py --eval 现在会加载 --pool（2026-12-11 起）。
set -u
cd "$(dirname "$0")/.."

A="${1:?usage: ppo_duel_eval.sh <A.pt> <B.pt> [games] [seed] [port] [deck] [format]}"
B="${2:?missing B checkpoint}"
GAMES="${3:-200}"
SEED="${4:-889000}"
PORT="${5:-8850}"
DECK="${6:-腕豪}"
FORMAT="${7:-normal}"

PY=".venv/Scripts/python.exe"
GODOT="${GODOT:-godot}"
SLOG="/tmp/ppo_duel_server_$$.log"
OUTLOG="/tmp/ppo_duel_actor_$$.log"
mkdir -p reports
REPORT="reports/ppo_duel.tsv"

cleanup() { kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null; }
trap cleanup EXIT

"$PY" -u tools/ppo_server.py --init "$A" --eval --device cpu --port "$PORT" \
  --pool "$B" --pool-prob 1 --pool-side 0 --pool-seed "$SEED" > "$SLOG" 2>&1 &
SPID=$!

READY=0
for _ in $(seq 1 120); do
  if grep -q "listening" "$SLOG" 2>/dev/null; then READY=1; break; fi
  if ! kill -0 "$SPID" 2>/dev/null; then break; fi
  sleep 1
done
if [ "$READY" -ne 1 ]; then
  echo "DUEL_FAILED: server not ready ($SLOG)" >&2
  tail -5 "$SLOG" >&2
  exit 3
fi

"$GODOT" --headless --path . --script res://tools/ppo_actor.gd -- \
  --a="$DECK" --b="$DECK" --games="$GAMES" --seed="$SEED" \
  --policy-side=both --port="$PORT" --format="$FORMAT" --opp=easy --first=alt \
  > "$OUTLOG" 2>&1
RC=$?
tail -2 "$OUTLOG"
if [ "$RC" -ne 0 ]; then
  echo "DUEL_FAILED: actor rc=$RC ($OUTLOG)" >&2
  exit 4
fi

LINE=$(grep -m1 'PPO_ACTOR done' "$OUTLOG" || true)
if [ -z "$LINE" ]; then
  echo "DUEL_FAILED: no PPO_ACTOR done line" >&2
  exit 4
fi
W0=$(printf '%s\n' "$LINE" | sed -n 's/.*wins=\([0-9]*\):\([0-9]*\).*/\1/p')
W1=$(printf '%s\n' "$LINE" | sed -n 's/.*wins=\([0-9]*\):\([0-9]*\).*/\2/p')
D=$(printf '%s\n' "$LINE" | sed -n 's/.*draws=\([0-9]*\).*/\1/p')
N=$(( ${W0:-0} + ${W1:-0} + ${D:-0} ))
WR=$(awk -v a="${W1:-0}" -v n="$N" 'BEGIN{if(n>0)printf "%.4f", a/n; else print "0"}')
WR_B=$(awk -v a="${W0:-0}" -v n="$N" 'BEGIN{if(n>0)printf "%.4f", a/n; else print "0"}')
printf 'DUEL A=%s B=%s games=%d A_wr=%s B_wr=%s draws=%s deck=%s format=%s\n' \
  "$A" "$B" "$N" "$WR" "$WR_B" "${D:-0}" "$DECK" "$FORMAT"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
  "$(date '+%F %T')" "$A" "$B" "$N" "$WR" "$WR_B" "$DECK" >> "$REPORT"