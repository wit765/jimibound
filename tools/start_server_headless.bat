@echo off
set "PATH=%SystemRoot%\System32;%SystemRoot%;%PATH%"
"%SystemRoot%\System32\chcp.com" 65001 >nul
title 基米战场 - 专用联机服务器（无头）
cd /d "."

set "GODOT=godot"
if not exist "%GODOT%" (
  echo [错误] 找不到 Godot:
  echo %GODOT%
  echo 请修改本文件里的 GODOT 路径。
  pause
  exit /b 1
)

"%GODOT%" --headless --path "." --script res://tools/dedicated_server.gd

echo.
echo 服务器已退出。
pause