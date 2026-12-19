extends "res://tests/EffectTestBase.gd"
## 异画切换分组回归：
##  1) 变体必须完整卡名（主标题 + 副标题）一致 / 同领域 / 同数值签名 / 同组键；
##  2) 跨卡号的变体只允许「至少一方是超编卡」；
##  3) 同系列超编异画（UNL-238 纳什男爵 → UNL-147）；
##  4) 跨系列重印异画（SFD-227 阿狸 → OGN-119、VEN-175 杰斯 → SFD-084）；
##  5) 副标题不同就是不同卡牌，绝不并组（「阿狸，天真绮梦」≠「阿狸」）；
##  6) 具体回归：灵光阿狸不能切到翠意阿狸等同名异色卡；
##  7) 循环切换沿组走一整圈回到自身，组内每个 id 的组完全一致；
##  8) 详情页分组键：同族异画同组，不同卡分行。
## Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/verify_alt_variants.gd

const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func run() -> void:
	var bundle := CardDB.bundle_of("OGN")
	var full: Dictionary = bundle.get("full", {}) as Dictionary
	var all: Array = full.get("cards", []) as Array
	var max_by_set := {}
	for s in (full.get("sets", []) as Array):
		var sd: Dictionary = s
		max_by_set[String(sd.get("id", ""))] = int(sd.get("collector_number_max", 0))
	var by_id := {}
	for c in all:
		by_id[String((c as Dictionary).get("id", ""))] = c as Dictionary

	# 1)+2) 全局：变体不得串卡；跨卡号只能来自超编卡
	var with_alt := 0
	var cross := 0
	var cross_pairs := 0
	var cross_set_pairs := 0
	for c in all:
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		var vs := DeckStore.alt_variants(bundle, cid)
		if not vs.is_empty():
			with_alt += 1
		var cd_over := int(cd.get("collector_number", 0)) \
				> int(max_by_set.get(String(cd.get("set_id", "")), 0))
		for v in vs:
			var other := String(v)
			var od: Dictionary = by_id.get(other, {})
			if od.is_empty():
				cross += 1
				continue
			var diff_base := DeckStore.base_card_code(od) != DeckStore.base_card_code(cd)
			var same_set := String(od.get("set_id", "")) == String(cd.get("set_id", ""))
			# 同卡号印刷天然同组（源数据里 showcase 版数值偶有采集差异）；
			# 跨卡号才强制数值签名一致；跨系列用不含系列的签名比对。
			var same_stat := DeckStore._print_stat(od) == DeckStore._print_stat(cd) \
					if same_set else DeckStore._card_stat(od) == DeckStore._card_stat(cd)
			var same_nm := String(od.get("name", "")) == String(cd.get("name", ""))
			var same_dom := str(od.get("domains", [])) == str(cd.get("domains", []))
			var same_key := DeckStore.print_group_key(bundle, other) \
					== DeckStore.print_group_key(bundle, cid)
			if not (same_nm and same_dom and same_key \
					and (not diff_base or same_stat)):
				cross += 1
				if fails.size() < 10:
					fails.append("串卡 %s -> %s" % [cid, other])
				continue
			if diff_base:
				cross_pairs += 1
				var od_over := int(od.get("collector_number", 0)) \
						> int(max_by_set.get(String(od.get("set_id", "")), 0))
				if not (od_over or cd_over):
					cross += 1
					if fails.size() < 10:
						fails.append("非超编却跨卡号 %s -> %s" % [cid, other])
			if not same_set:
				cross_set_pairs += 1
	check(cross == 0, "异画变体跨卡 / 跨领域 / 非超编跨号 %d 处" % cross)
	check(with_alt >= 450, "应有大量卡带异画（实际 %d）" % with_alt)
	check(cross_pairs >= 100, "超编异画应被纳入印刷组（跨号变体 %d 对）" % cross_pairs)
	check(cross_set_pairs >= 60, "跨系列重印应被纳入印刷组（%d 对）" % cross_set_pairs)

	# 3)+6) 具体回归：完整卡名一致才算异画，同名异色 / 副标题不同都不得并组
	var cases := {
		"ogn-076a-298": ["ogn-076-298"],                    # 翠意亚索（2 态）
		"sfd-227-221": ["ogn-119-298", "ogn-119a-298", "sfd-227s-221"],  # 灵光阿狸（跨系列 4 态）
		"sfd-235-221": ["ogn-205-298", "ogn-205a-298", "sfd-235s-221"],  # 混沌亚索（跨系列 4 态）
		"sfd-227-star-221": [],                              # 副标题不同 → 独立卡
		"ogn-066a-298": [],                                  # 副标题不同 → 独立卡
	}
	for cid in cases.keys():
		var key := String(cid)
		var want: Array = (cases[key] as Array).duplicate()
		want.sort()
		var got := DeckStore.alt_variants(bundle, key)
		check(str(got) == str(want),
			"%s 的异画应 %s，实际 %s" % [key, str(want), str(got)])
	check(not DeckStore.alt_variants(bundle, "sfd-227-221").has("ogn-066-298"),
		"灵光阿狸不得切到翠意阿狸")
	check(not DeckStore.alt_variants(bundle, "sfd-235-221").has("ogn-076a-298"),
		"混沌亚索不得切到翠意亚索")
	check(DeckStore.print_group_key(bundle, "ogn-076-298")
			!= DeckStore.print_group_key(bundle, "ogn-205-298"),
		"同名不同领域的两张亚索不得同组")
	check(DeckStore.print_group_key(bundle, "ven-175-166")
			!= DeckStore.print_group_key(bundle, "ven-068-166"),
		"效果不同的 VEN-175 杰斯不得并入 VEN-068 印刷组")

	# 4) 同系列超编：纳什男爵 UNL-238/219 编号不同但同一张卡
	var baron := ["unl-147-219", "unl-147a-219", "unl-238-219"]
	var expect: Array = baron.duplicate()
	expect.sort()
	for b in baron:
		var bid := String(b)
		check(str(DeckStore.print_group(bundle, bid)) == str(expect),
			"%s 的印刷组应含 3 张（含超编 UNL-238），实际 %s"
				% [bid, str(DeckStore.print_group(bundle, bid))])
		check(DeckStore.print_group_key(bundle, bid) == "UNL-147",
			"%s 的印刷组键应为 UNL-147，实际 %s"
				% [bid, DeckStore.print_group_key(bundle, bid)])
	check(DeckStore.alt_variants(bundle, "unl-238-219").size() == 2,
		"超编纳什男爵应能切到另外两个印刷")
	check(int((by_id["unl-238-219"] as Dictionary).get("collector_number", 0))
			> int(max_by_set.get("UNL", 0)),
		"UNL-238 必须确为超编号（>219）")

	# 4) 跨系列重印
	check(DeckStore.print_group_key(bundle, "sfd-227-221") == "OGN-119",
		"SFD-227 阿狸应挂到跨系列母卡 OGN-119")
	check(DeckStore.print_group(bundle, "ven-175-166").has("sfd-084-221"),
		"VEN-175 杰斯应能切到 SFD-084 母卡")
	check(DeckStore.print_group_key(bundle, "sfd-227-221")
			!= DeckStore.print_group_key(bundle, "ogn-066-298"),
		"跨系列合并不得把不同颜色的同名卡并组")

	# 5) 副标题不同 = 不同卡牌：完整卡名必须一致才算异画
	for t in ["sfd-227-star-221", "sfd-235-star-221", "ogn-066a-298",
			"sfd-224-star-221"]:
		var tid := String(t)
		var tcd: Dictionary = by_id.get(tid, {})
		check(DeckStore.full_card_name(tcd).find("，") > 0,
			"%s 应确实是带副标题的异画卡名（完整卡名：%s）" % [tid, DeckStore.full_card_name(tcd)])
		check(DeckStore.alt_variants(bundle, tid).is_empty(),
			"副标题不同的卡应独立成组，不得与同名主卡并组：%s" % tid)
		check(String(DeckStore.print_group_key(bundle, tid)).find("|") > 0,
			"副标题卡的组键必须带完整卡名：%s" % tid)
	check(DeckStore.print_group_key(bundle, "sfd-227-star-221")
			!= DeckStore.print_group_key(bundle, "sfd-227-221"),
		"「阿狸，天真绮梦」与「阿狸」必须分成两行")
	check(DeckStore.print_group_key(bundle, "ogn-066a-298")
			!= DeckStore.print_group_key(bundle, "ogn-066-298"),
		"「阿狸，嫣然狐媚」与「阿狸」必须分成两行")
	check(DeckStore.print_group(bundle, "ogn-076a-298").size() == 2,
		"主标题与副标题都一致的印刷才互为异画")

	# 7) 循环闭合：沿组顺序走一整圈回到原印刷，且组内每个 id 的组完全一致
	var loop_bad := 0
	for c in all:
		var cid2 := String((c as Dictionary).get("id", ""))
		var group := DeckStore.print_group(bundle, cid2)
		if group.size() < 2:
			continue
		var cur := cid2
		for step in range(group.size()):
			var g := DeckStore.print_group(bundle, cur)
			var i := g.find(cur)
			cur = String(g[(i + 1) % g.size()])
		if cur != cid2:
			loop_bad += 1
		for other in group:
			if str(DeckStore.print_group(bundle, String(other))) != str(group):
				loop_bad += 1
	check(loop_bad == 0, "异画循环无法回到原印刷 / 组内不一致 %d 处" % loop_bad)

	# 8) 详情页分组键
	check(DeckStore.print_group_key(bundle, "sfd-227-221")
			== DeckStore.print_group_key(bundle, "ogn-119-298"),
		"跨系列异画应归为一行")
	check(DeckStore.print_group_key(bundle, "sfd-227-221")
			!= DeckStore.print_group_key(bundle, "ogn-066-298"),
		"同名不同颜色的卡应分成两行")
	check(DeckStore.print_group_key(bundle, "unl-238-219")
			== DeckStore.print_group_key(bundle, "unl-147-219"),
		"超编异画应与母卡归为一行")

	printerr("[alt-variants] 有异画的卡=%d 跨号变体=%d 跨系列变体=%d 通过=%d 失败=%d"
		% [with_alt, cross_pairs, cross_set_pairs, passc, fails.size()])
	if fails.is_empty():
		quit(0)
	else:
		for x in fails:
			printerr("  ALT-VARIANTS FAIL: " + String(x))
		quit(1)
