extends SceneTree
## 只读审计：运行时效果缺口补充检查
##  1) 无任何效果入口的卡（含 play 标记、类型），确认没有遗漏「可打出」的卡
##  2) 印刷关键词与效果表入口对照（同 audit_keywords，但打印运行时实际 eff 键）
## godot --headless --path . --script res://tests/audit_effect_gaps.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

func _init() -> void:
	var sim: Variant = SIM.new(CARDDB.bundle_of("OGN"), 1)
	var no_entry_playable := 0
	var no_entry_other := 0
	for c_v in CARDDB.enriched_cards():
		var c: Dictionary = c_v
		var cid := String(c.get("id", ""))
		var eff: Dictionary = sim.eff_of(cid)
		# 法术效果表（ops）与单位/装备效果表分开存放：任一非空即视为已接。
		if not eff.is_empty() or not sim.spell_of(cid).is_empty():
			continue
		var desc := String(c.get("desc", "")).strip_edges()
		var is_play := bool(c.get("play", false))
		if is_play and desc != "":
			no_entry_playable += 1
			print("NO_ENTRY_PLAYABLE %s | %s | %s | %s" % [cid,
				String(c.get("name", "")), String(c.get("card_type", "")),
				desc.replace("\n", " ").substr(0, 60)])
		else:
			no_entry_other += 1
	print("NO_ENTRY playable_with_text=%d other=%d" % [no_entry_playable, no_entry_other])
	# 关键词直接扫描：卡面首行出现关键词但效果表没有对应入口
	const KW_MAP := {
		"[待命]": ["ambush", "hidden"],
		"[坚守]": ["defender", "defender_n", "defender_if_solo_ally"],
		"[壁垒]": ["bulwark"],
		"[瞬息]": ["fleeting"],
		"[配合]": ["combo"],
	}
	var kw_gaps := 0
	for c_v2 in CARDDB.enriched_cards():
		var c2: Dictionary = c_v2
		var cid2 := String(c2.get("id", ""))
		var desc2 := String(c2.get("desc", "")).strip_edges()
		if desc2 == "" or desc2 == "[无文本]":
			continue
		var first_line := desc2.split("\n")[0]
		var eff2: Dictionary = sim.eff_of(cid2)
		var blob2 := JSON.stringify(eff2) + JSON.stringify(sim.spell_of(cid2))
		for kw2 in KW_MAP.keys():
			if not first_line.contains(String(kw2)):
				continue
			var hit2 := false
			for k2 in (KW_MAP[kw2] as Array):
				if blob2.find("\"%s\"" % String(k2)) >= 0:
					hit2 = true
					break
			if not hit2:
				kw_gaps += 1
				print("KW_GAP %s %s %s | %s" % [cid2,
					String(c2.get("name", "")), String(kw2), first_line.substr(0, 40)])
	print("KW_GAPS=%d" % kw_gaps)
	# 法术文本动词 vs ops 覆盖（启发式，人工复核用）
	const VERBS := {
		"摧毁": ["destroy", "kill", "damage_double"],
		"抽": ["draw"],
		"眩晕": ["stun"],
		"返回": ["bounce", "return_hand", "move_base", "to_hand"],
		"造成": ["damage"],
	}
	var verb_gaps := 0
	for c_v3 in CARDDB.enriched_cards():
		var c3: Dictionary = c_v3
		var cid3 := String(c3.get("id", ""))
		var sp3: Dictionary = sim.spell_of(cid3)
		if sp3.is_empty():
			continue
		var desc3 := String(c3.get("desc", ""))
		if desc3 == "" or desc3 == "[无文本]":
			continue
		var ops_blob := JSON.stringify(sp3.get("ops", []))
		for vb in VERBS.keys():
			if not desc3.contains(String(vb)):
				continue
			var hit3 := false
			for k3 in (VERBS[vb] as Array):
				if ops_blob.find(String(k3)) >= 0:
					hit3 = true
					break
			if not hit3:
				verb_gaps += 1
				print("SPELL_VERB_GAP %s %s | 文本含「%s」但 ops=%s" % [cid3,
					String(c3.get("name", "")), String(vb),
					ops_blob.substr(0, 80)])
	print("SPELL_VERB_GAPS=%d" % verb_gaps)
	# 关键词缺口的运行时 eff 键
	for cid in ["ogn-238-298", "ogn-238a-298", "ogn-137-298",
			"ogn-083-298", "ogn-213-298", "ogn-057-298", "ogn-053-298"]:
		print("EFF %s -> %s" % [cid, JSON.stringify(sim.eff_of(cid))])
	quit(0)