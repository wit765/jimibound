#!/usr/bin/env bash
# 弱对位快速 A/B：15 条最弱对位 × 双向 × 20 局 × 3 seed，约 5 分钟。
# 基线（v10 无守卫）：43.24%（777-1020）。
set -u
cd .
CKPT="${1:-data/ppo_std/v10_20261130/long/ppo_std_best.pt}"
PAIRS="125,43,68,88,1,84,124,67,22,44,107,38,39,72,80"
for s in 996000 996001 996002; do
  OPP=easy FORMAT=normal ANCHOR_WORKERS=8 \
    bash tools/ppo_anchor_eval.sh "$CKPT" 20 "$s" 8811 "weak$s" "$PAIRS" 2>&1 \
    | grep -E "EVAL_PPO|policy_winrate" | tail -1
done