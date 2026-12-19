extends SceneTree
## 截图：已装配装备跟随宿主（放置 → 移动后）。
## godot --path . --script res://tools/_shot_gear_follow.gd

const AppState := preload("res://scripts/AppState.gd")


func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE err=%d path=%s" % [img.save_png(path), path])


func _init() -> void:
	AppState.pool_id = "OGN"
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	for i in range(10):
		await process_frame
	inst._skip_mulligan()
	for i in range(4):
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
		if unit_cid == "" and ((cd.get("types", []) as Array).has("Unit") \
				or String(cd.get("card_type", "")) == "Unit"):
			unit_cid = String(c)
		if gear_cid == "" and ((cd.get("types", []) as Array).has("Gear") \
				or (cd.get("types", []) as Array).has("Equipment") \
				or String(cd.get("card_type", "")) == "Gear"):
			gear_cid = String(c)
	var u := {"uid": sim.uid_seq, "cid": unit_cid, "side": 0, "col": 3, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[unit_cid]}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, "bf0")
	(sim.gear[0] as Array).append({"uid": sim.uid_seq, "cid": gear_cid, "side": 0,
		"host_uid": int(u["uid"]), "exhausted": false, "deployed": false,
		"empowered": 0, "token": false})
	sim.uid_seq += 1
	inst.render()
	for i in range(6):
		await process_frame
	_snap("res://proto/_gear_follow_bf0.png")
	sim.move_unit_loc(int(u["uid"]), "base")
	u["exhausted"] = false
	inst.render()
	for i in range(6):
		await process_frame
	_snap("res://proto/_gear_follow_bf1.png")
	quit(0)