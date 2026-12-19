extends SceneTree
## 验收卡套（手牌背面 / 牌堆堆叠）与积分轨道：导出 0 分态与 3:5 中局态两张图。
## 用法：godot --path . --script res://tests/capture_rail.gd

func _snap(p: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(p)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), p])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _init() -> void:
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	await _frames(8)
	inst._skip_mulligan()
	await _frames(4)

	inst.sim.ps[0]["score"] = 0
	inst.sim.ps[1]["score"] = 0
	inst.render()
	await _frames(4)
	_snap("res://proto/_rail_0.png")

	# 中局：3 : 5，验证点亮高度、两枚棋子落点与同分并排
	inst.sim.ps[0]["score"] = 3
	inst.sim.ps[1]["score"] = 5
	inst.render()
	await _frames(4)
	_snap("res://proto/_rail_35.png")

	# 同分：验证两枚棋子并排不重叠
	inst.sim.ps[0]["score"] = 6
	inst.sim.ps[1]["score"] = 6
	inst.render()
	await _frames(4)
	_snap("res://proto/_rail_66.png")

	# 终局：8 分满轨
	inst.sim.ps[0]["score"] = 8
	inst.sim.ps[1]["score"] = 7
	inst.render()
	await _frames(4)
	_snap("res://proto/_rail_87.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
