extends SceneTree
## VEN 卡池截图：开局调度态 + 棋盘态 + 中局态（含法术/装备打出后的装备区）。

const CARDDB := preload("res://scripts/CardDB.gd")


func _snap(path: String) -> void:
	await process_frame
	var img := root.get_texture().get_image()
	if img != null:
		img.save_png(path)
		print("CAPTURE ", path)


func _init() -> void:
	var scn: PackedScene = load("res://scenes/Battle.tscn")
	var inst = scn.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	# 切到 VEN 卡池
	inst._toggle_pool()
	await process_frame
	await process_frame
	await _snap("res://proto/_ven_preview.png")

	# 跳过调度，进主阶段
	inst._skip_mulligan()
	await process_frame
	await process_frame
	await _snap("res://proto/_ven_board.png")

	# 中局：让 AI 走若干步，验证战报与装备区排版
	for i in range(40):
		var a2: Dictionary = inst.sim.plan_action(int(inst.sim.side))
		inst.sim.apply_action(a2)
		if inst.sim.turn >= 5:
			break
	inst.render()
	inst.queue_redraw()
	for i in range(5):
		await process_frame
	await _snap("res://proto/_ven_mid.png")

	root.remove_child(inst)
	quit()
