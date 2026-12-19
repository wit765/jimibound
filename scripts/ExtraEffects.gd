extends RefCounted
## 宇宙卡池补完表（按卡 id 索引）
##
## 主线牌组之外的 VEN / SFD / UNL 卡（可混用卡池）在这里逐张补齐。
## 本表是 eff_of / spell_of 的最后一级回落：卡池专属表（VEN_* / SFD_* / UNL_*）
## 优先，命中则不会读到这里；因此同一张卡不会双份维护。
##
## 字段口径与 BattleSim 内的效果表一致：
##   单位/装备：on_play / ambush / haste / wander / hunt / deathknell /
##              empower_cost / empower_max / on_empowered / on_empower_at /
##              unit_t / 各种 on_attack_* 与光环字段
##   法术：ops（由 _apply_spell 解释）+ flow / reaction / echo
##
## 进度：按批次推进，每批补 10~20 张并配套 tests/verify_extra_*.gd 回归。

const ALL := {
	# ---------- 中娅沙漏：[待命] 装备；友方单位将被摧毁 → 改为摧毁此牌并救下该单位 ----------
	"ogn-077-298": {"ambush": true, "zhonya_replace": true},
	# =====================================================================
	# VEN（化神争锋）· 第 1 批
	# =====================================================================
	# ---------- 云端亚龙：打出时抽 1 ----------
	"ven-048-166": {"on_play": [{"op": "draw", "n": 1}]},
	# ---------- 龙化：选择一名单位，本回合基础战力变为 5；[流转][3] ----------
	"ven-116-166": {"flow": {"cost": {"energy": 3}},
		"ops": [{"op": "set_base_might", "n": 5}]},
	# ---------- 专注箴言 [反应]：一名友方本回合 [S]+4 ----------
	"ven-040-166": {"reaction": true,
		"ops": [{"op": "buff_s", "n": 4, "scope": "own",
			"ven040_target": true}]},
	# ---------- 公开处刑：选择友方 → 摧毁战力更低的敌方；[流转][5][A][A] ----------
	"ven-154-166": {"flow": {"cost": {"energy": 5, "power": 2}},
		"ops": [{"op": "destroy_below_chosen_friendly"}]},
	# ---------- 加速之门：让最多四个单位/装备/符文变为活跃 ----------
	"ven-150-166": {"ops": [{"op": "ready_many", "n": 4}]},
	# ---------- 千里眼 [反应]：[洞察5]，抽 2 张 ----------
	"ven-056-166": {"reaction": true,
		"ops": [{"op": "predict", "n": 5}, {"op": "draw", "n": 2}]},
	# ---------- 军团掠阵兵：[强化] 支付[1]或[C] → [已强化][S]+1 ----------
	"ven-074-166": {"empower_cost": {"either": [{"energy": 1}, {"power": 1}]},
		"empower_max": 1, "on_empowered": {"might_plus": 1}},
	# ---------- 凯尔：[强化][3]，最多 3 次；每次 +2[S]；3 次 → [法盾3][游走] ----------
	"ven-185-166": {"empower_cost": {"energy": 3}, "empower_max": 3,
		"on_empowered": {"might_per_empower": 2},
		"on_empower_at": {"3": {"spell_shield_n": 3, "wander": true}},
		"wander": false},
	# ---------- 凶暴的岩熊：[强化][12]（每枚符文 -1）→ [法盾][坚守3] ----------
	"ven-050-166": {"empower_cost": {"energy": 12, "rune_reduce": 1},
		"empower_max": 1,
		"on_empowered": {"spell_shield": true, "defender": 3}},
	# ---------- 凯南 [待命]：打出/进攻时可支付[2]眩晕一名单位；此处有被眩晕敌人 → [S]+2 ----------
	"ven-135-166": {"ambush": true,
		"on_play": [{"op": "pay_stun", "n": 2}],
		"attack_pay_stun": 2,
		"might_if_stunned_enemy_here": 2},
	# ---------- 内瑟斯：每回合一次，此处敌方单位被摧毁 → 召出一枚休眠符文 ----------
	"ven-178-166": {"on_enemy_destroyed_here_channel": 1},
	# ---------- 冰原饿狼：支付[C] → 变为活跃 + 本回合[S]+1（需本回合选过敌方单位） ----------
	"ven-125-166": {"unit_t": {"cost": {"power": 1}, "op": "self_ready_buff", "n": 1,
		"require_enemy_targeted": true, "no_tap": true}},
	# ---------- 力量箴言：对手展示手牌，你指定一张 [灵光] 牌令其回收 ----------
	# 灵光 = mind（CardDB.DOMAIN_PALETTE）；之前误填 calm（翠意/[G]）→ 敌方手里没有翠意牌时空放。
	# op 名保留 enemy_hand_recycle_calm 仅作兼容标识，真正筛选读 domain / filter 字段
# （filter = "non_unit"：暗中破坏只允许非单位牌）。
	"ven-085-166": {"ops": [{"op": "enemy_hand_recycle_calm", "domain": "mind"}]},
	# ---------- 劫：可弃 1 张手牌作为额外费用 → 打出 0[S]「影分身」 ----------
	"ven-169-166": {"on_play": [{"op": "optional_discard_spawn_token", "might": 0}]},
	# ---------- 卡兹克：[狩猎]；进攻时可消耗 3 经验 → 对此处敌方造成等同战力的伤害 ----------
	"ven-180-166": {"hunt": 1, "attack_pay_xp_damage_might": 3},

	# =====================================================================
	# VEN（化神争锋）· 第 2 批
	# =====================================================================
	# ---------- 剑头蛟的卵：[休眠进场]；[强化] 支付[1]，[T]；[反应][>] [T]：[获得][1]，已强化则 [2] ----------
	# [强化] 的 [T] 已建模：empower_cost.tap 要求此牌活跃，支付后横置。
	"ven-075-166": {"enter_exhausted": true,
		"empower_cost": {"energy": 1, "tap": true}, "empower_max": 1,
		"gear_t": {"op": "gain_energy", "n": 1, "n_empowered": 2, "reaction": true}},
	# ---------- 发光石：[强化][A][A]；解除强化 + [T]：把控制权交给一名玩家并召回；
	#            你的回合结束时摧毁此牌并对你控制的所有单位各造成 5 点伤害 ----------
	"ven-133-166": {"empower_cost": {"power": 2}, "empower_max": 1,
		"gear_t": {"op": "give_away", "unempower_cost": true},
		"end_turn_destroy_self_damage_all": 5},
	# ---------- 可疑之书：[强化]—[T]；解除强化 + 支付[1] + [T]：抽一张 ----------
	# 注：[强化] 的 [T] 费用简化为 0 费强化（上限 1 次，不影响后续解除强化的费用）。
	"ven-054-166": {"empower_cost": {"energy": 0}, "empower_max": 1,
		"gear_t": {"op": "draw", "n": 1, "energy": 1, "unempower_cost": true}},
	# ---------- 可疑的眼镜：[装配][1][C]；装配时选另一名友方单位，装配单位变为其复制体 ----------
	"ven-137-166": {"equip": true, "equip_cost": {"energy": 1, "power": 1},
		"equip_copy_ally": true},
	# ---------- 回音击：[待命][反应]；选一处你控制的战场和一名其他位置的友方单位，
	#            将其移动到该战场并本回合 [S]+2 ----------
	"ven-034-166": {"ambush": true, "reaction": true,
		"ops": [{"op": "echo_strike"}]},
	# ---------- 团结箴言：摧毁一名具有混沌（[P]）特性的敌方单位，或一件这样的敌方装备 ----------
	"ven-131-166": {"ops": [{"op": "destroy_domain", "domain": "chaos"}]},
	# ---------- 圣职尊者：你控制的符文 ≥7 → 抵挡所有敌方法术和技能伤害 ----------
	"ven-025-166": {"immune_spell_damage_if_runes": 7},
	# ---------- 坠落猫咪：打出时宣告一个法术；位于战场时对手无法打出同名法术 ----------
	"ven-132-166": {"on_play": [{"op": "flow", "flow": "cat_declare_ban"}],
		"declare_spell_ban": true},
	# ---------- 天际漫游者：弃一张装备牌 + 支付[1] + [T]：对战场上一名单位造成 4 点伤害 ----------
	"ven-060-166": {"unit_t": {"cost": {"energy": 1}, "op": "discard_gear_damage",
		"n": 4, "require_hand_type": "Gear", "require_target_bf": true}},
	# ---------- 夺魂钩 妲姆：[强化][5][C]；[已强化][>] 进攻或防守时，本回合战力提升至
	#            此处一名战力更高者，然后 [S]+1 ----------
	"ven-079-166": {"empower_cost": {"energy": 5, "power": 1}, "empower_max": 1,
		"on_empowered": {"match_might_plus": 1}},
	# ---------- 奥义！影缚：把一名敌方单位移到一处你有单位的战场；若该处你恰好有两名单位，
	#            这两名本回合 [S]+1；[流转][5][A][A] ----------
	"ven-148-166": {"flow": {"cost": {"energy": 5, "power": 2}},
		"ops": [{"op": "move_enemy_to_own_bf"}]},
	# ---------- 奥义！雷铠：查看牌库顶 3 张，指定一张抽取，其余置入废牌堆；[流转][2][A] ----------
	"ven-156-166": {"flow": {"cost": {"energy": 2, "power": 1}},
		"ops": [{"op": "peek_pick_trash", "n": 3}]},
	# ---------- 奥洛克将军：[强化][3][C]；[已强化][>] 你的已强化单位获得 [S]+2（包括我） ----------
	"ven-130-166": {"empower_cost": {"energy": 3, "power": 1}, "empower_max": 1,
		"on_empowered": {"aura_empowered_ally_might": 2}},
	# ---------- 娑娜：你的回合结束时若我在战场，让最多 4 枚友方符文变活跃 ----------
	"ven-sp2-006": {"end_turn_ready_runes": 4},
	# ---------- 安蓓萨：[强化][1][C][C]；[已强化][>] [强攻2]；
	#            [已强化][>] 当我进攻时摧毁此处一名战力低于我的敌方单位 ----------
	"ven-187-166": {"empower_cost": {"energy": 1, "power": 2}, "empower_max": 1,
		"on_empowered": {"assault": 2, "on_attack_destroy_below_self": true}},
	# ---------- 实干研究员：[强化][3]；[已强化][>] 你的法术费用减少 [1] 和 [A]（最低 [1]） ----------
	"ven-055-166": {"empower_cost": {"energy": 3}, "empower_max": 1,
		"on_empowered": {"spell_cost_reduce": {"energy": 1, "power": 1}}},
	# ---------- 崩解之沙：[反应]；若对手本回合打出过其他法术，则无效化一个法术 ----------
	# 注：完整反制需要法术对决链，原型沿用既有「反制窗口 + 提示」口径。
	"ven-039-166": {"reaction": true, "ops": [{"op": "counter_note"}]},
	# ---------- 帕卡监护者：当我移动时展示牌库顶；单位牌入手，否则入废牌堆并本回合 [S]+2 ----------
	"ven-033-166": {"on_move_reveal_top_unit_draw": true},
	# ---------- 帝国工具：[强化][2]；[T]：一名单位本回合 [S]+2，已强化则 +4 ----------
	"ven-077-166": {"empower_cost": {"energy": 2}, "empower_max": 1,
		"gear_t": {"op": "buff_unit", "n": 2, "n_empowered": 4}},
	# ---------- 广场守卫：你每控制一件装备，我的费用 -[1]；[法盾] ----------
	"ven-064-166": {"cost_reduce_per_gear": 1, "spell_shield": true},
	# ---------- 往日阴影：让最多两名单位从任意废牌堆返回其所属手牌 ----------
	"ven-103-166": {"ops": [{"op": "trash_to_hand_any", "n": 2}]},
	# ---------- 律法守护者：若你控制一处恰好两名单位的战场，费用 -[2] 和 [C] ----------
	"ven-119-166": {"cost_reduce_if_bf_two_energy": 2,
		"cost_reduce_if_bf_two_power": 1},
	# ---------- 忍法！气合盾：[反应]；一名单位抵挡其本回合将受到的 7 点伤害 ----------
	"ven-126-166": {"reaction": true, "ops": [{"op": "prevent_damage", "n": 7}]},
	# ---------- 念化盈虚：[反应]；强化一名单位（回合结束解除）/ 解除一名单位的强化（回合结束恢复） ----------
	"ven-035-166": {"reaction": true,
		"ops": [{"op": "choose_mode", "title": "选择一个效果", "auto_pick": 0,
			"modes": [
				{"text": "强化一名单位（回合结束时解除）",
					"ops": [{"op": "temp_empower", "dir": 1}]},
				{"text": "解除一名[已强化]单位的强化（回合结束时恢复）",
					"ops": [{"op": "temp_empower", "dir": -1}]},
			]}]},
	# ---------- 悲悯见证者：当我参与的战斗结束时强化我；[已强化][>] [S]+2 ----------
	"ven-028-166": {"empower_on_battle_end": true,
		"on_empowered": {"might_plus": 2}},
	# ---------- 惑心转意：[反应]；一名友方单位返回手牌 / 一名敌方单位本回合 [S]-2 ----------
	"ven-052-166": {"reaction": true,
		"ops": [{"op": "choose_mode", "title": "选择一个效果", "auto_pick": 1,
			"modes": [
				{"text": "让一名友方单位返回其所属手牌",
					"ops": [{"op": "bounce", "bf_only": false, "scope": "own",
						"allow_base": true}]},
				{"text": "给予一名敌方单位本回合 [S]-2",
					"ops": [{"op": "debuff_s", "n": 2}]},
			]}]},

	# =====================================================================
	# VEN（化神争锋）· 第 3 批
	# =====================================================================
	# ---------- 贴贴魄罗：我参与的战斗结束时，若本回合未受伤 → 抽 1 ----------
	"ven-024-166": {"battle_end_draw_if_undamaged": 1},
	# ---------- 战地乐团：打出时给予一名单位本回合 [S]+3 ----------
	"ven-026-166": {"on_play": [{"op": "buff_unit_s", "n": 3}]},
	# ---------- 杠锤 [装配][C] ----------
	"ven-027-166": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 1},
	# ---------- 老老魄罗：无法在你的前三个回合中被打出 ----------
	"ven-029-166": {"min_play_turn": 4},
	# ---------- 无情苦修者：[强化][3] → [已强化][法盾][坚守3] ----------
	"ven-030-166": {"empower_cost": {"energy": 3}, "empower_max": 1,
		"on_empowered": {"spell_shield": true, "defender": 3}},
	# ---------- 我流奥义！霞阵：友方 [S]+1 且本回合无法被敌方法术/技能指定；[流转][2] ----------
	"ven-031-166": {"flow": {"cost": {"energy": 2}},
		"ops": [{"op": "buff_s_untargetable", "n": 1}]},
	# ---------- 霜衣狼母：[强化][12]（每枚符文 -1）→ [已强化][S]+3 ----------
	"ven-032-166": {"empower_cost": {"energy": 12, "rune_reduce": 1},
		"empower_max": 1, "on_empowered": {"might_plus": 3}},
	# ---------- 砂岩奇美拉：位于战场时所有玩家召出阶段只能召出 1 枚符文 ----------
	"ven-036-166": {"channel_limit_one": 1},
	# ---------- 盗墓贼芭芭拉：打出时若控制 ≥7 枚符文 → 解除/摧毁一件敌方装备 ----------
	"ven-037-166": {"on_play": [{"op": "gear_strip_or_destroy", "min_runes": 7}]},
	# ---------- 阿卡丽：除非处于战斗中，否则无法被敌方法术/技能指定；移动到战场 [S]+2 ----------
	"ven-038-166": {"untargetable_unless_combat": true,
		"on_move_to_bf_buff_s": 2},
	# ---------- 钢爪：[法盾]；[强化][7] → [已强化][S]+7 ----------
	"ven-043-166": {"spell_shield": true, "empower_cost": {"energy": 7},
		"empower_max": 1, "on_empowered": {"might_plus": 7}},
	# ---------- 星界灵鹭：你打出每回合首张牌时，若我在战场 → 下一张卡费用 -[2] 和 -[A][A] ----------
	"ven-044-166": {"discount_next_card_on_first": true},
	# ---------- 抑制之盔：[强化][4][C]；对手法术 +[1]，[已强化] 再 +[A] ----------
	"ven-045-166": {"empower_cost": {"energy": 4, "power": 1}, "empower_max": 1,
		"enemy_spell_energy_plus": 1,
		"on_empowered": {"enemy_spell_power_plus": 1}},
	# ---------- 见习法师：[强化][2] → [洞察2]；[已强化][S]+1 ----------
	"ven-047-166": {"empower_cost": {"energy": 2}, "empower_max": 1,
		"on_empowered": {"might_plus": 1,
			"on_empower_op": [{"op": "predict", "n": 2}]}},
	# ---------- 深水打捞：抽一张；[流转][2] ----------
	"ven-049-166": {"flow": {"cost": {"energy": 2}},
		"ops": [{"op": "draw", "n": 1}]},
	# ---------- 迭代式设计：打出一名 3[S]「机器人」；[流转][2][C] ----------
	"ven-051-166": {"flow": {"cost": {"energy": 2, "power": 1}},
		"ops": [{"op": "spawn_token", "n": 1, "might": 3, "token_name": "机器人"}]},
	# ---------- 章獭：任一玩家在其第一/第二回合得分 → 改为抽 1 ----------
	"ven-053-166": {"score_to_draw_first_two_turns": true},
	# ---------- 秘密线人：[强化][3]；[已强化] 当我移动时抽 1 ----------
	"ven-057-166": {"empower_cost": {"energy": 3}, "empower_max": 1,
		"on_empowered": {"move_draw": 1}},
	# ---------- 散装机械魄罗：[休眠进场]；打出时若控制 ≥3 件装备 → 抽 1 ----------
	"ven-058-166": {"enter_exhausted": true,
		"on_play": [{"op": "draw_if_gear", "min": 3, "n": 1}]},
	# ---------- 电能震荡 [迅捷]：控制着 [已强化] 物体时 -[2]；对战场单位 4 伤 ----------
	"ven-059-166": {"quick": true, "cost_reduce_if_empowered_control": 2,
		"ops": [{"op": "damage", "n": 4, "bf_only": true}]},

	# =====================================================================
	# VEN（化神争锋）· 第 4 批
	# =====================================================================
	# ---------- 慎：据守时，此处其他友方单位恰好一名 → 抽 1 ----------
	"ven-170-166": {"on_hold_draw_if_solo_ally": true},
	# ---------- 慎的弟子：[待命]；此处其他友方单位恰好一名 → [坚守3] ----------
	"ven-117-166": {"ambush": true, "defender_if_solo_ally": 3},
	# ---------- 我流奥义！隼舞：2 伤敌方战场单位，然后移动一名友方；[流转][3][A] ----------
	"ven-140-166": {"flow": {"cost": {"energy": 3, "power": 1}},
		"ops": [{"op": "damage", "n": 2, "bf_only": true, "scope": "enemy",
			"then_move_ally": true}]},
	# ---------- 拉克丝：[T]：[反应] → [获得][2]，此法力仅能用于法术 ----------
	"ven-sp6-006": {"reaction": true, "unit_t": {"op": "gain_spell_mana", "n": 2}},
	# ---------- 拉文布鲁姆级长：对手打出装备时，可放逐自身以放逐该装备 ----------
	"ven-102-166": {"banish_self_on_enemy_gear": true},
	# ---------- 斯维因：[预知]；征服时，本回合打过非指示物单位/装备/法术 → 得 1 分 ----------
	"ven-173-166": {"on_play": [{"op": "forecast"}],
		"score_if_played_three_types": true},
	# ---------- 时空裂隙 [待命]：放逐一名单位，其拥有者无视费用打回同一位置 ----------
	"ven-066-166": {"ambush": true, "ops": [{"op": "banish_replay"}]},
	# ---------- 普朗克：[强化][C][C]；[已强化] 将眩晕/减[S]/弹回改为本回合[S]+3 ----------
	"ven-181-166": {"empower_cost": {"power": 2}, "empower_max": 1,
		"on_empowered": {"redirect_debuff_to_buff": 3}},
	# ---------- 暴走：可选额外[C]；友方+敌方互拼（付[C]则友方先+2[S]） ----------
	"ven-083-166": {"ops": [{"op": "choose_mode", "title": "是否支付额外[C]？",
		"auto_pick": 1, "modes": [
			{"text": "支付[C]：友方本回合 [S]+2，然后互拼",
				"ops": [{"op": "duel", "buff": 2, "pay_power": 1}]},
			{"text": "不支付：直接互拼",
				"ops": [{"op": "duel"}]},
		]}]},
	# ---------- 末日决斗：每名玩家保留自己最强的一名单位，摧毁其余 ----------
	"ven-090-166": {"ops": [{"op": "final_duel"}]},
	# ---------- 杰斯：打出时可摧毁一件友方装备；若如此做 → 免费打出一件费用 ≤[7] 的装备 ----------
	"ven-175-166": {"on_play": [{"op": "destroy_friendly_gear_then_free_gear"}]},
	# ---------- 残暴猎手：[强化][3] → [已强化][S]+2 与 [游走] ----------
	"ven-070-166": {"empower_cost": {"energy": 3}, "empower_max": 1,
		"on_empowered": {"might_plus": 2, "wander": true}, "wander": false},
	# ---------- 汲魂痛击：4 伤（≥7 符文则 7 伤）；该单位本回合被摧毁 → 召出休眠符文 ----------
	"ven-146-166": {"ops": [{"op": "damage", "n": 4, "n_if_runes": 7, "runes": 7,
		"bf_only": true, "channel_on_kill": true}]},
	# ---------- 洞察箴言 [反应]：一名敌方 [摧破/body] 单位本回合 [S]-5 ----------
	# 卡面原文「给予一名具有摧破特性的敌方单位 -5[S]」；摧破 = body（见 CardDB DOMAIN 映射），
	# 之前误填 order（序理/黄）→ 敌方身上没有序理单位时法术空放，看起来「没效果」。
	"ven-061-166": {"reaction": true, "ignore_spell_shield": true,
		"ops": [{"op": "debuff_s", "n": 5, "domain": "body", "scope": "enemy"}]},
	# ---------- 海克斯圆盘：[强化]—[T]；解除强化 + [1] + [T]：打出 3[S]「机器人」到基地 ----------
	"ven-087-166": {"empower_cost": {"energy": 0}, "empower_max": 1,
		"gear_t": {"op": "spawn_token", "n": 1, "might": 3, "token_name": "机器人",
			"unempower_cost": true, "energy": 1}},
	# ---------- 海克斯方程式：[休眠进场]；[T]：强化另一件装备 ----------
	"ven-062-166": {"enter_exhausted": true,
		"gear_t": {"op": "empower_other_gear"}},
	# ---------- 海洋亚龙：可打开放战场；打出时弹回一名非「龙」单位 ----------
	"ven-115-166": {"open_bf_deploy": true,
		"on_play": [{"op": "bounce_unit", "exclude_tag": "Dragon", "allow_base": true}]},
	# ---------- 深沉咆哮 [迅捷]：一名单位本回合 [S]+2；若其 [已强化] 则 +4 ----------
	"ven-072-166": {"quick": true,
		"ops": [{"op": "buff_s", "n": 2, "n_empowered": 4}]},
	# ---------- 深渊之触：打出两名 1[S]「触手」；[流转][3] ----------
	"ven-100-166": {"flow": {"cost": {"energy": 3}},
		"ops": [{"op": "spawn_token", "n": 2, "might": 1, "token_name": "触手"}]},
	# 注：灵魂折镜的完整「获得法术控制权/重新选择目标」需要法术对决链接管，
	# 原型沿用既有反制窗口口径，记录为提示。
	"ven-152-166": {"reaction": true, "ops": [{"op": "counter_note"}]},
	# ---------- 烈阳之鹰：[强化][2] → [已强化][S]+1 与 [法盾2] ----------
	"ven-122-166": {"empower_cost": {"energy": 2}, "empower_max": 1,
		"on_empowered": {"might_plus": 1, "spell_shield_n": 2}},
	# ---------- 焦躁的猫咪：变为活跃状态 → 本回合 [S]+2 ----------
	"ven-071-166": {"ready_buff_s": 2},
	# ---------- 狂袭：一名单位本回合 [S]+6；[流转][4] ----------
	"ven-081-166": {"flow": {"cost": {"energy": 4}},
		"ops": [{"op": "buff_s", "n": 6}]},
	# ---------- 狂野钩爪：看顶 5，放逐一个费用 ≤[5] 的单位/装备免费打出并强化，其余回收 ----------
	"ven-089-166": {"ops": [{"op": "dig_play_discount"}]},
	# ---------- 瑟提：打出/征服 → 获得 [增益]；消耗增益 → 本回合 [S]+4 ----------
	"ven-sp4-006": {"on_play": [{"op": "gain_self"}],
		"on_conquer_gain_self": true,
		"unit_t": {"op": "consume_gain_buff", "n": 4, "no_tap": true,
			"repeatable": true, "cost": {}}},
	# ================= VEN 第 5 批（24 张，VEN 全池收尾） =================
	# ---------- 瓶中星海：主阶段开始时，可选择摧毁另外三个友方单位或装备 → 获得 1 分 ----------
	"ven-067-166": {"start_main_destroy3_score": true},
	# ---------- 神圣守护者：此处其他友方单位不恰好一名 → 无法造成战斗伤害 ----------
	"ven-129-166": {"no_damage_unless_solo_ally": true},
	# ---------- 禁奥义！瞬狱影杀阵：[燃烧3] + 0[S]「影分身」；[流转][1][A][A] ----------
	"ven-144-166": {"flow": {"cost": {"energy": 1, "power_any": 2}},
		"ops": [{"op": "burn", "n": 3, "target": "self"},
			{"op": "spawn_shadow_clone"}]},
	# ---------- 织魂者：[伏击] ----------
	"ven-123-166": {"vanguard": true},
	# ---------- 终极统治 [迅捷]：一名单位本回合战力翻倍，并获得「[A][A]：让我变为活跃」 ----------
	"ven-142-166": {"quick": true, "ops": [{"op": "double_might"}]},
	# ---------- 维修专家：拥有等同于你控制装备数量的 [强攻] ----------
	"ven-076-166": {"assault_per_gear": 1},
	# ---------- 维克托：对手回合内你每打出一张牌 → 打出一名 1[S]「随从」到你的基地 ----------
	"ven-176-166": {"token_on_opp_turn_card": true},
	# ---------- 脱逃的灰背：[强化]—摧毁一名友方单位 → [已强化][S]+2 ----------
	"ven-124-166": {"empower_cost": {"destroy_ally": true}, "empower_max": 1,
		"on_empowered": {"might_plus": 2}},
	# ---------- 腐化巨龙：落后胜分 >3 时活跃进场；进攻时把此处 ≤5[S] 的敌方单位移回基地 ----------
	"ven-091-166": {"active_if_score_behind": 3,
		"on_attack_move_enemies_to_base_max_might": 5},
	# ---------- 艾瑞莉娅：[法盾]；被指定 / 变为活跃 → 本回合 [S]+1 ----------
	"ven-174-166": {"spell_shield_n": 1, "ready_buff_s": 1, "targeted_buff_s": 1},
	# ---------- 草包队长：当你打出另一名单位 → 我本回合 [S]+2 ----------
	"ven-121-166": {"on_ally_played_buff_s": 2},
	# ---------- 蕾欧娜：[坚守]；进攻时眩晕此处一名敌方单位 ----------
	"ven-184-166": {"shield_s": 1, "on_attack_stun_enemy": true},
	# ---------- 血戮：解除目标强化；战力 ≤3[S] 则摧毁；[流转][4][C][C] ----------
	"ven-127-166": {"flow": {"cost": {"energy": 4, "power": 2}},
		"ops": [{"op": "strip_empower_destroy", "max_might": 3}]},
	# ---------- 诺克萨斯爆破手：征服时可摧毁一件法力费用 ≤ 我战力的装备 ----------
	"ven-080-166": {"on_conquer_destroy_gear_below_might": true},
	# ---------- 遗落圣物：打出时与每个开始阶段 [燃烧1]；烧到单位牌 → 友方单位获得等量 [S] ----------
	"ven-108-166": {"on_play": [{"op": "burn1_unit_buff"}],
		"start_turn_burn1_unit_buff": true},
	# ---------- 锐雯：[百炼]；进攻时按身上每件武装对一名敌方单位造成 2 点伤害 ----------
	"ven-171-166": {"on_play": [{"op": "weaponmaster"}],
		"on_attack_damage_per_attached": 2},
	# ---------- 锯齿弯刀：[装配][C]；装配后宿主 [S]+2 ----------
	"ven-073-166": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 2},
	# ---------- 阿狸：进攻或防守时 → 此处一名敌方单位本回合 [S]-2（不低于 1） ----------
	"ven-sp3-006": {"on_attack_defend_debuff_enemy": 2},
	# ---------- 雷克顿：支付[1] → [S]+1；战力 ≥10 时强化；[已强化] 获得 [法盾] 与 [游走] ----------
	"ven-177-166": {"unit_t": {"op": "self_buff_s", "n": 1, "no_tap": true,
			"repeatable": true, "cost": {"energy": 1}},
		"empower_at_might": 10,
		"on_empowered": {"spell_shield": true, "wander": true}},
	# ---------- 雷恩加尔：[伏击]（可伏击到有敌方单位的战场，即使该处没有己方单位） ----------
	"ven-179-166": {"vanguard": true, "vanguard_enemy_bf": true},
	# ---------- 雷霆之怒 玛萨：可选择额外支付[C] → 打出时眩晕战场上的一名敌方单位 ----------
	"ven-120-166": {"on_play": [{"op": "pay_power_stun_enemy"}]},
	# ---------- 风灵瞬转 [迅捷]：战力 ≤3[S] 放逐，否则返回手牌 ----------
	"ven-106-166": {"quick": true,
		"ops": [{"op": "banish_or_bounce", "max_might": 3}]},
	# ---------- 黑心商人：打出时解除一个受你控制物体的强化 → 强化一个传奇/单位/装备 ----------
	"ven-082-166": {"on_play": [{"op": "move_empower"}]},
	# ---------- 龙角勇士：[壁垒] ----------
	"ven-118-166": {"bulwark": true},

	# =====================================================================
	# SFD（铸魂淬炼）· 第 1 批：基础装备 / 金币 / 简单关键词
	# =====================================================================
	# ---------- 三相之力 [装配][C]（装备提供 +2[S]） ----------
	"sfd-115-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 2},
	# ---------- 云游图鉴 [装配][C] ----------
	"sfd-086-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 2},
	# ---------- 先锋之眼 [装配][C]：所装配单位移动时，在此处打出一名 1[S]「随从」 ----------
	"sfd-153-221": {"equip": true, "equip_cost": {"power": 1},
		"on_host_move_spawn_token": {"might": 1, "token_name": "随从"}},
	# ---------- 反曲之弓 [装配][C] ----------
	"sfd-016-221": {"equip": true, "equip_cost": {"power": 1}},
	# ---------- 多兰之刃 [装配][C] ----------
	"sfd-095-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 2},
	# ---------- 多兰之盾 [装配][C] ----------
	"sfd-033-221": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 1, "equipped_bulwark": true},
	# ---------- 守护天使 [装配][C] ----------
	"sfd-051-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 1},
	# ---------- 暴风大剑 [装配][C] ----------
	"sfd-161-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 3},
	# ---------- 残暴之力 [装配][C] ----------
	"sfd-042-221": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 1, "equipped_might_plus_if_attached_this_turn": 2},
	# ---------- 海克斯注力刚壁 [装配][C] ----------
	"sfd-073-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 1},
	# ---------- 海克斯饮魔刀 [装配][C] ----------
	"sfd-102-221": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 1, "equipped_spell_shield": 1},
	# ---------- 狂徒铠甲 [装配][C] ----------
	"sfd-108-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 1},
	# ---------- 神圣剪刀 [装配][C] ----------
	"sfd-172-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 1},
	# ---------- 萃取 [装配][C] ----------
	"sfd-134-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 1},
	# ---------- 轻灵之靴 [装配][C] ----------
	"sfd-133-221": {"equip": true, "equip_cost": {"power": 1}, "equipped_might_plus": 2,
		"equipped_wander": true},
	# ---------- 阿瑞昂的陨落 [装配][1][C] ----------
	"sfd-030-221": {"equip": true, "equip_cost": {"energy": 1, "power": 1},
		"equipped_might_plus": 2},
	# ---------- 碎骨棒 [装配][1][C] ----------
	"sfd-118-221": {"equip": true, "equip_cost": {"energy": 1, "power": 1},
		"equipped_might_plus": 2},
	# ---------- 炉火斗篷 [唯我][装配][C] ----------
	"sfd-190-221": {"unique": true, "equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 3},
	# ---------- 灭世者的死亡之冠 [唯我][装配][C] ----------
	"sfd-191-221": {"unique": true, "equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 3},
	# ---------- 临终仪式 [装配] — 支付[C] 从废牌堆回收两张 ----------
	"sfd-150-221": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 2,
		"on_play": [{"op": "trash_recycle", "n": 2}]},
	# ---------- 舒瑞娅的安魂曲 [唯我][装配][C]：打出时让你的所有单位变为活跃 ----------
	"sfd-192-221": {"unique": true, "equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 2, "equipped_aura_wander_here": true,
		"on_play": [{"op": "ready_all_units"}]},
	# ---------- 布甲 [灵便][装配][C] ----------
	"sfd-064-221": {"equip": true, "equip_cost": {"power": 1}, "flexible": true,
		"equipped_defender": 2},
	# ---------- 斯特拉克的挑战护手 [灵便][装配][C] ----------
	"sfd-056-221": {"equip": true, "equip_cost": {"power": 1}, "flexible": true,
		"equipped_might_plus": 3},
	# ---------- 旋转飞斧 [灵便][装配][C][瞬息] ----------
	"sfd-186-221": {"equip": true, "equip_cost": {"power": 1}, "flexible": true,
		"fleeting": true, "equipped_might_plus": 3},
	# ---------- 长剑 [灵便][装配][C] ----------
	"sfd-022-221": {"equip": true, "equip_cost": {"power": 1}, "flexible": true,
		"equipped_might_plus": 2},
	# ---------- Z型驱动 [装配][1][C] ----------
	"sfd-090-221": {"equip": true, "equip_cost": {"energy": 1, "power": 1},
		"equipped_might_plus": 2},

	# ---------- 阿狸：进攻或防守时 → 此处一名敌方单位本回合 [S]-2（不低于 1） ----------
	"sfd-227-star-221": {"on_attack_defend_debuff_enemy": 2},
	"sfd-227-221": {"on_attack_defend_debuff_enemy": 2},
	# ---------- 艾瑞莉娅：[法盾]；被指定 / 变为活跃 → 本回合 [S]+1 ----------
	"sfd-225-star-221": {"spell_shield_n": 1, "ready_buff_s": 1, "targeted_buff_s": 1},
	"sfd-225-221": {"spell_shield_n": 1, "ready_buff_s": 1, "targeted_buff_s": 1},
	# ---------- 德莱厄斯：[鼓舞] 活跃进场；此处的其他友方单位 [S]+1 ----------
	"sfd-236-star-221": {"active_if_played_other": true, "buff_other_here_s": 1},
	"sfd-236-221": {"active_if_played_other": true, "buff_other_here_s": 1},
	# ---------- 瑟提：打出/征服→[增益]；消耗[增益]→本回合 [S]+4 ----------
	"sfd-232-star-221": {"on_play": [{"op": "gain_self"}],
		"on_conquer_gain_self": true,
		"unit_t": {"op": "consume_gain_buff", "n": 4, "no_tap": true,
			"repeatable": true, "cost": {}}},
	"sfd-232-221": {"on_play": [{"op": "gain_self"}],
		"on_conquer_gain_self": true,
		"unit_t": {"op": "consume_gain_buff", "n": 4, "no_tap": true,
			"repeatable": true, "cost": {}}},
	# ---------- 坏坏魄罗：征服 → 打出一个休眠「金币」 ----------
	"sfd-069-221": {"on_conquer_coin": 1},
	# ---------- 宝藏魔像：打出时打出四个休眠「金币」 ----------
	"sfd-174-221": {"on_play": [{"op": "spawn_coin", "n": 4, "active": false}]},
	# ---------- 显赫金主：据守 → 打出两个休眠「金币」 ----------
	"sfd-152-221": {"on_hold_coin": 2},
	# ---------- 寻宝猎人：移动 → 打出一个休眠「金币」 ----------
	"sfd-130-221": {"on_move_coin": 1},
	# ---------- 诚实掮客：[绝念] 打出一个休眠「金币」 ----------
	"sfd-155-221": {"deathknell": {"ops": [{"op": "spawn_coin", "n": 1}]}},
	# ---------- 天角牧者：每当我移动 → 抽 1 ----------
	"sfd-048-221": {"on_move_draw": 1},
	# ---------- 学徒铁匠：移动时展示牌库顶，装备牌入手否则回收 ----------
	"sfd-041-221": {"on_move_reveal_top_gear_draw": true},
	# ---------- 山猿老祖：当你给予我 [增益] → 让我变为活跃 ----------
	"sfd-047-221": {"empowered_ready": true},
	# ---------- 可靠攻城犬：此处有其他友方单位 → [S]+1 ----------
	"sfd-159-221": {"might_if_other_here": 1},
	# ---------- 凶翼：控制着其他「龙」→ 以活跃状态进场 ----------
	"sfd-094-221": {"active_if_other_tag": "Dragon"},
	# ---------- 劳伦特剑使：[强攻2] ----------
	"sfd-156-221": {"assault": 2},
	# ---------- 劳伦特护刃者：[游走] ----------
	"sfd-096-221": {"wander": true},
	# ---------- 纳沃利侦察兵：[法盾] ----------
	"sfd-037-221": {"spell_shield": true},
	# ---------- 沙墟啸匪：敌方法术和技能无法将我选作目标 ----------
	"sfd-105-221": {"untargetable_by_enemy": true},
	# ---------- 无畏先锋：可以打到敌方控制的战场 ----------
	"sfd-093-221": {"play_to_enemy_bf": true},

	# ---------- 四枚印章：[T]：[反应] — [获得][C] ----------
	"sfd-226-221": {"add_active": {"power": 1}},
	"sfd-231-221": {"add_active": {"power": 1}},
	"sfd-238-221": {"add_active": {"power": 1}},
	"sfd-229-221": {"add_active": {"power": 1}},
	# ---------- 玄冰之心 [T]：一名单位本回合 [S]+3 ----------
	"sfd-052-221": {"gear_t": {"op": "buff_unit", "n": 3}},
	# ---------- 先锋军备 [T]：打出三名 1[S]「随从」 ----------
	"sfd-168-221": {"gear_t": {"op": "spawn_token", "n": 3, "might": 1,
		"token_name": "随从"}},
	# ---------- 魄罗佳肴：打出时抽 1；[T] 支付 [1][C] + 摧毁此牌 → 抽 1 ----------
	# 官方原文：「当你打出此牌时，抽一张牌。支付[1]和[C]，[T]，摧毁此牌：抽一张牌。」
	# [1] 法力 + [C]（calm 符能）+ [T] 横置 + 摧毁自身全部是发动费用，抽牌是效果。
	# 费用统一放 extra_cost → pay_extra_cost/_pay_single 一次结清并消费手动支付偏好；
	# gear_activate_pay_preview 读同一份 extra_cost 弹手动支付页（维护者 2026-12-02）。
	"sfd-046-221": {"on_play": [{"op": "draw", "n": 1}],
		"gear_t": {"op": "draw", "n": 1,
			"extra_cost": {"energy": 1, "power": 1, "domain": "calm",
				"destroy_self": true}}},

	# ================= SFD 第 2 批（法术） =================
	# ---------- 先打再问：[迅捷] 一名单位本回合 [S]+5 ----------
	"sfd-097-221": {"quick": true, "ops": [{"op": "buff_s", "n": 5}]},
	# ---------- 先知之兆：[反应] 抽三张 ----------
	"sfd-087-221": {"reaction": true, "ops": [{"op": "draw", "n": 3}]},
	# ---------- 蛮荒之力：[反应][回响2] 一名单位 [S]+2 ----------
	"sfd-034-221": {"reaction": true, "echo": {"energy": 2},
		"ops": [{"op": "buff_s", "n": 2}]},
	# ---------- 封冻：[反应][回响2] 一名单位 [S]-2（敌我皆可） ----------
	"sfd-066-221": {"reaction": true, "echo": {"energy": 2},
		"ops": [{"op": "debuff_s", "n": 2, "scope": "any"}]},
	# ---------- 点沙成兵：[回响2] 打出一名 2[S]「黄沙士兵」 ----------
	"sfd-031-221": {"echo": {"energy": 2},
		"ops": [{"op": "spawn_token", "n": 1, "might": 2, "token_name": "黄沙士兵"}]},
	# ---------- 狩猎：让你的所有单位变为活跃 ----------
	"sfd-204-221": {"ops": [{"op": "ready_all_units"}]},
	# ---------- 痛苦之酬：[待命][迅捷] 3 点伤害 + 休眠「金币」 ----------
	"sfd-070-221": {"ambush": true, "quick": true,
		"ops": [{"op": "damage", "n": 3, "bf_only": true},
			{"op": "spawn_coin", "n": 1, "active": false}]},
	# ---------- 风箱炎息：[迅捷][回响 1C] 对同一位置最多三名单位各 1 点伤害 ----------
	"sfd-080-221": {"quick": true, "echo": {"energy": 1, "power": 1},
		"ops": [{"op": "damage", "n": 1, "same_loc": true, "shots": 3,
			"exclude_prev": true}]},
	# ---------- 雷霆突降：[待命][迅捷] 2 点伤害；进攻方则改为 4 点 ----------
	"sfd-017-221": {"ambush": true, "quick": true,
		"ops": [{"op": "damage", "n": 2, "bf_only": true, "n_if_attacker": 4}]},
	# ---------- 血钱：[迅捷] 摧毁战场 ≤2[S]；敌方 1 金币 / 友方 2 金币 ----------
	"sfd-162-221": {"quick": true,
		"ops": [{"op": "destroy", "max_might": 2, "scope": "any", "bf_only": true,
			"coin_if_enemy": 1, "coin_if_own": 2}]},
	# ---------- 坠渊之流：所有单位和装备返回其所属手牌 ----------
	"sfd-147-221": {"ops": [{"op": "bounce_all_units_gear"}]},
	# ---------- 实力至上：[反应] 每名[强力]单位抽 1 ----------
	"sfd-106-221": {"reaction": true, "ops": [{"op": "draw_per_strong"}]},
	# ---------- Arise!：每件装备一名 2[S]「黄沙士兵」，然后让两名变为活跃 ----------
	"sfd-198-221": {"ops": [{"op": "sand_soldiers_per_gear"}]},
	# ---------- 危险温度：[反应][回响1C] 你的[机械]单位本回合 [S]+1 ----------
	"sfd-182-221": {"reaction": true, "echo": {"energy": 1, "power": 1},
		"ops": [{"op": "buff_tag_s", "tag": "Mech", "n": 1}]},
	# ---------- 力量之缚：[反应][回响2] 两名友方单位 [S]+2 ----------
	"sfd-151-221": {"reaction": true, "echo": {"energy": 2},
		"ops": [{"op": "buff_s_group", "count": 2, "n": 2, "scope": "own"}]},
	# ---------- 产量激增：控制机械 → 费用 -2；3[S]「机器人」+ 抽 1 ----------
	"sfd-076-221": {"cost_reduce_if_tag_control": 2, "cost_reduce_tag": "Mech",
		"ops": [{"op": "spawn_token", "n": 1, "might": 3, "token_name": "机器人"},
			{"op": "draw", "n": 1}]},
	# ---------- 流沙陷坑：[迅捷] 摧毁战场上的一名单位 ----------
	"sfd-164-221": {"quick": true,
		"ops": [{"op": "destroy", "max_might": 0, "scope": "any", "bf_only": true}]},
	# ---------- Thwonk!：[行动][重复2] 眩晕一名进攻单位 ----------
	"sfd-040-221": {"repeat": {"energy": 2},
		"ops": [{"op": "stun", "who": "enemy", "bf_only": true}]},
	# ---------- 行军号令：[迅捷][回响3] 友方与敌方相互造成伤害 ----------
	"sfd-114-221": {"quick": true, "echo": {"energy": 3},
		"ops": [{"op": "duel"}]},
	# ---------- 火箭轰击：[回响 4C] 选择：基地 4 点伤害 / 摧毁一件装备 ----------
	"sfd-077-221": {"echo": {"energy": 4, "power": 1},
		"ops": [{"op": "choose_mode", "modes": [
			{"text": "对基地中的一名单位造成 4 点伤害",
				"ops": [{"op": "damage", "n": 4, "base_only": true}]},
			{"text": "摧毁一件装备",
				"ops": [{"op": "destroy_gear"}]}]}]},
	# ---------- 换换乐：[待命][迅捷] 同一处战场两名单位战力互换 ----------
	"sfd-145-221": {"ambush": true, "quick": true,
		"ops": [{"op": "swap_might"}]},
	# ---------- 距破之舞：[反应] 一名单位 [S]+2，另一名单位 [S]-2 ----------
	"sfd-196-221": {"reaction": true, "ops": [{"op": "buff_and_debuff", "n": 2}]},
	# ---------- 禁军之墙：[待命][迅捷] 战场上的任意数量友方单位移回基地 ----------
	"sfd-043-221": {"ambush": true, "quick": true,
		"ops": [{"op": "retreat_all_bf"}]},

	# ================= SFD 第 3 批（法术） =================
	# ---------- Guards!：[待命] 2[S] 黄沙士兵；可支付 [C] 让其活跃 ----------
	"sfd-154-221": {"ambush": true, "ops": [{"op": "sand_soldier_pay_ready"}]},
	# ---------- 诱饵：[回响2] 把一名敌方单位移到其友军所在的位置 ----------
	"sfd-129-221": {"echo": {"energy": 2}, "ops": [{"op": "pull_enemy_to_allies"}]},
	# ---------- 集结部队：[迅捷] 本回合友方单位打出时获得 [增益]；抽 1 ----------
	"sfd-166-221": {"quick": true,
		"ops": [{"op": "mass_gain_play"}, {"op": "draw", "n": 1}]},
	# ---------- 反击风暴：[反应] 抵挡一名单位下一次受到的伤害；抽 1 ----------
	"sfd-194-221": {"reaction": true,
		"ops": [{"op": "prevent_next_damage"}, {"op": "draw", "n": 1}]},
	# ---------- 断魂一扼：[反应] 摧毁一名友方，另一名友方获得其战力；抽 1 ----------
	"sfd-163-221": {"reaction": true, "ops": [{"op": "sacrifice_buff"}]},
	# ---------- 虚空猛冲：展示牌库顶两张，减费打出其中一张，其余入手 ----------
	"sfd-188-221": {"ops": [{"op": "dig2_play_discount", "n": 2, "discount": 2}]},
	# ---------- 奥术跃迁：[迅捷] 放逐并重打一名友方；3 伤；放逐此牌 ----------
	"sfd-200-221": {"quick": true, "flow": true, "ops": [{"op": "arcane_shift"}]},
	# ---------- 击倒：配装友方造成等同其战力的伤害，然后卸除一件武装 ----------
	"sfd-107-221": {"ops": [{"op": "equipped_strike"}]},
	# ---------- 前来相助：[待命][迅捷] 手牌单位 -3 费打到受你控制的战场 ----------
	"sfd-111-221": {"ambush": true, "quick": true,
		"ops": [{"op": "recruit_discount", "discount": 3}]},
	# ---------- 冷酷追击：[迅捷] 移动一名友方；可贴附武装；本回合征服后可回基地 ----------
	"sfd-184-221": {"quick": true, "ops": [{"op": "skirmish_move_attach"}]},
	# ---------- 恶意收购：[待命] 夺取敌方战场单位直到回合结束 ----------
	"sfd-202-221": {"ambush": true, "ops": [{"op": "hire_on"}]},
	# ---------- 极速反制：[反应] 反制以友方单位/装备为目标的敌方法术（见 COUNTER_SPELLS） ----------
	"sfd-045-221": {"reaction": true},
	# ---------- 强买强卖：[反应][回响2] 反制，除非其控制者支付 [2] ----------
	"sfd-136-221": {"reaction": true, "echo": {"energy": 2}},
	# ---------- 劳伦特心眼刀：[反应] 反制，并让友方获得等同该法术法力的 [S] ----------
	"sfd-206-221": {"reaction": true},

	# ================= SFD 第 4 批（单位 / 装备） =================
	# ---------- 壮壮魄罗：[百炼] ----------
	"sfd-099-221": {"weaponmaster": true},
	# ---------- 战斗厨神：[百炼] ----------
	"sfd-092-221": {"weaponmaster": true},
	# ---------- 机械迷：[急速]；贴附的每件武装提供双倍战力 ----------
	"sfd-068-221": {"haste": true, "gear_double_might": true},
	# ---------- 卡银娜·薇蕊泽：[急速]；移动到战场 → 在此处打出三名 1[S]「随从」 ----------
	"sfd-179-221": {"haste": true, "on_move_to_bf_spawn_tokens": 3},
	# ---------- 阿兹尔：[急速]；进攻时 → 把你的指示物单位移动到此处 ----------
	"sfd-177a-221": {"haste": true, "on_attack_tokens_move_here": true},
	# ---------- 绸舞士：移动到战场 → 另一名友方本回合 [S]+1 ----------
	"sfd-038-221": {"on_move_to_bf_buff_other": 1},
	# ---------- 皇家守卫：打出时在此处打出一名 2[S]「黄沙士兵」 ----------
	"sfd-157-221": {"on_play": [{"op": "spawn_token_here", "n": 1, "might": 2,
		"token_name": "黄沙士兵"}]},
	# ---------- 泡泡机：打出时让另一名「机械」友方变为活跃 ----------
	"sfd-062-221": {"on_play": [{"op": "ready_tag_ally", "tag": "Mech"}]},
	# ---------- 流沙术士：打出时摧毁一名 ≤3[S] 的敌方单位 ----------
	"sfd-158-221": {"on_play": [{"op": "destroy_enemy_max", "max_might": 3}]},
	# ---------- 斩剑浪客：打出时可摧毁一件装备 ----------
	"sfd-032-221": {"on_play": [{"op": "destroy_gear"}]},
	# ---------- 暗巷神偷：打出时可摧毁一件 ≤1 费装备 → 打出一个休眠「金币」 ----------
	"sfd-074-221": {"on_play": [{"op": "destroy_gear_low_then_coin", "max_energy": 1}]},
	# ---------- 晶能阻断器：打出时让一名单位本回合获得 [游走] ----------
	"sfd-007-221": {"on_play": [{"op": "grant_wander"}], "wander": false},
	# ---------- 哀哀魄罗：[绝念] 此处没有其他友方单位 → 抽 1 ----------
	"sfd-036-221": {"deathknell_if_solo_draw": 1},
	# ---------- 无名英雄：[绝念] 若为 [强力] 单位 → 抽 2 ----------
	"sfd-167-221": {"deathknell_if_powerful_draw": 2},
	# ---------- 兰博：你的「机械」获得 [S]+1；据守 → 基地打出一名 3[S]「机器人」 ----------
	"sfd-089a-221": {"aura_might_tag": {"tag": "Mech", "n": 1}, "on_hold_robot": 3},
	# ---------- 疾驰机械：你的「机械」获得 [法盾][游走]；有其它机械 → 活跃进场 ----------
	"sfd-071-221": {"aura_tag_keywords": {"tag": "Mech", "spell_shield": true,
		"wander": true}, "active_if_other_tag": "Mech"},
	# ---------- 赵信：[壁垒]；基地有 ≥2 名其他单位 → 活跃进场 ----------
	"sfd-176-221": {"bulwark": true, "active_if_base_units": 2},
	# ---------- 缇亚娜·冕卫：[法盾]；位于战场时对手无法得分 ----------
	"sfd-060-221": {"spell_shield": true, "block_enemy_score_here": true},
	# ---------- 禁魔石丰碑：[瞬息]；友方单位获得 [法盾] ----------
	"sfd-104-221": {"fleeting": true, "aura_friendly_spell_shield": true},
	# ---------- 垓兽：打出时其他友方本回合 [S]+2；被展示时 [获得][2] ----------
	"sfd-175-221": {"on_play": [{"op": "buff_other_units_s", "n": 2}],
		"reveal_gain": 2},
	# ---------- 卢锡安：[百炼]；每回合首次征服 → 变为活跃 ----------
	"sfd-113-221": {"weaponmaster": true, "on_conquer_ready_once": true},
	# ---------- 永恩：[百炼]；征服一处战场 → 对基地敌方单位造成等同战力的伤害 ----------
	"sfd-233-221": {"weaponmaster": true, "on_conquer_damage_base": true},
	"sfd-233-star-221": {"weaponmaster": true, "on_conquer_damage_base": true},
	# ---------- SFD 第 5 批 ----------
	# 滑板高手：控制着 ≥2 件装备 → 活跃进场
	"sfd-072-221": {"active_if_gear_count": 2},
	# 奥恩：[法盾2][百炼]；每有一件友方装备获得 [S]+1
	"sfd-085a-221": {"spell_shield_n": 2, "weaponmaster": true, "might_per_gear": 1},
	# 巨腕加藤：[法盾]；移动到战场 → 一名友方获得我的关键词与等同战力的 [S]
	"sfd-112-221": {"spell_shield": true, "on_move_to_bf_gift_self": true},
	# 烈娜塔：你的指示物以活跃状态进场
	"sfd-171-221": {"tokens_active": true},
	# 琢珥鱼：[急速]；每控制一名 [强力] 单位费用 -2
	"sfd-103-221": {"haste": true, "cost_reduce_per_powerful": 2},
	# 皇家随从：让一张传奇变为活跃或休眠
	"sfd-039-221": {"on_play": [{"op": "toggle_legend"}]},
	# 见习工程师：一件装备从废牌堆返回手牌
	"sfd-061-221": {"on_play": [{"op": "gear_from_trash"}]},
	# 先见机甲：你的「机械」单位获得 [预知]
	"sfd-065-221": {"aura_tag_on_play_predict": {"tag": "Mech", "n": 1}},
	# 仙灵龙：给予最多四名友方 [增益]；消耗增益 → 休眠金币
	"sfd-101-221": {"on_play": [{"op": "gain_allies", "n": 4}],
		"gain_consume_coin": true},
	# 大老千：双方各打出休眠金币，对手支付后你额外获得一个
	"sfd-081-221": {"on_play": [{"op": "charlatan_coins"}]},
	# 船猿：可支付 [1] → 获得 [增益]
	"sfd-098-221": {"on_play": [{"op": "pay_energy_gain"}]},
	# 芭茹队长：抽 1 张或获得 [增益]
	"sfd-091-221": {"on_play": [{"op": "flow", "flow": "baru_draw_or_gain"}]},
	# 霜衣幼崽：可支付 [1] → 一名单位本回合 [S]-2
	"sfd-067-221": {"on_play": [{"op": "flow", "flow": "frost_pay_debuff"}]},
	# 爆破队学员：可支付 [1][C] → 对战场上的一名单位造成 2 点伤害
	"sfd-013-221": {"on_play": [{"op": "pay_energy_power_damage", "n": 2}]},
	# 祖安混混：可摧毁一件友方装备 → 摧毁一件装备
	"sfd-160-221": {"on_play": [{"op": "pay_destroy_gear"}]},
	# 幽径守卫：据守 → 废牌堆一名单位或装备返回手牌
	"sfd-035-221": {"on_hold_recall_trash": true},
	# 贾克斯：[百炼]；武装贴附到我身上时可支付 [1] 抽 1 张
	"sfd-119-221": {"weaponmaster": true, "equip_pay_draw": true},
	# 进步荣光：使用装备主动技能 → 本回合 [S]+1
	"sfd-075-221": {"on_gear_activate_buff_s": 1},
	# 海克斯异常体：[T][反应] 支付 [A] → [获得] 等量法力
	"sfd-083-221": {"gear_t": {"op": "power_to_energy"}},
	# 远古簇碑：[T][反应] 支付法力 → [获得] 等量 [A]
	"sfd-117-221": {"gear_t": {"op": "energy_to_power"}},
	# 杰斯：可摧毁一件友方装备 → 本回合可从手牌无视法力费用打出一件 ≤7 费装备
	"sfd-084-221": {"on_play": [{"op": "destroy_friendly_gear_then_free_gear", "n": 7}]},
	# 吟风翼：[待命]；打出时让战场上另一名 ≤3[S] 单位返回其所属手牌
	"sfd-138-221": {"ambush": true,
		"on_play": [{"op": "bounce_weak_unit", "n": 3}]},
	# 戈拉斯克调酒师：[绝念] 从废牌堆无视费用打出一名 ≤[3]/≤[A] 单位
	"sfd-165-221": {"deathknell": {"ops": [
		{"op": "play_trash_unit_cheap", "max_energy": 3, "max_power": 1}]}},
	# 灵魂之轮：你将友方单位选为目标时，可支付 [1] 并横置 → 抽 1 张
	"sfd-144-221": {"target_ally_pay_draw": true},
	# 约德尔探险家：打出符能费用 ≥[A][A] 的卡牌 → 抽 1 张
	"sfd-100-221": {"on_power_card_draw": 2},
	# 超大型约德尔人：[坚守5][壁垒]；每据守 1 分费用 -[2][C]
	"sfd-055-221": {"defender": 5, "bulwark": true,
		"cost_reduce_per_hold_energy": 2, "cost_reduce_per_hold_power": 1},
	# 黑市掮客：从正面朝下打出卡牌 → 打出休眠「金币」
	"sfd-121-221": {"on_facedown_play_coin": true},
	# 破败王者之刃：[装配] —— 支付 [C]，摧毁一名友方单位
	"sfd-178-221": {"equip": true, "equip_cost_destroy_unit": true,
		"equipped_might_plus": 4},
	# 军团军需官：额外费用 —— 将一件友方装备返回其所属手牌
	"sfd-044-221": {"cost_return_gear": true,
		"on_play": [{"op": "return_friendly_gear_cost"}]},
	# 厄斐琉斯：为我贴附武装 → 三选一（本回合未选过）
	"sfd-224-221": {"aphelios_attach": true},
	"sfd-224-star-221": {"aphelios_attach": true},
	# 巴德：可让传奇休眠作为额外费用 → 将任意数量单位移动到开放战场
	"sfd-228-221": {"cost_exhaust_legend": true,
		"on_play": [{"op": "move_base_units_open_bf_choice"}]},
	"sfd-228-star-221": {"cost_exhaust_legend": true,
		"on_play": [{"op": "move_base_units_open_bf_choice"}]},
	# 卡尔玛：[预知]；每当你回收卡牌 → 给予一名友方 [增益]
	"sfd-237-221": {"on_play": [{"op": "predict", "n": 1}],
		"recycle_gain_ally": true},
	"sfd-237-star-221": {"on_play": [{"op": "predict", "n": 1}],
		"recycle_gain_ally": true},
	# 提莫：[待命]；防守或从正面朝下打出时展示牌库顶五张并按 [待命] 数量造成伤害
	"sfd-230-221": {"ambush": true, "defend_reveal_ambush_damage": 5},
	"sfd-230-star-221": {"ambush": true, "defend_reveal_ambush_damage": 5},
	# 夜之锋刃：[待命] 装备；从正面朝下打出时贴附到此处的友方单位
	"sfd-139-221": {"ambush": true, "equip": true, "equipped_might_plus": 2},
	# 索拉卡：战斗中最后承担伤害；此处战力更低的友方将被摧毁 → 移除伤害、横置、召回
	"sfd-239-221": {"soraka_redirect": true},
	"sfd-239-star-221": {"soraka_redirect": true},
	# 炼金科技桶：你在对手的回合打出法术 → 横置此装备，打出休眠「金币」
	"sfd-063-221": {"on_spell_opp_turn_coin": true},
	# 狂热粉丝：防守时摧毁自身 → 将一名进攻方单位移回其基地
	"sfd-128-221": {"on_defend_destroy_self_bounce_attacker": true},
	# 菲兹：打出时从废牌堆无视法力打出一张 ≤3 费法术，然后回收
	"sfd-140-221": {"on_play": [{"op": "play_trash_spell_cheap", "max_energy": 3}]},
	# 菲奥娜：你控制的单位变为 [强力] → 可支付 [C] 让其变为活跃
	"sfd-180-221": {"fiona_powerful_ready": true},
	# 装配架：[T] 支付 [1][C] 从废牌堆回收一名单位；否则打出一名 3[S]「机器人」
	"sfd-019-221": {"gear_t": {"op": "recycle_trash_unit_robot"}},
	# 德莱文 · 血斧飞旋：赢得战斗 → 休眠「金币」；进攻/防守时可支付 [C] → 本回合 [S]+2
	"sfd-020-221": {"on_win_combat_coin": 1,
		"on_attack_defend_pay_power_buff": {"cost": {"power": 1}, "buff_s": 2}},
	"sfd-020a-221": {"on_win_combat_coin": 1,
		"on_attack_defend_pay_power_buff": {"cost": {"power": 1}, "buff_s": 2}},
	# 迦娜：[反应]；打出时为此处友方移除伤害，并将一名敌方单位移回其基地
	"sfd-053-221": {"reaction": true,
		"on_play": [{"op": "heal_units_move_enemy_base"}]},
	# 追忆祭坛：友方单位被摧毁 → 横置此装备，抽 1 张，然后将一张手牌放到牌库底
	"sfd-169-221": {"on_friendly_destroyed_draw_cycle": true},
	# 阿克尚：[百炼]；可支付 [C][C] → 夺取一件敌方装备直到我离场
	"sfd-109-221": {"weaponmaster": true,
		"on_play": [{"op": "steal_enemy_gear_cost"}]},
	# 预时之门：[T] 支付 [A] → 本回合下一个法术获得 [回响]
	"sfd-078-221": {"gear_t": {"op": "next_spell_echo"}},
	# 斯弗尔尚歌：装配后复制宿主单位的技能描述（贴附期间持续生效）
	"sfd-059-221": {"equip": true, "equip_cost": {"energy": 1, "power": 1},
		"copy_host_abilities": true},
	# 虚空兽苗：当你要展示牌堆的卡牌时，先查看顶部第一张，可选择回收
	"sfd-018-221": {"reveal_precheck_recycle": true},
	# 雷克塞：进攻时展示牌库顶 2 张，可打出其中一张（单位可打到此处），其余回收
	"sfd-170-221": {"on_attack_reveal2_play": true},
	# ================= UNL（破限）第 1 批：关键词 / 触发 =================
	# 叨叨魄罗：[预知]
	"unl-224-219": {"on_play": [{"op": "predict", "n": 1}]},
	# 呸呸魄罗：[法盾]
	"unl-220-219": {"spell_shield": true},
	# 哀哀魄罗：[绝念] 落单时抽 1
	"unl-221-219": {"deathknell_if_solo_draw": 1},
	# 坏坏魄罗：征服 → 打出一个休眠「金币」
	"unl-222-219": {"on_conquer_coin": 1},
	# 壮壮魄罗：[百炼]
	"unl-223-219": {"weaponmaster": true},
	# 莽莽魄罗：[强攻]
	"unl-225-219": {"assault": 1},
	# 变异猫咪：[坚守2][壁垒]
	"unl-036-219": {"shield_s": 2, "bulwark": true},
	# 加里奥：[法盾][壁垒]；我无法造成战斗伤害
	"unl-171-219": {"spell_shield": true, "bulwark": true,
		"aura": {"no_combat_damage": true}},
	# 凶残颚鱼：另一名友方单位被摧毁 → 获得 1 经验
	"unl-129-219": {"on_other_friendly_destroyed_gain_xp": 1},
	# 幽魂半人马：另一名友方单位被摧毁 → 本回合 [S]+2
	"unl-068-219": {"on_other_friendly_destroyed_buff_s": 2},
	# 严厉军士：打出时，场上每有一名友方单位 → 获得 1 经验
	"unl-157-219": {"on_play": [{"op": "gain_xp_per_ally", "n": 1}]},
	# 暖春之使：[狩猎]；打出时获得 2 经验
	"unl-034-219": {"hunt": 1, "on_play": [{"op": "gain_xp", "n": 2}]},
	# 无极学徒：[狩猎]；[等级6] 打出时抽 1 张
	"unl-040-219": {"hunt": 1,
		"on_play": [{"op": "draw_if_level", "level": 6, "n": 1}]},
	# 黑色玫瑰要员：[强攻]；[绝念] 召出一枚休眠符文
	"unl-152-219": {"assault": 1,
		"deathknell": {"ops": [{"op": "channel_rune", "n": 1}]}},
	# 腐泥疏浚工：[绝念] 在基地打出一名 1[S]「战鹰」（[法盾]）
	"unl-153-219": {"deathknell": {"ops": [{"op": "spawn_token", "n": 1,
		"might": 1, "token_name": "战鹰", "kw": {"spell_shield": true}}]}},
	# 忠忠魄罗：[绝念] 被摧毁时未处于落单状态 → 抽 1 张
	"unl-156-219": {"deathknell_if_not_solo_draw": 1},
	# 乐芙兰：[强攻]；[绝念] 抽 1 张（开始阶段被摧毁则抽 2 张）
	"unl-172a-219": {"assault": 1, "deathknell_draw_start_phase": 1},

	# ================= UNL 第 2 批（法术 10 张） =================
	# 化为灰烬：让一件装备获得 [瞬息]
	"unl-070-219": {"ops": [{"op": "gear_fleeting"}]},
	# 占山为王：抽 1；你每控制一处战场便再抽 1 张
	"unl-015-219": {"ops": [{"op": "draw_per_control", "n": 1}]},
	# 处置命令：[反应] 二选一（对手回收废牌堆最多 3 张 / 抽 1）
	"unl-103-219": {"reaction": true, "ops": [{"op": "choose_mode",
		"title": "处置命令", "auto_pick": 0, "modes": [
		{"text": "让对手回收其废牌堆最多 3 张牌",
			"ops": [{"op": "opp_trash_recycle_or_draw", "n": 3, "w": 1}]},
		{"text": "抽 1 张牌", "ops": [{"op": "draw", "n": 1}]},
		]}]},
	# 实战经验：[反应] 一名单位本回合 [S]+1；[等级6] 改为 +3
	"unl-031-219": {"reaction": true,
		"ops": [{"op": "buff_s", "n": 1, "level": 6, "n_level": 3}]},
	# 月光之殇：[反应] 一名单位本回合 [S]-10（敌我皆可）
	"unl-066-219": {"reaction": true, "ops": [{"op": "debuff_s", "n": 10, "scope": "any"}]},
	# 月神恩赐：[反应] 弃 1 张手牌，然后抽 2 张
	"unl-125-219": {"reaction": true, "ops": [{"op": "discard_draw", "d": 1, "w": 2}]},
	# 月蚀：[反应] 一名单位本回合 [S]-4（敌我皆可），然后 [洞察1]
	"unl-063-219": {"reaction": true, "ops": [{"op": "debuff_s", "n": 4,
		"scope": "any", "then_predict": true, "then_predict_n": 1}]},
	# 狩魂：摧毁战场上一名不高于 3[S] 的单位
	"unl-159-219": {"ops": [{"op": "destroy", "max_might": 3,
		"bf_only": true, "scope": "any"}]},
	# 英勇冲锋：[迅捷] 友方 +1，并眩晕其所在位置的敌方单位
	"unl-155-219": {"quick": true,
		"ops": [{"op": "buff_s_stun_here", "n": 1}]},
	# 走开：[待命][迅捷] 眩晕一名单位；从手牌打出时抽 1
	"unl-042-219": {"ambush": true, "quick": true,
		"ops": [{"op": "stun", "who": "any"}, {"op": "draw_if_not_ambush", "n": 1}]},

	# ================= UNL 第 3 批（单位 / 装备 14 张） =================
	# 天声玄龙：当我征服一处战场时，让一名友方单位本回合 [S]+8
	"unl-027-219": {"on_conquer_buff_ally": 8},
	# 班德尔士兵：[等级3] 我以活跃状态进场
	"unl-151-219": {"level": 3, "level_active_entry": true},
	# 猩红飞鸽：如果我和另一名单位一起进攻一处战场 → [S]+2
	"unl-154-219": {"might_if_attacking_with_ally": 2},
	# 悠米：进攻或防守 → 此处另一名友方本回合 [S]+3 并获得 [壁垒]
	"unl-056-219": {"on_attack_defend_buff_ally_here": 3},
	# 热情的播报员：[后排]；据守 → 给予此处的所有单位 [增益]
	"unl-043-219": {"soraka_redirect": true, "backline": true,
		"on_hold_gain_all_here": true},
	# 惊艳守护者：[狩猎]；消耗2经验 → 给予我 [增益]
	"unl-162-219": {"hunt": 1,
		"unit_t": {"cost": {"xp": 2}, "op": "gain_self"}},
	# 竞技场人气王：[狩猎]；消耗2经验 → 给予我 [增益]
	"unl-102-219": {"hunt": 1,
		"unit_t": {"cost": {"xp": 2}, "op": "gain_self"}},
	# 牧魂人：你的指示物单位获得 [S]+1
	"unl-077-219": {"token_aura_might": 1},
	# 晋升信徒：本回合打出法术消耗 ≥4 → 我获得 [S]+4
	"unl-004-219": {"might_if_spell_energy_spent": {"min": 4, "n": 4}},
	# 冰谷弓箭手：进攻时可支付 [1] → 此处一名单位本回合 [S]-1
	"unl-065-219": {"on_attack_pay_debuff_here": {"cost": {"energy": 1}, "n": 1}},
	# 悚悚魄罗：进攻时可支付 [1] → 将此处一名敌方单位移回其基地
	"unl-137-219": {"on_attack_pay_move_enemy_base": {"cost": {"energy": 1}}},
	# 枯萎战斧：[装配][1][C]
	"unl-019-219": {"equip": true, "equip_cost": {"energy": 1, "power": 1},
		"equipped_might_plus": 4},
	# 灵魂之剑：[装配][C]
	"unl-039-219": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 1,
		"equipped_might_if_level": {"level": 3, "n": 1}},
	# 牧人的传家宝：打出时获得 1 经验；[装配] 消耗 1 经验
	"unl-158-219": {"equip": true, "equip_cost": {"xp": 1},
		"equipped_might_plus": 2,
		"on_play": [{"op": "gain_xp", "n": 1}]},

	# ================= UNL 第 4 批（法术 12 张） =================
	# 动物之友：[反应] 你的单位每有一种下列标签（鸟类/猫科/犬形/魄罗）→ 所选单位 [S]+1
	"unl-046-219": {"reaction": true, "ops": [{"op": "buff_s_per_tags",
		"tags": ["Bird", "Cat", "Dog", "Poro"]}]},
	# 台前作秀：[反应][回响2] 抽 1 张
	"unl-061-219": {"reaction": true, "echo": {"energy": 2},
		"ops": [{"op": "draw", "n": 1}]},
	# 巨人之战：选择两名单位，相互以自身战力造成伤害
	"unl-110-219": {"ops": [{"op": "duel_any"}]},
	# 怒吼清算：[回响]（弃一张手牌）一名单位本回合获得 [强攻4]
	"unl-017-219": {"echo": {"discard": 1},
		"ops": [{"op": "assault", "n": 4}]},
	# 持卫的裁决：[迅捷] 一名敌方战场单位被其拥有者置于牌库顶或底
	"unl-204-219": {"quick": true, "ops": [{"op": "to_deck"}]},
	# 暗影的召唤：一名没有[瞬息]的友方获得 [瞬息]；抽 2 张
	"unl-165-219": {"ops": [{"op": "give_fleeting_draw", "n": 2}]},
	# 破败之咒：摧毁所有单位
	"unl-180-219": {"ops": [{"op": "destroy_all_units"}]},
	# 精灵迸发：两名活跃的 3[S]「精灵」指示物，具有 [瞬息]
	"unl-069-219": {"ops": [{"op": "spawn_token", "n": 2, "might": 3,
		"token_name": "精灵", "active": true, "fleeting": true}]},
	# 聚心凝神：抽 2 张；[等级6] 此牌费用 -2，[等级11] 改为 -4
	"unl-091-219": {"cost_level_reduce": [
		{"level": 6, "n": 2}, {"level": 11, "n": 4}],
		"ops": [{"op": "draw", "n": 2}]},
	# 致命华彩：对一名敌方单位造成 3 点伤害；其本回合被摧毁时打出休眠「金币」
	"unl-073-219": {"ops": [{"op": "damage", "n": 3, "scope": "enemy",
		"coin_on_kill": true}]},
	# 造化弄人：[反应] 一名友方与一名敌方返回其所属手牌
	"unl-128-219": {"reaction": true,
		"ops": [{"op": "bounce_friendly_then_enemy"}]},
	# 隔绝：一名敌方单位从战场移回基地；若该战场有落单的敌方单位则抽 1
	"unl-124-219": {"ops": [{"op": "move_enemy_base_draw_solo", "n": 1}]},

	# ================= UNL 第 5 批（单位 / 装备 14 张） =================
	# 冰封宝石：你在每回合内抽第二张牌时 → 一名友方本回合 [S]+2
	"unl-074-219": {"on_second_draw_buff_s": 2},
	# 永黯潜伏者：打出时弃 1 张手牌，然后抽 1 张
	"unl-123-219": {"on_play": [{"op": "discard_draw", "d": 1, "w": 1}]},
	# 破败大鲨炮：[绝念] 对一名敌方单位造成 4 点伤害
	"unl-067-219": {"deathknell": {"ops": [{"op": "damage", "n": 4}]}},
	# 调皮猎手：打出时在此处打出一名 1[S]「战鹰」（[法盾]）
	"unl-033-219": {"on_play": [{"op": "spawn_token_here", "n": 1, "might": 1,
		"token_name": "战鹰", "kw": {"spell_shield": true}}]},
	# 移动栖木：[法盾]；打出时对手打出一名 1[S]「战鹰」（[法盾]）
	"unl-130-219": {"spell_shield": true,
		"on_play": [{"op": "spawn_token_opponent", "n": 1, "might": 1,
			"token_name": "战鹰", "kw": {"spell_shield": true}}]},
	# 踏苔蜥：[狩猎2]；[等级3] 我获得 [S]+1 与 [法盾]
	"unl-047-219": {"hunt": 2, "level": 3, "level_might_plus": 1,
		"level_spell_shield": true},
	# 风行狐：[狩猎2]；[等级3] 我获得 [S]+1 与 [游走]
	# 数据层把描述里的 [游走] 标成常驻，本卡的 [游走] 是 [等级3] 条件获得
	"unl-075-219": {"hunt": 2, "level": 3, "level_might_plus": 1,
		"level_wander": true, "wander": false},
	# 黛安娜：[伏击]；你每打出一个法术 → 我本回合 [S]+2
	"unl-149a-219": {"vanguard": true, "on_spell_cast_buff_s": 2},
	# 蔚：[伏击]；我进攻时 → 眩晕此处一名敌方单位
	"unl-176a-219": {"vanguard": true, "on_attack_stun_enemy": true},
	# 野爪兽王：[壁垒]；此处战力低于我的友方无法被敌方法术/技能指定
	"unl-057-219": {"bulwark": true, "untargetable_weaker_here": true},
	# 花瓣仙子：[瞬息]；我所在的战场每有一名拥有 [瞬息] 的单位 → [S]+1
	"unl-076-219": {"might_per_fleeting_here": 1},
	# 诱人仙灵：我移动到一处战场时 → 将一名其他战场的敌方单位拉到该战场
	"unl-112-219": {"on_move_to_bf_pull_enemy": true},
	# 魅惑之灵：打出时选择一名玩家，让其弃 1 张手牌（原型选对手）
	"unl-121-219": {"on_play": [{"op": "opp_discard", "n": 1}]},
	# 薇古丝：[法盾]；对手打出一名单位时，若我在战场上 → 眩晕该单位且其本回合无法移动
	"unl-150-219": {"spell_shield": true, "on_opp_unit_play_stun": true},

	# ================= UNL 第 6 批（单位 / 装备 14 张） =================
	# 提灯海煞：打出时所有不高于 2[S] 的单位返回其所属手牌
	"unl-132-219": {"on_play": [{"op": "bounce_all_weak", "n": 2}]},
	# 星獒：打出时让你废牌堆中一名鸟类/猫科/犬形/魄罗单位返回手牌
	"unl-167-219": {"on_play": [{"op": "trash_tag_unit_to_hand",
		"tags": ["Bird", "Cat", "Dog", "Poro"]}]},
	# 精灵女王：打出时与你的开始阶段开始时 → 在基地打出一名活跃的 3[S]「精灵」（[瞬息]）
	"unl-084-219": {
		"on_play": [{"op": "spawn_token", "n": 1, "might": 3,
			"token_name": "精灵", "active": true, "fleeting": true}],
		"start_phase_spawn_token": {"n": 1, "might": 3,
			"token_name": "精灵", "active": true, "fleeting": true}},
	# 特雷弗·达顿尔：[坚守]；据守一处战场时在此处打出一名活跃的 3[S]「精灵」（[瞬息]）
	"unl-048-219": {"defender": 1,
		"on_hold_spawn_token": {"n": 1, "might": 3, "token_name": "精灵",
			"active": true, "fleeting": true}},
	# 戏精远见家：[绝念] 洞察 2
	"unl-062-219": {"deathknell": {"ops": [{"op": "predict", "n": 2}]}},
	# 树根先生：[急速]；我移动至战场时获得 2 经验
	"unl-127-219": {"haste": true, "on_move_to_bf_gain_xp": 2},
	# 影卫：本回合你的开始阶段有友方单位被摧毁 → 我以活跃状态进场
	"unl-037-219": {"active_if_start_phase_destroyed": true},
	# 艾蕾，头号拥趸：[法盾]；我在战场上时此处其他友方单位获得 [法盾]
	"unl-041-219": {"spell_shield": true, "aura_here_spell_shield": true},
	# 啃啃：对手控制被眩晕的单位 → 费用 -2 且以活跃状态进场
	"unl-035-219": {"cost_reduce_if_opp_stunned": 2, "active_if_opp_stunned": true},
	# 卡兹克：[伏击]；进攻或防守时此处敌方落单 → 本回合 [S]+2 并获得 2 经验
	"unl-143a-219": {"vanguard": true,
		"on_attack_defend_solo_enemy": {"buff_s": 2, "xp": 2}},
	# 卑鄙之喉：[伏击]；此处战力低于我的敌方单位无法造成战斗伤害；据守时抽 1
	"unl-060a-219": {"vanguard": true, "no_combat_damage_below_me": true,
		"on_hold_draw": 1},
	# 绵绵魄罗：[T] 打出两名 1[S]「战鹰」（[法盾]），须位于战场上
	"unl-160-219": {"unit_t": {"cost": {}, "op": "spawn_token", "n": 2,
		"might": 1, "token_name": "战鹰", "kw": {"spell_shield": true},
		"require_bf": true}},
	# 黑影：打出至战场则以活跃状态进场；[T] 支付 [1][A] → 眩晕此处一名敌方单位
	"unl-194-219": {"active_if_played_to_bf": true,
		"unit_t": {"cost": {"energy": 1, "power": 1}, "op": "stun",
			"require_bf": true}},
	# 新月禁卫：本回合打出过法术 → 可支付 [C] 让我以活跃状态进场
	"unl-122-219": {"active_if_spell_turn_pay_power": 1},

	# ================= UNL 第 7 批（单位 / 装备 14 张） =================
	# Daisy!：活跃进场；你的单位每有一种鸟类/猫科/犬形/魄罗标签 → 费用 -1；
	# 进攻时若四种标签齐备 → 眩晕此处一名敌方单位
	"unl-196-219": {"active_entry": true,
		"cost_reduce_per_tag_count": {"tags": ["Bird", "Cat", "Dog", "Poro"], "n": 1},
		"on_attack_stun_if_all_tags": true},
	# 厄塔汗：可选摧毁友方单位作为额外费用 → 按其费用减费；
	# 进攻时防守方必须摧毁其在此处的一名单位
	"unl-170-219": {"optional_destroy_friendly_cost": true,
		"on_attack_defender_sacrifice": true},
	# 娜美：可选支付 [C] → 打出时眩晕一名敌方单位；
	# 据守 → 本回合下一名单位以活跃状态进场并获得 [增益]
	"unl-052-219": {"optional_pay_power": {"power": 1},
		"on_play_if_paid": [{"op": "stun_enemy_any"}],
		"on_hold_next_unit_ready_gain": true},
	# 安全检查员：可选消耗 3 经验 → 打出时每名玩家摧毁自身一名单位（你免除）
	"unl-164-219": {"optional_pay_xp": 3,
		"on_play": [{"op": "each_player_destroy_unit"}]},
	# 环刃舞者：[伏击]；打出时让你此处的其他单位本回合获得 [坚守]
	"unl-071-219": {"vanguard": true,
		"on_play": [{"op": "defender_allies_here", "n": 1}]},
	# 莉莉娅：[急速]；当我移动时 → 在我移动的起点位置打出一名 3[S]「精灵」（[瞬息]）
	# 精灵只带 [瞬息] 不带 [急速] → 按常规休眠进场（2026-11-25 维护者拍板）。
	"unl-082-219": {"haste": true,
		"on_move_spawn_token_origin": {"n": 1, "might": 3,
			"token_name": "精灵", "active": false, "fleeting": true}},
	# 巨牙海兽：消耗 3 经验：[T] → 你在此处的单位本回合获得 [游走]
	"unl-126-219": {"unit_t": {"cost": {"xp": 3}, "op": "wander_allies_here",
		"require_bf": true}, "wander": false},
	# 远古巨龙：你造成的任意数量伤害都足以摧毁敌方单位；
	# 打出时在每个位置选择最多一名敌方单位各造成 1 点伤害
	"unl-118-219": {"any_damage_lethal": true,
		"on_play": [{"op": "damage_one_each_location", "n": 1}]},
	# 迅捷蟹：打出时抽 1；[绝念] 对手展示手牌，获得 1 经验
	"unl-053-219": {"on_play": [{"op": "draw", "n": 1}],
		"deathknell": {"ops": [{"op": "reveal_hand_gain_xp", "n": 1}]}},
	# 派克：[待命][后排]；每回合限一次，位于战场上时敌方单位被摧毁 → 休眠「金币」
	"unl-145a-219": {"ambush": true, "backline": true,
		"on_enemy_destroyed_gold_once": true},
	# 追猎雪狼：[伏击]；必须摧毁一名鸟类/猫科/犬形/魄罗友方单位作为额外费用，
	# 可打出到该单位所在战场
	"unl-166-219": {"vanguard": true,
		"extra_destroy_friendly_tags": ["Bird", "Cat", "Dog", "Poro"]},
	# 波比：可选消耗 3 经验作为额外费用 → 费用 -3；[伏击][壁垒]
	"unl-178a-219": {"vanguard": true,
		"optional_pay_xp_reduce_cost": {"xp": 3, "reduce": 3},
		"bulwark": true},
	# 娅希拉：当我据守一处战场时 → 下一个主阶段开始时可将一名敌方单位移到该战场
	"unl-050-219": {"on_hold_next_main": {"op": "pull_enemy_to_bf"}},
	# 苍蓝雕纹魔像：[坚守2]；据守效果额外触发一次；据守 → 下一个主阶段开始时 [获得][A]
	"unl-087a-219": {"defender": 2, "double_hold_trigger": true,
		"on_hold_next_main": {"op": "gain_power", "n": 1}},

	# ================= UNL 第 8 批（法术 10 张） =================
	# 口径：能用既有 op 精确表达的按卡面实现；需要「额外费用 / 双目标链 / 复制体」
	# 的分支按原型可执行的近似实现，逐条在注释里写明，日志也会如实写出近似口径。
	# ---------- 龙虎双雄 [回响2]：看顶 3，展示 1 名单位抽取，其余回收 ----------
	# [精确] peek_pick 的 only_unit 过滤器只展示单位牌；无单位时整批回收、牌库顺序不变。
	"unl-032-219": {"echo": {"energy": 2},
		"ops": [{"op": "peek_pick", "n": 3, "only_unit": true}]},
	# ---------- 升龙踢：移动一名敌方单位；[等级6] 追加眩晕 ----------
	# [精确] 目标、落点、[等级6] 追加的眩晕目标全部由玩家真实指定；
	#        经验 < 6 时第三步自动跳过，不弹无意义的浮层。
	"unl-038-219": {"ops": [{"op": "pick_chain", "then": "rising_kick", "steps": [
		{"kind": "unit", "scope": "enemy", "title": "选择要移动的敌方单位",
			"hint": "官方原文：移动一名敌方单位。[等级6] 追加 [眩晕] 一名敌方单位。"},
		{"kind": "bf", "title": "选择移动到的战场",
			"hint": "把所选敌方单位移动到这一处战场。"},
		{"kind": "unit", "scope": "enemy", "require_xp": 6, "no_exclude": true,
			"title": "[等级6] 选择要眩晕的敌方单位",
			"hint": "拥有不少于 6 经验时才会出现这一步；被眩晕的单位本回合无法造成战斗伤害。"},
	]}]},
	# ---------- 新月打击 [迅捷]：一处战场一名敌方 4 伤，同处其他敌方各 1 伤 ----------
	# [精确] 用新增的 splash_n / splash_same_bf 参数在伤害结算时溅射。
	"unl-072-219": {"quick": true,
		"ops": [{"op": "damage", "n": 4, "bf_only": true, "scope": "enemy",
			"splash_n": 1, "splash_same_bf": true}]},
	# ---------- 战斗号令：己方单位 → 己控战场 → 对手跟进一名到该处 ----------
	# [精确] 三步真实挑选。第 3 步的决策方是对手自己（decider=opponent）：
	#        官方「选择一名对手，该对手将自己控制的一名单位移动至该战场」，
	#        2 人局对手唯一，故直接由对手侧出决策（热座切视角、AI 局由 AI 自选）。
	#        候选仍按链发起者视角过滤（scope="enemy" = 对手的单位）。
	"unl-101-219": {"ops": [{"op": "pick_chain", "then": "battle_order", "steps": [
		{"kind": "unit", "scope": "ally", "title": "选择要移动的你方单位",
			"hint": "官方原文：将你控制的一名单位移动至你控制的一处战场。"},
		{"kind": "bf", "only_mine": true, "title": "选择你控制的战场",
			"hint": "官方原文：移动至你控制的一处战场。随后对手将一名单位移动到该战场。"},
		{"kind": "unit", "scope": "enemy", "decider": "opponent",
			"title": "对手跟进：由对手自己选一名单位",
			"hint": "官方原文：选择一名对手，该对手将自己控制的一名单位移动至该战场。"
				+ "（该选择由对手作出，不由你代选。）"},
	]}]},
	# ---------- 存在焦虑 [迅捷][回响2]：眩晕一名进攻中的敌方单位 ----------
	# [精确] bounce_if_stunned：目标已眩晕则改为返回其所属手牌（官方分支）。
	"unl-134-219": {"quick": true, "echo": {"energy": 2},
		"ops": [{"op": "stun", "who": "enemy", "bf_only": true,
			"bounce_if_stunned": true}]},
	# ---------- 强制征召：可选耗 5 经验，夺取一名战场敌方单位控制权并召回 ----------
	# [精确] 「你可以选择消耗5经验，作为打出此牌的额外费用」→ UI 确认浮层；
	#        未支付只能选 ≤3[S] 的战场敌方单位，支付后改为任意敌方单位。
	"unl-140-219": {"extra_cost": {"xp": 5, "optional": true,
			"label": "消耗 5 经验 → 可夺取任意战力单位"},
		"ops": [{"op": "steal", "might_cap_unpaid": 3}]},
	# ---------- 强行复活 [反应]：摧毁一名友方为额外费用，从废牌堆免费打出单位 ----------
	# [精确] 「你必须摧毁一名友方单位」为强制额外费用；上限改为「法力/符能费用
	#        均不高于被摧毁单位」（不写死数值），且 trash_play_free 真把单位打到基地。
	"unl-142-219": {"reaction": true,
		"extra_cost": {"destroy_friendly": 1, "label": "摧毁一名友方单位"},
		"ops": [{"op": "trash_play_unit_free", "max_energy": 99,
			"use_destroyed_cost": true}]},
	# ---------- 忠诚不渝：动物标签减费；从废牌堆免费打出 ≤2 费单位 ----------
	# [精确] 减费挂在统一费用函数上（影响能否打出，不是事后返还）；废牌堆免费打出精确。
	"unl-168-219": {"cost_reduce_if_trash_tag": {
			"tags": ["Bird", "Cat", "Dog", "Poro"], "max_energy": 2, "n": 2},
		"ops": [{"op": "trash_play_unit_free", "max_energy": 2}]},
	# ---------- 牺牲 [反应]：摧毁友方强力单位 → 抽 2 + 召 1 枚休眠符文 ----------
	# [精确] 「你必须摧毁一名友方[强力]单位」（战力 ≥5）为强制额外费用；付不起时整张牌不可打出。
	"unl-173-219": {"reaction": true,
		"extra_cost": {"destroy_friendly": 1, "destroy_friendly_min_might": 5,
			"label": "摧毁一名 5[S]+ 友方单位"},
		"ops": [{"op": "draw", "n": 2},
			{"op": "channel_rune", "n": 1, "exhausted": true}]},
	# ---------- 涌泉之恨：摧毁战场上的一名单位；≤3[S] 时可从废牌堆重播此牌 ----------
	# [精确] 官方原文（2026-04-03 Unleashed 勘误后）：
	#   「摧毁战场上的一名单位。然后，如果该单位不高于3[S]，则进行一次：
	#     你可以选择支付[A]，以此将此牌从废牌堆中打出。」
	#   · 摧毁对象 = 战场上的任意单位（友敌皆可，scope any + bf_only）。
	#   · 「不高于 3[S]」在被摧毁后判定 → 触发一次「支付 [A] 从自己的废牌堆打出此牌」。
	#   · errata 的「do this」= 每次结算只做一次；重播本身仍要付 [A]，
	#     链长受场上符文数限制，不会无限循环（引擎另有深度上限兜底）。
	"unl-186-219": {"ops": [{"op": "destroy", "bf_only": true, "scope": "any",
		"trash_replay_if_might_le": 3, "trash_replay_cost": {"power_any": 1}}]},

	# =====================================================================
	# UNL（破限）· 第 9 批：审计剩余 38 张全量挂接
	# 口径：能用现有解释器精确表达的标 [精确]；需要新增引擎状态的标 [近似]，
	#       并在注释里写明省略了哪一段，绝不静默吞掉效果文本。
	# 本批为引擎新增 9 个通用复合 op（spawn_copy / alpha_strike / gather_enemies /
	# bounce_below_ally / moon_fall / swap_allies_draw / foe_hand_play_stun /
	# save_next_death / move_ally_then_enemy）、gear_t 的 stun_enemy、
	# 以及 on_play 的 grant_next_spell_echo 字段与 kill_unit 的撤退保护拦截。
	# =====================================================================

	# ---------------- 法术 11 张 ----------------
	# 完美谢幕 [回响]：[1] / [A] / [1]和[A] 三种额外费用各可付一次，
	# 每次重复都「选择一个未选过的效果」，最多结算 4 次。
	# [精确] 三种费用分别计数、已选效果不重复列出、每种费用真扣（[1] 横置符文 /
	#        [A] 回收一枚符文）、四次结算相互独立。
	# [口径纠偏 · 第 15 批] 旧注释写「未强制两笔费用取自不同符文」，这条要求不存在：
	#        Core Rules 164.2 / 166 / 204.4.b.1 —— 符文产出进「符文池」而非挂在符文上，
	#        同一枚符文可先横置产 1 能量、再回收产 1 [A]（floating）。
	#        故 [1]和[A] 由 _pay_single 顺序扣付即符合官方，无引擎改动。
	"unl-182-219": {"ops": [{"op": "echo_repeat",
		"title": "完美谢幕", "costs": [
			{"text": "[1]", "energy": 1},
			{"text": "[A]", "power_any": 1},
			{"text": "[1]和[A]", "energy": 1, "power_any": 1},
		], "modes": [
			{"text": "抽一张牌", "ops": [{"op": "draw", "n": 1}]},
			{"text": "对战场上的一名单位造成 2 点伤害", "ops": [
				{"op": "damage", "n": 2, "bf_only": true, "scope": "any"}]},
			{"text": "对基地中的一名单位造成 3 点伤害", "ops": [
				{"op": "damage", "n": 3, "base_only": true, "scope": "any"}]},
			{"text": "让战场上的一名单位在本回合内 [S]-4", "ops": [
				{"op": "debuff_s", "n": 4, "bf_only": true, "scope": "any"}]},
		]}]},
	# 对峙：选一名友方 + 选一处战场，该处更弱的敌方移回基地，获得 1 经验
	# [精确] 官方「选择一名友方单位和一处战场」→ 两步真实挑选，按所选战场结算。
	"unl-107-219": {"ops": [{"op": "pick_chain", "then": "confront",
		"spec": {"xp": 1}, "steps": [
		{"kind": "unit", "scope": "ally", "title": "选择参照用的友方单位",
			"hint": "官方原文：选择一名友方单位和一处战场。将该战场上所有战力低于所选单位的敌方单位移动到其基地。获得1经验。"},
		{"kind": "bf", "title": "选择要清场的战场",
			"hint": "只有这一处战场上、战力低于所选友方的敌方单位会被移回基地。"},
	]}]},
	# 战术撤退 [反应]：本回合该单位下次被摧毁 → 清伤害、休眠、召回基地
	# [精确] kill_unit 前置拦截，早于一切 [绝念] / 连锁伤害钩子。
	"unl-175-219": {"reaction": true, "ops": [{"op": "save_next_death"}]},
	# 月之降临 [迅捷]：选一处己方有单位的战场；可选拉最多一名敌方过去，该处敌方 [S]-2
	# [精确] 「最多一名」= 真实可跳过的一步；战场由玩家指定。
	"unl-198-219": {"quick": true, "ops": [{"op": "pick_chain", "then": "moon_fall",
		"spec": {"n": 2}, "steps": [
		{"kind": "bf", "has_ally": true, "title": "选择你拥有单位的战场",
			"hint": "官方原文：选择一处你拥有单位的战场。你可以选择将最多一名敌方单位移动至该战场，然后让该处的敌方单位本回合内[S]-2。"},
		{"kind": "optional_unit", "scope": "enemy", "title": "是否拉入一名敌方单位",
			"hint": "「最多一名」是可选的：选「不移动敌方单位」即可跳过，该处敌方仍会 [S]-2。"},
	]}]},
	# 狩猎律动 [反应]：放逐一名友方，由其拥有者无视费用打到玩家所选战场
	# [精确] 落点由玩家真实指定；放逐区真实建模（进入 banished + 具名 pocket、
	#        触发「你放逐一张牌」事件），因官方紧接着由其拥有者打出，随即离开该区回场。
	"unl-184-219": {"reaction": true, "ops": [{"op": "pick_chain",
		"then": "banish_redeploy", "steps": [
		{"kind": "unit", "scope": "ally", "title": "选择要放逐的友方单位",
			"hint": "官方原文：放逐一名友方单位，然后让其拥有者将其打出到任意一处战场，无视其费用。"},
		{"kind": "bf", "title": "选择重新打出的战场",
			"hint": "官方允许任选一处战场（不限于原位置、也不要求你控制）。"},
	]}]},
	# 虚空来袭：一友一敌两次互相独立的移动（官方 FAQ：可以把该处敌方单位移回
	# 它自己的基地，让友方单独留在未受控制的战场 → 非战斗法术对决后征服）。
	# [精确] 单位 → 落点 → 单位 → 落点；落点走效果移动（不受 [游走] 限制）。
	"unl-202-219": {"ops": [{"op": "pick_chain", "then": "void_rush", "steps": [
		{"kind": "unit", "scope": "ally", "title": "先选择要移动的友方单位",
			"hint": "官方原文：移动一名友方单位，然后移动一名敌方单位。"},
		{"kind": "move_loc", "unit_from_step": 0,
			"title": "选择该友方单位移动到的位置",
			"hint": "效果移动：任一战场或它自己的基地（不受 [游走] 限制）。"},
		{"kind": "unit", "scope": "enemy", "title": "再选择要移动的敌方单位",
			"hint": "官方原文：然后移动一名敌方单位。"},
		{"kind": "move_loc", "unit_from_step": 2,
			"title": "选择该敌方单位移动到的位置",
			"hint": "可把它移回它自己的基地；两者都落到同一处不受你控制的战场时，你视为进攻方。"},
	]}]},
	# 透骨尖钉 [待命]：选战场 → 从对手手牌选单位 → 免费打出并 [眩晕]
	# [精确] 战场与手牌单位都由玩家真实指定；[待命] 已接入面朝下搁置 / 付[0] 当反应牌翻开。
	"unl-139-219": {"ambush": true, "reaction": true,
		"ops": [{"op": "pick_chain", "then": "spike", "steps": [
		{"kind": "bf", "title": "选择一处战场",
			"hint": "官方原文：选择一处战场。让一名对手展示自己的手牌。你可以从中选择一名单位。"},
		{"kind": "foe_card", "units_only": true, "title": "从对手手牌选一名单位",
			"hint": "让该对手将该单位打出到所选战场，无视一切费用，并 [眩晕] 该单位。"},
	]}]},
	# 镜中幻影 [待命][迅捷]：两名位置不同的友方互换位置，抽 1 张
	# [精确] 两步真实挑选 + 「至少一个拥有 [瞬息]」前置条件 + [待命] 面朝下搁置/翻开出牌。
	# 黛安娜 · 皎月化身：法术对决在此处开始 → 可支付[1] 进行[洞察]，然后展示顶牌，若为法术则抽取
	"unl-079-219": {"on_duel_start_pay_predict": 1},
	"unl-083-219": {"ambush": true, "quick": true, "ops": [{"op": "pick_chain",
		"then": "mirror_phantom", "steps": [
		{"kind": "unit", "scope": "ally", "title": "选择第一名友方单位",
			"hint": "官方原文：选择一名受你控制的单位和另一名与之位置不同的受你控制的单位。"},
		{"kind": "unit", "scope": "ally", "diff_pos_from_first": true,
			"title": "选择位置不同的另一名友方单位",
			"hint": "如果其中至少一个拥有 [瞬息]，则将两名单位分别移动到对方的位置。抽一张牌。"},
	]}]},
	# 镜花水月：把一名单位复制成活跃的「映像」[瞬息] 打到基地
	# [精确] 复制体继承源卡战力/费用/标签/技能关键词。
	"unl-200-219": {"ops": [{"op": "spawn_copy", "token_name": "映像",
		"active": true, "fleeting": true}]},
	# 阿尔法突袭 [迅捷]：选友方 + 勾选承受伤害的敌方，每摧毁 1 名得 1 经验
	# [精确] 总伤害严格 = 来源单位战力（ak_pool 封顶，超出不结算）；分摊目标
	#        与数量由玩家真实勾选；每名按「击杀所需」自动填充——该分配策略
	#        支配任何手动分配的击杀数（官方允许自由分配含溢出，但溢出无收益，
	#        自动填充不会降低任何可达成的结果），保留引擎自动分配口径。
	"unl-192-219": {"quick": true, "ops": [{"op": "pick_chain",
		"then": "alpha_strike", "steps": [
		{"kind": "unit", "scope": "ally", "title": "选择造成伤害的友方单位",
			"hint": "官方原文：选择一名友方单位。该单位对战场上的敌方单位合计造成等同于其战力的伤害，可在多名敌方单位之间分摊。"},
		{"kind": "units_multi", "scope": "enemy", "bf_only": true, "max_total": 99,
			"title": "勾选要分摊伤害的敌方单位",
			"hint": "点单位卡勾选/取消，再点「完成选择」。每有一名单位因此被摧毁，获得 1 经验。"},
	]}]},
	# 顽皮触手：勾选任意数量同控制者、合计 ≤8[S] 的敌方，再指定落点
	# [精确] 「任意数量」与「同一位置」都由玩家真实指定，超限会拒绝勾选。
	"unl-054-219": {"ops": [{"op": "pick_chain", "then": "tentacle",
		"spec": {"max_total": 8}, "steps": [
		{"kind": "units_multi", "scope": "enemy", "max_total": 8,
			"title": "勾选要移动的敌方单位",
			"hint": "官方原文：移动任意数量的敌方单位到同一位置，这些单位的控制者必须相同且总计战力不超过 8。点单位卡勾选，再点「完成选择」。"},
		{"kind": "bf", "title": "选择聚拢到的位置",
			"hint": "所选单位会一起移动到这一处战场。"},
	]}]},

	# ---------------- 单位 15 张 ----------------
	# 不死军团 [鼓舞][>]：你可以选择支付[3]和[C]，将我从废牌堆中打出。
	# [精确] 官方原文：「[鼓舞][>] 你可以选择支付[3]和[C]，将我从废牌堆中打出。
	#        （如果你在本回合内已打出过其他卡牌，则发动此效果。）」
	#   · [鼓舞] = Legion（Core Rules 812.1.c）：本回合由你 Finalize 过「不同于该卡」的牌即生效；
	#     自己打出的这张卡不计入（引擎用 played_cids_this_turn 精确判定）。
	#   · 「从废牌堆中打出」= 该能力写在卡面上，卡随单位离场进废牌堆（Core Rules 156）后可激活；
	#     打出后重新进场，并把费用付清。
	#   · 费用 = 3 法力 + 1 枚炽烈符能（[C] 取卡面领域 fury）。
	"unl-025-219": {"trash_self_replay": {
		"cost": {"energy": 3, "power": 1, "domain": "fury"},
		"legion": true,
		"title": "从废牌堆打出「不死军团」",
		"hint": "官方原文：[鼓舞][>] 你可以选择支付[3]和[C]，将我从废牌堆中打出。"
			+ "（如果你在本回合内已打出过其他卡牌，则发动此效果。）"}},
	# 伊芙琳 [待命][后排]：在你的回合把她从正面朝下打出 → 可选一名不同位置的敌方单位移到她所在战场
	# [精确] [待命] 面朝下搁置 + 自己回合付[0] 翻开 + 真实挑选敌方单位移动到她所在战场；
	#        [后排] 接入战斗承伤排序（与派克同口径：最后承担伤害），不再用 [坚守1] 近似。
	"unl-141-219": {"ambush": true, "backline": true,
		"on_ambush_flip_own_pull": true},
	# 命运编织者：看主牌堆顶 4 张，展示一张 ≥4 费法术并抽取，其余回收
	# [精确] only_spell_min_energy=4 只展示法力 ≥4 的法术；无符合牌时整批回收、顺序不变。
	"unl-064-219": {"on_play": [{"op": "peek_pick", "n": 4,
		"only_spell_min_energy": 4}]},
	# 基兰：每回合限一次，位于战场上时打出指示物 → 改为打出该指示物及其复制体
	# [精确] 挂在所有指示物生成入口（基地 / 指定战场）；复制体继承源的战力、费用、
	#        标签、技能关键词、赠予关键词与 [瞬息]；落点与源指示物同一区域
	#        （基地 / 同一战场，小格由引擎空格分配）；「每回合限一次」按控制者的
	#        回合重置（token_copy_used）。
	"unl-086-219": {"token_copy_once": true},
	# 守门者马杜里：我无法变为活跃状态；支付[K]（混沌符能）：若我的战力大于
	#        一处敌方控制的战场上所有敌方单位的战力总和，则将我移动到该处。
	# [精确] 「无法变活跃」= never_active（唤醒阶段跳过唤醒、保持横置）；
	#        [T] 真实移动：枚举敌方控制的战场 → 校验战力压制 → 真实落点移动
	#        （在基地或战场均可发动，官方无位置限制）。
	"unl-144-219": {"never_active": true,
		"unit_t": {"cost": {"power": 1, "domain": "chaos"}, "op": "gatekeeper_move",
			"no_tap": true}},
	# 峡谷先锋：移动至一处战场时看顶 3 张（展示 1 名单位抽取，其余回收）；[绝念] 手牌打单位到基地
	# [精确] 移动触发挂 move_unit 收口（on_move_predict3，跨战场判定）；
	#        [绝念] 为死亡强制触发：从手牌打出一名单位到基地，无视法力费用
	#        （dk_hand_unit，人类选牌 / AI 自动第一张）。覆盖边界：仅走 move_unit
	#        常规移动收口与批注过的效果移动收口，其他坐标写入不触发（与彗同口径）。
	"unl-179a-219": {"on_move_predict3": true,
		"deathknell": {"ops": [{"op": "hand_unit_free_base"}]}},
	# 彗：移动时抽 1 弃 1，按弃牌类型（法术/装备/单位）分支
	# [精确] 移动触发挂 move_unit 收口（on_move_comet，任意移动含同战场换格）；
	#        抽 1 → pending_discard(comet_uid) → resolve_discard 按被弃卡牌类型：
	#        法术→再抽 1；装备→唤醒至多 2 枚符文；单位→彗本回合 [S]+3。
	"unl-080-219": {"on_move_comet": true},
	# 搜魔人巡管：对手若要将多名单位同时移动到我所在的战场，则必须为除第一名
	#        单位外的每名其他单位各额外支付[A]。
	# [精确] 移动税挂 group_move_tax_due() 通用钩子：现有批量移动收口
	#        （大力仙灵 on_move_to_bf_pay_move_ally 第二段等）按「第 N 名付
	#        N-1 枚 [A]，付不起则该名不移动」结算；单名移动免费（第一名无税）。
	#        覆盖边界：仅对本引擎显式走批量移动收口的效果生效，新增批量移动
	#        效果须调用该钩子（与喷射球果同口径）。
	"unl-163-219": {"group_move_tax": true},
	# 烬 [预知]：本回合消耗 ≥4 法力打出一个法术 → 可支付[M]替代全部法力费用打出
	# [精确] max_spell_cost_turn 记录单次施放最高法力（_continue_play_spell →
	#        _on_spell_cast_triggers）；替代费用在 play_block_reason 与 spend_runes
	#        同口径替换（e=0、pw=1、domain=mind）。官方无「支付符能后 [S]+2」，
	#        旧 might_if_power_spent 近似已废弃。
	"unl-089a-219": {"on_play": [{"op": "forecast"}],
		"alt_cost_if_spell4": {"min_spell_cost": 4, "power": 1, "domain": "mind"}},
	# 纳什男爵：添置「男爵巢穴」战场、我无法被敌方法术选为目标、其他友方 [S]+2
	# [精确] 「男爵巢穴」为真实第三个战场（bf 2，中缝格 RIFT×BF_ROW）：添置后
	#        zone_key/bf_of/open_bf_cells/recompute_control/据守计分全面生效，
	#        纳什本人于巢穴进场；巢穴未添置时中缝格仍是 rift。
	"unl-238-219": {"untargetable_by_enemy": true, "aura_might_plus": 2,
		"on_play": [{"op": "baron_pit"}]},
	# 缜密的调查员：展示对手手牌；可选支付 2 经验 → 选一张弃置并抽 1 张
	# [精确] 「你可以选择支付2经验」→ UI 确认浮层；展示手牌恒定，弃牌抽牌只在支付后结算。
	"unl-135-219": {"extra_cost": {"xp": 2, "optional": true,
			"label": "支付 2 经验 → 弃置对手一张手牌并抽 1"},
		"on_play": [{"op": "reveal_foe_hand"}],
		"on_play_if_paid": [{"op": "enemy_hand_pick"}, {"op": "draw", "n": 1}]},
	# 艾希：展示对手手牌，放逐其中一张；该对手据守一处战场时归还（即使艾希已离场）
	# [精确] 展示 → 玩家选 1 张 → 进入放逐区（不进废牌堆）→ 挂在真实据守结算上归还。
	"unl-169-219": {"on_play": [{"op": "enemy_hand_pick",
		"exile_return_on_hold": true}]},
	# 艾翁：打出时选一个动物标签并让自己获得；征服/据守时四标签齐备 → 额外 1 分
	# [精确] 标签由真实浮层选择（记为该单位的额外属性标签），得分挂在 try_score 真实计分链。
	"unl-177a-219": {"score_if_all_animal_tags": true,
		"on_play": [{"op": "declare_tag", "gain": true,
			"options": ["Bird", "Cat", "Dog", "Poro"],
			"title": "艾翁 · 选择一个动物属性标签"}]},
	# 赐面守侍 [待命][瞬息]：在此处打出两名「映像」，它们变为我的复制体
	# [精确] copy_of="self" 走复制体生成器：两名映像继承本单位的战力 / 费用 / 标签 /
	#        技能关键词（含 [瞬息]），落点与本单位同处战场；[待命] 面朝下搁置/翻开照旧。
	"unl-081-219": {"ambush": true, "fleeting": true,
		"on_play": [{"op": "spawn_token_here", "n": 2,
			"copy_of": "self", "fleeting": true, "token_name": "映像"}]},
	# 辛德拉：如果我处于法术对决中，则你的法术获得[回响] [2]和[K]
	# [精确] syndra_echo 在场常驻（离场失效）：法术自带 [回响] 优先；否则施法方
	#        场上有辛德拉时，该法术获得 [回响][2]+[K]（收费授权：_echo_cost_of
	#        注入 {energy:2, power:1, domain:chaos}，_pay_spell_echo 实扣）。
	#        官方「处于法术对决中」按引擎口径覆盖：本引擎的法术结算窗口即对决窗口。
	"unl-146-219": {"syndra_echo": true},

	# ---------------- 装备 12 张 ----------------
	# 倾颓宫殿：开始阶段 4 手牌 + 4 战场单位 → 立即获胜；弃 1 张 [T] 打出 1[S] 战鹰 [法盾]
	# [精确] 「弃置一张手牌」为 [T] 的强制额外费用；战鹰通过 kw 携带 [法盾]
	#        （对手须付 [A] 才能将其选作目标）；瞬间胜利挂在 start_turn 的开始阶段判定，
	#        在抽牌与 [瞬息] 清算之前结算，条件为「恰好 4 张手牌 + 恰好 4 名战场单位」。
	"unl-088-219": {"instant_win_if_4_4": true,
		"gear_t": {"op": "spawn_token", "n": 1,
			"might": 1, "token_name": "战鹰", "kw": {"spell_shield": true},
			"extra_cost": {"discard": 1}}},
	# 占卜花朵：休眠进场；摧毁此牌付[1][T] → [洞察2] + 抽 1 + 1 经验
	# [精确] 「摧毁此牌 + [1]」为 [T] 额外费用；[洞察2] / 抽 1 / 1 经验全部落地。
	"unl-136-219": {"enter_exhausted": true,
		"gear_t": {"op": "draw", "n": 1, "predict_n": 2, "gain_xp": 1,
			"extra_cost": {"destroy_self": true, "energy": 1}}},
	# 占卜贝壳 [预知][迅捷]：摧毁此牌 [T] → 一名单位本回合 [S]+2
	# [精确] 官方原文：「[预知]… [迅捷][>] 摧毁此牌，[T]：让一名单位在本回合内[S]+2。」
	#   · 「摧毁此牌」为 [T] 额外费用；[T]（横置）由 activate_gear 结算。
	#   · 「[>」= Action→ 写在启动式能力上（Core Rules 806.1.d）→ 该 [T] 能力带 [迅捷]：
	#     806.1.b 可在法术对决 / 非自己回合启动；309.1.a 链上有待结算项时只有 [反应] 能插队，
	#     故 activate_gear 对它要求 chain_is_head()（链必须为空），否则拒绝启动。
	"unl-161-219": {"on_play": [{"op": "forecast"}],
		"gear_t": {"op": "buff_unit", "n": 2, "action_timing": true,
			"extra_cost": {"destroy_self": true}}},
	# 受诅咒的石棺：打出时放逐废牌堆所有单位；[T] 打出被放逐单位（须付费）
	# [精确] 具名放逐区建模：所有单位牌离开废牌堆、进入 banished + pocket（触发放逐事件），
	#        法术/装备留在废牌堆；[T] 由玩家从该区挑 1 名、支付卡面全额费用
	#        （法力 + 符能）后打到基地，打出即移出两个区域，不会被重复打出。
	"unl-148-219": {"on_play": [{"op": "banish_all_trash_units",
			"pocket": "sarcophagus"}],
		"gear_t": {"op": "play_exiled_unit", "pocket": "sarcophagus"}},
	# 喷射球果：打出时可选移动敌方单位 → 移动后可选休眠本牌 [眩晕] 该单位
	# [精确] 官方原文：「当你打出此牌时，你可以选择移动一名敌方单位。
	#   当你移动一名敌方单位时，你可以选择让此牌变为休眠状态，以此[眩晕]该敌方单位。」
	#   · 两段「你可以选择」都是玩家真实决策（fruit_move_choice / fruit_stun_choice 浮层）。
	#   · 移动是真实落点（reachable 计算），不再是「移回基地」近似。
	#   · [眩晕] 对象 = 刚被移动的那名单位，不再是「自动取战力最高」近似。
	#   · 「让此牌变为休眠」= 横置本装备，作为眩晕的费用。
	#   · 边界：触发只在「本牌自己移动敌方单位」时结算；其他卡驱动的敌方移动未挂此钩子。
	"unl-133-219": {"on_play": [{"op": "spray_fruit"}]},
	# 地沟区地图 [反应][瞬息]：当一名对手得分时抽 1 张
	# [精确] [瞬息] + 挂在 try_score 真实得分结算之后的对手得分钩子，不再用 [T] 代替。
	"unl-085-219": {"reaction": true, "fleeting": true, "on_opponent_score_draw": 1},
	# 夺命名单：打出时宣告一种属性标签；[T] 只让具有该标签的单位本回合 [S]-2
	# [精确] 宣告标签由真实浮层选择，[T] 的候选按已宣告标签过滤、只对合法单位生效。
	"unl-138-219": {"on_play": [{"op": "declare_tag",
			"title": "夺命名单 · 宣告一种属性标签"}],
		"gear_t": {"op": "debuff_declared_tag", "n": 2}},
	# 海克斯科技护手 [装配][3][A]，费用减所选单位战力
	# [精确] [装配] 的宿主由玩家真实挑选；付费时按己方最高战力预减，选定宿主后
	#        在 _do_target 的 equip 分支按所选单位战力补收差额，实付费用与官方一致。
	"unl-188-219": {"equip": true, "cost_minus_max_ally_might": 1,
		"equip_cost": {"energy": 3, "power": 1}, "equipped_might_plus": 3},
	# 精灵提灯 [瞬息]：打出时活跃 3[S]「精灵」[瞬息]；[绝念] 重复此效果
	# [精确] 打出 + [绝念] 两份精灵；[瞬息] 由 fleeting 字段生效。
	"unl-078-219": {"fleeting": true,
		"on_play": [{"op": "spawn_token", "n": 1, "might": 3,
			"token_name": "精灵", "active": true, "fleeting": true}],
		"deathknell": {"ops": [{"op": "spawn_token", "n": 1, "might": 3,
			"token_name": "精灵", "active": true, "fleeting": true}]}},
	# 蜜糖果实：休眠进场；[反应][T] [获得][A]；[等级6] [获得][1]和[A]
	# [精确] 休眠进场；基础 [T] 给符能 +1（[A] 按引擎 add_resource 的符能口径落地，
	#        不再近似为法力）；经验 ≥6 时改为法力 +1 且符能 +1（[1]和[A]）。
	"unl-049-219": {"enter_exhausted": true,
		"gear_t": {"op": "gain_power", "n": 1, "level6_energy": 1, "level6_at": 6}},
	# 被遗忘的路标 [迅捷]：[T] 休眠一名友方，把另一名友方移到它的位置
	# [精确] 两步真实挑选：第一步指定将变为休眠的单位，第二步指定移动到该位置的
	#        另一名单位（限定位置不同），按官方顺序结算。
	"unl-045-219": {"gear_t": {"op": "chain_pick", "chain": {
		"then": "landmark", "steps": [
			{"kind": "unit", "scope": "ally", "title": "选择将变为休眠的友方单位",
				"hint": "官方原文：将你控制的一名单位变为休眠状态。"},
			{"kind": "unit", "scope": "ally", "diff_pos_from_first": true,
				"title": "选择要移动的友方单位",
				"hint": "将你控制的另一名单位移动到你因此技能而休眠的单位的所在位置。"},
		]}}},
	# 逆转碎片：每回合首次友方单位在你的开始阶段被摧毁 → 每名对手摧毁自己一名单位
	# [精确] 挂在 kill_unit 的开始阶段首次摧毁计数上（每回合每方只触发一次）。
	"unl-174-219": {"start_first_destroy_each_opponent": true},

	# ==================== 全卡池补完第一批（简单单效果） ====================
	# 进化日：抽四张牌
	"ogn-114-298": {"ops": [{"op": "draw", "n": 4}]},
	# 复仇：摧毁一名单位（任意位置）
	"ogn-229-298": {"ops": [{"op": "destroy", "scope": "any", "bf_only": false}]},
	# 星芒凝汇：对最多两名单位各造成 6 点伤害
	# 星芒凝汇：「对最多两名单位各造成 6 伤」→ 必须是两名不同单位实例。
	# 同名但不同的两张单位可以各吃一段，但不能对同一个目标实例选两次。
	"ogn-105-298": {"ops": [{"op": "damage", "n": 6, "shots": 2,
		"exclude_prev": true}]},
	# 彗星坠击 [迅捷]：对战场上的一名单位造成 6 点伤害
	"ogn-085-298": {"quick": true,
		"ops": [{"op": "damage", "n": 6, "bf_only": true}]},
	# 洪荒巨力 [迅捷]：一名单位本回合 [S]+7
	"ogn-154-298": {"quick": true, "ops": [{"op": "buff_s", "n": 7}]},
	# 万世催化石：召出两枚休眠符文；不足则抽牌
	"ogn-138-298": {"ops": [{"op": "channel_or_draw", "n": 2, "exhausted": true}]},
	# 动员：召出一枚休眠符文；不足则抽牌
	"ogn-134-298": {"ops": [{"op": "channel_or_draw", "n": 1, "exhausted": true}]},
	# 超新星：对一名单位造成 10 点伤害，抽两张牌
	"rad-059-167": {"ops": [{"op": "damage", "n": 10}, {"op": "draw", "n": 2}]},
	# 焚烧 [迅捷]：对战场上的一名单位造成 2 点伤害
	"ogs-003-024": {"quick": true,
		"ops": [{"op": "damage", "n": 2, "bf_only": true}]},
	# 终极闪光 [迅捷]：对一名单位造成 8 点伤害
	"ogs-022-024": {"quick": true, "ops": [{"op": "damage", "n": 8}]},
	# 炸裂神曲：所有单位变为活跃，并本回合 [S]+3
	"rad-134-167": {"ops": [{"op": "ready_all_units"},
		{"op": "buff_ally_all", "n": 3}]},
	# 不和之印 / 专注之印：支付[C]：[反应]—[T]：[获得][C]
	"ogn-204-298": {"gear_t": {"op": "gain_power", "n": 1}},
	"ogn-081-298": {"gear_t": {"op": "gain_power", "n": 1}},
	# 懊悔法球：[T] 一名单位本回合 [S]-1（不低于 1）
	"ogn-090-298": {"gear_t": {"op": "debuff_unit", "n": 1, "floor": 1}},
	# 钢铁弩炮：[T] 对战场上的一名单位造成 2 点伤害
	"ogn-017-298": {"gear_t": {"op": "damage", "n": 2, "bf_only": true}},
	# 塞壬号：支付[1]，[T]：将战场上的一名友方单位移回其基地
	"ogn-184-298": {"gear_t": {"op": "move_ally_base", "extra_cost": {"energy": 1}}},
	# 先锋扈从：我以活跃状态进场
	"ogs-016-024": {"active_entry": true},
	# 和风贤者：[坚守]
	"ogs-005-024": {"defender": 1},
	# 提伯斯：打出时对所有战场上的单位各造成 3 点伤害
	"ogs-018-024": {"on_play": [{"op": "damage_all_units_bf", "n": 3}]},
	# 沃里克：活跃进场；进攻时摧毁此处所有已受伤的敌方单位
	"arc-004-006": {"active_entry": true, "on_attack_destroy_injured_here": true},
	"ogn-159a-298": {"active_entry": true, "on_attack_destroy_injured_here": true},
	# 蘑菇袋：开始阶段若你在战场上控制着正面朝下的待命牌 → 抽 1
	"ogn-101-298": {"start_facedown_draw": 1},
	# 敲诈：官方「让一名单位…[S]-1」，敌我皆可
	"ogn-095-298": {"ops": [{"op": "debuff_s","n": 1,"scope": "any","floor": 1},{"op": "draw","n": 1}],"reaction": true},
	"unl-090-219": {"backline": true,"fleeting": true},
	"unl-090a-219": {"backline": true,"fleeting": true},
	"unl-172-219": {"assault": 1, "deathknell_draw_start_phase": 1},
	"rad-090a-167": {"vanguard": true, "on_ambush_flip_ready_buff": 1},
	"rad-090-167": {"vanguard": true, "on_ambush_flip_ready_buff": 1},
	"rad-109a-167": {"disarm": 1},
	"rad-108-167": {"deploy": true, "ambush_capacity_plus": 1},
	"rad-087-167": {"deploy": true, "wander": true, "on_deploy_pay_ready": true},
	"ven-046-166": {"spell_shield_n": 2,
		"empower_cost": {"energy": 8}, "empower_max": 1,
		"on_empowered": {"on_conquer_bonus_score": 1}},
	"ven-046a-166": {"spell_shield_n": 2,
		"empower_cost": {"energy": 8}, "empower_max": 1,
		"on_empowered": {"on_conquer_bonus_score": 1}},
	"ogn-048-298": {"ops": [{"op": "draw","n": 1}],"reaction": true},
	"ven-113-166": {"on_play": [{"op": "burn", "n": 2}],
		"on_conquer_flow_play_trash_spell": true},
	"ven-113a-166": {"on_play": [{"op": "burn", "n": 2}],
		"on_conquer_flow_play_trash_spell": true},
	"ven-135a-166": {"ambush": true},
	"ogn-133-298": {"ops": [{"op": "damage_all_units_bf","n": 1}],"reaction": true},
	"ogn-163-298": {"reaction": true, "add_active": {"power": 1}},
	"ogn-127-298": {"ops": [{"op": "damage_all_enemies_combat","n": 2}],"reaction": true},
	# 劫·禁忌之影：弃 1 张手牌作为额外费用 → 打出 0[S]「影分身」
	"ven-023-166": {"on_play": [{"op": "optional_discard_spawn_token", "might": 0}]},
	"ven-023a-166": {"on_play": [{"op": "optional_discard_spawn_token", "might": 0}]},
	# 劫·落影无声：征服 → 基地打出 0[S]「影分身」；[迅捷][1][C] 与影分身互换位置
	# （assault 4 属于影分身的关键词，不能挂在劫本人身上）
	"ven-112a-166": {"quick": true, "on_conquer_spawn_shadow_clone": true,
		"unit_t": {"cost": {"energy": 1, "power": 1}, "op": "swap_with_shadow_clone"}},
	"ven-112-166": {"quick": true, "on_conquer_spawn_shadow_clone": true,
		"unit_t": {"cost": {"energy": 1, "power": 1}, "op": "swap_with_shadow_clone"}},
	"unl-060-219": {"vanguard": true, "no_combat_damage_below_me": true,
		"on_hold_draw": 1},
	"unl-119-219": {"hunt": 1, "attack_pay_xp_damage_might": 3},
	"unl-143-219": {"vanguard": true,
		"on_attack_defend_solo_enemy": {"buff_s": 2, "xp": 2}},
	# 卡莎：只让自己参与的法术对决中「你的法术」获得[反应]，不是本人获得[反应]。
	"rad-sp4-005": {"disarm": 1, "aura": {"spells_reaction": true}},
	"sfd-028-221": {"assault": 1, "on_attack_damage_assault_value": true},
	"sfd-028a-221": {"assault": 1, "on_attack_damage_assault_value": true},
	"rad-023-167": {"on_play": [{"op": "deploy_bomb", "n": 1}],
		"gear_skill_damage_plus": 1},
	"rad-112-167": {"unit_t": {"cost": {"energy": 1}, "op": "deploy_bomb", "n": 1},
		"on_defend_gear_buff": 2},
	"rad-091-167": {"gear_deploy_quick_aura": true,
		"on_conquer_channel_if_deployed_gear": true},
	"rad-091a-167": {"gear_deploy_quick_aura": true,
		"on_conquer_channel_if_deployed_gear": true},
	"rad-133a-167": {"assault": 1,"bulwark": true},
	"ogn-245-298": {"reaction": true, "add_active": {"power": 1}},
	"rad-047-167": {"on_play": [{"op": "next_units_draw","n": 3}]},
	"rad-086-167": {"haste": true,"defender": 2, "on_hold_channel_rune": 1},
	"rad-045a-167": {"defender": 1, "on_attack_defend_double_defender": true},
	"rad-045-167": {"defender": 1, "on_attack_defend_double_defender": true},
	"ogn-063-298": {"on_play": [{"op": "gain_ally_best"}], "aura_buffed_spell_shield": true},
	"rad-042-167": {"defender": 1,"aura": {"no_combat_damage": true}},
	"rad-042a-167": {"defender": 1,"aura": {"no_combat_damage": true}},
	"sfd-120a-221": {"spell_shield_n": 2, "on_conquer_overkill_damage": 5},
	"sfd-120-221": {"spell_shield_n": 2, "on_conquer_overkill_damage": 5},
	"ogn-182-298": {"on_play": [{"op": "draw","n": 1}], "on_self_destroy_draw": 1},
	# 废物利用：你可以选择摧毁最多一件装备；抽一张牌。
	"ogn-224-298": {"ops": [{"op": "destroy_gear_optional"},
		{"op": "draw","n": 1}], "quick": true},
	# 御衡守念：如果对手得分距离胜利不超过 3 分，则此法术费用减少 [2]（只减一次基础费用）。
	"ogn-047-298": {"ops": [{"op": "draw","n": 1},{"op": "channel_rune","n": 1,"exhausted": true}],
		"quick": true, "cost_reduce_if_opp_close": 2},
	"ven-138a-166": {"defender": 1},
	"ven-138-166": {"defender": 1},
	"ogs-014-024": {"reaction": true, "unit_t": {"op": "gain_spell_mana", "n": 2}},
	# 择日再战：必须指定一名友方单位回手；只有回手成功后才召出 1 枚休眠符文。
	"ogn-104-298": {"ops": [{"op": "bounce", "scope": "own", "spell": true,
		"bf_only": false, "allow_base": true, "then_channel": 1}], "reaction": true},
	# 千尾监视者：打出时所有敌方单位本回合 [S]-3（不低于 1）——作为触发式技能上链。
	"ogn-116-298": {"haste": true,
		"on_play": [{"op": "debuff_all_enemy", "n": 3, "floor": 1}]},
	# 仅有关键词、卡面无额外文本的 OGN 卡：关键词引擎需要效果表里有关键词字段，
	# 否则 [坚守]/[壁垒]/[强攻]/[待命]/[预知] 全都不生效。
	"ogn-086-298": {"on_play": [{"op": "predict", "n": 1}], "defender": 1},
	"ogn-135-298": {"ambush": true},
	"ogn-052-298": {"defender": 1},
	"ogn-241-298": {"reaction": true, "defender": 2, "bulwark": true},
	"ogn-054-298": {"defender": 1, "bulwark": true},
	"ogn-210-298": {"assault": 1},
	"ogn-215-298": {"assault": 1},
	# 约德尔教官：打出时抽 1；[壁垒]
	"ogn-087-298": {"bulwark": true, "on_play": [{"op": "draw", "n": 1}]},
	# 警觉的哨兵：[绝念] 抽 1
	"ogn-096-298": {"deathknell": {"ops": [{"op": "draw", "n": 1}]}},
	# 侦察飞鹰：[绝念] 召出一枚休眠符文
	"ogn-216-298": {"deathknell": {"ops": [{"op": "channel_rune", "n": 1}]}},
	# 机械戏法师：[绝念] 三名 1[S]「随从」到基地
	"ogn-239-298": {"deathknell": {"ops": [{"op": "spawn_token", "n": 3,
		"might": 1, "token_name": "随从"}]}},
	# 美味仙灵：[急速]；[绝念] 召出两枚休眠符文，再抽 1
	"ogn-075-298": {"haste": true, "deathknell": {"ops": [
		{"op": "channel_rune", "n": 2}, {"op": "draw", "n": 1}]}},
	# 拾荒小能手：从废牌堆回收三张牌 + 支付 [1] + [T] → 抽 1。
	"ogn-099-298": {"gear_t": {"op": "draw", "n": 1, "energy": 1,
		"recycle_trash": 3}},
	"rad-022-167": {"reaction": true, "gear_t": {"op": "spawn_coin"}},
	"ogn-186-298": {"on_leave_draw_channel": 1, "gear_t": {"op": "destroy_self", "extra_cost": {"power_any": 1}}},
	"unl-059-219": {"level": 16, "untargetable_if_level": 16,
		"cost_level_reduce": [{"level": 3, "energy": 2, "power": 1},
			{"level": 6, "energy": 4, "power": 2},
			{"level": 11, "energy": 6, "power": 3}]},
	"unl-059a-219": {"level": 16, "untargetable_if_level": 16,
		"cost_level_reduce": [{"level": 3, "energy": 2, "power": 1},
			{"level": 6, "energy": 4, "power": 2},
			{"level": 11, "energy": 6, "power": 3}]},
	# 易 [狩猎2][等级6][>]：达到 6 经验才获得 [法盾]/[游走]（不能开局就常驻）。
	"unl-113-219": {"hunt": 2, "level": 6, "level_spell_shield": true,
		"level_wander": true, "wander": false},
	"ogs-009-024": {"wander": true,"active_entry": true},
	"ogn-040-298": {"reaction": true, "add_active": {"power": 1}},
	"ven-088a-166": {"assault": 2,"spell_shield_n": 2,"wander": true},
	"ven-088-166": {"assault": 2,"spell_shield_n": 2,"wander": true},
	"ven-069a-166": {"on_play": [{"op": "draw","n": 1}],
		"empower_cost": {"energy": 3}, "empower_max": 1,
		"on_empowered": {"uncounterable_spells": true, "debuff_extra": 1}},
	"ven-069-166": {"on_play": [{"op": "draw","n": 1}],
		"empower_cost": {"energy": 3}, "empower_max": 1,
		"on_empowered": {"uncounterable_spells": true, "debuff_extra": 1}},
	"ogn-071-298": {"ops": [{"op": "draw","n": 1},{"op": "channel_rune","n": 1,"exhausted": true}]},
	"rad-034-167": {"reaction": true,"ops": [{"op": "ready_no_move"},
		{"op": "draw", "n": 1}]},
	"unl-116-219": {"spell_shield": true,"on_play": [{"op": "gain_xp","n": 3}]},
	"unl-178-219": {"vanguard": true, "bulwark": true,
		"optional_pay_xp_reduce_cost": {"xp": 3, "reduce": 3}},
	"unl-116a-219": {"spell_shield": true,"on_play": [{"op": "gain_xp","n": 3}]},
	"ogn-120-298": {"reaction": true, "add_active": {"power": 1}},
	# 派克：可选 [C] 额外费用 → 打出后变为活跃并本回合 [S]+2。
	"unl-028-219": {"ambush": true, "wander": true,
		"extra_cost": {"power_any": 1, "optional": true},
		"on_play_if_paid": [{"op": "ready_self"}, {"op": "buff_self_s", "n": 2}]},
	"unl-028a-219": {"ambush": true, "wander": true,
		"extra_cost": {"power_any": 1, "optional": true},
		"on_play_if_paid": [{"op": "ready_self"}, {"op": "buff_self_s", "n": 2}]},
	"unl-145-219": {"ambush": true, "backline": true, "reaction": true,
		"on_enemy_destroyed_gold_once": true},
	"rad-006-167": {"quick": true,
		"ops": [{"op": "split_damage", "n": 5}]},
	# 烈娜塔·戈拉斯克：[1][C]：抽 1（无 [T]，可重复）；[4][C][C][C][C]，[T]：得 1 分。
	# 只有她位于战场时才能使用技能（两个技能都带 require_bf）。
	"sfd-088-221": {"unit_skills": [
		{"id": "renata_score", "label": "支付 [4]+[C][C][C][C]，[T]：获得 1 分",
			"cost": {"energy": 4, "power": 4}, "op": "score", "n": 1,
			"require_bf": true, "tap": true},
		{"id": "renata_draw", "label": "支付 [1]+[C]：抽 1 张",
			"cost": {"energy": 1, "power": 1}, "op": "draw", "n": 1,
			"require_bf": true, "no_tap": true, "repeatable": true},
	]},
	"sfd-088a-221": {"unit_skills": [
		{"id": "renata_score", "label": "支付 [4]+[C][C][C][C]，[T]：获得 1 分",
			"cost": {"energy": 4, "power": 4}, "op": "score", "n": 1,
			"require_bf": true, "tap": true},
		{"id": "renata_draw", "label": "支付 [1]+[C]：抽 1 张",
			"cost": {"energy": 1, "power": 1}, "op": "draw", "n": 1,
			"require_bf": true, "no_tap": true, "repeatable": true},
	]},
	"ogs-002-024": {"ops": [{"op": "pick_chain", "then": "blast_bf",
		"spec": {"n": 3}, "steps": [
			{"kind": "bf", "title": "选择一处战场",
				"hint": "官方原文：对一处战场的所有敌方单位各造成 3 点伤害。"},
		]}]},
	"ogn-072-298": {"on_stun_kill_draw": 1},
	# 烟幕弹：官方「让一名单位…[S]-4」，敌我皆可
	"ogn-093-298": {"ops": [{"op": "debuff_s","n": 4,"scope": "any","floor": 1}],"reaction": true},
	"unl-022a-219": {"spell_shield": true,"wander": true,
		"on_move_gain": {"energy": 1, "power": 1}},
	"unl-022-219": {"spell_shield": true,"wander": true,
		"on_move_gain": {"energy": 1, "power": 1}},
	"rad-044-167": {"deploy": true, "defender": 2, "on_deploy_pull_enemy": true},
	"ogs-013-024": {"aura_might_plus": 1},
	"ogs-007-024": {"assault": 2,"defender": 2},
	# 码头囚笼：[部署]；打出时放逐此处一名单位；你据守此处时摧毁自身并免费打出该牌。
	# 指示物不是卡牌：可以放逐但重播时直接落空。
	"rad-136-167": {"deploy": true,
		"hooks": {"on_hold": [{"op": "dock_replay"}]}},
	"rad-121-167": {"quick": true, "ops": [{"op": "pick_chain",
		"then": "combo_strike", "steps": [
			{"kind": "unit", "scope": "ally",
				"title": "选择获得 [增益] 的友方单位",
				"hint": "官方原文：给予一名友方单位 [增益] 并 [眩晕] 一名敌方单位。"},
			{"kind": "unit", "scope": "enemy",
				"title": "选择要 [眩晕] 的敌方单位",
				"hint": "该敌方单位本回合无法造成战斗伤害。"},
		]}]},
	"unl-029-219": {"haste": true, "double_conquer_effect": true,
		"on_conquer_buff_ally": 1},
	"rad-041-167": {"reaction": true},
	"rad-025-167": {"reaction": true, "ops": [{"op": "pick_chain",
		"then": "listen_fate", "steps": [
			{"kind": "unit", "scope": "any",
				"title": "选择本回合获得 [坚守2] 的单位",
				"hint": "官方原文：给予一名单位在本回合内 [坚守2]。然后进行 [洞察1]。"},
		]}]},
	"ogn-098-298": {"reaction": true, "add_active": {"energy": 1}},
	# 艾克：保留 [强攻]/[迅捷]/活跃进场；主动技「弃 1 手牌，支付 [1]+[C]：
	# 放逐我，然后将我打出到你的基地，无视我的费用」（FAQ 17）。
	"rad-021-167": {"assault": 1,"quick": true,"active_entry": true,
		"unit_skills": [
			{"id": "ekko_recall",
				"label": "弃置一张手牌，支付 [1]+[C]：放逐我，然后将我打出到你的基地（无视费用）",
				"cost": {"energy": 1, "power": 1}, "op": "ekko_recall", "tap": true},
		]},
	"rad-061-167": {"wander": true, "extra_cost": {"return_friendly": 1}},
	"rad-061a-167": {"wander": true, "extra_cost": {"return_friendly": 1}},
	"ogn-248-298": {"ops": [{"op": "damage","n": 2},{"op": "damage","n": 2},{"op": "damage","n": 2},{"op": "damage","n": 2},{"op": "damage","n": 2},{"op": "damage","n": 2}]},
	"unl-058a-219": {"bulwark": true, "on_token_played_buff_self": 1,
		"aura_token_bulwark": true},
	"unl-082a-219": {"haste": true,
		"on_move_spawn_token_origin": {"n": 1, "might": 3,
			"token_name": "精灵", "active": false, "fleeting": true}},
	"unl-058-219": {"bulwark": true, "on_token_played_buff_self": 1,
		"aura_token_bulwark": true},
	# 莫德凯撒：每回合限一次，我将被摧毁 → 可改为摧毁一名友方单位，
	# 以此移除我的伤害、让我休眠并召回基地（BattleSim.kill_unit 里结算）。
	"rad-020a-167": {"haste": true,"assault": 3, "death_sacrifice_replace": true},
	"rad-020-167": {"haste": true,"assault": 3, "death_sacrifice_replace": true},
	"ven-017-166": {"vanguard": true, "on_play": [{"op": "damage_marked"}]},
	"rad-065a-167": {"disarm": 2, "on_exhaust_three_allies_draw": 1},
	"rad-065-167": {"disarm": 2, "on_exhaust_three_allies_draw": 1},
	"unl-030-219": {"spell_shield": true, "unit_t": {"cost": {"energy": 2,
		"power": 1}, "op": "self_double_might", "no_tap": true}},
	"unl-176-219": {"vanguard": true, "on_attack_stun_enemy": true},
	"unl-030a-219": {"spell_shield": true, "unit_t": {"cost": {"energy": 2,
		"power": 1}, "op": "self_double_might", "no_tap": true}},
	"unl-055a-219": {"defender": 1,"bulwark": true,
		"on_stun_enemy_move_self": true},
	"unl-055-219": {"defender": 1,"bulwark": true,
		"on_stun_enemy_move_self": true},
	"unl-150a-219": {"spell_shield": true, "on_opp_unit_play_stun": true},
	"ogn-058-298": {"template": "spell_draw_single_buff", "draw": 1, "n": 2,
		"scope": "any", "reaction": true},
	"sfd-054-221": {"spell_shield": true,"reaction": true},
	"sfd-054a-221": {"spell_shield": true,"reaction": true},
	"ogn-123-298": {"ops": [{"op": "damage_all_units_bf","n": 12}]},
	"ogn-129-298": {"ops": [{"op": "draw","n": 1}],"quick": true},
	# 醒神花（官方 Gear）：打出时给一名友方 +3[S]；[T] 让一名活跃的友方[强力]单位
	# 变为休眠状态 → 抽 1。旧表误写成 unit_t（单位技能），Gear 上永远不触发。
	"rad-035-167": {"on_play": [{"op": "buff_s", "n": 3, "scope": "own"}],
		"gear_t": {"op": "exhaust_ally_mighty_draw", "n": 1}},
	"ven-041-166": {"on_play": [{"op": "weaponmaster"}],
		"on_attack_damage_per_attached": 2},
	"sfd-050a-221": {"quick": true, "unit_t": {"cost": {"power": 1},
		"op": "azir_swap", "no_tap": true, "action_timing": true}},
	"sfd-050-221": {"quick": true, "unit_t": {"cost": {"power": 1},
		"op": "azir_swap", "no_tap": true, "action_timing": true}},
	"rad-sp1-005": {"disarm": 1},
	"rad-039-167": {"aura_might_plus": 2, "destroy_self_when_unit_played": true},
	"sfd-029-221": {"haste": true,"assault": 1, "offhand_haste_aura": true},
	"sfd-029a-221": {"haste": true,"assault": 1, "offhand_haste_aura": true},
	# 雷克顿：进攻时若你控制的符文 ≤4 枚 → 对此处所有敌方单位各造成 2 点伤害。
	# 上限由 on_attack_damage_all_enemy_here_max_runes 读取（0 = 无符文数条件）。
	"ven-019a-166": {"haste": true, "on_attack_damage_all_enemy_here": 2,
		"on_attack_damage_all_enemy_here_max_runes": 4},
	"ven-019-166": {"haste": true, "on_attack_damage_all_enemy_here": 2,
		"on_attack_damage_all_enemy_here_max_runes": 4},
	# 雷克顿：支付[1] → 本回合[S]+1；战力≥10 时强化；[已强化] 才获得 [法盾]/[游走]。
	"ven-092-166": {"unit_t": {"op": "self_buff_s", "n": 1, "no_tap": true,
		"repeatable": true, "cost": {"energy": 1}},
		"empower_at_might": 10,
		"on_empowered": {"spell_shield": true, "wander": true}},
	"unl-024a-219": {"haste": true,"assault": 2,"spell_shield": true,"wander": true},
	"unl-024-219": {"haste": true,"assault": 2,"spell_shield": true,"wander": true},
	"unl-149-219": {"vanguard": true, "on_spell_cast_buff_s": 2},
	"rad-086p-167": {"haste": true,"defender": 2, "on_hold_channel_rune": 1},
	"ven-041a-166": {"on_play": [{"op": "weaponmaster"}],
		"on_attack_damage_per_attached": 2},
	"ven-041p-166": {"on_play": [{"op": "weaponmaster"}],
		"on_attack_damage_per_attached": 2},

	"arc-006-006": {"on_play": [{"op": "spawn_token","n": 4,"might": 1,"token_name": "随从"}]},
	# 魅惑妖术：卡面「移动一名敌方单位」→ scope=enemy（限定敌方，别误移到友军）。
	# 目标不限于战场：敌方基地里的单位也能选；落点由施法者选（不能移到我方基地）。
	"ogn-043-298": {"ops": [{"op": "move_unit", "scope": "enemy", "bf_only": false}]},
	"ogn-050-298": {"ops": [{"op": "stun"}],"quick": true},
	# 秘奥义！慈悲度魂落：[待命][迅捷] 给予一名友方单位增益（无增益则获得 [S]+1 增益），
	# 本回合内所有增益额外 +1[S]。
	"ogn-053-298": {"ambush": true, "quick": true,
		"ops": [{"op": "gain_friendly"},
			{"op": "gain_bonus_turn"}]},
	"ogn-057-298": {"ambush": true, "ops": [{"op": "buff_s","n": 3,"bulwark": true}],"quick": true},
	"ogn-083-298": {"ambush": true, "ops": [{"op": "draw","n": 2}],"reaction": true},
	"ogn-128-298": {"ops": [{"op": "duel"}],"quick": true},
	"ogn-144-298": {"ops": [{"op": "draw","n": 2}],"reaction": true},
	"ogn-152-298": {"on_gain_ready_self": true},
	"ogn-212-298": {"on_play": [{"op": "spawn_token","n": 1,"might": 1,
		"token_name": "随从"}, {"op": "forge_recycle", "n": 4}]},
	# 暗刃：[待命][迅捷] 摧毁战场中的一名单位，然后让其控制者抽两张牌。
	"ogn-213-298": {"ambush": true, "quick": true,
		"ops": [{"op": "destroy_unit_draw_owner", "n": 2}]},
	"ogn-246b-298": {"on_play": [{"op": "spawn_token","n": 4,"might": 1,"token_name": "随从"}]},
	# 猛龙摆尾：卡面「移动一名敌方单位。随后，在其目的地处选择另一名敌方单位，
	# 让这两名单位相互以自身战力给对方造成伤害。」→ 两段式 op：
	# 第一段把一名敌方战场单位移回其基地；第二段选另一名敌方单位，与被移动者互伤。
	"ogn-258-298": {"ops": [{"op": "move_then_mutual"}]},
	"ogs-012-024": {"ops": [{"op": "destroy","scope": "any","bf_only": true}],"quick": true},
	"ogs-015-024": {"ops": [{"op": "spawn_token","n": 4,"might": 1,"token_name": "随从"}],"quick": true},
	
	# ==================== 全卡池补完第三批（人工近似：主句 / 关键词） ====================
	"arc-002-006": {"backline": true, "unit_t": {"op": "damage", "n": 0, "self_might": true, "bf_only": true}},
	"ogn-068a-298": {"backline": true, "unit_t": {"op": "damage", "n": 0, "self_might": true, "bf_only": true}},
	# 决斗架势：一名友方单位本回合 [S]+1；若它是你在该处唯一控制的单位，再 +1。
	"ogn-046-298": {"reaction": true, "ops": [
		{"op": "buff_s", "n": 1, "scope": "own", "solo_extra": 1}]},
	"ogn-064-298": {"reaction": true},
	"ogn-069-298": {"quick": true,
		"ops": [{"op": "double_might", "make_fleeting": true}]},
	"ogn-094-298": {"ambush": true, "quick": true, "ops": [{"op": "spawn_token",
		"n": 1, "might": 3, "active": true, "token_name": "精灵", "fleeting": true}]},
	"ogn-102-298": {"quick": true, "ops": [{"op": "pick_chain",
		"then": "redeploy_base", "steps": [
			{"kind": "unit", "scope": "ally",
				"title": "选择一名友方单位放逐并重新打出",
				"hint": "官方原文：放逐一名友方单位，然后让其拥有者将它打出到其所属的基地，无视费用。"},
		]}]},
	"ogn-124-298": {"gear_t": {"op": "grant_gain_sleeping"}},
	"ogn-146-298": {"quick": true,
		"extra_cost": {"consume_gain": 1, "optional": true, "ignore_cost": true},
		"ops": [{"op": "ready_unit"}]},
	"ogn-153-298": {"quick": true, "ops": [{"op": "pick_chain",
		"then": "open_action", "steps": [
			{"kind": "units_multi", "scope": "ally", "with_gain": true,
				"max_total": 99, "allow_empty": true,
				"title": "选择任意数量拥有 [增益] 的友方单位",
				"hint": "消耗这些单位各 1 个 [增益]，让它们变为活跃；然后所有友方单位获得 [增益]。"},
		]}]},
	# 暗中破坏：对手展示手牌 → 你指定一张非单位牌 → 对手将其回收
	"ogn-156-298": {"ops": [{"op": "enemy_hand_recycle_calm", "filter": "non_unit"}]},
	"ogn-181-298": {"gear_t": {"op": "pouch_return"}},
	"ogn-206-298": {"reaction": true, "ops": [{"op": "pick_chain",
		"then": "back_to_back", "steps": [
			{"kind": "unit", "scope": "ally",
				"title": "选择第一名友方单位",
				"hint": "官方原文：让两名友方单位本回合内 [S]+2。"},
			{"kind": "unit", "scope": "ally",
				"title": "选择第二名友方单位",
				"hint": "两名单位各获得本回合 [S]+2（不能选择同一名单位）。"},
		]}]},
	# 荣耀召唤：可选「消耗一个增益 → 无视此法术费用」；给一名单位本回合 [S]+3
	"ogn-207-298": {"reaction": true,
		"extra_cost": {"consume_gain": 1, "optional": true, "ignore_cost": true},
		"ops": [{"op": "buff_s", "n": 3}]},
	# 清理门户（跳水）：官方文本「每名玩家选择并摧毁一名自己的单位」——
	# 不是由施法者任选一个目标；双方各自损失最弱的一名单位。
	"ogn-209-298": {"ops": [{"op": "each_player_destroy_unit"}]},
	# 强手裂颅：[待命][迅捷] 眩晕位于同一个战场上的一名友方单位和一名敌方单位。
	"ogn-220-298": {"ambush": true, "quick": true, "ops": [{"op": "pick_chain",
		"then": "stun_pair",
		"steps": [
			{"kind": "unit", "scope": "ally", "bf_only": true,
				"hint": "选择一名位于战场上的友方单位"},
			{"kind": "unit", "scope": "enemy", "bf_only": true,
				"same_bf_as_first": true,
				"hint": "选择与该友方单位同一战场上的一名敌方单位"},
		]}]},
	"ogn-233-298": {"quick": true, "ops": [{"op": "buff_ally_all", "n": 5}]},
	"ogn-250-298": {"quick": true, "ops": [{"op": "pick_chain",
		"then": "skyfall", "steps": [
			{"kind": "unit", "scope": "ally", "in_base": true,
				"title": "选择基地中的一名友方单位",
				"hint": "官方原文：选择你基地中的一名友方单位，对一处战场上的所有敌方单位造成等同于该友方单位战力的伤害，然后将其移动到此战场。"},
			{"kind": "bf", "title": "选择要打击并移入的战场",
				"hint": "该战场上所有敌方单位受到等同所选友方战力的伤害，随后该友方移动到此处。"},
		]}]},
	"ogn-254-298": {"quick": true, "ops": [{"op": "guillotine"}]},
	"ogn-256-298": {"ambush": true, "quick": true, "ops": [{"op": "pick_chain",
		"then": "foxfire", "steps": [
			{"kind": "bf", "title": "选择一处战场",
				"hint": "官方原文：摧毁一处战场中任意数量的单位，这些单位总计战力不得高于 4。"},
			{"kind": "units_multi", "scope": "any", "bf_from_step": 0,
				"max_total": 4, "allow_empty": true,
				"title": "选择要摧毁的单位（合计战力 ≤4）",
				"hint": "可以选任意数量、任何控制者的单位；合计战力不得超过 4。"},
		]}]},
	"ogn-260-298": {"quick": true, "ops": [{"op": "pick_chain",
		"then": "gale_slash", "steps": [
			{"kind": "unit", "scope": "ally",
				"title": "选择要变为活跃的友方单位",
				"hint": "官方原文：让一名友方单位变为活跃状态，并对任意战场上的一名敌方单位造成等同于该友方单位战力的伤害。"},
			{"kind": "unit", "scope": "enemy", "bf_only": true,
				"title": "选择要受到伤害的敌方单位",
				"hint": "伤害等于所选友方单位变为活跃后的战力。"},
		]}]},
	# 天顶之刃：眩晕一名敌方战场单位；可选择把一名友方移动到该敌方所在战场
	"ogn-262-298": {"quick": true, "ops": [{"op": "pick_chain", "then": "zenith_blade",
		"steps": [
			{"kind": "unit", "scope": "enemy", "bf_only": true,
				"title": "选择要眩晕的敌方单位",
				"hint": "官方原文：眩晕任意战场上的一名敌方单位。你可以选择将一名友方单位移动至该敌方单位的战场上。"},
			{"kind": "optional_unit", "scope": "ally", "diff_pos_from_first": true,
				"skip_label": "不移动友方单位",
				"title": "是否移动一名友方单位",
				"hint": "选择一名位于其他位置的友方单位，移动到被眩晕敌方所在的战场；也可以不移动。"},
		]}]},
	# 游击战：让最多两张 [待命] 卡牌从废牌堆返回手牌；本回合可无视费用正面朝下布置待命牌。
	"ogn-264-298": {"ops": [{"op": "trash_standby_to_hand", "n": 2},
		{"op": "ambush_free_turn"}]},
	"ogn-266-298": {"reaction": true, "ops": [{"op": "pick_chain",
		"then": "siphon_energy", "steps": [
			{"kind": "bf", "title": "选择一处战场",
				"hint": "官方原文：选择一个战场，该处所有友方单位 [S]+1，敌方单位 [S]-1（不得低于 1[S]），直到回合结束。"},
		]}]},
	"ogn-268-298": {"quick": true, "ops": [{"op": "barrage"}]},
	# 叹为观止：基地中的一名友方单位获得 [增益] → 移动到一处战场（任选）
	"ogn-270-298": {"ops": [{"op": "pick_chain", "then": "base_unit_to_bf_gain", "steps": [
		{"kind": "unit", "scope": "ally", "in_base": true,
			"title": "选择基地中的一名友方单位",
			"hint": "官方原文：给予你基地中的一名友方单位增益，然后将其移动到一处战场。"},
		{"kind": "bf", "title": "选择要移动到的战场",
			"hint": "任意一处战场（含敌方控制的战场）。"},
	]}]},
	"ogs-008-024": {"quick": true, "ops": [{"op": "buff_s", "n": 3}, {"op": "duel"}]},
	"ogs-011-024": {"reaction": true,
		"ops": [{"op": "move_base", "scope": "own", "n": 2}]},
	"ogs-024-024": {"quick": true, "ops": [{"op": "buff_ally_all", "n": 2}]},
	"rad-sp2-005": {"on_move_gain_first": {"energy": 1, "power": 1}, "on_move_banish_top": true},
	"sfd-026-221": {"aura_assault_tag": "Mech",
		"on_conquer_recycle_play_mech": true},
	"sfd-026a-221": {"aura_assault_tag": "Mech",
		"on_conquer_recycle_play_mech": true},
	"sfd-058-221": {"on_play": [{"op": "peek_pick", "n": 4, "only_gear": true}],
		"on_hold_peek_pick": {"n": 4, "only_gear": true}},
	"sfd-058a-221": {"on_play": [{"op": "peek_pick", "n": 4, "only_gear": true}],
		"on_hold_peek_pick": {"n": 4, "only_gear": true}},
	"unl-051-219": {"on_play": [{"op": "peek_pick", "n": 3, "only_unit": true,
			"animal_gain": true}],
		"on_hold_peek_pick": {"n": 3, "only_unit": true, "animal_gain": true}},
	"unl-051a-219": {"on_play": [{"op": "peek_pick", "n": 3, "only_unit": true,
			"animal_gain": true}],
		"on_hold_peek_pick": {"n": 3, "only_unit": true, "animal_gain": true}},
	"unl-089-219": {"on_play": [{"op": "forecast"}],
		"alt_cost_if_spell4": {"min_spell_cost": 4, "power": 1, "domain": "mind"}},
	"unl-147-219": {"untargetable_by_enemy": true, "aura_might_plus": 2,
		"on_play": [{"op": "baron_pit"}]},
	"unl-179-219": {"on_move_predict3": true, "deathknell": {"ops": [{"op": "hand_unit_free_base"}]}},
	"ven-065-166": {"on_play": [{"op": "forecast"}],
		"score_if_played_three_types": true},
	# 杰斯（英雄）：打出我时，或每回合首次打出非指示物装备时，可让另一个休眠物体活跃。
	"ven-068-166": {"on_play": [{"op": "ready_other_object"}],
		"on_first_gear_ready_object": true},
	"ven-068a-166": {"on_play": [{"op": "ready_other_object"}],
		"on_first_gear_ready_object": true},
	"ven-084-166": {"empower_cost": {"energy": 3, "power": 1}, "empower_max": 1,
		"on_empowered": {"might_plus": 3, "no_damage_outside_combat": true}},
	"ven-084a-166": {"empower_cost": {"energy": 3, "power": 1}, "empower_max": 1,
		"on_empowered": {"might_plus": 3, "no_damage_outside_combat": true}},
	"ogn-062-298": {"ops": [{"op": "reinforce", "n": 5, "discount": 5}]},

	# ==================== 全卡池补完第四批（复杂卡：近似主句实现） ====================
	"ogn-080-298": {"reaction": true},
	"ogn-228-298": {"on_gain_unit_destroyed_grant_gain": true},
	# 光明未来：每名玩家看顶 5、放逐 1、回收其余；从下一名玩家开始免费打出（仍付符能）。
	"ogn-115-298": {"ops": [{"op": "promising_future", "n": 5}]},
	"rad-023a-167": {"on_play": [{"op": "deploy_bomb", "n": 1}],
		"gear_skill_damage_plus": 1},
	"ogn-237-298": {"ops": [{"op": "pick_chain", "then": "decree_destroy",
		"steps": [
			{"kind": "unit", "scope": "enemy", "decider": "opponent",
				"title": "由对手选择一名不受你控制的单位",
				"hint": "官方原文：从下一名玩家开始，每名其他玩家选择一个不受你控制且未被此法术选中过的单位，然后摧毁选中的所有单位。"},
		]}]},
	"ogn-244-298": {"ops": [{"op": "sanctify"}]},
	"ogn-145-298": {"reaction": true, "ops": [{"op": "deny_spell_damage"}]},
	"ogn-021-298": {"gear_t": {"op": "ready_next_unit"}},
	"ogs-010-024": {"on_play": [{"op": "trash_to_hand_any"}]},
	"ogs-001-024": {"spell_damage_plus": 1},
	# 帝国谕令：本回合内，每当任意单位承受伤害时，直接将其摧毁（替代致命判定）。
	"ogn-221-298": {"quick": true, "ops": [{"op": "damage_destroys_turn"}]},
	"ogs-006-024": {"on_high_spell_buff_s": 3},
	"ogs-004-024": {"might_if_runes_ge": 8, "might_if_runes_ge_plus": 4},
	"ogn-023-298": {"gear_t": {"op": "save_death_ward", "power_cost": 1,
		"extra_cost": {"discard": 1}}},
	# 海兽钓钩：支付[1][C]，[T] 摧毁一名友方单位 → 翻顶 5 → 可放逐并免费打出
	# 战力 ≤ 被摧毁单位 +1 的单位牌 → 其余回收。当前为自动挑选（无交互浮层）。
	"ogn-242-298": {"gear_t": {"op": "harpoon", "energy": 1,
		"extra_cost": {"power_any": 1}}},
	"ogn-143-298": {"on_ready_ally_buff_s": 1},
	"ogn-227-298": {"tie_recall_units": true},
	# 符刃铁砧（装备）：打出时 / 离场时放逐牌库顶，直到你的下一个结束阶段开始前
	# 可以支付费用打出；[T] 支付 [2] + [C]（本牌领域炽烈）摧毁自身。
	# 注意它是装备（card_type_overrides → Gear），[T] 必须写在 gear_t；
	# 旧实现写成 unit_t，装备区永远读不到，导致这条技能在游戏里不可用。
	"rad-012-167": {"on_play": [{"op": "anvil_banish"}],
		"deathknell": {"ops": [{"op": "anvil_banish"}]},
		"on_leave_anvil_banish": true,
		"gear_t": {"op": "destroy_self", "energy": 2,
			"extra_cost": {"power": 1, "domain": "fury"}}},
	"ogn-108-298": {"reaction": true, "ops": [{"op": "pick_chain",
		"then": "polymorph_stats", "steps": [
			{"kind": "unit", "scope": "ally",
				"title": "选择要提升战力的友方单位",
				"hint": "官方原文：选择一名友方单位。本回合内，将其战力提升至与另一名友方单位战力相同。"},
			{"kind": "unit", "scope": "ally",
				"title": "选择参照战力的另一名友方单位",
				"hint": "所选第一名友方的战力将提升至与该单位相同（只提升，不降低）。"},
		]}]},
	"sfd-141-221": {"targeted_spell_cost_reduce": 1},
	"sfd-141a-221": {"targeted_spell_cost_reduce": 1},
	"sfd-110-221": {"duel_might_double": true},
	"sfd-110a-221": {"duel_might_double": true},
	"ogn-060-298": {"on_solo_attack_defend_buff_s": 1},
	"ogn-032-298": {"gear_t": {"op": "next_spell_damage_plus", "n": 1}},
	# 锐雯·断剑之誓：当我变为休眠时，三选一（每回合各效果只能用一次）：
#   获得 [增益] / 消耗 [增益] 眩晕一名敌方 / 消耗 [增益] 让我变为活跃
	"rad-043-167": {"exhaust_modes": ["gain", "stun", "ready"]},
	"rad-043a-167": {"exhaust_modes": ["gain", "stun", "ready"]},
	"ogn-160-298": {"end_turn_reveal_play_unit": true},
	"ven-021-166": {"empower_cost": {"energy": 2, "power": 1}, "empower_max": 1,
		"on_empowered": {"might_plus": 1}, "on_move_damage_any": 1},
	"ven-021a-166": {"empower_cost": {"energy": 2, "power": 1}, "empower_max": 1,
		"on_empowered": {"might_plus": 1}, "on_move_damage_any": 1},
	"ogs-020-024": {"reaction": true, "ops": [{"op": "save_next_death"}]},
	"arc-003-006": {"copy_friendly_unit_t": true},
	"ogn-111a-298": {"copy_friendly_unit_t": true},

	# =====================================================================
	# OGN 全卡池收尾（2026-11-17）：默认 39 张之外的剩余卡
	# =====================================================================
	# 云丛的希思莉亚：你打出另一名单位 → 获得 [增益]
	"ogn-139-298": {"on_ally_played_grant_gain": true},
	# 亚索：进攻时对此处一名敌方单位造成等同我战力的伤害
	"ogn-076-298": {"on_attack_damage_self_might": true},
	"ogn-076a-298": {"on_attack_damage_self_might": true},
	# 亡花掠食者：[法盾]；可打出到敌方控制的战场
	"ogn-161-298": {"spell_shield": true, "play_to_enemy_bf": true},
	# 先锋队长：[鼓舞] 打出时在此处额外打出两名 1[S]「随从」
	"ogn-218-298": {"on_play": [{"op": "spawn_token_here", "n": 2, "might": 1,
		"token_name": "随从", "require_earlier_play": true}]},
	# 冷血贵族：摧毁一名友方单位作为额外费用
	"ogn-208-298": {"extra_cost": {"destroy_friendly": 1}},
	# 卡尔萨斯：你的所有 [绝念] 额外触发一次
	"ogn-236-298": {"deathknell_double": true},
	# 卡莎：征服时从废牌堆免费打出一张费用低于当前分数的法术，然后回收
	"ogn-112-298": {"on_conquer_play_trash_spell_below_score": true},
	"ogn-112a-298": {"on_conquer_play_trash_spell_below_score": true},
	# 厄运小姐：每回合首次移动 → 让一个其他休眠物体变为活跃（单位/传奇/符文）
	"ogn-162-298": {"haste": true, "on_move_first_ready_other": true},
	"ogn-162a-298": {"haste": true, "on_move_first_ready_other": true},
	# 唤龙使者：你的「龙」属性单位法力费用 -[2]，不低于[1]
	"ogn-140-298": {"aura_cost_reduce_tag": {"tag": "Dragon", "n": 2, "floor": 1}},
	# 均衡僧侣：打出时给予最多两名其他友方单位 [增益]
	"ogn-141-298": {"on_play": [{"op": "gain_allies", "n": 2,
		"exclude_self": true, "choose": true}]},
	# 塔里克：[坚守][壁垒]；此处的其他友方单位获得 [壁垒]
	"ogn-074-298": {"defender": 1, "bulwark": true, "aura_bulwark_here": true},
	# 大副：打出时让另一名单位变为活跃
	"ogn-132-298": {"on_play": [{"op": "ready_other_ally"}]},
	# 奇亚娜：[法盾]；征服时抽 1 或召出休眠符文
	"ogn-155-298": {"spell_shield": true, "on_conquer_draw_or_channel": true},
	# 宝石真知者：[预知][坚守]；其他友方单位获得 [预知]（aura_predict_ally 已实现）
	"ogn-100-298": {"on_play": [{"op": "predict", "n": 1}], "defender": 1,
		"aura_predict_ally": true},
	# 小小守护者：可选额外费用 [A] → 打出时抽 1
	"ogn-044-298": {"extra_cost": {"power_any": 1, "optional": true},
		"on_play_if_paid": [{"op": "draw", "n": 1}]},
	# 崔法利求战者：[鼓舞] 打出时获得 [增益]
	"ogn-217-298": {"on_play": [{"op": "gain_self", "require_earlier_play": true}]},
	# 巅峰守护者：打出时获得 [增益]；打到战场时此处友方单位也获得 [增益]
	"ogn-223-298": {"on_play": [{"op": "gain_self"},
		{"op": "gain_allies", "n": 5, "here": true}]},
	# 布里茨：[壁垒]；打出到战场可拉一名敌方单位到此；据守时回手
	"ogn-067-298": {"bulwark": true, "on_play": [{"op": "pull_enemy_to_here"}],
		"on_hold_return_self_hand": true},
	# 幽灵主母：打出时从废牌堆免费打出一名「费用 ≤3 且符能 ≤[A]」的单位（无需支付费用）
	"ogn-226-298": {"on_play": [{"op": "trash_play_unit_free",
		"max_energy": 3, "max_power": 1}]},
	# 德莱厄斯：[鼓舞] 活跃进场；此处的其他友方单位 [S]+1
	"ogn-243-298": {"active_if_played_other": true, "buff_other_here_s": 1},
	# 忠实的工坊主：打出时在此处额外打出一名 1[S]「随从」
	"ogn-211-298": {"on_play": [{"op": "spawn_token_here", "n": 1, "might": 1,
		"token_name": "随从"}]},
	# 怒海大鲨炮：打出时对战场上一名敌方单位造成 6 点伤害
	"ogn-092-298": {"on_play": [{"op": "damage", "n": 6, "bf_only": true,
		"scope": "enemy"}]},
	# 拉文布鲁姆学生：每当你打出一张法术牌 → 本回合 [S]+1
	"ogn-103-298": {"on_spell_cast_buff_s": 1},
	# 搜魔人典狱长：在战场上时对手单位只能打到基地
	#（「敌方单位/装备不能被技能唤醒」已由 _enemy_ready_prevented 实现）
	"ogn-070-298": {"opp_units_only_base": true,
		"prevent_enemy_ready_by_spell": true},
	# 斥候标兵 艾娃：进攻时支付 [C] → 从手牌正面打出带 [待命] 的牌（卡面明确「无视费用」）
	"ogn-107-298": {"on_attack_play_standby_free": true},
	# 星蚀先锋：每当你眩晕一名敌方单位 → 活跃并本回合 [S]+1
	"ogn-059-298": {"on_stun_enemy_ready_buff": 1},
	# 李青（078）：[坚守]；[T] 获得 [增益]（可重复）
	"ogn-078-298": {"defender": 1,
		"unit_t": {"cost": {}, "op": "gain_self", "repeatable": true}},
	"ogn-078a-298": {"defender": 1,
		"unit_t": {"cost": {}, "op": "gain_self", "repeatable": true}},
	# 李青（151）：[急速]；此处其他拥有 [增益] 的友方单位 [S]+2
	"ogn-151-298": {"haste": true, "aura_gain_ally_here": 2},
	"ogn-151a-298": {"haste": true, "aura_gain_ally_here": 2},
	# 残响之魂：每回合首次友方单位被摧毁 → 抽 1
	"ogn-118-298": {"on_first_friendly_destroyed_draw": 1},
	# 沃利贝尔：[坚守3][壁垒]；对手移动到其他战场 → 抽 1
	"ogn-158-298": {"defender": 3, "bulwark": true,
		"on_opp_move_other_bf_draw": true},
	"ogn-158a-298": {"defender": 3, "bulwark": true,
		"on_opp_move_other_bf_draw": true},
	# 沙丘亚龙：进攻时此处有活跃敌方 → 本回合 [S]+2
	"ogn-131-298": {"on_attack_buff_if_enemy_ready": 2},
	# 海妖猎手：[急速][强攻]；可选消耗任意数量 [增益] 降低费用（原型自动消耗全部）
	"ogn-150-298": {"haste": true, "assault": 1,
		"prepay_consume_gains_any": true},
	# 烈阳盾卫：打出时眩晕一名单位
	"ogn-051-298": {"on_play": [{"op": "stun_enemy_any", "choose": true}]},
	# 烈阳首领：打出时眩晕一名敌方；若已眩晕则改为摧毁
	"ogn-225-298": {"on_play": [{"op": "stun_or_destroy_enemy"}]},
	# 爆裂球果仙灵：[待命]；打出时让一名单位本回合 [S]-2（不低于 1）
	"ogn-097-298": {"ambush": true,
		"on_play": [{"op": "debuff_unit_s", "n": 2, "scope": "any", "floor": 1}]},
	# 玛尔扎哈：摧毁友方单位/装备，[T] 获得 [A][A] 支付符能
	"ogn-113-298": {"unit_t": {"cost": {}, "op": "sacrifice_gain_power"}},
	# 瑟提（164）：打出/征服 → [增益]；消耗增益 → 本回合 [S]+4
	"ogn-164-298": {"on_play": [{"op": "gain_self"}],
		"on_conquer_gain_self": true,
		"unit_t": {"op": "consume_gain_buff", "n": 4, "no_tap": true,
			"cost": {}, "repeatable": true}},
	"ogn-164a-298": {"on_play": [{"op": "gain_self"}],
		"on_conquer_gain_self": true,
		"unit_t": {"op": "consume_gain_buff", "n": 4, "no_tap": true,
			"cost": {}, "repeatable": true}},
	# 瑟提（240）：[壁垒]；此处每有一名拥有增益的友方单位 → [S]+1
	"ogn-240-298": {"bulwark": true, "might_per_gain_ally_here": 1},
	"ogn-240a-298": {"bulwark": true, "might_per_gain_ally_here": 1},
	# 睿智长者：拥有 [增益] → 额外 [S]+1
	"ogn-065-298": {"might_if_gain": 1},
	# 神射海盜：进攻时对此处一名敌方单位造成 1 点伤害
	"ogn-130-298": {"on_attack_damage_here": 1},
	# 竞技场勤务小队：你打出装备 → 变为活跃
	"ogn-091-298": {"on_gear_played_ready_self": true},
	# 竞技场新人：打出时给予另一名友方单位 [增益]
	"ogn-136-298": {"on_play": [{"op": "gain_ally_best", "exclude_self": true,
		"choose": true}]},
	# 精灵之母：打出时在此处打出一名活跃的 3[S]「精灵」（[瞬息]）
	"ogn-106-298": {"on_play": [{"op": "spawn_token_here", "n": 1, "might": 3,
		"active": true, "token_name": "精灵", "fleeting": true}]},
	# 自适应机器人：征服时摧毁一件装备 → 获得 [增益]
	"ogn-056-298": {"on_conquer_destroy_gear_gain": true},
	# 艾克：[急速]；[绝念] 让所有符文变为活跃
	"ogn-110-298": {"haste": true,
		"deathknell": {"ops": [{"op": "rad_ready_runes", "n": 12}]}},
	# 艾尼维亚：进攻时对此处所有敌方单位各造成 3 点伤害
	"ogn-148-298": {"on_attack_damage_all_enemy_here": 3},
	# 苍炎守护者：打出时让一名单位本回合 [S]+8
	"ogn-082-298": {"on_play": [{"op": "buff_unit_s", "n": 8}]},
	# 莱卓斯指挥官：[法盾][游走]；可摧毁友方单位作为额外费用（原型固定 1 名）
	"ogn-231-298": {"spell_shield": true, "wander": true,
		"prepay_destroy_friends_any": true},
	# 蒙多医生：战力 = 废牌堆张数；开始阶段回收 3 张
	"ogn-109-298": {"might_equals_trash": true, "start_phase_recycle_trash": 3},
	# 蕾欧娜（238）：[坚守]（防守方 [S]+1）+ 进攻时眩晕此处一名敌方单位
	"ogn-238-298": {"defender": 1, "on_attack_stun_enemy": true},
	"ogn-238a-298": {"defender": 1, "on_attack_stun_enemy": true},
	# 蕾欧娜（079）：对手距胜利 ≤3 → 活跃进场；此处被眩晕敌方 -8
	"ogn-079-298": {"active_if_opp_near_win": 3, "aura_stunned_enemy_minus": 8},
	"ogn-079a-298": {"active_if_opp_near_win": 3, "aura_stunned_enemy_minus": 8},
	# 诺克萨斯鼓手：移动到战场 → 在此处打出一名 1[S]「随从」
	"ogn-222-298": {"on_move_to_bf_spawn_tokens": 1},
	# 踊跃的学徒：在战场上时，你的法术法力费用 -[1]（不低于[1]）
	"ogn-084-298": {"aura_spell_cost_reduce": 1},
	# 野爪萨满：打出时消耗 [增益] → 获得 [增益] 并变为活跃（无增益则先获得）
	"ogn-147-298": {"on_play": [{"op": "gain_ready_choice"}]},
	# 阿不思·菲罗斯：打出时可消耗任意数量 [增益]，每消耗一个召出一枚休眠符文
	"ogn-230-298": {"on_play": [{"op": "consume_gain_channel"}]},
	# 阿狸：当我据守一处战场时 → 你获得的分数 +1
	"ogn-066-298": {"on_hold_bonus_score": true},
	"ogn-066a-298": {"on_hold_bonus_score": true},
	# 雷爪氏族熊人：[壁垒]（战斗中首先承担伤害）+ 打出时召出一枚休眠符文
	"ogn-137-298": {"bulwark": true, "on_play": [{"op": "channel_runes", "n": 1}]},
	# 食肉蛇藤：打出时与一名敌方单位互相以战力造成伤害
	"ogn-149-298": {"on_play": [{"op": "mutual_damage_might"}]},
	# 驭水者：独自进攻/防守 → [S]+2
	"ogn-055-298": {"might_if_lone_combat": 2},
	# 魄罗牧者：场上有「魄罗」→ 获得 [增益] 并抽 1
	"ogn-061-298": {"on_play": [{"op": "gain_draw_if_tag", "tag": "Poro",
		"draw": 1}]},
	# 龙骑兵：打出时摧毁一名敌方单位
	"ogn-234-298": {"on_play": [{"op": "destroy_enemy_max", "max_might": 99,
		"choose": true}]},

}