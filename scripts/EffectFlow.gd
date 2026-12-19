extends RefCounted
## 声明式效果流程解释器：把 EffectFlows.FLOWS 的步骤跑完。
## 人类侧通过 pending_target(kind=flow_pick) + option_actions 弹通用选项浮层；
## AI / 无头路径自动选「第一个合法项」，保证推演不阻塞。
##
## 官方 schema 的对应关系：
##   target / scope / filter  → select_unit / select_card / select_gear / select_tag
##   storeTargetAs            → 步骤字段同名（vars 里存 uid / cid / gear uid / tag）
##   required=false           → 追加 rejectLabel，跳过时执行 onUnselectedEffects
##   onSelectEffects          → action
##   choiceType: options      → choice
##   mode: permutation        → 由 BattleSim 的 permutation 浮层实现（不在本文件）

const Flows := preload("res://scripts/EffectFlows.gd")

## 这些流程照旧「总是挂浮层」：AI / 无头由 BattleSim._auto_resolve_pending
## 自动选第一项，人类由 UI 点选。保持迁移前的语义（钩子触发的选择一律可见）。
const ALWAYS_PENDING := [
	"qiyana_conquer", "adaptive_destroy_gear_gain", "shaman_gain_ready",
	"kill_list_declare_tag", "ivern_declare_animal_tag", "sfd011_attach_or_detach",
]


static func has_flow(flow_id: String) -> bool:
	return Flows.FLOWS.has(flow_id)


static func start(sim: Variant, actor: int, flow_id: String, ctx: Dictionary = {}) -> bool:
	var steps: Array = Flows.FLOWS.get(flow_id, [])
	if steps.is_empty():
		return false
	# 已有流程在等人类输入时不抢占（同一条结算里只会有一个流程在跑）。
	if not (sim.flow_state as Dictionary).is_empty():
		sim.log_line("  效果流程「%s」：上一条流程尚未结束 → 本次跳过" % flow_id, "sys")
		return false
	sim.flow_state = {"actor": actor, "id": flow_id, "steps": steps,
		"index": 0, "vars": {
			"self": int(ctx.get("uid", -1)),
			"cid": String(ctx.get("cid", "")),
		}}
	return _advance(sim)


static func _advance(sim: Variant) -> bool:
	var st: Dictionary = sim.flow_state
	if st.is_empty():
		return false
	while int(st["index"]) < (st["steps"] as Array).size():
		var step: Dictionary = (st["steps"] as Array)[int(st["index"])]
		match String(step.get("type", "")):
			"choice":
				_do_choice(sim, st, step)
			"select_unit":
				_do_select_unit(sim, st, step)
			"select_card":
				_do_select_card(sim, st, step)
			"select_gear":
				_do_select_gear(sim, st, step)
			"select_tag":
				_do_select_tag(sim, st, step)
			"action":
				_run_action(sim, step.get("action", {}) as Dictionary, st["vars"] as Dictionary)
				st["index"] = int(st["index"]) + 1
			_:
				st["index"] = int(st["index"]) + 1
		# 分支里弹了浮层 → 停在当前步等玩家；否则继续下一步。
		if not (sim.pending_target as Dictionary).is_empty():
			return true
	sim.flow_state = {}
	return true


static func _human(sim: Variant, actor: int) -> bool:
	return bool(sim.ui_reactions) and not bool(sim._ai_decides(actor))


## 步骤是否需要「挂浮层」：人类 + 交互模式，或该流程声明了 ALWAYS_PENDING。
static func _needs_prompt(sim: Variant, st: Dictionary, actor: int) -> bool:
	if String(st.get("id", "")) in ALWAYS_PENDING:
		return true
	return _human(sim, actor)


static func _show_pick(sim: Variant, st: Dictionary, step: Dictionary,
		labels: Array, acts: Array, pick_kind: String) -> void:
	var actor := int(st["actor"])
	var title: String = String(step.get("title", "选择一个选项"))
	var desc: String = String(step.get("description", ""))
	sim.pending_target = {"side": actor, "kind": "flow_pick",
		"title": title, "description": desc, "pick_kind": pick_kind,
		"options": labels, "option_actions": acts}


static func _run_empty(sim: Variant, st: Dictionary, step: Dictionary) -> void:
	for act_v in (step.get("emptyEffects", []) as Array):
		_run_action(sim, act_v as Dictionary, st["vars"] as Dictionary)


static func _append_skip(step: Dictionary, labels: Array, acts: Array) -> void:
	if bool(step.get("required", true)):
		return
	labels.append(String(step.get("rejectLabel", "不选择")))
	acts.append({"type": "flow_skip"})


## AI 选项条件（声明式，只覆盖流程里实际用到的几种）。
static func _ai_cond(sim: Variant, cond: String, vars: Dictionary) -> bool:
	match cond:
		"self_no_gain":
			var u1: Dictionary = sim.unit_by_id(int(vars.get("self", -1)))
			return not u1.is_empty() and int(u1.get("gain", 0)) <= 0
	return true


static func _do_choice(sim: Variant, st: Dictionary, step: Dictionary) -> void:
	var actor := int(st["actor"])
	var opts: Array = step.get("options", [])
	if opts.is_empty():
		st["index"] = int(st["index"]) + 1
		return
	var labels: Array = []
	for o in opts:
		labels.append(String((o as Dictionary).get("label", "选项")))
	if _needs_prompt(sim, st, actor):
		var acts: Array = []
		for i in range(opts.size()):
			acts.append({"type": "flow_choice", "index": i})
		_show_pick(sim, st, step, labels, acts, "text")
		return
	# AI：按顺序取第一个满足条件的选项。
	#   "ai": true          → 无条件优先（硬标记）
	#   "ai_if": "<条件>"   → 条件满足才选；不满足看下一项
	#   无标记              → 落选
	var pick := 0
	var picked := false
	for i in range(opts.size()):
		var o: Dictionary = opts[i]
		if bool(o.get("ai", false)):
			pick = i
			picked = true
			break
		var cond := String(o.get("ai_if", ""))
		if cond == "" or _ai_cond(sim, cond, st["vars"] as Dictionary):
			pick = i
			picked = true
			break
	if not picked:
		pick = 0
	_run_action(sim, (opts[pick] as Dictionary).get("action", {}) as Dictionary,
		st["vars"] as Dictionary)
	st["index"] = int(st["index"]) + 1


static func _do_select_unit(sim: Variant, st: Dictionary, step: Dictionary) -> void:
	var actor := int(st["actor"])
	var scope := String(step.get("scope", "any"))
	var bf_only := bool(step.get("bf_only", false))
	var max_might := int(step.get("max_might", 0))
	var cands: Array = sim._spell_targets(actor, bf_only, max_might, scope)
	if cands.is_empty():
		sim.log_line("  「%s」：没有合法单位目标 → 跳过此步" % String(step.get("id", "")), "sys")
		st["index"] = int(st["index"]) + 1
		_run_empty(sim, st, step)
		return
	var labels: Array = []
	var acts: Array = []
	for u_v in cands:
		var u: Dictionary = u_v
		var bf := int(sim.bf_of(int(u["col"]), int(u["row"])))
		labels.append("%s  [S]%d · %s" % [sim.card_name(String(u["cid"])),
			int(sim._eff_might(u)), "战场" if bf >= 0 else "基地"])
		acts.append({"type": "flow_pick_unit", "uid": int(u["uid"])})
	_append_skip(step, labels, acts)
	if _needs_prompt(sim, st, actor):
		_show_pick(sim, st, step, labels, acts, "unit")
		return
	# AI：敌方取战力最高，己方也取最高（增益类）
	var best: Dictionary = cands[0]
	for u_v2 in cands:
		if int(sim._eff_might(u_v2)) > int(sim._eff_might(best)):
			best = u_v2
	_pick_unit(sim, int(best["uid"]))
	return


static func _do_select_card(sim: Variant, st: Dictionary, step: Dictionary) -> void:
	var actor := int(st["actor"])
	var pool := String(step.get("pool", "hand"))
	var filter := String(step.get("filter", "any"))
	var pool_cards: Array = []
	if pool == "hand":
		pool_cards = sim.ps[actor]["hand"].duplicate()
	elif pool == "trash":
		pool_cards = sim.ps[actor]["trash"].duplicate()
	elif pool == "both_pools":
		for sd in range(2):
			pool_cards.append_array((sim.ps[sd]["deck"] as Array).duplicate())
			pool_cards.append_array((sim.ps[sd]["hand"] as Array).duplicate())
	var cids: Array = []
	for c_v in pool_cards:
		var cid := String(c_v)
		if cids.has(cid):
			continue
		if filter == "spell" and not sim.is_spell(cid):
			continue
		if filter == "unit" and not sim._is_unit_card(cid):
			continue
		cids.append(cid)
	if cids.is_empty():
		sim.log_line("  「%s」：没有合法卡牌 → 跳过此步" % String(step.get("id", "")), "sys")
		st["index"] = int(st["index"]) + 1
		_run_empty(sim, st, step)
		return
	var labels: Array = []
	var acts: Array = []
	for cid2 in cids:
		labels.append(sim.card_name(String(cid2)))
		acts.append({"type": "flow_pick_card", "cid": String(cid2)})
	_append_skip(step, labels, acts)
	if _needs_prompt(sim, st, actor):
		_show_pick(sim, st, step, labels, acts, "card")
		return
	_pick_card(sim, String(cids[0]))
	return


static func _do_select_gear(sim: Variant, st: Dictionary, step: Dictionary) -> void:
	var actor := int(st["actor"])
	var side := String(step.get("side", "own"))
	var exclude_deployed := bool(step.get("exclude_deployed", false))
	var sides: Array = []
	match side:
		"own":
			sides = [actor]
		"enemy":
			sides = [1 - actor]
		_:
			# 敌方优先列出：与旧的「先扫对手装备」口径一致
			sides = [1 - actor, actor] if String(step.get("order", "")) == "enemy_first" \
				else [actor, 1 - actor]
	var cands: Array = []
	for sd in sides:
		for g_v in (sim.gear[sd] as Array):
			var g: Dictionary = g_v
			if exclude_deployed and bool(g.get("deployed", false)):
				continue
			# equip_only：只列「武装」（有装配技能的装备），被动/启动式装备不可贴附。
			if bool(step.get("equip_only", false)) 					and not bool(sim.gear_eff_of(g).get("equip", false)):
				continue
			cands.append(g)
	if cands.is_empty():
		sim.log_line("  「%s」：没有合法装备 → 跳过此步" % String(step.get("id", "")), "sys")
		st["index"] = int(st["index"]) + 1
		_run_empty(sim, st, step)
		return
	var labels: Array = []
	var acts: Array = []
	for g_v2 in cands:
		var g2: Dictionary = g_v2
		var gtxt: String = sim.card_name(String(g2["cid"]))
		if side == "any":
			gtxt = ("敌方" if int(g2["side"]) != actor else "友方") + "装备「%s」" % gtxt
		if int(g2.get("host_uid", -1)) >= 0:
			gtxt += "（已装配）"
		labels.append(gtxt)
		acts.append({"type": "flow_pick_gear", "uid": int(g2["uid"])})
	_append_skip(step, labels, acts)
	if _needs_prompt(sim, st, actor):
		_show_pick(sim, st, step, labels, acts, "gear")
		return
	_pick_gear(sim, int((cands[0] as Dictionary)["uid"]))
	return


static func _do_select_tag(sim: Variant, st: Dictionary, step: Dictionary) -> void:
	var actor := int(st["actor"])
	var pool: Array = step.get("pool", sim.TAG_CHOICES)
	if pool.is_empty():
		st["index"] = int(st["index"]) + 1
		_run_empty(sim, st, step)
		return
	var labels: Array = []
	var acts: Array = []
	for t in pool:
		labels.append(sim.tag_display(String(t)))
		acts.append({"type": "flow_pick_tag", "tag": String(t)})
	_append_skip(step, labels, acts)
	if _needs_prompt(sim, st, actor):
		_show_pick(sim, st, step, labels, acts, "tag")
		return
	_pick_tag(sim, String(pool[0]))
	return


static func choose(sim: Variant, idx: int) -> bool:
	var st: Dictionary = sim.flow_state
	if st.is_empty():
		return false
	var step: Dictionary = (st["steps"] as Array)[int(st["index"])]
	var opts: Array = step.get("options", [])
	if idx < 0 or idx >= opts.size():
		return false
	var act: Dictionary = (opts[idx] as Dictionary).get("action", {}) as Dictionary
	sim.pending_target = {}
	_run_action(sim, act, st["vars"] as Dictionary)
	st["index"] = int(st["index"]) + 1
	return _advance(sim)


static func pick_unit(sim: Variant, uid: int) -> bool:
	var st: Dictionary = sim.flow_state
	if st.is_empty():
		return false
	sim.pending_target = {}
	_pick_unit(sim, uid)
	return true


static func pick_card(sim: Variant, cid: String) -> bool:
	var st: Dictionary = sim.flow_state
	if st.is_empty():
		return false
	sim.pending_target = {}
	_pick_card(sim, cid)
	return true


static func pick_gear(sim: Variant, uid: int) -> bool:
	var st: Dictionary = sim.flow_state
	if st.is_empty():
		return false
	sim.pending_target = {}
	_pick_gear(sim, uid)
	return true


static func pick_tag(sim: Variant, tag: String) -> bool:
	var st: Dictionary = sim.flow_state
	if st.is_empty():
		return false
	sim.pending_target = {}
	_pick_tag(sim, tag)
	return true


static func skip(sim: Variant) -> bool:
	var st: Dictionary = sim.flow_state
	if st.is_empty():
		return false
	var step: Dictionary = (st["steps"] as Array)[int(st["index"])]
	sim.pending_target = {}
	for act_v in (step.get("onUnselectedEffects", []) as Array):
		_run_action(sim, act_v as Dictionary, st["vars"] as Dictionary)
	st["index"] = int(st["index"]) + 1
	return _advance(sim)


static func _pick_unit(sim: Variant, uid: int) -> void:
	var st: Dictionary = sim.flow_state
	var step: Dictionary = (st["steps"] as Array)[int(st["index"])]
	var key := String(step.get("storeTargetAs", "target"))
	(st["vars"] as Dictionary)[key] = uid
	sim.log_line("  「%s」：选择「%s」" % [String(step.get("id", "")),
		sim.card_name(String((sim.unit_by_id(uid) as Dictionary).get("cid", "")))], "sys")
	_run_action(sim, step.get("action", {}) as Dictionary, st["vars"] as Dictionary)
	st["index"] = int(st["index"]) + 1
	_advance(sim)


static func _pick_card(sim: Variant, cid: String) -> void:
	var st: Dictionary = sim.flow_state
	var step: Dictionary = (st["steps"] as Array)[int(st["index"])]
	var key := String(step.get("storeTargetAs", "card"))
	(st["vars"] as Dictionary)[key] = cid
	sim.log_line("  「%s」：选择「%s」" % [String(step.get("id", "")),
		sim.card_name(cid)], "sys")
	_run_action(sim, step.get("action", {}) as Dictionary, st["vars"] as Dictionary)
	st["index"] = int(st["index"]) + 1
	_advance(sim)


static func _pick_gear(sim: Variant, uid: int) -> void:
	var st: Dictionary = sim.flow_state
	var step: Dictionary = (st["steps"] as Array)[int(st["index"])]
	var key := String(step.get("storeTargetAs", "gear"))
	(st["vars"] as Dictionary)[key] = uid
	var g: Dictionary = sim.gear_by_uid(uid)
	var gname: String = "" if g.is_empty() else sim.card_name(String(g["cid"]))
	sim.log_line("  「%s」：选择装备「%s」" % [String(step.get("id", "")), gname], "sys")
	_run_action(sim, step.get("action", {}) as Dictionary, st["vars"] as Dictionary)
	st["index"] = int(st["index"]) + 1
	_advance(sim)


static func _pick_tag(sim: Variant, tag: String) -> void:
	var st: Dictionary = sim.flow_state
	var step: Dictionary = (st["steps"] as Array)[int(st["index"])]
	var key := String(step.get("storeTargetAs", "tag"))
	(st["vars"] as Dictionary)[key] = tag
	sim.log_line("  「%s」：选择标签「%s」" % [String(step.get("id", "")),
		sim.tag_display(tag)], "sys")
	_run_action(sim, step.get("action", {}) as Dictionary, st["vars"] as Dictionary)
	st["index"] = int(st["index"]) + 1
	_advance(sim)


## 动作里的变量引用：
##   "uidRef": "target"      → act["uid"] = vars["target"]
##   "cidRef" / "gearRef"    同理
##   "uid": "$self"          → act["uid"] = vars["self"]（任意字段都可用 $ 变量）
static func _run_action(sim: Variant, action: Dictionary, vars: Dictionary) -> void:
	if action.is_empty():
		return
	var act := action.duplicate(true)
	for key_v in act.keys():
		var k := String(key_v)
		if k.ends_with("Ref"):
			var target_key := k.trim_suffix("Ref")
			act[target_key] = vars.get(String(act[k]), -1)
			act.erase(k)
	for key_v2 in act.keys():
		var k2 := String(key_v2)
		var v2: Variant = act[k2]
		if typeof(v2) == TYPE_STRING and String(v2).begins_with("$"):
			act[k2] = vars.get(String(v2).substr(1), v2)
	if String(act.get("type", "")) == "skip":
		return
	sim._resolve_choice_action(int(sim.flow_state.get("actor", 0)), act)
	sim.changed.emit()