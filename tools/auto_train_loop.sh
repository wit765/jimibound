#!/usr/bin/env bash
# 全自动长训编排（2026-12-11）。
#
# 全功率连续：直接调 run_ppo_campaign.sh（ACTS=6 / LOW_PRIO=0 / 24h 窗口），
# 不再分 day/night。每个窗口结束后：
#   1) 对窗口 best 跑座位锚点（12 对位 × 10 局 × 双座位）；
#   2) 分数超过段 best 才更新 INIT（始终从 best 续训，不追 final）；
#   3) 每 PHASE_HOURS 小时做段末全矩阵 + 晋级闸门；
#   4) 过闸门才导出 JSON / parity / 备份 / 覆盖 model_ppo_std.json。
#
# 用法（detached）：
#   INIT=./work/ppo_std/auto_20261211/pool/bc.pt \
#   RUN_ROOT=./work/ppo_std/auto_20261211 \
#   DAYS=3 BASE_OVERALL=0.586 BASE_SECOND=0.478 \
#   nohup bash tools/auto_train_loop.sh > ./work/ppo_std/auto_20261211/loop.out 2>&1 &
#
# 停止：touch <RUN_ROOT>/STOP
set -u
cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
PY=".venv/Scripts/python.exe"
RUN_ROOT="${RUN_ROOT:-./work/ppo_std/auto_$(date +%Y%m%d)}"
INIT="${INIT:?set INIT to a starting .pt}"
DAYS="${DAYS:-3}"
PHASE_HOURS="${PHASE_HOURS:-24}"
# 全功率连续：不分 day/night，6 actor + Normal 优先级，24h 一个窗口。
FULL_ACTS="${FULL_ACTS:-6}"
WINDOW_SECONDS="${WINDOW_SECONDS:-86400}"
PROMOTE="${PROMOTE:-1}"
BASE_OVERALL="${BASE_OVERALL:-0}"
BASE_SECOND="${BASE_SECOND:-0}"
BASE_FULL="${BASE_FULL:-0}"
# 行为优先：BEHAVIOR_FIRST=1 时，promote_best 先跑反应单位/英雄行为探针；
# 探针不过即使强度够也不覆盖。MIN_* 是三把强度尺的最低要求
# （默认 = 基线 +0.5pt；行为优先可传基线 -2pt）。
BEHAVIOR_FIRST="${BEHAVIOR_FIRST:-0}"
START_PHASE="${START_PHASE:-0}"
MIN_OVERALL="${MIN_OVERALL:-}"
MIN_SECOND="${MIN_SECOND:-}"
MIN_FULL="${MIN_FULL:-}"
ANCHOR_PAIRS="${ANCHOR_PAIRS:-0,1,2,3,4,5,6,7,8,9,10,11}"
# 窗口内选段 best 的锚点局数：10 局后手噪声约 ±5pt，默认改 20 局。
WINDOW_ANCHOR_GAMES="${WINDOW_ANCHOR_GAMES:-20}"
FULL_PAIRS="${FULL_PAIRS:-$(seq -s, 0 135)}"
BC_DATA="${BC_DATA:-data/bc/std17_auto_20261211/*.jsonl.gz}"
SEED="${SEED:-882000}"
ANCHOR_PORT="${ANCHOR_PORT:-8811}"
STATUS="$RUN_ROOT/status.json"
STOP="$RUN_ROOT/STOP"
PIDF="$RUN_ROOT/auto.pid"
mkdir -p "$RUN_ROOT" "$RUN_ROOT/pool"

# 单实例
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null; then
  echo "auto loop already running pid=$(cat "$PIDF")"; exit 0
fi
echo $$ > "$PIDF"
trap 'rm -f "$PIDF"' EXIT

DEADLINE="${DEADLINE_EPOCH:-$(( $(date +%s) + DAYS * 86400 ))}"
PHASE_START=$(date +%s)
PHASE="${START_PHASE}"
WIN=0
PHASE_BEST="$INIT"
# 续跑/接续已有 best 时把它的锚点带进来，避免用一个更差的窗口覆盖它。
PHASE_SCORE="${INIT_SCORE:-0}"
PHASE_OVERALL="${INIT_OVERALL:-0}"
PHASE_SECOND="${INIT_SECOND:-0}"
PHASE_FULL="${INIT_FULL:-0}"

log() { echo "[auto $(date '+%F %T')] $*"; }
status() {
  cat > "$STATUS" <<EOF
{
  "updated_at": "$(date '+%F %T')",
  "phase": $PHASE,
  "window": $WIN,
  "phase_best": "$PHASE_BEST",
  "phase_score": $PHASE_SCORE,
  "phase_overall": $PHASE_OVERALL,
  "phase_second": $PHASE_SECOND,
  "phase_full": $PHASE_FULL,
  "base_overall": $BASE_OVERALL,
  "base_second": $BASE_SECOND,
  "promote": $PROMOTE,
  "deadline": $DEADLINE
}
EOF
}

phase_cfg() {
  case "$1" in
    0)
      HEUR_ACTORS=2; HEUR_SEATS="0,1"; FIRST_MODE="alt"; MIRROR=1
      FOCUS_DECKS=""; EXTRA_SERVER=""
      ;;
    1)
      HEUR_ACTORS=2; HEUR_SEATS="1"; FIRST_MODE="1"; MIRROR=1
      FOCUS_DECKS="含羞蓓蕾,傲之追猎者,虚空遁地兽,虚空掠夺者"
      EXTRA_SERVER=""
      ;;
    *)
      HEUR_ACTORS=2; HEUR_SEATS="0,1"; FIRST_MODE="alt"; MIRROR=1
      FOCUS_DECKS="含羞蓓蕾,傲之追猎者,虚空遁地兽,虚空掠夺者"
      EXTRA_SERVER="--lr 2e-4 --shape-score 0.01 --shape-control 0.01"
      ;;
  esac
  local pool_arg=""
  # ppo_server.py 的 --pool 只吃一个 token：逗号分隔或一个 glob 字符串。
  # 这里显式拼成逗号分隔，避免 shell 把 glob 展开成多个位置参数。
  local pool_files
  pool_files="$(ls "$RUN_ROOT"/pool/*.pt 2>/dev/null | sort | paste -sd, -)"
  if [ -n "$pool_files" ]; then
    pool_arg="--pool $pool_files --pool-prob 0.5"
  fi
  SERVER_ARGS="--belief-features=1 $pool_arg $EXTRA_SERVER"
}

parse_field() { printf '%s\n' "$1" | grep -o "$2=[0-9.]*" | head -1 | cut -d= -f2; }

## 行为探针：候选 PPO 打 30 局，确认橙狮子狗不再先拍基地、英雄会落战场。
## 用 BC_PPO_STD 让游戏内 PPO 加载候选 JSON；--format=normal 才会走标准权重。
behavior_probe() {
  local tag="$1" rel="$2"
  local sfd_trace="$RUN_ROOT/behavior_sfd_${tag}.txt"
  local hero_trace="$RUN_ROOT/behavior_hero_${tag}.txt"
  log "行为探针：sfd-025 / hero unl-120-219"
  BC_PPO_STD="$rel" AI_TRACE="$sfd_trace" \
    "$GODOT" --headless --path . --script res://tools/selfplay.gd -- \
    --a='导入 · 虚空遁地兽' --b='标准 · 傲之追猎者' --games=30 --seed=889201 \
    --strength0=ppo --strength1=easy --no-disk=1 --format=normal \
    > "$RUN_ROOT/behavior_sfd_${tag}.log" 2>&1 || true
  local sfd_line
  sfd_line="$($PY tools/probe_ai_behavior.py --trace "$sfd_trace" \
    --card sfd-025-221 2>/dev/null | head -1)"
  echo "behavior_sfd $sfd_line" >> "$RUN_ROOT/promote.log"
  local sfd_pct
  sfd_pct="$(printf '%s' "$sfd_line" | grep -o '([0-9.]*%)' | tr -d '()%')"
  if [ -z "$sfd_pct" ]; then
    # 主阶段一次都没打出 = 留手/没抽到，属于可接受行为（不是拍基地）。
    log "行为探针 sfd: 主阶段无打出（留手/未抽到）→ pass"
  elif ! awk "BEGIN{exit !($sfd_pct < 50)}"; then
    log "行为探针 fail(sfd): $sfd_line"; return 1
  fi

  BC_PPO_STD="$rel" AI_TRACE="$hero_trace" \
    "$GODOT" --headless --path . --script res://tools/selfplay.gd -- \
    --a='标准 · 傲之追猎者' --b='导入 · 虚空遁地兽' --games=30 --seed=889202 \
    --strength0=ppo --strength1=easy --no-disk=1 --format=normal \
    > "$RUN_ROOT/behavior_hero_${tag}.log" 2>&1 || true
  local hero_line hero_bf
  hero_line="$($PY tools/probe_ai_behavior.py --trace "$hero_trace" \
    --hero unl-120-219 2>/dev/null | head -1)"
  echo "behavior_hero $hero_line" >> "$RUN_ROOT/promote.log"
  hero_bf="$(printf '%s' "$hero_line" | grep -o 'bf=[0-9]*' | head -1 | cut -d= -f2)"
  if [ -z "${hero_bf:-}" ]; then
    # 英雄 30 局没出场：没有「拍基地」证据，按 pass 记录（不因样本为空卡晋级）。
    log "行为探针 hero: 未出场/未记录 → pass"
  elif [ "$hero_bf" -le 0 ]; then
    log "行为探针 fail(hero): $hero_line"; return 1
  fi
  log "行为探针 pass: $sfd_line | $hero_line"
  return 0
}

promote_best() {
  local tag="$(date +%Y%m%d_%H%M%S)"
  local cand="$RUN_ROOT/candidate.json"
  local rel="res://data/ppo_std/$(basename "$RUN_ROOT")/candidate.json"
  log "尝试晋级 $PHASE_BEST"
  if ! $PY tools/export_bc_weights.py --ckpt "$PHASE_BEST" --out "$cand" >> "$RUN_ROOT/promote.log" 2>&1; then
    log "导出失败，跳过晋级"; return 1
  fi
  local cout
  if ! cout="$($PY tools/check_bc_weights.py --ckpt "$PHASE_BEST" --json "$cand" \
      --data "$BC_DATA" --samples 16 2>&1)"; then
    printf '%s\n' "$cout" >> "$RUN_ROOT/promote.log"
    log "对账失败，跳过晋级"; return 1
  fi
  printf '%s\n' "$cout" | tee -a "$RUN_ROOT/promote.log" >/dev/null
  if ! printf '%s\n' "$cout" | grep -q "mismatch=0"; then
    log "对账 mismatch>0，跳过晋级"; return 1
  fi
  if ! A="${PARITY_A:-导入 · 虚空遁地兽}" B="${PARITY_B:-标准 · 傲之追猎者}" \
      BC_PPO_STD="$rel" bash tools/check_ppo_parity.sh "$PHASE_BEST" \
      > "$RUN_ROOT/parity.log" 2>&1; then
    log "parity 失败，跳过晋级（见 parity.log）"; return 1
  fi
  if [ "$BEHAVIOR_FIRST" = "1" ]; then
    if ! behavior_probe "$tag" "$rel"; then
      log "行为探针未过，跳过晋级"; return 1
    fi
  fi
  cp -f data/policy_bc/model_ppo_std.json \
    "data/policy_bc/_backup_model_ppo_std_${tag}.json"
  cp -f "$cand" data/policy_bc/model_ppo_std.json
  echo "$(date '+%F %T') promoted $PHASE_BEST -> model_ppo_std.json (backup ${tag})" \
    | tee -a "$RUN_ROOT/promotions.log"
  cp -f "$PHASE_BEST" "$RUN_ROOT/pool/promoted_${tag}.pt" 2>/dev/null || true
}

phase_end() {
  if [ ! -f "$PHASE_BEST" ]; then
    log "段末：没有 best，跳过"; return
  fi
  log "段 $PHASE 结束：$PHASE_BEST (seat overall=$PHASE_OVERALL second=$PHASE_SECOND score=$PHASE_SCORE)"
  # 段末用 20 局/对位重测，避免窗口内 10 局锚点的噪声影响晋级判断。
  local sout
  sout="$(OPP=easy FORMAT=normal ANCHOR_WORKERS=4 \
    bash tools/seat_anchor_eval.sh "$PHASE_BEST" 20 "$SEED" \
    "$ANCHOR_PORT" "p${PHASE}end" "$ANCHOR_PAIRS" 2>&1)"
  printf '%s\n' "$sout" | grep -E "^EVAL_SEAT|SEAT_ANCHOR_FAILED" || true
  local s_score s_overall s_second
  s_score="$(parse_field "$sout" score)"
  s_overall="$(parse_field "$sout" overall)"
  s_second="$(parse_field "$sout" second_wr)"
  [ -n "${s_score:-}" ] && PHASE_SCORE="$s_score"
  [ -n "${s_overall:-}" ] && PHASE_OVERALL="$s_overall"
  [ -n "${s_second:-}" ] && PHASE_SECOND="$s_second"
  local fout
  fout="$(OPP=easy FORMAT=normal ANCHOR_WORKERS=4 \
    bash tools/ppo_anchor_eval.sh "$PHASE_BEST" 10 "$SEED" \
    "$ANCHOR_PORT" "p${PHASE}full" "$FULL_PAIRS" 2>&1)"
  printf '%s\n' "$fout" | grep -E "EVAL_PPO|失败" || true
  PHASE_FULL="$(parse_field "$fout" policy_winrate)"
  PHASE_FULL="${PHASE_FULL:-0}"
  log "段 $PHASE 全矩阵 overall=$PHASE_FULL"
  REQ_OVERALL="${MIN_OVERALL:-$(awk -v b="$BASE_OVERALL" 'BEGIN{printf "%.4f", b+0.005}')}"
  REQ_SECOND="${MIN_SECOND:-$(awk -v b="$BASE_SECOND" 'BEGIN{printf "%.4f", b+0.005}')}"
  REQ_FULL="${MIN_FULL:-$(awk -v b="$BASE_FULL" 'BEGIN{printf "%.4f", b+0.005}')}"
  log "段 $PHASE 闸门 overall>=$REQ_OVERALL second>=$REQ_SECOND full>=$REQ_FULL behavior_first=$BEHAVIOR_FIRST"
  local ok=1
  awk "BEGIN{exit !($PHASE_OVERALL >= $REQ_OVERALL)}" || ok=0
  awk "BEGIN{exit !($PHASE_SECOND >= $REQ_SECOND)}" || ok=0
  awk "BEGIN{exit !($PHASE_FULL >= $REQ_FULL)}" || ok=0
  if [ "$ok" -eq 1 ] && [ "$PROMOTE" = "1" ]; then
    if promote_best; then log "段 $PHASE 晋级完成"; else log "段 $PHASE 未晋级"; fi
  elif [ "$ok" -eq 1 ]; then
    log "段 $PHASE 过闸门但 PROMOTE=0，保留候选"
  else
    log "段 $PHASE 未过闸门（seat/full 相对 baseline 不足 +0.5pt）"
  fi
  FINAL_PHASE="$PHASE"
  FINAL_BEST="$PHASE_BEST"
  FINAL_SCORE="$PHASE_SCORE"
  FINAL_OVERALL="$PHASE_OVERALL"
  FINAL_SECOND="$PHASE_SECOND"
  FINAL_FULL="$PHASE_FULL"
  PHASE=$((PHASE + 1))
  PHASE_START=$(date +%s)
  PHASE_SCORE=0
  PHASE_OVERALL=0
  PHASE_SECOND=0
  PHASE_FULL=0
  if [ "$PHASE" -gt 2 ]; then PHASE=2; fi
  status
}

log "start RUN_ROOT=$RUN_ROOT INIT=$INIT DAYS=$DAYS PHASE_HOURS=$PHASE_HOURS PROMOTE=$PROMOTE"
log "baseline overall=$BASE_OVERALL second=$BASE_SECOND full=$BASE_FULL"
status

while [ "$(date +%s)" -lt "$DEADLINE" ] && [ ! -f "$STOP" ]; do
  now=$(date +%s)
  if [ $((now - PHASE_START)) -ge $((PHASE_HOURS * 3600)) ]; then
    phase_end
  fi
  phase_cfg "$PHASE"
  WIN=$((WIN + 1))
  WOUT="$RUN_ROOT/p${PHASE}_w${WIN}"
  mkdir -p "$WOUT"
  # 窗口不能越过总 deadline：MAX_SECONDS 取剩余时间，STOP_EPOCH 让 campaign
  # 的 guard 到点直接收掉本波 actor（否则 24h 窗口会跨过收尾时间）。
  remaining=$(( DEADLINE - $(date +%s) ))
  win_secs="$WINDOW_SECONDS"
  [ "$remaining" -lt "$win_secs" ] && win_secs="$remaining"
  log "window p$PHASE w$WIN init=$PHASE_BEST limit=${win_secs}s"
  FORMAT=normal INIT="$PHASE_BEST" OUT="$WOUT/ppo_std.pt" LOG="$WOUT/campaign.log" \
    ACTS="$FULL_ACTS" GAMES="${GAMES:-2500}" \
    MAX_SECONDS="$win_secs" STOP_EPOCH="$DEADLINE" LOW_PRIO=0 \
    ANCHOR_EVERY="${ANCHOR_EVERY:-4}" ANCHOR_GAMES="${ANCHOR_GAMES:-20}" \
    ANCHOR_WORKERS="${ANCHOR_WORKERS:-4}" ANCHOR_PAIRS="$ANCHOR_PAIRS" \
    SEAT_ANCHOR=1 HEUR_ACTORS="$HEUR_ACTORS" HEUR_SEATS="$HEUR_SEATS" \
    MIRROR="$MIRROR" FIRST_MODE="$FIRST_MODE" FOCUS_DECKS="$FOCUS_DECKS" \
    SERVER_ARGS="$SERVER_ARGS" \
    bash tools/run_ppo_campaign.sh
  rc=$?
  if [ "$rc" -eq 3 ]; then
    log "距边界不足，sleep 60"; WIN=$((WIN - 1)); sleep 60; continue
  fi
  BEST="$WOUT/ppo_std_best.pt"
  [ -f "$BEST" ] || BEST="$WOUT/ppo_std.pt"
  if [ ! -f "$BEST" ]; then
    log "窗口没有 checkpoint（rc=$rc），sleep 30 重试"; sleep 30; continue
  fi
  log "window p$PHASE w$WIN done rc=$rc best=$BEST"
  aout="$(OPP=easy FORMAT=normal ANCHOR_WORKERS=4 \
    bash tools/seat_anchor_eval.sh "$BEST" "$WINDOW_ANCHOR_GAMES" "$SEED" \
    "$ANCHOR_PORT" "p${PHASE}w${WIN}" "$ANCHOR_PAIRS" 2>&1)"
  printf '%s\n' "$aout" | grep -E "^EVAL_SEAT|SEAT_ANCHOR_FAILED" || true
  score="$(parse_field "$aout" score)"
  overall="$(parse_field "$aout" overall)"
  second="$(parse_field "$aout" second_wr)"
  if [ -n "${score:-}" ] && awk "BEGIN{exit !($score > $PHASE_SCORE + 0.002)}"; then
    PHASE_SCORE="$score"
    PHASE_OVERALL="${overall:-0}"
    PHASE_SECOND="${second:-0}"
    cp -f "$BEST" "$RUN_ROOT/phase${PHASE}_best.pt"
    PHASE_BEST="$RUN_ROOT/phase${PHASE}_best.pt"
    cp -f "$BEST" "$RUN_ROOT/pool/p${PHASE}w${WIN}.pt" 2>/dev/null || true
    log "phase best updated score=$PHASE_SCORE overall=$PHASE_OVERALL second=$PHASE_SECOND"
  else
    log "窗口未超过段 best（score=${score:-?} <= $PHASE_SCORE）"
  fi
  status
done

final_report() {
  local f="$RUN_ROOT/FINAL_REPORT.md"
  {
    echo "# Auto train final report"
    echo
    echo "- end: $(date '+%F %T')"
    echo "- run_root: $RUN_ROOT"
    echo "- deadline: $(date -d @$DEADLINE '+%F %T')"
    echo "- final phase: ${FINAL_PHASE:-?}"
    echo "- final best: ${FINAL_BEST:-?}"
    echo "- seat overall: ${FINAL_OVERALL:-?}"
    echo "- seat second: ${FINAL_SECOND:-?}"
    echo "- seat score: ${FINAL_SCORE:-?}"
    echo "- full matrix: ${FINAL_FULL:-?}"
    echo "- behavior_first: $BEHAVIOR_FIRST"
    echo "- gate: overall>=${REQ_OVERALL:-?} second>=${REQ_SECOND:-?} full>=${REQ_FULL:-?}"
    echo
    echo "## promotions"
    cat "$RUN_ROOT/promotions.log" 2>/dev/null || echo "(none)"
    echo
    echo "## live model_ppo_std.json"
    ls -la data/policy_bc/model_ppo_std.json 2>/dev/null || echo "(missing)"
    echo
    echo "## baseline"
    echo "- overall $BASE_OVERALL / second $BASE_SECOND / full $BASE_FULL"
    echo
    echo "## logs"
    echo "- $RUN_ROOT/status.json"
    echo "- $RUN_ROOT/loop.out"
    echo "- $RUN_ROOT/parity.log"
    echo "- $RUN_ROOT/promote.log"
  } > "$f"
  # 同时落一份到主区 reports/，方便收尾后直接看。
  cp -f "$f" "./reports/auto_20261214_final.md" 2>/dev/null || true
  log "final report -> $f"
}

if [ -f "$STOP" ]; then
  log "检测到 STOP，收尾"
else
  log "到达 deadline，收尾"
fi
phase_end
status
final_report
log "auto loop end"