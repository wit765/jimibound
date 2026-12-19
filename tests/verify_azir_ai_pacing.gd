extends "res://tests/EffectTestBase.gd"
## 沙漠皇帝 AI 节奏回归（2026-12-03 维护者反馈）：
##   · 不再一口气把手里装备全铺光；
##   · 每回合保留「一件武装 + [1]」给传奇 [T] 召黄沙士兵；
##   · 召出的沙兵自动 [百炼] 装配一件武装；
##   · 需要战力打架时可以多铺装备，但装配只给战场单位，不给基地休眠单位。
## godot --headless --path . --script res://tests/verify_azir_ai_pacing.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func runes(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": "calm", "exhausted": false})
		out.append({"domain": "order", "exhausted": false})
	return out.slice(0, n)


func mk() -> Variant:
	var base: Dictionary = CARDDB.bundle_of("SFD")
	var b: Dictionary = DeckStore.legend_bundle(base, "sfd-247-221", "sfd-177-221", "wild")
	var s: Variant = SIM.new(b, 20261203)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = false
	s.hero_played = [true, true]
	# 基地放一个单位，装备才有合法宿主。
	var u: Dictionary = {"uid": s.uid_seq, "cid": "ogn-045-298", "side": 0,
		"col": 0, "row": int(s.DEPLOY[0]), "exhausted": false, "damage": 0,
		"buff_s": 0, "move_count": 0, "immune": false,
		"card": s.cards.get("ogn-045-298", {}), "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	s.ps[0]["deck"] = ["ogn-045-298", "ogn-058-298"]
	return s


func add_unit(s: Variant, cid: String, side: int, col: int, row: int,
		exhausted: bool = false) -> Dictionary:
	var u: Dictionary = {"uid": s.uid_seq, "cid": cid, "side": side,
		"col": col, "row": row, "exhausted": exhausted, "damage": 0,
		"buff_s": 0, "move_count": 0, "immune": false,
		"card": s.cards.get(cid, {}), "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	return u


func tokens_named(s: Variant, nm: String) -> Array:
	var out: Array = []
	for u in s.units:
		if int(u["side"]) == 0 \
				and String((u.get("card", {}) as Dictionary).get("name", "")) == nm:
			out.append(u)
	return out


## 跑完当前主阶段；返回动作类型序列。
func run_turn(s: Variant, limit: int = 12) -> Array:
	var kinds: Array = []
	var turn0 := int(s.turn)
	for _i in range(limit):
		var a: Dictionary = s.plan_action(0)
		if a.is_empty() or String(a.get("type", "")) == "end":
			break
		kinds.append(String(a.get("type", "")))
		s.apply_action(a)
		# 战斗/结算可能结束本回合：只统计当前这一回合的动作。
		if int(s.side) != 0 or int(s.turn) != turn0:
			break
		var guard := 0
		while not s.pending_target.is_empty() and guard < 8:
			guard += 1
			var opts: Array = s.pending_choice_options(0)
			if opts.is_empty():
				break
			s.pending_choice_apply(0, 0)
		s._resolve_all_chain_now()
	return kinds


func start_turn(s: Variant) -> void:
	s.legend_ready[0] = true
	s.legend_t_used[0] = false
	s.gear_played_this_turn[0] = 0
	s.equipment_played_this_turn[0] = 0
	s.plays_this_turn[0] = 0
	s.ps[0]["rune_field"] = runes(12)


func run() -> void:
	# ---------- 第一回合：只铺 1 件武装，然后 [T] 召兵 ----------
	var s: Variant = mk()
	s.ps[0]["hand"] = ["sfd-033-221", "sfd-153-221", "unl-039-219",
		"sfd-042-221", "ven-027-166", "sfd-161-221"]
	start_turn(s)
	var kinds := run_turn(s)
	var gear_n := kinds.count("gear")
	check(gear_n == 1, "一回合只打 1 件装备（实际 %d：%s）" % [gear_n, str(kinds)])
	check(kinds.count("equip") == 0, "无战斗压力时不应花符能装配（动作：%s）" % str(kinds))
	check(kinds.has("legend_t"), "应先点亮武装再用传奇 [T]（动作：%s）" % str(kinds))
	check(bool(s.legend_t_used[0]) and not bool(s.legend_ready[0]),
		"传奇 [T] 用后应休眠")
	check(int(s.equipment_played_this_turn[0]) == 1,
		"本回合武装计数应为 1（实际 %d）" % int(s.equipment_played_this_turn[0]))
	check((s.gear[0] as Array).size() == 1,
		"装备区只应有 1 件装备（实际 %d）" % (s.gear[0] as Array).size())
	var toks := tokens_named(s, "黄沙士兵")
	check(toks.size() == 1, "应召出 1 名黄沙士兵（实际 %d）" % toks.size())
	if toks.size() == 1:
		var tok_uid := int((toks[0] as Dictionary)["uid"])
		var attached := false
		for g in (s.gear[0] as Array):
			if int((g as Dictionary).get("host_uid", -1)) == tok_uid:
				attached = true
		check(attached, "沙兵应通过 [百炼] 自动装配一件武装")
	var held := (s.ps[0]["hand"] as Array).size()
	check(held >= 4, "剩余装备应留在手里供下回合（实际手牌 %d）" % held)

	# ---------- 第二回合：再铺 1 件，继续 [T] ----------
	start_turn(s)
	var kinds2 := run_turn(s)
	check(kinds2.count("gear") == 1,
		"第二回合仍只打 1 件装备（实际 %d：%s）" % [kinds2.count("gear"), str(kinds2)])
	check(kinds2.has("legend_t"), "第二回合应继续使用传奇 [T]（动作：%s）" % str(kinds2))
	check(tokens_named(s, "黄沙士兵").size() == 2,
		"两回合应召出 2 名黄沙士兵（实际 %d）" % tokens_named(s, "黄沙士兵").size())

	# ---------- 需要战力打架时：允许多铺装备，但只装配战场单位 ----------
	var sc: Variant = mk()
	# 己方战场单位已横置（只能防守），不会主动移动/交战；对方大军压境 →
# AI 应额外铺战力装备，但装配仍只给战场单位，不给基地休眠单位。
	var fighter := add_unit(sc, "sfd-065-221", 0, 0, int(sc.BF_ROW), true)
	var decoy := add_unit(sc, "sfd-233-star-221", 0, 3, int(sc.DEPLOY[0]), true)
	add_unit(sc, "sfd-101-221", 1, 1, int(sc.BF_ROW), false)
	sc.ps[0]["hand"] = ["sfd-033-221", "sfd-153-221", "unl-039-219", "sfd-161-221"]
	sc.ps[0]["rune_field"] = runes(12)
	start_turn(sc)
	var kinds_c := run_turn(sc)
	check(kinds_c.count("gear") >= 2,
		"战场需要战力时应允许多铺装备（实际 %d：%s）" % [kinds_c.count("gear"), str(kinds_c)])
	check(tokens_named(sc, "黄沙士兵").size() == 1,
		"打架时仍应用传奇 [T] 召出黄沙士兵（实际 %d）" % tokens_named(sc, "黄沙士兵").size())
	var fighter_has_gear := false
	var decoy_has_gear := false
	for g in (sc.gear[0] as Array):
		var host := int((g as Dictionary).get("host_uid", -1))
		if host == int(fighter["uid"]):
			fighter_has_gear = true
		if host == int(decoy["uid"]):
			decoy_has_gear = true
	check(fighter_has_gear, "装配应贴给战场单位")
	check(not decoy_has_gear, "不应把装配符能花在基地休眠单位上")

	# ---------- 基地活跃单位：可以先装配，再移动到战场击杀 ----------
	var sb: Variant = mk()
	var base_fighter := add_unit(sb, "sfd-065-221", 0, 0, int(sb.DEPLOY[0]), false)
	var base_decoy := add_unit(sb, "sfd-233-star-221", 0, 3, int(sb.DEPLOY[0]), true)
	add_unit(sb, "sfd-149-221", 1, 1, int(sb.BF_ROW), false)
	sb.ps[0]["hand"] = ["sfd-161-221", "sfd-033-221"]
	sb.ps[0]["rune_field"] = runes(12)
	start_turn(sb)
	var kinds_b := run_turn(sb)
	var base_fighter_gear := false
	var base_decoy_gear := false
	for g in (sb.gear[0] as Array):
		var host := int((g as Dictionary).get("host_uid", -1))
		if host == int(base_fighter["uid"]):
			base_fighter_gear = true
		if host == int(base_decoy["uid"]):
			base_decoy_gear = true
	check(base_fighter_gear, "基地活跃单位应能先装配再出击（动作：%s）" % str(kinds_b))
	check(not base_decoy_gear, "基地休眠单位仍不应被装配")

	print("AZIR_AI_PACING pass=%d fail=%d" % [passc, fails.size()])
	if fails.is_empty():
		quit(0)
	else:
		for f in fails:
			print("  FAIL " + String(f))
		quit(1)