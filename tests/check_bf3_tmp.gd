extends SceneTree
const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
func _init():
	var bundle := CardDB.bundle_of("ALL")
	var bfs := DeckStore.default_battlefields(bundle, 3, "normal")
	for b in bfs:
		var d := b as Dictionary
		var id := String(d.get("id",""))
		var thumb := String(d.get("thumb",""))
		var name := String(d.get("name",""))
		print("BF id=%s name=%s thumb=%s" % [id, name, thumb])
	quit(0)
