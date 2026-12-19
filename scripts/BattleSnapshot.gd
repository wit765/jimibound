extends RefCounted
## 快照共享层（从 BattleSim 拆分）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。

# ---------- 复盘快照（战报回放） ----------
## 战报不只保存文案：每个「稳定决策点」把整局状态深拷贝一份，回放时还原即可
## 逐帧重建棋盘/手牌/符文/装备/比分，不依赖重跑效果或骰子。
## 交互用临时字段（待决、链、队列、RNG 对象、日志）不进快照：
## 它们要么在每个动作结束时自然为空，要么由回放端自己维护。
const SNAPSHOT_EXCLUDE := {
	"rng": true, "lines": true, "battle_log": true, "fx_queue": true, "fx_journal": true,
	"unknown_ops": true,
	"_bundle": true,
	"_eff_cache": true, "_spell_cache": true, "_allkw_cache": true,
	"_timing_flags_cache": true, "_react_unit_cache": true,
	"pending_spell": true, "pending_discard": true, "pending_counter": true,
	"pending_combat_showdown": true, "pending_damage": true, "pending_target": true, "pending_peek": true,
	"pending_alt_play": true, "pending_extra_cost": true,
	"pending_haste_choice": true, "pending_echo_repeat": true,
	"pending_blade_ready": true, "pending_wrist_choice": true, "pending_zhonya_choice": true,
	"pending_morde_choice": true, "pending_replacement_chain": true,
	"pending_offhand_haste": true,
	"pending_legend_t": true, "legend_t_target": true,
	"manual_recycle": true, "manual_recycle_cid": true,
	"manual_tap": true, "manual_tap_cid": true,
	"manual_coin": true, "manual_coin_cid": true,
	"pending_trash_replay": true, "pending_replay_req": true, "pending_repeat_exec": true,
	"pending_attack": true, "pending_death_triggers": true,
	"pending_trigger_placement": true, "pending_start_resume": true,
	"pending_start_stage": true,
	"spell_chain": true, "deferred_trigger_items": true, "pick_chain": true,
	"preplay_choice": true, "preplay_decided": true, "preplay_discount": true,
	"echo_repeat": true, "trash_replay_queue": true, "trash_replay_declined": true,
	"trash_replay_depth": true, "extra_cost_decision": true,
	"extra_cost_declined_cid": true, "last_play_extra": true, "last_showoff": true,
	"_pending_spell_cast": true, "_pending_mirror": true,
	"_dispatch_swap_target": true, "_dispatch_swap_uid": true,
	"_dispatch_swap_declined": true, "_prechain_target": true, "_prechain_kind": true,
	"_prechain_extra": true, "_prechain_consumed": true, "_react_extra_decision": true,
	"_combat_duel_asked_defender": true, "_combat_active": true,
	"_combat_second_pass": true,
	"_resume_showdown": true, "_combat_serial": true, "_combat_serial_key": true,
	"_pending_battle_busy": true,
	"_chain_busy": true, "_cleanup_depth": true, "_cleanup_tie_logged_turn": true,
	# FAQ 59：FEPR 阶段与延后清理是瞬态执行状态，稳定决策点恒为 IDLE/0；
	# 回放从干净状态重建，不写入快照（避免把「半步骤」状态带进回放）。
	"fepr_stage": true, "fepr_depth": true,
	"cleanup_pending": true, "cleanup_pending_reason": true,
	"_legend_busy": true, "spell_echo_this_cast": true, "spell_echo_suppress": true,
	"_death_batch_depth": true, "_death_batch_dying": true,
	# 规则 373.2：批次内已用替换集合是瞬态执行状态；链项自己带着引用，回放不写入。
	"_death_batch_seq": true, "_death_batch_used": true,
	"_death_batch_scope": true, "_death_batch_used_stack": true,
	# 静态配置：回放端用同一份 bundle 重建，不需要逐帧存整张卡池。
	"cards": true, "names": true, "meta": true, "legend": true, "hero": true,
	"hero_side": true,
	"legend_effect": true, "legend_name_side": true, "legend_effect_side": true,
	"deck_template": true, "rune_deck_template": true, "domain_identity": true,
	"domain_palette": true, "bf_cards": true, "bf_names": true,
	# 自选卡组/符文/备牌也是开局静态配置：回放重建时由 setup 带入。
	# 旧战报快照里这些字段是空数组，若回灌会把手上的卡组清空。
	"custom_player_deck": true, "custom_opp_deck": true,
	"custom_player_runes": true, "custom_opp_runes": true,
	"custom_player_sideboard": true, "custom_opp_sideboard": true,
}

## 联机快照额外携带的「瞬态/待决」状态。
##
## SNAPSHOT_EXCLUDE 剔除这些是为了**战报回放**：回放要干净地重建稳定决策点，
## 不能带着上一帧的待决窗口。但联机客机不同——它只是个显示壳，必须原样看到
## 房主此刻正卡在哪个响应窗/对决/弃牌/选目标，否则一断线重连就只剩棋盘，
## 双方互相等对方「该你了」，对局直接死锁。
## 所以联机推送走 capture_snapshot(true) / restore_snapshot(st, true)。
const NET_LIVE_KEYS := {
	# 日志与表现：客机本地不结算，战报只能由房主带过来（lines 上限 240 条，很小）。
	"lines": true,
	# 待决窗口
	"pending_spell": true, "pending_discard": true, "pending_counter": true,
	"pending_combat_showdown": true, "pending_damage": true, "pending_target": true,
	"pending_peek": true, "pending_alt_play": true, "pending_extra_cost": true,
	"pending_haste_choice": true,
	"pending_echo_repeat": true, "pending_blade_ready": true,
	"pending_wrist_choice": true, "pending_zhonya_choice": true,
	"pending_morde_choice": true, "pending_replacement_chain": true,
	"pending_offhand_haste": true,
	"pending_legend_t": true, "legend_t_target": true,
	"pending_trash_replay": true, "pending_replay_req": true, "pending_repeat_exec": true,
	"pending_attack": true, "pending_death_triggers": true,
	"pending_trigger_placement": true, "pending_start_resume": true,
	"pending_start_stage": true,
	# 结算链与前置选择
	"spell_chain": true, "deferred_trigger_items": true, "pick_chain": true,
	"preplay_choice": true, "preplay_decided": true, "preplay_discount": true,
	"echo_repeat": true, "trash_replay_queue": true, "trash_replay_declined": true,
	"trash_replay_depth": true, "extra_cost_decision": true,
	"extra_cost_declined_cid": true, "last_play_extra": true, "last_showoff": true,
	"_pending_spell_cast": true, "_pending_mirror": true,
	"_dispatch_swap_target": true, "_dispatch_swap_uid": true,
	"_dispatch_swap_declined": true, "_prechain_target": true, "_prechain_kind": true,
	"_prechain_extra": true, "_prechain_consumed": true, "_react_extra_decision": true,
	"_combat_duel_asked_defender": true, "_combat_active": true,
	"_combat_second_pass": true,
	"_resume_showdown": true, "_combat_serial": true, "_combat_serial_key": true,
	"_pending_battle_busy": true,
	"_chain_busy": true, "_cleanup_depth": true, "_cleanup_tie_logged_turn": true,
	"_legend_busy": true, "spell_echo_this_cast": true, "spell_echo_suppress": true,
	"_death_batch_depth": true,
	# 手动动作待决（回收/横置/铸币）
	"manual_recycle": true, "manual_recycle_cid": true,
	"manual_tap": true, "manual_tap_cid": true,
	"manual_coin": true, "manual_coin_cid": true,
	# 多步回收/光明未来的中间态
	"gear_recycle_prepaid": true, "promise_future": true,
}

## 深拷贝快照状态。单位/装备上的 `card` 是整张卡数据，会被替换成 cid 引用，
## 还原时再从 `cards` 补回来，避免每帧快照塞进 1500 张卡。
## include_live = true 时连瞬态/待决一起打包（联机推送用，见 NET_LIVE_KEYS）。
static func capture_snapshot_impl(sim: Variant, include_live: bool = false) -> Dictionary:
	var st: Dictionary = {}
	for p in sim.get_property_list():
		var usage := int(p.get("usage", 0))
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var nm := String(p.get("name", ""))
		if nm == "":
			continue
		if SNAPSHOT_EXCLUDE.has(nm) and not (include_live and NET_LIVE_KEYS.has(nm)):
			continue
		var v: Variant = sim.get(nm)
		var t := typeof(v)
		if t == TYPE_OBJECT or t == TYPE_CALLABLE or t == TYPE_SIGNAL or t == TYPE_RID:
			continue
		if nm == "units" or nm == "gear" or nm == "deployed":
			st[nm] = _strip_card_refs(v)
		elif t == TYPE_ARRAY or t == TYPE_DICTIONARY:
			st[nm] = v.duplicate(true)
		else:
			st[nm] = v
	return st


static func _strip_card_refs(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d: Dictionary = (v as Dictionary).duplicate(true)
			# 指示物（cid 为空 / is_token）的卡面是运行时生成的（战力/名字），
			# 不在 cards 里，必须原样保留；普通单位/装备才用 cid 引用替换整张卡。
			if not bool(d.get("is_token", false)) and String(d.get("cid", "")) != "":
				d.erase("card")
			for k in d.keys():
				d[k] = _strip_card_refs(d[k])
			return d
		TYPE_ARRAY:
			var a: Array = []
			for x in v:
				a.append(_strip_card_refs(x))
			return a
		_:
			return v


## JSON 往返会把所有数字读成 float：快照还原前把整数值收回 int。
static func _normalize_numbers(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			var f := float(v)
			return int(round(f)) if is_equal_approx(f, round(f)) else f
		TYPE_ARRAY:
			var a: Array = []
			for x in v:
				a.append(_normalize_numbers(x))
			return a
		TYPE_DICTIONARY:
			var d: Dictionary = {}
			for k in (v as Dictionary).keys():
				d[k] = _normalize_numbers((v as Dictionary)[k])
			return d
		_:
			return v


## 回放：把快照状态套回一个同配置的 sim。所有 `card` 引用按 cid 重新接上。
## keep_live = true 时保留快照里的瞬态/待决（联机客机用，见 NET_LIVE_KEYS）：
## 否则 clear_transient_for_replay_impl() 会把响应窗/对决/待决全部抹掉。
static func restore_snapshot_impl(sim: Variant, st: Dictionary, keep_live: bool = false) -> void:
	var valid := {}
	for p in sim.get_property_list():
		if int(p.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			valid[String(p.get("name", ""))] = true
	clear_transient_for_replay_impl(sim)
	for k in st.keys():
		var nm := String(k)
		if not valid.has(nm):
			continue
		if SNAPSHOT_EXCLUDE.has(nm) and not (keep_live and NET_LIVE_KEYS.has(nm)):
			continue
		sim.set(nm, _normalize_numbers(st[k]))
	_rehydrate_card_refs_impl(sim)
	sim.changed.emit()


static func clear_transient_for_replay_impl(sim: Variant) -> void:
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.promise_future = {}
	sim.gear_recycle_prepaid = {}
	sim.pending_discard = {}
	sim.pending_alt_play = {}
	sim.pending_extra_cost = {}
	sim.pending_haste_choice = {}
	sim.pending_echo_repeat = {}
	sim.pending_blade_ready = {}
	sim.pending_wrist_choice = []
	sim.pending_morde_choice = []
	sim.pending_weaponmaster = []
	sim.pending_offhand_haste = []
	sim.pending_zhonya_choice = {}
	sim.pending_replacement_chain = []
	sim._death_batch_seq = 0
	sim._death_batch_used = {}
	sim._death_batch_scope = 0
	sim._death_batch_used_stack = []
	sim.pending_trash_replay = {}
	sim.pending_repeat_exec = {}
	sim.pending_attack = {}
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_damage = {}
	sim._resume_showdown = {}
	sim._combat_serial = 0
	sim._combat_serial_key = ""
	sim.pending_spell = {}
	sim.pending_replay_req = {}
	sim.pending_start_resume = -1
	sim.pending_start_stage = -1
	sim.pick_chain = {}
	sim.manual_recycle = [[], []]
	sim.manual_recycle_cid = ["", ""]
	sim.manual_tap = [[], []]
	sim.manual_tap_cid = ["", ""]
	sim.manual_coin = [0, 0]
	sim.manual_coin_cid = ["", ""]
	sim.preplay_choice = {}
	sim.preplay_decided = [false, false]
	sim.preplay_discount = [0, 0]
	sim.pending_siren_play = {}
	sim.siren_discount = [0, 0]
	sim.siren_skip = [false, false]
	sim.pending_ambush_cost = {}
	sim.pending_legend_t = {}
	sim.legend_t_target = [-1, -1]
	sim.preplay_tag_destroy_uid = [-1, -1]
	sim.preplay_tag_destroy_decided = [false, false]
	sim._react_extra_decision = {}
	sim.echo_repeat = {}
	sim.extra_cost_decision = {}
	sim.extra_cost_declined_cid = ""
	sim.spell_chain = []
	sim.deferred_trigger_items = []
	sim.pending_death_triggers = []
	sim.pending_trigger_placement = []
	sim._aph_choice_queue = []
	sim.trash_replay_queue = []
	sim.trash_replay_declined = []
	sim._chain_busy = false
	sim._legend_busy = false
	# FAQ 59：回放从稳定点重建，FEPR 阶段与延后清理不跨快照保留。
	sim.fepr_stage = sim.FeprStage.IDLE
	sim.fepr_depth = 0
	sim.cleanup_pending = false
	sim.cleanup_pending_reason = 0
	sim.priority_side = -1
	sim.focus_side = -1
	sim.pass_count = 0
	sim.duel_active = false
	sim.fx_queue = []
	sim.lines = []


static func _rehydrate_card_refs_impl(sim: Variant) -> void:
	for u in sim.units:
		if u is Dictionary:
			var ud := u as Dictionary
			if not ud.has("card") or (ud["card"] as Dictionary).is_empty():
				ud["card"] = sim.cards.get(String(ud.get("cid", "")), {})
	for grp in sim.gear:
		for g in (grp as Array):
			if g is Dictionary:
				var gd := g as Dictionary
				if not gd.has("card") or (gd["card"] as Dictionary).is_empty():
					gd["card"] = sim.cards.get(String(gd.get("cid", "")), {})
	for grp in sim.deployed:
		for g in (grp as Array):
			if g is Dictionary:
				var gd2 := g as Dictionary
				if not gd2.has("card") or (gd2["card"] as Dictionary).is_empty():
					gd2["card"] = sim.cards.get(String(gd2.get("cid", "")), {})


## 状态指纹：只用于「这一帧有没有新东西可存」，不做精确校验。
## 绝大多数状态变化都会写一行战报，所以日志长度是主信号，其余是兜底。
static func snapshot_signature_impl(sim: Variant) -> String:
	var parts: Array = [sim.turn, sim.side, sim.phase, sim.winner, sim.battle_log.size(),
		str(sim.control), str(sim.scored), str(sim.legend_ready), str(sim.anvil_entries),
		str(sim.ambush), str(sim.ambush_loc), str(sim.scored),
		str(sim.known_hand), str(sim.view_foe_facedown_turn)]
	for u in sim.units:
		parts.append("%d|%s|%d|%s|%s|%d|%d|%d|%d" % [
			int(u.get("uid", -1)), String(u.get("cid", "")), int(u.get("side", -1)),
			sim.loc_of(u), str(bool(u.get("exhausted", false))),
			int(u.get("damage", 0)), int(u.get("buff_s", 0)),
			int(u.get("gain", 0)), int(u.get("empowered", 0))])
	for s in [0, 1]:
		var p: Dictionary = sim.ps[s] if s < sim.ps.size() else {}
		parts.append("%d|%d|%d|%d|%d|%s|%s" % [
			int(p.get("score", 0)), (p.get("hand", []) as Array).size(),
			(p.get("deck", []) as Array).size(), (p.get("trash", []) as Array).size(),
			(p.get("rune_field", []) as Array).size(),
			str(p.get("hand", [])), str(p.get("rune_field", []))])
		for g in (sim.gear[s] as Array):
			parts.append("%d|%s|%d|%d" % [int(g.get("uid", -1)), String(g.get("cid", "")),
				int(g.get("host_uid", -1)), int(g.get("empowered", 0))])
		for g in (sim.deployed[s] if s < sim.deployed.size() else []):
			parts.append("D%d|%s" % [int(g.get("uid", -1)), String(g.get("cid", ""))])
	return str(parts).md5_text()