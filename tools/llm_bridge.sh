#!/usr/bin/env bash
# 启动 Claude 牌手本地桥（Godot 的 Claude 档会 POST 到 127.0.0.1:8765/decide）。
set -u
cd "$(dirname "$0")/.."
exec .venv/Scripts/python.exe tools/llm_bridge.py "$@"