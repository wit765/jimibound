extends RefCounted
## BattleRun（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func run_game(sim: Variant, max_turns: int = 60) -> Dictionary:
	if sim.phase == "MULLIGAN":
		sim.mulligan(0, [])
		sim.auto_mulligan(1)
		sim.finish_mulligan()
	var guard = 0
	while sim.winner == -1 and guard < max_turns * 40:
		guard += 1
		sim.apply_action(sim.plan_action(sim.side))
	return {
		"winner": sim.winner, "turn": sim.turn,
		"score": [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])],
		"showdowns": sim.stat_showdowns, "holds": sim.stat_holds,
		"conquers": sim.stat_conquers, "legend_draws": sim.stat_legend_draws,
		"power_paid": sim.stat_power_paid, "runes_recycled": sim.stat_runes_recycled,
		"guard": guard
	}




static func invariants(sim: Variant) -> Array:
	var bad = []
	var seen = {}
	for u in sim.units:
		var c = int(u["col"])
		var r = int(u["row"])
		if c < 0 or c >= sim.W or r < 0 or r >= sim.H:
			bad.append("oob:%d,%d" % [c, r])
		if c == sim.RIFT and r == sim.BF_ROW:
			bad.append("rift")
		# 位置制：基地单位本来就落在 HOME_ROWS（place_unit(LOC_BASE)），
		# 不能把「在基地」当成违规。只保留越界 / 裂隙 / 战力越界 / 领域越界。
		var k = "%d_%d" % [c, r]
		seen[k] = true  # 同格多单位是允许的（叠放），不再判定 stack 违规
		if int(u["damage"]) > int(sim._base_card_might(u)):
			bad.append("dmg")
		# 领域身份：场上单位不允许出现越界卡
		for d in (u["card"].get("domains", []) as Array):
			var dd = String(d)
			if dd != "colorless" and dd != "" and not sim.domain_identity.has(dd):
				bad.append("illegal_unit_domain:" + dd)
	# 符文守恒：场上 + 牌库恒为 12，且场上符文领域全部落在身份内
	for s in range(2):
		var p: Dictionary = sim.ps[s]
		var nf: int = (p["rune_field"] as Array).size()
		var nd: int = (p["rune_deck"] as Array).size()
		if nf + nd != sim.RUNE_DECK_SIZE:
			bad.append("rune_count:s%d=%d+%d" % [s, nf, nd])
		if int(p["mana"]) != sim.ready_runes(s):
			bad.append("mana_desync:s%d" % s)
		for r in (p["rune_field"] as Array):
			if not sim.domain_identity.has(String(r["domain"])):
				bad.append("rune_domain:" + String(r["domain"]))
	return bad




static func record_human_action(sim: Variant, s: int, a: Dictionary) -> void:
	# 人类行动也要进入 AI 的决策历史：自对弈训练里双方动作都进 bc_history，
	# 人机局原来只记 AI 的 plan_action，模型看不到对手出过什么牌/花过什么资源。
	if not a.is_empty() and sim.winner == -1 and not sim.ai_both_sides and sim.ui_reactions:
		sim.note_decision(a)
	# 安卓上不落人类决策 JSONL：无上限写内部存储，且训练数据应在桌面采集。
	if OS.has_feature("mobile"):
		return
	if a.is_empty() or sim.winner != -1 or sim.ai_both_sides or not sim.ui_reactions:
		return
	var actor: Variant = sim.legend_id_for(s)
	if actor == "":
		return
	# enumerate_actions 里的 AI 走位估值会掷 RNG 做同分抖动：采集完必须还原，
	# 否则「录训练数据」会改掉本局的抽牌/洗牌结果（种子复现与复盘都会错位）。
	var rng_state: int = sim.rng.state
	var acts: Array = sim.enumerate_actions(s)
	sim.rng.state = rng_state
	var ak: Variant = sim.action_key(a)
	var rows: Array = []
	var matched = false
	var cap = mini(acts.size(), 10)
	for i in range(cap):
		var cand: Dictionary = acts[i]
		var is_chosen: bool = sim.action_key(cand) == ak
		if is_chosen:
			matched = true
		rows.append({"actor": actor, "seed": sim.run_seed, "side": s, "turn": int(sim.turn),
			"chosen": is_chosen, "win": -1,
			"f": Array(sim.PolicyScorer.features(sim, s, cand, is_chosen))})
	# 人类打法经常不在启发式候选里（例如 AI 认为亏本的进攻）→ 仍记一条正例。
	if not matched:
		rows.append({"actor": actor, "seed": sim.run_seed, "side": s, "turn": int(sim.turn),
			"chosen": true, "win": -1,
			"f": Array(sim.PolicyScorer.features(sim, s, a, true))})
	sim._append_human_rows(rows)




static func action_key(sim: Variant, a: Dictionary) -> String:
	return "%s|%d|%d|%d|%d|%d|%d" % [String(a.get("type", "")), int(a.get("hi", -1)),
		int(a.get("uid", -1)), int(a.get("c", -99)), int(a.get("r", -99)),
		int(a.get("col", -99)), int(a.get("gu", -1))]




static func _append_human_rows(sim: Variant, rows: Array) -> void:
	if rows.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path("user://human_decisions"))
	var actor = String((rows[0] as Dictionary).get("actor", "unknown"))
	var path = "user://human_decisions/%s.jsonl" % actor
	var f: FileAccess = null
	if FileAccess.file_exists(path):
		f = FileAccess.open(path, FileAccess.READ_WRITE)
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	for r in rows:
		f.store_line(JSON.stringify(r))
	f.close()
