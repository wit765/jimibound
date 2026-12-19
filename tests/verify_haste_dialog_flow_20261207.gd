extends "res://tests/EffectTestBase.gd"
## 回归：[急速] 单位从手牌打出时，必须先弹「是否支付额外费用」确认窗
## （2026-12-07 维护者反馈：千尾没弹窗就直接活跃进场）。
##
## 覆盖标准点击路径：点手牌 → 点基地落点 → 应进入 haste_pending，
## 且「不支付」进场休眠、「支付」进场活跃。
##
## 运行：Godot --headless --path . --script res://tests/verify_haste_dialog_flow_20261207.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const AppState := preload("res://scripts/AppState.gd")

const HASTE_CID := "ogn-116-298"   # 千尾监视者 [急速] 7 费 1 灵光符能

var inst: Control


func _ready_side(hand: Array) -> void:
	inst.sim.mulligan_done = [true, true]
	inst.sim.phase = "MAIN"
	inst.sim.side = 0
	inst.sim.priority_side = 0
	inst.sim.winner = -1
	inst.sim.pending_target = {}
	inst.sim.pending_counter = {}
	inst.sim.spell_chain = []
	inst.sim.units.clear()
	inst.sim.ps[0]["hand"] = hand.duplicate()
	inst.sim.ps[1]["hand"] = []
	var rf: Array = []
	for i in range(12):
		rf.append({"domain": "mind", "exhausted": false})
	inst.sim.ps[0]["rune_field"] = rf
	inst.sim.ps[0]["energy_pool"] = 0
	inst.sim.ps[0]["power_pool"] = 0
	for ov in [inst.scrim, inst.mulligan_panel, inst.info_overlay, inst.pick_panel,
			inst.discard_panel, inst.haste_panel, inst.blade_panel,
			inst.manual_pay_panel, inst.target_picker_panel]:
		if ov != null:
			ov.visible = false
	inst.haste_pending = {}
	inst.manual_pay_pending.clear()
	inst.selected_hand = -1
	inst.reach.clear()
	inst.render()


func _end_turn_cleanup() -> void:
	inst.sim.ps[0]["hand"] = []
	inst.haste_pending = {}
	inst.selected_hand = -1
	inst.reach.clear()
	inst.render()


func run() -> void:
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "wild"
	AppState.mode = "AI"
	AppState.use_custom = true
	AppState.deck = []
	for _i in range(39):
		AppState.deck.append(HASTE_CID)
	AppState.runes = []
	for _ri in range(12):
		AppState.runes.append({"id": "ogn-012-298", "name": "灵光符文",
			"domain": "mind", "label": "灵光"})
	AppState.legend_id = ""
	inst = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	for i in range(5):
		await process_frame
	# BattleScreen._ready 会从设置载入手动回费；测试里固定成自动，避免多开一层支付窗。
	AppState.manual_power_pay = false
	AppState.manual_mana_pay = false
	inst.manual_pay_pending.clear()
	# 该卡在数据里曾被标 legal=false（卡池分档用），测试里放开以免被「不可打出」拦住。
	if inst.sim.cards.has(HASTE_CID):
		inst.sim.cards[HASTE_CID]["legal"] = true

	# ---------- 1. 点击路径：选牌 → 点基地，应弹急速确认 ----------
	_ready_side([HASTE_CID])
	inst._on_hand(0)
	await process_frame
	check(inst.selected_hand == 0, "点手牌后应进入放置态（selected_hand=0）")
	inst._on_cell(0, 5)   # 己方基地部署行
	await process_frame
	check(inst.haste_panel != null and inst.haste_panel.visible,
		"打出带 [急速] 的单位时应弹出急速确认窗")
	check(not inst.haste_pending.is_empty(),
		"急速确认窗打开时应挂起 haste_pending")
	check(String(inst.haste_pending.get("cid", "")) == HASTE_CID,
		"haste_pending 记录的是这张 [急速] 单位")
	check((inst.sim.ps[0]["hand"] as Array).has(HASTE_CID),
		"确认前这张牌还不能离手")

	# ---------- 2. 不支付 → 进场休眠 ----------
	await create_timer(0.25).timeout   # 面板防误触 180ms
	inst._haste_choice(false)
	await process_frame
	check(inst.haste_panel != null and not inst.haste_panel.visible,
		"选择后急速窗应关闭")
	var u0: Dictionary = inst.sim.unit_by_id(int(inst.sim.uid_seq) - 1)
	check(not u0.is_empty() and bool(u0.get("exhausted", false)),
		"不支付 [急速] 应休眠进场")

	# ---------- 3. 支付 → 活跃进场 ----------
	_end_turn_cleanup()
	_ready_side([HASTE_CID])
	inst._on_hand(0)
	await process_frame
	inst._on_cell(0, 5)
	await process_frame
	check(inst.haste_panel.visible, "第二次打出同样要先弹急速确认窗")
	await create_timer(0.25).timeout   # 面板防误触 180ms
	inst._haste_choice(true)
	await process_frame
	var u1: Dictionary = inst.sim.unit_by_id(int(inst.sim.uid_seq) - 1)
	check(not u1.is_empty() and not bool(u1.get("exhausted", true)),
		"支付 [急速] 应以活跃状态进场")

	print("HASTE_DIALOG pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL ", f)
	quit(1 if fails.size() > 0 else 0)