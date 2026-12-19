extends SceneTree

func _init() -> void:
	var start: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start)
	for i in range(12):
		await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png("res://reports/start_bright.png")
	print("SAVED")
	quit(0)
