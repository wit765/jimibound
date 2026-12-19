@echo off
set "PATH=%SystemRoot%\System32;%SystemRoot%;%PATH%"
"%SystemRoot%\System32\chcp.com" 65001 >nul
title 基米战场 - 专用联机服务器
cd /d "."

rem 桌面版：带服务器控制台窗口（座位 / 准备 / 重赛 / 日志）。
rem 无头版（Linux / 远程）请用 start_server_headless.bat。
set "GODOT=godot"
if not exist "%GODOT%" (
  echo [错误] 找不到 Godot:
  echo %GODOT%
  echo 请修改本文件里的 GODOT 路径。
  pause
  exit /b 1
)

rem 用 start 让启动器窗口立即关闭；控制台窗口自己常驻。
start "" "%GODOT%" --path "." res://scenes/ServerConsole.tscn
exit /b 0