#!/usr/bin/env bash
# 全链路：新老师重导 13 套 + 狂野 → 重训 BC → 换装/锚点 → 通过后打包。
set -u
cd .
LOG=data/bc/retrain_and_pack_20261127.log
: > "$LOG"
echo "=== retrain chain start $(date '+%F %T')" >> "$LOG"

bash data/bc/reexport_mull_20261126.sh >> "$LOG" 2>&1
echo "reexport_rc=$? $(date '+%F %T')" >> "$LOG"

bash data/bc/train_mull_20261126.sh >> "$LOG" 2>&1
echo "train_rc=$? $(date '+%F %T')" >> "$LOG"

bash data/bc/finish_mull_20261127.sh >> "$LOG" 2>&1
echo "finish_rc=$? $(date '+%F %T')" >> "$LOG"

if grep -q "ACCEPT new BC" data/bc/finish_mull_20261127.log 2>/dev/null; then
  echo "=== build APK $(date '+%F %T')" >> "$LOG"
  bash tools/build_android.sh >> "$LOG" 2>&1
  echo "build_rc=$? $(date '+%F %T')" >> "$LOG"
  ls -lh build/*.apk >> "$LOG" 2>&1 || true
else
  echo "=== BC not accepted; skip packaging" >> "$LOG"
fi
echo "=== RETRAIN_PACK_DONE $(date '+%F %T')" >> "$LOG"