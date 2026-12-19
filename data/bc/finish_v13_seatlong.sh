#!/usr/bin/env bash
# v13 长训收尾：用 global_best 与最后一段 final 做 80 局镜像座位评估，
# 达标才替换现役 model_ppo_std.json。建议在不再续训时运行（约 1.5–2 小时）。
#
#   bash data/bc/finish_v13_seatlong.sh
set -u
export PROJ_ROOT="${PROJ_ROOT:-./work/train/run_20261205}"
cd "$PROJ_ROOT"
ROOT="${ROOT:-data/ppo_std/v13_seat_20261205}"
SEG="$(ls -d "$ROOT"/seg* 2>/dev/null | sort -V | tail -1)"
[ -n "$SEG" ] || { echo "finish: no segment under $ROOT" >&2; exit 3; }
[ -f "$ROOT/global_best.pt" ] && cp -f "$ROOT/global_best.pt" "$SEG/ppo_std_best.pt"
STAMP="$(date '+%Y%m%d_%H%M')"
echo "finish: run=$SEG global=$ROOT/global_best.pt"
RUN="$SEG" REPORT="reports/ppo_v13_seat_${STAMP}.md" \
  MIRROR_GAMES=80 FULL_GAMES=20 \
  bash data/bc/finish_seatlong_20261204.sh