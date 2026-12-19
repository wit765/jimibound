extends SceneTree
## 目视验收：基地 → 战场 A 的移动飞卡动画。跑一遍并导出 3 张 PNG：
##   proto/_move_anim_before.png  移动前（单位在基地）
##   proto/_move_anim_flight.png  飞行中（飞卡在原位置与新位置之间）
##   proto/_move_anim_after.png   落位后（贴到战场、飞卡已收）
## 用法（要开窗口，不能 --headless）：godot --path . --script res://tests/capture_move_anim.gd

const AppState := preload("res://scripts/AppState.gd")


func _snap(path: String) -> void:
	await process_frame
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	AppState.pool_id = "OGN"
	await process_frame
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	for i in range(4):
		await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	sim.fx_clear()
	inst.fx_open = false

	var cid := ""
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		if String(cd.get("card_type", "")) == "Unit" or (cd.get("types", []) as Array).has("Unit"):
			cid = String(c)
			break

	sim.units.clear()
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	var u := {"uid": sim.uid_seq, "cid": cid, "side": 0, "col": 3, "row": sim.DEPLOY[0],
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid]}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, "base")
	inst.render()
	await _snap("res://proto/_move_anim_before.png")

	sim.move_unit_loc(int(u["uid"]), "bf0")
	inst.render()
	await create_timer(0.12).timeout
	await _snap("res://proto/_move_anim_flight.png")
	await create_timer(0.70).timeout
	await _snap("res://proto/_move_anim_after.png")
	print("移动动画截图完成")
	quit(0)