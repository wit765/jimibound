extends RefCounted
## BattleMovement（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func unit_wander_ok(sim: Variant, u: Dictionary) -> bool:
	# 用 kw_of 而不是 eff_of：[已强化] / [等级] / 赠予关键词等分支授予的 [游走] 都在这里。
	var ueff: Dictionary = sim.kw_of(u)
	var cdata: Dictionary = u.get("card", {})
	var wander = bool(ueff.get("wander", cdata.get("wander", false))) \
		or bool(u.get("wander_s", false)) or bool(u.get("wander_perm", false))
	# 轻灵之靴：装配期间让宿主获得 [游走]（卡面数据表没有该关键词，按实战口径补）。
	if not wander:
		for g in (sim.gear[int(u["side"])] as Array):
			if int((g as Dictionary).get("host_uid", -1)) == int(u["uid"]) and bool(sim.gear_eff_of(g).get("equipped_wander", false)):
				wander = true
				break
	# 舒瑞娅的安魂曲：贴附期间，你在此处的单位获得 [游走]。
	if not wander:
		var aura_bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
		if aura_bf >= 0:
			for g_aw in (sim.gear[int(u["side"])] as Array):
				if not bool(sim.gear_eff_of(g_aw).get("equipped_aura_wander_here", false)):
					continue
				var g_host: Variant = sim.unit_by_id(int((g_aw as Dictionary).get("host_uid", -1)))
				if g_host.is_empty():
					continue
				if sim.bf_of(int(g_host["col"]), int(g_host["row"])) == aura_bf:
					wander = true
					break
	if not wander and sim._has_aura_tag_kw(u, "wander"):
		wander = true
	if ueff.get("wander_if_discarded", false) \
			and int(sim.discarded_this_turn[int(u["side"])]) > 0:
		wander = true
	if int(ueff.get("wander_if_power_spent", 0)) > 0 \
			and int(sim.power_spent_this_turn[int(u["side"])]) >= int(ueff.get("wander_if_power_spent", 0)):
		wander = true
	if bool(ueff.get("wander_if_xp_turn", false)) and int(sim.xp_gained_turn[int(u["side"])]) > 0:
		wander = true
	if bool(ueff.get("wander_if_gain", false)) and int(u.get("gain", 0)) > 0:
		wander = true
	# 菲奥娜：[强力]（战力 ≥5）时获得 [游走]/[法盾]/[坚守]
	if bool(ueff.get("wander_if_mighty", false)) and sim._eff_might(u) >= 5:
		wander = true
	if bool(ueff.get("level_wander", false)) and sim.unit_level_ok(u):
		wander = true
	# 疾风山丘：此处的单位获得 [游走]。
	var wbf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if wbf >= 0 and sim.bf_id(wbf) == "ogn-297-298":
		wander = true
	# 便携传送门（[部署] 装备）：此处的友方单位具有 [游走]
	if not wander and wbf >= 0 \
			and sim.deployed_gear_sum(int(u["side"]), wbf, "wander") > 0:
		wander = true
	return wander


## 该单位本回合是否被禁止移动（薇古丝「冷眼旁观」/ 其他「本回合无法移动」效果）。
## 换位等效果移动也受此限制：不能移动的一侧不参与交换。


static func unit_move_locked(sim: Variant, u: Dictionary) -> bool:
	return int(u.get("move_locked_turn", -1)) == sim.turn \
		or int(u.get("no_move_turn", -1)) == sim.turn


## 该单位当前可移动到的「位置」列表：[{"loc": "base"/"bf0".."bf2", "bf": -1..2}]
## effect_move = true：法术/技能/能力的「移动」（规则 355.4.a）——
##   有效位置 = 单位当前位置以外、其可以合法存在的位置。[游走] 只会影响标准移动
##   （144.4.c / 810.1.b），效果移动不要求它，也不要求单位处于活跃状态。
## 标准移动（非效果移动）在下列待决未清空前不可发起：
## 法术对决 / 待发生战斗 / 开战触发 / 战斗伤害分配。
## 这些时序里玩家只能响应或让过；允许移动会把「进入战场」事件塞进半途状态，
## 导致空战场的征服与卡莎等「当我征服」触发丢失（战报 battle_20261209_104215）。
## 效果移动走 force=true / effect_move=true，不受此限。


static func _standard_move_block_reason(sim: Variant) -> String:
	if not sim.pending_damage.is_empty():
		return "先完成战斗伤害分配"
	if not sim.pending_combat_showdown.is_empty():
		return "先完成当前法术对决（打出 [迅捷]/[反应] 或让过）"
	if not sim.pending_attack.is_empty():
		return "先完成当前开战结算"
	if not sim.pending_battles.is_empty():
		return "先完成待发生的战斗"
	# 结算链 / 响应窗未收口时也只能响应或让过，不能发起标准移动。
	if not sim.pending_counter.is_empty() or not sim.spell_chain.is_empty():
		return "先完成当前结算链（响应或让过）"
	return ""




static func reachable_locs(sim: Variant, uid: int, ignore_exhausted: bool = false,
		effect_move: bool = false) -> Array:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return []
	if not ignore_exhausted and not effect_move \
			and sim._standard_move_block_reason() != "":
		return []
	var us = int(u["side"])
	# 已横置 → 无合法移动（费用=横置，休眠单位不能行动）。
	# 效果移动（如「驭风而行」）不受此限制：ignore_exhausted = true。
	if bool(u["exhausted"]) and not ignore_exhausted:
		return []
	# UNL 薇古丝：本回合被其眩晕的单位无法移动；其他「本回合无法移动」同理
	if sim.unit_move_locked(u):
		return []
	var cid = String(u["cid"])
	var ueff: Dictionary = sim.eff_of(cid)
	var no_base: Variant = sim._no_move_to_base() or bool(ueff.get("no_move_to_base_self", false))
	var from_loc: Variant = sim.loc_of(u)
	var cur_bf: Variant = sim.loc_bf(from_loc)
	# 卑鄙之喉的巢穴：单位无法从此处移动到基地。
	if cur_bf >= 0 and sim.bf_id(cur_bf) == "ogn-295-298":
		no_base = true
	var out: Array = []
	var n_bf: Variant = 3 if sim.pit_active else 2
	if cur_bf < 0:
		# 基地 → 各战场
		for bf in range(n_bf):
			out.append({"loc": "bf%d" % bf, "bf": bf})
	else:
		# 战场 → 己方基地
		if not no_base:
			out.append({"loc": sim.LOC_BASE, "bf": -1})
		# 战场 → 另一处战场：标准移动需要 [游走]（144.4.c / 810）；
		# 效果移动（355.4.a）不受此限，可以战场 → 任意其他战场。
		if effect_move or sim.unit_wander_ok(u):
			for bf in range(n_bf):
				if bf != cur_bf:
					out.append({"loc": "bf%d" % bf, "bf": bf})
	return out


## 效果移动的合法落点（规则 355.4.a）。「移动一名单位」类法术/技能共用：
## 与标准移动不同，不要求 [游走]，也不要求单位未横置；仍保留
## 「本回合无法移动」「无法移动到基地」「卑鄙之喉的巢穴」等位置限制。


static func effect_move_locs(sim: Variant, uid: int) -> Array:
	return sim.reachable_locs(uid, true, true)


## 兼容包装：把位置列表展开成「代表格」，供 UI 高亮 / AI 决策 / 旧回归使用。
## 规则判定请直接走 reachable_locs（位置制）。
##   base → 部署行首列；bf0/bf1 → 该战场首格；bf2 → 中缝格。


static func reachable(sim: Variant, uid: int, ignore_exhausted: bool = false,
		effect_move: bool = false) -> Array:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return []
	var us = int(u["side"])
	var out = []
	for p in sim.reachable_locs(uid, ignore_exhausted, effect_move):
		var loc = String(p["loc"])
		var enemy = false
		if loc != sim.LOC_BASE:
			enemy = not sim.units_in_bf(1 - us, sim.loc_bf(loc)).is_empty()
		if loc == sim.LOC_BASE:
			out.append({"c": sim._first_deploy_col(us), "r": sim.DEPLOY[us],
				"warp": false, "attack": false, "loc": loc})
		else:
			var bf: Variant = sim.loc_bf(loc)
			var c: Variant = sim.RIFT if bf == 2 else sim._first_bf_col(bf)
			out.append({"c": c, "r": sim.BF_ROW, "warp": bf != sim.loc_bf(sim.loc_of(u)),
				"attack": enemy, "loc": loc})
	return out


## 效果移动的合法落点（展开成代表格），见 effect_move_locs。


static func effect_move_cells(sim: Variant, uid: int) -> Array:
	return sim.reachable(uid, true, true)


## 兼容入口：旧签名 (c, r) 由坐标解析成位置后走位置制移动。


static func move_unit(sim: Variant, uid: int, c: int, r: int) -> bool:
	var tbf: Variant = sim.bf_of(c, r)
	return sim.move_unit_loc(uid, sim.LOC_BASE if tbf < 0 else ("bf%d" % tbf))


## 重力场（RAD-062）：对手把单位移动到此战场时必须支付 [1] 和 [A]。
## 费用由「执行移动的玩家」支付；己方控制的部署装备不向己方收费。


static func _move_tax_for(sim: Variant, mover: int, to_bf: int) -> Dictionary:
	if to_bf < 0 or to_bf >= sim.deployed.size():
		return {}
	for g in (sim.deployed[to_bf] as Array):
		var gs = int((g as Dictionary).get("side", -1))
		if gs < 0 or gs == mover:
			continue
		var tax: Dictionary = (sim.eff_of(String((g as Dictionary)["cid"])).get(
			"aura", {}) as Dictionary).get("move_tax_here", {})
		if not tax.is_empty():
			return tax
	return {}


## 心眼刀的 AI 选人：优先当前交战中 / 活跃、能准备战斗的友方单位。
