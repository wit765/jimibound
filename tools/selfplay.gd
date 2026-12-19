extends SceneTree
## 自对弈 / 随机匹配：两套自建卡组对打 N 局，输出
##   · 每局结果（胜负 + 比分）
##   · 每个决策点的候选动作特征（训练打分器用）
##
## godot --headless --path . --script res://tools/selfplay.gd -- \
##   --a=虚空之女 --b=腕豪 --games=10 --seed=100 --out=res://data/selfplay/shard_1.jsonl
##
## 参数用 OS.get_cmdline_user_args()（`--` 之后的部分）。

const SIM := preload("res://scripts/BattleSim.gd")
const PROF_SIM := preload("res://tests/_prof_sim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const PolicyScorer := preload("res://scripts/PolicyScorer.gd")

var args: Dictionary = {}
var unmatched: int = 0
var use_prof: bool = false
var prof_sum: Dictionary = {}
var prof_n_sum: Dictionary = {}


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	use_prof = _arg("prof", "0") == "1"
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = _find(recs, _arg("a", ""))
	var db: Dictionary = _find(recs, _arg("b", ""))
	if da.is_empty() or db.is_empty():
		printerr("SELFPLAY 找不到卡组 a=%s b=%s" % [_arg("a", ""), _arg("b", "")])
		quit(2)
		return
	var n := maxi(1, int(_arg("games", "10")))
	var seed0 := int(_arg("seed", "100"))
	# --no-disk=1 / --out= : 纯在线自对弈，不建文件、不生成 BC 特征行。
	# BC 数据仍走 tools/export_bc.gd 单独一次性导出，不混进训练循环。
	var no_disk := _arg("no-disk", "0") == "1" or _arg("out", "") == ""
	var out_path := _arg("out", "res://data/selfplay/out.jsonl")
	var f: FileAccess = null
	if not no_disk:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_path).get_base_dir())
		f = FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			printerr("SELFPLAY 无法写 ", out_path)
			quit(2)
			return
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), _arg("format", "wild"))
	var wins := [0, 0]
	var draws := 0
	var total_decisions := 0
	var adjudicated_games := 0
	var forced_attack_total := 0
	var first_mode := _arg("first", "alt")   # alt | 0 | 1
	# --seconds=N：按时间跑（每局结束后检查截止），供长时间训练分片使用。
	var seconds := float(_arg("seconds", "0"))
	var t_start := Time.get_ticks_msec()
	var played := 0
	for gi in range(n):
		if seconds > 0.0 \
				and float(Time.get_ticks_msec() - t_start) / 1000.0 >= seconds:
			break
		var first := gi % 2 if first_mode == "alt" else (int(first_mode) & 1)
		var r := _run_one(bundle, da, db, seed0 + gi, f, first, not no_disk)
		var w := int(r["winner"])
		if w == 0 or w == 1:
			wins[w] += 1
		else:
			draws += 1   # 平局不进任何一方（以前 wins[-1] 会误记到 side 1）
		total_decisions += int(r.get("decisions", 0))
		if bool(r.get("adjudicated", false)):
			adjudicated_games += 1
		forced_attack_total += int(r.get("forced_attacks", 0))
		if use_prof:
			var pd: Dictionary = r.get("prof", {})
			for k in pd.keys():
				prof_sum[k] = int(prof_sum.get(k, 0)) + int(pd[k])
			var pn: Dictionary = r.get("prof_n", {})
			for k in pn.keys():
				prof_n_sum[k] = int(prof_n_sum.get(k, 0)) + int(pn[k])
			var pseg: Dictionary = r.get("prof_seg", {})
			var psegn: Dictionary = r.get("prof_seg_n", {})
			for k in pseg.keys():
				prof_sum[k] = int(prof_sum.get(k, 0)) + int(pseg[k])
			for k in psegn.keys():
				prof_n_sum[k] = int(prof_n_sum.get(k, 0)) + int(psegn[k])
		played += 1
	if f != null:
		f.close()
	print("SELFPLAY 未匹配到启发式动作的次数=%d" % unmatched)
	print("SELFPLAY done a=%s b=%s games=%d a_wins=%d b_wins=%d draws=%d avg_decisions=%.1f adjudicated=%d forced_attacks=%d disk=%s out=%s" % [
		String(da.get("name", "")), String(db.get("name", "")), played,
		wins[0], wins[1], draws,
		float(total_decisions) / float(maxi(1, played)), adjudicated_games,
		forced_attack_total,
		"off" if no_disk else "on",
		"<none>" if no_disk else out_path])
	if use_prof:
		var total_us := Time.get_ticks_usec() - t_start * 1000
		var keys: Array = prof_sum.keys()
		keys.sort_custom(func(a, b): return int(prof_sum[a]) > int(prof_sum[b]))
		for k in keys:
			print("PROF %-16s %8.2f s  %5.1f%%  n=%d  %.2f ms/call" % [String(k),
				float(prof_sum[k]) / 1e6,
				100.0 * float(prof_sum[k]) / float(maxi(1, total_us)),
				int(prof_n_sum.get(k, 0)),
				float(prof_sum[k]) / 1000.0 / float(maxi(1, int(prof_n_sum.get(k, 0))))])
		print("PROF wall          %8.2f s" % (float(total_us) / 1e6))
		for k in prof_n_sum.keys():
			if not prof_sum.has(k):
				print("PROF %-16s n=%d" % [String(k), int(prof_n_sum[k])])
	quit(0)


func _akey(a: Dictionary) -> String:
	# 只比较「动作身份」：plan_action 可能省略 col（落点由 apply_action 默认决定），
	# 不能因为候选里带了 col 就判成不同动作。move 则必须比较落点。
	var t := String(a.get("type", ""))
	match t:
		"move":
			return "move|%d|%d|%d" % [int(a.get("uid", -1)),
				int(a.get("c", -99)), int(a.get("r", -99))]
		"equip":
			return "equip|%d" % int(a.get("gu", -1))
		"play", "gear", "spell", "ambush_set":
			return "%s|%d" % [t, int(a.get("hi", -1))]
		_:
			return t


func _find(recs: Array, key: String) -> Dictionary:
	if key == "":
		return {}
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _run_one(bundle: Dictionary, da: Dictionary, db: Dictionary, seed_v: int,
		f: FileAccess, first: int, write_data: bool) -> Dictionary:
	var log_game := _arg("log", "0") == "1"
	var custom := {
		"mode": "AI", "format": _arg("format", "wild"),
		"ai_strength": _arg("strength", "normal"),
		"ai_strength0": _arg("strength0", ""), "ai_strength1": _arg("strength1", ""),
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"sideboard": da.get("sideboard", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(db.get("legend", "")),
		"opp_sideboard": db.get("sideboard", []),
		"first_side": first,
		"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
	}
	var sim: Variant = PROF_SIM.new(bundle, seed_v, custom) if use_prof else SIM.new(bundle, seed_v, custom)
	# 打开响应窗/结算链，两侧都由 AI 决策：反应牌（反制/战斗 buff）才会真正被使用。
	sim.ui_reactions = true
	sim.ai_both_sides = true
	# 无头自对弈不保留战报/视觉队列：每步字符串和深拷贝会污染吞吐。
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.prof_seg = use_prof
	sim.new_game(true)
	if log_game:
		sim.log_enabled = true
	# 训练对局必须有终点：连续无进展 → 强制进攻 → 最终裁定。
	sim.stalemate_limit = int(_arg("stalemate", "20"))
	sim.force_attack_after = int(_arg("force-attack", "8"))
	var lid_a := String(da.get("legend", ""))
	var lid_b := String(db.get("legend", ""))
	var pending: Array = []
	var decisions := 0
	var dbg_loop := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < 5000:
		guard += 1
		# 待决：优先交给 external_pending_policy（BC_PENDING=1 的 BC/PPO 档），
		# 没有钩子/钩子放弃时才走自动结算。旧实现直接 _auto_resolve_pending，
		# 会把 PPO 的响应窗/选目标/支付全部替换成启发式（2026-11-25 30 点差距）。
		var pa := int(sim.pending_actor())
		if pa >= 0:
			var is_pol := String(sim.ai_strength_for(pa)) in ["bc", "ppo"]
			if is_pol and sim.external_pending_policy.is_valid() 					and bool(sim.external_pending_policy.call(sim, pa)):
				continue
			# 与 ppo_actor 同口径：非策略侧 / 钩子拒答 → 引擎自动收尾，
			# 不要用 pending_heuristic_index 另走一套（会让对手的待决选择分叉）。
			if not sim.pending_counter.is_empty():
				sim._ai_cycle_decide(pa)
			else:
				sim._auto_resolve_pending()
			continue
		# 兜底：与 ppo_actor 的不可枚举待决列表保持一致（pending_actor 为 -1）。
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() 				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty() 				or not sim.pending_attack.is_empty() or not sim.pending_counter.is_empty() 				or not sim.pending_repeat_exec.is_empty() 				or not sim.pending_trash_replay.is_empty() 				or not sim.pending_alt_play.is_empty() 				or not sim.pending_blade_ready.is_empty() 				or not sim.pending_wrist_choice.is_empty() 				or not sim.pending_echo_repeat.is_empty():
			if not sim.pending_counter.is_empty():
				var who2 := int(sim.pending_counter.get("actor", int(sim.side)))
				if who2 >= 0:
					sim._ai_cycle_decide(who2)
				else:
					sim.pending_counter = {}
			else:
				sim._auto_resolve_pending()
			continue
		if not sim.pending_counter.is_empty():
			var who := int(sim.pending_counter.get("actor", int(sim.side)))
			if who >= 0:
				sim._ai_cycle_decide(who)
			else:
				sim.pending_counter = {}
			continue
		var sd: int = int(sim.side)
		# 调度阶段两侧都按 AI 换手，再按 first_side 起局（不能直接 end_turn 推进，
		# 否则先手方被固定成 1 号位 → 座位偏差）。
		if String(sim.phase) == "MULLIGAN":
			# 尊重 external_mulligan_policy（BC_PENDING=1 的 BC/PPO 档）：
			# 逐侧调用钩子；没有钩子/钩子拒答时才走 auto_mulligan。
			var m_guard := 0
			while String(sim.phase) == "MULLIGAN" and m_guard < 8:
				m_guard += 1
				var ma := int(sim.mulligan_actor())
				if ma >= 0:
					var handled := false
					if sim.external_mulligan_policy.is_valid():
						handled = bool(sim.external_mulligan_policy.call(sim, ma))
					if not handled:
						var mi := int(sim.mulligan_heuristic_index(ma))
						if mi >= 0:
							handled = sim.mulligan_apply(ma, mi)
					if not handled:
						break
				else:
					sim.finish_mulligan()
			continue
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		var a: Dictionary = sim.plan_action(sd)
		if write_data:
			# 仅在导出 BC 时生成候选特征；纯在线自对弈不建这些大对象。
			var acts: Array = sim.enumerate_actions(sd)
			var lid := lid_a if sd == 0 else lid_b
			var cap := mini(acts.size(), 10)
			var chosen_idx := -1
			var ak := _akey(a)
			for ai in range(acts.size()):
				if _akey(acts[ai] as Dictionary) == ak:
					chosen_idx = ai
					break
			if chosen_idx < 0:
				unmatched += 1
			for i in range(cap):
				var row := {
					"actor": lid, "seed": seed_v, "side": sd, "turn": int(sim.turn),
					"chosen": i == chosen_idx,
					"f": Array(PolicyScorer.features(sim, sd, acts[i] as Dictionary, i == chosen_idx)),
				}
				pending.append(row)
		decisions += 1
		var kind: String = sim.apply_action(a)
		if OS.get_environment("BC_DEBUG") == "1" and dbg_loop < 12:
			dbg_loop += 1
			print("[LOOP] phase=", sim.phase, " side=", sim.side, " turn=", sim.turn,
				" pa=", sim.pending_actor(), " pt=", String(sim.pending_target.get("kind", "")),
				" pc=", sim.pending_counter.keys(), " chain=", (sim.spell_chain as Array).size(),
				" pd=", (sim.pending_discard as Dictionary).size(),
				" pe=", (sim.pending_extra_cost as Dictionary).size(),
				" a=", a, " kind=", kind)
		if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
			sim.end_turn()
	var win := int(sim.winner)
	if win == -1 and guard >= 5000:
		print("SELFPLAY_STALL seed=%d phase=%s side=%d score=%d:%d no_progress=%d pt=%s/%s pc=%s chain=%d" % [
			seed_v, String(sim.phase), int(sim.side),
			int(sim.ps[0]["score"]), int(sim.ps[1]["score"]), int(sim.no_progress_turns),
			String(sim.pending_target.get("kind", "")),
			String(sim.pending_target.get("stage", "")),
			str(sim.pending_counter.keys()), (sim.spell_chain as Array).size()])
	if f != null and write_data:
		for row in pending:
			var rr: Dictionary = row
			var side := int(rr["side"])
			rr["win"] = 1 if (win == side and win != -1) else 0
			f.store_line(JSON.stringify(rr))
		f.store_line(JSON.stringify({"result": win, "seed": seed_v,
			"score": [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])]}))
	if log_game:
		var pats := ["沙漠皇帝", "黄沙士兵", "愁云使者", "痛苦之拥", "权能之座",
			"拉克斯塔克", "星尖峰", "巨神峰", "废弃大厅", "班德尔", "猎风",
			"阿兹尔", "薇古丝", "伊芙琳"]
		var hits := 0
		for ln in sim.lines:
			var t := str(ln)
			for p in pats:
				if t.find(str(p)) >= 0:
					print("PROBE ", p, " | ", t)
					hits += 1
					break
		print("PROBE_HITS ", hits)
	return {"winner": win, "decisions": decisions, "adjudicated": bool(sim.adjudicated),
		"forced_attacks": int(sim.forced_attacks),
		"prof": sim.prof if use_prof else {}, "prof_n": sim.prof_n if use_prof else {},
		"prof_seg": sim.prof_seg_data if use_prof else {},
		"prof_seg_n": sim.prof_seg_n if use_prof else {}}