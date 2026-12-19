#!/usr/bin/env bash
# v9：从 v8 best 续训（23h 时间盒里的训练段）。
#
# 相对 v8 的改动（只动训练数据分布/采样，不改观测、动作、规则）：
#   1. 弱对位加权从「4 套卡组」升级为「全矩阵最弱的 24 条无序对位」双向追加
#      （FOCUS_PAIRS，由 v9_eval_tools.py 从 v8 全矩阵基线里选）；
#   2. 周期锚点改为全矩阵 78 对位 × 10 局/向，best 选择不再只盯 12 条固定对位；
#   3. 对手池换成 v8 各波锚点 + v7 w20/w30 + v6 best（比 v8 的池更贴近当前强度）；
#   4. ACTS=8（6 自对弈 + 2 对 easy）/ lr 2e-4 / NEW_PENDING=1，与 v8 相同。
#
# 该脚本只负责一次 campaign；崩溃重启由 tools/train_watchdog.py 负责。
set -u
cd .
RUN="${RUN:-data/ppo_std/v9_20261129/long}"
INIT="${INIT:-data/ppo_std/v8_focus_20261129/long/ppo_std_best.pt}"
OUT="${OUT:-$RUN/ppo_std.pt}"
LOG="${LOG:-$RUN/campaign.log}"
MAX_SECONDS="${MAX_SECONDS:-70000}"
FOCUS_PAIRS="${FOCUS_PAIRS:-}"
mkdir -p "$RUN"

POOL="data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w2.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w4.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w6.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w8.pt"
POOL="$POOL,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w20.pt"
POOL="$POOL,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w30.pt"
POOL="$POOL,data/ppo_std/v6_mull_20261127/gate_guarded/ppo_std_best.pt"

echo "=== v9 run start $(date '+%F %T') init=$INIT max=${MAX_SECONDS}s focus_pairs=${FOCUS_PAIRS:-none}" >&2

INIT="$INIT" OUT="$OUT" LOG="$LOG" \
FORMAT=normal OPP=easy ACTS=8 HEUR_ACTORS=2 GAMES=2500 WAVES=99 \
MAX_SECONDS="$MAX_SECONDS" \
ANCHOR_EVERY=2 ANCHOR_GAMES=10 ANCHOR_WORKERS=4 NEW_PENDING=1 \
ANCHOR_PAIRS="$(seq -s, 0 77)" \
FOCUS_PAIRS="$FOCUS_PAIRS" \
SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.35 --pool-seed=20261129" \
bash tools/run_ppo_campaign.sh > "$RUN/run.out" 2>&1
RC=$?
echo "V9_CAMPAIGN_EXIT=$RC" >> "$RUN/run.out"
exit "$RC"