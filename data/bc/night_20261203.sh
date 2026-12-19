#!/usr/bin/env bash
# 2026-12-03 夜间长训：BC 重导/重训（当前老师）→ PPO 长训（从新 BC 起步）。
#   BC：标准 17 套（wild 不参与 AI 训练），36 epochs，导出 JSON 并对账；
#   PPO：18:xx 起步，跑到次日 05:45（全性能窗口 18:00–08:30 内），
#        8 actor（6 自对弈 + 2 easy）+ 看门狗；结束后只导出/parity/锚点，不自动换装。
# 启动：bash data/bc/night_20261203.sh（由 _launch_night_20261203.sh 延迟 10 分钟拉起）
set -u
cd .
PY=.venv/Scripts/python.exe
TAG=night_20261203
STD=data/bc/std_$TAG
CKPT=data/bc/bc_model_$TAG.pt
BCJSON=data/policy_bc/model_bc_std_$TAG.json
RUN=data/ppo_std/v11_$TAG/long
PLOG=data/bc/${TAG}_pipeline.log
mkdir -p "$STD" "$RUN"
: > "$PLOG"
say() { echo "[$(date '+%F %T')] $*" >> "$PLOG"; }
say "=== night pipeline start pid=$$"

# ---------- 1) BC 数据：标准 17 套 ----------
say "=== std17 export start"
STD17=1 STRENGTH=easy FORMAT=normal PENDING=1 GAMES_PER_PAIR=80 SHARDS=4 WORKERS=8 \
  SEED=20261204 OUTDIR="$STD" \
  node tools/export_bc_multi.js > "data/bc/std_${TAG}_export.log" 2>&1
rc=$?
say "STD17_EXPORT_EXIT=$rc"
if [ "$rc" -ne 0 ]; then say "=== PIPELINE_ABORT: std17 export"; exit 1; fi


# ---------- 3) BC 训练 ----------
say "=== bc train start ($CKPT)"
$PY tools/train_bc.py \
  --data "$STD/*.jsonl.gz" \
  --max-rows 1250000 --max-per-shard 1100,3000 --epochs 36 --batch 256 \
  --lr 1e-3 --lr-sched cos --device cuda \
  --out "$CKPT" >> "$PLOG" 2>&1
rc=$?
say "TRAIN_EXIT=$rc"
if [ "$rc" -ne 0 ]; then say "=== PIPELINE_ABORT: bc train"; exit 1; fi

# ---------- 4) BC 导出权重 / 对账 ----------
say "=== export bc weights"
$PY tools/export_bc_weights.py --ckpt "$CKPT" --out "$BCJSON" >> "$PLOG" 2>&1
say "EXPORT_BC_WEIGHTS_EXIT=$?"
$PY tools/check_bc_weights.py --ckpt "$CKPT" --json "$BCJSON" \
  --data "$STD/*.jsonl.gz" --samples 24 \
  --out "data/bc/_infer_sample_${TAG}.json" >> "$PLOG" 2>&1
say "CHECK_BC_WEIGHTS_EXIT=$?"

# ---------- 5) PPO 长训（从新 BC 起步） ----------
DEADLINE=$(date -d 'tomorrow 05:45' +%s)
NOW=$(date +%s)
MAX_SECONDS=$((DEADLINE - NOW))
[ "$MAX_SECONDS" -lt 3600 ] && MAX_SECONDS=3600
say "=== ppo start max=${MAX_SECONDS}s until=$(date -d @$DEADLINE '+%F %T')"

POOL="data/ppo_std/v10_20261130/long/anchor_ppo_std_w4.pt"
POOL="$POOL,data/ppo_std/v10_20261130/long/anchor_ppo_std_w8.pt"
POOL="$POOL,data/ppo_std/v10_20261130/long/anchor_ppo_std_w12.pt"
POOL="$POOL,data/ppo_std/v10_20261130/long/anchor_ppo_std_w16.pt"
POOL="$POOL,data/ppo_std/v10_20261130/long/anchor_ppo_std_w20.pt"
POOL="$POOL,data/ppo_std/v10_20261130/long/anchor_ppo_std_w24.pt"
POOL="$POOL,data/ppo_std/v10_20261130/long/anchor_ppo_std_w28.pt"
POOL="$POOL,data/ppo_std/v10_20261130/long/ppo_std_best.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/anchor_ppo_std_w4.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/anchor_ppo_std_w8.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/anchor_ppo_std_w12.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/anchor_ppo_std_w16.pt"
POOL="$POOL,data/ppo_std/v9_20261129/long/ppo_std_best.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w4.pt"
POOL="$POOL,data/ppo_std/v8_focus_20261129/long/anchor_ppo_std_w8.pt"
POOL="$POOL,data/ppo_std/v7_long_20261128/long/anchor_ppo_std_w20.pt"
POOL="$POOL,data/ppo_std/v6_mull_20261127/gate_guarded/ppo_std_best.pt"

INIT="$CKPT" OUT="$RUN/ppo_std.pt" LOG="$RUN/campaign.log" \
FORMAT=normal OPP=easy ACTS=8 HEUR_ACTORS=2 GAMES=2500 WAVES=99 \
MAX_SECONDS="$MAX_SECONDS" \
ANCHOR_EVERY=2 ANCHOR_GAMES=10 ANCHOR_WORKERS=4 ANCHOR_PAIRS="0,1,2,3,4,5,6,7,8,9,10,11" \
NEW_PENDING=1 \
SERVER_ARGS="--lr 2e-4 --pool=$POOL --pool-prob=0.35 --pool-seed=20261203" \
bash tools/run_ppo_campaign.sh > "$RUN/run.out" 2>&1 &
CAMPAIGN_PID=$!
say "campaign pid=$CAMPAIGN_PID"

# 等 server 起来再挂看门狗。
for _i in $(seq 1 90); do
  if $PY tools/train_ctl.py status 2>/dev/null | grep -q '"ppo": true'; then break; fi
  sleep 2
done
mkdir -p "$RUN/watchdog"
cat > "$RUN/watchdog/status.json" <<EOF
{"out":"$RUN/ppo_std.pt","init":"$CKPT","format":"normal","acts":8,
 "games":2500,"anchor_every":2,"anchor_games":10,"anchor_workers":4,
 "new_pending":1,"waves":99,"deadline":$DEADLINE,"restarts":0,"history":[]}
EOF
$PY tools/train_watchdog.py --loop --run-dir "$RUN" --interval 60 --max-restarts 3 \
  >> "$RUN/watchdog.out" 2>&1 &
WD_PID=$!
say "watchdog pid=$WD_PID"

# 等训练结束（截止后最多再等 45 分钟）。
WAIT_LIMIT=$((DEADLINE + 2700))
while [ "$(date +%s)" -lt "$WAIT_LIMIT" ]; do
  if [ "$(date +%s)" -ge $((DEADLINE - 1800)) ] \
     && grep -q "=== campaign end" "$RUN/campaign.log" 2>/dev/null; then
    break
  fi
  sleep 60
done
kill "$WD_PID" 2>/dev/null
say "training wait over; end_lines=$(grep -c '=== campaign end' "$RUN/campaign.log" 2>/dev/null || echo 0)"

for _i in $(seq 1 30); do
  [ -f "$RUN/ppo_std_best.pt" ] && break
  sleep 60
done
BEST="$RUN/ppo_std_best.pt"
[ -f "$BEST" ] || BEST="$RUN/ppo_std.pt"
say "best=$BEST"
if [ ! -s "$BEST" ]; then
  say "=== PIPELINE_ABORT: no checkpoint"
  exit 1
fi

# ---------- 6) 导出 + parity + 12 对位锚点（只报告，不换装） ----------
PPOJSON="data/policy_bc/model_ppo_std_${TAG}.json"
$PY tools/export_bc_weights.py --ckpt "$BEST" --out "$PPOJSON" >> "$PLOG" 2>&1
EXPORT_RC=$?
say "EXPORT_PPO_WEIGHTS_EXIT=$EXPORT_RC"
if [ "$EXPORT_RC" != "0" ] || [ ! -s "$PPOJSON" ]; then
  say "=== PIPELINE_ABORT: ppo export"
  exit 1
fi

BK=$(mktemp /tmp/ppo_night_bk.XXXXXX)
cp -f data/policy_bc/model_ppo_std.json "$BK"
restore() { cp -f "$BK" data/policy_bc/model_ppo_std.json 2>/dev/null; rm -f "$BK"; }
trap restore EXIT
cp -f "$PPOJSON" data/policy_bc/model_ppo_std.json
OPP=easy bash tools/check_ppo_parity.sh "$BEST" "881000 881001 771234" >> "$PLOG" 2>&1
PARITY_RC=$?
restore
trap - EXIT
say "PARITY_RC=$PARITY_RC"

PAIRS12="0,4,7,9,30,35,39,42,44,45,75,77"
for s in 995000 995001 995002; do
  OPP=easy FORMAT=normal ANCHOR_WORKERS=8 \
    bash tools/ppo_anchor_eval.sh "$BEST" 100 "$s" 8811 "${TAG}_$s" "$PAIRS12" \
    > "$RUN/night_12_$s.txt" 2>&1
  say "12pair seed=$s $(grep -o 'policy_winrate=[0-9.]*' "$RUN/night_12_$s.txt" | head -1)"
done

# v10 现役同协议基线（1 seed，候选要 3 seed；差距明显时再看）。
V10BEST="data/ppo_std/v10_20261130/long/ppo_std_best.pt"
if [ -s "$V10BEST" ]; then
  OPP=easy FORMAT=normal ANCHOR_WORKERS=8 \
    bash tools/ppo_anchor_eval.sh "$V10BEST" 100 995000 8812 "v10base_995000" "$PAIRS12" \
    > "$RUN/v10_base_12_995000.txt" 2>&1
  say "v10base seed=995000 $(grep -o 'policy_winrate=[0-9.]*' "$RUN/v10_base_12_995000.txt" | head -1)"
fi
say "=== PIPELINE_DONE (candidate=$PPOJSON, not applied)"
echo "PIPELINE_DONE" >> "$PLOG"