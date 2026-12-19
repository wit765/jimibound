extends "res://tests/EffectTestBase.gd"
## FAQ 31（VEN 崩解之沙）：「如果对手在本回合内打出过其他法术，则无效化一个法术」。
## 「打出」按**确认**判定（337.1.b），不是按结算；同一链上对手连续确认两个法术时，
## 崩解之沙可以无效化其中第一个。也验证条件不足时不无效化。
## godot --headless --path . --script res://tests/verify_shatter_sands.gd

const SANDS := "ven-039-166"
const SPELL := "ogn-071-298"   # 无目标法术，便于链结算


func _spell_item(side: int, seq: int) -> Dictionary:
	return {"side": side, "cid": SPELL, "timing": "normal", "seq": seq,
		"confirmed": true, "resolving": false, "confirm_side": side,
		"via": "play_spell", "echo": false, "paid_energy": 1,
		"trashed": true, "energy": 1, "power": 0,
		"counter": false, "counter_target_seq": -1, "target_uid": -1}


func _sands_item(side: int, seq: int, target_seq: int) -> Dictionary:
	return {"side": side, "cid": SANDS, "timing": "reaction", "seq": seq,
		"confirmed": true, "resolving": false, "confirm_side": side,
		"via": "play_spell", "echo": false, "paid_energy": 1,
		"trashed": true, "energy": 1, "power": 1,
		"counter": true, "counter_target_seq": target_seq, "target_uid": -1}


func _sim_with_chain(n_spells: int) -> Variant:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = true
	sim.spell_chain.clear()
	for i in range(n_spells):
		sim.spell_chain.append(_spell_item(1, i))
		sim._note_spell_confirmed(1, SPELL, i)
	sim._chain_seq = n_spells
	return sim


func run() -> void:
	# ---- A. 对手已确认两个法术 → 可反制第一个 ----
	var sim: Variant = _sim_with_chain(2)
	var cands: Array = sim._counter_candidates(0, SANDS)
	check(cands.size() == 2, "A1 两个已确认法术都应可作为崩解之沙的目标（实际 %d）" % cands.size())
	check(int((cands[0] as Dictionary).get("seq", -1)) == 0, "A2 应包含第一个法术")
	# 放入手牌与符文，走真实响应窗。
	sim.ps[0]["hand"] = [SANDS]
	sim.ps[0]["rune_field"] = [{"domain": "calm", "exhausted": false},
		{"domain": "calm", "exhausted": false}]
	sim.sync_rune_counters(0)
	check(sim.counter_card_block(0, 0) == "", "A3 条件满足时崩解之沙应可打出")
	sim.priority_side = 0
	sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": SPELL, "energy": 1, "power": 0}
	check(sim.cycle_react(0, 0), "A4 崩解之沙应能进入结算链")
	check(String(sim.pending_target.get("kind", "")) == "counter_target",
		"A5 多目标时应弹出反制目标选择")
	var seqs: Array = sim.pending_target.get("option_seqs", [])
	var idx_first := seqs.find(0)
	check(idx_first >= 0, "A6 第一个法术应在选项中")
	check(sim.resolve_target_index(0, idx_first), "A7 应能选中第一个法术")
	# 直接推进到崩解之沙结算（跳过响应窗）。
	sim.pending_counter = {}
	sim._resolve_chain_top()
	var has_first := false
	var has_second := false
	for it in sim.spell_chain:
		if int((it as Dictionary).get("seq", -1)) == 0:
			has_first = true
		if int((it as Dictionary).get("seq", -1)) == 1:
			has_second = true
	check(not has_first, "A8 崩解之沙应无效化第一个法术")
	check(has_second, "A9 第二个法术应仍在结算链上")
	check(sim.spell_confirm_log.size() >= 3,
		"A10 崩解之沙自身也应作为已确认法术记录（确认不是结算）")

	# ---- B. 对手本回合只确认过一个法术 → 不能反制 ----
	var sim1: Variant = _sim_with_chain(1)
	sim1.ps[0]["hand"] = [SANDS]
	sim1.ps[0]["rune_field"] = [{"domain": "calm", "exhausted": false},
		{"domain": "calm", "exhausted": false}]
	sim1.sync_rune_counters(0)
	check((sim1._counter_candidates(0, SANDS) as Array).is_empty(),
		"B1 只有一个法术时不应有合法反制目标")
	check(sim1.counter_card_block(0, 0) != "", "B2 条件不足时应禁止打出")

	# ---- C. 先确认第一个法术 → 崩解之沙已上链 → 之后才确认第二个，仍可无效化 ----
	var sim2: Variant = _sim_with_chain(1)
	sim2.spell_chain.append(_sands_item(0, 1, 0))
	# 只有第一个法术的确认记录：结算时应落空。
	var sands_c: Dictionary = sim2.spell_chain[1]
	sim2.spell_chain.pop_back()
	sim2._resolve_counter_item(sands_c)
	check(sim2.spell_chain.size() == 1, "C1 条件未满足时不应无效化")
	# 现在第二个法术完成确认（确认历史，不需要结算）→ 条件成立。
	var sim3: Variant = _sim_with_chain(1)
	sim3.spell_chain.append(_sands_item(0, 1, 0))
	sim3._note_spell_confirmed(1, SPELL, 1)   # 第二个法术「确认」而非「结算」
	var sands_c3: Dictionary = sim3.spell_chain[1]
	sim3.spell_chain.pop_back()
	sim3._resolve_counter_item(sands_c3)
	check(sim3.spell_chain.is_empty(),
		"C2 第一个法术确认后又确认了另一个 → 崩解之沙应无效化第一个")

	finish("verify_shatter_sands")