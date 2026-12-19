extends SceneTree
## PIMC 离线配对评估（Stage 3，2026-12-07）
##
## 同卡组镜像：双方都用同一份 v13 JSON 策略（BCPolicy），唯一差别是
## pimc_side 在 pending 窗口（战斗响应/反制/对决开环）用 PIMC 接管。
## 通过轮换 pimc_side 与 first_side，把座位/先手偏差抵消。
##
## godot --headless --path . --script res://tools/pimc_eval.gd -- \
##   --decks=山隐之焰,标准·皎月女神 --games=10 --seed=990000 \
##   --pimc-worlds=4 --budget=80 [--endturn=0]
##
## 输出：每套牌 PIMC 侧胜率 + 分座位 + PIMC 决策数/平均 ms；
## 并写 reports/pimc_eval_<stamp>.md。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const BCPOLICY := preload("res://scripts/BCPolicy.gd")
const DeckModelStore := preload("res://scripts/DeckModelStore.gd")
const PIMC := preload("res://scripts/PIMC.gd")

var args: Dictionary = {}


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


func _find(recs: Array, key: String) -> Dictionary:
	for r_v in recs:
		var r: Dictionary = r_v
		if String(r.get("name", "")).find(key) >= 0:
			return r
	return {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var names: Array = Array(_arg("decks", "山隐之焰,标准 · 皎月女神").split(",", false))
	var games := maxi(1, int(_arg("games", "10")))
	var seed0 := int(_arg("seed", "990000"))
	var worlds := maxi(1, int(_arg("pimc-worlds", "4")))
	var budget := maxi(20, int(_arg("budget", "80")))
	var endturn := _arg("endturn", "0") == "1"
	var pimc_enabled := _arg("pimc", "1") == "1"
	var pending_on := _arg("pending", "1") == "1"
	var attack_on := _arg("attack", "1") == "1"
	var target_on := _arg("target", "1") == "1"
	var main_on := _arg("main", "0") == "1"
	var main_k := maxi(2, int(_arg("main-k", "4")))
	var opp_mode := _arg("opp", "ppo")   # ppo = 同策略镜像；easy = 标准启发式
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace(" ", "_")
	var report_path := "res://reports/pimc_eval_%s.md" % stamp
	var total_g := 0
	var total_pw := 0
	var total_ms := 0
	var total_pdec := 0
	var total_diff := 0
	var total_adec := 0
	var total_ams := 0
	var total_mdiff := 0
	var lines: Array = []
	lines.append("# PIMC 离线配对评估 %s" % stamp)
	lines.append("")
	lines.append("- opp=%s；pimc=%s；pending=%s；attack=%s；main=%s(k=%d)；target=%s；同种子轮换座位/先手" % [
		opp_mode, str(pimc_enabled), str(pending_on), str(attack_on), str(main_on), main_k, str(target_on)])
	lines.append("- worlds=%d budget=%dms endturn=%s games/deck=%d seed=%d" % [
		worlds, budget, str(endturn), games, seed0])
	lines.append("")
	lines.append("| 卡组 | PIMC 胜 | 负 | 平 | 胜率 | 坐先手 | 坐后手 | PIMC待决 | 待决ms | %s | 重排ms | 改选 |" % [
		"主阶段重排" if main_on else "攻击重排"])
	lines.append("|---|---|---|---|---|---|---|---|---|---|---|---|")
	for name_v in names:
		var d: Dictionary = _find(recs, String(name_v))
		if d.is_empty():
			print("PIMC_EVAL 找不到卡组 ", name_v)
			continue
		var pw := 0
		var pl := 0
		var pd := 0
		var pw_first := 0
		var pn_first := 0
		var pw_second := 0
		var pn_second := 0
		var dec := 0
		var ms := 0
		var diff := 0
		var adec := 0
		var ams := 0
		var mdiff := 0
		for gi in range(games):
			var pimc_side := gi % 2
			var first := (gi / 2) % 2
			var seed_v: int = seed0 + gi * 7919 + abs(int(hash(String(name_v)))) % 1000
			var r := _run_one(base, d, seed_v, first, pimc_side,
				worlds, budget, endturn, pimc_enabled, opp_mode,
				attack_on, target_on, main_on, main_k)
			var w := int(r.get("winner", -1))
			dec += int(r.get("pdec", 0))
			ms += int(r.get("ms", 0))
			diff += int(r.get("diff", 0))
			adec += int(r.get("adec", 0))
			ams += int(r.get("ams", 0))
			mdiff += int(r.get("mdiff", 0))
			if w == pimc_side:
				pw += 1
				if first == pimc_side:
					pw_first += 1
				else:
					pw_second += 1
			elif w == 1 - pimc_side:
				pl += 1
			else:
				pd += 1
			if first == pimc_side:
				pn_first += 1
			else:
				pn_second += 1
		var wr := float(pw) / float(maxi(1, pw + pl + pd))
		var wf := float(pw_first) / float(maxi(1, pn_first))
		var ws := float(pw_second) / float(maxi(1, pn_second))
		lines.append("| %s | %d | %d | %d | **%.1f%%** | %.1f%% | %.1f%% | %d | %.2f | %d | %.2f | %d |" % [
			String(d.get("name", name_v)), pw, pl, pd, wr * 100.0,
			wf * 100.0, ws * 100.0, dec, float(ms) / float(maxi(1, dec)),
			adec, float(ams) / float(maxi(1, adec)), mdiff])
		total_g += pw + pl + pd
		total_pw += pw
		total_ms += ms
		total_pdec += dec
		total_diff += diff
		total_adec += adec
		total_ams += ams
		total_mdiff += mdiff
		print("PIMC_EVAL %s: PIMC %d-%d-%d wr=%.3f (first %.3f / second %.3f) pdec=%d diff=%d mdiff=%d" % [
			String(d.get("name", name_v)), pw, pl, pd, wr, wf, ws, dec, diff, mdiff])
	lines.append("")
	lines.append("总计：PIMC 侧 **%d/%d（%.1f%%）**；PIMC 待决 %d（与 PPO 先验不同 %d），平均 %.2fms；主阶段/攻击重排 %d（改选 %d），平均 %.2fms" % [
		total_pw, total_g, 100.0 * float(total_pw) / float(maxi(1, total_g)),
		total_pdec, total_diff, float(total_ms) / float(maxi(1, total_pdec)),
		total_adec, total_mdiff, float(total_ams) / float(maxi(1, total_adec))])
	var f := FileAccess.open(ProjectSettings.globalize_path(report_path), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(lines))
		f.close()
	print("PIMC_EVAL total: %d/%d pdec=%d avg=%.2fms adec=%d aavg=%.2fms mdiff=%d report=%s" % [
		total_pw, total_g, total_pdec,
		float(total_ms) / float(maxi(1, total_pdec)), total_adec,
		float(total_ams) / float(maxi(1, total_adec)), total_mdiff, report_path])
	quit(0)


## 待决收口：pending_counter 必须走 _ai_cycle_decide(actor)；
## 只调 _auto_resolve_pending() 不会推进响应窗（2026-12-07 评估器 stall）。
## 攻击宣言候选：PPO 首选 + 走位候选（去重、最多 4 个）。
func _attack_candidates(sim: Variant, side: int, prior: Dictionary) -> Array:
	var out: Array = [prior]
	var seen := {_act_sig(prior): true}
	for mv_v in sim._ai_move_actions(side, 3):
		var mv: Dictionary = mv_v as Dictionary
		var sig := _act_sig(mv)
		if seen.has(sig):
			continue
		seen[sig] = true
		out.append(mv)
		if out.size() >= 4:
			break
	return out


func _act_sig(a: Dictionary) -> String:
	var t := String(a.get("type", ""))
	match t:
		"move":
			return "move|%d|%d|%d" % [int(a.get("uid", -1)),
				int(a.get("c", -99)), int(a.get("r", -99))]
		"play", "gear", "spell", "ambush_set":
			return "%s|%d" % [t, int(a.get("hi", -1))]
		"empower":
			return "empower|%d|%d" % [int(a.get("uid", -1)), int(a.get("guid", -1))]
	return t


## 待决状态签名：用于识别「应用被拒/没有推进」的空转。
func _pending_sig(sim: Variant) -> String:
	return "%d|%d|%d|%d|%d|%s|%s" % [
		int(sim.pending_actor()),
		(sim.pending_counter as Dictionary).size(),
		(sim.pending_damage as Dictionary).size(),
		(sim.pending_target as Dictionary).size(),
		(sim.spell_chain as Array).size(),
		String(sim.pending_target.get("kind", "")),
		String(sim.pending_counter.get("phase", ""))]


func _settle_pending(sim: Variant) -> void:
	if not sim.pending_counter.is_empty():
		var who := int(sim.pending_counter.get("actor", -1))
		if who >= 0:
			sim._ai_cycle_decide(who)
		else:
			sim.pending_counter = {}
	else:
		sim._auto_resolve_pending()


func _run_one(base: Dictionary, d: Dictionary, seed_v: int, first: int,
		pimc_side: int, worlds: int, budget: int, endturn: bool,
		pimc_enabled: bool = true, opp_mode: String = "ppo",
		attack_on: bool = true, target_on: bool = true,
		main_on: bool = false, main_k: int = 4) -> Dictionary:
	var pending_on := _arg("pending", "1") == "1"
	var custom := {
		"mode": "AI", "format": "normal", "ai_strength": "ppo",
		"deck": d.get("deck", []), "runes": d.get("runes", []),
		"sideboard": d.get("sideboard", []),
		"opp_deck": d.get("deck", []), "opp_runes": d.get("runes", []),
		"opp_hero_id": String(d.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(base,
			String(d.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(d.get("legend", "")),
		"opp_sideboard": d.get("sideboard", []),
		"first_side": first,
		"opp_legend_effect": String(DeckStore.legend_by_id(base,
			String(d.get("legend", ""))).get("effect_id", "")),
	}
	var sim: Variant = SIM.new(base, seed_v, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.ai_strength = "ppo"
	sim.ai_strength_side = ["ppo", "ppo"]
	if opp_mode == "easy":
		sim.ai_strength_side[1 - pimc_side] = "easy"
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.stalemate_limit = 20
	sim.force_attack_after = 8
	sim.new_game(true)
	if String(sim.phase) == "MULLIGAN":
		sim.auto_mulligan(0)
		sim.auto_mulligan(1)
		sim.finish_mulligan()
	if OS.get_environment("PIMC_DEBUG") == "1":
		print("PIMC_DEBUG deck=%s fmt=%s policy_side=%d strength=%s sig=%s path=%s active=%s" % [
			String(d.get("name", "")), sim.format, pimc_side,
			sim.ai_strength_for(pimc_side),
			DeckModelStore.signature_for_side(sim, pimc_side),
			BCPOLICY.path_for_side("ppo", sim, pimc_side),
			str(BCPOLICY.active(sim, pimc_side))])
	var pdec := 0
	var ms := 0
	var diff := 0
	var adec := 0
	var ams := 0
	var mdiff := 0
	var ai_n := 0
	var fb_n := 0
	var guard := 0
	var stuck := 0
	var last_sig := ""
	while int(sim.winner) == -1 and guard < 5000:
		guard += 1
		if OS.get_environment("PIMC_TRACE") == "1" and guard < 200:
			print("TRACE i=%d phase=%s start=%s side=%d pa=%d pc=%d chain=%d ai=%d fb=%d" % [
				guard, String(sim.phase), str(sim.in_start_phase), int(sim.side),
				int(sim.pending_actor()), (sim.pending_counter as Dictionary).size(),
				(sim.spell_chain as Array).size(), ai_n, fb_n])
		var pa := int(sim.pending_actor())
		if pa >= 0:
			# 待决没有推进（应用被拒/索引失效）时不能空转：连续 6 次同状态
			# 就强制让引擎收口。真实游戏里由 hooks 兜底，这里只保评估器稳定。
			var sig := _pending_sig(sim)
			if sig == last_sig:
				stuck += 1
			else:
				stuck = 0
				last_sig = sig
			if stuck >= 6:
				_settle_pending(sim)
				if _pending_sig(sim) == sig:
					sim.pending_counter = {}
					sim.pending_damage = {}
					sim.pending_target = {}
					sim._auto_resolve_pending()
				stuck = 0
				last_sig = ""
				continue
			# PIMC 只接关键战斗决策：响应窗/反制/对决开环 + 战斗伤害分配；
			# 支付/弃牌/普通选目标仍走 PPO，避免把 PIMC 的噪声带进非关键决策。
			var key_pending: bool = not sim.pending_counter.is_empty() \
				or not sim.pending_damage.is_empty() \
				or (target_on and not sim.pending_target.is_empty())
			if pimc_enabled and pending_on and pa == pimc_side and key_pending:
				var prior := BCPOLICY.pick_pending_index(sim, pa)
				var r: Dictionary = PIMC.choose_pending(sim, pa, worlds, budget, prior)
				pdec += 1
				ms += int(r.get("ms", 0))
				var applied := false
				if not r.is_empty():
					if int(r["idx"]) != prior:
						diff += 1
					applied = String(DI.apply(sim, pa, int(r["idx"]))) != "invalid"
				if not applied and prior >= 0:
					applied = String(DI.apply(sim, pa, prior)) != "invalid"
				if not applied:
					_settle_pending(sim)
			elif pa == pimc_side or opp_mode != "easy":
				var idx := BCPOLICY.pick_pending_index(sim, pa)
				if idx >= 0:
					DI.apply(sim, pa, idx)
				else:
					_settle_pending(sim)
			else:
				# 标准启发式对手：待决也交给启发式收口。
				_settle_pending(sim)
			continue
		# 不可枚举待决 / 非主阶段：照 tools/ppo_actor.gd 的收口方式推进，
		# 否则会停在 pending_attack / 对决 / 开始阶段，最后被记成平局。
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty() \
				or not sim.pending_attack.is_empty() or not sim.pending_counter.is_empty() \
				or not sim.pending_repeat_exec.is_empty() \
				or not sim.pending_trash_replay.is_empty() \
				or not sim.pending_alt_play.is_empty() \
				or not sim.pending_blade_ready.is_empty() \
				or not sim.pending_wrist_choice.is_empty() \
				or not sim.pending_echo_repeat.is_empty():
			if not sim.pending_counter.is_empty():
				var who := int(sim.pending_counter.get("actor", int(sim.side)))
				if who >= 0:
					sim._ai_cycle_decide(who)
				else:
					sim.pending_counter = {}
			else:
				sim._auto_resolve_pending()
			continue
		if String(sim.phase) == "MULLIGAN":
			sim.auto_mulligan(0)
			sim.auto_mulligan(1)
			sim.finish_mulligan()
			continue
		# 不直接按 phase != MAIN 结束回合：第二家回合开始时 phase 可能是
		# 上一窗口残留的 closed，会把整个后手回合跳掉。主阶段逻辑自己会 end。
		var side := int(sim.side)
		if endturn and side == pimc_side and String(sim.phase) == "MAIN":
			var et: Dictionary = PIMC.should_end_turn(sim, side, worlds, budget)
			if not et.is_empty() and not bool(et.get("end", true)):
				# PIMC 说不要结束：用启发式的非 end 动作兜底（v1 只验证方向）。
				var ha: Dictionary = sim.plan_action(side)
				if String(ha.get("type", "")) != "end":
					var hk: String = String(sim.apply_action(ha))
					if hk == "end":
						sim.end_turn()
					continue
		var a: Dictionary
		if side == pimc_side or opp_mode != "easy":
			a = BCPOLICY.pick(sim, side)
			if a.is_empty():
				fb_n += 1
				a = sim.plan_action(side)
			else:
				ai_n += 1
		else:
			a = sim.plan_action(side)
		# 主阶段 PIMC：PPO top-k 候选 + 信念世界回放；main_on 时替代攻击重排。
		if pimc_enabled and side == pimc_side and main_on \
				and String(sim.phase) == "MAIN":
			var rng_state: int = sim.rng.state
			var full: Array = sim.enumerate_actions(side)
			sim.rng.state = rng_state
			var main_cands: Array = BCPOLICY.top_actions(sim, side, main_k)
			var has_end := false
			for cv in main_cands:
				if String((cv as Dictionary).get("type", "")) == "end":
					has_end = true
					break
			if not has_end:
				for fv in full:
					if String((fv as Dictionary).get("type", "")) == "end":
						main_cands.append({"type": "end"})
						break
			if main_cands.size() > 1:
				var mr: Dictionary = PIMC.choose_main(sim, side, main_cands, 0, worlds, budget)
				adec += 1
				ams += int(mr.get("ms", 0))
				if not mr.is_empty():
					if int(mr["idx"]) != 0:
						mdiff += 1
					a = main_cands[int(mr["idx"])] as Dictionary
		# 攻击宣言重排：PIMC 用信念采样世界比较「PPO 首选 + 走位候选」。
		if pimc_enabled and side == pimc_side and attack_on and not main_on \
				and String(sim.phase) == "MAIN":
			var cands := _attack_candidates(sim, side, a)
			if cands.size() > 1:
				var rr: Dictionary = PIMC.choose_main(sim, side, cands, 0, worlds, budget)
				adec += 1
				ams += int(rr.get("ms", 0))
				if not rr.is_empty():
					a = cands[int(rr["idx"])] as Dictionary
		var kind: String = String(sim.apply_action(a))
		if kind == "end" and int(sim.side) == side and int(sim.winner) == -1:
			# apply_action 返回 end 时可能已经切边；只有仍在本侧才补 end_turn，
			# 否则会把下一家的整个回合结束掉（2026-12-07 评估器后手 0 动作的根因）。
			sim.end_turn()
	if OS.get_environment("PIMC_DEBUG") == "1":
		print("PIMC_DEBUG_END deck=%s winner=%d ai_main=%d fallback=%d pdec=%d guard=%d score=%d:%d" % [
			String(d.get("name", "")), int(sim.winner), ai_n, fb_n, pdec, guard,
			int(sim.ps[0]["score"]), int(sim.ps[1]["score"])])
		if int(sim.winner) == -1:
			print("PIMC_STALL phase=%s side=%d pa=%d pc=%s chain=%d duel=%s combat=%s pcs=%s patk=%s pdmg=%s pt=%s pbat=%d" % [
				String(sim.phase), int(sim.side), int(sim.pending_actor()),
				str(sim.pending_counter.keys()), (sim.spell_chain as Array).size(),
				str(sim.duel_active), str(sim._combat_active),
				str(sim.pending_combat_showdown.keys()), str(sim.pending_attack.keys()),
				str(sim.pending_damage.keys()),
				String(sim.pending_target.get("kind", "")),
				(sim.pending_battles as Array).size()])
	if int(sim.winner) == -1:
		# 超时/平局：按比分判，仍算平局记录。
		return {"winner": -1, "pdec": pdec, "ms": ms, "diff": diff, "guard": guard,
			"adec": adec, "ams": ams, "mdiff": mdiff}
	return {"winner": int(sim.winner), "pdec": pdec, "ms": ms, "diff": diff,
		"guard": guard, "adec": adec, "ams": ams, "mdiff": mdiff}