extends RefCounted
## 卡牌效果数据表（从 BattleSim 拆分出的纯静态数据）。
## 本文件只含 const 数据，不依赖 BattleSim；BattleSim 通过别名常量继续引用。

const RAD_EXT := preload("res://scripts/RadEffects.gd")
const EXTRA := preload("res://scripts/ExtraEffects.gd")

## 卡牌效果表（按卡 id 索引）。数据层无结构化效果字段，故集中声明。
## 字段说明：
##  on_play: 打出时触发的 op 列表；assault: 进攻方 +N 战力；aura_assault: 同战场友方 +1；
##  haste: 可选额外付费以活跃（不休眠）进场；wander: 跨战场移动（兜底，数据层优先）；
##  ambush: 可面朝下搁置，对手回合反应窗翻开打出；anti_ambush: 压制对手待命翻开；
##  spell_shield: 被指定为法术/技能目标时对方须付费；forecast: 打出时看顶可回收；
##  forecast_play: 任意"看顶"见到自身时可支付打出；attack_reveal_rune: 进攻时展示符文分支；
##  open_bf_deploy: 自身可打开放战场；open_bf_ally: 令友方可打开放战场；
##  follow: 友方从同格移走时可跟随；bulwark: 承伤优先；
##  on_play_swap: 打出时与一名友方换位；on_play_move_base: 打出时将一名战场单位移回基地；
##  discard_to_play: 被弃置时可改为打出；spell_discount: 本回合下一个法术费用 -N。
const EFFECTS := {
	# ---------- 前一轮已实现（自动结算，无需交互） ----------
	"ogn-030-298": {"on_play": [{"op": "discard", "count": 2}], "assault": 2, "haste": true},
	"ogn-003-298": {"on_play": [{"op": "discard", "count": 1}], "assault": 2},
	"ogn-037-298": {"assault": 2,
		"trash_play_on_spell_kill": {"energy": 1, "power": 1}},
	"ogn-015-298": {"aura_assault": true},
	"ogn-016-298": {"on_play": [{"op": "buff_unit_s", "n": 2, "require_earlier_play": true}]},
	"ogn-020-298": {"on_play": [{"op": "discard_draw", "d": 2, "w": 2, "require_earlier_play": true}]},
	"ogn-012-298": {"cost_reduce": 2, "require_earlier_play": true},
	"ogn-026-298": {"on_play": [{"op": "ban_opponent_play"}]},
	"ogn-028-298": {"might_plus_score": true},
	"ogn-038-298": {"on_play": [{"op": "draw_per_strong"}]},
	"ogn-165-298": {"on_play": [{"op": "trash_pick_to_hand"}]},
	"ogn-188-298": {"on_play": [{"op": "bounce_unit"}]},
	"ogn-192-298": {"on_play": [{"op": "enemy_hand_pick"}]},
	"ogn-197-298": {"on_play": [{"op": "buff_self_s", "n": 3}], "ambush": true},
	"ogn-036-298": {"on_play": [{"op": "recycle_card_buff", "n": 1}], "wander": true},
	"ogn-039-298": {"on_conquer_draw": true, "haste": true},
	"ogn-034-298": {"conquer_overkill_score": true},
	"ogn-185-298": {"on_move_discard_draw": true},
	"ogn-189-298": {"move_immune_after": 2, "wander": true},
	"ogn-205-298": {"third_move_score": true, "wander": true},
	"ogn-190-298": {"on_death_aoe4": true},
	"ogn-178-298": {"on_death_discard_draw": {"d": 2, "w": 2}},
	"ogn-011-298": {"aura_active_entry": true},
	# ---------- 本轮：完整机制（不简化） ----------
	"ogn-010-298": {"haste": true},                            # 军团后卫 [急速]
	"ogn-001-298": {"haste": true},                            # 灼焰飞龙 [急速]
	"ogn-199-298": {"ambush": true, "on_play": [{"op": "on_play_swap"}]},   # 控潮者 [待命] + 换位
	"ogn-018-298": {"anti_ambush": true},                      # 诺克萨斯破坏者 压制待命
	"ogn-013-298": {"spell_shield": true},                     # 呸呸魄罗 [法盾]
	"ogn-171-298": {"on_play": [{"op": "forecast"}]},          # 叨叨魄罗 [预知]
	"ogn-194-298": {"wander": true, "forecast_play": true},    # 魔腾 [游走] + 查顶打出
	"ogn-200-298": {"attack_reveal_rune": true},               # 崔斯特 进攻展示符文
	"ogn-176-298": {"open_bf_deploy": true},                   # 鬼祟的水手 打开放战场
	"ogn-193-298": {"open_bf_deploy": true, "open_bf_ally": true}, # 厄运小姐 自身/友方可打开放战场
	"ogn-177-298": {"follow": true},                           # 隐秘追踪者 跟随
	"ogn-191-298": {"bulwark": true, "on_play": [{"op": "on_play_move_base"}]}, # 疯狂海寇 [壁垒] + 移回基地
	"ogn-006-298": {"discard_to_play": true},                  # 嚼火者 弃置改打出
	"ogn-031-298": {"spell_discount": 5},                      # 狂暴龙怪 法术减费
	# 肆虐狂魂：若本回合已弃置过手牌 → 获得 [强攻1] 与 [游走]（动态条件，非 on_play）
	# 数据层把描述里出现「[游走]」的卡都标了 wander=true，但本卡的 [游走] 是条件获得，
	# 故在此覆盖为基础 1 格/回合 + 不游走，弃过手牌后才临时获得。
	"ogn-019-298": {"assault_if_discarded": 1, "wander_if_discarded": true,
		"wander": false, "move": 1},
	# 比尔吉沃特恶霸：拥有增益时获得 [游走]（条件获得，数据层误标为常驻）
	"ogn-125-298": {"wander": false, "wander_if_gain": true},
	# 乌迪尔：描述里的 [游走] 只是四个选项之一，不是常驻关键词
	"ogn-157-298": {"wander": false,
		"unit_t": {"op": "udyr_mode", "no_tap": true, "repeatable": true, "cost": {}}},
	# 菲奥娜：变为 [强力]（战力 ≥5）时获得 [游走]（数据层误标为常驻）
	"ogn-232-298": {"wander": false, "wander_if_mighty": true,
		"spell_shield_if_mighty": true, "defender_if_mighty": true},
	# ---------- OGN 全量补完：剩余 17 张（异画与同名卡沿用同一套机制） ----------
	# 金克丝（异画）：[急速] + [强攻2] + 打出时弃 2 张
	"ogn-030a-298": {"on_play": [{"op": "discard", "count": 2}], "assault": 2, "haste": true},
	# 卡莎（异画）：[急速] + 征服时抽 1
	"ogn-039a-298": {"on_conquer_draw": true, "haste": true},
	# 提莫（异画）：[待命] + 打出时自身本回合 [S]+3
	"ogn-197a-298": {"on_play": [{"op": "buff_self_s", "n": 3}], "ambush": true},
	# 金克丝：每当你弃置任意数量手牌 → 变为活跃且本回合 [S]+1
	"ogn-202-298": {"on_discard_ready_buff": 1},
	"ogn-202a-298": {"on_discard_ready_buff": 1},
	# 亚索（异画）：第三次移动得分
	"ogn-205a-298": {"third_move_score": true},
	# 沃利贝尔：[法盾2] + 进攻时对此处敌方单位分摊共 5 点伤害
	"ogn-041-298": {"spell_shield_n": 2, "on_attack_spread_damage": 5},
	"ogn-041a-298": {"spell_shield_n": 2, "on_attack_spread_damage": 5},
	# 余火修士：从正面朝下 [待命] 打出时，本回合 [S]+2
	"ogn-167-298": {"on_ambush_flip_buff_s": 2},
	# 厄运小姐（异画）：可打到开放战场 + 友方可打到开放战场
	"ogn-193a-298": {"open_bf_deploy": true, "open_bf_ally": true},
	# 咂魂者：打出时从废牌堆选一名单位，无视法力（仍需支付符能）
	"ogn-196-298": {"on_play": [{"op": "trash_play_unit_pay_power"}]},
	# 大塞斥候：[预知] + 可打到开放战场
	"ogn-174-298": {"on_play": [{"op": "forecast"}], "open_bf_deploy": true},
	# 德莱厄斯：本回合打出第二张牌时，自身本回合 [S]+2 并变为活跃
	"ogn-027-298": {"on_second_card_play": {"buff_s": 2, "ready": true}},
	"ogn-027a-298": {"on_second_card_play": {"buff_s": 2, "ready": true}},
	# 粗鲁的海盗：可弃 1 张手牌作为额外费用，费用 -2
	"ogn-002-298": {"cost_reduce_discard": 2},
	# 薇恩：[强攻3] + 对手控制战场时活跃进场 + 征服时可付 [1] 返回手牌
	"ogn-035-298": {"assault": 3, "active_if_opponent_controls_bf": true,
		"on_conquer_return_hand": 1},
	# 裂魂者喇煞：废牌堆每有 1 张牌，费用 -1
	"ogn-195-298": {"cost_reduce_per_trash": 1},
}

## 法术效果表（OGN 起源，fury/chaos 身份内领域合法的 23 张已全部实装）。
## ops 语义与单位 on_play 一致；需要指定目标的 op 会写入 pending_target，
## 由 UI 点选单位 / AI 自动选择后结算。
const SPELLS := {
	# 时间扭曲：在本回合后再进行一个回合。放逐此牌。（规则 734-738 额外回合）
	"ogn-122-298": {"ops": [{"op": "extra_turn"}], "banish_on_resolve": true},
	# 海克斯射线：[迅捷] 对战场上的一名单位造成 3 点伤害
	"ogn-009-298": {"ops": [{"op": "damage", "n": 3, "bf_only": true}]},
	# 碎裂之火：3 伤，若摧毁则抽 1
	"ogn-005-298": {"ops": [{"op": "damage", "n": 3, "bf_only": true, "draw_on_kill": true}]},
	# 虚空索敌：4 伤，然后抽 1
	"ogn-024-298": {"ops": [{"op": "damage", "n": 4, "bf_only": true}, {"op": "draw", "n": 1}]},
	# Super Mega Death Rocket!：对一名单位造成 5 点伤害
	"ogn-252-298": {"ops": [{"op": "damage", "n": 5}]},
	# 顺劈：让一名单位本回合获得 [强攻3]
	"ogn-004-298": {"ops": [{"op": "assault", "n": 3}]},
	# 责退：让一名战场上的单位返回其所属手牌
	"ogn-172-298": {"template": "spell_single_bounce", "bf_only": true,
		"scope": "any", "max_might": 0, "allow_base": false},
	# 罡风：让战场上一名战力不高于 3 的单位返回其所属手牌
	"ogn-169-298": {"template": "spell_single_bounce", "bf_only": true,
		"scope": "any", "max_might": 3, "allow_base": false},
	# 战或逃：将一名战场上的单位移回其所属基地
	"ogn-168-298": {"ambush": true, "ops": [{"op": "move_base", "bf_only": true}]},
	# 亡者复生：让废牌堆里的一名单位返回手牌
	"ogn-170-298": {"ops": [{"op": "trash_to_hand", "unit_only": true}]},
	# 星落：对一名单位造成 3 点伤害，共两次（可为不同单位）
	"ogn-029-298": {"template": "spell_multi_damage", "n": 3, "shots": 2},
	# Get Excited!：弃一张手牌，对战场上一名单位造成等同其法力费用的伤害
	"ogn-008-298": {"ops": [{"op": "discard_damage"}]},
	# 据为己有：夺取一名敌方战场单位的控制权并召回你的基地
	"ogn-203-298": {"ops": [{"op": "steal", "bf_only": true}]},
	# 反转时间线：每名玩家弃置所有手牌，然后抽 4 张
	"ogn-201-298": {"ops": [{"op": "wheel", "draw": 4}]},
	# 逝水如镜：让一名战场上的单位获得 [瞬息]
	"ogn-180-298": {"ops": [{"op": "fleeting", "bf_only": true}]},
	# 霹天雳地：费用减去你控制单位中的最高战力；对战场一名单位造成 5 伤
	"ogn-014-298": {"ops": [{"op": "damage", "n": 5, "bf_only": true}],
		"cost": "minus_max_might"},
	# 卡牌骗术：看主牌堆顶 3 张，选 1 张入手，其余回收（放回牌库底）
	"ogn-183-298": {"ops": [{"op": "peek_pick", "n": 3}]},
	# 巧取豪夺：敌方单位；其控制者若让你抽 2 张，则免除 6 伤
	"ogn-033-298": {"ops": [{"op": "damage", "n": 6, "scope": "enemy", "unless_draw": 2}]},
	# 蚀魂夜：从废牌堆打出一名单位，无视法力费用（仍需支付符能）
	"ogn-198-298": {"ops": [{"op": "trash_play_power"}]},
	# 折戟再战：每名玩家摧毁自己的一件装备
	"ogn-179-298": {"ops": [{"op": "destroy_gear_each"}]},
	# 热电光束：摧毁所有装备
	"ogn-022-298": {"ops": [{"op": "destroy_gear_all"}]},
	# 驭风而行：移动一名友方单位，然后让其变为活跃（两段：选单位 → 选落点）
	"ogn-173-298": {"ops": [{"op": "move_ready"}]},
	# 暴怒冲动：每名对手展示牌库顶一张；你选一张当作自己的牌免费打出，其余回收
	"ogn-025-298": {"ops": [{"op": "opponent_top_play"}]},
	# 飓风席卷：从下一名玩家开始，每名玩家可选择让一名单位返回其所属手牌
	"ogn-187-298": {"ops": [{"op": "bounce_each"}]},
	# 蔑视 [反应]：无效化一个费用不高于 [4] 且不高于 [A] 的法术。
	# 反制效果由 COUNTER_SPELLS / 反应窗口统一处理，这里只声明 [反应] 时机。
	"ogn-045-298": {"reaction": true},
}

## ---------- VEN（化神争锋）单位效果表 ----------
##
## 覆盖 VEN 卡组内全部 31 张单位卡。字段口径见上方 EFFECTS 说明，
## VEN 新增：
##   empower_cost / empower_max  [强化] 费用与上限（凯尔可强化 3 次）
##   on_empowered                 [已强化] 分支：might_plus / assault / shield_s /
##                                bulwark / spell_shield / wander / on_empower_op
##   ambush                       [伏击]：可作为反应牌打到有己方单位的战场
##   hunt                         [狩猎]：征服/据守时获得经验
##   level                        [等级]：经验 ≥ N 时生效
##   predict                      [洞察]：看顶 N 张
##   deathknell                   [绝念]：被摧毁时触发
const VEN_EFFECTS := {
	# ---------- 蚀影巨龙 [急速]：移动时若符文 ≤4 则抽 1 ----------
	"ven-016-166": {"haste": true, "on_move_rune_draw": 4},
	# ---------- 卡莎 [急速]：征服战场时抽 1 ----------
	"ven-sp1-006": {"haste": true, "on_conquer_draw": true},
	# ---------- 金克丝 [急速][强攻2]：打出时弃两张手牌 ----------
	"ven-168-166": {"haste": true, "assault": 2,
		"on_play": [{"op": "discard", "count": 2}]},
	# ---------- 蔚 [游走]：从废牌堆回收一张 → 本回合[S]+1 ----------
	"ven-167-166": {"wander": true,
		"on_play": [{"op": "recycle_card_buff", "n": 1}]},
	# ---------- 绿洲劫掠者：开始阶段若符文少于对手 → 本回合[S]+2 和 [游走] ----------
	"ven-006-166": {"begin_rune_less_buff_s": 2, "begin_rune_less_wander": true,
		"wander": false},
	# ---------- 均衡渡命人 [强化][2] → [已强化][S]+1 和 [游走] ----------
	"ven-093-166": {"empower_cost": {"energy": 2}, "empower_max": 1,
		"on_empowered": {"might_plus": 1, "wander": true}, "wander": false},
	# ---------- 小蜘蛛 [待命]：此处每有同名其他单位 → [S]+1 ----------
	"ven-097-166": {"ambush": true, "same_name_bf_bonus": 1},
	# ---------- 伊泽瑞尔：打出时弃 1 张然后抽 2 张；可选额外费减 1 或 [A] ----------
	"ven-sp5-006": {"on_play": [{"op": "discard_draw", "d": 1, "w": 2}],
		"cost_reduce_any": 1},
	# ---------- 巴凯收割者：进攻时可付 [C] → 本回合 [强攻2] ----------
	"ven-009-166": {"attack_pay_assault": {"power": 1, "n": 2}},
	# ---------- 面具之母：被弃置时可付 [1] → 一名友方本回合[S]+2 ----------
	"ven-094-166": {"on_discard_pay_buff": {"energy": 1, "n": 2}},
	# ---------- 黛安娜 [伏击]：你打出法术时 → 本回合[S]+2 ----------
	"ven-183-166": {"vanguard": true, "on_spell_cast_buff_s": 2},
	# ---------- 披尾女族长 [强化][2][C] → 从废牌堆选单位打出（无视费用） ----------
	"ven-104-166": {"empower_cost": {"energy": 2, "power": 1}, "empower_max": 1,
		"on_empowered": {"on_empower_op": [{"op": "trash_play_unit_free", "max_energy": 3}]}},
	# ---------- 旋风剑客：每回合首次移动时 → 一名玩家 [燃烧1] ----------
	"ven-002-166": {"first_move_burn": 1},
	# ---------- 影刃潜伏者：废牌堆每有 1 张同名 → 费用 -2 ----------
	"ven-096-166": {"cost_reduce_same_name_trash": 2},
	# ---------- 莫甘娜 [伏击]：打出时对一名单位造成其已标记伤害的伤害 ----------
	"ven-186-166": {"vanguard": true,
		"on_play": [{"op": "damage_marked"}]},
	# ---------- 德莱文：把你的分数加到我的战力上 ----------
	"ven-172-166": {"might_plus_score": true},
	# ---------- 梅尔 [强化]—弃置一张法术牌 → 放逐战场上不高于3[S]的敌方单位 ----------
	"ven-188-166": {"empower_cost": {"discard_spell": 1}, "empower_max": 1,
		"on_empowered": {"on_empower_op": [{"op": "banish_unit", "max_might": 3}]}},
	# ---------- 暗影刺客：废牌堆有同名 → 以活跃状态进场 ----------
	"ven-013-166": {"active_if_same_name_trash": true},
	# ---------- 观星者：从废牌堆打出的[流转]法术费用 -2（不低于1） ----------
	"ven-098-166": {"flow_discount": 2},
	# ---------- 米娜·捷足：移动到战场时 → 双方各弃 1 / 各抽 1 ----------
	"ven-111-166": {"on_move_bf_discard_or_draw": 1},
	# ---------- 俄洛伊：打出时或得分时打出 1[S] 触手；每控制一名指示物 → [S]+1 ----------
	"ven-182-166": {"token_count_bonus": 1,
		"on_play": [{"op": "spawn_token", "n": 1, "might": 1}],
		"on_conquer_token": true},
	# ---------- 卡洛克斯 [强化][6][C][C] → 对手 [燃烧3] + 从其废牌堆打出单位 ----------
	"ven-114-166": {"empower_cost": {"energy": 6, "power": 2}, "empower_max": 1,
		"on_empowered": {"on_empower_op": [{"op": "burn_opponent", "n": 3}]}},
	# ---------- 巴凯旋沙者 [强化][5] → [已强化][法盾] 和 [强攻2] ----------
	"ven-001-166": {"empower_cost": {"energy": 5, "rune_reduce": 3, "rune_reduce_max": 4},
		"empower_max": 1,
		"on_empowered": {"spell_shield": true, "assault": 2}},
	# ---------- 巴凯遗民：开始阶段若符文少于对手 → 本回合[S]+1 ----------
	"ven-005-166": {"begin_rune_less_buff_s": 1},
	# ---------- 拳拳魄罗 [强化]—弃一张手牌 → [已强化][S]+1 ----------
	"ven-007-166": {"empower_cost": {"discard_hand": 1}, "empower_max": 1,
		"on_empowered": {"might_plus": 1}},
	# ---------- 暗影之魔 [强化][2][C] → [已强化][强攻3] ----------
	"ven-014-166": {"empower_cost": {"energy": 2, "power": 1}, "empower_max": 1,
		"on_empowered": {"assault": 3}},
	# ---------- 影流弟子：移动时可 [燃烧1] → 本回合[S]+1 ----------
	"ven-095-166": {"on_move_burn_buff_s": 1},
	# ---------- 劲风修士：可付 [1] 额外费 → 放逐废牌堆一张 → 一名单位本回合[强攻2] ----------
	"ven-101-166": {"extra_cost": {"energy": 1, "optional": true},
		"on_play_if_paid": [{"op": "banish_trash_assault", "n": 2}]},
	# ---------- 沙丘冲浪者：此处的战斗伤害分配无视[壁垒] ----------
	"ven-004-166": {"ignore_bulwark_here": true},
	# ---------- 暮光狂舞者：进攻时让另一名友方变为活跃 ----------
	"ven-020-166": {"on_attack_ready_ally": true},
	# ---------- 旋风武者 [待命]：翻开时强化此处一个物体，回合末解除 ----------
	"ven-099-166": {"ambush": true, "on_ambush_flip_empower": true},
	# ---------- 枯爪巴凯 [强化] → [已强化][S]+2；[绝念][>] 召出两枚休眠符文 ----------
	"ven-078-166": {"empower_cost": {"energy": 1, "power": 2}, "empower_max": 1,
		"on_empowered": {"might_plus": 2},
		"deathknell": {"require_empowered": true,
			"ops": [{"op": "channel_rune", "n": 2}]}},
	# ---------- 诺克萨斯使节 [强化] → [绝念][>] 打出两名1[S]随从 ----------
	"ven-128-166": {"empower_cost": {"energy": 1, "power": 1}, "empower_max": 1,
		"deathknell": {"require_empowered": true,
			"ops": [{"op": "spawn_token", "n": 2, "might": 1}]}},
}

## ---------- VEN（化神争锋）法术效果表 ----------
##
## VEN 的 41 张法术是这套系列的核心引擎（[反应]/[流转]/增益/伤害）。
## 卡组内 8 张已实装；其余在 VEN 卡池切换后可继续扩。
const VEN_SPELLS := {
	# ---------- 暴怒箴言 [迅捷]：对一名 [G] 敌方单位造成 4 点伤害 ----------
	# 官方原文：「对一名具有翠意（[G]）特性的**敌方**单位造成4点伤害」→ scope=enemy + domain=calm
	# 卡面：「此牌无法被无效化」→ _counter_target_block / _resolve_counter_item 都读 uncounterable。
	"ven-015-166": {"ops": [{"op": "damage", "n": 4, "scope": "enemy", "domain": "calm"}],
		"uncounterable": true},
	# ---------- 不和箴言：将任意数量 [Y]（序理）敌方单位返回手牌（总计战力 ≤5） ----------
	# 必须用 bounce_group：只有该 op 读 domain + max_total_might 并走 _pick_group_by_total_might；
	# 之前误写 bounce（单目标、且完全忽略 domain/max_total_might）→ 效果与卡面不符。
	"ven-107-166": {"ops": [{"op": "bounce_group", "domain": "order", "max_total_might": 5}]},
	# ---------- 极寒脆化：摧毁一件装备；[流转][4][C] ----------
	"ven-003-166": {"flow": {"cost": {"energy": 4, "power": 1}},
		"ops": [{"op": "destroy_gear"}]},
	# ---------- 蚀骨诅咒 [迅捷]：对战场单位 2 伤，废牌堆同名每张 +1 ----------
	"ven-010-166": {"ops": [{"op": "damage", "n": 2, "bf_only": true, "scale_same_name_trash": 1}]},
	# ---------- 奥义！幽步：移动一名不高于3[S]的单位；[流转][4][C] ----------
	"ven-105-166": {"flow": {"cost": {"energy": 4, "power": 1}},
		"ops": [{"op": "move_unit", "max_might": 3, "bf_only": false}]},
	# ---------- 无情打击 [迅捷]：可弃 1 手牌作额外费 → 战场单位 3 伤（付费则 5 伤） ----------
	"ven-008-166": {"ops": [{"op": "damage", "n": 3, "bf_only": true, "extra_discard": 1}]},
	# ---------- 表里杀缭乱：一名单位变活跃 + 本回合[强攻3]；[流转][3][C] ----------
	"ven-012-166": {"flow": {"cost": {"energy": 3, "power": 1}},
		"ops": [{"op": "ready_unit"}, {"op": "assault", "n": 3}]},
}

## ---------- VEN（化神争锋）装备效果表 ----------
##
## 装备在装备区生效（不进战场、不参与战斗）。[强化] 对装备同样成立。
const VEN_GEAR := {
	# 悬摆之刃 [装配][C]：贴附到己方单位（无额外效果，纯粹作为可装配载体）
	"ven-011-166": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 1},
	# 怒火放大器 [强化][6][C]：你的单位获得[S]+1；已强化则 +2
	"ven-018-166": {"empower_cost": {"energy": 6, "power": 1}, "empower_max": 1,
		"aura_might_plus": 1,
		"on_empowered": {"aura_might_plus": 2}},
	# 无尽秘藏：打出时放逐手牌与废牌堆 → [燃烧7]；跳过抽牌阶段
	"ven-022-166": {"on_play": [{"op": "banish_hand_and_trash"}, {"op": "burn", "n": 7,
		"target": "self"}], "skip_draw": true,
		"trash_playable": true, "trash_to_banish": true},
}

## RAD = Riftbound 第五弹「Radiance / 熠耀光彩」，2026-10-23 发售。
## 三个新关键词（官方简中卡面用词 + 繁中规则公告对照）：
##   [部署] Deploy  —— 装备关键词。装备可打到任意战场（敌方占领/友方占领/无主皆可），
##                       留在该战场直到被摧毁；对手据守该战场时该装备被摧毁。
##                       官方规则原文：「具有部署的装备可以打到任何战场……然而，
##                       当对手据守你有部署装备的战场，该装备便被摧毁。」
##   [缴械] Disarm  —— 单位关键词。进攻触发；每次战斗首次进攻时，使所在战场一名敌方单位
##                       本回合 [S]-N（[缴械2] 则 -2）。多来源叠加规则与[强攻]/[坚守]相同：
##                       只触发一次，但数值合并计算。
##   [亮出] Show Off —— 单位/法术关键词。揭示手牌中一张符合条件的卡，或挑选盘面上一个
##                       符合条件的友方对象（卡牌或衍生物）。参照的信息在亮出时锁定，
##                       即使之后该对象战力改变/离场/被弃，参照的仍是原始信息。
##                       注意：牌面朝下的卡牌正面无可参照特性，不能被亮出。
##
## 新衍生物「炸弹」：具有[部署]的装备衍生物。被摧毁时对所在战场一名敌方单位造成 2 点伤害，
## 并摧毁你在该战场的其他「炸弹」。
##
## 覆盖 RAD 卡组内全部卡牌。字段口径见 EFFECTS 说明。
const RAD_EFFECTS := {
	# ---------- 业余爆破狂：打出时 → 一个「炸弹」部署到一处战场 ----------
	"rad-001-167": {"on_play": [{"op": "deploy_bomb", "n": 1}]},
	# ---------- 爆破猿：据守战场时 → 三个「炸弹」部署到同一战场 ----------
	"rad-094-167": {"on_hold_bomb": 3},
	# ---------- 伊芙琳 [缴械]：进攻时此处敌方单位本回合[S]-1；
	#            据守时若此处有正面朝下的卡牌 → 获得 1 分 ----------
	"rad-109-167": {"disarm": 1, "on_hold_facedown_score": true},
	# ---------- 处置专家 [缴械2]：若你没有控制其他单位 → 以活跃状态进场 ----------
	"rad-093-167": {"disarm": 2, "active_if_only_unit": true},
	# ---------- 冥顽构装体 [亮出]一个「机械」：亮出 → 以活跃状态进场 ----------
	"rad-011-167": {"showoff": {"tag": "机械", "kind": "unit"}, "active_if_showoff": true},
	# ---------- 暗巷守护者 [待命][亮出]一张拥有[待命]的卡牌 → [获得][A] ----------
	# 官方原文：当你打出我时，如果你亮出，则[获得]:rb_rune_rainbow:。
	# rainbow rune = 任意领域的「符能」，不含法力（法力是 rb_energy_1）。
	"rad-103-167": {"ambush": true,
		"showoff": {"kw": "待命", "kind": "card"},
		"on_play": [{"op": "showoff_gain", "energy": 0, "power": 1}]},
	# ---------- 征服之旗 [部署]：此处的友方单位具有[强攻] ----------
	"rad-002-167": {"deploy": true, "deploy_aura_assault": true},
	# ---------- 幻梦之根 [部署]：在此处赢得战斗时抽 1 张 ----------
	"rad-024-167": {"deploy": true, "on_win_bf_draw": 1},
	# ---------- 无法拒绝的提议 [迅捷]：摧毁一件装备 → 其控制者打出休眠「金币」 ----------
	"rad-101-167": {"quick": true, "ops": [{"op": "destroy_gear_then_coin"}]},
	# ---------- 战争集结：选择敌方占领战场 → 在该处打出三名 1[S]「随从」指示物 ----------
	"rad-007-167": {"on_play": [{"op": "spawn_enemy_bf_tokens", "n": 3, "might": 1}]},
	# ---------- 过海费 [待命][反应]：打出休眠「金币」；若是你的回合且从面朝下打出 → 三个活跃「金币」 ----------
	"rad-100-167": {"ambush": true,
		"on_play": [{"op": "spawn_coin", "n": 1, "active": false,
			"if_ambush_on_turn": true, "n_ambush": 3}]},
	# ---------- 禁忌秘术：让一名单位变为活跃状态 ----------
	"rad-010-167": {"on_play": [{"op": "ready_unit"}]},
	# ---------- 浅滩海妖 [缴械][游走] ----------
	"rad-097-167": {"disarm": 1, "wander": true},
	# ---------- 海妖之歌 [反应]：移动一名本回合内移动过的敌方单位 ----------
	"rad-098-167": {"reaction": true, "ops": [{"op": "move_moved_enemy"}]},
	# ---------- 海克斯爆破雷区 [迅捷]：摧毁任意数量友方「炸弹」；回合结束时同数量「炸弹」部署到单一战场 ----------
	"rad-142-167": {"quick": true, "ops": [{"op": "bomb_recycle_arm"}]},
	# ---------- 乱殴 [迅捷]：给予一名单位本回合等同于其战力的[强攻] ----------
	"rad-004-167": {"quick": true, "ops": [{"op": "assault_equal_might"}]},
	# ---------- 葬身沙海 [迅捷]：选择 → 对战场单位 4 伤 / 摧毁一件装备 ----------
	"rad-013-167": {"quick": true, "ops": [{"op": "choice_damage_or_gear", "n": 4}]},
	# ---------- 弥留之灵：本回合内有友方单位或装备被摧毁 → 以活跃状态进场 ----------
	"rad-005-167": {"active_if_friendly_destroyed": true},
	# ---------- 战争斥候 [急速]：打出时给予一名单位本回合[S]+2 ----------
	"rad-008-167": {"haste": true, "on_play": [{"op": "buff_unit_s", "n": 2}]},
	# ---------- 巧言说客：打出时选择一名对手 → 你与该玩家各抽 1 张 ----------
	"rad-099-167": {"on_play": [{"op": "both_draw", "n": 1}]},
	# ---------- 鲁莽的发明家 [急速]：变为休眠时 → 二选一（真实浮层） ----------
	"rad-105-167": {"haste": true, "exhaust_choices": [
		{"id": "coin", "label": "打出一个休眠「金币」"},
		{"id": "draw", "label": "支付 [C] 抽一张牌", "cost": {"power": 1}},
	]},
	# ---------- 微光泳者：可额外摧毁一个友方单位或装备；支付后对一名单位造成 2 点伤害 ----------
	"rad-014-167": {"extra_cost": {"destroy_friendly": 1, "optional": true},
		"on_play_if_paid": [{"op": "damage", "n": 2}]},
	# ---------- 璐璐：移动时可让另一名单位基础战力本回合变为 4 ----------
	"rad-110-167": {"on_move_set_base_might": 4},
	# ---------- 勤勉的机械匠：打出时在此处打出一名 3[S]「机器人」指示物 ----------
	"rad-049-167": {"on_play": [{"op": "spawn_token", "n": 1, "might": 3}]},
	# ---------- 临时舞伴 [待命][瞬息]：非你回合打出 → 获得[瞬息] ----------
	"rad-095-167": {"ambush": true, "fleeting_if_enemy_turn": true},
	# ---------- 锐雯：另一名友方单位变为休眠 → 本回合[S]+1；主动：让一名友方单位变为休眠 ----------
	"rad-114a-167": {"on_ally_exhaust_buff_s": 1,
		"unit_t": {"cost": {}, "op": "riven_exhaust_ready", "no_tap": true}},
	# ---------- 艾克：以活跃状态进场；[强攻]；[迅捷][>] 弃 1 手牌付[1][C] → 放逐自己再免费打出到基地 ----------
	"rad-177-167": {"active_entry": true, "assault": 1, "quick": true,
		"unit_skills": [
			{"id": "ekko_recall",
				"label": "弃置一张手牌，支付 [1]+[C]：放逐我，然后将我打出到你的基地（无视费用）",
				"cost": {"energy": 1, "power": 1}, "op": "ekko_recall", "tap": true},
		]},
	# ---------- 阿卡丽 [获得]：每回合首次移动 [获得][1][A]；第二次移动放逐牌堆顶并可打出 ----------
	"rad-015-167": {"on_move_gain_first": {"energy": 1, "power": 1},
		"on_move_banish_top": true},
	# ---------- 无情潜伏者 [T]：[眩晕]一名敌方单位（迁入 unit_t 统一派发） ----------
	"rad-104-167": {"unit_t": {"op": "stun", "n": 1}},
	# ---------- 易位法师：付[C] → 一名友方单位返回手牌；再免费打出一名战力更低的单位 ----------
	"rad-115-167": {"unit_t": {"cost": {"power": 1}, "op": "bounce_ally", "scope": "own"},
		"free_play_below": true},
	# ---------- 厄努克牛群 [待命]：打出时给予一名友方单位本回合[S]+3（勘误 2026-10-16：
	#            不再限定「另一名」，可选择自身）；面朝下打出则回收自己 ----------
	"rad-081-167": {"ambush": true,
		"on_play": [{"op": "buff_unit_s", "n": 3, "scope": "own"}],
		"recycle_if_flipped": true},
	# ---------- 盘踞野猪：可选择以活跃状态进场；若如此则本回合无法移动 ----------
	"rad-026-167": {"active_entry_optional": true, "no_move_if_active": true},
	# ---------- 祸心陌客 [待命]：打出时选择战场；该处≥4 名单位 → 一名敌方单位返回其手牌 ----------
	"rad-107-167": {"ambush": true, "on_play": [{"op": "bounce_if_bf_four"}]},
	# ---------- 守护者之盾 [装配][1]：贴附到己方单位 ----------
	# 守护者之盾：贴附期间宿主 [壁垒]（必须先承担战斗伤害）
	"rad-123-167": {"equip": true, "flexible": true, "equip_cost": {"energy": 1},
		"equipped_might_plus": 1, "equipped_bulwark": true},
	# ---------- 定点爆破 [迅捷]：移动一名友方单位 → 一个「炸弹」部署到一处战场 ----------
	"rad-096-167": {"quick": true, "ops": [{"op": "move_ally_then_bomb"}]},
	# ---------- 恶魔魅影 [待命][游走]：选择友方单位 → 移动到开放战场，或获得本回合[游走] ----------
	"rad-102-167": {"ambush": true, "ops": [{"op": "move_ally_open_bf"}]},
	# ---------- 爆破增幅器 [部署]：打出时可摧毁另一个友方单位或装备以抽 1 张；
	#            此处所有友方[绝念]效果额外触发一次 ----------
	"rad-017-167": {"deploy": true, "extra_deathknell_here": true,
		"on_play": [{"op": "destroy_friendly_then_draw", "n": 1}]},
	# ---------- 自走角子机：在你的开始阶段，双方各展示牌堆顶 1 张；你展示的是最低费则抽取 ----------
	"rad-111-167": {"on_begin_reveal_top": true},
	# ---------- 分裂强袭机：以活跃状态进场；打出时在此处打出活跃 3[S]「机器人」 ----------
	"rad-009-167": {"active_entry": true,
		"on_play": [{"op": "spawn_token", "n": 1, "might": 3, "active": true}]},
	# ---------- [坚守] Defender：防守方（被进攻战场上的单位）本回合 [S]+N ----------
	# （其余 on_play/on_move 效果在各自机制阶段补齐）
	"rad-031-167": {"defender": 3,
		"on_play": [{"op": "optional_move_ally_here_base"}]},
	"rad-077-167": {"active_entry": true, "defender": 3},
	"rad-078-167": {"defender": 3, "bulwark": true,
		"on_move_damage_defender_value": true},
	"rad-083-167": {"defender": 2,
		"on_play": [{"op": "destroy_gear_optional", "max_energy": 4}]},
	"rad-088-167": {"assault": 2, "defender": 2},
	"rad-178-167": {"haste": true, "defender": 2, "on_hold_channel_rune": 1},
	# ---------- [反应]/[迅捷] 时机许可标记（完整 on_play/on_move 效果在各自机制阶段补齐） ----------
	# 反应 = 可在任意时机打出（含对手回合/响应，链任意接，后发先至）；迅捷 = 仅你的回合或法术对决（链头打出）
	"rad-029-167": {"reaction": true},
	"rad-032-167": {"reaction": true},
	"rad-048-167": {"reaction": true},
	"rad-117-167": {"reaction": true},
	"rad-154-167": {"reaction": true},
	"rad-028-167": {"quick": true},
	"rad-056-167": {"quick": true},
	"rad-070-167": {"quick": true},
	"rad-148-167": {"quick": true},
	# ---------- 本档补齐：可编组空壳卡（全部复用既有机制框架，无新系统） ----------
	# 凯隐 [游走]；本回合移动 2 次后免疫伤害（同 OGN ogn-189-298 的 move_immune_after）
	"rad-182-167": {"wander": true, "move_immune_after": 2},
	# 钟塔守护者：打出时 / 据守时 [洞察3]；[绝念][>] 放逐己方牌库顶并可无视费用打出
	"rad-067-167": {"on_play": [{"op": "predict", "n": 3}], "on_hold_predict": 3,
		"deathknell": {"ops": [{"op": "banish_top_play"}]}},
	# 龙犬驯兽师：展示对手牌库顶 → 当作自己的牌免费打出（复用「暴怒冲动」）
	"rad-018-167": {"on_play": [{"op": "opponent_top_play"}]},
	# 提灯亚龙：[法盾] + [T] 强制对手把一名单位移动到我所在战场
	"rad-113-167": {"spell_shield": true,
		"unit_t": {"op": "force_enemy_move", "require_bf": true}},
	# 吉格斯：付[1] [T] 部署炸弹；防守时可摧毁一件友方装备令本回合 [S]+2
	"rad-112a-167": {"unit_t": {"cost": {"energy": 1}, "op": "deploy_bomb", "n": 1},
		"on_defend_gear_buff": 2},
	# 焰烙劫掠者：活跃进场 + 打出时敌方全活跃 + 全局「其他单位活跃进场 / 唤醒阶段不唤醒」
	"rad-019-167": {"active_entry": true, "on_play": [{"op": "global_active_lock"}]},
	# 妮蔻：打出时从 3 名候选传奇中选 1 名加入传奇区域（在场上期间生效，离场恢复）
	"rad-167-167": {"on_play": [{"op": "choose_legend"}]},
}

## ---------- RAD（辉耀群星）法术效果表 ----------
##
## RAD 有 32 张法术；卡组内 9 张已实装。
const RAD_SPELLS := {
	"rad-100-167": {"ambush": true, "ops": [{"op": "spawn_coin", "n": 1,
		"active": false, "if_ambush_on_turn": true, "n_ambush": 3}]},
	"rad-010-167": {"ops": [{"op": "ready_unit"}]},
	"rad-097-167": {"ops": []},
	"rad-098-167": {"ops": [{"op": "move_moved_enemy"}]},
	"rad-142-167": {"ops": [{"op": "bomb_recycle_arm"}]},
	"rad-004-167": {"ops": [{"op": "assault_equal_might"}]},
	"rad-013-167": {"ops": [{"op": "choice_damage_or_gear", "n": 4}]},
	"rad-096-167": {"ops": [{"op": "move_ally_then_bomb"}]},
	"rad-102-167": {"ops": [{"op": "move_ally_open_bf"}]},
	# 震魂怒吼 [迅捷]：[眩晕]一名单位（who=any，任意目标；眩晕使其本回合不造成战斗伤害）
	"rad-028-167": {"quick": true, "ops": [{"op": "stun", "who": "any"}]},
	# 无法拒绝的提议 [迅捷]：摧毁一件装备 → 其控制者打出休眠「金币」
	# （运行时按 Spell 处理；此前只写在 RAD_EFFECTS/RAD_GEAR，apply_on_play 走
	#  spell_of → 空表 → 「法术效果尚未实装」，2026-11-26 新卡组审计发现）。
	"rad-101-167": {"quick": true, "ops": [{"op": "destroy_gear_then_coin"}]},
}

## ---------- RAD（辉耀群星）装备效果表 ----------
##
## RAD 的装备是系列核心：20 张装备里 6 张带 [部署]，可直接打到战场。
const RAD_GEAR := {
	# 征服之旗 [部署]：此处友方单位具有[强攻]
	"rad-002-167": {"deploy": true, "deploy_aura_assault": true},
	# 幻梦之根 [部署]：在此处赢得战斗时抽 1 张
	"rad-024-167": {"deploy": true, "on_win_bf_draw": 1},
	# 无法拒绝的提议 [迅捷][反应]：摧毁一件装备 → 其控制者打出休眠「金币」
	"rad-101-167": {"ops": [{"op": "destroy_gear_then_coin"}]},
	# 战争集结：敌方占领战场 → 三名 1[S]「随从」指示物
	"rad-007-167": {"ops": [{"op": "spawn_enemy_bf_tokens", "n": 3, "might": 1}]},
	# 爆破增幅器 [部署]：此处友方[绝念]额外触发一次
	"rad-017-167": {"deploy": true, "extra_deathknell_here": true,
		"on_play": [{"op": "destroy_friendly_then_draw", "n": 1}]},
	# 自走角子机：开始阶段展示双方牌堆顶
	"rad-111-167": {"on_begin_reveal_top": true},
}

## ---------- SFD（铸魂淬炼 / Set 6）单位效果表 ----------
##
## SFD 主题：装备（[装配]）、[百炼]、[回响]。新增字段：
##   weaponmaster                  [百炼]：打出时可为自身装配你控制的一件装备
##   might_if_power_spent / wander_if_power_spent
##                                 希维尔：本回合支付过 [A][A] → 本回合 [S]+2 与 [游走]
##   assault_per_enemy_here        远古战狂：拥有等同于此处敌方单位数的 [强攻]
##   defend_move_to_bf             忠诚的猎犬：防守战场时移入该战场
##   active_if_hand_le             穿沙角兽：手牌 ≤N 时活跃进场
##   active_if_opponent_controls_bf 薇恩：对手控制任意战场时活跃进场
##   on_move_from_bf_buff_s        猎海小队：从战场移走时本回合 [S]+N
##   on_move_to_bf_pay_move_ally   大力仙灵：移动到战场时可付符能把另一友方移入同战场
##   on_attack_play_gear_free_max  芮尔：进攻时免费打出并装配一件法力 ≤N 的装备
##   on_move_bf_discard            腐化执法官：移动到战场时弃 1 张
##   on_win_combat_draw            赢得战斗时抽 N 张
##   on_spell_target_draw          贾尔：被法术指定时抽 N 张
##   on_conquer_return_hand        薇恩：征服时可付 [1] 返回手牌
##   on_hold_draw                  穿沙角兽：据守时抽 N 张
##   play_only_conquered_bf        栖息的冥龙：只能打到本回合征服过的战场
##   no_move_to_base_aura          牛头人清算者：所有单位不能移动到基地
##   cost_reduce_per_play / cost_floor
##                                 攻城锤：本回合每打出过一张牌费用 -1（不低于 1）
##   cost_reduce_outside_hand      虚空蜢：从手牌以外打出时费用 -2
##   spell_cost_aura               薇古丝：战斗中友方法术 -1/[A]，敌方法术 +1/[A]
##   hero_first_win_score          德莱文：每回合首次赢得战斗 → 1 分
##   hero_death_combat_opp_score   德莱文：战斗中被摧毁 → 对手得 1 分
const SFD_EFFECTS := {
	# ---------- 武装强袭者 [急速][百炼] ----------
	"sfd-002-221": {"haste": true,
		"on_play": [{"op": "weaponmaster"}]},
	# ---------- 希维尔 [急速]：本回合支付过 [A][A] → [S]+2 与 [游走] ----------
	"sfd-143-221": {"haste": true, "might_if_power_spent": 2,
		"wander_if_power_spent": 2, "wander": false},
	"sfd-143a-221": {"haste": true, "might_if_power_spent": 2,
		"wander_if_power_spent": 2, "wander": false},
	# ---------- 远古战狂 [急速]：此处每名敌方单位提供 1 点 [强攻] ----------
	"sfd-131-221": {"haste": true, "assault_per_enemy_here": 1},
	# ---------- 亚索 [游走]：一回合内第三次移动 → 1 分 ----------
	"sfd-235-star-221": {"wander": true, "third_move_score": true},
	"sfd-235-221": {"wander": true, "third_move_score": true},
	# ---------- 忠诚的猎犬：防守战场时可移入该战场 ----------
	"sfd-126-221": {"defend_move_to_bf": true},
	# ---------- 雷恩加尔 [反应][强攻2]：可打到你在进攻的战场 ----------
	"sfd-025-221": {"reaction": true, "assault": 2, "deploy_attacking_bf": true},
	# ---------- 伊泽瑞尔：打出时弃 1 抽 2；可选额外费用 -1 或 [A] ----------
	"sfd-149a-221": {"on_play": [{"op": "discard", "count": 1, "then_draw": 2}],
		"extra_cost_reduce": 1},
	# ---------- 哨兵好手 [百炼] ----------
	"sfd-008-221": {"on_play": [{"op": "weaponmaster"}]},
	# ---------- 腐化执法官：移动到战场弃 1；赢得战斗抽 1 ----------
	"sfd-123-221": {"on_move_bf_discard": 1, "on_win_combat_draw": 1},
	# ---------- 好斗的龙犬：以活跃状态进场 ----------
	"sfd-006-221": {"active_entry": true},
	# ---------- 虚空蜢：从手牌以外打出 → 费用 -2 ----------
	"sfd-010-221": {"cost_reduce_outside_hand": 2},
	# ---------- 薇恩 [强攻3]：对手控制战场则活跃进场；征服时可付 [1] 回手 ----------
	"sfd-223-star-221": {"assault": 3, "active_if_opponent_controls_bf": true,
		"on_conquer_return_hand": 1},
	"sfd-223-221": {"assault": 3, "active_if_opponent_controls_bf": true,
		"on_conquer_return_hand": 1},
	# ---------- 猎海小队：从战场移走 → 本回合 [S]+2 ----------
	"sfd-137-221": {"on_move_from_bf_buff_s": 2},
	# ---------- 大力仙灵：移动到战场时可付 [C] 带走另一名友方 ----------
	"sfd-125-221": {"on_move_to_bf_pay_move_ally": 1},
	# ---------- 芮尔 [壁垒]：进攻时免费打出并装配一件 ≤2 费装备 ----------
	"sfd-024-221": {"bulwark": true, "on_attack_play_gear_free_max": 2},
	# ---------- 栖息的冥龙：只能打到本回合征服过的战场 ----------
	"sfd-015-221": {"play_only_conquered_bf": true},
	# ---------- 牛头人清算者：所有单位无法移动到基地 ----------
	"sfd-014-221": {"no_move_to_base_aura": true},
	# ---------- 贾尔·米达尔达：被法术指定时抽 1 ----------
	"sfd-142-221": {"on_spell_target_draw": 1},
	# ---------- 薇古丝：战斗中友方法术 -1/[A]，敌方法术 +1/[A] ----------
	"sfd-146-221": {"spell_cost_aura": {"ally": -1, "enemy": 1}},
	# ---------- 攻城锤：本回合每打出过一张牌费用 -1（不低于 1） ----------
	"sfd-012-221": {"cost_reduce_per_play": 1, "cost_floor": 1},
	# ---------- 铁甲先锋 [绝念]：两名 3[S]「机器人」到基地 ----------
	"sfd-021-221": {"deathknell": {"ops": [
		{"op": "spawn_token", "n": 2, "might": 3, "token_name": "机器人"}]}},
	# ---------- 炳文大师 [百炼] ----------
	"sfd-127-221": {"on_play": [{"op": "weaponmaster"}]},
	# ---------- 海渊巨兽：另一名友方与一名敌方返回手牌 ----------
	"sfd-132-221": {"on_play": [{"op": "bounce_friendly_then_enemy"}]},
	# ---------- 穿沙角兽：手牌 ≤2 活跃进场；据守时抽 2 ----------
	"sfd-027-221": {"active_if_hand_le": 2, "on_hold_draw": 2},
	# ---------- 德莱文（英雄槽）[法盾] + 战斗胜利/阵亡触发 ----------
	"sfd-148-221": {"spell_shield": true, "hero_first_win_score": true,
		"hero_death_combat_opp_score": true},
}

## ---------- SFD（铸魂淬炼）法术效果表 ----------
##
## [回响]：支付额外费用后重复一次法术效果（见 play_spell 的 echo 参数）。
const SFD_SPELLS := {
	# 预判攻势 [迅捷][回响C]：看顶 2，抽 1，另一张回收
	"sfd-122-221": {"ops": [{"op": "peek_pick", "n": 2}],
		"echo": {"power": 1}},
	# 血性冲刺 [迅捷][回响1]：一名单位本回合 [强攻2]
	"sfd-003-221": {"ops": [{"op": "assault", "n": 2}],
		"echo": {"energy": 1}},
	# 印爆术：摧毁一件装备，其控制者抽 2
	"sfd-005-221": {"ops": [{"op": "destroy_gear_draw2"}]},
	# 紧急召回 [迅捷]：一件装备返回其所属手牌
	"sfd-135-221": {"ops": [{"op": "return_gear_hand"}]},
	# 矢志不退 [反应]：友方战场单位本回合 [S]+2 × 此处敌方单位数
	"sfd-001-221": {"ops": [{"op": "buff_s_per_enemy_here", "n": 2}]},
	# 丛林伏击 [待命]：本回合友方以活跃进场；打出休眠「金币」
	"sfd-004-221": {"ambush": true,
		"ops": [{"op": "mass_active_entry"},
			{"op": "spawn_coin", "n": 1, "active": false}]},
	# 取放自如 [反应]：为一名单位贴附/卸除一件装备；抽 1
	"sfd-011-221": {"ops": [{"op": "attach_or_detach_draw"}]},
	# 透体圣光 [回响2C]：战场单位 2 伤，然后另一名单位 2 伤
	# 卡面第二段只写「另一名单位」→ 不限于战场，基地里的单位也能选（bf_only_first）。
	"sfd-023-221": {"ops": [{"op": "damage", "n": 2, "bf_only": true,
		"bf_only_first": true, "shots": 2, "exclude_prev": true}],
		"echo": {"energy": 2, "power": 1}},
}

## ---------- SFD（铸魂淬炼）装备效果表 ----------
const SFD_GEAR := {
	# 锯齿短匕 [装配][C]：贴附期间宿主 [强攻2]
	"sfd-009-221": {"equip": true, "equip_cost": {"power": 1},
		"equipped_assault": 2},
	# 多兰之戒 [装配][C]
	"sfd-124-221": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 1},
	# 暴怒之印 [T]：[反应] — [获得][C]
	"sfd-222-221": {"add_active": {"power": 1}},
	# 不和之印 [T]：[反应] — [获得][C]
	"sfd-234-221": {"add_active": {"power": 1}},
}

## ---------- UNL（破限 / 第三弹）单位效果表 ----------
##
## UNL 沿用 VEN 的 [狩猎]/[等级]/[伏击] 与 RAD/SFD 的关键词，新增：
##   double_conquer_effect  征服此处时，征服效果额外触发一次
##   on_conquer_buff_ally   征服时给予一名友方单位本回合 [S]+N
##   might_plus_if_xp_turn  本回合获得过经验 → [S]+N
##   wander_if_xp_turn      本回合获得过经验 → 获得 [游走]
##   on_spell_cost_ge_ready 你打出费用 ≥ N 的法术时 → 我变为活跃
##   level_active_entry     [等级 N] 达标时以活跃状态进场
##   level_spell_shield / level_wander  [等级 N] 达标时获得 [法盾]/[游走]
##   on_move_gain_xp        移动时获得经验
##   on_win_combat_draw     赢得战斗时抽牌
##   active_if_any_destroyed 本回合有单位被摧毁 → 以活跃状态进场
##   no_move_to_base_self   我无法移动到基地
##   open_bf_if_enemy_alone / open_bf_ally_if_enemy_alone  敌方落单时可打到该战场
const UNL_EFFECTS := {
	# ---------- 小鲨鱼 [急速][强攻4] ----------
	"unl-006-219": {"haste": true, "assault": 4},
	# ---------- 妮菈 [急速][游走]：当我移动时，获得 1 经验 ----------
	"unl-115-219": {"haste": true, "wander": true, "on_move_gain_xp": 1},
	# ---------- 绯红印记树怪 [急速]：征服效果额外触发一次；征服时友方 [增益] ----------
	"unl-029a-219": {"haste": true, "double_conquer_effect": true,
		"on_conquer_buff_ally": 1},
	# ---------- 狡猾的蝾螈：本回合获得过经验 → [S]+1 与 [游走] ----------
	"unl-108-219": {"might_plus_if_xp_turn": 1, "wander_if_xp_turn": true,
		"wander": false},
	# ---------- 传承者雷芙纳 [游走]：打出 ≥4 费法术后变活跃 ----------
	"unl-005-219": {"wander": true, "on_spell_cost_ge_ready": 4},
	# ---------- 均衡门徒：其他友方总战力 ≥5 → 抽 1 ----------
	"unl-097-219": {"on_play": [{"op": "draw_if_allies_might", "n": 5, "draw": 1}]},
	# ---------- 焰爪 [狩猎2][等级3][>] [S]+1 且以活跃状态进场 ----------
	"unl-016-219": {"hunt": 2, "level": 3, "level_might_plus": 1,
		"level_active_entry": true},
	# ---------- 奈德丽 [伏击]：赢得一场战斗时抽 1 ----------
	"unl-114-219": {"vanguard": true, "on_win_combat_draw": 1},
	# ---------- 阴森药剂师 [伏击]：打出时一名战场上的友方返回手牌 ----------
	"unl-021-219": {"vanguard": true, "on_play": [{"op": "bounce_ally_bf"}]},
	# ---------- 魁梧斗士 [坚守2][壁垒] ----------
	"unl-099-219": {"shield_s": 2, "bulwark": true},
	# ---------- 易 [狩猎2][等级6][>] [法盾] 与 [游走] ----------
	"unl-113a-219": {"hunt": 2, "level": 6, "level_spell_shield": true,
		"level_wander": true, "wander": false},
	# ---------- 布罗梅因领主 [伏击]：打出时此处其他友方本回合 [强攻1] ----------
	"unl-012-219": {"vanguard": true, "on_play": [{"op": "assault_ally_here", "n": 1}]},
	# ---------- 气势逼人的挑战者：移动时可推开此处战力更低的敌方单位 ----------
	"unl-105-219": {"on_move_push_enemy_below": true},
	# ---------- 泽拉斯 [T]：支付 [C] 对一名单位造成 3 点伤害（须在战场） ----------
	"unl-026-219": {"unit_t": {"cost": {"power": 1}, "op": "damage", "n": 3,
		"require_bf": true}},
	# ---------- 卡特琳娜：正面朝下放置/翻开的联动 ----------
	"unl-023-219": {"on_ambush_set_ready": true, "on_ambush_flip_damage": 2},
	# ---------- 贪食魔沼蛙 [狩猎3] ----------
	"unl-100-219": {"hunt": 3},
	# ---------- 竞技场理事：以活跃状态进场；[T] 一名单位本回合 [S]+3 ----------
	"unl-001-219": {"active_entry": true,
		"unit_t": {"cost": {}, "op": "buff_s", "n": 3}},
	# ---------- 雪人斗士：征服时若过量伤害 ≥3 → 两个休眠「金币」 ----------
	"unl-018-219": {"on_conquer_overkill_coins": {"min": 3, "n": 2}},
	# ---------- 恐怖蛛怪 [狩猎2]：敌方落单时可打到该战场（并允许友方如此做） ----------
	"unl-117-219": {"hunt": 2, "open_bf_if_enemy_alone": true,
		"open_bf_ally_if_enemy_alone": true},
	# ---------- 巨神峰先知 [等级11][>] [S]+4 ----------
	"unl-098-219": {"level": 11, "level_might_plus": 4},
	# ---------- 莽林巨象 [强攻1]：本回合有单位被摧毁 → 以活跃状态进场 ----------
	"unl-008-219": {"assault": 1, "active_if_any_destroyed": true},
	# ---------- 温驯的宝石龙：打出我或其他「龙」时，唤醒至多两枚符文 ----------
	"unl-104-219": {"dragon_play_ready_runes": 2, "tags": ["龙"]},
	# ---------- 坚定的哨兵：我无法移动到基地 ----------
	"unl-111-219": {"no_move_to_base_self": true},
	# ---------- 伊焚娜 [伏击][强攻2] ----------
	"unl-002-219": {"vanguard": true, "assault": 2},
	# ---------- 鲛人滋事者 [待命]：打出到战场时对此处一名敌方单位造成 2 伤 ----------
	"unl-003-219": {"ambush": true, "on_play_bf_damage_enemy": 2},
	# ---------- 德玛西亚使节：打出时获得 1 经验 ----------
	"unl-092-219": {"on_play": [{"op": "gain_xp", "n": 1}]},
	# ---------- 龙魂贤者 [反应][T]：[获得][1] ----------
	"unl-093-219": {"reaction": true,
		"unit_t": {"cost": {}, "op": "gain_resource", "energy": 1}},
	# ---------- 晶手猎人 [狩猎1][等级6][>] [S]+1 ----------
	"unl-094-219": {"hunt": 1, "level": 6, "level_might_plus": 1},
	# ---------- 雷恩加尔（英雄槽）：[伏击]，可落到有敌方单位的战场，即使该处没有己方单位
	# （卡面没有 [狩猎]/[强攻]；此前误挂 hunt 2 + assault_if_enemy_alone 2，2026-11-23 移除） ----------
	"unl-120a-219": {"vanguard": true, "vanguard_enemy_bf": true},
}

## ---------- UNL（破限）法术效果表 ----------
const UNL_SPELLS := {
	# ---------- 强能冲拳 [迅捷]：一名单位本回合 [强攻2] 与 [游走] ----------
	"unl-010-219": {"quick": true, "ops": [{"op": "assault_wander", "n": 2}]},
	# ---------- 渊海狩咒 [迅捷]：2 伤；若你控制正面朝下的牌则改为 4 伤 ----------
	"unl-014-219": {"quick": true,
		"ops": [{"op": "damage", "n": 2, "bf_only": true, "face_down_bonus": 2}]},
	# ---------- 击退 [反应]：无效化一个以该友方单位为目标敌方法术 ----------
	# 反制规则见 COUNTER_SPELLS / _open_counter_window。
	"unl-106-219": {"reaction": true},
	# ---------- 夜阑谣 [反应]：无效化一个法术；其控制者本回合无法再打出法术 ----------
	"unl-190-219": {"reaction": true},
	# ---------- 羽毛旋风 [反应]：二选一 — 无效化一个法术 / 打出四名战鹰 ----------
	"unl-044-219": {"reaction": true,
		# 二选一：无效化一个法术 / 改为打出四名 1[S] 战鹰（[法盾]）。
		# 反制分支由 COUNTER_SPELLS 接管，不会执行这里的 ops。
		"ops": [{"op": "spawn_token", "n": 4, "might": 1,
			"token_name": "战鹰", "kw": {"spell_shield": true}}]},
	# ---------- 遗弃 [反应]：无效化一个法术；将其返回手牌，然后 [洞察1] ----------
	"unl-131-219": {"reaction": true},
	# ---------- 惩戒 [迅捷]：3 伤；若目标本回合被摧毁则改为放逐 ----------
	"unl-007-219": {"quick": true,
		"ops": [{"op": "damage", "n": 3, "bf_only": true, "banish_on_kill": true}]},
	# ---------- 大幕渐起 [回响2]：让一名单位变为活跃 ----------
	"unl-009-219": {"echo": {"energy": 2}, "ops": [{"op": "ready_unit"}]},
	# ---------- 莲花陷阱 [待命][反应]：本回合该单位受到的伤害翻倍 ----------
	# [待命] 法术的正面朝下流程尚未接入法术槽，先以 [反应] 法术结算翻倍效果。
	"unl-013-219": {"ambush": true, "reaction": true, "ops": [{"op": "damage_double"}]},
	# ---------- 曼舞手雷：对一名单位造成 2 点伤害；其控制者可付 [A] 再次打出此法术 ----------
	# [精确] 官方原文：「对一名单位造成2点伤害。其控制者可以选择支付[A]，以此再次打出此法术。
	#        若如此做，则此法术在本回合内每造成过一次伤害，便额外造成1点伤害。」
	#   · 决定方 = 被伤害单位的控制者（可能是对手），费用也由其支付。
	#   · 重复执行（Core Rules 820.3.a：整张牌只算施放一次），目标由支付方重新指定。
	#   · 每次重复执行的伤害 = 2 + 「此法术本回合已造成伤害次数」（逐次 +1）。
	"unl-020-219": {"ops": [{"op": "damage", "n": 2,
		"repeat_by_target_controller": true, "repeat_cost": {"power_any": 1}}]},
	# ---------- 视死如归 [迅捷]：友方 [S]+3；本回合赢得战斗时获得 2 经验 ----------
	"unl-095-219": {"quick": true, "ops": [{"op": "buff_s_xp_win", "n": 3, "xp": 2}]},
}

## ---------- UNL（破限）装备效果表 ----------
const UNL_GEAR := {
	# 猩红玫瑰：打单位时可付 [1] 得 1 经验；[T] 消耗 3 经验唤醒一名单位
	"unl-109-219": {"on_play_unit_pay_xp": {"cost": {"energy": 1}, "xp": 1},
		"gear_t": {"xp": 3, "op": "ready_unit"}},
	# 魔法鲜豆：法术对决期间打出单位 → 休眠此装备抽 1（原型无对决，保留提示）
	"unl-011-219": {"spell_duel_unit_draw": 1},
	# 猎人的宽刃刀 [装配][C]
	"unl-096-219": {"equip": true, "equip_cost": {"power": 1},
		"equipped_might_plus": 2},
}

## ---------- 效果表查找用的表索引（EffectTable.gd） ----------
## 键名与 EffectTable 里的取值一一对应；顺序数组复刻原 all_kw_of 的覆盖顺序。
const EFFECT_TABLES := {
	"UNL_EFFECTS": UNL_EFFECTS, "UNL_GEAR": UNL_GEAR, "UNL_SPELLS": UNL_SPELLS,
	"SFD_EFFECTS": SFD_EFFECTS, "SFD_GEAR": SFD_GEAR, "SFD_SPELLS": SFD_SPELLS,
	"RAD_EFFECTS": RAD_EFFECTS, "RAD_GEAR": RAD_GEAR, "RAD_SPELLS": RAD_SPELLS,
	"VEN_EFFECTS": VEN_EFFECTS, "VEN_GEAR": VEN_GEAR, "VEN_SPELLS": VEN_SPELLS,
	"EFFECTS": EFFECTS, "SPELLS": SPELLS,
	"RAD_ALL": RAD_EXT.ALL, "EXTRA_ALL": EXTRA.ALL,
}

const EFFECT_TABLE_ORDER := [
	UNL_EFFECTS, UNL_GEAR, UNL_SPELLS,
	SFD_EFFECTS, SFD_GEAR, SFD_SPELLS,
	RAD_EFFECTS, RAD_GEAR, RAD_SPELLS,
	VEN_EFFECTS, VEN_GEAR, VEN_SPELLS,
	EFFECTS, SPELLS, RAD_EXT.ALL, EXTRA.ALL,
]

## ---------- 反制法术（[反应] 无效化） ----------
## 原型采用「单层反应窗口」：法术被宣布并支付后、效果结算前，
## 对手可以用下列 [反应] 牌将其无效化。法术链更深层暂不展开。
##   need_target_friendly_bf  仅能反制「以我方战场单位为目标」的敌方牌（击退）
##   max_energy / max_power   仅能反制不高于该费用的法术（蔑视）
##   ban_caster_spells        反制后，原施法者本回合不能再打出法术（夜阑谣）
##   return_to_hand           被反制的法术返回其所属手牌而非废牌堆（遗弃）
##   insight                  反制后执行 [洞察N]（遗弃）
##   avoid_cost               原施法者可支付该费用以避免被反制（强买强卖）
##   buff_responder_unit_by_energy  反制后让响应者最强单位获得等同原法术法力的 [S]（心眼刀）
const COUNTER_SPELLS := {
	"unl-106-219": {"need_target_friendly_bf": true},
	"ogn-045-298": {"max_energy": 4, "max_power": 1},
	"unl-190-219": {"ban_caster_spells": true},
	"unl-044-219": {},
	"unl-131-219": {"return_to_hand": true, "insight": 1},
	# SFD：极速反制 / 强买强卖 / 劳伦特心眼刀
	"sfd-045-221": {"need_target_friendly_bf": true},
	"sfd-136-221": {"avoid_cost": {"energy": 2}},
	"sfd-206-221": {"buff_responder_unit_by_energy": true},
	# OGN 风之障壁：无效化一个法术
	"ogn-064-298": {},
	# OGN 倒转神通：获得法术控制权，并为它指定新的目标（精准实现）
	"ogn-080-298": {"steal_spell": true},
	# VEN 灵魂折镜：法力费用 ≤4；可支付 [A] 获得控制权并重新选择目标，否则无效化。
	# 梅尔 FAQ 24：梅尔只阻止「无效化」，不阻止已支付 [A] 的控制权变更。
	"ven-152-166": {"steal_spell": true, "steal_spell_power": 1, "max_energy": 4},
	# VEN 崩解之沙：对手本回合确认过另一张法术后，才能无效化一个法术（FAQ 31）。
	"ven-039-166": {"require_opp_other_spell": true},
	# 缄默术：无效化一个符能费用不低于 [A][A] 的法术
	"rad-041-167": {"min_power": 2},
}

## 会被「击退」视为「以单位为目标」的 op
const COUNTER_UNIT_TARGET_OPS := [
	"damage", "damage_marked", "banish_unit", "destroy_unit",
	"bounce", "move_base", "move_unit", "steal", "fleeting",
	"debuff_s", "stun_s", "swap",
]

## 法术指向装备时，上链前先真实选择目标（链项记录 target_gear_uid）。
const SPELL_GEAR_PRECHAIN_OPS := [
	"gear_fleeting", "destroy_gear", "destroy_gear_then_coin",
	"destroy_gear_draw2", "return_gear_hand",
]
