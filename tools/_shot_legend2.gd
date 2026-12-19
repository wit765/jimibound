extends SceneTree

func _init() -> void:
	var scr: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(scr)
	for i in range(10):
		await process_frame
	var vp := root.get_viewport()
	var img: Image = vp.get_texture().get_image()
	# 详情头部：box at (404,80)，传奇框约在 (404+18, 80+?) → 裁 (390,60)-(700,420)
	var crop := img.get_region(Rect2i(390, 60, 360, 380))
	crop.resize(720, 760, Image.INTERPOLATE_NEAREST)
	crop.save_png("res://reports/legend_frame_zoom.png")
	print("SAVED")
	quit(0)
