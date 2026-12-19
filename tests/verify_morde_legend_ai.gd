extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-07）：铁铠冥魂（rad-143 异画 / rad-170 正主）的传奇 [T]
## 从废牌堆放逐一个单位/装备 → 限定符能；AI 必须愿意主动使用。
## godot --headless --path . --script res://tests/verify_morde_legend_ai.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261207)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ai_both_sides = true
	s.ui_reactions = true
	s.log_enabled = false
	s.fx_enabled = false
	s.legend = {"id": "rad-143-167", "name": "铁铠冥魂", "description": ""}
	s.legend_effect = "legend_rad_170_167"
	s.legend_effect_side = ["legend_rad_170_167", ""]
	s.legend_name_side = ["铁铠冥魂", ""]
	s.legend_ready = [true, true]
	s.legend_t_used = [false, false]
	s.ps[0]["hand"] = []
	s.ps[0]["trash"] = []
	s.ps[0]["rune_field"] = []
	s.ps[0]["rune_deck"] = []
	s.ps[1]["hand"] = []
	s.ps[1]["trash"] = []
	s.ps[1]["rune_field"] = []
	s.ps[1]["rune_deck"] = []
	return s


func add_board_unit(sim: Variant, cid: String, side: int) -> Dictionary:
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_deploy_col(side), "row": sim.DEPLOY[side],
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func runes(sim: Variant, n: int, domain: String = "fury") -> void:
	var f: Array = []
	for i in range(n):
		f.append({"domain": domain, "exhausted": false})
	sim.ps[0]["rune_field"] = f


func run() -> void:
	var s: Variant = mk()
	# 手牌里有一张需要符能的单位（rad-020 莫德凯撒 7 费 + 1 符能）；
	# 废牌堆有一张单位可放逐；场上有一名友方单位。
	runes(s, 8, "fury")
	if s.cards.has("rad-020-167"):
		s.ps[0]["hand"] = ["rad-020-167"]
	elif s.cards.has("rad-137-167"):
		s.ps[0]["hand"] = ["rad-137-167"]
	else:
		s.ps[0]["hand"] = ["ogn-010-298"]
	s.ps[0]["trash"] = ["ogn-010-298"]
	add_board_unit(s, "ogn-010-298", 0)
	s.recompute_control()

	check(s._legend_is("rad-170-167", 0), "传奇效果应折算到 rad-170 分支")
	check(s._ai_card_wants_power(0, "unit") or s._ai_card_wants_power(0, "gear"),
		"手牌应有需要符能的单位/装备")
	check(s._ai_wants_legend_t(0), "AI 应愿意发动铁铠冥魂 [T]")
	var acts: Array = s.enumerate_actions(0)
	var has_lt := false
	for a in acts:
		if String((a as Dictionary).get("type", "")) == "legend_t":
			has_lt = true
			break
	check(has_lt, "enumerate_actions 应列出 legend_t")

	var kind: String = s.apply_action({"type": "legend_t"})
	check(kind == "legend", "apply_action 应执行传奇（实际 %s）" % kind)
	check(not s.pending_target.is_empty(), "应挂起「放逐哪张牌」的 rad_pick")
	check(String(s.pending_target.get("kind", "")) == "rad_pick",
		"待决类型应为 rad_pick（实际 %s）" % String(s.pending_target.get("kind", "")))
	if not s.pending_target.is_empty():
		s.auto_resolve_target(0)
	check(int(s.rad_restricted_power[0]) == 1,
		"放逐后应获得 1 点限定符能（实际 %d）" % int(s.rad_restricted_power[0]))
	check((s.banished[0] as Array).has("ogn-010-298"),
		"废牌堆单位应进入放逐区")
	check(not (s.ps[0]["trash"] as Array).has("ogn-010-298"),
		"废牌堆单位应被移出废牌堆")

	print("verify_morde_legend_ai: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)