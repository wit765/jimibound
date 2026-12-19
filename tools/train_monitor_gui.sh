#!/usr/bin/env bash
# 启动 AI 训练监控悬浮窗（Git Bash）。参数原样传给 tools/train_monitor.py。
#   bash tools/train_monitor_gui.sh
#   bash tools/train_monitor_gui.sh --scale 1.2 --alpha 0.9
cd "$(dirname "$0")/.." || exit 1
exec .venv/Scripts/python.exe tools/train_monitor.py --tk "$@"