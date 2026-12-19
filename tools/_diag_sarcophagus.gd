extends SceneTree
## 诊断 verify_batch13 的「受诅咒的石棺 [T] 应能启动」失败原因。
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")


func _init() -> void:
	var s: Variant = SIM.new(CARDDB.bundle_of("UNL"), 20261113)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	var tr: Array = s.ps[0]["trash"]
	tr.clear()
	tr.append("unl-157-219")
	tr.append("unl-061-219")
	tr.append("unl-036-219")
	var g: Dictionary = {
		"uid": s.uid_seq, "cid": "unl-148-219", "side": 0,
		"exhausted": false, "host_uid": -1, "empowered": 0,
		"card": s.cards.get("unl-148-219", {}),
	}
	s.uid_seq += 1
	(s.gear[0] as Array).append(g)
	s.apply_on_play(0, s.cards["unl-148-219"], -1)
	print("trash=", tr, " pocket=", s.exile_pocket(0, "sarcophagus"))
	var rf: Array = s.ps[0]["rune_field"]
	rf.clear()
	for i in range(10):
		rf.append({"domain": "body", "exhausted": false})
	s.sync_rune_counters(0)
	var eff_g: Dictionary = s.gear_eff_of(g)
	var gt: Dictionary = eff_g.get("gear_t", {})
	print("gear_t=", gt)
	print("phase=", s.phase, " side=", s.side, " winner=", s.winner,
		" play_ban=", s.play_ban, " exhausted=", g.get("exhausted"),
		" ready_runes=", s.ready_runes(0))
	for pe in s.exile_pocket(0, String(gt.get("pocket", "sarcophagus"))):
		var c: Dictionary = s.cards.get(String(pe), {})
		var cost := {"energy": int(c.get("energy", 0)), "power": int(c.get("power", 0)),
			"domain": String(c.get("power_domain", ""))}
		print("  exiled ", pe, " cost=", cost, " affordable=", s._cost_affordable(0, cost))
	var ok := bool(s.activate_gear(int(g["uid"]), 0))
	print("activate_gear=", ok, " pending=", s.pending_target)
	quit(0)