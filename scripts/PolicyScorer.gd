extends RefCounted
## 学习型打分器：给「局面 + 候选动作」打分，用于替代/兜底启发式。
##
## 训练：tools/selfplay.gd 产出 JSONL → tools/train_policy.js 训练逻辑回归
## → data/policy/<legend_id>.json。推理在纯 GDScript（<1ms/步），不依赖 GPU。
##
## 动作候选永远来自 sim.enumerate_actions()，打分只负责排序 → 不会产生非法动作。

const FEATURE_DIM := 72
const POLICY_DIR := "res://data/policy/"

## 评估时可切权重目录（环境变量 POLICY_DIR，例如 res://data/policy_bc/）。
static func policy_dir() -> String:
	var e := OS.get_environment("POLICY_DIR")
	return e if e != "" else POLICY_DIR

static var _cache: Dictionary = {}   # legend_id -> {"w": PackedFloat32Array} 或 {}


## 这一侧当前有没有可用权重（按传奇 id 区分）。
static func model_for(sim: Variant, s: int) -> Variant:
	var lid := _legend_id_for(sim, s)
	if lid == "":
		return null
	if _cache.has(lid):
		return _cache[lid]
	var path := policy_dir() + lid + ".json"
	var w: Variant = null
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if typeof(parsed) == TYPE_DICTIONARY:
				var dict: Dictionary = parsed
				var mlp: Array = dict.get("layers", [])
				if not mlp.is_empty():
					# MLP：layers[{w:[[out][in]], b:[out]}]，首层输入必须匹配特征维度。
					var first: Dictionary = mlp[0]
					var fw: Array = first.get("w", [])
					if not fw.is_empty() and (fw[0] as Array).size() == FEATURE_DIM:
						w = {"layers": mlp}
				else:
					var arr: Array = dict.get("w", [])
					if arr.size() == FEATURE_DIM:
						var pf := PackedFloat32Array()
						for x in arr:
							pf.append(float(x))
						w = pf
	_cache[lid] = w
	return w


## 是否接管这一侧的决策（简单难度不接管；没权重不接管）。
static func active(sim: Variant, s: int) -> bool:
	# 只有「学习型」档位才用权重；其它档位保持启发式/LLM 的可预期行为。
	if String(sim.ai_strength_for(s)) != "learned":
		return false
	return model_for(sim, s) != null


## 从候选动作里挑最高分；没有权重/没有候选返回 {}。
static func pick(sim: Variant, s: int, actions: Array) -> Dictionary:
	var w: Variant = model_for(sim, s)
	if w == null or actions.is_empty():
		return {}
	# 只让学习型在训练覆盖的回合段接管（env POLICY_MIN_TURN / POLICY_MAX_TURN）。
	var lo := int(OS.get_environment("POLICY_MIN_TURN"))
	var hi := int(OS.get_environment("POLICY_MAX_TURN"))
	if lo > 0 and int(sim.turn) < lo:
		return {}
	if hi > 0 and int(sim.turn) > hi:
		return {}
	var heur: Dictionary = sim._plan_action_heuristic(s)
	# 候选集对齐（env POLICY_TOP）：训练时每个局面只见过「启发式 + 类型多样 + 补位」
	# 的 2–3 个候选；推理若对全部候选打分，可能选中训练中从未验证过的动作。
	var cand: Array = actions
	var top := int(OS.get_environment("POLICY_TOP"))
	if top > 0 and actions.size() > top:
		cand = _select_like_training(actions, heur, top)
	var best := -1
	var best_v := -1e30
	var h_idx := -1
	var h_v := 0.0
	var vals: Array = []
	for i in range(cand.size()):
		var act := cand[i] as Dictionary
		var same := _same_action(act, heur)
		var v := score(w, features(sim, s, act, same))
		vals.append(v)
		if same and h_idx < 0:
			h_idx = i
			h_v = v
		if v > best_v:
			best_v = v
			best = i
	# 反冻结护栏：启发式还有事可做时，策略不许提前收手。
	# 启发式的「结束回合」是穷举完出牌/法术/装备/移动后的兜底；训练型若在
	# 启发式有动作时也判 end，就会整回合不出牌（2026-11-18 战报：T4-T7 连续
	# 冻结，手牌里的卡莎一直打不出去）。策略只在启发式同样收手时才允许 end。
	if best >= 0 and String((cand[best] as Dictionary).get("type", "")) == "end" \
			and String(heur.get("type", "end")) != "end":
		return heur
	# 置信护栏（env POLICY_MARGIN，单位=候选分数的标准差）：
	# 只有学习型比启发式动作高出 margin·σ 才推翻启发式，否则保持启发式。
	var margin := float(OS.get_environment("POLICY_MARGIN"))
	if margin > 0.0 and h_idx >= 0 and best != h_idx:
		var mean := 0.0
		for v in vals:
			mean += float(v)
		mean /= float(vals.size())
		var var_s := 0.0
		for v in vals:
			var_s += (float(v) - mean) * (float(v) - mean)
		var std := sqrt(var_s / float(vals.size()))
		if std <= 0.0 or best_v - h_v < margin * std:
			return cand[h_idx] as Dictionary
	return cand[best] as Dictionary if best >= 0 else {}


## 与训练样本一致的候选集：启发式动作 → 其他动作类型各取一个 → 补位到 top。
static func _select_like_training(actions: Array, heur: Dictionary, top: int) -> Array:
	var out: Array = []
	var seen_types: Dictionary = {}
	var hk := _act_key(heur)
	for a_v in actions:
		if _act_key(a_v as Dictionary) == hk:
			out.append(a_v)
			seen_types[String((a_v as Dictionary).get("type", ""))] = true
			break
	for a_v2 in actions:
		if out.size() >= top:
			break
		var av: Dictionary = a_v2
		var t := String(av.get("type", ""))
		if seen_types.has(t):
			continue
		out.append(av)
		seen_types[t] = true
	for a_v3 in actions:
		if out.size() >= top:
			break
		var a3: Dictionary = a_v3
		var dup := false
		for x in out:
			if _act_key(x as Dictionary) == _act_key(a3):
				dup = true
				break
		if not dup:
			out.append(a3)
	return out


static func _act_key(a: Dictionary) -> String:
	var sk := a.get("skill", {}) as Dictionary
	return "%s|%d|%d|%d|%d|%d|%s|%s|%s" % [String(a.get("type", "")),
		int(a.get("hi", -1)), int(a.get("uid", -1)),
		int(a.get("c", -99)), int(a.get("r", -99)), int(a.get("col", -99)),
		String(sk.get("source_cid", "")), String(sk.get("op", "")),
		str(sk.get("n", ""))]


## 打分：线性权重（PackedFloat32Array）或 MLP（{layers:[{w,b}]}）共用入口。
static func score(model: Variant, f: PackedFloat32Array) -> float:
	if model is Dictionary:
		return _forward_mlp(model["layers"] as Array, f)
	return dot(model as PackedFloat32Array, f)


static func _forward_mlp(layers: Array, f: PackedFloat32Array) -> float:
	var x: Array = []
	for v in f:
		x.append(float(v))
	for li in range(layers.size()):
		var L: Dictionary = layers[li]
		var W: Array = L.get("w", [])
		var B: Array = L.get("b", [])
		var out: Array = []
		var last := li == layers.size() - 1
		for o in range(W.size()):
			var row: Array = W[o]
			var z := float(B[o]) if o < B.size() else 0.0
			for i in range(mini(row.size(), x.size())):
				z += float(row[i]) * float(x[i])
			out.append(z if last else maxf(0.0, z))
		x = out
	return float(x[0]) if not x.is_empty() else 0.0


static func dot(w: PackedFloat32Array, f: PackedFloat32Array) -> float:
	var sum := 0.0
	for i in range(mini(w.size(), f.size())):
		sum += w[i] * f[i]
	return sum


## 特征：局面 ~20 维 + 动作 ~10 维。生成与推理共用同一份实现。
static func features(sim: Variant, s: int, a: Dictionary, is_pick: bool = false) -> PackedFloat32Array:
	var f := PackedFloat32Array()
	f.resize(FEATURE_DIM)
	var me := int(sim.ps[s]["score"])
	var foe := int(sim.ps[1 - s]["score"])
	f[0] = 1.0
	f[1] = float(me) / 8.0
	f[2] = float(foe) / 8.0
	f[3] = float(me - foe) / 8.0
	f[4] = float(sim.turn) / 20.0
	f[5] = float((sim.ps[s]["hand"] as Array).size()) / 7.0
	f[6] = float((sim.ps[1 - s]["hand"] as Array).size()) / 7.0
	f[7] = float(sim.ready_runes(s)) / 12.0
	f[8] = float(sim.ready_runes(1 - s)) / 12.0
	# 两处战场：单位数 / 总战力 / 控制
	for b in range(2):
		f[9 + b * 3] = float(sim.units_in_bf(s, b).size()) / 4.0
		f[10 + b * 3] = float(_might_sum(sim, s, b)) / 12.0
		f[11 + b * 3] = float(sim.units_in_bf(1 - s, b).size()) / 4.0
	f[15] = _ctrl_val(sim, s, 0)
	f[16] = _ctrl_val(sim, s, 1)
	# 基地后备
	var base_n := 0
	for u in sim.units:
		if int(u["side"]) == s and int(sim.bf_of(int(u["col"]), int(u["row"]))) < 0:
			base_n += 1
	f[17] = float(base_n) / 4.0
	f[18] = float(sim.win_score() - me) / 8.0
	f[19] = 0.0
	if String(a.get("type", "")) == "play":
		var pb := 0 if int(a.get("col", 0)) < 3 else 1
		f[19] = float(_enemy_might_at(sim, s, pb)) / 12.0
	# 动作类型 one-hot（20..25）
	var t := String(a.get("type", "end"))
	f[20] = 1.0 if t == "play" else 0.0
	f[21] = 1.0 if t == "spell" else 0.0
	f[22] = 1.0 if t == "move" else 0.0
	f[23] = 1.0 if t == "gear" else 0.0
	f[24] = 1.0 if t == "ambush_set" else 0.0
	f[25] = 1.0 if t == "end" else 0.0
	# 动作属性
	var cost := 0.0
	var might := 0.0
	var hi := int(a.get("hi", -1))
	var hand: Array = sim.ps[s]["hand"]
	if hi >= 0 and hi < hand.size():
		var c: Dictionary = sim.cards.get(String(hand[hi]), {})
		cost = float(c.get("energy", 0))
		might = float(c.get("might", 0))
	elif t == "move":
		might = float(_uid_might(sim, int(a.get("uid", -1))))
	elif t == "unit_skill":
		# 技能费用（符能按 1.5 折算）与发起单位当前战力，帮助打分器区分技能收益。
		var skf := a.get("skill", {}) as Dictionary
		var skc := skf.get("cost", {}) as Dictionary
		cost = float(int(skc.get("energy", 0))) \
			+ float(int(skc.get("power", 0))) * 1.5
		might = float(_uid_might(sim, int(a.get("uid", -1))))
	f[26] = cost / 8.0
	f[27] = might / 8.0
	var tb := -1
	if t == "move":
		tb = int(sim.bf_of(int(a.get("c", 0)), int(a.get("r", 0))))
	elif t == "play":
		tb = 0 if int(a.get("col", 0)) < 3 else 1
	f[28] = float(tb) + 1.0 if tb >= 0 else 0.0
	# 战斗余量
	var margin := 0.0
	if t == "move" and tb >= 0:
		margin = float(_my_might_at(sim, s, tb) + _uid_might(sim, int(a.get("uid", -1)))
			- _enemy_might_at(sim, s, tb))
	f[29] = margin / 10.0
	# 30 = 是否启发式会选的同一动作（混合特征）
	f[30] = 1.0 if is_pick else 0.0
	# 31..38 = 动作卡牌身份哈希
	var acard := ""
	if hi >= 0 and hi < hand.size():
		acard = String(hand[hi])
	elif t == "move" or t == "unit_skill":
		var mu: Dictionary = _unit_by_uid(sim, int(a.get("uid", -1)))
		if not mu.is_empty():
			acard = String(mu.get("cid", ""))
	if acard != "":
		f[31 + absi(acard.hash()) % 8] = 1.0
	# 39..42 = 目标（法术指定单位 / 移动单位）
	var tu: Dictionary = _unit_by_uid(sim, int(a.get("uid", -1)))
	if not tu.is_empty():
		f[39] = float(sim._eff_might(tu)) / 10.0
		f[40] = 1.0 if int(sim.bf_of(int(tu["col"]), int(tu["row"]))) >= 0 else 0.0
		f[41] = 1.0 if int(tu["side"]) == s else -1.0
		f[42] = 1.0 if bool(tu.get("fleeting", false)) else 0.0
	# ---------- v2：结构特征（43–71），补充「手牌构成 / 单位明细 / 符文 / 节奏」 ----------
	var p2h: Dictionary = sim.ps[s]
	var p2f: Dictionary = sim.ps[1 - s]
	var my_hand: Array = p2h["hand"]
	var c_low := 0
	var c_mid := 0
	var c_high := 0
	var n_spell := 0
	var n_unit := 0
	var max_hand_might := 0
	var hand_energy := 0
	var n_afford := 0
	for hi2 in range(my_hand.size()):
		var cid2 := String(my_hand[hi2])
		var ch2: Dictionary = sim.cards.get(cid2, {})
		var e2 := int(ch2.get("energy", 0))
		hand_energy += e2
		if e2 <= 1:
			c_low += 1
		elif e2 <= 3:
			c_mid += 1
		else:
			c_high += 1
		if sim.is_spell(cid2):
			n_spell += 1
		else:
			n_unit += 1
		max_hand_might = maxi(max_hand_might, int(ch2.get("might", 0)))
		if sim.can_play_for(s, cid2):
			n_afford += 1
	f[43] = float(c_low) / 7.0
	f[44] = float(c_mid) / 7.0
	f[45] = float(c_high) / 7.0
	f[46] = float(n_spell) / 7.0
	f[47] = float(n_unit) / 7.0
	f[48] = float(max_hand_might) / 8.0
	f[49] = float(hand_energy) / 20.0
	f[50] = float(n_afford) / 7.0
	var my_units := 0
	var foe_units := 0
	var my_ex := 0
	var foe_ex := 0
	var my_base_m := 0
	var foe_base_m := 0
	var my_max := [0, 0]
	var foe_max := [0, 0]
	for u2 in sim.units:
		var b2 := int(sim.bf_of(int(u2["col"]), int(u2["row"])))
		var um := int(sim._eff_might(u2))
		if int(u2["side"]) == s:
			my_units += 1
			if bool(u2.get("exhausted", false)):
				my_ex += 1
			if b2 < 0:
				my_base_m += um
			elif b2 < 2:
				my_max[b2] = maxi(int(my_max[b2]), um)
		else:
			foe_units += 1
			if bool(u2.get("exhausted", false)):
				foe_ex += 1
			if b2 < 0:
				foe_base_m += um
			elif b2 < 2:
				foe_max[b2] = maxi(int(foe_max[b2]), um)
	f[51] = float(my_ex) / 4.0
	f[52] = float(foe_ex) / 4.0
	f[53] = float(my_units) / 8.0
	f[54] = float(my_base_m) / 12.0
	f[55] = float(foe_base_m) / 12.0
	f[56] = float(my_max[0]) / 8.0
	f[57] = float(foe_max[0]) / 8.0
	f[58] = float(my_max[1]) / 8.0
	f[59] = float(foe_max[1]) / 8.0
	var rf: Array = p2h["rune_field"]
	var ex_runes := 0
	for rr in rf:
		if bool((rr as Dictionary).get("exhausted", false)):
			ex_runes += 1
	f[60] = float(rf.size()) / 12.0
	f[61] = float(ex_runes) / 12.0
	var my_ctrl := 0
	var foe_ctrl := 0
	for b3 in range(3):
		if int(sim.control[b3]) == s:
			my_ctrl += 1
		elif int(sim.control[b3]) == 1 - s:
			foe_ctrl += 1
	f[62] = float(my_ctrl) / 2.0
	f[63] = float(foe_ctrl) / 2.0
	f[64] = float(int(sim.plays_this_turn[s])) / 4.0
	f[65] = float(int(sim.unit_played_this_turn[s])) / 4.0
	f[66] = float(int(sim.spell_played_this_turn[s])) / 3.0
	var ready_n := int(sim.ready_runes(s))
	f[67] = 1.0 if cost <= float(ready_n) else 0.0
	f[68] = float(maxi(0, ready_n - int(cost))) / 12.0
	var flip := 0.0
	var contested := 0.0
	if tb >= 0:
		var mym2 := float(_my_might_at(sim, s, tb))
		var em2 := float(_enemy_might_at(sim, s, tb))
		if mym2 > 0.0 and em2 > 0.0:
			contested = 1.0
		var after2 := mym2
		if t == "play" or t == "move":
			after2 += might
		var cur := int(sim.control[tb])
		var nxt := cur
		if after2 > em2:
			nxt = s
		elif after2 < em2:
			nxt = 1 - s
		if nxt != cur:
			flip = 1.0 if nxt == s else -1.0
	f[69] = flip
	f[70] = contested
	return f


static func _unit_by_uid(sim: Variant, uid: int) -> Dictionary:
	if uid < 0:
		return {}
	for u in sim.units:
		if int(u["uid"]) == uid:
			return u
	return {}


static func _same_action(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	if String(a.get("type", "")) != String(b.get("type", "")) \
			or int(a.get("hi", -1)) != int(b.get("hi", -1)) \
			or int(a.get("uid", -1)) != int(b.get("uid", -1)) \
			or int(a.get("c", -1)) != int(b.get("c", -1)):
		return false
	var sa := a.get("skill", {}) as Dictionary
	var sb := b.get("skill", {}) as Dictionary
	return String(sa.get("source_cid", "")) == String(sb.get("source_cid", "")) \
		and String(sa.get("op", "")) == String(sb.get("op", "")) \
		and str(sa.get("n", "")) == str(sb.get("n", ""))


static func _legend_id_for(sim: Variant, s: int) -> String:
	if s == 1 and String(sim.custom_opp_legend_id) != "":
		return String(sim.custom_opp_legend_id)
	return String((sim.legend as Dictionary).get("id", ""))


static func _ctrl_val(sim: Variant, s: int, b: int) -> float:
	var c := int(sim.control[b])
	if c == s:
		return 1.0
	if c == 1 - s:
		return -1.0
	return 0.0


static func _might_sum(sim: Variant, s: int, b: int) -> int:
	var n := 0
	for u in sim.units_in_bf(s, b):
		n += int(sim._eff_might(u))
	return n


static func _my_might_at(sim: Variant, s: int, b: int) -> int:
	return _might_sum(sim, s, b)


static func _enemy_might_at(sim: Variant, s: int, b: int) -> int:
	return _might_sum(sim, 1 - s, b)


static func _uid_might(sim: Variant, uid: int) -> int:
	for u in sim.units:
		if int(u["uid"]) == uid:
			return int(sim._eff_might(u))
	return 0