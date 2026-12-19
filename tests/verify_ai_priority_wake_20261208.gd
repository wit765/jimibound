extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 战报）：玩家回合里，链结算把优先行动权交给 AI 后，
## 如果这次交接没有紧跟一次 render()，ai_timer 不会被唤醒，窗口永远停在
## AI 头上（链窗「结算中 / 等待 AI」卡死）。_process 现在每帧兜底起拍。
## godot --headless --path . --script res://tests/verify_ai_priority_wake_20261208.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const AppState := preload("res://scripts/AppState.gd")


func run() -> void:
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "wild"
	AppState.mode = "AI"
	AppState.ai_strength = "ppo"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "AI 响应窗唤醒"
	AppState.pregame_pending = false
	AppState.skip_pregame = true
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	for i in range(4):
		await process_frame
	var sim: Variant = inst.sim
	sim.ui_reactions = true
	sim.mode = "AI"
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	# 玩家侧必须是真人；只保留 AI 侧的策略接管（否则场景初始化时的
	# ui_reactions=false 会把 side 0 也登记成策略侧）。
	sim.external_pending_sides = [1]
	sim.ps[0]["hand"] = ["rad-116-167"]
	sim.ps[0]["rune_field"] = [{"domain": "order", "exhausted": false}]
	# AI 手里放一张可响应的 [反应] 法术，保证优先行动权会交给 AI。
	sim.ps[1]["hand"] = ["ogn-095-298"]
	sim.ps[1]["rune_field"] = [
		{"domain": "fury", "exhausted": false},
		{"domain": "fury", "exhausted": false}]
	sim.units.append({
		"uid": 900, "cid": "ogn-012-298", "side": 0, "col": 0, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get("ogn-012-298", {}), "empowered": 0,
	})
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_target = {}
	sim.recompute_control()
	var ok: bool = sim.play_card(0, 0, false, 3)
	check(ok, "应能打出演出海报")
	check(int(sim.pending_counter.get("actor", -1)) == 0, "先由出牌者获得优先行动权")
	# 玩家让过后应把窗口交给 AI，并让 ai_timer 进入运行（否则就是卡死前兆）。
	sim.decline_counter(0)
	check(int(sim.pending_counter.get("actor", -1)) == 1, "玩家让过后应轮到 AI 响应")
	# 关键回归：不手动 render()，只靠 _process 兜底也应把 AI 节拍拉起来。
	var woke := false
	for i in range(90):
		await process_frame
		var ca := int(sim.pending_counter.get("actor", -1))
		if not (ca == 1 and inst.ai_timer.is_stopped()):
			woke = true
		if not sim.pending_target.is_empty():
			break
		if ca != 1 and (sim.spell_chain.size() != 1 or not sim.pending_counter.is_empty()):
			break
	check(woke, "AI 响应窗不能停在「计时器已停 + actor=AI」的僵死状态")
	check(not (int(sim.pending_counter.get("actor", -1)) == 1 and inst.ai_timer.is_stopped()),
		"AI 窗口应被唤醒并收口（或转交其他决策点）")

	# 普通 AI 待决（非响应窗）同样不能停在「计时器已停」的僵死状态。
	sim.pending_counter = {}
	sim.pending_target = {"side": 1, "kind": "choice", "cid": "",
		"options": ["A", "B"], "option_actions": [{"type": "skip"}, {"type": "skip"}],
		"title": "测试 AI 待决"}
	inst.ai_timer.stop()
	await process_frame
	await process_frame
	check(sim.pending_target.is_empty() or not inst.ai_timer.is_stopped(),
		"AI 普通待决也应被唤醒")

	print("AI_PRIORITY_WAKE pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)