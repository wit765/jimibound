extends SceneTree
## 渲染「编辑卡组」编辑器（整体加大 / 低密度版），导出 PNG 供肉眼验收。
## 用法：godot --path . --script res://tests/capture_editor.gd
##   ⚠ 必须窗口模式（不要加 --headless）：dummy renderer 下 root.get_texture() 为 null。
## 产物：proto/_editor.png

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")


func _find_scrolls(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is ScrollContainer:
			out.append(c)
		_find_scrolls(c, out)


func _snap(path: String) -> void:
	await process_frame
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame

	var inst: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	# 固定 1920×1080 便于按设计尺寸验收（窗口自适应由 DisplayFit 处理）
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame

	# 注入一套真实卡组并打开编辑器（编辑器内容 = 英雄区 + 卡池单列大卡 + 右栏统计）
	var bundle := CARDDB.bundle_of("ALL")
	var legend := DeckStore.default_legend(bundle)
	var lid := String(legend.get("id", ""))
	var deck: Array = DeckStore.auto_deck(bundle, lid)
	var rec := {
		"name": "验收卡组A", "pool": "ALL", "legend": lid,
		"hero": String(DeckStore.hero_for_deck(bundle, lid, "").get("id", "")),
		"deck": deck, "runes": DeckStore.auto_runes(bundle, deck, lid),
		"allow_hero": true, "sideboard": [],
		"battlefields": DeckStore.default_battlefields(bundle, 3, "normal"),
	}
	inst._open_editor(rec, false, "")
	await process_frame
	await process_frame
	await process_frame
	await process_frame
	await _snap("res://proto/_editor.png")

	# 右栏滚到底，确认放大后的动作按钮 / 校验文案也完整、不横向溢出
	var scrolls: Array = []
	_find_scrolls(inst.editor, scrolls)
	for s in scrolls:
		if (s as ScrollContainer).global_position.x > 1100.0:
			(s as ScrollContainer).scroll_vertical = 100000
	await process_frame
	await process_frame
	await process_frame
	await _snap("res://proto/_editor_right_bottom.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
