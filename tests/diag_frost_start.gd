extends SceneTree
## 诊断：冰霜要塞（unl-212-219）开始阶段伤害的「得分前」顺序与链化。
## 1) 无 UI：直接结算，伤害先于据守计分（单位被清空 → 控制权消失 → 不得分）；
## 2) 热座交互：触发必须作为链项开响应窗，开始阶段暂停（得分/召出/抽牌都不跑），
##    让过后链清空 → 续跑剩余开始阶段。
## 运行：godot --headless --path . --script res://tests/diag_frost_start.gd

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


func new_sim(mode: String):
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	return load("res://scripts/BattleSim.gd").new(bundle, 20261116,
		{"mode": mode, "format": "normal", "first_side": 0})


func unit_cid(sim) -> String:
	for c in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(c)]
		if cd.is_empty():
			continue
		if String(cd.get("card_type", "")) == "Unit" \
				or (cd.get("types", []) as Array).has("Unit"):
			return String(c)
	return ""


func setup_frost(sim, might: int) -> Dictionary:
	sim.finish_mulligan()
	sim.bf_cards[0] = {"id": "unl-212-219", "name": "冰霜要塞"}
	sim.bf_cards[1] = {"id": "ogn-284-298", "name": "力量方尖碑"}
	sim.units.clear()
	var cid := unit_cid(sim)
	var u := add_unit(sim, cid, 0, "bf0", might)
	sim.recompute_control()
	return {"unit": u, "cid": cid}


func _init() -> void:
	# ---------------- 1) 无 UI：得分前结算 ----------------
	var sim = new_sim("hotseat")
	sim.ui_reactions = false
	var st: Dictionary = setup_frost(sim, 1)
	var score0 := int(sim.ps[0]["score"])
	var hand0: int = (sim.ps[0]["hand"] as Array).size()
	check(int(sim.control[0]) == 0, "开局控制：我方据守战场 A（control[0]=0）")
	sim.start_turn(0)
	check(sim.unit_by_id(int(st["unit"]["uid"])).is_empty(),
		"冰霜要塞 1 伤应摧毁 1[S] 单位")
	check(int(sim.control[0]) == sim.NO_CTRL,
		"单位被清空 → 战场 A 控制权消失（control[0]=%d）" % int(sim.control[0]))
	check(int(sim.ps[0]["score"]) == score0,
		"伤害先于据守计分：不应得分（score %d → %d）" % [
			score0, int(sim.ps[0]["score"])])
	check((sim.ps[0]["hand"] as Array).size() > hand0,
		"开始阶段其余段落照常执行（抽牌 %d → %d）" % [
			hand0, (sim.ps[0]["hand"] as Array).size()])
	check(not sim.in_start_phase, "无 UI 路径应一次性跑完开始阶段")

	# 对照：扛得住的单位 → 控制权保留 → 据守得分
	var sim2 = new_sim("hotseat")
	sim2.ui_reactions = false
	var st2: Dictionary = setup_frost(sim2, 3)
	var sc2 := int(sim2.ps[0]["score"])
	sim2.start_turn(0)
	check(not sim2.unit_by_id(int(st2["unit"]["uid"])).is_empty(),
		"3[S] 单位扛住 1 点伤害")
	check(int(sim2.control[0]) == 0 and int(sim2.ps[0]["score"]) > sc2,
		"控制权保留 → 据守得分（score %d → %d）" % [
			sc2, int(sim2.ps[0]["score"])])

	# ---------------- 2) 热座交互：链化 + 暂停/续跑 ----------------
	var sim3 = new_sim("hotseat")
	sim3.ui_reactions = true
	var st3: Dictionary = setup_frost(sim3, 1)
	var sc3 := int(sim3.ps[0]["score"])
	var hd3: int = (sim3.ps[0]["hand"] as Array).size()
	sim3.start_turn(0)
	check(not sim3.spell_chain.is_empty() and not sim3.pending_counter.is_empty(),
		"冰霜要塞应作为链项开响应窗（chain=%d pending=%s）" % [
			sim3.spell_chain.size(), str(sim3.pending_counter.get("phase", ""))])
	check(int(sim3.pending_start_resume) == 0,
		"开始阶段应挂起等链结算（pending_start_resume=%d）" % int(sim3.pending_start_resume))
	check(sim3.in_start_phase, "等待期间仍在开始阶段（in_start_phase=true）")
	check(not sim3.unit_by_id(int(st3["unit"]["uid"])).is_empty(),
		"响应窗打开时伤害尚未结算")
	check((sim3.ps[0]["hand"] as Array).size() == hd3,
		"开始阶段后续段落（抽牌）不得抢跑")
	# 让过 → 链结算 → 续跑
	var actor := int(sim3.pending_counter.get("actor", -1))
	check(actor == 0, "响应窗应交给触发控制者（actor=%d）" % actor)
	# 339.1：双方依次让过才结算 → 依次让过直到窗关闭
	var guard := 0
	while not sim3.pending_counter.is_empty() and guard < 6:
		sim3.decline_counter(int(sim3.pending_counter.get("actor", -1)))
		guard += 1
	check(sim3.spell_chain.is_empty() and sim3.pending_counter.is_empty(),
		"让过后链应清空（chain=%d）" % sim3.spell_chain.size())
	check(int(sim3.pending_start_resume) == -1, "续跑标记应清除")
	check(sim3.unit_by_id(int(st3["unit"]["uid"])).is_empty(),
		"续跑前触发已结算：单位被摧毁")
	check(int(sim3.control[0]) == sim3.NO_CTRL,
		"控制权在得分前更新（control[0]=%d）" % int(sim3.control[0]))
	check(int(sim3.ps[0]["score"]) == sc3,
		"控制权消失 → 不得分（score %d → %d）" % [sc3, int(sim3.ps[0]["score"])])
	check((sim3.ps[0]["hand"] as Array).size() > hd3,
		"续跑后剩余开始阶段执行（抽牌 %d → %d）" % [
			hd3, (sim3.ps[0]["hand"] as Array).size()])
	check(not sim3.in_start_phase, "续跑完成后离开开始阶段")

	# ---------------- 3) AI 模式：人类让过 → AI 自动让过 → 续跑 ----------------
	var sim4 = new_sim("AI")
	sim4.ui_reactions = true
	var st4: Dictionary = setup_frost(sim4, 1)
	sim4.start_turn(0)
	check(not sim4.pending_counter.is_empty() and int(sim4.pending_start_resume) == 0,
		"AI 模式：人类回合开始阶段同样开窗并挂起")
	# 人类让过；随后 AI（side 1）自动让过 → 链结算 → 续跑
	sim4.decline_counter(int(sim4.pending_counter.get("actor", -1)))
	var g4 := 0
	while not sim4.pending_counter.is_empty() and g4 < 6:
		g4 += 1
		sim4.decline_counter(int(sim4.pending_counter.get("actor", -1)))
	check(sim4.spell_chain.is_empty() and sim4.pending_counter.is_empty()
			and int(sim4.pending_start_resume) == -1,
		"AI 模式：双方让过后链清空且续跑标记清除")
	check(sim4.unit_by_id(int(st4["unit"]["uid"])).is_empty()
			and int(sim4.control[0]) == sim4.NO_CTRL and not sim4.in_start_phase,
		"AI 模式：续跑完成（伤害已结算 / 控制权更新 / 离开开始阶段）")

	print("===============================")
	print("diag_frost_start FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)