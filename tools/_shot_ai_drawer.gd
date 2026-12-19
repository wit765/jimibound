extends SceneTree
## 截图：开始页 AI 难度抽屉（收起 / 展开两态）。
## godot --path . --script res://tools/_shot_ai_drawer.gd

const AppState := preload("res://scripts/AppState.gd")


func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE err=%d size=%s path=%s" % [img.save_png(path), str(img.get_size()), path])


func _init() -> void:
	AppState.pool_id = "OGN"
	AppState.use_custom = false
	var inst: Control = (load("res://scenes/Start.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	for i in range(10):
		await process_frame
	AppState.ai_strength = "normal"
	inst._refresh_ai_ui()
	for i in range(4):
		await process_frame
	_snap("res://proto/_ai_drawer_closed.png")
	inst._toggle_ai_drawer()
	for i in range(6):
		await process_frame
	_snap("res://proto/_ai_drawer_open.png")
	quit(0)