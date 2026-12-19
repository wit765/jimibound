extends SceneTree
## FAQ 44 时空裂隙 / 龙栖峰：
##   · 「打回同一位置」与「龙栖峰 [A][A] 授权落点」冲突时，由拥有者二选一、忽略其余；
##   · 远古巨龙（Dragon）可选基地或龙栖峰；选龙栖峰支付 [A][A]；
##   · 付不起 [A][A] 时不提供龙栖峰落点；
##   · 原位置非法（落岩之径）→ 保持放逐。
## godot --headless --path . --script res://tests/verify_temporal_roost.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const RIFT := "ven-066-166"
const DRAGON := "unl-118-219"

var passc: int = 0
var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261209)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = true
	s.units.clear()
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	s.banished[0] = []
	s.banished[1] = []
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	(s.gear[0] as Array).clear()
	(s.gear[1] as Array).clear()
	s.control = [s.NO_CTRL, s.NO_CTRL, s.NO_CTRL]
	make_bf(s, 0, "ven-157-166")
	make_bf(s, 1, "ogn-276-298")
	return s


func make_bf(s: Variant, bf: int, id: String) -> void:
	while (s.bf_cards as Array).size() <= bf:
		(s.bf_cards as Array).append({})
	while (s.bf_names as Array).size() <= bf:
		(s.bf_names as Array).append("")
	var nm: String = id
	if id == "ven-157-166":
		nm = "龙栖峰"
	elif id == "sfd-216-221":
		nm = "落岩之径"
	elif s.cards.has(id):
		nm = s.card_name(id)
	s.bf_cards[bf] = {"id": id, "name": nm}
	s.bf_names[bf] = nm


func add_unit(s: Variant, side: int, cid: String, bf: int) -> Dictionary:
	var col: int = int(s._first_deploy_col(side)) if bf < 0 else int(s._first_bf_col(bf))
	var row: int = int(s.DEPLOY[side]) if bf < 0 else int(s.BF_ROW)
	var u: Dictionary = {"uid": s.uid_seq, "cid": cid, "side": side,
		"col": col, "row": row, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": s.cards.get(cid, {}), "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	return u


func give_runes(s: Variant, side: int, n: int) -> void:
	for _i in range(n):
		(s.ps[side]["rune_field"] as Array).append({"domain": "order", "exhausted": false})


func dragon_on_board(s: Variant) -> Dictionary:
	for u in s.units:
		var d: Dictionary = u
		if int(d["side"]) == 1 and String(d["cid"]) == DRAGON:
			return d
	return {}


func start_replay(s: Variant, t: Dictionary) -> void:
	s._do_target(0, "banish_replay", -1, int(t["uid"]), {"src_cid": RIFT, "spell": true})


func land_index(acts: Array, roost: bool) -> int:
	for i in range(acts.size()):
		if bool((acts[i] as Dictionary).get("roost", false)) == roost:
			return i
	return -1


func run() -> void:
	# ---------- 1. 冲突落点：基地原位置 + 龙栖峰，人类二选一 ----------
	var s1: Variant = mk()
	var d1 := add_unit(s1, 1, DRAGON, -1)
	give_runes(s1, 1, 2)
	start_replay(s1, d1)
	check(not s1.pending_target.is_empty(), "1a 两个强制落点冲突时应挂起选择")
	check(int(s1.pending_target.get("side", -1)) == 1, "1b 落点选择应由拥有者（side 1）决定")
	check(String(s1.pending_target.get("kind", "")) == "choice", "1c 落点选择为通用 choice")
	var acts1: Array = s1.pending_target.get("option_actions", [])
	check(acts1.size() == 2, "1d 应恰好有 2 个落点（实际 %d）" % acts1.size())
	var base_i := land_index(acts1, false)
	var roost_i := land_index(acts1, true)
	check(base_i >= 0, "1e 应包含原位置（基地）")
	check(roost_i >= 0, "1f 应包含龙栖峰 [A][A] 落点")
	if roost_i >= 0:
		var roost_lbl := String((s1.pending_target.get("options", []) as Array)[roost_i])
		check(roost_lbl.contains("龙栖峰"), "1g 龙栖峰选项应标明（实际 %s）" % roost_lbl)
	# 选择基地：不付 [A][A]。
	s1.resolve_target_index(1, base_i)
	var u1 := dragon_on_board(s1)
	check(not u1.is_empty(), "1h 选择基地后应重新进场")
	if not u1.is_empty():
		check(s1.bf_of(int(u1["col"]), int(u1["row"])) == -1, "1i 应落在基地")
	check((s1.ps[1]["rune_field"] as Array).size() == 2, "1j 基地落点不应支付 [A][A]")
	check(not (s1.banished[1] as Array).has(DRAGON), "1k 成功打回后应离开放逐区")

	# ---------- 2. 选择龙栖峰：支付 [A][A] ----------
	var s2: Variant = mk()
	var d2 := add_unit(s2, 1, DRAGON, -1)
	give_runes(s2, 1, 2)
	start_replay(s2, d2)
	var acts2: Array = s2.pending_target.get("option_actions", [])
	var ri2 := land_index(acts2, true)
	check(ri2 >= 0, "2a 付得起时应提供龙栖峰落点")
	s2.resolve_target_index(1, ri2)
	var u2 := dragon_on_board(s2)
	check(not u2.is_empty(), "2b 选择龙栖峰后应重新进场")
	if not u2.is_empty():
		check(s2.bf_of(int(u2["col"]), int(u2["row"])) == 0,
			"2c 应落在龙栖峰（bf 0）")
	check((s2.ps[1]["rune_field"] as Array).size() == 0, "2d 应支付 [A][A]（2 枚符文被回收）")
	check(not (s2.banished[1] as Array).has(DRAGON), "2e 成功打回后应离开放逐区")

	# ---------- 3. 付不起 [A][A]：不提供龙栖峰落点，留在原位置 ----------
	var s3: Variant = mk()
	var d3 := add_unit(s3, 1, DRAGON, -1)
	give_runes(s3, 1, 1)
	start_replay(s3, d3)
	check(s3.pending_target.is_empty(), "3a 只有基地可选时无需挂起选择")
	var u3 := dragon_on_board(s3)
	check(not u3.is_empty(), "3b 付不起龙栖峰时仍应按原位置打回")
	if not u3.is_empty():
		check(s3.bf_of(int(u3["col"]), int(u3["row"])) == -1, "3c 应落在基地")
	check((s3.ps[1]["rune_field"] as Array).size() == 1, "3d 不应扣掉 [A][A]")

	# ---------- 4. 原位置非法（落岩之径）→ 保持放逐 ----------
	var s4: Variant = mk()
	make_bf(s4, 0, "sfd-216-221")
	var d4 := add_unit(s4, 1, DRAGON, 0)
	give_runes(s4, 1, 2)
	start_replay(s4, d4)
	check(s4.pending_target.is_empty(), "4a 非法落点不应弹选择")
	check(dragon_on_board(s4).is_empty(), "4b 单位不应被重新打出")
	check((s4.banished[1] as Array).has(DRAGON), "4c 单位应留在放逐区")

	# ---------- 5. FAQ 48：恶意收购后在旧控制者基地 → 非法落点，保持放逐 ----------
	var s5: Variant = mk()
	var d5 := add_unit(s5, 1, DRAGON, -1)
	# 模拟恶意收购：当前控制者变为 side 0，但显示位置仍是 side 1 的基地行。
	d5["side"] = 0
	d5["temp_owner"] = 1
	check(s5._base_row_owner(int(d5["row"])) == 1,
		"5a 前置：单位仍在旧控制者基地行（实际 %d）" % int(d5["row"]))
	# 不给符能 → 龙栖峰落点也不可用；除非法旧基地外没有合法落点。
	start_replay(s5, d5)
	check(s5.pending_target.is_empty(), "5b 旧控制者基地不是合法落点，不应弹选择")
	check(s5.unit_by_id(int(d5["uid"])).is_empty(), "5c 单位不应被重新打出")
	check((s5.banished[0] as Array).has(DRAGON), "5d 单位应留在当前控制者的放逐区")
	check(not (s5.banished[1] as Array).has(DRAGON), "5e 不应误放进旧控制者的放逐区")

	# ---------- 6. 同一被夺取单位回到当前控制者基地 → 正常打回 ----------
	var s6: Variant = mk()
	var d6 := add_unit(s6, 1, DRAGON, -1)
	d6["side"] = 0
	d6["temp_owner"] = 1
	s6.place_unit(d6, s6.LOC_BASE)   # 当前控制者 side 0 的基地（HOME_ROWS[0]）
	check(s6._base_row_owner(int(d6["row"])) == 0,
		"6a 前置：单位位于当前控制者基地行（实际 %d）" % int(d6["row"]))
	start_replay(s6, d6)
	check(s6.pending_target.is_empty(), "6b 当前控制者基地是合法落点，无需弹选择")
	check(s6.unit_by_id(int(d6["uid"])).is_empty(), "6c 旧实例应已放逐/替换")
	var u6: Dictionary = {}
	for u6v in s6.units:
		if int((u6v as Dictionary).get("side", -1)) == 0 \
				and String((u6v as Dictionary).get("cid", "")) == DRAGON:
			u6 = u6v
			break
	check(not u6.is_empty(), "6d 应生成新实例并打回")
	if not u6.is_empty():
		check(s6.bf_of(int(u6["col"]), int(u6["row"])) == -1, "6e 应落在基地")
		check(int(u6["side"]) == 0, "6f 新实例归当前控制者")
	check(not (s6.banished[0] as Array).has(DRAGON), "6g 成功打回后应离开放逐区")

	print("TEMPORAL_ROOST pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)


func _init() -> void:
	run()