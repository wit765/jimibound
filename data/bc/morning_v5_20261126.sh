#!/usr/bin/env bash
# 夜间 PPO 结束后自动：导出 → parity → 13 套 2400 局锚点 → 换装/打包；并跑 value AUC。
set -u
cd .
N=data/ppo_std/v5_13_20261126/night
LOG=data/bc/morning_v5_20261126.log
: > "$LOG"
echo "=== morning wait $(date '+%F %T')" >> "$LOG"
waited=0
while ! grep -q "=== campaign end" "$N/campaign.log" 2>/dev/null; do
  sleep 60
  waited=$((waited + 1))
  [ "$waited" -ge 660 ] && break   # 最多等 11h，进程异常也不能无限挂
done
echo "=== night ended (waited ${waited}m) $(date '+%F %T')" >> "$LOG"
BEST="$N/ppo_std_best.pt"
[ -f "$BEST" ] || BEST="$N/ppo_std.pt"
echo "best=$BEST" >> "$LOG"
cp -f "$BEST" data/ppo_std/v5_13_20261126/final_ppo.pt 2>/dev/null || true

# value 验收（BC）
PY=.venv/Scripts/python.exe
$PY tools/eval_value_auc.py --ckpt data/bc/bc_model_v2_20261126.pt \
  --data "data/bc/*_v2_20261126/*.jsonl.gz" --max-rows 120000 \
  --out reports/value_auc_20261126.json >> "$LOG" 2>&1 || true

# 导出 PPO JSON（备份旧专家权重）
mkdir -p data/policy_bc/_backup_ppo_20261126
cp -f data/policy_bc/model_ppo_std.json data/policy_bc/_backup_ppo_20261126/model_ppo_std_old.json 2>/dev/null || true
$PY tools/export_bc_weights.py --ckpt "$BEST" --out data/policy_bc/model_ppo_std.json >> "$LOG" 2>&1
echo "export_rc=$?" >> "$LOG"

# parity（.pt vs 导出的 JSON）
OPP=easy bash tools/check_ppo_parity.sh "$BEST" "881000 881001" >> "$LOG" 2>&1
PRC=$?
echo "parity_rc=$PRC" >> "$LOG"

# 13 套 2400 局锚点（12 对位 × 双向 × 100）
OPP=easy FORMAT=normal ANCHOR_WORKERS=4 bash tools/ppo_anchor_eval.sh "$BEST" 100 990000 8802 morning13 \
  "0,4,7,9,30,35,39,42,44,45,75,77" >> "$LOG" 2>&1
WR=$(tail -1 "$N/anchor_log.tsv" 2>/dev/null | cut -f2)
echo "anchor_wr=${WR:-0}" >> "$LOG"

OK=$(awk -v p="$PRC" -v w="${WR:-0}" 'BEGIN{print (p==0 && w>=0.47)?1:0}')
if [ "$OK" = "1" ]; then
  echo "=== ACCEPT: build APK" >> "$LOG"
  bash tools/build_android.sh >> "$LOG" 2>&1
  echo "build_rc=$?" >> "$LOG"
else
  echo "=== REJECT: restore old PPO json (parity=$PRC wr=${WR:-0})" >> "$LOG"
  cp -f data/policy_bc/_backup_ppo_20261126/model_ppo_std_old.json data/policy_bc/model_ppo_std.json 2>/dev/null || true
fi
echo "MORNING_DONE $(date '+%F %T')" >> "$LOG"