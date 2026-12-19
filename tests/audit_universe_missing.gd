extends SceneTree
## 全卡池（跨系列构筑）实装审计：默认 39 张构筑之外的卡也必须有效果。
##
## 旧 audit_effects_full 只遍历 CardDB.bundle()（默认卡组，play=false 的卡被跳过），
## 因此漏掉了大量「导入/全卡池可玩但效果表为空」的 OGN 卡。这里改用
## DeckStore.legend_bundle(..., "wild") 的运行时卡池，逐张检查 play=true 且卡面有文本
## 的单位/法术/装备：eff_of + spell_of 都为空就列为缺口。
##
## godot --headless --path . --script res://tests/audit_universe_missing.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")


## 去掉 [关键词]（含后面的括号解释）后剩下的文本；空 = 纯关键词卡。
func _strip_keywords(d: String) -> String:
	var out := ""
	var i := 0
	while i < d.length():
		var open := d.find("[", i)
		if open < 0:
			out += d.substr(i)
			break
		out += d.substr(i, open - i)
		var close := d.find("]", open)
		if close < 0:
			break
		var j := close + 1
		if j < d.length() and (d[j] == "（" or d[j] == "("):
			var depth := 0
			while j < d.length():
				if d[j] == "（" or d[j] == "(":
					depth += 1
				elif d[j] == "）" or d[j] == ")":
					depth -= 1
					if depth == 0:
						j += 1
						break
				j += 1
		i = j
	return out.strip_edges()


func _init() -> void:
	var bundle: Dictionary = DeckStore.legend_bundle(
		CARDDB.bundle_of("OGN"), "", "", "wild")
	var sim = SIM.new(bundle, 1)
	var kw_only: Array = []
	var real: Array = []
	for id_v in sim.cards.keys():
		var id := String(id_v)
		var c: Dictionary = sim.cards[id]
		if not bool(c.get("play", false)):
			continue
		var ty: Array = c.get("types", []) as Array
		if not (ty.has("Unit") or ty.has("Spell") or ty.has("Gear")):
			continue
		var d := String(c.get("desc", "")).strip_edges()
		if d == "" or d == "[无文本]":
			continue
		if not sim.eff_of(id).is_empty() or not sim.spell_of(id).is_empty():
			continue
		var rest := _strip_keywords(d)
		var line := "%s | %s | %s" % [id, String(c.get("name", "?")),
			rest.replace("\n", " ").substr(0, 80)]
		if rest == "":
			kw_only.append(line)
		else:
			real.append(line)
	print("=== 全卡池效果缺口 ===")
	print("纯关键词卡（缺 keyword 效果字段）：%d" % kw_only.size())
	for l in kw_only:
		print("  KW   " + String(l))
	print("卡面有实际效果文本但无效果表：%d" % real.size())
	for l in real:
		print("  MISS " + String(l))
	print("TOTAL_MISSING=%d" % (kw_only.size() + real.size()))
	quit()