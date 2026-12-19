extends SceneTree

func _init() -> void:
	var scr: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(scr)
	for i in range(10):
		await process_frame
	# 找到传奇框（_legend_frame 的 root：Start 的直接子层里第一个 TextureRect 集群）
	# 直接截图整个详情头部区域：deck_detail_box 位置往上取
	var box: Control = scr.get("deck_detail_box")
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png("res://reports/start_full.png")
	if box != null:
		print("BOX at ", box.global_position, " size ", box.size)
	print("SAVED")
	quit(0)
