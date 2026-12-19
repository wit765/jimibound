#!/usr/bin/env bash
# v8：从 v7 best 续训 7h45（2026-11-29 00:xx → 08:xx）。
#
# 与 v7 的差异（全部只影响训练数据分布，不改观测/动作/规则）：
#   1. 对手池：v7 各波锚点 + v6 guarded best，PFSP-lite（--pool-prob=0.35）；
#   2. 2/8 actor 专打启发式 easy（v7 是 1/6），直接优化锚点口径；
#   3. 弱对位加权：荒漠屠夫 / 傲之追猎者 / 含羞蓓蕾 / 虚空之女 的对位再追加一遍；
#   4. lr 2e-4（v7 默认 3e-4，后段有漂移）。
set -u
cd .
RUN="data/ppo_std/v8_focus_20261129/long"
INIT="${INIT:-data/ppo_std/v7_long_20261128/long/ppo_std_best.pt}"
mkdir -p "$RUN"
POOL="data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w*.pt"
POOL="$POOL,data/ppo_std/v6_mull_20261127/gate_guarded/anchor_ppo_std_w2.pt"
INIT="$INIT" OUT="$RUN/ppo_std.pt" LOG="$RUN/campaign.log" \
FORMAT=normal OPP=easy ACTS=8 HEUR_ACTORS=2 GAMES=2500 WAVES=99 \
MAX_SECONDS="${MAX_SECONDS:-27900}" \
ANCHOR_EVERY=2 ANCHOR_GAMES=60 ANCHOR_WORKERS=4 NEW_PENDING=1 \
FOCUS_DECKS="荒漠屠夫,傲之追猎者,含羞蓓蕾,虚空之女" \
SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.35 --pool-seed=20261129" \
bash tools/run_ppo_campaign.sh > "$RUN/run.out" 2>&1
echo "V8_CAMPAIGN_EXIT=$?" >> "$RUN/run.out"
tail -3 "$RUN/campaign.log" 2>/dev/null || true