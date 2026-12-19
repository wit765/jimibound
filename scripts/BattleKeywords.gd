extends RefCounted
## BattleKeywords（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func is_empowered(sim: Variant, u: Dictionary) -> bool:
	return int(u.get("empowered", 0)) > 0




static func kw_of(sim: Variant, u: Dictionary) -> Dictionary:
	var cid = String(u.get("cid", ""))
	var base: Dictionary = sim.eff_of(cid)
	if not sim.is_empowered(u):
		return sim._kw_with_gift(u, base)
	# 已强化分支覆盖/追加
	var merged = base.duplicate(true)
	var emp: Dictionary = base.get("on_empowered", {})
	for k in emp.keys():
		if k == "on_play_op" or k == "on_attack_op" or k == "on_death_op":
			continue
		if emp[k] is Dictionary or emp[k] is Array:
			merged[k] = emp[k]
		else:
			merged[k] = emp[k]
	return sim._kw_with_gift(u, merged)




static func _kw_with_gift(sim: Variant, u: Dictionary, d: Dictionary) -> Dictionary:
	var gift: Dictionary = u.get("gift_kw", {})
	if gift.is_empty():
		return d
	var out = d.duplicate(true)
	for k in gift.keys():
		out[k] = gift[k]
	return out




static func gear_kw(sim: Variant, g: Dictionary) -> Dictionary:
	var base: Dictionary = sim.gear_eff_of(g)
	if int(g.get("empowered", 0)) <= 0:
		return base
	var merged = base.duplicate(true)
	var emp: Dictionary = base.get("on_empowered", {})
	for k in emp.keys():
		if k == "on_play_op" or k == "on_attack_op" or k == "on_death_op":
			continue
		merged[k] = emp[k]
	return merged







static func is_deploy_gear(sim: Variant, g: Dictionary) -> bool:
	return bool(sim.gear_kw(g).get("deploy", false))




static func disarm_value(sim: Variant, u: Dictionary) -> int:
	return int(sim.kw_of(u).get("disarm", 0))




static func showoff_of(sim: Variant, cid: String) -> Dictionary:
	var e: Dictionary = sim.eff_of(cid)
	if e.has("showoff"):
		return e["showoff"]
	var sp: Dictionary = sim.spell_of(cid)
	if sp.has("showoff"):
		return sp["showoff"]
	return {}




static func showoff_candidates(sim: Variant, s: int, spec: Dictionary) -> Array:
	var out = []
	var tag = String(spec.get("tag", ""))
	var kw = String(spec.get("kw", ""))
	var kind = String(spec.get("kind", "card"))
	# 辉映同心：「法力费用不低于 7」的卡牌才有资格作为亮出对象。
	var min_energy = int(spec.get("min_energy", 0))

	# 手牌候选
	for cid in (sim.ps[s]["hand"] as Array):
		var c: Dictionary = sim.cards.get(cid, {})
		if c.is_empty():
			continue
		if kind == "unit" and "Unit" not in (c.get("types", []) as Array):
			continue
		if kind == "gear" and "Gear" not in (c.get("types", []) as Array):
			continue
		if min_energy > 0 and int(c.get("energy", 0)) < min_energy:
			continue
		if tag != "" and not sim._has_trait(cid, tag):
			continue
		if kw != "" and not sim._card_has_kw(cid, kw):
			continue
		out.append({"id": String(cid), "where": "hand", "uid": -1})

	# 场上友方对象候选（单位/衍生物）。
	# 官方「挑选另一张友方卡牌」：刚打出的自己不能作为亮出对象。
	var self_uid = int(spec.get("unit_uid", -1))
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if kind == "gear":
			continue   # 「一件装备」不从单位里找
		if self_uid >= 0 and int(u["uid"]) == self_uid:
			continue
		var cid2 = String(u["cid"])
		var c2: Dictionary = sim.cards.get(cid2, {})
		if kind == "unit" and "Unit" not in (c2.get("types", []) as Array):
			continue
		if min_energy > 0 and int(c2.get("energy", 0)) < min_energy:
			continue
		if tag != "" and not sim._has_trait(cid2, tag):
			continue
		if kw != "" and not sim._card_has_kw(cid2, kw):
			continue
		out.append({"id": cid2, "where": "board", "uid": int(u["uid"])})
	# 场上友方装备（战前仪式：亮出一件装备 = 手牌展示或挑选友方装备）。
	# kind=gear 连装备指示物也算（「一件装备」不要求是卡牌）；kind=card 只收真卡牌。
	if kind == "gear" or kind == "card":
		for g in (sim.gear[s] as Array):
			var gd = g as Dictionary
			var gcid = String(gd.get("cid", ""))
			var gcard: Dictionary = gd.get("card", {}) as Dictionary
			if gcard.is_empty():
				gcard = sim.cards.get(gcid, {}) as Dictionary
			if kind == "card" and gcard.is_empty():
				continue
			if min_energy > 0 and int(gcard.get("energy", 0)) < min_energy:
				continue
			if tag != "" and not sim._has_trait(gcid, tag):
				continue
			if kw != "" and not sim._card_has_kw(gcid, kw):
				continue
			out.append({"id": gcid, "where": "gear", "uid": int(gd.get("uid", -1))})
	return out




static func _has_trait(sim: Variant, cid: String, trait_name: String) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	if trait_name in (c.get("tags", []) as Array):
		return true
	if trait_name == "机械":
		var radf: Dictionary = c.get("rad", {}) as Dictionary
		if bool(radf.get("mech", false)):
			return true
	return false




static func _card_has_kw(sim: Variant, cid: String, kw: String) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	var raw_desc: Variant = c.get("desc", "")
	var desc = String(raw_desc) if raw_desc != null else ""
	if desc.find("[%s]" % kw) >= 0:
		return true
	var e: Dictionary = sim.eff_of(cid)
	if e.has(kw):
		return true
	var allk: Dictionary = sim.all_kw_of(cid)
	return allk.has(kw)




static func deploy_gear(sim: Variant, gu: int, bf: int) -> void:
	for s in range(2):
		for g in (sim.gear[s] as Array):
			if int(g["uid"]) == gu:
				g["bf"] = bf
				g["deployed"] = true
				sim._deployed_gen += 1
				(sim.deployed[bf] as Array).append(g)
				sim.log_line("「%s」[部署]到战场 %s（%s）" % [
					sim.card_name(String(g["cid"])), sim.bf_label(bf), sim.bf_label(bf)], "good")
				return




static func destroy_deployed_gear(sim: Variant, g: Dictionary) -> void:
	var bf = int(g.get("bf", -1))
	var gu = int(g.get("uid", -1))
	if bf >= 0 and bf < sim.deployed.size():
		var arr: Array = sim.deployed[bf]
		arr.erase(g)
	sim._deployed_gen += 1
	g["deployed"] = false
	g["bf"] = -1
	# 官方「炸弹」被摧毁时：对该处一名敌方单位造成 2 点伤害，并摧毁你在该处的其他「炸弹」
	if String(g.get("cid", "")) == "bomb_token":
		sim._bomb_explode(int(g.get("side", 0)), bf)
	# 部署装备被摧毁 = 真正离开装备区（旧实现只取消部署，装备会「复活」回装备栏）
	if gu >= 0:
		sim._destroy_gear_by_uid(gu)




static func _bomb_explode(sim: Variant, s: int, bf: int) -> void:
	var foes: Variant = sim.units_in_bf(1 - s, bf)
	var killed = false
	var victim: Dictionary = {}
	var victim_might = 0
	if foes.is_empty():
		sim.log_line("  「炸弹」爆炸：此处无敌方单位 → 无伤害", "sys")
	else:
		# 优先打伤害标记最高、战力最低的（更容易摧毁）
		var best: Dictionary = foes[0]
		for u in foes:
			if int(u["damage"]) > int(best["damage"]):
				best = u
			elif int(u["damage"]) == int(best["damage"]) and sim._eff_might(u) < sim._eff_might(best):
				best = u
		victim = best
		victim_might = sim._eff_might(best)
		var bomb_dmg: Variant = 2 + sim._gear_skill_damage_bonus(s)
		best["damage"] = int(best["damage"]) + bomb_dmg
		sim.log_line("  「炸弹」爆炸 → 「%s」受到 %d 点伤害（承伤 %d/%d）" % [
			sim.card_name(String(best["cid"])), bomb_dmg, int(best["damage"]),
			sim._eff_might(best)], "bad")
		if sim._lethal_or_replacement(best):
			killed = true
			sim.kill_unit(best)
	# 摧毁你在该处的其他「炸弹」
	var others = []
	for g in (sim.deployed[bf] as Array if bf >= 0 and bf < sim.deployed.size() else []):
		if String(g.get("cid", "")) == "bomb_token" and int(g.get("side", 0)) == s:
			others.append(g)
	# 结算呈现：先记本次爆炸（含连锁计数），再连锁引爆其余炸弹，
	# 让玩家按「这一颗 → 下一颗」的顺序看到爆炸，而不是一堆结果一次性糊上来。
	if not victim.is_empty():
		sim.fx_push("bomb_kill", {
			"bf": bf, "side": s, "land": sim.bf_label(bf),
			"cid": String(victim["cid"]), "art_cid": sim.unit_art_id(victim),
			"name": sim.unit_name(victim),
			"target_side": int(victim["side"]),
			"dmg": 2, "might": victim_might,
			"damage": int(victim.get("damage", 0)),
			"killed": killed,
			"chain": others.size(),
		})
	for g in others:
		sim.destroy_deployed_gear(g)




static func _destroy_deploy_gears_held_by(sim: Variant, holder: int, bf: int) -> void:
	if bf < 0 or bf >= sim.deployed.size():
		return
	# 防御脏控制：holder 必须真的有单位在此处，才算「据守」。
	# 开始阶段清场后若没重算 control[]，会拿旧控制触发幽灵据守。
	if sim.units_in_bf(holder, bf).is_empty():
		return
	for g in (sim.deployed[bf] as Array).duplicate():
		if int(g.get("side", 0)) == holder:
			continue
		sim.log_line("对手据守战场 %s → 「%s」[部署]被摧毁" % [
			sim.bf_label(bf), sim.card_name(String(g.get("cid", "")))], "bad")
		sim.destroy_deployed_gear(g)




static func deployed_count(sim: Variant, s: int, bf: int = -1) -> int:
	var n = 0
	for b in range(sim.deployed.size()):
		if bf >= 0 and b != bf:
			continue
		for g in (sim.deployed[b] as Array):
			if int(g.get("side", 0)) == s:
				n += 1
	return n




static func bomb_count(sim: Variant, s: int, bf: int) -> int:
	var n = 0
	for g in (sim.deployed[bf] as Array if bf >= 0 and bf < sim.deployed.size() else []):
		if String(g.get("cid", "")) == "bomb_token" and int(g.get("side", 0)) == s:
			n += 1
	return n




static func _deploy_bomb_at(sim: Variant, s: int, bf: int) -> void:
	var gu: Variant = sim.gear_uid_seq
	sim.gear_uid_seq += 1
	var g = {
		"uid": gu, "cid": "bomb_token", "side": s, "host_uid": -1,
		"empowered": 0, "exhausted": true, "card": {}, "token": true, "is_token": true,
		"deploy": true, "deployed": true, "bf": bf, "name": "炸弹",
	}
	(sim.gear[s] as Array).append(g)
	(sim.deployed[bf] as Array).append(g)
	sim.log_line("%s 打出「炸弹」指示物 → [部署]到战场 %s" % [sim.side_name(s), sim.bf_label(bf)], "good")




static func deploy_coin(sim: Variant, s: int, active: bool) -> void:
	var gu: Variant = sim.gear_uid_seq
	sim.gear_uid_seq += 1
	var g = {
		"uid": gu, "cid": "coin_token", "side": s, "host_uid": -1,
		"empowered": 0, "exhausted": not active, "card": {}, "token": true, "is_token": true,
		"name": "金币",
	}
	(sim.gear[s] as Array).append(g)
	sim.log_line("%s 打出「金币」指示物（%s）" % [sim.side_name(s), "活跃" if active else "休眠"], "good")




static func trigger_disarm(sim: Variant, u: Dictionary, bf: int) -> bool:
	var n: Variant = sim.disarm_value(u)
	if n <= 0:
		return false
	var key = "%d_%d" % [int(u["uid"]), bf]
	if bool(sim.disarm_used.get(key, false)):
		return false
	sim.disarm_used[key] = true
	var foes: Variant = sim.units_in_bf(1 - int(u["side"]), bf)
	if foes.is_empty():
		sim.log_line("%s 「%s」[缴械%d]：此处无敌方单位 → 无目标" % [
			sim.side_name(int(u["side"])), sim.card_name(String(u["cid"])), n], "sys")
		return false
	# 挂起目标选择（人类交互）；AI 走 auto_resolve_target
	sim.pending_target = {
		"side": int(u["side"]),
		"kind": "disarm",
		"src_uid": int(u["uid"]),
		"cid": String(u["cid"]),
		"bf": bf,
		"n": n,
	}
	sim.log_line("%s 「%s」[缴械%d]：选择此处一名敌方单位，使其本回合 [S]-%d" % [
		sim.side_name(int(u["side"])), sim.card_name(String(u["cid"])), n, n], "sys")
	return true




static func start_showoff(sim: Variant, s: int, cid: String, spec: Dictionary) -> bool:
	var cands: Variant = sim.showoff_candidates(s, spec)
	if cands.is_empty():
		sim.log_line("%s 「%s」[亮出]：没有符合条件的卡牌或对象 → 未亮出" % [
			sim.side_name(s), sim.card_name(cid)], "sys")
		return false
	sim.pending_target = {
		"side": s,
		"kind": "showoff",
		"src_uid": -1,
		"cid": cid,
		"spell": true,
		"options": cands,
		"showoff_spec": spec,
	}
	sim.log_line("%s 「%s」[亮出]：选择要亮出的卡牌或友方对象（%d 个候选）" % [
		sim.side_name(s), sim.card_name(cid), cands.size()], "sys")
	return true




static func do_showoff(sim: Variant, s: int, cid: String, opt: Dictionary, spec_in: Dictionary = {}) -> void:
	var where = String(opt.get("where", "hand"))
	var oid = String(opt.get("id", ""))
	var skipped = bool(opt.get("skip", false))
	var spec: Dictionary = spec_in if not spec_in.is_empty() else sim.pending_target.get("showoff_spec", {})
	if skipped:
		# 「不亮出」：[亮出] 是「你可以」。后续效果仍照常结算，
		# if_showoff 的奖励部分看到空 last_showoff 会自行跳过。
		sim.log_line("%s 「%s」[亮出]：选择不亮出" % [sim.side_name(s), sim.card_name(cid)], "sys")
		sim.last_showoff = {}
	else:
		if where == "hand":
			sim.log_line("%s 「%s」[亮出]：揭示手牌中的「%s」" % [
				sim.side_name(s), sim.card_name(cid), sim.card_name(oid)], "gold")
		else:
			sim.log_line("%s 「%s」[亮出]：挑选场上的友方「%s」" % [
				sim.side_name(s), sim.card_name(cid), sim.card_name(oid)], "gold")
		# 记录亮出结果，供 on_play 的后续 op 读取
		sim.last_showoff = {"cid": oid, "where": where, "uid": int(opt.get("uid", -1)),
			"spec": spec}
		# 「亮出时信息锁定」：场上单位按其当下战力快照（洪荒咆哮按此造成伤害），
		# 手牌单位按卡面战力。符能费用等仍按卡面读取。
		if where == "board":
			var su_so: Variant = sim.unit_by_id(int(opt.get("uid", -1)))
			if not su_so.is_empty():
				sim.last_showoff["might"] = sim._eff_might(su_so)
		elif where == "hand":
			var hm: Variant = (sim.cards.get(oid, {}) as Dictionary).get("might", null)
			sim.last_showoff["might"] = int(hm) if hm != null else 0
	# [亮出]成功后以活跃状态进场的单位（如冥顽构装体）
	if not skipped and bool(spec.get("active_if_showoff", false)):
		var self_uid = int(spec.get("unit_uid", -1))
		var self_unit: Dictionary = sim.unit_by_id(self_uid)
		if not self_unit.is_empty():
			self_unit["exhausted"] = false
			sim.log_line("  [亮出]成功 → 「%s」以活跃状态进场" % sim.card_name(String(self_unit["cid"])), "good")
	# 亮出成功 → 结算「亮出时」的后续效果
	var after_ops: Array = (spec.get("after_ops", []) as Array)
	var rad_after: Array = []
	var shown: Dictionary = sim.last_showoff.duplicate(true)
	for op in after_ops:
		var oname = String(op.get("op", ""))
		if oname.begins_with("rad_"):
			# 把「这次」亮出的结果钉在 op 上：入链后可能隔好几步才结算，
			# 期间别的 [亮出] 会覆盖全局 last_showoff。
			var rop_keep: Dictionary = (op as Dictionary).duplicate(true)
			rop_keep["_showoff"] = shown.duplicate(true)
			rad_after.append(rop_keep)
			continue
		match oname:
			"showoff_gain":
				sim.add_resource(s, int(op.get("energy", 0)), int(op.get("power", 0)), "")
				sim.log_line("  [亮出]成功 → [获得] 法力 %d / 符能 %d" % [
					int(op.get("energy", 0)), int(op.get("power", 0))], "good")
			_:
				sim.log_line("  [亮出]后的 op %s 暂未实装" % oname, "sys")
	# RAD 亮出后的效果（苍穹腾蛟等）同样是技能：交互模式入链，给对手响应窗口；
	# 与单位 on-play 触发走同一套 rad_op 链项。
	if not rad_after.is_empty():
		if sim._use_trigger_chain():
			sim._place_trigger_items([{"owner": s, "cid": cid, "kind": "rad_ops",
				"payload": {"ops": rad_after.duplicate(true),
					"uid": int(spec.get("unit_uid", -1))}}])
		else:
			for rop in rad_after:
				sim._apply_rad_op(s, cid, (rop as Dictionary).duplicate(true),
					int(spec.get("unit_uid", -1)), false)




static func _rad_op_deploy_bomb(sim: Variant, s: int, cid: String, n: int) -> void:
	sim.pending_target = {"side": s, "kind": "deploy_bomb", "src_uid": -1,
		"cid": cid, "spell": true, "n": n, "options": [0, 1]}
	sim.log_line("%s 「%s」：选择一处战场以部署「炸弹」指示物" % [sim.side_name(s), sim.card_name(cid)], "sys")




static func _rad_op_spawn_enemy_bf_tokens(sim: Variant, s: int, cid: String, n: int, might: int) -> void:
	var foes = []
	for bf in range(2):
		if sim.control[bf] == (1 - s):
			foes.append(bf)
	if foes.is_empty():
		sim.log_line("%s 「%s」：没有敌方占领的战场 → 效果落空" % [sim.side_name(s), sim.card_name(cid)], "sys")
		return
	sim.pending_target = {"side": s, "kind": "enemy_bf", "src_uid": -1, "cid": cid,
		"spell": true, "n": n, "might": might, "options": foes}
	sim.log_line("%s 「%s」：选择一处敌方占领的战场，在该处打出 %d 名 %d[S]「随从」" % [
		sim.side_name(s), sim.card_name(cid), n, might], "sys")




static func _rad_op_both_draw(sim: Variant, s: int, n: int) -> void:
	sim.draw_cards(s, n)
	sim.draw_cards(1 - s, n)
	sim.log_line("你与对手各抽 %d 张牌" % n, "good")




static func _rad_op_destroy_friendly_then_draw(sim: Variant, s: int, cid: String, n: int) -> void:
	var cands = []
	for u in sim.units:
		if int(u["side"]) == s:
			cands.append(int(u["uid"]))
	for g in (sim.gear[s] as Array):
		if int(g.get("host_uid", -1)) == -1 and not bool(g.get("token", false)):
			cands.append(int(g["uid"]))
	if cands.is_empty():
		sim.log_line("%s 「%s」：没有可摧毁的友方单位或装备 → 效果落空" % [
			sim.side_name(s), sim.card_name(cid)], "sys")
		return
	sim.pending_target = {"side": s, "kind": "destroy_friendly", "src_uid": -1,
		"cid": cid, "spell": true, "n": n, "options": cands}
	sim.log_line("%s 「%s」：选择一个友方单位或装备将其摧毁（抽 %d 张）" % [
		sim.side_name(s), sim.card_name(cid), n], "sys")

















static func tag_display(sim: Variant, t: String) -> String:
	return String(sim.TAG_CN.get(t, t))




static func _unit_has_tag(sim: Variant, u: Dictionary, tag: String) -> bool:
	# 优先读单位自带的卡面数据：混合池里单位的卡可能来自其它卡池，
	# 全局 cards 字典未必收录，只读 cards 会漏掉跨池单位的属性标签。
	var cd: Dictionary = u.get("card", {})
	if cd.is_empty():
		cd = sim.cards.get(String(u.get("cid", "")), {})
	for t in (cd.get("tags", []) as Array):
		if String(t) == tag:
			return true
	for t in (sim.unit_extra_tags.get(int(u.get("uid", -1)), []) as Array):
		if String(t) == tag:
			return true
	return false




static func _has_ivern_all_tags(sim: Variant, s: int) -> bool:
	return sim.BATTLE_SCORE._has_ivern_all_tags(sim, s)


static func card_types(sim: Variant, c: Dictionary) -> Array:
	var t: Array = c.get("types", [])
	return t




static func primary_type(sim: Variant, c: Dictionary) -> String:
	var t: Array = sim.card_types(c)
	if t.has(sim.CT_SPELL):
		return sim.CT_SPELL
	if t.has(sim.CT_GEAR):
		return sim.CT_GEAR
	if t.has(sim.CT_UNIT):
		return sim.CT_UNIT
	if t.has(sim.CT_BATTLEFIELD):
		return sim.CT_BATTLEFIELD
	if t.has(sim.CT_RUNE):
		return sim.CT_RUNE
	if t.has(sim.CT_LEGEND):
		return sim.CT_LEGEND
	return sim.CT_UNIT




static func is_combatant(sim: Variant, c: Dictionary) -> bool:
	return sim.primary_type(c) == sim.CT_UNIT




static func _gear_is_flexible(sim: Variant, s: int, cid: String) -> bool:
	if bool(sim.eff_of(cid).get("flexible", false)):
		return true
	if sim.primary_type(sim.cards.get(cid, {})) != sim.CT_GEAR:
		return false
	for u in sim.units:
		if int(u.get("side", -1)) == s \
				and String(u.get("cid", "")) in ["sfd-054-221", "sfd-054a-221"]:
			return true
	return false




static func all_gear(sim: Variant, s: int) -> Array:
	return (sim.gear[s] as Array).duplicate()




static func gear_of_unit(sim: Variant, uid: int) -> Array:
	var out = []
	for g in sim.all_gear(0) + sim.all_gear(1):
		if int(g.get("host_uid", -1)) == uid:
			out.append(g)
	return out




static func is_unit_gear(sim: Variant, cid: String) -> bool:
	return sim.UNIT_GEAR_CIDS.has(cid)




static func power_domain_for_card(sim: Variant, cid: String) -> String:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return ""
	if String(c.get("name", "")).contains("印"):
		var doms: Array = c.get("domains", [])
		if not doms.is_empty():
			return String(doms[0])
	return ""




static func gear_count(sim: Variant, s: int) -> int:
	var n: Variant = (sim.gear[s] as Array).size()
	for u in sim.units:
		if int(u["side"]) == s and sim.is_unit_gear(String(u.get("cid", ""))):
			n += 1
	return n




static func gear_count_other(sim: Variant, s: int, exclude_uid: int) -> int:
	var n: Variant = sim.gear_count(s)
	if exclude_uid >= 0:
		var eu: Variant = sim.unit_by_id(exclude_uid)
		if not eu.is_empty() and sim.is_unit_gear(String(eu.get("cid", ""))):
			n -= 1
	return n




static func empowered_count(sim: Variant, cid: String, uid: int = -1) -> int:
	for u in sim.units:
		if uid >= 0 and int(u["uid"]) != uid:
			continue
		if String(u["cid"]) == cid:
			return int(u.get("empowered", 0))
	return 0




static func xp_of(sim: Variant, s: int) -> int:
	return int(sim.xp[s])




static func level_ok(sim: Variant, s: int, n: int) -> bool:
	return int(sim.xp[s]) >= n




static func gain_xp(sim: Variant, s: int, n: int) -> void:
	if n <= 0:
		return
	sim.xp[s] = int(sim.xp[s]) + n
	sim.xp_gained_turn[s] = int(sim.xp_gained_turn[s]) + n
	sim.log_line("%s 获得 %d 点经验（当前 %d 点）" % [sim.side_name(s), n, int(sim.xp[s])], "good")




static func _ven022_active(sim: Variant, s: int) -> bool:
	if s < 0 or s >= 2:
		return false
	for u in sim.units:
		if int(u["side"]) == s \
				and bool(sim.eff_of(String(u.get("cid", ""))).get("trash_to_banish", false)):
			return true
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("trash_to_banish", false)):
			return true
	return false




static func _ven022_playable(sim: Variant, s: int) -> bool:
	if s < 0 or s >= 2:
		return false
	for u in sim.units:
		if int(u["side"]) == s \
				and bool(sim.eff_of(String(u.get("cid", ""))).get("trash_playable", false)):
			return true
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("trash_playable", false)):
			return true
	return false




static func _trash_add(sim: Variant, s: int, cid: String, at_top: bool = false) -> void:
	if sim._ven022_active(s):
		sim.to_banish(s, cid, "无尽秘藏：进入废牌堆改为放逐")
		return
	if at_top:
		(sim.ps[s]["trash"] as Array).insert(0, cid)
	else:
		(sim.ps[s]["trash"] as Array).append(cid)




static func to_trash(sim: Variant, s: int, cid: String) -> void:
	sim._trash_add(s, cid)
	# UNL 第 14 批：卡进废牌堆 → 可能触发「可以从废牌堆打出自己」的能力（不死军团）
	sim._offer_trash_self_replays(s)




static func to_banish(sim: Variant, s: int, cid: String, reason: String = "") -> void:
	(sim.banished[s] as Array).append(cid)
	var why = reason if reason != "" else "[流转] 结算后移出游戏"
	sim.log_line("%s「%s」被放逐（%s）" % [sim.side_name(s), sim.card_name(cid), why], "sys")
	# 传奇补充表：你放逐一张牌事件（影流之主 / 狂暴之心 → 强化传奇）
	sim.legend_trigger("banish_own", s, {"cid": cid})




static func anvil_cards_for(sim: Variant, s: int, gu: int = -1) -> Array:
	var out: Array = []
	var now: Variant = sim.own_turn_number(s)
	for e_v in sim.anvil_entries:
		var e: Dictionary = e_v
		if int(e.get("side", -1)) != s:
			continue
		if gu >= 0 and int(e.get("anvil_uid", -1)) != gu:
			continue
		if now > int(e.get("expire", 0)):
			continue
		var ecid = String(e.get("cid", ""))
		# 牌已不在放逐区（被别的效果移动）→ 失去「从放逐区打出」的实体。
		if not (sim.banished[s] as Array).has(ecid):
			continue
		out.append(ecid)
	return out




static func _anvil_entry_index(sim: Variant, s: int, cid: String, gu: int = -1) -> int:
	var now: Variant = sim.own_turn_number(s)
	for i in range(sim.anvil_entries.size()):
		var e: Dictionary = sim.anvil_entries[i]
		if int(e.get("side", -1)) != s or String(e.get("cid", "")) != cid:
			continue
		if gu >= 0 and int(e.get("anvil_uid", -1)) != gu:
			continue
		if now > int(e.get("expire", 0)):
			continue
		return i
	return -1




static func anvil_banish_top(sim: Variant, s: int, cid: String, anvil_uid: int = -1) -> void:
	var dk: Array = sim.ps[s]["deck"]
	if dk.is_empty():
		sim.log_line("  「%s」：主牌堆为空 → 无法放逐" % sim.card_name(cid), "sys")
		return
	var top = String(dk.pop_back())
	# 符刃铁砧的放逐是「从牌堆顶取牌」：给 UI 一个同源 cue，
	# 让牌面从抽牌堆飞出示意（放逐不是抽到手牌，视觉落点由 BattleScreen 决定）。
	sim.cue_fired.emit("card_banish", {"side": s, "cid": top, "anvil_uid": anvil_uid})
	sim.to_banish(s, top, "「%s」放逐牌库顶，可在下个结束阶段前打出" % sim.card_name(cid))
	# s == side 表示触发时是自己的回合；不在结束阶段 → 本回合结束阶段即关闭。
	# 对手回合 / 自己的结束阶段 → 顺延到下一个自己的回合结束阶段。
	var expire_now: Variant = sim.own_turn_number(s)
	if s != sim.side or sim.in_end_phase:
		expire_now += 1
	sim.anvil_entries.append({"side": s, "anvil_uid": anvil_uid,
		"cid": top, "expire": expire_now})
	sim.log_line("  「%s」：牌库顶「%s」进入它自己的放逐区（截至你的%s结束阶段）" % [
		sim.card_name(cid), sim.card_name(top),
		"本回合" if expire_now == sim.own_turn_number(s) else "下一个"], "gold")




static func _on_gear_leave_field(sim: Variant, s: int, cid: String, anvil_uid: int = -1) -> void:
	if bool(sim.eff_of(cid).get("on_leave_anvil_banish", false)):
		sim.anvil_banish_top(s, cid, anvil_uid)




static func play_anvil_card(sim: Variant, s: int, cid: String, anvil_uid: int = -1) -> bool:
	var ei: Variant = sim._anvil_entry_index(s, cid, anvil_uid)
	if ei < 0 or not (sim.banished[s] as Array).has(cid):
		return false
	# 只能在自己的主阶段打出；对手回合 / 结束阶段都不能抢跑。
	if sim.side != s or sim.in_end_phase or sim.phase != "MAIN" or sim.winner != -1:
		sim.log_line("  「%s」的可打出窗口已关闭" % sim.card_name(cid), "sys")
		return false
	var hand: Array = sim.ps[s]["hand"]
	hand.append(cid)
	var hi = hand.size() - 1
	var ok: Variant = sim.play_card(hi, sim._first_deploy_col(s), false, sim.DEPLOY[s])
	if ok:
		# 打出后离开放逐区（放逐区里的一份实体随牌回到场上）。
		var bi: Variant = (sim.banished[s] as Array).rfind(cid)
		if bi >= 0:
			(sim.banished[s] as Array).remove_at(bi)
		# 打出过程可能新增/移除铁砧记录，按内容重新定位，不能沿用旧下标。
		for j in range(sim.anvil_entries.size()):
			var ej: Dictionary = sim.anvil_entries[j]
			if int(ej.get("side", -1)) == s and String(ej.get("cid", "")) == cid \
					and (anvil_uid < 0 or int(ej.get("anvil_uid", -1)) == anvil_uid):
				sim.anvil_entries.remove_at(j)
				break
	else:
		var at = hand.rfind(cid)
		if at >= 0:
			hand.remove_at(at)
		sim.log_line("  「%s」：当前无法支付费用/打出 → 仍留在放逐区" % sim.card_name(cid), "sys")
	return ok




static func open_anvil_choice(sim: Variant, s: int, gu: int = -1) -> bool:
	var opts: Array = []
	var acts: Array = []
	var now: Variant = sim.own_turn_number(s)
	for e_v in sim.anvil_entries:
		var e: Dictionary = e_v
		if int(e.get("side", -1)) != s:
			continue
		if gu >= 0 and int(e.get("anvil_uid", -1)) != gu:
			continue
		if now > int(e.get("expire", 0)):
			continue
		var ecid = String(e.get("cid", ""))
		if not (sim.banished[s] as Array).has(ecid):
			continue
		opts.append("打出「%s」" % sim.card_name(ecid))
		acts.append({"type": "anvil_play", "cid": ecid,
			"anvil_uid": int(e.get("anvil_uid", -1))})
	if gu >= 0:
		var ag: Variant = sim._gear_by_uid(gu)
		if not ag.is_empty() and int(ag.get("side", -1)) == s:
			var gt: Dictionary = sim.gear_eff_of(ag).get("gear_t", {}) as Dictionary
			if not gt.is_empty():
				var ec: Dictionary = gt.get("extra_cost", {}) as Dictionary
				var cost = {"energy": int(gt.get("energy", 0)) + int(ec.get("energy", 0)),
					"power": int(ec.get("power", 0)),
					"power_any": int(ec.get("power_any", 0)),
					"domain": String(ec.get("domain", ""))}
				var cost_txt: Array = []
				if int(cost["energy"]) > 0:
					cost_txt.append("[%d]" % int(cost["energy"]))
				if int(cost["power"]) > 0:
					cost_txt.append("%d[C]" % int(cost["power"]))
				if int(cost["power_any"]) > 0:
					cost_txt.append("%d[A]" % int(cost["power_any"]))
				opts.append("发动 [T]（支付 %s，摧毁铁砧）" % " + ".join(cost_txt))
				acts.append({"type": "gear_activate", "gu": gu, "cost": cost})
	if opts.is_empty():
		return false
	opts.append("暂不打出")
	acts.append({"type": "skip"})
	sim.pending_target = {"side": s, "kind": "choice", "cid": "rad-012-167",
		"src_uid": -1, "options": opts, "option_actions": acts,
		"title": "符刃铁砧：是否打出%s放逐的牌？" % (
			"它" if gu >= 0 else "铁砧")}
	return true




static func trash_playable_cards(sim: Variant, s: int) -> Array:
	var out: Array = []
	if not sim._ven022_playable(s):
		return out
	for cid_v in (sim.ps[s]["trash"] as Array):
		var cid = String(cid_v)
		var c: Dictionary = sim.cards.get(cid, {})
		if c.is_empty():
			continue
		var ty: Variant = sim.primary_type(c)
		if ty != sim.CT_UNIT and ty != sim.CT_GEAR and ty != sim.CT_SPELL:
			continue
		var cost = {"energy": int(c.get("energy", 0)),
			"power": int(c.get("power", 0)),
			"domain": String(c.get("power_domain", ""))}
		if sim._cost_affordable(s, cost):
			out.append(cid)
	return out




static func open_trash_play_choice(sim: Variant, s: int) -> bool:
	var arr: Variant = sim.trash_playable_cards(s)
	if arr.is_empty():
		return false
	var opts: Array = []
	var acts: Array = []
	for cid_v in arr:
		var cid = String(cid_v)
		var c: Dictionary = sim.cards.get(cid, {})
		opts.append("打出「%s」· 费 %d%s" % [
			sim.card_name(cid), int(c.get("energy", 0)),
			(" + %d符能" % int(c.get("power", 0)))
				if int(c.get("power", 0)) > 0 else ""])
		acts.append({"type": "trash_play_card", "cid": cid})
	opts.append("不打出")
	acts.append({"type": "skip"})
	sim.pending_target = {"side": s, "kind": "choice", "cid": "ven-022-166",
		"src_uid": -1, "options": opts, "option_actions": acts,
		"title": "无尽秘藏：从废牌堆打出一张牌"}
	return true


