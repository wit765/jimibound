extends SceneTree
const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
func _init():
	var bundle := CardDB.bundle_of("ALL")
	var bfs := DeckStore.default_battlefields(bundle, 3, "normal")
	print("=== default battlefields ===")
	for item in bfs:
		var b := item as Dictionary
		var bid := String(b.get("id", ""))
		var info := DeckStore.battlefield_by_id(bundle, bid)
		var thumb := String(info.get("thumb", ""))
		print("BF bid=%s name=%s thumb=%s" % [bid, String(info.get("name","")), thumb])
		# 原图尺寸
		var disk := ProjectSettings.globalize_path("res://assets/cards/images/%s.png" % bid)
		if FileAccess.file_exists(disk):
			var img := Image.load_from_file(disk)
			if img != null:
				print("   BIG %dx%d mipmap=%s" % [img.get_width(), img.get_height(), str(img.has_mipmaps())])
		# 缩略图尺寸
		if ResourceLoader.exists(thumb):
			var t := load(thumb) as Texture2D
			if t != null:
				print("   THUMB %dx%d" % [t.get_width(), t.get_height()])
	quit(0)
