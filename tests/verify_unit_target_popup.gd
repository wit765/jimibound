extends "res://tests/EffectTestBase.gd"
## 「弹窗选择」设置回归：我方新出现的选目标待决 → 目标窗自动弹出，
## 不需要玩家先点一下战场/基地才触发弹窗。
##   · 竞技场新人（单位 on_play 选友方获得 [增益]）
##   · 暴走（法术结算中的 duel_ally：选友方互拼）
## 以及：点「收起」后同一待决不会被 render 反复顶开；设置关掉时不自动弹。
## godot --headless --path . --script res://tests/verify_unit_target_popup.gd

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const NEWBIE := "ogn-136-298"   # 竞技场新人
const RAMPAGE := "ven-083-166"  # 暴走
const ALLY := "ogn-001-298"
const FOE := "ogn-011-298"



func add_unit(sim: Variant, cid: String, side: int, col: int, row: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func prime(battle: Control) -> Variant:
	var sim: Variant = battle.sim
	sim.mode = "hotseat"
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_alt_play = {}
	sim.pending_counter = {}
	sim.pending_spell = {}
	sim.pending_extra_cost = {}
	sim.pending_discard = {}
	sim._pending_spell_cast = {}
	sim.spell_chain.clear()
	sim.units.clear()
	sim.ambush = [[], []]
	sim.ambush_turn = [[], []]
	sim.ambush_loc = [[], []]
	sim.ambush_paid = [[], []]
	var runes: Array = []
	for i in range(8):
		runes.append({"domain": "body", "exhausted": false})
	sim.ps[0]["rune_field"] = runes
	sim.sync_rune_counters(0)
	# 测试传奇没有 body 领域身份：绕过领域校验，专测交互/弹窗。
	for cid in [NEWBIE, RAMPAGE]:
		if sim.cards.has(cid):
			(sim.cards[cid] as Dictionary)["legal"] = true
			(sim.cards[cid] as Dictionary)["play"] = true
	return sim


## 交互模式里单位的 on-play 是触发式技能，先入链再结算：让过反制、推进结算链。
func pump(sim: Variant) -> void:
	var guard := 0
	while guard < 40:
		guard += 1
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
			continue
		if not sim.spell_chain.is_empty():
			sim._chain_tick()
			continue
		break


func count_tiles(list: Node) -> int:
	var total := 0
	for g in list.find_children("*", "GridContainer", true, false):
		total += (g as GridContainer).get_child_count()
	return total


func run() -> void:
	AppState.pool_id = DeckStore.ALL_POOL
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	var timer: Variant = battle.get("ai_timer")
	if timer != null:
		timer.stop()
	battle._skip_mulligan()
	# BattleScreen._ready 会 load_settings() 覆盖静态值，必须在之后设置。
	# 本测试只验证目标弹窗，不走手动回费支付弹窗。
	AppState.manual_power_pay = false
	AppState.manual_mana_pay = false
	AppState.target_picker = true
	var panel: Control = battle.get("target_picker_panel")
	var list: VBoxContainer = battle.get("target_picker_list")

	# ---------- 1) 竞技场新人：单位 on_play 选友方 → 打出后直接弹窗 ----------
	var sim: Variant = prime(battle)
	var a1 := add_unit(sim, ALLY, 0, 0, int(sim.BF_ROW))
	var a2 := add_unit(sim, ALLY, 0, 0, 6)   # 基地
	sim.recompute_control()
	sim.ps[0]["hand"] = [NEWBIE]
	battle._complete_play(0, 0, false)
	await process_frame
	# 单位 on-play 先作为触发式技能入链；让过后结算才挂出选目标。
	pump(sim)
	battle.render()
	check(String(sim.pending_target.get("kind", "")) == "grant_gain_unit",
		"1 竞技场新人应挂起选友方 [增益]（实际 %s）" % String(sim.pending_target.get("kind", "")))
	check(panel != null and panel.visible,
		"2 打出竞技场新人后目标窗应自动弹出（不需要先点战场/基地）")
	check(list != null and count_tiles(list) == 2,
		"3 弹窗应列出全部合法友方（实际 %d）" % (count_tiles(list) if list != null else -1))
	var title: Label = battle.get("target_picker_title")
	check(title != null and title.text.contains("竞技场新人"),
		"4 弹窗标题应写明来源卡（实际：%s）" % (title.text if title != null else ""))

	# 点第一张瓦片 → 增益落地，弹窗关闭
	var first_tile: Node = null
	for g in list.find_children("*", "GridContainer", true, false):
		if (g as GridContainer).get_child_count() > 0:
			first_tile = (g as GridContainer).get_child(0)
			break
	check(first_tile != null, "5 应存在可选目标瓦片")
	battle._pick_target_uid(int(a1["uid"]))
	await process_frame
	check(int(a1.get("gain", 0)) == 1 or int(a2.get("gain", 0)) == 1,
		"6 点瓦片后应给对应友方 [增益]")
	check(sim.pending_target.is_empty() and not panel.visible,
		"7 选完目标后弹窗应关闭且待决清空")

	# ---------- 2) 收起后不被 render 反复顶开 ----------
	sim = prime(battle)
	add_unit(sim, ALLY, 0, 0, int(sim.BF_ROW))
	add_unit(sim, ALLY, 0, 0, 6)
	sim.recompute_control()
	sim.ps[0]["hand"] = [NEWBIE]
	battle._complete_play(0, 0, false)
	await process_frame
	pump(sim)
	battle.render()
	check(panel.visible, "8 第二次打出仍应自动弹窗")
	battle._close_target_picker()
	battle.render()
	await process_frame
	check(not panel.visible, "9 点「收起」后同一待决不应被 render 自动弹回")

	# ---------- 3) 暴走：结算阶段的 duel_ally 同样自动弹窗 ----------
	sim = prime(battle)
	var ally_d := add_unit(sim, ALLY, 0, 0, int(sim.BF_ROW))
	add_unit(sim, FOE, 1, 4, int(sim.BF_ROW))
	sim.recompute_control()
	sim.pending_target = {"side": 0, "kind": "duel_ally", "src_uid": -1,
		"cid": RAMPAGE, "spell": true, "n": 2, "pay_power": 1}
	battle.render()
	await process_frame
	check(panel.visible, "10 暴走 duel_ally 待决出现后应自动弹窗")
	check(list != null and count_tiles(list) == 1,
		"11 暴走第一段只列友方单位（实际 %d）" % (count_tiles(list) if list != null else -1))
	battle._pick_target_uid(int(ally_d["uid"]))
	await process_frame
	check(String(sim.pending_target.get("kind", "")) == "duel_enemy",
		"12 选完友方后应进入第二段选敌方（实际 %s）" % String(sim.pending_target.get("kind", "")))
	check(panel.visible, "13 第二段选目标也应自动弹窗")

	# ---------- 4) 设置关闭：不自动弹窗（保持原「线条指向」） ----------
	AppState.target_picker = false
	sim = prime(battle)
	add_unit(sim, ALLY, 0, 0, int(sim.BF_ROW))
	add_unit(sim, ALLY, 0, 0, 6)
	sim.recompute_control()
	sim.ps[0]["hand"] = [NEWBIE]
	battle._complete_play(0, 0, false)
	await process_frame
	pump(sim)
	battle.render()
	check(not panel.visible, "14 关闭「弹窗选择」后不应自动弹窗")
	battle._cancel_pending_pressed()
	AppState.target_picker = true

	# ---------- 5) options=单位 uid 的挑选（ambush_pull）也走目标弹窗 + 哨兵按钮 ----------
	sim = prime(battle)
	var ae1 := add_unit(sim, FOE, 1, 4, int(sim.BF_ROW))
	var ae2 := add_unit(sim, FOE, 1, 0, 6)
	sim.place_unit(ae2, "base")
	sim.recompute_control()
	sim.pending_target = {"side": 0, "kind": "ambush_pull", "src_uid": -1,
		"cid": NEWBIE, "options": [int(ae1["uid"]), int(ae2["uid"]), -1],
		"to_bf": 0}
	battle.render()
	await process_frame
	check(panel.visible, "15 ambush_pull（options=单位uid）也应自动弹窗")
	check(count_tiles(list) == 2,
		"16 弹窗应列出两个单位候选（实际 %d）" % count_tiles(list))
	var sent_btn: Button = null
	for b in list.find_children("*", "Button", true, false):
		if (b as Button).text == "不移动敌方单位":
			sent_btn = b
			break
	check(sent_btn != null, "17 带 -1 哨兵时应显示「不移动敌方单位」按钮")
	battle._pick_target_option_index(2)
	await process_frame
	check(sim.pending_target.is_empty(), "18 点哨兵应结束待决")
	check(sim.bf_of(int(ae1["col"]), int(ae1["row"])) == 1,
		"19 选「不移动」后敌方单位应留在原战场")
	sim.pending_target = {"side": 0, "kind": "ambush_pull", "src_uid": -1,
		"cid": NEWBIE, "options": [int(ae1["uid"]), int(ae2["uid"]), -1],
		"to_bf": 0}
	battle.render()
	await process_frame
	battle._pick_target_uid(int(ae2["uid"]))
	await process_frame
	check(sim.bf_of(int(ae2["col"]), int(ae2["row"])) == 0,
		"20 点瓦片应把该单位（含基地）拉到目标战场")

	# ---------- 6) 诱人仙灵：真实目标弹窗，列出全部合法敌方（含基地） ----------
	sim = prime(battle)
	var fae := add_unit(sim, "unl-112-219", 0, 0, 6)
	var fe1 := add_unit(sim, FOE, 1, 4, int(sim.BF_ROW))
	var fe2 := add_unit(sim, FOE, 1, 4, 8)
	sim.place_unit(fe2, "base")
	sim.recompute_control()
	check(sim.move_unit(int(fae["uid"]), 0, int(sim.BF_ROW)),
		"21 诱人仙灵应能移动到战场 A")
	await process_frame
	battle.render()
	check(String(sim.pending_target.get("kind", "")) == "pull_enemy_to_bf",
		"22 移动后应挂起拉人待决（实际 %s）" % String(sim.pending_target.get("kind", "")))
	check(panel.visible, "23 拉人待决应自动弹目标窗")
	check(count_tiles(list) == 2,
		"24 弹窗应列出两名合法敌方（战场 + 基地，实际 %d）" % count_tiles(list))
	var ftitle: Label = battle.get("target_picker_title")
	check(ftitle != null and ftitle.text.contains("诱人仙灵"),
		"25 标题应写明诱人仙灵（实际：%s）" % (ftitle.text if ftitle != null else ""))
	battle._pick_target_uid(int(fe2["uid"]))
	await process_frame
	check(sim.bf_of(int(fe2["col"]), int(fe2["row"])) == 0,
		"26 应能把基地里的敌方单位拉到战场 A")

	# ---------- 7) 竞技场新人是唯一友方：没有「另一名友方」→ 不挂待决 ----------
	sim = prime(battle)
	sim.recompute_control()
	sim.ps[0]["hand"] = [NEWBIE]
	battle._complete_play(0, 0, false)
	await process_frame
	pump(sim)
	battle.render()
	check(sim.pending_target.is_empty(),
		"27 没有其他友方单位时不应挂出选目标待决（否则卡在结算中）")
	check(not panel.visible, "28 没有合法目标时不应留下空指向线状态")

	# ---------- 8) 空目标兜底：即便挂出无候选待决，也要弹窗说明 + 取消出口 ----------
	sim = prime(battle)
	var solo := add_unit(sim, ALLY, 0, 0, int(sim.BF_ROW))
	sim.recompute_control()
	sim.pending_target = {"side": 0, "kind": "grant_gain_unit", "cid": NEWBIE,
		"src_uid": int(solo["uid"]), "remaining": 1, "chosen": [], "exclude_self": true}
	battle.render()
	await process_frame
	check(panel.visible, "29 无合法目标时也应弹窗（而不是只留指向线）")
	var ehint: Label = battle.get("target_picker_hint")
	check(ehint != null and ehint.text.contains("没有合法目标"),
		"30 空目标弹窗应说明「没有合法目标」（实际：%s）" % (ehint.text if ehint != null else ""))
	var ecancel: Button = battle.get("target_picker_cancel_btn")
	check(ecancel != null and ecancel.visible, "31 空目标弹窗应保留「取消待决」出口")
	battle._cancel_pending_pressed()
	await process_frame

	print("verify_unit_target_popup PASS=%d FAIL=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(1 if not fails.is_empty() else 0)