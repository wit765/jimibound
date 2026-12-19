#!/usr/bin/env bash
# v11 配方（2026-12-01，仅记录/准备，不自动启动）。
# 用户口径：跑完 1（全矩阵报告）、2（身份/档案 + 对手配比准备）后停止，不开 v11。
#
# 启动前需要：
#   - 黑暗之女 / 无双剑姬 身份位 + BC 按新观测重导（本次未做，避免破坏 v10）
#   - FOCUS_PAIRS 使用 reports/ppo_v10_full_matrix_20261201.json 的弱对位
#
# 计划参数：
#   INIT=data/ppo_std/v10_20261130/long/ppo_std_best.pt
#   ACTS=8 HEUR_ACTORS=1（7 自对弈 + 1 easy；强对手由 pool 承担）
#   SERVER_ARGS="--lr 2e-4 --pool=<v10/v9 快照> --pool-prob=0.5 --pool-seed=20261201"
#   MAX_SECONDS=129600（36h）
#   ANCHOR_EVERY=4 ANCHOR_GAMES=10 ANCHOR_WORKERS=4 ANCHOR_PAIRS=0..11
# 最终验收：17 套 × 136 对位 × 双向 × 20 局 × 3 seed，对比 v10。
set -u
cd .
echo "v11 recipe only; not starting. See comments." >&2
exit 0