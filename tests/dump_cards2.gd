extends SceneTree
const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")
const IDS := ["ven-075-166","ven-133-166","ven-054-166","ven-137-166","ven-034-166","ven-169-166","ven-180-166","ven-125-166","ven-135-166"]
func _init() -> void:
	var sim = BattleSim.new(CardDB.bundle_of("VEN"), 1)
	for cid in IDS:
		var c: Dictionary = sim.cards.get(cid, {})
		print("== %s | %s | type=%s | prim=%s" % [cid, c.get("name","?"), str(c.get("types",[])), str(sim.primary_type(c))])
		for k in ["energy","power","power_domain","might","tags","on_play","effect"]:
			if c.has(k):
				print("   %s=%s" % [k, str(c[k])])
	quit(0)
