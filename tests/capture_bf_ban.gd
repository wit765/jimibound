extends SceneTree
## 战场禁卡视觉验收：正常模式下默认战场不含禁卡、选择弹窗里禁卡灰显不可选。
## godot --path . --script res://tests/capture_bf_ban.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const START := preload("res://scenes/Start.tscn")
const TMP := "user://_tmp_bf_capture.json"


func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _cleanup() -> void:
	DeckStore._file_override = ""
	var dir := DirAccess.open("user://")
	if dir != null:
		for suffix in ["", ".bak", ".tmp"]:
			var p: String = TMP + String(suffix)
			if FileAccess.file_exists(p):
				dir.remove(p)


func _init() -> void:
	_cleanup()
	DeckStore._file_override = TMP
	var inst: Control = (START as PackedScene).instantiate()
	root.add_child(inst)
	for i in range(8):
		await process_frame

	inst.format = "normal"
	var lid := DeckStore.default_legend_id(inst.bundle)
	var deck := DeckStore.auto_deck(inst.bundle, lid, "normal")
	var bfs := DeckStore.default_battlefields(inst.bundle, 3, "normal")
	var rec := {
		"name": "战场禁卡验收", "legend": lid, "deck": deck,
		"runes": DeckStore.auto_runes(inst.bundle, deck, lid),
		"battlefields": bfs, "sideboard": [],
	}
	inst._open_editor(rec, false, "")
	for i in range(5):
		await process_frame
	_snap("res://proto/_bf_editor.png")
	print("INFO normal_bfs=%s" % str(bfs))

	inst._open_bf_picker(0)
	for i in range(5):
		await process_frame
	# 把列表滚到第一张禁卡，让灰显状态进入画面
	var scroll: ScrollContainer = null
	var stack: Array = [inst.bf_pick_panel]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is ScrollContainer:
			scroll = n as ScrollContainer
			break
		for c in n.get_children():
			stack.append(c)
	if scroll != null:
		for l in inst.bf_pick_panel.find_children("*", "Label", true, false):
			if String((l as Label).text).begins_with("禁 · "):
				var y := (l as Label).get_global_position().y - scroll.get_global_position().y
				scroll.scroll_vertical = maxi(0, int(y) - 160)
				print("INFO first_banned_y=%d scroll=%d" % [int(y), scroll.scroll_vertical])
				break
	for i in range(4):
		await process_frame
	_snap("res://proto/_bf_picker.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	_cleanup()
	quit(0)
