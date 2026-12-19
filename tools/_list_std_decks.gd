extends SceneTree
const DeckStore := preload("res://scripts/DeckStore.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	print("TOTAL=", recs.size())
	for r in recs:
		var d: Dictionary = r
		var banned := DeckStore.record_has_banned(base, d, "normal")
		print(("WILD  " if banned else "STD   "), String(d.get("name","")),
			" legend=", String(d.get("legend","")), " bf=", str(d.get("battlefields", [])))
	var vis: Array = DeckStore.visible_decks(base, recs, "normal")
	print("VISIBLE_STD=", vis.size())
	for r in vis:
		print("  ", String((r as Dictionary).get("name","")))
	quit(0)
