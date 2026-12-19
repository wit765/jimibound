extends SceneTree
## 导出三种交互态截图，用于肉眼验收新增 UI（选牌浮层 / 选目标高亮 / 规则浮层）。
## 用法：godot --path . --script res://tests/capture_states.gd
## 产物：proto/_state_pick.png / _state_target.png / _state_rules.png

func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _runes(sim, cid: String) -> Array:
	var c: Dictionary = sim.cards[cid]
	var e := int(c.get("energy", 0))
	var pw := int(c.get("power", 0))
	var pd := String(c.get("power_domain", ""))
	var arr := []
	for i in range(maxi(e, 1)):
		arr.append({"domain": pd if pd != "" else "fury", "exhausted": false})
	for i in range(pw):
		arr.append({"domain": pd if pd != "" else "chaos", "exhausted": false})
	return arr


func _init() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await _frames(6)
	inst._skip_mulligan()
	await _frames(4)
	var sim = inst.sim

	# ---------- 1) 选牌浮层：牧灵犬 → 从废牌堆取回 ----------
	sim.units.clear()
	sim.side = 0
	sim.phase = "MAIN"
	sim.plays_this_turn = [0, 0]
	sim.ps[0]["hand"] = ["ogn-165-298", "ogn-001-298"]
	sim.ps[0]["trash"] = ["ogn-036-298", "ogn-030-298", "ogn-011-298"]
	sim.ps[0]["rune_field"] = _runes(sim, "ogn-165-298")
	sim.play_card(0, 1)
	inst.render()
	inst.queue_redraw()
	await _frames(5)
	_snap("res://proto/_state_pick.png")

	# ---------- 2) 选目标高亮：控潮者换位 ----------
	sim.pending_target = {}
	sim.units.clear()
	sim.side = 0
	sim.plays_this_turn = [0, 0]
	var c0: Dictionary = sim.cards["ogn-036-298"]
	sim.units.append({"uid": 500, "cid": "ogn-036-298", "side": 0, "col": 1, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false, "card": c0})
	var c1: Dictionary = sim.cards["ogn-030-298"]
	sim.units.append({"uid": 501, "cid": "ogn-030-298", "side": 1, "col": 5, "row": 3,
		"exhausted": false, "damage": 2, "buff_s": 0, "move_count": 0, "immune": false, "card": c1})
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = _runes(sim, "ogn-199-298")
	sim.recompute_control()
	sim.play_card(0, 2)
	inst.render()
	inst.queue_redraw()
	await _frames(5)
	_snap("res://proto/_state_target.png")

	# ---------- 3) 规则浮层 ----------
	sim.pending_target = {}
	inst._show_rules()
	await _frames(5)
	_snap("res://proto/_state_rules.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
