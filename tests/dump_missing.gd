extends SceneTree
## 输出各卡池「可打出但效果表为空」的卡 id 清单（供分批实装用）。
## godot --headless --path . --script res://tests/dump_missing.gd

const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")


func _init() -> void:
	for pid in ["VEN", "SFD", "UNL", "OGN", "RAD"]:
		var bundle := CardDB.bundle_of(pid)
		var sim = BattleSim.new(bundle, 12345)
		print("### " + pid)
		for cid_v in sim.cards.keys():
			var cid := String(cid_v)
			var c: Dictionary = sim.cards[cid]
			if not bool(c.get("play", false)):
				continue
			var desc := String(c.get("desc", "")).strip_edges()
			if desc == "" or desc == "[无文本]":
				continue
			if not sim.eff_of(cid).is_empty() or not sim.spell_of(cid).is_empty():
				continue
			print(cid)
	quit(0)