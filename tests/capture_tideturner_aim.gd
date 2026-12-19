extends SceneTree
## 控潮者指向线验收：真实对局打出控潮者 → 选换位目标 → 技能上链。
## ① 选目标中(pending swap_preconfirm)：线从控潮者(自己)指向目标友方。
## ② 上链后(chain)：技能链项带 aim_src_uid/aim_tgt_uid，线两端都落在单位上。
## 用法：godot --path . --script res://tests/capture_tideturner_aim.gd（须带窗口）
## 产出：proto/_tideturner_pending.png / proto/_tideturner_chain.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


func runes_for(sim, cid: String) -> Array:
	var c = sim.cards[cid]
	var e = int(c.get("energy", 0))
	var pw = int(c.get("power", 0))
	var pd = String(c.get("power_domain", ""))
	var arr := []
	for i in range(maxi(e, 1)):
		arr.append({"domain": "fury", "exhausted": false})
	for i in range(pw):
		arr.append({"domain": pd if pd != "" else "chaos", "exhausted": false})
	return arr


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	# 与 headless 诊断脚本一致：不显式设 AppState，用默认配置（能稳定复现控潮者上链）
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await _wait(12)
	inst._skip_mulligan()
	await _wait(20)

	var sim = inst.sim
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.play_ban = [false, false]
	sim.pending_target = {}
	sim.pending_discard = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	# 友方战场单位（换位目标）
	var ally = {"uid": sim.uid_seq, "cid": "ogn-001-298", "side": 0, "col": 2, "row": 5,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": sim.cards["ogn-001-298"]}
	sim.uid_seq += 1
	sim.units.append(ally)
	sim.place_unit(ally, "bf0")
	sim.recompute_control()
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	sim.ui_reactions = true
	sim.fx_clear()
	inst.fx_open = false
	var ok: bool = sim.play_card(0, 2, false, 5)
	print("DIAG play ok=%s pending=%s" % [
		str(ok), String(sim.pending_target.get("kind", ""))])
	inst.render()
	await _wait(6)
	# 鼠标移到换位目标上：pending 线的终点吸附到目标单位
	var an: Control = inst._find_unit_node(int(ally["uid"]))
	if an != null:
		var c: Vector2 = an.get_global_rect().get_center()
		DisplayServer.warp_mouse(Vector2i(int(c.x), int(c.y)))
	inst.render()
	await _wait(4)
	if inst.target_line_layer != null:
		inst.target_line_layer.queue_redraw()
	await _wait(2)
	_shot("res://proto/_tideturner_pending.png")

	# 选目标 → 技能上链
	sim.resolve_target(0, int(ally["uid"]))
	await _wait(8)
	inst.render()
	await _wait(4)
	if inst.target_line_layer != null:
		inst.target_line_layer.queue_redraw()
	await _wait(2)
	print("DIAG chain depth=%d" % sim.spell_chain.size())
	# 复现 _draw_target_line 的坐标变换，确认线的锚点
	var tl: Control = inst.target_line_layer
	var inv = tl.get_global_transform().affine_inverse()
	print("PROBE layer_pos=%s size=%s xform=%s" % [
		str(tl.position), str(tl.size), str(tl.get_global_transform())])
	var src_node: Control = inst._find_unit_node(2)
	var tgt_node: Control = inst._find_unit_node(1)
	if src_node != null and tgt_node != null:
		var gsrc: Vector2 = src_node.get_global_rect().get_center()
		var gtgt: Vector2 = tgt_node.get_global_rect().get_center()
		print("PROBE src global=%s -> local=%s ; tgt global=%s -> local=%s" % [
			str(gsrc), str(inv * gsrc), str(gtgt), str(inv * gtgt)])
	for u in sim.units:
		var un: Control = inst._find_unit_node(int(u["uid"]))
		var ctr = un.get_global_rect().get_center() if un != null else Vector2(-1, -1)
		print("  UID uid=%s cid=%s side=%s col=%s row=%s loc=%s center=%s" % [
			str(u["uid"]), String(u["cid"]), str(u["side"]), str(u["col"]),
			str(u["row"]), sim.loc_of(u), str(ctr)])
	for it in sim.spell_chain:
		var d: Dictionary = it
		print("  ITEM cid=%s aim_src=%s aim_tgt=%s payload=%s" % [
			String(d.get("cid", "")), str(d.get("aim_src_uid", -1)),
			str(d.get("aim_tgt_uid", -1)), str(d.get("payload", {}))])
	_shot("res://proto/_tideturner_chain.png")
	quit(0)
