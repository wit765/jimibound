extends RefCounted
## 传奇效果补充表（按传奇「名称」索引，覆盖各系列的异画 / 重印 id）。
##
## 用法：BattleSim.legend_def() 先按名称查本表，再按 effect_id 查；
## RAD 九个池内变体的既有特殊分支仍保留（时间刺客/爆破鬼才/铁铠冥魂/发条魔灵/
## 纳祖芒荣耀/放逐之刃/星籁歌姬/痛苦之拥），本表只补其余 48 位。
##
## 字段：
##   beginning / end_turn / play_unit / play_spell / play_gear / play_outside_hand /
##   conquer / hold / win_combat / enemy_unit_destroyed / friendly_unit_destroyed /
##   enemy_attack_bf / recycle_rune / banish_own / empower_other / target_friendly /
##   target_enemy / stun_enemy / gear_deployed / ambush_flip / discard
##     → 事件触发 op 列表（数组）。op 带 "exhaust_legend": true 时要求传奇处于
##       活跃状态，结算后传奇变为休眠（每个回合开始时唤醒）。
##   cond：可选条件，如 {"strong": true} / {"energy_min": 5} / {"xp_min": 6} /
##         {"own_units_here_min": 4} / {"overkill_min": 3} / {"tag": "机械"}。
##   t：主动技 {cost:{energy,power}, xp_cost, require:{...}, ops:[...]}。
##   passive：由 BattleSim 读取的光环字段（might_plus / bulwark_tag / gear_assault）。
##
## 说明：虚空遁地兽 / 翠神 已按卡面精准实现（展示两牌、草丛替换）；
## 其余需要额外引擎状态的效果在条目注释中标明。

const ALL := {
	# ==================== OGN（起源） ====================
	"赏金猎人": {
		"t": {"cost": {"energy": 1}, "ops": [{"op": "wander_unit"}]},
	},
	"德玛西亚之力": {
		"conquer": [{"op": "draw", "n": 2}],
		"cond": {"own_units_here_min": 4},
	},
	"腕豪": {
		# 见 BattleSim._legend_wrist_replace（击杀前替换：消耗增益并召回休眠）
		"special": "wrist",
		"conquer": [{"op": "ready_legend"}],
	},
	"无极剑圣": {
		"passive": {"solo_defend_might": 2},
	},
	"盲僧": {
		"t": {"cost": {"energy": 1}, "ops": [{"op": "gain_unit"}]},
	},
	"九尾妖狐": {
		# 卡面写明「不得低于 1[S]」→ 传 floor=1；其他传奇的减力默认可到负数。
		"enemy_attack_bf": [{"op": "debuff_attacker", "n": 1, "floor": 1}],
	},
	"疾风剑豪": {
		"t": {"cost": {"energy": 2}, "ops": [{"op": "move_between"}]},
	},
	"曙光女神": {
		"stun_enemy": [{"op": "gain_unit"}],
	},
	"不灭狂雷": {
		"play_unit": [{"op": "channel", "n": 1, "exhausted": true, "optional": true,
			"confirm_hint": "休眠传奇 → 召出 1 枚休眠符文。",
			"exhaust_legend": true}],
		"cond": {"strong": true},
	},
	"诺克萨斯之手": {
		"t": {"reaction": true, "require": {"plays_min": 1}, "ops": [{"op": "resource", "energy": 1}]},
	},
	"虚空之女": {
		# [T]：[反应]—[获得][C]，仅可用于打出法术（获得资源的技能本身不上链）
		"t": {"reaction": true, "ops": [{"op": "resource", "power": 1, "spell_only": true}]},
	},
	"迅捷斥候": {
		"t": {"cost": {"energy": 1}, "ops": [{"op": "hand_teemo"}]},
	},
	"奥术先驱": {
		"t": {"cost": {"energy": 1}, "ops": [{"op": "token", "might": 1}]},
	},
	"光辉女郎": {
		"play_spell": [{"op": "draw", "n": 1}],
		"cond": {"energy_min": 5},
	},
	"黑暗之女": {
		"end_turn": [{"op": "ready_runes", "n": 2}],
	},

	# ==================== VEN（化神争锋） ====================
	"铁血狼母": {
		"empower_other": [{"op": "empower_legend"}],
		"t": {"cost": {"power": 1}, "require": {"empowered": true},
			"ops": [{"op": "discharge"}, {"op": "ready_unit"}]},
	},
	"沙漠死神": {
		"play_unit": [{"op": "ready_runes", "n": 2, "optional": true,
			"confirm_hint": "休眠传奇 → 唤醒最多 2 枚符文。",
			"exhaust_legend": true}],
		"play_gear": [{"op": "ready_runes", "n": 2, "optional": true,
			"confirm_hint": "休眠传奇 → 唤醒最多 2 枚符文。",
			"exhaust_legend": true}],
		"play_ability": [{"op": "ready_runes", "n": 2, "optional": true,
			"confirm_hint": "休眠传奇 → 唤醒最多 2 枚符文。",
			"exhaust_legend": true}],
		"cond": {"energy_min": 7},
	},
	"暮光之眼": {
		"t": {"quick": true, "ops": [{"op": "bulwark_unit"}]},
	},
	"荒漠屠夫": {
		"t": {"reaction": true, "cost": {"power": 2}, "ops": [{"op": "resource", "energy": 2,
			"unit_only": true}]},
	},
	"离群之刺": {
		# [强化][3][A]：支付后传奇变为 [已强化]（未强化时优先执行此操作）
		"empower": {"cost": {"energy": 3, "power": 1}},
		"t": {"quick": true, "ops": [{"op": "move_base", "ready_if_empowered": true}]},
	},
	"影流之主": {
		"banish_own": [{"op": "empower_legend"}],
		"t": {"quick": true, "require": {"empowered": true},
			"ops": [{"op": "discharge"}, {"op": "discard_draw", "d": 1, "w": 1}]},
	},
	"未来守护者": {
		# [强化][2][A][A]：支付后传奇变为 [已强化]（未强化时优先执行此操作）
		"empower": {"cost": {"energy": 2, "power": 2}},
		"t": {"cost": {"energy": 1}, "ops": [{"op": "ready_gear", "n": 1}]},
		"t_empowered": {"cost": {"energy": 1}, "ops": [{"op": "ready_gear", "n": 2}]},
	},
	"流光镜影": {
		"empower_other": [{"op": "empower_legend"}],
		"t": {"require": {"empowered": true},
			"ops": [{"op": "discharge"}, {"op": "debuff_unit", "n": 2}]},
	},
	"狂暴之心": {
		# 当你从手牌以外的位置打出一张卡牌时，强化我
		"play_outside_hand": [{"op": "empower_legend"}],
		"t": {"quick": true, "require": {"empowered": true},
			"ops": [{"op": "discharge"}, {"op": "assault_unit", "n": 2}]},
	},

	# ==================== SFD（铸魂淬炼） ====================
	"战争女神": {
		"recycle_rune": [{"op": "coin", "n": 1, "optional": true,
			"confirm_hint": "休眠传奇 → 打出一个休眠「金币」。",
			"exhaust_legend": true}],
		"enemy_unit_destroyed": [{"op": "ready_legend"}],
	},
	"无双剑姬": {
		"unit_became_strong": [{"op": "channel", "n": 1, "exhausted": true,
			"optional": true,
			"confirm_hint": "休眠传奇 → 召出 1 枚休眠符文。",
			"exhaust_legend": true}],
		"cond": {"strong": true},
	},
	"武器大师": {
		"t": {"cost": {"energy": 1}, "ops": [{"op": "attach_gear"}]},
	},
	"刀锋舞者": {
		# confirm_optional：可选费用异能。人类侧弹「是否支付 [A]」浮层，AI 侧按收益自动。
		"target_friendly": [{"op": "ready_unit", "cost_power": 1,
			"exhaust_legend": true, "confirm_optional": true}],
		"conquer": [{"op": "ready_legend", "cost_energy": 1}],
	},
	"山隐之焰": {
		"t": {"reaction": true, "ops": [{"op": "resource", "power": 1, "gear_only": true}]},
	},
	"圣枪游侠": {
		"passive": {"gear_assault": 1},
	},
	"机械公敌": {
		"passive": {"bulwark_tag": "机械"},
	},
	"探险家": {
		"target_enemy": [{"op": "count_target"}],
		"t": {"reaction": true, "require": {"target_count_min": 2}, "ops": [{"op": "draw", "n": 1}]},
	},
	"沙漠皇帝": {
		# [T] 条件「本回合打出了一件武装」→ gear_played 查 Equipment 标签计数
		# （equipment_played_this_turn；纯装备如暴怒之印不算武装）。
		# 被动 sand_talent：所有「黄沙士兵」打出时获得 [百炼]，见 BattleSim._sand_soldier_weaponmaster。
		"t": {"cost": {"energy": 1}, "require": {"gear_played": true},
			"ops": [{"op": "token", "might": 2, "name": "黄沙士兵"}]},
		"passive": {"sand_talent": true},
	},
	"炼金男爵": {
		"hold": [{"op": "coin", "n": 1, "optional": true,
			"confirm_hint": "休眠传奇 → 打出一个休眠「金币」。",
			"exhaust_legend": true}],
		"passive": {"coin_bonus_near_win": 1},
	},
	"虚空遁地兽": {
		# 精准实现：征服时（可选）休眠传奇 → 展示顶 2 张，放逐其中一张并打出，其余回收。
		# optional_use：人类先确认「是否使用传奇技能」，确认后休眠传奇再展示。
		"conquer": [{"op": "peek2_banish_play", "optional_use": true,
			"exhaust_legend": true,
			"confirm_hint": "休眠此传奇 → 展示你主牌堆顶 2 张牌，可以放逐其中一张并打出，其余回收。"}],
	},

	# ==================== UNL（无尽之战） ====================
	"傲之追猎者": {
		# 2026-11-20 补实装：打出单位 → 一名友方单位本回合 [S]+1。
		"play_unit": [{"op": "buff_s_unit", "n": 1}],
	},
	"虚空掠夺者": {
		"win_combat": [{"op": "xp", "n": 1}],
		"special": "khazix_t",
	},
	"圣锤之毅": {
		"hold": [{"op": "xp", "n": 1}],
		"t": {"xp_cost": 3, "ops": [{"op": "draw", "n": 1}]},
	},
	"无极宗师": {
		"passive": {"level_aura": true},
	},
	"愁云使者": {
		"hold": [{"op": "draw", "n": 1, "optional": true,
			"confirm_hint": "休眠传奇 → 抽 1 张。",
			"exhaust_legend": true}],
	},
	"含羞蓓蕾": {
		"t": {"cost": {"energy": 4}, "fleeting_discount": 1,
			"ops": [{"op": "token", "might": 3, "active": true, "fleeting": true,
				"name": "精灵"}]},
	},
	"血港鬼影": {
		"t": {"cost": {"energy": 1},
			"ops": [{"op": "recall_unit"}, {"op": "coin", "n": 1}]},
	},
	"戏命师": {
		"play_spell": [{"op": "bank_banish_spell", "optional": true,
			"confirm_hint": "放逐本法术（第 4 张时：回废牌堆、召 4 枚符文、抽 1）。",
			"exhaust_legend": false}],
		"cond": {"energy_min": 4},
	},
	"皮城执法官": {
		"conquer": [{"op": "ready_unit", "optional": true,
			"confirm_hint": "休眠传奇 → 让一名单位变为活跃。",
			"exhaust_legend": true}],
		"cond": {"overkill_min": 3},
	},
	"皎月女神": {
		"t": {"reaction": true, "ops": [{"op": "resource", "energy": 1, "showdown_only": true}]},
	},
	"翠神": {
		"conquer": [{"op": "grass", "optional": true,
			"confirm_hint": "休眠传奇 → 将该战场换成「草丛」。",
			"exhaust_legend": true}],
		"hold": [{"op": "grass", "optional": true,
			"confirm_hint": "休眠传奇 → 将该战场换成「草丛」。",
			"exhaust_legend": true}],
	},
	"诡术妖姬": {
		"conquer": [{"op": "spawn_mirror", "optional": true,
			"confirm_hint": "弃 1 张手牌并休眠传奇 → 在该处打出一名活跃「映像」。",
			"exhaust_legend": true}],
		"hold": [{"op": "spawn_mirror", "optional": true,
			"confirm_hint": "弃 1 张手牌并休眠传奇 → 在该处打出一名活跃「映像」。",
			"exhaust_legend": true}],
	},

	# ==================== RAD（源计划）====================
	# 九个池内变体（时间刺客 / 爆破鬼才 / 铁铠冥魂 / 发条魔灵 / 纳祖芒荣耀 /
	# 放逐之刃 / 星籁歌姬 / 痛苦之拥 / 德玛西亚皇子）由原有的 _rad_legend_*
	# 专用代码实现；BattleSim._init 会按「传奇名」把 legend_effect 规范到
	# legend_rad_<id>，因此原始 id 的卡同样能命中这些分支，本表不再重复登记。
}