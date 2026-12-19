#!/usr/bin/env bash
# 固定锚点评估：用指定 PPO checkpoint 起一个 --eval 服务，跑 eval_ppo.js。
#
#   bash tools/ppo_anchor_eval.sh <ckpt.pt> [per_job_games=60] [seed=882000] [port=8801] [tag] [pairs]
#
# 口径与 eval_ppo.js 相同：默认历史 6 对位 × 双向换边（pairs=0..5），
# per_job_games 是每个方向的局数，总对局数 = per_job_games × 12。
# 新卡组单独评估用第 6 个参数，例如 pairs=6,7（虚空掠夺者两条对位）。
# 结果追加到 data/ppo/anchor_log.tsv。
set -u
cd "$(dirname "$0")/.."

CKPT="${1:?usage: ppo_anchor_eval.sh <ckpt> [games] [seed] [port] [tag]}"
GAMES="${2:-60}"
SEED="${3:-882000}"
PORT="${4:-8801}"
TAG="${5:-$(basename "$CKPT" .pt)}"
# FORMAT=normal：默认沿用 5 套历史锚点（下标 0..9，与 v2 w30 83.1% 可比）；
# 全 10 套矩阵用 --pairs=0..44（35 条追加对位见 eval_ppo.js）。
FORMAT="${FORMAT:-wild}"
OPP="${OPP:-easy}"
if [ "$FORMAT" = "normal" ]; then
  PAIRS="${6:-0,1,2,3,4,5,6,7,8,9}"
else
  PAIRS="${6:-0,1,2,3,4,5}"
fi
WORKERS="${ANCHOR_WORKERS:-4}"
# FIRST=alt|0|1：固定先手（座位拆开口径由 seat_anchor_eval.sh 调用）。
FIRST="${FIRST:-alt}"
MIRROR="${MIRROR:-0}"
PY=".venv/Scripts/python.exe"
PS_EXE="/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
low_prio() {
  [ "${LOW_PRIO:-0}" = "1" ] || return 0
  local pid="${1:-}"
  [ -n "$pid" ] && [ -x "$PS_EXE" ] || return 0
  "$PS_EXE" -NoProfile -Command \
    "try { (Get-Process -Id $pid).PriorityClass = 'BelowNormal' } catch {}" \
    >/dev/null 2>&1 || true
}
LOGDIR="$(dirname "$CKPT")"
mkdir -p "$LOGDIR"
SLOG="$LOGDIR/anchor_${TAG}_server.log"

"$PY" -u tools/ppo_server.py --init "$CKPT" --eval --device cpu --port "$PORT" \
  > "$SLOG" 2>&1 &
SPID=$!
low_prio "$SPID"
# 等服务端就绪（最多 120s；torch 冷启动在 Windows 上可能很慢）。
READY=0
for _ in $(seq 1 120); do
  if grep -q "listening" "$SLOG" 2>/dev/null; then
    READY=1
    break
  fi
  if ! kill -0 "$SPID" 2>/dev/null; then
    break
  fi
  sleep 1
done
if [ "$READY" -ne 1 ]; then
  echo "ANCHOR_EVAL_FAILED: server not ready ($SLOG)" >&2
  kill "$SPID" 2>/dev/null
  wait "$SPID" 2>/dev/null
  exit 3
fi

MIRROR_ARG=""
[ "$MIRROR" = "1" ] && MIRROR_ARG="--mirror=1"
FOCUS_ARG=""
[ -n "${ANCHOR_FOCUS:-}" ] && FOCUS_ARG="--focus=${ANCHOR_FOCUS}"
OUT="$(OPP="$OPP" FORMAT="$FORMAT" node tools/eval_ppo.js --port="$PORT" --games="$GAMES" --workers="$WORKERS" \
  --seed="$SEED" --pairs="$PAIRS" --first="$FIRST" "$MIRROR_ARG" "$FOCUS_ARG" 2>&1)"
echo "$OUT"

kill "$SPID" 2>/dev/null
wait "$SPID" 2>/dev/null

WR="$(printf '%s\n' "$OUT" | grep -o 'policy_winrate=[0-9.]*' | head -1 | cut -d= -f2)"
printf '%s\t%s\t%s\t%s\n' "$TAG" "${WR:-0}" "$GAMES" "$(date '+%F %T')" \
  >> "$LOGDIR/anchor_log.tsv"