extends SceneTree
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")
func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 1, {"mode": "AI", "format": "normal", "first_side": 1})
	var cid := "unl-053-219"
	var eff: Dictionary = sim.eff_of(cid)
	print("eff_keys=" + str(eff.keys()))
	print("on_play=" + str(eff.get("on_play", "无")))
	print("ptype=" + str(sim.primary_type(sim.cards[cid])))
	print("use_trigger=" + str(sim._use_trigger_chain()))
	quit()
