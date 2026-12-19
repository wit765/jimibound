#!/usr/bin/env bash
# 长训结束后的收尾（默认只评估，不换装、不打包）：
#   best checkpoint → 导出 JSON → parity → 13 套 2400 局锚点 → 记录 manifest。
#   --apply 才把新 PPO 换到 model_ppo_std.json。
set -u
cd .
RUN="${RUN:-data/ppo_std/v7_long_20261128/long}"
LOG=data/bc/finish_ppo_long_20261128.log
PY=.venv/Scripts/python.exe
: > "$LOG"
echo "=== wait long run $(date '+%F %T')" >> "$LOG"
while ! grep -q "=== campaign end" "$RUN/campaign.log" 2>/dev/null; do sleep 60; done
# campaign 在终评之后才把 best 拷成 ppo_std_best.pt；直接取 ppo_std.pt 会拿到
# 末轮权重而非锚点 best（2026-11-28 首次收尾踩过）。最多等 30 分钟。
for _i in $(seq 1 30); do
  [ -f "$RUN/ppo_std_best.pt" ] && break
  sleep 60
done
BEST="$RUN/ppo_std_best.pt"
[ -f "$BEST" ] || BEST="$RUN/ppo_std.pt"
echo "best=$BEST" >> "$LOG"

$PY tools/export_bc_weights.py --ckpt "$BEST" \
  --out data/policy_bc/model_ppo_std_v7.json >> "$LOG" 2>&1
echo "export_rc=$?" >> "$LOG"

# parity：临时把新 JSON 放到游戏侧路径，比完还原。
BK=$(mktemp /tmp/ppo_json_bk.XXXXXX)
cp -f data/policy_bc/model_ppo_std.json "$BK"
cp -f data/policy_bc/model_ppo_std_v7.json data/policy_bc/model_ppo_std.json
OPP=easy bash tools/check_ppo_parity.sh "$BEST" "881000 881001" >> "$LOG" 2>&1
PRC=$?
cp -f "$BK" data/policy_bc/model_ppo_std.json
rm -f "$BK"
echo "parity_rc=$PRC" >> "$LOG"

OPP=easy FORMAT=normal ANCHOR_WORKERS=4 bash tools/ppo_anchor_eval.sh "$BEST" 100 995000 8807 v7long \
  "0,4,7,9,30,35,39,42,44,45,75,77" >> "$LOG" 2>&1
WR=$(tail -1 "$RUN/anchor_log.tsv" 2>/dev/null | cut -f2)
echo "anchor_vs_easy=${WR:-0}" >> "$LOG"

if [ "${1:-}" = "--apply" ] && [ "$PRC" = "0" ] && awk -v w="${WR:-0}" 'BEGIN{exit !(w>=0.50)}'; then
  cp -f data/policy_bc/model_ppo_std_v7.json data/policy_bc/model_ppo_std.json
  echo "=== applied new PPO (anchor=$WR)" >> "$LOG"
else
  echo "=== not applied (parity=$PRC anchor=${WR:-0}); --apply and anchor>=0.50 required" >> "$LOG"
fi
echo "FINISH_PPO_LONG_DONE $(date '+%F %T')" >> "$LOG"