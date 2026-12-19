#!/usr/bin/env bash
# 21:10（PPO 收工后）跑 PIMC 的信念加权 A/B：
#   BELIEF_HEAD=1（模型+频率融合） vs BELIEF_HEAD=0（均匀采样）
# 用标准 PPO 镜像，3 套 normal 卡组，各 8 局、4 世界、240ms。
set -u
cd .
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }
TARGET='2026-12-08 21:10:00'
while [ "$(date +%s)" -lt "$(date -d "$TARGET" +%s)" ]; do sleep 60; done

GODOT="godot"
DECKS='标准 · 皎月女神,导入 · 腕豪,导入 · 沙漠死神'
for mode in on off; do
  if [ "$mode" = "off" ]; then export BELIEF_HEAD=0; else unset BELIEF_HEAD; fi
  log "pimc A/B belief=$mode start"
  "$GODOT" --headless --path . --script res://tools/pimc_eval.gd -- \
    --decks="$DECKS" --games=8 --seed=991000 --pimc-worlds=4 --budget=240 \
    > "reports/pimc_ab_belief_${mode}_20261208.log" 2>&1
  log "pimc A/B belief=$mode done rc=$?"
  grep -E 'PIMC|胜率|winrate|policy' "reports/pimc_ab_belief_${mode}_20261208.log" | tail -5 | tee -a "$J" || true
done
log "pimc A/B all done"