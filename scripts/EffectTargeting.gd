extends RefCounted
## 目标选项枚举共享层（从 BattleSim 拆分）。
## 只含无状态的静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。
const ET_AUTO := preload("res://scripts/EffectTargetingAuto.gd")
const ET_DO := preload("res://scripts/EffectTargetingDo.gd")
static func _pending_target_options(sim: Variant, s: int) -> Array:
	var pt = sim.pending_target
	var kind := String(pt.get("kind", ""))
	if pt.has("option_actions"):
		var out_a: Array = []
		for a in (pt.get("option_actions", []) as Array):
			out_a.append((a as Dictionary).duplicate(true))
		return out_a
	if kind == "prechain_shield":
		return [{"type": "option", "i": 0, "label": "支付 [法盾]"},
			{"type": "option", "i": 1, "label": "取消"}]
	if kind == "swap_confirm":
		return [{"type": "option", "i": 0, "label": "使用技能"},
			{"type": "option", "i": 1, "label": "不触发"}]
	if kind in ["spell_damage_multi", "rad_damage_multi"]:
		var out_m: Array = []
		var chosen_m: Array = pt.get("chosen", [])
		for u in sim._multi_damage_candidates(s, pt):
			var uid_m := int((u as Dictionary)["uid"])
			# 比港追捕者（rad_damage_multi）再点已选单位是「取消选择」：
			# 选项里排除已选目标，否则策略会在同一个单位上来回 toggle。
			if kind == "rad_damage_multi" and chosen_m.has(uid_m):
				continue
			out_m.append({"type": "option", "i": out_m.size(), "uid": uid_m})
		if not chosen_m.is_empty():
			out_m.append({"type": "finish_multi", "i": out_m.size()})
		return out_m
	# 远古巨龙（FAQ 62）：每个位置最多一名；目标选项在前（AI 默认取第一个合法
	# 目标，保持训练口径），「跳过此位置」在后。某位置选 0 名是合法的。
	if kind == "each_location_damage":
		var out_el: Array = []
		for u_el in sim.pending_target_candidates(s):
			out_el.append({"type": "option", "i": out_el.size(),
				"uid": int((u_el as Dictionary)["uid"])})
		var el_skipped: Array = pt.get("skipped", [])
		for el_l in [-1, 0, 1]:
			if not sim._each_location_has_enemy(s, int(el_l)):
				continue
			if el_skipped.has(int(el_l)):
				continue
			var el_taken := false
			for c_el in (pt.get("chosen", []) as Array):
				if int((c_el as Dictionary).get("loc", -2)) == int(el_l):
					el_taken = true
					break
			if el_taken:
				continue
			out_el.append({"type": "each_location_skip", "i": out_el.size(),
				"loc": int(el_l),
				"label": "跳过此位置（%s）" % ("基地" if el_l < 0 else sim.bf_label(int(el_l)))})
		return out_el
	# 多选链（一次选多名单位）：每个候选是 toggle，最后一项是「完成」。
	if kind == "chain_pick" and String(pt.get("pick_kind", "")) == "units_multi":
		var sel_m: Array = sim.chain_multiselected()
		var opts_m: Array = pt.get("options", [])
		var out_um: Array = []
		for i in range(opts_m.size()):
			var uid_um := int(opts_m[i])
			out_um.append({"type": "option", "i": i, "uid": uid_um,
				"sel": sel_m.has(uid_um)})
		out_um.append({"type": "finish_multi_select", "i": opts_m.size()})
		return out_um
	if kind == "permutation":
		# 触发排序：选项带真实 cid，策略才能按触发卡面区分（UI 仍显示文案）。
		var items_p: Array = sim.pending_permutation.get("items", [])
		var out_p: Array = []
		for i in range(items_p.size()):
			var it_p: Dictionary = items_p[i] as Dictionary
			out_p.append({"type": "option", "i": i,
				"cid": String(it_p.get("cid", ""))})
		return out_p
	# FAQ 29：替换顺序的选项是文案，不是卡牌 id / 单位 uid。
	if kind == "replacement_order":
		var out_ro: Array = []
		var ro_opts: Array = pt.get("options", [])
		for i in range(ro_opts.size()):
			out_ro.append({"type": "option", "i": i,
				"label": String(ro_opts[i])})
		return out_ro
	# FAQ 29 / 规则 372：摧毁事件的替换链（战术撤退/中娅/腕豪/索拉卡 + 不替换）。
	if kind == "replacement_chain":
		var out_rc: Array = []
		var rc_opts: Array = pt.get("options", [])
		for i in range(rc_opts.size()):
			out_rc.append({"type": "option", "i": i,
				"label": String(rc_opts[i])})
		return out_rc
	# 灵魂折镜：完整重选 plan（逐槽修改，0 = 完成并保持其余选择）。
	if kind == "steal_retarget_plan":
		return sim._steal_retarget_plan_options(s, pt)
	# 灵魂折镜：旧单目标重选（AI/无头沿用）。
	if kind == "steal_retarget":
		var out_sr: Array = []
		for i in range((pt.get("options", []) as Array).size()):
			out_sr.append({"type": "option", "i": i,
				"uid": int((pt.get("options", []) as Array)[i])})
		out_sr.append({"type": "option", "i": (pt.get("options", []) as Array).size(),
			"label": "保持现有选择"})
		return out_sr
	if pt.has("options"):
		var opts: Array = pt.get("options", [])
		var out: Array = []
		for i in range(opts.size()):
			var v: Variant = opts[i]
			var o := {"type": "option", "i": i}
			if typeof(v) == TYPE_INT and sim._pending_option_is_unit(pt, int(v)):
				o["uid"] = int(v)
			elif typeof(v) == TYPE_STRING:
				o["cid"] = String(v)
			out.append(o)
		if kind == "showoff":
			out.append({"type": "option", "i": opts.size(), "label": "不亮出"})
		return out
	if kind == "move_dest":
		return sim._move_dest_options(s, pt)
	# 无 options 的单位选目标（buff_s / debuff_s / destroy_unit / bounce ...）：
	# 用与 UI 同口径的 pending_target_ok 枚举，而不是一律交给启发式。
	var cands_u: Array = sim.pending_target_candidates(s)
	if not cands_u.is_empty():
		var out_u: Array = []
		for u in cands_u:
			out_u.append({"type": "option", "i": out_u.size(),
				"uid": int((u as Dictionary)["uid"])})
		return out_u
	return []


static func _pending_option_is_unit(sim: Variant, pt: Dictionary, v: int) -> bool:
	var kind := String(pt.get("kind", ""))
	if kind == "rad_pick":
		return String(pt.get("pick_kind", "")) == "unit" \
			and not sim.unit_by_id(v).is_empty()
	if kind == "chain_pick":
		return String(pt.get("pick_kind", "")) in ["unit", "optional_unit"] \
			and not sim.unit_by_id(v).is_empty()
	if kind in ["equip", "flexible_target", "cleanup_destroy_own",
			"pick_unit_move", "debuff_tag", "ambush_pull",
			"rad_extra_unit_cost", "move_damage_any",
			"exhaust_ally_mighty", "heart_guard_ally", "dock_exile_unit",
			"move_ally_bomb", "move_ally_open", "buff_s_per_enemy",
			"fruit_pick_unit", "destroy_friendly", "steal_retarget"]:
		return not sim.unit_by_id(v).is_empty()
	return false


static func _pending_options_are_units(sim: Variant, pt: Dictionary) -> bool:
	var kind := String(pt.get("kind", ""))
	if kind == "rad_pick":
		return String(pt.get("pick_kind", "")) == "unit"
	return kind in ["equip", "flexible_target", "cleanup_destroy_own",
		"pick_unit_move", "debuff_tag", "ambush_pull", "rad_extra_unit_cost",
		"exhaust_ally_mighty", "heart_guard_ally", "dock_exile_unit",
		"move_ally_bomb", "move_ally_open", "buff_s_per_enemy", "fruit_pick_unit"]


static func pending_target_ok(sim: Variant, u: Dictionary) -> bool:
	var pt: Dictionary = sim.pending_target
	if pt.is_empty():
		return false
	var kind := String(pt.get("kind", ""))
	var s := int(pt.get("side", -1))
	var src := int(pt.get("src_uid", -1))
	var uid := int(u["uid"])
	if int(u["side"]) != s and sim._untargetable_by_enemy(u):
		return false
	var bf: int = int(sim.bf_of(int(u["col"]), int(u["row"])))
	var mm_t := int(pt.get("max_might", 0))
	# 811.1.d.2：翻开[待命]时的目标必须落在原待命战场。
	var only_bf := int(pt.get("only_bf", -2))
	if only_bf >= 0 and bf != only_bf:
		return false
	if pt.has("options"):
		if not sim._pending_options_are_units(pt):
			return false
		return (pt.get("options", []) as Array).has(uid)
	match kind:
		"each_location_damage":
			# 每个位置最多一名敌方单位；同位置换人 / 取消由 _prechain_choose 处理。
			return int(u["side"]) != s
		"swap", "swap_preconfirm":
			if int(u["side"]) != s or uid == src:
				return false
			var sw_src: Dictionary = sim.unit_by_id(src)
			return not sw_src.is_empty() and sim.loc_of(u) != sim.loc_of(sw_src)
		"gear_copy_pick":
			return int(u["side"]) == s and uid != src
		"move_base", "bounce":
			var sc_mb := String(pt.get("scope", "any"))
			if sc_mb == "own" and int(u["side"]) != s:
				return false
			if sc_mb == "enemy" and int(u["side"]) == s:
				return false
			if int(u["side"]) != s and not sim.shield_ok(s, u):
				return false
			if mm_t > 0 and sim.eff_might_display(u) > mm_t:
				return false
			var ex_tag := String(pt.get("exclude_tag", ""))
			var ucard_t: Dictionary = u.get("card", {})
			var utags_t: Array = ucard_t.get("tags", [])
			if ex_tag != "" and utags_t.has(ex_tag):
				return false
			if bool(pt.get("allow_base", false)):
				return true
			return bf != -1
		"banish_replay":
			return true
		"duel_ally":
			return int(u["side"]) == s
		"duel_enemy":
			return int(u["side"]) != s
		"duel_any_a":
			return true
		"duel_any_b":
			return uid != src
		"to_deck_unit", "move_enemy_base_draw_solo":
			return int(u["side"]) != s and bf != -1
		"fleeting_own_draw":
			return int(u["side"]) == s and not bool(u.get("fleeting", false))
		"exhaust_ally_mighty":
			return int(u["side"]) == s and not bool(u.get("exhausted", false)) \
				and sim._eff_might(u) >= 5
		"heart_guard_ally":
			return int(u["side"]) == s
		"buff_s", "assault_s", "buff_s_stun_here":
			var b_scope := String(pt.get("scope", "any"))
			if bool(pt.get("ven040", false)) and not sim._ven040_target_ok(s, u):
				return false
			if b_scope == "own":
				return int(u["side"]) == s
			if b_scope == "enemy":
				return int(u["side"]) != s
			return true
		"debuff_s", "stun_s", "destroy_unit":
			var req_dom := String(pt.get("domain", ""))
			if req_dom != "":
				var uc_dom: Dictionary = u.get("card", {})
				var udoms: Array = uc_dom.get("domains", [])
				if not udoms.has(req_dom):
					return false
			var scope := String(pt.get("scope", "enemy"))
			if scope == "enemy" and int(u["side"]) == s:
				return false
			if scope == "own" and int(u["side"]) != s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			if mm_t > 0 and sim.eff_might_display(u) > mm_t:
				return false
			return true
		"move_unit":
			var mv_scope := String(pt.get("scope", "any"))
			if mv_scope == "enemy" and int(u["side"]) == s:
				return false
			if mv_scope == "own" and int(u["side"]) != s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			return true
		"move_mutual_first":
			return int(u["side"]) != s and bf != -1
		"ready_unit":
			return int(u["side"]) == s and uid != src and bool(u.get("exhausted", false))
		"grant_gain_unit":
			if int(u["side"]) != s or uid == src:
				return false
			if (pt.get("chosen", []) as Array).has(uid):
				return false
			if bool(pt.get("exclude_self", false)) and uid == src:
				return false
			return true
		"mutual_damage":
			if int(u["side"]) == s:
				return false
			var md_ex := int(pt.get("exclude_uid", -1))
			if uid == md_ex or uid == src:
				return false
			# 猛龙摆尾第二段：另一名单位必须位于被移动者的终点位置。
			var md_same := int(pt.get("same_loc_uid", -1))
			if md_same >= 0:
				var md_same_u = sim.unit_by_id(md_same)
				if not md_same_u.is_empty() and sim.loc_of(u) != sim.loc_of(md_same_u):
					return false
			return true
		"pull_enemy_here":
			return int(u["side"]) != s and bf != int(pt.get("bf", -2))
		"sacrifice_pick":
			return int(u["side"]) == s
		"sacrifice_target":
			return int(u["side"]) == s and uid != src
		"buff_debuff_plus":
			return true
		"buff_debuff_minus":
			return uid != src
		"move_ready":
			return int(u["side"]) == s and not sim.effect_move_cells(uid).is_empty()
		"bounce_choice":
			return bf != -1
		"equip":
			return int(u["side"]) == s
		"spell_damage", "spell_damage_multi":
			if uid == int(pt.get("exclude_uid", -1)):
				return false
			var req_dom_d := String(pt.get("domain", ""))
			if req_dom_d != "" \
					and not (((u.get("card", {}) as Dictionary).get("domains", [])) as Array).has(req_dom_d):
				return false
			if String(pt.get("kind", "")) == "spell_damage_multi" \
					and bool(pt.get("same_loc", false)) \
					and not (pt.get("chosen", []) as Array).is_empty():
				var t0s: Dictionary = sim.unit_by_id(int((pt.get("chosen", []) as Array)[0]))
				if not t0s.is_empty() and sim.loc_of(u) != sim.loc_of(t0s):
					return false
			if String(pt.get("kind", "")) == "spell_damage_multi" \
					and bool(pt.get("exclude_prev", false)) \
					and (pt.get("chosen", []) as Array).has(uid):
				return false
			if String(pt.get("scope", "any")) == "enemy" and int(u["side"]) == s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			if bool(pt.get("base_only", false)) and bf != -1:
				return false
			return true
		"prevent_next_d":
			return true
		"equipped_strike", "steal_temp":
			return int(u["side"]) != s and bf != -1
		"buff_s_per_enemy":
			return int(u["side"]) == s and bf != -1
		"bounce_friendly_then_enemy":
			return int(u["side"]) == s and uid != src
		"bounce_enemy_partner":
			return int(u["side"]) != s
		"steal":
			return int(u["side"]) != s and bf != -1
		"fleeting":
			return bf != -1
		"reveal_dmg", "reveal_stun":
			return int(u["side"]) != s and bf == int(pt.get("bf", -1))
		"double_might", "strip_destroy":
			return true
		"banish_or_bounce":
			return bf != -1
		"rad_damage", "rad_damage_multi", "rad_might", "rad_set_base_might", "rad_bounce", "rad_banish_small", "buff_s_untargetable", "damage_double":
			var r_scope := String(pt.get("scope", "any"))
			if kind == "rad_might" or kind == "rad_set_base_might":
				r_scope = String(pt.get("scope", "own"))
			if kind == "rad_bounce":
				r_scope = "own"
			if kind == "buff_s_untargetable":
				r_scope = "own"
			if r_scope == "own" and int(u["side"]) != s:
				return false
			if r_scope == "enemy" and int(u["side"]) == s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			if mm_t > 0 and sim.eff_might_display(u) > mm_t:
				return false
			return true
		_:
			var g_scope := String(pt.get("scope", "any"))
			if g_scope == "own" and int(u["side"]) != s:
				return false
			if g_scope == "enemy" and int(u["side"]) == s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			if bool(pt.get("base_only", false)) and bf != -1:
				return false
			var g_dom := String(pt.get("domain", ""))
			if g_dom != "" and not ((u.get("card", {}) as Dictionary).get("domains", []) as Array).has(g_dom):
				return false
			if mm_t > 0 and sim.eff_might_display(u) > mm_t:
				return false
			return true


static func pending_target_candidates(sim: Variant, s: int) -> Array:
	var out: Array = []
	if sim.pending_target.is_empty() or int(sim.pending_target.get("side", -1)) != s:
		return out
	# 远古巨龙：每个位置最多一名；已选 / 已跳过的位置不再列入候选
	#（避免策略在同一单位上来回 toggle；FAQ 62 允许某位置选 0 名）。
	if String(sim.pending_target.get("kind", "")) == "each_location_damage":
		var el_ch: Array = sim.pending_target.get("chosen", [])
		var el_taken: Array = []
		for c_e in el_ch:
			el_taken.append(int((c_e as Dictionary).get("loc", -2)))
		for c_s in (sim.pending_target.get("skipped", []) as Array):
			if not el_taken.has(int(c_s)):
				el_taken.append(int(c_s))
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			if not sim.pending_target_ok(u):
				continue
			if el_taken.has(int(sim.bf_of(int(u["col"]), int(u["row"])))):
				continue
			out.append(u)
		return out
	# 红铁男替死：候选固定为发动时记下的友方。同批阵亡的友方已经离开 units，
	# 用队列里的快照补回，否则选目标窗会显示「0 个合法目标」。
	if String(sim.pending_target.get("kind", "")) == "morde_replace_pick":
		var mq: Dictionary = sim.pending_target.get("morde", {})
		for cu in (mq.get("candidate_units", []) as Array):
			var cu_uid := int((cu as Dictionary).get("uid", -1))
			if cu_uid < 0:
				continue
			var live = sim.unit_by_id(cu_uid)
			out.append(live if not live.is_empty() else cu)
		return out
	for u in sim.units:
		if sim.pending_target_ok(u):
			out.append(u)
	return out


static func _predict_options(sim: Variant, pp: Dictionary) -> Array:
	var pcards: Array = pp.get("options", [])
	var n := pcards.size()
	var out: Array = []
	if n <= 0:
		return out
	if n <= 5:
		for mask in range(1 << n):
			var rec: Array = []
			for i in range(n):
				if (mask & (1 << i)) != 0:
					rec.append(i)
			out.append({"type": "option", "i": out.size(), "recycle": rec,
				"cid": String(pcards[rec[0]]) if not rec.is_empty() else ""})
		return out
	out.append({"type": "option", "i": 0, "recycle": []})
	var all_rec: Array = []
	for i in range(n):
		all_rec.append(i)
	out.append({"type": "option", "i": 1, "recycle": all_rec})
	for i in range(n):
		out.append({"type": "option", "i": out.size(), "recycle": [i],
			"cid": String(pcards[i])})
	return out


static func _move_dest_options(sim: Variant, s: int, pt: Dictionary) -> Array:
	var out: Array = []
	var uid := int(pt.get("src_uid", -1))
	for t in sim.effect_move_cells(uid):
		out.append({"type": "option", "i": out.size(),
			"c": int((t as Dictionary)["c"]), "r": int((t as Dictionary)["r"])})
	return out


static func _multi_damage_candidates(sim: Variant, s: int, pt: Dictionary) -> Array:
	var out: Array = []
	var chosen: Array = pt.get("chosen", [])
	var n := int(pt.get("n", 0))
	for u in sim.units:
		if int(u["side"]) == s:
			continue
		if bool(pt.get("exclude_prev", false)) and chosen.has(int(u["uid"])):
			continue
		if bool(pt.get("same_loc", false)) and not chosen.is_empty():
			var first = sim.unit_by_id(int(chosen[0]))
			if not first.is_empty() and sim.loc_of(u) != sim.loc_of(first):
				continue
		if bool(pt.get("bf_only", false)) \
				and not (bool(pt.get("bf_only_first", false)) and not chosen.is_empty()) \
				and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if bool(pt.get("base_only", false)) \
				and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
			continue
		# 多段法术的法盾不在选目标时逐张付（FAQ 50：可能因亥宿目标而全局无视），
		# 等目标集合确定后由 _pay_multi_damage_shields 统一处理。
		# rad_damage_multi 同样延后支付；但未出现亥宿目标时仍做可负担预检，避免 AI
		# 选到付不起法盾的目标后整次施放取消。
		var ignore_sh_c: bool = String(pt.get("kind", "")) == "spell_damage_multi" \
			or bool(sim._unit_at_world_shell(u)) \
			or bool(sim._selected_has_world_shell(pt.get("chosen", [])))
		if sim._untargetable_by_enemy(u) or (not ignore_sh_c and not sim.shield_ok(s, u)):
			continue
		out.append(u)
	out.sort_custom(func(a, b):
		var a_kill = int(a.get("damage", 0)) + n >= sim._eff_might(a)
		var b_kill = int(b.get("damage", 0)) + n >= sim._eff_might(b)
		if a_kill != b_kill:
			return a_kill
		if a_kill:
			return sim._eff_might(a) < sim._eff_might(b)
		return sim._eff_might(a) > sim._eff_might(b))
	return out

static func resolve_target(sim: Variant, s: int, uid: int) -> bool:
	if sim.pending_target.is_empty() or int(sim.pending_target.get("side", -1)) != s:
		return false
	var kind := String(sim.pending_target["kind"])
	var src_uid := int(sim.pending_target.get("src_uid", -1))
	# 811.1.d.2：翻开[待命]时的目标只能落在原待命战场（控潮者等「必须在其他
	# 位置」的单位技能走各自的选择流程，不走这条）。
	var only_bf_rt := int(sim.pending_target.get("only_bf", -2))
	if only_bf_rt >= 0:
		var rt_bf_u = sim.unit_by_id(uid)
		if not rt_bf_u.is_empty() \
				and sim.bf_of(int(rt_bf_u["col"]), int(rt_bf_u["row"])) != only_bf_rt:
			sim.log_line("「%s」是从待命状态打出的 → 只能指定原待命战场上的目标" % [
				sim.card_name(String(sim.pending_target.get("cid", "")))], "bad")
			sim.changed.emit()
			return false
	# 触发式技能确认阶段选定目标（含 [法盾] 当场支付）
	if bool(sim.pending_target.get("prechain", false)):
		var ppt = sim.pending_target
		sim.pending_target = {}
		sim._prechain_choose(s, ppt, uid)
		sim.changed.emit()
		return true
	# 控潮者：确认阶段选定换位目标 → 触发式技能入链（不选则不触发）
	if kind == "swap_preconfirm":
		var sp = sim.pending_target
		sim.pending_target = {}
		sim._finalize_swap_preconfirm(s, sp, uid)
		sim.changed.emit()
		return true
	# [待命] 打出时被推迟的薇古丝触发：目标选定并结算后再生效（后发先至口径）
	var vex_after_uid := int(sim.pending_target.get("vex_after_uid", -1))
	# 灵魂之轮：你将一名友方单位选为目标时，可支付 [1] 并横置此牌 → 抽 1 张
	var rt_tgt = sim.unit_by_id(uid)
	if not rt_tgt.is_empty() and int(rt_tgt["side"]) == s:
		for g_rt in (sim.gear[s] as Array):
			if not bool(sim.eff_of(String((g_rt as Dictionary)["cid"])).get(
					"target_ally_pay_draw", false)):
				continue
			if bool(g_rt.get("exhausted", false)) or sim.available_energy(s) < 1:
				continue
			sim._pay_single(s, {"energy": 1})
			sim.sync_rune_counters(s)
			g_rt["exhausted"] = true
			sim.draw_cards(s, 1)
			sim.log_line("  「%s」：你选择友方单位为目标 → 支付 [1] 并横置，抽 1 张" % [
				sim.card_name(String((g_rt as Dictionary)["cid"]))], "good")
			break
	# 飓风席卷：逐人选择，选定后推进到下一位玩家（取消 = 放弃本次弹回）
	if kind == "bounce_choice":
		var bc_cast := int(sim.pending_target.get("cast_side", s))
		var bc_order: Array = sim.pending_target.get("order", [])
		var bc_step := int(sim.pending_target.get("step", 0))
		var bc_cid := String(sim.pending_target.get("cid", ""))
		sim.pending_target = {}
		sim._do_target(s, "bounce", -1, uid, {"spell": true, "src_cid": bc_cid})
		sim._bounce_each_advance(bc_cast, bc_cid, bc_order, bc_step + 1,
			sim._ai_side_of(bc_cast))
		sim.changed.emit()
		return true
	# 清理门户：人类侧点选自己要摧毁的单位
	if kind == "cleanup_destroy_own":
		return sim._resolve_cleanup_choice(s, uid)
	# 醒神花 [T] 的休眠费：人类手选一名活跃的友方[强力]单位。
	if kind == "exhaust_ally_mighty":
		var ea_u = sim.unit_by_id(uid)
		var ea_n := int(sim.pending_target.get("n", 1))
		var ea_cid := String(sim.pending_target.get("cid", ""))
		sim.pending_target = {}
		if ea_u.is_empty() or int(ea_u.get("side", -1)) != s \
				or bool(ea_u.get("exhausted", false)) or sim._eff_might(ea_u) < 5:
			sim.log_line("  「%s」：所选单位不是活跃的[强力]友方 → 不发动" % [
				sim.card_name(ea_cid)], "sys")
		else:
			sim._exhaust_unit(ea_u)
			sim.draw_cards(s, ea_n)
			sim.log_line("  「%s」：休眠「%s」→ 抽 %d 张" % [
				sim.card_name(ea_cid), sim.card_name(String(ea_u.get("cid", ""))), ea_n], "good")
		sim.changed.emit()
		return true
	# 诱人仙灵 / 娅希拉：人类侧直接点选要拉走的敌方单位（基地/战场均可）。
	if kind == "pull_enemy_to_bf":
		var pe_to := int(sim.pending_target.get("to_bf", -1))
		var pe_u = sim.unit_by_id(uid)
		sim.pending_target = {}
		if pe_u.is_empty() or int(pe_u["side"]) == s or pe_to < 0:
			sim.log_line("  选择：要拉走的敌方单位已离场 → 不拉", "sys")
		elif sim.bf_of(int(pe_u["col"]), int(pe_u["row"])) == pe_to:
			sim.log_line("  选择：该单位已在该战场 → 不移动", "sys")
		elif not sim.shield_gate(s, pe_u):
			sim.log_line("  选择：付不起 [法盾] → 不拉", "sys")
		else:
			sim._pull_enemy_to_bf(pe_u, pe_to)
			sim.log_line("  选择：将敌方「%s」拉到 %s" % [
				sim.card_name(String(pe_u["cid"])), sim.bf_label(pe_to)], "good")
		sim.changed.emit()
		sim._chain_tick()
		return true
	var echo_again := bool(sim.pending_target.get("echo_again", false))
	var echo_cid := String(sim.pending_target.get("cid", ""))
	# UNL 第 14 批：重复执行时「决定方」与「法术控制者」可能不是同一人
	# （曼舞手雷：被伤害单位的控制者付费用重新指定目标，但法术仍属施法者）。
	var owner_side := int(sim.pending_target.get("owner_side", s))
	var extra := {"n": int(sim.pending_target.get("n", 0)),
		"src_cid": String(sim.pending_target.get("cid", "")),
		"bf": int(sim.pending_target.get("bf", -1)),
		"spell": bool(sim.pending_target.get("spell", false)),
		"bf_only": bool(sim.pending_target.get("bf_only", false)),
		# 透体圣光：只有第一发限战场，第二发（另一名单位）含基地。
		"bf_only_first": bool(sim.pending_target.get("bf_only_first", false)),
		"base_only": bool(sim.pending_target.get("base_only", false)),
		"n_if_attacker": int(sim.pending_target.get("n_if_attacker", 0)),
		"max_might": int(sim.pending_target.get("max_might", 0)),
		"gear_uid": int(sim.pending_target.get("gear_uid", -1)),
		"cost_paid": bool(sim.pending_target.get("cost_paid", false)),
		"ven040": bool(sim.pending_target.get("ven040", false)),
		# 暗刃：摧毁后由该单位的控制者抽 N 张
		"draw_owner": int(sim.pending_target.get("draw_owner", 0)),
		"draw_on_kill": bool(sim.pending_target.get("draw_on_kill", false)),
		"banish_on_kill": bool(sim.pending_target.get("banish_on_kill", false)),
		"channel_on_kill": bool(sim.pending_target.get("channel_on_kill", false)),
		"coin_on_kill": bool(sim.pending_target.get("coin_on_kill", false)),
		"then_move_ally": bool(sim.pending_target.get("then_move_ally", false)),
		"n_empowered": int(sim.pending_target.get("n_empowered", 0)),
		"solo_extra": int(sim.pending_target.get("solo_extra", 0)),
		"exclude_tag": String(sim.pending_target.get("exclude_tag", "")),
		"scope": String(sim.pending_target.get("scope", "any")),
		"allow_base": bool(sim.pending_target.get("allow_base", false)),
		"domain": String(sim.pending_target.get("domain", "")),
		"unless_draw": int(sim.pending_target.get("unless_draw", 0)),
		"shots": int(sim.pending_target.get("shots", 1)),
		"exclude_uid": int(sim.pending_target.get("exclude_uid", -1)),
		"exclude_prev": bool(sim.pending_target.get("exclude_prev", false)),
		"same_loc": bool(sim.pending_target.get("same_loc", false)),
		"same_loc_uid": int(sim.pending_target.get("same_loc_uid", -1)),
		"floor": int(sim.pending_target.get("floor", 0)),
		"bounce_if_stunned": bool(sim.pending_target.get("bounce_if_stunned", false)),
		"splash_n": int(sim.pending_target.get("splash_n", 0)),
		"splash_same_bf": bool(sim.pending_target.get("splash_same_bf", false)),
		"pay_power": int(sim.pending_target.get("pay_power", 0)),
		"coin_if_enemy": int(sim.pending_target.get("coin_if_enemy", 0)),
		"coin_if_own": int(sim.pending_target.get("coin_if_own", 0)),
		"bulwark": bool(sim.pending_target.get("bulwark", false)),
		"echo_again": echo_again,
		"then_predict": bool(sim.pending_target.get("then_predict", false)),
		"then_predict_n": int(sim.pending_target.get("then_predict_n", 1)),
		# UNL 第 14 批
		"owner_side": owner_side,
		"base_n": int(sim.pending_target.get("base_n", 0)),
		"repeat_by_target_controller": bool(sim.pending_target.get("repeat_by_target_controller", false)),
		"repeat_cost": sim.pending_target.get("repeat_cost", {"power_any": 1}),
		"trash_replay_if_might_le": int(sim.pending_target.get("trash_replay_if_might_le", 0)),
		"trash_replay_cost": sim.pending_target.get("trash_replay_cost", {"power_any": 1}),
		"chosen": (sim.pending_target.get("chosen", []) as Array).duplicate(),
		"remaining": int(sim.pending_target.get("remaining", 1)),
		"here": bool(sim.pending_target.get("here", false)),
		"exclude_self": bool(sim.pending_target.get("exclude_self", false)),
		"destroy_if_stunned": bool(sim.pending_target.get("destroy_if_stunned", false)),
		"from_flexible": bool(sim.pending_target.get("from_flexible", false)),
		"azir_attach": bool(sim.pending_target.get("azir_attach", false)),
		"animal_gain": bool(sim.pending_target.get("animal_gain", false)),
		"make_fleeting": bool(sim.pending_target.get("make_fleeting", false)),
		"no_move": bool(sim.pending_target.get("no_move", false)),
		"multi_spec": sim.pending_target.duplicate(true),
		# 轮回绝境：两段选择共用同一组增减战力数值。
		"rad_fight_debuff": int(sim.pending_target.get("debuff", -2)),
		"rad_fight_buff": int(sim.pending_target.get("buff", 2)),
		"morde": sim.pending_target.get("morde", {}),
		"gear": sim.pending_target.get("gear", {}),
		"host_uid": int(sim.pending_target.get("host_uid", -1)),
		# 蔚/蕾欧娜「进攻时眩晕」：移动路径选完目标后要补上被挂起的 showdown；
		# [伏击] 打出路径要补回对决/响应流程的推进。
		"resume_attack": bool(sim.pending_target.get("resume_attack", false)),
		"react_resume": (sim.pending_target.get("react_resume", {}) as Dictionary).duplicate(true)}
	sim.pending_target = {}
	var ok = sim._do_target(owner_side, kind, src_uid, uid, extra)
	if vex_after_uid >= 0:
		sim._on_unit_played_opp_triggers(s, vex_after_uid)
	if echo_again:
		sim._schedule_echo_after_target(s, echo_cid)
	if kind == "reveal_dmg" or kind == "reveal_stun":
		sim._finish_pending_attack()
	if bool(extra.get("resume_attack", false)):
		sim._finish_pending_attack()
	var rs_react := extra.get("react_resume", {}) as Dictionary
	if not rs_react.is_empty():
		sim._resume_react_after_choice(rs_react)
	# 法术结算收尾：官方「法术按描述效果执行，随后放入废牌堆」。
	# 若该 op 还挂起了后续目标（多段伤害等），则等最后一次结算完再收。
	# UNL 第 14 批：重复执行待决期间同样不能收尾（法术仍在链上）。
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_repeat_exec.is_empty():
		return ok
	if not sim.pending_spell.is_empty():
		var scid := String(sim.pending_spell.get("cid", ""))
		var sspell: Dictionary = sim.spell_of(scid)
		# 仍有后续 op 未结算时不收尾（shots 之类的多段由 extra.shots 控制）
		if int(extra.get("shots", 1)) <= 1:
			# 法术进谁的废牌堆由法术控制者决定（重复执行时决定方可能是对手）
			sim._finish_spell(int(sim.pending_spell.get("side", owner_side)), scid)
	else:
		# UNL 第 14 批：play_spell 旧路径没有 pending_spell，卡在打出时就进了废牌堆 →
		# 在这里把「从废牌堆再次打出」的请求转正。
		sim._promote_replay_req(owner_side)
		sim._chain_tick()   # 340：链上法术效果执行完毕 → 继续后续判定（340.2/340.4）
	return ok


static func resolve_target_index(sim: Variant, s: int, idx: int) -> bool:
	# 通用「选择一项」浮层（卡莎 / 奇亚娜 / 厄运小姐 / 自适应机器人 / 玛尔扎哈）
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and sim.pending_target.has("option_actions") \
			and String(sim.pending_target.get("kind", "")) != "steal_pay":
		var cpt = sim.pending_target
		var acts: Array = cpt.get("option_actions", [])
		var rs_react := (cpt.get("react_resume", {}) as Dictionary).duplicate(true)
		# 暗置选项（虚空掠夺者二选一：经验/目标不足的一项）即使被强行提交也不生效，
		# 待决浮层保留，玩家仍可点另一项。
		var c_dis: Array = cpt.get("option_disabled", [])
		if idx >= 0 and idx < c_dis.size() and bool(c_dis[idx]):
			return false
		sim.pending_target = {}
		if idx < 0 and not sim.pending_legend_t.is_empty():
			sim.pending_legend_t = {}
			sim.legend_t_target[s] = -1
			sim.clear_manual_recycle(s)
		if idx >= 0 and idx < acts.size():
			# 人类 + 手动回费：选项本身要付符能 → 先挂起支付页，确认后再结算该选项。
			if sim._defer_choice_pay(s, acts[idx] as Dictionary, String(cpt.get("cid", ""))):
				sim.changed.emit()
				return true
			sim._resolve_choice_action(s, acts[idx])
		# 进攻触发的选择（艾娃等）结算完 → 补上被挂起的 showdown
		sim._finish_pending_attack()
		if not rs_react.is_empty():
			sim._resume_react_after_choice(rs_react)
		sim._chain_tick()
		sim.changed.emit()
		return true
	# 预选目标遇到 [法盾]：0 = 支付并上链；1 = 取消技能（不入链）
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "prechain_shield":
		sim._prechain_shield_choice(s, idx)
		sim._chain_tick()
		sim.changed.emit()
		return true
	var ok_i = sim._resolve_target_index_impl(s, idx)
	# 待决选项结算完成 → 若它来自链项（触发式技能），继续 340 收尾。
	sim._chain_tick()
	return ok_i


static func _resolve_target_index_impl(sim: Variant, s: int, idx: int) -> bool:
	if sim.pending_target.is_empty() or int(sim.pending_target.get("side", -1)) != s:
		return false
	var kind := String(sim.pending_target["kind"])
	var opts: Array = sim.pending_target.get("options", [])
	# 远古巨龙（FAQ 62）：目标选项与「跳过此位置」共用同一选项下标。
	if kind == "each_location_damage":
		var el_opts: Array = _pending_target_options(sim, s)
		if idx < 0 or idx >= el_opts.size():
			return false
		var el_o: Dictionary = el_opts[idx]
		if String(el_o.get("type", "")) == "each_location_skip":
			return sim._prechain_skip_location(s, int(el_o.get("loc", -2)))
		var el_uid := int(el_o.get("uid", -1))
		if el_uid < 0:
			return false
		return sim.resolve_target(s, el_uid)
	# FAQ 29：护盾 / 伤害翻倍的替换顺序。idx 0 = 先护盾（旧口径），1 = 先翻倍。
	if kind == "replacement_order":
		if idx < 0 or idx > 1:
			return false
		var ro_uid := int(sim.pending_target.get("src_uid", -1))
		sim.pending_target = {}
		sim._record_replacement_order(ro_uid, idx == 0)
		sim.changed.emit()
		sim._resume_combat_after_replacement()
		return true
	# FAQ 29 / 规则 372：摧毁事件的替换链。idx < 候选数 = 应用该替换；
	# 最后一个选项 = 不替换（单位被摧毁）。
	if kind == "replacement_chain":
		return sim._resolve_replacement_chain(s, idx)
	# 灵魂折镜：支付 [A] 的确认页（FAQ 24/25）。0 = 支付并夺权，1 = 不支付。
	if kind == "steal_pay":
		var sp_pay: Dictionary = sim.pending_target
		sim.pending_target = {}
		var ok_pay: bool = sim._resolve_steal_pay_choice(s, sp_pay, idx)
		sim.changed.emit()
		return ok_pay
	# 灵魂折镜：完整重选 plan（FAQ 25）。0 = 完成；其余为逐槽改动。
	if kind == "steal_retarget_plan":
		return sim._resolve_steal_retarget_plan(s, idx)
	# 灵魂折镜：旧单目标重选（AI/无头沿用）。
	if kind == "steal_retarget":
		var sr_pt = sim.pending_target
		sim.pending_target = {}
		if idx >= 0 and idx < opts.size():
			var sr_uid := int(opts[idx])
			var sr_oi = sim._chain_index_of_seq(int(sr_pt.get("orig_seq", -1)))
			if sr_oi >= 0:
				sim._apply_stolen_retarget(sim.spell_chain[sr_oi], sr_uid)
				var sr_tu = sim.unit_by_id(sr_uid)
				sim.log_line("  「灵魂折镜」：为「%s」重新指定目标为「%s」" % [
					sim.card_name(String(sr_pt.get("spell_cid", ""))),
					sim.unit_name(sr_tu) if not sr_tu.is_empty() else "?"], "gold")
			else:
				sim.log_line("  「灵魂折镜」：被夺取的法术已不在链上 → 重选目标落空", "sys")
		else:
			sim.log_line("  「灵魂折镜」：保持原有目标选择", "sys")
		var sr_resume: Dictionary = sr_pt.get("resume_counter_item", {})
		if not sr_resume.is_empty():
			sim._after_resolution(sr_resume)
		sim.changed.emit()
		return true
	# [亮出] 的「不亮出」哨兵（idx = 候选数）：跳过亮出，但仍结算后续效果
	# （战前仪式的 +2 是无条件的，只有「让两枚符文活跃」是亮出奖励）。
	if kind == "showoff" and idx == opts.size():
		var pt_so = sim.pending_target
		sim.pending_target = {}
		sim.do_showoff(s, String(pt_so.get("cid", "")), {"skip": true},
			pt_so.get("showoff_spec", {}) as Dictionary)
		return true
	# 「查看牌库顶 N 张」的「全部回收」哨兵（idx = 候选数；候选为空时 idx 0
	# 也走这里）：把看过的牌全部放回牌库底，不拿任何一张。
	if kind == "peek_pick" and (idx < 0 or idx >= opts.size()):
		var pp_cid := String(sim.pending_target.get("cid", ""))
		var pp_take := int(sim.pending_target.get("take", 0))
		var pp_deck: Array = sim.ps[s]["deck"]
		var pp_looked: Array = []
		for _ppi in range(pp_take):
			if not pp_deck.is_empty():
				pp_looked.append(String(pp_deck.pop_back()))
		for pp_x in pp_looked:
			pp_deck.insert(0, pp_x)
		sim.pending_target = {}
		sim.log_line("%s「%s」：本批不拿牌 → %d 张全部回收（放回牌库底）" % [
			sim.side_name(s), sim.card_name(pp_cid), pp_looked.size()], "sys")
		sim.changed.emit()
		return true
	if idx < 0 or idx >= opts.size():
		# 「查看牌库顶 N 张」一张都不符合条件：真人看到的灰色牌只有确认/回收，
		# 自动路径（idx 0）也按全部回收收尾，不能把待决挂死。
		var rp_nop: Dictionary = sim.pending_target.get("op", {}) as Dictionary
		if kind == "rad_pick" and opts.is_empty() \
				and not (rp_nop.get("seen", []) as Array).is_empty():
			var rp_nuid := int(sim.pending_target.get("src_uid", -1))
			sim.pending_target = {}
			sim._apply_rad_op(s, String(rp_nop.get("_cid", "")), rp_nop, rp_nuid, false)
			return true
		return false
	# 凯南进攻：先确认是否支付，支付后再选眩晕目标。
	if kind == "attack_pay_stun_choice":
		var ap_pt = sim.pending_target
		sim.pending_target = {}
		if idx == 0:
			var ap_n := int(ap_pt.get("n", 2))
			var ap_s := int(ap_pt.get("side", s))
			if sim.available_energy(ap_s) >= ap_n:
				sim._pay_single(ap_s, {"energy": ap_n})
				sim.sync_rune_counters(ap_s)
				var ap_u = sim.unit_by_id(int(ap_pt.get("src_uid", -1)))
				sim._attack_stun_offer(ap_s, ap_u, int(ap_pt.get("bf", -1)), true)
		else:
			sim.log_line("  「%s」进攻：选择不支付 → 不眩晕" % sim.card_name(String(ap_pt.get("cid", ""))), "sys")
			sim._finish_pending_attack()
		sim.changed.emit()
		return true
	# [伏击]：人类选好战场 → 支付并把单位作为 [反应] 牌打出。
	if kind == "ambush_bf":
		var ab_pt = sim.pending_target
		sim.pending_target = {}
		if bool(ab_pt.get("hero", false)):
			return sim._commit_hero_react(s, int(opts[idx]),
				String(ab_pt.get("phase", "")))
		return sim._commit_ambush_react(s, int(ab_pt.get("hi", -1)), int(opts[idx]),
			String(ab_pt.get("phase", "")))
	# 清理门户：人类侧选择要摧毁的自己单位（options = 自己单位的 uid）。
	if kind == "cleanup_destroy_own":
		return sim._resolve_cleanup_choice(s, int(opts[idx]))
	# 破厄新生 / 时光交错：强制额外费用的友方单位由玩家选择。
	if kind == "rad_extra_unit_cost":
		var re_mode := String(sim.pending_target.get("mode", ""))
		var re_cid := String(sim.pending_target.get("cid", ""))
		var re_src := int(sim.pending_target.get("src_uid", -1))
		var re_then: Array = (sim.pending_target.get("then_ops", []) as Array).duplicate(true)
		sim.pending_target = {}
		sim._rad_extra_unit_cost(s, re_cid, re_mode, int(opts[idx]), re_then, re_src)
		return true
	# 同时触发排序浮层：选择下一个要结算的触发。
	if kind == "permutation":
		sim.pending_target = {}
		sim.resolve_permutation(idx)
		return true
	# 控潮者：先确认是否使用技能（0=使用，1=不触发），确认后才进入选目标。
	if kind == "swap_confirm":
		var sq = sim.pending_target
		sim.pending_target = {}
		if idx == 0:
			var sq_src := int(sq.get("src_uid", -1))
			if sim.unit_by_id(sq_src).is_empty() or not sim._has_swap_target(s, sq_src):
				sim._finalize_swap_preconfirm(s, sq, -1)
			else:
				sim.pending_target = {"side": s, "kind": "swap_preconfirm",
					"src_uid": sq_src, "cid": String(sq.get("cid", "")),
					"title": "控潮者：选择换位目标（取消则不触发）"}
				sim.log_line("%s 「%s」：确认使用技能 → 选择一名在其他位置的友方单位换位" % [
					sim.side_name(s), sim.card_name(String(sq.get("cid", "")))], "sys")
		else:
			sim._finalize_swap_preconfirm(s, sq, -1)
		sim.changed.emit()
		return true
	# UNL 第 15 批：喷射球果三段链（可选移动 → 选敌方单位 → 选落点 → 可选眩晕）
	if kind.begins_with("fruit_"):
		return sim._fruit_advance(s, idx)
	# UNL 第 16 批：守门者马杜里 [T] —— 选一处战力压制的敌方战场，真实移动到该处
	if kind == "gatekeeper_bf":
		var gk_bf := int(opts[idx])
		var gk_uid := int(sim.pending_target.get("src_uid", -1))
		sim.pending_target = {}
		var gk_me = sim.unit_by_id(gk_uid)
		if gk_me.is_empty():
			return true
		# 官方无移动距离限制（效果移动）：落到目标战场任一空格，无空格则叠放首格
		var gk_cols: Array = [0, 1, 2] if gk_bf == 0 else [4, 5, 6]
		var gk_c := int(gk_cols[0])
		for gcc in gk_cols:
			if sim.units_at(gcc, sim.BF_ROW).is_empty():
				gk_c = gcc
				break
		var gk_oc := int(gk_me["col"])
		var gk_or := int(gk_me["row"])
		sim._effect_move_to(gk_me, "bf%d" % gk_bf)
		# 效果移动：不改变休眠状态（马杜里本就永久横置）
		sim.log_line("%s 「%s」支付[K] → 移动 (%d,%d) → %s 的 (%d,%d)" % [
			sim.side_name(s), sim.card_name(String(gk_me["cid"])), gk_oc, gk_or,
			sim.bf_label(gk_bf), gk_c, sim.BF_ROW], "good")
		sim.recompute_control()
		sim.changed.emit()
		return true
	# UNL 第 17 批：峡谷先锋 [绝念] —— 从手牌打出所选单位到基地（无视费用）
	if kind == "dk_hand_unit":
		var dk_cid := String(opts[idx])
		sim.pending_target = {}
		var dh: Array = sim.ps[s]["hand"]
		var dhi := dh.rfind(dk_cid)
		if dhi < 0 or not sim._is_unit_card(dk_cid):
			sim.log_line("%s [绝念]：所选牌已不在手牌 → 不打出" % sim.side_name(s), "sys")
			sim.changed.emit()
			return true
		dh.remove_at(dhi)
		var dk_u = sim.uid_seq
		sim.uid_seq += 1
		sim.units.append({
			"uid": dk_u, "cid": dk_cid, "side": s, "col": sim._first_deploy_col(s),
			"row": sim.DEPLOY[s], "exhausted": true, "damage": 0, "buff_s": 0,
			"move_count": 0, "immune": false, "card": (sim.cards.get(dk_cid, {}) as Dictionary).duplicate(true),
			"empowered": 0})
		sim.log_line("%s 「峡谷先锋」[绝念]：无视费用从手牌打出「%s」到基地" % [
			sim.side_name(s), sim.card_name(dk_cid)], "good")
		sim._note_card_played(s, dk_cid)
		sim.apply_on_play(s, sim.cards.get(dk_cid, {}), dk_u)
		sim.changed.emit()
		return true
	# options 可能是卡牌 id（String）、战场下标（int）或 [亮出] 候选（Dictionary），
# 不能无条件 String()，否则会对非字符串参数报错并中断结算。
	var raw_opt: Variant = opts[idx]
	var cid := String(raw_opt) if typeof(raw_opt) == TYPE_STRING else ""
	var gu := -1
	var uids: Array = sim.pending_target.get("option_uids", [])
	if idx < uids.size():
		gu = int(uids[idx])
	var gear_uid := int(sim.pending_target.get("gear_uid", -1))
	var echo_again := bool(sim.pending_target.get("echo_again", false))
	var echo_cid := String(sim.pending_target.get("cid", ""))
	var src_uid := int(sim.pending_target.get("src_uid", -1))
	# [灵便] 的贴附待决：清空 pending_target 前保存，结算时不再收 [装配] 费用。
	var from_flexible := bool(sim.pending_target.get("from_flexible", false))
	var flex_pay: Dictionary = (sim.pending_target.get("gear_pay", {}) as Dictionary).duplicate(true)
	# 魅惑妖术的位置候选：pending_target 在 match 前会清空，必须先保存。
	var charm_locs: Array = (sim.pending_target.get("locs", []) as Array).duplicate()
	var charm_uid := int(sim.pending_target.get("src_uid", -1))
	var foe := int(sim.pending_target.get("foe", -1))
	var n := int(sim.pending_target.get("n", 1))
	var src_cid := String(sim.pending_target.get("cid", ""))
	var src_name = sim.card_name(src_cid)
	# 反制目标选择：把选中的链项 seq 写回反制链项，再继续法术对决。
	var counter_seqs: Array = sim.pending_target.get("option_seqs", [])
	var counter_chain_seq := int(sim.pending_target.get("chain_seq", -1))
	var take_n := int(sim.pending_target.get("take", 0))
	var showoff_spec: Dictionary = sim.pending_target.get("showoff_spec", {})
	# 四个「可以选择」挑选浮层的上下文（pending_target 清空前保存）
	var pick_to_bf := int(sim.pending_target.get("to_bf", -1))
	var pick_ceiling := int(sim.pending_target.get("ceiling", 0))
	var pick_revealed := String(sim.pending_target.get("revealed", ""))
	var pick_finish_attack := bool(sim.pending_target.get("finish_attack", false))
	var rad_o: Dictionary = sim.pending_target.get("op", {})
	var rad_pk := String(sim.pending_target.get("pick_kind", ""))
	var rad_uid := int(sim.pending_target.get("src_uid", -1))
	var pick_modes: Array = sim.pending_target.get("modes", [])
	var dt_gain := bool(sim.pending_target.get("gain_tag", false))
	var dt_key := String(sim.pending_target.get("tag_key", ""))
	var dt_n := int(sim.pending_target.get("buff_n", 0))
	var ex_ret: bool = bool(sim.pending_target.get("exile_return_on_hold", false))
	# UNL 第 13 批：具名放逐区的 key 必须在 pending_target 清空前保存
	var ex_pocket := String(sim.pending_target.get("pocket", "sarcophagus"))
	# 多步挑选链：本步只记选择，不进通用 match；全部选完由 _chain_finish 结算
	if bool(sim.pending_target.get("chain", false)) and not sim.pick_chain.is_empty():
		var ch_val: Variant = opts[idx]
		if bool(sim.pending_target.get("echo_again", false)):
			sim.pick_chain["echo_again"] = true
		sim._chain_advance(s, ch_val)
		return true
	sim.pending_target = {}
	match kind:
		"retreat_bf":
			# 禁军之墙：选定的战场 → 该处全部友方单位移回基地。
			sim._retreat_friendly_bf(s, int(opts[idx]), src_cid)
			sim.changed.emit()
			return true
		"counter_target":
			# 反制牌选定链上任意法术（可以是自己的）→ 写回目标 seq 并继续对决。
			var ct_seq := int(counter_seqs[idx]) if idx < counter_seqs.size() else -1
			var ct_idx = sim._chain_index_of_seq(counter_chain_seq)
			var ct_ti = sim._chain_index_of_seq(ct_seq)
			if ct_idx >= 0 and ct_ti >= 0:
				(sim.spell_chain[ct_idx] as Dictionary)["counter_target_seq"] = ct_seq
				var ct_it: Dictionary = sim.spell_chain[ct_ti]
				sim.log_line("%s「%s」：选择反制 %s 的「%s」" % [
					sim.side_name(s), src_name, sim.side_name(int(ct_it.get("side", -1))),
					sim.card_name(String(ct_it.get("cid", "")))], "gold")
			else:
				sim.log_line("%s「%s」：所选反制目标已不在结算链上 → 反制落空" % [
					sim.side_name(s), src_name], "sys")
			sim.grant_priority(s)
			sim.changed.emit()
			sim._advance_cycle()
			return true
		"move_damage_any":
			# 阿卡丽：把所选单位交给 _do_target 结算伤害
			sim._do_target(s, "move_damage_any", src_uid, int(opts[idx]), {"n": n})
			sim.changed.emit()
			return true
		"equip":
			# [装配]：把选中的单位 uid 交给统一的 _do_target，支付装配费用并贴附。
			# [灵便] 打出时的贴附不收费。
			sim._do_target(s, "equip", src_uid, int(opts[idx]),
				{"src_cid": src_cid, "gear_uid": gear_uid,
					"from_flexible": from_flexible})
		"flexible_target":
			# [灵便] 打出：选定宿主（-1 = 基地/不贴附）后才把装备打上结算链。
			var ft_uid := int(opts[idx]) if idx >= 0 and idx < opts.size() else -1
			sim._push_gear_play_chain(s, src_cid, ft_uid, flex_pay)
			sim.changed.emit()
			return true
		"charm_dest":
			# 魅惑妖术：把第一段选中的敌方单位移动到所选位置（基地 / 另一处战场）。
			# 下标越界/候选缺失时不能默认回基地（会绕过卑鄙之喉的巢穴等位置限制）。
			var cd_loc := String(charm_locs[idx]) \
				if idx >= 0 and idx < charm_locs.size() else ""
			var cd_u = sim.unit_by_id(charm_uid)
			if cd_loc == "" and not cd_u.is_empty():
				sim.log_line("%s「%s」：落点候选已失效 → 不移动" % [
					sim.side_name(s), sim.card_name(src_cid)], "sys")
			if not cd_u.is_empty() and cd_loc != "":
				sim._forced_move_unit_loc(cd_u, cd_loc)
			if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
				sim._finish_spell(s, src_cid)
			sim._chain_tick()
			sim.changed.emit()
			return true
		"move_mutual_dest":
			# 猛龙摆尾：把第一段选中的敌方单位移到终点，再在该终点选另一名敌方互伤。
			# 下标越界/候选缺失 → 不移动，更不能默认回基地。
			var mmd_loc := String(charm_locs[idx]) \
				if idx >= 0 and idx < charm_locs.size() else ""
			var mmd_u = sim.unit_by_id(charm_uid)
			if not mmd_u.is_empty() and mmd_loc != "":
				sim._forced_move_unit_loc(mmd_u, mmd_loc)
			var mmd_has := false
			for mmd_x in sim.units:
				if int(mmd_x["side"]) != s and int(mmd_x["uid"]) != charm_uid \
						and sim.loc_of(mmd_x) == mmd_loc:
					mmd_has = true
					break
			if mmd_has:
				sim.pending_target = {"side": s, "kind": "mutual_damage", "src_uid": charm_uid,
					"cid": src_cid, "spell": true, "exclude_uid": charm_uid,
					"same_loc_uid": charm_uid}
				sim.log_line("  「%s」：选择另一名位于终点的敌方单位，与被移动者互相造成战力伤害" % [
					sim.card_name(src_cid)], "sys")
			else:
				sim.log_line("  「%s」：终点没有其他敌方单位 → 互伤段不执行" % [
					sim.card_name(src_cid)], "sys")
				sim.pending_target = {}
				if not sim.pending_spell.is_empty() \
						and String(sim.pending_spell.get("cid", "")) == src_cid:
					sim._finish_spell(s, src_cid)
				sim._chain_tick()
			sim.changed.emit()
			return true
		"spell_mode":
			# 通用「选择一个效果」：按所选模式重跑该段 ops
			var mode_d: Dictionary = {}
			if idx < pick_modes.size():
				mode_d = pick_modes[idx] as Dictionary
			var mops: Array = mode_d.get("ops", [])
			sim.log_line("%s「%s」：选择「%s」" % [
				sim.side_name(s), src_name, String(mode_d.get("text", ""))], "sys")
			sim._apply_spell(s, src_cid, mops)
			if sim.pending_target.is_empty() and sim.pending_peek.is_empty() \
					and not sim.pending_spell.is_empty() \
					and String(sim.pending_spell.get("cid", "")) == src_cid:
				sim._finish_spell(s, src_cid)
			sim.changed.emit()
			return true
		"to_deck_choice":
			# 持卫的裁决第二段：拥有者把该单位置于牌库顶（idx 0）或底（idx 1）
			var td_u = sim.unit_by_id(src_uid)
			if td_u.is_empty():
				sim.log_line("%s「%s」：所选单位已不在场" % [sim.side_name(s), src_name], "sys")
			else:
				var td_side := int(td_u["side"])
				var td_cid := String(td_u["cid"])
				var td_name = sim.card_name(td_cid) if td_cid != "" else "随从"
				var td_tok := bool(td_u.get("is_token", false)) or td_cid == ""
				sim.detach_gear_of(src_uid)
				for i in range(sim.units.size()):
					if int(sim.units[i]["uid"]) == src_uid:
						sim.units.remove_at(i)
						break
				if td_tok:
					sim.log_line("%s「%s」：「%s」是指示物 → 直接移出战场（不进牌库）" % [
						sim.side_name(s), src_name, td_name], "sys")
				else:
					var td_deck: Array = sim.ps[td_side]["deck"]
					if idx == 0:
						td_deck.append(td_cid)
						sim.log_line("%s「%s」：将「%s」置于 %s 牌库顶" % [
							sim.side_name(s), src_name, td_name, sim.side_name(td_side)], "good")
					else:
						td_deck.insert(0, td_cid)
						sim.log_line("%s「%s」：将「%s」置于 %s 牌库底" % [
							sim.side_name(s), src_name, td_name, sim.side_name(td_side)], "good")
				sim.recompute_control()
			if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
				sim._finish_spell(s, src_cid)
		"echo_bf":
			# 回音击第一段：选定战场 → 选择其他位置的友方单位
			var bf_e := int(opts[idx])
			var uopts: Array = []
			for u in sim.units:
				if int(u["side"]) == s and sim.bf_of(int(u["col"]), int(u["row"])) != bf_e:
					uopts.append(int(u["uid"]))
			if uopts.is_empty():
				sim.log_line("%s「%s」：其他位置没有友方单位 → 效果落空" % [
					sim.side_name(s), src_name], "sys")
				if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
					sim._finish_spell(s, src_cid)
			else:
				sim.pending_target = {"side": s, "kind": "echo_unit", "src_uid": -1,
					"cid": src_cid, "spell": true, "options": uopts,
					"option_uids": uopts, "to_bf": bf_e, "n": 2,
					"title": "选择一名其他位置的友方单位"}
				sim.log_line("  → 选择一名其他位置的友方单位移入战场 %s" % sim.bf_label(bf_e), "sys")
		"echo_unit":
			# 回音击第二段：把所选单位移入战场，并本回合 [S]+2
			var eu_uid := int(opts[idx])
			var eu = sim.unit_by_id(eu_uid)
			if eu.is_empty() or pick_to_bf < 0:
				sim.log_line("  → 所选单位已不在场 → 效果落空", "sys")
			else:
				var cols_e: Array = [0, 1, 2] if pick_to_bf == 0 else [4, 5, 6]
				var spot_c := -1
				for cc in cols_e:
					if sim.units_at(cc, sim.BF_ROW).is_empty():
						spot_c = cc
						break
				if spot_c < 0:
					spot_c = int(cols_e[0])
				sim._effect_move_to(eu, "bf%d" % pick_to_bf)
				eu["buff_s"] = int(eu.get("buff_s", 0)) + n
				sim.log_line("  → 「%s」移入战场 %s，本回合 [S]+%d（现 %d）" % [
					sim.card_name(String(eu["cid"])), sim.bf_label(pick_to_bf), n, sim._eff_might(eu)], "good")
				sim.recompute_control()
				if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
					sim._finish_spell(s, src_cid)
		"peek_pick_trash":
			# 奥义！雷铠：选 1 张入手，其余置入废牌堆
			var deck_p3: Array = sim.ps[s]["deck"]
			var looked3: Array = []
			for i3 in range(take_n):
				if not deck_p3.is_empty():
					looked3.append(String(deck_p3.pop_back()))
			var ci3 := looked3.find(cid)
			if ci3 < 0:
				for x3 in looked3:
					deck_p3.append(x3)
				sim.log_line("%s「%s」：所选牌不在牌库顶，效果取消" % [sim.side_name(s), src_name], "sys")
			else:
				looked3.remove_at(ci3)
				(sim.ps[s]["hand"] as Array).append(cid)
				sim._mark_drawn(s, cid)
				for x3 in looked3:
					(sim.ps[s]["trash"] as Array).append(x3)
				sim.log_line("%s「%s」：选取「%s」加入手牌，其余 %d 张置入废牌堆" % [
					sim.side_name(s), src_name, sim.card_name(cid), looked3.size()], "good")
				if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
					sim._finish_spell(s, src_cid)
		"gear_strip":
			# 盗墓贼芭芭拉：所选敌方装备 [已强化] → 解除强化；否则摧毁
			var gs_g = sim._gear_by_uid(gu)
			if gs_g.is_empty():
				sim.log_line("%s「%s」：所选装备已不在场 → 效果取消" % [
					sim.side_name(s), src_name], "sys")
			elif int(gs_g.get("empowered", 0)) > 0:
				gs_g["empowered"] = 0
				sim.log_line("%s「%s」：解除「%s」的 [已强化]" % [
					sim.side_name(s), src_name, sim.card_name(String(gs_g["cid"]))], "good")
			else:
				sim._destroy_gear_by_uid(gu)
				sim.log_line("%s「%s」：摧毁敌方装备「%s」" % [
					sim.side_name(s), src_name, sim.card_name(String(gs_g["cid"]))], "good")
			if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
				sim._finish_spell(s, src_cid)
		"jes_free_gear":
			# 杰斯：摧毁所选友方装备 → 本回合免费打出一件费用 ≤[7] 的装备（原型自动选最高费）
			var jg = sim._gear_by_uid(gu)
			if jg.is_empty() or int(jg.get("side", -1)) != s:
				sim.log_line("%s「%s」：所选装备已不在场 → 效果取消" % [
					sim.side_name(s), src_name], "sys")
			else:
				var jcid := String(jg["cid"])
				sim._destroy_gear_by_uid(gu)
				sim.free_gear_limit[s] = 7
				sim.log_line("%s「%s」：摧毁友方装备「%s」→ 本回合可无视法力费用打出一件 ≤[7] 费装备（仍需支付符能费用）" % [
					sim.side_name(s), src_name, sim.card_name(jcid)], "gold")
		"trash_to_hand_any":
			# 往日阴影：从任意废牌堆取回单位（返回其所属手牌），最多 N 名
			var owner_t := -1
			var at_t := -1
			for sd_t in [0, 1]:
				var atx := (sim.ps[sd_t]["trash"] as Array).rfind(cid)
				if atx >= 0:
					owner_t = sd_t
					at_t = atx
					break
			if owner_t >= 0:
				(sim.ps[owner_t]["trash"] as Array).remove_at(at_t)
				(sim.ps[owner_t]["hand"] as Array).append(cid)
				sim.log_line("%s「%s」：从%s废牌堆取回「%s」到其手牌" % [
					sim.side_name(s), src_name, sim.side_name(owner_t), sim.card_name(cid)], "good")
			var left_n := n - 1
			var more: Array = []
			for sd_t in range(2):
				for tcid in (sim.ps[sd_t]["trash"] as Array):
					if sim._is_unit_card(String(tcid)):
						more.append(String(tcid))
			if left_n > 0 and not more.is_empty():
				sim.pending_target = {"side": s, "kind": "trash_to_hand_any", "src_uid": -1,
					"cid": src_cid, "spell": true, "options": more, "n": left_n}
				sim.log_line("  还可再取回 %d 名单位" % left_n, "sys")
			elif not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
				sim._finish_spell(s, src_cid)
		"rad_pick":
			# RAD 全量补完表：所有「选择」统一由通用解释器收口
			sim._do_rad_pick(s, idx, opts, rad_o, rad_uid, rad_pk)
			sim.changed.emit()
			return true
		# ---------- 完整选择性：四处「可以」由玩家真实挑选 ----------
		"declare_tag":
			# 夺命名单（装备宣告）/ 艾翁（单位获得标签）
			var dt_t := String(opts[idx])
			if dt_gain:
				var dt_u = sim.unit_by_id(src_uid)
				if dt_u.is_empty():
					sim.log_line("  「%s」已离场 → 无法获得标签" % src_name, "sys")
				else:
					var dt_arr: Array = (sim.unit_extra_tags.get(src_uid, []) as Array).duplicate()
					if not dt_arr.has(dt_t):
						dt_arr.append(dt_t)
					sim.unit_extra_tags[src_uid] = dt_arr
					sim.log_line("%s「%s」获得属性标签「%s」" % [
						sim.side_name(s), src_name, sim.tag_display(dt_t)], "good")
			else:
				sim.declared_tag[dt_key] = dt_t
				sim.log_line("%s「%s」宣告属性标签「%s」" % [
					sim.side_name(s), src_name, sim.tag_display(dt_t)], "gold")
			sim.changed.emit()
			return true
		"debuff_tag":
			# 夺命名单 [T]：让一名具有已宣告标签的单位本回合 [S]-N
			var db_u = sim.unit_by_id(int(opts[idx]))
			if db_u.is_empty():
				sim.log_line("  → 所选单位已离场 → 效果空放", "sys")
			else:
				db_u["buff_s"] = int(db_u.get("buff_s", 0)) + dt_n
				sim.log_line("  → 「%s」本回合 [S]%+d（现 %d）" % [
					sim.card_name(String(db_u["cid"])), dt_n, sim._eff_might(db_u)], "bad")
			sim.changed.emit()
			return true
		"ambush_pull":
			# 伊芙琳：在你的回合从正面朝下打出 → 把所选敌方单位移到她所在战场
			var ap_uid := int(opts[idx])
			if ap_uid < 0:
				sim.log_line("%s「%s」：选择不移动敌方单位" % [
					sim.side_name(s), src_name], "sys")
			else:
				var ap_u = sim.unit_by_id(ap_uid)
				if ap_u.is_empty():
					sim.log_line("  → 所选敌方单位已离场 → 移动空放", "sys")
				else:
					var ap_from = sim.loc_label(sim.loc_of(ap_u))
					var ap_m = sim._eff_might(ap_u)
					sim._effect_move_to(ap_u, "bf%d" % pick_to_bf)
					sim.log_line("%s「%s」：将敌方「%s」（%d 战力）从「%s」拉到「%s」" % [
						sim.side_name(s), src_name, sim.card_name(String(ap_u["cid"])),
						ap_m, ap_from, sim.bf_label(pick_to_bf)], "gold")
					sim.recompute_control()
			sim.changed.emit()
			return true
		"pick_unit_move":
			# 提灯亚龙 [T]：被指定的对手把其单位移动到目标战场（由该对手执行）。
			var pm_uid := int(opts[idx])
			var pm_u = sim.unit_by_id(pm_uid)
			if pm_u.is_empty():
				sim.log_line("  → 该单位已不在场 → 强制移动空放", "sys")
			else:
				var pm_side := int(pm_u["side"])
				var pm_tax = sim._move_tax_for(pm_side, pick_to_bf)
				if not pm_tax.is_empty() and not sim._cost_affordable(pm_side, pm_tax):
					sim.log_line("  → %s 无法支付「重力场」费用 → 该单位不移动" % [
						sim.side_name(pm_side)], "bad")
				else:
					if not pm_tax.is_empty():
						sim._pay_single(pm_side, pm_tax)
						sim.log_line("  「重力场」：%s 支付 [1] 和 [A]" % sim.side_name(pm_side), "sys")
					sim._effect_move_to(pm_u, "bf%d" % pick_to_bf)
					# 效果移动不支付标准移动的横置费用（144.2）：不改变活跃状态。
					sim.log_line("  → 对手的「%s」被移动到战场 %s" % [
						sim.card_name(String(pm_u["cid"])), "A" if pick_to_bf == 0 else "B"], "good")
					sim.recompute_control()
			sim.changed.emit()
			return true
		"pick_free_unit":
			# 易位法师：免费打出玩家指定的低战力单位
			var pf_cid := String(opts[idx])
			var pf_hand: Array = sim.ps[s]["hand"]
			if not pf_hand.has(pf_cid):
				sim.log_line("  「%s」：所选卡牌已不在手牌 → 免费打出空放" % src_name, "sys")
			else:
				pf_hand.erase(pf_cid)
				sim.log_line("  「%s」：免费打出「%s」（战力低于 %d，无视费用）" % [
					src_name, sim.card_name(pf_cid), pick_ceiling], "good")
				sim._play_revealed_free(s, pf_cid)
			sim.changed.emit()
			return true
		"pick_gear_destroy":
			# 吉格斯防守：摧毁玩家指定的一件友方装备 → 该单位本回合 [S]+N
			var pg_uid := int(opts[idx])
			sim._destroy_gear_by_uid(pg_uid)
			var pg_u = sim.unit_by_id(src_uid)
			if not pg_u.is_empty():
				pg_u["buff_s"] = int(pg_u.get("buff_s", 0)) + n
				sim.log_line("  「%s」防守：摧毁所选装备 → 本回合 [S]+%d（现 %d）" % [
					sim.card_name(String(pg_u["cid"])), n, sim._eff_might(pg_u)], "good")
			if pick_finish_attack:
				sim._finish_pending_attack()
			sim.changed.emit()
			return true
		"pick_revealed_play":
			# 钟塔守护者 [绝念]：已放逐的牌库顶牌，可无视费用打出或仅放逐
			if idx == 1:
				sim.log_line("  「%s」：选择仅放逐「%s」，不打出" % [
					src_name, sim.card_name(pick_revealed)], "sys")
			else:
				(sim.banished[s] as Array).erase(pick_revealed)
				sim.log_line("  「%s」：无视费用打出被放逐的「%s」" % [
					src_name, sim.card_name(pick_revealed)], "good")
				sim._play_revealed_free(s, pick_revealed)
			sim.changed.emit()
			return true
		"choose_legend":
			# 妮蔻：把选中的传奇临时加入「本侧」传奇区域（按玩家，离场时由
			# kill_unit 按 side 清理）。
			var chosen := String(opts[idx])
			sim._set_extra_legend(s, chosen)
			sim.log_line("%s「%s」：将传奇「%s」加入传奇区域（妮蔻在场期间生效）" % [
				sim.side_name(s), src_name, sim.extra_legend_name_for(s)], "gold")
			sim.changed.emit()
			return true
		"trash_to_hand":
			var tr: Array = sim.ps[s]["trash"]
			var at := tr.rfind(cid)
			if at >= 0:
				tr.remove_at(at)
			(sim.ps[s]["hand"] as Array).append(cid)
			sim.log_line("%s 「%s」：从废牌堆取回「%s」到手牌" % [
				sim.side_name(s), src_name, sim.card_name(cid)], "good")
		"trash_recycle_buff":
			var tr2: Array = sim.ps[s]["trash"]
			var at2 := tr2.rfind(cid)
			if at2 >= 0:
				tr2.remove_at(at2)
			(sim.ps[s]["deck"] as Array).insert(0, cid)  # 回收 = 放回主牌堆底部
			sim._on_cards_recycled(s, 1)
			var u = sim.unit_by_id(src_uid)
			if not u.is_empty():
				u["buff_s"] = int(u.get("buff_s", 0)) + n
				sim.log_line("%s 「%s」：回收「%s」到牌库底 → 本回合 [S]+%d（现 %d）" % [
					sim.side_name(s), src_name, sim.card_name(cid), n, sim._eff_might(u)], "good")
			else:
				sim.log_line("%s 「%s」：回收「%s」到牌库底（单位已不在场，不加战力）" % [
					sim.side_name(s), src_name, sim.card_name(cid)], "sys")
		"enemy_hand_pick":
			var fh: Array = sim.ps[foe]["hand"]
			var at3 := fh.rfind(cid)
			if at3 >= 0:
				fh.remove_at(at3)
			if ex_ret:
				# 艾希：这张牌进入放逐区（不是废牌堆），其拥有者据守时归还
				sim.exiled_return_on_hold.append({"owner": foe, "cid": cid})
				sim.log_line("%s 「%s」：放逐%s 的「%s」；当该对手据守一处战场时返回其手牌" % [
					sim.side_name(s), src_name, sim.side_name(foe), sim.card_name(cid)], "bad")
			else:
				sim._trash_add(foe, cid)
				sim.discarded_this_turn[foe] = int(sim.discarded_this_turn[foe]) + 1
				sim.log_line("%s 「%s」：指定%s 弃置「%s」" % [
					sim.side_name(s), src_name, sim.side_name(foe), sim.card_name(cid)], "bad")
		"enemy_hand_recycle":
			# 力量箴言：把指定对手手牌回收到其主牌堆顶（下一次抽牌即会抽到）
			var fhr: Array = sim.ps[foe]["hand"]
			var atr := fhr.rfind(cid)
			if atr >= 0:
				fhr.remove_at(atr)
			(sim.ps[foe]["deck"] as Array).append(cid)
			sim.log_line("%s 「%s」：指定%s 将「%s」回收（放回主牌堆顶）" % [
				sim.side_name(s), src_name, sim.side_name(foe), sim.card_name(cid)], "sys")
		"discard_damage":
			# Get Excited!：弃掉所选牌，伤害 = 其法力费用；随后进入战场目标选择
			var hand2: Array = sim.ps[s]["hand"]
			var atd := hand2.rfind(cid)
			if atd >= 0:
				hand2.remove_at(atd)
			sim._trash_add(s, cid)
			sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + 1
			var dmg_d := int((sim.cards.get(cid, {}) as Dictionary).get("energy", 0))
			sim.log_line("%s「%s」：弃置「%s」→ 对战场单位造成 %d 点伤害" % [
				sim.side_name(s), src_name, sim.card_name(cid), dmg_d], "good")
			sim.pending_target = {"side": s, "kind": "spell_damage", "src_uid": -1,
				"cid": src_cid, "spell": true, "n": dmg_d, "bf_only": true,
				"draw_on_kill": false, "shots": 1}
		"peek_pick":
			# 卡牌骗术：从牌库顶 N 张里选 1 张入手，其余回收到牌库底
			var deck2: Array = sim.ps[s]["deck"]
			var looked: Array = []
			for i2 in range(take_n):
				if not deck2.is_empty():
					looked.append(String(deck2.pop_back()))
			var ci := looked.find(cid)
			if ci < 0:
				for x2 in looked:
					deck2.insert(0, x2)
				sim.log_line("%s「%s」：所选牌已不在牌库顶，效果取消" % [
					sim.side_name(s), src_name], "sys")
				sim.changed.emit()
				return true
			looked.remove_at(ci)
			(sim.ps[s]["hand"] as Array).append(cid)
			sim._mark_drawn(s, cid)
			# 艾翁：展示的是鸟类/猫科/犬形/魄罗单位 → 给予一名友方单位 [增益]。
			if bool(sim.pending_target.get("animal_gain", false)):
				var ag_tags: Array = ((sim.cards.get(cid, {}) as Dictionary).get("tags", [])) as Array
				var ag_ok := false
				for ag_t in ["Bird", "Cat", "Dog", "Poro", "鸟类", "猫科", "犬形", "魄罗"]:
					if ag_tags.has(ag_t):
						ag_ok = true
						break
				if ag_ok:
					var ag_pick: Dictionary = {}
					for ag_u in sim.units:
						if int(ag_u["side"]) != s:
							continue
						if ag_pick.is_empty() or (int(ag_pick.get("gain", 0)) > 0
								and int(ag_u.get("gain", 0)) == 0) \
								or (sim._eff_might(ag_u) > sim._eff_might(ag_pick)
									and int(ag_u.get("gain", 0)) == int(ag_pick.get("gain", 0))):
							ag_pick = ag_u
					if not ag_pick.is_empty():
						sim._grant_gain(ag_pick)
						sim.log_line("  「艾翁」：展示的是「%s」属性单位 → 「%s」获得 [增益]" % [
							String(sim.cards.get(cid, {}).get("name", cid)),
							sim.card_name(String(ag_pick["cid"]))], "good")
			for x2 in looked:
				deck2.insert(0, x2)
			sim.log_line("%s「%s」：选取「%s」加入手牌，其余 %d 张回收到牌库底" % [
				sim.side_name(s), src_name, sim.card_name(cid), looked.size()], "good")
		# ---------- RAD（辉耀群星）索引型目标 ----------
		"deploy_bf":
			# [部署] 装备：选择战场 → 装备挂到该战场 → 再把 on-play 效果入链
			sim._resolve_deploy_gear(s, src_cid, gear_uid, int(opts[idx]))
		"deploy_bomb":
			# 业余爆破狂 / 定点爆破：选择战场 → 部署「炸弹」
			var bf_j := int(opts[idx])
			sim._deploy_bomb_at(s, bf_j)
		"showoff":
			# [亮出]：选择要亮出的卡牌或友方对象
			var opt_d: Dictionary = opts[idx]
			sim.do_showoff(s, src_cid, opt_d, showoff_spec)
		"bomb_count":
			# 海克斯爆破雷区：摧毁 N 个友方「炸弹」→ 回合结束时同数量部署到单一战场
			var bf_k := int(opts[idx])
			var kill_n := mini(n, sim.bomb_count(s, bf_k))
			for i2 in range(kill_n):
				for g2 in (sim.deployed[bf_k] as Array).duplicate():
					if String(g2.get("cid", "")) == "bomb_token" and int(g2.get("side", 0)) == s:
						sim.destroy_deployed_gear(g2)
						break
			sim.rad_bomb_pending[s] = kill_n
			sim.log_line("%s「%s」：摧毁 %d 个「炸弹」→ 回合结束时重新部署" % [
				sim.side_name(s), src_name, kill_n], "good")
		"trash_play_free":
			# 「强行复活」/「忠诚不渝」：无视费用，把所选单位从废牌堆打出一
			# 旧实现硬编码到基地；现在按正常打出规则选落点（基地/己方战场）。
			sim._begin_trash_unit_place(s, cid, "free", src_uid, src_cid)
		"trash_play_power":
			# 蚀魂夜 / 咂魂者：只支付符能（法力费用被无视），落点按正常打出规则选。
			sim._begin_trash_unit_place(s, cid, "power", src_uid, src_cid)
		"exile_play_unit":
			# 受诅咒的石棺 [T]：从具名放逐区选 1 名单位，支付其卡面全部费用后打出到基地。
			var ep_card: Dictionary = sim.cards.get(cid, {})
			if ep_card.is_empty():
				sim.log_line("%s「%s」：放逐区里没有这张牌的数据 → 效果空放" % [
					sim.side_name(s), src_name], "sys")
			else:
				var ep_cost := {"energy": int(ep_card.get("energy", 0)),
					"power": int(ep_card.get("power", 0)),
					"domain": String(ep_card.get("power_domain", ""))}
				if not sim._cost_affordable(s, ep_cost):
					sim.log_line("%s「%s」：费用不足，无法从放逐区打出「%s」（需 %s）" % [
						sim.side_name(s), src_name, sim.card_name(cid), sim.extra_cost_desc(ep_cost)], "sys")
				else:
					var ep_pay_card: Dictionary = ep_card.duplicate()
					ep_pay_card["_no_dynamic_cost"] = true
					sim.spend_runes(s, ep_pay_card, 0)
					sim.take_from_pocket(s, ex_pocket, cid)
					var ep_uid = sim.uid_seq
					sim.uid_seq += 1
					sim.units.append({
						"uid": ep_uid, "cid": cid, "side": s, "col": sim._first_deploy_col(s),
						"row": sim.DEPLOY[s], "exhausted": true, "damage": 0, "buff_s": 0,
						"move_count": 0, "immune": false, "card": ep_card, "empowered": 0
					})
					sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
					sim.log_line("%s「%s」：支付 %s 从放逐区打出「%s」到基地" % [
						sim.side_name(s), src_name, sim.extra_cost_desc(ep_cost), sim.card_name(cid)], "good")
					sim.legend_trigger("play_outside_hand", s, {"cid": cid})
					sim.apply_on_play(s, ep_card, ep_uid)
		# ---------- SFD（铸魂淬炼）装备选择 ----------
		"destroy_gear_draw2":
			var gd = sim._gear_by_uid(gu)
			if gd.is_empty():
				sim.log_line("%s「%s」：所选装备已不在场" % [sim.side_name(s), src_name], "sys")
			else:
				var owner_d := int(gd["side"])
				var gname = sim.card_name(String(gd["cid"]))
				sim._destroy_gear_by_uid(gu)
				sim.draw_cards(owner_d, 2)
				sim.log_line("%s「%s」：摧毁「%s」→ 其控制者%s抽 2 张" % [
					sim.side_name(s), src_name, gname, sim.side_name(owner_d)], "good")
		"return_gear_hand":
			sim._return_gear_to_hand(gu)
		"attach_or_detach_draw":
			var ga = sim._gear_by_uid(gu)
			if ga.is_empty():
				sim.log_line("%s「%s」：所选装备已不在场，仍抽 1 张" % [
					sim.side_name(s), src_name], "sys")
			else:
				var host := int(ga.get("host_uid", -1))
				if host >= 0:
					sim.detach_gear_of(host)
					sim.log_line("%s「%s」：卸除「%s」的装配" % [
						sim.side_name(s), src_name, sim.card_name(String(ga["cid"]))], "good")
				else:
					var best_u: Dictionary = {}
					var best_m := -1
					for u in sim.units:
						if int(u["side"]) == s and sim._eff_might(u) > best_m:
							best_m = sim._eff_might(u)
							best_u = u
					if best_u.is_empty() 							or not bool(sim.gear_eff_of(ga).get("equip", false)):
						sim.log_line("%s「%s」：没有可装配的武装" % [sim.side_name(s), src_name], "sys")
					else:
						sim.attach_gear(gu, int(best_u["uid"]))
				sim.draw_cards(s, 1)
	if echo_again:
		sim._schedule_echo_after_target(s, echo_cid)
	sim.changed.emit()
	return true


static func _ai_hint_pick(sim: Variant, s: int, kind: String, pt: Dictionary, hint: int) -> int:
	if hint < 0:
		return -1
	if kind in ["spell_damage_multi", "rad_damage_multi", "permutation", "chain_pick"]:
		return -1
	var u = sim.unit_by_id(hint)
	if u.is_empty():
		return -1
	var us := int(u["side"])
	# 敌方单目标：伤害 / 摧毁 / 放逐 / 夺取 / 弹回 / 眩晕 / 减益 / 瞬息
	var enemy_only := kind in ["spell_damage", "damage_marked", "destroy_unit",
		"banish_unit", "steal", "fleeting", "debuff_s", "stun_s", "rad_damage",
		"destroy", "move_base", "bounce"]
	# 己方单目标：增益 / 唤醒 / 再动
	var own_only := kind in ["buff_s", "buff_s_stun_here", "buff_s_untargetable",
		"assault_s", "double_might", "ready_unit", "move_ready",
		"save_death_ward"]
	if enemy_only and us == s:
		return -1
	if own_only and us != s:
		return -1
	var scope := String(pt.get("scope", "any"))
	# 预选待决把 base_only / exclude_prev 等细节放在 prechain_extra 里，
	# 顶层字段优先，取不到再回落到 extra。
	var pe: Dictionary = pt.get("prechain_extra", {}) as Dictionary
	if scope == "enemy" and us == s:
		return -1
	if scope == "own" and us != s:
		return -1
	if us != s and sim._untargetable_by_enemy(u):
		return -1
	if int(pt.get("exclude_uid", pe.get("exclude_uid", -1))) == hint:
		return -1
	var chosen_h: Array = pt.get("chosen", pe.get("chosen", [])) as Array
	if bool(pt.get("exclude_prev", pe.get("exclude_prev", false))) \
			and chosen_h.has(hint):
		return -1
	if bool(pt.get("bf_only", pe.get("bf_only", false))) \
			and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
		return -1
	if bool(pt.get("base_only", pe.get("base_only", false))) \
			and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
		return -1
	var max_m := int(pt.get("max_might", pe.get("max_might", 0)))
	if max_m > 0 and sim._eff_might(u) > max_m:
		return -1
	var ex_tag := String(pt.get("exclude_tag", ""))
	if ex_tag != "" \
			and (((u.get("card", {}) as Dictionary).get("tags", [])) as Array).has(ex_tag):
		return -1
	# 敌方目标还要付得起 [法盾]；付不起就交回自动选择（顺延次优）。
	if us != s and not sim.shield_ok(s, u):
		return -1
	return hint


static func _ai_prechain_target(sim: Variant, s: int, ppt: Dictionary) -> int:
	var best_u := -1
	var best_v := -1.0
	var scope_p := String(ppt.get("scope", "any"))
	var bf_p := bool(ppt.get("bf_only", false))
	var only_bf_p := int(ppt.get("only_bf", -2))
	var pce: Dictionary = ppt.get("prechain_extra", {}) as Dictionary
	var pk_p := String(ppt.get("kind", ""))
	# 伤害/摧毁/放逐/夺取/减益/眩晕类：卡面写 any 时 AI 也只打敌方；
	# 否则会选中自己战力最高的单位（莫甘娜/风箱炎息这类触发伤害尤其明显）。
	var dmg_like := pk_p in ["spell_damage", "spell_damage_multi",
		"rad_damage_multi", "damage_marked", "destroy_unit", "death_mark", "steal",
		"banish_unit", "fleeting", "debuff_s", "stun_s"]
	# 增益类：卡面写 any 时 AI 也只增益友方（不把增益送给对手）。
	var buff_like := pk_p in ["buff_s", "assault_s", "buff_s_stun_here",
		"save_death_ward"]
	# 活跃类：大副/派克这类「叫醒一个休眠单位」→ 优先休眠目标。
	var ready_like := pk_p in ["ready_unit", "move_ready"]
	var combat_bf := int(sim.pending_combat_showdown.get("bf", -1)) \
		if not sim.pending_combat_showdown.is_empty() else -1
	# 择日再战：友方回手换跳费 → 选最弱友方；其他目标取最强。
	var want_low := pk_p == "bounce" and scope_p == "own" \
		and int(pce.get("then_channel", 0)) > 0
	for u in sim.units:
		if scope_p == "enemy" and int(u["side"]) == s:
			continue
		if scope_p == "own" and int(u["side"]) != s:
			continue
		if dmg_like and scope_p == "any" and int(u["side"]) == s:
			continue
		if buff_like and scope_p == "any" and int(u["side"]) != s:
			continue
		if buff_like and combat_bf >= 0 \
				and sim.bf_of(int(u["col"]), int(u["row"])) != combat_bf:
			continue
		if int(u["side"]) != s and sim._untargetable_by_enemy(u):
			continue
		# 敌方 [法盾] 付不起就不能指定（与 _ai_hint_pick 同口径）：否则预选完
		# 当场取消，本次响应落空（2026-11-21 战报：AI 拿「敲」诈 打内瑟斯）。
		if int(u["side"]) != s and not sim.shield_ok(s, u):
			continue
		if only_bf_p >= 0 and sim.bf_of(int(u["col"]), int(u["row"])) != only_bf_p:
			continue
		if bf_p and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		var v := float(sim._eff_might(u))
		# 单目标伤害（暴雨 6×2 / 火球等）：先打「这一发能杀死」的目标，
		# 同等可杀时取高价值；都杀不死才按剩余血量选，避免六发全砸一个。
		if pk_p == "spell_damage":
			var n_p := int(ppt.get("n", 0))
			if n_p > 0:
				var dmg_now := int(u.get("damage", 0))
				var might_now = sim._eff_might(u)
				if dmg_now + n_p >= might_now:
					v = 1000.0 + float(might_now)
				else:
					v = float(maxi(0, might_now - dmg_now))
		if buff_like:
			# 增益堆叠：优先能马上进攻的活跃单位；基地单位本回合活跃后也能移动进攻。
			if sim.bf_of(int(u["col"]), int(u["row"])) >= 0:
				v += 1.0
			if not bool(u.get("exhausted", false)):
				v += 3.0
		elif ready_like:
			# 叫醒：休眠单位才有收益；已活跃的目标几乎无收益。
			v = float(sim._eff_might(u)) \
				+ (10.0 if bool(u.get("exhausted", false)) else -10.0)
		if pk_p == "damage_marked":
			# 莫甘娜的伤害 = 目标已标记伤害；优先打已受伤最多的敌方，0 伤跳过。
			v = float(int(u.get("damage", 0)))
			if v <= 0.0:
				continue
		# 敌方英雄/关键单位优先：能杀时价值更高，避免先杀白板大块头。
		if int(u["side"]) != s and sim._is_enemy_hero_unit(u, s):
			v += 6.0
		if best_u < 0 or (want_low and v < best_v) or (not want_low and v > best_v):
			best_v = v
			best_u = int(u["uid"])
	# 皎月套：彗 + 手里有单位可弃时，驭风预选也优先给彗（+3[S] 可叠），
	# 避免响应窗里按当前战力把驭风交给控潮者。
	if pk_p == "move_ready":
		var comet_p = sim._ai_comet_combo_pick(s)
		if not comet_p.is_empty() \
				and (best_u < 0 or float(sim._eff_might(comet_p)) + 3.0 >= best_v):
			return int(comet_p["uid"])
		# 没有彗 combo：皎月 3 费英雄优先，别把驭风交给控潮者。
		var hero_cid_p := String(sim.hero_for_side(s).get("id", ""))
		if hero_cid_p != "":
			for u in sim.units:
				if int(u["side"]) == s and String(u.get("cid", "")) == hero_cid_p \
						and not sim.effect_move_cells(int(u["uid"])).is_empty():
					return int(u["uid"])
	return best_u


static func _ai_rad_unit_pick(sim: Variant, s: int, opts: Array, op: Dictionary) -> int:
	var nm := String(op.get("op", ""))
	var n := int(op.get("n", 0))
	var scope := String(op.get("scope", "any"))
	var want_enemy := false
	if nm in ["rad_damage", "rad_banish_small", "rad_might_scale_exhausted"]:
		want_enemy = true
	elif nm == "rad_might":
		want_enemy = n < 0
	var pick_weakest := nm == "rad_bounce"
	var combat_bf := -1
	if not sim.pending_combat_showdown.is_empty():
		combat_bf = int(sim.pending_combat_showdown.get("bf", -1))
	var best_i := -1
	var best_v := -1.0e30
	for i in range(opts.size()):
		var uid := int(opts[i])
		if uid < 0:
			continue
		var u = sim.unit_by_id(uid)
		if u.is_empty():
			continue
		var enemy := int(u["side"]) != s
		var ok := true
		if scope == "own":
			ok = not enemy
		elif scope == "enemy":
			ok = enemy
		else:
			ok = enemy == want_enemy
		var v := float(sim._eff_might(u))
		if nm == "rad_set_base_might":
			# 把基础战力设为 n：当前越低收益越大（n 是固定值，直接最小化当前战力）。
			v = -float(sim._eff_might(u))
		var bf = sim.bf_of(int(u["col"]), int(u["row"]))
		if bf >= 0:
			v += 20.0
			if bf == combat_bf:
				v += 200.0
		if pick_weakest:
			v = -v
		if not ok:
			v -= 100000.0
		if v > best_v:
			best_v = v
			best_i = i
	return best_i


static func auto_resolve_target(sim: Variant, s: int) -> void:
	return ET_AUTO.auto_resolve_target(sim, s)
static func do_target(sim: Variant, s: int, kind: String, src_uid: int, uid: int, extra: Dictionary = {}) -> bool:
	return ET_DO.do_target(sim, s, kind, src_uid, uid, extra)
