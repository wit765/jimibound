extends SceneTree
## 全卡池效果实装审计（只读）：列出「可打出、有卡面文本，但毫无效果表条目」的卡。
## 与 audit_cards.gd 的区别：这里跑 ALL 全池，去重后给出去重总数与按系列统计。
## godot --headless --path . --script res://tests/audit_effects_full.gd

const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")

func _init() -> void:
	var sim = BattleSim.new(CardDB.bundle(), 20261115)
	var missing := []
	var by_prefix := {}
	var twin_ok := 0
	var exact_alias := 0
	var total := 0
	for cid_v in sim.cards.keys():
		var cid := String(cid_v)
		var c: Dictionary = sim.cards[cid]
		if not bool(c.get("play", false)):
			continue
		var desc := String(c.get("desc", "")).strip_edges()
		if desc == "" or desc == "[无文本]":
			continue
		total += 1
		if not sim._eff_of_raw(cid).is_empty() or not sim._spell_of_raw(cid).is_empty():
			continue
		# 找同名的其他印刷（异画/星标/英雄副标题）是否已有效果表 → 可机械补齐
		var twin_has := false
		for other_v in sim.cards.keys():
			var other := String(other_v)
			if other == cid:
				continue
			var oc: Dictionary = sim.cards[other]
			if String(oc.get("name", "")) != String(c.get("name", "")):
				continue
			if not sim._eff_of_raw(other).is_empty() or not sim._spell_of_raw(other).is_empty():
				twin_has = true
				break
		if twin_has:
			twin_ok += 1
		# 精确同文本的同名印刷 → 可安全把效果表别名到对方
		var alias_twin := ""
		for other_v2 in sim.cards.keys():
			var other2 := String(other_v2)
			if other2 == cid:
				continue
			var oc2: Dictionary = sim.cards[other2]
			if String(oc2.get("name", "")) != String(c.get("name", "")):
				continue
			if String(oc2.get("desc", "")).strip_edges() != desc:
				continue
			if sim._eff_of_raw(other2).is_empty() and sim._spell_of_raw(other2).is_empty():
				continue
			alias_twin = other2
			break
		if alias_twin != "":
			exact_alias += 1
			print("  ALIAS %s -> %s" % [cid, alias_twin])
		missing.append("%s | %s | %s%s" % [cid, String(c.get("name", "?")),
			desc.replace("\n", " "), "  [TWIN-HAS-EFFECT]" if twin_has else ""])
		var pre := cid.split("-")[0]
		by_prefix[pre] = int(by_prefix.get(pre, 0)) + 1
	var eff_missing := 0
	for line in missing:
		var id_m := String(line).split(" | ")[0]
		if sim.eff_of(id_m).is_empty() and sim.spell_of(id_m).is_empty():
			eff_missing += 1
	print("FULL AUDIT: 可打出且有文本 %d · 无独立效果表 %d · 别名后仍缺 %d · 同名异画已有实现 %d · 精确同文本可别名 %d" % [
		total, missing.size(), eff_missing, twin_ok, exact_alias])
	var pres := by_prefix.keys()
	pres.sort()
	for p in pres:
		print("  SET %s: %d" % [String(p), int(by_prefix[p])])
	for m in missing:
		print("  MISSING " + String(m))
	quit()