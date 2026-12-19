extends SceneTree
## 2026-11-20 传奇审计修复回归：异画别名 / RAD [T] 门禁 / 反应·迅捷 / 可选确认 /
## AI [T] 估值 / 未来守护者强化 / 武器大师费用 / 无双剑姬强力 / 星籁歌姬减费。
##
## godot --headless --path . --script res://tests/verify_legend_fixes.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

var checks := 0
var fails := 0
var base: Dictionary


func _ok(c: bool, m: String) -> void:
	checks += 1
	if c:
		print("ok: " + m)
	else:
		fails += 1
		printerr("FAIL: " + m)


func _find(key: String) -> Dictionary:
	for r in DeckStore.decks_for_all():
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _mk(name: String, mode: String = "hotseat") -> Variant:
	var lg: Dictionary = {}
	for rec in DeckStore.legends(base):
		if String((rec as Dictionary).get("name", "")) == name:
			lg = rec
			break
	if lg.is_empty():
		return null
	var b: Dictionary = DeckStore.legend_bundle(base, String(lg.get("id", "")))
	var g: Dictionary = b.get("game", {})
	var opp: Dictionary = _find("虚空之女")
	var oppb: Dictionary = DeckStore.legend_bundle(base, String(opp.get("legend", "")))
	var og: Dictionary = oppb.get("game", {})
	var custom := {
		"mode": mode, "format": "wild", "ai_strength": "normal",
		"deck": g.get("deck", []), "runes": g.get("rune_deck", []),
		"sideboard": [],
		"opp_deck": og.get("deck", []), "opp_runes": og.get("rune_deck", []),
		"opp_hero_id": String((og.get("hero", {}) as Dictionary).get("id", "")),
		"opp_legend": String((og.get("legend", {}) as Dictionary).get("name", "")),
		"opp_legend_id": String((og.get("legend", {}) as Dictionary).get("id", "")),
		"opp_sideboard": [],
		"opp_legend_effect": String((og.get("legend", {}) as Dictionary).get("effect_id", "")),
	}
	var sim: Variant = SIM.new(b, 771122, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = mode == "AI"
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.new_game(true)
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	return sim


func _rune(sim: Variant, side: int, n: int = 12) -> void:
	var f: Array = []
	for i in range(n):
		f.append({"domain": "fury", "exhausted": false})
	sim.ps[side]["rune_field"] = f
	var d: Array = []
	for i in range(4):
		d.append({"domain": "fury", "exhausted": false})
	sim.ps[side]["rune_deck"] = d


func _unit(sim: Variant, side: int, might: int, loc: String = "bf0") -> Dictionary:
	var uid := int(sim.uid_seq)
	sim.uid_seq += 1
	var u := {"uid": uid, "cid": "", "side": side, "col": 0, "row": 0,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "gain": 0,
		"card": {"might": might, "energy": 0, "move": 1, "types": ["Unit"], "name": "测试"}}
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func _init() -> void:
	base = CARDDB.bundle_of(DeckStore.ALL_POOL)

	# ---------- 1. 异画 / 重印别名 ----------
	var cases := {
		"卡莎": ["t"], "阿狸": ["enemy_attack_bf"], "阿卡丽": ["empower", "t"],
		"莉莉娅": ["t"], "艾翁": ["conquer", "hold"],
	}
	for nm in cases.keys():
		var sm: Variant = _mk(nm)
		_ok(sm != null, "能构建 %s" % nm)
		if sm == null:
			continue
		var d: Dictionary = sm.legend_def_for(0)
		for k in cases[nm]:
			_ok(d.has(k), "%s 通过别名拿到正主定义（查 %s）" % [nm, k])
	var ev: Variant = _mk("伊芙琳")
	_ok(ev != null and ev.legend_effect_for(0) == "legend_rad_175_167",
		"伊芙琳 effect 映射到痛苦之拥")
	var reng: Variant = _mk("傲之追猎者")
	_ok(reng != null and (reng.legend_def_for(0).get("play_unit", []) as Array).size() > 0,
		"傲之追猎者已补 play_unit 效果")

	# ---------- 2. RAD [T] 不再被判「没有主动技」 ----------
	for nm in ["时间刺客", "爆破鬼才", "铁铠冥魂", "纳祖芒荣耀", "星籁歌姬"]:
		var sm2: Variant = _mk(nm)
		if sm2 == null:
			continue
		_rune(sm2, 0, 12)
		sm2.ps[0]["trash"] = ["ogn-010-298"]
		_unit(sm2, 0, 2)
		_unit(sm2, 0, 2)
		_unit(sm2, 0, 2)
		var why := String(sm2.legend_t_block_reason(0))
		_ok(not why.contains("没有主动技"), "%s 的 [T] 不再被判无主动技（%s）" % [nm, why])

	# ---------- 3. 反应 / 迅捷时机 ----------
	for nm in ["诺克萨斯之手", "山隐之焰", "皎月女神", "荒漠屠夫", "探险家",
			"暮光之眼", "离群之刺", "影流之主", "狂暴之心"]:
		var sm3: Variant = _mk(nm)
		if sm3 == null:
			continue
		_rune(sm3, 0, 12)
		sm3.legend_empowered[0] = true
		sm3.plays_this_turn[0] = 1
		sm3.legend_target_count[0] = 2
		_unit(sm3, 0, 2)
		sm3.side = 1   # 对手回合
		var why3 := String(sm3.legend_t_block_reason(0))
		_ok(not why3.contains("只能在你的主阶段使用"),
			"%s 反应/迅捷 [T] 可在对手回合使用（%s）" % [nm, why3])

	# ---------- 4. 人类「可以选择」触发改为确认浮层 ----------
	var bl: Variant = _mk("不灭狂雷")
	_ok(bl != null, "构建不灭狂雷")
	if bl != null:
		_rune(bl, 0, 4)
		var big := _unit(bl, 0, 5)
		bl.legend_trigger("play_unit", 0, {"uid": int(big["uid"]), "strong": true})
		_ok(not bl.pending_target.is_empty()
			and String(bl.pending_target.get("title", "")).contains("不灭狂雷"),
			"不灭狂雷可选触发挂起确认")
		var act0: Dictionary = ((bl.pending_target.get("option_actions", []) as Array)[0] as Dictionary)
		bl.pending_target = {}
		bl.ui_reactions = false   # 走即时结算，不压链
		bl._resolve_choice_action(0, act0)
		_ok(not bool(bl.legend_ready[0]), "确认后传奇休眠")
		_ok((bl.ps[0]["rune_field"] as Array).size() == 5, "确认后召出 1 枚符文")

	# ---------- 4b. hold / conquer / play_spell 的可选确认 ----------
	var cy: Variant = _mk("愁云使者")
	if cy != null:
		_rune(cy, 0, 4)
		var hb := (cy.ps[0]["hand"] as Array).size()
		cy.legend_trigger("hold", 0, {"bf": 0})
		_ok(not cy.pending_target.is_empty(), "愁云使者 hold 挂起确认")
		var ya: Dictionary = ((cy.pending_target.get("option_actions", []) as Array)[0] as Dictionary)
		cy.pending_target = {}
		cy.ui_reactions = false
		cy._resolve_choice_action(0, ya)
		_ok(not bool(cy.legend_ready[0]), "愁云使者确认后休眠")
		_ok((cy.ps[0]["hand"] as Array).size() == hb + 1, "愁云使者确认后抽 1")
		# 拒绝路径
		cy.pending_target = {}
		cy.ui_reactions = true
		cy.legend_ready[0] = true
		cy.legend_trigger("hold", 0, {"bf": 0})
		var acts2: Array = (cy.pending_target.get("option_actions", []) as Array)
		if acts2.size() > 1:
			var na: Dictionary = acts2[1]
			cy.pending_target = {}
			cy._resolve_choice_action(0, na)
			_ok(bool(cy.legend_ready[0]), "愁云使者拒绝后传奇保持活跃")
		else:
			_ok(false, "愁云使者拒绝路径未挂起（pending=%s）" % str(cy.pending_target))

	var pc: Variant = _mk("皮城执法官")
	if pc != null:
		_rune(pc, 0, 4)
		var exu := _unit(pc, 0, 2)
		exu["exhausted"] = true
		_unit(pc, 0, 3)["exhausted"] = true
		pc.legend_trigger("conquer", 0, {"bf": 0, "overkill": 3})
		_ok(not pc.pending_target.is_empty(), "皮城执法官 conquer 挂起确认")
		var pa: Dictionary = ((pc.pending_target.get("option_actions", []) as Array)[0] as Dictionary)
		pc.pending_target = {}
		pc._resolve_choice_action(0, pa)
		_ok(not pc.pending_target.is_empty()
			and String(pc.pending_target.get("title", "")).contains("皮城执法官"),
			"可选确认后进入目标选择")
		var pacts: Array = (pc.pending_target.get("option_actions", []) as Array)
		if pacts.size() >= 1:
			var p_act: Dictionary = pacts[0]
			pc.pending_target = {}
			pc.ui_reactions = false
			pc._resolve_choice_action(0, p_act)
			_ok(not bool(pc.legend_ready[0]), "皮城执法官确认+选目标后休眠")
			_ok(not bool(exu["exhausted"]), "皮城执法官选中的单位活跃")

	# ---------- 5. AI 会主动使用非资源型 [T] ----------
	var monk: Variant = _mk("盲僧", "AI")
	if monk != null:
		_rune(monk, 0, 3)
		var mu := _unit(monk, 0, 2)
		_ok(monk._ai_wants_legend_t(0), "AI 愿意用盲僧 [T]")
		_ok(monk.activate_legend(0), "盲僧 [T] 发动成功")
		_ok(int(mu.get("gain", 0)) > 0, "盲僧 [T] 给单位 [增益]")

	# ---------- 5a. 触发式传奇的目标选择 ----------
	var aur: Variant = _mk("曙光女神")
	if aur != null:
		_rune(aur, 0, 4)
		var a1 := _unit(aur, 0, 1)
		var a2 := _unit(aur, 0, 3)
		aur.legend_trigger("stun_enemy", 0, {"uid": int(a2["uid"])})
		_ok(not aur.pending_target.is_empty()
			and String(aur.pending_target.get("title", "")).contains("曙光女神"),
			"曙光女神触发技能进入选目标")
		var aacts2: Array = (aur.pending_target.get("option_actions", []) as Array)
		if aacts2.size() >= 1:
			var a_act: Dictionary = aacts2[0]
			aur.pending_target = {}
			aur.ui_reactions = false
			aur._resolve_choice_action(0, a_act)
			_ok(int(a1.get("gain", 0)) > 0 and int(a2.get("gain", 0)) == 0,
				"触发技能按玩家选的目标结算")

	# ---------- 5b. 人类 [T] 自己选目标 ----------
	var mt: Variant = _mk("盲僧")
	if mt != null:
		_rune(mt, 0, 3)
		var w1 := _unit(mt, 0, 1)
		var w2 := _unit(mt, 0, 3)
		_ok(mt.activate_legend(0), "人类盲僧 [T] 进入选择目标")
		var tacts2: Array = (mt.pending_target.get("option_actions", []) as Array)
		_ok(tacts2.size() == 3, "候选 = 2 名友方 + 取消（实际 %d）" % tacts2.size())
		if tacts2.size() >= 1:
			var pick_act: Dictionary = tacts2[0]
			mt.pending_target = {}
			mt.ui_reactions = false
			mt._resolve_choice_action(0, pick_act)
			_ok(int(w1.get("gain", 0)) > 0 and int(w2.get("gain", 0)) == 0,
				"按玩家选的目标结算，而非自动选最强")

	# ---------- 6. 未来守护者：已强化后唤醒两件装备 ----------
	var jay: Variant = _mk("未来守护者")
	if jay != null:
		_rune(jay, 0, 4)
		jay.legend_empowered[0] = true
		for i in range(2):
			jay.gear[0].append({"uid": 900 + i, "cid": "", "side": 0,
				"exhausted": true, "host_uid": -1, "card": {"name": "测试装备"}})
		var jt: Dictionary = jay._legend_t_def_for(0)
		var jops: Array = jt.get("ops", [])
		_ok(not jops.is_empty() and int((jops[0] as Dictionary).get("n", 1)) == 2,
			"已强化后 [T] 定义变为唤醒两件")
		jay.ui_reactions = false
		_ok(jay.activate_legend(0), "未来守护者 [T] 发动成功")
		var ready_n := 0
		for g in (jay.gear[0] as Array):
			if not bool((g as Dictionary).get("exhausted", false)):
				ready_n += 1
		_ok(ready_n == 2, "两件装备都变为活跃（实际 %d）" % ready_n)

	# ---------- 7. 武器大师：只贴「武装」，被动/启动式装备不行 ----------
	var wm: Variant = _mk("武器大师")
	if wm != null:
		var g0 := {"uid": 910, "cid": "", "side": 0, "exhausted": false,
			"host_uid": 1, "card": {"name": "武装A"}, "copied_eff": {"equip": true}}
		wm.gear[0].append(g0)
		_unit(wm, 0, 2)
		var tdef: Dictionary = wm.legend_def_for(0).get("t", {})
		_ok(int(wm._legend_t_cost(0, tdef).get("energy", 0)) == 0,
			"只有已贴附武装时 [T] 免费")
		var g_bad := {"uid": 912, "cid": "sfd-231-221", "side": 0,
			"exhausted": false, "host_uid": -1, "card": {"name": "力量之印"}}
		wm.gear[0].append(g_bad)
		_ok(int(wm._legend_t_cost(0, tdef).get("energy", 0)) == 0,
			"力量之印（无装配技能）不计入 [T] 费用")
		_ok(wm._legend_attachable_gear(0).size() == 1,
			"可装配候选只含武装")
		wm.attach_gear(912, 1)
		_ok(int(g_bad.get("host_uid", -1)) == -1,
			"直接贴附力量之印会被拒绝")
		wm.gear[0].append({"uid": 911, "cid": "", "side": 0, "exhausted": false,
			"host_uid": -1, "card": {"name": "武装B"}, "copied_eff": {"equip": true}})
		_ok(int(wm._legend_t_cost(0, tdef).get("energy", 0)) == 1,
			"有未贴附武装时 [T] 需 [1]")
		var wm2: Variant = _mk("武器大师")
		if wm2 != null:
			wm2.gear[0].append({"uid": 913, "cid": "sfd-231-221", "side": 0,
				"exhausted": false, "host_uid": -1, "card": {"name": "力量之印"}})
			_ok(String(wm2.legend_t_block_reason(0)).contains("没有可装配的武装"),
				"没有武装时 [T] 直接不可用")

	# ---------- 8. 无双剑姬：单位涨到 5 战力触发 ----------
	var fio: Variant = _mk("无双剑姬")
	if fio != null:
		_rune(fio, 0, 4)
		var fu := _unit(fio, 0, 4)
		fio._scan_strong_units()
		_ok(fio.pending_target.is_empty(), "4 战力不触发")
		fu["buff_s"] = 1
		fio._scan_strong_units()
		_ok(not fio.pending_target.is_empty()
			and String(fio.pending_target.get("title", "")).contains("无双剑姬"),
			"涨到 5 战力触发确认")
		# 确认「发动」→ 传奇休眠 + 召出 1 枚休眠符文（链上结算需双方让过）。
		var fio2: Variant = _mk("无双剑姬")
		if fio2 != null:
			_rune(fio2, 0, 6)
			var fu2 := _unit(fio2, 0, 4)
			fu2["buff_s"] = 1
			fio2._scan_strong_units()
			var n_before := (fio2.ps[0]["rune_field"] as Array).size()
			fio2.resolve_target_index(0, 0)
			var fguard := 0
			while not (fio2.spell_chain as Array).is_empty() and fguard < 10:
				fio2.pass_priority(int(fio2.priority_side))
				fguard += 1
			var rf: Array = fio2.ps[0]["rune_field"]
			var n_ex := 0
			for r_v in rf:
				if bool((r_v as Dictionary).get("exhausted", false)):
					n_ex += 1
			_ok(not bool(fio2.legend_ready[0]), "发动后无双剑姬休眠")
			_ok(rf.size() == n_before + 1, "发动后多召 1 枚符文")
			_ok(n_ex == 1 and bool((rf[rf.size() - 1] as Dictionary).get("exhausted", false)),
				"新召符文为休眠状态，不误伤已有符文")
		# 选「不发动」→ 传奇保持活跃、不召符文。
		var fio3: Variant = _mk("无双剑姬")
		if fio3 != null:
			_rune(fio3, 0, 6)
			var fu3 := _unit(fio3, 0, 4)
			fu3["buff_s"] = 1
			fio3._scan_strong_units()
			fio3.resolve_target_index(0, 1)
			_ok(bool(fio3.legend_ready[0])
				and (fio3.ps[0]["rune_field"] as Array).size() == 6,
				"选不发动 → 传奇保持活跃、不召符文")
		# 符文牌库空 → 「召出符文」无收益，不弹确认、也不白休眠传奇。
		var fio4: Variant = _mk("无双剑姬")
		if fio4 != null:
			_rune(fio4, 0, 6)
			fio4.ps[0]["rune_deck"] = []
			var fu4 := _unit(fio4, 0, 4)
			fu4["buff_s"] = 1
			fio4._scan_strong_units()
			_ok(fio4.pending_target.is_empty() and bool(fio4.legend_ready[0]),
				"符文牌库空 → 不弹确认、传奇保持活跃")

	# ---------- 9. 星籁歌姬：休眠 3 单位 + 传奇 → 费用 -2 ----------
	var sir: Variant = _mk("星籁歌姬")
	if sir != null:
		_rune(sir, 0, 4)
		var su1 := _unit(sir, 0, 1)
		var su2 := _unit(sir, 0, 2)
		var su3 := _unit(sir, 0, 3)
		_ok(sir._apply_legend_siren(0), "星籁歌姬减费发动成功")
		_ok(not bool(sir.legend_ready[0]), "星籁歌姬传奇休眠")
		_ok(int(sir.siren_discount[0]) == 2, "记下 -2 减费")
		_ok(bool(su1["exhausted"]) and bool(su2["exhausted"]) and bool(su3["exhausted"]),
			"3 名友方单位休眠")

	# ---------- 9b. 星籁歌姬：减费要真少付，且短法力也能靠它打出 ----------
	var sir2: Variant = _mk("星籁歌姬")
	_ok(sir2 != null, "能构建星籁歌姬（减费实付）")
	if sir2 != null:
		var keep_rf: Array = (sir2.ps[0]["rune_field"] as Array).duplicate(true)
		var sp3 := ""
		_rune(sir2, 0, 6)
		for cv in sir2.cards.keys():
			var cc: Dictionary = sir2.cards[cv]
			if not sir2._is_spell_card(cc) or int(cc.get("energy", 0)) != 3:
				continue
			if (cc.get("tags", []) as Array).has("Counter"):
				continue
			if sir2.play_block_reason(0, String(cv)) == "":
				sp3 = String(cv)
				break
		sir2.ps[0]["rune_field"] = keep_rf
		sir2.sync_rune_counters(0)
		_ok(sp3 != "", "找到一张 3 费法术")
		var su_a := _unit(sir2, 0, 2)
		var su_b := _unit(sir2, 0, 2)
		var su_c := _unit(sir2, 0, 2)
		_rune(sir2, 0, 1)
		sir2.ps[0]["hand"] = [sp3]
		sir2.pending_target = {}
		sir2.pending_counter = {}
		_ok(sir2.play_block_reason(0, sp3) == "",
			"1 符文也能发起 3 费法术（靠歌姬 -2）")
		_ok(bool(sir2.play_card(0, 0)), "打出应弹出歌姬减费确认")
		_ok(String(sir2.pending_target.get("title", "")).contains("星籁歌姬"),
			"应弹出歌姬减费浮层")
		sir2.resolve_target_index(0, 0)
		for _i in range(6):
			if sir2.pending_target.is_empty():
				break
			sir2.auto_resolve_target(0)
		_ok(sir2.ready_runes(0) == 0,
			"应付 1 点（3-2），实际剩余 %d" % sir2.ready_runes(0))
		_ok(bool(su_a["exhausted"]) and bool(su_b["exhausted"]) and bool(su_c["exhausted"]),
			"确认后 3 名友方单位休眠")
		# 拒绝减费 + 只有 1 符文 → 取消打出，什么都不付
		var sir3: Variant = _mk("星籁歌姬")
		if sir3 != null:
			var ka := _unit(sir3, 0, 2)
			_unit(sir3, 0, 2)
			_unit(sir3, 0, 2)
			_rune(sir3, 0, 1)
			sir3.ps[0]["hand"] = [sp3]
			sir3.pending_target = {}
			sir3.pending_counter = {}
			bool(sir3.play_card(0, 0))
			sir3.resolve_target_index(0, 1)
			_ok((sir3.ps[0]["hand"] as Array).has(sp3),
				"拒绝减费 + 1 符文 → 牌应留在手里")
			_ok(not bool(ka["exhausted"]), "拒绝减费不应休眠单位")
			_ok(sir3.ready_runes(0) == 1, "拒绝减费不应扣法力")

	print("RESULT checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)