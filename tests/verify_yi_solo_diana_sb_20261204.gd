extends "res://tests/EffectTestBase.gd"
## 2026-12-04 维护者战报（种子 1796083371084，皎月 vs 无极剑圣）：
##   1) 皎月换备：上 月之降临×1 + 洞察箴言×2，下 遗弃×3；
##   2) 无极剑圣不再「联防」：铺场也要遵守「独守 +2」——
##      · 已控制的空路优先开新独守点；
##      · 已有一名友方且无敌军的战场不再叠人（留基地/另一路）；
##      · 有敌军的战场允许增援；
##      · 非剑圣卡组不受影响。
## godot --headless --path . --script res://tests/verify_yi_solo_diana_sb_20261204.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DAI := preload("res://scripts/DeckAI.gd")

const DIANA_DECK := "标准 · 皎月女神"
const YI_DECK := "标准 · 无极剑圣"
const MOONFALL := "unl-198-219"   # 月之降临
const INSIGHT := "ven-061-166"    # 洞察箴言
const ABANDON := "unl-131-219"    # 遗弃（反制）



func _record(name_sub: String) -> Dictionary:
	var raw: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/seed_decks.json"))
	for r in (raw.get("ALL", []) as Array):
		var d: Dictionary = r
		if String(d.get("name", "")) == name_sub:
			return d
	return {}


## my=AI 侧（s=1），opp=玩家侧（s=0）；bundle 的传奇 = 玩家侧。
func _mk_pair(my: Dictionary, opp: Dictionary) -> Variant:
	var base: Dictionary = CARDDB.bundle_of("ALL")
	var b: Dictionary = DeckStore.legend_bundle(base, String(opp.get("legend", "")))
	var custom := {
		"mode": "AI", "format": "normal",
		"deck": (opp.get("deck", []) as Array).duplicate(),
		"runes": (opp.get("runes", []) as Array).duplicate(true),
		"opp_deck": (my.get("deck", []) as Array).duplicate(),
		"opp_runes": (my.get("runes", []) as Array).duplicate(true),
		"opp_legend": String(my.get("name", "")),
		"opp_legend_id": String(my.get("legend", "")),
		"first_side": 0, "defer_deal": true,
	}
	var sim: Variant = SIM.new(b, 20261204, custom)
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.new_game(true)
	return sim


func test_diana_sideboard() -> void:
	var diana := _record(DIANA_DECK)
	var yi := _record(YI_DECK)
	check(not diana.is_empty() and not yi.is_empty(), "前置：皎月 / 剑圣卡组存在")
	var sb: Array = (diana.get("sideboard", []) as Array)
	check(sb.count(MOONFALL) == 1 and sb.count(INSIGHT) == 2,
		"前置：皎月备牌应有月之降临×1 + 洞察箴言×2")
	var sim: Variant = _mk_pair(diana, yi)
	var plan: Dictionary = DAI.sideboard_plan(sim, 1)
	var ins: Array = plan.get("in", []) as Array
	var outs: Array = plan.get("out", []) as Array
	check(ins == [MOONFALL, INSIGHT, INSIGHT],
		"对剑圣应上 月之降临×1 + 洞察×2（实际 %s）" % [ins])
	check(outs == [ABANDON, ABANDON, ABANDON],
		"对剑圣应下 遗弃×3（实际 %s）" % [outs])

	var deck: Array = (diana.get("deck", []) as Array).duplicate()
	var applied: Array = DAI.apply_sideboard(sim, 1, deck, sb)
	check(applied.count(MOONFALL) == deck.count(MOONFALL) + 1 \
		and applied.count(INSIGHT) == deck.count(INSIGHT) + 2,
		"落地后应多 月之降临×1 + 洞察×2（实际 %d/%d）" % [
			applied.count(MOONFALL), applied.count(INSIGHT)])
	check(not applied.has(ABANDON), "遗弃应全部换出")
	check(applied.size() == deck.size(), "换备后主牌张数不变")


func _mk_sim(legend_name: String, opp_name: String) -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261204)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ai_both_sides = true
	s.log_enabled = false
	s.fx_enabled = false
	s.legend = {"id": "ogs-019-024" if legend_name == "无极剑圣" else "ogn-310-298",
		"name": legend_name, "description": ""}
	s.legend_effect = legend_name
	s.legend_name_side = [legend_name, opp_name]
	s.legend_ready = [true, true]
	s.legend_t_used = [false, false]
	s.domain_identity = ["fury", "calm", "mind", "body", "chaos", "order"]
	s.bf_cards = [{"id": "sfd-217-221", "name": "权能之座"},
		{"id": "ven-164-166", "name": "沙蚀墓穴"}]
	s.turn = 3
	s.own_turns = [3, 3]
	s.ps[0]["score"] = 3
	s.ps[1]["score"] = 3
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	s.ps[0]["rune_deck"] = []
	s.ps[1]["rune_deck"] = []
	return s


func _add_unit(sim: Variant, cid: String, side: int, bf: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(side),
		"row": sim.BF_ROW if bf >= 0 else sim.DEPLOY[side],
		"loc": "base" if bf < 0 else "bf%d" % bf,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func test_yi_deploy_spread() -> void:
	# A 已控制且有 1 名友方；B 也控制但空 → 新单位应铺 B（开新独守点）。
	var sim: Variant = _mk_sim("无极剑圣", "皎月女神")
	_add_unit(sim, "ogn-012-298", 0, 0)
	sim.control = [0, 0, -1]
	var col: int = sim._ai_deploy_col(0, sim.cards["ogn-012-298"])
	check(col == 5, "B 为空且受控时应铺 B 开新独守点（实际 col=%d）" % col)

	# A 已有一名独守、B 未控制 → 不叠 A，留基地（col 不在 A 的 0/1/2）。
	var sim2: Variant = _mk_sim("无极剑圣", "皎月女神")
	_add_unit(sim2, "ogn-012-298", 0, 0)
	sim2.control = [0, -1, -1]
	var col2: int = sim2._ai_deploy_col(0, sim2.cards["ogn-012-298"])
	check(not (col2 in [0, 1, 2]),
		"A 已有独守且 B 落不了地 → 应留基地，不叠 A（实际 col=%d）" % col2)

	# A/B 都已有 1 名独守 → 第三个单位留基地（RIFT 中缝）。
	var sim3: Variant = _mk_sim("无极剑圣", "皎月女神")
	_add_unit(sim3, "ogn-012-298", 0, 0)
	_add_unit(sim3, "ogn-012-298", 0, 1)
	sim3.control = [0, 0, -1]
	var col3: int = sim3._ai_deploy_col(0, sim3.cards["ogn-012-298"])
	check(col3 == sim3.RIFT,
		"两路都已有独守 → 第三名单位应留基地（实际 col=%d）" % col3)

	# 有敌军的战场允许增援：不套用「留基地」纪律（只验证 bias=0）。
	var sim4: Variant = _mk_sim("无极剑圣", "皎月女神")
	_add_unit(sim4, "ogn-012-298", 0, 0)
	_add_unit(sim4, "ogn-012-298", 1, 0)
	sim4.control = [0, -1, -1]
	check(DAI.deploy_bias(sim4, 0, 0) == 0.0,
		"有敌军的战场应允许增援（deploy_bias=0）")


func test_other_decks_unaffected() -> void:
	var sim: Variant = _mk_sim("腕豪", "皎月女神")
	_add_unit(sim, "ogn-012-298", 0, 0)
	sim.control = [0, -1, -1]
	check(DAI.deploy_bias(sim, 0, 0) == 0.0, "非剑圣卡组不套用独守铺场偏置")
	var col: int = sim._ai_deploy_col(0, sim.cards["ogn-012-298"])
	check(col == 1, "非剑圣卡组仍按通用规则增援已控制路（实际 col=%d）" % col)


func run() -> void:
	test_diana_sideboard()
	test_yi_deploy_spread()
	test_other_decks_unaffected()
	print("YI_SOLO_DIANA_SB_20261204 pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)