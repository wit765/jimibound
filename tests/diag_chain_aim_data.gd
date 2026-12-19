extends SceneTree
## 诊断：法术链指向线的数据来源。构造「AI 打星落 → 玩家接训练有素」，
## dump 每步 spell_chain / pending_target，确认每张链窗卡的目标字段存在哪里。

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")

const STARFALL := "ogn-029-298"
const DISCIPLINE := "ogn-058-298"


func dump_chain(sim, tag: String) -> void:
	print("--- %s : chain=%d pending=%s" % [tag, sim.spell_chain.size(),
		str(not sim.pending_target.is_empty())])
	for i in range(sim.spell_chain.size()):
		var it: Dictionary = sim.spell_chain[i]
		print("  chain[%d] cid=%s side=%s target_uid=%s via=%s timing=%s seq=%s" % [
			i, String(it.get("cid", "")), str(it.get("side", -1)),
			str(it.get("target_uid", "MISSING")), str(it.get("via", "")),
			str(it.get("timing", "")), str(it.get("seq", -1))])
	if not sim.pending_target.is_empty():
		var pt: Dictionary = sim.pending_target
		print("  pending: kind=%s cid=%s side=%s src_uid=%s target_uid=%s" % [
			str(pt.get("kind", "")), str(pt.get("cid", "")), str(pt.get("side", -1)),
			str(pt.get("src_uid", "MISSING")), str(pt.get("target_uid", "MISSING"))])


func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261116,
		{"mode": "AI", "format": "normal", "first_side": 1})
	sim.ui_reactions = true
	sim.finish_mulligan()

	# 战场各放一名单位当目标
	for side in [0, 1]:
		var uid := int(sim.uid_seq)
		sim.uid_seq = uid + 1
		var cid := ""
		for k in (sim.cards as Dictionary).keys():
			if sim.primary_type(sim.cards[k]) == sim.CT_UNIT:
				cid = String(k)
				break
		sim.units.append({
			"uid": uid, "cid": cid, "side": side, "col": 2, "row": sim.DEPLOY[side],
			"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
			"immune": false, "card": sim.cards[cid], "empowered": 0,
		})
	var target_uid := 0   # 敌方单位 uid

	# 玩家手牌塞训练有素 + 足量符文
	(sim.ps[0]["hand"] as Array).append(DISCIPLINE)
	for k in range(4):
		var deck0: Array = sim.ps[0]["rune_deck"]
		if deck0.is_empty():
			break
		var rr: Dictionary = deck0.pop_back()
		rr["exhausted"] = false
		(sim.ps[0]["rune_field"] as Array).append(rr)

	# AI 手牌塞星落 + 足量符文（星落是 fury 2 费，塞任意活跃符文）
	var ai_hi := (sim.ps[1]["hand"] as Array).size()
	(sim.ps[1]["hand"] as Array).append(STARFALL)
	for k in range(4):
		var deck1: Array = sim.ps[1]["rune_deck"]
		if deck1.is_empty():
			break
		var rr: Dictionary = deck1.pop_back()
		rr["exhausted"] = false
		(sim.ps[1]["rune_field"] as Array).append(rr)
	sim.side = 1
	sim.phase = "MAIN"
	sim.fx_clear()

	print("=== AI 打星落 can_play=%s ===" % str(sim.can_play(STARFALL)))
	var played: bool = sim.play_card(ai_hi, sim.DEPLOY[1])
	print("  play_card=%s" % str(played))
	dump_chain(sim, "after AI starfall")
	print("pending_counter=%s" % str(sim.pending_counter))

	# 若有星落目标选择，帮 AI 选目标
	if not sim.pending_target.is_empty():
		print("  选择星落目标 -> unit %d" % target_uid)
		sim.resolve_target(1, target_uid)
		dump_chain(sim, "after starfall target")

	# 玩家接训练有素
	print("=== 玩家接训练有素 ===")
	var reacts: Array = sim.duel_react_options(0) if not sim.pending_counter.is_empty() else []
	print("  react options=%d" % reacts.size())
	var did := false
	for r in reacts:
		if int(r.get("hi", -1)) >= 0:
			did = sim.cycle_react(0, int(r["hi"]))
			break
	print("  cycle_react=%s" % str(did))
	dump_chain(sim, "after player discipline")
	print("pending_counter=%s" % str(sim.pending_counter))

	# 连续让过，推进到结算，观察星落/训练有素选目标时链项与 pending 的字段
	var guard := 0
	while guard < 30:
		guard += 1
		if not sim.pending_target.is_empty():
			print(">>> step %d PENDING TARGET APPEARED" % guard)
			dump_chain(sim, "at pending target")
			# 若是我方视角需要选的，选一个单位推进
			if int(sim.pending_target.get("side", -1)) == 0:
				sim.resolve_target(0, 1)
			else:
				sim.resolve_target(1, 2)
			continue
		if not sim.pending_counter.is_empty():
			var actor := int(sim.pending_counter.get("actor", -1))
			sim.decline_counter(actor)
			continue
		if sim.spell_chain.is_empty():
			print(">>> step %d chain empty, stop" % guard)
			break
		sim._chain_tick()
		if guard >= 25:
			print(">>> guard cap, forcing state dump")
			dump_chain(sim, "at cap")
			break

	quit(0)
