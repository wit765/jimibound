#!/usr/bin/env bash
# v8 全自动流水线：训练 → 等 best → 导出 → 3 seed parity → 2400 局锚点 → 达标才换装。
# 任一环节失败都不换装；所有判定写入 pipeline.log，最后一行 PIPELINE_DONE。
set -u
cd .
RUN="data/ppo_std/v8_focus_20261129/long"
LOG="$RUN/pipeline.log"
PY=.venv/Scripts/python.exe
BASE_WR=0.558   # v7 best 在 2400 局协议下的结果；必须严格更高才换装
mkdir -p "$RUN"
: > "$LOG"
say() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }
say "=== v8 pipeline start (base=$BASE_WR)"

# ---------- 1. 训练 ----------
bash data/bc/run_ppo_v8_20261129.sh >> "$LOG" 2>&1
CAMPAIGN_RC=$?
say "campaign_rc=$CAMPAIGN_RC"
if ! grep -q "=== campaign end" "$RUN/campaign.log" 2>/dev/null; then
  say "=== PIPELINE_ABORT: campaign 未正常结束"
  echo "PIPELINE_ABORT" >> "$LOG"
  exit 1
fi

# campaign 在终评之后才拷 best；等它落盘（最多 30 分钟）。
for _i in $(seq 1 30); do
  [ -f "$RUN/ppo_std_best.pt" ] && break
  sleep 60
done
BEST="$RUN/ppo_std_best.pt"
[ -f "$BEST" ] || BEST="$RUN/ppo_std.pt"
say "best=$BEST"

# ---------- 2. 导出 ----------
$PY tools/export_bc_weights.py --ckpt "$BEST" \
  --out data/policy_bc/model_ppo_std_v8.json >> "$LOG" 2>&1
EXPORT_RC=$?
say "export_rc=$EXPORT_RC"
if [ "$EXPORT_RC" != "0" ] || [ ! -s data/policy_bc/model_ppo_std_v8.json ]; then
  say "=== PIPELINE_ABORT: export 失败"
  exit 1
fi

# ---------- 3. parity（临时把 v8 放到游戏侧路径，结束必还原） ----------
BK=$(mktemp /tmp/ppo_v8_bk.XXXXXX)
cp -f data/policy_bc/model_ppo_std.json "$BK"
restore() { cp -f "$BK" data/policy_bc/model_ppo_std.json 2>/dev/null; rm -f "$BK"; }
trap restore EXIT
cp -f data/policy_bc/model_ppo_std_v8.json data/policy_bc/model_ppo_std.json
OPP=easy bash tools/check_ppo_parity.sh "$BEST" "881000 881001 771234" >> "$LOG" 2>&1
PARITY_RC=$?
restore
trap - EXIT
say "parity_rc=$PARITY_RC"

# ---------- 4. 2400 局锚点（12 对位 × 双向 × 100） ----------
if [ "$PARITY_RC" = "0" ]; then
  OPP=easy FORMAT=normal ANCHOR_WORKERS=4 bash tools/ppo_anchor_eval.sh "$BEST" 100 995000 8809 v8best \
    "0,4,7,9,30,35,39,42,44,45,75,77" >> "$LOG" 2>&1
  WR=$(awk -F'\t' '$1=="v8best"{w=$2} END{print w}' "$RUN/anchor_log.tsv" 2>/dev/null)
else
  WR=0
  say "=== skip 2400 anchor: parity failed"
fi
say "anchor_vs_easy=${WR:-0} (base=${BASE_WR})"

# ---------- 5. 换装判定 ----------
if [ "$PARITY_RC" = "0" ] && awk -v w="${WR:-0}" -v b="$BASE_WR" 'BEGIN{exit !(w>b)}'; then
  cp -f data/policy_bc/model_ppo_std_v8.json data/policy_bc/model_ppo_std.json
  say "=== APPLIED v8 (anchor=$WR > $BASE_WR)"
  echo "PIPELINE_APPLIED wr=$WR" >> "$LOG"
else
  say "=== NOT APPLIED (parity=$PARITY_RC anchor=${WR:-0}); 保留 v7"
  echo "PIPELINE_DONE wr=${WR:-0}" >> "$LOG"
fi
say "=== v8 pipeline end"