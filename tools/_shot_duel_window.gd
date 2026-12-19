extends SceneTree
## 截图：战斗法术对决窗口（防守方应看到「让过 · 继续战斗」按钮）。
## godot --path . --script res://tools/_shot_duel_window.gd

const AppState := preload("res://scripts/AppState.gd")


func _init() -> void:
	AppState.pool_id = "OGN"
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	for i in range(10):
		await process_frame
	inst._skip_mulligan()
	for i in range(4):
		await process_frame
	var sim = inst.sim
	sim.units.clear()
	sim.winner = -1
	sim.side = 1
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.ui_reactions = true
	var cid := ""
	for c in sim.cards.keys():
		if (sim.cards[String(c)].get("types", []) as Array).has("Unit"):
			cid = String(c)
			break
	# 玩家 3[S] 守军 / AI 4[S] 攻入战场 A
	var dfd := {"uid": sim.uid_seq, "cid": cid, "side": 0, "col": 3, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid].duplicate(true)}
	dfd["card"]["might"] = 3
	sim.uid_seq += 1
	sim.units.append(dfd)
	sim.place_unit(dfd, "bf0")
	sim.recompute_control()
	var atk := {"uid": sim.uid_seq, "cid": cid, "side": 1, "col": 3, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid].duplicate(true)}
	atk["card"]["might"] = 4
	sim.uid_seq += 1
	sim.units.append(atk)
	sim.place_unit(atk, "bf0")
	inst.render()
	for i in range(3):
		await process_frame
	# 触发战斗对决：进攻方 AI 自动让过 → 防守方玩家窗口
	sim._finish_attack_entry(0, 1, 0, true)
	inst.render()
	for i in range(8):
		await process_frame
	var img: Image = root.get_texture().get_image()
	print("CAPTURE err=%d phase=%s actor=%d" % [
		img.save_png("res://proto/_duel_window.png"),
		String(sim.pending_counter.get("phase", "")),
		int(sim.pending_counter.get("actor", -1))])
	quit(0)