extends SceneTree
## 英雄区真实 UI 验收：实例化 Start.tscn → 打开卡组编辑器 → 打开更换英雄弹层 → 截图。
## 同时验证「弹层只出现同名英雄」与切换后英雄槽的变化。
## godot --path . --script res://tools/_shot_editor_hero.gd

const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

func _snap(path: String) -> bool:
	var vp := root.get_viewport()
	var tex := vp.get_texture()
	if tex == null:
		print("SNAP SKIP (no viewport texture): ", path)
		return false
	var img := tex.get_image()
	if img == null:
		print("SNAP SKIP (no image): ", path)
		return false
	img.save_png(path)
	print("SAVED ", path)
	return true

func _init() -> void:
	DeckStore._file_override = "user://decks_hero_ui_test.json"
	var da := DirAccess.open("user://")
	for f in ["decks_hero_ui_test.json", "decks_hero_ui_test.json.bak",
			"decks_hero_ui_test.json.tmp"]:
		if da.file_exists(f):
			da.remove(f)
	var scr: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(scr)
	for i in range(8):
		await process_frame
	var b: Dictionary = scr.bundle
	var deck := DeckStore.auto_deck(b, "", "normal")
	var rec := {
		"name": "英雄区验收", "legend": "", "hero": "",
		"deck": deck, "runes": DeckStore.auto_runes(b, deck, ""),
		"battlefields": DeckStore.default_battlefields(b, 3, "normal"),
		"sideboard": [],
	}
	scr._open_editor(rec, false, "")
	for i in range(4):
		await process_frame
	print("editor_visible=", scr.editor.visible,
		" hero_zone_rows=", scr.edit_hero_box.get_child_count(),
		" edit_hero_id=", scr.edit_hero_id,
		" candidates=", DeckStore.hero_candidates(b, "").size())
	_snap("res://reports/hero_zone_editor.png")

	scr._show_hero_picker()
	for i in range(4):
		await process_frame
	var rows: Array = scr.hero_pick_box.get_children()
	var names := {}
	for r in rows:
		var row_node := r as Control
		if row_node == null:
			continue
		# 每行是 PanelContainer；卡名在内部 VBox 的第一个 Label
		var h := row_node.get_child(0) as HBoxContainer
		if h == null:
			continue
		var col := h.get_child(1) as VBoxContainer
		if col == null:
			continue
		var lb := col.get_child(0) as Label
		if lb != null:
			names[lb.text] = true
	print("hero_pick_visible=", scr.hero_pick.visible,
		" rows=", rows.size(), " titles=", str(names.keys()))
	_snap("res://reports/hero_zone_picker.png")

	# 真实交互：切到候选里的另一张同名英雄，再回看英雄区
	var cands := DeckStore.hero_candidates(b, "")
	if cands.size() > 1:
		var other := String((cands[1] as Dictionary).get("id", ""))
		scr._pick_hero(other)
		for i in range(3):
			await process_frame
		print("after_pick edit_hero_id=", scr.edit_hero_id,
			" expected=", other, " legal=", DeckStore.hero_is_legal(b, scr.edit_hero_id, ""))
		_snap("res://reports/hero_zone_editor_after.png")
	print("DONE")
	quit(0)
