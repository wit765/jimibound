#!/usr/bin/env bash
# v10：从 v9 best 续训 24 小时，标准 17 套全矩阵（272 有向对位）。
# 规则/新卡/响应窗已接入当前 live 树；本脚本只负责一次 campaign。
set -u
cd .
RUN="${RUN:-data/ppo_std/v10_20261130/long}"
INIT="${INIT:-data/ppo_std/v9_20261129/long/ppo_std_best.pt}"
OUT="${OUT:-$RUN/ppo_std.pt}"
LOG="${LOG:-$RUN/campaign.log}"
MAX_SECONDS="${MAX_SECONDS:-86400}"
mkdir -p "$RUN"

POOL="data/ppo_std/v9_20261129/long/anchor_ppo_std_w4.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/anchor_ppo_std_w8.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/anchor_ppo_std_w12.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/anchor_ppo_std_w16.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/ppo_std_best.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w4.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w8.pt"
POOL="$POOL,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w20.pt"
POOL="$POOL,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w30.pt"
POOL="$POOL,data/ppo_std/v6_mull_20261127/gate_guarded/ppo_std_best.pt"

echo "=== v10 run start $(date '+%F %T') init=$INIT max=${MAX_SECONDS}s" >&2
INIT="$INIT" OUT="$OUT" LOG="$LOG" \
FORMAT=normal OPP=easy ACTS=8 HEUR_ACTORS=2 GAMES=2500 WAVES=99 \
MAX_SECONDS="$MAX_SECONDS" \
ANCHOR_EVERY=4 ANCHOR_GAMES=10 ANCHOR_WORKERS=4 NEW_PENDING=1 \
ANCHOR_PAIRS="$(seq -s, 0 11)" \
SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.35 --pool-seed=20261130" \
bash tools/run_ppo_campaign.sh > "$RUN/run.out" 2>&1
RC=$?
echo "V10_CAMPAIGN_EXIT=$RC" >> "$RUN/run.out"
exit "$RC"