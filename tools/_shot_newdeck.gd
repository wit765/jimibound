extends SceneTree
const DeckStore := preload("res://scripts/DeckStore.gd")

func _init() -> void:
	DeckStore._file_override = "user://decks_test.json"
	var da := DirAccess.open("user://")
	for sf in ["decks_test.json", "decks_test.json.bak", "decks_test.json.tmp"]:
		if da.file_exists(sf):
			da.remove(sf)
	var scr: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(scr)
	for i in range(10):
		await process_frame
	scr._toggle_deck_drawer()   # 打开选择卡组抽屉
	for i in range(4):
		await process_frame
	scr._new_deck()             # 抽屉里点「＋ 新建卡组」→ 传奇选择层
	for i in range(6):
		await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png("res://reports/newdeck_layer.png")
	print("SAVED legend_visible=", scr.legend_pick.visible, " drawer_visible=", scr.deck_drawer.visible)
	quit(0)
