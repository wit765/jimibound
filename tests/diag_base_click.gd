extends SceneTree
## 诊断：点基地的两个入口。
## 1) 选中战场单位 → 点基地空白（含原来被符文区吞掉的左中段）→ 应移动回基地；
## 2) 选中战场单位 → 点基地里已有的单位卡 → 同样应移动回基地（不能变成改选基地单位）；
## 3) 英雄槽选中英雄 → 点基地 → 必须落基地，不能因为部署列出在战场列就飞去已控制战场。
## 运行：godot --headless --path . --script res://tests/diag_base_click.gd

const AppState := preload("res://scripts/AppState.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func add_unit(sim, cid: String, side: int, loc: String, ex: bool = false,
		raw_row: int = -1) -> Dictionary:
	var c: Dictionary = sim.cards.get(cid, {})
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": 3, "row": 3,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c, "eff_might": 3}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	if raw_row >= 0:
		u["row"] = raw_row   # 模拟 play_card 直接落在部署行的单位（未经过 place_unit 归一）
	return u


func click_at(vp: SubViewport, inst, p: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	vp.push_input(mm)
	await process_frame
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
	await process_frame


func _init() -> void:
	AppState.pool_id = "OGN"
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	root.add_child(vp)
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	vp.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	inst.selected_uid = -1
	sim.control = [sim.NO_CTRL, sim.NO_CTRL, sim.NO_CTRL]
	var cid := ""
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		if String(cd.get("card_type", "")) == "Unit" \
				or (cd.get("types", []) as Array).has("Unit"):
			cid = String(c)
			break
	check(cid != "", "找到单位牌 %s" % cid)

	# ---------- 1) 点基地空白（符文区旧死区）回基地 ----------
	var a := add_unit(sim, cid, 0, "bf0")
	var base_b := add_unit(sim, cid, 0, "base")
	inst.render()
	await process_frame
	await process_frame
	var ca: Control = inst._find_unit_node(int(a["uid"]))
	var pa: Vector2 = ca.get_global_rect().get_center()
	await click_at(vp, inst, pa)
	check(int(inst.selected_uid) == int(a["uid"]), "点战场单位应选中它（sel=%d）" % int(inst.selected_uid))
	# (400,700)：基地带左中段，旧实现被符文区整块 STOP 吞掉
	await click_at(vp, inst, Vector2(400, 700))
	check(sim.loc_of(a) == sim.LOC_BASE,
		"点基地空白应让选中单位回基地（loc=%s）" % sim.loc_of(a))

	# ---------- 2) 点基地里的单位卡回基地 ----------
	sim.units.clear()
	a = add_unit(sim, cid, 0, "bf0")
	base_b = add_unit(sim, cid, 0, "base")
	inst.selected_uid = -1
	inst.render()
	await process_frame
	await process_frame
	ca = inst._find_unit_node(int(a["uid"]))
	await click_at(vp, inst, ca.get_global_rect().get_center())
	check(int(inst.selected_uid) == int(a["uid"]), "再次点战场单位应选中它")
	var cb: Control = inst._find_unit_node(int(base_b["uid"]))
	var cb_center: Vector2 = cb.get_global_rect().get_center()
	await click_at(vp, inst, cb_center)
	check(sim.loc_of(a) == sim.LOC_BASE,
		"点基地单位卡应让选中单位回基地（loc=%s）" % sim.loc_of(a))
	check(int(inst.selected_uid) == -1,
		"回基地后选中态应清空（sel=%d）" % int(inst.selected_uid))

	# ---------- 3) 英雄点基地必须落基地 ----------
	sim.units.clear()
	sim.hero_played = [false, false]
	sim.hero = {"id": cid, "name": "测试英雄"}
	# 让 _first_deploy_col(0) 落到战场列（4）：部署行 0/1/2 有单位
	add_unit(sim, cid, 0, "base", false, 5)
	var u1: Dictionary = sim.units.back()
	u1["col"] = 0
	var u2: Dictionary = add_unit(sim, cid, 0, "base", false, 5)
	u2["col"] = 1
	var u3: Dictionary = add_unit(sim, cid, 0, "base", false, 5)
	u3["col"] = 2
	# 玩家控制战场 B：旧逻辑会把英雄送到 (4,3)
	sim.control[1] = 0
	# 付得起英雄
	for k in range(12):
		var deck: Array = sim.ps[0]["rune_deck"]
		if deck.is_empty():
			break
		var rr: Dictionary = deck.pop_back()
		rr["exhausted"] = false
		(sim.ps[0]["rune_field"] as Array).append(rr)
	inst.selected_hero = false
	inst.render()
	await process_frame
	inst._on_hero_slot()
	check(inst.selected_hero, "点英雄槽应进入英雄放置态")
	check(int(sim._first_deploy_col(0)) == 4,
		"测试前提：部署行首个空列=4（实际 %d）" % int(sim._first_deploy_col(0)))
	var hero_uid := int(sim.uid_seq)
	inst._on_base_zone()
	var hero_u: Dictionary = sim.unit_by_id(hero_uid)
	check(bool(sim.hero_played[0]), "英雄应已打出")
	check(not hero_u.is_empty() and int(hero_u["row"]) != 3,
		"点基地打出的英雄必须落基地（row=%s）" % (
			str(hero_u.get("row", "?")) if not hero_u.is_empty() else "缺单位"))

	print("===============================")
	print("diag_base_click FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)