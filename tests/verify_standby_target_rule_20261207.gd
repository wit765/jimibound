extends "res://tests/EffectTestBase.gd"
## 回归：翻开 [待命] 时的目标规则（2026-12-07 维护者反馈）
##  1) 「走开」这类指向型 [待命] 法术，翻牌时就定目标并写进战报 / 链项，
##     对手在反应窗里能看到它指了谁（不再等到结算才默默生效）。
##  2) 811.1.d.2：从正面朝下打出的法术只能选「原待命战场」上的目标；
##     其他战场的单位不能被选中（控潮者等「必须在其他位置」的技能不走这条）。
##  3) AI 把效果指向玩家单位时，fx_journal 里留一条 foe_target 事件供弹窗呈现。
## 运行：Godot --headless --path . --script res://tests/verify_standby_target_rule_20261207.gd
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

const WALK_AWAY := "unl-042-219"   # 走开 [待命][迅捷] 眩晕一名单位



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261207)
	s.phase = "MAIN"; s.side = 0; s.winner = -1; s.mode = "AI"
	s.ui_reactions = true
	s.domain_identity = ["calm", "mind", "body", "chaos", "order", "fury"]
	s.legend = {"id": "t", "name": "t", "description": ""}; s.legend_effect = ""
	s.turn = 3
	return s


func add_unit(s: Variant, cid: String, side: int, bf: int,
		col: int = -1) -> Dictionary:
	# bf0 = 左半场（col < RIFT），bf1 = 右半场（col > RIFT）；基地用 DEPLOY 列。
	var c_use := col
	if c_use < 0:
		c_use = 0 if bf == 0 else (4 if bf == 1 else s.DEPLOY[side])
	var u := {"uid": s.uid_seq, "cid": cid, "side": side, "col": c_use,
		"row": s.BF_ROW if bf >= 0 else s.BASE_ROW[side],
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards[cid]}
	s.uid_seq += 1
	s.units.append(u)
	return u


func place_standby(s: Variant, side: int, cid: String, bf: int) -> void:
	(s.ambush[side] as Array).append(cid)
	(s.ambush_turn[side] as Array).append(-1)
	(s.ambush_loc[side] as Array).append("bf%d" % bf)
	(s.ambush_paid[side] as Array).append({"kind": "power"})


func open_response_window(s: Variant, side: int) -> void:
	s.duel_active = true
	s.focus_side = side
	s.priority_side = side


func log_text(s: Variant) -> String:
	var out := ""
	for l in s.battle_log:
		out += String((l as Dictionary).get("m", "")) + "\n"
	return out


func foe_target_events(s: Variant) -> Array:
	var out: Array = []
	for e in (s.fx_journal as Array):
		if String((e as Dictionary).get("kind", "")) == "foe_target":
			out.append(e)
	return out


func run() -> void:
	# ---------- T1 原待命战场上有目标：翻牌时预选、战报写明、指向该处 ----------
	var s: Variant = mk()
	var legal: Dictionary = add_unit(s, "ogn-001-298", 0, 0)
	var other_bf: Dictionary = add_unit(s, "ogn-001-298", 0, 1)
	place_standby(s, 1, WALK_AWAY, 0)
	open_response_window(s, 1)
	check(s.ambush_flip(1, 0, 0), "AI 应能在响应窗里翻开「走开」")
	var txt := log_text(s)
	check(txt.find("目标「") >= 0, "翻牌战报必须写明目标（实际：%s）" % txt)
	check(txt.find(String(s.card_name("ogn-001-298"))) >= 0,
		"翻牌战报应写出目标单位名")
	var chain_tgt := -1
	for it in s.spell_chain:
		chain_tgt = maxi(chain_tgt, int((it as Dictionary).get("target_uid", -1)))
	check(chain_tgt == int(legal["uid"]),
		"链项应记录原待命战场上的目标 uid=%d（实际 %d）" % [
			int(legal["uid"]), chain_tgt])
	s._resolve_all_chain_now()
	check(bool(legal.get("stunned", false)), "原待命战场上的目标应被眩晕")
	check(not bool(other_bf.get("stunned", false)),
		"其他战场的单位不应被「走开」选中（811.1.d.2）")
	var fxs: Array = foe_target_events(s)
	check(not fxs.is_empty(), "AI 指向玩家单位时应压入 foe_target 呈现事件")
	if not fxs.is_empty():
		check(int((fxs[0] as Dictionary).get("tuid", -1)) == int(legal["uid"]),
			"foe_target 事件应记录真实目标 uid")

	# ---------- T2 原待命战场没有目标：不能跨战场指人，效果落空 ----------
	var s2: Variant = mk()
	var far: Dictionary = add_unit(s2, "ogn-001-298", 0, 1)
	place_standby(s2, 1, WALK_AWAY, 0)
	open_response_window(s2, 1)
	check(s2.ambush_flip(1, 0, 0), "AI 仍可翻开「走开」（翻牌本身合法）")
	var chain_tgt2 := -1
	for it in s2.spell_chain:
		chain_tgt2 = maxi(chain_tgt2, int((it as Dictionary).get("target_uid", -1)))
	check(chain_tgt2 == -1,
		"原待命战场没有合法目标时不应预选其他战场的单位（实际 uid=%d）" % chain_tgt2)
	s2._resolve_all_chain_now()
	check(not bool(far.get("stunned", false)),
		"跨战场的单位不能被「走开」眩晕")
	check(foe_target_events(s2).is_empty(),
		"没有生效的指向时不应弹出 foe_target")

	# ---------- T3 人类侧手动指定：only_bf 同样拦截跨战场目标 ----------
	var s3: Variant = mk()
	var near_u: Dictionary = add_unit(s3, "ogn-001-298", 0, 0)
	var far_u: Dictionary = add_unit(s3, "ogn-001-298", 0, 1)
	s3.pending_target = {"side": 0, "kind": "stun_s", "src_uid": -1,
		"cid": WALK_AWAY, "spell": true, "scope": "any", "only_bf": 0}
	check(not s3.resolve_target(0, int(far_u["uid"])),
		"only_bf 应拒绝其他战场的单位")
	check(s3.pending_target.has("only_bf"),
		"被拒绝后待决应保留，玩家仍可改选合法目标")
	check(s3.resolve_target(0, int(near_u["uid"])),
		"原待命战场上的单位应可正常选为目标")
	check(bool(near_u.get("stunned", false)), "合法目标应被眩晕")

	# ---------- T4 翻出的 [待命] 单位的 on-play 目标也受原待命战场限制 ----------
	# 爆裂球果仙灵：打出时让一名单位 [S]-2。翻出时只能选它落地战场上的单位。
	var s4: Variant = mk()
	var far4: Dictionary = add_unit(s4, "ogn-001-298", 0, 1)
	place_standby(s4, 1, "ogn-097-298", 0)
	open_response_window(s4, 1)
	check(s4.ambush_flip(1, 0, 0), "AI 应能翻开「爆裂球果仙灵」")
	s4._resolve_all_chain_now()
	check(int(far4.get("buff_s", 0)) == 0,
		"翻出的单位其 on-play 不能把 -2 指到其他战场（811.1.d.3）")

	print("STANDBY_TARGET pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL ", f)
	quit(1 if fails.size() > 0 else 0)