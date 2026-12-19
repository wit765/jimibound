#!/usr/bin/env bash
# 夜间铁男补训：等首轮 seg1 清场（它会按进程名杀 run_20261208_morde，
# 早启会被误杀），再用最新决策点从首轮 final 继续到明早 07:30。
set -u
cd .
OLD=data/ppo_std/morde_20261208/seg1/PAUSED
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }

log "waiting for old morde seg1 to pause"
while [ ! -f "$OLD" ]; do
  sleep 20
done
# PAUSED 之后仍可能有余留 clean-up；再等 30s 让 stop_training_tree 走完。
sleep 30
log "old seg1 paused; launching finetune (deadline 2026-12-09 07:30)"
DEADLINE='2026-12-09 07:30:00' bash data/bc/finetune_morde.sh \
  >> reports/morde_ft_20261208.log 2>&1
log "finetune done rc=$?"