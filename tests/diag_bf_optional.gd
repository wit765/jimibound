extends SceneTree
## 可选战场触发（选发）回归：破败修道院 / 星尖峰。
## godot --headless --path . --script res://tests/diag_bf_optional.gd

const SCENE := "res://scenes/Battle.tscn"

var fails: Array = []
var passc: int = 0

func check(c: bool, msg: String) -> void:
	if c:
		passc += 1
	else:
		fails.append(msg)

func _set_bf(sim, idx: int, bid: String) -> void:
	var c: Dictionary = (sim.cards.get(bid, {}) as Dictionary).duplicate(true)
	c["id"] = bid
	sim.bf_cards[idx] = c
	if idx < sim.bf_names.size():
		sim.bf_names[idx] = sim.card_name(bid)

func _init() -> void:
	var AppState = load("res://scripts/AppState.gd")
	AppState.pending_replay = {}
	AppState.pool_id = "ALL"
	AppState.mode = "AI"
	AppState.format = "wild"
	AppState.use_custom = false
	AppState.skip_pregame = true
	var inst: Control = load(SCENE).instantiate()
	root.add_child(inst)
	for i in range(4):
		await process_frame
	if inst.mulligan_panel != null and inst.mulligan_panel.visible:
		inst._skip_mulligan()
	for i in range(3):
		await process_frame
	var sim = inst.sim
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.mulligan_done = [true, true]
	sim.ui_reactions = true
	sim.mode = "AI"
	_set_bf(sim, 0, "rad-166-167")

	# 人类侧：先问「是否发动」
	sim.ps[0]["hand"] = ["ogn-012-298", "ogn-019-298", "unl-002-219"]
	sim.ps[0]["trash"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = [{"domain": "fury"}, {"domain": "fury"}, {"domain": "fury"}]
	sim.pending_target = {}
	print("DBG setup: bf_id0=", sim.bf_id(0), " bf_cards_size=", sim.bf_cards.size(),
		" ui_reactions=", sim.ui_reactions, " mode=", sim.mode, " ai_decides0=",
		sim._ai_decides(0), " bf_names=", sim.bf_names)
	sim._bf_on_conquer(0, 0)
	var pt: Dictionary = sim.pending_target
	check(String(pt.get("kind", "")) == "choice", "破败修道院应弹选发确认（kind=choice），实际 %s" % pt.get("kind", ""))
	check((pt.get("options", []) as Array).size() == 2, "选发应有 发动/不发动 两个选项")
	check((sim.ps[0]["hand"] as Array).size() == 3, "未确认前不应自动弃牌")
	check((sim.ps[0]["rune_field"] as Array).size() == 0, "未确认前不应召符文")

	# 选「不发动」→ 什么都没发生
	sim.resolve_target_index(0, 1)
	check((sim.ps[0]["hand"] as Array).size() == 3, "不发动：手牌不变")
	check((sim.ps[0]["rune_field"] as Array).size() == 0, "不发动：不召符文")
	check((sim.ps[0]["trash"] as Array).is_empty(), "不发动：废牌堆不变")

	# 选「发动」→ 进入弃牌浮层，玩家选第 2 张
	sim.pending_target = {}
	sim._bf_on_conquer(0, 0)
	inst.render()
	check(inst.pick_panel.visible, "选发确认时 pick_panel 应可见")
	sim.resolve_target_index(0, 0)
	inst.render()
	check(inst.discard_panel.visible, "确认发动后弃牌浮层应可见")
	check(not inst.pick_panel.visible,
		"弃牌浮层出现时上一层的选发窗必须收起（不能叠层）")
	check(not sim.pending_discard.is_empty(), "发动后应进入弃牌选择")
	check(int(sim.pending_discard.get("then_channel", 0)) == 1, "弃牌完成后应召休眠符文")
	var picked := "ogn-019-298"
	sim.resolve_discard(0, [1])
	check((sim.ps[0]["hand"] as Array).size() == 2, "弃 1 张后手牌 2")
	check((sim.ps[0]["trash"] as Array).has(picked), "应弃置玩家选择的第 2 张（%s）" % picked)
	var rf0: Array = sim.ps[0]["rune_field"]
	print("DBG after discard: hand=", sim.ps[0]["hand"], " trash=", sim.ps[0]["trash"],
		" runes=", rf0, " pending_discard=", sim.pending_discard)
	check(rf0.size() == 1, "弃牌后应召出 1 枚休眠符文（实际 %d）" % rf0.size())
	if not rf0.is_empty():
		check(bool((rf0[0] as Dictionary).get("exhausted", false)), "符文应为休眠")

	# AI 侧：不弹窗，直接结算
	sim.mode = "AI"
	sim.side = 1
	sim.ps[1]["hand"] = ["ogn-012-298", "ogn-019-298"]
	sim.ps[1]["trash"] = []
	sim.ps[1]["rune_field"] = []
	sim.ps[1]["rune_deck"] = [{"domain": "fury"}]
	sim.pending_target = {}
	sim._bf_on_conquer(0, 1)
	check(sim.pending_target.is_empty(), "AI 侧不应弹选发")
	check((sim.ps[1]["trash"] as Array).size() == 1, "AI 侧应自动弃 1 张")
	check((sim.ps[1]["rune_field"] as Array).size() == 1, "AI 侧应自动召 1 枚符文")

	# 星尖峰（据守）：人类先确认
	_set_bf(sim, 1, "ogn-288-298")
	sim.mode = "AI"
	sim.side = 0
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = [{"domain": "fury"}]
	sim.pending_target = {}
	sim._bf_on_hold(1, 0)
	check(String(sim.pending_target.get("kind", "")) == "choice", "星尖峰应弹选发确认")
	sim.resolve_target_index(0, 0)
	check((sim.ps[0]["rune_field"] as Array).size() == 1, "星尖峰发动后应召 1 枚休眠符文")

	if fails.is_empty():
		printerr("[bf_optional] PASS %d" % passc)
		quit(0)
	else:
		for f in fails:
			printerr("  FAIL: " + String(f))
		printerr("[bf_optional] FAIL %d / pass %d" % [fails.size(), passc])
		quit(1)