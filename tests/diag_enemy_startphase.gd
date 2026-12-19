extends SceneTree
## 诊断敌方(AI)各回合开始阶段：召出与抽牌是否执行。
## 用法：godot --headless --path . --script res://tests/diag_enemy_startphase.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _snap(sim, tag: String) -> void:
	var p0: Dictionary = sim.ps[0]
	var p1: Dictionary = sim.ps[1]
	print("SNAP %s | T%d side=%d own=[我%d,敌%d] phase=%s" % [
		tag, sim.turn, sim.side,
		sim.own_turn_number(0), sim.own_turn_number(1), sim.phase])
	print("   我: runes=%d runedeck=%d deck=%d hand=%d mana=%d trash=%d" % [
		(p0["rune_field"] as Array).size(), (p0["rune_deck"] as Array).size(),
		(p0["deck"] as Array).size(), (p0["hand"] as Array).size(),
		int(p0["mana"]), (p0["trash"] as Array).size()])
	print("   敌: runes=%d runedeck=%d deck=%d hand=%d mana=%d trash=%d" % [
		(p1["rune_field"] as Array).size(), (p1["rune_deck"] as Array).size(),
		(p1["deck"] as Array).size(), (p1["hand"] as Array).size(),
		int(p1["mana"]), (p1["trash"] as Array).size()])


func _run_foe(sim) -> void:
	var guard := 0
	while sim.side == 1 and sim.winner == -1 and guard < 400:
		guard += 1
		var a: Dictionary = sim.plan_action(1)
		var kind := String(sim.apply_action(a))
		if kind == "end":
			break


func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var setup := {"mode": "AI", "format": "normal", "first_side": 1}
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261115, setup)
	sim.finish_mulligan()
	_snap(sim, "mulligan后(敌own1开始)")
	_run_foe(sim)
	_snap(sim, "敌own1结束")
	sim.end_turn()
	_snap(sim, "我own1结束(敌own2开始)")
	_run_foe(sim)
	_snap(sim, "敌own2结束")
	sim.end_turn()
	_snap(sim, "我own2结束")
	print("---- 相关日志 ----")
	var show := false
	for l in sim.lines:
		var m := String(l.get("m", "")).strip_edges()
		var t := String(l.get("t", ""))
		if m.contains("的回合 T"):
			show = t == "T2" or t == "T3"
		if show and m != "" and not m.begins_with("  "):
			print("[T%s] %s" % [t, m])
	quit()
