extends SceneTree
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
func _init() -> void:
	var sim: Variant = SIM.new(CARDDB.bundle_of("OGN"), 20261110)
	sim.phase = "MAIN"; sim.side = 0; sim.winner = -1
	print("A")
	var atk: Dictionary = {"uid": sim.uid_seq, "cid": "ogn-041-298", "side": 0, "col": 1, "row": 4, "exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false, "card": sim.cards["ogn-041-298"], "empowered": 0}
	sim.uid_seq += 1; sim.units.append(atk)
	var d1: Dictionary = {"uid": sim.uid_seq, "cid": "ogn-010-298", "side": 1, "col": 0, "row": 3, "exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false, "card": sim.cards["ogn-010-298"], "empowered": 0}
	sim.uid_seq += 1; sim.units.append(d1)
	var d2: Dictionary = {"uid": sim.uid_seq, "cid": "ogn-037-298", "side": 1, "col": 1, "row": 3, "exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false, "card": sim.cards["ogn-037-298"], "empowered": 0}
	sim.uid_seq += 1; sim.units.append(d2)
	print("B")
	sim._attack_spread_damage(0, 0, atk, 5)
	print("C units=", sim.units.size())
	sim.ps[0]["trash"] = ["ogn-167-298", "ogn-009-298"]
	sim.ps[0]["rune_field"] = []
	for i in range(4): sim.ps[0]["rune_field"].append({"domain":"chaos","exhausted":false})
	print("D")
	sim.apply_on_play(0, sim.cards["ogn-196-298"], 0)
	print("E pending=", sim.pending_target.get("kind",""))
	print("F")
	var r: bool = sim.resolve_target_index(0, 0)
	print("G r=", r, " units=", sim.units.size(), " trash=", sim.ps[0]["trash"])
	quit(0)
