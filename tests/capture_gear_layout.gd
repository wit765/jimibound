extends SceneTree
## 基地单位/装备布局截图：双方各 3 单位 + 3 装备，检查装备区与符文区是否冲突。
## godot --path . --script res://tests/capture_gear_layout.gd

const UNIT_CID := "ogn-001-298"
const GEAR_CID := "ogn-204-298"


func _snap(name: String, n: Node) -> void:
	for i in range(5):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://build/%s.png" % name)
	print("SNAP %s size=%s" % [name, str(img.get_size())])


func _add_unit(sim: Variant, side: int, col: int, row: int) -> void:
	sim.units.append({"uid": int(sim.uid_seq), "cid": UNIT_CID, "side": side,
		"col": col, "row": row, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": sim.cards[UNIT_CID],
		"empowered": 0})
	sim.uid_seq += 1


func _add_gear(sim: Variant, side: int, n: int) -> void:
	for i in range(n):
		(sim.gear[side] as Array).append({"uid": int(sim.uid_seq),
			"cid": GEAR_CID, "side": side, "deployed": false,
			"host_uid": -1, "exhausted": false, "empowered": 0,
			"card": sim.cards[GEAR_CID]})
		sim.uid_seq += 1


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	var timer: Variant = battle.get("ai_timer")
	if timer != null:
		timer.stop()
	battle._skip_mulligan()
	var sim: Variant = battle.sim
	sim.mode = "hotseat"
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	sim.units.clear()
	sim.gear = [[], []]
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_counter = {}
	sim.spell_chain = []
	# 我方基地单位（部署行 5）/ 敌方基地单位（部署行 1）
	_add_unit(sim, 0, 1, 5)
	_add_unit(sim, 0, 2, 5)
	_add_unit(sim, 0, 3, 5)
	_add_unit(sim, 1, 1, 1)
	_add_unit(sim, 1, 2, 1)
	_add_unit(sim, 1, 3, 1)
	_add_gear(sim, 0, 3)
	_add_gear(sim, 1, 3)
	sim.recompute_control()
	battle.render()
	await _snap("gear_layout", root)
	print("DONE")
	quit()