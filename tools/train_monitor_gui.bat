@echo off
rem Start the AI training monitor floating window (no console window).
rem Args are passed through, e.g. train_monitor_gui.bat --scale 1.2 --alpha 0.9
setlocal
cd /d "%~dp0.."
if not exist ".venv\Scripts\pythonw.exe" (
  echo Missing .venv\Scripts\pythonw.exe
  echo Create the venv first, or run: python tools\train_monitor.py --tk
  pause
  exit /b 1
)
start "" /b ".venv\Scripts\pythonw.exe" "tools\train_monitor.py" --tk %* >nul 2>&1