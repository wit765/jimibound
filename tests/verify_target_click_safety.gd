extends "res://tests/EffectTestBase.gd"
## 选目标点击回归（2026-11-18 维护者实测「吸附上了却按多少下都选不中」）：
##   1. 战场单位也要有金边（targetable）——与基地单位同口径
##   2. 有不可见浮层吃掉点击时，压到合法目标卡面仍能结算（_input 兜底）
##   3. options 类型的待决（比港追捕者第二发等）也能直接点场上单位
##   4. options 不是单位 uid（战场下标 / 文字）时，绝不能把 uid 误当候选
##   5. domain 限定的 VEN 法术（暴怒箴言）不给非该领域单位打金边
## 运行：Godot --headless --path . --script res://tests/verify_target_click_safety.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const AppState := preload("res://scripts/AppState.gd")



func _add_unit(sim, cid: String, side: int, col: int, row: int) -> Dictionary:
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": sim.cards[cid], "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func _unit_node(inst, uid: int) -> Control:
	for n in inst.find_children("*", "Control", true, false):
		var c := n as Control
		if c != null and c.has_meta("unit_uid") and int(c.get_meta("unit_uid")) == uid:
			return c
	return null


func _click(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	root.push_input(mm, true)
	await process_frame
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev, true)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	up.global_position = pos
	root.push_input(up, true)
	for i in range(3):
		await process_frame


func run() -> void:
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "wild"
	AppState.mode = "AI"
	AppState.use_custom = true
	# 必须给足牌库：1 张牌会在起手抽牌时连续「燃尽」，按 432.3.c.1 对手直接 +分获胜，
	# 对局在 MULLIGAN 阶段就结束、胜负弹窗压住点击，后面的用例全部失真。
	AppState.deck = []
	for _i in range(39):
		AppState.deck.append("ven-015-166")
	# 符文牌堆元素必须是字典（真实卡组存的就是符文卡字典）；传 ["fury"] 字符串会在
	# _end_duel 清理 [对决专用] 符文时触发 Dictionary 转换错误。
	AppState.runes = []
	for _ri in range(12):
		AppState.runes.append({"id": "ogn-007-298", "name": "炽烈符文",
			"domain": "fury", "label": "炽烈"})
	AppState.legend_id = ""
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	for i in range(4):
		await process_frame
	# BattleScreen._ready 会载入手动回费设置；本测试只验证点选目标。
	AppState.manual_power_pay = false
	AppState.manual_mana_pay = false
	inst.manual_pay_pending.clear()
	inst.sim.mulligan_done = [true, true]
	inst.sim.phase = "MAIN"
	inst.sim.side = 0
	inst.sim.winner = -1
	inst.sim.ps[0]["hand"] = ["ven-015-166"]
	var rf: Array = []
	for i in range(8):
		rf.append({"domain": "fury", "exhausted": false})
	inst.sim.ps[0]["rune_field"] = rf
	for ov in [inst.scrim, inst.mulligan_panel, inst.info_overlay, inst.pick_panel,
			inst.discard_panel, inst.haste_panel, inst.blade_panel]:
		if ov != null:
			ov.visible = false
	var foe_base := _add_unit(inst.sim, "sfd-048-221", 1, 2, 1)
	var foe_bf := _add_unit(inst.sim, "sfd-048-221", 1, 1, 3)
	var own_bf := _add_unit(inst.sim, "ven-016-166", 0, 1, 3)
	inst.render()
	for i in range(3):
		await process_frame

	# ---------- 1. 施放暴怒箴言：进入预选目标 ----------
	inst._on_hand(0)
	for i in range(4):
		await process_frame
	var pt: Dictionary = inst.sim.pending_target
	check(String(pt.get("kind", "")) == "spell_damage", "暴怒箴言应进入选目标待决")
	check(String(pt.get("domain", "")) == "calm", "预选待决应带上领域限定 calm")
	check(String(pt.get("scope", "")) == "enemy", "预选待决应按原文限定敌方")

	# ---------- 2. 领域限定：我方单位 / 非翠意单位不算合法目标 ----------
	check(not inst._target_ok(own_bf), "非翠意友方单位不得成为暴怒箴言目标")
	check(inst._target_ok(foe_bf), "翠意敌方单位应可作为目标")

	# ---------- 3. 战场单位也要打金边 ----------
	var foe_bf_node := _unit_node(inst, int(foe_bf["uid"]))
	check(foe_bf_node != null, "战场单位应有卡面节点")
	if foe_bf_node != null:
		var sbf := (foe_bf_node as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
		check(sbf != null and sbf.border_color.is_equal_approx(inst.C_GOLD),
			"合法战场目标应描金边（与基地单位同口径）")
	var own_node := _unit_node(inst, int(own_bf["uid"]))
	if own_node != null:
		var sbo := (own_node as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
		check(sbo != null and not sbo.border_color.is_equal_approx(inst.C_GOLD),
			"非法目标（非翠意友方）不应描金边")

	# ---------- 4. 有不可见浮层吃掉点击 → 仍能点中（_input 兜底） ----------
	# 本段专门测「目标弹窗没开时」的屏幕坐标兜底；先关掉自动弹窗，
	# 否则 target_picker_panel 会按设计独占输入面。
	AppState.target_picker = false
	inst.target_picker_panel.visible = false
	inst.target_picker_scrim.visible = false
	var blocker := Control.new()
	blocker.name = "SimStuckOverlay"
	blocker.position = Vector2.ZERO
	blocker.size = Vector2(1920, 1080)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	blocker.z_index = 80
	inst.add_child(blocker)
	await process_frame
	# 真实鼠标事件的坐标是画布坐标；_card_visual_center 返回的是控件本地坐标。
	# 必须先转成画布坐标再 push，否则 _input 里的 _event_pos 逆变换会命中不到卡面。
	var click_pos: Vector2 = inst.get_global_transform_with_canvas() \
		* inst._card_visual_center(foe_bf_node)
	await _click(click_pos)
	check(inst.sim.pending_target.is_empty(), "有浮层吞点击时，点翠意敌方单位仍应结算")
	check(inst.hint_label.text.find("已选定目标") >= 0, "结算后应提示已选定目标")
	blocker.queue_free()

	# ---------- 5. options 类型待决：直接点场上单位也能选 ----------
	inst.sim.pending_target = {
		"side": 0, "kind": "rad_pick", "cid": "rad-003-167", "src_uid": int(own_bf["uid"]),
		"options": [int(foe_base["uid"]), int(own_bf["uid"]), -1],
		"op": {"op": "rad_damage", "n": 1, "scope": "any", "optional": true,
			"_cid": "rad-003-167"},
		"pick_kind": "unit", "title": "选择一名单位",
	}
	inst.render()
	for i in range(2):
		await process_frame
	inst._on_base_unit_click(foe_base)
	check(inst.sim.pending_target.is_empty(), "options 待决：点敌方候选单位应直接结算")

	# ---------- 5b. 残留 selected_uid 不得把点击改路由成「点格子」 ----------
	inst.sim.pending_target = {
		"side": 0, "kind": "rad_pick", "cid": "rad-003-167", "src_uid": int(own_bf["uid"]),
		"options": [int(foe_bf["uid"]), -1],
		"op": {"op": "rad_damage", "n": 1, "scope": "any", "optional": true,
			"_cid": "rad-003-167"},
		"pick_kind": "unit", "title": "选择一名单位",
	}
	inst.render()
	for i in range(2):
		await process_frame
	check(inst.selected_uid < 0, "待决选目标期间不应残留 selected_uid")
	inst._on_bf_unit_click(foe_bf)
	check(inst.sim.pending_target.is_empty(), "options 待决：点战场敌方候选单位应直接结算")

	# ---------- 6. options 不是 uid（战场下标）→ 绝不误选 ----------
	var fake_battle := {"uid": 1, "cid": "sfd-048-221", "side": 1, "col": 2, "row": 1}
	inst.sim.pending_target = {
		"side": 0, "kind": "deploy_bf", "cid": "sfd-134-221", "src_uid": -1,
		"options": [0, 1], "title": "选择战场",
	}
	inst.render()
	for i in range(2):
		await process_frame
	inst._on_base_unit_click(fake_battle)
	check(not inst.sim.pending_target.is_empty(),
		"战场下标型 options 不得被 uid=1 的单位误消费")

	print("[target-click] 通过 %d / 失败 %d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: " + String(f))
	quit(0 if fails.is_empty() else 1)