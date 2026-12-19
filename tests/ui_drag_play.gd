extends SceneTree
## 拖曳打出回归（原 UI_FIX_BACKLOG P1「拖曳打出到已控制战场」）。
## godot --headless --path <repo> --script res://tests/ui_drag_play.gd
##
## 覆盖：
##   A. 手牌单位拖到「自己已控制」的战场 → 直接进场（row=BF_ROW，落点 bf0）
##   B. 拖到敌方战场 → 不高亮、不进场（取消；不会误落到基地）
##   C. 拖到无人/无主战场 → 同上
##   D. 拖到我方基地 → 正常进场（row=DEPLOY）
##   E. 拖到基地带内的装备区 → 装备进装备区（不被当成单位落地）
##   F. 非 [待命] 法术按手势策略仍为点击出牌（不在 UI 侧另开拖曳路径）
##   G. 拖回手牌 = 取消，手牌不减少、不消耗资源
##
## headless 主窗口固定 64×64，GUI 命中会失真：用 1920×1080 SubViewport 承载，
## 再 push_input 真发鼠标事件（与 tests/diag_unit_click.gd 同口径）。

const AppState := preload("res://scripts/AppState.gd")
const UNIT_CID := "ogn-175-298"  # 船坞潜伏者：3 法力，无进场效果，便于断言


var inst: Control
var vp: SubViewport
var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func frames(n: int) -> void:
	for i in range(n):
		await process_frame


## inst 局部画布坐标 → 事件坐标（SubViewport 画布与 inst 同尺寸时等价；
## 这里显式换算，避免以后设计舞台居中后测试失效）。
func to_vp(p: Vector2) -> Vector2:
	return inst.get_global_transform_with_canvas() * p


func from_vp(p: Vector2) -> Vector2:
	return inst.get_global_transform_with_canvas().affine_inverse() * p


func card_center(i: int) -> Vector2:
	var card := inst.hand_box.get_child(i) as Control
	return from_vp(card.get_global_transform_with_canvas() * (card.size * 0.5))


func send_mouse(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	var v := to_vp(p)
	ev.position = v
	ev.global_position = v
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.pressed = pressed
	vp.push_input(ev)
	await frames(3)


func move_mouse(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	var v := to_vp(p)
	ev.position = v
	ev.global_position = v
	ev.relative = Vector2(1, 1)
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(ev)
	await frames(3)


func add_unit(sim, cid: String, side: int, loc: String) -> Dictionary:
	var c: Dictionary = sim.cards.get(cid, {})
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": 3, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


## 把 UI/sim 拉到可稳定测试的状态：人方 MAIN、有资源、手牌只有一张指定牌。
func prepare_hand(sim, cid: String) -> void:
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.pending_counter = {}
	sim.pending_target = {}
	sim.pending_damage = {}
	sim.spell_chain = []
	sim.ps[0]["hand"] = [cid]
	sim.add_resource(0, 12, 12, "chaos")
	inst._cancel_placement()
	inst.render()
	await frames(4)


func units_in_bf(sim, side: int, bf: int) -> Array:
	var out: Array = []
	for u in sim.units:
		if int(u["side"]) == side and sim.loc_bf(sim.loc_of(u)) == bf:
			out.append(u)
	return out


func _init() -> void:
	AppState.play_mode = "drag"
	vp = SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.gui_disable_input = false
	root.add_child(vp)
	inst = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	vp.add_child(inst)
	await frames(4)
	inst._skip_mulligan()
	await frames(4)
	AppState.play_mode = "drag"
	inst._sync_play_mode_btn()

	var sim = inst.sim
	if not sim.cards.has(UNIT_CID):
		check(false, "测试卡 %s 不在卡表" % UNIT_CID)
		_finish()
		return
	# 人方控制 bf0（有己方单位），敌方控制 bf1。
	sim.units.clear()
	add_unit(sim, UNIT_CID, 0, "bf0")
	add_unit(sim, UNIT_CID, 1, "bf1")
	sim.recompute_control()
	check(int(sim.control[0]) == 0, "前置：bf0 应由玩家 0 控制")
	check(int(sim.control[1]) == 1, "前置：bf1 应由玩家 1 控制")

	# ---------- A. 拖到已控制战场 ----------
	await prepare_hand(sim, UNIT_CID)
	var hand_before: int = (sim.ps[0]["hand"] as Array).size()
	var before_bf0: int = units_in_bf(sim, 0, 0).size()
	var bf0_center: Vector2 = inst._bf_zone_rect(0).get_center()
	var src_a := card_center(0)
	await send_mouse(src_a, true)
	await move_mouse(Vector2(960, 300))
	await move_mouse(bf0_center)
	var t_a: Dictionary = inst._drop_target(bf0_center)
	check(String(t_a.get("name", "")) == "战场 A",
		"A 落点应识别为战场 A（实际 %s）" % String(t_a.get("name", "")))
	check(inst.drop_marker != null and inst.drop_marker.visible,
		"A 已控制战场应显示金色落点框")
	await send_mouse(bf0_center, false)
	await frames(4)
	var after_bf0: int = units_in_bf(sim, 0, 0).size()
	var played: Dictionary = (sim.units[sim.units.size() - 1] as Dictionary) \
		if not sim.units.is_empty() else {}
	check((sim.ps[0]["hand"] as Array).size() == hand_before - 1,
		"A 手牌应减少 1（%d→%d）" % [hand_before, (sim.ps[0]["hand"] as Array).size()])
	check(after_bf0 == before_bf0 + 1,
		"A bf0 己方单位应 +1（%d→%d）" % [before_bf0, after_bf0])
	check(String(played.get("cid", "")) == UNIT_CID
			and sim.loc_bf(sim.loc_of(played)) == 0,
		"A 新单位应落在 bf0（实际 loc=%s）" % sim.loc_of(played))

	# ---------- B. 拖到敌方战场：不高亮、取消，不进场、不误落基地 ----------
	await prepare_hand(sim, UNIT_CID)
	hand_before = (sim.ps[0]["hand"] as Array).size()
	var units_before: int = sim.units.size()
	var bf1_center: Vector2 = inst._bf_zone_rect(1).get_center()
	var src_b := card_center(0)
	await send_mouse(src_b, true)
	await move_mouse(Vector2(960, 300))
	await move_mouse(bf1_center)
	var t_b: Dictionary = inst._drop_target(bf1_center)
	check(t_b.is_empty(), "B 敌方战场不应成为落点（实际 %s）" % String(t_b.get("name", "")))
	check(inst.drop_marker == null or not inst.drop_marker.visible,
		"B 敌方战场不应显示金色落点框")
	await send_mouse(bf1_center, false)
	await frames(4)
	check(sim.units.size() == units_before,
		"B 拖到敌方战场不应打出单位（units %d→%d）" % [units_before, sim.units.size()])
	check((sim.ps[0]["hand"] as Array).size() == hand_before,
		"B 牌应留在手牌（%d→%d）" % [hand_before, (sim.ps[0]["hand"] as Array).size()])
	check(String(inst.hint_label.text).find("取消") >= 0,
		"B 应提示拖曳取消（实际：%s）" % String(inst.hint_label.text))

	# ---------- C. 拖到无主战场：同样不高亮、取消 ----------
	sim.units.erase(units_in_bf(sim, 1, 1)[0])
	sim.recompute_control()
	check(int(sim.control[1]) == -1, "前置：清空后 bf1 应无主")
	await prepare_hand(sim, UNIT_CID)
	hand_before = (sim.ps[0]["hand"] as Array).size()
	units_before = sim.units.size()
	var src_c := card_center(0)
	await send_mouse(src_c, true)
	await move_mouse(Vector2(960, 300))
	await move_mouse(bf1_center)
	check(inst._drop_target(bf1_center).is_empty(), "C 无主战场不应成为落点")
	await send_mouse(bf1_center, false)
	await frames(4)
	check(sim.units.size() == units_before,
		"C 拖到无主战场不应打出单位（units %d→%d）" % [units_before, sim.units.size()])
	check((sim.ps[0]["hand"] as Array).size() == hand_before,
		"C 牌应留在手牌（%d→%d）" % [hand_before, (sim.ps[0]["hand"] as Array).size()])

	# ---------- D. 拖到基地：正常进场 ----------
	await prepare_hand(sim, UNIT_CID)
	var base_rect := Rect2(inst.BOARD_X, inst._row_y(4),
		float(inst.W) * inst.CELL_W, inst._row_y(6) + inst._row_h(6) - inst._row_y(4))
	var base_center: Vector2 = base_rect.get_center()
	var src_d := card_center(0)
	await send_mouse(src_d, true)
	await move_mouse(Vector2(960, 300))
	await move_mouse(base_center)
	var t_d: Dictionary = inst._drop_target(base_center)
	check(String(t_d.get("name", "")) == "我方基地",
		"D 落点应识别为我方基地（实际 %s）" % String(t_d.get("name", "")))
	var base_before := 0
	for u in sim.units:
		if int(u["side"]) == 0 and sim.loc_bf(sim.loc_of(u)) < 0:
			base_before += 1
	await send_mouse(base_center, false)
	await frames(4)
	var base_after := 0
	for u in sim.units:
		if int(u["side"]) == 0 and sim.loc_bf(sim.loc_of(u)) < 0:
			base_after += 1
	check(base_after == base_before + 1,
		"D 我方基地单位应 +1（%d→%d）" % [base_before, base_after])

	# ---------- E. 装备区在基地带内：拖装备过去 → 进装备区 ----------
	var gear_cid := ""
	for cid in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(cid)]
		if sim.primary_type(cd) != "Gear":
			continue
		var eff: Dictionary = sim.eff_of(String(cid))
		if bool(eff.get("assemble", false)) or bool(eff.get("deploy", false)):
			continue
		if int(cd.get("energy", 0)) <= 2:
			gear_cid = String(cid)
			if gear_cid == "ogn-184-298":
				break
	check(gear_cid != "", "前置：找到一张可拖出的普通装备")
	if gear_cid != "":
		await prepare_hand(sim, gear_cid)
		var gear_before: int = inst.gear_box.get_child_count()
		var units_before_e: int = sim.units.size()
		var gear_rect_vp: Rect2 = inst.base_gear_zone.get_global_rect()
		var gear_center: Vector2 = from_vp(gear_rect_vp.get_center())
		var src_e := card_center(0)
		await send_mouse(src_e, true)
		await move_mouse(Vector2(960, 300))
		await move_mouse(gear_center)
		var t_e: Dictionary = inst._drop_target(gear_center)
		check(String(t_e.get("name", "")) == "我方基地",
			"E 装备区属于基地带，落点应识别为我方基地（实际 %s）" %
				String(t_e.get("name", "")))
		await send_mouse(gear_center, false)
		await frames(4)
		check((sim.ps[0]["hand"] as Array).size() == 0,
			"E 装备应离手（hand=%d）" % (sim.ps[0]["hand"] as Array).size())
		check(inst.gear_box.get_child_count() == gear_before + 1,
			"E 装备区应 +1 件（%d→%d）" % [gear_before, inst.gear_box.get_child_count()])
		check(sim.units.size() == units_before_e,
			"E 装备不应被当成单位落到基地（units %d→%d）" % [
				units_before_e, sim.units.size()])

	# ---------- F. 非 [待命] 法术仍走点击（手势策略不给 drag） ----------
	var spell_cid := ""
	for cid in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(cid)]
		if sim.primary_type(cd) == "Spell" \
				and not bool(sim.eff_of(String(cid)).get("ambush", false)):
			spell_cid = String(cid)
			break
	check(spell_cid != "", "前置：找到一张非待命法术")
	if spell_cid != "":
		sim.ps[0]["hand"] = [spell_cid]
		inst.render()
		await frames(2)
		var g: Dictionary = preload("res://scripts/InteractionPolicy.gd") \
			.hand_card_gesture(inst, spell_cid)
		check(not bool(g.get("drag", true)),
			"F 非 [待命] 法术不应允许拖曳（click=%s）" % str(g.get("click", false)))

	# ---------- G. 拖回手牌 = 取消 ----------
	await prepare_hand(sim, UNIT_CID)
	hand_before = (sim.ps[0]["hand"] as Array).size()
	units_before = sim.units.size()
	var src_center := card_center(0)
	await send_mouse(src_center, true)
	await move_mouse(Vector2(960, 300))
	# 拖起后按钮可能因悬停补间轻微位移：以 drag_source 当前视觉矩形为准。
	check(inst.drag_source != null and is_instance_valid(inst.drag_source),
		"G 拖起后应记录 drag_source")
	var src_now: Vector2 = from_vp(inst.drag_source.get_global_rect().get_center()) \
		if inst.drag_source != null else src_center
	await move_mouse(src_now)
	await frames(8)  # 等悬停补间稳定，再按当前视觉矩形松手
	check(inst.drag_source != null and is_instance_valid(inst.drag_source),
		"G 拖回手牌前 drag_source 仍应有效（延迟提示不得重建手牌）")
	if inst.drag_source != null and is_instance_valid(inst.drag_source):
		src_now = from_vp(inst.drag_source.get_global_rect().get_center())
	await send_mouse(src_now, false)
	await frames(4)
	check(sim.units.size() == units_before
			and (sim.ps[0]["hand"] as Array).size() == hand_before,
		"G 拖回手牌应取消（units %d→%d，hand %d→%d）" % [
			units_before, sim.units.size(), hand_before,
			(sim.ps[0]["hand"] as Array).size()])
	check(String(inst.hint_label.text).find("拖回") >= 0,
		"G 应提示已拖回手牌（实际：%s）" % String(inst.hint_label.text))

	_finish()


func _finish() -> void:
	if fails.is_empty():
		print("RESULT PASS")
	else:
		for f in fails:
			print("FAIL " + str(f))
		print("RESULT FAIL (%d)" % fails.size())
	if inst != null and is_instance_valid(inst):
		vp.remove_child(inst)
		inst.free()
	await process_frame
	quit(1 if not fails.is_empty() else 0)