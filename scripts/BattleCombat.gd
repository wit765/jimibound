extends RefCounted
## 战斗结算共享层（从 BattleSim 拆分）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。

static func assign_damage(sim: Variant, targets: Array, dmg: int, prefer_uids: Array = [],
		replacement_double_first: Dictionary = {}) -> void:
	# 同一次伤害分配中被摧毁的单位属于同一事件：死亡触发先收集，事件结束后一起入链。
	sim._death_batch_depth += 1
	if dmg > 0 and not targets.is_empty():
		sim.cue_fired.emit("damage_hit", {"dmg": dmg, "n": targets.size()})
	# UNL 远古巨龙：你造成的任意数量伤害都足以摧毁敌方单位
	var dragon_side = -1
	if not targets.is_empty():
		var tgt_side_d = int((targets[0] as Dictionary)["side"])
		if sim._any_damage_lethal(1 - tgt_side_d):
			dragon_side = 1 - tgt_side_d
	# [壁垒] / [后排] 约束的默认分配序：壁垒优先、后排最后；
	# 其余按「当前剩余战力最低」优先，先把容易击杀的目标打死，避免伤害浪费。
	# 交互分配时 prefer_uids 给出人类选择的优先顺序，剩余目标再按默认序补。
	var need_dmg = func(u: Dictionary) -> int:
		return maxi(0, int(u.get("eff_might", sim._eff_might(u))) - int(u.get("damage", 0)))
	var dmg_cmp = func(a, b):
		# 索拉卡 / [后排]：我在战斗中最后承担伤害 → 排到最后
		var al: bool = bool(sim.eff_of(String(a["cid"])).get("soraka_redirect", false)) \
			or bool(sim.eff_of(String(a["cid"])).get("backline", false))
		var bl: bool = bool(sim.eff_of(String(b["cid"])).get("soraka_redirect", false)) \
			or bool(sim.eff_of(String(b["cid"])).get("backline", false))
		if al != bl:
			return bl
		var ab: bool = sim._is_bulwark_unit(a)
		var bb: bool = sim._is_bulwark_unit(b)
		if ab != bb:
			return ab
		var an = int(need_dmg.call(a))
		var bn = int(need_dmg.call(b))
		var ak = an <= dmg
		var bk = bn <= dmg
		if ak != bk:
			return ak
		if an != bn:
			return an < bn
		return sim._damage_kill_value(a) > sim._damage_kill_value(b)
	var order: Array = []
	if not prefer_uids.is_empty():
		for uid_p in prefer_uids:
			for t in targets:
				if int((t as Dictionary)["uid"]) == int(uid_p) and not order.has(t):
					order.append(t)
					break
		var rest = targets.duplicate()
		rest.sort_custom(dmg_cmp)
		for t in rest:
			if not order.has(t):
				order.append(t)
	else:
		order = targets.duplicate()
		order.sort_custom(dmg_cmp)
	for u in order:
		if bool(u.get("immune", false)):
			continue
		# 反击风暴：抵挡该单位下一次受到的伤害（本次分配）
		if bool(u.get("prevent_next_d", false)) and dmg > 0:
			u["prevent_next_d"] = false
			sim.log_line("  「%s」抵挡了下一次受到的伤害" % sim.card_name(String(u["cid"])), "good")
			continue
		if dmg <= 0:
			break
		# UNL 远古巨龙：任意数量伤害都足以摧毁（分配 1 点即可击杀）
		if dragon_side >= 0:
			u["damage"] = int(u.get("eff_might", sim._eff_might(u)))
			dmg -= 1
			continue
		# 忍法！气合盾：该单位本回合将受到的伤害先被护盾抵消
		var pv = int(u.get("prevent_d", 0))
		var dbl = bool(u.get("damage_double", false))
		# FAQ 29：同一单位同时受护盾与伤害翻倍影响时，由受影响单位的控制者
		# 选择两个替换效果的结算顺序。人类选择「先翻倍」时走下面的 double_first 分支；
		# AI / 无头没有这张表 → 保持旧口径「先护盾」。
		var double_first = dbl and pv > 0 \
			and bool(replacement_double_first.get(int(u.get("uid", -1)), false))
		if pv > 0 and not double_first:
			var used_p = mini(pv, dmg)
			u["prevent_d"] = pv - used_p
			dmg -= used_p
			sim.log_line("  「%s」的伤害护盾抵挡 %d 点（剩余 %d 点）" % [
				sim.card_name(String(u["cid"])), used_p, int(u["prevent_d"])], "good")
			if dmg <= 0:
				break
		var cur_m = int(u.get("eff_might", sim._eff_might(u)))
		var need = cur_m - int(u["damage"])
		if need <= 0:
			# 官方 FAQ（VEN 68-69）：战力 ≤0 的单位不会自动被摧毁，
			# 但「0 点伤害」不是有效伤害值——至少要分配 1 点伤害才能将其摧毁。
			if cur_m <= 0 and dmg > 0:
				dmg -= 1
			sim.kill_unit(u)
			continue
		# UNL 莲花陷阱：本回合该单位受到的伤害翻倍（每 1 点分配伤害记作 2 点）
		if dbl:
			if double_first:
				# 先翻倍再护盾：翻倍按「这次分配的全部伤害」计算，护盾从翻倍后的
				# 伤害里抵消。FAQ 29：4 点伤害 → 8 点 → 护盾 7 → 实际受 1 点。
				# 只分配击杀所需的最少原始伤害点（含护盾），剩余留给后续目标。
				var raw_cap = mini(dmg, int(ceil(float(need + pv) / 2.0)))
				var doubled = raw_cap * 2
				var used_p2 = mini(pv, doubled)
				var take2 = mini(need, doubled - used_p2)
				u["prevent_d"] = pv - used_p2
				u["damage"] = int(u["damage"]) + take2
				dmg -= raw_cap
				sim.log_line("  「%s」先翻倍：承受 %d 点伤害，护盾抵挡 %d 点（剩余 %d 点）" % [
					sim.card_name(String(u["cid"])), take2, used_p2,
					int(u["prevent_d"])], "good")
			else:
				var take2d = mini(need, dmg * 2)
				u["damage"] = int(u["damage"]) + take2d
				dmg -= int(ceil(float(take2d) / 2.0))
		else:
			var take = mini(need, dmg)
			u["damage"] = int(u["damage"]) + take
			dmg -= take
	# 帝国谕令：本批承受了非致命伤害的单位 → 摧毁触发入链（不在这里直接摧毁）。
	if sim.damage_destroys_turn == sim.turn:
		for u in targets:
			if int(u.get("damage", 0)) > 0:
				sim._decree_trigger_destroy(u)
	# 中娅沙漏：同一批伤害里同时摧毁多名友方单位 → 控制者选择保一名（AI 默认保战力最高）。
	var dying: Array = []
	for u in targets.duplicate():
		# 帝国谕令的「受伤即摧毁」是结算链触发，不进入本批即时摧毁；
		# 这里只处理正常致命伤害（damage ≥ 战力）。
		if int(u["damage"]) > 0 \
				and int(u["damage"]) >= int(u.get("eff_might", sim._eff_might(u))):
			dying.append(u)
	for side in [0, 1]:
		var mine: Array = []
		for u in dying:
			if int(u["side"]) == side:
				mine.append(u)
		if mine.size() < 2 or not sim._has_zhonya(side):
			continue
		if (sim.ui_reactions and not sim.ai_both_sides and not sim._ai_side_of(side)) \
				or sim._policy_controls(side):
			var uids: Array = []
			for u in mine:
				uids.append(int(u["uid"]))
			var all_ids: Array = []
			for u in dying:
				all_ids.append(int(u["uid"]))
			sim.pending_zhonya_choice = {"side": side, "uids": uids, "dying": all_ids}
			sim.log_line("  「中娅沙漏」：同一批有多名友方单位将被摧毁 → 等待选择要保一名", "sys")
			sim.changed.emit()
			return
		var pick: Dictionary = mine[0]
		for u in mine:
			if sim._eff_might(u) > sim._eff_might(pick):
				pick = u
		if sim._zhonya_replace(pick):
			dying.erase(pick)
	# 替死候选快照：本批一起被摧毁的友方即使在循环中先离场，也能被铁男选中。
	sim._kill_units_together(dying)
	sim._death_batch_depth -= 1
	if sim._death_batch_depth <= 0:
		sim._flush_death_triggers()


static func showdown(sim: Variant, bf: int, atk: int, skip_spell_duel: bool = false) -> void:
	var def = 1 - atk
	sim._mark_combat_identities(bf, atk)
	# 学院「当你防守此处时」是战斗开始触发：展示 / 确认先于战斗法术对决，
	# 不能先开对决再展示（否则确认完直接进伤害，维护者 2026-11-27 点名学院）。
	if not skip_spell_duel and sim._academy_defense_step(bf, atk, def, false):
		return
	# 战斗开始 → 法术对决：先问进攻方是否打法术，再问防守方，然后才结算战斗伤害。
	if sim.ui_reactions and not skip_spell_duel and sim.pending_combat_showdown.is_empty() \
			and sim.spell_chain.is_empty() and sim.pending_counter.is_empty() \
			and sim.pending_target.is_empty() and sim.pending_peek.is_empty() \
			and sim.pending_discard.is_empty() and sim.winner == -1:
		sim._start_combat_duel(bf, atk)
		return
	# SFD 忠诚的猎犬：防守方可移入正在防守的战场（须在计算 A/D 之前）
	sim._defender_reinforce(bf, def)
	# 增援进入战场后补一次身份标记（323.2.a：战场上的单位立即获得控制者身份）。
	sim._mark_combat_identities(bf, atk)
	# 卡兹克（恐怖畸变）：[伏击] 在战斗法术对决中进场即算防守，此时它不在
	# 开战瞬间的触发扫描里 → 必须在真正开战前补扫一次。已在开战瞬间触发过的
	# 单位由 kha_turn 去重，不会重复加。
	sim._trigger_khazix_solo(bf)
	# 传奇「敌方进攻此处」：放在开战入口统一触发（含 323.8 自动开战的场景）。
	sim._trigger_enemy_attack_bf(bf, atk)
	# 真人侧的开战触发会上链：先挂起战斗，等链/目标结算完再以「跳过对决」重入，
	# 否则「进攻方 -1[S]」会在伤害结算之后才生效。
	if not sim.spell_chain.is_empty() or not sim.pending_target.is_empty() \
			or not sim.pending_counter.is_empty():
		# duel_done 跟着本次调用走：链占用时还没开过对决，重入时要补开，
		# 不能像对决结束后的开战触发那样直接跳过（维护者 2026-11-27 点名学院）。
		sim._resume_showdown = {"bf": bf, "atk": atk, "before": int(sim.control[bf]),
			"duel_done": skip_spell_duel}
		return
	var bf_combat = sim.bf_id(bf)
	# 强化阵地 / 杜朗纪念碑：防御方选择一名单位获得 [壁垒]（本次战斗 [坚守2]）。
	if bf_combat == "ogn-279-298" or bf_combat == "rad-161-167":
		var wb: Dictionary = {}
		for u_b in sim.units_in_bf(def, bf):
			if wb.is_empty() or sim._eff_might(u_b) < sim._eff_might(wb):
				wb = u_b
		if not wb.is_empty():
			wb["bulwark_turn"] = true
			wb["defender_s"] = int(wb.get("defender_s", 0)) + 2
			sim.log_line("  「%s」：防守单位「%s」获得 [壁垒] 与 [坚守2]" % [
				sim.bf_label(bf), sim.card_name(String(wb["cid"]))], "good")
	# 灰亡阈门：战斗开始时攻守双方各 [获得][1]。
	if bf_combat == "ven-166-166":
		sim.add_resource(atk, 1, 0, "")
		sim.add_resource(def, 1, 0, "")
		sim.log_line("  「灰亡阈门」：攻守双方各获得 1 法力", "good")
	# 劫掠船巷：防守时可将此处一名友方单位移回基地。
	if bf_combat == "ogn-285-298":
		var sn_u: Dictionary = {}
		for u_s in sim.units_in_bf(def, bf):
			sn_u = u_s
			break
		if not sn_u.is_empty():
			sim.place_unit(sn_u, sim.LOC_BASE)
			sim.log_line("  「劫掠船巷」：「%s」移回基地" % [
				sim.card_name(String(sn_u["cid"]))], "good")
	# 拉文布鲁姆学院：防守时展示牌库顶，法术入手，否则回收。
	# 正常战斗入口已在对决前结算过；这里兜底「对决已打完」的路径
	#（非战斗对决转战斗 / 开战触发上链后重入等），确认后不再重复开对决。
	if sim._academy_defense_step(bf, atk, def, true):
		return
	# 妲姆：当我进攻或防守时 → 本回合战力提升至此处的最高单位，然后 +N
	for mu in sim.units_in_bf(0, bf) + sim.units_in_bf(1, bf):
		if not sim.is_empowered(mu):
			continue
		var mmp = int(sim.kw_of(mu).get("match_might_plus", 0))
		if mmp > 0:
			sim._apply_match_might(mu, bf, mmp)
	# 德莱文 · 血斧飞旋：当我进攻或防守时，可选择支付 [C] → 本回合 [S]+N
	for du in sim.units_in_bf(0, bf) + sim.units_in_bf(1, bf):
		if not (bool(du.get("attacking", false)) or bool(du.get("defending", false))):
			continue
		var dp: Dictionary = sim.eff_of(String(du["cid"])).get(
			"on_attack_defend_pay_power_buff", {})
		if dp.is_empty():
			continue
		var dcost: Dictionary = (dp.get("cost", {}) as Dictionary).duplicate(true)
		if String(dcost.get("domain", "")) == "" or String(dcost.get("domain", "")) == "own":
			var dcd: Dictionary = sim.cards.get(String(du["cid"]), {})
			dcost["domain"] = sim.domain_key_of(dcd)
		var ds = int(du["side"])
		if not sim._cost_affordable(ds, dcost):
			continue
		sim._pay_single(ds, dcost)
		sim.sync_rune_counters(ds)
		var dadd = int(dp.get("buff_s", 0))
		du["buff_s"] = int(du.get("buff_s", 0)) + dadd
		sim.log_line("  「%s」进攻/防守：支付 %s → 本回合 [S]+%d（现 %d）" % [
			sim.card_name(String(du["cid"])), sim.extra_cost_desc(dcost), dadd, sim._eff_might(du)], "good")
	# 阿狸：进攻或防守时 → 此处一名敌方单位本回合 [S]-N（不低于 1），每回合每位一次
	for hu in sim.units_in_bf(0, bf) + sim.units_in_bf(1, bf):
		var hd = int(sim.eff_of(String(hu["cid"])).get("on_attack_defend_debuff_enemy", 0))
		if hd <= 0 or int(hu.get("hare_turn", -1)) == sim.turn:
			continue
		if not (bool(hu.get("attacking", false)) or bool(hu.get("defending", false))):
			continue
		hu["hare_turn"] = sim.turn
		var hfoes: Array = sim.units_in_bf(1 - int(hu["side"]), bf)
		if hfoes.is_empty():
			continue
		hfoes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
		var ht: Dictionary = hfoes[0]
		ht["buff_s"] = int(ht.get("buff_s", 0)) - hd
		var hfl = sim._power_floor_of(String(hu["cid"]))
		if hfl > 0 and int(sim._base_card_might(ht)) + int(ht.get("buff_s", 0)) < hfl:
			ht["buff_s"] = hfl - int(sim._base_card_might(ht))
		sim.log_line("  「%s」进攻/防守 → 「%s」本回合 [S]-%d（现 %d）" % [
			sim.card_name(String(hu["cid"])), sim.card_name(String(ht["cid"])), hd,
			sim._eff_might(ht)], "bad")
	# UNL 悠米：当我进攻或防守时 → 此处另一名友方本回合 [S]+N 并获得 [壁垒]
	for yu in sim.units_in_bf(0, bf) + sim.units_in_bf(1, bf):
		var yb = int(sim.eff_of(String(yu["cid"])).get("on_attack_defend_buff_ally_here", 0))
		if yb <= 0 or int(yu.get("yumi_turn", -1)) == sim.turn:
			continue
		if not (bool(yu.get("attacking", false)) or bool(yu.get("defending", false))):
			continue
		yu["yumi_turn"] = sim.turn
		for ya in sim.units_in_bf(int(yu["side"]), bf):
			if int(ya["uid"]) == int(yu["uid"]):
				continue
			ya["buff_s"] = int(ya.get("buff_s", 0)) + yb
			ya["bulwark_turn"] = true
			sim.log_line("  「%s」进攻/防守 → 「%s」本回合 [S]+%d 并获得 [壁垒]" % [
				sim.card_name(String(yu["cid"])), sim.card_name(String(ya["cid"])), yb], "good")
			break
	# UNL 卡兹克的「敌方落单」触发已改为 _trigger_khazix_solo()：在战斗开始时
# 上链，链结算后才写 buff_s / 经验，避免绕过结算链。
	var A = sim.units_in_bf(atk, bf)
	var D = sim.units_in_bf(def, bf)
	# [强攻N] 进攻方加成 + [强攻] 光环（法荣队长）：此处「其他」友方单位获得 [强攻]
	# 官方原文为「此处的其他友方单位获得[强攻]」→ 光环本体不吃、且光环不叠加（是获得/未获得的布尔状态）
	var aura_src: Dictionary = {}
	for sx in [atk, def]:
		for u in sim.units_in_bf(sx, bf):
			if sim.eff_of(String(u["cid"])).get("aura_assault", false):
				if not aura_src.has(sx):
					aura_src[sx] = []
				(aura_src[sx] as Array).append(int(u["uid"]))
	for u in (A + D):
		var sx = int(u["side"])
		var uid_u = int(u["uid"])
		var bonus = 0
		var srcs: Array = aura_src.get(sx, [])
		if not srcs.is_empty() and not srcs.has(uid_u):
			bonus += 1  # [强攻] = 进攻方 +1
		var efx: Dictionary = sim.kw_of(u)
		if sx == atk:
			# 兰博：「你的机械属性单位获得 [强攻]」——全局光环，不限同一战场。
			bonus += sim._global_tag_assault_bonus(u)
			bonus += int(efx.get("assault", 0))
			# 装备授予的 [强攻N]（锯齿短匕）：只对装配该装备的进攻方生效
			for gg_atk in sim._plan_gear_of(uid_u):
				bonus += int(sim.gear_eff_of(gg_atk).get("equipped_assault", 0))
			# 征服之旗（[部署] 装备）：此处的友方单位具有 [强攻]（进攻方 +1）
			if sim.deployed_gear_sum(sx, bf, "deploy_aura_assault") > 0:
				bonus += 1
			# UNL 雷恩加尔：此处敌方单位落单时获得 [强攻N]
			if int(efx.get("assault_if_enemy_alone", 0)) > 0 \
					and sim.units_in_bf(def, bf).size() == 1:
				bonus += int(efx.get("assault_if_enemy_alone", 0))
			# SFD 远古战狂：拥有等同于此处敌方单位数量的 [强攻]
			bonus += int(efx.get("assault_per_enemy_here", 0)) * sim.units_in_bf(1 - sx, bf).size()
			# 维修专家：拥有等同于你控制装备数量的 [强攻]
			bonus += int(efx.get("assault_per_gear", 0)) * sim.gear_count(sx)
			# 顺劈等法术：本回合临时获得的 [强攻N]（仅进攻方生效）
			bonus += int(u.get("assault_s", 0))
			# 肆虐狂魂：本回合已弃置过手牌 → 获得 [强攻1]
			if int(efx.get("assault_if_discarded", 0)) > 0 \
					and int(sim.discarded_this_turn[sx]) > 0:
				bonus += int(efx.get("assault_if_discarded", 0))
		else:
			# [坚守N] 已由 _eff_might 在 defending 状态中计入，避免重复叠加。
			pass
		# 菲奥娜：一对一的进攻/防守 → 本次战斗战力翻倍
		if bool(sim.eff_of(String(u["cid"])).get("duel_might_double", false)) \
				and A.size() == 1 and D.size() == 1:
			bonus += sim._eff_might(u) + bonus
		# 远见面具的「独自进攻/防守 +N」已并入 _eff_might（_eff_might_uncached），
		# 这里不再重复加，避免战斗结算时翻倍。
		u["eff_might"] = sim._eff_might(u) + bonus
	var ap = 0
	var dp = 0
	# [眩晕]：被眩晕的单位本回合无法造成战斗伤害（RAD rad-028/104）。
	# 直接将其战力贡献从所在一侧的总和里剔除。
	for u in A:
		if bool(u.get("stunned", false)):
			sim.log_line("  「%s」被眩晕 → 本回合不造成战斗伤害" % sim.card_name(String(u["cid"])), "sys")
			continue
		if bool((sim.eff_of(String(u["cid"])).get("aura", {}) as Dictionary).get("no_combat_damage", false)):
			sim.log_line("  「%s」不造成战斗伤害（卡面原文）" % sim.card_name(String(u["cid"])), "sys")
			continue
		if bool(sim.eff_of(String(u["cid"])).get("no_damage_unless_solo_ally", false)):
			var others_ap = sim.units_in_bf(int(u["side"]), bf).size() - 1
			if others_ap != 1:
				sim.log_line("  「%s」此处其他友方单位不是恰好一名（%d）→ 不造成战斗伤害" % [
					sim.card_name(String(u["cid"])), others_ap], "sys")
				continue
		# UNL 卑鄙之喉：此处战力低于它的敌方单位无法造成战斗伤害
		if sim._combat_damage_suppressed(u, bf):
			sim.log_line("  「%s」战力低于此处的「卑鄙之喉」→ 不造成战斗伤害" % [
				sim.card_name(String(u["cid"]))], "sys")
			continue
		# 使用已缓存的对决战力（含装备等已计入的加成，避免重复叠加）。
		# 官方 FAQ（VEN 68-69）：战力 ≤0 的单位在战斗中按 0 战力计，不会产生负伤害。
		ap += maxi(0, int(u.get("eff_might", sim._eff_might(u))))
	for u in D:
		if bool(u.get("stunned", false)):
			sim.log_line("  「%s」被眩晕 → 本回合不造成战斗伤害" % sim.card_name(String(u["cid"])), "sys")
			continue
		if bool((sim.eff_of(String(u["cid"])).get("aura", {}) as Dictionary).get("no_combat_damage", false)):
			sim.log_line("  「%s」不造成战斗伤害（卡面原文）" % sim.card_name(String(u["cid"])), "sys")
			continue
		if bool(sim.eff_of(String(u["cid"])).get("no_damage_unless_solo_ally", false)):
			var others_dp = sim.units_in_bf(int(u["side"]), bf).size() - 1
			if others_dp != 1:
				sim.log_line("  「%s」此处其他友方单位不是恰好一名（%d）→ 不造成战斗伤害" % [
					sim.card_name(String(u["cid"])), others_dp], "sys")
				continue
		# UNL 卑鄙之喉：此处战力低于它的敌方单位无法造成战斗伤害
		if sim._combat_damage_suppressed(u, bf):
			sim.log_line("  「%s」战力低于此处的「卑鄙之喉」→ 不造成战斗伤害" % [
				sim.card_name(String(u["cid"]))], "sys")
			continue
		dp += maxi(0, int(u.get("eff_might", sim._eff_might(u))))
	sim.stat_showdowns += 1
	# 双方都算「参与了一次对决」：结算页要显示玩家个人参与数，不能只记攻方。
	sim.stat_side[atk]["showdowns"] += 1
	sim.stat_side[def]["showdowns"] += 1
	sim.last_combat_overkill = maxi(0, ap - dp)
	sim.log_line("⚔ 战场 %s（%s）Showdown：攻方 %s %d 战力 vs 守方 %s %d 战力" % [
		"A" if bf == 0 else "B", sim.bf_label(bf), sim.side_name(atk), ap, sim.side_name(def), dp], "gold")
	# 同时分配：按分配前的快照计算两侧伤害
	var snap_a = A.duplicate()
	var snap_d = D.duplicate()
	var ctx = {"bf": bf, "atk": atk, "def": def, "ap": ap, "dp": dp,
		"snap_a": snap_a, "snap_d": snap_d, "A": A, "D": D}
	if sim._begin_damage_assignment(ctx):
		return
	sim._finish_showdown(ctx, [])


static func _pause_showdown_for_replacement(sim: Variant, ctx: Dictionary, ap: int, dp: int,
		order_atk: Array, order_def: Array, branch: String) -> void:
	# 只浅拷贝顶层：A/D/snap 里的单位字典必须仍是场上那份。
	# 深拷贝会另存一套副本，续结算后的清理（erase("eff_might")、伤害/召回）
	# 全落在副本上，存活单位把本场战斗的临时战力带进下一回合
	# （2026-12-08 战报：铁男替死后角标战力一直停在 2/8）。
	var r: Dictionary = ctx.duplicate()
	r["_resume_after_morde"] = true
	r["_resume_branch"] = branch
	r["ap"] = ap
	r["dp"] = dp
	r["_order_atk"] = order_atk.duplicate()
	r["_order_def"] = order_def.duplicate()
	sim._combat_resume = r
	sim.log_line("  战斗中的替换选择尚未完成 → 战斗伤害暂停，选择完成后继续结算", "sys")


static func _combat_replacement_resume_blocked(sim: Variant) -> bool:
	if not sim.pending_morde_choice.is_empty() or not sim.pending_replacement_chain.is_empty() \
			or not sim.pending_wrist_choice.is_empty() or not sim.pending_zhonya_choice.is_empty():
		return true
	if not sim.pending_target.is_empty():
		var k = String(sim.pending_target.get("kind", ""))
		if k == "replacement_chain" or k == "morde_replace_pick":
			return true
	return false


static func _resume_combat_after_morde(sim: Variant) -> void:
	if sim._combat_resume.is_empty() \
			or not bool(sim._combat_resume.get("_resume_after_morde", false)):
		return
	# 替换链可能还有下一层 / 铁男还在选替死目标：等这些待决都收口再续跑。
	if sim._combat_replacement_resume_blocked():
		return
	var r: Dictionary = sim._combat_resume
	sim._combat_resume = {}
	sim._finish_showdown(r, [])


static func _replacement_order_gate(sim: Variant, ctx: Dictionary, human_order: Array) -> bool:
	var decisions: Dictionary = ctx.get("_replacement_order", {})
	# ctx 里 snap_d 承受 ap、snap_a 承受 dp（与 _finish_showdown 的 assign_damage 调用一致）。
	var pairs: Array = [[ctx.get("snap_d", []), int(ctx.get("ap", 0))],
		[ctx.get("snap_a", []), int(ctx.get("dp", 0))]]
	for pair in pairs:
		var arr: Array = pair[0] as Array
		var budget = int(pair[1])
		if budget <= 0:
			continue
		for u in arr:
			if u.is_empty() or bool((u as Dictionary).get("immune", false)):
				continue
			# 反击风暴会整次抵挡，替换顺序没有意义。
			if bool((u as Dictionary).get("prevent_next_d", false)):
				continue
			if not bool((u as Dictionary).get("damage_double", false)) \
					or int((u as Dictionary).get("prevent_d", 0)) <= 0:
				continue
			var uid = int((u as Dictionary).get("uid", -1))
			if uid < 0 or decisions.has(uid):
				continue
			var sd = int((u as Dictionary).get("side", -1))
			if not sim._human_controls(sd):
				continue
			# 远古巨龙：任意数量伤害直接摧毁，替换效果不参与。
			if sim._any_damage_lethal(1 - sd):
				continue
			if not sim.pending_target.is_empty():
				return true
			if not ctx.has("_replacement_order"):
				decisions = {}
				ctx["_replacement_order"] = decisions
			var r: Dictionary = ctx.duplicate()
			r["_resume_after_replacement"] = true
			r["_replacement_human_order"] = human_order.duplicate()
			sim._combat_resume = r
			sim.pending_target = {
				"side": sd, "kind": "replacement_order", "src_uid": uid,
				"cid": String((u as Dictionary).get("cid", "")),
				"options": ["先结算护盾（护盾先抵消伤害）",
					"先结算伤害翻倍（翻倍后再抵消护盾）"],
				"title": "选择替换效果的结算顺序",
				"description": "「%s」同时受到忍法！气合盾与莲花陷阱影响。请选择两个替换效果的结算顺序。" \
					% sim.unit_name(u),
			}
			sim.log_line("  「%s」同时受到护盾与伤害翻倍影响 → 等待控制者选择结算顺序" % [
				sim.unit_name(u)], "sys")
			sim.changed.emit()
			return true
	return false


static func _record_replacement_order(sim: Variant, uid: int, shield_first: bool) -> void:
	if sim._combat_resume.is_empty() or uid < 0:
		return
	var decisions: Dictionary = sim._combat_resume.get("_replacement_order", {})
	if not (sim._combat_resume.get("_replacement_order") is Dictionary):
		decisions = {}
	decisions[uid] = not shield_first
	sim._combat_resume["_replacement_order"] = decisions


static func _resume_combat_after_replacement(sim: Variant) -> void:
	if sim._combat_resume.is_empty() \
			or not bool(sim._combat_resume.get("_resume_after_replacement", false)):
		return
	var r: Dictionary = sim._combat_resume
	sim._combat_resume = {}
	var ho: Array = (r.get("_replacement_human_order", []) as Array).duplicate()
	r.erase("_replacement_human_order")
	sim._finish_showdown(r, ho)


static func _finish_showdown(sim: Variant, ctx: Dictionary, human_order: Array = []) -> void:
	# FAQ 29：先让受影响单位的控制者选定护盾 / 伤害翻倍的替换顺序。
	# 仍在伤害结算之前挂起，不改变 AI / 无头路径。
	if sim._replacement_order_gate(ctx, human_order):
		return
	var bf = int(ctx.get("bf", -1))
	var atk = int(ctx.get("atk", 0))
	var def = int(ctx.get("def", 1))
	var ap = int(ctx.get("ap", 0))
	var dp = int(ctx.get("dp", 0))
	var snap_a: Array = ctx.get("snap_a", []) as Array
	var snap_d: Array = ctx.get("snap_d", []) as Array
	var A: Array = ctx.get("A", []) as Array
	var D: Array = ctx.get("D", []) as Array
	var human_side = int(ctx.get("human_side", -1))
	var carry_order: Array = human_order
	var resume_morde = bool(ctx.get("_resume_after_morde", false))
	var resume_decree = bool(ctx.get("_resume_after_decree", false))
	# FAQ 29：人类已选定的「先翻倍」单位（uid → true）。AI / 无头为空表。
	var replacement_orders: Dictionary = ctx.get("_replacement_order", {})
	sim._combat_active = true
	if not resume_morde and not resume_decree:
		sim._combat_sacrifice_might = {}
		sim._decree_trigger_uids = []
	sim._combat_bf = bf
	# 战斗伤害同时结算：两侧的死亡触发作为同一事件收集，之后一起入链。
	if not resume_morde and not resume_decree:
		sim._death_batch_depth += 1
	var orders: Dictionary = ctx.get("orders", {})
	var order_atk: Array = ctx.get("_order_atk", orders.get(atk, carry_order if human_side == atk else []))
	var order_def: Array = ctx.get("_order_def", orders.get(def, carry_order if human_side == def else []))
	if not resume_decree:
		# 替死：让有替死单位的一侧先承受伤害；被献祭的随从按「不造成战斗伤害」
		# 从其所在侧的总伤害里扣除，再结算另一侧。
		var atk_rep = sim._side_has_death_replace(atk, bf)
		var def_rep = sim._side_has_death_replace(def, bf)
		if resume_morde:
			# 替死选择已完成：继续打第二段伤害（第一段已在挂起前结算）。
			# FAQ 29 嵌套：第二段伤害也可能触发另一方替换。若已结算过第二段
			# （_resume_second_done），这里只做收尾，绝不重复分配伤害。
			if not bool(ctx.get("_resume_second_done", false)):
				# 第二段伤害期间：替死只能选不贡献本场战斗伤害的友方（否则要
				# 回滚第一段已分配伤害）。其余替换照常结算。
				sim._combat_second_pass = true
				if String(ctx.get("_resume_branch", "")) == "atk":
					var rsac_a = int(sim._combat_sacrifice_might.get(atk, 0))
					if rsac_a > 0:
						ap = maxi(0, ap - rsac_a)
						ctx["ap"] = ap
					sim.assign_damage(snap_d, ap, order_atk, replacement_orders)
				else:
					var rsac_d = int(sim._combat_sacrifice_might.get(def, 0))
					if rsac_d > 0:
						dp = maxi(0, dp - rsac_d)
						ctx["dp"] = dp
					sim.assign_damage(snap_a, dp, order_def, replacement_orders)
				sim._combat_second_pass = false
				# 第二段伤害触发了新的替换待决 → 再暂停一层，等收口后跳过伤害、
				# 直接进入战斗结果/清理（支持多层 pending，不重复结算）。
				if sim._combat_replacement_resume_blocked():
					ctx["_resume_second_done"] = true
					sim._pause_showdown_for_replacement(ctx, ap, dp,
						order_atk, order_def, String(ctx.get("_resume_branch", "")))
					return
		elif atk_rep and not def_rep:
			sim.assign_damage(snap_a, dp, order_def, replacement_orders)
			if not sim.pending_morde_choice.is_empty() or not sim.pending_replacement_chain.is_empty():
				sim._pause_showdown_for_replacement(ctx, ap, dp, order_atk, order_def, "atk")
				return
			var sac_a = int(sim._combat_sacrifice_might.get(atk, 0))
			if sac_a > 0:
				ap = maxi(0, ap - sac_a)
				ctx["ap"] = ap
			sim.assign_damage(snap_d, ap, order_atk, replacement_orders)
		else:
			sim.assign_damage(snap_d, ap, order_atk, replacement_orders)
			if not sim.pending_morde_choice.is_empty() or not sim.pending_replacement_chain.is_empty():
				sim._pause_showdown_for_replacement(ctx, ap, dp, order_atk, order_def, "def")
				return
			var sac_d = int(sim._combat_sacrifice_might.get(def, 0))
			if sac_d > 0:
				dp = maxi(0, dp - sac_d)
				ctx["dp"] = dp
			sim.assign_damage(snap_a, dp, order_def, replacement_orders)
		sim.last_combat_overkill = maxi(0, ap - dp)
		# 战斗清理会清零 damage → 先留一份「实际承伤」快照，供战报/回归断言使用。
		sim.last_combat_damage = {}
		for bu_d in (snap_a + snap_d):
			sim.last_combat_damage[int((bu_d as Dictionary)["uid"])] = int(
				(bu_d as Dictionary).get("damage", 0))
		sim._death_batch_depth -= 1
		if sim._death_batch_depth <= 0:
			sim._flush_death_triggers()
		# 帝国谕令：伤害触发的摧毁已入链 → 先让链清空，再判定战斗结果（规则 468.2）。
		if not sim._decree_trigger_uids.is_empty():
			var r_dec: Dictionary = ctx.duplicate()
			r_dec["_resume_after_decree"] = true
			r_dec["ap"] = ap
			r_dec["dp"] = dp
			sim._combat_resume = r_dec
			sim._decree_trigger_uids = []
			sim.log_line("  「帝国谕令」的摧毁触发进入结算链 → 战斗结果暂停（先结算触发）", "sys")
			return
	sim._combat_active = false
	sim._combat_bf = -1
	sim._combat_sacrifice_might = {}
	# ---------- 结算呈现：本场 showdown 实际被摧毁的单位 ----------
	# 必须在 erase("eff_might") 之前取：那一步会抹掉对决期算好的 [强攻]/[坚守] 加成，
	# 弹窗就会给玩家看到一张与刚才场上数字不一致的战力。
	# 用结算前快照与当前场面比对，避免把「被传奇救回」的单位算成击杀。
	var wiped: Array = []
	for bu in (snap_a + snap_d):
		if not sim.unit_by_id(int(bu["uid"])).is_empty():
			continue
		wiped.append({
			"uid": int(bu["uid"]),
			"cid": String(bu["cid"]),
			# 镜像/指示物 cid 为空时结算窗会画不出卡图 → 事件里直接带上解析好的图 id。
			"art_cid": sim.unit_art_id(bu),
			"name": sim.unit_name(bu),
			"side": int(bu["side"]),
			"might": int(bu.get("eff_might", sim._eff_might(bu))),
			"damage": int(bu.get("damage", 0)),
		})
	for u in (A + D):
		u.erase("eff_might")
	sim.log_line("  伤害分配完成（TANK 优先，damage ≥ might 摧毁；战斗清理移除全部伤害）", "sys")
	if not wiped.is_empty():
		sim.fx_push("combat_kill", {
			"bf": bf, "atk": atk, "def": def, "ap": ap, "dp": dp,
			"kills": wiped, "land": sim.bf_label(bf),
		})
	var def_left = sim.units_in_bf(def, bf)
	var atk_left = sim.units_in_bf(atk, bf)
	# 战斗胜利判定：战斗结束后只剩一方单位 → 该方赢得战斗
	if def_left.is_empty() and not atk_left.is_empty():
		sim._on_combat_win(atk, bf)
	elif atk_left.is_empty() and not def_left.is_empty():
		sim._on_combat_win(def, bf)
	if def_left.is_empty() and not atk_left.is_empty():
		sim.log_line("  守方全灭 → %s 控制战场" % sim.side_name(atk), "good")
		# 卡莎征服抽 1 改由 _bf_on_conquer 统一结算（随后的 try_score → 征服触发）
		if (ap - dp) >= 5:
			for u in atk_left:
				if sim.eff_of(String(u["cid"])).get("conquer_overkill_score", false):
					sim._grant_bonus_score(atk, "泰达米尔·过量征服")
					break
		# 希维尔：过量伤害 ≥N → 可对一名敌方单位造成等同过量伤害的伤害。
		for u in atk_left:
			var sod = int(sim.eff_of(String(u["cid"])).get("on_conquer_overkill_damage", 0))
			if sod <= 0 or sim.last_combat_overkill < sod:
				continue
			var sod_foes: Array = []
			for sod_e in sim.units:
				if int(sod_e["side"]) != atk:
					sod_foes.append(sod_e)
			if sod_foes.is_empty():
				continue
			if sim._ai_decides(atk):
				var sod_t: Dictionary = sod_foes[0]
				for sod_c in sod_foes:
					if sim._eff_might(sod_c) > sim._eff_might(sod_t):
						sod_t = sod_c
				if sim.shield_gate(atk, sod_t):
					sod_t["damage"] = int(sod_t["damage"]) + sim.last_combat_overkill
					sim.log_line("  「%s」过量 %d → 对「%s」造成 %d 点伤害" % [
						sim.card_name(String(u["cid"])), sim.last_combat_overkill,
						sim.card_name(String(sod_t["cid"])), sim.last_combat_overkill], "bad")
					if sim._lethal_or_replacement(sod_t):
						sim.kill_unit(sod_t)
			else:
				var sod_opts: Array = []
				var sod_acts: Array = []
				for sod_c2 in sod_foes:
					sod_opts.append("对「%s」造成 %d 点伤害" % [
						sim.card_name(String(sod_c2["cid"])), sim.last_combat_overkill])
					sod_acts.append({"type": "overkill_damage",
						"uid": int(sod_c2["uid"]), "n": sim.last_combat_overkill})
				sod_opts.append("不造成伤害")
				sod_acts.append({"type": "skip"})
				sim.pending_target = {"side": atk, "kind": "choice",
					"cid": String(u["cid"]), "src_uid": -1,
					"options": sod_opts, "option_actions": sod_acts,
					"title": "希维尔：过量 %d → 选择一名敌方单位" % sim.last_combat_overkill}
		# UNL 雪人斗士：征服时若过量伤害达到门槛 → 打出休眠「金币」
		for u in atk_left:
			var oc: Dictionary = sim.eff_of(String(u["cid"])).get("on_conquer_overkill_coins", {})
			if oc.is_empty():
				continue
			if (ap - dp) >= int(oc.get("min", 3)):
				for _i in range(int(oc.get("n", 2))):
					sim.deploy_coin(atk, false)
				sim.log_line("  「%s」过量征服 %d 点 → 打出 %d 个休眠「金币」" % [
					sim.card_name(String(u["cid"])), ap - dp, int(oc.get("n", 2))], "good")
	elif atk_left.is_empty() and not def_left.is_empty():
		sim.log_line("  攻方全灭 → 守方继续据守战场 %s" % sim.bf_label(bf), "bad")
	elif not def_left.is_empty() and not atk_left.is_empty():
		# 468.1.a.2（战斗清理 3d）：守方仍有单位存活 → 召回该战场所有进攻方单位。
		# 召回不是移动，保留伤害与状态（460.1），也不触发移动效果（458.1）。
		var recalled_n = 0
		for u_r in sim.units_in_bf(atk, bf).duplicate():
			sim._move_unit_to_base(u_r)
			recalled_n += 1
		sim.log_line("  守方仍有单位存活 → 召回进攻方 %d 名单位回基地（468.1.a.2）" % [
			recalled_n], "sys")
	else:
		sim.log_line("  双方单位全部被摧毁 → 战场 %s 暂归无主" % sim.bf_label(bf), "sys")
	# 烈阳徽记（装备）：你作为进攻方时，战斗以平局（双方都有存活单位）结束
	# → 召回双方所有单位（送回基地，不算移动）。
	if not def_left.is_empty() and not atk_left.is_empty():
		var tie_gear = false
		for g_tr in (sim.gear[atk] as Array):
			if bool(sim.gear_eff_of(g_tr).get("tie_recall_units", false)):
				tie_gear = true
				sim.log_line("  「%s」：战斗平局 → 召回双方所有单位" % [
					sim.card_name(String((g_tr as Dictionary)["cid"]))], "gold")
				break
		if tie_gear:
			for u_tr in (sim.units_in_bf(0, bf) + sim.units_in_bf(1, bf)).duplicate():
				sim._move_unit_to_base(u_tr)
	# 悲悯见证者：当我参与的战斗结束时 → 强化我（未强化则变为已强化）
	for bu in (snap_a + snap_d):
		var cur = sim.unit_by_id(int(bu["uid"]))
		if cur.is_empty() or sim.is_empowered(cur):
			continue
		if bool(sim.eff_of(String(cur["cid"])).get("empower_on_battle_end", false)):
			cur["empowered"] = int(cur.get("empowered", 0)) + 1
			sim.log_line("  「%s」参与的战斗结束 → 强化（%d）" % [
				sim.card_name(String(cur["cid"])), int(cur["empowered"])], "good")
		# 贴贴魄罗：参与的战斗结束时若本回合未受伤 → 抽 1
		if int(sim.eff_of(String(cur["cid"])).get("battle_end_draw_if_undamaged", 0)) > 0 \
				and int(cur.get("damage", 0)) == 0:
			sim.draw_cards(int(cur["side"]), 1)
			sim.log_line("  「%s」参与的战斗结束且本回合未受伤 → 抽 1 张" % [
				sim.card_name(String(cur["cid"]))], "good")
	# 规则 468.1.a.1 / 143.3.b.2：战斗清理（步骤 3c）为「所有单位」移除伤害，
	# 不只是参战单位和本战场：其他战场、双方基地的受伤单位同样回满。
	# （143.3.b.1 / 317.2.b 的回合结束移除伤害在 _end_turn_finish() 处理。）
	for u_c in sim.units:
		u_c["damage"] = 0
		u_c["spell_damaged"] = false
	sim.recompute_control()
	# 190.3.b：战斗结束、控制权确立 → 该战场的争夺状态结束。
	if bf >= 0 and bf < sim._bf_contested_by.size():
		sim._bf_contested_by[bf] = -1
	# 战斗结束后的清理（致命伤害/控制权/胜利判定）。
	sim.request_cleanup(sim.CLEANUP_REASON_OBJECT)
	# 交互式伤害分配会把 showdown 推迟到玩家确认之后；调用方原本在 showdown
	# 返回后立刻按控制权补记征服分，此时伤害还没结算 → 控制权仍是旧的，分会漏。
	# 需要补记的调用方会把判定口径写进 ctx（score_before / score_side），
	# 这里在控制权重算后再补记；try_score 自带每战场每回合上限，不会重复加分。
	if ctx.has("score_before"):
		var sc_before = int(ctx.get("score_before", -2))
		var sc_side = int(ctx.get("score_side", -2))
		var sc_ctrl = int(sim.control[bf])
		if sc_side == -2:
			sc_side = sc_ctrl
		if sc_side >= 0 and sc_ctrl == sc_side and sc_before != sc_side:
			sim.try_score(sc_side, bf, "conquer")
	# 468.7.a：战斗结束后移除所有单位的进攻/防守身份。
	# 必须在 cleanup() 之后（致命判定仍要用 [坚守] 等防守加成），在下一场战斗之前
	# 清掉，否则存活单位会带着旧身份离开战斗，[坚守] / 无极剑圣独守 +2 等
	# 防守方效果会在非战斗状态下继续生效（影响 UI 战力、法术选目标、AI 特征）。
	for _ci in sim.units:
		_ci["attacking"] = false
		_ci["defending"] = false
		_ci.erase("_eab_serial")
	# 下一场战斗重新编号（「敌方进攻此处」的每战一次去重）。
	sim._combat_serial_key = ""
	sim._resume_showdown = {}
	# 本场完全收尾 → 按顺序处理排队中的战斗（若 cleanup 开了链，等链清空再处理）。
	sim._process_pending_battles()
	# 结束回合时临时插入的战斗：全部收尾后继续 Ending（与链清空 resume 同口径）。
	if sim._end_turn_resume >= 0 and not sim._battle_in_progress() \
			and sim.pending_battles.is_empty() and sim.pending_damage.is_empty() \
			and sim.pending_combat_showdown.is_empty():
		sim._end_turn_resume = -1
		sim._end_turn_finish()
