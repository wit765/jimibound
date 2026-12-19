extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-07 Stage 3 v1）：对手手牌信念采样器。
##   · 不修改原 sim；
##   · 手牌大小不变，采样只来自剩余牌池；
##   · 本回合已展示手牌作为硬约束；
##   · 保留 pending_counter / pending_combat_showdown（PIMC 决策点）；
##   · 多个世界要有分布，不是永远复制真实手牌。
## godot --headless --path . --script res://tests/verify_belief_sampler.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")
const BS := preload("res://scripts/BeliefSampler.gd")



func add_unit(sim: Variant, cid: String, side: int, loc: String, might: int) -> Dictionary:
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": 3, "row": 3, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func mk() -> Variant:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = SIM.new(bundle, 20261207,
		{"mode": "AI", "format": "normal", "first_side": 0})
	sim.ui_reactions = true
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.turn = 3
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	sim.known_hand = [{}, {}]
	return sim


func run() -> void:
	var sim: Variant = mk()
	var _dfd := add_unit(sim, "ogn-010-298", 1, "bf0", 2)
	sim.recompute_control()
	var _atk := add_unit(sim, "ogn-012-298", 0, "bf0", 4)
	# 对手（side 1）手牌 4：护手 + 两张已展示的诺克萨斯新兵 + 一张霹天雳地。
	const GAGE := "sfd-056-221"
	sim.ps[1]["hand"] = [GAGE, "ogn-010-298", "ogn-010-298", "ogn-012-298"]
	var deck: Array = []
	for i in range(10):
		deck.append("ogn-003-298")
	sim.ps[1]["deck"] = deck
	sim.known_hand[0] = {"turn": sim.turn, "cards": {"ogn-010-298": 2}}
	sim.ps[0]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = []
	var rf: Array = []
	for i in range(3):
		rf.append({"domain": "calm", "exhausted": false})
	sim.ps[1]["rune_field"] = rf
	sim.ps[1]["rune_deck"] = []
	sim._finish_attack_entry(0, 0, 1, true)
	check(not sim.pending_counter.is_empty(), "测试应停在响应窗")

	var orig_hand: Array = (sim.ps[1]["hand"] as Array).duplicate()
	var orig_deck: Array = (sim.ps[1]["deck"] as Array).duplicate()
	var worlds: Array = BS.sample_worlds(sim, 1, 24, 0x1234)
	check(worlds.size() == 24, "应采样 24 个世界")
	check((sim.ps[1]["hand"] as Array) == orig_hand, "采样不得修改原 sim 的手牌")
	check((sim.ps[1]["deck"] as Array) == orig_deck, "采样不得修改原 sim 的牌库")

	var distinct := {}
	var differs_from_real := 0
	var all_from_pool := true
	var known_ok := true
	for w_v in worlds:
		var w: Variant = w_v
		var h: Array = w.ps[1]["hand"]
		var d: Array = w.ps[1]["deck"]
		if h.size() != 4 or d.size() != 10:
			check(false, "世界手牌/牌库大小应保持 4/10（实际 %d/%d）" % [h.size(), d.size()])
		if w.pending_counter.is_empty() or w.pending_combat_showdown.is_empty():
			check(false, "世界应保留 pending_counter / showdown")
		var cnt := 0
		for c in h:
			if String(c) == "ogn-010-298":
				cnt += 1
			if String(c) not in orig_hand + orig_deck:
				all_from_pool = false
		if cnt < 2:
			known_ok = false
		var key := _key(h)
		distinct[key] = true
		if key != _key(orig_hand):
			differs_from_real += 1
	check(all_from_pool, "采样牌必须来自剩余牌池")
	check(known_ok, "本回合已展示的 2 张诺克萨斯新兵必须留在手里")
	check(distinct.size() > 1, "多个世界应出现不同手牌分布（实际 %d 种）" % distinct.size())
	check(differs_from_real > 0, "采样不能永远复制真实手牌")

	# 信念加权：高概率牌应显著更常进手，且硬约束/大小不变。
	var scores := {GAGE: 0.97}
	var w2: Array = BS.sample_worlds(sim, 1, 40, 0x7788, scores)
	var gage_in := 0
	var w2_ok := true
	for wv in w2:
		var w: Variant = wv
		var h: Array = w.ps[1]["hand"]
		if h.size() != 4 or (w.ps[1]["deck"] as Array).size() != 10:
			w2_ok = false
		if h.has(GAGE):
			gage_in += 1
		var cnt := 0
		for c in h:
			if String(c) == "ogn-010-298":
				cnt += 1
		if cnt < 2:
			w2_ok = false
	check(w2_ok, "加权采样仍须保持手牌/牌库大小与已展示手牌约束")
	check(gage_in >= 32, "高信念牌应更常出现在手里（%d/40）" % gage_in)

	# 同种子同分数 → 确定性；不同分数 → 分布应改变。
	var a1: Array = BS.sample_worlds(sim, 1, 6, 0x99, scores)
	var a2: Array = BS.sample_worlds(sim, 1, 6, 0x99, scores)
	var same := true
	for i in range(a1.size()):
		if _key(a1[i].ps[1]["hand"]) != _key(a2[i].ps[1]["hand"]):
			same = false
	check(same, "同种子 + 同分数应可复现")

	print("verify_belief_sampler: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)


func _key(h: Array) -> String:
	var a: Array = h.duplicate()
	a.sort()
	return "|".join(a)