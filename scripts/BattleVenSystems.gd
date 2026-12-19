extends RefCounted
## BattleVenSystems（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func tag_display(sim: Variant, t: String) -> String:
	return sim.BATTLE_KEYWORDS.tag_display(sim, t)
## 单位是否具有某属性标签（卡面 tags + 打出时获得的额外标签）


static func _unit_has_tag(sim: Variant, u: Dictionary, tag: String) -> bool:
	return sim.BATTLE_KEYWORDS._unit_has_tag(sim, u, tag)
## 艾翁：我方有艾翁，且我方全部单位的属性标签合计覆盖鸟类/猫科/犬形/魄罗


static func _has_ivern_all_tags(sim: Variant, s: int) -> bool:
	return sim.BATTLE_KEYWORDS._has_ivern_all_tags(sim, s)


static func card_types(sim: Variant, c: Dictionary) -> Array:
	return sim.BATTLE_KEYWORDS.card_types(sim, c)
## 该卡的「主类型」：决定打出后的结算路径。
## 官方规则里 Battlefield 不进抽牌堆、Rune 走独立牌堆，都不进主牌堆手牌。


static func primary_type(sim: Variant, c: Dictionary) -> String:
	return sim.BATTLE_KEYWORDS.primary_type(sim, c)
## 战斗用的「战力」：法术/装备没有战力值


static func is_combatant(sim: Variant, c: Dictionary) -> bool:
	return sim.BATTLE_KEYWORDS.is_combatant(sim, c)
## 新区域（VEN）：
##   gear     装备区：已打出的装备牌（含未装配与已装配的）
##   banished 放逐区：被「流转」打出后放逐的牌
##   xp       经验值（[狩猎]/[等级]）：每位玩家独立
##   empowered 强化计数：单位/装备/传奇各自记「已强化」次数


static func _gear_is_flexible(sim: Variant, s: int, cid: String) -> bool:
	return sim.BATTLE_KEYWORDS._gear_is_flexible(sim, s, cid)
## 场上所有装备（含已装配到单位上的）：用于全局查询


static func all_gear(sim: Variant, s: int) -> Array:
	return sim.BATTLE_KEYWORDS.all_gear(sim, s)
## 查某单位身上装配的装备


static func gear_of_unit(sim: Variant, uid: int) -> Array:
	return sim.BATTLE_KEYWORDS.gear_of_unit(sim, uid)
## 「单位装备」：官方类型 "Unit Gear" —— 既是单位也是装备（规则 149 / 152）。
## 本地卡表把类型归一成 Unit，这里显式标注，供装备计数等「按装备看」的判定使用。
## 落位/移动/战斗仍按单位走（例如不能被魅惑妖术放进对方基地）。


static func is_unit_gear(sim: Variant, cid: String) -> bool:
	return sim.BATTLE_KEYWORDS.is_unit_gear(sim, cid)
## 装备主动技产出的符能颜色：「印」装备（专注/暴怒/力量/洞察/团结/不和之印）
## 卡面写 [C]——自己的领域。其余卡（如蜜糖果实 [A]）返回 ""，由 add_resource 记 any。
## 注意不能直接读 power_domain：CardDB 给每张卡的 power_domain 都填了第一个领域，
## 连没有符能费用的 [A] 卡也会被误判成有颜色。


static func power_domain_for_card(sim: Variant, cid: String) -> String:
	return sim.BATTLE_KEYWORDS.power_domain_for_card(sim, cid)
## 统计某方控制的装备数量（[百炼] 锐雯用；广场守卫减费也用）。
## 单位装备在场时同样算一件装备（规则 149：单位装备是装备）。


static func gear_count(sim: Variant, s: int) -> int:
	return sim.BATTLE_KEYWORDS.gear_count(sim, s)
## 统计某方控制的「其他」装备：排除指定单位自身（单位装备的「其他装备」条件用）。


static func gear_count_other(sim: Variant, s: int, exclude_uid: int) -> int:
	return sim.BATTLE_KEYWORDS.gear_count_other(sim, s, exclude_uid)
## [强化] 状态：返回某卡的强化次数（0 = 未强化）


static func empowered_count(sim: Variant, cid: String, uid: int = -1) -> int:
	return sim.BATTLE_KEYWORDS.empowered_count(sim, cid, uid)
## 玩家的经验值


static func xp_of(sim: Variant, s: int) -> int:
	return sim.BATTLE_KEYWORDS.xp_of(sim, s)
## [等级] N：经验值 ≥ N 时生效


static func level_ok(sim: Variant, s: int, n: int) -> bool:
	return sim.BATTLE_KEYWORDS.level_ok(sim, s, n)
## 授予经验值（[狩猎]）


static func gain_xp(sim: Variant, s: int, n: int) -> void:
	return sim.BATTLE_KEYWORDS.gain_xp(sim, s, n)
## 弃置一张牌进废牌堆（法术结算后、法术被弃时统一走这里）
## 无尽秘藏：只要它在你的场上，你的牌从非主牌堆位置进入废牌堆时改为放逐；
## 并且你可以在主阶段从废牌堆打出牌。


static func _ven022_active(sim: Variant, s: int) -> bool:
	return sim.BATTLE_KEYWORDS._ven022_active(sim, s)
## 无尽秘藏：是否允许从废牌堆打出牌（与「进废牌堆改放逐」分开判定）。


static func _ven022_playable(sim: Variant, s: int) -> bool:
	return sim.BATTLE_KEYWORDS._ven022_playable(sim, s)
## 把一张牌放入 s 的废牌堆；无尽秘藏生效时改为放逐。


static func _trash_add(sim: Variant, s: int, cid: String, at_top: bool = false) -> void:
	return sim.BATTLE_KEYWORDS._trash_add(sim, s, cid, at_top)


static func to_trash(sim: Variant, s: int, cid: String) -> void:
	return sim.BATTLE_KEYWORDS.to_trash(sim, s, cid)
## 放逐一张牌（[流转] 打出后 / UNL 第 13 批的具名放逐）


static func to_banish(sim: Variant, s: int, cid: String, reason: String = "") -> void:
	return sim.BATTLE_KEYWORDS.to_banish(sim, s, cid, reason)
## 符刃铁砧自己放逐、当前可支付费用打出的牌（按玩家 + 来源铁砧过滤）。
## gu < 0 = 不限定来源（铁砧已离场时走快捷入口）。


static func anvil_cards_for(sim: Variant, s: int, gu: int = -1) -> Array:
	return sim.BATTLE_KEYWORDS.anvil_cards_for(sim, s, gu)
## 找到指定铁砧放逐的某张牌（gu < 0 = 任意来源）；返回 anvil_entries 下标。


static func _anvil_entry_index(sim: Variant, s: int, cid: String, gu: int = -1) -> int:
	return sim.BATTLE_KEYWORDS._anvil_entry_index(sim, s, cid, gu)
## 符刃铁砧：放逐牌库顶，并记录「直到你的下一个结束阶段开始前可支付费用打出」。
## 放逐区不共通：记录来源铁砧 anvil_uid，只有它放逐的牌才能由它打出。
## 时机口径（官方 FAQ）：
##   · 自己回合（结束阶段前）触发 → 许可到【本回合】结束阶段开始前为止；
##   · 对手回合触发 → 许可到【下一个自己回合】结束阶段开始前；
##   · 自己回合的结束阶段里触发 → 本回合结束阶段已经开始，顺延到【下一个自己回合】。


static func anvil_banish_top(sim: Variant, s: int, cid: String, anvil_uid: int = -1) -> void:
	return sim.BATTLE_KEYWORDS.anvil_banish_top(sim, s, cid, anvil_uid)
## 装备「离场」结算：返回手牌 / 洗回牌堆 / 被放逐时，按卡面触发离场效果。
## 被摧毁走 deathknell（[绝念]），不要在这里重复。


static func _on_gear_leave_field(sim: Variant, s: int, cid: String, anvil_uid: int = -1) -> void:
	return sim.BATTLE_KEYWORDS._on_gear_leave_field(sim, s, cid, anvil_uid)
## 从符刃铁砧放逐区支付费用打出一张牌。


static func play_anvil_card(sim: Variant, s: int, cid: String, anvil_uid: int = -1) -> bool:
	return sim.BATTLE_KEYWORDS.play_anvil_card(sim, s, cid, anvil_uid)
## 生成符刃铁砧「是否打出它放逐的牌」选择浮层。
## gu >= 0 表示由点击场上的铁砧打开：只列这张铁砧自己放逐的牌，
## 同一浮层里再给一条「发动 [T]」；铁砧已离场时 gu < 0，列出该玩家名下
## 所有仍有效的铁砧放逐牌（由快捷按钮兜底）。


static func open_anvil_choice(sim: Variant, s: int, gu: int = -1) -> bool:
	return sim.BATTLE_KEYWORDS.open_anvil_choice(sim, s, gu)
## 无尽秘藏：当前可以从废牌堆打出的牌（单位/装备/法术，费用付得起）。


static func trash_playable_cards(sim: Variant, s: int) -> Array:
	return sim.BATTLE_KEYWORDS.trash_playable_cards(sim, s)
## 无尽秘藏：打开「从废牌堆打出一张牌」的浮层。


static func open_trash_play_choice(sim: Variant, s: int) -> bool:
	return sim.BATTLE_KEYWORDS.open_trash_play_choice(sim, s)
## 无尽秘藏：按卡面费用从废牌堆正常打出一张牌。


static func play_card_from_trash(sim: Variant, s: int, cid: String) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty() or not (sim.ps[s]["trash"] as Array).has(cid):
		return false
	var ty: Variant = sim.primary_type(c)
	var mode = "spell"
	if ty == sim.CT_UNIT:
		mode = "unit"
	elif ty == sim.CT_GEAR:
		mode = "gear"
	var cost = {"energy": int(c.get("energy", 0)),
		"power": int(c.get("power", 0)),
		"domain": String(c.get("power_domain", ""))}
	return sim.play_from_trash_generic(s, cid, cost, mode)


## 具名放逐区：取列表（不存在时惰性建表）


static func exile_pocket(sim: Variant, s: int, key: String) -> Array:
	var d: Dictionary = sim.exile_pockets[s]
	if not d.has(key):
		d[key] = []
	return d[key] as Array


## 具名放逐：同时进全局放逐区与指定口袋


static func exile_to_pocket(sim: Variant, s: int, key: String, cid: String, reason: String = "") -> void:
	(sim.exile_pocket(s, key) as Array).append(cid)
	sim.to_banish(s, cid, reason if reason != "" else "以此方式放逐，可由指定效果取回")


## 从具名放逐区取回一张（打出/归还）：两个区域同步移除


static func take_from_pocket(sim: Variant, s: int, key: String, cid: String) -> void:
	var arr: Array = sim.exile_pocket(s, key)
	var at = arr.rfind(cid)
	if at >= 0:
		arr.remove_at(at)
	var ba: Array = sim.banished[s]
	var bt = ba.rfind(cid)
	if bt >= 0:
		ba.remove_at(bt)


## 倾颓宫殿：开始阶段开始时「恰好 4 手牌 + 4 名战场单位」→ 立即赢得对局


static func _instant_win_gear_ready(sim: Variant, s: int) -> bool:
	if sim.winner != -1:
		return false
	var has = false
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("instant_win_if_4_4", false)):
			has = true
			break
	if not has:
		return false
	var hand_n: int = (sim.ps[s]["hand"] as Array).size()
	var bf_n = 0
	for u in sim.units:
		if int(u["side"]) == s and sim.bf_of(int(u["col"]), int(u["row"])) >= 0:
			bf_n += 1
	if hand_n != 4 or bf_n != 4:
		return false
	sim.winner = s
	sim.log_line("🏆 %s「倾颓宫殿」开局条件达成（4 张手牌 + 4 名战场单位）→ 立即赢得对局" % [
		sim.side_name(s)], "gold")
	sim.finished.emit(sim.winner)
	return true




static func deckai_profile(sim: Variant, s: int) -> String:
	if s < 0 or s > 1:
		return ""
	if not bool(sim._deckai_prof_cached[s]):
		sim._deckai_prof_cache[s] = sim.DeckAI.profile_for_uncached(sim, s)
		sim._deckai_prof_cached[s] = true
	return String(sim._deckai_prof_cache[s])

## 某一侧实际使用的 AI 强度：有按侧覆盖就用覆盖值。


static func ai_strength_for(sim: Variant, s: int) -> String:
	if s >= 0 and s < sim.ai_strength_side.size() and String(sim.ai_strength_side[s]) != "":
		return String(sim.ai_strength_side[s])
	return sim.ai_strength

## 启发式版本（2026-11-26 起）：
##   v1 = 旧口径（战力总和差），normal/easy 训练数据管线与现役锚点仍走它；
##   v2 = 强化口径（真实伤害分配预测 + 交换估值），只由显式 `heur2` 档启用。
## A/B：`--strength0=heur2 --strength1=normal`，验收通过后再把默认档位切到 v2。


static func _heur_v(sim: Variant, s: int) -> int:
	return sim.BATTLE_HEURISTICS._heur_v(sim, s)
