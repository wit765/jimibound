extends SceneTree
## 开始页 / 传奇选择 / 编辑器截图。
## godot --path . --script res://tests/capture_start.gd

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _init() -> void:
	AppState.pool_id = "UNL"
	AppState.use_custom = false
	var packed: PackedScene = load("res://scenes/Start.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	for i in range(8):
		await process_frame
	_snap("res://proto/_start_menu.png")

	inst._new_deck()
	for i in range(6):
		await process_frame
	_snap("res://proto/_start_legends.png")

	var bundle := CardDB.bundle_of("UNL")
	var picked := {}
	for lg in DeckStore.legends(bundle):
		if String((lg as Dictionary).get("id", "")) != DeckStore.default_legend_id(bundle):
			picked = lg
			break
	if not picked.is_empty():
		var lid := String(picked.get("id", ""))
		inst._pick_legend(lid)
		for i in range(6):
			await process_frame
		_snap("res://proto/_start_editor.png")
		var deck: Array = inst.edit_deck.duplicate()
		var runes: Array = DeckStore.build_runes(bundle, inst.edit_split, lid)
		root.remove_child(inst)
		inst.free()
		await process_frame

		AppState.pool_id = "UNL"
		AppState.mode = "AI"
		AppState.use_custom = true
		AppState.deck = deck
		AppState.runes = runes
		AppState.deck_name = "截图卡组"
		AppState.legend_id = lid
		var battle: Control = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(battle)
		for i in range(8):
			await process_frame
		battle._skip_mulligan()
		for i in range(6):
			await process_frame
		_snap("res://proto/_legend_battle.png")
		root.remove_child(battle)
		battle.free()
		AppState.clear_custom()
	else:
		root.remove_child(inst)
		inst.free()
	await process_frame
	quit(0)