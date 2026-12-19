extends "res://tests/EffectTestBase.gd"
## 卡组专用 AI（虚空遁地兽 / 雷克塞）回归：
##   · 传奇识别 → 只有这套牌才启用策略层；
##   · 起手调度：清理门户（跳水）/ 高价顶牌换走，且最多 2 张；
##   · 清理门户否决：对面没掉战场就不打；
##   · 第 8 分纪律：普通征服拿不到末分 → 落点重罚；能控全场 → 不罚。
## godot --headless --path . --script res://tests/verify_deck_ai.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DAI := preload("res://scripts/DeckAI.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle(), 13)
	s.phase = "MAIN"
	s.side = 1
	s.winner = -1
	s.mode = "AI"
	s.units.clear()
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	s.ps[0]["score"] = 0
	s.ps[1]["score"] = 0
	s.scored = {}
	s.plays_this_turn = [0, 0]
	s.pit_active = false
	s.recompute_control()
	return s


func add_unit(s: Variant, cid: String, side: int, col: int, row: int,
		ex: bool = false) -> Dictionary:
	var u := {"uid": s.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards[cid], "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	return u


func run() -> void:
	# 1) 传奇识别
	var s1 = mk()
	s1.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	check(DAI.kind_of(s1) == DAI.KIND_REKSAI, "1 虚空遁地兽 → 启用雷克塞策略")
	s1.legend = {"id": "ogn-001-298", "name": "别的传奇"}
	check(DAI.kind_of(s1) == "", "2 其它传奇 → 不启用")

	# 2) 起手调度：清理门户 + 垓兽 换走，最多 2 张
	var s2 = mk()
	s2.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	s2.cards[DAI.C_CULL] = {"id": DAI.C_CULL, "name": "清理门户", "energy": 2}
	s2.cards[DAI.C_UNDERTITAN] = {"id": DAI.C_UNDERTITAN, "name": "垓兽", "energy": 6}
	s2.ps[1]["hand"] = [DAI.C_CULL, "ogn-012-298", DAI.C_UNDERTITAN, "ogn-012-298"]
	var idx: Array = DAI.mulligan_indices(s2, 1)
	check(idx.size() == 2 and idx.has(0) and idx.has(2), "3 起手换走 清理门户+垓兽（%s）" % [str(idx)])

	# 3a-3c) 曲线调度：先手找 ≤2，后手找 ≤3；3 费英雄后手 T1 可拍时不再硬找低费。
	var s3a = mk()
	s3a.legend = {"id": "ogn-247-298", "name": "皎月女神"}
	s3a.hero_side[1] = {"id": "hero3"}
	s3a.cards["hero3"] = {"id": "hero3", "name": "英雄", "energy": 3}
	s3a.cards["c4"] = {"id": "c4", "name": "四费", "energy": 4}
	s3a.cards["c2"] = {"id": "c2", "name": "二费", "energy": 2}
	s3a.cards["c5"] = {"id": "c5", "name": "五费", "energy": 5}
	s3a.ps[1]["hand"] = ["c4", "c2", "c5"]
	s3a.first_side = 0      # s=1 后手：3 符文，英雄 3 费能拍
	var idx_a: Array = DAI.mulligan_indices(s3a, 1)
	check(idx_a.size() == 1 and idx_a.has(2),
		"3a 后手+3费英雄 只丢最贵 1 张（%s）" % [str(idx_a)])
	s3a.first_side = 1      # s=1 先手：2 符文，英雄 3 费拍不出
	var idx_b: Array = DAI.mulligan_indices(s3a, 1)
	check(idx_b.size() == 2 and idx_b.has(0) and idx_b.has(2),
		"3b 先手+3费英雄 换走两张高费（%s）" % [str(idx_b)])
	var s3c = mk()
	s3c.legend = {"id": "ogn-247-298", "name": "皎月女神"}
	s3c.hero_side[1] = {"id": "hero3"}
	s3c.cards["hero3"] = {"id": "hero3", "name": "英雄", "energy": 3}
	for cid3 in ["c4", "c5", "c6"]:
		s3c.cards[cid3] = {"id": cid3, "name": cid3,
			"energy": int(String(cid3).substr(1))}
	s3c.ps[1]["hand"] = ["c4", "c5", "c6"]
	s3c.first_side = 1
	var idx_c: Array = DAI.mulligan_indices(s3c, 1)
	check(idx_c.size() == 3, "3c 无首回合动作 → 换 3 张（%s）" % [str(idx_c)])

	# 2b) 对局标签：对手牌表里有艾瑞莉娅 → irelia（刀妹对局）
	var s2b = mk()
	s2b.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	s2b.cards["sfd-225-221"] = {"id": "sfd-225-221", "name": "艾瑞莉娅", "energy": 4}
	s2b.custom_opp_deck = ["ogn-012-298", "sfd-225-221"]
	check(DAI.matchup_of(s2b, 0) == "irelia", "3b 对手牌表命中刀妹 → irelia（%s）" % DAI.matchup_of(s2b, 0))

	# 2c) 对局识别优先看对手传奇身份（冠军常在英雄槽、不在主牌里）
	var s2c = mk()
	s2c.custom_opp_legend = "刀锋舞者"
	check(DAI.matchup_of(s2c, 0) == "irelia",
		"3c 对手传奇「刀锋舞者」→ irelia（%s）" % DAI.matchup_of(s2c, 0))
	check(DAI.label_for_legend({"tags": ["Kai'Sa"]}) == "kaisa", "3d 传奇 tags 应能识别卡莎")
	check(DAI.label_for_legend({"tags": ["Rek'Sai"]}) == "reksai", "3e 传奇 tags 应能识别雷克塞")

	# 2d) 卡组签名误判回归：OGN 预构筑自带控潮者+星落（2 张刀锋签名），
	#     挖机/卡莎预构筑也各有 2 张签名 → 不能因此启用专属策略。
	var s2d = mk()
	check(DAI.profile_for(s2d, 1) == "", "3f OGN 预构筑（2 张刀锋签名）不应误判（%s）" % DAI.profile_for(s2d, 1))
	# 真正的刀锋主牌（≥4 张签名）才识别
	var s2e = mk()
	s2e.custom_opp_deck = [DAI.I_ANGLE, DAI.I_TIDE, DAI.I_BIRD, DAI.I_TRAIN]
	check(DAI.profile_for(s2e, 1) == "irelia", "3g 刀锋主牌 ≥4 签名 → irelia（%s）" % DAI.profile_for(s2e, 1))
	# 传奇身份优先于牌表
	var s2f = mk()
	s2f.custom_opp_legend = "刀锋舞者"
	check(DAI.profile_for(s2f, 1) == "irelia", "3h 对手传奇刀锋舞者 → irelia（%s）" % DAI.profile_for(s2f, 1))

	# 2g) 战报策略：迅捷蟹前两回合优先，过窗后不再抬价
	var s2g = mk()
	s2g.custom_opp_legend = "刀锋舞者"
	s2g.cards[DAI.I_SCUTTLE] = {"id": DAI.I_SCUTTLE, "name": "迅捷蟹", "energy": 2}
	s2g.own_turns[1] = 1
	var sc_early: float = DAI.play_bias(s2g, 1, DAI.I_SCUTTLE)
	s2g.own_turns[1] = 5
	var sc_late: float = DAI.play_bias(s2g, 1, DAI.I_SCUTTLE)
	check(sc_early > 0.3 and sc_late < 0.0,
		"3i 迅捷蟹 T1 优先 / T5 降权（%.2f / %.2f）" % [sc_early, sc_late])

	# 3) 清理门户：对面没控制战场 → 不打
	var s3 = mk()
	s3.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	s3.cards[DAI.C_CULL] = {"id": DAI.C_CULL, "name": "清理门户", "energy": 2}
	s3.recompute_control()
	check(not DAI.spell_allowed(s3, 1, DAI.C_CULL), "4 空场 → 清理门户否决")

	# 4) 清理门户：对面只留 1 名 3 战力单位守着战场 → 打（逼掉战场控制）
	var s4 = mk()
	s4.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	s4.cards[DAI.C_CULL] = {"id": DAI.C_CULL, "name": "清理门户", "energy": 2}
	add_unit(s4, "ogn-012-298", 0, 1, 3)   # 对方 1 名 4 战力单位
	s4.recompute_control()
	check(int(s4.control[0]) == 0, "5 前置：对手控制战场 A")
	check(DAI.spell_allowed(s4, 1, DAI.C_CULL), "6 对手单卡守场 → 清理门户可用")

	# 5) 第 8 分纪律：最后一分时普通征服拿不到末分 → 重罚
	var s5 = mk()
	s5.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	s5.ps[1]["score"] = s5.win_score() - 1
	var u5 := add_unit(s5, "ogn-012-298", 1, 1, 1)    # 基地里的 4 战力单位
	add_unit(s5, "ogn-012-298", 0, 1, 3)              # 对方控制战场 A
	s5.recompute_control()
	var v0 := 100.0
	var v_bad: float = DAI.adjust_move(s5, 1, int(u5["uid"]), 0, v0)
	check(v_bad <= v0 - 100.0, "7 末分条件不满足 → 落点重罚（%.1f）" % v_bad)

	# 6) 第 8 分纪律：移进去就能控制全部两处战场 → 不罚
	var s6 = mk()
	s6.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	s6.ps[1]["score"] = s6.win_score() - 1
	var u6 := add_unit(s6, "ogn-012-298", 1, 1, 1)
	add_unit(s6, "ogn-012-298", 1, 1, 3)              # 我方已控制战场 A
	s6.recompute_control()
	check(int(s6.control[0]) == 1, "8 前置：我方控制战场 A")
	var v_ok: float = DAI.adjust_move(s6, 1, int(u6["uid"]), 1, v0)
	check(v_ok > v0 - 100.0, "9 能控全场 → 不重罚（%.1f）" % v_ok)

	# 6b) 刀锋也遵守第 8 分纪律（战报 T7 靠据守拿下末分）
	var s6b = mk()
	s6b.legend_name_side[1] = "刀锋舞者"
	s6b.ps[1]["score"] = s6b.win_score() - 1
	var u6b := add_unit(s6b, "ogn-012-298", 1, 1, 1)
	add_unit(s6b, "ogn-012-298", 0, 1, 3)             # 对方控制战场 A
	s6b.recompute_control()
	var v6b_bad: float = DAI.adjust_move(s6b, 1, int(u6b["uid"]), 0, v0)
	check(v6b_bad <= v0 - 100.0, "9b 刀锋末分不合法 → 重罚（%.1f）" % v6b_bad)

	# 6c) AI [装配]：刀锋档案会把装备贴到战力最高的友方单位（战报轻灵之靴）
	var s6c = mk()
	s6c.legend_name_side[1] = "刀锋舞者"
	s6c.cards["sfd-133-221"] = {"id": "sfd-133-221", "name": "轻灵之靴",
		"energy": 3, "domains": ["calm"], "power_domain": "calm"}
	var u6c := add_unit(s6c, "ogn-012-298", 1, 1, 1)   # 4 战力
	s6c.ps[1]["rune_field"] = [{"domain": "calm", "exhausted": false}]
	s6c.gear[1] = [{"uid": 9001, "cid": "sfd-133-221", "side": 1, "host_uid": -1}]
	check(s6c._ai_equip_candidate(1) == 9001, "9c 刀锋装备区有未贴附装备 → 出装配候选")
	var did_eq: bool = s6c.begin_equip(9001, 1)
	s6c._auto_resolve_pending()
	check(did_eq and int((s6c.gear[1][0] as Dictionary)["host_uid"]) == int(u6c["uid"]),
		"9d 装配自动选最强友方单位")

	# 7) 局间换备：vs 刀妹 → 上 2 艾希、下 2 泳者；主牌张数不变
	var s7 = mk()
	s7.legend = {"id": "sfd-243-221", "name": "虚空遁地兽"}
	s7.custom_opp_legend = "刀锋舞者"
	var start_deck: Array = [DAI.C_SHIMMER, DAI.C_SHIMMER, DAI.C_CULL]
	var boarded: Array = DAI.apply_sideboard(s7, 0, start_deck,
		[DAI.SB_ASHE, DAI.SB_ASHE])
	check(boarded.size() == start_deck.size()
		and boarded.count(DAI.SB_ASHE) == 2 and not boarded.has(DAI.C_SHIMMER),
		"10 vs刀妹换备应上 2 艾希下 2 泳者（%s）" % str(boarded))

	# 8) 换备只在备牌区真有这张牌时生效
	var boarded2: Array = DAI.apply_sideboard(s7, 0, start_deck, [])
	check(boarded2 == start_deck, "11 无备牌 → 主牌不变")

	print("")
	if fails.is_empty():
		print("DECK_AI PASS %d/%d" % [passc, passc])
	else:
		print("DECK_AI FAIL %d, 失败 %d" % [passc, fails.size()])
		for f in fails:
			print("  - ", f)
	quit(0 if fails.is_empty() else 1)