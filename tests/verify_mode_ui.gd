extends "res://tests/EffectTestBase.gd"
## 开始页 UI 回归（2026-11-14 起为「仅自建卡组」模式，无预构筑）：
##   · 无卡组时开始按钮禁用并提示导入/新建
##   · 正常/狂野切换、含禁卡卡组只在狂野模式的卡组/对手列表出现
##   · 编辑器：禁卡「+」灰显；备牌加入与上限；异画切换按钮存在
##   · 备牌可保存进记录
## godot --headless --path . --script res://tests/verify_mode_ui.gd

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")



func run() -> void:
	# 沙盒存档：测试绝不写用户的 user://decks.json（曾污染出「禁卡测试组」假卡组）
		# 沙盒存档：测试绝不写用户的 user://decks.json（曾污染出「禁卡测试组」假卡组）
	DeckStore._file_override = "user://decks_test.json"
	var _sb_dir := DirAccess.open("user://")
	for _sf in ["decks_test.json", "decks_test.json.bak", "decks_test.json.tmp"]:
		if _sb_dir.file_exists(_sf):
			_sb_dir.remove(_sf)
	print("T0 start")
	var packed: PackedScene = load("res://scenes/Start.tscn")
	print("T1 loaded")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	print("T2 added")
	await process_frame
	print("T3 frame1")
	await process_frame
	print("T4 frame2")

	# 0) 清空持久存档（先前运行可能留有卡组）
	for rec0 in inst.deck_records:
		DeckStore.remove_all(String((rec0 as Dictionary).get("name", "")))
	inst.deck_records = DeckStore.decks_for_all()
	inst.selected_name = ""
	AppState.use_custom = false
	AppState.sideboard = []
	inst._refresh_menu()
	await process_frame

	# 1) 无任何卡组：开始按钮禁用
	check(inst.deck_records.is_empty(), "前置：清档后应无自建卡组")
	check(bool(inst.start_btn.disabled), "无卡组时开始按钮应禁用")
	check(String(inst.menu_hint.text).find("导入") >= 0,
		"提示应引导导入/新建（实际：%s）" % String(inst.menu_hint.text))

	# 2) 正常/狂野切换
	inst._set_format("wild")
	await process_frame
	check(String(inst.format) == "wild", "切换后应为狂野模式")
	check(String(inst.pool_label.text) == "狂野模式", "模式标签应为狂野模式")
	inst._set_format("normal")
	await process_frame
	check(String(inst.format) == "normal", "应切回正常模式")

	# 3) 建一套含禁卡的合法卡组（自动构筑 + 强制塞入一张禁卡）
	# 用卡图审计时实证过的稳定组合：传奇 sfd-203-221 + 禁卡 sfd-122-221
	var bundle: Dictionary = inst.bundle
	var lid := "sfd-203-221"
	var banned_cid := "sfd-122-221"
	check(DeckStore.is_banned_id(bundle, banned_cid, "normal"), "前置：sfd-122-221 应为标准禁卡")
	var deck: Array = DeckStore.auto_deck(bundle, lid, "wild")
	check(not deck.is_empty(), "前置：自动构筑应产出 39 张")
	deck[0] = banned_cid
	var rec := {"name": "禁卡测试组", "legend": lid, "deck": deck,
		"runes": DeckStore.auto_runes(bundle, deck, lid),
		"battlefields": DeckStore.default_battlefields(bundle, 3),
		"sideboard": [], "allow_hero": false}
	DeckStore.upsert(DeckStore.ALL_POOL, rec)
	inst.deck_records = DeckStore.decks_for_all()
	inst.selected_name = "禁卡测试组"
	inst._refresh_menu()
	await process_frame

	# 4) 含禁卡卡组归入狂野模式：正常模式列表隐藏，切狂野后才出现
	var normal_vis: Array = inst._visible_deck_records()
	var normal_has := false
	for r in normal_vis:
		if String((r as Dictionary).get("name", "")) == "禁卡测试组":
			normal_has = true
	check(not normal_has, "正常模式卡组列表不应出现含禁卡卡组")
	check(not (inst.opp_names as Array).has("禁卡测试组"),
		"正常模式对手卡组候选不应出现含禁卡卡组")
	inst._set_format("wild")
	await process_frame
	var wild_has := false
	for r in inst._visible_deck_records():
		if String((r as Dictionary).get("name", "")) == "禁卡测试组":
			wild_has = true
	check(wild_has, "狂野模式卡组列表应显示含禁卡卡组")
	check((inst.opp_names as Array).has("禁卡测试组"),
		"狂野模式对手卡组候选应显示含禁卡卡组")
	inst._set_format("normal")
	await process_frame
	check(String(inst.selected_name) != "禁卡测试组",
		"切回正常时应改选合法卡组（实际：%s）" % String(inst.selected_name))
	check(bool(inst.start_btn.disabled), "只剩禁卡卡组时正常模式开始按钮应禁用")

	# 4b) AI 难度门控：专家档只在对手卡组有 DeckAI 档案时可选
	inst._set_format("wild")
	await process_frame
	var opp_ban: int = int(inst.opp_names.find("禁卡测试组"))
	check(opp_ban > 0, "前置：狂野模式对手列表应含禁卡测试组")
	if opp_ban > 0:
		inst.opp_idx = opp_ban
		inst._refresh_ai_ui()
		check(not inst._ai_tier_available("ppo"),
			"战争女神（无档案）不应可选专家档")
		check(inst._ai_tier_available("easy"),
			"无档案卡组仍可选标准（完整启发式）")
		check(not inst._ai_tier_available("guard"),
			"无档案卡组不应可选强化（BC 需要该卡组训练档案）")
	# 专家档按「登记过训练成果的签名」开放；直接用内置的「虚空之女」种子卡组，
	# 不要用 auto_deck 现场生成（生成结果与训练签名不一致）。
	var kseed: Dictionary = {}
	var seed_root: Variant = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/seed_decks.json"))
	if seed_root is Dictionary:
		for rseed in ((seed_root as Dictionary).get("ALL", []) as Array):
			if String((rseed as Dictionary).get("name", "")).contains("虚空之女"):
				kseed = rseed
				break
	check(not kseed.is_empty(), "前置：种子卡组应有「虚空之女」")
	var krec := {"name": "专家测试组", "legend": "ogn-247-298",
		"deck": (kseed.get("deck", []) as Array).duplicate(),
		"runes": (kseed.get("runes", []) as Array).duplicate(),
		"battlefields": (kseed.get("battlefields", []) as Array).duplicate(),
		"sideboard": [], "allow_hero": false}
	DeckStore.upsert(DeckStore.ALL_POOL, krec)
	inst.deck_records = DeckStore.decks_for_all()
	inst._refresh_menu()
	# 该种子卡组的训练签名登记在 normal 格式；切到正常模式验证专家档。
	inst._set_format("normal")
	await process_frame
	var opp_k: int = int(inst.opp_names.find("专家测试组"))
	check(opp_k > 0, "前置：狂野模式对手列表应含专家测试组")
	if opp_k > 0:
		inst.opp_idx = opp_k
		inst._refresh_ai_ui()
		check(inst._ai_tier_available("ppo"), "虚空之女（有档案）应可选专家档")
		inst._set_ai_strength("ppo")
		check(String(AppState.ai_strength) == "ppo", "应能选中专家档")
	inst._set_format("wild")
	await process_frame
	opp_ban = int(inst.opp_names.find("禁卡测试组"))
	if opp_ban > 0:
		inst.opp_idx = opp_ban
		inst._refresh_ai_ui()
		check(String(AppState.ai_strength) != "ppo",
			"切回无档案卡组应自动回落（实际 %s）" % String(AppState.ai_strength))
		check(inst._ai_tier_available(String(AppState.ai_strength)),
			"回落后的档位必须真实存在")
	AppState.ai_strength = "guard"
	AppState.save_settings()
	inst._set_format("normal")
	await process_frame

	# 5) 编辑器：禁卡「+」灰显；备牌加入；异画按钮
	var inst2: Control = packed.instantiate()
	root.add_child(inst2)
	await process_frame
	await process_frame
	inst2.deck_records = DeckStore.decks_for_all()
	inst2.selected_name = "禁卡测试组"
	inst2._refresh_menu()
	var sb_rec: Dictionary = inst2._current_record()
	check(not sb_rec.is_empty() and (sb_rec.get("deck", []) as Array).has(banned_cid),
		"前置：记录应含禁卡")
	inst2._open_editor(sb_rec, false, "禁卡测试组")
	check(inst2.edit_cards_loading != null and inst2.edit_cards_loading.visible,
		"打开编辑器时应显示卡池加载提示")
	await process_frame
	# 5b) 卡池分页：首屏只铺 48 行，避免一次铺上百行把主线程卡住
	await process_frame
	check(not inst2.edit_cards_loading.visible, "卡池加载完成后应隐藏加载提示")
	check(int(inst2._cards_row_limit) == 48, "卡池首屏上限应为 48 行")
	check(inst2.edit_cards_box.get_child_count() <= 50,
		"卡池首屏最多 48 行 + 尾注（实际 %d）" % inst2.edit_cards_box.get_child_count())
	var has_more := false
	for ch in inst2.edit_cards_box.get_children():
		if ch is Button and String((ch as Button).text).begins_with("显示更多"):
			has_more = true
	check(has_more, "卡池应提供「显示更多」按钮")
	inst2._show_more_cards()
	await process_frame
	await process_frame
	check(int(inst2._cards_row_limit) == 96, "「显示更多」后上限应到 96 行")
	check(inst2.edit_cards_box.get_child_count() <= 98,
		"第二页最多 96 行 + 尾注（实际 %d）" % inst2.edit_cards_box.get_child_count())
	# 5c) 符文异画：每个领域可循环切换，保存时写进 runes
	var rune_dom := ""
	for d in inst2.edit_identity:
		var dd0 := String(d)
		if int(inst2.edit_split.get(dd0, 0)) > 0:
			rune_dom = dd0
			break
	check(rune_dom != "", "前置：卡组应有至少一种符文")
	if rune_dom != "":
		var prints: Array = DeckStore.rune_prints(inst2.bundle, rune_dom, inst2.edit_legend_id)
		check(prints.size() >= 2, "符文应有可切换的异画印刷")
		var before_pick := String(inst2.edit_rune_pick.get(rune_dom, ""))
		inst2._cycle_rune_alt(rune_dom)
		var after_pick := String(inst2.edit_rune_pick.get(rune_dom, ""))
		check(after_pick != "" and after_pick != before_pick, "符文异画应切换到另一印刷")
		var built: Array = DeckStore.build_runes(inst2.bundle, inst2.edit_split,
			inst2.edit_legend_id, inst2.edit_rune_pick)
		var n := 0
		var all_match := true
		for r in built:
			if String((r as Dictionary).get("domain", "")) != rune_dom:
				continue
			n += 1
			if String((r as Dictionary).get("id", "")) != after_pick:
				all_match = false
		check(all_match and n == int(inst2.edit_split.get(rune_dom, 0)),
			"build_runes 应使用选中的符文印刷")
		var has_rune_cycle := false
		for rrow in inst2.rune_box.get_children():
			for ch in rrow.get_children():
				if ch is Button and ((ch as Button).icon != null \
						and String((ch as Button).icon.resource_path).ends_with("cycle.svg")):
					has_rune_cycle = true
		check(has_rune_cycle, "符文行应有「⟳」切换按钮")
	var banned_cd: Dictionary = {}
	for c in DeckStore.card_pool(inst2.bundle, lid, false, "normal"):
		if String((c as Dictionary).get("id", "")) == banned_cid:
			banned_cd = c
	check(not banned_cd.is_empty() and bool(banned_cd.get("banned", false)),
		"前置：禁卡数据应带 banned 标记")
	if not banned_cd.is_empty():
		var row: Control = inst2._make_card_row(banned_cd, 0)
		var hbox: HBoxContainer = row.get_child(0)
		var found_plus := false
		var plus_disabled := false
		for ch in hbox.get_children():
			if ch is Button and ((ch as Button).icon != null \
					and String((ch as Button).icon.resource_path).ends_with("plus.svg")):
				found_plus = true
				plus_disabled = (ch as Button).disabled
		check(found_plus, "卡行应有「+」按钮")
		check(plus_disabled, "禁卡的「+」按钮应禁用")

	# 6) 备牌：加入 / 上限
	# 上限测试：加入 10 张不同的可构筑卡
	inst2._add_sideboard(DeckStore.card_by_id(inst2.bundle, lid))
	check(inst2.edit_sideboard.size() == 1, "应能加入 1 张备牌")
	var added := 1
	for lg2 in DeckStore.legends(inst2.bundle):
		if added >= 10:
			break
		for c3 in DeckStore.card_pool(inst2.bundle, String(lg2.get("id", "")), false, "normal"):
			var cd3: Dictionary = c3
			if bool(cd3.get("banned", false)):
				continue
			if inst2.edit_sideboard.has(String(cd3.get("id", ""))):
				continue
			inst2._add_sideboard(cd3)
			added += 1
			if added >= 10:
				break
	check(inst2.edit_sideboard.size() == 10, "备牌上限应为 10（实际 %d）" % inst2.edit_sideboard.size())
	inst2.edit_sideboard.clear()

	# 7) 异画切换按钮：有变体的卡行应含「⟳」
	# 同名印刷可能跨系列、代码不同（如 sfd-235-star 与 ogn-205 不互为异画），
	# 取第一张「确实有异画」的亚索印刷，避免被无关的异画印刷带偏。
	var alt_cid := ""
	for c in (inst2.bundle.get("full", {}) as Dictionary).get("cards", []):
		var cand := String((c as Dictionary).get("id", ""))
		if String((c as Dictionary).get("name", "")) != "亚索" or cand == "":
			continue
		if DeckStore.alt_variants(inst2.bundle, cand).size() > 0:
			alt_cid = cand
			break
	check(alt_cid != "", "前置：应找到亚索（多印刷）")
	if alt_cid != "":
		check(DeckStore.alt_variants(inst2.bundle, alt_cid).size() > 0,
			"亚索应有同卡号的异画印刷")
		var row2: Control = inst2._make_card_row(DeckStore.card_by_id(inst2.bundle, alt_cid), 1)
		var hbox2: HBoxContainer = row2.get_child(0)
		var found_alt := false
		for ch in hbox2.get_children():
			if ch is Button and ((ch as Button).icon != null \
					and String((ch as Button).icon.resource_path).ends_with("cycle.svg")):
				found_alt = true
		check(found_alt, "有异画的卡行应含「⟳」按钮")
		# 主牌含一张 alt_cid → 循环后 id 应变成另一变体
		inst2.edit_deck = [alt_cid]
		inst2._cycle_alt(alt_cid)
		check(inst2.edit_deck[0] != alt_cid
			and String(DeckStore.card_name(inst2.bundle, String(inst2.edit_deck[0]))) == "亚索",
			"异画切换应替换为同名的另一印刷")

	# 8) 备牌保存进记录
	inst2.edit_sideboard = [String(inst2.edit_deck[0])]
	inst2._save_edit()
	await process_frame
	var saved: Array = (DeckStore.decks_for_all() as Array).filter(
		func(x): return String((x as Dictionary).get("name", "")) == inst2.edit_name_edit.text)
	check(not saved.is_empty() and (saved[0] as Dictionary).get("sideboard", []).size() == 1,
		"备牌应随卡组保存")
	if not saved.is_empty() and rune_dom != "":
		var saved_runes: Array = (saved[0] as Dictionary).get("runes", [])
		var want_rune := String(inst2.edit_rune_pick.get(rune_dom, ""))
		var rune_saved := false
		for r in saved_runes:
			if String((r as Dictionary).get("id", "")) == want_rune:
				rune_saved = true
		check(want_rune != "" and rune_saved, "保存的卡组应带选中的符文异画")

	# 9) 对手出战预览：选具体对手卡组 → 显示该卡组；选随机 → 显示随机池说明
	# 保存下来的卡组带默认战场（可能含禁卡战场），按新规则归狂野；对手列表在狂野查看。
	inst._set_format("wild")
	inst.deck_records = DeckStore.decks_for_all()
	inst._refresh_menu()
	var opp_nm := String(inst2.edit_name_edit.text)
	var oi: int = int(inst.opp_names.find(opp_nm))
	check(oi > 0, "对手卡组候选应包含刚保存的卡组")
	if oi > 0:
		inst.opp_idx = oi
		inst._refresh_menu()
		check(String(inst.opp_ready_name.text) == opp_nm, "对手出战应显示所选对手卡组名")
		check(String(inst.opp_ready_sub.text).find("主牌") >= 0, "对手出战应显示主牌数量")
		check(bool(inst.opp_ready_thumb.visible)
			and not bool(inst.opp_ready_q_panel.visible), "具体对手应显示卡图、隐藏问号")
	inst.opp_idx = 0
	inst._refresh_menu()
	check(String(inst.opp_ready_name.text) == "随机对手", "随机时应显示「随机对手」")
	check(String(inst.opp_ready_sub.text).find("随机") >= 0, "随机时应说明随机池")
	check(bool(inst.opp_ready_q_panel.visible)
		and not bool(inst.opp_ready_thumb.visible), "随机对手应显示问号占位")

	if fails.is_empty():
		printerr("[mode_ui] 通过 %d / 失败 0" % passc)
		quit(0)
	else:
		for f2 in fails:
			printerr("  FAIL: " + String(f2))
		printerr("[mode_ui] 通过 %d / 失败 %d" % [passc, fails.size()])
		quit(1)
