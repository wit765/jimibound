extends SceneTree
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")
func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var setup := {"mode": "AI", "format": "normal", "first_side": 1}
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261115, setup)
	sim.finish_mulligan()
	var domains := []
	for r in (sim.ps[0]["rune_deck"] as Array):
		domains.append(String((r as Dictionary).get("domain", "?")))
	print("DECK_DOMAINS=" + str(domains))
	print("IDENTITY=" + str(sim.domain_identity))
	quit()
