extends RefCounted
## 单位技能执行层（从 BattleSim 拆分）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。

const EFFECT_OPS := preload("res://scripts/EffectOps.gd")


static func _swap_with_shadow_clone(sim: Variant, s: int, zed_uid: int, clone_uid: int) -> bool:
	var zed = sim.unit_by_id(zed_uid)
	var clone = sim.unit_by_id(clone_uid)
	if zed.is_empty() or clone.is_empty():
		sim.log_line("  劫：互换对象已离场 → 不互换", "sys")
		return false
	if int(zed["side"]) != s or int(clone["side"]) != s:
		sim.log_line("  劫：只能与受你控制的影分身互换", "sys")
		return false
	if String((clone.get("card", {}) as Dictionary).get("name", "")) != "影分身":
		sim.log_line("  劫：目标不是「影分身」→ 不互换", "sys")
		return false
	var zl = sim.loc_of(zed)
	var cl = sim.loc_of(clone)
	if zl == cl:
		sim.log_line("  劫：与影分身已在同一位置 → 不需要互换", "sys")
		return false
	if sim.unit_move_locked(zed) or sim.unit_move_locked(clone):
		sim.log_line("  劫：有一方本回合无法移动 → 互换取消", "sys")
		return false
	sim._effect_swap(zed, clone)
	sim.log_line("%s「劫」：与「影分身」互换位置（%s ↔ %s）" % [
		sim.side_name(s), sim.loc_label(zl), sim.loc_label(cl)], "good")
	return true


static func _unit_skill_use_key(sim: Variant, sk: Dictionary) -> String:
	return "%s|%s" % [String(sk.get("op", "")), str(sk.get("n", ""))]


static func _unit_t_cost(sim: Variant, u: Dictionary, ut: Dictionary) -> Dictionary:
	var cost: Dictionary = (ut.get("cost", {}) as Dictionary).duplicate()
	if int(cost.get("power", 0)) > 0 and String(cost.get("domain", "")) == "":
		cost["domain"] = sim.domain_key_of(u.get("card", {}))
	return cost


static func _udyr_modes_left(sim: Variant, u: Dictionary) -> Array:
	var all_modes := ["damage", "stun", "ready", "wander"]
	var used: Array = []
	if int(u.get("udyr_turn", -1)) == sim.turn:
		used = u.get("udyr_used", []) as Array
	var out: Array = []
	for m in all_modes:
		if not used.has(m):
			out.append(m)
	return out


static func _exec_unit_skill_op(sim: Variant, us: int, cid: String, ut: Dictionary, uid: int,
		src_col: int, src_row: int) -> void:
	var op := String(ut.get("op", ""))
	var n := int(ut.get("n", 0))
	var u = sim.unit_by_id(uid)
	if u.is_empty():
		u = {"uid": uid, "side": us, "col": src_col, "row": src_row, "cid": cid}
	# 黑默丁格复制的装备 / 传奇 [T] 技能：按来源类型分派。
	var sk_kind := String(ut.get("source_kind", ""))
	if sk_kind == "gear":
		sim._exec_copied_gear_skill(us, cid, uid, ut)
		sim.changed.emit()
		return
	if sk_kind == "legend":
		sim._legend_run_ops(us, (ut.get("ops", []) as Array), {"uid": uid})
		sim.changed.emit()
		return
	# RAD 全量补完表的 [T] 走通用解释器（含真实挑选浮层）
	if op.begins_with("rad_"):
		sim._apply_rad_op(us, cid, ut, uid, false)
		sim.changed.emit()
		return
	match op:
		"riven_exhaust_ready":
			# 锐雯：让一名友方单位休眠 → 让一名单位变为活跃（每回合一次）。
			var rv_act: Array = []
			for rv_u in sim.units:
				if int(rv_u["side"]) == us and not bool(rv_u.get("exhausted", false)):
					rv_act.append(rv_u)
			if rv_act.is_empty():
				sim.log_line("  「%s」：没有可休眠的友方单位 → 技能空放" % sim.card_name(cid), "sys")
			elif sim._ai_decides(us):
				rv_act.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
				var rv_ex: Dictionary = rv_act[0]
				sim._exhaust_unit(rv_ex)
				var rv_ready: Dictionary = {}
				for rv_r in sim.units:
					if int(rv_r["side"]) != us or not bool(rv_r.get("exhausted", false)):
						continue
					if int(rv_r["uid"]) == int(rv_ex["uid"]):
						continue
					if rv_ready.is_empty() or sim._eff_might(rv_r) > sim._eff_might(rv_ready):
						rv_ready = rv_r
				if not rv_ready.is_empty():
					rv_ready["exhausted"] = false
					sim._on_unit_ready(rv_ready)
					sim.log_line("  「%s」：休眠「%s」→ 唤醒「%s」" % [
						sim.card_name(cid), sim.card_name(String(rv_ex["cid"])),
						sim.card_name(String(rv_ready["cid"]))], "good")
			else:
				var rv_opts: Array = []
				var rv_acts: Array = []
				for rv_u2 in rv_act:
					rv_opts.append("休眠「%s」" % sim.card_name(String(rv_u2["cid"])))
					rv_acts.append({"type": "riven_exhaust", "uid": int(rv_u2["uid"]),
						"cid": cid})
				sim.pending_target = {"side": us, "kind": "choice", "cid": cid,
					"src_uid": uid, "options": rv_opts, "option_actions": rv_acts,
					"title": "锐雯：选择要休眠的友方单位"}
				sim.log_line("  「%s」：选择一名友方单位休眠" % sim.card_name(cid), "sys")
		"self_double_might":
			# 蔚：支付 [2] 和 [C] → 本回合战力翻倍。
			var sdm_cur = sim._eff_might(u)
			u["buff_s"] = int(u.get("buff_s", 0)) + sdm_cur
			sim.log_line("  「%s」：本回合战力翻倍（现 %d）" % [
				sim.card_name(cid), sim._eff_might(u)], "gold")
		"azir_swap":
			# 阿兹尔：与一名受你控制的单位交换位置；若它有武装，可贴附一件到我身上。
			var az_any := false
			for az_u in sim.units:
				if int(az_u["side"]) == us and int(az_u["uid"]) != uid \
						and sim.loc_of(az_u) != sim.loc_of(u):
					az_any = true
					break
			if not az_any:
				sim.log_line("  「%s」：没有位于其他位置的友方单位 → 换位无目标" % sim.card_name(cid), "sys")
			else:
				sim.pending_target = {"side": us, "kind": "swap", "src_uid": uid,
					"cid": cid, "azir_attach": true}
				sim.log_line("  「%s」：选择一名受你控制的单位交换位置" % sim.card_name(cid), "sys")
		"udyr_mode":
			# 乌迪尔：从本回合未选过的四种效果中选一种。
			var ud_modes = sim._udyr_modes_left(u)
			if ud_modes.is_empty():
				sim.log_line("  「%s」：本回合四种效果都已选过 → 技能空放" % sim.card_name(cid), "sys")
			else:
				var ud_opts: Array = []
				var ud_acts: Array = []
				for ud_m in ud_modes:
					var ud_label := ""
					match String(ud_m):
						"damage": ud_label = "对战场上的一名单位造成 2 点伤害"
						"stun": ud_label = "眩晕战场上的一名单位"
						"ready": ud_label = "让我变为活跃"
						"wander": ud_label = "让我本回合获得 [游走]"
					ud_opts.append(ud_label)
					ud_acts.append({"type": "udyr_do", "mode": String(ud_m),
						"uid": uid, "cid": cid})
				sim.pending_target = {"side": us, "kind": "choice", "cid": cid,
					"src_uid": uid, "options": ud_opts, "option_actions": ud_acts,
					"title": "乌迪尔：选择本回合尚未用过的效果"}
				sim.log_line("  「%s」：选择一种本回合尚未选过的效果" % sim.card_name(cid), "sys")
		"draw":
			EFFECT_OPS.draw(sim, us, cid, ut)
		"score":
			# 烈娜塔：「获得 1 分」是额外得分，不受遗忘丰碑之类「不能得分」的限制。
			sim._grant_bonus_score(us, sim.card_name(cid))
		"damage":
			var dmg_n := n
			if bool(ut.get("self_might", false)):
				dmg_n = sim._eff_might(u)
			sim.pending_target = {"side": us, "kind": "spell_damage", "src_uid": uid,
				"cid": cid, "spell": true, "n": dmg_n,
				"bf_only": bool(ut.get("require_target_bf", false)),
				"scope": "any", "shots": 1}
			sim.log_line("  → 选择一名单位，造成 %d 点伤害" % dmg_n, "sys")
		"buff_s":
			sim.pending_target = {"side": us, "kind": "buff_s", "src_uid": uid,
				"cid": cid, "spell": true, "n": n}
			sim.log_line("  → 选择一名单位，本回合 [S]+%d" % n, "sys")
		"gain_resource":
			var pd := String((u.get("card", {}) as Dictionary).get("power_domain", ""))
			sim.add_resource(us, int(ut.get("energy", 0)), int(ut.get("power", 0)), pd)
			sim.log_line("  → [获得] 法力 +%d / 符能 +%d" % [
				int(ut.get("energy", 0)), int(ut.get("power", 0))], "good")
		"swap_with_shadow_clone":
			# 劫·落影无声：[迅捷][1][C] 与一名受你控制的「影分身」互换位置。
			var scs = sim._shadow_clones_of(us)
			if scs.is_empty():
				sim.log_line("  → 没有可互换的「影分身」，技能空放", "sys")
			elif scs.size() == 1 or sim._ai_decides(us) or not sim.ui_reactions:
				var sc_pick: Dictionary = scs[0]
				if not sim._ai_decides(us):
					# 人类只有一名候选：直接执行
					pass
				else:
					# AI 取战力最高的影分身（通常是唯一一个）
					for scv in scs:
						if sim._eff_might(scv) > sim._eff_might(sc_pick):
							sc_pick = scv
				sim._swap_with_shadow_clone(us, uid, int(sc_pick["uid"]))
			else:
				var sc_opts: Array = []
				var sc_acts: Array = []
				for scv2 in scs:
					sc_opts.append("与「影分身」%d[S] 互换" % sim._eff_might(scv2))
					sc_acts.append({"type": "swap_shadow_clone",
						"src_uid": uid, "clone_uid": int(scv2["uid"])})
				sim.pending_target = {"side": us, "kind": "choice", "cid": cid,
					"src_uid": uid, "options": sc_opts,
					"option_actions": sc_acts,
					"title": "劫：选择要互换位置的影分身"}
		"destroy_self":
			# 符刃铁砧：[T] 支付 [2]+[C] → 摧毁自身
			if not u.is_empty():
				sim.log_line("  「%s」[T]：摧毁自身" % sim.card_name(cid), "bad")
				sim.kill_unit(u)
		"sacrifice_gain_power":
			# 玛尔扎哈：选择摧毁一个友方单位或装备 → [获得][A][A] 支付符能
			var sg_opts: Array = []
			var sg_acts: Array = []
			for sg_u in sim.units:
				if int(sg_u["side"]) != us or int(sg_u["uid"]) == uid:
					continue
				sg_opts.append("摧毁友方单位「%s」" % sim.card_name(String(sg_u["cid"])))
				sg_acts.append({"type": "destroy_unit", "uid": int(sg_u["uid"]),
					"gain_power": true})
			for sg_g in (sim.gear[us] as Array):
				if int(sg_g.get("host_uid", -1)) < 0:
					sg_opts.append("摧毁友方装备「%s」" % sim.card_name(String(sg_g["cid"])))
					sg_acts.append({"type": "destroy_gear", "uid": int(sg_g["uid"]),
						"gain_power": true})
			if sg_opts.is_empty():
				sim.log_line("  「%s」：没有可摧毁的友方单位/装备 → 效果落空" % sim.card_name(cid), "sys")
			else:
				sg_opts.append("不摧毁")
				sg_acts.append({"type": "skip"})
				sim.pending_target = {"side": us, "kind": "choice", "cid": cid,
					"src_uid": uid, "options": sg_opts, "option_actions": sg_acts,
					"title": "玛尔扎哈：摧毁友方单位或装备 → [A][A]"}
				sim.log_line("  「%s」：选择摧毁一个友方单位/装备以 [获得][A][A]" % sim.card_name(cid), "sys")
		"gatekeeper_move":
			# 守门者马杜里 [精确]：付[K] → 选一处战力压制的敌方战场 → 真实移动到该处
			var gk: Array = sim._gatekeeper_targets(us, uid)
			var gk_opts: Array = []
			var gk_labs: Array = []
			for gt in gk:
				var gtb := int(gt["bf"])
				gk_opts.append(gtb)
				gk_labs.append("%s（敌方单位战力总和 %d）" % [sim.bf_label(gtb), int(gt["foe_sum"])])
			sim.pending_target = {"side": us, "kind": "gatekeeper_bf", "src_uid": uid,
				"cid": cid, "options": gk_opts, "labels": gk_labs,
				"title": "守门者马杜里 · 选择移动落点",
				"hint": "官方原文：支付[K]：如果我的战力大于一处敌方控制的战场上"
					+ "所有敌方单位的战力总和，则将我移动到该处。"}
			sim.log_line("  → 选择一处敌方控制的战场移动", "sys")
		# ---------- 本档：RAD 孤儿 [T] 标记迁入 unit_t 统一派发 ----------
		"stun":
			# 无情潜伏者 [T]：[眩晕]一名敌方单位（本回合不造成战斗伤害）
			# UNL 黑影：require_target_bf → 只能选战场上的敌方单位
			var stun_bf_only := bool(ut.get("require_target_bf", false))
			if sim._spell_targets(us, stun_bf_only, 0, "enemy").is_empty():
				sim.log_line("  → 没有可眩晕的敌方单位（技能空放）", "sys")
			else:
				sim.pending_target = {"side": us, "kind": "stun_s", "src_uid": uid,
					"cid": cid, "spell": true, "bf_only": stun_bf_only}
				sim.log_line("  → 选择一名敌方单位 [眩晕]", "sys")
		"spawn_token":
			EFFECT_OPS.spawn_token(sim, us, cid, ut)
		"wander_allies_here":
			# UNL 巨牙海兽 [T]：你在此处的单位本回合获得 [游走]
			var wa_bf = sim.bf_of(int(u["col"]), int(u["row"]))
			var wa_n2 := 0
			for wa_u in sim.units:
				if int(wa_u["side"]) != us:
					continue
				if sim.bf_of(int(wa_u["col"]), int(wa_u["row"])) != wa_bf:
					continue
				wa_u["wander_s"] = true
				wa_n2 += 1
			sim.log_line("  → 此处 %d 名友方单位本回合获得 [游走]" % wa_n2, "good")
		"deploy_bomb":
			# 吉格斯 [T]：将一个「炸弹」装备指示物部署到一处战场
			sim.pending_target = {"side": us, "kind": "deploy_bomb", "src_uid": uid,
				"cid": cid, "spell": true, "n": int(ut.get("n", 1)), "options": [0, 1]}
			sim.log_line("  → 选择一处战场部署 %d 个「炸弹」" % int(ut.get("n", 1)), "sys")
		"bounce_ally":
			# 易位法师 [T]：让一名友方单位返回其所属手牌；随后免费打出一名战力更低的单位
			sim.pending_target = {"side": us, "kind": "bounce", "src_uid": uid,
				"cid": cid, "spell": true, "scope": "own", "free_play_below": true}
			sim.log_line("  → 选择一名友方单位返回其所属手牌", "sys")
		"gain_self":
			# 惊艳守护者 / 竞技场人气王：消耗经验 → 给予我 [增益]
			sim._grant_gain(u)
			sim.log_line("  → 获得 [增益]（现 %d）" % int(u.get("gain", 0)), "good")
		"self_ready_buff":
			# 冰原饿狼：让自身变为活跃，本回合 [S]+N
			var was_ex_sr := bool(u.get("exhausted", false))
			u["exhausted"] = false
			if was_ex_sr:
				sim._on_unit_ready(u)
			u["buff_s"] = int(u.get("buff_s", 0)) + n
			sim.log_line("  → 「%s」变为活跃，本回合 [S]+%d（现 %d）" % [
				sim.card_name(cid), n, sim._eff_might(u)], "good")
		"gain_spell_mana":
			# 拉克丝：[T]：[反应] → [获得][N]，此法力仅能用于打出法术
			var gsm := int(ut.get("n", 2))
			sim.spell_mana[us] = int(sim.spell_mana[us]) + gsm
			sim.log_line("  → [获得] %d 点限法术法力（现 %d）" % [
				gsm, int(sim.spell_mana[us])], "good")
		"consume_gain_buff":
			# 瑟提：消耗我的 [增益] → 本回合 [S]+N
			u["gain"] = int(u.get("gain", 0)) - 1
			u["buff_s"] = int(u.get("buff_s", 0)) + n
			sim.log_line("  → 消耗 1 个 [增益]：本回合 [S]+%d（现 %d）" % [n, sim._eff_might(u)], "good")
			# 仙灵龙：每当你消耗一个增益 → 打出一个休眠「金币」
			for gu_c in sim.units:
				if int(gu_c["side"]) == us \
						and bool(sim.eff_of(String(gu_c["cid"])).get("gain_consume_coin", false)):
					sim.deploy_coin(us, false)
					sim.log_line("  「%s」：你消耗 [增益] → 打出一个休眠「金币」" % [
						sim.card_name(String(gu_c["cid"]))], "good")
					break
		"self_buff_s":
			# 雷克顿：支付 [1] → 我本回合 [S]+N（可重复发动）
			u["buff_s"] = int(u.get("buff_s", 0)) + n
			sim.log_line("  → 「%s」本回合 [S]+%d（现 %d）" % [
				sim.card_name(cid), n, sim._eff_might(u)], "good")
			sim._maybe_self_empower(u)
		"self_ready":
			# 终极统治授予：「[A][A]：让我变为活跃」
			var was_ex_sr2 := bool(u.get("exhausted", false))
			u["exhausted"] = false
			if was_ex_sr2:
				sim._on_unit_ready(u)
			sim.log_line("  → 「%s」变为活跃" % sim.card_name(cid), "good")
		"discard_gear_damage":
			# 天际漫游者：弃置一张装备牌 → 对战场上的一名单位造成 N 点伤害
			var hand_d: Array = sim.ps[us]["hand"]
			var did_d := false
			for i_d in range(hand_d.size()):
				var cd_d: Dictionary = sim.cards.get(String(hand_d[i_d]), {})
				if (cd_d.get("types", []) as Array).has("Gear"):
					var gd_cid := String(hand_d[i_d])
					hand_d.remove_at(i_d)
					sim._trash_add(us, gd_cid)
					sim.discarded_this_turn[us] = int(sim.discarded_this_turn[us]) + 1
					sim.log_line("  → 弃置装备牌「%s」" % sim.card_name(gd_cid), "sys")
					did_d = true
					break
			if not did_d:
				sim.log_line("  → 手牌中没有装备牌，伤害落空", "sys")
			else:
				sim.pending_target = {"side": us, "kind": "spell_damage", "src_uid": uid,
					"cid": cid, "spell": true, "n": n,
					"bf_only": bool(ut.get("require_target_bf", true)),
					"scope": "any", "shots": 1}
				sim.log_line("  → 选择一名单位，造成 %d 点伤害" % n, "sys")
		"force_enemy_move":
			# 提灯亚龙 [T]：对手须将其控制的一名单位移动到我所在战场。
			# 官方 FAQ（RAD 15-16）：由被指定的对手选择并执行移动；若该对手没有
			# 能移动到该战场的单位，则撤销这项指示。
			var my_bf = sim.bf_of(int(u["col"]), int(u["row"]))
			var mover := 1 - us
			var foes: Array = []
			for fu in sim.units:
				if int(fu["side"]) != mover \
						or sim.bf_of(int(fu["col"]), int(fu["row"])) == my_bf:
					continue
				var can_move := false
				# 效果移动 355.4.a：不要求 [游走]/未横置，其他战场的单位也能被移至此。
				for rl in sim.effect_move_locs(int(fu["uid"])):
					if int((rl as Dictionary).get("bf", -99)) == my_bf:
						can_move = true
						break
				if can_move:
					foes.append(fu)
			if foes.is_empty():
				sim.log_line("  → 对手没有能移动到该战场的单位（指示撤销）", "sys")
			else:
				var uid_opts: Array = []
				for fu in foes:
					uid_opts.append(int(fu["uid"]))
				sim.pending_target = {"side": mover, "kind": "pick_unit_move",
					"cid": cid, "src_uid": uid, "options": uid_opts,
					"option_uids": uid_opts, "to_bf": my_bf}
				sim.log_line("  → 由对手选择一名可移动的单位，强制其移动到战场 %s" % [
					"A" if my_bf == 0 else "B"], "sys")
				# AI 模式的对手不会经过 UI 选牌：立即按其决策自动选择。
				if sim._ai_side_of(mover):
					sim.auto_resolve_target(1)
		"ekko_recall":
			# FAQ 17：放逐我（按原 owner 进放逐区，触发 banish_own 类事件），
			# 然后将我无视费用打出到技能控制者的基地；控制权归控制者，owner 不变。
			var er_u = sim.unit_by_id(uid)
			if er_u.is_empty():
				sim.log_line("  「%s」：来源单位已离场 → 不创建新实例" % sim.card_name(cid), "sys")
			else:
				var er_owner = sim.unit_owner(er_u)
				# 与时空裂隙同口径：单位被放逐前先卸下装备，
				# 避免 gear.host_uid 悬挂在已离场单位上。
				sim.detach_gear_of(int(er_u["uid"]))
				sim._banish_unit(er_u)
				sim.legend_trigger("banish_own", us, {"cid": cid})
				sim._ekko_recall_replay(us, cid, er_owner)
		_:
			sim._note_unknown_op(cid, op, "unit_t")
	sim.changed.emit()


static func _ekko_recall_replay(sim: Variant, us: int, cid: String, owner: int) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return false
	var deploy_row := int(sim.DEPLOY[us])
	if bool(sim.play_ban[us]) or not sim._confirm_unit_land_ok(us, cid, -1, deploy_row):
		sim.log_line("  「%s」：无法无视费用打出到 %s 的基地 → 保持放逐" % [
			sim.card_name(cid), sim.side_name(us)], "bad")
		return false
	# 成功打出 → 离开放逐区（与 _banish_unit 同口径：原 owner 的桶）。
	var ba: Array = sim.banished[owner]
	var at := ba.rfind(cid)
	if at >= 0:
		ba.remove_at(at)
	var new_uid = sim.uid_seq
	sim.uid_seq += 1
	var nu: Dictionary = {
		"uid": new_uid, "cid": cid, "side": us, "owner": owner,
		"col": sim._first_deploy_col(us), "row": deploy_row, "exhausted": true,
		"damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": c, "empowered": 0,
	}
	# 艾克自身「我以活跃状态进场」（active_entry）→ 活跃进场。
	if bool(sim.eff_of(cid).get("active_entry", false)):
		nu["exhausted"] = false
	sim.units.append(nu)
	sim._apply_offhand_entry(us, nu)
	sim.log_line("%s「%s」被放逐后无视费用打出到基地（%s）" % [
		sim.side_name(us), sim.card_name(cid),
		"活跃" if not bool(nu["exhausted"]) else "休眠"], "good")
	sim.legend_trigger("play_outside_hand", us, {"cid": cid})
	sim.apply_on_play(us, c, new_uid)
	sim.recompute_control()
	return true


static func _exec_copied_gear_skill(sim: Variant, us: int, cid: String, uid: int, gt: Dictionary) -> void:
	var hu = sim.unit_by_id(uid)
	var op := String(gt.get("op", ""))
	var n := int(gt.get("n", 1))
	var emp := int(hu.get("empowered", 0)) > 0
	match op:
		"gain_energy":
			var gn := n
			if emp:
				gn = int(gt.get("n_empowered", gn))
			sim.add_resource(us, gn, 0, "")
			sim.log_line("  「%s」复制装备技能 → [获得] 法力 +%d" % [sim.card_name(cid), gn], "good")
		"gain_power":
			sim.add_resource(us, 0, n, sim.power_domain_for_card(cid))
			sim.log_line("  「%s」复制装备技能 → [获得] 符能 +%d" % [sim.card_name(cid), n], "good")
		"draw":
			sim.draw_cards(us, n)
			sim.log_line("  「%s」复制装备技能 → 抽 %d 张" % [sim.card_name(cid), n], "good")
		"spawn_coin":
			sim.deploy_coin(us, false)
			sim.log_line("  「%s」复制装备技能 → 打出一个休眠「金币」" % sim.card_name(cid), "good")
		"spawn_token":
			var tm := int(gt.get("might", 1))
			var tn := String(gt.get("token_name", "随从"))
			sim._spawn_token(us, tm, tn, (gt.get("kw", {}) as Dictionary))
			sim.log_line("  「%s」复制装备技能 → 打出 %d[S]「%s」" % [
				sim.card_name(cid), tm, tn], "good")
		"buff_unit":
			if sim._spell_targets(us, false, 0, "any").is_empty():
				sim.log_line("  「%s」：没有合法目标" % sim.card_name(cid), "sys")
			else:
				sim.pending_target = {"side": us, "kind": "buff_s", "src_uid": uid,
					"cid": cid, "spell": true, "n": n}
		"debuff_unit":
			if sim._spell_targets(us, false, 0, String(gt.get("scope", "any"))).is_empty():
				sim.log_line("  「%s」：没有合法目标" % sim.card_name(cid), "sys")
			else:
				sim.pending_target = {"side": us, "kind": "debuff_s", "src_uid": uid,
					"cid": cid, "spell": true, "n": n,
					"scope": String(gt.get("scope", "any")),
					"floor": int(gt.get("floor", 0))}
		"ready_unit":
			if sim._spell_targets(us, false, 0, "any").is_empty():
				sim.log_line("  「%s」：没有合法目标" % sim.card_name(cid), "sys")
			else:
				sim.pending_target = {"side": us, "kind": "ready_unit", "src_uid": uid,
					"cid": cid, "spell": true}
		"gain_xp":
			sim.gain_xp(us, n)
			sim.log_line("  「%s」复制装备技能 → 获得 %d 经验" % [sim.card_name(cid), n], "good")
		"destroy_self":
			# 「摧毁此牌」在复制后指向新来源（黑默丁格）。
			if not hu.is_empty():
				sim.log_line("  「%s」复制装备技能 → 摧毁自身" % sim.card_name(cid), "bad")
				sim.kill_unit(hu)
		_:
			sim.log_line("  「%s」：复制的装备技能 %s 尚未支持" % [sim.card_name(cid), op], "sys")


static func _gatekeeper_targets(sim: Variant, us: int, uid: int) -> Array:
	var me = sim.unit_by_id(uid)
	if me.is_empty():
		return []
	var my_m = sim._eff_might(me)
	var out: Array = []
	for bf in range(2):
		if int(sim.control[bf]) != 1 - us:
			continue
		var foe_sum := 0
		for fu in sim.units_in_bf(1 - us, bf):
			foe_sum += sim._eff_might(fu)
		if my_m > foe_sum:
			out.append({"bf": bf, "foe_sum": foe_sum})
	return out


static func _shadow_clones_of(sim: Variant, s: int) -> Array:
	var out: Array = []
	for u in sim.units:
		if int(u["side"]) != s or not bool(u.get("is_token", false)):
			continue
		if String((u.get("card", {}) as Dictionary).get("name", "")) != "影分身":
			continue
		out.append(u)
	return out


static func _open_ekko_discard_choice(sim: Variant, uid: int, us: int, cid: String, ut: Dictionary) -> void:
	var hand: Array = sim.ps[us]["hand"]
	var opts: Array = []
	var acts: Array = []
	for i in range(hand.size()):
		var hcid := String(hand[i])
		opts.append("弃置「%s」" % sim.card_name(hcid))
		acts.append({"type": "ekko_recall_pay", "s": us, "uid": uid,
			"cid": cid, "hi": i, "skill": ut.duplicate(true)})
	opts.append("取消（不发动）")
	acts.append({"type": "ekko_recall_cancel", "s": us, "uid": uid, "cid": cid})
	sim.pending_target = {"side": us, "kind": "choice", "cid": cid, "src_uid": uid,
		"title": "艾克：弃置一张手牌以发动技能",
		"description": "费用：弃置一张手牌，支付 [1] 和 [C]。取消则本次不付款、不横置。",
		"options": opts, "option_actions": acts}
	sim.log_line("  「%s」：选择要弃置的手牌（%d 张）" % [sim.card_name(cid), hand.size()], "sys")


static func _ekko_discard_lowest(sim: Variant, s: int) -> String:
	var hand: Array = sim.ps[s]["hand"]
	if hand.is_empty():
		return ""
	var pick := 0
	var low := 1.0e30
	for i in range(hand.size()):
		var v = sim.ai_discard_value(s, String(hand[i]))
		if v < low:
			low = v
			pick = i
	var dropped := String(hand[pick])
	hand.remove_at(pick)
	sim._trash_add(s, dropped)
	sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + 1
	sim.log_line("  → AI 弃置最低价值手牌「%s」作为技能费用" % sim.card_name(dropped), "sys")
	return dropped
