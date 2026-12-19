extends SceneTree

## 验证 Godot 资源系统实际加载到的卡面贴图已是中文（而非只有磁盘文件被换掉）。
## 走 ResourceLoader → CompressedTexture2D.get_image()，覆盖导入缓存链路。

const IDS := [
	"ogn-002-298", "ogn-066-298", "ogn-007a-298", "ogn-299-star-298",
	"unl-196-219", "rad-r01", "ven-001-166", "sfd-030-221", "ogs-001-024",
]

func _init() -> void:
	var out := "res://reports/zh_thumb_check/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	for id in IDS:
		var tex := load("res://proto/thumbs/%s.jpg" % id) as Texture2D
		if tex == null:
			print("FAIL load %s" % id)
			continue
		var img := tex.get_image()
		if img == null or img.is_empty():
			print("FAIL image %s" % id)
			continue
		img.save_png(out + id + ".png")
		print("OK %s %s" % [id, str(img.get_size())])
	# 大图走运行时 Image.load_from_file（不进导入管线）
	var big := Image.load_from_file(ProjectSettings.globalize_path(
		"res://assets/cards/images/ogn-066-298.png"))
	if big != null:
		big.save_png(out + "big_ogn-066-298.png")
		print("OK big %s" % str(big.get_size()))
	else:
		print("FAIL big")
	quit(0)
