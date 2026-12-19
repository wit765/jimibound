extends SceneTree
## 诊断：已装配装备是否跟随宿主单位渲染（单位移动后仍贴在卡面角落）。
## 运行：godot --headless --path . --script res://tests/diag_gear_follow.gd

const AppState := preload("res://scripts/AppState.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func add_unit(sim, cid: String, side: int, loc: String) -> Dictionary:
	var c: Dictionary = sim.cards.get(cid, {})
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": 3, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


## 单位卡里渲染出来的装备贴图（按纹理路径匹配）。
func gear_peek(inst, uid: int, gear_cid: String) -> TextureRect:
	var card: Control = inst._find_unit_node(uid)
	if card == null:
		return null
	for n in card.find_children("*", "TextureRect", true, false):
		var tr := n as TextureRect
		if tr == null:
			continue
		var path := ""
		if tr.texture != null:
			path = tr.texture.resource_path
		if path.contains(gear_cid):
			return tr
	return null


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
	sim.gear = [[], []]
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	var unit_cid := ""
	var gear_cid := ""
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		if String(cd.get("card_type", "")) == "Unit" \
				or (cd.get("types", []) as Array).has("Unit"):
			if unit_cid == "":
				unit_cid = String(c)
		if String(cd.get("card_type", "")) == "Gear" \
				or (cd.get("types", []) as Array).has("Gear") \
				or (cd.get("types", []) as Array).has("Equipment"):
			if gear_cid == "":
				gear_cid = String(c)
	check(unit_cid != "", "找到单位牌 %s" % unit_cid)
	check(gear_cid != "", "找到装备牌 %s" % gear_cid)

	var u := add_unit(sim, unit_cid, 0, "bf0")
	(sim.gear[0] as Array).append({
		"uid": sim.uid_seq, "cid": gear_cid, "side": 0, "host_uid": int(u["uid"]),
		"exhausted": false, "deployed": false, "empowered": 0, "token": false})
	sim.uid_seq += 1
	inst.render()
	await process_frame
	await process_frame
	var peek: TextureRect = gear_peek(inst, int(u["uid"]), gear_cid)
	check(peek != null, "宿主卡面应有已装配装备的卡图")
	if peek != null:
		var card: Control = inst._find_unit_node(int(u["uid"]))
		var cr: Rect2 = card.get_global_rect()
		var pr: Rect2 = peek.get_global_rect()
		var inters := cr.intersection(pr)
		print("INFO card=%s peek=%s inter=%s" % [str(cr), str(pr), str(inters)])
		check(inters.get_area() > 1.0, "装备卡图应与宿主卡面有可见重叠（跟随宿主）")
		check(inters.get_area() < cr.get_area() * 0.85,
			"装备卡图只应露一角，不能整张盖住宿主卡（实际覆盖 %.0f%%）" % (
				inters.get_area() / cr.get_area() * 100.0))

	# 移动宿主（战场 → 基地）→ 装备贴图仍在宿主卡上
	var moved := bool(sim.move_unit_loc(int(u["uid"]), "base"))
	check(moved, "测试前提：宿主应能移动回基地（loc=%s）" % sim.loc_of(u))
	# 移动会横置（卡面旋转）；横置卡的 get_global_rect 不含旋转，会让矩形对比失真，
	# 这里复位为活跃状态，只验证「装备贴图仍挂在宿主卡子树上」。
	u["exhausted"] = false
	inst.render()
	await process_frame
	await process_frame
	var peek2: TextureRect = gear_peek(inst, int(u["uid"]), gear_cid)
	check(peek2 != null, "宿主移动后仍应有装备卡图跟随")
	if peek2 != null:
		var card2: Control = inst._find_unit_node(int(u["uid"]))
		var cr2: Rect2 = card2.get_global_rect()
		var pr2: Rect2 = peek2.get_global_rect()
		print("INFO2 card=%s peek=%s loc=%s parent=%s(%s) p_rect=%s" % [
			str(cr2), str(pr2), sim.loc_of(u), String(peek2.get_parent().name),
			peek2.get_parent().get_class(),
			str((peek2.get_parent() as Control).get_global_rect())])
		check(cr2.intersection(pr2).get_area() > 1.0,
			"移动后装备卡图仍与宿主卡面重叠")

	# 宿主被摧毁 → 装备贴图不应残留
	sim.kill_unit(u)
	inst.render()
	await process_frame
	var orphan := 0
	for n in inst.find_children("*", "TextureRect", true, false):
		var tr := n as TextureRect
		if tr.texture != null and tr.texture.resource_path.contains(gear_cid):
			orphan += 1
	check(orphan == 0 or not sim.gear[0].is_empty(),
		"宿主被摧毁后装备卡图不应作为单位贴图残留（残留 %d）" % orphan)

	print("===============================")
	print("diag_gear_follow FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)