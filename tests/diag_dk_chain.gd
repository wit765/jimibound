extends SceneTree
## 验证：[绝念]（迅捷蟹）被摧毁后是否入链、人类是否拿到响应窗、让过后效果结算。
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")
func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 777, {"mode": "AI", "format": "normal", "first_side": 1})
	sim.ui_reactions = true
	sim.finish_mulligan()
	var cid := "unl-053-219"
	# AI 场上铺一只迅捷蟹（战场行）
	var uid: int = sim.uid_seq
	sim.uid_seq += 1
	(sim.units as Array).append({"uid": uid, "cid": cid, "side": 1, "col": 0,
		"row": sim.BF_ROW, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false,
		"card": sim.cards[cid], "empowered": 0})
	# 我方手牌留 2 张供展示
	(sim.ps[0]["hand"] as Array).resize(2)
	# 清掉开局遗留的待决状态（AI 先手的开始阶段窗口），避免污染断言
	var g0 := 0
	while not sim.pending_counter.is_empty() and g0 < 6:
		var act: int = int(sim.pending_counter.get("actor", 0))
		if sim.mode == "AI" and act == 1:
			sim.decline_counter(1)
		else:
			break
		g0 += 1
	print("prestate: pcnt=%s content=%s" % [sim.pending_counter.is_empty(),
		str(sim.pending_counter)])
	# 迅捷蟹是 0 战力单位：1 点伤害即摧毁（官方：战力≤0 仍需实际承伤 ≥1）
	sim.assign_damage([sim.unit_by_id(uid)], 1)
	var chained: bool = sim.spell_chain.size() > 0
	var win0: bool = not sim.pending_counter.is_empty() \
		and int(sim.pending_counter.get("actor", -1)) == 0
	print("dk chain=%d deferred=%d human_window=%s units_left=%d" % [
		sim.spell_chain.size(), sim.deferred_trigger_items.size(), win0,
		(sim.units as Array).size()])
	for l in (sim.lines as Array).slice(-6):
		print("LOG| " + String((l as Dictionary).get("m", "")))
	if win0:
		sim.decline_counter(0)
	var guard := 0
	while not sim.pending_counter.is_empty() and guard < 4:
		sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
		guard += 1
	print("after: chain=%d pcnt=%s xp_ai=%d" % [sim.spell_chain.size(),
		sim.pending_counter.is_empty(), sim.ps[1].get("xp", -1)])
	print("VERDICT=%s" % ("PASS" if (chained and win0
		and sim.spell_chain.is_empty() and sim.pending_counter.is_empty()) else "CHECK"))
	quit()
