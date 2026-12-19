extends SceneTree
const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
func _init() -> void:
	var b := CardDB.bundle_of("OGN")
	var lgs := DeckStore.legends(b)
	print("LEGENDS ", lgs.size())
	for lg in lgs:
		print("%s | %s | %s | %s | %s" % [String(lg.get("id","")), String(lg.get("name","")), String(lg.get("set","")), String(lg.get("effect_id","")), String(lg.get("description","")).replace("\n"," ")])
	quit(0)
