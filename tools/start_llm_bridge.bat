@echo off
cd /d %~dp0..
.venv\Scripts\python.exe tools\llm_bridge.py %*