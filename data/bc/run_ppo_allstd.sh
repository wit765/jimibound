#!/usr/bin/env bash
# 全卡组（18 套 normal）共享 PPO fine-tune（2026-12-09）。
# 从 v13 final 起步，用最新决策点（急速/传奇/派克/蔚等）在 normal 对位上
# 继续训练；wild 不参与。座位锚点按后手优先，先手交替。
#
#   DEADLINE='2026-12-09 15:30:00' bash data/bc/run_ppo_allstd.sh
set -u
export PROJ_ROOT="${PROJ_ROOT:-./work/train/run_20261208_morde}"
cd "$PROJ_ROOT"

RUN="${RUN:-data/ppo_std/allstd_20261209/seg1}"
INIT="${INIT:-data/ppo_std/v13_seat_20261205/seg1/ppo_std.pt}"
OUT="${OUT:-$RUN/ppo_std.pt}"
LOG="${LOG:-$RUN/campaign.log}"
mkdir -p "$RUN"

NOW_TS="$(date +%s)"
if [ -n "${DEADLINE:-}" ]; then
  DEADLINE_TS="$(date -d "$DEADLINE" +%s)"
else
  HOURS="${HOURS:-7}"
  DEADLINE_TS=$((NOW_TS + HOURS * 3600))
fi
MAX_SECONDS=$((DEADLINE_TS - NOW_TS))
if [ "$MAX_SECONDS" -lt "${MIN_SECONDS:-1800}" ]; then
  echo "allstd: deadline too close ($MAX_SECONDS s); refusing" >&2
  exit 3
fi
export STOP_EPOCH="$DEADLINE_TS"
export MAX_SECONDS

# 对手池：v13 历代锚点 + v10 best + 铁男补训 final（提供强铁男对手）。
POOLDIR="$(dirname "$RUN")/pool"
mkdir -p "$POOLDIR"
copy_pool() { [ -f "$1" ] && [ ! -f "$POOLDIR/$2" ] && cp -f "$1" "$POOLDIR/$2"; }
copy_pool data/ppo_std/v13_seat_20261205/seg1/ppo_std.pt v13_final.pt
copy_pool data/ppo_std/v13_seat_20261205/global_best.pt v13_w40.pt
copy_pool data/ppo_std/v13_seat_20261205/seg1/anchor_ppo_std_w25.pt v13_w25.pt
copy_pool data/ppo_std/v10_20261130/long/ppo_std_best.pt v10_best.pt
copy_pool data/ppo_std/morde_ft_20261208/seg1/ppo_std.pt morde_ft.pt
POOL="$(ls "$POOLDIR"/*.pt 2>/dev/null | paste -sd, -)"
[ -n "$POOL" ] || { echo "allstd: pool empty" >&2; exit 3; }

export FORMAT=normal
export OPP=easy
export ACTS=8
export HEUR_ACTORS=2
export HEUR_SEATS=            # 启发式 actor 旧口径：side0 + 交替先手
export MIRROR=0
export FIRST_MODE=alt         # 每局交替先手，不固定 side0
export SEAT_ANCHOR=1
export GAMES=2000
export WAVES=999
export ANCHOR_EVERY=5
export ANCHOR_GAMES=20
export ANCHOR_WORKERS=4
export ANCHOR_PAIRS=0,15,30,45,60,75
export ANCHOR_FOCUS=''        # 共享模型，不做 focus
export ANCHOR_SEED=995500
export ANCHOR_PORT=8850
export NEW_PENDING=1
export LOW_PRIO=0
export DEVICE=cpu
export TRAIN_DEVICE=cuda
# 18 套 normal × 4 对手 + 18 镜像 = 90 个对位；policy-side=both，双向都训。
export PAIRS_OVERRIDE='标准 · 皎月女神|导入 · 虚空掠夺者,标准 · 皎月女神|标准 · 傲之追猎者,标准 · 皎月女神|导入 · 沙漠皇帝,标准 · 皎月女神|导入 · 黑暗之女,导入 · 虚空掠夺者|导入 · 虚空遁地兽,导入 · 虚空掠夺者|标准 · 山隐之焰,导入 · 虚空掠夺者|导入 · 愁云使者,导入 · 虚空掠夺者|导入 · 无双剑姬,导入 · 虚空遁地兽|导入 · 沙漠死神,导入 · 虚空遁地兽|标准 · 含羞蓓蕾,导入 · 虚空遁地兽|导入 · 痛苦之拥,导入 · 虚空遁地兽|标准 · 诡术妖姬,导入 · 沙漠死神|导入 · 荒漠屠夫,导入 · 沙漠死神|标准 · 虚空之女,导入 · 沙漠死神|标准 · 无极剑圣,导入 · 沙漠死神|导入 · 腕豪,导入 · 荒漠屠夫|标准 · 傲之追猎者,导入 · 荒漠屠夫|导入 · 沙漠皇帝,导入 · 荒漠屠夫|导入 · 黑暗之女,导入 · 荒漠屠夫|导入 · 铁铠冥魂,标准 · 傲之追猎者|标准 · 山隐之焰,标准 · 傲之追猎者|导入 · 愁云使者,标准 · 傲之追猎者|导入 · 无双剑姬,标准 · 傲之追猎者|标准 · 皎月女神,标准 · 山隐之焰|标准 · 含羞蓓蕾,标准 · 山隐之焰|导入 · 痛苦之拥,标准 · 山隐之焰|标准 · 诡术妖姬,标准 · 山隐之焰|导入 · 虚空掠夺者,标准 · 含羞蓓蕾|标准 · 虚空之女,标准 · 含羞蓓蕾|标准 · 无极剑圣,标准 · 含羞蓓蕾|导入 · 腕豪,标准 · 含羞蓓蕾|导入 · 虚空遁地兽,标准 · 虚空之女|导入 · 沙漠皇帝,标准 · 虚空之女|导入 · 黑暗之女,标准 · 虚空之女|导入 · 铁铠冥魂,标准 · 虚空之女|导入 · 沙漠死神,导入 · 沙漠皇帝|导入 · 愁云使者,导入 · 沙漠皇帝|导入 · 无双剑姬,导入 · 沙漠皇帝|标准 · 皎月女神,导入 · 沙漠皇帝|导入 · 荒漠屠夫,导入 · 愁云使者|导入 · 痛苦之拥,导入 · 愁云使者|标准 · 诡术妖姬,导入 · 愁云使者|导入 · 虚空掠夺者,导入 · 愁云使者|标准 · 傲之追猎者,导入 · 痛苦之拥|标准 · 无极剑圣,导入 · 痛苦之拥|导入 · 腕豪,导入 · 痛苦之拥|导入 · 虚空遁地兽,导入 · 痛苦之拥|标准 · 山隐之焰,标准 · 无极剑圣|导入 · 黑暗之女,标准 · 无极剑圣|导入 · 铁铠冥魂,标准 · 无极剑圣|导入 · 沙漠死神,标准 · 无极剑圣|标准 · 含羞蓓蕾,导入 · 黑暗之女|导入 · 无双剑姬,导入 · 黑暗之女|标准 · 皎月女神,导入 · 黑暗之女|导入 · 荒漠屠夫,导入 · 黑暗之女|标准 · 虚空之女,导入 · 无双剑姬|标准 · 诡术妖姬,导入 · 无双剑姬|导入 · 虚空掠夺者,导入 · 无双剑姬|标准 · 傲之追猎者,导入 · 无双剑姬|导入 · 沙漠皇帝,标准 · 诡术妖姬|导入 · 腕豪,标准 · 诡术妖姬|导入 · 虚空遁地兽,标准 · 诡术妖姬|标准 · 山隐之焰,标准 · 诡术妖姬|导入 · 愁云使者,导入 · 腕豪|导入 · 铁铠冥魂,导入 · 腕豪|导入 · 沙漠死神,导入 · 腕豪|标准 · 含羞蓓蕾,导入 · 腕豪|导入 · 痛苦之拥,导入 · 铁铠冥魂|标准 · 皎月女神,导入 · 铁铠冥魂|导入 · 荒漠屠夫,导入 · 铁铠冥魂|标准 · 虚空之女,导入 · 铁铠冥魂|标准 · 无极剑圣,标准 · 皎月女神|标准 · 皎月女神,导入 · 虚空掠夺者|导入 · 虚空掠夺者,导入 · 虚空遁地兽|导入 · 虚空遁地兽,导入 · 沙漠死神|导入 · 沙漠死神,导入 · 荒漠屠夫|导入 · 荒漠屠夫,标准 · 傲之追猎者|标准 · 傲之追猎者,标准 · 山隐之焰|标准 · 山隐之焰,标准 · 含羞蓓蕾|标准 · 含羞蓓蕾,标准 · 虚空之女|标准 · 虚空之女,导入 · 沙漠皇帝|导入 · 沙漠皇帝,导入 · 愁云使者|导入 · 愁云使者,导入 · 痛苦之拥|导入 · 痛苦之拥,标准 · 无极剑圣|标准 · 无极剑圣,导入 · 黑暗之女|导入 · 黑暗之女,导入 · 无双剑姬|导入 · 无双剑姬,标准 · 诡术妖姬|标准 · 诡术妖姬,导入 · 腕豪|导入 · 腕豪,导入 · 铁铠冥魂|导入 · 铁铠冥魂'
export SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.55 --pool-side=0 --pool-seed=${POOL_SEED:-20261209} --score-coef 0.05 --ent-coef 0.012"
export RUN INIT OUT LOG

echo "=== allstd PPO start $(date '+%F %T') run=$RUN init=$INIT stop=$(date -d @"$DEADLINE_TS" '+%F %T')" \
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
    echo "=== allstd outer timeout $(date '+%F %T')" | tee -a "$RUN/run.out"
    break
  fi
  sleep 60
done

kill "$WD_PID" 2>/dev/null || true
[ -n "${KEEP_PID:-}" ] && kill "$KEEP_PID" 2>/dev/null || true
wait "$WD_PID" 2>/dev/null || true
"$PS_EXE" -NoProfile -ExecutionPolicy Bypass -File tools/stop_training_tree.ps1 \
  -Pattern 'run_20261208_morde|allstd_20261209|run_ppo_campaign.sh' >> "$RUN/pause.log" 2>&1 || true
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
EOF
echo "=== allstd PAUSED $(date '+%F %T') global=$GLOBAL score=$GLOBAL_SCORE_NOW" | tee -a "$RUN/run.out"