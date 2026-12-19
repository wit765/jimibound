extends SceneTree
## 反事实样本生成：在同一个局面（同 seed、同决策序号）枚举候选动作，
## 每条候选同种子重放打完整局，记录「选这个动作之后的胜负」。
##
## 与 split_eval.gd 的区别：
##   · 不同 seed 的样本各自成行，不按「候选序号」跨局面聚合；
##   · 行里带每个候选的 43 维特征，可直接训练打分器；
##   · 候选选择保证动作类型多样（启发式选择 + 不同类型 + 兜底补位）。
##
## godot --headless --path . --script res://tools/split_batch.gd -- \
##   --a=虚空之女 --b=腕豪 --side=0 --samples=20 --top=3 --seed=80000 \
##   --out=res://data/cf/split_0.jsonl
##
## 每行一个局面：
## {"a":"ogn-247-298","b":"ogn-269-298","side":0,"seed":80000,"first":0,"at":7,"turn":5,
##  "cands":[{"f":[...],"win":1,"diff":+3,"heur":true,"desc":"..."}...]}

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const PolicyScorer := preload("res://scripts/PolicyScorer.gd")
const LlmPilot := preload("res://scripts/LlmPilot.gd")

var args: Dictionary = {}
var bundle: Dictionary
var da: Dictionary
var db: Dictionary
var lid_a := ""
var lid_b := ""


func _arg(n: String, d: String) -> String:
	return String(args.get(n, d))


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	da = _find(recs, _arg("a", ""))
	db = _find(recs, _arg("b", ""))
	if da.is_empty() or db.is_empty():
		printerr("SPLIT_BATCH 找不到卡组 a=%s b=%s" % [_arg("a", ""), _arg("b", "")])
		quit(2)
		return
	lid_a = String(da.get("legend", ""))
	lid_b = String(db.get("legend", ""))
	bundle = DeckStore.legend_bundle(base, lid_a, String(da.get("hero", "")), "wild")
	var side := int(_arg("side", "0")) & 1
	var samples := maxi(1, int(_arg("samples", "20")))
	var top := maxi(2, mini(5, int(_arg("top", "3"))))
	var seed0 := int(_arg("seed", "80000"))
	var at_min := maxi(2, int(_arg("at_min", "4")))
	var at_max := maxi(at_min, int(_arg("at_max", "16")))
	var first_mode := _arg("first", "alt")
	var out_path := _arg("out", "res://data/cf/split.jsonl")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_path).get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		printerr("SPLIT_BATCH 无法写 ", out_path)
		quit(2)
		return
	var rows := 0
	var skipped := 0
	for i in range(samples):
		var sd_seed := seed0 + i
		var first := (i % 2) if first_mode == "alt" else (int(first_mode) & 1)
		var at := at_min + (i * 7) % (at_max - at_min + 1)
		var state: Dictionary = _reach(sd_seed, first, side, at)
		if state.is_empty():
			skipped += 1
			continue
		var cands: Array = state["cands"]
		var row: Dictionary = {
			"a": lid_a, "b": lid_b, "side": side, "seed": sd_seed, "first": first,
			"at": at, "turn": int(state["turn"]),
			"cands": [],
		}
		var roll := maxi(1, int(_arg("rollouts", "1")))
		for ci in range(cands.size()):
			var c: Dictionary = cands[ci]
			var act: Dictionary = c["act"]
			var wins := 0
			var diff_sum := 0
			for ri in range(roll):
				# 续局种子：只影响分支之后的随机性；**不含候选序号**，
				# 让同一局面的不同候选共享同一组续局种子（配对比较，方差更低）。
				var cont_seed := (sd_seed * 7919 + at * 104729
					+ ri * 15485863) & 0x7fffffff
				var r: Dictionary = _replay(sd_seed, first, side, at, act, cont_seed if roll > 1 else -1)
				if int(r["winner"]) == side:
					wins += 1
				diff_sum += int(r["diff"])
			var rr: Dictionary = {
				"f": Array(c["f"]), "win": float(wins) / float(roll),
				"diff": float(diff_sum) / float(roll), "n": roll,
				"heur": bool(c["heur"]), "desc": String(c["desc"]),
			}
			(row["cands"] as Array).append(rr)
		f.store_line(JSON.stringify(row))
		rows += 1
	f.close()
	print("SPLIT_BATCH done side=%d samples=%d rows=%d skipped=%d out=%s" % [
		side, samples, rows, skipped, out_path])
	quit(0)


func _find(recs: Array, key: String) -> Dictionary:
	if key == "":
		return {}
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _custom() -> Dictionary:
	# 反事实样本默认双方普通档；--actor_strength=learned 时让「被采样的一侧」
	# 用当前学习型权重走完前缀与续局（on-policy / DAgger 式数据）。
	var actor_strength := _arg("actor_strength", "normal")
	var side := int(_arg("side", "0")) & 1
	return {
		"mode": "AI", "format": "wild", "ai_strength": "normal",
		"ai_strength0": actor_strength if side == 0 else "normal",
		"ai_strength1": actor_strength if side == 1 else "normal",
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"sideboard": da.get("sideboard", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(bundle, lid_b).get("name", "")),
		"opp_legend_id": lid_b,
		"opp_sideboard": db.get("sideboard", []),
		"opp_legend_effect": String(DeckStore.legend_by_id(bundle, lid_b).get("effect_id", "")),
	}


func _mk(seed_v: int, first: int) -> Variant:
	var sim: Variant = SIM.new(bundle, seed_v, _custom())
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.first_side = first
	sim.new_game(true)
	return sim


## 推进一步；返回 false 表示对局卡住/结束。
func _step(sim: Variant) -> bool:
	if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
			or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
		sim._auto_resolve_pending()
		return true
	if not sim.pending_counter.is_empty():
		var who := int(sim.pending_counter.get("actor", int(sim.side)))
		if who >= 0:
			sim._ai_cycle_decide(who)
		else:
			sim.pending_counter = {}
		return true
	if String(sim.phase) == "MULLIGAN":
		sim.auto_mulligan(0)
		sim.auto_mulligan(1)
		sim.finish_mulligan()
		return true
	if String(sim.phase) != "MAIN":
		sim.end_turn()
		return true
	var sd := int(sim.side)
	var a: Dictionary = sim.plan_action(sd)
	var kind: String = sim.apply_action(a)
	if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
		sim.end_turn()
	return true


## 打到 side 的第 at 个决策点，返回该点候选（含特征/描述）。
func _reach(seed_v: int, first: int, side: int, at: int) -> Dictionary:
	var sim: Variant = _mk(seed_v, first)
	var n := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < 5000:
		guard += 1
		var sd := int(sim.side)
		# 决策点只在 MAIN 且轮到 side、没有待决交互时成立（与 selfplay 口径一致）。
		if String(sim.phase) == "MAIN" and sd == side \
				and sim.pending_target.is_empty() and sim.pending_discard.is_empty() \
				and sim.pending_peek.is_empty() and sim.pending_extra_cost.is_empty() \
				and sim.pending_counter.is_empty():
			if n == at:
				return _collect(sim, side)
			n += 1
		if not _step(sim):
			break
	return {}


func _collect(sim: Variant, side: int) -> Dictionary:
	var acts: Array = sim.enumerate_actions(side)
	if acts.is_empty():
		return {}
	var heur: Dictionary = sim._plan_action_heuristic(side)
	var heur_key := _akey(heur)
	var chosen: Array = []
	var seen_types: Dictionary = {}
	for a_v in acts:
		var av: Dictionary = a_v
		if _akey(av) == heur_key:
			chosen.append(av)
			seen_types[String(av.get("type", ""))] = true
			break
	var top := maxi(2, mini(5, int(_arg("top", "3"))))
	for a_v2 in acts:
		var av2: Dictionary = a_v2
		if chosen.size() >= top:
			break
		var t := String(av2.get("type", ""))
		if seen_types.has(t) or _has_act(chosen, av2):
			continue
		chosen.append(av2)
		seen_types[t] = true
	for a_v3 in acts:
		var av3: Dictionary = a_v3
		if chosen.size() >= top:
			break
		if not _has_act(chosen, av3):
			chosen.append(av3)
	var out: Array = []
	for a_v4 in chosen:
		var av4: Dictionary = a_v4
		out.append({
			"act": av4,
			"heur": _akey(av4) == heur_key,
			"f": PolicyScorer.features(sim, side, av4, _akey(av4) == heur_key),
			"desc": LlmPilot.describe(sim, side, av4),
		})
	return {"turn": int(sim.turn), "cands": out}


func _replay(seed_v: int, first: int, side: int, at: int, branch: Dictionary,
		cont_seed: int = -1) -> Dictionary:
	var sim: Variant = _mk(seed_v, first)
	var n := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < 5000:
		guard += 1
		var sd := int(sim.side)
		if String(sim.phase) == "MAIN" and sd == side \
				and sim.pending_target.is_empty() and sim.pending_discard.is_empty() \
				and sim.pending_peek.is_empty() and sim.pending_extra_cost.is_empty() \
				and sim.pending_counter.is_empty():
			if n == at:
				var kind_b: String = sim.apply_action(branch)
				if kind_b == "end" and int(sim.side) == sd and int(sim.winner) == -1:
					sim.end_turn()
				# 分支之后换随机流：同局面、不同续局，用来给候选胜率去噪。
				if cont_seed >= 0:
					sim.rng.seed = cont_seed
				n += 1
				continue
			n += 1
		_step(sim)
	return {
		"winner": int(sim.winner),
		"diff": int(sim.ps[side]["score"]) - int(sim.ps[1 - side]["score"]),
	}


func _akey(a: Dictionary) -> String:
	return "%s|%d|%d|%d|%d|%d" % [String(a.get("type", "")), int(a.get("hi", -1)),
		int(a.get("uid", -1)), int(a.get("c", -99)), int(a.get("r", -99)),
		int(a.get("col", -99))]


func _has_act(arr: Array, a: Dictionary) -> bool:
	var k := _akey(a)
	for x in arr:
		if _akey(x as Dictionary) == k:
			return true
	return false