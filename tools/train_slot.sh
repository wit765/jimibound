#!/usr/bin/env bash
# 训练时段调度：按本地时间选择资源档位，再调用 run_ppo_campaign.sh。
#
#   bash tools/train_slot.sh short   # 短训练：6 actor，默认 30 分钟，随时可跑
#   bash tools/train_slot.sh day     # 白天长训练：4 actor + BelowNormal，18:00 硬停
#   bash tools/train_slot.sh night   # 夜间全性能：6 actor，08:15 左右硬停
#   bash tools/train_slot.sh auto    # 08:30-18:00 走 day，其余走 night
#
# 环境变量均可覆盖：GAMES / ACTS / MAX_SECONDS / INIT / OUT / FORMAT /
# SERVER_ARGS / ANCHOR_EVERY / ANCHOR_GAMES / ANCHOR_WORKERS / TRAIN_DEVICE。
# DRY_RUN=1 只打印解析结果，不启动训练。
#
# 时段规则（2026-11-24）：
#   08:30-18:00 工作时段：只允许 short，或 day（降并发 + 低优先级）长跑；
#   18:00-08:30 夜间：night 全性能。
set -u
cd "$(dirname "$0")/.."

MODE="${1:-auto}"
shift || true

now=$(date +%s)
h=$(date +%-H)
m=$(date +%-M)
now_min=$((h * 60 + m))
midnight=$(date -d "today 00:00:00" +%s)
day_start_min=510    # 08:30
day_end_min=1080     # 18:00
day_end_epoch=$((midnight + 18 * 3600))
night_end_epoch=$((midnight + 8 * 3600 + 30 * 60))
if [ "$now" -ge "$night_end_epoch" ]; then
  night_end_epoch=$((night_end_epoch + 86400))
fi
if [ "$now" -ge "$day_end_epoch" ]; then
  day_end_epoch=$((day_end_epoch + 86400))
fi

if [ "$MODE" = "auto" ]; then
  if [ "$now_min" -ge "$day_start_min" ] && [ "$now_min" -lt "$day_end_min" ]; then
    MODE="day"
  else
    MODE="night"
  fi
fi

# 工作时段禁止显式 night 全性能（除非 FORCE=1）：这是这条策略的核心护栏。
if [ "$MODE" = "night" ] && [ "$now_min" -ge "$day_start_min" ] \
    && [ "$now_min" -lt "$day_end_min" ] && [ "${FORCE:-0}" != "1" ]; then
  echo "工作时段（08:30-18:00）禁止 night 全性能训练。" >&2
  echo "请用：bash tools/train_slot.sh short（短训练）或 bash tools/train_slot.sh day（降档长跑）" >&2
  echo "确需强制执行：FORCE=1 bash tools/train_slot.sh night" >&2
  exit 4
fi

case "$MODE" in
  short)
    : "${ACTS:=6}"
    : "${GAMES:=1200}"
    : "${MAX_SECONDS:=1800}"
    : "${LOW_PRIO:=0}"
    : "${ANCHOR_EVERY:=0}"
    : "${ANCHOR_GAMES:=60}"
    : "${ANCHOR_WORKERS:=4}"
    STOP_EPOCH="${STOP_EPOCH:-0}"
    ;;
  day)
    # 实测 4 actor + BelowNormal ≈ 5/16 核、1.6GB；留 11 核给编辑器/浏览器。
    : "${ACTS:=4}"
    : "${GAMES:=2500}"
    : "${LOW_PRIO:=1}"
    : "${ANCHOR_EVERY:=10}"
    : "${ANCHOR_GAMES:=60}"
    : "${ANCHOR_WORKERS:=2}"
    : "${TRAIN_DEVICE:=cuda}"
    STOP_EPOCH="${STOP_EPOCH:-$day_end_epoch}"
    : "${MAX_SECONDS:=$((STOP_EPOCH - now - 900))}"
    ;;
  night)
    : "${ACTS:=6}"
    : "${GAMES:=2500}"
    : "${LOW_PRIO:=0}"
    : "${ANCHOR_EVERY:=5}"
    : "${ANCHOR_GAMES:=60}"
    : "${ANCHOR_WORKERS:=4}"
    : "${TRAIN_DEVICE:=cuda}"
    STOP_EPOCH="${STOP_EPOCH:-$night_end_epoch}"
    : "${MAX_SECONDS:=$((STOP_EPOCH - now - 1200))}"
    ;;
  *)
    echo "未知模式：$MODE（可用 short | day | night | auto）" >&2
    exit 2
    ;;
esac

if [ "$MAX_SECONDS" -le 0 ]; then
  echo "距停止点不足，未启动（STOP_EPOCH=$STOP_EPOCH now=$now）" >&2
  exit 3
fi

export ACTS GAMES MAX_SECONDS LOW_PRIO ANCHOR_EVERY ANCHOR_GAMES ANCHOR_WORKERS
export STOP_EPOCH TRAIN_DEVICE

echo "=== train_slot mode=$MODE $(date '+%F %T')"
echo "    ACTS=$ACTS GAMES=$GAMES MAX_SECONDS=$MAX_SECONDS LOW_PRIO=$LOW_PRIO"
if [ "$STOP_EPOCH" -gt 0 ]; then
  echo "    STOP_EPOCH=$STOP_EPOCH ($(date -d "@$STOP_EPOCH" '+%F %T' 2>/dev/null || echo '?'))"
else
  echo "    STOP_EPOCH=0（无硬停，由 MAX_SECONDS 控制）"
fi
echo "    ANCHOR_EVERY=$ANCHOR_EVERY ANCHOR_GAMES=$ANCHOR_GAMES ANCHOR_WORKERS=$ANCHOR_WORKERS"

if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "=== DRY_RUN：不启动训练"
  exit 0
fi

exec bash tools/run_ppo_campaign.sh "$@"