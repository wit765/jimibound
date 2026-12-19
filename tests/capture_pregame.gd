extends SceneTree
## 战前准备（选战场 / 定先后手）+ 新符文栏布局的视觉验收。
## 用法：godot --path . --script res://tests/capture_pregame.gd
## 产出：proto/_pre_step1.png / _pre_step2.png / _pre_flip.png / _battle_new.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "normal"
	AppState.mode = "AI"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "测试卡组"
	AppState.battlefields = DeckStore.default_battlefields(bundle, 3, "normal")
	AppState.opp_battlefields = []
	AppState.pregame_pending = true
	AppState.skip_pregame = false

	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await _wait(10)
	print("INFO step1 cands=%d opp=%d" % [
		inst.pregame_candidates.size(), inst.pregame_opp_candidates.size()])
	await _wait(6)
	_shot("res://proto/_pre_step1.png")

	# 选第 1 张 → 确认
	var pick_id := String((inst.pregame_candidates[0] as Dictionary).get("id", ""))
	inst._pregame_choose(pick_id)
	await _wait(4)
	_shot("res://proto/_pre_step1_pick.png")
	inst._pregame_confirm()
	await _wait(8)
	_shot("res://proto/_pre_step2.png")

	inst._pregame_flip()
	for i in range(500):
		await process_frame
		if inst.pregame_first_side >= 0:
			break
	await _wait(30)
	_shot("res://proto/_pre_flip.png")
	print("INFO first_side=%d first=%d" % [inst.pregame_first_side, inst.pregame_first_side])

	inst._pregame_start()
	await _wait(120)
	print("INFO sim bf0=%s bf1=%s first=%d phase=%s side=%d" % [
		inst.sim.bf_label(0), inst.sim.bf_label(1), inst.sim.first_side,
		inst.sim.phase, inst.sim.side])
	inst._skip_mulligan()
	await _wait(420)
	# 让 AI 走完一回合，对手符文栏才有内容可看
	inst._end_turn_pressed()
	await _wait(900)
	print("INFO rune field=%d deck=%d slots=%d foe=%d" % [
		(inst.sim.ps[0]["rune_field"] as Array).size(),
		(inst.sim.ps[0]["rune_deck"] as Array).size(),
		inst.rune_field_box.get_child_count(), inst.foe_rune_field.get_child_count()])
	_shot("res://proto/_battle_new.png")
	_shot("res://proto/_battle_new_foe.png")
	var img: Image = root.get_texture().get_image()
	var bottom := img.get_region(Rect2i(0, 560, 1380, 520))
	bottom.save_png("res://proto/_battle_new_bottom.png")
	var top := img.get_region(Rect2i(600, 96, 1320, 300))
	top.save_png("res://proto/_battle_new_top.png")
	print("CAPTURE crops ok")
	quit(0)
