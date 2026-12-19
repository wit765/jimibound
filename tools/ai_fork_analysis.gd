extends SceneTree
## 决策点分裂分析：自动对局在决策点分裂成多条线，用结局反推决策是否正确。
##
##   1. 跑一局参考对局（同种子确定性），记录每一步动作
##   2. 选 K 个决策点；在每点上用 enumerate_actions 枚举所有可行动作
##   3. 每个候选：开一局新模拟、同种子重放前缀 → 应用候选动作 → 让 AI 打完
##      （重放保证分叉时局面与参考局完全一致；rng 流也一致）
##   4. 按结局打分：己方胜 +1000 / 负 -1000，加比分差与终盘战场战力差
##   5. 报告每点「哪个决策才是对的」以及 AI 实际选择是否一致
##
## 用法：godot --headless --path . --script res://tools/ai_fork_analysis.gd
##      （可选环境变量 FORK_SEED / FORK_POINTS 覆盖默认 33 / 5）
const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")

const VALUE_WIN := 1000.0


func _new_sim(bundle: Dictionary, seed_v: int) -> Variant:
	var sim: Variant = BattleSim.new(bundle, seed_v, {"mode": "AI"})
	if sim.phase == "MULLIGAN":
		sim.mulligan(0, [])
		sim.auto_mulligan(1)
		sim.finish_mulligan()
	return sim


## 重放前缀（记录的动作序列，含 end），返回模拟器实例。
func _replay(bundle: Dictionary, seed_v: int, prefix: Array) -> Variant:
	var sim: Variant = _new_sim(bundle, seed_v)
	for a in prefix:
		if sim.winner != -1:
			break
		sim.apply_action(a)
		if String(a.get("type", "")) != "end":
			sim._auto_resolve_pending()
	return sim


## 应用动作后让 AI 打完整局，返回评估值与摘要。
func _finish_line(sim, s: int) -> Dictionary:
	var guard := 0
	while sim.winner == -1 and guard < 30 * 60:
		guard += 1
		var a: Dictionary = sim.plan_action(sim.side)
		if String(a.get("type", "")) == "end":
			sim.end_turn()
		else:
			sim.apply_action(a)
			sim._auto_resolve_pending()
	var sd := int(sim.ps[s]["score"]) - int(sim.ps[1 - s]["score"])
	var might_mine := 0
	var might_foe := 0
	for u in sim.units:
		var um := int(sim._eff_might(u))
		if int(u["side"]) == s:
			might_mine += um
		else:
			might_foe += um
	var v := VALUE_WIN if int(sim.winner) == s else -VALUE_WIN
	v += float(sd) * 10.0
	v += float(might_mine - might_foe) * 0.5
	return {"value": v, "win": int(sim.winner) == s, "score": sd,
		"showdowns": int(sim.stat_showdowns), "turn": int(sim.turn)}


func _describe(sim, a: Dictionary) -> String:
	match String(a.get("type", "?")):
		"play":
			return "出「%s」" % _hand_name(sim, a)
		"spell":
			var nm2 := _hand_name(sim, a)
			if int(a.get("uid", -1)) >= 0:
				var tu: Dictionary = sim.unit_by_id(int(a["uid"]))
				if not tu.is_empty():
					nm2 += " →「%s」" % sim.card_name(String(tu["cid"]))
			return "施放「%s」" % nm2
		"gear":
			return "装备「%s」" % _hand_name(sim, a)
		"ambush_set":
			return "待命「%s」" % _hand_name(sim, a)
		"move":
			var uid := int(a["uid"])
			var un: Dictionary = sim.unit_by_id(uid)
			var bf: int = sim.bf_of(int(a["c"]), int(a["r"]))
			var dest := "基地" if bf < 0 else ("战场A" if bf == 0 else ("战场B" if bf == 1 else "巢穴"))
			var nm := "?"
			if not un.is_empty():
				nm = sim.card_name(String(un["cid"]))
			return "「%s」移动→%s" % [nm, dest]
		"end":
			return "结束回合"
	return String(a.get("type", "?"))


func _hand_name(sim, a: Dictionary) -> String:
	var p: Dictionary = sim.ps[s_eval]
	var hi := int(a["hi"])
	var hand: Array = p["hand"]
	if hi < 0 or hi >= hand.size():
		return "?"
	return sim.card_name(String(hand[hi]))

var s_eval := 0


func _init() -> void:
	var seed_v := 33
	var max_points := 5
	var os_env := OS.get_environment("FORK_SEED")
	if os_env != "":
		seed_v = int(os_env)
	var env_pts := OS.get_environment("FORK_POINTS")
	if env_pts != "":
		max_points = int(env_pts)
	var bundle: Dictionary = CardDB.bundle_of("OGN")

	# ---- 1. 参考对局：记录每步动作 ----
	var sim: Variant = _new_sim(bundle, seed_v)
	var record: Array = []
	var guard := 0
	while sim.winner == -1 and guard < 30 * 60:
		guard += 1
		var a: Dictionary = sim.plan_action(sim.side)
		record.append({"a": a, "side": int(sim.side), "turn": int(sim.turn)})
		if String(a.get("type", "")) == "end":
			sim.end_turn()
		else:
			sim.apply_action(a)
			sim._auto_resolve_pending()
	print("参考局 seed=%d → 胜者=%s 回合=%d 比分=%s 步数=%d" % [
		seed_v, ("P0" if int(sim.winner) == 0 else "P1"), int(sim.turn),
		str([int(sim.ps[0]["score"]), int(sim.ps[1]["score"])]), record.size()])

	# ---- 2. 选决策点：非 end 动作里均匀取样 ----
	var cand_steps: Array = []
	for i in range(record.size()):
		if String((record[i] as Dictionary)["a"].get("type", "")) != "end":
			cand_steps.append(i)
	var points: Array = []
	for k in range(max_points):
		var idx := int(float(cand_steps.size()) * float(k + 1) / float(max_points + 1.0))
		idx = clampi(idx, 0, cand_steps.size() - 1)
		var step: int = cand_steps[idx]
		if not points.has(step):
			points.append(step)

	# ---- 3. 逐点分裂评估 ----
	var agree := 0
	var total := 0
	for pi in range(points.size()):
		var step: int = points[pi]
		var meta: Dictionary = record[step]
		var s: int = int(meta["side"])
		s_eval = s
		var prefix: Array = []
		for i in range(step):
			prefix.append((record[i] as Dictionary)["a"])
		# 枚举候选（在独立重放模拟上做，避免污染参考局 rng 流）
		var enum_sim: Variant = _replay(bundle, seed_v, prefix)
		var cands: Array = (enum_sim as Object).enumerate_actions(s)
		if cands.size() < 2:
			continue
		# 每个候选一条分叉线（描述在分叉前取——打完整局后手牌/单位已变，名字会丢）
		var lines: Array = []
		for c in cands:
			var act: Dictionary = c
			var fsim: Variant = _replay(bundle, seed_v, prefix)
			var desc := _describe(fsim, act)
			if String(act.get("type", "")) == "end":
				(fsim as Object).end_turn()
			else:
				(fsim as Object).apply_action(act)
				(fsim as Object)._auto_resolve_pending()
			var res: Dictionary = _finish_line(fsim, s)
			res["act"] = act
			res["desc"] = desc
			res["is_ref"] = false
			lines.append(res)
		# AI 实际选择的那条线（= 参考局自身延续）
		var ref_act: Dictionary = meta["a"]
		var rsim: Variant = _replay(bundle, seed_v, prefix)
		var rdesc := _describe(rsim, ref_act)
		if String(ref_act.get("type", "")) == "end":
			(rsim as Object).end_turn()
		else:
			(rsim as Object).apply_action(ref_act)
			(rsim as Object)._auto_resolve_pending()
		var rres: Dictionary = _finish_line(rsim, s)
		rres["act"] = ref_act
		rres["desc"] = rdesc
		rres["is_ref"] = true
		lines.append(rres)
		# 排名
		lines.sort_custom(func(x, y): return float(x["value"]) > float(y["value"]))
		var best: Dictionary = lines[0]
		var ref_line: Dictionary = {}
		for ln in lines:
			if bool(ln["is_ref"]):
				ref_line = ln
		var ref_best: bool = absf(float(ref_line["value"]) - float(best["value"])) < 0.5
		total += 1
		if ref_best:
			agree += 1
		print("—— 决策点 #%d · 回合 %d · P%d · 候选 %d 条" % [
			pi + 1, int(meta["turn"]), s, lines.size()])
		for i2 in range(mini(6, lines.size())):
			var ln2: Dictionary = lines[i2]
			print("   %s %s → %s 比分差 %+d 回合 %d 价值 %+.0f%s" % [
				"★" if i2 == 0 else "  ",
				("（AI 实际）" if bool(ln2["is_ref"]) else "        "),
				String(ln2["desc"]),
				int(ln2["score"]), int(ln2["turn"]), float(ln2["value"]),
				"  胜" if bool(ln2["win"]) else "  负"])
		if lines.size() > 6:
			print("   ……其余 %d 条略" % [lines.size() - 6])
		if ref_best:
			print("   ✓ AI 实际选择即为最优（价值 %+.0f）" % float(ref_line["value"]))
		else:
			print("   ✗ 最优应为「%s」（价值 %+.0f），AI 实际「%s」仅 %+.0f，差 %.0f" % [
				String(best["desc"]), float(best["value"]),
				String(ref_line["desc"]), float(ref_line["value"]),
				float(best["value"]) - float(ref_line["value"])])
	if total > 0:
		print("==== 一致率 %d/%d（AI 实际选择=分裂最优） ====" % [agree, total])
	else:
		print("==== 未找到可分裂的决策点 ====")
	quit(0)
