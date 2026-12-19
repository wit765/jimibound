extends SceneTree
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DeckModelStore := preload("res://scripts/DeckModelStore.gd")

func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	for r in DeckStore.decks_for_all():
		var sig := DeckModelStore.signature((r as Dictionary).get("deck", []), base)
		var has := DeckModelStore.has_model("bc", "normal", sig)
		print("%s\t%s\t%s" % [String(r.get("name", "")), sig, "REG" if has else "NEW"])
	quit(0)
