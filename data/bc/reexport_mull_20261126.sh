#!/usr/bin/env bash
# 兜底训练：用新调度规则重导 BC 数据（13 套 + 狂野），供 BC 重训。
set -u
cd .
LOG=data/bc/mull_export_chain.log
: > "$LOG"
STD13=1 STRENGTH=easy FORMAT=normal PENDING=1 GAMES_PER_PAIR=120 SHARDS=4 \
  WORKERS=8 SEED=20261121 OUTDIR=data/bc/std13_mull_20261126 \
  node tools/export_bc_multi.js > data/bc/std13_mull_export.log 2>&1
echo "STD13_EXIT=$? $(date '+%F %T')" >> "$LOG"
WILD_OUT=data/bc/wild_mull_20261126 bash data/bc/reexport_wild_v2_20261126.sh \
  >> "$LOG" 2>&1
echo "WILD_EXIT=$? $(date '+%F %T')" >> "$LOG"