extends SceneTree
## 渲染开始页「编辑卡组」概览（放大版）与「统计」仪表盘，导出两张 PNG 供肉眼验收。
## 用法：godot --headless --path . --script res://tests/capture_start_detail.gd
## 产物：proto/_start_overview.png（列表概览，图片+文字已放大）
##       proto/_start_stats.png（统计仪表盘）

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const StartScreen := preload("res://scripts/StartScreen.gd")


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

	# 注入一套真实卡组（ALL 默认传奇），确保概览能渲染出传奇大图 + 列表/统计。
	var bundle := CARDDB.bundle_of("ALL")
	var legend := DeckStore.default_legend(bundle)
	var lid := String(legend.get("id", ""))
	var deck: Array = DeckStore.auto_deck(bundle, lid)
	var runes: Array = DeckStore.auto_runes(bundle, deck, lid)
	var rec := {
		"name": "验收卡组A", "pool": "ALL", "legend": lid,
		"deck": deck, "runes": runes, "allow_hero": true, "sideboard": [],
		"battlefields": DeckStore.default_battlefields(bundle, 3, "normal"),
	}
	inst.deck_records = [rec]
	inst.selected_name = "验收卡组A"
	inst._refresh_menu()
	await process_frame
	await process_frame
	await process_frame

	# ---- 快照 1：列表概览（图片+文字放大版）----
	await _snap("res://proto/_start_overview.png")

	# ---- 切换到统计标签页并刷新 ----
	inst.detail_tab = "stats"
	inst._refresh_deck_detail()
	await process_frame
	await process_frame
	await process_frame
	await _snap("res://proto/_start_stats.png")

	# ---- 隔离渲染完整仪表盘（不被面板高度裁切），验证领域构成/关键词面板 ----
	var dash: Control = inst._build_stats_dashboard(bundle, deck, lid, runes)
	var holder := PanelContainer.new()
	var sb: StyleBox = inst._sb(Color(0.05, 0.09, 0.16, 1.0), Color(0.35, 0.45, 0.60, 1.0), 1, 14)
	holder.add_theme_stylebox_override("panel", sb)
	holder.custom_minimum_size = Vector2(1180, 980)
	holder.size = Vector2(1180, 980)
	holder.add_child(dash)
	root.add_child(holder)
	await process_frame
	await process_frame
	await process_frame
	await process_frame
	await _snap("res://proto/_start_stats_full.png")

	root.remove_child(holder)
	holder.free()
	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
