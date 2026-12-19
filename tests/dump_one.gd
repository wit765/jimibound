extends SceneTree
const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")
func _init() -> void:
	var sim = BattleSim.new(CardDB.bundle_of("VEN"), 1)
	for cid in ["ven-016-166","ven-048-166","ven-034-166","ven-169-166"]:
		print(cid, " might=", sim.cards[cid].get("might"), " name=", sim.cards[cid].get("name"), " dom=", sim.cards[cid].get("power_domain"))
	quit(0)
