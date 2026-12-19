extends SceneTree
## 战斗结算预览截图：人类守方 6 战力 vs AI 攻方 7 战力。
## godot --path . --script res://tests/capture_combat_confirm.gd

const HIGH_CID := "ogn-001-298"


func _snap(name: String, n: Node) -> void:
	for i in range(5):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://build/%s.png" % name)
	print("SNAP %s size=%s" % [name, str(img.get_size())])


func _add(sim: Variant, side: int, col: int, buff: int) -> Dictionary:
	var u: Dictionary = {"uid": int(sim.uid_seq), "cid": HIGH_CID, "side": side,
		"col": col, "row": int(sim.BF_ROW), "exhausted": false, "damage": 0,
		"buff_s": buff, "move_count": 0, "immune": false,
		"card": sim.cards[HIGH_CID], "empowered": 0}
	sim.uid_seq += 1
	(sim.units as Array).append(u)
	return u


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
	sim.mode = "AI"
	sim.side = 1
	sim.phase = "MAIN"
	sim.winner = -1
	sim.ai_both_sides = false
	sim.ui_reactions = true
	sim.damage_assign_ui = true
	sim.units.clear()
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_counter = {}
	sim.spell_chain = []
	sim.pending_damage = {}
	_add(sim, 0, 2, 1)  # 守方 6
	_add(sim, 1, 0, 2)  # 攻方 7
	sim.recompute_control()
	var A: Array = sim.units_in_bf(1, 0)
	var D: Array = sim.units_in_bf(0, 0)
	var ctx := {"bf": 0, "atk": 1, "def": 0, "ap": 7, "dp": 6,
		"snap_a": A.duplicate(), "snap_d": D.duplicate(), "A": A, "D": D}
	sim._begin_damage_assignment(ctx)
	battle.render()
	await _snap("combat_confirm", root)
	print("DONE")
	quit()