extends SceneTree
## 诊断：反应牌上链动画（手牌 → 结算链窗），双方共用、不阻塞结算。
## 1) 引擎侧：cycle_react 成功上链时应压入 chain_react 事件（仅 ui_reactions）；
## 2) UI 侧：消费事件生成飞卡层，落点在链窗上，播完自动释放且不弹结算窗。
## 运行：godot --headless --path . --script res://tests/diag_chain_react_anim.gd

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func flying_layers(inst) -> Array:
	var out: Array = []
	for ch in inst.get_children():
		if ch is Control and int((ch as Control).z_index) == 15 \
				and (ch as Control).get_child_count() > 0:
			out.append(ch)
	return out


func _init() -> void:
	# ---------------- 1) 引擎事件 ----------------
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261115,
		{"mode": "AI", "format": "normal", "first_side": 1})
	sim.ui_reactions = true
	sim.finish_mulligan()
	var react_cid := ""
	var plain_cid := ""
	for cid in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[cid]
		if sim.primary_type(c) != sim.CT_SPELL:
			continue
		var tf: Dictionary = sim._timing_flags(String(cid))
		if bool(tf.get("reaction", false)) and react_cid == "":
			react_cid = String(cid)
		if not bool(tf.get("reaction", false)) and not bool(tf.get("quick", false)) \
				and plain_cid == "" and int(c.get("energy", 0)) <= 2 \
				and int(c.get("power", 0)) == 0 \
				and not sim.COUNTER_SPELLS.has(String(cid)):
			plain_cid = String(cid)
		if react_cid != "" and plain_cid != "":
			break
	check(react_cid != "" and plain_cid != "", "找到 [反应] 法术与普通法术 (%s / %s)" % [
		react_cid, plain_cid])
	(sim.ps[0]["hand"] as Array).append(react_cid)
	# 玩家付得起：[反应] 牌 ≤2 费，塞 3 枚准备符文
	for k in range(3):
		var deck0: Array = sim.ps[0]["rune_deck"]
		if deck0.is_empty():
			break
		var rr: Dictionary = (deck0 as Array).pop_back()
		rr["exhausted"] = false
		(sim.ps[0]["rune_field"] as Array).append(rr)
	var ai_hi := (sim.ps[1]["hand"] as Array).size()
	(sim.ps[1]["hand"] as Array).append(plain_cid)
	sim.fx_clear()
	sim.play_card(ai_hi, sim.DEPLOY[1])
	var opened: bool = not sim.pending_counter.is_empty() \
		and int(sim.pending_counter.get("actor", -1)) == 0
	check(opened, "AI 施法后应把响应窗交给玩家（pending_counter.actor=0）")
	var reacts: Array = sim.duel_react_options(0) if opened else []
	check(not reacts.is_empty(), "响应窗应提供 [反应] 续招选项（实际 %d）" % reacts.size())
	if opened and not reacts.is_empty():
		var hi := int(reacts[0]["hi"])
		var okr: bool = sim.cycle_react(0, hi)
		check(okr, "cycle_react 应成功把 [反应] 牌加入结算链")
		var ev := {}
		for e in sim.fx_queue:
			if String((e as Dictionary).get("kind", "")) == "chain_react":
				ev = e
				break
		check(not ev.is_empty(), "上链后应压入 chain_react 事件")
		check(int(ev.get("side", -1)) == 0 and String(ev.get("cid", "")) == react_cid,
			"事件应带上响应方 side 与卡牌 cid（实际 side=%d cid=%s）" % [
				int(ev.get("side", -1)), String(ev.get("cid", ""))])

	# ---------------- 2) UI 动画 ----------------
	AppState.pool_id = "OGN"
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	root.add_child(vp)
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	vp.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var uisim = inst.sim
	uisim.fx_clear()
	inst.fx_open = false

	var cid2 := ""
	for c in uisim.cards.keys():
		var cd: Dictionary = uisim.cards[String(c)]
		if uisim.primary_type(cd) == uisim.CT_SPELL:
			cid2 = String(c)
			break
	check(cid2 != "", "UI 侧找到一张法术牌")

	# 我方：手牌面板中心 → 链窗
	uisim.fx_push("chain_react", {"side": 0, "cid": cid2, "counter": false})
	inst.render()
	var ls: Array = flying_layers(inst)
	check(ls.size() == 1, "render 后应生成 1 层反应飞卡（实际 %d）" % ls.size())
	if ls.size() == 1:
		var card: TextureRect = null
		for ch in (ls[0] as Control).get_children():
			if ch is TextureRect:
				card = ch
				break
		check(card != null and card.size == Vector2(58.0, 64.0),
			"飞卡应为链上小卡尺寸 58×64（实际 %s）" % (str(card.size) if card != null else "缺节点"))
		check(not inst.fx_open, "反应动画不应弹结算窗（非阻塞）")
		check(uisim.fx_pending() == 0, "动画事件应被消费，不堵队列")
		await create_timer(0.6).timeout
		check(not is_instance_valid(ls[0]), "动画播完应自动释放图层")

	# 敌方（AI 模式 side 1）：对手手牌扇区起飞
	uisim.fx_push("chain_react", {"side": 1, "cid": cid2, "counter": true})
	inst.render()
	var ls2: Array = flying_layers(inst)
	check(ls2.size() == 1, "敌方反应也应生成飞卡层（实际 %d）" % ls2.size())
	if ls2.size() == 1:
		var card2: TextureRect = null
		for ch in (ls2[0] as Control).get_children():
			if ch is TextureRect:
				card2 = ch
				break
		if card2 != null:
			var from_foe: float = card2.position.y
			check(from_foe < 400.0, "敌方飞卡应从顶部手牌扇区起飞（y=%s）" % str(from_foe))
		await create_timer(0.6).timeout
		check(not is_instance_valid(ls2[0]), "敌方动画播完应自动释放图层")

	print("===============================")
	print("diag_chain_react_anim FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)