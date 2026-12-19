extends SceneTree
## 副标题 / 传奇 / 英雄异画视觉验收：
##  1) 卡组详情页：传奇行、英雄行都出现 ⟳，点击后卡图确实换成另一版印刷；
##  2) 传奇选择弹层：愁云使者一行有「⟳ 切换异画」，切换后印刷序号 / 卡号改变；
##  3) 编辑器卡池搜「薇古丝」：不同副标题的卡各自成行，UNL 版不再消失。
## godot --path . --script res://tests/capture_subtitle_variants.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const START := preload("res://scenes/Start.tscn")
const TMP := "user://_tmp_subtitle_capture.json"


func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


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
	await _frames(8)

	# ---- 1. 卡组详情页：虚空掠夺者（传奇 3 印刷，英雄 3 印刷）----
	var lid := "unl-201-219"
	var deck := DeckStore.auto_deck(inst.bundle, lid)
	var rec := {
		"name": "副标题验收",
		"legend": lid,
		"hero": "unl-119-219",
		"deck": deck,
		"runes": DeckStore.auto_runes(inst.bundle, deck, lid),
		"sideboard": [],
		"battlefields": [],
	}
	inst.selected_name = rec["name"]
	inst.deck_records = [rec]
	inst._refresh_deck_detail()
	await _frames(4)
	_snap("res://proto/_sub_detail.png")
	print("INFO detail legend=%s hero=unl-119-219" % lid)

	inst._detail_cycle_legend(lid)
	await _frames(4)
	_snap("res://proto/_sub_detail_legend_alt.png")
	var lid_now := String(inst._current_record().get("legend", lid))
	print("INFO legend after=%s" % lid_now)

	inst._detail_cycle_hero("unl-119-219", lid_now)
	await _frames(4)
	_snap("res://proto/_sub_detail_hero_alt.png")
	print("INFO hero after=%s" % String(inst._current_record().get("hero", "")))

	# ---- 2. 传奇选择弹层 ----
	inst._show_legend_picker()
	inst.legend_search_txt = "愁云"
	inst._refresh_legend_picker()
	await _frames(4)
	_snap("res://proto/_sub_legend_picker.png")
	for lg in DeckStore.legends(inst.bundle):
		var d: Dictionary = lg
		if String(d.get("name", "")) == "愁云使者":
			print("INFO gloom alts=%s" % str(d.get("alts", [])))
			inst._cycle_legend_row(String(d.get("id", "")), d.get("alts", []))
			break
	await _frames(4)
	_snap("res://proto/_sub_legend_picker_alt.png")

	# ---- 3. 编辑器卡池：薇古丝 ----
	inst._close_legend_picker()
	inst._open_editor(rec, false, "")
	await _frames(4)
	inst.edit_search.text = "薇古丝"
	inst._refresh_editor_cards()
	await _frames(4)
	_snap("res://proto/_sub_pool_vex.png")
	var vex_rows: Array = []
	for c in DeckStore.card_pool(inst.bundle, inst.edit_legend_id,
			inst.edit_allow_hero, inst.format):
		if String((c as Dictionary).get("name", "")) == "薇古丝":
			vex_rows.append(String((c as Dictionary).get("id", "")))
	print("INFO pool vex=%s" % str(vex_rows))

	root.remove_child(inst)
	inst.free()
	await process_frame
	_cleanup()
	quit(0)
