extends SceneTree
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
func _init() -> void:
	var bundle: Dictionary = DeckStore.legend_bundle(CARDDB.bundle_of("OGN"), "", "", "wild")
	var sim = SIM.new(bundle, 1)
	for id_v in sim.cards.keys():
		var id := String(id_v)
		var c: Dictionary = sim.cards[id]
		if not bool(c.get("play", false)):
			continue
		var ty: Array = c.get("types", []) as Array
		if not (ty.has("Unit") or ty.has("Spell") or ty.has("Gear")):
			continue
		var d := String(c.get("desc", "")).strip_edges()
		if d == "" or d == "[无文本]":
			continue
		var rec := {"id": id, "name": String(c.get("name","")), "types": ty,
			"desc": d, "eff": sim.eff_of(id), "spell": sim.spell_of(id),
			"set": String(c.get("set_id",""))}
		print("@@@" + JSON.stringify(rec))
	quit()
