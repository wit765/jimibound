extends SceneTree
## 一次性深度审计：导入 · 荒漠屠夫
##  1) 静态：每张卡在运行时是否有实装入口（eff_of / spell_of / 传奇 / 战场）
##  2) 动态：同卡组 AI 对打若干局，扫描战报里的「未实装 / 未实现」并核对不变量
## godot --headless --path . --script res://tools/_deck_audit.gd

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const SIM := preload("res://scripts/BattleSim.gd")

const DECK_NAME := "导入 · 荒漠屠夫"
const GAMES := 10


func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var rec := {}
	for r in DeckStore.decks_for_all():
		if String((r as Dictionary).get("name", "")) == DECK_NAME:
			rec = r
	if rec.is_empty():
		print("找不到卡组：", DECK_NAME)
		quit(1)
		return
	var lid := String(rec.get("legend", ""))
	var bundle: Dictionary = DeckStore.legend_bundle(base, lid, String(rec.get("hero", "")), "normal")
	var sim: Variant = SIM.new(bundle, 1, {"mode": "AI", "format": "normal"})

	# ---------- 静态 ----------
	print("== 静态：实装入口 ==")
	var ids: Array = []
	for cid in (rec.get("deck", []) as Array):
		if not ids.has(cid):
			ids.append(cid)
	ids.append(String(rec.get("hero", "")))
	ids.append(lid)
	for b in (rec.get("battlefields", []) as Array):
		ids.append(b)
	for s in (rec.get("sideboard", []) as Array):
		if not ids.has(s):
			ids.append(s)
	var missing: Array = []
	for id_v in ids:
		var cid := String(id_v)
		var cd: Dictionary = DeckStore.card_by_id(bundle, cid)
		if cd.is_empty():
			print("  ✗ 卡不存在：", cid)
			missing.append(cid)
			continue
		var nm := String(cd.get("name", "?"))
		var desc := String(cd.get("desc", cd.get("description", ""))).strip_edges()
		var ctype := String(cd.get("card_type", ""))
		if ctype == "":
			var ts: Array = cd.get("types", [])
			ctype = String(ts[0]) if not ts.is_empty() else ""
		var note := ""
		var has := false
		if ctype == "Battlefield":
			var in_conq: bool = (SIM.BF_CONQUER_EFFECTS as Array).has(cid)
			var in_hold: bool = (SIM.BF_HOLD_EFFECTS as Array).has(cid)
			has = in_conq or in_hold \
				or cid in ["rad-158-167", "unl-212-219", "unl-208-219"]
			note = "征服表=%s 据守表=%s" % [in_conq, in_hold]
		elif ctype == "Legend" or ctype == "Rune":
			has = true  # 传奇/符文单独在下面检查
		else:
			has = not (sim as Object).eff_of(cid).is_empty() \
				or not (sim as Object).spell_of(cid).is_empty()
			note = "eff=%d spell=%d" % [
				(sim as Object).eff_of(cid).size(),
				(sim as Object).spell_of(cid).size()]
			if desc != "" and not has:
				note += "  有卡面文本但无入口"
		if desc == "" and ctype != "Legend":
			note += "（无文本）"
		print("  %s %s [%s] %s  %s" % [
			"✓" if has else "✗", nm, cid, ctype, note])
		if not has:
			missing.append(cid)
	# 传奇
	var lg: Dictionary = DeckStore.legend_by_id(bundle, lid)
	var lg_impl := DeckStore._impl_text(String(lg.get("effect_id", "")), "",
		String(lg.get("name", "")))
	print("  %s 传奇「%s」%s" % ["✓" if lg_impl.find("已实装") >= 0 else "✗",
		String(lg.get("name", "")), lg_impl])
	if lg_impl.find("已实装") < 0:
		missing.append(lid)

	# ---------- 动态 ----------
	print("== 动态：%d 局 AI 对打，扫描未实装日志 ==" % GAMES)
	var bad_lines := []
	var bad_games := 0
	for seed_v in range(1, GAMES + 1):
		var lb: Dictionary = DeckStore.legend_bundle(base, lid, String(rec.get("hero", "")), "normal")
		var g: Variant = SIM.new(lb, seed_v, {
			"mode": "AI", "format": "normal", "ai_strength": "normal",
			"deck": rec.get("deck", []), "runes": rec.get("runes", []),
			"sideboard": rec.get("sideboard", [])})
		g.ai_both_sides = true
		g.new_game(true)
		var res: Dictionary = g.run_game(60)
		var inv: Array = g.invariants()
		var hits := []
		for row in (g.battle_log as Array):
			var m := String((row as Dictionary).get("m", ""))
			if m.find("未实装") >= 0 or m.find("未实现") >= 0 \
					or m.find("尚未实装") >= 0 or m.find("尚未实现") >= 0:
				hits.append(m)
		if not hits.is_empty() or not inv.is_empty():
			bad_games += 1
		for h in hits:
			if not bad_lines.has(h):
				bad_lines.append(h)
		print("  seed %2d：winner=%d 回合=%d 比分=%s guard=%d 不变量问题=%d 未实装日志=%d" % [
			seed_v, int(res.get("winner", -1)), int(res.get("turn", 0)),
			str(res.get("score", [])), int(res.get("guard", 0)),
			inv.size(), hits.size()])
		if not inv.is_empty():
			print("     ! ", str(inv).substr(0, 300))
	print("== 汇总：静态缺口 %d 张 %s；动态问题局 %d/%d，未实装日志种类 %d" % [
		missing.size(), str(missing), bad_games, GAMES, bad_lines.size()])
	for h in bad_lines:
		print("   LOG: ", h)
	quit(0 if missing.is_empty() and bad_lines.is_empty() else 1)