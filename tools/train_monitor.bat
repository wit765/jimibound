@echo off
rem Low-overhead AI training monitor. Args are passed through.
cd /d "%~dp0.."
.venv\Scripts\python.exe tools\train_monitor.py %*