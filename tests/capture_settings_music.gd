extends SceneTree
## 设置抽屉音乐区块视觉验收。
## godot --path . --script res://tests/capture_settings_music.gd

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var start: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start)
	for i in range(6):
		await process_frame
	start._toggle_settings_drawer()
	start._set_settings_tab("music")
	for i in range(6):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://build/settings_music.png")
	print("SNAP settings_music size=", img.get_size())
	quit()