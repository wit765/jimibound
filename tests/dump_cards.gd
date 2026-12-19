extends SceneTree
const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")
const IDS := ["ven-048-166","ven-116-166","ven-040-166","ven-154-166","ven-150-166","ven-056-166","ven-074-166","ven-185-166","ven-050-166","ven-135-166","ven-178-166","ven-125-166","ven-085-166","ven-169-166","ven-075-166","ven-180-166","ven-133-166","ven-054-166","ven-137-166","ven-034-166"]
func _init() -> void:
	var sim = BattleSim.new(CardDB.bundle_of("VEN"), 1)
	for cid in IDS:
		var c: Dictionary = sim.cards.get(cid, {})
		print("== %s | %s | %s | energy=%d power=%d might=%s" % [cid, c.get("name","?"), c.get("type","?"), int(c.get("energy",0)), int(c.get("power",0)), str(c.get("might","-"))])
		print("   " + String(c.get("desc","")).replace("\n"," / "))
	quit(0)
