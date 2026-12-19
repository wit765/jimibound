extends "res://tests/EffectTestBase.gd"
## 回归：奥恩 [百炼] 打出时自动装配一件武装（2026-11-25 维护者反馈 AI 不会用）
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	s.phase = "MAIN"; s.side = 0; s.winner = -1; s.mode = "hotseat"
	s.ui_reactions = false
	s.domain_identity = ["fury","calm","mind","body","chaos","order"]
	s.legend = {"id":"t","name":"t","description":""}; s.legend_effect = ""
	return s

func add_unit(s: Variant, cid: String, side: int, bf: int, col: int = 0) -> Dictionary:
	var u := {"uid": s.uid_seq, "cid": cid, "side": side, "col": col,
		"row": s.BF_ROW if bf >= 0 else s.BASE_ROW[side],
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards[cid], "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	return u

func add_gear(s: Variant, cid: String, side: int) -> Dictionary:
	var g := {"uid": s.gear_uid_seq, "cid": cid, "side": side, "host_uid": -1,
		"empowered": 0, "exhausted": false, "card": s.cards[cid]}
	s.gear_uid_seq += 1
	(s.gear[side] as Array).append(g)
	return g

func run() -> void:
	for cid in ["sfd-085-221", "sfd-085a-221"]:
		var s: Variant = mk()
		var g: Dictionary = add_gear(s, "sfd-022-221", 0)   # 长剑（灵便+可装配）
		var before := int(g["host_uid"])
		# 直接调用 on_play op 路径（等价于打出奥恩结算）
		s._weaponmaster_attach(0, -1)  # uid=-1 不应装配
		check(int(g["host_uid"]) == before, "%s 无宿主不装配" % cid)
		# 造奥恩单位并走 apply_on_play
		var orn: Dictionary = add_unit(s, cid, 0, 0)
		var eff: Dictionary = s.eff_of(cid)
		var ops: Array = eff.get("on_play", [])
		var found := false
		for op in ops:
			if String((op as Dictionary).get("op","")) == "weaponmaster": found = true
		check(found, "%s eff_of 应含 weaponmaster op" % cid)
		s.apply_on_play(0, s.cards[cid], int(orn["uid"]))
		s._resolve_all_chain_now()
		check(int(g["host_uid"]) == int(orn["uid"]),
			"%s 百炼应把长剑装到自身（host=%d uid=%d）" % [cid, int(g["host_uid"]), int(orn["uid"])])
		# 每有一件友方装备 +1[S]：装置后战力应为基础 4 + 1
		check(int(s._eff_might(orn)) == 7, "%s 装长剑后应为 7[S]（4+1+2）（实际 %d）" % [cid, s._eff_might(orn)])
	print("ORN_WM pass=%d fail=%d" % [passc, fails.size()])
	for f in fails: print("FAIL ", f)
	quit(1 if fails.size() > 0 else 0)
