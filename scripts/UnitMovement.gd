extends RefCounted
## 单位移动共享层（从 BattleSim 拆分）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。

## 解析一次单位移动：校验、支付、落位、进入战场的「当我进攻时」触发、
## 战斗挂起/收尾与移动完成后的清理（规则 319.8）。
static func move_unit_loc_impl(sim: Variant, uid: int, to_loc: String, force: bool = false) -> bool:
	var _ps0 = Time.get_ticks_usec() if sim.prof_seg else 0
	var u = sim.unit_by_id(uid)
	if u.is_empty():
		return false
	if not force and (bool(u["exhausted"]) or int(u["side"]) != sim.side):
		return false
	if not force and sim._standard_move_block_reason() != "":
		return false
	if not force:
		var valid = false
		for p in sim.reachable_locs(uid):
			if String(p["loc"]) == to_loc:
				valid = true
				break
		if not valid:
			return false
	var from = sim.loc_bf(sim.loc_of(u))
	var to = sim.loc_bf(to_loc)
	# 重力场：对手移动到此处须支付 [1] 和 [A]；付不起则这次移动无法执行。
	var move_tax = sim._move_tax_for(int(u["side"]), to)
	if not move_tax.is_empty():
		if not sim._cost_affordable(int(u["side"]), move_tax):
			sim.log_line("%s 「%s」无法支付「重力场」的移动费用 → 移动取消" % [
				sim.side_name(int(u["side"])), sim.card_name(String(u["cid"]))], "bad")
			return false
		sim._pay_single(int(u["side"]), move_tax)
		sim.log_line("  「重力场」：%s 支付 [1] 和 [A] 以移动到此战场" % [
			sim.side_name(int(u["side"]))], "sys")
	var before: int = sim.control[to] if to >= 0 else sim.NO_CTRL
	# 后巷酒吧：每当一名单位从此处向别处移动 → 本回合 [S]+1。
	if from >= 0 and sim.bf_id(from) == "ogn-277-298":
		u["buff_s"] = int(u.get("buff_s", 0)) + 1
		sim.log_line("  「后巷酒吧」：「%s」离开此处 → 本回合 [S]+1" % [
			sim.card_name(String(u["cid"]))], "good")
	var oc = int(u["col"])
	var orow = int(u["row"])
	var from_loc = sim.loc_of(u)
	var from_label = sim.loc_label(sim.loc_of(u))
	# 位置制：整个战场是一个落点，场内无坐标；显示序号由 place_unit 对齐
	sim.place_unit(u, to_loc)
	sim.fx_push("unit_move", {"uid": uid, "cid": String(u["cid"]),
		"side": int(u["side"]), "from": from_loc, "to": to_loc})
	var land_c = int(u["col"])
	var land_r = int(u["row"])
	# 标准移动的代价是横置（144.2）；效果移动（355.4.a）不是标准移动，
	# 不改变单位的活跃/休眠状态，也不触发「变为休眠时」技能。
	if not force:
		sim._exhaust_unit(u)
	sim._pseg("mv:pre", _ps0)
	var _ps1 = Time.get_ticks_usec() if sim.prof_seg else 0
	sim.log_line("%s 「%s」移动 %s → %s%s" % [
		sim.side_name(sim.side), sim.unit_name(u), from_label,
		sim.loc_label(to_loc), "" if force else " · 横置"], "")
	# 同一次移动的触发（莉莉娅起点精灵 / 远见面具独战 / 卡兹克落单…）先收集，
	# 跑完整个移动事件再一起入链；否则先入链者开窗后，后者会被 defer 到窗口之后。
	sim._move_trigger_batching = true
	sim._fire_move_triggers(sim.side, u, from, to, oc, orow)
	sim._pseg("mv:effects", _ps1)
	var _ps2 = Time.get_ticks_usec() if sim.prof_seg else 0
	# 「当我进攻时」触发组用的效果表（与 _fire_move_triggers 内部同一份；
	# 触发组抽出后需要在这里重新声明）。
	var mv_eff: Dictionary = sim.eff_of(String(u["cid"]))
	if u.has("token_eff"):
		mv_eff = mv_eff.duplicate(true)
		mv_eff.merge(u["token_eff"] as Dictionary, true)
	if to != -1 and to != from:
		var enemies = sim.units_in_bf(1 - sim.side, to)
		# 新的一次「进入战场」事件开始：若该战场没有待结算战斗，就是新的一场战斗
		#（远见面具去重按「战斗场次 + 单位」，新场次允许同一单位再次触发）。
		if not enemies.is_empty() and not sim._group_move_suppress_duel:
			sim._far_sight_begin_entry(to)
		# 沃里克：当我进攻时，摧毁此处所有已受伤的敌方单位
		if bool(sim.eff_of(String(u["cid"])).get("on_attack_destroy_injured_here", false)):
			for eu_w in enemies.duplicate():
				if int(eu_w.get("damage", 0)) > 0:
					sim.kill_unit(eu_w)
			enemies = sim.units_in_bf(1 - sim.side, to)
		# RAD [坚守]：标记被进攻战场上的敌方单位为「防守方」，供 _eff_might 结算 +[S]
		for _uu in sim.units:
			_uu["defending"] = false
			_uu["attacking"] = false
		u["attacking"] = true
		for e in enemies:
			e["defending"] = true
		# 远见面具：独自进攻/防守触发（上链后才写入 buff_s）。
		# 必须挂在这里而不是收尾点，才能和「当我移动时」触发同批入链（383.3 同时触发）；
		# 同一场战斗同一单位只触发一次由 _far_sight_bf（场次+战场+uid）保证。
		# 空场（此处无敌方）不构成战斗 → 不触发（维护者 2026-11-25 口径）。
		if not enemies.is_empty() and not sim._group_move_suppress_duel:
			sim._trigger_far_sight_solo(to)
		# 卡兹克（恐怖畸变）：敌方落单时的进攻/防守触发。
		sim._trigger_khazix_solo(to)
		# 提莫：当我防守一处战场时 → 展示牌库顶 N 张，按其中 [待命] 卡数量造成伤害
		for e in enemies:
			if not sim.units.has(e):
				continue
			var trv = int(sim.eff_of(String(e["cid"])).get("defend_reveal_ambush_damage", 0))
			if trv > 0:
				sim._teemo_reveal(int(e["side"]), to, trv)
		# 狂热粉丝：防守时摧毁自身 → 将一名进攻方单位移回其基地（原型：进攻方战力更高时发动）
		for e in enemies.duplicate():
			if not sim.units.has(e):
				continue
			if not bool(sim.eff_of(String(e["cid"])).get("on_defend_destroy_self_bounce_attacker", false)):
				continue
			if sim._eff_might(u) <= sim._eff_might(e):
				continue
			var atk_side = int(u["side"])
			sim.log_line("  「%s」防守：摧毁自身 → 将进攻方「%s」移回其基地" % [
				sim.card_name(String(e["cid"])), sim.card_name(String(u["cid"]))], "gold")
			enemies.erase(e)
			sim.kill_unit(e)
			sim.place_unit(u, sim.LOC_BASE)
			u["exhausted"] = true
			break
		# 传奇「敌方进攻此处」改为在 showdown() 开战入口统一触发
		# （_trigger_enemy_attack_bf），这样魅惑妖术等效果移入后的 323.8 开战也能触发。
		# 吉格斯：防守时「可以」摧毁一件友方装备令本回合 [S]+N。
		# 完整选择性：列出该防守方装备区的全部装备，由其控制者挑选（或放弃），
		# 挑选期间 showdown 挂起在 pending_attack，选完再收尾，保证战力加成参与对决。
		var gear_choice: Dictionary = {}
		for e in enemies:
			var dgb = int(sim.eff_of(String(e["cid"])).get("on_defend_gear_buff", 0))
			if dgb <= 0:
				continue
			var owner = int(e["side"])
			var pool: Array = sim.gear[owner]
			if pool.is_empty():
				sim.log_line("  「%s」防守：无友方装备可摧毁 → 不获得战力" % [
					sim.card_name(String(e["cid"]))], "sys")
				continue
			var g_opts: Array = []
			for g in pool:
				g_opts.append(int((g as Dictionary)["uid"]))
			gear_choice = {"side": owner, "kind": "pick_gear_destroy",
				"cid": String(e["cid"]), "src_uid": int(e["uid"]),
				"options": g_opts, "n": dgb, "finish_attack": true}
			break
		sim.log_line("  进入战场 %s（%s）" % ["A" if to == 0 else "B", sim.bf_label(to)], "")
		# 阿兹尔：当我进攻时 → **可以选择**将任意数量指示物单位移动到此处。
		# 2026-11-26：不再无条件全移；人类弹选项，AI 只带「够赢」的最小集合。
		var azir_pending = false
		if bool(mv_eff.get("on_attack_tokens_move_here", false)):
			var az_cands: Array = []
			for tu_a in sim.units.duplicate():
				if int(tu_a["side"]) != sim.side or not bool(tu_a.get("is_token", false)):
					continue
				if sim.loc_bf(sim.loc_of(tu_a)) == to:
					continue
				az_cands.append(tu_a)
			az_cands.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
			if not az_cands.is_empty():
				var az_enemy_m = 0
				for en_a in sim.units_in_bf(1 - sim.side, to):
					az_enemy_m += sim._eff_might(en_a)
				var az_my_m = 0
				for my_a in sim.units_in_bf(sim.side, to):
					az_my_m += sim._eff_might(my_a)
				var az_need = az_enemy_m - az_my_m + 1
				var az_min: Array = []
				if az_need > 0:
					var az_acc = 0
					for c_a in az_cands:
						az_min.append(int(c_a["uid"]))
						az_acc += sim._eff_might(c_a)
						if az_acc >= az_need:
							break
				var az_all_uids: Array = []
				for c_a2 in az_cands:
					az_all_uids.append(int(c_a2["uid"]))
				if (sim._human_controls(sim.side) or sim._policy_controls(sim.side)) 						and sim.pending_target.is_empty():
					# 人类：卡面写「任意数量」——指示物 ≤4 名时列出全部子集（真·自选）；
					# >4 名退化为「全移 / 够赢最小 / 不移」，避免选项爆炸。
					var az_opts: Array = []
					var az_acts: Array = []
					if az_cands.size() <= 4:
						var full_mask = (1 << az_cands.size()) - 1
						var mask_order: Array = [full_mask]
						for m_i in range(1, full_mask):
							mask_order.append(m_i)
						mask_order.append(0)
						for m_v in mask_order:
							var sub_uids: Array = []
							var sub_names: Array = []
							for bit in range(az_cands.size()):
								if (int(m_v) & (1 << bit)) != 0:
									sub_uids.append(int((az_cands[bit] as Dictionary)["uid"]))
									sub_names.append(sim.unit_name(az_cands[bit]))
							if sub_uids.is_empty():
								az_opts.append("不移动")
								az_acts.append({"type": "azir_move_skip", "s": sim.side})
							else:
								az_opts.append("移动 %d 名：%s" % [
									sub_uids.size(), "、".join(sub_names)])
								az_acts.append({"type": "azir_move_tokens", "s": sim.side, "src_uid": int(u["uid"]),
									"uids": sub_uids, "bf": to})
					else:
						az_opts.append("全部移动（%d 名）" % az_all_uids.size())
						az_acts.append({"type": "azir_move_tokens", "s": sim.side, "src_uid": int(u["uid"]),
							"uids": az_all_uids, "bf": to})
						if not az_min.is_empty() and az_min.size() < az_all_uids.size():
							az_opts.append("只移动够赢的 %d 名" % az_min.size())
							az_acts.append({"type": "azir_move_tokens", "s": sim.side, "src_uid": int(u["uid"]),
								"uids": az_min, "bf": to})
						az_opts.append("不移动")
						az_acts.append({"type": "azir_move_skip", "s": sim.side})
					sim.pending_target = {"side": sim.side, "kind": "choice",
						"cid": String(u["cid"]), "src_uid": int(u["uid"]),
						"title": "阿兹尔：要将哪些指示物移动到此战场？",
						"options": az_opts, "option_actions": az_acts}
					azir_pending = true
					sim.log_line("  「%s」进攻：可选将指示物移动到此处（%d 名可选）" % [
						sim.card_name(String(u["cid"])), az_all_uids.size()], "sys")
				else:
					# AI：有守军时只带够赢的最小集合（已赢则不带）；空场新征服才全带。
					var az_move: Array = []
					if az_enemy_m > 0:
						az_move = az_min
					elif int(sim.control[to]) != sim.side:
						az_move = az_all_uids
					for az_id in az_move:
						var az_u = sim.unit_by_id(int(az_id))
						if not az_u.is_empty():
							sim._effect_move_to(az_u, "bf%d" % to)
					if not az_move.is_empty():
						sim.log_line("  「%s」进攻：将 %d 名指示物移动到此处（够赢最小集合）" % [
							sim.card_name(String(u["cid"])), az_move.size()], "good")
						enemies = sim.units_in_bf(1 - sim.side, to)
		# 雷克塞：当我进攻时 → 展示牌库顶 2 张，可打出其中一张（单位可打到此处）
		if bool(mv_eff.get("on_attack_reveal2_play", false)):
			sim._rexai_reveal_play(sim.side, to)
			enemies = sim.units_in_bf(1 - sim.side, to)
		# OGN 沃利贝尔：进攻时对此处敌方单位分摊共 N 点伤害（结算在战斗对决之前）
		var spread = int(mv_eff.get("on_attack_spread_damage", 0))
		if spread > 0:
			sim._attack_spread_damage(sim.side, to, u, spread)
			# 分摊伤害可能摧毁部分守军 → 重新取此处敌方单位，供后续战斗判定
			enemies = sim.units_in_bf(1 - sim.side, to)
		# 腐化巨龙：进攻时可将此处任意名 ≤N[S] 的敌方单位移回其基地
		var mc_d = int(mv_eff.get("on_attack_move_enemies_to_base_max_might", 0))
		if mc_d > 0:
			var moved_d = 0
			for e_d in sim.units_in_bf(1 - sim.side, to).duplicate():
				if sim._eff_might(e_d) > mc_d:
					continue
				if not sim.shield_gate(sim.side, e_d):
					continue
				sim._move_unit_to_base(e_d)
				moved_d += 1
			if moved_d > 0:
				sim.log_line("  「%s」进攻：将此处 %d 名 ≤%d[S] 的敌方单位移回其基地" % [
					sim.card_name(String(u["cid"])), moved_d, mc_d], "good")
				enemies = sim.units_in_bf(1 - sim.side, to)
		# 蕾欧娜 / 蔚：进攻时眩晕此处一名敌方单位（人类先选目标）
		if bool(mv_eff.get("on_attack_stun_enemy", false)):
			sim._attack_stun_offer(sim.side, u, to, true)
		# 亚索：进攻时对此处一名敌方单位造成等同于我战力的伤害
		if bool(mv_eff.get("on_attack_damage_self_might", false)):
			var ys_foes = sim.units_in_bf(1 - sim.side, to)
			ys_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
			if not ys_foes.is_empty():
				var ys_t: Dictionary = ys_foes[0]
				if sim.shield_gate(sim.side, ys_t):
					var ys_d = sim._eff_might(u)
					ys_t["damage"] = int(ys_t["damage"]) + ys_d
					sim.log_line("  「%s」进攻：对「%s」造成等同战力 %d 点伤害" % [
						sim.card_name(String(u["cid"])), sim.card_name(String(ys_t["cid"])), ys_d], "bad")
					if sim._lethal_or_replacement(ys_t):
						sim.kill_unit(ys_t)
					enemies = sim.units_in_bf(1 - sim.side, to)
		# 神射海盗：进攻时对此处一名敌方单位造成 N 点伤害
		var dah = int(mv_eff.get("on_attack_damage_here", 0))
		if dah > 0:
			var dah_foes = sim.units_in_bf(1 - sim.side, to)
			dah_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
			if not dah_foes.is_empty():
				var dah_t: Dictionary = dah_foes[0]
				if sim.shield_gate(sim.side, dah_t):
					dah_t["damage"] = int(dah_t["damage"]) + dah
					sim.log_line("  「%s」进攻：对「%s」造成 %d 点伤害" % [
						sim.card_name(String(u["cid"])), sim.card_name(String(dah_t["cid"])), dah], "bad")
					if sim._lethal_or_replacement(dah_t):
						sim.kill_unit(dah_t)
					enemies = sim.units_in_bf(1 - sim.side, to)
		# 艾尼维亚：进攻时对此处所有敌方单位各造成 N 点伤害
		var dall = int(mv_eff.get("on_attack_damage_all_enemy_here", 0))
		# 雷克顿：卡面为「若你控制的符文 ≤4 枚」才触发；max_runes = 0 表示无条件
		# （其他使用同一 op 的卡不受影响）。
		var dall_cap = int(mv_eff.get("on_attack_damage_all_enemy_here_max_runes", 0))
		if dall > 0 and (dall_cap <= 0 or (sim.ps[sim.side]["rune_field"] as Array).size() <= dall_cap):
			var dall_foes: Array = sim.units_in_bf(1 - sim.side, to).duplicate()
			for dall_t in dall_foes:
				if not sim.shield_gate(sim.side, dall_t):
					continue
				dall_t["damage"] = int(dall_t["damage"]) + dall
				sim.log_line("  「%s」进攻：此处所有敌方各受 %d 点伤害（「%s」承伤 %d）" % [
					sim.card_name(String(u["cid"])), dall,
					sim.card_name(String(dall_t["cid"])), int(dall_t["damage"])], "bad")
				if sim._lethal_or_replacement(dall_t):
					sim.kill_unit(dall_t)
			enemies = sim.units_in_bf(1 - sim.side, to)
		# 斥候标兵 艾娃：进攻时支付 [C] → 从手牌正面打出带 [待命] 的牌（近似）
		if bool(mv_eff.get("on_attack_play_standby_free", false)) \
				and sim._cost_affordable(sim.side, {"power_any": 1}):
			var ava_opts: Array = []
			var ava_acts: Array = []
			for ava_i in range((sim.ps[sim.side]["hand"] as Array).size()):
				var ava_cid = String((sim.ps[sim.side]["hand"] as Array)[ava_i])
				if not bool(sim.eff_of(ava_cid).get("ambush", false)):
					continue
				if not sim._is_unit_card(ava_cid):
					continue
				ava_opts.append("打出待命牌「%s」" % sim.card_name(ava_cid))
				ava_acts.append({"type": "standby_play", "cid": ava_cid, "bf": to})
			if not ava_opts.is_empty():
				ava_opts.append("不打出")
				ava_acts.append({"type": "skip"})
				var ava_doms: Array = []
				for ava_o in ava_opts:
					ava_doms.append("" if String(ava_o) == "不打出" else "any")
				sim.pending_target = {"side": sim.side, "kind": "choice",
					"cid": String(u["cid"]), "src_uid": int(u["uid"]),
					"options": ava_opts, "option_actions": ava_acts,
					"option_power_domains": ava_doms,
					"title": "斥候标兵 艾娃：支付 [A] 打出待命牌"}
				sim.log_line("  「%s」进攻：选择是否支付 [A] 打出一张 [待命] 牌" % [
					sim.card_name(String(u["cid"]))], "sys")
		# 卢锡安：进攻时对此处一名敌方造成等同我 [强攻] 数值的伤害。
		if bool(mv_eff.get("on_attack_damage_assault_value", false)):
			var lu_av = sim._assault_value_of(u)
			var lu_foes = sim.units_in_bf(1 - sim.side, to)
			if lu_av > 0 and not lu_foes.is_empty():
				var lu_t: Dictionary = lu_foes[0]
				for lu_f in lu_foes:
					if sim._eff_might(lu_f) > sim._eff_might(lu_t):
						lu_t = lu_f
				if sim.shield_gate(sim.side, lu_t):
					lu_t["damage"] = int(lu_t["damage"]) + lu_av
					sim.log_line("  「%s」进攻：[强攻] 数值 %d → 对「%s」造成 %d 点伤害" % [
						sim.card_name(String(u["cid"])), lu_av,
						sim.card_name(String(lu_t["cid"])), lu_av], "bad")
					if sim._lethal_or_replacement(lu_t):
						sim.kill_unit(lu_t)
					enemies = sim.units_in_bf(1 - sim.side, to)
		# 奎桑提：进攻或防守时 → 此处一名友方本回合 [坚守] 数值翻倍。
		if bool(mv_eff.get("on_attack_defend_double_defender", false)):
			var qs_pick: Dictionary = {}
			for qs_u in sim.units_in_bf(sim.side, to):
				var qs_dv = int(sim.kw_of(qs_u).get("defender", 0)) \
					+ int(qs_u.get("defender_s", 0))
				if qs_pick.is_empty() or qs_dv > int(sim.kw_of(qs_pick).get("defender", 0)) \
						+ int(qs_pick.get("defender_s", 0)):
					qs_pick = qs_u
			if not qs_pick.is_empty():
				var qs_dbl = int(sim.kw_of(qs_pick).get("defender", 0)) \
					+ int(qs_pick.get("defender_s", 0))
				if qs_dbl > 0:
					qs_pick["defender_s"] = int(qs_pick.get("defender_s", 0)) + qs_dbl
					sim.log_line("  「%s」：「%s」本回合 [坚守] 数值翻倍（+%d）" % [
						sim.card_name(String(u["cid"])), sim.card_name(String(qs_pick["cid"])),
						qs_dbl], "good")
		# 巴凯收割者：进攻时可选支付 [C] → 本回合 [强攻N]
		var apa: Dictionary = mv_eff.get("attack_pay_assault", {})
		if not apa.is_empty():
			var apa_cost = {"power": int(apa.get("power", 1)),
				"domain": sim.domain_key_of(u.get("card", {}))}
			if sim._cost_affordable(sim.side, apa_cost, false, true):
				sim._pay_single(sim.side, apa_cost, "", true)
				sim.sync_rune_counters(sim.side)
				u["assault_s"] = int(u.get("assault_s", 0)) + int(apa.get("n", 2))
				sim.log_line("  「%s」进攻：支付 [C] → 本回合 [强攻%d]" % [
					sim.card_name(String(u["cid"])), int(apa.get("n", 2))], "good")
			else:
				sim.log_line("  「%s」进攻：付不起 [C] → 不获得 [强攻]" % [
					sim.card_name(String(u["cid"]))], "sys")
		# 暮光狂舞者：进攻时让另一名友方单位变为活跃（选最强休眠友方）
		if bool(mv_eff.get("on_attack_ready_ally", false)):
			var ra_pick: Dictionary = {}
			for ra_u in sim.units:
				if int(ra_u["side"]) != sim.side or int(ra_u["uid"]) == int(u["uid"]):
					continue
				if not bool(ra_u.get("exhausted", false)):
					continue
				if ra_pick.is_empty() or sim._eff_might(ra_u) > sim._eff_might(ra_pick):
					ra_pick = ra_u
			if ra_pick.is_empty():
				sim.log_line("  「%s」进攻：没有其他休眠友方 → 不唤醒" % [
					sim.card_name(String(u["cid"]))], "sys")
			else:
				ra_pick["exhausted"] = false
				sim._on_unit_ready(ra_pick)
				sim.log_line("  「%s」进攻 → 让「%s」变为活跃" % [
					sim.card_name(String(u["cid"])), sim.card_name(String(ra_pick["cid"]))], "good")
		# 沙丘亚龙：进攻时此处有处于活跃状态的敌方 → 本回合 [S]+N
		var db_ready = int(mv_eff.get("on_attack_buff_if_enemy_ready", 0))
		if db_ready > 0:
			for dr in sim.units_in_bf(1 - sim.side, to):
				if not bool(dr.get("exhausted", false)):
					u["buff_s"] = int(u.get("buff_s", 0)) + db_ready
					sim.log_line("  「%s」进攻：此处有活跃敌方 → 本回合 [S]+%d（现 %d）" % [
						sim.card_name(String(u["cid"])), db_ready, sim._eff_might(u)], "good")
					break
		# UNL Daisy!：进攻时若你的单位合计具有全部四种标签 → 眩晕此处一名敌方单位
		if bool(mv_eff.get("on_attack_stun_if_all_tags", false)):
			var need_tags: Array = ["Bird", "Cat", "Dog", "Poro"]
			var have_tags = {}
			for tg_u in sim.units:
				if int(tg_u["side"]) != sim.side:
					continue
				for tg in (((tg_u.get("card", {}) as Dictionary).get("tags", [])) as Array):
					have_tags[String(tg)] = true
			var all_tags = true
			for nt in need_tags:
				if not have_tags.has(String(nt)):
					all_tags = false
					break
			if not all_tags:
				sim.log_line("  「%s」进攻：你的单位未集齐四种标签 → 不眩晕" % [
					sim.card_name(String(u["cid"]))], "sys")
			else:
				var da_foes = sim.units_in_bf(1 - sim.side, to)
				da_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
				if not da_foes.is_empty() and sim.shield_gate(sim.side, da_foes[0]):
					(da_foes[0] as Dictionary)["stunned"] = true
					sim.log_line("  「%s」进攻：四种标签齐备 → 眩晕「%s」" % [
						sim.card_name(String(u["cid"])),
						sim.card_name(String(da_foes[0]["cid"]))], "bad")
		# UNL 厄塔汗：进攻时防守方必须摧毁其在此处的一名单位
		if bool(mv_eff.get("on_attack_defender_sacrifice", false)):
			var sac_foes = sim.units_in_bf(1 - sim.side, to)
			if sac_foes.is_empty():
				sim.log_line("  「%s」进攻：此处没有防守单位 → 无需摧毁" % [
					sim.card_name(String(u["cid"]))], "sys")
			else:
				sac_foes.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
				var sac_v: Dictionary = sac_foes[0]
				sim.log_line("  「%s」进攻：防守方摧毁此处一名单位「%s」" % [
					sim.card_name(String(u["cid"])), sim.card_name(String(sac_v["cid"]))], "bad")
				sim.kill_unit(sac_v)
				enemies = sim.units_in_bf(1 - sim.side, to)
		# UNL 冰谷弓箭手：进攻时可支付 [1] → 此处一名单位本回合 [S]-N（原型取敌方最强）
		var pay_db: Dictionary = mv_eff.get("on_attack_pay_debuff_here", {})
		if not pay_db.is_empty() and sim._cost_affordable(sim.side, pay_db.get("cost", {})):
			var db_foes = sim.units_in_bf(1 - sim.side, to)
			db_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
			if not db_foes.is_empty():
				if sim.ui_reactions and not sim._ai_decides(sim.side):
					var dbo: Array = []
					var dba: Array = []
					var dbn0 = int(pay_db.get("n", 1))
					for dbf in db_foes:
						dbo.append("对「%s」[S]-%d" % [
							sim.card_name(String(dbf["cid"])), dbn0])
						dba.append({"type": "pay_debuff", "uid": int(dbf["uid"]),
							"n": dbn0, "cost": pay_db.get("cost", {}),
							"floor": sim._power_floor_of(String(u["cid"]))})
					dbo.append("不支付")
					dba.append({"type": "skip"})
					sim.pending_target = {"side": sim.side, "kind": "choice",
						"cid": String(u["cid"]), "src_uid": int(u["uid"]),
						"title": "冰谷弓箭手：支付费用选择目标",
						"options": dbo, "option_actions": dba}
					sim.log_line("  「%s」进攻：选择是否支付并指定目标" % [
						sim.card_name(String(u["cid"]))], "sys")
				elif sim.shield_gate(sim.side, db_foes[0]):
					sim._pay_cost(sim.side, pay_db.get("cost", {}))
					var db_n = int(pay_db.get("n", 1))
					var db_t: Dictionary = db_foes[0]
					db_t["buff_s"] = int(db_t.get("buff_s", 0)) - db_n
					var db_fl = sim._power_floor_of(String(u["cid"]))
					if db_fl > 0 and int(sim._base_card_might(db_t)) + int(db_t.get("buff_s", 0)) < db_fl:
						db_t["buff_s"] = db_fl - int(sim._base_card_might(db_t))
					sim.log_line("  「%s」进攻：支付费用 → 「%s」本回合 [S]-%d（现 %d）" % [
						sim.card_name(String(u["cid"])), sim.card_name(String(db_t["cid"])), db_n,
						sim._eff_might(db_t)], "bad")
		# UNL 悚悚魄罗：进攻时可支付 [1] → 将此处一名敌方单位移回其基地
		var pay_mv: Dictionary = mv_eff.get("on_attack_pay_move_enemy_base", {})
		if not pay_mv.is_empty() and sim._cost_affordable(sim.side, pay_mv.get("cost", {})):
			var pm_foes = sim.units_in_bf(1 - sim.side, to)
			if not pm_foes.is_empty() and sim.shield_gate(sim.side, pm_foes[0]):
				sim._pay_cost(sim.side, pay_mv.get("cost", {}))
				sim._move_unit_to_base(pm_foes[0])
				sim.log_line("  「%s」进攻：支付费用 → 将「%s」移回其基地" % [
					sim.card_name(String(u["cid"])), sim.card_name(String(pm_foes[0]["cid"]))], "good")
				enemies = sim.units_in_bf(1 - sim.side, to)
		# 锐雯：进攻时按身上每件武装对此处一名敌方单位造成 2 点伤害
		var dpa = int(mv_eff.get("on_attack_damage_per_attached", 0))
		if dpa > 0:
			var arms = sim.gear_of_unit(int(u["uid"])).size()
			var rv_foes = sim.units_in_bf(1 - sim.side, to)
			rv_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
			if arms > 0 and not rv_foes.is_empty():
				var rv_t: Dictionary = rv_foes[0]
				var rv_d = dpa * arms
				if sim.shield_gate(sim.side, rv_t):
					rv_t["damage"] = int(rv_t["damage"]) + rv_d
					sim.log_line("  「%s」进攻：%d 件武装 → 对「%s」造成 %d 点伤害" % [
						sim.card_name(String(u["cid"])), arms,
						sim.card_name(String(rv_t["cid"])), rv_d], "bad")
					if sim._lethal_or_replacement(rv_t):
						sim.kill_unit(rv_t)
					enemies = sim.units_in_bf(1 - sim.side, to)
		# 影分身：进攻时可从废牌堆放逐一名单位 → 本回合 [强攻4]
		# 触发式技能默认上链（383.3）；与同一次移动的其他触发一起入链，链结算后才放逐/加战力。
		var bta = int(mv_eff.get("on_attack_banish_trash_assault", 0))
		if bta > 0:
			var trash_u: Array = []
			for tc in (sim.ps[sim.side]["trash"] as Array):
				if sim.primary_type(sim.cards.get(String(tc), {})) == sim.CT_UNIT:
					trash_u.append(String(tc))
			if trash_u.is_empty():
				sim.log_line("  「%s」进攻：废牌堆没有单位牌 → 不获得 [强攻]" % [
					sim.unit_name(u)], "sys")
			elif sim._use_trigger_chain() and sim._human_controls(sim.side) and not sim._ai_decides(sim.side):
				# 卡面原文是「你可以选择」：人类先选放逐哪张（或放弃），选完再上链。
				var scb_counts = {}
				var scb_order: Array = []
				for tc2_v in trash_u:
					var tc2 = String(tc2_v)
					if not scb_counts.has(tc2):
						scb_counts[tc2] = 0
						scb_order.append(tc2)
					scb_counts[tc2] = int(scb_counts[tc2]) + 1
				var scb_opts: Array = []
				var scb_acts: Array = []
				var scb_cids: Array = []
				var scb_caps: Array = []
				for tc3_v in scb_order:
					var tc3 = String(tc3_v)
					var n3 = int(scb_counts[tc3])
					scb_opts.append("放逐「%s」%s → 本回合 [强攻%d]" % [
						sim.card_name(tc3), (" ×%d" % n3) if n3 > 1 else "", bta])
					scb_acts.append({"type": "shadow_clone_banish",
						"uid": int(u["uid"]), "cid": tc3, "n": bta})
					scb_cids.append(tc3)
					scb_caps.append("放逐" + ((" ×%d" % n3) if n3 > 1 else ""))
				scb_opts.append("不放逐（不获得 [强攻]）")
				scb_acts.append({"type": "skip"})
				scb_cids.append("")
				scb_caps.append("")
				sim.pending_target = {"side": sim.side, "kind": "choice",
					"cid": "ven-t05", "src_uid": int(u["uid"]),
					"options": scb_opts, "option_actions": scb_acts,
					"option_cids": scb_cids, "option_captions": scb_caps,
					"title": "影分身：是否放逐废牌堆的一名单位？",
					"description": "你可以选择从废牌堆中放逐一名单位：若如此做，本回合获得 [强攻4]；也可以选择不放逐。"}
				sim.log_line("  「影分身」进攻：选择要放逐的废牌堆单位（可放弃）", "sys")
			elif sim._use_trigger_chain():
				# AI / 策略：自动选第一张，触发上链（AI 共用决策口径）。
				var scb_cid = String(trash_u[0])
				sim._place_trigger_items([{"owner": sim.side, "cid": "ven-t05",
					"display_cid": "ven-t05",
					"kind": "shadow_clone_banish_assault",
					"payload": {"side": sim.side, "uid": int(u["uid"]),
						"banish_cid": scb_cid, "n": bta}}])
				sim.log_line("  「%s」进攻：放逐废牌堆「%s」的触发进入结算链" % [
					sim.unit_name(u), sim.card_name(scb_cid)], "sys")
			else:
				var bc2 = String(trash_u[0])
				var at2 = (sim.ps[sim.side]["trash"] as Array).find(bc2)
				if at2 >= 0:
					(sim.ps[sim.side]["trash"] as Array).remove_at(at2)
				sim.to_banish(sim.side, bc2)
				u["assault_s"] = int(u.get("assault_s", 0)) + bta
				sim.log_line("  「%s」进攻：放逐废牌堆的「%s」→ 本回合 [强攻%d]" % [
					sim.unit_name(u), sim.card_name(bc2), bta], "good")
		# 凯南：当我进攻时，可支付 [2] 眩晕此处一名敌方单位
		var ps_n = int(mv_eff.get("attack_pay_stun", 0))
		if ps_n > 0 and sim.available_energy(sim.side) >= ps_n:
			sim._attack_pay_stun_offer(sim.side, u, to, ps_n)
		# 卡兹克：当我进攻时，可消耗 N 经验 → 对此处一名敌方单位造成等同我战力的伤害
		# 触发式技能默认上链；经验与伤害在链结算时才执行。
		var axp = int(mv_eff.get("attack_pay_xp_damage_might", 0))
		var kz_choice_open = false
		if axp > 0 and int(sim.xp[sim.side]) >= axp:
			if sim._use_trigger_chain() and sim._human_controls(sim.side) and not sim._ai_decides(sim.side):
				# 「你可以选择消耗 N 经验」：先问玩家；效果选定后上链。
				sim.pending_target = {"side": sim.side, "kind": "choice",
					"cid": String(u["cid"]), "src_uid": int(u["uid"]),
					"options": [
						"消耗 %d 经验：对此处一名敌方单位造成等同我战力的伤害" % axp,
						"不消耗经验",
					],
					"option_actions": [
						{"type": "khazix_attack_pay", "side": sim.side,
							"uid": int(u["uid"]), "bf": to, "xp": axp},
						{"type": "khazix_attack_skip"},
					],
					"title": "卡兹克：是否消耗经验造成伤害？"}
				kz_choice_open = true
				sim.log_line("  「%s」进攻：选择是否消耗 %d 经验造成伤害" % [
					sim.card_name(String(u["cid"])), axp], "sys")
			elif sim._use_trigger_chain():
				sim._place_trigger_items([{
					"owner": sim.side, "cid": String(u["cid"]),
					"kind": "khazix_attack_xp",
					"payload": {"side": sim.side, "uid": int(u["uid"]),
						"bf": to, "xp": axp},
				}])
				sim.log_line("  「%s」进攻：消耗 %d 经验的伤害触发进入结算链" % [
					sim.card_name(String(u["cid"])), axp], "sys")
			else:
				var axp_foes = sim.units_in_bf(1 - sim.side, to)
				axp_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
				if not axp_foes.is_empty():
					var at_xp: Dictionary = axp_foes[0]
					if sim.shield_gate(sim.side, at_xp):
						sim.xp[sim.side] = int(sim.xp[sim.side]) - axp
						var dm_x = sim._eff_might(u)
						at_xp["damage"] = int(at_xp["damage"]) + dm_x
						sim.log_line("  「%s」进攻：消耗 %d 经验 → 对「%s」造成 %d 点伤害" % [
							sim.card_name(String(u["cid"])), axp, sim.card_name(String(at_xp["cid"])), dm_x], "bad")
						if sim._lethal_or_replacement(at_xp):
							sim.kill_unit(at_xp)
						enemies = sim.units_in_bf(1 - sim.side, to)
		if not kz_choice_open:
			# 安蓓萨：[已强化] 当我进攻时 → 摧毁此处一名战力低于我的敌方单位
			if sim.is_empowered(u) and bool(sim.kw_of(u).get("on_attack_destroy_below_self", false)):
				var below_e = sim.units_in_bf(1 - sim.side, to)
				below_e.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
				for bu in below_e:
					if sim._eff_might(bu) < sim._eff_might(u) and sim.shield_gate(sim.side, bu):
						sim.log_line("  「%s」进攻：摧毁此处战力更低的「%s」（%d < %d）" % [
							sim.card_name(String(u["cid"])), sim.card_name(String(bu["cid"])),
							sim._eff_might(bu), sim._eff_might(u)], "bad")
						sim.kill_unit(bu)
						break
				enemies = sim.units_in_bf(1 - sim.side, to)
			# SFD 芮尔：进攻时可免费打出并装配一件法力 ≤2 的装备
			if int(mv_eff.get("on_attack_play_gear_free_max", -1)) >= 0:
				sim._try_attack_free_gear(sim.side, u, int(mv_eff["on_attack_play_gear_free_max"]))
		# 「当我进攻时」触发先于对决结算（崔斯特展示符文可能需选目标 → 挂起 showdown）
		var held = azir_pending or kz_choice_open or sim._attack_reveal_rune(u, to)
		# RAD [缴械]：进攻触发，每次战斗首次进攻时使此处敌方单位本回合[S]-N
		if not held:
			held = sim.trigger_disarm(u, to)
		# 吉格斯选装备：挂到 pending_target，与「当我进攻时」共用 showdown 挂起机制
		if not held and not gear_choice.is_empty():
			sim.pending_target = gear_choice
			held = true
			sim.log_line("  「%s」：防守方可选一件友方装备摧毁以换取本回合 [S]+%d" % [
				sim.card_name(String(gear_choice["cid"])), int(gear_choice["n"])], "sys")
		# 进攻触发里的「选择」浮层（艾娃 / 其他选择项）同样要挂起 showdown
		if not held and not sim.pending_target.is_empty():
			held = true
		# 本次移动的全部同时触发统一入链（有 pending 选择时 _place_trigger_items 会照常 defer）。
		sim._flush_move_triggers()
		if held:
			sim.pending_attack = {"bf": to, "atk": sim.side, "before": before,
				"has_enemy": not enemies.is_empty()}
		elif not sim._group_move_suppress_duel:
			# fs_fresh=false：本次进入的远见面具触发已在上面结算过，收尾不许重算。
			sim._finish_attack_entry(to, sim.side, before, not enemies.is_empty(), false)
	# 非战斗路径（回基地 / 同战场内移动）也要收口本次移动的触发收集。
	sim._flush_move_triggers()
	# 移动完成后触发清理（规则 319.8 + 323）。
	sim._pseg("mv:attack", _ps2)
	var _ps3 = Time.get_ticks_usec() if sim.prof_seg else 0
	sim.request_cleanup(sim.CLEANUP_REASON_MOVE)
	sim._pseg("mv:cleanup", _ps3)
	sim.changed.emit()
	return true


## 移动后的「当我移动时」触发组：标准移动与效果移动共用。
## from/to 为战场下标（-1 = 基地）；oc/orow 是移动前的格子（跟随判定用）。
## 实现从 `_fire_move_triggers` 逐行搬移；入口 wrapper 仍在 BattleSim。
static func fire_move_triggers(sim: Variant, side: int, u: Dictionary, from: int, to: int,
		oc: int, orow: int) -> void:
	var land_c = int(u["col"])
	var land_r = int(u["row"])
	# 沃利贝尔：每当对手移动单位到我不在的其他战场 → 你抽一张牌
	if to >= 0 and from != to:
		for wb_u in sim.units:
			if int(wb_u["side"]) != 1 - side:
				continue
			if not bool(sim.eff_of(String(wb_u["cid"])).get("on_opp_move_other_bf_draw", false)):
				continue
			var wb_bf = sim.bf_of(int(wb_u["col"]), int(wb_u["row"]))
			if wb_bf >= 0 and wb_bf != to:
				sim.draw_cards(1 - side, 1)
				sim.log_line("  「%s」：对手移动单位到其他战场 → 抽 1 张" % [
					sim.card_name(String(wb_u["cid"]))], "good")
				break
	# UNL 妮菈：当我移动时，获得经验
	var mv_xp = int(sim.eff_of(String(u["cid"])).get("on_move_gain_xp", 0))
	if mv_xp > 0:
		sim.gain_xp(side, mv_xp)
	# SFD 寻宝猎人：每当我移动时 → 打出一个休眠「金币」
	var mv_coin = int(sim.eff_of(String(u["cid"])).get("on_move_coin", 0))
	if mv_coin > 0:
		for _mci in range(mv_coin):
			sim.deploy_coin(side, false)
		sim.log_line("  「%s」移动 → 打出 %d 个休眠「金币」" % [
			sim.card_name(String(u["cid"])), mv_coin], "good")
	# SFD 天角牧者：每当我移动时 → 抽 N 张
	var mv_draw_any = int(sim.eff_of(String(u["cid"])).get("on_move_draw", 0))
	if mv_draw_any > 0:
		sim.draw_cards(side, mv_draw_any)
		sim.log_line("  「%s」移动 → 抽 %d 张" % [
			sim.card_name(String(u["cid"])), mv_draw_any], "good")
	# UNL 第 17 批 彗：「当我移动时，抽一张牌，然后弃置一张手牌」，随后按被弃
	# 卡牌类型分支（法术→再抽 1；装备→唤醒至多 2 枚符文；单位→我本回合 [S]+3）
	if bool(sim.eff_of(String(u["cid"])).get("on_move_comet", false)):
		sim._comet_on_move(side, u)
	# UNL 第 17 批 峡谷先锋：「当我移动至一处战场时」看顶 3 张——展示 1 名单位
	# 抽取，其余回收（跨战场判定：同战场内换格不算「移动至一处战场」）
	if bool(sim.eff_of(String(u["cid"])).get("on_move_predict3", false)) \
			and to >= 0 and from != to:
		sim._apply_spell(side, String(u["cid"]),
			[{"op": "peek_pick", "n": 3, "only_unit": true}])
	# UNL 莉莉娅：当我移动时 → 在我移动的起点位置打出一名 3[S]「精灵」（[瞬息]）
	# 触发式技能默认上链，给对手响应机会（383.3 / 项目口径）。
	var mv_spawn_o: Dictionary = sim.eff_of(String(u["cid"])).get("on_move_spawn_token_origin", {})
	if not mv_spawn_o.is_empty():
		var mo_bf = from
		var mo_n = int(mv_spawn_o.get("n", 1))
		if sim._use_trigger_chain():
			sim._place_trigger_items([{
				"owner": side, "cid": String(u["cid"]),
				"kind": "move_spawn_token_origin",
				"payload": {"side": side, "bf": mo_bf, "n": mo_n,
					"might": int(mv_spawn_o.get("might", 3)),
					"token_name": String(mv_spawn_o.get("token_name", "精灵")),
					"active": bool(mv_spawn_o.get("active", false)),
					"fleeting": bool(mv_spawn_o.get("fleeting", true))},
			}])
			sim.log_line("  「%s」移动 → 起点打出「%s」（上链）" % [
				sim.card_name(String(u["cid"])),
				String(mv_spawn_o.get("token_name", "精灵"))], "good")
		else:
			for _mo in range(mo_n):
				if mo_bf >= 0:
					sim._spawn_token_at(side, int(mv_spawn_o.get("might", 3)), mo_bf,
						bool(mv_spawn_o.get("active", false)),
						String(mv_spawn_o.get("token_name", "精灵")), {},
						bool(mv_spawn_o.get("fleeting", true)))
				else:
					sim._spawn_token(side, int(mv_spawn_o.get("might", 3)),
						String(mv_spawn_o.get("token_name", "精灵")), {},
						bool(mv_spawn_o.get("active", false)),
						bool(mv_spawn_o.get("fleeting", true)))
			sim.log_line("  「%s」移动 → 起点打出 %d 名 %d[S]「%s」" % [
				sim.card_name(String(u["cid"])), mo_n, int(mv_spawn_o.get("might", 3)),
				String(mv_spawn_o.get("token_name", "精灵"))], "good")
	# SFD 学徒铁匠：移动时展示牌库顶；装备牌入手，否则回收（放回主牌堆底）
	if bool(sim.eff_of(String(u["cid"])).get("on_move_reveal_top_gear_draw", false)):
		var dk_g: Array = sim.ps[side]["deck"]
		if dk_g.is_empty():
			sim.log_line("  「%s」移动：主牌堆为空 → 无法展示" % sim.card_name(String(u["cid"])), "sys")
		else:
			var top_g = String(dk_g.pop_back())
			if sim.primary_type(sim.cards.get(top_g, {})) == sim.CT_GEAR:
				(sim.ps[side]["hand"] as Array).append(top_g)
				sim._mark_drawn(side, top_g)
				sim.log_line("  「%s」移动：展示牌库顶「%s」→ 装备牌，加入手牌" % [
					sim.card_name(String(u["cid"])), sim.card_name(top_g)], "good")
			else:
				(sim.ps[side]["deck"] as Array).push_front(top_g)
				sim.log_line("  「%s」移动：展示牌库顶「%s」→ 非装备牌，回收（放回牌库底）" % [
					sim.card_name(String(u["cid"])), sim.card_name(top_g)], "sys")
				sim._on_cards_recycled(side, 1)
	# 帕卡监护者：当我移动时，展示牌库顶；单位牌入手，否则进废牌堆并本回合 [S]+2
	if bool(sim.eff_of(String(u["cid"])).get("on_move_reveal_top_unit_draw", false)):
		var dk_p: Array = sim.ps[side]["deck"]
		if dk_p.is_empty():
			sim.log_line("  「%s」移动：主牌堆为空 → 无法展示" % sim.card_name(String(u["cid"])), "sys")
		else:
			var top_p = String(dk_p.pop_back())
			if sim._is_unit_card(top_p):
				(sim.ps[side]["hand"] as Array).append(top_p)
				sim._mark_drawn(side, top_p)
				sim.log_line("  「%s」移动：展示牌库顶「%s」→ 单位牌，加入手牌" % [
					sim.card_name(String(u["cid"])), sim.card_name(top_p)], "good")
			else:
				(sim.ps[side]["trash"] as Array).append(top_p)
				u["buff_s"] = int(u.get("buff_s", 0)) + 2
				sim.log_line("  「%s」移动：展示牌库顶「%s」→ 非单位牌，置入废牌堆；本回合 [S]+2" % [
					sim.card_name(String(u["cid"])), sim.card_name(top_p)], "good")
	# UNL 气势逼人的挑战者：移动时可将此处一名战力更低的敌方单位推到另一战场
	if to != -1 and to != from and bool(sim.eff_of(String(u["cid"])).get("on_move_push_enemy_below", false)):
		sim._push_weak_enemy(u, to)
	# SFD 猎海小队：从一处战场向其他位置移动 → 本回合 [S]+2
	# eff_of 已缓存且以下只读；只有指示物需要合并内嵌效果时才复制。
	var mv_eff: Dictionary = sim.eff_of(String(u["cid"]))
	if u.has("token_eff"):
		mv_eff = mv_eff.duplicate(true)
		mv_eff.merge(u["token_eff"] as Dictionary, true)
	if from != -1 and int(mv_eff.get("on_move_from_bf_buff_s", 0)) > 0:
		u["buff_s"] = int(u.get("buff_s", 0)) + int(mv_eff["on_move_from_bf_buff_s"])
		sim.log_line("  「%s」从战场移出 → 本回合 [S]+%d（现 %d）" % [
			sim.card_name(String(u["cid"])), int(mv_eff["on_move_from_bf_buff_s"]), sim._eff_might(u)], "good")
	# VEN 阿卡丽：移动到一处战场 → 本回合 [S]+N
	if to != -1 and to != from and int(mv_eff.get("on_move_to_bf_buff_s", 0)) > 0:
		u["buff_s"] = int(u.get("buff_s", 0)) + int(mv_eff["on_move_to_bf_buff_s"])
		sim.log_line("  「%s」移动到战场 → 本回合 [S]+%d（现 %d）" % [
			sim.card_name(String(u["cid"])), int(mv_eff["on_move_to_bf_buff_s"]), sim._eff_might(u)], "good")
	# SFD 绸舞士：移动到一处战场 → 另一名友方本回合 [S]+N
	if to != -1 and to != from and int(mv_eff.get("on_move_to_bf_buff_other", 0)) > 0:
		var bo_best: Dictionary = {}
		for u_bo in sim.units:
			if int(u_bo["side"]) != side or int(u_bo["uid"]) == int(u["uid"]):
				continue
			if bo_best.is_empty() or sim._eff_might(u_bo) > sim._eff_might(bo_best):
				bo_best = u_bo
		if not bo_best.is_empty():
			bo_best["buff_s"] = int(bo_best.get("buff_s", 0)) + int(mv_eff["on_move_to_bf_buff_other"])
			sim.log_line("  「%s」移动到战场 → 「%s」本回合 [S]+%d" % [
				sim.card_name(String(u["cid"])), sim.card_name(String(bo_best["cid"])),
				int(mv_eff["on_move_to_bf_buff_other"])], "good")
	# SFD 卡银娜：移动到一处战场 → 在此处打出 N 名 1[S]「随从」
	if to != -1 and to != from and int(mv_eff.get("on_move_to_bf_spawn_tokens", 0)) > 0:
		for _kt in range(int(mv_eff["on_move_to_bf_spawn_tokens"])):
			sim._spawn_token_at(side, 1, to, false)
	# SFD 先锋之眼：所装配的单位移动 → 在此处打出 1[S]「随从」。
	# 触发式技能上链；「此处」按规则 359.3.f.2 在结算时检查来源当前位置，
	# 若单位已被弹回/摧毁（装备已卸下），则不生成。
	for g_mv_v in (sim.gear[side] as Array):
		var g_mv: Dictionary = g_mv_v
		if int(g_mv.get("host_uid", -1)) != int(u["uid"]):
			continue
		var gsp: Variant = sim.gear_eff_of(g_mv).get("on_host_move_spawn_token", {})
		if not (gsp is Dictionary) or (gsp as Dictionary).is_empty():
			continue
		var gsp_d: Dictionary = gsp
		if sim._use_trigger_chain():
			sim._place_trigger_items([{
				"owner": side, "cid": "sfd-153-221",
				"kind": "gear_host_move_spawn",
				"payload": {"side": side, "gear_uid": int(g_mv["uid"]),
					"host_uid": int(u["uid"]), "spec": gsp_d.duplicate(true)},
			}])
			sim.log_line("  「先锋之眼」：装配单位移动 → 在此处打出「随从」（上链）", "good")
		else:
			sim._resolve_gear_host_move_spawn(side, int(g_mv["uid"]),
				int(u["uid"]), gsp_d)
	# 厄运小姐：每回合首次移动 → 让一个其他休眠的物体变为活跃（单位 / 传奇 / 符文）
	if to != -1 and to != from \
			and bool(mv_eff.get("on_move_first_ready_other", false)) \
			and int(u.get("move_ready_turn", -1)) != sim.turn:
		u["move_ready_turn"] = sim.turn
		var mr_opts: Array = []
		var mr_acts: Array = []
		for mr_u in sim.units:
			if int(mr_u["side"]) != side or int(mr_u["uid"]) == int(u["uid"]):
				continue
			if not bool(mr_u.get("exhausted", false)):
				continue
			mr_opts.append("单位「%s」" % sim.card_name(String(mr_u["cid"])))
			mr_acts.append({"type": "ready_unit", "uid": int(mr_u["uid"])})
		if side < sim.legend_ready.size() and not bool(sim.legend_ready[side]):
			mr_opts.append("传奇")
			mr_acts.append({"type": "ready_legend"})
		var mr_has_rune = false
		for mr_r in (sim.ps[side]["rune_field"] as Array):
			if bool((mr_r as Dictionary).get("exhausted", false)):
				mr_has_rune = true
				break
		if mr_has_rune:
			mr_opts.append("一枚符文")
			mr_acts.append({"type": "ready_rune", "n": 1})
		if mr_opts.is_empty():
			sim.log_line("  「%s」首次移动：没有可唤醒的其他物体" % sim.card_name(String(u["cid"])), "sys")
		else:
			mr_opts.append("不唤醒")
			mr_acts.append({"type": "skip"})
			sim.pending_target = {"side": side, "kind": "choice",
				"cid": String(u["cid"]), "src_uid": int(u["uid"]),
				"options": mr_opts, "option_actions": mr_acts,
				"title": "厄运小姐：让一个其他休眠物体变为活跃"}
			sim.log_line("  「%s」首次移动 → 选择让一个其他休眠物体变为活跃" % [
				sim.card_name(String(u["cid"]))], "sys")
	# UNL 树根先生：移动至一处战场 → 获得 2 经验
	if to != -1 and to != from and int(mv_eff.get("on_move_to_bf_gain_xp", 0)) > 0:
		sim.gain_xp(side, int(mv_eff["on_move_to_bf_gain_xp"]))
		sim.log_line("  「%s」移动至战场 → 获得 %d 经验" % [
			sim.card_name(String(u["cid"])), int(mv_eff["on_move_to_bf_gain_xp"])], "good")
	# UNL 诱人仙灵：移动到一处战场 → 「你可以选择」将一名敌方单位拉到该战场
	# （卡面不限制来源：基地与其他战场的敌方单位都可拉；已在该战场的无需移动）
	# （人类侧挂真实选目标待决，目标弹窗列出全部合法敌方；取消待决 = 不拉）
	if to != -1 and to != from and bool(mv_eff.get("on_move_to_bf_pull_enemy", false)):
		var pull_cands: Array = []
		for pv in sim.units:
			if int(pv["side"]) == side:
				continue
			var pv_bf = sim.bf_of(int(pv["col"]), int(pv["row"]))
			if pv_bf == to:
				continue
			if not sim.shield_affordable(side, pv):
				continue
			pull_cands.append(pv)
		var pull_v: Dictionary = {}
		for pv3 in pull_cands:
			if pull_v.is_empty() or sim._eff_might(pv3) > sim._eff_might(pull_v):
				pull_v = pv3
		if pull_v.is_empty():
			sim.log_line("  「%s」移动到战场：没有可拉动的敌方单位（含基地）→ 不触发" % [
				sim.card_name(String(u["cid"]))], "sys")
		elif (not sim.ui_reactions or (sim.mode == "AI" and (sim._ai_side_of(side)))) \
				or not sim.pending_target.is_empty():
			# AI / 无头回归 / 已有待决浮层：只在「拉过来能打赢 / 能拆对手据守」时拉，
			# 不再无条件拉最强一名（2026-11-24 战报：把强敌拉进自己弱势战场送头）。
			var ai_pull: Dictionary = {}
			for pv4 in pull_cands:
				if sim._ai_should_pull(side, to, pv4):
					if ai_pull.is_empty() or sim._eff_might(pv4) > sim._eff_might(ai_pull):
						ai_pull = pv4
			if ai_pull.is_empty():
				sim.log_line("  「%s」移动到战场：拉人收益不足 → 不拉" % [
					sim.card_name(String(u["cid"]))], "sys")
			elif sim.shield_gate(side, ai_pull):
				sim._pull_enemy_to_bf(ai_pull, to)
				sim.log_line("  「%s」移动到战场：将%s「%s」拉到 %s" % [
					sim.card_name(String(u["cid"])), sim.side_name(int(ai_pull["side"])),
					sim.unit_name(ai_pull), sim.bf_label(to)], "good")
		else:
			sim.pending_target = {"side": side, "kind": "pull_enemy_to_bf",
				"cid": String(u["cid"]), "src_uid": int(u["uid"]),
				"to_bf": int(to),
				"title": "诱人仙灵：选择要拉走的敌方单位",
				"description": "官方原文：当我移动到一处战场时，你可以选择将一名敌方单位移动到该战场。取消待决 = 不拉。"}
			sim.log_line("  「%s」移动到战场：选择要拉走的敌方单位（可取消待决 = 不拉）" % [
				sim.card_name(String(u["cid"]))], "sys")
	# SFD 巨腕加藤：移动到一处战场 → 一名友方获得我的关键词与等同我战力的 [S]
	if to != -1 and to != from and bool(mv_eff.get("on_move_to_bf_gift_self", false)):
		var gf_best: Dictionary = {}
		for u_gf in sim.units:
			if int(u_gf["side"]) != side or int(u_gf["uid"]) == int(u["uid"]):
				continue
			if gf_best.is_empty() or sim._eff_might(u_gf) > sim._eff_might(gf_best):
				gf_best = u_gf
		if not gf_best.is_empty():
			var gf_n = sim._eff_might(u)
			gf_best["buff_s"] = int(gf_best.get("buff_s", 0)) + gf_n
			var gift_kw: Dictionary = {}
			for gk in ["spell_shield", "spell_shield_n", "bulwark", "deflect"]:
				if mv_eff.has(gk) and mv_eff[gk]:
					gift_kw[gk] = mv_eff[gk]
			if not gift_kw.is_empty():
				gf_best["gift_kw"] = gift_kw
			sim.log_line("  「%s」移动到战场 → 「%s」获得其关键词与 [S]+%d" % [
				sim.card_name(String(u["cid"])), sim.card_name(String(gf_best["cid"])), gf_n], "good")
	# VEN 秘密线人 [已强化]：当我移动时 → 抽 N 张
	var mv_draw = int(sim.kw_of(u).get("move_draw", 0))
	if mv_draw > 0:
		sim.draw_cards(side, mv_draw)
		sim.log_line("  「%s」移动 → [已强化] 抽 %d 张" % [
			sim.card_name(String(u["cid"])), mv_draw], "good")
	# SFD 腐化执法官：每当我移动到一处战场 → 弃 1 张手牌
	if to != -1 and to != from and int(mv_eff.get("on_move_bf_discard", 0)) > 0:
		if (sim.ps[side]["hand"] as Array).is_empty():
			sim.log_line("  「%s」移动到战场：手牌为空 → 无牌可弃" % sim.card_name(String(u["cid"])), "sys")
		else:
			sim._queue_discard(side, String(u["cid"]), int(mv_eff["on_move_bf_discard"]))
	# SFD 大力仙灵：移动到战场时可付 [C]，把另一名友方移到同一战场
	if to != -1 and to != from and int(mv_eff.get("on_move_to_bf_pay_move_ally", 0)) > 0:
		sim._move_ally_paid(side, to, int(u["uid"]), int(mv_eff["on_move_to_bf_pay_move_ally"]))
	# ---------- 移动收尾触发（必须先于战斗结算）----------
	# 「当我移动时」的改变（跟随/免疫/弃牌/额外伤害/放逐顶牌）都属于移动触发，
	# 按规则先于战斗结算；挂在 Showdown 之后再跑会让预览/对决用到旧战力或旧伤害
	# （2026-11-24 战报：彗 +3 没进预览）。需要玩家选择的（弃牌/选目标）由
	# _finish_attack_entry 的 _pending_choice_open() 把战斗压到选择结算之后。
	# 隐秘追踪者：友方从其所在格移走 → 可跟随（战场落点）
	sim._follow_check(u, oc, orow, land_c, land_r)
	u["move_count"] = int(u.get("move_count", 0)) + 1
	var mc = int(u["move_count"])
	sim._rad_hook("on_move", side, {"uid": int(u["uid"])})
	var eff_mvx: Dictionary = sim.eff_of(String(u["cid"]))
	# 阿卡丽：每回合首次移动 → [获得][1] 和 [A]
	var mgf: Dictionary = eff_mvx.get("on_move_gain_first", {})
	if not mgf.is_empty() and mc == 1:
		sim.add_resource(side, int(mgf.get("energy", 0)), int(mgf.get("power", 0)), "")
		sim.log_line("  「%s」：本回合首次移动 → [获得] 法力 +%d / 符能 +%d" % [
			sim.card_name(String(u["cid"])), int(mgf.get("energy", 0)),
			int(mgf.get("power", 0))], "good")
	# 烬（UNL）：每当我移动时 → [获得][1] 和 [A]
	var mgg: Dictionary = eff_mvx.get("on_move_gain", {})
	if not mgg.is_empty():
		sim.add_resource(side, int(mgg.get("energy", 0)), int(mgg.get("power", 0)), "")
		sim.log_line("  「%s」：移动 → [获得] 法力 +%d / 符能 +%d" % [
			sim.card_name(String(u["cid"])), int(mgg.get("energy", 0)),
			int(mgg.get("power", 0))], "good")
	# 旋风剑客：每回合首次移动 → 选择一名玩家 [燃烧1]
	var fmb = int(eff_mvx.get("first_move_burn", 0))
	if fmb > 0 and mc == 1:
		sim.burn_cards(1 - side, fmb)
		sim.log_line("  「%s」：本回合首次移动 → %s [燃烧%d]" % [
			sim.card_name(String(u["cid"])), sim.side_name(1 - side), fmb], "sys")
	# 影流弟子：移动时可选 [燃烧1] → 本回合 [S]+N
	var mbb = int(eff_mvx.get("on_move_burn_buff_s", 0))
	if mbb > 0:
		if (sim.ps[side]["deck"] as Array).is_empty():
			sim.log_line("  「%s」：主牌堆为空 → 无法 [燃烧]" % sim.card_name(String(u["cid"])), "sys")
		else:
			sim.burn_cards(side, 1)
			u["buff_s"] = int(u.get("buff_s", 0)) + mbb
			sim.log_line("  「%s」：移动时 [燃烧1] → 本回合 [S]+%d（现 %d）" % [
				sim.card_name(String(u["cid"])), mbb, sim._eff_might(u)], "good")
	# 蚀影巨龙：移动时若控制符文 ≤N → 抽 1
	var mrd = int(eff_mvx.get("on_move_rune_draw", 0))
	if mrd > 0 and (sim.ps[side]["rune_field"] as Array).size() <= mrd:
		sim.draw_cards(side, 1)
		sim.log_line("  「%s」：移动时控制符文 %d ≤ %d → 抽 1 张" % [
			sim.card_name(String(u["cid"])), (sim.ps[side]["rune_field"] as Array).size(), mrd], "good")
	# 璐璐：移动时可选另一名单位，本回合基础战力变为 N
	var msb = int(eff_mvx.get("on_move_set_base_might", 0))
	if msb > 0:
		var msb_any = false
		for msb_u in sim.units:
			if int(msb_u["uid"]) != int(u["uid"]) and int(msb_u["side"]) == side:
				msb_any = true
				break
		if not msb_any:
			sim.log_line("  「%s」：没有其他友方单位 → 不改变战力" % sim.card_name(String(u["cid"])), "sys")
		elif sim.ui_reactions and sim._human_controls(side):
			sim.pending_target = {"side": side, "kind": "set_base", "src_uid": int(u["uid"]),
				"cid": String(u["cid"]), "spell": true, "n": msb, "exclude_self": true,
				"title": "璐璐：选择另一名单位，本回合基础战力变为 %d" % msb}
			sim.log_line("  「%s」移动 → 选择另一名单位基础战力变为 %d" % [
				sim.card_name(String(u["cid"])), msb], "sys")
		else:
			var msb_pick: Dictionary = {}
			for msb_u2 in sim.units:
				if int(msb_u2["side"]) != side or int(msb_u2["uid"]) == int(u["uid"]):
					continue
				if msb_pick.is_empty() or sim._eff_might(msb_u2) > sim._eff_might(msb_pick):
					msb_pick = msb_u2
			if not msb_pick.is_empty():
				msb_pick["buff_s"] = int(msb_pick.get("buff_s", 0)) \
					+ (msb - int(sim._base_card_might(msb_pick)))
				sim.log_line("  「%s」移动 → 「%s」本回合基础战力变为 %d" % [
					sim.card_name(String(u["cid"])), sim.card_name(String(msb_pick["cid"])), msb], "good")
	# 重甲象骑：移动时 → 可对战场上一名单位造成等同于 [坚守] 数值的伤害。
	if bool(eff_mvx.get("on_move_damage_defender_value", false)):
		var me_dv = int(sim.kw_of(u).get("defender", 0)) + int(u.get("defender_s", 0))
		if me_dv > 0 and not sim._spell_targets(side, true, 0, "any").is_empty():
			if sim.ui_reactions and sim._human_controls(side):
				sim.pending_target = {"side": side, "kind": "spell_damage",
					"src_uid": int(u["uid"]), "cid": String(u["cid"]), "spell": false,
					"n": me_dv, "bf_only": true, "scope": "any", "shots": 1,
					"title": "重甲象骑：选择一名战场上单位造成 %d 点伤害" % me_dv}
			else:
				var me_t: Dictionary = {}
				for me_u in sim.units:
					if sim.bf_of(int(me_u["col"]), int(me_u["row"])) < 0 \
							or int(me_u["uid"]) == int(u["uid"]):
						continue
					if int(me_u["side"]) == side:
						continue
					if me_t.is_empty() or sim._eff_might(me_u) > sim._eff_might(me_t):
						me_t = me_u
				if not me_t.is_empty():
					sim._rad_hit(me_t, me_dv, String(u["cid"]))
					sim.log_line("  「%s」移动 → 对「%s」造成 [坚守] 数值 %d 点伤害" % [
						sim.card_name(String(u["cid"])), sim.card_name(String(me_t["cid"])),
						me_dv], "bad")
	# 米娜·捷足：移动到战场 → 每名玩家各弃 1 或各抽 1
	if int(eff_mvx.get("on_move_bf_discard_or_draw", 0)) > 0 \
			and to >= 0 and to != from:
		if sim.ui_reactions and sim._human_controls(side):
			sim.pending_target = {"side": side, "kind": "choice", "cid": String(u["cid"]),
				"src_uid": int(u["uid"]),
				"options": ["每名玩家各弃置一张手牌", "每名玩家各抽一张牌"],
				"option_actions": [{"type": "move_all_discard"},
					{"type": "move_all_draw"}],
				"title": "米娜·捷足：选择一个效果"}
			sim.log_line("  「%s」移动到战场 → 选择：各弃 1 / 各抽 1" % [
				sim.card_name(String(u["cid"]))], "sys")
		else:
			sim._resolve_choice_action(side, {"type": "move_all_draw"})
	# 阿卡丽：本回合第二次移动 → 放逐牌库顶，可选择支付费用打出
	var eff_mv0: Dictionary = sim.eff_of(String(u["cid"]))
	if bool(eff_mv0.get("on_move_banish_top", false)) and mc == 2:
		var dk2: Array = sim.ps[side]["deck"]
		if dk2.is_empty():
			sim.log_line("  「%s」：第二次移动 → 主牌堆为空，无法放逐" % [
				sim.card_name(String(u["cid"]))], "sys")
		else:
			var top2 = String(dk2.pop_back())
			(sim.banished[side] as Array).append(top2)
			sim.pending_target = {"side": side, "kind": "pick_revealed_play",
				"cid": String(u["cid"]), "options": [top2, "__skip__"], "revealed": top2}
			sim.log_line("  「%s」：本回合第二次移动 → 放逐牌库顶「%s」，可选择支付费用打出" % [
				sim.card_name(String(u["cid"])), sim.card_name(top2)], "sys")
	var eff_mv: Dictionary = sim.eff_of(String(u["cid"]))
	if int(eff_mv.get("move_immune_after", 0)) > 0 and mc >= int(eff_mv["move_immune_after"]):
		u["immune"] = true
		sim.log_line("%s 「%s」本回合已移动 %d 次 → 免疫伤害" % [sim.side_name(side), sim.card_name(String(u["cid"])), mc], "good")
	if bool(eff_mv.get("on_move_discard_draw", false)):
		# 旅行商人：「每当我移动时，弃置一张手牌，然后抽一张牌」→ 弃哪张由你选，抽牌在弃牌结算后
		if (sim.ps[side]["hand"] as Array).is_empty():
			sim.log_line("%s 「%s」移动触发：手牌为空 → 无牌可弃，无法抽牌" % [
				sim.side_name(side), sim.card_name(String(u["cid"]))], "sys")
		else:
			sim._queue_discard(side, String(u["cid"]), 1, 1)
			sim.log_line("%s 「%s」移动触发：需弃 1 张手牌后抽 1 张" % [
				sim.side_name(side), sim.card_name(String(u["cid"]))], "sys")
	if bool(eff_mv.get("third_move_score", false)) and mc == 3:
		sim._grant_bonus_score(side, "亚索·第三次移动")
	# 阿卡丽（精准）：移动时可在起点/终点战场上选择一名单位，造成 1 点伤害（已强化 2 点）。
	var omd = int(eff_mv.get("on_move_damage_any", 0))
	if omd > 0 and to >= 0:
		var omd_n = omd + (1 if sim.is_empowered(u) else 0)
		var omd_cands: Array = []
		for omd_b in [from, to]:
			if omd_b < 0:
				continue
			for omd_u in sim.units_in_bf(0, omd_b) + sim.units_in_bf(1, omd_b):
				if int(omd_u["uid"]) == int(u["uid"]):
					continue
				omd_cands.append(int(omd_u["uid"]))
		if not omd_cands.is_empty():
			if sim.ui_reactions:
				sim.pending_target = {"side": side, "kind": "move_damage_any",
					"src_uid": int(u["uid"]), "cid": String(u["cid"]),
					"n": omd_n, "options": omd_cands,
					"title": "阿卡丽：选择起点/终点战场的一名单位造成 %d 点伤害" % omd_n}
				sim.log_line("  「%s」移动 → 选择起点/终点的一名单位造成 %d 点伤害" % [
					sim.card_name(String(u["cid"])), omd_n], "sys")
			else:
				var omd_t: Dictionary = {}
				for omd_uid in omd_cands:
					var omd_u2: Dictionary = sim.unit_by_id(int(omd_uid))
					if omd_u2.is_empty() or int(omd_u2["side"]) == side:
						continue
					if omd_t.is_empty() or sim._eff_might(omd_u2) > sim._eff_might(omd_t):
						omd_t = omd_u2
				if not omd_t.is_empty():
					omd_t["damage"] = int(omd_t.get("damage", 0)) + omd_n
					sim.log_line("  「%s」移动 → 对「%s」造成 %d 点伤害" % [
						sim.card_name(String(u["cid"])), sim.card_name(String(omd_t["cid"])), omd_n], "bad")
					if sim._lethal_or_replacement(omd_t):
						sim.kill_unit(omd_t)
