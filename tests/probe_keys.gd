extends SceneTree
## 打印各效果表已使用的字段名，便于批量补卡时复用既有词汇。
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")


func _init() -> void:
	var s = SIM.new(CARDDB.bundle_of("OGN"), 1)
	var tables := {
		"VEN_EFFECTS": s.VEN_EFFECTS, "VEN_SPELLS": s.VEN_SPELLS,
		"VEN_GEAR": s.VEN_GEAR,
		"SFD_EFFECTS": s.SFD_EFFECTS, "SFD_SPELLS": s.SFD_SPELLS,
		"SFD_GEAR": s.SFD_GEAR,
		"UNL_EFFECTS": s.UNL_EFFECTS, "UNL_SPELLS": s.UNL_SPELLS,
		"UNL_GEAR": s.UNL_GEAR,
	}
	for nm in tables.keys():
		var setk := {}
		for cid in (tables[nm] as Dictionary).keys():
			var d: Dictionary = tables[nm][cid]
			for k in d.keys():
				setk[String(k)] = true
		var arr: Array = setk.keys()
		arr.sort()
		print("== %s" % nm)
		print("  " + " ".join(arr))
	quit(0)