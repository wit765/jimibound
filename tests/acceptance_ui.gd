extends SceneTree
## 第 19 批 · 真实窗口验收截图（非 headless）。
## 用法：
##   Godot_v4.7.2-stable_win64_console.exe --path . --script res://tests/acceptance_ui.gd
##
## 覆盖：开始页 / 传奇选择 / 卡组编辑器 / 开局调度 / 对局棋盘 /
##       男爵巢穴（第三战场）/ 守门者马杜里 [T] 浮层。产物写 proto/_accept_*.png。

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")

var shots: Array = []


func _snap(name: String) -> void:
	for i in range(4):
		await process_frame
	# 真实窗口下若窗口不在前台，帧可能没有真正绘制 → 强制同步画一帧再取纹理
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path := "res://proto/_accept_%s.png" % name
	var err := img.save_png(path)
	print("CAPTURE %s err=%d size=%s path=%s" % [name, err, str(img.get_size()), path])
	shots.append(path)


func _runes(s: Variant, sd: int, arr: Array) -> void:
	var rf: Array = s.ps[sd]["rune_field"]
	rf.clear()
	for d in arr:
		rf.append({"domain": String(d), "exhausted": false})
	s.sync_rune_counters(sd)


func _tok(s: Variant, side: int, col: int, row: int, might: int,
		cid: String = "") -> Dictionary:
	var cd: Dictionary = s.cards.get(cid, {})
	var u: Dictionary = {
		"uid": s.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0, "is_token": cid == "",
		"card": {"might": might, "energy": 1, "power": 0, "move": 1,
			"types": ["Unit"], "domains": ["calm"], "tags": [],
			"name": "测试随从" if cid == "" else String(cd.get("name", cid))},
	}
	if cid != "":
		u["card"] = cd.duplicate(true)
		(u["card"] as Dictionary)["might"] = might
	s.uid_seq += 1
	s.units.append(u)
	return u


func _freeze(s: Variant) -> void:
	s.mode = "hotseat"
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1


func _init() -> void:
	AppState.pool_id = "UNL"
	AppState.use_custom = false

	# ---------- 1. 开始页 ----------
	var start: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start)
	await _snap("start")

	# ---------- 2. 传奇选择 ----------
	start._new_deck()
	await _snap("legends")

	# ---------- 3. 卡组编辑器 ----------
	var bundle := CardDB.bundle_of("UNL")
	var picked := {}
	for lg in DeckStore.legends(bundle):
		if String((lg as Dictionary).get("id", "")) != DeckStore.default_legend_id(bundle):
			picked = lg
			break
	var lid := String(picked.get("id", DeckStore.default_legend_id(bundle)))
	start._pick_legend(lid)
	await _snap("editor")
	var deck: Array = start.edit_deck.duplicate()
	var runes: Array = DeckStore.build_runes(bundle, start.edit_split, lid)
	root.remove_child(start)
	start.free()
	await process_frame

	# ---------- 4. 对局棋盘（真实卡组） ----------
	AppState.pool_id = "UNL"
	AppState.mode = "AI"
	AppState.use_custom = true
	AppState.deck = deck
	AppState.runes = runes
	AppState.deck_name = "验收卡组"
	AppState.legend_id = lid
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	var timer: Variant = battle.get("ai_timer")
	if timer != null:
		timer.stop()
	await _snap("mulligan")
	battle._skip_mulligan()
	var sim: Variant = battle.sim
	_freeze(sim)
	# 摆几名单位的常规对局画面
	var slot_cids: Array = []
	for cid in deck:
		if slot_cids.size() >= 4:
			break
		var cd: Dictionary = sim.cards.get(String(cid), {})
		if (cd.get("types", []) as Array).has("Unit"):
			slot_cids.append(String(cid))
	var slots: Array = [[1, 3, 0], [5, 3, 1], [2, 5, 0], [4, 1, 1]]
	for i in range(slot_cids.size()):
		_tok(sim, int(slots[i][2]), int(slots[i][0]), int(slots[i][1]), 3,
			String(slot_cids[i]))
	sim.recompute_control()
	battle.render()
	battle.queue_redraw()
	await _snap("battle")

	# ---------- 5. 男爵巢穴（第三战场） ----------
	var hand: Array = sim.ps[0]["hand"]
	hand.clear()
	hand.append("unl-238-219")
	_runes(sim, 0, ["chaos", "chaos", "chaos", "chaos", "chaos",
		"chaos", "chaos", "chaos", "chaos", "chaos"])
	sim.side = 0
	sim.play_card(0, 0, false, 6)
	battle.render()
	battle.queue_redraw()
	await _snap("baron_pit")
	root.remove_child(battle)
	battle.free()
	await process_frame

	# ---------- 6. 守门者马杜里 [T] 浮层 ----------
	var b2: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(b2)
	await process_frame
	var t2: Variant = b2.get("ai_timer")
	if t2 != null:
		t2.stop()
	b2._skip_mulligan()
	var s2: Variant = b2.sim
	_freeze(s2)
	s2.control[1] = 1
	var mad: Dictionary = _tok(s2, 0, 1, 3, 6, "unl-144-219")
	_tok(s2, 1, 0, 3, 2)
	_tok(s2, 1, 1, 3, 2)
	mad["exhausted"] = true
	_runes(s2, 0, ["chaos", "body"])
	s2.side = 0
	s2.activate_unit(int(mad["uid"]), 0)
	b2.render()
	b2.queue_redraw()
	await _snap("gatekeeper")

	root.remove_child(b2)
	b2.free()
	AppState.clear_custom()
	await process_frame
	print("ACCEPTANCE DONE shots=%d" % shots.size())
	quit(0)