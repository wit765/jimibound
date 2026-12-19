#!/usr/bin/env bash
# 新线长训启动器（今天不跑；留给有长时间窗的那天）。
# 从 v6 guarded gate 的 best（2h 47.5%）继续，13 套 / opp=easy / 6 actor。
#   MAX_SECONDS=43200 bash data/bc/run_ppo_long_20261128.sh   # 12h
set -u
cd .
RUN="data/ppo_std/v7_long_20261128/long"
INIT="${INIT:-data/ppo_std/v6_mull_20261127/gate_guarded/anchor_ppo_std_w2.pt}"
mkdir -p "$RUN"
INIT="$INIT" OUT="$RUN/ppo_std.pt" LOG="$RUN/campaign.log" \
FORMAT=normal OPP=easy ACTS=6 GAMES=2500 WAVES=99 \
MAX_SECONDS="${MAX_SECONDS:-43200}" \
ANCHOR_EVERY=2 ANCHOR_GAMES=60 ANCHOR_WORKERS=4 NEW_PENDING=1 \
bash tools/run_ppo_campaign.sh > "$RUN/run.out" 2>&1
echo "LONG_EXIT=$?" >> "$RUN/run.out"
tail -3 "$RUN/campaign.log"