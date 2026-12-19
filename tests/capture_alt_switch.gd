extends SceneTree
## 异画切换视觉验收：同名不同编号 / 不同颜色的卡分行显示，切换只改同号那一行。
## godot --path . --script res://tests/capture_alt_switch.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const START := preload("res://scenes/Start.tscn")
const TMP := "user://_tmp_alt_capture.json"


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

	var rec := {
		"name": "异画切换验收",
		"legend": DeckStore.default_legend_id(inst.bundle),
		"deck": [
			# 阿狸 SFD-227 灵光（星标版）
			"sfd-227-star-221", "sfd-227-star-221", "sfd-227-star-221",
			# 同名但 OGN-066 翠意 —— 另一张卡
			"ogn-066a-298", "ogn-066a-298",
			# 亚索 SFD-235 混沌 / OGN-076 翠意
			"sfd-235-star-221", "sfd-235-star-221",
			"ogn-076a-298", "ogn-076a-298",
		],
		"sideboard": [],
		"runes": [],
	}
	inst.selected_name = rec["name"]
	inst.deck_records = [rec]
	inst._refresh_deck_detail()
	for i in range(4):
		await process_frame
	_snap("res://proto/_alt_before.png")

	# 选缩略图差异明显的 OGN-076 翠意亚索，肉眼能看出换了印刷；
	# 同名的 SFD-235 混沌亚索那一行应保持不动。
	inst._detail_cycle_alt("ogn-076a-298", false)
	for i in range(4):
		await process_frame
	_snap("res://proto/_alt_after.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	_cleanup()
	quit(0)
