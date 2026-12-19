@echo off
rem 继续 v13 后手长训（默认 8 小时，结束后自动暂停）。
rem 用法：resume_v13_seatlong.bat 8
set HOURS=%~1
if "%HOURS%"=="" set HOURS=8
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'C:\Program Files\Git\usr\bin\bash.exe' -ArgumentList '~/resume_v13.sh' -WindowStyle Hidden"
echo v13 resume launched (HOURS=%HOURS%). Log: ./work/train\run_20261205\data\ppo_std\v13_seat_20261205\resume_outer.log