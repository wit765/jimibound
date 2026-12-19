extends SceneTree
## 列出当前卡组档案的签名与注册格式（normal / wild / none），供全卡组训练筛选。
## godot --headless --path . --script res://tools/classify_decks.gd

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DMS := preload("res://scripts/DeckModelStore.gd")


func _init() -> void:
	var bundle: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	for d in DeckStore.decks_for_all():
		var deck: Array = (d.get("deck", []) as Array)
		var sig: String = DMS.signature(deck, bundle)
		var fmt := "none"
		if not DMS.entry("normal", sig).is_empty():
			fmt = "normal"
		elif not DMS.entry("wild", sig).is_empty():
			fmt = "wild"
		print("%s\t%s\t%s" % [String(d.get("name", "")), fmt, sig])
	quit(0)