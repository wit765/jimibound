extends RefCounted
## BattleTurn（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _mark_drawn(sim: Variant, s: int, cid: String) -> void:
	return sim.BATTLE_DUEL_CHAIN._mark_drawn(sim, s, cid)


static func _seed_drawn_after_mulligan(sim: Variant) -> void:
	return sim.BATTLE_DUEL_CHAIN._seed_drawn_after_mulligan(sim)


static func draw_cards(sim: Variant, s: int, n: int) -> void:
	return sim.BATTLE_DUEL_CHAIN.draw_cards(sim, s, n)


static func new_game(sim: Variant, keep_mode: bool = true) -> void:
	return sim.BATTLE_DUEL_CHAIN.new_game(sim, keep_mode)


static func mulligan(sim: Variant, s: int, indices: Array) -> bool:
	return sim.BATTLE_DUEL_CHAIN.mulligan(sim, s, indices)


static func mulligan_actor(sim: Variant) -> int:
	return sim.BATTLE_DUEL_CHAIN.mulligan_actor(sim)


static func mulligan_options(sim: Variant, s: int) -> Array:
	return sim.BATTLE_DUEL_CHAIN.mulligan_options(sim, s)


static func mulligan_apply(sim: Variant, s: int, idx: int) -> bool:
	return sim.BATTLE_DUEL_CHAIN.mulligan_apply(sim, s, idx)


static func mulligan_indices_for(sim: Variant, s: int) -> Array:
	return sim.BATTLE_DUEL_CHAIN.mulligan_indices_for(sim, s)


static func mulligan_heuristic_index(sim: Variant, s: int) -> int:
	return sim.BATTLE_DUEL_CHAIN.mulligan_heuristic_index(sim, s)


static func auto_mulligan(sim: Variant, s: int) -> void:
	return sim.BATTLE_DUEL_CHAIN.auto_mulligan(sim, s)


static func sideboard_actor(sim: Variant) -> int:
	return sim.BATTLE_DUEL_CHAIN.sideboard_actor(sim)


static func sideboard_options(sim: Variant, s: int) -> Array:
	return sim.BATTLE_DUEL_CHAIN.sideboard_options(sim, s)


static func sideboard_heuristic_index(sim: Variant, s: int) -> int:
	return sim.BATTLE_DUEL_CHAIN.sideboard_heuristic_index(sim, s)


static func sideboard_apply(sim: Variant, s: int, idx: int) -> bool:
	return sim.BATTLE_DUEL_CHAIN.sideboard_apply(sim, s, idx)


static func auto_sideboard(sim: Variant, s: int) -> void:
	return sim.BATTLE_DUEL_CHAIN.auto_sideboard(sim, s)


static func _finish_sideboard_phase(sim: Variant) -> void:
	return sim.BATTLE_DUEL_CHAIN._finish_sideboard_phase(sim)


static func finish_mulligan(sim: Variant) -> void:
	return sim.BATTLE_DUEL_CHAIN.finish_mulligan(sim)


static func _note_card_played(sim: Variant, s: int, cid: String = "") -> void:
	return sim.BATTLE_DUEL_CHAIN._note_card_played(sim, s, cid)


static func _enemy_ready_prevented(sim: Variant, u: Dictionary) -> bool:
	return sim.BATTLE_DUEL_CHAIN._enemy_ready_prevented(sim, u)


static func _on_unit_ready(sim: Variant, u: Dictionary) -> void:
	return sim.BATTLE_DUEL_CHAIN._on_unit_ready(sim, u)


static func _burn1_unit_buff(sim: Variant, s: int, auto_pick: bool) -> void:
	return sim.BATTLE_DUEL_CHAIN._burn1_unit_buff(sim, s, auto_pick)


static func _end_turn_reveal_play_unit(sim: Variant, s: int) -> void:
	return sim.BATTLE_DUEL_CHAIN._end_turn_reveal_play_unit(sim, s)


static func _start_main_destroy3_score(sim: Variant, s: int, self_g: Dictionary) -> void:
	return sim.BATTLE_DUEL_CHAIN._start_main_destroy3_score(sim, s, self_g)


static func _move_unit_to_base(sim: Variant, u: Dictionary) -> void:
	return sim.BATTLE_DUEL_CHAIN._move_unit_to_base(sim, u)


static func _offer_move_base_own_multi(sim: Variant, s: int, cid: String, remaining: int,
		moved: Array = []) -> void:
	return sim.BATTLE_DUEL_CHAIN._offer_move_base_own_multi(sim, s, cid, remaining, moved)


static func _move_base_own_pick(sim: Variant, s: int, act: Dictionary) -> void:
	return sim.BATTLE_DUEL_CHAIN._move_base_own_pick(sim, s, act)


static func _offer_move_dest(sim: Variant, s: int, cid: String, uid: int, enemy_move: bool) -> void:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return
	if enemy_move:
		# 魅惑妖术：位置由施法者选择——其基地或另一处战场（不受「必须基地」限制；
		# 永远不会移到我方基地：LOC_BASE 对敌方单位 = 其拥有者的基地）。
		# 枚举走 effect_move_locs：不要求 [游走]/未横置，但仍尊重「无法移动」
		# 「无法移动到基地」「卑鄙之喉的巢穴」等位置限制。
		var opts: Array = []
		var locs: Array = []
		for p in sim.effect_move_locs(uid):
			var loc = String(p["loc"])
			if loc == sim.LOC_BASE:
				# 基地是「该单位所属者的基地」：明写归属，避免看成施法者基地。
				opts.append("其基地（%s）" % sim.side_name(int(u["side"])))
			else:
				var b: Variant = sim.loc_bf(loc)
				opts.append("战场 %s（%s）" % [
					"A" if b == 0 else ("B" if b == 1 else "男爵巢穴"),
					sim.bf_label(b)])
			locs.append(loc)
		if locs.is_empty():
			sim.log_line("「%s」：「%s」没有合法落点 → 效果结束" % [
				sim.card_name(cid), sim.unit_name(u)], "sys")
			return
		sim.pending_target = {"side": s, "kind": "charm_dest", "src_uid": uid,
			"cid": cid, "spell": true, "options": opts, "locs": locs}
		sim.log_line("%s「%s」：选择「%s」要移动到的位置" % [
			sim.side_name(s), sim.card_name(cid), sim.unit_name(u)], "sys")
		return
	if sim.effect_move_cells(uid).is_empty():
		sim.log_line("「%s」：「%s」没有合法落点 → 效果结束" % [
			sim.card_name(cid), sim.unit_name(u)], "sys")
		return
	sim.pending_target = {"side": s, "kind": "move_dest", "src_uid": uid,
		"cid": cid, "spell": true, "enemy_move": enemy_move}
	sim.log_line("%s「%s」：选择「%s」的移动落点（金色高亮格）" % [
		sim.side_name(s), sim.card_name(cid), sim.unit_name(u)], "sys")




static func _forced_move_unit_loc(sim: Variant, u: Dictionary, to_loc: String) -> bool:
	var from_loc: Variant = sim.loc_of(u)
	# 卑鄙之喉的巢穴：单位无法从此处移动到基地（哪怕待决里带着旧候选/越界下标，
	# 也不允许被魅惑妖术之类直接丢回基地）。
	if to_loc == sim.LOC_BASE:
		var from_bf0: Variant = sim.loc_bf(from_loc)
		if from_bf0 >= 0 and sim.bf_id(from_bf0) == "ogn-295-298":
			sim.log_line("%s 「%s」：卑鄙之喉的巢穴上的单位无法移动到基地 → 取消移动" % [
				sim.side_name(int(u["side"])), sim.unit_name(u)], "sys")
			return false
	# 兜底校验：效果移动的落点必须在 effect_move_locs 里。防旧待决 / 越界下标把单位
	# 丢进非法落点；本回合无法移动 / 禁移单位同样在这里被挡住。
	if from_loc != to_loc:
		var legal = false
		for p in sim.effect_move_locs(int(u["uid"])):
			if String(p["loc"]) == to_loc:
				legal = true
				break
		if not legal:
			sim.log_line("%s 「%s」：移动落点 %s 不合法（位置限制）→ 取消移动" % [
				sim.side_name(int(u["side"])), sim.unit_name(u), sim.loc_label(to_loc)], "sys")
			return false
	var oc0 = int(u.get("col", -1))
	var orow0 = int(u.get("row", -1))
	sim.place_unit(u, to_loc)
	sim.fx_push("unit_move", {"uid": int(u["uid"]), "cid": String(u["cid"]),
		"side": int(u["side"]), "from": from_loc, "to": to_loc})
	# 基地落点写明归属（「基地」本身是双方同名位置，只看字面会误以为是施法者基地）。
	var to_txt: Variant = sim.loc_label(to_loc)
	if to_loc == sim.LOC_BASE:
		to_txt = "其基地（%s）" % sim.side_name(int(u["side"]))
	sim.log_line("%s 「%s」移动 %s → %s" % [
		sim.side_name(int(u["side"])), sim.unit_name(u), sim.loc_label(from_loc), to_txt], "")
	# 魅惑/拉人进入有敌方的战场：战斗条件在这里判定（远见面具每场战斗每单位一次）。
	var to_bf_mv: Variant = sim.loc_bf(to_loc)
	if to_bf_mv >= 0 and sim.loc_bf(from_loc) != to_bf_mv \
			and not sim.units_in_bf(1 - int(u["side"]), to_bf_mv).is_empty():
		sim._far_sight_begin_entry(to_bf_mv)
		sim._trigger_far_sight_solo(to_bf_mv)
	# 效果移动同样触发「当我移动时」（彗/莉莉娅/经验/金币/抽牌等），
	# 与标准移动共用同一套触发组，避免两条路径各写一份（2026-11-24 莉莉娅）。
	sim._fire_move_triggers(int(u["side"]), u, sim.loc_bf(from_loc), sim.loc_bf(to_loc), oc0, orow0)
	sim.recompute_control()
	sim.changed.emit()
	return true




static func _forced_move_unit(sim: Variant, u: Dictionary, c: int, r: int) -> bool:
	var tb: Variant = sim.bf_of(c, r)
	return sim._forced_move_unit_loc(u, sim.LOC_BASE if tb < 0 else ("bf%d" % tb))




static func _charm_kill_bf(sim: Variant, s: int, u: Dictionary) -> int:
	var um: Variant = sim._eff_might(u)
	for b in range(3 if sim.pit_active else 2):
		var mine = 0
		for x in sim.units_in_bf(s, b):
			if not bool(x.get("exhausted", false)):
				mine += sim._eff_might(x)
		if mine <= 0:
			continue
		var foe = 0
		for x in sim.units_in_bf(1 - s, b):
			if int(x["uid"]) == int(u["uid"]):
				continue
			foe += sim._eff_might(x)
		if mine >= foe + um:
			return b
	return -1




static func _maybe_self_empower(sim: Variant, u: Dictionary) -> void:
	var at: Variant = int(sim.kw_of(u).get("empower_at_might", 0))
	if at <= 0:
		return
	var now_ge: Variant = sim._eff_might(u) >= at
	var was_ge = bool(u.get("might_was_ge_at", false))
	var has_state = u.has("might_was_ge_at")
	# 先写状态：即便本次不触发，也要让下一次比较基于当前战力。
	u["might_was_ge_at"] = now_ge
	if sim.is_empowered(u):
		return
	# 首次见到该单位（刚进场 / 旧存档）只建立基线，不把「进场即 ≥N」当成跨阈值。
	if not has_state or not now_ge or was_ge:
		return
	u["empowered"] = int(u.get("empowered", 0)) + 1
	sim.log_line("  「%s」战力变为 %d（此前低于）→ 强化（%d）" % [
		sim.card_name(String(u["cid"])), at, int(u["empowered"])], "gold")




static func _scan_self_empower_units(sim: Variant) -> void:
	for u in sim.units:
		if int(sim.kw_of(u).get("empower_at_might", 0)) > 0:
			sim._maybe_self_empower(u)




static func _start_reveal_lowest(sim: Variant, s: int) -> void:
	var picks: Array = []
	for p_side in range(2):
		var dk: Array = sim.ps[p_side]["deck"]
		if dk.is_empty():
			continue
		var top_cid = String(dk.back())
		var cd: Dictionary = sim.cards.get(top_cid, {})
		picks.append({"side": p_side, "cid": top_cid,
			"energy": int(cd.get("energy", 0))})
	if picks.size() < 2:
		return
	var low = 99999
	for p in picks:
		low = mini(low, int((p as Dictionary)["energy"]))
	for p in picks:
		var pk = p as Dictionary
		var psd = int(pk["side"])
		var dk2: Array = sim.ps[psd]["deck"]
		if dk2.is_empty():
			continue
		var cid2 = String(dk2.pop_back())
		if int(pk["energy"]) <= low:
			dk2.append(cid2)   # 放回牌堆顶，再走标准抽牌（触发「抽牌」类效果）
			sim.draw_cards(psd, 1)
			sim.log_line("  「自走角子机」：%s 展示「%s」（费用 %d，最低）→ 抽取" % [
				sim.side_name(psd), sim.card_name(cid2), int(pk["energy"])], "good")
		else:
			dk2.insert(0, cid2)   # 回收 = 放回主牌堆底
			sim.log_line("  「自走角子机」：%s 展示「%s」（费用 %d）→ 回收" % [
				sim.side_name(psd), sim.card_name(cid2), int(pk["energy"])], "sys")




static func _ai_lab_pick(sim: Variant, s: int, cands: Array) -> Dictionary:
	var pick: Dictionary = {}
	for u in cands:
		if pick.is_empty() or sim._eff_might(u) < sim._eff_might(pick):
			pick = u
	if pick.is_empty():
		return {}
	var m: Variant = sim._eff_might(pick)
	var here = cands.size()
	var hand_n: Variant = (sim.ps[s]["hand"] as Array).size()
	# 本来就会消失 / 指示物 / 低战力 / 此处不止一名可弃 / 手牌少且单位不高。
	if bool(pick.get("fleeting", false)) or bool(pick.get("is_token", false)) \
			or m <= 1 or here >= 2 or (hand_n <= 2 and m <= 2):
		return pick
	return {}




static func _offer_lab_sacrifice(sim: Variant, s: int) -> bool:
	var lab_bf = -1
	for b in range(3 if sim.pit_active else 2):
		if sim.bf_id(b) == "unl-209-219" and not sim.units_in_bf(s, b).is_empty():
			lab_bf = b
			break
	if lab_bf < 0:
		return false
	var cands: Array = sim.units_in_bf(s, lab_bf)
	if not sim._use_trigger_chain() or sim._ai_decides(s) or not sim._human_controls(s):
		var pick: Variant = sim._ai_lab_pick(s, cands)
		if pick.is_empty():
			sim.log_line("  「暮色玫瑰实验室」：AI 判断献祭不划算 → 不发动", "sys")
			return false
		sim.log_line("  「暮色玫瑰实验室」：AI 献祭「%s」→ 抽 1 张" % [
			sim.card_name(String(pick["cid"]))], "good")
		# 官方：摧毁是费用，确认时先支付；随后「抽 1」作为触发式技能入链，
		# 响应窗内双方可响应（但此时单位已不在场，牺牲不能再选它）。
		sim.kill_unit(pick)
		if sim._use_trigger_chain():
			sim._place_trigger_items([{"owner": s, "cid": "unl-209-219",
				"kind": "lab_draw", "payload": {"n": 1}}])
			sim.pending_start_resume = s
			sim.pending_start_stage = 0
			return true
		sim.draw_cards(s, 1)
		return false
	var opts: Array = ["不摧毁（不抽牌）"]
	var acts: Array = [{"type": "lab_decline"}]
	for u in cands:
		opts.append("摧毁「%s」%d[S] → 抽 1" % [
			sim.card_name(String(u["cid"])), sim._eff_might(u)])
		acts.append({"type": "lab_sacrifice", "uid": int(u["uid"])})
	sim.pending_target = {"side": s, "kind": "choice", "cid": "unl-209-219",
		"src_uid": -1, "options": opts, "option_actions": acts,
		"title": "暮色玫瑰实验室：是否献祭此处一名单位抽 1 张"}
	sim.pending_start_resume = s
	sim.pending_start_stage = 0
	sim.log_line("  「暮色玫瑰实验室」：选择是否献祭此处一名单位（可取消 = 不发动）", "sys")
	sim.changed.emit()
	return true




static func _resume_start_after_lab(sim: Variant, s: int) -> void:
	sim.pending_start_resume = s
	sim.pending_start_stage = 0
	sim._flush_deferred_triggers()




static func _start_phase_after_lab(sim: Variant, s: int) -> void:
	# [瞬息]（逝水如镜）：在其控制者的下个开始阶段、结算得分之前摧毁
	for u in sim.units.duplicate():
		if int(u["side"]) == s and bool(u.get("fleeting", false)):
			sim.log_line("%s「%s」的 [瞬息] 到期 → 摧毁" % [
				sim.side_name(s), sim.unit_name(u)], "bad")
			sim.kill_unit(u)
	# [瞬息] 装备：未贴附时于控制者的下个开始阶段摧毁；
	# 由效果「赋予」的 [瞬息] 即使已贴附也照样生效（UNL FAQ 4-5）。
	for gf in (sim.gear[s] as Array).duplicate():
		if bool((gf as Dictionary).get("fleeting", false)) \
				and (int((gf as Dictionary).get("host_uid", -1)) < 0
					or bool((gf as Dictionary).get("fleeting_granted", false))):
			sim.log_line("%s「%s」的 [瞬息] 到期（未贴附）→ 摧毁" % [
				sim.side_name(s), sim.card_name(String((gf as Dictionary)["cid"]))], "bad")
			sim._destroy_gear_by_uid(int((gf as Dictionary)["uid"]))
	# UNL 精灵女王：你的开始阶段开始时 → 在基地打出一名活跃的 3[S]「精灵」（[瞬息]）
	# 放在 [瞬息] 到期清算之后：本回合新生的精灵要到下个开始阶段才会到期。
	for su in sim.units.duplicate():
		if int(su["side"]) != s:
			continue
		var sp_tok: Dictionary = sim.eff_of(String(su["cid"])).get("start_phase_spawn_token", {})
		if sp_tok.is_empty():
			continue
		for _spt in range(int(sp_tok.get("n", 1))):
			sim._spawn_token(s, int(sp_tok.get("might", 3)),
				String(sp_tok.get("token_name", "精灵")),
				(sp_tok.get("kw", {}) as Dictionary),
				bool(sp_tok.get("active", true)),
				bool(sp_tok.get("fleeting", false)))
	# 注：AI 不再在对手回合开始阶段凭空翻 [待命]（开始阶段没有优先行动权窗口）。
	# 它只会在之后的闭环响应窗里翻牌，见 _ai_ambush_flip_now / _advance_cycle。
	# Beginning：传奇效果（官方原文；仅启用可低成本验证的一条）
	if sim.legend_effect_for(s) == "beginning_draw_if_hand_lt_2":
		var lp: Dictionary = sim.ps[s]
		if (lp["hand"] as Array).size() < 2:
			sim.draw_cards(s, 1)
			sim.stat_legend_draws += 1
			sim.stat_side[s]["legend_draws"] += 1
			sim.log_line("传奇「%s」生效：Beginning 手牌不足 2 张 → 抽 1 张" % [
				String(sim.legend.get("name", "传奇"))], "good")
	# Beginning：传奇补充表事件（按传奇名）
	sim.legend_trigger("beginning", s, {})
	# 蘑菇袋：开始阶段若你在战场上控制着正面朝下的待命牌 → 抽 N
	for g_mb in (sim.gear[s] as Array):
		var mbd: Variant = int(sim.eff_of(String((g_mb as Dictionary)["cid"])).get("start_facedown_draw", 0))
		if mbd > 0 and not (sim.ambush[s] as Array).is_empty():
			sim.draw_cards(s, mbd)
			sim.log_line("  「%s」：开始阶段控制着正面朝下的待命牌 → 抽 %d 张" % [
				sim.card_name(String((g_mb as Dictionary)["cid"])), mbd], "good")
			break
	# 绿洲劫掠者：「开始阶段开始时，如果你控制的符文少于任一对手 → 本回合 [S]+N 与 [游走]」
	for bu in sim.units:
		if int(bu["side"]) != s:
			continue
		var beff: Dictionary = sim.eff_of(String(bu["cid"]))
		var bn = int(beff.get("begin_rune_less_buff_s", 0))
		var bw = bool(beff.get("begin_rune_less_wander", false))
		if bn <= 0 and not bw:
			continue
		if int(sim.ps[s]["runes"]) >= int(sim.ps[1 - s]["runes"]):
			continue
		if bn > 0:
			bu["buff_s"] = int(bu.get("buff_s", 0)) + bn
		if bw:
			bu["wander_s"] = true
		sim.log_line("  「%s」：开始阶段符文少于对手 → 本回合 [S]+%d%s" % [
			sim.card_name(String(bu["cid"])), bn, " 并获得 [游走]" if bw else ""], "good")
	# ---- 开始阶段开始时：冰霜要塞 ----
	# 官方原文：每名玩家的开始阶段开始时，对此处所有单位造成 1 点伤害
	#（此行动在得分前进行）。交互模式下作为触发式技能入链（383.3）：
	# 响应窗可能打开 → 开始阶段拆成两段，链彻底结算完再续跑得分/召出/抽牌。
	var frost_items: Array = []
	for b_f in range(3 if sim.pit_active else 2):
		if sim.bf_id(b_f) == "unl-212-219":
			frost_items.append({"owner": s, "cid": "unl-212-219",
				"kind": "bf_start_damage", "payload": {"bf": b_f, "n": 1}})
	if not frost_items.is_empty():
		if sim._use_trigger_chain():
			sim._place_trigger_items(frost_items)
			if not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty() \
					or not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
					or not sim.pending_discard.is_empty() or not sim.pending_repeat_exec.is_empty() \
					or not sim.deferred_trigger_items.is_empty():
				sim.pending_start_resume = s
				return
		else:
			for fi in frost_items:
				sim._apply_bf_start_damage(int((fi as Dictionary).get("payload", {}).get("bf", -1)),
					int((fi as Dictionary).get("payload", {}).get("n", 1)))
	sim._start_phase_after_triggers(s)




static func start_turn(sim: Variant, s: int, extra_turn: bool = false) -> void:
	sim.cue_fired.emit("turn_start", {"side": s, "extra": extra_turn})
	sim.own_turns[s] = int(sim.own_turns[s]) + 1
	sim.side = s
	sim.phase = "MAIN"
	sim.in_extra_turn = extra_turn
	sim.in_start_phase = true
	# 规则 312.2.a / 313.5：主阶段普通开环 → 回合玩家获得优先行动权；普通状态无焦点
	sim.priority_side = s
	sim.focus_side = -1
	sim.duel_active = false
	sim.pass_count = 0
	sim.start_phase_destroyed[s] = 0
	sim.reverse_shard_fired[s] = false
	sim.draw_count_turn[s] = 0
	sim.plays_this_turn = [0, 0]
	sim.burnouts = [0, 0]
	sim._far_sight_bf.clear()
	sim._far_sight_epoch.clear()
	sim.max_spell_cost_turn = [0, 0]
	sim.enemy_targeted_this_turn = [0, 0]
	sim.next_card_discount = [{}, {}]
	# UNL 第 14 批：每回合重置 [鼓舞] 打牌清单与法术伤害计数
	sim.played_cids_this_turn = [[], []]
	sim.spell_damage_hits = {}
	sim.trash_replay_declined = []
	# 「本回合内已弃置手牌」按回合重置（官方原文口径：本回合 = 当前这一回合）
	sim.discarded_this_turn = [0, 0]
	# 焰烙劫掠者在场 → 全局「所有单位无法在唤醒阶段变为活跃」（在场才生效，离场自动恢复）
	var lock_awaken: Variant = sim.global_active_lock_on()
	if lock_awaken:
		sim.log_line("  焰烙劫掠者在场 → 本回合唤醒阶段不唤醒任何单位", "sys")
	for u in sim.units:
		if int(u["side"]) == s:
			var was_ex = bool(u.get("exhausted", false))
			# [眩晕] 只阻止「本回合造成战斗伤害」（rules_extract 167），
			# 不阻止下一个唤醒阶段。眩晕旗标在 end_turn 清除；这里照常唤醒。
			# 守门者马杜里 [精确]：never_active —— 我无法变为活跃状态，
			# 唤醒阶段跳过唤醒（保持横置），伤害照常清除
			if bool(sim.eff_of(String(u["cid"])).get("never_active", false)):
				u["damage"] = 0
				continue
			if not lock_awaken:
				u["exhausted"] = false
			u["damage"] = 0
			if was_ex and not bool(u.get("exhausted", false)):
				sim._on_unit_ready(u)
	# 官方：每回合开始，自己的符文全部重置为准备状态（不是对手的符文）
	for r in (sim.ps[s]["rune_field"] as Array):
		r["exhausted"] = false
	# [T] 装备（暴怒之印 / 不和之印）在自己的回合开始时唤醒
	for g in (sim.gear[s] as Array):
		g["exhausted"] = false
	# UNL 第 13 批：倾颓宫殿「在你的开始阶段开始时」立即胜利（在抽牌与 [瞬息] 之前判定）
	if sim._instant_win_gear_ready(s):
		return
	# 基兰「每回合限一次」按每位玩家的回合重置
	sim.token_copy_used[s] = false
	# 遗落圣物：你的开始阶段开始时 → [燃烧1]（烧到单位牌则一名友方获得等量 [S]）
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("start_turn_burn1_unit_buff", false)):
			sim._burn1_unit_buff(s, true)
	# 瓶中星海：主阶段开始时 → 可摧毁另外三个友方单位或装备，获得 1 分
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("start_main_destroy3_score", false)):
			sim._start_main_destroy3_score(s, g)
	# 德莱文：「每回合首次」按每位玩家的回合重置
	sim.hero_win_scored[s] = false
	sim.legend_t_used[s] = false
	if not bool(sim.legend_ready[s]):
		sim.log_line("  活跃阶段：传奇「%s」自动变为活跃" % sim.legend_name_for(s), "gold")
	sim.legend_ready[s] = true
	sim.legend_target_count[s] = 0
	sim.gear_played_this_turn[s] = 0
	sim.equipment_played_this_turn[s] = 0
	sim.bf_gear_t_used[s] = false
	sim.bf_black_market_used[s] = false
	sim.free_gear_limit[s] = 0
	sim.unit_played_this_turn[s] = 0
	sim.spell_played_this_turn[s] = 0
	sim.spell_mana[s] = 0
	# 限用途资源不跨回合（荒漠屠夫：[获得][2] 仅本回合用于单位）。
	sim.unit_mana[s] = 0
	# 法力池 / 符能池不跨回合（Core Rules：资源在回合结束时清空）。
	sim.mana_pool[s] = 0
	sim.power_pool[s] = {}
	sim.gear_power[s] = 0
	sim.duel_mana_pool[s] = 0
	# 痛苦之拥是「每回合限一次」（规则 386），不是「你的每个回合中限一次」：
	# 每个回合开始都要重置，包括对手的回合，否则对手回合翻 [待命] 永远不会触发。
	sim.rad_legend_once = [false, false]
	sim._rad_legend_orianna(s)
	sim.sync_rune_counters(s)
	sim.log_line("── %s 的回合 T%d%s ──" % [
		sim.side_name(s), sim.turn, "（额外回合）" if extra_turn else ""], "gold")
	sim.log_line("Awaken：本单位与符文全部唤醒，本回合承伤清零", "sys")
	# 暮色玫瑰实验室：可选献祭（人类选择；AI/无头沿用保守口径）。
	if sim._offer_lab_sacrifice(s):
		return
	sim._start_phase_after_lab(s)




static func _start_phase_after_triggers(sim: Variant, s: int) -> void:
	# 据守计分前按当前场面重算控制权：开始阶段的 [瞬息] 到期、实验室献祭、
	# 触发链里的死亡都不会自动刷新 control[]。旧实现会拿脏控制判定「据守」，
	# 结果精灵已死却仍摧毁对手 [部署] 装备（2026-11-24 战报）。
	sim.recompute_control()
	# Beginning：据守计分（男爵巢穴为合法战场，同样可据守得分）
	for b in range(3):
		if sim.control[b] == s:
			sim.try_score(s, b, "hold")
			# 战场据守触发现在会上结算链（可能还有选发确认/弃牌）：
			# 先暂停开始阶段，等链与待决全部清空后由 _flush_deferred_triggers 续跑。
			if not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty() \
					or not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
					or not sim.deferred_trigger_items.is_empty():
				sim.pending_start_resume = s
				return
	if sim.winner != -1:
		sim.changed.emit()
		return
	# 蒙多医生：开始阶段从废牌堆回收三张牌（放回主牌堆底）
	for md_u in sim.units:
		if int(md_u["side"]) != s:
			continue
		var md_n: Variant = int(sim.eff_of(String(md_u["cid"])).get("start_phase_recycle_trash", 0))
		if md_n <= 0:
			continue
		var md_tr: Array = sim.ps[s]["trash"]
		var md_got = 0
		for _md in range(md_n):
			if md_tr.is_empty():
				break
			(sim.ps[s]["deck"] as Array).insert(0, String(md_tr.pop_back()))
			md_got += 1
		if md_got > 0:
			sim.log_line("  「%s」：开始阶段从废牌堆回收 %d 张" % [
				sim.card_name(String(md_u["cid"])), md_got], "good")
			sim._on_cards_recycled(s, md_got)
	var p: Dictionary = sim.ps[s]
	# 官方 487.7：后手方在「自己游戏的第一个召出阶段」额外召出 1 张符文。
	# 用 own_turn_number 而不是 turn==1：先手=1 时后手(P0)的第一回合发生在 turn==2。
	var add: Variant = ((sim.RUNES_PER_TURN + 1)
		if (sim.own_turn_number(s) == 1 and s != sim.first_side) else sim.RUNES_PER_TURN)
	# 砂岩奇美拉：位于战场时，所有玩家在召出阶段只能召出 1 枚符文
	for cu in sim.units:
		if sim.bf_of(int(cu["col"]), int(cu["row"])) < 0:
			continue
		if int(sim.eff_of(String(cu["cid"])).get("channel_limit_one", 0)) <= 0:
			continue
		if add > 1:
			sim.log_line("  「%s」位于战场 → 本回合召出阶段只能召出 1 枚符文" % [
				sim.card_name(String(cu["cid"]))], "sys")
		add = mini(add, 1)
		break
	sim.channel_runes(s, add)
	# 战场：力量方尖碑 / 荣耀竞技场（各自第一个回合开始阶段）
	if sim.own_turn_number(s) == 1:
		for b in range(3 if sim.pit_active else 2):
			var bid_s: Variant = sim.bf_id(b)
			if bid_s == "ogn-284-298":
				sim.channel_runes(s, 1)
				sim.log_line("  「力量方尖碑」：第一个回合开始 → 额外召出 1 枚符文", "good")
			elif bid_s == "ogn-290-298":
				sim._grant_bonus_score(s, "荣耀竞技场")
				sim.log_line("  「荣耀竞技场」：第一个回合开始 → 获得 1 分", "good")
	# 自走角子机：开始阶段展示双方牌堆顶，费用最低者抽取，其余回收
	for g_rv in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g_rv).get("on_begin_reveal_top", false)):
			sim._start_reveal_lowest(s)
			break
	# 无尽秘藏：跳过你的抽牌阶段
	var draw_n: Variant = sim.DRAW_PER_TURN
	if sim.gear_eff_sum(s, "skip_draw") > 0:
		draw_n = 0
		sim.log_line("  「无尽秘藏」：跳过抽牌阶段", "sys")
	if draw_n > 0:
		sim.draw_cards(s, draw_n)
	sim.log_line("Draw：抽 %d 张，手牌 %d 张" % [draw_n, (p["hand"] as Array).size()], "sys")
	# 战报：回合开始的手牌/符文快照（导出复盘用）
	var hand_nm: Array = []
	for cid_h in (p["hand"] as Array):
		hand_nm.append(sim.card_name(String(cid_h)))
	sim.log_line("手牌快照：%s · 可用符文 %d" % ["、".join(hand_nm) if not hand_nm.is_empty() else "（空）", sim.ready_runes(s)], "doc")
	sim.in_start_phase = false
	# 「在你的下一个主阶段开始时」延迟效果（娅希拉 / 苍蓝雕纹魔像等）
	sim._process_next_main_queue(s)
	sim.changed.emit()




static func _process_next_main_queue(sim: Variant, s: int) -> void:
	if sim.next_main_queue.is_empty():
		return
	var keep: Array = []
	for ent in sim.next_main_queue:
		var ed: Dictionary = ent
		if int(ed.get("side", -1)) != s:
			keep.append(ed)
			continue
		var cid_q = String(ed.get("cid", ""))
		var op: Dictionary = ed.get("op", {})
		match String(op.get("op", "")):
			"gain_power":
				var gp_n = int(op.get("n", 1))
				var gp_d = String(op.get("domain", ""))
				if gp_d == "":
					gp_d = sim.power_domain_for_card(cid_q)
				sim.add_resource(s, int(op.get("energy", 0)), gp_n, gp_d)
				sim.log_line("  「%s」：下一个主阶段开始时 [获得] 法力 +%d / 符能 +%d" % [
					sim.card_name(cid_q), int(op.get("energy", 0)), gp_n], "good")
			"pull_enemy_to_bf":
				# 娅希拉：「你可以选择」将一名敌方单位移动到此战场。
				var q_bf = int(ed.get("bf", -1))
				if q_bf < 0:
					continue
				var qv: Dictionary = {}
				for qx in sim.units:
					if int(qx["side"]) == s:
						continue
					# 基地与其他战场的敌方单位都可拉；已在该战场的无需移动。
					var qb: Variant = sim.bf_of(int(qx["col"]), int(qx["row"]))
					if qb == q_bf:
						continue
					if not sim.shield_affordable(s, qx):
						continue
					if qv.is_empty() or sim._eff_might(qx) > sim._eff_might(qv):
						qv = qx
				if qv.is_empty():
					sim.log_line("  「%s」：下一个主阶段开始时没有可拉动的敌方单位" % [
						sim.card_name(cid_q)], "sys")
				elif (not sim.ui_reactions or (sim.mode == "AI" and (sim._ai_side_of(s)))) \
						or not sim.pending_target.is_empty():
					# AI / 无头 / 已有待决浮层：按原自动口径拉走最强一名。
					if sim.shield_gate(s, qv):
						sim._pull_enemy_to_bf(qv, q_bf)
						sim.log_line("  「%s」：下一个主阶段开始时，将%s「%s」拉到 %s" % [
							sim.card_name(cid_q), sim.side_name(int(qv["side"])),
							sim.card_name(String(qv["cid"])), sim.bf_label(q_bf)], "good")
				else:
					sim.pending_target = {"side": s, "kind": "pull_enemy_to_bf",
						"cid": cid_q, "src_uid": -1, "to_bf": q_bf,
						"title": "娅希拉：选择要拉走的敌方单位",
						"description": "官方原文：当我据守一处战场时，在你的下一个主阶段开始时，你可以选择将一名敌方单位移动到此战场。取消待决 = 不拉。"}
					sim.log_line("  「%s」：下一个主阶段开始时，选择要拉走的敌方单位（可取消待决 = 不拉）" % [
						sim.card_name(cid_q)], "sys")
			_:
				sim.log_line("  「%s」：未识别的延迟主阶段效果「%s」→ 跳过" % [
					sim.card_name(cid_q), String(op.get("op", ""))], "sys")
	sim.next_main_queue = keep
	# 323.8：延迟效果可能把敌方单位拉到有己方单位的战场 → 没有其他战斗时开战。
	if sim.ui_reactions:
		sim._scan_contested_battles()
		sim._process_pending_battles()




static func end_turn(sim: Variant) -> void:
	sim._hang_debug("end_turn")
	if sim.winner != -1:
		return
	# 调度阶段还没有「回合」：无头驱动习惯拿 end_turn 当「推进」键，
	# 直接走 1-side 会把第一个回合固定给 1 号位、first_side 形同虚设
	# （自对弈 79% 座位偏差的根因）。这里交还给 finish_mulligan 按先手方起局（官方 115.1）。
	if sim.phase == "MULLIGAN":
		sim.finish_mulligan()
		return
	sim.cue_fired.emit("turn_end", {"side": sim.side})
	# 防御：结束回合时若仍挂着响应窗（玩家没点「让过」就按了结束回合），
	# 先按让过处理。否则 side 一切换，窗口的 actor 已不是当前视角玩家，
	# 链窗只剩「等待…」没有按钮，AI 又被待决挡住 → 整局卡死。
	for _pc_guard in range(8):
		if sim.pending_counter.is_empty():
			break
		sim.decline_counter(int(sim.pending_counter.get("actor", sim.side)))
	# 兜底：结算残留的待决效果（弃牌/选目标/看顶/嚼火者改打出），保证卡牌不悬空
	sim._auto_resolve_pending()
	# 防御：回合结束不允许残留未结算的结算链（正常流程已在响应窗收口，337–340）
	if not sim.spell_chain.is_empty() and sim.pending_counter.is_empty():
		sim._resolve_all_chain_now()
	# 防御：对决标记泄漏（无 showdown / 链 / 响应窗 / 开环挂起）→ 清掉并处理
	# 排队战斗。否则 end_turn 永远被「还有战斗未结算」挡住，AI 反复点结束回合
	# 空转到 guard 上限（2026-11-26 自对弈 stall：duel=true 但无任何对决上下文）。
	if sim.duel_active and sim.pending_combat_showdown.is_empty() \
			and sim.spell_chain.is_empty() and sim.pending_counter.is_empty() \
			and sim._duel_open_resume.is_empty():
		sim.log_line("  [防御] 对决标记泄漏但无对决上下文 → 结束对决并处理排队战斗", "sys")
		sim._end_duel()
		sim._scan_contested_battles()
		sim._process_pending_battles()
	# 战斗/伤害分配没收口不能结束回合：AI 的 plan_action 在人类待分配伤害时
	# 也可能返回 end；直接切边会把战斗留到下一位玩家的回合（2026-11-21 战报实测）。
	if not sim.pending_damage.is_empty() or not sim.pending_combat_showdown.is_empty() \
			or not sim.pending_attack.is_empty() or sim._combat_active or sim.duel_active:
		sim.log_line("  还有战斗/伤害分配未结算 → 不能结束回合", "sys")
		return
	# 从这里开始就是「结束阶段」：铁砧在本阶段被摧毁时，许可窗口顺延到下一个自己回合。
	sim.in_end_phase = true
	# 回合结束前先跑一次清理（致命伤害/控制权/胜利判定），再进入 Ending。
	sim.request_cleanup(sim.CLEANUP_REASON_PHASE)
	if sim.winner != -1:
		sim.in_end_phase = false
		return
	sim.legend_trigger("end_turn", sim.side, {})
	sim._rad_hook("on_turn_end", sim.side, {})
	# 符刃铁砧：到各自许可的结束阶段 → 该条放逐记录失效（逐张判断，不整片清空）。
	var anvil_keep: Array = []
	for ae_v in sim.anvil_entries:
		var ae: Dictionary = ae_v
		if int(sim.own_turn_number(int(ae.get("side", 0)))) >= int(ae.get("expire", 0)):
			sim.log_line("  「符刃铁砧」：结束阶段到时 →「%s」不再可打出" % [
				sim.card_name(String(ae.get("cid", "")))], "sys")
			continue
		anvil_keep.append(ae)
	sim.anvil_entries = anvil_keep
	# 闪耀极光（装备）：你的回合结束时 → 翻牌堆直到单位，无视费用打出，其余回收
	for g_ag in (sim.gear[sim.side] as Array).duplicate():
		if bool(sim.gear_eff_of(g_ag).get("end_turn_reveal_play_unit", false)):
			sim._end_turn_reveal_play_unit(sim.side)
	# 娑娜：你的回合结束时，若我在战场上 → 让最多 4 枚友方符文变为活跃
	for eu in sim.units:
		if int(eu["side"]) != sim.side:
			continue
		var er: Variant = int(sim.eff_of(String(eu["cid"])).get("end_turn_ready_runes", 0))
		if er <= 0 or sim.bf_of(int(eu["col"]), int(eu["row"])) == -1:
			continue
		var got = 0
		for r in (sim.ps[sim.side]["rune_field"] as Array):
			if got >= er:
				break
			if bool((r as Dictionary).get("exhausted", false)):
				(r as Dictionary)["exhausted"] = false
				got += 1
		if got > 0:
			sim.sync_rune_counters(sim.side)
			sim.log_line("  「%s」：回合结束 → %d 枚友方符文变为活跃" % [
				sim.card_name(String(eu["cid"])), got], "good")
	# 巨神峰之巅：本回合结束时唤醒征服时承诺的符文。
	# 维护者口径（2026-11-18）：这也是触发式技能，要上链给对手响应机会；
	# Ending / 交给下一位玩家等链结算完，再由 _after_chain_empty 继续。
	var peak_n: Variant = int(sim.bf_peak_pending[sim.side])
	if peak_n > 0:
		sim.bf_peak_pending[sim.side] = 0
		if sim._use_trigger_chain() and sim._end_turn_resume < 0 \
				and sim.spell_chain.is_empty() and sim.pending_counter.is_empty():
			sim._end_turn_resume = sim.side
			sim._place_trigger_items([{"owner": sim.side, "cid": "ogn-289-298",
				"kind": "bf_peak_ready", "payload": {"n": peak_n}}])
			return
		sim._ready_runes_end_turn(sim.side, peak_n)
	# cleanup() 可能把「双方单位同处战场」登记为战斗待发生；先把它打完再 Ending，
	# 否则战斗会被带到下一位玩家的回合（2026-11-21 战报：AI 结束回合 → 战斗待发生 → Ending）。
	if not sim.pending_battles.is_empty():
		sim._end_turn_resume = sim.side
		sim._process_pending_battles()
		if sim._battle_in_progress() or not sim.pending_damage.is_empty() \
				or not sim.pending_combat_showdown.is_empty() or not sim.pending_battles.is_empty():
			return
		sim._end_turn_resume = -1
	sim._end_turn_finish()




static func _ready_runes_end_turn(sim: Variant, s: int, n: int) -> void:
	var got: int = 0
	for r_peak in (sim.ps[s]["rune_field"] as Array):
		if got >= n:
			break
		if bool((r_peak as Dictionary).get("exhausted", false)):
			(r_peak as Dictionary)["exhausted"] = false
			got += 1
	if got > 0:
		sim.sync_rune_counters(s)
		sim.log_line("  「巨神峰之巅」：回合结束 → %d 枚符文变为活跃" % got, "good")




static func _stalemate_gate(sim: Variant) -> bool:
	if sim.winner != -1:
		return false
	# 比分才是真正的推进指标。单位来回移动会让 _stall_signature 每回合都变，
	# 旧逻辑因此把 no_progress_turns 清零，振荡局可以一直打到 5000 步。
	var score_pair: Variant = [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])]
	if sim._last_score_pair.is_empty() or score_pair != sim._last_score_pair:
		sim._last_score_pair = score_pair
		sim.no_score_turns = 0
	else:
		sim.no_score_turns += 1
	var sig: Variant = sim._stall_signature()
	if sim._stall_sig.is_empty() or sig != sim._stall_sig:
		sim._stall_sig = sig
		sim.no_progress_turns = 0
	else:
		sim.no_progress_turns += 1
	if sim.stalemate_limit <= 0:
		return false
	var stalled_n: Variant = maxi(sim.no_progress_turns, sim.no_score_turns)
	if stalled_n < sim.stalemate_limit:
		return false
	sim.no_progress_turns = stalled_n
	sim._adjudicate_stalemate()
	return sim.winner != -1




static func _stall_signature(sim: Variant) -> Array:
	var sig: Array = [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])]
	var bf_n: int = 2 + (1 if sim.pit_active else 0)
	for b in range(bf_n):
		sig.append(int(sim.control[b]))
	for s in range(2):
		var n = 0
		var might = 0
		for u in sim.units:
			if int(u["side"]) == s and sim.bf_of(int(u["col"]), int(u["row"])) >= 0:
				n += 1
				might += sim._eff_might(u)
		sig.append(n)
		sig.append(might)
	return sig




static func _adjudicate_stalemate(sim: Variant) -> void:
	var sc0: Variant = int(sim.ps[0]["score"])
	var sc1: Variant = int(sim.ps[1]["score"])
	var best = -1
	var reason = ""
	if sc0 != sc1:
		best = 0 if sc0 > sc1 else 1
		reason = "比分 %d:%d" % [sc0, sc1]
	else:
		var c0 = 0
		var c1 = 0
		var m0 = 0
		var m1 = 0
		var bf_n: int = 2 + (1 if sim.pit_active else 0)
		for b in range(bf_n):
			if int(sim.control[b]) == 0:
				c0 += 1
			elif int(sim.control[b]) == 1:
				c1 += 1
		for u in sim.units:
			if sim.bf_of(int(u["col"]), int(u["row"])) < 0:
				continue
			if int(u["side"]) == 0:
				m0 += sim._eff_might(u)
			else:
				m1 += sim._eff_might(u)
		if c0 != c1:
			best = 0 if c0 > c1 else 1
			reason = "控制战场 %d:%d" % [c0, c1]
		elif m0 != m1:
			best = 0 if m0 > m1 else 1
			reason = "战场总战力 %d:%d" % [m0, m1]
		else:
			var h0: int = (sim.ps[0]["hand"] as Array).size()
			var h1: int = (sim.ps[1]["hand"] as Array).size()
			if h0 != h1:
				best = 0 if h0 > h1 else 1
				reason = "手牌 %d:%d" % [h0, h1]
			else:
				best = 1 - sim.side
				reason = "回合方未推进"
	sim.winner = best
	sim.adjudicated = true
	sim.adjudication_reason = reason
	sim.log_line("🏆 僵局裁定：%s 获胜（%s；连续 %d 个回合无进展）" % [
		sim.side_name(sim.winner), reason, sim.no_progress_turns], "gold")
	sim.finished.emit(sim.winner)




static func _end_turn_finish(sim: Variant) -> void:
	if sim._stalemate_gate():
		return
	# 念化盈虚 / 旋风武者：回合结束时解除临时强化 / 恢复被解除的强化
	for tu in sim.units:
		var tup = int(tu.get("temp_empower_up", 0))
		if tup > 0:
			tu["empowered"] = maxi(0, int(tu.get("empowered", 0)) - tup)
			tu["temp_empower_up"] = 0
			sim.log_line("  「%s」的临时强化在回合结束时解除" % sim.card_name(String(tu["cid"])), "sys")
		if tu.has("empowered_saved"):
			tu["empowered"] = int(tu["empowered_saved"])
			tu.erase("empowered_saved")
			sim.log_line("  「%s」在回合结束时恢复强化" % sim.card_name(String(tu["cid"])), "sys")
	# 装备同样可能被旋风武者临时强化。
	for gsd_t in range(2):
		for g_t in (sim.gear[gsd_t] as Array):
			var gtu: Dictionary = g_t
			var gup = int(gtu.get("temp_empower_up", 0))
			if gup <= 0:
				continue
			gtu["empowered"] = maxi(0, int(gtu.get("empowered", 0)) - gup)
			gtu["temp_empower_up"] = 0
			sim.log_line("  「%s」的临时强化在回合结束时解除" % sim.card_name(
				String(gtu.get("cid", ""))), "sys")
	# 发光石：在你回合结束时摧毁此牌，并对你控制的所有单位各造成 5 点伤害
	for g_e in (sim.gear[sim.side] as Array).duplicate():
		if not bool(sim.gear_eff_of(g_e).get("end_turn_destroy_self_damage_all", false)):
			continue
		var dmg_a: Variant = int(sim.gear_eff_of(g_e).get("end_turn_destroy_self_damage_all", 5))
		sim._destroy_gear_by_uid(int(g_e["uid"]))
		sim.log_line("  「%s」：回合结束 → 摧毁自身，对你控制的所有单位各造成 %d 点伤害" % [
			sim.card_name(String(g_e["cid"])), dmg_a], "bad")
		for u_e in sim.units.duplicate():
			if int(u_e["side"]) != sim.side:
				continue
			u_e["damage"] = int(u_e["damage"]) + dmg_a
			if sim._lethal_or_replacement(u_e):
				sim.kill_unit(u_e)
	# 恶意收购：回合结束 → 失去控制权并召回基地（不算移动）
	for su in (sim.temp_stolen[sim.side] as Array).duplicate():
		var tu2: Variant = sim.unit_by_id(int(su))
		if tu2.is_empty():
			continue
		var old_owner_t = int(tu2.get("temp_owner", 1 - sim.side))
		tu2["side"] = old_owner_t
		tu2.erase("temp_owner")
		sim.place_unit(tu2, sim.LOC_BASE)
		sim.log_line("  「%s」回合结束 → 控制权归还%s，召回基地" % [
			sim.card_name(String(tu2["cid"])), sim.side_name(old_owner_t)], "sys")
	(sim.temp_stolen[sim.side] as Array).clear()
	for u in sim.units:
		u["damage"] = 0
		u["spell_damaged"] = false
		u["buff_s"] = 0
		u["assault_s"] = 0
		u["defender_s"] = 0
		u["move_count"] = 0
		u["immune"] = false
		u["defending"] = false
		u["attacking"] = false
		# [眩晕] 只持续「本回合」：回合结束清除，不能拖到下个唤醒阶段。
		u["stunned"] = false
		u["damage_double"] = false
		u["xp_on_win"] = 0
		u["wander_s"] = false
		u["t_used"] = false
		u["ns_done"] = false
		u["prevent_d"] = 0
		u["prevent_next_d"] = false
		u["conquer_ready_done"] = false
		u["exhaust_modes_used"] = []
		u["match_turn"] = -1
		u["untargetable_turn"] = 0
	sim.log_line("Ending：全体单位本回合承伤/临时战力/移动计数清零（无 HP、无持续战损）", "sys")
	sim.scored.clear()
	sim.play_ban = [false, false]
	sim.spell_ban = [false, false]
	sim.pending_counter = {}
	sim.next_spell_discount = [0, 0]
	sim.next_spell_echo = [0, 0]
	sim.next_spell_damage_plus = [0, 0]
	sim.cast_spell_damage_plus = [0, 0]
	sim.next_unit_active_entry = [false, false]
	sim.next_unit_draw = [0, 0]
	sim.next_card_discount = [{}, {}]
	sim.next_unit_ready_gain = [false, false]
	# RAD：每回合重置「限一次」与临时许可
	sim.rad_choice_used = {}
	sim.rad_next_unit_any_bf = [false, false]
	sim.rad_gear_cost_used = [false, false]
	# SFD：本回合临时状态清零
	sim.power_spent_this_turn = [0, 0]
	# FAQ 31：崩解之沙的「本回合确认过的法术」随回合结束清空。
	sim.spell_confirm_log.clear()
	sim.spell_energy_spent_turn = [0, 0]
	sim.mass_active_entry = [false, false]
	sim.mass_gain_play = [false, false]
	sim.conquered_this_turn = [[], []]
	sim.xp_gained_turn = [0, 0]
	sim.units_destroyed_turn = 0
	sim.enemy_units_destroyed_turn = [0, 0]
	# 「本回合内」类临时规则在回合结束时失效（turn 只在每轮推进，不能靠它自然过期）：
	# 秘奥义（增益额外 +1[S]）/ 帝国谕令（受伤即摧毁）/ 游击战（待命免费）。
	# 两方都清：这些牌带 [迅捷]，可能由非回合玩家在对手回合打出。
	for _ft in range(2):
		if int(sim.gain_bonus_turn[_ft]) == sim.turn:
			sim.gain_bonus_turn[_ft] = -1
		if int(sim.ambush_free_turn[_ft]) == sim.turn:
			sim.ambush_free_turn[_ft] = -1
	if sim.damage_destroys_turn == sim.turn:
		sim.damage_destroys_turn = -1
		sim.damage_destroys_side = -1
		sim.damage_destroys_src = ""
		sim.deny_spell_damage_turn = -1
	# UNL：[T] 主动技在各自回合开始时唤醒
	for u2 in sim.units:
		u2["t_used"] = false
	# FAQ 28：复制所得技能实例的「本回合已用」也随回合结束刷新。
	for _gs_r in range(2):
		for _g_r in (sim.gear[_gs_r] as Array):
			(_g_r as Dictionary).erase("copy_skill_used")
	var nxt: Variant = 1 - sim.side
	sim.in_end_phase = false
	# 规则 734-738 额外回合：效果「在当前回合结束后，再进行一个回合」会把该玩家的
	# 额外回合插入回合队列的当前回合之后。队列头属于本回合玩家 → 直接开始该玩家的
	# 下一个完整回合，不切换到对手（737：不改变原本的回合顺序，额外回合用后即出队）。
	if not sim.extra_turns.is_empty() and int(sim.extra_turns[0]) == sim.side:
		sim.extra_turns.remove_at(0)
		sim.log_line("── 额外回合：%s 在当前回合结束后再进行一个回合（734-735）──" % [
			sim.side_name(sim.side)], "gold")
		sim.start_turn(sim.side, true)
		return
	# 回合编号按「轮」推进：一轮 = 先手方开始自己的下一个回合。
	# 旧写法 nxt == 0 隐含「我先手」——先手是敌方时编号错位（我own1 与敌own2
	# 被归进同一个 T2，战报读起来像敌方连动两回合）。
	if nxt == sim.first_side:
		sim.turn += 1
	# 卡莎：限法术符能/法力是「本回合获得的本回合用」——回合结束清理，不跨回合保留。
	#（场上普通符文不受影响；对手回合获得的也在这个回合结束时清掉。）
	sim.spell_power = [0, 0]
	# 金币 [A] 同样是「本回合获得的本回合用」。
	sim.coin_power = [0, 0]
	# 法力池 / 符能池 / 对决专用池：回合交界处双方清零，绝不跨回合保存。
	sim.mana_pool = [0, 0]
	sim.power_pool = [{}, {}]
	sim.gear_power = [0, 0]
	sim.duel_mana_pool = [0, 0]
	sim.start_turn(nxt)
