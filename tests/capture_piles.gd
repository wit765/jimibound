extends SceneTree
## 验收：右下牌堆（128×176 标准卡面）+ 传奇/英雄槽（128×176）+ 右栏去框。
## 用法：godot --path . --script res://tests/capture_piles.gd
## 产物：proto/_piles_full.png（全屏）+ proto/_piles_crop.png（右下裁切）

func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _init() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await _frames(6)
	inst._skip_mulligan()
	await _frames(4)
	var sim = inst.sim
	# 弃牌堆塞两张，验证堆顶正面显示；抽牌堆保持有牌（卡背 + 角标）
	sim.ps[0]["trash"] = ["ogn-030-298", "ogn-036-298"]
	inst.render()
	inst.queue_redraw()
	await _frames(5)
	_snap("res://proto/_piles_full.png")
	# 右下裁切：x 1360..1920, y 600..1080 —— 牌堆列 + 指令区 + 传奇/英雄
	var img: Image = root.get_texture().get_image()
	var crop := img.get_region(Rect2i(1360, 600, 560, 480))
	crop.save_png("res://proto/_piles_crop.png")
	print("CAPTURE crop saved")
	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
