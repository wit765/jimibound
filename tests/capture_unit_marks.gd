extends SceneTree
## 目视验收：单位战力角标 / 法术伤害标记。
##   proto/_marks_always.png   常驻战力（含承伤 + 「法」标记 + 增益绿标）
##   proto/_marks_changed.png  变化时才显示（未变的单位不显示角标）
##   proto/_start_might_rows.png  开始页「单位战力标记」设置行（检查换行/溢出）
## 用法（要开窗口，不能 --headless）：godot --path . --script res://tests/capture_unit_marks.gd

const AppState := preload("res://scripts/AppState.gd")


func _snap(path: String) -> void:
	await process_frame
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	AppState.pool_id = "OGN"
	AppState.might_display = "always"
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

	var units: Array = []
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		if String(cd.get("card_type", "")) == "Unit" or (cd.get("types", []) as Array).has("Unit"):
			units.append(String(c))
		if units.size() >= 2:
			break
	sim.units.clear()
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1

	# 战场 A：被法术打伤 + 承伤 + 增益（绿标）
	var u1 := {"uid": sim.uid_seq, "cid": units[0], "side": 0, "col": 3, "row": 3,
		"exhausted": false, "damage": 2, "buff_s": 2, "move_count": 0,
		"immunity": false, "immune": false, "spell_damaged": true,
		"card": sim.cards[units[0]]}
	sim.uid_seq += 1
	sim.units.append(u1)
	sim.place_unit(u1, "bf0")
	# 战场 B：白板单位（变化时模式下不应显示战力角标）
	var u2 := {"uid": sim.uid_seq, "cid": units[1], "side": 1, "col": 3, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[units[1]]}
	sim.uid_seq += 1
	sim.units.append(u2)
	sim.place_unit(u2, "bf1")
	# 战场 C：瞬息单位（青「瞬」角标）+ 承伤，验证三类标记同框不重叠
	var u3 := {"uid": sim.uid_seq, "cid": units[0], "side": 0, "col": 1, "row": 3,
		"exhausted": false, "damage": 1, "buff_s": 0, "move_count": 0,
		"immune": false, "fleeting": true, "spell_damaged": true, "gain": 2,
		"card": sim.cards[units[0]]}
	sim.uid_seq += 1
	sim.units.append(u3)
	sim.place_unit(u3, "bf0")

	inst.render()
	await create_timer(0.5).timeout
	await _snap("res://proto/_marks_always.png")

	AppState.might_display = "changed"
	inst.render()
	await create_timer(0.3).timeout
	await _snap("res://proto/_marks_changed.png")

	root.remove_child(inst)
	inst.free()
	await process_frame

	var start: Control = (load("res://scenes/Start.tscn") as PackedScene).instantiate()
	root.add_child(start)
	for i in range(4):
		await process_frame
	await _snap("res://proto/_start_might_rows.png")
	print("单位标记截图完成")
	quit(0)