extends SceneTree
## 纳什男爵「超编异画」视觉验收：3 个印刷循环切换，确认 UNL-238/219 能切到。
## 输出 res://proto/_baron_0.png / _baron_1.png / _baron_2.png
## Godot_v4.7.2-stable_win64_console.exe --path . --script res://tests/capture_alt_overnumbered.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const START := preload("res://scenes/Start.tscn")
const TMP := "user://_tmp_baron_capture.json"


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
		"name": "纳什男爵异画验收",
		"legend": DeckStore.default_legend_id(inst.bundle),
		"deck": ["unl-147-219", "unl-147-219", "unl-147-219"],
		"sideboard": [],
		"runes": [],
	}
	inst.selected_name = rec["name"]
	inst.deck_records = [rec]
	inst._refresh_deck_detail()
	for i in range(4):
		await process_frame

	var seen: Array = []
	var cur := "unl-147-219"
	for step in range(3):
		seen.append(cur)
		print("BARON step=%d id=%s group=%s key=%s" % [step, cur,
			str(DeckStore.print_group(inst.bundle, cur)),
			DeckStore.print_group_key(inst.bundle, cur)])
		_snap("res://proto/_baron_%d.png" % step)
		inst._detail_cycle_alt(cur, false)
		for i in range(4):
			await process_frame
		# 切换后 deck_records 会整体重载，必须从实例重新取当前印刷
		cur = ""
		for r in inst.deck_records:
			if String((r as Dictionary).get("name", "")) == rec["name"]:
				cur = String(((r as Dictionary).get("deck", []) as Array)[0])
				break
		if cur == "":
			break

	# 走完一整圈应回到起始印刷
	var back := cur
	print("BARON loop-back=%s seen=%s" % [back, str(seen)])
	var ok := seen.has("unl-147-219") and seen.has("unl-147a-219") \
			and seen.has("unl-238-219") and back == "unl-147-219"
	print("BARON RESULT %s" % ("PASS" if ok else "FAIL"))

	root.remove_child(inst)
	inst.free()
	await process_frame
	_cleanup()
	quit(0 if ok else 1)
