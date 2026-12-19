extends SceneTree
## 诊断洞察箴言/魅惑妖术：用真实 play_card 流程（无头 ui_reactions=false 直结算）。
## godot --headless --path . --script res://tests/diag_two_spells.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 424242)
	s.phase = "MAIN"; s.side = 0; s.winner = -1; s.mode = "hotseat"
	s.legend = {"id": "t", "name": "t", "description": ""}
	s.legend_effect = ""
	return s

func add_u(sim: Variant, side: int, dom: String, col: int, row: int, might: int) -> Dictionary:
	var u := {"uid": sim.uid_seq, "cid": "", "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0, "is_token": true,
		"card": {"might": might, "energy": 0, "move": 1,
			"types": ["Unit"], "domains": [dom], "name": "测试" + dom}}
	sim.uid_seq += 1
	sim.units.append(u)
	return u

func setup(sim: Variant, cid: String) -> void:
	sim.ps[0]["hand"] = [cid]
	var rf: Array = []
	var doms: Array = ["body", "calm", "mind", "order", "fury", "chaos"]
	for i in range(12):
		rf.append({"domain": doms[i % 6], "exhausted": false})
	sim.ps[0]["rune_field"] = rf
	sim.ps[0]["mana"] = 10

func _init() -> void:
	# --- 洞察箴言：敌方 body 单位 ---
	var s: Variant = mk()
	var body: Dictionary = add_u(s, 1, "body", 2, 3, 6)
	setup(s, "ven-061-166")
	print("=== 洞察箴言（真实play，敌方body单位）===")
	var ok1: bool = s.play_card(0, 0)
	print("play=%s pending_empty=%s kind=%s" % [
		str(ok1), str(s.pending_target.is_empty()), str(s.pending_target.get("kind", ""))])
	if not s.pending_target.is_empty():
		s.resolve_target(0, int(body["uid"]))
	print("body buff_s=%s eff=%s" % [str(body.get("buff_s", 0)), str(s._eff_might(body))])

	# --- 魅惑妖术：敌方战场单位 ---
	var s2: Variant = mk()
	var foe: Dictionary = add_u(s2, 1, "body", 2, 3, 4)
	var ally: Dictionary = add_u(s2, 0, "calm", 0, 5, 3)
	setup(s2, "ogn-043-298")
	print("=== 魅惑妖术（真实play）===")
	var ok2: bool = s2.play_card(0, 0)
	print("play=%s pending_empty=%s kind=%s" % [
		str(ok2), str(s2.pending_target.is_empty()), str(s2.pending_target.get("kind", ""))])
	if not s2.pending_target.is_empty():
		print("before foe col=%s row=%s ally col=%s row=%s" % [
			str(foe["col"]), str(foe["row"]), str(ally["col"]), str(ally["row"])])
		var okr: bool = s2.resolve_target(0, int(foe["uid"]))
		print("resolve foe ok=%s after col=%s row=%s" % [
			str(okr), str(foe["col"]), str(foe["row"])])
	# scope=enemy：友军不应被移动（另起一局，只点友军）
	var s3: Variant = mk()
	var ally3: Dictionary = add_u(s3, 0, "calm", 0, 5, 3)
	var foe3: Dictionary = add_u(s3, 1, "body", 2, 3, 4)
	setup(s3, "ogn-043-298")
	s3.play_card(0, 0)
	var oka: bool = s3.resolve_target(0, int(ally3["uid"]))
	print("resolve ally(should FAIL) ok=%s ally col=%s row=%s" % [
		str(oka), str(ally3["col"]), str(ally3["row"])])
	quit(0)
