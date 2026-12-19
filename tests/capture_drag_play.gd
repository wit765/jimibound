extends SceneTree
## 视觉验收：单位牌「拖曳打出」的完整链路。
## 用法：godot --path . --script res://tests/capture_drag_play.gd
## 产出：proto/_drag_before.png / _drag_moving.png / _drag_over.png / _drag_after.png

const AppState := preload("res://scripts/AppState.gd")

var inst: Control


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _snap(p: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(p)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), p])


## 画布坐标 → viewport 坐标（与 BattleScreen._event_pos 的逆变换对应）。
func _vp(p: Vector2) -> Vector2:
	return inst.get_global_transform_with_canvas() * p


func _mouse_at(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	var v := _vp(p)
	ev.position = v
	ev.global_position = v
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.pressed = pressed
	root.push_input(ev)
	await _frames(3)


func _move_to(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	var v := _vp(p)
	ev.position = v
	ev.global_position = v
	ev.relative = Vector2(1, 1)
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(ev)
	await _frames(3)


func _card_center(i: int) -> Vector2:
	var card := inst.hand_box.get_child(i) as Control
	return card.get_global_transform_with_canvas() * (card.size * 0.5)


func _init() -> void:
	inst = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	await _frames(8)
	inst._skip_mulligan()
	await _frames(4)

	# 直接设定偏好（_ready 里 load_settings() 已跑过，这里覆盖为拖曳）
	AppState.play_mode = "drag"
	inst._sync_play_mode_btn()
	# 保证有足够法力让第一张单位牌真的能打出
	inst.sim.add_resource(0, 8, 0)
	inst.render()
	await _frames(4)

	var hand: Array = inst.sim.ps[0]["hand"]
	var idx := -1
	for i in range(hand.size()):
		var cid := String(hand[i])
		if not inst.sim.is_spell(cid) and String(inst.sim.play_block_reason(0, cid)) == "" \
				and not bool(inst.sim.eff_of(cid).get("haste", false)):
			idx = i
			break
	print("INFO phase=%s side=%d hand=%d unit_idx=%d mode=%s human=%s" % [
		inst.sim.phase, inst.sim.side, hand.size(), idx,
		AppState.play_mode, str(inst._human_turn())])
	if idx < 0:
		print("INFO 没有可打出的单位牌，只截图初始态")
		_snap("res://proto/_drag_before.png")
		root.remove_child(inst)
		inst.free()
		await process_frame
		quit(0)
		return

	var cid := String(hand[idx])
	var before_n: int = hand.size()
	var before_units: int = inst.sim.units.size()
	_snap("res://proto/_drag_before.png")

	var from := _card_center(idx)
	await _mouse_at(from, true)
	# 先挪到棋盘中间的无效区，越过阈值触发拖影
	await _move_to(Vector2(700.0, 300.0))
	print("INFO after_press active=%s pending=%d ghost=%s" % [
		str(inst.drag_active), inst.drag_pending.size(),
		str(inst.drag_ghost != null and is_instance_valid(inst.drag_ghost))])
	_snap("res://proto/_drag_moving.png")

	# 拖到我方基地中心：金色落点框应出现
	var base_center := Vector2(inst.BOARD_X + 7.0 * inst.CELL_W * 0.5,
		(inst._row_y(4) + inst._row_y(6) + inst._row_h(6)) * 0.5)
	await _move_to(base_center)
	var t: Dictionary = inst._drop_target(base_center)
	print("INFO over_base target=%s marker=%s selected_hand=%d ghost=%s" % [
		str(t.get("name", "")),
		str(inst.drop_marker != null and inst.drop_marker.visible), inst.selected_hand,
		str(inst.drag_ghost.position if inst.drag_ghost != null else Vector2.ZERO)])
	var vis: Array = []
	for ch in inst.hand_box.get_children():
		var cb := ch as Control
		vis.append("%s:%s:%s" % [str(cb.visible), str(cb.position.x), str(cb.modulate.a)])
	print("INFO hand_children=%d :: %s" % [inst.hand_box.get_child_count(), str(vis)])
	_snap("res://proto/_drag_over.png")

	await _mouse_at(base_center, false)
	await _frames(6)
	var after_n: int = (inst.sim.ps[0]["hand"] as Array).size()
	print("INFO after_drop cid=%s hand %d->%d active=%s unit_count=%d->%d hint=%s" % [
		cid, before_n, after_n, str(inst.drag_active), before_units,
		inst.sim.units.size(), inst.hint_label.text])
	_snap("res://proto/_drag_after.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
