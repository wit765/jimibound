#!/usr/bin/env bash
# 铁男 focused PPO 补训（2026-12-08）：把最新决策点同步进冻结训练树，
# 从首轮 morde_20261208/seg1 的最终 checkpoint 继续，而不是重开 v14。
#
# 触发原因：首轮 09:59 启动时 frozen tree 还没有「急速/传奇/派克/蔚」等
# 新决策点；首轮 16:30 结束后用这份脚本补一小段。
#
#   DEADLINE='2026-12-08 18:30:00' bash data/bc/finetune_morde.sh
set -u
SRC=.
FROZEN=./work/train/run_20261208_morde
DEADLINE="${DEADLINE:-2026-12-08 18:30:00}"

# 只同步脚本/工具；data/reports/.venv/assets 在冻结树里是 junction，不复制。
for f in scripts/BattleSim.gd scripts/BattleScreen.gd scripts/AudioDirector.gd \
		scripts/DecisionInterface.gd scripts/BCPolicy.gd scripts/BeliefSampler.gd \
		scripts/PIMC.gd scripts/DeckAI.gd scripts/DeckModelStore.gd; do
	cp -f "$SRC/$f" "$FROZEN/$f"
done
for f in tools/ppo_actor.gd tools/ppo_server.py tools/run_ppo_campaign.sh \
		tools/ppo_anchor_eval.sh tools/seat_anchor_eval.sh tools/eval_ppo.js \
		tools/train_watchdog.py; do
	cp -f "$SRC/$f" "$FROZEN/$f"
done
# 骨架是 08:35 的快照，focused 训练脚本是之后才写的；补进冻结树。
mkdir -p "$FROZEN/data/bc"
cp -f "$SRC/data/bc/run_ppo_morde.sh" "$FROZEN/data/bc/run_ppo_morde.sh"

export RUN=data/ppo_std/morde_ft_20261208/seg1
export INIT=data/ppo_std/morde_20261208/seg1/ppo_std.pt
export DEADLINE
cd "$FROZEN"
bash data/bc/run_ppo_morde.sh
# data/ppo_std 在两棵树里是同一个 junction，产物主树直接可见，不用搬。
exit "$?"