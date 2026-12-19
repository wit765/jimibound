extends SceneTree
## 卡牌实装审计：逐卡池检查「39 张主牌」里哪些卡有效果文本但效果表为空。
## 只读，不改状态；用于规划下一批要接的卡。
## godot --headless --path . --script res://tests/audit_cards.gd

const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")


func _init() -> void:
	for pid in ["OGN", "VEN", "RAD", "SFD", "UNL"]:
		var bundle := CardDB.bundle_of(pid)
		var sim = BattleSim.new(bundle, 12345)
		var deck: Array = (bundle["game"].get("deck", []) as Array)
		var missing: Array = []
		var vanilla := 0
		for cid_v in deck:
			var cid := String(cid_v)
			var c: Dictionary = sim.cards.get(cid, {})
			var desc := String(c.get("desc", "")).strip_edges()
			var eff: Dictionary = sim.eff_of(cid)
			var sp: Dictionary = sim.spell_of(cid)
			var has: bool = not eff.is_empty() or not sp.is_empty()
			if not has and desc != "" and desc != "[无文本]":
				missing.append("%s | %s | %s" % [
					cid, String(c.get("name", "?")), desc.replace("\n", " ")])
			elif not has:
				vanilla += 1
		print("=== %s · 主牌 %d · 无效果文本 %d · 有文本但未接 %d ===" % [
			pid, deck.size(), vanilla, missing.size()])
		for m in missing:
			print("  MISSING " + String(m))
		# 全卡池：所有 play=true 的卡里，有描述但效果表为空的（不进主牌、但可被测试/换牌池使用）。
		var all_missing: Array = []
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
			all_missing.append("%s | %s | %s" % [
				cid, String(c.get("name", "?")), desc.replace("\n", " ")])
		print("  -- 全池可打出卡：有文本但未接 %d --" % all_missing.size())
		for m in all_missing:
			print("  SIDE " + String(m))
	quit(0)