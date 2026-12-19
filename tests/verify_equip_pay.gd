extends "res://tests/EffectTestBase.gd"
## 回归：放逐之锋的 [装配] 特殊费用选「支付 [A]」后，人类可以手动选回收哪几枚符文。
##   godot --headless --path . --script res://tests/verify_equip_pay.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")



func set_might(sim: Variant, u: Dictionary, target: int) -> void:
	u["buff_s"] = 0
	var base: int = int(sim._eff_might(u))
	u["buff_s"] = target - base


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = true
	s.manual_pay_ui = true
	s.domain_identity = ["fury", "calm", "mind", "body", "chaos", "order"]
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	return s


func add_unit(sim: Variant, cid: String, side: int, bf: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim.RIFT if bf == 2 else sim._first_bf_col(bf),
		"row": sim.BF_ROW,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func run() -> void:
	var cid := "rad-150-167"   # 放逐之锋：装配 [C]，或让一名友方休眠
	var s: Variant = mk()
	if not s.cards.has(cid):
		print("EQUIP_PAY SKIP: %s 不在卡池" % cid)
		quit(0)
		return
	var host := add_unit(s, "ogn-003-298", 0, 1)
	var gear: Dictionary = {"uid": s.uid_seq, "cid": cid, "side": 0,
		"host_uid": -1, "card": s.cards[cid]}
	s.uid_seq += 1
	s.gear[0].append(gear)
	var pd: String = String(s.domain_key_of(s.cards[cid]))
	var pd_list: Array = s.domain_key_list(pd)
	var field: Array = []
	for d in ["body", "mind", "calm", "order"]:
		field.append({"domain": d, "exhausted": false})
	var pick_idx := -1
	for i in range(field.size()):
		if pd_list.has(String(field[i]["domain"])) and pick_idx < 0:
			pick_idx = i
	if pick_idx < 0:
		field.append({"domain": pd_list[0] if not pd_list.is_empty() else "body",
			"exhausted": false})
		pick_idx = field.size() - 1
	s.ps[0]["rune_field"] = field
	var field_n0 := field.size()
	s.recompute_control()
	s.sync_rune_counters(0)

	check(bool(s.begin_equip(int(gear["uid"]), 0)), "1a 应弹出装配费用选择")
	check(String(s.pending_target.get("kind", "")) == "choice",
		"1b 放逐之锋应弹「支付 / 休眠友方」二选一")
	s.resolve_target_index(0, 0)   # 选「支付」
	check(String(s.pending_target.get("kind", "")) == "equip_pay",
		"1c 手动支付开启时应挂起 equip_pay（实际 %s）"
		% String(s.pending_target.get("kind", "")))
	check(int(s.ps[0]["rune_field"].size()) == field_n0,
		"1d 挂起时不应提前扣符文")

	# 玩家点选一枚对应色符文回收
	s.set_manual_recycle(0, [pick_idx], "__ability__")
	s.resolve_equip_pay(0)
	check(String(s.pending_target.get("kind", "")) == "equip",
		"2a 支付后应进入选宿主（实际 %s）"
		% String(s.pending_target.get("kind", "")))
	# 选宿主（options 是友方 uid，按候选下标结算）。真实 UI 会开装配链；
	# 测试关掉交互让它同步贴附，便于断言。
	s.ui_reactions = false
	s.resolve_target_index(0, 0)
	check(int(gear.get("host_uid", -1)) == int(host["uid"]),
		"2b 装备应贴附到选中的宿主")
	check(int(s.ps[0]["rune_field"].size()) == field_n0 - 1,
		"2c 应按玩家选择回收 1 枚符文（%d → %d）" % [
			field_n0, int(s.ps[0]["rune_field"].size())])

	# ---------- 3. 破败王者之刃：人类选择摧毁哪名友方 ----------
	var bcid := "sfd-178-221"
	if s.cards.has(bcid):
		var s3: Variant = mk()
		var a3 := add_unit(s3, "ogn-003-298", 0, 1)
		var b3 := add_unit(s3, "ogn-039-298", 0, 0)
		var bg: Dictionary = {"uid": s3.uid_seq, "cid": bcid, "side": 0,
			"host_uid": -1, "card": s3.cards[bcid]}
		s3.uid_seq += 1
		s3.gear[0].append(bg)
		s3.recompute_control()
		s3.sync_rune_counters(0)
		check(bool(s3.begin_equip(int(bg["uid"]), 0)), "3a 破败应弹出摧毁友方选择")
		check(String(s3.pending_target.get("kind", "")) == "choice",
			"3b 应挂 choice 待决")
		check((s3.pending_target.get("options", []) as Array).size() == 2,
			"3c 应列出两名友方（实际 %d）"
			% (s3.pending_target.get("options", []) as Array).size())
		s3.resolve_target_index(0, 0)   # 选第一名人选
		check(not s3.units.has(a3) and s3.units.has(b3),
			"3d 应按玩家选择摧毁第一名友方")
		check(String(s3.pending_target.get("kind", "")) == "equip",
			"3e 摧毁后应进入选宿主")
		s3.ui_reactions = false
		s3.resolve_target_index(0, 0)
		check(int(bg.get("host_uid", -1)) == int(b3["uid"]),
			"3f 装备应贴附到剩余宿主")

	# ---------- 4. 海克斯护手：动态补差法力也可手动横置 ----------
	var hcid := "unl-188-219"
	if s.cards.has(hcid):
		var s4: Variant = mk()
		s4.manual_mana_ui = true
		var h_host := add_unit(s4, "ogn-003-298", 0, 1)
		var h_big := add_unit(s4, "ogn-039-298", 0, 0)
		set_might(s4, h_host, 2)
		set_might(s4, h_big, 4)
		var hg: Dictionary = {"uid": s4.uid_seq, "cid": hcid, "side": 0,
			"host_uid": -1, "card": s4.cards[hcid]}
		s4.uid_seq += 1
		s4.gear[0].append(hg)
		s4.ps[0]["rune_field"] = [
			{"domain": "fury", "exhausted": false},
			{"domain": "fury", "exhausted": false},
			{"domain": "calm", "exhausted": false},
		]
		s4.recompute_control()
		s4.sync_rune_counters(0)
		check(bool(s4.begin_equip(int(hg["uid"]), 0)), "4a 护手应进入选宿主")
		check(String(s4.pending_target.get("kind", "")) == "equip",
			"4b 应进入 equip 待决")
		s4.resolve_target_index(0, 0)   # 选 2[S] 的宿主，补差 2（会先开装配链）
		# 推进装配链到动态补差挂起。
		for _i in range(8):
			if String(s4.pending_target.get("kind", "")) == "equip_dynamic_pay":
				break
			if not s4.pending_counter.is_empty():
				s4.decline_counter(int(s4.pending_counter.get("actor", s4.priority_side)))
			elif not s4.spell_chain.is_empty():
				s4._resolve_all_chain_now()
			else:
				break
		check(String(s4.pending_target.get("kind", "")) == "equip_dynamic_pay",
			"4c 动态补差应挂起手动支付（实际 %s）"
			% String(s4.pending_target.get("kind", "")))
		check(int(s4.pending_target.get("gap", -1)) == 2,
			"4d 补差应为 2（实际 %d）" % int(s4.pending_target.get("gap", -1)))
		s4.set_manual_tap(0, [0, 1], "__ability__")
		s4.resolve_equip_dynamic_pay(0)
		check(int(hg.get("host_uid", -1)) == int(h_host["uid"]),
			"4e 补付后应贴附到所选宿主")
		var rf4: Array = s4.ps[0]["rune_field"]
		var tapped := 0
		for r in rf4:
			if bool(r["exhausted"]):
				tapped += 1
		check(tapped == 2, "4f 应按玩家选择横置 2 枚符文（实际 %d）" % tapped)

	print("EQUIP_PAY pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)