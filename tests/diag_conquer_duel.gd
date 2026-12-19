extends SceneTree
## 诊断：战斗有「法术对决」时，赢下战斗后的征服分必须补记。
## 复现：进攻方移动进入敌方控制的战场 → showdown 开法术对决（延迟结算）→
## 双方让过 → 守方被全灭 → 控制权归攻方，但此前没有任何计分点 → 漏 1 分。
## 运行：godot --headless --path . --script res://tests/diag_conquer_duel.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func add_unit(sim, cid: String, side: int, loc: String, might: int) -> Dictionary:
	var c: Dictionary = sim.cards.get(cid, {})
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": 3, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c, "eff_might": might}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func unit_cid(sim) -> String:
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		if cd.is_empty():
			continue
		if String(cd.get("card_type", "")) == "Unit" \
				or (cd.get("types", []) as Array).has("Unit"):
			return String(c)
	return ""


func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261116,
		{"mode": "hotseat", "format": "normal", "first_side": 0})
	sim.ui_reactions = true
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.spell_ban = [false, false]
	sim.play_ban = [false, false]
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	var cid := unit_cid(sim)
	check(cid != "", "找到单位牌 %s" % cid)
	# 守方 1[S] 先据守战场 B（控制归 AI），攻方 5[S] 再从基地进入
	var dfd := add_unit(sim, cid, 1, "bf1", 1)
	sim.recompute_control()
	var atk := add_unit(sim, cid, 0, "bf1", 5)
	check(int(sim.control[1]) == 1, "开局战场 B 由 AI 控制（control=%d）" % int(sim.control[1]))
	var sc0 := int(sim.ps[0]["score"])
	# 走「进入战场」收尾：showdown 会先开法术对决并 return
	sim._finish_attack_entry(1, 0, int(sim.control[1]), true)
	check(not sim.pending_combat_showdown.is_empty(),
		"showdown 应开法术对决并延迟结算（pending_combat_showdown 非空）")
	check(int(sim.ps[0]["score"]) == sc0,
		"对决开始前不应提前计分（score=%d）" % int(sim.ps[0]["score"]))
	# 双方依次让过 → 对决结束 → 真正 showdown
	var guard := 0
	while not sim.pending_counter.is_empty() and guard < 8:
		guard += 1
		sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
	check(sim.unit_by_id(int(dfd["uid"])).is_empty(),
		"战斗结算后守方 1[S] 单位应被摧毁")
	check(int(sim.control[1]) == 0,
		"守方全灭 → 战场 B 归攻方（control=%d）" % int(sim.control[1]))
	check(int(sim.ps[0]["score"]) == sc0 + 1,
		"赢下战斗应 +1 征服分（score %d → %d）" % [sc0, int(sim.ps[0]["score"])])

	print("===============================")
	print("diag_conquer_duel FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)