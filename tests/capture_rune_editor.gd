extends SceneTree
## 卡组编辑器符文区视觉验收：各领域图标是否都能显示。
## godot --path . --script res://tests/capture_rune_editor.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const START := preload("res://scenes/Start.tscn")
const TMP := "user://_tmp_rune_capture.json"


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

	# 翠意 + 混沌身份（疾风剑豪 OGN-259），复现用户截图
	var lid := "ogn-259-298"
	var rec := {
		"name": "符文验收",
		"legend": lid,
		"deck": DeckStore.auto_deck(inst.bundle, lid),
		"runes": [],
		"sideboard": [],
		"battlefields": [],
	}
	rec["runes"] = DeckStore.auto_runes(inst.bundle, rec["deck"], lid)
	inst._open_editor(rec, false, "")
	for i in range(6):
		await process_frame
	_snap("res://proto/_rune_after.png")
	print("INFO identity=%s split=%s" % [str(inst.edit_identity), str(inst.edit_split)])

	# 六个领域逐一检查卡图：默认身份之外的颜色也必须能取到
	for d in ["fury", "calm", "mind", "body", "chaos", "order"]:
		var tex: Texture2D = DeckStore.rune_thumb_for(inst.bundle, d, lid)
		var src := DeckStore._rune_source(inst.bundle, d, lid)
		print("INFO domain=%-6s tex=%-5s srcId=%-18s thumb=%s" % [
			d, "OK" if tex != null else "NULL",
			String(src.get("id", "")), String(src.get("thumb", ""))])

	root.remove_child(inst)
	inst.free()
	await process_frame
	_cleanup()
	quit(0)
