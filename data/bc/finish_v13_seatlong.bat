@echo off
rem v13 收尾：用 global_best 做 80 局镜像座位评估，达标才换装（约 1.5–2 小时）。
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'C:\Program Files\Git\usr\bin\bash.exe' -ArgumentList '~/finish_v13.sh' -WindowStyle Hidden"
echo v13 finish launched. Log: ./work/train\run_20261205\data\ppo_std\v13_seat_20261205\finish_outer.log