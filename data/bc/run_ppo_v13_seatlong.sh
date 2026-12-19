#!/usr/bin/env bash
# v13 后手专项长训（2026-12-05 起，分段可暂停）。
#
# 相对 v12 的关键改动：
#   · 每局先手固定在 side0（FIRST_MODE=0），side1 永远是后手。
#   · 对手池强制坐 side0（--pool-side=0）：自对弈局里 55% 是「冻结 v10 先手
#     vs 策略后手」，直接练后手破局；v10 权重复制到 RUN/pool_v10.pt，避免
#     被 _refresh_pool 的 init 去重跳过。
#   · START 帧带 first_side，服务端按座位分组做优势归一化：先手局天生高回报
#     不再把后手样本整体压成负优势。
#   · 两路对启发式 actor 仍固定一先一后；镜像对位、座位锚点、后手为主的
#     best 选择保留。去掉 v12 的势函数塑形（v12 w5/w10 实测只在 v10 水平）。
#   · 到 DEADLINE 只暂停，不自动换装；续训走 resume_v13_seatlong.sh。
#
# 首次启动：
#   DEADLINE='2026-12-07 06:45:00' bash data/bc/run_ppo_v13_seatlong.sh
set -u
export PROJ_ROOT="${PROJ_ROOT:-./work/train/run_20261205}"
cd "$PROJ_ROOT"

RUN="${RUN:-data/ppo_std/v13_seat_20261205/seg1}"
INIT="${INIT:-data/ppo_std/v10_20261130/long/ppo_std_best.pt}"
OUT="${OUT:-$RUN/ppo_std.pt}"
LOG="${LOG:-$RUN/campaign.log}"
mkdir -p "$RUN"

NOW_TS="$(date +%s)"
if [ -n "${DEADLINE:-}" ]; then
  DEADLINE_TS="$(date -d "$DEADLINE" +%s)"
else
  HOURS="${HOURS:-8}"
  DEADLINE_TS=$((NOW_TS + HOURS * 3600))
fi
MAX_SECONDS=$((DEADLINE_TS - NOW_TS))
if [ "$MAX_SECONDS" -lt "${MIN_SECONDS:-1800}" ]; then
  echo "v13: deadline too close ($MAX_SECONDS s); refusing" >&2
  exit 3
fi
export STOP_EPOCH="$DEADLINE_TS"
export MAX_SECONDS

# v10 池对手复制到独立路径：_refresh_pool 会跳过与 --init 相同的 abspath。
POOL_V10="$RUN/pool_v10.pt"
[ -f "$POOL_V10" ] || cp -f data/ppo_std/v10_20261130/long/ppo_std_best.pt "$POOL_V10"
POOL="$POOL_V10"
POOL="$POOL,data/ppo_std/v10_20261130/long/anchor_ppo_std_w24.pt"
POOL="$POOL,data/ppo_std/v11_night_20261203/long/ppo_std_best.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/ppo_std_best.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w8.pt"
POOL="$POOL,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w20.pt"

export FORMAT=normal
export OPP=easy
export ACTS=8
export HEUR_ACTORS=2
export HEUR_SEATS=0,1
export MIRROR=1
export FIRST_MODE=0          # side0 先手、side1 后手（所有 actor 一致）
export SEAT_ANCHOR=1
export GAMES=2500
export WAVES=999
export ANCHOR_EVERY=5
export ANCHOR_GAMES=20
export ANCHOR_WORKERS=4
export ANCHOR_PAIRS="$(seq -s, 0 16)"
export ANCHOR_SEED=994500   # 所有分段共用，global best 分数可比
export ANCHOR_PORT=8840
export NEW_PENDING=1
export LOW_PRIO=0
export DEVICE=cpu
export TRAIN_DEVICE=cuda
export SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.55 --pool-side=0 --pool-seed=${POOL_SEED:-20261205} --score-coef 0.05 --ent-coef 0.012"
export RUN INIT OUT LOG

echo "=== v13 segment start $(date '+%F %T') run=$RUN init=$INIT stop=$(date -d @"$DEADLINE_TS" '+%F %T')" \
  | tee -a "$RUN/run.out"

PS_EXE='/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
if [ -x "$PS_EXE" ]; then
  "$PS_EXE" -NoProfile -Command "Add-Type -Name K -Namespace W -MemberDefinition '[DllImport(\"kernel32.dll\")] public static extern uint SetThreadExecutionState(uint f);'; while(\$true){ [W.K]::SetThreadExecutionState(2147483649) | Out-Null; Start-Sleep -Seconds 60 }" \
    >/dev/null 2>&1 &
  KEEP_PID=$!
else
  KEEP_PID=""
fi

bash tools/run_ppo_campaign.sh >> "$RUN/run.out" 2>&1 &
CAMP_PID=$!
for _i in $(seq 1 30); do
  [ -f "$RUN/manifest.json" ] && break
  sleep 1
done
WATCHDOG_ENT_LOW=0.15 .venv/Scripts/python.exe tools/train_watchdog.py \
  --loop --interval 60 --run-dir "$RUN" >> "$RUN/watchdog.out" 2>&1 &
WD_PID=$!
wait "$CAMP_PID" 2>/dev/null || true

campaign_done() { grep -q "=== campaign end" "$RUN/campaign.log" 2>/dev/null; }
while ! campaign_done; do
  if [ "$(date +%s)" -ge $((DEADLINE_TS + 900)) ]; then
    echo "=== v13 outer timeout $(date '+%F %T')" | tee -a "$RUN/run.out"
    break
  fi
  sleep 60
done

# ---- 暂停：停 watchdog / keep-awake / 任何残留 campaign、server、actor ----
kill "$WD_PID" 2>/dev/null || true
[ -n "${KEEP_PID:-}" ] && kill "$KEEP_PID" 2>/dev/null || true
wait "$WD_PID" 2>/dev/null || true
"$PS_EXE" -NoProfile -ExecutionPolicy Bypass -File tools/stop_training_tree.ps1 \
  -Pattern 'run_20261205|v13_seat_20261205|run_ppo_campaign.sh' >> "$RUN/pause.log" 2>&1 || true
sleep 2

LAST_ANCHOR="$(grep -E 'seat anchor|anchor ' "$LOG" 2>/dev/null | tail -1)"
SEG_SCORE="$(printf '%s\n' "$LAST_ANCHOR" | grep -o 'best_score=[0-9.]*' | head -1 | cut -d= -f2)"
SEG_SCORE="${SEG_SCORE:-0}"
SEG_BEST="$RUN/ppo_std_best.pt"
if [ ! -f "$SEG_BEST" ]; then
  P="$(printf '%s\n' "$LAST_ANCHOR" | sed -n 's/.*(\(.*\)).*/\1/p')"
  [ -n "$P" ] && [ -f "$P" ] && SEG_BEST="$P"
fi
[ -f "$SEG_BEST" ] || SEG_BEST="$RUN/ppo_std.pt"

ROOT="$(dirname "$RUN")"
GLOBAL="$ROOT/global_best.pt"
GSTATE="$ROOT/global_best.env"
PREV_SCORE=0
if [ -f "$GSTATE" ]; then . "$GSTATE"; PREV_SCORE="${GLOBAL_SCORE:-0}"; fi
if [ -f "$SEG_BEST" ] && awk -v a="$SEG_SCORE" -v b="$PREV_SCORE" \
    'BEGIN{exit !(a > b + 0.0005)}'; then
  cp -f "$SEG_BEST" "$GLOBAL"
  printf "GLOBAL_BEST='%s'
" "$GLOBAL" > "$GSTATE"
  printf "GLOBAL_SCORE='%s'
" "$SEG_SCORE" >> "$GSTATE"
  printf "GLOBAL_AT='%s'
" "$(date '+%F %T')" >> "$GSTATE"
  echo "=== global best updated $(date '+%F %T') score=$SEG_SCORE <- $SEG_BEST" | tee -a "$RUN/run.out"
else
  echo "=== keep previous global best score=$PREV_SCORE (segment=$SEG_SCORE)" | tee -a "$RUN/run.out"
fi
[ -f "$GLOBAL" ] || cp -f "$SEG_BEST" "$GLOBAL"
if [ ! -f "$GSTATE" ]; then
  printf "GLOBAL_BEST='%s'
" "$GLOBAL" > "$GSTATE"
  printf "GLOBAL_SCORE='%s'
" "$SEG_SCORE" >> "$GSTATE"
  printf "GLOBAL_AT='%s'
" "$(date '+%F %T')" >> "$GSTATE"
fi
cp -f "$GLOBAL" "$RUN/ppo_std_best.pt"
GLOBAL_SCORE_NOW="${GLOBAL_SCORE:-$SEG_SCORE}"

cat > "$RUN/PAUSED" <<EOF
PAUSED_AT=$(date '+%F %T')
SEGMENT=$RUN
SEGMENT_BEST=$SEG_BEST
SEGMENT_SCORE=$SEG_SCORE
GLOBAL_BEST=$GLOBAL
GLOBAL_SCORE=$GLOBAL_SCORE_NOW
LAST_CKPT=$RUN/ppo_std.pt
RESUME_CMD=bash data/bc/resume_v13_seatlong.sh 8
FINISH_CMD=bash data/bc/finish_v13_seatlong.sh
EOF
echo "=== v13 PAUSED $(date '+%F %T') global=$GLOBAL score=$GLOBAL_SCORE_NOW" | tee -a "$RUN/run.out"
echo "=== resume: bash data/bc/resume_v13_seatlong.sh 8" | tee -a "$RUN/run.out"