#!/usr/bin/env bash
# 延迟 10 分钟拉起夜间长训（独立于终端会话）。
set -u
cd .
LOG=data/bc/_launch_night_20261203.log
echo "[$(date '+%F %T')] launcher start; sleep 600" >> "$LOG"
sleep 600
echo "[$(date '+%F %T')] launching night_20261203.sh" >> "$LOG"
exec bash data/bc/night_20261203.sh >> "$LOG" 2>&1