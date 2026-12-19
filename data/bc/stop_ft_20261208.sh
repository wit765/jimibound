#!/usr/bin/env bash
# 铁男补训只补到「正常水平」：21:00 收工，把算力让给全卡组信念/评估。
# 收工后立刻用当前 checkpoint 跑一次 focus 座位锚点，结果写进 night log。
set -u
cd .
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }
TARGET='2026-12-08 21:00:00'

while [ "$(date +%s)" -lt "$(date -d "$TARGET" +%s)" ]; do
  sleep 60
done

log "stopping morde finetune (normal level reached / focus shifts to all-deck belief)"
PS='/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
"$PS" -NoProfile -ExecutionPolicy Bypass -File tools/stop_training_tree.ps1 \
  -Pattern 'morde_ft_20261208|run_20261208_morde|run_ppo_campaign.sh|night_finetune_20261208|finetune_morde.sh|run_ppo_morde.sh' \
  >> reports/stop_ft_20261208.log 2>&1
sleep 5

CK=data/ppo_std/morde_ft_20261208/seg1/ppo_std.pt
if [ -f "$CK" ]; then
  log "seat anchor on ft final checkpoint"
  OPP=easy FORMAT=normal ANCHOR_WORKERS=4 MIRROR=0 \
    bash tools/seat_anchor_eval.sh "$CK" 20 994600 8841 ft_final "0,1,2,3,4" \
    > data/ppo_std/morde_ft_20261208/seg1/seat_ft_final.log 2>&1
  grep -E 'EVAL_SEAT' data/ppo_std/morde_ft_20261208/seg1/seat_ft_final.log \
    | tee -a "$J" || true
  log "ft anchor done"
else
  log "ft checkpoint missing: $CK"
fi