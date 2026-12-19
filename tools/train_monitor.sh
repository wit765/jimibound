#!/usr/bin/env bash
# 低开销 AI 训练监控（终端面板）。参数原样传给 tools/train_monitor.py。
#   bash tools/train_monitor.sh
#   bash tools/train_monitor.sh --once
#   bash tools/train_monitor.sh --json
cd "$(dirname "$0")/.." || exit 1
exec .venv/Scripts/python.exe tools/train_monitor.py "$@"