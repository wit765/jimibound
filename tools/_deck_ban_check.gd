extends SceneTree
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	for r in DeckStore.decks_for_all():
		var nm := String(r.get("name", ""))
		if not (nm.contains("放逐之刃") or nm.contains("沙漠皇帝") or nm.contains("愁云使者") or nm.contains("痛苦之拥")):
			continue
		var bad: Array = []
		for cid in (r.get("deck", []) as Array):
			if DeckStore.is_banned_id(base, String(cid), "normal"):
				bad.append(String(cid))
		for bid in (r.get("battlefields", []) as Array):
			if DeckStore.is_banned_id(base, String(bid), "normal"):
				bad.append("BF:" + String(bid))
		print(nm, " banned=", bad)
	quit(0)
