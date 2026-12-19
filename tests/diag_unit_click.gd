extends SceneTree
## 诊断：战场 / 基地单位卡点击命中。
## headless 主窗口固定 64×64，GUI 命中测试会失真 → 用 1920×1080 SubViewport 承载，
## 再经 SubViewport.push_input 真发鼠标事件，读 gui_get_hovered_control / selected_uid / hint。
## 运行：godot --headless --path . --script res://tests/diag_unit_click.gd

const AppState := preload("res://scripts/AppState.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func add_unit(sim, cid: String, side: int, loc: String, ex: bool) -> Dictionary:
	var c: Dictionary = sim.cards.get(cid, {})
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": 3, "row": 3,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


## 点一下（motion + down + up），返回 {hovered, hint, selected}。
func click_at(vp: SubViewport, inst, p: Vector2) -> Dictionary:
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	vp.push_input(mm)
	await process_frame
	var hovered := vp.gui_get_hovered_control()
	if hovered == null and OS.is_debug_build():
		pass
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = p
	down.global_position = p
	vp.push_input(down)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = p
	up.global_position = p
	vp.push_input(up)
	await process_frame
	return {"hovered": hovered, "hint": inst.hint_label.text,
		"selected": int(inst.selected_uid)}


func _hover_name(h) -> String:
	if h == null:
		return "null"
	return "%s(%s)" % [h.name, h.get_class()]


func _init() -> void:
	AppState.pool_id = "OGN"
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.gui_disable_input = false
	root.add_child(vp)
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	vp.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	print("vp.size=", vp.size, " inst.size=", inst.size, " human_turn=", inst._human_turn())

	var cid := ""
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		if cd.is_empty():
			continue
		if String(cd.get("card_type", "")) == "Unit" \
				or (cd.get("types", []) as Array).has("Unit"):
			cid = String(c)
			break
	check(cid != "", "找到单位牌 %s" % cid)

	sim.units.clear()
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1

	# ---------- A 我方活跃单位 · 战场 A：上/中/下三个点 ----------
	var a := add_unit(sim, cid, 0, "bf0", false)
	inst.render()
	await process_frame
	await process_frame
	var ca: Control = inst._find_unit_node(int(a["uid"]))
	check(ca != null, "A 战场单位卡存在")
	var ra := ca.get_global_rect()
	var pts := {
		"top": ra.position + Vector2(ra.size.x * 0.5, 14),
		"center": ra.get_center(),
		"bottom": ra.position + Vector2(ra.size.x * 0.5, ra.size.y - 14),
	}
	# 先单独发一次 motion，确认 hover 本身是否成立（点击后节点会重建，hover 指针失效）
	for key in ["top", "center", "bottom"]:
		var mo := InputEventMouseMotion.new()
		mo.position = pts[key]
		mo.global_position = pts[key]
		vp.push_input(mo)
		await process_frame
		var hv = vp.gui_get_hovered_control()
		print("A 预检 %-6s hovered=%s" % [key, _hover_name(hv)])
		check(hv != null and is_instance_valid(ca) and (ca == hv or ca.is_ancestor_of(hv)),
			"A 活跃 bf0 %s hover 应落在单位卡（hovered=%s）" % [key, _hover_name(hv)])
	for key in ["top", "center", "bottom"]:
		inst.selected_uid = -1
		var r := await click_at(vp, inst, pts[key])
		print("A 活跃 bf0 %-6s p=%s hovered=%s hint=%s sel=%d" % [
			key, str(pts[key]), _hover_name(r["hovered"]), r["hint"], r["selected"]])
		check(r["selected"] == int(a["uid"]),
			"A 活跃 bf0 %s 点击应选中（sel=%d）" % [key, r["selected"]])
		inst.selected_uid = -1
		inst.reach.clear()
		inst.reach_attack.clear()
	sim.units.clear()
	inst.render()
	await process_frame

	# ---------- B 我方横置单位 · 战场 A：真实视觉中心（holder 中心） ----------
	var b := add_unit(sim, cid, 0, "bf0", true)
	inst.render()
	await process_frame
	await process_frame
	var cb: Control = inst._find_unit_node(int(b["uid"]))
	check(cb != null, "B 横置单位卡存在")
	var holder: Control = cb.get_parent()   # 横置卡外面包了一层 holder
	var rb := holder.get_global_rect()
	print("B holder rect=", rb, " card rect=", cb.get_global_rect())
	for key in ["top", "center", "bottom"]:
		var p := Vector2(rb.position.x + rb.size.x * 0.5,
			rb.position.y + (10.0 if key == "top" else rb.size.y * 0.5 if key == "center" else rb.size.y - 10.0))
		var r := await click_at(vp, inst, p)
		print("B 横置 bf0 %-6s p=%s hovered=%s hint=%s" % [
			key, str(p), _hover_name(r["hovered"]), r["hint"]])
		check(r["hovered"] != null and (r["hovered"] == holder or holder.is_ancestor_of(r["hovered"])),
			"B 横置 bf0 %s 点击应命中的单位卡（hovered=%s）" % [key, _hover_name(r["hovered"])])
	sim.units.clear()
	inst.render()
	await process_frame

	# ---------- C 我方活跃单位 · 战场 B ----------
	var c3 := add_unit(sim, cid, 0, "bf1", false)
	inst.render()
	await process_frame
	await process_frame
	var cc: Control = inst._find_unit_node(int(c3["uid"]))
	var rc := cc.get_global_rect()
	var r3 := await click_at(vp, inst, rc.get_center())
	print("C 活跃 bf1 center p=%s hovered=%s hint=%s sel=%d" % [
		str(rc.get_center()), _hover_name(r3["hovered"]), r3["hint"], r3["selected"]])
	check(r3["selected"] == int(c3["uid"]), "C 活跃 bf1 点击应选中（sel=%d）" % r3["selected"])
	sim.units.clear()
	inst.render()
	await process_frame

	# ---------- E 同战场两名活跃单位：点右边那张应选中右边那张 ----------
	sim.units.clear()
	inst.render()
	await process_frame
	var e1 := add_unit(sim, cid, 0, "bf0", false)
	var e2 := add_unit(sim, cid, 0, "bf0", false)
	inst.render()
	await process_frame
	await process_frame
	var ce1: Control = inst._find_unit_node(int(e1["uid"]))
	var ce2: Control = inst._find_unit_node(int(e2["uid"]))
	print("E rect e1=%s e2=%s" % [str(ce1.get_global_rect()), str(ce2.get_global_rect())])
	# 右张的右缘未被左张压住 → 点它的右半部分
	var pe2 := ce2.get_global_rect().position + Vector2(ce2.get_global_rect().size.x - 12, 60)
	inst.selected_uid = -1
	var re2 := await click_at(vp, inst, pe2)
	print("E 点右张 p=%s hovered=%s hint=%s sel=%d（期望 %d）" % [
		str(pe2), _hover_name(re2["hovered"]), re2["hint"], re2["selected"], int(e2["uid"])])
	check(re2["selected"] == int(e2["uid"]),
		"E 点同战场右侧那张应选中它（sel=%d，期望 %d）" % [re2["selected"], int(e2["uid"])])
	# 左张在最上层 → 点它的左半部分应选中左张（上一次点击触发了重绘，节点要重取）
	inst.selected_uid = -1
	ce1 = inst._find_unit_node(int(e1["uid"]))
	var pe1 := ce1.get_global_rect().position + Vector2(12, 60)
	var re1 := await click_at(vp, inst, pe1)
	print("E 点左张 p=%s hovered=%s hint=%s sel=%d（期望 %d）" % [
		str(pe1), _hover_name(re1["hovered"]), re1["hint"], re1["selected"], int(e1["uid"])])
	check(re1["selected"] == int(e1["uid"]),
		"E 点同战场左侧那张应选中它（sel=%d，期望 %d）" % [re1["selected"], int(e1["uid"])])
	sim.units.clear()
	inst.render()
	await process_frame

	# ---------- D 我方活跃单位 · 基地 ----------
	var d := add_unit(sim, cid, 0, "base", false)
	inst.selected_uid = -1   # E 里点左张留下的选中态要清掉（否则按「移动到基地」处理）
	inst.reach.clear()
	inst.reach_attack.clear()
	inst.render()
	await process_frame
	await process_frame
	var cd: Control = inst._find_unit_node(int(d["uid"]))
	var rd := cd.get_global_rect()
	var r4 := await click_at(vp, inst, rd.get_center())
	print("D 基地 center p=%s hovered=%s hint=%s sel=%d" % [
		str(rd.get_center()), _hover_name(r4["hovered"]), r4["hint"], r4["selected"]])
	check(r4["selected"] == int(d["uid"]), "D 基地单位点击应选中（sel=%d）" % r4["selected"])

	print("===============================")
	print("diag_unit_click FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)