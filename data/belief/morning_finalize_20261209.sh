#!/usr/bin/env bash
# 早上收口：用夜里最好的 checkpoint 重新校准融合、导出运行时权重、
# 刷新对账样本、跑一次最终采样质量，全部写进 night log。
set -u
cd .
J=reports/night_20261208.log
log() { echo "$(date '+%F %T') $*" | tee -a "$J"; }
TARGET='2026-12-09 07:10:00'
while [ "$(date +%s)" -lt "$(date -d "$TARGET" +%s)" ]; do sleep 60; done

CK=data/belief/belief_set_best.pt
[ -f "$CK" ] || CK=data/belief/belief_set_std_wave_3.pt
log "morning finalize start ckpt=$CK"

.venv/Scripts/python.exe -u tools/calibrate_belief_blend.py \
  --ckpt "$CK" --data "data/belief/shards_std*/*.jsonl.gz" --max-rows 400000 \
  --out data/belief/belief_blend_final.json \
  > data/belief/calibrate_blend_final.log 2>&1
log "final calibrate rc=$?"

if [ -f data/belief/belief_blend_final.json ]; then
  cp -f data/belief/belief_blend_final.json data/belief/belief_blend_std2.json
else
  cp -f data/belief/belief_blend_wave2.json data/belief/belief_blend_final.json
fi

.venv/Scripts/python.exe tools/export_belief_weights.py --ckpt "$CK" \
  --blend data/belief/belief_blend_final.json \
  --bin data/belief/belief_set_runtime.bin --json data/belief/belief_set_runtime.json \
  | tee -a "$J"
.venv/Scripts/python.exe tools/belief_parity.py --ckpt "$CK" \
  --blend data/belief/belief_blend_final.json \
  --shard "$(ls data/belief/shards_std_wave_3/*.jsonl.gz | head -1)" \
  --rows 4 --out tests/fixtures/belief_parity.json | tee -a "$J"

"godot" \
  --headless --path . --script res://tests/verify_belief_head.gd \
  >> data/belief/verify_head_final.log 2>&1
log "final parity rc=$?"

.venv/Scripts/python.exe tools/eval_belief_sample.py --ckpt "$CK" \
  --data "data/belief/shards_std*/*.jsonl.gz" --rows 4000 \
  --blend data/belief/belief_blend_final.json \
  > data/belief/eval_sample_final.log 2>&1
log "final sample eval rc=$?"
log "morning finalize done"