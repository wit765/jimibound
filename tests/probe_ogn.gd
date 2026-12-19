extends SceneTree
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
func _init() -> void:
	print("P0")
	var sim: Variant = SIM.new(CARDDB.bundle_of("OGN"), 20261110)
	print("P1")
	sim.phase = "MAIN"; sim.side = 0; sim.winner = -1
	for cid in ["ogn-030a-298","ogn-039a-298","ogn-197a-298","ogn-202-298","ogn-202a-298","ogn-205a-298","ogn-041-298","ogn-041a-298","ogn-167-298","ogn-193a-298","ogn-196-298","ogn-174-298","ogn-027-298","ogn-027a-298","ogn-002-298","ogn-035-298","ogn-195-298"]:
		print(cid, " eff=", sim.eff_of(cid))
	print("P2")
	sim.ps[0]["trash"] = ["a","b","c","d"]
	print("cost", sim.unit_energy_cost(0,"ogn-195-298"))
	print("P3")
	sim.side = 1
	sim.ambush[0] = ["ogn-197a-298"]
	print("flip", sim.ambush_flip(0,0,2))
	print("P4")
	quit(0)
