#!/usr/bin/env bash
# v9 全自动流水线（23h 时间盒，2026-11-29 10:xx → 11-30 09:xx）
#
# 0) v8 全矩阵基线（78 对位 × 2 向 × 20 局 × 2 seed）→ 选最弱的 24 条对位
# 1) 训练 20.5h（run_ppo_v9_20261129.sh）+ 看门狗（崩溃/卡死自动续训）
# 2) 到点导出 best → 3 seed parity → 12 对位 2400 局 × 3 seed（与 v8 同协议）
#    → 全矩阵 20 局/向 × 2 seed（与基线同协议）
# 3) 判定：parity 通过 && 两项都不回退 && 至少一项 +0.5pt → 覆盖现役
#    否则保留 v8；所有判定写入 pipeline.log，最后一行 PIPELINE_DONE
set -u
cd .
RUN="data/ppo_std/v9_20261129/long"
PLOG="$RUN/pipeline.log"
PY=.venv/Scripts/python.exe
BASE_CKPT="data/ppo_std/v8_focus_20261129/long/ppo_std_best.pt"
BASE12=0.579          # v8 best 在 12 对位 × 2400 局协议（3 seed 合并）的胜率
T0=$(date +%s)
TRAIN_END=$((T0 + 75600))   # 训练窗口 21h（前面留基线评测，后面留终评）
HARD_END=$((T0 + 23 * 3600))
mkdir -p "$RUN"
: > "$PLOG"
say() { echo "[$(date '+%F %T')] $*" >> "$PLOG"; }
say "=== v9 pipeline start train_end=$(date -d @$TRAIN_END '+%F %T') hard_end=$(date -d @$HARD_END '+%F %T')"

PAIRS12="0,4,7,9,30,35,39,42,44,45,75,77"
PAIRSALL="$(seq -s, 0 77)"

# ---------- 0. 全矩阵基线 ----------
say "=== phase0 baseline full matrix (v8best)"
cp -f "$BASE_CKPT" "$RUN/base_v8.pt"
BASE_FULL_OK=0
for s in 996000 996001 996002; do
  OPP=easy FORMAT=normal ANCHOR_WORKERS=8 \
    bash tools/ppo_anchor_eval.sh "$RUN/base_v8.pt" 20 "$s" 8811 "v8base$s" "$PAIRSALL" \
    > "$RUN/base_full_$s.txt" 2>&1
  rc=$?
  wr=$(grep -o 'policy_winrate=[0-9.]*' "$RUN/base_full_$s.txt" | head -1)
  say "base seed=$s rc=$rc $wr"
  [ -s "$RUN/base_full_$s.txt" ] && grep -q "EVAL_PPO" "$RUN/base_full_$s.txt" && BASE_FULL_OK=$((BASE_FULL_OK + 1))
done
if [ "$BASE_FULL_OK" -eq 3 ]; then
  $PY data/bc/v9_eval_tools.py weak --eval "$RUN/base_full_*.txt" --count 24 \
    --out "$RUN/weak_pairs.env" --json "$RUN/weak_pairs.json" >> "$PLOG" 2>&1
else
  say "baseline full matrix 不完整（$BASE_FULL_OK/2）；用 deck 级兜底"
  echo 'FOCUS_PAIRS=""' > "$RUN/weak_pairs.env"
fi
[ -f "$RUN/weak_pairs.env" ] && . "$RUN/weak_pairs.env"
say "focus_pairs=${FOCUS_PAIRS:-none}"

# ---------- 1. 训练 + 看门狗 ----------
TRAIN_SECONDS=$((TRAIN_END - $(date +%s)))
say "=== phase1 train ${TRAIN_SECONDS}s"
export FORMAT=normal OPP=easy ACTS=8 HEUR_ACTORS=2 GAMES=2500 WAVES=99 NEW_PENDING=1
export ANCHOR_EVERY=2 ANCHOR_GAMES=10 ANCHOR_WORKERS=4
export ANCHOR_PAIRS="$PAIRSALL"
export INIT="$BASE_CKPT"
export OUT="$RUN/ppo_std.pt"
export LOG="$RUN/campaign.log"
export MAX_SECONDS="$TRAIN_SECONDS"
export FOCUS_PAIRS
export SERVER_ARGS="--lr 2e-4 --pool=data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w2.pt,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w4.pt,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w6.pt,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w8.pt,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w20.pt,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w30.pt,data/ppo_std/v6_mull_20261127/gate_guarded/ppo_std_best.pt --pool-prob=0.35 --pool-seed=20261129"

bash data/bc/run_ppo_v9_20261129.sh >> "$RUN/pipeline_train.out" 2>&1 &
CAMPAIGN_PID=$!
say "campaign pid=$CAMPAIGN_PID"

# 等 server / actor 起来再挂看门狗（否则会被「训练进程消失」误判）。
for _i in $(seq 1 90); do
  if $PY tools/train_ctl.py status 2>/dev/null | grep -q '"ppo": true'; then break; fi
  sleep 2
done

# 预置看门狗状态：重启时保持 v9 配方（否则会退回 ACTS=6 / 锚点 120 局）。
mkdir -p "$RUN/watchdog"
cat > "$RUN/watchdog/status.json" <<EOF
{"out":"$RUN/ppo_std.pt","init":"$BASE_CKPT","format":"normal","acts":8,
 "games":2500,"anchor_every":2,"anchor_games":10,"anchor_workers":4,
 "new_pending":1,"waves":99,"deadline":$TRAIN_END,"restarts":0,"history":[]}
EOF
$PY tools/train_watchdog.py --loop --run-dir "$RUN" --interval 60 --max-restarts 3 \
  >> "$RUN/watchdog.out" 2>&1 &
WD_PID=$!
say "watchdog pid=$WD_PID"

# 等到「临近截止的正常结束」。训练早崩时看门狗会续训，这里忽略过早的 end 行。
WAIT_LIMIT=$((TRAIN_END + 2700))
while [ "$(date +%s)" -lt "$WAIT_LIMIT" ]; do
  if [ "$(date +%s)" -ge $((TRAIN_END - 1800)) ] \
     && grep -q "=== campaign end" "$RUN/campaign.log" 2>/dev/null; then
    break
  fi
  sleep 60
done
kill "$WD_PID" 2>/dev/null
say "training wait over; ends=$(grep -c '=== campaign end' "$RUN/campaign.log" 2>/dev/null || echo 0)"

# campaign 终评后才会拷 best，最多再等 30 分钟。
for _i in $(seq 1 30); do
  [ -f "$RUN/ppo_std_best.pt" ] && break
  sleep 60
done
BEST="$RUN/ppo_std_best.pt"
[ -f "$BEST" ] || BEST="$RUN/ppo_std.pt"
say "best=$BEST"
if [ ! -s "$BEST" ]; then
  say "=== PIPELINE_ABORT: 没有可用权重"
  echo "PIPELINE_ABORT" >> "$PLOG"
  exit 1
fi

# ---------- 2. 导出 + parity ----------
$PY tools/export_bc_weights.py --ckpt "$BEST" \
  --out data/policy_bc/model_ppo_std_v9.json >> "$PLOG" 2>&1
EXPORT_RC=$?
say "export_rc=$EXPORT_RC"
if [ "$EXPORT_RC" != "0" ] || [ ! -s data/policy_bc/model_ppo_std_v9.json ]; then
  say "=== PIPELINE_ABORT: export 失败"
  echo "PIPELINE_ABORT" >> "$PLOG"
  exit 1
fi

BK=$(mktemp /tmp/ppo_v9_bk.XXXXXX)
cp -f data/policy_bc/model_ppo_std.json "$BK"
restore() { cp -f "$BK" data/policy_bc/model_ppo_std.json 2>/dev/null; rm -f "$BK"; }
trap restore EXIT
cp -f data/policy_bc/model_ppo_std_v9.json data/policy_bc/model_ppo_std.json
OPP=easy bash tools/check_ppo_parity.sh "$BEST" "881000 881001 771234" >> "$PLOG" 2>&1
PARITY_RC=$?
restore
trap - EXIT
say "parity_rc=$PARITY_RC"

# ---------- 3. 终评 ----------
# 12 对位 × 2400 局（v8 同协议，seed 995000-2）
for s in 995000 995001 995002; do
  OPP=easy FORMAT=normal ANCHOR_WORKERS=8 \
    bash tools/ppo_anchor_eval.sh "$BEST" 100 "$s" 8811 "v9_$s" "$PAIRS12" \
    > "$RUN/v9_12_$s.txt" 2>&1
  say "12pair seed=$s $(grep -o 'policy_winrate=[0-9.]*' "$RUN/v9_12_$s.txt" | head -1)"
done

# 全矩阵（与基线同协议：78 对位 × 2 向 × 20 局 × 2 seed），时间不够就跳过
FULL_ARGS=""
if [ $((HARD_END - $(date +%s))) -gt 5400 ]; then
  for s in 996000 996001 996002; do
    OPP=easy FORMAT=normal ANCHOR_WORKERS=8 \
      bash tools/ppo_anchor_eval.sh "$BEST" 20 "$s" 8811 "v9full$s" "$PAIRSALL" \
      > "$RUN/v9_full_$s.txt" 2>&1
    say "full seed=$s $(grep -o 'policy_winrate=[0-9.]*' "$RUN/v9_full_$s.txt" | head -1)"
  done
  _full_ok=0
  for s in 996000 996001 996002; do
    [ -s "$RUN/v9_full_$s.txt" ] && grep -q "EVAL_PPO" "$RUN/v9_full_$s.txt" \
      && [ -s "$RUN/base_full_$s.txt" ] && grep -q "EVAL_PPO" "$RUN/base_full_$s.txt" \
      && _full_ok=$((_full_ok + 1))
  done
  if [ "$_full_ok" -eq 3 ]; then
    FULL_ARGS="--v9-full $RUN/v9_full_*.txt --base-full $RUN/base_full_*.txt"
  fi
else
  say "skip full matrix: 剩余时间不足"
fi

# ---------- 4. 判定 ----------
# FULL_ARGS 里带 * 模式，必须关掉 pathname expansion，否则会被拆成多个参数。
set -f
$PY data/bc/v9_eval_tools.py compare --v9-12 "$RUN/v9_12_*.txt" $FULL_ARGS \
  --base12-wr "$BASE12" --parity-ok "$PARITY_RC" --json "$RUN/v9_compare.json" >> "$PLOG" 2>&1
set +f
APPLY=0
[ -f "$RUN/v9_compare.json" ] && APPLY=$($PY -c "import json;print(int(json.load(open('$RUN/v9_compare.json',encoding='utf-8'))['apply']))" 2>/dev/null || echo 0)
say "apply=$APPLY"

if [ "$PARITY_RC" = "0" ] && [ "$APPLY" = "1" ]; then
  cp -f data/policy_bc/model_ppo_std.json "data/policy_bc/_archive_model_ppo_std_v8_$(date +%Y%m%d).json" 2>/dev/null
  cp -f data/policy_bc/model_ppo_std_v9.json data/policy_bc/model_ppo_std.json
  say "=== APPLIED v9"
  echo "PIPELINE_APPLIED" >> "$PLOG"
else
  say "=== NOT APPLIED (parity=$PARITY_RC apply=$APPLY); 保留 v8"
  echo "PIPELINE_DONE" >> "$PLOG"
fi

# ---------- 5. 机器摘要 ----------
{
  echo "# PPO v9 自动摘要（$(date '+%F %T')）"
  echo
  echo "- 训练：$(grep -c '^--- wave' "$RUN/campaign.log" 2>/dev/null || echo '?') 波，$(grep -c 'PPO update' "$RUN/campaign_server.log" 2>/dev/null || echo '?') update"
  echo "- 基线全矩阵：$(grep -o 'policy_winrate=[0-9.]*' "$RUN/base_full_996000.txt" 2>/dev/null | head -1) / $(grep -o 'policy_winrate=[0-9.]*' "$RUN/base_full_996001.txt" 2>/dev/null | head -1)"
  echo "- 弱对位加权：${FOCUS_PAIRS:-none}"
  echo "- parity_rc=$PARITY_RC apply=$APPLY"
  echo
  echo '```'
  cat "$RUN/v9_compare.json" 2>/dev/null || echo 'no compare json'
  echo '```'
} > "$RUN/SUMMARY.md"

say "=== v9 pipeline end"
echo "PIPELINE_DONE" >> "$PLOG"