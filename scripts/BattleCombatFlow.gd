extends RefCounted
## BattleCombatFlow（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _cleanup_check_victory(sim: Variant) -> bool:
	return sim.BATTLE_SCORE._cleanup_check_victory(sim)




static func _cleanup_state_sig(sim: Variant) -> String:
	# 只放「清理循环会改变」的廉价字段。不要用 _eff_might：它会遍历全场光环/装备，
	# 每次清理都要算两遍 → 自身成了无头对局的最大热点（实测 0.5ms/次）。
	# 战力变化若来自 buff_s / 增益 / 强化 / 装备数量，这里都能捕捉到。
	var parts: Array = []
	for u in sim.units:
		parts.append("%d:%d:%d:%d:%d:%d:%d:%d:%d" % [
			int(u.get("uid", -1)), int(u.get("side", -1)),
			int(u.get("col", -1)), int(u.get("row", -1)),
			int(u.get("damage", 0)), int(u.get("buff_s", 0)),
			int(u.get("gain", 0)), int(u.get("empowered", 0)),
			1 if bool(u.get("exhausted", false)) else 0])
	parts.append(str(sim.control))
	parts.append(str(sim.bf_grass))
	parts.append("%d/%d" % [int((sim.ps[0] as Dictionary).get("score", 0)),
		int((sim.ps[1] as Dictionary).get("score", 0))])
	for s in [0, 1]:
		var p: Dictionary = sim.ps[s]
		parts.append("%d/%d/%d/%d/%d" % [
			(p["hand"] as Array).size(), (p["deck"] as Array).size(),
			(p["trash"] as Array).size(), (sim.gear[s] as Array).size(),
			(p["rune_field"] as Array).size()])
	return "|".join(parts)




static func can_run_cleanup(sim: Variant) -> bool:
	return sim.fepr_depth == 0 and sim.fepr_stage == sim.FeprStage.IDLE \
		and sim._cleanup_depth == 0 and sim.winner == -1




static func _cleanup_blocked_by_pending(sim: Variant) -> bool:
	if not sim.ui_reactions:
		return false
	return not sim.pending_target.is_empty() or not sim.pending_counter.is_empty() \
		or not sim.pending_peek.is_empty() or not sim.pending_discard.is_empty() \
		or not sim.pending_repeat_exec.is_empty() or not sim.pending_extra_cost.is_empty() \
		or not sim.pending_damage.is_empty() or not sim.pending_combat_showdown.is_empty() \
		or not sim.pending_attack.is_empty()




static func _fepr_enter(sim: Variant, stage: int) -> void:
	sim.fepr_depth += 1
	if sim.fepr_depth == 1 or sim.fepr_stage == sim.FeprStage.IDLE:
		sim.fepr_stage = stage




static func _fepr_exit(sim: Variant) -> void:
	if sim.fepr_depth <= 0:
		return
	sim.fepr_depth -= 1
	if sim.fepr_depth == 0:
		sim.fepr_stage = sim.FeprStage.IDLE
		sim._pump_cleanup_if_safe()




static func request_cleanup(sim: Variant, reason: int = 0) -> void:
	sim.cleanup_pending = true
	sim.cleanup_pending_reason |= reason
	if sim.can_run_cleanup():
		sim._run_cleanup_pending()




static func _pump_cleanup_if_safe(sim: Variant) -> void:
	if sim.cleanup_pending:
		sim._run_cleanup_pending()




static func _run_cleanup_pending(sim: Variant) -> void:
	if not sim.cleanup_pending or not sim.can_run_cleanup():
		return
	# 还有待决选择/响应窗 → 保持未决，等该步骤真正结束后的下一个安全泵点。
	if sim._cleanup_blocked_by_pending():
		return
	sim.cleanup_pending = false
	sim.cleanup_pending_reason = 0
	sim.cleanup()




static func cleanup(sim: Variant) -> void:
	if sim.winner != -1 or sim._cleanup_depth >= 4:
		return
	# FAQ 59/321：阶段内绝不清理，登记为未决任务，等阶段退出的安全泵点。
	if not sim.can_run_cleanup() or sim._cleanup_blocked_by_pending():
		sim.cleanup_pending = true
		sim.cleanup_pending_reason |= sim.CLEANUP_REASON_STATE
		return
	sim._cleanup_depth += 1
	var passes = 0
	while passes < 12 and sim.winner == -1:
		passes += 1
		var _cs0: Variant = Time.get_ticks_usec() if sim.prof_seg else 0
		var before: Variant = sim._cleanup_state_sig()
		sim._pseg("cl:sig", _cs0)
		# 323.1 胜利判定
		var _cs1: Variant = Time.get_ticks_usec() if sim.prof_seg else 0
		sim._cleanup_check_victory()
		sim._pseg("cl:victory", _cs1)
		if sim.winner != -1:
			break
		# 323.2 攻防身份：战场之外的单位不应保留进攻/防守身份
		for u in sim.units:
			if sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1))) < 0:
				u["attacking"] = false
				u["defending"] = false
		# 323.4 致命伤害 → 摧毁（mark 伤害 ≥ 有效战力）
		var _csL: Variant = Time.get_ticks_usec() if sim.prof_seg else 0
		var lethal: Array = []
		for u in sim.units:
			var dmg = int(u.get("damage", 0))
			if dmg > 0 and dmg >= sim._eff_might(u):
				lethal.append(int(u["uid"]))
		if not lethal.is_empty():
			# 同一清理步骤内被摧毁的单位先收集 [绝念]，清理完一起入链。
			sim._death_batch_depth += 1
			var lethal_units: Array = []
			for uid in lethal:
				var tu: Variant = sim.unit_by_id(uid)
				if not tu.is_empty():
					lethal_units.append(tu)
			sim._kill_units_together(lethal_units)
			sim._death_batch_depth -= 1
			if sim._death_batch_depth <= 0:
				sim._flush_death_triggers()
		sim._pseg("cl:lethal", _csL)
		# 323.5 失去无人占据的战场控制权。
		# 187.4.c / FAQ 58：只有「开环状态」（结算链为空）才会失去控制；闭环
		# （结算链非空）期间清理不改变控制权，等链清空后由 _after_chain_empty()
		# 补算。否则「摧毁/放逐己方单位 → 把新单位放到链上 → 再打回同一战场」
		# 会因链未结算而提前失去战场控制。
		# 190.4.b：战斗 / 法术对决进行中，只有该战场控制权不变；其他战场照常
		# 判失守（G3：逐战场豁免，不再因任意一处对决冻结全部战场）。
		if sim.spell_chain.is_empty():
			var _cs2: Variant = Time.get_ticks_usec() if sim.prof_seg else 0
			sim.recompute_control(1)
			sim._pseg("cl:control", _cs2)
		# 322 清理期间状态继续变化 → 立即再清理，直到稳定
		var _cs3: Variant = Time.get_ticks_usec() if sim.prof_seg else 0
		var _same: Variant = sim._cleanup_state_sig() == before
		sim._pseg("cl:sig2", _cs3)
		if _same:
			break
	# 323.8：清理后若仍有双方单位同处一个战场 → 标记战斗待发生。
	if sim.ui_reactions:
		sim._scan_contested_battles()
	sim._cleanup_depth -= 1




static func _check_fiona(sim: Variant) -> void:
	return sim.BATTLE_DEATH._check_fiona(sim)




static func _wrist_eligible(sim: Variant, u: Dictionary) -> bool:
	return sim.BATTLE_DEATH._wrist_eligible(sim, u)




static func _wrist_should_ask(sim: Variant, s: int) -> bool:
	return sim.BATTLE_DEATH._wrist_should_ask(sim, s)




static func _wrist_worth_it(sim: Variant, u: Dictionary) -> bool:
	return sim.BATTLE_DEATH._wrist_worth_it(sim, u)




static func _queue_wrist_choice(sim: Variant, board_u: Dictionary) -> void:
	return sim.BATTLE_DEATH._queue_wrist_choice(sim, board_u)




static func _legend_wrist_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	return sim.BATTLE_DEATH._legend_wrist_replace(sim, u, used)




static func resolve_wrist_choice(sim: Variant, accept: bool) -> bool:
	return sim.BATTLE_DEATH.resolve_wrist_choice(sim, accept)




static func _on_start_first_destroy(sim: Variant, s: int, dead_uid: int) -> void:
	return sim.BATTLE_DEATH._on_start_first_destroy(sim, s, dead_uid)




static func _return_exiled_on_hold(sim: Variant, s: int) -> void:
	return sim.BATTLE_DEATH._return_exiled_on_hold(sim, s)




static func _opponent_score_hooks(sim: Variant, scorer: int) -> void:
	return sim.BATTLE_DEATH._opponent_score_hooks(sim, scorer)




static func _zhonya_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	return sim.BATTLE_DEATH._zhonya_replace(sim, u, used)




static func _side_has_death_replace(sim: Variant, s: int, bf: int) -> bool:
	return sim.BATTLE_DEATH._side_has_death_replace(sim, s, bf)




static func _combat_contrib(sim: Variant, u: Dictionary, bf: int) -> int:
	return sim.BATTLE_DEATH._combat_contrib(sim, u, bf)




static func _mordekaiser_eligible(sim: Variant, u: Dictionary) -> bool:
	return sim.BATTLE_DEATH._mordekaiser_eligible(sim, u)




static func _mordekaiser_victims(sim: Variant, u: Dictionary, second_pass: bool = false) -> Array:
	return sim.BATTLE_DEATH._mordekaiser_victims(sim, u, second_pass)




static func _second_pass_sacrifice_safe(sim: Variant, v: Dictionary) -> bool:
	return sim.BATTLE_DEATH._second_pass_sacrifice_safe(sim, v)




static func _mordekaiser_replace(sim: Variant, u: Dictionary, used: Dictionary = {},
		second_pass: bool = false) -> bool:
	return sim.BATTLE_DEATH._mordekaiser_replace(sim, u, used, second_pass)




static func _build_morde_choice(sim: Variant, u: Dictionary, victims: Array) -> Dictionary:
	return sim.BATTLE_DEATH._build_morde_choice(sim, u, victims)




static func _queue_morde_choice(sim: Variant, u: Dictionary, victims: Array) -> void:
	return sim.BATTLE_DEATH._queue_morde_choice(sim, u, victims)




static func _start_morde_pick_from_chain(sim: Variant, u: Dictionary, victims: Array,
		used: Dictionary) -> bool:
	return sim.BATTLE_DEATH._start_morde_pick_from_chain(sim, u, victims, used)




static func _resolve_morde_choice(sim: Variant, s: int, accept: bool) -> bool:
	return sim.BATTLE_DEATH._resolve_morde_choice(sim, s, accept)




static func _finish_morde_choice(sim: Variant, q: Dictionary, accept: bool, victim: Dictionary) -> void:
	return sim.BATTLE_DEATH._finish_morde_choice(sim, q, accept, victim)




static func _mordekaiser_execute(sim: Variant, u: Dictionary, victim: Dictionary,
		used: Dictionary = {}) -> void:
	return sim.BATTLE_DEATH._mordekaiser_execute(sim, u, victim, used)




static func resolve_zhonya_choice(sim: Variant, uid: int) -> bool:
	return sim.BATTLE_DEATH.resolve_zhonya_choice(sim, uid)




static func _has_zhonya(sim: Variant, s: int) -> bool:
	return sim.BATTLE_DEATH._has_zhonya(sim, s)




static func _kill_units_together(sim: Variant, list: Array) -> void:
	return sim.BATTLE_DEATH._kill_units_together(sim, list)




static func _begin_death_batch(sim: Variant) -> Dictionary:
	return sim.BATTLE_DEATH._begin_death_batch(sim)




static func _end_death_batch(sim: Variant) -> void:
	return sim.BATTLE_DEATH._end_death_batch(sim)




static func _replacement_key(sim: Variant, rid: String, owner: int) -> String:
	return sim.BATTLE_DEATH._replacement_key(sim, rid, owner)




static func _replacement_key_used(sim: Variant, used: Dictionary, key: String) -> bool:
	return sim.BATTLE_DEATH._replacement_key_used(sim, used, key)




static func _mark_replacement_used(sim: Variant, used: Dictionary, key: String) -> void:
	return sim.BATTLE_DEATH._mark_replacement_used(sim, used, key)




static func _kill_lethal_damaged(sim: Variant) -> void:
	return sim.BATTLE_DEATH._kill_lethal_damaged(sim)




static func _retreat_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	return sim.BATTLE_DEATH._retreat_replace(sim, u, used)




static func _soraka_provider(sim: Variant, u: Dictionary, used: Dictionary = {}) -> Dictionary:
	return sim.BATTLE_DEATH._soraka_provider(sim, u, used)




static func _soraka_redirect(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	return sim.BATTLE_DEATH._soraka_redirect(sim, u, used)




static func _zhonya_gear_uid(sim: Variant, u: Dictionary, used: Dictionary = {}) -> int:
	return sim.BATTLE_DEATH._zhonya_gear_uid(sim, u, used)




static func _altar_bf_for(sim: Variant, u: Dictionary) -> int:
	return sim.BATTLE_DEATH._altar_bf_for(sim, u)




static func _altar_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	return sim.BATTLE_DEATH._altar_replace(sim, u, used)




static func _replacement_chain_candidates(sim: Variant, u: Dictionary, used: Dictionary = {},
		morde_victims: Array = [], second_pass: bool = false) -> Array:
	return sim.BATTLE_DEATH._replacement_chain_candidates(sim, u, used, morde_victims, second_pass)




static func _present_next_replacement_chain(sim: Variant) -> void:
	return sim.BATTLE_DEATH._present_next_replacement_chain(sim)




static func _apply_replacement_choice(sim: Variant, u: Dictionary, cand: Dictionary,
		used: Dictionary) -> bool:
	return sim.BATTLE_DEATH._apply_replacement_choice(sim, u, cand, used)




static func _resolve_replacement_chain(sim: Variant, s: int, idx: int) -> bool:
	return sim.BATTLE_DEATH._resolve_replacement_chain(sim, s, idx)




static func _ai_replacement_chain_index(sim: Variant, s: int) -> int:
	return sim.BATTLE_DEATH._ai_replacement_chain_index(sim, s)




static func kill_unit(sim: Variant, u: Dictionary, skip_chain: bool = false) -> void:
	return sim.BATTLE_DEATH.kill_unit(sim, u, skip_chain)




static func _kill_unit_impl(sim: Variant, u: Dictionary, skip_chain: bool = false) -> void:
	return sim.BATTLE_DEATH._kill_unit_impl(sim, u, skip_chain)




static func _has_death_trigger(sim: Variant, cid: String) -> bool:
	return sim.BATTLE_DEATH._has_death_trigger(sim, cid)




static func _run_deathknell_effects(sim: Variant, us: int, board_u: Dictionary, cid: String,
		dead_bf: int, dk_start_snap: bool) -> void:
	return sim.BATTLE_DEATH._run_deathknell_effects(sim, us, board_u, cid, dead_bf, dk_start_snap)




static func _run_death_op(sim: Variant, s: int, u: Dictionary, op: Dictionary) -> void:
	return sim.BATTLE_DEATH._run_death_op(sim, s, u, op)




static func _on_token_played_triggers(sim: Variant, s: int) -> void:
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var n: Variant = int(sim.eff_of(String(u.get("cid", ""))).get("on_token_played_buff_self", 0))
		if n > 0:
			u["buff_s"] = int(u.get("buff_s", 0)) + n
			sim.log_line("  「%s」：你打出指示物单位 → 本回合 [S]+%d" % [
				sim.card_name(String(u["cid"])), n], "good")




static func _offhand_haste_aura(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) == s \
				and bool(sim.eff_of(String(u.get("cid", ""))).get("offhand_haste_aura", false)):
			return true
	return false




static func _offhand_haste_is_token(sim: Variant, u: Dictionary) -> bool:
	return bool(u.get("is_token", false)) or String(u.get("cid", "")) == ""




static func _offhand_subject(sim: Variant, u: Dictionary) -> String:
	if sim._offhand_haste_is_token(u):
		var nm = String((u.get("card", {}) as Dictionary).get("name", ""))
		return "指示物「%s」" % (nm if nm != "" else "指示物")
	return "「%s」" % sim.unit_name(u)




static func _offhand_haste_cost_for(sim: Variant, s: int, u: Dictionary) -> Dictionary:
	var is_tok: Variant = sim._offhand_haste_is_token(u)
	var hc: Variant = sim.haste_extra_cost(s, "" if is_tok else String(u.get("cid", "")))
	var dom = String(hc["power_domain"])
	var out = {"energy": int(hc["energy"])}
	if int(hc["power"]) > 0:
		if is_tok or dom == "":
			out["power_any"] = int(hc["power"])   # 指示物 / 无色：任意色
		else:
			out["power"] = int(hc["power"])
			out["domain"] = dom
	return out




static func _apply_offhand_entry(sim: Variant, s: int, u: Dictionary) -> void:
	if u.is_empty() or not bool(u.get("exhausted", false)) \
			or not sim._offhand_haste_aura(s):
		return
	var oh_uid = int(u.get("uid", -1))
	if oh_uid < 0:
		return
	var oh_cid = String(u.get("cid", ""))
	var oh_tok: Variant = sim._offhand_haste_is_token(u)
	var oh_subj: Variant = sim._offhand_subject(u)
	var oh_cost: Variant = sim._offhand_haste_cost_for(s, u)
	if not sim._cost_affordable(s, oh_cost):
		sim.log_line("  「雷克塞」：从手牌以外打出 → %s付不起 [急速] 额外费用，休眠进场" % [
			oh_subj], "sys")
		return
	if sim._human_controls(s):
		sim.pending_offhand_haste.append({"s": s, "uid": oh_uid, "cid": oh_cid,
			"token": oh_tok})
		# 等本次结算（含打出效果）完全结束、没有其它待决浮层时再询问。
		sim.call_deferred("_pump_offhand_haste")
		return
	# AI / 策略：付得起且付完后仍留 1 点法力 → 支付，活跃进场（与时空裂隙同口径）。
	var oh_pay: Variant = sim.available_energy(s) >= int(oh_cost["energy"]) + 1
	if oh_pay:
		sim._pay_single(s, oh_cost)
		sim.sync_rune_counters(s)
		u["exhausted"] = false
	sim.log_line("  「雷克塞」：从手牌以外打出 → %s%s" % [
		oh_subj,
		"支付 [急速] 额外费用，活跃进场" if oh_pay else "不支付 [急速]，休眠进场"],
		"good" if oh_pay else "sys")




static func _pump_offhand_haste(sim: Variant) -> void:
	while not sim.pending_offhand_haste.is_empty():
		if not sim.pending_target.is_empty() or not sim.ui_reactions:
			return
		var oh_e: Dictionary = sim.pending_offhand_haste.pop_front()
		var oh_s = int(oh_e.get("s", 0))
		var oh_uid = int(oh_e.get("uid", -1))
		var oh_u: Variant = sim.unit_by_id(oh_uid)
		# 单位已离场 / 已不再休眠 / 控制权变化 → 跳过这一项，继续弹下一条。
		if oh_u.is_empty() or not bool(oh_u.get("exhausted", false)) \
				or not sim._human_controls(oh_s):
			continue
		var oh_cid = String(oh_u.get("cid", ""))
		var oh_tok: Variant = sim._offhand_haste_is_token(oh_u)
		var oh_subj: Variant = sim._offhand_subject(oh_u)
		var oh_cost: Variant = sim._offhand_haste_cost_for(oh_s, oh_u)
		if not sim._cost_affordable(oh_s, oh_cost):
			sim.log_line("  「雷克塞」：%s付不起 [急速] 额外费用 → 休眠进场" % [
				oh_subj], "sys")
			continue
		var oh_pw = int(oh_cost.get("power", 0)) + int(oh_cost.get("power_any", 0))
		var oh_dom = "任意色" if int(oh_cost.get("power_any", 0)) > 0 \
			else sim.domain_label(String(oh_cost.get("domain", "")))
		var oh_pay_lbl = "支付 %d 法力 + %d 枚%s符能 → 活跃进场" % [
			int(oh_cost["energy"]), oh_pw, oh_dom]
		sim.pending_target = {"side": oh_s, "kind": "choice", "cid": oh_cid,
			"src_uid": oh_uid,
			"title": "雷克塞 · 是否为%s支付 [急速]？" % oh_subj,
			"description": "%s从手牌以外打出，获得 [急速]。[急速] 是可选额外费用：支付后以活跃状态进场，不支付则休眠进场。" % oh_subj,
			"options": [oh_pay_lbl, "不支付 → 休眠进场"],
			"option_actions": [
				{"type": "offhand_haste", "s": oh_s, "uid": oh_uid,
					"cid": oh_cid, "token": oh_tok,
					"cost": oh_cost.duplicate(true), "pay": true},
				{"type": "offhand_haste", "s": oh_s, "uid": oh_uid,
					"cid": oh_cid, "token": oh_tok,
					"cost": oh_cost.duplicate(true), "pay": false},
			]}
		sim.log_line("%s%s：从手牌以外打出，[急速] 待确认是否支付额外费用" % [
			sim.side_name(oh_s), oh_subj], "sys")
		# 可能是 call_deferred 弹出（不在任何结算动作末尾）→ 主动通知联机/UI 刷新。
		sim.changed.emit()
		return




static func _tokens_enter_active(sim: Variant, s: int) -> bool:
	for au in sim.units:
		if int(au["side"]) == s \
				and bool(sim.eff_of(String(au["cid"])).get("tokens_active", false)):
			return true
	return false




static func _spawn_shadow_clone_token(sim: Variant, s: int) -> int:
	var sc_uid: Variant = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({
		"uid": sc_uid, "cid": "", "side": s,
		"col": sim._first_deploy_col(s), "row": sim.DEPLOY[s],
		"exhausted": true, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false,
		"card": {"might": 0, "energy": 0, "move": 1,
			"types": ["Unit"], "name": "影分身"},
		"is_token": true, "token": true,
		"token_eff": {"on_attack_banish_trash_assault": 4}
	})
	sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
	sim.log_line("  %s 生成 1 名 0[S]「影分身」（指示物）" % sim.side_name(s), "sys")
	return sc_uid




static func _shadow_clones_of(sim: Variant, s: int) -> Array:
	return sim.BATTLE_SKILLS._shadow_clones_of(sim, s)




static func _spawn_token(sim: Variant, s: int, might: int, tname: String = "随从",
		kw: Dictionary = {}, active: bool = false, fleeting: bool = false) -> void:
	var up: Variant = sim._rad_aura_int(s, "token_upgrade")
	if up > might:
		might = up
	var col: Variant = sim._first_deploy_col(s)
	var tuid: Variant = sim.uid_seq
	sim.uid_seq += 1
	var tok = {
		"uid": tuid, "cid": "", "side": s, "col": col, "row": sim.DEPLOY[s],
		"exhausted": not (active or sim._tokens_enter_active(s)), "damage": 0, "buff_s": 0,
		"move_count": 0,
		"immune": false, "card": {"might": might, "energy": 0, "move": 1,
			"types": ["Unit"], "name": tname},
		# 指示物统一标记：is_token 是规则判定字段，token 是历史别名（装备指示物用）。
		# 两个都写，任何一侧的 `get("token")` / `get("is_token")` 检查都不会漏。
		"is_token": true, "token": true
	}
	if fleeting:
		tok["fleeting"] = true
	if not kw.is_empty():
		tok["gift_kw"] = kw.duplicate(true)
	sim.units.append(tok)
	# 雷克塞光环：指示物同样获得 [急速]（可选额外费用；符能任选）。
	sim._apply_offhand_entry(s, tok)
	sim.log_line("  %s 生成 1 名 %d[S] %s（指示物）" % [sim.side_name(s), might, tname], "sys")
	sim._on_token_played_triggers(s)
	sim._token_copy_once(s, tok)
	sim._sand_soldier_weaponmaster(s, tok)




static func _sand_soldier_weaponmaster(sim: Variant, s: int, tok: Dictionary) -> void:
	if String((tok.get("card", {}) as Dictionary).get("name", "")) != "黄沙士兵":
		return
	var p: Dictionary = sim.legend_def_for(s).get("passive", {})
	if not bool(p.get("sand_talent", false)):
		return
	sim._weaponmaster_attach(s, int(tok["uid"]))




static func _spawn_copy_of(sim: Variant, s: int, src: Dictionary, cid: String, op: Dictionary,
		bf: int = -1) -> void:
	var src_card: Dictionary = (src.get("card", {}) as Dictionary).duplicate(true)
	var cname = String(op.get("token_name", "映像"))
	if src_card.has("name"):
		src_card["name"] = cname
	var c_col: int = sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(s)
	var c_row: int = int(sim.BF_ROW) if bf >= 0 else int(sim.DEPLOY[s])
	var cuid: Variant = sim.uid_seq
	sim.uid_seq += 1
	var copy_u: Dictionary = {
		"uid": cuid, "cid": String(src.get("cid", "")), "side": s,
		"col": c_col, "row": c_row,
		"exhausted": not (bool(op.get("active", false)) or sim._tokens_enter_active(s)),
		"damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": src_card, "empowered": 0, "is_token": true,
		"copy_of": int(src["uid"])
	}
	if bool(op.get("fleeting", false)) or bool(src.get("fleeting", false)):
		copy_u["fleeting"] = true
	if src.has("gift_kw"):
		copy_u["gift_kw"] = (src["gift_kw"] as Dictionary).duplicate(true)
	sim.units.append(copy_u)
	# 雷克塞光环：复制体也是指示物，[急速] 额外费用的符能任选。
	sim._apply_offhand_entry(s, copy_u)
	var src_label: Variant = sim.card_name(String(src.get("cid", "")))
	if String(src.get("cid", "")) == "":
		src_label = String((src.get("card", {}) as Dictionary).get("name", "指示物"))
	var where: Variant = sim.bf_label(bf) if bf >= 0 else "基地"
	sim.log_line("%s「%s」：打出「%s」的复制体「%s」（%d[S]%s，到%s）" % [
		sim.side_name(s), sim.card_name(cid), src_label, cname,
		sim._eff_might(copy_u), "，活跃" if not bool(copy_u["exhausted"]) else "", where], "good")




static func _token_copy_once(sim: Variant, s: int, tok: Dictionary) -> void:
	if bool(sim.token_copy_used[s]) or tok.is_empty():
		return
	var has_source = false
	for u in sim.units:
		if int(u["side"]) == s \
				and sim.bf_of(int(u["col"]), int(u["row"])) >= 0 \
				and bool(sim.eff_of(String(u.get("cid", ""))).get("token_copy_once", false)):
			has_source = true
			break
	if not has_source:
		return
	sim.token_copy_used[s] = true
	var t_bf: Variant = sim.bf_of(int(tok["col"]), int(tok["row"]))
	var t_name = String((tok.get("card", {}) as Dictionary).get("name", "指示物"))
	var c_op = {"token_name": t_name + "（复制体）",
		"active": not bool(tok.get("exhausted", true)),
		"fleeting": bool(tok.get("fleeting", false)), "bf": t_bf}
	sim._spawn_copy_of(s, tok, "unl-086-219", c_op, t_bf)
	sim.log_line("  基兰：本回合首次打出指示物 → 额外打出其复制体（战力/费用/标签/关键词继承）", "good")




static func _first_bf_col(sim: Variant, bf: int) -> int:
	var cols = [0, 1, 2] if bf == 0 else [4, 5, 6]
	for cc in cols:
		if sim.units_at(int(cc), sim.BF_ROW).is_empty():
			return int(cc)
	return int(cols[cols.size() - 1])




static func _spawn_token_at(sim: Variant, s: int, might: int, bf: int, active: bool,
		tname: String = "随从", kw: Dictionary = {}, fleeting: bool = false) -> void:
	var cols = [0, 1, 2] if bf == 0 else [4, 5, 6]
	var col = -1
	for cc in cols:
		if sim.units_at(cc, sim.BF_ROW).is_empty():
			col = cc
			break
	if col < 0:
		col = cols[cols.size() - 1]
	var tuid: Variant = sim.uid_seq
	sim.uid_seq += 1
	var entry_active: Variant = active or sim._tokens_enter_active(s)
	# 传奇「放逐之刃」：你打出到所控制战场的单位（含指示物）同样活跃进场。
	# 帝王神坛 / 皇家守卫等「在此处打出黄沙士兵」走的都是这条生成路径。
	if not entry_active and bf >= 0 and sim.control[bf] == s \
			and sim._legend_is("rad-173-167", s):
		entry_active = true
		sim.log_line("  传奇「放逐之刃」：指示物「%s」在此处受控战场 → 以活跃状态进场" % [
			tname], "good")
	var tok = {
		"uid": tuid, "cid": "", "side": s, "col": col, "row": sim.BF_ROW,
		"exhausted": not entry_active, "damage": 0, "buff_s": 0,
		"move_count": 0,
		"immune": false, "card": {"might": might, "energy": 0, "move": 1,
			"types": ["Unit"], "name": tname},
		"is_token": true
	}
	if fleeting:
		tok["fleeting"] = true
	if not kw.is_empty():
		tok["gift_kw"] = kw.duplicate(true)
	sim.units.append(tok)
	# 雷克塞光环：指示物同样获得 [急速]（可选额外费用；符能任选）。
	sim._apply_offhand_entry(s, tok)
	sim._on_token_played_triggers(s)
	sim._token_copy_once(s, tok)
	sim._sand_soldier_weaponmaster(s, tok)




static func _push_weak_enemy(sim: Variant, mover: Dictionary, bf: int) -> void:
	var victim: Dictionary = {}
	for e in sim.units_in_bf(1 - int(mover["side"]), bf):
		if sim._eff_might(e) < sim._eff_might(mover):
			victim = e
			break
	if victim.is_empty():
		sim.log_line("  「%s」：此处没有战力更低的敌方单位 → 不推开" % [
			sim.card_name(String(mover["cid"]))], "sys")
		return
	var other = 1 - bf
	var cols: Array = [0, 1, 2] if other == 0 else [4, 5, 6]
	for c in cols:
		if sim.units_at(int(c), sim.BF_ROW).is_empty():
			# 必须走 place_unit：同步 u["loc"]，否则规则位置仍停在原战场。
			sim._effect_move_to(victim, "bf%d" % other)
			victim["defending"] = false
			sim.log_line("  「%s」移动触发：将%s「%s」推到战场 %s（%d,%d）" % [
				sim.card_name(String(mover["cid"])), sim.side_name(int(victim["side"])),
				sim.card_name(String(victim["cid"])), sim.bf_label(other),
				int(victim["col"]), sim.BF_ROW], "good")
			return
	sim.log_line("  「%s」：另一处战场没有空格 → 不推开" % sim.card_name(String(mover["cid"])), "sys")




static func _ai_move_dest(sim: Variant, s: int, uid: int) -> Dictionary:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return {}
	var us = int(u["side"])
	var cur_bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	# 同战场空格
	if cur_bf != -1:
		var cols = [0, 1, 2] if cur_bf == 0 else [4, 5, 6]
		for cc in cols:
			if sim.units_at(cc, sim.BF_ROW).is_empty():
				return {"c": cc, "r": sim.BF_ROW}
	# 回基地
	var drow: int = sim.DEPLOY[us]
	for cc in range(sim.W):
		if cc == sim.RIFT:
			continue
		if sim.units_at(cc, drow).is_empty():
			return {"c": cc, "r": drow}
	return {}




static func _apply_match_might(sim: Variant, u: Dictionary, bf: int, plus_n: int) -> void:
	if int(u.get("match_turn", -1)) == sim.turn:
		return
	u["match_turn"] = sim.turn
	var my: Variant = sim._eff_might(u)
	var best = my
	for o in sim.units_in_bf(0, bf) + sim.units_in_bf(1, bf):
		if int(o["uid"]) == int(u["uid"]):
			continue
		best = maxi(best, sim._eff_might(o))
	u["buff_s"] = int(u.get("buff_s", 0)) + maxi(0, best - my) + plus_n
	sim.log_line("  「%s」：战力提升至此处的最高单位（%d）并 +%d → 现 %d" % [
		sim.card_name(String(u["cid"])), best, plus_n, sim._eff_might(u)], "good")




static func assign_damage(sim: Variant, targets: Array, dmg: int, prefer_uids: Array = [],
		replacement_double_first: Dictionary = {}) -> void:
	sim.BATTLE_COMBAT.assign_damage(sim, targets, dmg, prefer_uids, replacement_double_first)




static func _combat_damage_suppressed(sim: Variant, u: Dictionary, bf: int) -> bool:
	for src in sim.units_in_bf(1 - int(u["side"]), bf):
		if not bool(sim.eff_of(String(src["cid"])).get("no_combat_damage_below_me", false)):
			continue
		if sim._eff_might(u) < sim._eff_might(src):
			return true
	return false




static func _mark_combat_identities(sim: Variant, bf: int, atk: int) -> void:
	if bf < 0:
		return
	var def = 1 - atk
	for _cr in sim.units:
		var _in_bf: Variant = sim.loc_bf(sim.loc_of(_cr)) == bf
		_cr["attacking"] = _in_bf and int(_cr["side"]) == atk
		_cr["defending"] = _in_bf and int(_cr["side"]) == def




static func _trigger_enemy_attack_bf(sim: Variant, bf: int, atk: int) -> void:
	if bf < 0 or bf >= sim.control.size() or int(sim.control[bf]) != 1 - atk:
		return
	var key = "%d:%d" % [bf, atk]
	if key != sim._combat_serial_key:
		sim._combat_serial += 1
		sim._combat_serial_key = key
	for a in sim.units_in_bf(atk, bf):
		if int(a.get("_eab_serial", -1)) == sim._combat_serial:
			continue
		a["_eab_serial"] = sim._combat_serial
		sim.legend_trigger("enemy_attack_bf", 1 - atk,
			{"uid": int(a["uid"]), "bf": bf})




static func _academy_apply(sim: Variant, def_side: int, cid: String, is_spell: bool) -> void:
	if is_spell:
		(sim.ps[def_side]["hand"] as Array).append(cid)
		sim._mark_drawn(def_side, cid)
		sim.log_line("  「拉文布鲁姆学院」：展示「%s」→ 法术牌加入手牌" % [
			sim.card_name(cid)], "good")
	else:
		(sim.ps[def_side]["deck"] as Array).push_front(cid)
		sim.log_line("  「拉文布鲁姆学院」：展示「%s」→ 非法术牌回收（放回牌库底）" % [
			sim.card_name(cid)], "sys")
	sim.changed.emit()




static func _academy_defense_step(sim: Variant, bf: int, atk: int, def: int, duel_done: bool) -> bool:
	if bf < 0 or sim.bf_id(bf) != "sfd-215-221":
		return false
	var ak = "%d_%d_%d" % [bf, sim.turn, atk]
	if sim.academy_revealed.has(ak):
		return false
	var lv_deck: Array = sim.ps[def]["deck"]
	if lv_deck.is_empty():
		return false
	var lv_cid = String(lv_deck.pop_back())
	var lv_spell: Variant = sim._is_spell_card(sim.cards.get(lv_cid, {}))
	sim.academy_revealed[ak] = true
	if sim._human_controls(def) and sim.ui_reactions:
		sim.pending_peek = {"side": def, "stage": "academy", "cid": lv_cid,
			"is_spell": lv_spell, "bf": bf, "atk": atk,
			"control_before": int(sim.control[bf]), "key": ak,
			"duel_done": duel_done}
		sim.log_line("  「拉文布鲁姆学院」：展示「%s」→ 等待确认" % [
			sim.card_name(lv_cid)], "sys")
		sim.changed.emit()
		return true
	# AI 防守时也把展示牌公开给人类：展示是双方可见的信息，
	# 旧实现只写战报，玩家看不到对手翻出了哪张（2026-11-21 反馈）。
	if sim.ui_reactions and not sim._human_controls(def):
		sim.fx_push("reveal_card", {"side": def, "cid": lv_cid,
			"is_spell": lv_spell, "src": "拉文布鲁姆学院", "bf": bf})
	sim._academy_apply(def, lv_cid, lv_spell)
	return false




static func confirm_academy_reveal(sim: Variant, s: int = -1) -> bool:
	if sim.pending_peek.is_empty() or String(sim.pending_peek.get("stage", "")) != "academy":
		return false
	if s >= 0 and int(sim.pending_peek.get("side", -1)) != s:
		return false
	var pk: Variant = sim.pending_peek
	sim.pending_peek = {}
	sim._academy_apply(int(pk.get("side", 0)), String(pk.get("cid", "")),
		bool(pk.get("is_spell", false)))
	var bf = int(pk.get("bf", -1))
	var atk = int(pk.get("atk", -1))
	var before = int(pk.get("control_before", -1))
	# 学院展示属于战斗开始触发：若这场战斗的法术对决还没打，确认后先开对决，
	# 不能直接结算伤害（维护者 2026-11-27 点名学院）。
	var duel_done = bool(pk.get("duel_done", true))
	if bf >= 0 and atk >= 0 and sim.winner == -1:
		sim.showdown(bf, atk, duel_done)
		# 对决算到确认后开启 → 伤害与征服分都等对决结束 / 伤害确认时补记。
		if not sim.pending_combat_showdown.is_empty() or not sim._resume_showdown.is_empty():
			return true
		# 学院弹窗把 showdown 推迟到确认之后：征服分在这里补记。
		# 计分方取实际控制方（守方守住并夺下战场也算征服）。
		if sim._defer_conquer_to_damage(before, -2):
			return true
		sim.recompute_control()
		var ctrl_ac: Variant = int(sim.control[bf])
		if ctrl_ac >= 0 and before != ctrl_ac:
			sim.try_score(ctrl_ac, bf, "conquer")
	return true




static func showdown(sim: Variant, bf: int, atk: int, skip_spell_duel: bool = false) -> void:
	sim.BATTLE_COMBAT.showdown(sim, bf, atk, skip_spell_duel)




static func _damage_choice_info(sim: Variant, ctx: Dictionary, hs: int) -> Dictionary:
	var atk = int(ctx["atk"])
	var def = int(ctx["def"])
	if atk != hs and def != hs:
		return {}
	var is_atk = atk == hs
	var my_units: Array = ctx["A"] if is_atk else ctx["D"]
	var targets: Array = ctx["D"] if is_atk else ctx["A"]
	var dmg = int(ctx["ap"]) if is_atk else int(ctx["dp"])
	if dmg <= 0 or my_units.is_empty() or targets.is_empty():
		return {}
	var total_hp = 0
	var can_kill = false
	# 帝国谕令生效时，任何正伤害都会触发摧毁 → 需要的「伤害」是 1 而不是战力。
	# 否则 1 点伤害对一群大单位会被误判成「没有击杀可能」，直接按默认序自动分配。
	var decree: Variant = sim.damage_destroys_turn == sim.turn
	for t in targets:
		if bool((t as Dictionary).get("immune", false)):
			continue
		var need_t = 1 if decree \
			else maxi(0, sim._eff_might(t) - int((t as Dictionary).get("damage", 0)))
		total_hp += need_t
		if need_t <= dmg:
			can_kill = true
	if not (total_hp > dmg and targets.size() > 1 and can_kill):
		return {}
	var tids: Array = []
	for t in targets:
		tids.append(int((t as Dictionary)["uid"]))
	return {"side": hs, "total": dmg, "targets": tids}




static func _open_next_damage_pending(sim: Variant, ctx: Dictionary) -> void:
	var ask: Array = ctx.get("ask", [])
	while not ask.is_empty():
		var info: Dictionary = ask.pop_front() as Dictionary
		var tids: Array = info.get("targets", [])
		# confirm_only 预览即使本侧 0 伤害也要弹（让玩家看到「我方会被打死」）；
		# 真正要选顺序的分配没有伤害就没必要问。
		if tids.is_empty() or (int(info.get("total", 0)) <= 0 \
				and not bool(info.get("confirm_only", false))):
			continue
		sim.pending_damage = {"side": int(info["side"]), "total": int(info["total"]),
			"remaining": int(info["total"]), "order": [], "targets": tids,
			"ctx": ctx}
		# confirm_only 预览：没有分配选择、但本次战斗会摧毁单位。
		if bool(info.get("confirm_only", false)):
			sim.pending_damage["confirm_only"] = true
			sim.pending_damage["human_units"] = (info.get("human_units", []) as Array).duplicate()
			sim.pending_damage["enemy_dmg"] = int(info.get("enemy_dmg", 0))
			sim.log_line("%s：战斗结算预览 → 确认后按默认序分配伤害" % [
				sim.side_name(int(info["side"]))], "sys")
		else:
			sim.log_line("%s：请分配战斗伤害（%d 点）→ 点单位决定先打谁" % [
				sim.side_name(int(info["side"])), int(info["total"])], "sys")
		sim.changed.emit()
		return
	sim.pending_damage = {}
	sim._finish_showdown(ctx, [])




static func _damage_confirm_info(sim: Variant, ctx: Dictionary, hs: int) -> Dictionary:
	var atk = int(ctx["atk"])
	var def = int(ctx["def"])
	if atk != hs and def != hs:
		return {}
	var is_atk = atk == hs
	var my_units: Array = ctx["A"] if is_atk else ctx["D"]
	var targets: Array = ctx["D"] if is_atk else ctx["A"]
	var dmg = int(ctx["ap"]) if is_atk else int(ctx["dp"])
	var enemy_dmg = int(ctx["dp"]) if is_atk else int(ctx["ap"])
	if my_units.is_empty() and targets.is_empty():
		return {}
	if not sim._combat_has_kill_risk(my_units, targets, dmg, enemy_dmg):
		return {}
	var tids: Array = []
	for t in targets:
		tids.append(int((t as Dictionary)["uid"]))
	var my_ids: Array = []
	for u in my_units:
		my_ids.append(int((u as Dictionary)["uid"]))
	return {"side": hs, "total": dmg, "targets": tids, "confirm_only": true,
		"human_units": my_ids, "enemy_dmg": enemy_dmg}




static func _begin_damage_assignment(sim: Variant, ctx: Dictionary) -> bool:
	# 策略侧：把有选择空间的伤害分配挂起（0/1 两侧都可，按顺序问）。
	var policy_ask: Array = []
	for sd in [0, 1]:
		if sim._policy_controls(sd):
			var info_p: Dictionary = sim._damage_choice_info(ctx, sd)
			if not info_p.is_empty():
				policy_ask.append(info_p)
	if not policy_ask.is_empty():
		ctx["orders"] = {}
		ctx["ask"] = policy_ask
		sim._open_next_damage_pending(ctx)
		return true
	# 无头自对弈（ai_both_sides）没有人可交互 → 必须自动分配，不能挂起。
	if not sim.damage_assign_ui or not sim.ui_reactions or sim.ai_both_sides:
		return false
	if sim.mode == "hotseat" and not sim.damage_assign_hotseat:
		return false
	if sim.mode != "AI" and sim.mode != "hotseat":
		return false
	# 人类侧的分配：AI 模式只有 side 0；热座/联机房主的两侧都是真人。
	# 两侧都可能有「多目标可杀」的分配选择 → 用同一个 ask 队列按 side 0→1 依次问。
	var ask_ui: Array = []
	for sd in [0, 1]:
		if not sim._human_controls(sd):
			continue
		var info: Dictionary = sim._damage_choice_info(ctx, sd)
		if info.is_empty() and sd == 0:
			# 没有选择空间时只给 side 0 一次结算预览，避免两侧重复弹同一场战斗。
			info = sim._damage_confirm_info(ctx, sd)
		if not info.is_empty():
			ask_ui.append(info)
	if ask_ui.is_empty():
		return false
	ctx["orders"] = {}
	ctx["ask"] = ask_ui
	sim._open_next_damage_pending(ctx)
	return true




static func _defer_conquer_to_damage(sim: Variant, score_before: int, score_side: int) -> bool:
	if sim.pending_damage.is_empty():
		return false
	var ctx: Dictionary = sim.pending_damage.get("ctx", {})
	ctx["score_before"] = score_before
	ctx["score_side"] = score_side
	sim.pending_damage["ctx"] = ctx
	return true




static func _combat_has_kill_risk(sim: Variant, my_units: Array, targets: Array,
		my_dmg: int, enemy_dmg: int) -> bool:
	# 帝国谕令：任何正伤害都会摧毁 → 只要有伤害就算有击杀风险。
	var decree: Variant = sim.damage_destroys_turn == sim.turn
	if enemy_dmg > 0:
		for u in my_units:
			if bool((u as Dictionary).get("immune", false)):
				continue
			var need_u = 1 if decree else maxi(0, int((u as Dictionary).get("eff_might",
				sim._eff_might(u))) - int((u as Dictionary).get("damage", 0)))
			if enemy_dmg >= need_u:
				return true
	if my_dmg > 0:
		for t in targets:
			if bool((t as Dictionary).get("immune", false)):
				continue
			var need_t = 1 if decree else maxi(0, int((t as Dictionary).get("eff_might",
				sim._eff_might(t))) - int((t as Dictionary).get("damage", 0)))
			if my_dmg >= need_t:
				return true
	return false




static func _damage_target_units(sim: Variant) -> Array:
	if sim.pending_damage.is_empty():
		return []
	var ctx: Dictionary = sim.pending_damage.get("ctx", {})
	var atk = int(ctx.get("atk", -1))
	var side: Variant = int(sim.pending_damage.get("side", -1))
	return ctx.get("D", []) if atk == side else ctx.get("A", [])




static func _is_backline_unit(sim: Variant, u: Dictionary) -> bool:
	return bool(sim.eff_of(String(u["cid"])).get("soraka_redirect", false)) \
		or bool(sim.eff_of(String(u["cid"])).get("backline", false))




static func _attack_stun_offer(sim: Variant, s: int, u: Dictionary, bf: int, from_move: bool = false) -> void:
	if u.is_empty() or bf < 0:
		return
	var cname: Variant = sim.card_name(String(u.get("cid", "")))
	var foes: Variant = sim.units_in_bf(1 - s, bf)
	if foes.is_empty():
		return
	if (sim._human_controls(s) or sim._policy_controls(s)) and sim.pending_target.is_empty():
		# [法盾] 目标要先付符能；选择窗暂不接管这笔支付，先只列无需付费的
		# 目标，避免点选后白嫖 [法盾]。全是带盾敌人时退回下面的自动路径
		#（shield_gate 会正常付盾）。
		var cands: Array = []
		for f in foes:
			if sim.spell_shield_cost(f) <= 0:
				cands.append(int(f["uid"]))
		if not cands.is_empty():
			sim.pending_target = {"side": s, "kind": "stun_s", "src_uid": int(u.get("uid", -1)),
				"cid": String(u.get("cid", "")), "only_bf": bf,
				"shield_gate": true, "allowed_uids": cands,
				"title": "%s：选择要眩晕的敌方单位" % cname}
			if from_move:
				# 移动进攻的选目标窗结算后要补上被挂起的 showdown。
				sim.pending_target["resume_attack"] = true
			sim.log_line("  「%s」进攻：选择此处一名敌方单位 [眩晕]" % cname, "sys")
			sim.changed.emit()
			return
	foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
	var t: Dictionary = foes[0]
	if not sim.shield_gate(s, t):
		return
	t["stunned"] = true
	sim.log_line("  「%s」进攻：眩晕「%s」" % [cname, sim.unit_name(t)], "bad")
	sim.legend_trigger("stun_enemy", s, {"uid": int(t["uid"])})
	sim._vex_on_enemy_stunned(s, t)




static func _attack_pay_stun_offer(sim: Variant, s: int, u: Dictionary, bf: int, n: int) -> void:
	if u.is_empty() or bf < 0 or n <= 0:
		return
	var foes: Variant = sim.units_in_bf(1 - s, bf)
	if foes.is_empty():
		return
	if (sim._human_controls(s) or sim._policy_controls(s)):
		sim.pending_target = {"side": s, "kind": "attack_pay_stun_choice",
			"src_uid": int(u.get("uid", -1)), "cid": String(u.get("cid", "")),
			"bf": bf, "n": n, "resume_attack": true,
			"options": ["支付 [%d] 眩晕此处一名敌方单位" % n, "不支付"],
			"title": "是否支付 [%d] 眩晕此处一名敌方单位？" % n}
		sim.log_line("  「%s」进攻：是否支付 [%d] 眩晕此处一名敌方单位？" % [
			sim.card_name(String(u.get("cid", ""))), n], "sys")
		sim.changed.emit()
		return
	if sim.available_energy(s) >= n:
		sim._pay_single(s, {"energy": n})
		sim.sync_rune_counters(s)
		sim._attack_stun_offer(s, u, bf, true)




static func _fire_played_attack_stun(sim: Variant, s: int, uid: int, bf: int) -> void:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty() or bf < 0:
		return
	if not bool(sim.eff_of(String(u["cid"])).get("on_attack_stun_enemy", false)):
		return
	sim._attack_stun_offer(s, u, bf)




static func _vex_on_enemy_stunned(sim: Variant, s: int, target: Dictionary) -> void:
	var vb: Variant = sim.bf_of(int(target.get("col", -1)), int(target.get("row", -1)))
	if vb < 0:
		return
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if not bool(sim.eff_of(String(u.get("cid", ""))).get("on_stun_enemy_move_self", false)):
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) == vb:
			continue
		sim._effect_move_to(u, "bf%d" % vb)
		sim.log_line("  「%s」：你眩晕了「%s」→ 移动到该战场 %s" % [
			sim.card_name(String(u["cid"])), sim.card_name(String(target["cid"])),
			sim.bf_label(vb)], "good")




static func _bulwark_ignored_at(sim: Variant, side: int, bf: int) -> bool:
	if bf < 0:
		return false
	for u in sim.units_in_bf(1 - side, bf):
		if bool(sim.eff_of(String(u.get("cid", ""))).get("ignore_bulwark_here", false)):
			return true
	return false




static func _is_bulwark_unit(sim: Variant, u: Dictionary) -> bool:
	if bool(sim.eff_of(String(u["cid"])).get("bulwark", false)) \
			or bool(u.get("bulwark_turn", false)) or sim._bf_grants_bulwark(u):
		return true
	# 莉莉娅：「你的指示物单位获得 [壁垒]」。
	if bool(u.get("is_token", false)):
		for a_b in sim.units:
			if int(a_b["side"]) == int(u["side"]) \
					and bool(sim.eff_of(String(a_b.get("cid", ""))).get("aura_token_bulwark", false)):
				return true
	# 装备授予的 [壁垒]（多兰之盾 / 守护者之盾）
	for gg_b in sim._plan_gear_of(int(u.get("uid", -1))):
		if bool(sim.gear_eff_of(gg_b).get("equipped_bulwark", false)):
			return true
	return false




static func _damage_kill_value(sim: Variant, u: Dictionary) -> float:
	var cid = String(u.get("cid", ""))
	var eff: Dictionary = sim.eff_of(cid)
	var v: Variant = float(sim._eff_might(u))
	if not eff.is_empty():
		v += 2.5
	for k in ["on_play", "deathknell", "aura", "hooks", "active", "trigger",
			"start_phase", "end_phase", "conquer", "hold", "on_self_destroy_draw",
			"empower_max", "spell_shield", "spell_shield_n", "vanguard", "echo",
			"wander"]:
		if eff.has(k):
			v += 1.0
	var kw: Dictionary = sim.kw_of(u)
	for k in ["assault", "ambush", "haste", "quick", "unstoppable"]:
		if kw.has(k):
			v += 0.5
	v += float(sim.disarm_value(u)) * 0.5
	var c: Dictionary = sim.cards.get(cid, {})
	var pv: Variant = c.get("power", null)
	if pv != null and str(pv) != "":
		v += minf(2.0, float(int(pv)) * 0.25)
	return v




static func _damage_order_ok(sim: Variant, uid: int, order: Array) -> bool:
	var cand: Variant = sim.unit_by_id(uid)
	if cand.is_empty():
		return false
	var all_t: Variant = sim._damage_target_units()
	for o in order:
		if int(o) == uid:
			return true
	if sim._is_backline_unit(cand):
		for t in all_t:
			var tu = t as Dictionary
			if int(tu["uid"]) == uid or bool(tu.get("immune", false)):
				continue
			if not sim._is_backline_unit(tu) and not order.has(int(tu["uid"])):
				sim.log_line("  [后排]「%s」必须等其他单位先承担伤害" % [
					sim.card_name(String(cand["cid"]))], "sys")
				return false
		return true
	if not sim._is_bulwark_unit(cand) \
			and not sim._bulwark_ignored_at(int(cand["side"]),
				sim.bf_of(int(cand["col"]), int(cand["row"]))):
		for t in all_t:
			var tu2 = t as Dictionary
			if int(tu2["uid"]) == uid or bool(tu2.get("immune", false)):
				continue
			if sim._is_bulwark_unit(tu2) and not order.has(int(tu2["uid"])):
				sim.log_line("  [壁垒]「%s」必须先承担伤害" % [
					sim.card_name(String(tu2["cid"]))], "sys")
				return false
	return true




static func _default_damage_order(sim: Variant, targets: Array, budget: int = -1) -> Array:
	var arr = targets.duplicate()
	var need_of = func(u: Dictionary) -> int:
		return maxi(0, int(u.get("eff_might", sim._eff_might(u))) - int(u.get("damage", 0)))
	arr.sort_custom(func(a, b):
		var al: Variant = sim._is_backline_unit(a)
		var bl: Variant = sim._is_backline_unit(b)
		if al != bl:
			return bl
		var a_bf: Variant = sim.bf_of(int((a as Dictionary).get("col", -1)),
			int((a as Dictionary).get("row", -1)))
		var b_bf: Variant = sim.bf_of(int((b as Dictionary).get("col", -1)),
			int((b as Dictionary).get("row", -1)))
		var ab: Variant = sim._is_bulwark_unit(a) \
			and not sim._bulwark_ignored_at(int((a as Dictionary)["side"]), a_bf)
		var bb: Variant = sim._is_bulwark_unit(b) \
			and not sim._bulwark_ignored_at(int((b as Dictionary)["side"]), b_bf)
		if ab != bb:
			return ab
		var an = int(need_of.call(a))
		var bn = int(need_of.call(b))
		if budget >= 0:
			var ak = an <= budget
			var bk = bn <= budget
			if ak != bk:
				return ak
		if an != bn:
			return an < bn
		return sim._damage_kill_value(a) > sim._damage_kill_value(b))
	var out: Array = []
	for t in arr:
		out.append(int((t as Dictionary)["uid"]))
	return out




static func _pause_showdown_for_replacement(sim: Variant, ctx: Dictionary, ap: int, dp: int,
		order_atk: Array, order_def: Array, branch: String) -> void:
	sim.BATTLE_COMBAT._pause_showdown_for_replacement(sim, ctx, ap, dp,
		order_atk, order_def, branch)




static func _combat_replacement_resume_blocked(sim: Variant) -> bool:
	return sim.BATTLE_COMBAT._combat_replacement_resume_blocked(sim)




static func _resume_combat_after_morde(sim: Variant) -> void:
	sim.BATTLE_COMBAT._resume_combat_after_morde(sim)




static func choose_damage_target(sim: Variant, s: int, uid: int) -> bool:
	if sim.pending_damage.is_empty() or int(sim.pending_damage.get("side", -1)) != s:
		return false
	if not (sim.pending_damage.get("targets", []) as Array).has(uid):
		return false
	var order: Array = (sim.pending_damage.get("order", []) as Array).duplicate()
	if order.has(uid):
		order.erase(uid)
	else:
		if not sim._damage_order_ok(uid, order):
			sim.changed.emit()
			return false
		order.append(uid)
	sim.pending_damage["order"] = order
	sim.changed.emit()
	return true




static func auto_damage_assign(sim: Variant, s: int) -> bool:
	if sim.pending_damage.is_empty() or int(sim.pending_damage.get("side", -1)) != s:
		return false
	var ctx_a: Dictionary = sim.pending_damage.get("ctx", {})
	var budget_a = int(ctx_a.get("ap", 0)) \
		if s == int(ctx_a.get("atk", -1)) else int(ctx_a.get("dp", 0))
	sim.pending_damage["order"] = sim._default_damage_order(sim._damage_target_units(), budget_a)
	sim.changed.emit()
	return true




static func confirm_damage_assign(sim: Variant, s: int) -> bool:
	if sim.pending_damage.is_empty() or int(sim.pending_damage.get("side", -1)) != s:
		return false
	var pd: Variant = sim.pending_damage
	sim.pending_damage = {}
	var order: Array = (pd.get("order", []) as Array).duplicate()
	var ctx: Dictionary = pd.get("ctx", {})
	var atk = int(ctx.get("atk", -1))
	var targets: Array = ctx.get("D", []) if atk == s else ctx.get("A", [])
	if order.is_empty():
		var budget_c = int(ctx.get("ap", 0)) \
			if s == int(ctx.get("atk", -1)) else int(ctx.get("dp", 0))
		order = sim._default_damage_order(targets, budget_c)
	# 策略侧两段分配：先记下本侧顺序，再问下一侧；两侧都选完才结算。
	if ctx.has("ask"):
		if not ctx.has("orders"):
			ctx["orders"] = {}
		ctx["orders"][s] = order
		sim._open_next_damage_pending(ctx)
		return true
	sim._finish_showdown(ctx, order)
	sim.changed.emit()
	return true




static func _replacement_order_gate(sim: Variant, ctx: Dictionary, human_order: Array) -> bool:
	return sim.BATTLE_COMBAT._replacement_order_gate(sim, ctx, human_order)




static func _record_replacement_order(sim: Variant, uid: int, shield_first: bool) -> void:
	sim.BATTLE_COMBAT._record_replacement_order(sim, uid, shield_first)




static func _resume_combat_after_replacement(sim: Variant) -> void:
	sim.BATTLE_COMBAT._resume_combat_after_replacement(sim)




static func _finish_showdown(sim: Variant, ctx: Dictionary, human_order: Array = []) -> void:
	sim.BATTLE_COMBAT._finish_showdown(sim, ctx, human_order)


