extends SceneTree
## 目视验收：单位 / 装备 / 符文统一到中间尺寸（106×146）。
##   proto/_sizes_board.png  棋盘：战场单位 + 基地单位 + 装备 + 符文同屏
## 用法（要开窗口，不能 --headless）：godot --path . --script res://tests/capture_card_sizes.gd

const AppState := preload("res://scripts/AppState.gd")


func _snap(path: String) -> void:
	await process_frame
	var img: Image = root.get_texture().get_image()
	print("CAPTURE err=", img.save_png(path), " ", path)


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	AppState.pool_id = "SFD"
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
	sim.units.clear()
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1

	# 找单位牌与装备牌
	var unit_ids: Array = []
	var gear_ids: Array = []
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		var ct := String(cd.get("card_type", ""))
		var types: Array = cd.get("types", []) as Array
		if ct == "Unit" or types.has("Unit"):
			unit_ids.append(String(c))
		elif ct == "Gear" or types.has("Gear"):
			gear_ids.append(String(c))
		if unit_ids.size() >= 2 and gear_ids.size() >= 2:
			break

	for i in range(mini(2, unit_ids.size())):
		var u := {"uid": sim.uid_seq, "cid": unit_ids[i], "side": 0, "col": 3, "row": 3,
			"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
			"immune": false, "card": sim.cards[unit_ids[i]]}
		sim.uid_seq += 1
		sim.units.append(u)
		sim.place_unit(u, "base" if i == 1 else "bf0")
	# 放两件装备到基地装备区
	for i in range(mini(2, gear_ids.size())):
		sim.gear[0].append({"uid": sim.gear_uid_seq, "cid": gear_ids[i],
			"exhausted": false, "empowered": 0})
		sim.gear_uid_seq += 1

	inst.render()
	await create_timer(0.5).timeout
	await _snap("res://proto/_sizes_board.png")
	print("尺寸截图完成")
	quit(0)