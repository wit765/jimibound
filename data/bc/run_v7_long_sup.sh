#!/usr/bin/env bash
# v7 长训守护（最高规格）：13 套 / 156 有向对位 / 6 actor / 全自对弈 + 1 路对启发式。
#   · 从 v6 guarded best 起，每次重启从最新 ppo_std.pt 续跑；
#   · 每 2 波固定锚点（60 局/方向 = 720 局，2 workers，避免 fork 压力）；
#   · 15 分钟没有 PPO update → 判定断连/停滞，杀掉本棵进程树并续跑；
#   · 到 DEADLINE_EPOCH 停止，给 finish 脚本留出导出/parity/2400 局锚点的时间。
#
# 用法：
#   DEADLINE_EPOCH=$(date -d "2026-11-28 22:00:00" +%s) \
#     bash data/bc/run_v7_long_sup.sh
set -u
cd .
RUN="${RUN:-data/ppo_std/v7_long_20261128/long}"
INIT0="${INIT0:-data/ppo_std/v6_mull_20261127/gate_guarded/anchor_ppo_std_w2.pt}"
DEADLINE_EPOCH="${DEADLINE_EPOCH:?set DEADLINE_EPOCH (unix seconds)}"
OUT="$RUN/ppo_std.pt"
LOG="$RUN/campaign.log"
SUP="$RUN/supervisor.log"
SERVER_LOG="$RUN/campaign_server.log"
TASKKILL="/c/Windows/System32/taskkill.exe"
mkdir -p "$RUN"

ups_count() {
	grep -c "PPO update" "$1" 2>/dev/null || true
}

echo "=== supervisor start $(date '+%F %T') deadline=$(date -d @"$DEADLINE_EPOCH" '+%F %T' 2>/dev/null || echo "$DEADLINE_EPOCH")" >> "$SUP"

INIT="$INIT0"
attempt=0
while :; do
	remain=$(( DEADLINE_EPOCH - $(date +%s) ))
	if [ "$remain" -lt 600 ]; then
		echo "=== deadline reached (remain=${remain}s) $(date '+%F %T')" >> "$SUP"
		break
	fi
	attempt=$((attempt + 1))
	if [ "$attempt" -gt 12 ]; then
		echo "=== abort: too many attempts ($attempt) $(date '+%F %T')" >> "$SUP"
		break
	fi
	# 首次用 v6 guarded best；之后一律从最新权重续跑。
	[ -f "$OUT" ] && INIT="$OUT"
	echo "--- attempt $attempt init=$INIT remain=${remain}s $(date '+%F %T')" >> "$SUP"

	INIT="$INIT" OUT="$OUT" LOG="$LOG" \
		FORMAT=normal OPP=easy ACTS=6 GAMES=2500 WAVES=999 \
		MAX_SECONDS="$remain" ANCHOR_EVERY=2 ANCHOR_GAMES=60 ANCHOR_WORKERS=2 \
		NEW_PENDING=1 \
		bash tools/run_ppo_campaign.sh >> "$RUN/attempt_${attempt}.out" 2>&1 &
	cpid=$!

	# campaign 启动时会清空 SERVER_LOG；等它清空后再取基线，避免把上一轮的
	# update 计数当成「本轮已有进度」。
	sleep 15
	started=$(date +%s)
	last_progress=$started
	last_ups=$(ups_count "$SERVER_LOG")
	last_ups=${last_ups:-0}
	while kill -0 "$cpid" 2>/dev/null; do
		sleep 60
		now=$(date +%s)
		# 到点先让 campaign 自己收口（它会在自己的 guard_until 收掉本波 actor、
		# 关服务端并写 "=== campaign end"）。只有超过 15 分钟还没退出才强杀，
		# 否则 finish 脚本会永远等不到结束标记。
		if [ "$now" -ge $((DEADLINE_EPOCH + 900)) ]; then
			echo "--- deadline + grace exceeded → stop tree $(date '+%F %T')" >> "$SUP"
			"$TASKKILL" //PID "$cpid" //T //F >/dev/null 2>&1 || true
			break
		fi
		cur=$(ups_count "$SERVER_LOG")
		cur=${cur:-0}
		if [ "$cur" -gt "$last_ups" ]; then
			last_ups=$cur
			last_progress=$now
		elif [ $((now - started)) -gt 480 ] && [ $((now - last_progress)) -gt 900 ]; then
			echo "--- stall: no PPO update for $((now - last_progress))s → restart $(date '+%F %T')" >> "$SUP"
			"$TASKKILL" //PID "$cpid" //T //F >/dev/null 2>&1 || true
			break
		fi
	done
	wait "$cpid" 2>/dev/null
	rc=$?
	echo "--- attempt $attempt ended rc=$rc updates=$(ups_count "$SERVER_LOG") $(date '+%F %T')" >> "$SUP"

	if grep -q "=== campaign end" "$LOG" 2>/dev/null; then
		echo "=== campaign finished normally $(date '+%F %T')" >> "$SUP"
		break
	fi
	# 保留每轮 best，供最终跨轮挑选。
	if [ -f "$RUN/ppo_std_best.pt" ]; then
		cp -f "$RUN/ppo_std_best.pt" "$RUN/ppo_std_best_a${attempt}.pt" 2>/dev/null || true
	fi
	sleep 10
done
echo "=== supervisor done $(date '+%F %T') attempts=$attempt" >> "$SUP"