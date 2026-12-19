extends SceneTree
## 验证：打出「迅捷蟹」（on_play 抽牌）在交互模式下是否入链、对手是否拿到响应窗。
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")

func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var setup := {"mode": "AI", "format": "normal", "first_side": 1}
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261116, setup)
	sim.ui_reactions = true   # BattleScreen 建卡后同款开关
	sim.finish_mulligan()
	var cid := "unl-053-219"
	if not sim.cards.has(cid):
		print("VERDICT=NO_CARD")
		quit()
		return
	var cost := int((sim.cards[cid] as Dictionary).get("energy", 0))
	print("cost=%d ai_hand=%d" % [cost, (sim.ps[1]["hand"] as Array).size()])
	# 给 AI 塞符文付费用（从符文库搬，保持守恒）
	var dom: String = String(sim.domain_identity[1] if sim.domain_identity.size() > 1 else sim.domain_identity[0])
	for k in range(cost + 1):
		var rr: Dictionary = (sim.ps[1]["rune_deck"] as Array).pop_back()
		rr["exhausted"] = false
		(sim.ps[1]["rune_field"] as Array).append(rr)
	var hi := (sim.ps[1]["hand"] as Array).size()
	(sim.ps[1]["hand"] as Array).append(cid)
	var before_draw: int = (sim.ps[1]["hand"] as Array).size()
	var my_hand0: int = (sim.ps[0]["hand"] as Array).size()
	var ok: bool = sim.play_card(hi, sim.DEPLOY[1])
	print("play_ok=%s chain=%d pcnt_actor=%s" % [ok, sim.spell_chain.size(),
		str(sim.pending_counter.get("actor", "-")) if not sim.pending_counter.is_empty() else "空"])
	# AI 让过 → 轮到人类（side 0）：有响应窗才算「开链问响应」
	var win_for_human: bool = not sim.pending_counter.is_empty() \
		and int(sim.pending_counter.get("actor", -1)) == 0
	print("human_window=%s" % win_for_human)
	# 人类也让过 → 触发结算：AI 抽 1
	if not sim.pending_counter.is_empty():
		sim.decline_counter(0)
	if not sim.pending_counter.is_empty():
		sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
	var drew: bool = (sim.ps[1]["hand"] as Array).size() >= before_draw
	print("after: ai_hand=%d (draw?%s) chain=%d" % [
		(sim.ps[1]["hand"] as Array).size(), drew, sim.spell_chain.size()])
	var verdict: bool = ok and win_for_human and sim.spell_chain.is_empty() and drew
	print("VERDICT=%s" % ("PASS" if verdict else "CHECK"))
	quit()
