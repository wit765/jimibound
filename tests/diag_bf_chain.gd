extends SceneTree
## 战场「征服 / 据守」触发上结算链回归：
##   · 触发先进链，给对手响应窗；响应窗关闭后才结算效果。
##   · 选发确认在链项结算时弹出；拒绝则不产生任何费用/效果。
##   · 据守触发会暂停开始阶段，链清空后自动续跑。
## godot --headless --path . --script res://tests/diag_bf_chain.gd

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
	sim.scored = {}

	# ---------- 征服：破败修道院 ----------
	_set_bf(sim, 0, "rad-166-167")
	sim.ps[0]["hand"] = ["ogn-012-298", "ogn-019-298", "unl-002-219"]
	sim.ps[0]["trash"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = [{"domain": "fury"}, {"domain": "fury"}]
	sim.pending_target = {}
	sim.pending_discard = {}
	sim.spell_chain = []
	sim.try_score(0, 0, "conquer")
	check((sim.ps[0]["score"] as int) == 1, "征服分应立刻结算（得分不受触发链影响）")
	check(sim.spell_chain.size() == 1, "破败修道院触发应进入结算链（实际 %d）" % sim.spell_chain.size())
	if not sim.spell_chain.is_empty():
		var it: Dictionary = sim.spell_chain.back()
		check(String(it.get("trigger_kind", "")) == "bf_conquer", "链项类型应为 bf_conquer")
		check(String(it.get("cid", "")) == "rad-166-167", "链项卡牌应为破败修道院")
	check(not sim.pending_counter.is_empty(), "上链后应给优先权方开响应窗")
	check((sim.ps[0]["hand"] as Array).size() == 3, "响应窗关闭前不得自动弃牌")
	check((sim.ps[0]["rune_field"] as Array).is_empty(), "响应窗关闭前不得召符文")
	# 主人让过 → AI 自动让过 → 链项结算 → 弹选发
	sim.pass_priority(0)
	check(String(sim.pending_target.get("kind", "")) == "choice", "链项结算时应弹选发确认")
	check((sim.ps[0]["hand"] as Array).size() == 3, "选发确认前不得弃牌")
	sim.resolve_target_index(0, 0)  # 发动
	check(not sim.pending_discard.is_empty(), "发动后应进入弃牌选择")
	sim.resolve_discard(0, [0])
	check((sim.ps[0]["hand"] as Array).size() == 2, "弃 1 张后手牌 2")
	check((sim.ps[0]["rune_field"] as Array).size() == 1, "弃牌后召出 1 枚休眠符文")
	check(sim.spell_chain.is_empty(), "结算完成后链应清空")
	# 拒绝发动：不产生费用/效果（同一处战场只能每回合征服一次，这里推进回合）
	sim.turn += 1
	sim.scored = {}
	sim.ps[0]["hand"] = ["ogn-012-298", "ogn-019-298"]
	sim.ps[0]["trash"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = [{"domain": "fury"}]
	sim.try_score(0, 0, "conquer")
	sim.pass_priority(0)
	check(String(sim.pending_target.get("kind", "")) == "choice", "再次征服应再次弹选发")
	sim.resolve_target_index(0, 1)  # 不发动
	check((sim.ps[0]["hand"] as Array).size() == 2, "拒绝发动：手牌不变")
	check((sim.ps[0]["rune_field"] as Array).is_empty(), "拒绝发动：不召符文")
	check((sim.ps[0]["trash"] as Array).is_empty(), "拒绝发动：不弃牌")
	check(sim.spell_chain.is_empty(), "拒绝后链也应清空")

	# ---------- AI 侧征服：AI 自动让过 → 玩家拿到响应窗 → 让过后 AI 结算 ----------
	sim.turn += 1
	sim.scored = {}
	sim.ps[1]["hand"] = ["ogn-012-298"]
	sim.ps[1]["trash"] = []
	sim.ps[1]["rune_field"] = []
	sim.ps[1]["rune_deck"] = [{"domain": "fury"}]
	sim.pending_target = {}
	sim.pending_discard = {}
	sim.spell_chain = []
	sim.try_score(1, 0, "conquer")
	check(sim.spell_chain.size() == 1, "AI 的战场触发也应上链")
	check(not sim.pending_counter.is_empty()
		and int(sim.pending_counter.get("actor", -1)) == 0,
		"AI 自动让过后应轮到玩家响应（实际 actor=%s）" % str(
			sim.pending_counter.get("actor", -1)))
	check((sim.ps[1]["trash"] as Array).is_empty(), "玩家响应前 AI 触发不得结算")
	sim.decline_counter(0)
	check((sim.ps[1]["trash"] as Array).size() == 1, "玩家让过后 AI 触发自动弃 1 张")
	check((sim.ps[1]["rune_field"] as Array).size() == 1, "玩家让过后 AI 触发召出 1 枚符文")
	check(sim.spell_chain.is_empty(), "AI 触发结算完成后链应清空")

	# ---------- 据守：星尖峰（开始阶段暂停 + 选发 + 续跑） ----------
	_set_bf(sim, 1, "ogn-288-298")
	sim.control = [-1, 0, -1]
	sim.scored = {}
	sim.pending_target = {}
	sim.pending_discard = {}
	sim.spell_chain = []
	sim.pending_start_resume = -1
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = [{"domain": "fury"}]
	sim._start_phase_after_triggers(0)
	check(sim.spell_chain.size() == 1, "据守触发也应进入结算链")
	check(sim.pending_start_resume == 0, "开始阶段应挂起，等触发链结算")
	check((sim.ps[0]["rune_field"] as Array).is_empty(), "响应窗关闭前不召符文")
	sim.pass_priority(0)
	check(String(sim.pending_target.get("kind", "")) == "choice", "据守链项结算时应弹选发")
	sim.resolve_target_index(0, 0)  # 发动
	check((sim.ps[0]["rune_field"] as Array).size() == 1, "发动后召出 1 枚休眠符文")
	check(sim.pending_start_resume == -1, "链清空后开始阶段应自动续跑")
	check(String(sim.phase) == "MAIN", "续跑完成后应进入 MAIN（实际 %s）" % sim.phase)

	if fails.is_empty():
		printerr("[bf_chain] PASS %d" % passc)
		quit(0)
	else:
		for f in fails:
			printerr("  FAIL: " + String(f))
		printerr("[bf_chain] FAIL %d / pass %d" % [fails.size(), passc])
		quit(1)