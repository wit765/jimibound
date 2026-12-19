extends SceneTree
## PIMC 延迟探针（2026-12-07）：
##   在战斗响应窗的真实决策点上测 fork_live / 回放一段对局的耗时，
##   用来决定 50–100ms 预算下能跑几个世界、深度几拍。
## godot --headless --path . --script res://tools/pimc_probe.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")

var passc := 0
var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


func add_unit(sim: Variant, cid: String, side: int, loc: String, might: int) -> Dictionary:
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": 3, "row": 3, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = SIM.new(bundle, 20261207,
		{"mode": "AI", "format": "normal", "first_side": 0})
	sim.ui_reactions = true
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	var dfd := add_unit(sim, "ogn-010-298", 1, "bf0", 2)
	sim.recompute_control()
	var atk := add_unit(sim, "ogn-012-298", 0, "bf0", 4)
	const GAGE := "sfd-056-221"
	sim.ps[1]["hand"] = [GAGE]
	var cc: Dictionary = sim.cards[GAGE]
	cc["play"] = true
	cc["legal"] = true
	var rf: Array = []
	for i in range(3):
		rf.append({"domain": "calm", "exhausted": false})
	sim.ps[1]["rune_field"] = rf
	sim.ps[1]["rune_deck"] = []
	sim.ps[0]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = []
	sim._finish_attack_entry(0, 0, 1, true)
	print("decision point: counter=", sim.pending_counter.keys(),
		" showdown=", sim.pending_combat_showdown.keys(),
		" actor=", sim.pending_counter.get("actor", -1))
	check(not sim.pending_counter.is_empty(), "探针应停在响应窗")

	# ---- fork_live 延迟 + 待决保留 ----
	var t0 := Time.get_ticks_usec()
	var worlds: Array = DI.fork_live(sim, 8)
	var t1 := Time.get_ticks_usec()
	var per := float(t1 - t0) / 8.0 / 1000.0
	print("fork_live x8: %.2f ms total, %.2f ms/world" % [
		float(t1 - t0) / 1000.0, per])
	for w in worlds:
		check(not w.pending_counter.is_empty(), "fork_live 应保留 pending_counter")
		check(not w.pending_combat_showdown.is_empty(), "fork_live 应保留 showdown")
		check(int(w.ps[1]["hand"].size()) == 1, "fork_live 应保留对手手牌（供信念替换）")

	# ---- 单世界回放延迟：从响应窗推到本回合结束（或 80 个决策） ----
	var t2 := Time.get_ticks_usec()
	var w0: Variant = worlds[0]
	var n := 0
	while w0.winner == -1 and n < 80:
		n += 1
		if not w0.pending_target.is_empty():
			w0.auto_resolve_target(int(w0.pending_target.get("side", 0)))
			continue
		if not w0.pending_counter.is_empty():
			var actor := int(w0.pending_counter.get("actor", -1))
			if actor == 0:
				w0.decline_counter(0)
			else:
				w0._ai_cycle_decide(actor)
			continue
		if not w0.pending_damage.is_empty():
			w0._auto_resolve_pending()
			continue
		if w0.side == 0 and w0._human_controls(0):
			break
		var a: Dictionary = w0.plan_action(w0.side)
		w0.apply_action(a)
		w0._auto_resolve_pending()
	var t3 := Time.get_ticks_usec()
	print("rollout: %d decisions, %.2f ms (%.2f ms/decision)" % [
		n, float(t3 - t2) / 1000.0, float(t3 - t2) / 1000.0 / maxf(1.0, float(n))])

	print("pimc_probe: %d/%d checks passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)