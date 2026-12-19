extends "res://tests/EffectTestBase.gd"
## FAQ 36（VEN）：灵魂折镜支付 [A] 夺取控制权后——
##   · 拉文布鲁姆学生检查「你控制的法术是否结算」→ 按结算控制者触发（两次：
##     灵魂折镜本身 + 被夺取的「敲诈」）；
##   · 攻城锤/鼓舞检查「卡牌是否完成确认」→ 仍记在原确认者名下（不是夺取者）。
## godot --headless --path . --script res://tests/verify_soul_mirror_confirmation.gd

const KNOCK := "ogn-071-298"    # 无目标法术（抽 1 / 召符文），便于验证控制者维度
const MIRROR := "ven-152-166"
const STUDENT := "ogn-103-298"


func _knock_item() -> Dictionary:
	return {"side": 1, "cid": KNOCK, "timing": "normal", "seq": 0,
		"confirmed": true, "resolving": false, "confirm_side": 1,
		"via": "play_spell", "echo": false, "paid_energy": 2,
		"trashed": true, "energy": 2, "power": 0,
		"counter": false, "counter_target_seq": -1, "target_uid": -1}


func _mirror_item() -> Dictionary:
	return {"side": 0, "cid": MIRROR, "timing": "reaction", "seq": 1,
		"confirmed": true, "resolving": false, "confirm_side": 0,
		"via": "play_spell", "echo": false, "paid_energy": 1,
		"trashed": true, "energy": 1, "power": 1,
		"counter": true, "counter_target_seq": 0, "target_uid": -1}


func run() -> void:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = true
	sim.mode = "hotseat"
	var student := et_add_unit(sim, STUDENT, 0, 0, sim.DEPLOY[0])
	sim.spell_chain = [_knock_item(), _mirror_item()]
	sim._chain_seq = 2
	sim.ps[0]["hand"] = []
	sim.ps[1]["trash"] = [KNOCK]      # 正常打出时已进原施法者废牌堆
	sim.power_pool[0] = {"any": 1}   # 支付灵魂折镜的 [A]（卡费已在构造时视为已付）
	sim.ps[0]["rune_field"] = []
	sim.sync_rune_counters(0)
	sim.played_cids_this_turn = [[], []]
	sim.plays_this_turn = [0, 0]

	# 结算灵魂折镜（340.1：反制项先出栈）。
	sim._resolve_chain_top()
	# 人类（热座）必须先确认支付 [A]，不能自动扣费。
	check(String(sim.pending_target.get("kind", "")) == "steal_pay",
		"A0 人类应先看到支付 [A] 确认页")
	check(sim.resolve_target_index(0, 0), "A0b 应能确认支付 [A]")
	check(int((sim.spell_chain[0] as Dictionary).get("side", -1)) == 0,
		"A1 支付 [A] 后「敲诈」控制权应转给我方")
	check((sim.ps[0]["hand"] as Array).is_empty(), "A2 不应因无效化而回手牌")

	# 推进被夺取的法术结算。
	var guard := 0
	while guard < 30 and (not sim.pending_counter.is_empty() \
			or not sim.spell_chain.is_empty()):
		guard += 1
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
		elif not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 0)))
		elif not sim.spell_chain.is_empty():
			sim._resolve_chain_top()
	check(sim.spell_chain.is_empty(), "A3 结算链应清空")
	check(int(student.get("buff_s", 0)) == 2,
		"A4 拉文布鲁姆学生应按「结算控制者」触发两次（实际 +%d）" %
		int(student.get("buff_s", 0)))

	# 确认维度：敲诈仍属于原确认者 side 1，灵魂折镜属于 side 0。
	check((sim.played_cids_this_turn[1] as Array).has(KNOCK),
		"A5 敲诈应记在原确认者 side 1 的「本回合已打出」里")
	check(not (sim.played_cids_this_turn[0] as Array).has(KNOCK),
		"A6 敲诈不应记到夺取者 side 0 名下")
	check((sim.played_cids_this_turn[0] as Array).has(MIRROR),
		"A7 灵魂折镜本身应记在 side 0 的已打出里")
	check(int(sim.plays_this_turn[1]) == 1,
		"A8 side 1 本回合出牌数应为 1（敲诈；实际 %d）" % int(sim.plays_this_turn[1]))
	check(int(sim.plays_this_turn[0]) == 1,
		"A9 side 0 本回合出牌数应为 1（灵魂折镜；实际 %d）" % int(sim.plays_this_turn[0]))
	# 所有权：被夺取的法术结算后仍回原施法者废牌堆。
	check((sim.ps[1]["trash"] as Array).has(KNOCK),
		"A10 被夺取的法术结算后应进入原施放者（确认者）废牌堆")
	check(not (sim.ps[0]["trash"] as Array).has(KNOCK),
		"A11 不应进入夺取者的废牌堆")

	finish("verify_soul_mirror_confirmation")