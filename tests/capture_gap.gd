extends SceneTree
## 验收：补全 63 张卡后，编辑器卡池能否正常渲染新卡（含异画多版本）。
## 用法：godot --path . --script res://tests/capture_gap.gd
##   ⚠ 必须窗口模式（不要加 --headless），否则 root.get_texture() 为 null。
## 产物：proto/_gap_editor.png（搜索「星籁歌姬」：4 个印刷版并列）

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")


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
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame

	var bundle := CARDDB.bundle_of("ALL")
	var legend := DeckStore.default_legend(bundle)
	var lid := String(legend.get("id", ""))
	var deck: Array = DeckStore.auto_deck(bundle, lid)
	var rec := {
		"name": "补全验收", "pool": "ALL", "legend": lid,
		"hero": String(DeckStore.hero_for_deck(bundle, lid, "").get("id", "")),
		"deck": deck, "runes": DeckStore.auto_runes(bundle, deck, lid),
		"allow_hero": true, "sideboard": [],
		"battlefields": DeckStore.default_battlefields(bundle, 3, "normal"),
	}
	inst._open_editor(rec, false, "")
	await process_frame
	await process_frame
	await process_frame

	# 搜索「金克丝」：当前传奇「暴走萝莉」是混沌/炽烈身份，可列出
	# ogn-202（基础）/ ogn-202b（新增异画）/ arc-005（新增礼盒版）三版
	inst.edit_search.text = "金克丝"
	inst._on_search_changed("金克丝")
	await process_frame
	await process_frame
	await process_frame
	await _snap("res://proto/_gap_editor.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
