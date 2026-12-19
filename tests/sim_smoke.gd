extends SceneTree
## Headless 整局回归：godot --headless --path . --script res://tests/sim_smoke.gd
## 对齐 proto/battle.template.html 的 tools/verify_proto.js 口径。
## v0.4 追加：领域身份合法性、12 张符文守恒、两条费用真实支付。

const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")

const GAMES := 10


func _init() -> void:
	var bundle := CardDB.bundle()
	var game: Dictionary = bundle.get("game", {})
	if game.is_empty():
		print("FAIL godot_game_data.json 无法读取")
		quit(1)
		return
	var lg: Dictionary = game.get("legend", {})
	var meta: Dictionary = game.get("meta", {})
	var ident: Array = meta.get("domain_identity", [])
	var rune_deck: Array = game.get("rune_deck", [])
	var deck: Array = game.get("deck", [])
	var card_list: Array = game.get("cards", [])
	var by_id := {}
	for c in card_list:
		by_id[String(c["id"])] = c

	print("POOL=%d DECK=%d LEGEND=%s(%s) CARDS=%d BF=%d" % [
		int(meta.get("pool_size", 0)), deck.size(),
		String(lg.get("name", "?")), String(lg.get("id", "?")),
		card_list.size(), (game.get("battlefields", []) as Array).size()
	])
	var setup_bad: Array = []
	if deck.size() != 39 or lg.is_empty():
		setup_bad.append("卡组口径不是 39 主牌 + 1 传奇")
	if ident.size() != 2:
		setup_bad.append("传奇领域身份不是两色：%s" % str(ident))
	if rune_deck.size() != 12:
		setup_bad.append("符文牌堆不是 12 张：%d" % rune_deck.size())
	var illegal_main := 0
	var illegal_rune := 0
	for cid in deck:
		var cc: Dictionary = by_id.get(String(cid), {})
		if cc.is_empty() or not bool(cc.get("legal", false)):
			illegal_main += 1
			continue
		for d in (cc.get("domains", []) as Array):
			var dd := String(d)
			if dd != "" and dd != "colorless" and not ident.has(dd):
				illegal_main += 1
	for r in rune_deck:
		if not ident.has(String((r as Dictionary).get("domain", ""))):
			illegal_rune += 1
	if illegal_main > 0:
		setup_bad.append("主牌越界 %d 张" % illegal_main)
	if illegal_rune > 0:
		setup_bad.append("符文越界 %d 张" % illegal_rune)
	print("DOMAIN identity=%s legal_units=%d illegal_units=%d rune_deck=%d split=%s bad_main=%d bad_rune=%d" % [
		str(ident), int(meta.get("legal_units", 0)), int(meta.get("illegal_units", 0)),
		rune_deck.size(), str(meta.get("rune_split", {})), illegal_main, illegal_rune
	])
	if not setup_bad.is_empty():
		for b in setup_bad:
			print("FAIL " + String(b))
		print("RESULT FAIL")
		quit(1)
		return

	var wins := [0, 0]
	var turns := []
	var total_sd := 0
	var total_hold := 0
	var total_conq := 0
	var total_leg := 0
	var total_power := 0
	var total_recycle := 0
	var bad_total := 0
	var unfinished := 0
	for i in range(GAMES):
		var sim = BattleSim.new(bundle, 20261110 + i * 7919)
		var r: Dictionary = sim.run_game(60)
		var bad: Array = sim.invariants()
		var w := int(r["winner"])
		if w >= 0 and w <= 1:
			wins[w] += 1
		else:
			unfinished += 1
		turns.append(int(r["turn"]))
		total_sd += int(r["showdowns"])
		total_hold += int(r["holds"])
		total_conq += int(r["conquers"])
		total_leg += int(r["legend_draws"])
		total_power += int(r["power_paid"])
		total_recycle += int(r["runes_recycled"])
		bad_total += bad.size()
		# 符文总数守恒（场上 + 牌库 = 12），invariants 已覆盖，这里显式复核
		for s in range(2):
			var p: Dictionary = sim.ps[s]
			if (p["rune_field"] as Array).size() + (p["rune_deck"] as Array).size() != 12:
				bad_total += 1
				print("FAIL 符文守恒破裂 side=%d" % s)
		# effect-debt：整局里不允许出现「数据声明了但引擎没处理」的 op。
		var unk: Array = sim.unknown_ops
		if not unk.is_empty():
			bad_total += unk.size()
			print("FAIL 未识别 op %d 个: %s" % [unk.size(), str(unk.slice(0, 3))])
		print("GAME %02d winner=%d turn=%d score=%s showdown=%d hold=%d conquer=%d legend=%d power=%d recycle=%d actions=%d bad=%d %s" % [
			i + 1, w, int(r["turn"]), str(r["score"]), int(r["showdowns"]),
			int(r["holds"]), int(r["conquers"]), int(r["legend_draws"]),
			int(r["power_paid"]), int(r["runes_recycled"]),
			int(r["guard"]), bad.size(), str(bad.slice(0, 3))
		])

	var min_t: int = int(turns.min())
	var max_t: int = int(turns.max())
	print("SUMMARY games=%d wins(玩家/AI)=%d/%d unfinished=%d turns=%d..%d showdown=%d hold=%d conquer=%d legend=%d power=%d recycle=%d bad=%d" % [
		GAMES, wins[0], wins[1], unfinished, min_t, max_t,
		total_sd, total_hold, total_conq, total_leg, total_power, total_recycle, bad_total
	])
	if total_leg == 0:
		bad_total += 1
		print("WARN 传奇效果 10 局内 0 次触发，传奇槽位可能只是摆设")
	if total_power == 0 or total_recycle == 0:
		bad_total += 1
		print("WARN 符能费用 0 次支付，分色回收可能没接进规则内核")
	if unfinished > 0 or bad_total > 0 or max_t > 20:
		print("RESULT FAIL")
		quit(1)
	else:
		print("RESULT PASS")
		quit(0)
