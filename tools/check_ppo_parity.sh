#!/usr/bin/env bash
# PPO 集成 parity：固定种子，逐决策对比「服务端策略」与「游戏内 GDScript 策略」。
#
# 2026-11-26：不再只比前 K 个主阶段动作——现在用 BattleSim._trace_decision
# 输出整局轨迹（主阶段 + 全部待决，含手牌/战场/控制权快照），两边逐行 diff。
# 任何一侧的响应窗口/待决口径漂移都会在这里暴露。
#
#   bash tools/check_ppo_parity.sh [ckpt] [seeds]
#   K 已废弃；SEEDS="881000 881001 771234" bash tools/check_ppo_parity.sh
set -u
cd "$(dirname "$0")/.."

CKPT="${1:-data/ppo_std/v4_s2_20261126/night/ppo_std_best.pt}"
OPP="${OPP:-easy}"   # 新标准档：启发式对手必须是 easy
SEEDS="${2:-${SEEDS:-881000 881001 771234}}"
PORT="${PORT:-5567}"
A="${A:-腕豪}"
B="${B:-虚空遁地兽}"
PY=".venv/Scripts/python.exe"
GODOT="${GODOT:-godot}"
SLOG="/tmp/ppo_parity_server.log"
TMP="${TMPDIR:-/tmp}"
RC=0

"$PY" -u tools/ppo_server.py --init "$CKPT" --eval --device cpu --port "$PORT" > "$SLOG" 2>&1 &
SPID=$!
trap 'kill "$SPID" 2>/dev/null' EXIT
for _i in $(seq 1 120); do
  grep -q "listening" "$SLOG" 2>/dev/null && break
  sleep 1
done
if ! grep -q "listening" "$SLOG" 2>/dev/null; then
  echo "PPO_PARITY FAIL: server not ready ($SLOG)"
  exit 3
fi

for SEED in $SEEDS; do
  ST="$TMP/ppo_parity_srv_${SEED}.trace"
  GT="$TMP/ppo_parity_gs_${SEED}.trace"
  rm -f "$ST" "$GT"
  AI_TRACE="$ST" "$GODOT" --headless --path . --script res://tools/ppo_actor.gd -- \
    --a="$A" --b="$B" --games=1 --seed="$SEED" --policy-side=1 --port="$PORT" \
    --format=normal --pending=1 --new-pending=1 --opp="$OPP" > /tmp/ppo_parity_srv.log 2>&1
  BC_PENDING=1 AI_TRACE="$GT" "$GODOT" --headless --path . --script res://tools/selfplay.gd -- \
    --a="$A" --b="$B" --games=1 --seed="$SEED" --strength0="$OPP" --strength1=ppo \
    --no-disk=1 --format=normal --stalemate=20 --force-attack=8 > /tmp/ppo_parity_gs.log 2>&1
  if [ ! -s "$ST" ] || [ ! -s "$GT" ]; then
    echo "SEED $SEED FAIL: 空轨迹（srv=$(wc -l < "$ST" 2>/dev/null || echo 0) gs=$(wc -l < "$GT" 2>/dev/null || echo 0)）"
    RC=1
    continue
  fi
  if cmp -s "$ST" "$GT"; then
    echo "SEED $SEED PASS ($(wc -l < "$ST") 决策)"
  else
    echo "SEED $SEED FAIL"
    diff -u "$ST" "$GT" | head -20
    RC=1
  fi
done
[ "$RC" -eq 0 ] && echo "PPO_PARITY PASS" || echo "PPO_PARITY FAIL"
exit "$RC"