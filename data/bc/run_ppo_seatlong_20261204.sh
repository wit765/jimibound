#!/usr/bin/env bash
# v12 后手专项长训（2026-12-04 夜 → 12-07 02:00）。
#
# 目标：修「据守一边、后手不能制胜」。相对 v10 的改动：
#   · HEUR_SEATS=0,1：两路对启发式的 actor 分别固定「策略先手 / 策略后手」，
#     后手样本占比从 ~8% 提到 ~25%（2/8）。
#   · MIRROR=1：追加 17 条同卡组镜像对位，训练不再只靠卡组强度。
#   · SEAT_ANCHOR=1：周期锚点拆座，best 按 0.7*后手 + 0.3*先手选择。
#   · 势函数塑形：--shape-score 0.08 / --shape-control 0.04，score-coef 0，
#     翻控制/被翻控制与比分变化在每次决策就有信号。
#   · 对手池加入 v10/v11 现役与历代 best，v10 会按胜率加权反复惩罚短板。
#   · ent-coef 0.015（v11 熵塌到 0.14 的教训），看门狗 ENT_LOW=0.15。
#
# 默认从 v10 best 起步；campaign 每 5 波跑一次座位锚点。
set -u
export PROJ_ROOT="${PROJ_ROOT:-.}"
cd "$PROJ_ROOT"

RUN="${RUN:-data/ppo_std/v12_seat_20261204/long}"
INIT="${INIT:-data/ppo_std/v10_20261130/long/ppo_std_best.pt}"
OUT="${OUT:-$RUN/ppo_std.pt}"
LOG="${LOG:-$RUN/campaign.log}"
mkdir -p "$RUN"

POOL="data/ppo_std/v10_20261130/long/ppo_std_best.pt"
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
export FIRST_MODE=alt
export SEAT_ANCHOR=1
export GAMES=2500
export WAVES=999
export ANCHOR_EVERY=5
export ANCHOR_GAMES=20
export ANCHOR_WORKERS=4
export ANCHOR_PAIRS="$(seq -s, 0 16)"
export ANCHOR_SEED=994000
export ANCHOR_PORT=8830
export NEW_PENDING=1
export LOW_PRIO=0
export DEVICE=cpu
export TRAIN_DEVICE=cuda
export SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.35 --pool-seed=20261204 --shape-score 0.08 --shape-control 0.04 --score-coef 0 --ent-coef 0.015"
export RUN INIT OUT LOG

DEADLINE_TS="$(date -d '2026-12-07 02:00:00' +%s)"
NOW_TS="$(date +%s)"
export STOP_EPOCH="$DEADLINE_TS"
export MAX_SECONDS=$((DEADLINE_TS - NOW_TS))
if [ "$MAX_SECONDS" -lt 3600 ]; then
  echo "v12 run: deadline too close ($MAX_SECONDS s); refusing to start" >&2
  exit 3
fi
echo "=== v12 run start $(date '+%F %T') max=${MAX_SECONDS}s stop=$(date -d @"$DEADLINE_TS" '+%F %T')" | tee -a "$RUN/run.out"

# ---- 保持系统唤醒（训练期间不睡眠；进程退出即释放） ----
PS_EXE='/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
[ -x "$PS_EXE" ] && "$PS_EXE" -NoProfile -Command "Add-Type -Name K -Namespace W -MemberDefinition '[DllImport(\"kernel32.dll\")] public static extern uint SetThreadExecutionState(uint f);'; while(\$true){ [W.K]::SetThreadExecutionState(2147483649) | Out-Null; Start-Sleep -Seconds 60 }" \
  >/dev/null 2>&1 &
KEEP_PID=$!

# ---- 主 campaign 先起，等 manifest.json 落盘后再起看门狗 ----
# 顺序很重要：看门狗的 bootstrap 只读 manifest.json；先起看门狗会落回默认参数，
# 之后任何一次重启都会丢掉 HEUR_SEATS / MIRROR / SERVER_ARGS / SEAT_ANCHOR。
campaign_done() { grep -q "=== campaign end" "$RUN/campaign.log" 2>/dev/null; }
ppo_alive() { ps -W 2>/dev/null | grep -Eq "ppo_server\.py|ppo_actor\.gd"; }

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
stale=0
while ! campaign_done; do
  if [ "$(date +%s)" -ge $((DEADLINE_TS + 5400)) ]; then
    echo "=== v12 outer timeout $(date '+%F %T') (no campaign end)" | tee -a "$RUN/run.out"
    break
  fi
  if ppo_alive; then
    stale=0
  else
    stale=$((stale + 1))
  fi
  # 看门狗连续 10 分钟拉不起来（重启额度用尽/不可自愈）→ 不再空等。
  if [ "$stale" -ge 10 ]; then
    echo "=== v12 no ppo process for 10min, stop waiting $(date '+%F %T')" | tee -a "$RUN/run.out"
    break
  fi
  sleep 60
done

kill "$WD_PID" 2>/dev/null || true
kill "$KEEP_PID" 2>/dev/null || true
wait "$WD_PID" 2>/dev/null || true
wait "$KEEP_PID" 2>/dev/null || true
echo "=== v12 campaign phase done $(date '+%F %T')" | tee -a "$RUN/run.out"

# ---- 收尾：导出 / parity / 座位 + 全矩阵评估 / 达标才换装 ----
bash data/bc/finish_seatlong_20261204.sh >> "$RUN/run.out" 2>&1
echo "=== v12 FINISHED $(date '+%F %T')" | tee -a "$RUN/run.out"