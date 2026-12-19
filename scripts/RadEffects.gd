extends RefCounted
##
## RAD（辉耀群星）全量补完效果表 —— 逐条对齐 data/godot_game_data_rad.json 的中文卡面。
## 覆盖扩面后所有此前「完全未接效果 / 仅时机标记」的 74 张卡。
##
## 数据口径：
##   ops      : 法术打出时由 spell_of → _apply_spell 结算（rad_ 前缀由 _apply_rad_op 解释）
##   on_play  : 单位 / 装备打出时由 apply_on_play 结算
##   unit_t   : [T] 主动技（op 为 rad_ 前缀时走 _apply_rad_op）
##   deathknell / showoff / deploy / equip / disarm / defender / spell_shield /
##   bulwark / assault / wander / haste / quick / reaction : 沿用引擎既有关键词
##   hooks    : 持续触发 {事件名: [ops]}，由 _rad_hook 统一派发
##   aura     : 常驻光环 / 费用修正 / 战斗修正，由 _rad_aura_* 系列读取
##
## 「可以选择」一律走真实挑选浮层（pending_target.kind = "rad_pick"），不自动代选。
## 额外费用与多项选择同样走挑选浮层，放弃即不结算后续。

const ALL := {
	# ---------------- 单位 ----------------
	"rad-003-167": {"on_play": [{"op": "rad_damage", "n": 1, "shots": 2, "scope": "any", "optional": true}]},
	"rad-027-167": {"unit_t": {"op": "rad_gain_or_buff"}},
	"rad-030-167": {"hooks": {"on_play_card_high": [{"op": "rad_ready_self"}]}},
	"rad-036-167": {"spell_shield": true,
		"hooks": {"on_stunned_enemy_destroyed_here": [{"op": "rad_draw", "n": 1}]}},
	"rad-037-167": {"aura": {"gear_spell_shield": true}},
	"rad-038-167": {"disarm": 1,
		"hooks": {"on_enemy_might_reduced": [{"op": "rad_buff_self", "n": 1}]}},
	"rad-040-167": {"on_play": [{"op": "rad_ready_legend"}],
		"aura": {"legend_t_buff": 3}},
	"rad-050-167": {"disarm": 2, "on_play": [{"op": "rad_predict", "n": 2}]},
	"rad-053-167": {"hooks": {"on_exhaust_self": [{"op": "rad_predict", "n": 1}]}},
	"rad-054-167": {"disarm": 1},
	"rad-055-167": {"aura": {"tribe_disarm": "机械"}},
	"rad-057-167": {"hooks": {"on_play_card": [{"op": "rad_set_base_might_to_cost"}]}},
	"rad-058-167": {"haste": true,
		"on_play": [{"op": "rad_might", "n": -3, "scope": "enemy"}]},
	# 苍穹腾蛟：[亮出]一张卡牌 → 若亮出，则 [洞察] 等同于该牌符能费用的张数，然后抽 2。
	# 缺 showoff 条目时根本没有「选一张亮出」这一步，直接按残留的 last_showoff 瞎洞察。
	"rad-060-167": {"showoff": {"kind": "card"},
		"on_play": [{"op": "rad_showoff_predict_draw"}]},
	"rad-063-167": {"disarm": 1, "aura": {"spells_reaction": true}},
	"rad-066-167": {"on_play": [{"op": "rad_extra_return_gear"}]},
	"rad-068a-167": {"aura": {"gear_cost_reduce": 1, "once_per_turn": true}},
	"rad-074-167": {"hooks": {"on_move": [{"op": "rad_reveal_top_strong"}]}},
	"rad-075-167": {"spell_shield": true,
		"cost_reduce_if_extra_gear": 2,
		"on_play": [{"op": "rad_extra_return_gear_discount"}]},
	"rad-076-167": {"hooks": {"on_conquer": [{"op": "rad_gain_power", "n": 1}]}},
	"rad-080-167": {"aura": {"cost_reduce_per_conquer": 2}},
	"rad-085-167": {"aura": {"no_combat_damage": true},
		"hooks": {"on_attack": [{"op": "rad_damage_all_enemies_here_self_might"}],
			"on_defend": [{"op": "rad_damage_all_enemies_here_self_might"}]}},
	"rad-092-167": {"aura": {"rune_channel_bonus": 1}},
	"rad-118-167": {"on_play": [{"op": "rad_set_base_might", "n": 5, "scope": "own"}]},
	"rad-119-167": {"deathknell": {"ops": [{"op": "rad_spawn_token", "n": 1,
		"might": 1, "name": "战鹰", "spell_shield": true, "where": "base"}]}},
	"rad-122-167": {"bulwark": true, "aura": {"cost_reduce_per_exhausted": 1}},
	"rad-125-167": {"spell_shield": true, "on_play": [{"op": "rad_extra_destroy_ally"}]},
	"rad-126-167": {"deathknell": {"ops": [{"op": "rad_destroy_here_optional"}]}},
	"rad-128-167": {"bulwark": true, "aura": {"might_if_two_allies_here": 2}},
	"rad-129-167": {"on_play": [{"op": "rad_peek4_unit_gear"}]},
	"rad-132-167": {"aura": {"token_upgrade": 3}},
	"rad-133-167": {"assault": 1, "bulwark": true,
		"hooks": {"on_attack": [{"op": "rad_optional_move_ally_here"}]}},
	"rad-137-167": {"on_play": [{"op": "rad_optional_discard_destroy"}],
		"hooks": {"on_attack": [{"op": "rad_optional_discard_destroy"}]}},
	"rad-138-167": {"aura": {"might_per_exhausted_ally": 1},
		"on_play": [{"op": "rad_spawn_token", "n": 1, "might": 1,
			"name": "随从", "where": "base"}],
		"hooks": {"on_exhaust_self": [{"op": "rad_spawn_token", "n": 1,
			"might": 1, "name": "随从", "where": "base"}]}},
	"rad-180-167": {"aura": {"no_combat_damage": true},
		"unit_t": {"cost": {"power": 1}, "op": "rad_move_self_base"},
		"hooks": {"on_attack": [{"op": "rad_damage_enemy_here_self_might"}],
			"on_defend": [{"op": "rad_damage_enemy_here_self_might"}]}},
	"rad-181-167": {"weaponmaster": true, "on_play": [{"op": "weaponmaster"}],
		"hooks": {"on_conquer_uncontrolled": [
		{"op": "rad_damage_base_enemy_self_might"}]}},
	"rad-183-167": {"bulwark": true, "aura": {"might_per_gain_ally_here": 1}},
	"rad-179-167": {"hooks": {"on_equip": [{"op": "rad_choose", "no_repeat": true,
		"modes": [
			{"text": "让两枚符文\n变为活跃", "ops": [{"op": "rad_ready_runes", "n": 2}]},
			{"text": "召出一枚\n休眠符文", "ops": [{"op": "rad_channel_rune", "n": 1,
				"exhausted": true}]},
			{"text": "给予一名友方\n单位[增益]", "ops": [{"op": "rad_gain", "scope": "own"}]}
		]}]}},

	# ---------------- 装备 ----------------
	"rad-033-167": {"on_play": [{"op": "rad_choose", "modes": [
		{"text": "把一件[部署]\n装备移到战场", "ops": [{"op": "rad_move_deploy_gear"}]},
		{"text": "查看牌库顶五张\n展示装备并抽取", "ops": [{"op": "rad_peek5_gear"}]}
	]}]},
	"rad-052-167": {"deploy": true,
		"hooks": {"on_turn_end": [{"op": "rad_spawn_coin_if_control", "n": 1}]}},
	"rad-056-167": {"quick": true, "on_play": [{"op": "rad_gear_cost_damage"}]},
	"rad-062-167": {"deploy": true,
		"aura": {"move_tax_here": {"energy": 1, "power_any": 1}},
		"deathknell": {"ops": [{"op": "rad_draw", "n": 1}]}},
	"rad-071-167": {"equip": true, "equip_cost": {"energy": 1},
		"equipped_defender": 2},
	"rad-073-167": {"deploy": true, "on_play": [{"op": "rad_gain", "scope": "own"}],
		"hooks": {"on_conquer": [{"op": "rad_gain", "scope": "own"}]}},
	"rad-089-167": {"hooks": {"on_play_strongest": [{"op": "rad_exhaust_self_draw"}]}},
	"rad-106-167": {"template": "deploy_gear",
		"on_play": [{"op": "rad_discard_draw", "d": 1, "w": 3}],
		"hooks": {"on_hold": [{"op": "rad_return_self_hand"}]}},
	"rad-116-167": {"template": "deploy_gear",
		"on_play": [{"op": "rad_optional_pay_token"}],
		"hooks": {"on_conquer": [{"op": "rad_optional_pay_token"}]}},
	"rad-120-167": {"hooks": {"on_play_card_high": [{"op": "rad_offer_trash_replay"}]}},
	"rad-124-167": {"on_play": [{"op": "rad_banish_small"},
		{"op": "rad_burn", "n": 2}]},
	"rad-130-167": {"ops": [{"op": "rad_persistent"}],
		"hooks": {"on_gear_destroyed": [{"op": "rad_offer_gear_return"}]}},
	"rad-131-167": {"ops": [{"op": "rad_persistent"}],
		"hooks": {"on_friendly_destroyed": [{"op": "rad_gain", "scope": "own"}]}},
	"rad-146-167": {"deploy": true, "wander": true,
		"on_play": [{"op": "rad_choose", "modes": [
			{"text": "抽一张牌", "ops": [{"op": "rad_draw", "n": 1}]},
			{"text": "对此处敌方\n各造成 2 点伤害", "ops": [{"op": "rad_damage_all_here",
				"n": 2, "scope": "enemy"}]}
		]}],
		"hooks": {"on_move": [{"op": "rad_choose", "modes": [
			{"text": "抽一张牌", "ops": [{"op": "rad_draw", "n": 1}]},
			{"text": "对此处敌方\n各造成 2 点伤害", "ops": [{"op": "rad_damage_all_here",
				"n": 2, "scope": "enemy"}]}
		]}]}},
	# 放逐之锋（锐雯的招牌武装）：贴附期间宿主 [S]+3 且获得 [游走]。
	"rad-150-167": {"equip": true, "equip_cost": {"power": 1},
		"equip_cost_or_exhaust_ally": true, "equipped_might_plus": 3,
		"equipped_wander": true},
	"rad-156-167": {"deploy": true,
		"hooks": {"on_attack_here": [{"op": "rad_buff_attacker_here", "n": 2}],
			"on_hold": [{"op": "rad_return_self_hand_optional"}]}},

	# ---------------- 法术 ----------------
	"rad-016-167": {"ops": [{"op": "rad_persistent"}],
		"hooks": {"on_turn_end": [{"op": "rad_recycle_all_runes"},
			{"op": "rad_channel_rune", "n": 4, "exhausted": true}]}},
	"rad-029-167": {"reaction": true,
		"ops": [{"op": "rad_extra", "mode": "exhaust_ally",
			"then": [{"op": "rad_draw", "n": 1},
				{"op": "rad_channel_rune", "n": 1, "exhausted": true}]}]},
	# 战前仪式：[亮出]一件装备（手牌展示一件，或挑选一件友方装备）→ 一名单位 +2；
	# 亮出过则让最多两枚符文变为活跃。
	"rad-032-167": {"reaction": true, "showoff": {"kind": "gear"},
		"ops": [{"op": "rad_might", "n": 2, "scope": "any"},
			{"op": "rad_ready_runes", "n": 2, "if_showoff": true}]},
	"rad-046-167": {"ops": [{"op": "rad_persistent"}],
		"unit_t": {"op": "rad_draw_channel"},
		"hooks": {"on_exhaust_self": [{"op": "rad_might", "n": 3, "scope": "own"}]}},
	"rad-048-167": {"reaction": true,
		"ops": [{"op": "rad_might_scale_exhausted", "scope": "any"}]},
	"rad-051-167": {"ops": [{"op": "rad_extra", "mode": "bounce_ally",
			"then": [{"op": "rad_damage", "n": 5, "bf_only": true}]}]},
	"rad-064-167": {"gear_t": {"op": "rad_guess_top", "energy": 1}},
	"rad-069-167": {"ops": [{"op": "rad_persistent"}],
		"hooks": {"on_play_card": [{"op": "rad_draw", "n": 2}],
			"on_hand_nine": [{"op": "rad_zero_point"}]}},
	"rad-070-167": {"quick": true, "cost_reduce_if_played_to_bf": 2,
		"ops": [{"op": "rad_might", "n": 3, "scope": "any"}]},
	"rad-072-167": {"ops": [{"op": "rad_persistent"}],
		"aura": {"might_if_deploy_gear_here": 1}},
	"rad-079-167": {"ops": [{"op": "rad_damage_all_base", "n": 3}]},
	# 洪荒咆哮：[亮出]一名单位（手牌展示或挑选友方单位）→ 对一名单位造成
	# 等同于亮出单位战力的伤害；未亮出则无伤害。
	"rad-082-167": {"showoff": {"kind": "unit"},
		"ops": [{"op": "rad_showoff_damage"}]},
	# 辉映同心：[亮出]一张法力费用 ≥7 的卡牌（手牌或友方场上卡）；
	# 打出两名 1[S]「随从」到基地，亮出则改为四名。
	"rad-127-167": {"showoff": {"kind": "card", "min_energy": 7},
		"ops": [
			{"op": "rad_spawn_token", "n": 2, "might": 1, "name": "随从", "where": "base"},
			{"op": "rad_spawn_token", "n": 2, "might": 1, "name": "随从",
				"where": "base", "if_showoff": true}]},
	"rad-084-167": {"ops": [{"op": "rad_ban_opponent_spell"},
		{"op": "rad_move_ally_enemy_bf"}]},
	"rad-117-167": {"reaction": true,
		"ops": [{"op": "rad_defender_here", "n": 2}]},
	"rad-135-167": {"ops": [{"op": "rad_trash_play_multi", "max": 3,
		"max_energy": 3, "max_power": 1}]},
	"rad-140-167": {"ops": [{"op": "rad_time_warp"}]},
	"rad-144-167": {"ops": [{"op": "rad_fight", "debuff": -2, "buff": 2}]},
	"rad-148-167": {"quick": true,
		"ops": [{"op": "rad_defender_then_damage", "n": 2}]},
	"rad-152-167": {"ops": [{"op": "rad_choose", "pick": 2, "modes": [
		{"text": "对一名单位\n造成 2 点伤害", "ops": [{"op": "rad_damage", "n": 2}]},
		{"text": "打出两名 1[S]\n「随从」", "ops": [{"op": "rad_spawn_token", "n": 2,
			"might": 1, "name": "随从", "where": "base"}]},
		{"text": "最多两名单位\n本回合 [S]+1", "ops": [{"op": "rad_might", "n": 1,
			"scope": "any", "shots": 2}]},
		{"text": "看牌库顶两张\n抽一张回收一张", "ops": [{"op": "rad_peek_pick", "n": 2}]}
	]}]},
	"rad-154-167": {"reaction": true,
		"ops": [{"op": "rad_next_unit_any_bf_gain"}]},
}
