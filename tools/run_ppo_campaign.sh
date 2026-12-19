#!/usr/bin/env bash
# 长周期 PPO 训练：客户端多路 actor 轮转 6 个对位，服务端持续更新。
#
#   MAX_SECONDS=25200 WAVES=40 ACCTS=6 GAMES=2500 \
#     bash tools/run_ppo_campaign.sh
#
# - 推理 CPU（批量 1 最快）、更新 GPU（单次 <1s）；
# - 每个 wave 6 路 actor，其中一路对纯启发式（policy-side=0），其余自对弈；
# - 对位按 wave 轮转，覆盖全部 8 组卡组（含沙漠死神 / 虚空掠夺者）；
# - MAX_SECONDS 到点后停止，最终权重在 --out，历史快照在 *_u<update>.pt。
#
# P1 训练循环卫生：
#   ANCHOR_EVERY=5   每 5 个 wave 跑一次固定锚点（0=关闭，默认 0）
#   ANCHOR_GAMES=60  每个对位方向局数（总对局 = ×12；默认 60 → 720 局）
#   ANCHOR_SEED=882000 / ANCHOR_PORT=8801
#   结束后按锚点选 best，复制到 <out>_best.pt（不自动覆盖 --out）。

set -u
cd "$(dirname "$0")/.."
# 项目根：actor 必须和 server 读同一份 scripts/（schema 2 迁移期间 live 树与
# 冻结快照的观测维度不同，硬编码 . 会让快照训练拿到错维观测而静默卡死）。
PROJ="$(pwd -W 2>/dev/null || pwd)"

GODOT="${GODOT:-godot}"
PORT="${PORT:-5600}"
# FORMAT=normal 用标准 5 套合法卡组；wild 保持历史对位。
FORMAT="${FORMAT:-wild}"
# 启发式对手档位：新标准档 = easy（完整启发式）；旧口径可用 OPP=normal 复现。
OPP="${OPP:-easy}"
if [ "$FORMAT" = "normal" ]; then
  INIT="${INIT:-data/bc/bc_model_std.pt}"
  OUT="${OUT:-data/ppo_std/ppo_std.pt}"
  LOG="${LOG:-data/ppo_std/campaign.log}"
else
  INIT="${INIT:-data/ppo/ppo_run3.pt}"
  OUT="${OUT:-data/ppo/ppo_long.pt}"
  LOG="${LOG:-data/ppo/campaign.log}"
fi
OUTDIR="$(dirname "$OUT")"
SERVER_LOG="$OUTDIR/campaign_server.log"
MAX_SECONDS="${MAX_SECONDS:-25200}"
WAVES="${WAVES:-40}"
GAMES="${GAMES:-2500}"
ACTS="${ACTS:-6}"
# 一个 wave 里有多少路 actor 专门对启发式（其余自对弈）。默认 1/6；
# v8 起可调高（如 ACTS=8 HEUR_ACTORS=2）直接优化锚点口径。
HEUR_ACTORS="${HEUR_ACTORS:-1}"
# 2026-12-04 后手短板：HEUR_SEATS=0,1 → 前 HEUR_ACTORS 路里按座位固定先/后手
# （side0 先手、side1 后手；传 0/1，传 alt 保持按局交替）。空 = 旧口径（side0 + alt）。
HEUR_SEATS="${HEUR_SEATS:-}"
# MIRROR=1：把「同卡组镜像」对位追加进训练轮转，抵消卡组强度、放大决策差异。
MIRROR="${MIRROR:-0}"
# 自对弈 actor 的先手模式（alt|0|1）；固定 0 用于把训练集中在某个座位。
FIRST_MODE="${FIRST_MODE:-alt}"
# SEAT_ANCHOR=1：周期锚点改跑「固定先手 + 固定后手」两次，按后手为主选 best。
SEAT_ANCHOR="${SEAT_ANCHOR:-0}"
NEW_PENDING="${NEW_PENDING:-1}"
export NEW_PENDING   # 0 = 旧待决集（Phase 1）
SERVER_ARGS="${SERVER_ARGS:-}"   # 追加给 ppo_server.py 的参数（对手池 / 参考 KL 等）
LOW_PRIO="${LOW_PRIO:-0}"            # 1 = actor/server 设为 BelowNormal（工作时段）
STOP_EPOCH="${STOP_EPOCH:-0}"        # >0 = 到该 epoch 硬停当前 wave（工作时段边界）
ANCHOR_WORKERS="${ANCHOR_WORKERS:-4}"
DEVICE="${DEVICE:-cpu}"
TRAIN_DEVICE="${TRAIN_DEVICE:-cuda}"
PS_EXE="/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
# 工作时段护栏提示：直接绕过 train_slot.sh 跑全性能长训时至少提醒一次。
_now_min=$(( $(date +%-H) * 60 + $(date +%-M) ))
if [ "$_now_min" -ge 510 ] && [ "$_now_min" -lt 1080 ] \
    && [ "${ACTS:-6}" -ge 6 ] && [ "${LOW_PRIO:-0}" != "1" ] \
    && [ "${STOP_EPOCH:-0}" -eq 0 ] && [ "${MAX_SECONDS:-0}" -gt 3600 ]; then
  echo "⚠ 工作时段（08:30-18:00）启动 ${ACTS} actor 全性能长跑；建议改用 tools/train_slot.sh day / short。" >&2
fi
low_prio() {
  [ "${LOW_PRIO:-0}" = "1" ] || return 0
  local pid="${1:-}"
  [ -n "$pid" ] || return 0
  [ -x "$PS_EXE" ] || return 0
  "$PS_EXE" -NoProfile -Command \
    "try { (Get-Process -Id $pid).PriorityClass = 'BelowNormal' } catch {}" \
    >/dev/null 2>&1 || true
}
ANCHOR_EVERY="${ANCHOR_EVERY:-0}"   # 每 N 个 wave 跑固定锚点（0=关闭）
ANCHOR_GAMES="${ANCHOR_GAMES:-60}"  # 每个对位方向局数，总对局 = ×12
ANCHOR_SEED="${ANCHOR_SEED:-882000}"
ANCHOR_PORT="${ANCHOR_PORT:-8801}"
ANCHOR_PAIRS="${ANCHOR_PAIRS:-}"       # 空 = 按格式取默认；新卡组用 6,7
CAMPAIGN_TAG="${CAMPAIGN_TAG:-$(basename "$OUT" .pt)}"
BEST_OUT="${BEST_OUT:-${OUT%.pt}_best.pt}"
best_wr=0
best_score=0
best_second=0
best_first=0
best_ckpt=""

WILD_PAIRS=(
  "虚空之女|腕豪"
  "无极剑圣|诡术妖姬"
  "虚空遁地兽|刀锋舞者"
  "虚空之女|诡术妖姬"
  "腕豪|虚空遁地兽"
  "刀锋舞者|无极剑圣"
  # 2026-11-21：新卡组沙漠死神加入轮转（三条对位，覆盖快攻/控制/中速）
  "沙漠死神|腕豪"
  "沙漠死神|虚空之女"
  "沙漠死神|无极剑圣"
  # 2026-11-23：虚空掠夺者加入轮转（快攻/中速/控制三条对位）
  "虚空掠夺者|腕豪"
  "虚空掠夺者|虚空之女"
  "虚空掠夺者|诡术妖姬"
)

# 标准禁卡表（2026-11-23）下合法 10 套（可见卡组全集）：
# 腕豪 / 虚空遁地兽 / 沙漠死神 / 皎月女神 / 虚空掠夺者 /
# 荒漠屠夫 / 傲之追猎者 / 山隐之焰 / 含羞蓓蕾 / 虚空之女。
# 90 个有向对位，保证每套牌两侧都覆盖。最后一腿对启发式固定坐 side0，
# 有向表让每套牌都能轮到一次「策略先手 vs 启发式」。
STD_PAIRS=(
  "腕豪|虚空遁地兽" "腕豪|沙漠死神" "腕豪|皎月女神" "腕豪|虚空掠夺者" "腕豪|荒漠屠夫" "腕豪|傲之追猎者" "腕豪|山隐之焰" "腕豪|含羞蓓蕾" "腕豪|虚空之女"
  "虚空遁地兽|腕豪" "虚空遁地兽|沙漠死神" "虚空遁地兽|皎月女神" "虚空遁地兽|虚空掠夺者" "虚空遁地兽|荒漠屠夫" "虚空遁地兽|傲之追猎者" "虚空遁地兽|山隐之焰" "虚空遁地兽|含羞蓓蕾" "虚空遁地兽|虚空之女"
  "沙漠死神|腕豪" "沙漠死神|虚空遁地兽" "沙漠死神|皎月女神" "沙漠死神|虚空掠夺者" "沙漠死神|荒漠屠夫" "沙漠死神|傲之追猎者" "沙漠死神|山隐之焰" "沙漠死神|含羞蓓蕾" "沙漠死神|虚空之女"
  "皎月女神|腕豪" "皎月女神|虚空遁地兽" "皎月女神|沙漠死神" "皎月女神|虚空掠夺者" "皎月女神|荒漠屠夫" "皎月女神|傲之追猎者" "皎月女神|山隐之焰" "皎月女神|含羞蓓蕾" "皎月女神|虚空之女"
  "虚空掠夺者|腕豪" "虚空掠夺者|虚空遁地兽" "虚空掠夺者|沙漠死神" "虚空掠夺者|皎月女神" "虚空掠夺者|荒漠屠夫" "虚空掠夺者|傲之追猎者" "虚空掠夺者|山隐之焰" "虚空掠夺者|含羞蓓蕾" "虚空掠夺者|虚空之女"
  "荒漠屠夫|腕豪" "荒漠屠夫|虚空遁地兽" "荒漠屠夫|沙漠死神" "荒漠屠夫|皎月女神" "荒漠屠夫|虚空掠夺者" "荒漠屠夫|傲之追猎者" "荒漠屠夫|山隐之焰" "荒漠屠夫|含羞蓓蕾" "荒漠屠夫|虚空之女"
  "傲之追猎者|腕豪" "傲之追猎者|虚空遁地兽" "傲之追猎者|沙漠死神" "傲之追猎者|皎月女神" "傲之追猎者|虚空掠夺者" "傲之追猎者|荒漠屠夫" "傲之追猎者|山隐之焰" "傲之追猎者|含羞蓓蕾" "傲之追猎者|虚空之女"
  "山隐之焰|腕豪" "山隐之焰|虚空遁地兽" "山隐之焰|沙漠死神" "山隐之焰|皎月女神" "山隐之焰|虚空掠夺者" "山隐之焰|荒漠屠夫" "山隐之焰|傲之追猎者" "山隐之焰|含羞蓓蕾" "山隐之焰|虚空之女"
  "含羞蓓蕾|腕豪" "含羞蓓蕾|虚空遁地兽" "含羞蓓蕾|沙漠死神" "含羞蓓蕾|皎月女神" "含羞蓓蕾|虚空掠夺者" "含羞蓓蕾|荒漠屠夫" "含羞蓓蕾|傲之追猎者" "含羞蓓蕾|山隐之焰" "含羞蓓蕾|虚空之女"
  "虚空之女|腕豪" "虚空之女|虚空遁地兽" "虚空之女|沙漠死神" "虚空之女|皎月女神" "虚空之女|虚空掠夺者" "虚空之女|荒漠屠夫" "虚空之女|傲之追猎者" "虚空之女|山隐之焰" "虚空之女|含羞蓓蕾"
)

# 2026-11-26：标准 13 套矩阵（10 旧 + 3 新导入），13×12 = 156 有向对位。
STD_DECKS=("腕豪" "虚空遁地兽" "沙漠死神" "标准 · 皎月女神" "虚空掠夺者" "荒漠屠夫" "傲之追猎者"
  "山隐之焰" "含羞蓓蕾" "虚空之女" "沙漠皇帝" "愁云使者" "痛苦之拥"
  "标准 · 无极剑圣" "黑暗之女" "无双剑姬" "标准 · 诡术妖姬")
STD_PAIRS=()
for _a in "${STD_DECKS[@]}"; do
  for _b in "${STD_DECKS[@]}"; do
    [ "$_a" = "$_b" ] || STD_PAIRS+=("$_a|$_b")
  done
done

if [ "$FORMAT" = "normal" ]; then
  PAIRS=("${STD_PAIRS[@]}")
  # 17 套全矩阵（272 有向对位）；锚点默认抽查前 12 条，v10 长训用 0..271。
  [ -z "$ANCHOR_PAIRS" ] && ANCHOR_PAIRS="0,1,2,3,4,5,6,7,8,9,10,11"
else
  PAIRS=("${WILD_PAIRS[@]}")
fi

# PAIRS_OVERRIDE=甲|乙,丙|丁：只训练这些有向对位（新卡组 focused 用）。
# 空 = 保持原矩阵；不追加 FOCUS 权重，完全替换。
PAIRS_OVERRIDE="${PAIRS_OVERRIDE:-}"
if [ -n "$PAIRS_OVERRIDE" ]; then
  IFS=',' read -r -a PAIRS <<< "$PAIRS_OVERRIDE"
  echo "=== pairs override: ${#PAIRS[@]} pairings"
fi

# FOCUS_DECKS=甲,乙：把含这些卡组的对位再追加一遍，提高弱对位的采样权重。
# 只影响训练轮转，不动锚点/评估口径；空 = 保持原均匀轮转。
FOCUS_DECKS="${FOCUS_DECKS:-}"
if [ -n "$FOCUS_DECKS" ]; then
  IFS=',' read -r -a _focus_decks <<< "$FOCUS_DECKS"
  _focus_pairs=()
  for _pair in "${PAIRS[@]}"; do
    _pa="${_pair%%|*}"
    _pb="${_pair##*|}"
    for _fd in "${_focus_decks[@]}"; do
      if [ "$_pa" = "$_fd" ] || [ "$_pb" = "$_fd" ]; then
        _focus_pairs+=("$_pair")
        break
      fi
    done
  done
  PAIRS+=("${_focus_pairs[@]}")
  echo "=== focus decks: ${FOCUS_DECKS} (+${#_focus_pairs[@]} pairings, total ${#PAIRS[@]})"
fi

# FOCUS_PAIRS=甲|乙,丙|丁：按「有向对位」精确追加权重（v9 起，配合全矩阵弱对位）。
# 只影响训练轮转；重复项会重复追加（= 更高权重）。不在矩阵内的名字会告警并跳过。
FOCUS_PAIRS="${FOCUS_PAIRS:-}"
if [ -n "$FOCUS_PAIRS" ]; then
  IFS=',' read -r -a _focus_pairs_env <<< "$FOCUS_PAIRS"
  _fp_added=0
  for _fp in "${_focus_pairs_env[@]}"; do
    _fp_ok=0
    for _pair in "${PAIRS[@]}"; do
      [ "$_pair" = "$_fp" ] && { _fp_ok=1; break; }
    done
    if [ "$_fp_ok" = "1" ]; then
      PAIRS+=("$_fp")
      _fp_added=$((_fp_added + 1))
    else
      echo "=== focus pair not in matrix: $_fp" >&2
    fi
  done
  echo "=== focus pairs: +${_fp_added} (total ${#PAIRS[@]})"
fi

# 同卡组镜像：每套牌追加一条 "甲|甲"，让策略在对称卡组下练决策，
# 不再只靠「我牌比你好」赢。wild 没有固定卡表，用对位里出现过的名字去重。
if [ "$MIRROR" = "1" ]; then
  _mirror_decks=()
  if [ "$FORMAT" = "normal" ]; then
    _mirror_decks=("${STD_DECKS[@]}")
  else
    for _p in "${PAIRS[@]}"; do
      _mirror_decks+=("${_p%%|*}")
      _mirror_decks+=("${_p##*|}")
    done
    # 去重（bash 关联数组）
    declare -A _seen=()
    _uniq=()
    for _m in "${_mirror_decks[@]}"; do
      [ -n "${_seen[$_m]:-}" ] && continue
      _seen[$_m]=1
      _uniq+=("$_m")
    done
    _mirror_decks=("${_uniq[@]}")
    unset _seen
  fi
  for _m in "${_mirror_decks[@]}"; do
    PAIRS+=("${_m}|${_m}")
  done
  echo "=== mirror pairs: +${#_mirror_decks[@]} (total ${#PAIRS[@]})"
fi

mkdir -p "$OUTDIR"
: > "$SERVER_LOG"
GIT_HASH="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
cat > "$OUTDIR/manifest.json" <<EOF
{
  "started_at": "$(date '+%F %T')",
  "git": "$GIT_HASH",
  "init": "$INIT",
  "out": "$OUT",
  "format": "$FORMAT",
  "opp": "$OPP",
  "acts": $ACTS,
  "games": $GAMES,
  "max_seconds": $MAX_SECONDS,
  "waves": $WAVES,
  "anchor_every": $ANCHOR_EVERY,
  "anchor_games": $ANCHOR_GAMES,
  "anchor_pairs": "$ANCHOR_PAIRS",
  "anchor_workers": $ANCHOR_WORKERS,
  "server_args": "$SERVER_ARGS",
  "device": "$DEVICE",
  "train_device": "$TRAIN_DEVICE",
  "low_prio": $LOW_PRIO,
  "pairs": ${#PAIRS[@]},
  "heur_actors": $HEUR_ACTORS,
  "heur_seats": "$HEUR_SEATS",
  "mirror": $MIRROR,
  "first_mode": "$FIRST_MODE",
  "seat_anchor": $SEAT_ANCHOR,
  "focus_decks": "$FOCUS_DECKS",
  "focus_pairs": "$FOCUS_PAIRS",
  "new_pending": "$NEW_PENDING"
}
EOF
echo "=== campaign start $(date '+%F %T') max=${MAX_SECONDS}s waves=${WAVES} init=${INIT} out=${OUT} git=${GIT_HASH}" | tee -a "$LOG"

# batch-window=0：不额外等窗口，只合并「已经排队」的请求。CPU 单条推理约
# 0.8ms，为合批再等 1–2ms 反而更慢；实测 4 路 actor 时 last_batch 仍常为 1。
.venv/Scripts/python.exe -u tools/ppo_server.py \
  --init "$INIT" --port "$PORT" --device "$DEVICE" --train-device "$TRAIN_DEVICE" \
  --rollout-decisions 8192 --batch-window-ms 0 \
  --snapshot-every 40 --out "$OUT" $SERVER_ARGS >> "$SERVER_LOG" 2>&1 &
SERVER_PID=$!
low_prio "$SERVER_PID"
sleep 8

anchor_eval() { # $1=标签；评估当前 --out 并记录 best
  local tag="$1"
  local snap="$OUTDIR/anchor_${CAMPAIGN_TAG}_${tag}.pt"
  sleep 1
  cp -f "$OUT" "$snap" 2>/dev/null || return 0
  local aout
  if [ "$SEAT_ANCHOR" = "1" ]; then
    # 座位拆分：后手为主选 best（0.7*second + 0.3*first），避免双向平均掩盖后手短板。
    aout="$(OPP="$OPP" FORMAT="$FORMAT" ANCHOR_WORKERS="$ANCHOR_WORKERS" \
      bash tools/seat_anchor_eval.sh "$snap" "$ANCHOR_GAMES" \
      "$ANCHOR_SEED" "$ANCHOR_PORT" "${CAMPAIGN_TAG}_${tag}" "$ANCHOR_PAIRS")"
    printf '%s\n' "$aout" | tee -a "$LOG" | grep -E "EVAL_SEAT|SEAT_ANCHOR_FAILED" || true
    local asec afst aov asco
    asec="$(printf '%s\n' "$aout" | grep -o 'second_wr=[0-9.]*' | head -1 | cut -d= -f2)"
    afst="$(printf '%s\n' "$aout" | grep -o 'first_wr=[0-9.]*' | head -1 | cut -d= -f2)"
    aov="$(printf '%s\n' "$aout" | grep -o 'overall=[0-9.]*' | head -1 | cut -d= -f2)"
    asco="$(printf '%s\n' "$aout" | grep -o 'score=[0-9.]*' | head -1 | cut -d= -f2)"
    if [ -n "$asco" ] && awk "BEGIN{exit !($asco > $best_score)}"; then
      best_score="$asco"
      best_second="${asec:-0}"
      best_first="${afst:-0}"
      best_wr="${aov:-0}"
      best_ckpt="$snap"
    fi
    echo "--- seat anchor ${tag} first=${afst:-?} second=${asec:-?} overall=${aov:-?} score=${asco:-?} best_score=${best_score} (${best_ckpt:-none})" | tee -a "$LOG"
    return 0
  fi
  aout="$(OPP="$OPP" FORMAT="$FORMAT" ANCHOR_WORKERS="$ANCHOR_WORKERS" \
    bash tools/ppo_anchor_eval.sh "$snap" "$ANCHOR_GAMES" \
    "$ANCHOR_SEED" "$ANCHOR_PORT" "${CAMPAIGN_TAG}_${tag}" "$ANCHOR_PAIRS")"
  printf '%s\n' "$aout" | tee -a "$LOG" | grep -E "EVAL_PPO|失败" || true
  local awr
  awr="$(printf '%s\n' "$aout" | grep -o 'policy_winrate=[0-9.]*' | head -1 | cut -d= -f2)"
  if [ -n "$awr" ] && awk "BEGIN{exit !($awr > $best_wr)}"; then
    best_wr="$awr"
    best_ckpt="$snap"
  fi
  echo "--- anchor ${tag} wr=${awr:-?} best=${best_wr} (${best_ckpt:-none})" | tee -a "$LOG"
}

start=$(date +%s)
# 硬停时刻 = min(MAX_SECONDS 到点, STOP_EPOCH)。旧逻辑只在 wave 起点检查
# MAX_SECONDS，最后一路 actor 慢时会整波拖过 deadline；现在到点直接收掉本波 actor。
guard_until=$((start + MAX_SECONDS))
if [ "${STOP_EPOCH:-0}" -gt 0 ] && [ "$STOP_EPOCH" -lt "$guard_until" ]; then
  guard_until="$STOP_EPOCH"
fi
w=0
while [ "$w" -lt "$WAVES" ]; do
  now=$(date +%s)
  if [ $((now - start)) -ge "$MAX_SECONDS" ]; then
    echo "=== deadline reached" | tee -a "$LOG"
    break
  fi
  w=$((w + 1))
  echo "--- wave $w start $(date '+%T')" | tee -a "$LOG"
  pids=()
  for i in $(seq 0 $((ACTS - 1))); do
    # 2026-11-29 修复：旧写法 (w+i) 每波只前进 1 条，8 路 actor 跑 9 波只覆盖
    # 16 条对位（v8 日志实测），其余对位从未训练、FOCUS 追加项也永远轮不到。
    # 每波前进 ACTS 条，一轮约覆盖整个 PAIRS 列表。
    idx=$((((w - 1) * ACTS + i) % ${#PAIRS[@]}))
    pair="${PAIRS[$idx]}"
    a="${pair%%|*}"
    b="${pair##*|}"
    seed=$((1200000 + w * 10000 + i * 100))
    first="$FIRST_MODE"
    if [ "$i" -ge $((ACTS - HEUR_ACTORS)) ]; then
      # 对启发式的 actor：默认旧口径（策略 side0 + 按局交替先手）。
      # HEUR_SEATS 非空时按座位固定：0=策略先手，1=策略后手（side0 先手）。
      ps=0
      opp="$OPP"
      if [ -n "$HEUR_SEATS" ]; then
        hidx=$((i - (ACTS - HEUR_ACTORS)))
        IFS=',' read -r -a _seat_list <<< "$HEUR_SEATS"
        if [ "$hidx" -lt "${#_seat_list[@]}" ]; then
          _seat="${_seat_list[$hidx]}"
          if [ "$_seat" = "0" ] || [ "$_seat" = "1" ]; then
            ps="$_seat"
            first=0
          fi
        fi
      fi
    else
      ps=both
      opp="$OPP"
    fi
    "$GODOT" --headless --path "$PROJ" --script res://tools/ppo_actor.gd -- \
      --a="$a" --b="$b" --games="$GAMES" --seed="$seed" \
      --policy-side="$ps" --opp="$opp" --first="$first" --port="$PORT" --format="$FORMAT" --new-pending="$NEW_PENDING" \
      >> "$OUTDIR/wave_${w}_${i}.log" 2>&1 &
    apid=$!
    low_prio "$apid"
    pids+=($apid)
  done
  # 硬停：到 deadline / STOP_EPOCH 直接收掉本波 actor，避免慢 actor 拖过时间盒。
  guard_pid=""
  if [ "$guard_until" -gt 0 ]; then
    (
      while [ "$(date +%s)" -lt "$guard_until" ]; do sleep 15; done
      for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done
    ) &
    guard_pid=$!
  fi
  # 只等 actor，不要 wait 所有后台作业（服务端也在后台）。
  for pid in "${pids[@]}"; do
    wait "$pid" 2>/dev/null
  done
  if [ -n "$guard_pid" ]; then
    kill "$guard_pid" 2>/dev/null
    wait "$guard_pid" 2>/dev/null
  fi
  ups=$(grep -c "PPO update" "$SERVER_LOG" 2>/dev/null || true)
  ups=${ups:-0}
  echo "--- wave $w done $(date '+%T') updates=${ups}" | tee -a "$LOG"
  if [ "$(date +%s)" -ge "$guard_until" ]; then
    echo "=== deadline/stop reached" | tee -a "$LOG"
    break
  fi
  # 周期固定锚点：OUT 每更新都会覆盖，先复制成独立快照再评估。
  if [ "$ANCHOR_EVERY" -gt 0 ] && [ $((w % ANCHOR_EVERY)) -eq 0 ] && [ -f "$OUT" ]; then
    anchor_eval "w${w}"
  fi
done

kill "$SERVER_PID" 2>/dev/null
wait "$SERVER_PID" 2>/dev/null
echo "=== campaign end $(date '+%F %T') waves=${w}" | tee -a "$LOG"

# 收尾锚点 + best-checkpoint 选择：final 不一定最好（8h 实测末段漂移 2.9pt）。
if [ "$ANCHOR_EVERY" -gt 0 ] && [ -f "$OUT" ]; then
  anchor_eval final
  if [ -n "$best_ckpt" ] && [ -f "$best_ckpt" ]; then
    cp -f "$best_ckpt" "$BEST_OUT"
    echo "=== best checkpoint ${best_ckpt} wr=${best_wr} first=${best_first} second=${best_second} score=${best_score} -> ${BEST_OUT}" | tee -a "$LOG"
  fi
fi
ls -la "$OUTDIR"/*.pt 2>/dev/null | tail -5 | tee -a "$LOG" || true