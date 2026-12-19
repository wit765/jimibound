extends SceneTree
const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")
const IDS := ["ven-075-166","ven-133-166","ven-054-166","ven-137-166","ven-034-166","ven-131-166","ven-025-166","ven-132-166","ven-060-166","ven-079-166","ven-148-166","ven-156-166","ven-130-166","ven-sp2-006","ven-187-166","ven-055-166","ven-039-166","ven-033-166","ven-077-166","ven-064-166","ven-103-166","ven-119-166","ven-126-166","ven-035-166","ven-028-166","ven-052-166"]
func _init() -> void:
	var sim = BattleSim.new(CardDB.bundle_of("VEN"), 1)
	for cid in IDS:
		var c: Dictionary = sim.cards.get(cid, {})
		print("== %s | %s | %s | E%d P%d M%s | %s" % [cid, c.get("name","?"), str(sim.primary_type(c)), int(c.get("energy",0)), int(c.get("power",0)), str(c.get("might","-")), str(c.get("power_domain",""))])
		print("   " + String(c.get("desc","")).replace("\n"," / "))
	quit(0)
