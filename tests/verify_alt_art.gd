extends "res://tests/EffectTestBase.gd"
## 全量异画审计：
##   1) 所有 showcase / a / star / SP 异画都要有英文名映射；
##   2) 传奇 / 可构筑卡的公开卡号必须精确解析到该异画 id；
##   3) 同一张卡的多印刷组里，基础卡号 + A 必须落到同组异画。
## godot --headless --path . --script res://tests/verify_alt_art.gd

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

var bundle: Dictionary


func norm_code(s: String) -> String:
	var x := s.strip_edges().to_upper().replace(" ", "")
	var slash := x.find("/")
	if slash >= 0:
		x = x.substr(0, slash)
	return x


func is_alt(c: Dictionary) -> bool:
	if String(c.get("rarity", "")) == "showcase":
		return true
	var id := String(c.get("id", "")).to_lower()
	var code := String(c.get("public_code", "")).to_lower()
	return id.find("-star-") >= 0 or id.find("-sp") >= 0 \
		or code.find("*") >= 0 or code.find("sp") >= 0 \
		or RegEx.create_from_string("[0-9]a(/|-|$)").search(code) != null


func is_playable(c: Dictionary) -> bool:
	var t: Array = c.get("types", [])
	if t.has("Rune") or t.has("Battlefield") or t.has("Legend"):
		return false
	if (c.get("super_types", []) as Array).has("Token"):
		return false
	if (c.get("super_types", []) as Array).has("Basic"):
		return false
	return true


func group_key(c: Dictionary) -> String:
	return "|".join([
		str(c.get("name", "")), str(c.get("subtitle", "")),
		str(c.get("set_id", "")), str(c.get("types", [])),
		str(c.get("super_types", [])),
	])


func run() -> void:
	bundle = CARDDB.bundle_of("OGN")
	var all: Array = ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array)
	var groups := {}
	for c in all:
		var cd: Dictionary = c
		var k := group_key(cd)
		if not groups.has(k):
			groups[k] = []
		(groups[k] as Array).append(cd)

	# 英文名覆盖 id
	var en_ids := {}
	var f := FileAccess.open("res://data/card_names.json", FileAccess.READ)
	var nm: Variant = JSON.parse_string(f.get_as_text()) if f != null else {}
	if typeof(nm) == TYPE_DICTIONARY:
		var en: Variant = (nm as Dictionary).get("en", {})
		if typeof(en) == TYPE_DICTIONARY:
			for arr in (en as Dictionary).values():
				for x in (arr as Array):
					en_ids[String(x)] = true

	# 1) 所有异画：精确卡号 + 英文覆盖
	var alt_total := 0
	var exact_fail := 0
	var en_fail := 0
	for c in all:
		var cd: Dictionary = c
		if not is_alt(cd):
			continue
		alt_total += 1
		var aid := String(cd.get("id", ""))
		# 用完整公开卡号（含 /221-P 后缀）：同号异画的区别只在尾部，截断后无法回到自身。
		var acode := String(cd.get("public_code", ""))
		var types: Array = cd.get("types", [])
		if types.has("Legend"):
			if DeckStore.resolve_legend_code(bundle, acode) != aid:
				exact_fail += 1
				fails.append("传奇异画 %s %s 卡号 %s 未精确解析" % [aid, cd.get("name"), acode])
		elif is_playable(cd):
			var got := DeckStore.resolve_card_code(bundle, acode)
			if got != aid:
				exact_fail += 1
				fails.append("异画 %s %s 卡号 %s 解析为「%s」" % [aid, cd.get("name"), acode, got])
		if not en_ids.has(aid):
			en_fail += 1
			fails.append("异画 %s %s 没有英文名映射" % [aid, cd.get("name")])
		else:
			passc += 1

	# 2) 多印刷组：基础号 + A
	var groups_multi := 0
	var altplus_fail := 0
	for k in groups.keys():
		var arr: Array = groups[k]
		if arr.size() < 2:
			continue
		groups_multi += 1
		var base: Dictionary = {}
		for c in arr:
			var cd: Dictionary = c
			if not is_alt(cd):
				if base.is_empty() or int(cd.get("collector_number", 9999)) < int(base.get("collector_number", 9999)):
					base = cd
		if base.is_empty():
			base = arr[0]
		var base_code := norm_code(String(base.get("public_code", "")))
		var base_is_legend := (base.get("types", []) as Array).has("Legend")
		var base_playable := is_playable(base) and not base_is_legend
		if base_code == "" or not (base_is_legend or base_playable):
			continue
		var synthetic := base_code + "A"
		var by_a := ""
		if base_is_legend:
			by_a = DeckStore.resolve_legend_code(bundle, synthetic)
		else:
			by_a = DeckStore.resolve_card_code(bundle, synthetic)
		var in_group := false
		for x in arr:
			if String((x as Dictionary).get("id", "")) == by_a:
				in_group = true
				break
		if not in_group:
			altplus_fail += 1
			if altplus_fail <= 20:
				fails.append("基础号 %s + A 未落到同组异画，实际「%s」" % [base_code, by_a])
		else:
			passc += 1

	printerr("[alt] 异画=%d 多印刷组=%d 精确卡号失败=%d 基础+A失败=%d 英文覆盖失败=%d" % [
		alt_total, groups_multi, exact_fail, altplus_fail, en_fail])
	if fails.is_empty():
		printerr("[alt] 通过 %d / 失败 0" % passc)
		quit(0)
	else:
		for x in fails:
			printerr("  ALT FAIL: " + String(x))
		printerr("[alt] 通过 %d / 失败 %d" % [passc, fails.size()])
		quit(1)