extends SceneTree
## 战斗伤害分配窗专项截图：两种形态——confirm_only 预览 / 交互分配。
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")

const HIGH_CID := "ogn-001-298" # 5 战力
const LOW_CID := "ogn-003-298"  # 2 战力

func _snap(name: String, n: Node) -> void:
	for i in range(5):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://proto/_dmgpanel_%s.png" % name)
	print("SNAP %s size=%s" % [name, str(img.get_size())])

func add_unit(s: Variant, cid: String, side: int, col: int, buff: int = 0) -> Dictionary:
	var u: Dictionary = {"uid": int(s.uid_seq), "cid": cid, "side": side,
		"col": col, "row": int(s.BF_ROW), "exhausted": false, "damage": 0,
		"buff_s": buff, "move_count": 0, "immune": false,
		"card": s.cards[cid], "empowered": 0}
	s.uid_seq += 1
	(s.units as Array).append(u)
	return u

func ctx_for(s: Variant, atk: int, ap: int, dp: int) -> Dictionary:
	var A: Array = s.units_in_bf(atk, 0)
	var D: Array = s.units_in_bf(1 - atk, 0)
	return {"bf": 0, "atk": atk, "def": 1 - atk, "ap": ap, "dp": dp,
		"snap_a": A.duplicate(), "snap_d": D.duplicate(), "A": A, "D": D}

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame

	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	battle._skip_mulligan()
	await process_frame
	var btimer: Variant = battle.get("ai_timer")
	if btimer != null:
		btimer.stop()
	var sim: Variant = battle.sim
	sim.mode = "AI"
	sim.side = 1
	sim.phase = "MAIN"
	sim.winner = -1
	sim.ai_both_sides = false
	sim.ui_reactions = true
	sim.damage_assign_ui = true
	sim.units.clear()
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_counter = {}
	sim.spell_chain = []
	sim.pending_damage = {}

	# ① confirm_only 预览：双方各 2 张卡，攻方 7 战力 > 守方 6
	add_unit(sim, HIGH_CID, 0, 1, 2)   # 攻方 7
	add_unit(sim, LOW_CID, 0, 3, 0)    # 攻方 2
	add_unit(sim, HIGH_CID, 1, 2, 1)   # 守方 6
	add_unit(sim, LOW_CID, 1, 4, 0)    # 守方 2
	sim.recompute_control()
	var uctx := ctx_for(sim, 0, 7, 6)
	sim._begin_damage_assignment(uctx)
	battle.render()
	await _snap("preview", root)

	# ② 交互分配：人类 4 伤 vs 两名 3[S] 守军 → 可选杀谁（showdown 才是正确入口）
	sim.pending_damage = {}
	sim.units.clear()
	add_unit(sim, "ogn-011-298", 0, 1, 2)
	add_unit(sim, "ogn-011-298", 0, 2, 2)
	add_unit(sim, "ogn-003-298", 1, 0, 3)
	add_unit(sim, "ogn-003-298", 1, 2, 3)
	sim.recompute_control()
	sim.showdown(0, 0, true)
	battle.render()
	await _snap("assign", root)

	print("DONE")
	quit()
