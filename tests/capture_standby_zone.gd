extends SceneTree
## 待命区视觉验收：选中带 [待命] 的牌 + 长按预览/撤回窗，各存一张截图。
## godot --path . --script res://tests/capture_standby_zone.gd

const AppState := preload("res://scripts/AppState.gd")
const AMBUSH_CID := "ogn-197-298"
const ALLY_CID := "ogn-001-298"


func _snap(name: String, n: Node) -> void:
	for i in range(5):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://build/%s.png" % name)
	print("SNAP %s size=%s" % [name, str(img.get_size())])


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
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_alt_play = {}
	sim.units.clear()
	sim.ambush = [[], []]
	sim.ambush_turn = [[], []]
	sim.ambush_loc = [[], []]
	sim.ambush_paid = [[], []]
	sim.units.append({"uid": int(sim.uid_seq), "cid": ALLY_CID, "side": 0,
		"col": 2, "row": int(sim.BF_ROW), "exhausted": false, "damage": 0,
		"buff_s": 0, "move_count": 0, "immune": false,
		"card": sim.cards.get(ALLY_CID, {}), "empowered": 0})
	sim.uid_seq += 1
	sim.recompute_control()
	sim.ps[0]["hand"] = [AMBUSH_CID]
	var runes: Array = []
	for i in range(6):
		runes.append({"domain": "chaos", "exhausted": false})
	sim.ps[0]["rune_field"] = runes
	battle.render()
	battle._on_hand(0)
	battle.render()
	await _snap("standby_select", root)
	# 长按预览 + 撤回按钮
	battle._on_standby_zone_pressed(0)
	await process_frame
	battle._show_standby_preview(0, 0)
	await _snap("standby_preview", root)
	print("DONE")
	quit()