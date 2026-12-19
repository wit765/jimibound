#!/usr/bin/env bash
# 继续 v13 后手长训：从 global_best 开新分段，跑 HOURS 小时后自动暂停。
#
#   bash data/bc/resume_v13_seatlong.sh 8
#   DEADLINE='2026-12-08 06:45:00' bash data/bc/resume_v13_seatlong.sh
#
# 每个分段结束都会更新 <root>/global_best.pt 并写 PAUSED；随时可以再续。
set -u
export PROJ_ROOT="${PROJ_ROOT:-./work/train/run_20261205}"
cd "$PROJ_ROOT"
ROOT="${ROOT:-data/ppo_std/v13_seat_20261205}"
HOURS="${1:-8}"

N=1
while [ -d "$ROOT/seg$N" ]; do N=$((N + 1)); done
INIT="$ROOT/global_best.pt"
if [ ! -f "$INIT" ]; then
  INIT="$(ls -d "$ROOT"/seg* 2>/dev/null | sort -V | tail -1)/ppo_std_best.pt"
fi
if [ ! -f "$INIT" ]; then
  # 断电/强制关机时可能还没写 global_best / best；退回该段最新权重。
  INIT="$(ls -d "$ROOT"/seg* 2>/dev/null | sort -V | tail -1)/ppo_std.pt"
fi
if [ ! -f "$INIT" ]; then
  echo "resume: no global_best.pt / segment checkpoint under $ROOT" >&2
  exit 3
fi
echo "resume: run=$ROOT/seg$N init=$INIT hours=$HOURS"
RUN="$ROOT/seg$N" INIT="$INIT" HOURS="$HOURS" bash data/bc/run_ppo_v13_seatlong.sh