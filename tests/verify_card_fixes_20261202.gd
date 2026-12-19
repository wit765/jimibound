extends "res://tests/EffectTestBase.gd"
## 2026-12-02 全卡审计修复回归（第一批）
## 覆盖：太阳圆盘 / 邪鸦魔典 / 来路不明的武器 / 奇妙行囊 / 公开行动 /
## 天声震落 / 妖异狐火 / 狂风绝息斩 / 虹吸能量 / 聚合变异 / 断头台 /
## 传送门大营救 / 坚毅不倒 / 国王诏令 / 圣裁之刻 / 增援 / 弹幕时间 /
## 乌迪尔 / 阿兹尔 / 兰博 / 艾瑞莉娅 / 吉格斯 / 莉莉娅 / 嘉文四世 /
## 奥恩 / 艾翁 / 组合拳 / 聆听天意。
## godot --headless --path . --script res://tests/verify_card_fixes_20261202.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")


func mk() -> Variant:
	var s: Variant = SIM.new(DeckStore.legend_bundle(
		CARDDB.bundle_of("OGN"), "", "", "wild"), 424242)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	s.ui_reactions = false
	return s

func add_unit(sim: Variant, cid: String, side: int, col: int, row: int,
		exhausted: bool = false) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": exhausted, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u

func last_token(sim: Variant) -> Dictionary:
	for i in range(sim.units.size() - 1, -1, -1):
		if bool((sim.units[i] as Dictionary).get("is_token", false)):
			return sim.units[i]
	return {}

func add_dummy(sim: Variant, side: int, col: int, row: int, might: int,
		tags: Array = []) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": "", "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0, "is_token": true,
		"card": {"might": might, "energy": 0, "move": 1, "tags": tags,
			"types": ["Unit"], "domains": ["calm"], "name": "测试随从"},
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u

func add_gear(sim: Variant, side: int, cid: String) -> Dictionary:
	var g: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"exhausted": false, "empowered": 0, "host_uid": -1}
	sim.uid_seq += 1
	(sim.gear[side] as Array).append(g)
	return g

func runes(n: int, dom: String = "calm") -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false, "name": "测试符文"})
	return out

func run_chain(sim: Variant, cid: String, then: String, choices: Array,
		spec: Dictionary = {}) -> void:
	sim.pick_chain = {"side": 0, "owner": 0, "cid": cid, "steps": [],
		"step": 0, "choices": choices, "then": then, "spec": spec,
		"echo_again": false}
	sim.pending_target = {}
	sim._chain_finish(0)

func run() -> void:
	# ---------- E1 表项不再使用占位 buff_unit ----------
	for cid in ["ogn-021-298", "ogn-023-298", "ogn-032-298", "ogn-181-298"]:
		var simt: Variant = mk()
		var gt: Dictionary = simt.eff_of(cid).get("gear_t", {})
		check(String(gt.get("op", "")) != "buff_unit",
			"E1 %s 仍使用占位 buff_unit" % cid)

	# ---------- E2 太阳圆盘：下一名单位活跃进场 ----------
	var sim: Variant = mk()
	var g21 := add_gear(sim, 0, "ogn-021-298")
	check(sim.activate_gear(int(g21["uid"]), 0), "E2 太阳圆盘发动失败")
	check(bool(sim.next_unit_active_entry[0]), "E2 应设置下一名单位活跃进场")

	# ---------- E3 邪鸦魔典：下一个法术每段伤害 +1 ----------
	sim = mk()
	var g32 := add_gear(sim, 0, "ogn-032-298")
	sim.activate_gear(int(g32["uid"]), 0)
	check(int(sim.next_spell_damage_plus[0]) == 1, "E3 应记录下一法术伤害 +1")
	var foe := add_dummy(sim, 1, 0, 3, 20)
	sim.ps[0]["hand"] = ["ogn-009-298"]
	sim.ps[0]["rune_field"] = runes(3, "fury")
	sim.play_spell(0)
	check(not sim.pending_target.is_empty(), "E3 海克斯射线应挂起选目标")
	sim.resolve_target(0, int(foe["uid"]))
	check(int(foe["damage"]) == 4, "E3 伤害应为 3+1=%d（实际 %d）" % [4, int(foe["damage"])])
	check(int(sim.next_spell_damage_plus[0]) == 0, "E3 加成应被消费")

	# ---------- E4 来路不明的武器：可付费撤退保护 ----------
	sim = mk()
	var g23 := add_gear(sim, 0, "ogn-023-298")
	(sim.ps[0]["hand"] as Array).append("ogn-009-298")
	sim.ps[0]["rune_field"] = runes(2)
	var ward := add_unit(sim, "ogn-010-298", 0, 2, 3)
	sim.activate_gear(int(g23["uid"]), 0)
	check(String(sim.pending_target.get("kind", "")) == "save_death_ward",
		"E4 应挂起选择友方单位")
	sim.resolve_target(0, int(ward["uid"]))
	check(bool(ward.get("save_next_death", false)), "E4 应获得撤退保护")
	ward["damage"] = 99
	sim.kill_unit(ward)
	check(not sim.unit_by_id(int(ward["uid"])).is_empty(), "E4 支付 [A] 后不应被摧毁")
	check(bool(ward.get("exhausted", false)), "E4 撤退保护应让其休眠")
	check(int(sim.bf_of(int(ward["col"]), int(ward["row"]))) == -1, "E4 应召回基地")

	# ---------- E5 奇妙行囊：单位 / 装备 / 面朝下卡牌回手 ----------
	sim = mk()
	var g181 := add_gear(sim, 0, "ogn-181-298")
	var pouch_u := add_unit(sim, "ogn-010-298", 0, 1, 3)
	sim.activate_gear(int(g181["uid"]), 0)
	check(String(sim.pending_target.get("kind", "")) == "choice", "E5 应打开选择浮层")
	var pouch_idx := -1
	var opts: Array = sim.pending_target.get("options", [])
	for i in range(opts.size()):
		if String(opts[i]).begins_with("单位"):
			pouch_idx = i
			break
	check(pouch_idx >= 0, "E5 候选中应有单位")
	sim.resolve_target_index(0, pouch_idx)
	check(sim.unit_by_id(int(pouch_u["uid"])).is_empty(), "E5 单位应离场")
	check((sim.ps[0]["hand"] as Array).has("ogn-010-298"), "E5 单位卡应回手")

	# ---------- E6 公开行动：消耗增益让其活跃，然后全体获得增益 ----------
	sim = mk()
	var oa_a := add_unit(sim, "ogn-010-298", 0, 0, 3, true)
	oa_a["gain"] = 1
	var oa_b := add_unit(sim, "ogn-011-298", 0, 1, 3, true)
	run_chain(sim, "ogn-153-298", "open_action", [[int(oa_a["uid"])]])
	check(not bool(oa_a.get("exhausted", false)), "E6 消耗增益的单位应变为活跃")
	check(int(oa_a.get("gain", 0)) == 1, "E6 结算后应重新获得增益")
	check(int(oa_b.get("gain", 0)) == 1, "E6 其他友方应获得增益")

	# ---------- E7 天声震落：伤害 = 基地单位战力，然后移入 ----------
	sim = mk()
	var sf_u := add_unit(sim, "ogn-010-298", 0, 6, 0)
	sf_u["buff_s"] = 2  # 假定 3[S] +2 = 5
	var sf_foe1 := add_dummy(sim, 1, 0, 3, 9)
	var sf_foe2 := add_dummy(sim, 1, 1, 3, 9)
	var sf_m: int = sim._eff_might(sf_u)
	run_chain(sim, "ogn-250-298", "skyfall", [int(sf_u["uid"]), 0])
	# 移入有敌方的战场会立刻开战并在战斗清理时清伤害 → 以战报为证。
	var sf_hit_lines := 0
	for lg in sim.battle_log:
		if String((lg as Dictionary).get("m", "")).find("造成 %d 点伤害" % sf_m) >= 0:
			sf_hit_lines += 1
	check(sf_hit_lines >= 2, "E7 两名敌方应各受到 %d 点伤害（战报命中 %d）" % [
		sf_m, sf_hit_lines])
	check(sim.bf_of(int(sf_u["col"]), int(sf_u["row"])) == 0, "E7 基地单位应移入所选战场")

	# ---------- E8 妖异狐火：摧毁所选单位 ----------
	sim = mk()
	var ff1 := add_dummy(sim, 1, 0, 3, 2)
	var ff2 := add_dummy(sim, 1, 1, 3, 2)
	run_chain(sim, "ogn-256-298", "foxfire", [0, [int(ff1["uid"]), int(ff2["uid"])]])
	check(sim.unit_by_id(int(ff1["uid"])).is_empty(), "E8 第一名单位应被摧毁")
	check(sim.unit_by_id(int(ff2["uid"])).is_empty(), "E8 第二名单位应被摧毁")

	# ---------- E9 狂风绝息斩：友方活跃，伤害 = 其战力 ----------
	sim = mk()
	var gl_a := add_unit(sim, "ogn-010-298", 0, 0, 3, true)
	gl_a["buff_s"] = 1
	var gl_e := add_dummy(sim, 1, 0, 3, 10)
	var gl_m: int = sim._eff_might(gl_a)
	run_chain(sim, "ogn-260-298", "gale_slash",
		[int(gl_a["uid"]), int(gl_e["uid"])])
	check(not bool(gl_a.get("exhausted", false)), "E9 友方应变为活跃")
	check(int(gl_e["damage"]) == gl_m, "E9 伤害应等于友方战力")

	# ---------- E10 虹吸能量：战场友方 +1，敌方 -1 ----------
	sim = mk()
	var sy_a := add_dummy(sim, 0, 0, 3, 3)
	var sy_e := add_dummy(sim, 1, 1, 3, 3)
	var sy_else := add_dummy(sim, 0, 3, 0, 3)
	run_chain(sim, "ogn-266-298", "siphon_energy", [0])
	check(int(sy_a.get("buff_s", 0)) == 1, "E10 此处友方 +1")
	check(int(sy_e.get("buff_s", 0)) == -1, "E10 此处敌方 -1")
	check(int(sy_else.get("buff_s", 0)) == 0, "E10 其他战场不受影响")

	# ---------- E11 聚合变异：提升至另一名友方战力 ----------
	sim = mk()
	var pm_low := add_unit(sim, "ogn-010-298", 0, 0, 3)
	var pm_high := add_unit(sim, "ogn-011-298", 0, 1, 3)
	pm_high["buff_s"] = 4
	run_chain(sim, "ogn-108-298", "polymorph_stats",
		[int(pm_low["uid"]), int(pm_high["uid"])])
	check(sim._eff_might(pm_low) == sim._eff_might(pm_high), "E11 战力应提升至参照值")

	# ---------- E12 诺克萨斯断头台：下次受伤即摧毁 ----------
	sim = mk()
	var gu_u := add_dummy(sim, 1, 0, 3, 10)
	sim._apply_spell(0, "ogn-254-298")
	check(String(sim.pending_target.get("kind", "")) == "death_mark",
		"E12 [鼓舞] 未发动时应挂起标记")
	sim.resolve_target(0, int(gu_u["uid"]))
	sim._rad_hit(gu_u, 1, "ogn-254-298")
	check(sim.unit_by_id(int(gu_u["uid"])).is_empty(), "E12 受到伤害后应被摧毁")

	# ---------- E13 传送门大营救：放逐后回基地 ----------
	sim = mk()
	var rb_u := add_unit(sim, "ogn-010-298", 0, 0, 3)
	run_chain(sim, "ogn-102-298", "redeploy_base", [int(rb_u["uid"])])
	check(sim.unit_by_id(int(rb_u["uid"])).is_empty(), "E13 旧单位实例应离场")
	var rb_found := false
	for u in sim.units:
		if String(u.get("cid", "")) == "ogn-010-298" \
				and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			rb_found = true
	check(rb_found, "E13 应在基地重新打出同一张单位")

	# ---------- E14 坚毅不倒：无效化本回合法术/技能伤害 ----------
	sim = mk()
	var nd_u := add_dummy(sim, 1, 0, 3, 10)
	sim._apply_spell(0, "ogn-145-298")
	sim._rad_hit(nd_u, 5, "ogn-009-298")
	check(int(nd_u["damage"]) == 0, "E14 本回合法术/技能伤害应被无效化")

	# ---------- E15 国王诏令：摧毁对手所选单位 ----------
	sim = mk()
	var rd_u := add_dummy(sim, 1, 0, 3, 3)
	run_chain(sim, "ogn-237-298", "decree_destroy", [int(rd_u["uid"])])
	check(sim.unit_by_id(int(rd_u["uid"])).is_empty(), "E15 所选单位应被摧毁")

	# ---------- E16 圣裁之刻：双方各保留 2 单位 ----------
	sim = mk()
	for i in range(4):
		add_dummy(sim, 0, i % 3, 3 if i < 3 else 0, i + 1)
	for i in range(4):
		add_dummy(sim, 1, 4 + (i % 3), 3 if i < 3 else 0, i + 1)
	sim._apply_spell(0, "ogn-244-298")
	var keep0 := 0
	var keep1 := 0
	for u in sim.units:
		if int(u["side"]) == 0:
			keep0 += 1
		else:
			keep1 += 1
	check(keep0 == 2 and keep1 == 2, "E16 双方应各保留 2 名单位（实际 %d/%d）" % [keep0, keep1])

	# ---------- E17 增援：看顶 5 选单位减费打出 ----------
	sim = mk()
	sim.ps[0]["deck"] = ["ogn-011-298", "ogn-010-298", "ogn-012-298",
		"ogn-013-298", "ogn-014-298", "ogn-015-298"]
	sim.ps[0]["rune_field"] = runes(8, "fury")
	sim._apply_spell(0, "ogn-062-298")
	check(String(sim.pending_target.get("kind", "")) == "choice", "E17 应打开看顶选择")
	var picked := -1
	var e17_opts: Array = sim.pending_target.get("options", [])
	for i in range(e17_opts.size()):
		if String(e17_opts[i]).begins_with("放逐并减费"):
			picked = i
			break
	check(picked >= 0, "E17 应有单位可减费打出")
	var before_units: int = sim.units.size()
	sim.resolve_target_index(0, picked)
	check(sim.units.size() == before_units + 1, "E17 应打出一名单位")

	# ---------- E18 弹幕时间：支付 X 对一处战场造成 X ----------
	sim = mk()
	sim.ps[0]["rune_field"] = runes(3)
	var ba1 := add_dummy(sim, 1, 0, 3, 10)
	var ba2 := add_dummy(sim, 1, 1, 3, 10)
	var ba_other := add_dummy(sim, 1, 4, 3, 10)
	sim._apply_spell(0, "ogn-268-298")
	check(String(sim.pending_target.get("kind", "")) == "choice", "E18 应先选支付数量")
	sim.resolve_target_index(0, 2)  # 支付 3 [A]
	check(String(sim.pending_target.get("kind", "")) == "choice", "E18 再选战场")
	sim.resolve_target_index(0, 0)
	check(int(ba1["damage"]) == 3 and int(ba2["damage"]) == 3,
		"E18 所选战场敌方应各受 3 伤")
	check(int(ba_other["damage"]) == 0, "E18 另一处战场不应受伤")

	# ---------- E19 乌迪尔：消耗增益启动，四选一 ----------
	sim = mk()
	var ud := add_unit(sim, "ogn-157-298", 0, 0, 3)
	ud["gain"] = 1
	check(sim.activate_unit(int(ud["uid"]), 0), "E19 乌迪尔技能应能发动")
	check(String(sim.pending_target.get("kind", "")) == "choice", "E19 应弹出四选一")
	check((sim.pending_target.get("options", []) as Array).size() == 4,
		"E19 应有四个未选效果")
	check(int(ud.get("gain", 0)) == 0, "E19 应消耗 1 个增益")

	# ---------- E20 阿兹尔：换位技能 ----------
	sim = mk()
	var az := add_unit(sim, "sfd-050-221", 0, 0, 3)
	var az_ally := add_unit(sim, "ogn-010-298", 0, 4, 3)
	sim.ps[0]["rune_field"] = runes(1, "calm")
	check(sim.activate_unit(int(az["uid"]), 0), "E20 阿兹尔技能应能发动")
	check(String(sim.pending_target.get("kind", "")) == "swap", "E20 应进入换位选目标")

	# ---------- E21 兰博：只给机械单位强攻 ----------
	sim = mk()
	var rum := add_unit(sim, "sfd-026-221", 0, 0, 3)
	var mech := add_dummy(sim, 0, 1, 3, 2, ["Mech"])
	var nonmech := add_dummy(sim, 0, 2, 3, 2, ["Poro"])
	check(sim._global_tag_assault_bonus(mech) == 1, "E21 机械单位应获得强攻")
	check(sim._global_tag_assault_bonus(nonmech) == 0, "E21 非机械单位不应获得强攻")

	# ---------- E22 艾瑞莉娅：被己方法术选为目标时减费 ----------
	sim = mk()
	var irelia := add_unit(sim, "sfd-141-221", 0, 0, 3)
	sim._prechain_target = int(irelia["uid"])
	check(sim._irelia_target_discount(0), "E22 应为以艾瑞莉娅为目标的法术减费")
	sim._prechain_target = -1
	check(not sim._irelia_target_discount(0), "E22 未指向艾瑞莉娅时不应减费")

	# ---------- E23 吉格斯：装备技能伤害 +1 ----------
	sim = mk()
	add_unit(sim, "rad-023-167", 0, 0, 3)
	check(sim._gear_skill_damage_bonus(0) == 1, "E23 友方装备技能伤害应 +1")

	# ---------- E24 莉莉娅：指示物打出触发 + 指示物壁垒 ----------
	sim = mk()
	var lil := add_unit(sim, "unl-058-219", 0, 0, 3)
	sim._spawn_token(0, 1, "随从")
	check(int(lil.get("buff_s", 0)) == 1, "E24 打出指示物后莉莉娅应 +1[S]")
	var tok := {}
	for u in sim.units:
		if bool(u.get("is_token", false)):
			tok = u
			break
	check(not tok.is_empty() and sim._is_bulwark_unit(tok), "E24 指示物应获得壁垒")

	# ---------- E25 嘉文四世：[部署] 装备获得迅捷 ----------
	sim = mk()
	add_unit(sim, "rad-091-167", 0, 0, 3)
	sim.side = 1  # 对手回合
	check(sim.timing_block_reason(1, "rad-023-167") == "",
		"E25 有嘉文四世时 [部署] 装备应可在对手回合打出")

	# ---------- E26 奥恩只能看装备 / 艾翁只看单位 ----------
	sim = mk()
	sim.ps[0]["deck"] = ["ogn-010-298", "ogn-009-298", "ogn-012-298"]
	check(sim._open_peek_pick_pending(0, "sfd-058-221",
		{"n": 3, "only_gear": true}), "E26 顶 3 无装备也应弹看顶窗")
	check((sim.pending_target.get("options", []) as Array).is_empty(),
		"E26 无装备时不应有可选牌")
	sim.pending_target = {}
	sim.ps[0]["deck"] = ["ogn-010-298", "ogn-009-298", "ogn-012-298"]
	check(sim._open_peek_pick_pending(0, "unl-051-219",
		{"n": 3, "only_unit": true, "animal_gain": true}), "E26 艾翁应能选顶 3 单位")

	# ---------- E27 组合拳 / 聆听天意 ----------
	sim = mk()
	var cba := add_dummy(sim, 0, 0, 3, 2)
	var cbe := add_dummy(sim, 1, 1, 3, 2)
	run_chain(sim, "rad-121-167", "combo_strike",
		[int(cba["uid"]), int(cbe["uid"])])
	check(int(cba.get("gain", 0)) == 1, "E27 友方应获得增益")
	check(bool(cbe.get("stunned", false)), "E27 敌方应被眩晕")
	sim = mk()
	var lf_u := add_dummy(sim, 0, 0, 3, 2)
	sim.ps[0]["deck"] = ["ogn-010-298"]
	run_chain(sim, "rad-025-167", "listen_fate", [int(lf_u["uid"])])
	check(int(lf_u.get("defender_s", 0)) == 2, "E27 聆听天意应授予坚守2")

	# ---------- E28 俄洛伊：每控制一名指示物 +1[S] ----------
	sim = mk()
	var illaoi := add_unit(sim, "ven-182-166", 0, 0, 3)
	var ill_base: int = sim._eff_might(illaoi)
	add_dummy(sim, 0, 1, 3, 1)
	add_dummy(sim, 0, 2, 3, 1)
	check(sim._eff_might(illaoi) == ill_base + 2,
		"E28 俄洛伊应随 2 名指示物 +2[S]（%d → %d）" % [
			ill_base, sim._eff_might(illaoi)])

	# ---------- E29 小蜘蛛：此处每名同名其他友方 +1[S] ----------
	sim = mk()
	var sp1 := add_unit(sim, "ven-097-166", 0, 0, 3)
	var sp1_base: int = sim._eff_might(sp1)
	add_unit(sim, "ven-097-166", 0, 1, 3)
	check(sim._eff_might(sp1) == sp1_base + 1, "E29 小蜘蛛应有 +1 同名加成")

	# ---------- E30 影刃潜伏者：废牌堆同名减费 ----------
	sim = mk()
	var v96_base: int = sim.unit_energy_cost(0, "ven-096-166")
	sim.ps[0]["trash"] = ["ven-096-166", "ven-096-166"]
	check(sim.unit_energy_cost(0, "ven-096-166") == maxi(0, v96_base - 4),
		"E30 两张同名废牌应减 4 费（%d → %d）" % [
			v96_base, sim.unit_energy_cost(0, "ven-096-166")])

	# ---------- E31 暗影刺客：废牌堆有同名 → 活跃进场 ----------
	sim = mk()
	sim.ps[0]["hand"] = ["ven-013-166"]
	sim.ps[0]["rune_field"] = runes(6)
	(sim.ps[0]["trash"] as Array).append("ven-013-166")
	sim.play_card(0, 0, false, 3)
	var va_unit := {}
	for u in sim.units:
		if String(u.get("cid", "")) == "ven-013-166" and int(u["side"]) == 0:
			va_unit = u
	check(not va_unit.is_empty(), "E31 暗影刺客应已打出")
	check(not bool(va_unit.get("exhausted", false)), "E31 废牌堆有同名时应活跃进场")

	# ---------- E32 锐雯：休眠友方 → 唤醒单位 ----------
	sim = mk()
	var riven := add_unit(sim, "rad-114a-167", 0, 0, 3)
	var rv_a := add_unit(sim, "ogn-010-298", 0, 1, 3)
	var rv_b := add_unit(sim, "ogn-011-298", 0, 2, 3, true)
	check(sim.activate_unit(int(riven["uid"]), 0), "E32 锐雯技能应能发动")
	check(String(sim.pending_target.get("kind", "")) == "choice", "E32 应选择要休眠的友方")
	var exhaust_idx := -1
	var ex_opts: Array = sim.pending_target.get("options", [])
	for i in range(ex_opts.size()):
		if String(ex_opts[i]).contains(sim.card_name("ogn-010-298")):
			exhaust_idx = i
			break
	check(exhaust_idx >= 0, "E32 候选中应有活跃的友方")
	sim.resolve_target_index(0, exhaust_idx)
	check(bool(rv_a.get("exhausted", false)), "E32 所选友方应变为休眠")
	check(String(sim.pending_target.get("kind", "")) == "choice", "E32 应再选择要唤醒的单位")
	var ready_idx := -1
	var rv_opts: Array = sim.pending_target.get("options", [])
	for i in range(rv_opts.size()):
		if String(rv_opts[i]).contains(sim.card_name("ogn-011-298")):
			ready_idx = i
			break
	check(ready_idx >= 0, "E32 候选中应有休眠的友方")
	if ready_idx >= 0:
		sim.resolve_target_index(0, ready_idx)
	check(not bool(rv_b.get("exhausted", false)), "E32 所选单位应变为活跃")

	# ---------- E33 贾尔：被法术选为目标 → 控制者抽 1 ----------
	sim = mk()
	var jar := add_unit(sim, "sfd-142-221", 1, 0, 3)
	var jh_before := (sim.ps[1]["hand"] as Array).size()
	sim._do_target(0, "spell_damage", -1, int(jar["uid"]),
		{"spell": true, "n": 1, "src_cid": "ogn-009-298"})
	check((sim.ps[1]["hand"] as Array).size() == jh_before + 1,
		"E33 贾尔被法术指定后控制者应抽 1")

	# ---------- E34 面具之母：弃置时可支付 [1] 给友方 +2 ----------
	sim = mk()
	add_unit(sim, "ogn-010-298", 0, 0, 3)
	sim.ps[0]["rune_field"] = runes(1)
	sim._on_card_discarded(0, "ven-094-166")
	check(String(sim.pending_target.get("kind", "")) == "buff_s",
		"E34 应挂起选择友方 +2[S]")

	# ---------- E35 爆破增幅器：此处绝念额外触发一次 ----------
	sim = mk()
	var dk_gear := {"uid": 777, "cid": "rad-017-167", "side": 0,
		"exhausted": false, "empowered": 0, "host_uid": -1,
		"deploy": true, "deployed": true, "bf": 0}
	(sim.gear[0] as Array).append(dk_gear)
	(sim.deployed[0] as Array).append(dk_gear)
	var dk_u := add_unit(sim, "ogn-096-298", 0, 0, 3)
	sim.ps[0]["deck"] = ["ogn-010-298", "ogn-011-298"]
	var dk_hand := (sim.ps[0]["hand"] as Array).size()
	sim._run_deathknell_effects(0, dk_u, "ogn-096-298", 0, false)
	check((sim.ps[0]["hand"] as Array).size() == dk_hand + 2,
		"E35 绝念应额外触发一次（抽 2）")

	# ---------- E36 沙丘冲浪者：此处伤害分配无视壁垒 ----------
	sim = mk()
	add_unit(sim, "ven-004-166", 0, 0, 3)
	check(sim._bulwark_ignored_at(1, 0), "E36 敌方在此处的分配应无视壁垒")

	# ---------- E37 劲风修士：支付额外费用后可放逐废牌堆并给强攻 ----------
	sim = mk()
	var jf_u := add_unit(sim, "ven-101-166", 0, 0, 3)
	(sim.ps[0]["trash"] as Array).append("ogn-009-298")
	sim.last_play_extra["paid"] = true
	sim.apply_on_play(0, sim.cards["ven-101-166"], int(jf_u["uid"]))
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E37 应打开放逐废牌堆牌的选择")
	check((sim.pending_target.get("options", []) as Array).size() >= 1,
		"E37 应列出可放逐的废牌堆卡牌")

	# ---------- E38 观星者：[流转] 费用 -2（最低 1） ----------
	sim = mk()
	add_unit(sim, "ven-098-166", 0, 0, 3)
	sim.ps[0]["trash"] = ["ven-116-166"]
	# 龙化（ven-116）流转费 [3] → 有观星者时应按 [1] 支付
	var flow_cost: Dictionary = sim.eff_of("ven-116-166").get("flow", {}).get("cost", {})
	check(int(flow_cost.get("energy", 0)) == 3, "E38 前提：龙化流转费应为 3")
	sim.ps[0]["rune_field"] = runes(3)
	var flow_ok: bool = sim.play_from_trash(0, "ven-116-166", 0)
	check(flow_ok, "E38 观星者减费后应以 [流转] 打出龙化")

	# ---------- E39 背水一战：战力翻倍并获得 [瞬息] ----------
	sim = mk()
	var bw := add_unit(sim, "ogn-010-298", 0, 0, 3)
	sim._apply_spell(0, "ogn-069-298")
	check(String(sim.pending_target.get("kind", "")) == "double_might",
		"E39 应选择翻倍单位")
	sim.resolve_target(0, int(bw["uid"]))
	check(int(bw.get("buff_s", 0)) > 0, "E39 战力应翻倍")
	check(bool(bw.get("fleeting", false)), "E39 应同时获得 [瞬息]")

	# ---------- E40 精灵召唤：精灵带 [瞬息] ----------
	sim = mk()
	sim._apply_spell(0, "ogn-094-298")
	var elf := {}
	for u in sim.units:
		if String((u.get("card", {}) as Dictionary).get("name", "")) == "精灵":
			elf = u
	check(not elf.is_empty(), "E40 应打出一名「精灵」")
	check(bool(elf.get("fleeting", false)), "E40 精灵应拥有 [瞬息]")

	# ---------- E41 背靠背：只给所选两名友方 +2 ----------
	sim = mk()
	var b2a := add_unit(sim, "ogn-010-298", 0, 0, 3)
	var b2b := add_unit(sim, "ogn-011-298", 0, 1, 3)
	var b2c := add_unit(sim, "ogn-012-298", 0, 2, 3)
	run_chain(sim, "ogn-206-298", "back_to_back",
		[int(b2a["uid"]), int(b2b["uid"])])
	check(int(b2a.get("buff_s", 0)) == 2 and int(b2b.get("buff_s", 0)) == 2,
		"E41 所选两名友方应各 +2")
	check(int(b2c.get("buff_s", 0)) == 0, "E41 未选中的友方不应获得加成")

	# ---------- E42 加农炮幕：只打战斗中的敌方 ----------
	sim = mk()
	var cm1 := add_dummy(sim, 1, 0, 3, 10)
	var cm2 := add_dummy(sim, 1, 4, 3, 10)
	sim.pending_combat_showdown = {"bf": 0}
	sim._apply_spell(0, "ogn-127-298")
	check(int(cm1["damage"]) == 2, "E42 战斗中敌方应受 2 伤")
	check(int(cm2["damage"]) == 0, "E42 另一处战场不应受伤")

	# ---------- E43 致命射线（ogs-002）：只打所选战场 ----------
	sim = mk()
	var bb1 := add_dummy(sim, 1, 0, 3, 10)
	var bb2 := add_dummy(sim, 1, 4, 3, 10)
	run_chain(sim, "ogs-002-024", "blast_bf", [0], {"n": 3})
	check(int(bb1["damage"]) == 3, "E43 所选战场敌方应受 3 伤")
	check(int(bb2["damage"]) == 0, "E43 另一处战场不应受伤")

	# ---------- E44 竞技场酒吧：给休眠友方 [增益] ----------
	sim = mk()
	var ab_gear := add_gear(sim, 0, "ogn-124-298")
	var ab_sleep := add_unit(sim, "ogn-010-298", 0, 0, 3, true)
	sim.activate_gear(int(ab_gear["uid"]), 0)
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E44 应选择一名休眠友方")
	sim.resolve_target_index(0, 0)
	check(int(ab_sleep.get("gain", 0)) == 1, "E44 休眠友方应获得 [增益]")

	# ---------- E45 未来熔炉：可选摧毁自身回收废牌堆 ----------
	sim = mk()
	var forge := add_gear(sim, 0, "ogn-212-298")
	sim.ps[0]["trash"] = ["ogn-010-298", "ogn-011-298"]
	var fh_before := (sim.ps[0]["hand"] as Array).size()
	sim.apply_on_play(0, sim.cards["ogn-212-298"], -1)
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E45 应询问是否发动")
	sim.resolve_target_index(0, 0)
	check(sim._gear_by_uid(int(forge["uid"])).is_empty(), "E45 发动后应摧毁自身")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E45 应进入回收选牌")
	sim.resolve_target_index(0, 0)
	check((sim.ps[0]["hand"] as Array).size() == fh_before + 1,
		"E45 应回收到 1 张手牌")

	# ---------- E46 大喇叭：接下来三次打出单位各抽 1 ----------
	sim = mk()
	sim.apply_on_play(0, sim.cards["rad-047-167"], -1)
	var horn_hand := (sim.ps[0]["hand"] as Array).size()
	sim.ps[0]["deck"] = ["ogn-010-298", "ogn-011-298", "ogn-012-298"]
	sim._on_unit_played_gear_triggers(0)
	check((sim.ps[0]["hand"] as Array).size() == horn_hand + 1,
		"E46 打出单位应触发抽 1")
	check(int(sim.next_unit_draw[0]) == 2, "E46 剩余次数应递减")

	# ---------- E47 气敛神聚：变为活跃但无法移动 ----------
	sim = mk()
	var ql := add_unit(sim, "ogn-010-298", 0, 0, 3, true)
	sim._apply_spell(0, "rad-034-167")
	check(String(sim.pending_target.get("kind", "")) == "ready_unit",
		"E47 应选择友方单位")
	sim.resolve_target(0, int(ql["uid"]))
	check(not bool(ql.get("exhausted", false)), "E47 应变为活跃")
	check(int(ql.get("move_locked_turn", -1)) == sim.turn, "E47 本回合应无法移动")

	# ---------- E48 蔚：支付后本回合战力翻倍 ----------
	sim = mk()
	var vi := add_unit(sim, "unl-030-219", 0, 0, 3)
	sim.ps[0]["rune_field"] = runes(2, "fury")
	sim.power_pool[0] = {"fury": 1}
	var vi_before: int = sim._eff_might(vi)
	check(sim.activate_unit(int(vi["uid"]), 0), "E48 蔚技能应能发动")
	check(sim._eff_might(vi) == vi_before * 2, "E48 战力应翻倍")

	# ---------- E49 易：等级减费与等级16不可指定 ----------
	sim = mk()
	var yi_base: int = sim.unit_energy_cost(0, "unl-059-219")
	sim.xp[0] = 6
	check(sim.unit_energy_cost(0, "unl-059-219") == maxi(0, yi_base - 4),
		"E49 [等级6] 应减 4 费")
	var yi := add_unit(sim, "unl-059-219", 1, 0, 3)
	check(not sim._untargetable_by_enemy(yi), "E49 等级6 时仍可被指定")
	sim.xp[1] = 16
	check(sim._untargetable_by_enemy(yi), "E49 [等级16] 后不可被敌方指定")

	# ---------- E50 灼热焦土：所选战场分摊 5 点伤害 ----------
	sim = mk()
	var ss1 := add_dummy(sim, 1, 0, 3, 3)
	var ss2 := add_dummy(sim, 1, 1, 3, 3)
	var ss_other := add_dummy(sim, 1, 4, 3, 3)
	sim._apply_spell(0, "rad-006-167")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E50 应先选战场")
	sim.resolve_target_index(0, 0)
	var ss_total := int(ss1.get("damage", 0)) + int(ss2.get("damage", 0))
	check(ss_total == 5, "E50 所选战场应总计承受 5（实际 %d）" % ss_total)
	check(int(ss_other.get("damage", 0)) == 0, "E50 另一处战场不应受伤")

	# ---------- E51 除灵结界：打出单位时摧毁自身 ----------
	sim = mk()
	var seal := add_gear(sim, 0, "rad-039-167")
	sim._on_unit_played_gear_triggers(0)
	check(sim._gear_by_uid(int(seal["uid"])).is_empty(), "E51 打出单位后应摧毁自身")

	# ---------- E52 卡莎（RAD）：法术对决中你的法术具有反应 ----------
	sim = mk()
	add_unit(sim, "rad-sp4-005", 0, 0, 3)
	sim.side = 1
	sim.duel_active = true
	check(sim.timing_block_reason(0, "ogn-009-298") == "",
		"E52 对决中法术应可作为 [反应] 打出")

	# ---------- E53 不朽凤凰：法术击杀后可付费从废牌堆打出 ----------
	sim = mk()
	sim.ps[0]["trash"] = ["ogn-037-298"]
	sim.ps[0]["rune_field"] = runes(1, "fury")
	sim.power_pool[0] = {"fury": 1}
	sim._offer_trash_phoenix(0)
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E53 应询问是否打出凤凰")
	sim.resolve_target_index(0, 0)
	var phoenix_here := false
	for u in sim.units:
		if String(u.get("cid", "")) == "ogn-037-298":
			phoenix_here = true
	check(phoenix_here, "E53 支付后应从废牌堆打出凤凰")
	check(not (sim.ps[0]["trash"] as Array).has("ogn-037-298"),
		"E53 凤凰应离开废牌堆")

	# ---------- E54 坚毅牧羊人：可摧毁 ≤4 费装备 ----------
	sim = mk()
	var cheap_gear := add_gear(sim, 1, "sfd-022-221")   # 长剑，1 费
	var shepherd := add_unit(sim, "rad-083-167", 0, 0, 3)
	sim.apply_on_play(0, sim.cards["rad-083-167"], int(shepherd["uid"]))
	check(not sim.pending_target.is_empty() or sim._gear_by_uid(int(cheap_gear["uid"])).is_empty(),
		"E54 应提供摧毁装备的选择")
	if String(sim.pending_target.get("kind", "")) == "choice":
		sim.resolve_target_index(0, 0)
	check(sim._gear_by_uid(int(cheap_gear["uid"])).is_empty(),
		"E54 选择后应摧毁装备")

	# ---------- E55 伏击陷阱：该战场待命容量 +1 ----------
	sim = mk()
	sim.control[0] = 0
	var trap := {"uid": 8888, "cid": "rad-108-167", "side": 0,
		"exhausted": false, "empowered": 0, "host_uid": -1,
		"deploy": true, "deployed": true, "bf": 0}
	(sim.gear[0] as Array).append(trap)
	(sim.deployed[0] as Array).append(trap)
	(sim.ambush_loc[0] as Array).append("bf0")
	check(not sim.ambush_zone_used("bf0", 0),
		"E55 有伏击陷阱时第一张待命仍可再放一张")
	(sim.ambush_loc[0] as Array).append("bf0")
	check(sim.ambush_zone_used("bf0", 0), "E55 放满两张后应视为已占用")

	# ---------- E56 雷克塞：非手牌打出的指示物也要支付 [急速] ----------
	sim = mk()
	add_unit(sim, "sfd-029-221", 0, 0, 3)
	sim.ps[0]["rune_field"] = runes(3, "fury")
	sim._spawn_token(0, 1, "随从")
	var haste_tok: Dictionary = last_token(sim)
	check(not haste_tok.is_empty() and not bool(haste_tok.get("exhausted", true)),
		"E56 付得起时指示物应支付 [急速] 后活跃进场")
	check((sim.ps[0]["rune_field"] as Array).size() == 2, "E56 应回收 1 枚符文")
	# 指示物无领域 → 符能费用任选（calm 符文也能付）。
	sim = mk()
	add_unit(sim, "sfd-029-221", 0, 0, 3)
	sim.ps[0]["rune_field"] = runes(3, "calm")
	sim._spawn_token(0, 1, "随从")
	haste_tok = last_token(sim)
	check(not bool(haste_tok.get("exhausted", true)),
		"E56 指示物 [急速] 的符能费用应任选颜色")
	# 付不起 → 休眠进场。
	sim = mk()
	add_unit(sim, "sfd-029-221", 0, 0, 3)
	sim.ps[0]["rune_field"] = []
	sim._spawn_token(0, 1, "随从")
	haste_tok = last_token(sim)
	check(bool(haste_tok.get("exhausted", false)),
		"E56 付不起 [急速] 时指示物应休眠进场")

	# ---------- E57 无尽秘藏：可从废牌堆打出牌 ----------
	sim = mk()
	add_gear(sim, 0, "ven-022-166")
	sim.ps[0]["trash"] = ["ogn-010-298"]
	sim.ps[0]["rune_field"] = runes(4, "fury")
	check((sim.trash_playable_cards(0) as Array).has("ogn-010-298"),
		"E57 废牌堆单位应可打出")
	check(sim.open_trash_play_choice(0), "E57 应打开废牌堆出牌浮层")
	sim.resolve_target_index(0, 0)
	var tr_unit_here := false
	for u in sim.units:
		if String(u.get("cid", "")) == "ogn-010-298":
			tr_unit_here = true
	check(tr_unit_here, "E57 应从废牌堆打出单位")
	check(not (sim.ps[0]["trash"] as Array).has("ogn-010-298"),
		"E57 打出的牌应离开废牌堆")

	# ---------- E58 无尽秘藏：进废牌堆改为放逐 ----------
	sim = mk()
	add_gear(sim, 0, "ven-022-166")
	sim.to_trash(0, "ogn-010-298")
	check((sim.banished[0] as Array).has("ogn-010-298"),
		"E58 进入废牌堆的牌应改为放逐")
	check(not (sim.ps[0]["trash"] as Array).has("ogn-010-298"),
		"E58 不应进入废牌堆")

	# ---------- E59 海兽钓钩：人类选择献祭单位与翻顶牌 ----------
	sim = mk()
	sim.ui_reactions = true
	add_gear(sim, 0, "ogn-242-298")
	var h_v1 := add_unit(sim, "ogn-010-298", 0, 0, 3)
	var h_v2 := add_unit(sim, "ogn-011-298", 0, 1, 3)
	sim.ps[0]["rune_field"] = runes(2, "fury")
	sim.ps[0]["deck"] = ["ogn-012-298", "ogn-013-298"]
	check(sim.activate_gear(int((sim.gear[0] as Array)[0]["uid"]), 0),
		"E59 海兽钓钩应能发动")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E59 应先选择要献祭的友方单位")
	var hv_idx := 0
	var hv_opts: Array = sim.pending_target.get("options", [])
	for i in range(hv_opts.size()):
		if String(hv_opts[i]).contains(sim.card_name("ogn-011-298")):
			hv_idx = i
			break
	sim.resolve_target_index(0, hv_idx)
	check(sim.unit_by_id(int(h_v2["uid"])).is_empty(), "E59 所选友方应被摧毁")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E59 应再选择是否打出翻顶单位")

	# ---------- E60 羽毛旋风：选择「打出四名战鹰」分支 ----------
	sim = mk()
	sim.ui_reactions = true
	sim.ps[0]["hand"] = ["unl-044-219"]
	sim.ps[0]["rune_field"] = runes(6, "calm")
	check(sim._open_counter_window(1, "ogn-009-298", 0, "play_spell", false),
		"E60 应打开反制响应窗")
	check(int(sim.pending_counter.get("actor", -1)) == 0, "E60 应由玩家响应")
	sim.cycle_react(0, 0)
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"E60 应弹出「无效化 / 战鹰」二选一")
	sim.resolve_target_index(0, 1)   # 战鹰分支
	for i in range(20):
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
		elif not sim.pending_target.is_empty():
			sim.resolve_target_index(int(sim.pending_target.get("side", 0)), 0)
		else:
			break
	var bird_n := 0
	for u in sim.units:
		if String((u.get("card", {}) as Dictionary).get("name", "")) == "战鹰":
			bird_n += 1
			check(bool((u.get("gift_kw", {}) as Dictionary).get("spell_shield", false)),
				"E60 战鹰应拥有 [法盾]")
	check(bird_n == 4, "E60 应打出四名战鹰（实际 %d）" % bird_n)

	print("CARD_FIXES pass=%d fails=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL " + String(f))
	quit(0 if fails.is_empty() else 1)