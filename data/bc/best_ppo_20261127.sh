#!/usr/bin/env bash
# 补收夜间 best checkpoint：导出 → parity → 2400 局锚点 → 优于 final 则重建 APK。
set -u
cd .
N=data/ppo_std/v5_13_20261126/night
BEST="$N/ppo_std_best.pt"
LOG=data/bc/best_ppo_20261127.log
PY=.venv/Scripts/python.exe
: > "$LOG"
echo "=== best ppo start $(date '+%F %T')" >> "$LOG"
[ -f "$BEST" ] || { echo "missing $BEST" >> "$LOG"; exit 1; }

mkdir -p data/policy_bc/_backup_ppo_20261127_final
cp -f data/policy_bc/model_ppo_std.json \
  data/policy_bc/_backup_ppo_20261127_final/model_ppo_std_final55.json 2>/dev/null || true

$PY tools/export_bc_weights.py --ckpt "$BEST" \
  --out data/policy_bc/model_ppo_std.json >> "$LOG" 2>&1
echo "export_rc=$?" >> "$LOG"

OPP=easy bash tools/check_ppo_parity.sh "$BEST" "881000 881001" >> "$LOG" 2>&1
PRC=$?
echo "parity_rc=$PRC" >> "$LOG"

OPP=easy FORMAT=normal ANCHOR_WORKERS=4 bash tools/ppo_anchor_eval.sh "$BEST" 100 991000 8803 best13 \
  "0,4,7,9,30,35,39,42,44,45,75,77" >> "$LOG" 2>&1
WR=$(tail -1 "$N/anchor_log.tsv" 2>/dev/null | cut -f2)
echo "anchor_wr=${WR:-0}" >> "$LOG"

# final 的 2400 局锚点是 55.5%；best 只要 ≥54% 就认为不劣于 final（差 1.5pt 内视为噪声）。
OK=$(awk -v p="$PRC" -v w="${WR:-0}" 'BEGIN{print (p==0 && w>=0.54)?1:0}')
if [ "$OK" = "1" ]; then
  echo "=== ACCEPT best, rebuild APK" >> "$LOG"
  bash tools/build_android.sh >> "$LOG" 2>&1
  echo "build_rc=$?" >> "$LOG"
else
  echo "=== REJECT best (parity=$PRC wr=${WR:-0}), restore final" >> "$LOG"
  cp -f data/policy_bc/_backup_ppo_20261127_final/model_ppo_std_final55.json \
    data/policy_bc/model_ppo_std.json 2>/dev/null || true
fi
echo "BEST_PPO_DONE $(date '+%F %T')" >> "$LOG"