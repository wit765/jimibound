#!/usr/bin/env bash
# 全卡组（normal-only）信念模型的夜间循环：采一波 → 累积数据重训 → 只保留
# macro recall 更好的权重。一直跑到明早 07:00，最后运行时权重就是夜里最好的。
#
#   bash data/belief/night_loop_20261208.sh
set -u
cd .
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }
BEST_FILE=data/belief/best_std_macro.txt
RUNTIME_BIN=data/belief/belief_set_runtime.bin
RUNTIME_JSON=data/belief/belief_set_runtime.json
MARKER=data/belief/_std2_ready
STOP_AT='2026-12-09 07:00:00'

# 等带「对手卡组身份嵌入」的 std2 基线导出完成（当前手动/管线会写 marker）。
log "night belief loop waiting for std2 baseline"
while [ ! -f "$MARKER" ]; do sleep 30; done
BEST="$(.venv/Scripts/python.exe - <<'PY'
import json
p = "data/belief/belief_set_std2_20261208.pt.metrics.json"
try:
    print(json.load(open(p, encoding="utf-8")).get("best_macro_recall", 0.0))
except Exception:
    print(0.0)
PY
)"
echo "$BEST" > "$BEST_FILE"
log "night belief loop start best_macro=$BEST"

read_macro() {
  .venv/Scripts/python.exe - "$1" <<'PY'
import json, sys
try:
    m = json.load(open(sys.argv[1], encoding="utf-8"))
    best = max(m["epochs"], key=lambda e: e.get("macro_recall", 0.0))
    print(round(float(best.get("macro_recall", 0.0)), 6))
except Exception:
    print(0.0)
PY
}

i=$(( ${WAVE_START:-1} - 1 ))
while [ "$(date +%s)" -lt "$(date -d "$STOP_AT" +%s)" ]; do
  i=$((i + 1))
  OUT="data/belief/shards_std_wave_${i}"
  SEED_BASE=$((20261211 + i * 10000))
  log "wave $i collect start -> $OUT seed=$SEED_BASE"
  bash data/belief/collect_std_wave.sh "$OUT" "$SEED_BASE" 20 \
    >> "reports/belief_std_wave_${i}.log" 2>&1
  log "wave $i collect done shards=$(ls "$OUT"/*.jsonl.gz 2>/dev/null | wc -l)"

  CAP=$((250000 + i * 50000))
  [ "$CAP" -gt 550000 ] && CAP=550000
  CKPT="data/belief/belief_set_std_wave_${i}.pt"
  log "wave $i train start cap=$CAP -> $CKPT"
  .venv/Scripts/python.exe -u tools/train_belief_set.py \
    --data "data/belief/shards_std*/*.jsonl.gz" \
    --max-rows "$CAP" --epochs 20 --batch 256 --device cuda \
    --out "$CKPT" > "data/belief/train_belief_std_wave_${i}.log" 2>&1
  log "wave $i train done rc=$?"

  M="$(read_macro "$CKPT.metrics.json")"
  log "wave $i best_macro=$M (prev=$BEST)"
  if .venv/Scripts/python.exe - "$M" "$BEST" <<'PY'
import sys
raise SystemExit(0 if float(sys.argv[1]) > float(sys.argv[2]) + 0.0005 else 1)
PY
  then
    .venv/Scripts/python.exe tools/export_belief_weights.py --ckpt "$CKPT" \
      --blend data/belief/belief_blend_std2.json \
      --bin data/belief/_tmp_runtime.bin --json data/belief/_tmp_runtime.json \
      >> "$J" 2>&1
    cp -f data/belief/_tmp_runtime.bin "$RUNTIME_BIN"
    cp -f data/belief/_tmp_runtime.json "$RUNTIME_JSON"
    cp -f "$CKPT" data/belief/belief_set_best.pt
    BEST="$M"
    echo "$BEST" > "$BEST_FILE"
    log "wave $i exported new runtime best_macro=$BEST"
  fi
  sleep 30
done
log "night belief loop stop at $(date '+%F %T') best_macro=$BEST"