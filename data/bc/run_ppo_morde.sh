#!/usr/bin/env bash
# 铁铠冥魂（导入 · 铁铠冥魂）focused PPO 训练（2026-12-08）。
#
# 只训铁男相关有向对位；从 v13 final 起步，产出 per-deck 模型，不覆盖 17 套。
# 座位拆分、固定先手、铁男锚点（--focus，策略侧永远坐铁男）。
#
#   DEADLINE='2026-12-08 16:30:00' bash data/bc/run_ppo_morde.sh
#   RUN=data/ppo_std/_smoke_morde_20261208 DEADLINE='...' MIN_SECONDS=300 \
#     ANCHOR_EVERY=0 GAMES=200 bash data/bc/run_ppo_morde.sh
set -u
export PROJ_ROOT="${PROJ_ROOT:-./work/train/run_20261208_morde}"
cd "$PROJ_ROOT"

RUN="${RUN:-data/ppo_std/morde_20261208/seg1}"
INIT="${INIT:-data/ppo_std/v13_seat_20261205/seg1/ppo_std.pt}"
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
  echo "morde: deadline too close ($MAX_SECONDS s); refusing" >&2
  exit 3
fi
export STOP_EPOCH="$DEADLINE_TS"
export MAX_SECONDS

# 对手池：v13 历代锚点 + v10 best（复制到本轮目录，避免 init 去重跳过）。
POOLDIR="$(dirname "$RUN")/pool"
mkdir -p "$POOLDIR"
copy_pool() { [ -f "$1" ] && [ ! -f "$POOLDIR/$2" ] && cp -f "$1" "$POOLDIR/$2"; }
copy_pool data/ppo_std/v13_seat_20261205/seg1/ppo_std.pt v13_final.pt
copy_pool data/ppo_std/v13_seat_20261205/global_best.pt v13_w40.pt
copy_pool data/ppo_std/v13_seat_20261205/seg1/anchor_ppo_std_w25.pt v13_w25.pt
copy_pool data/ppo_std/v10_20261130/long/ppo_std_best.pt v10_best.pt
POOL="$(ls "$POOLDIR"/*.pt 2>/dev/null | paste -sd, -)"
[ -n "$POOL" ] || { echo "morde: pool empty" >&2; exit 3; }

export FORMAT=normal
export OPP=easy
export ACTS=8
export HEUR_ACTORS=2
export HEUR_SEATS=            # 旧口径：启发式 actor side0 + alt，不固定座位
export MIRROR=0               # 锚点不用 mirror（focus 与 mirror 互斥）
export FIRST_MODE=alt         # 每局交替先手（与之前长训一致，不固定 side0）
export SEAT_ANCHOR=1
export GAMES=2500
export WAVES=999
export ANCHOR_EVERY=5
export ANCHOR_GAMES=20
export ANCHOR_WORKERS=4
export ANCHOR_PAIRS=0,1,2,3,4  # focus 对位的前 5 个对手
export ANCHOR_FOCUS='导入 · 铁铠冥魂'
export ANCHOR_SEED=994500
export ANCHOR_PORT=8840
export NEW_PENDING=1
export LOW_PRIO=0
export DEVICE=cpu
export TRAIN_DEVICE=cuda
export PAIRS_OVERRIDE='导入 · 铁铠冥魂|腕豪,导入 · 铁铠冥魂|虚空遁地兽,导入 · 铁铠冥魂|沙漠死神,导入 · 铁铠冥魂|标准 · 皎月女神,导入 · 铁铠冥魂|山隐之焰,导入 · 铁铠冥魂|标准 · 无极剑圣,腕豪|导入 · 铁铠冥魂,虚空遁地兽|导入 · 铁铠冥魂,沙漠死神|导入 · 铁铠冥魂,标准 · 皎月女神|导入 · 铁铠冥魂,山隐之焰|导入 · 铁铠冥魂,标准 · 无极剑圣|导入 · 铁铠冥魂,导入 · 铁铠冥魂|导入 · 铁铠冥魂'
export SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.55 --pool-side=0 --pool-seed=${POOL_SEED:-20261208} --score-coef 0.05 --ent-coef 0.012"
export RUN INIT OUT LOG

echo "=== morde PPO segment start $(date '+%F %T') run=$RUN init=$INIT stop=$(date -d @"$DEADLINE_TS" '+%F %T')" \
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
    echo "=== morde outer timeout $(date '+%F %T')" | tee -a "$RUN/run.out"
    break
  fi
  sleep 60
done

kill "$WD_PID" 2>/dev/null || true
[ -n "${KEEP_PID:-}" ] && kill "$KEEP_PID" 2>/dev/null || true
wait "$WD_PID" 2>/dev/null || true
"$PS_EXE" -NoProfile -ExecutionPolicy Bypass -File tools/stop_training_tree.ps1 \
  -Pattern 'run_20261208_morde|morde_20261208|run_ppo_campaign.sh' >> "$RUN/pause.log" 2>&1 || true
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
  printf "GLOBAL_BEST='%s'\nGLOBAL_SCORE='%s'\nGLOBAL_AT='%s'\n" \
    "$GLOBAL" "$SEG_SCORE" "$(date '+%F %T')" > "$GSTATE"
  echo "=== global best updated $(date '+%F %T') score=$SEG_SCORE <- $SEG_BEST" | tee -a "$RUN/run.out"
else
  echo "=== keep previous global best score=$PREV_SCORE (segment=$SEG_SCORE)" | tee -a "$RUN/run.out"
fi
[ -f "$GLOBAL" ] || cp -f "$SEG_BEST" "$GLOBAL"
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
RESUME_CMD=bash data/bc/resume_morde.sh 8
FINISH_CMD=bash data/bc/finish_morde.sh
EOF
echo "=== morde PAUSED $(date '+%F %T') global=$GLOBAL score=$GLOBAL_SCORE_NOW" | tee -a "$RUN/run.out"