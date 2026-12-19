#!/usr/bin/env bash
# 扩大样本的 PIMC 信念 A/B：3 套 normal × 60 局 × 两模式（约 30–40 分钟）。
set -u
cd .
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }
GODOT="godot"
DECKS='标准 · 皎月女神,导入 · 腕豪,导入 · 沙漠死神'
for mode in on off; do
  if [ "$mode" = "off" ]; then export BELIEF_HEAD=0; else unset BELIEF_HEAD; fi
  log "pimc big A/B belief=$mode start"
  "$GODOT" --headless --path . --script res://tools/pimc_eval.gd -- \
    --decks="$DECKS" --games=60 --seed=992000 --pimc-worlds=4 --budget=240 \
    > "reports/pimc_ab_big_belief_${mode}_20261208.log" 2>&1
  log "pimc big A/B belief=$mode done rc=$?"
  grep -aE 'PIMC_EVAL' "reports/pimc_ab_big_belief_${mode}_20261208.log" | tail -5 | tee -a "$J" || true
done
log "pimc big A/B all done"