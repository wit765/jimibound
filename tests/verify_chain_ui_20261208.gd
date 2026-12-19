extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 截图反馈）：
##   1) 非反制牌（敲诈）不应把「响应的是上一项」画成红色指向弧 / ✕；
##   2) 链上已选目标的小卡图应挂在源卡右下角靠上，而不是被 VBox 排到左下。
## godot --headless --path . --script res://tests/verify_chain_ui_20261208.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const AppState := preload("res://scripts/AppState.gd")


func run() -> void:
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "wild"
	AppState.mode = "hotseat"
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	var sim: Variant = inst.sim
	sim.ui_reactions = true
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.mode = "hotseat"
	sim.units.append({
		"uid": 900, "cid": "ogn-012-298", "side": 1, "col": 4, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get("ogn-012-298", {}), "empowered": 0,
	})
	var gear_cid := ""
	for k in (sim.cards as Dictionary).keys():
		if String(sim.primary_type(sim.cards[k])) == "Gear":
			gear_cid = String(k)
			break
	sim.spell_chain = [
		{"side": 1, "cid": gear_cid, "timing": "normal", "target_uid": -1,
			"via": "play_spell", "echo": false, "paid_energy": 1, "trashed": true,
			"seq": 0, "confirmed": true, "resolving": false, "counter": false,
			"counter_target_seq": -1, "energy": 1, "power": 0},
		{"side": 0, "cid": "ogn-095-298", "timing": "reaction", "target_uid": 900,
			"via": "play_spell", "echo": false, "paid_energy": 1, "trashed": true,
			"seq": 1, "confirmed": true, "resolving": false, "counter": false,
			"counter_target_seq": 0, "energy": 1, "power": 0},
	]
	inst.render()
	inst._update_chain_window()
	check(inst.chain_tiles.size() == 2, "应显示 2 张链上卡（实际 %d）" % inst.chain_tiles.size())
	if inst.chain_tiles.size() == 2:
		var top_tile: Control = inst.chain_tiles[0]
		check(int(top_tile.get_meta("chain_counter_target_seq", 0)) == -1,
			"普通反应牌（敲诈）不应带反制指向目标")
		var img: Control = top_tile.get_child(0)
		var tpanel: Panel = null
		for ch in img.get_children():
			if ch is Panel:
				tpanel = ch
		check(tpanel != null, "已选目标的小卡图应挂在源卡节点下")
		if tpanel != null:
			check(tpanel.position == Vector2(30.0, 20.0),
				"目标小卡图应在右下角靠上（实际 %s）" % str(tpanel.position))
		# 长指向线（链上法术 → 场上单位实际位置）仍应可用：
		# 起点从链窗卡面中心起飞，终点落到目标单位节点。
		var inv: Transform2D = inst.target_line_layer.get_global_transform().affine_inverse()
		var c_center: Vector2 = inst._chain_card_center("ogn-095-298", inv)
		check(c_center.x >= 0.0 and c_center.y >= 0.0,
			"链上法术卡仍应能找到指向线起点（实际 %s）" % str(c_center))
		check(inst._find_unit_node(900) != null,
			"目标单位节点应存在，指向线可落到实际位置")

	# 真正的反制牌仍要保留红色指向弧。
	sim.spell_chain = [
		{"side": 1, "cid": "ogn-029-298", "timing": "normal", "target_uid": -1,
			"via": "play_spell", "echo": false, "paid_energy": 2, "trashed": true,
			"seq": 0, "confirmed": true, "resolving": false, "counter": false,
			"counter_target_seq": -1, "energy": 2, "power": 3},
		{"side": 0, "cid": "ogn-045-298", "timing": "reaction", "target_uid": -1,
			"via": "play_spell", "echo": false, "paid_energy": 1, "trashed": true,
			"seq": 1, "confirmed": true, "resolving": false, "counter": true,
			"counter_target_seq": 0, "energy": 1, "power": 0},
	]
	inst.render()
	inst._update_chain_window()
	if inst.chain_tiles.size() == 2:
		check(int((inst.chain_tiles[0] as Control).get_meta("chain_counter_target_seq", -1)) == 0,
			"反制牌应保留指向链项的红色弧")

	print("CHAIN_UI pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)