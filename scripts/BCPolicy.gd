extends RefCounted
## BC 策略推理（DecisionInterface schema 2，2026-11-25）。
##
## schema 2 起卡面向量 40 维（24 语义 + 16 特征哈希桶），schema 1 权重（hand=288）
## 与新观测不同宽 → _schema_mismatch 直接拒载并回落启发式，不做错位截断。
##
## 离线：tools/train_bc.py 训练 → tools/export_bc_weights.py 导出
## → data/policy_bc/model.json。推理全在 GDScript，不依赖 Python / GPU。
##
## 用法：ai_strength == "bc" 时由 BattleSim.plan_action() 调用。
##   环境变量 BC_POLICY 可切换权重路径（默认 res://data/policy_bc/model.json）。
##
## 注意：
##   · 只接管主阶段决策（与 BC 采样口径一致）；响应窗/待决仍走启发式。
##   · history 取自 sim.bc_history，由 BattleSim.plan_action() 在两侧主阶段决策后写入；
##     人类点击出牌不走 plan_action，人机对局里 AI 看到的 history 会缺少人类那几步。

const DI := preload("res://scripts/DecisionInterface.gd")
const DeckModelStore := preload("res://scripts/DeckModelStore.gd")

const DEFAULT_MODEL := "res://data/policy_bc/model.json"
## 专家档（PPO / BC 策略头导出，2026-11-21）。
const PPO_MODEL := "res://data/policy_bc/model_ppo.json"
## 标准禁卡环境专用权重（wild 继续用上面两份，互不混用）。
const STD_BC_MODEL := "res://data/policy_bc/model_bc_std.json"
const STD_PPO_MODEL := "res://data/policy_bc/model_ppo_std.json"

static var _models: Dictionary = {}
static var _dbg_n: int = 0
static var _pdbg: int = 0   # path -> 解析后的模型（空字典 = 不可用）


## 调试日志条数上限：默认 12，BC_DEBUG_MAX 可放开（整局 parity 排查用）。
static func _dbg_cap() -> int:
	var e := OS.get_environment("BC_DEBUG_MAX")
	return int(e) if e != "" else 12


## 当前权重路径（环境变量可覆盖，便于 A/B 不同 checkpoint）。
static func model_path() -> String:
	var e := OS.get_environment("BC_POLICY")
	return e if e != "" else DEFAULT_MODEL


## 按档位 + 格式 + 主牌签名选权重：训练成果跟随训练卡组。
## sig 非空时只查 DeckModelStore 注册表；该签名未登记 → 返回空串（无此档）。
## sig 为空时保留旧的全局路径，供不区分卡组的测试/工具/BC_POLICY A/B 使用。
static func model_path_for(kind: String, format: String = "wild",
		sig: String = "") -> String:
	var e := OS.get_environment("BC_POLICY")
	if e != "":
		return e
	# 联赛档 = pre-PIMC 的纯 PPO：权重与专家档相同，只是不启用 PIMC。
	var k := "ppo" if kind == "league" else kind
	if sig != "":
		return DeckModelStore.model_path(k, format, sig)
	var std := format == "normal"
	if k == "ppo":
		return STD_PPO_MODEL if std else PPO_MODEL
	return STD_BC_MODEL if std else DEFAULT_MODEL


## 某一侧按其主牌签名取权重路径（游戏内正式路径）。
static func path_for_side(kind: String, sim: Variant, s: int) -> String:
	var fmt := String(sim.format)
	# PIMC/离线评估：允许显式切换到带 value head 的同一份策略权重。
	var e := OS.get_environment("BC_PPO_STD")
	if kind in ["ppo", "league"] and fmt == "normal" and e != "":
		return e
	var sig := DeckModelStore.signature_for_side(sim, s)
	# 备牌/调度发生在卡组签名稳定之前：签名暂时拿不到时用该格式的默认权重，
	# 否则 PPO 的换备/起手会被静默回落成启发式（2026-11-25 30 点差距定位）。
	if sig == "":
		return model_path_for(kind, fmt, "")
	return model_path_for(kind, fmt, sig)


## 这一侧是否由克隆策略接管（纯 BC 或 PPO 导出策略）。
static func active(sim: Variant, s: int) -> bool:
	var kind := String(sim.ai_strength_for(s))
	if kind != "bc" and kind != "ppo" and kind != "league":
		return false
	return not model_at(path_for_side(kind, sim, s)).is_empty()


static func model() -> Dictionary:
	return model_at(model_path())


static func model_at(p: String) -> Dictionary:
	if p == "":
		return {}
	if _models.has(p):
		return _models[p] as Dictionary
	var m := _load(p)
	if m.is_empty():
		printerr("BCPolicy 无法加载权重：", p)
	_models[p] = m
	return m


## 主阶段决策：返回 enumerate_actions 里的某个 action dict；不可用时返回 {}。
static func pick(sim: Variant, s: int, history: Array = []) -> Dictionary:
	var m := model_at(path_for_side(String(sim.ai_strength_for(s)), sim, s))
	if m.is_empty():
		return {}
	var opt: Dictionary = DI.options(sim, s, false)
	var n: int = int(opt["count"])
	if n <= 0:
		return {}
	var obs: Dictionary = DI.observe(sim, s, history)
	var logits := _scores(m, obs, opt)
	var best_i := -1
	var best_v := -INF
	for i in range(logits.size()):
		if logits[i] > best_v:
			best_v = logits[i]
			best_i = i
	if OS.get_environment("BC_DEBUG") == "1" and _dbg_n < _dbg_cap():
		_dbg_n += 1
		print("[GS] s=", s, " n=", n, " idx=", best_i,
			" hist=", history.size(), " hand=", sim.ps[s]["hand"],
			" deckn=", sim.custom_player_deck.size(), " d0=", sim.custom_player_deck.slice(0, 4),
			" mana=", sim.available_energy(s), " turn=", int(sim.turn),
			" runes=", sim.ps[s]["rune_field"],
			" act=", (opt["actions"] as Array)[best_i] if best_i >= 0 else {})
	if best_i < 0:
		return {}
	var acts: Array = opt["actions"] as Array
	# 必输进攻守卫：专家/强化档的 PPO/BC 不走启发式落点惩罚，
	# 这里直接拦「我方总战力 < 敌方总战力」的送死 move（打平不拦）。
	if sim.has_method("move_is_suicidal") and sim.move_is_suicidal(s, acts[best_i]):
		var alt_i := -1
		var alt_v := -INF
		for i in range(logits.size()):
			if i == best_i:
				continue
			if sim.move_is_suicidal(s, acts[i]):
				continue
			if logits[i] > alt_v:
				alt_v = logits[i]
				alt_i = i
		if alt_i >= 0:
			best_i = alt_i
		else:
			return {"type": "end"}
	return acts[best_i] as Dictionary


## 主阶段 top-k 候选（PIMC 主阶段搜索用）：按策略 logits 排序，过滤自杀 move。
## 返回的是 enumerate_actions 里的 action dict 副本；没有权重/候选时返回 []。
static func top_actions(sim: Variant, s: int, k: int = 4, history: Array = []) -> Array:
	var m := model_at(path_for_side(String(sim.ai_strength_for(s)), sim, s))
	if m.is_empty():
		return []
	var opt: Dictionary = DI.options(sim, s, false)
	var n: int = int(opt.get("count", 0))
	if n <= 0:
		return []
	var logits := _scores(m, DI.observe(sim, s, history), opt)
	var acts: Array = opt["actions"] as Array
	var order: Array = []
	for i in range(n):
		if sim.has_method("move_is_suicidal") and sim.move_is_suicidal(s, acts[i]):
			continue
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		if is_equal_approx(logits[a], logits[b]):
			return a < b
		return logits[a] > logits[b])
	var out: Array = []
	for i in order.slice(0, mini(k, order.size())):
		out.append((acts[i] as Dictionary).duplicate(true))
	return out


## PPO 价值头（若 JSON 带 value.w / value.b）：输入与策略完全相同的 state trunk 输出。
## 只给 PIMC/搜索做叶节点估值；没有 value 键时返回 0，调用方自行回落启发式。
static func value(sim: Variant, s: int, history: Array = []) -> float:
	var m := model_at(path_for_side(String(sim.ai_strength_for(s)), sim, s))
	if m.is_empty():
		return 0.0
	var v: Dictionary = m.get("value", {})
	if v.is_empty():
		return 0.0
	var st := _encode_state(m, DI.observe(sim, s, history))
	var w: Array = v.get("w", [])
	var b: Array = v.get("b", [])
	var acc := float(b[0]) if b.size() > 0 else 0.0
	for i in range(mini(w.size(), st.size())):
		acc += float(w[i]) * st[i]
	return acc


## 待决决策（P0）：返回 DI.options(sim,s,true) 的最佳下标；不可用时返回 -1。
## 供 BattleSim._bc_pending_hook 在 BC_PENDING=1 时接管响应窗 / 选目标等。
static func pick_pending_index(sim: Variant, s: int, history: Array = []) -> int:
	var m := model_at(path_for_side(String(sim.ai_strength_for(s)), sim, s))
	if m.is_empty():
		return -1
	var opt: Dictionary = DI.options(sim, s, true)
	if int(opt.get("count", 0)) <= 0:
		return -1
	var logits := _scores(m, DI.observe(sim, s, history), opt)
	var best_i := -1
	var best_v := -INF
	for i in range(logits.size()):
		if logits[i] > best_v:
			best_v = logits[i]
			best_i = i
	return guard_pending_index(sim, s, opt, best_i)


## 待决决策的守卫层（游戏内与训练 actor 共用，保证两边选同一条轨迹）。
## best_i = 模型打分后的首选下标；返回最终要执行的下标。
static func guard_pending_index(sim: Variant, s: int, opt: Dictionary,
		best_i: int) -> int:
	# [回响]：策略想结束时，只要重复能多杀至少一个，强制选支付选项。
	if not sim.pending_echo_repeat.is_empty() and sim.has_method("_ai_echo_pick"):
		var ei := int(sim._ai_echo_pick(s))
		if ei >= 0:
			return ei
	# 响应窗：策略想「让过」时，如果启发式认为反制/反应/翻待命能改变战斗，接管。
	var rb := _response_guard(sim, s, opt, best_i)
	if rb != best_i:
		return rb
	# 选目标：单段击杀 + 新卡待决（码头囚笼/醒神花/心眼刀）用启发式纠偏。
	var tb := _target_guard(sim, s, opt, best_i)
	if tb != best_i:
		return tb
	# 增益类：卡面「让一名单位 [S]+N」可以选任意单位，但 AI 不该把增益送给对手。
	var bb := _friendly_buff_guard(sim, s, opt, best_i)
	if bb != best_i:
		return bb
	return _multi_kill_pick(sim, opt, best_i)


## 增益类待决的敌我守卫。
## 神经策略的选项特征（DecisionInterface._action_vec）只有卡面向量、没有敌我位，
## 于是会按「战力最高」挑到对手的大哥——2026-12-03 战报 T5/T6：
## 「先打再问」+5 与「荣耀召唤」+3 都被加给了玩家的苍穹腾蛟（8→13→11），
## 而 AI 主阶段计划的目标是自己基地里的战鹰。
## 主阶段计划的目标存在 sim.ai_target_hint；响应窗施法等没有计划时，
## 按引擎 _ai_prechain_target 的增益口径挑最强的己方可选目标。
static func _friendly_buff_guard(sim: Variant, s: int, opt: Dictionary,
		best_i: int) -> int:
	var pt: Dictionary = sim.pending_target
	if pt.is_empty():
		return best_i
	var kind := String(pt.get("kind", ""))
	if not (kind in ["buff_s", "buff_s_stun_here", "double_might"]):
		return best_i
	if String(pt.get("scope", "any")) == "enemy":
		return best_i
	var acts: Array = opt.get("actions", [])
	# 模型已经选了己方 → 不干预（目标优先级是它的判断）。
	if best_i >= 0 and best_i < acts.size():
		var picked: Dictionary = sim.unit_by_id(int((acts[best_i] as Dictionary).get("uid", -1)))
		if not picked.is_empty() and int(picked.get("side", -1)) == s:
			return best_i
	# 引擎主阶段已经选好目标 → 原样执行。
	var want := -1
	var hint := int(sim.ai_target_hint)
	var hu: Dictionary = sim.unit_by_id(hint)
	if hint >= 0 and not hu.is_empty() and int(hu.get("side", -1)) == s:
		want = hint
	if want < 0:
		var best_v := -1.0e30
		for i in range(acts.size()):
			var a: Dictionary = acts[i]
			if String(a.get("type", "")) != "option":
				continue
			var u: Dictionary = sim.unit_by_id(int(a.get("uid", -1)))
			if u.is_empty() or int(u.get("side", -1)) != s:
				continue
			var v := float(sim._eff_might(u))
			if int(sim.bf_of(int(u["col"]), int(u["row"]))) >= 0:
				v += 1.0
			if not bool(u.get("exhausted", false)):
				v += 3.0
			if v > best_v:
				best_v = v
				want = int(u["uid"])
	if want < 0:
		return best_i
	for i in range(acts.size()):
		var a2: Dictionary = acts[i]
		if String(a2.get("type", "")) == "option" \
				and int(a2.get("uid", -1)) == want:
			return i
	return best_i


## 策略在响应窗选「让过」时，用引擎启发式检查是否有值得打的反制/反应/待命翻牌。
## 只在模型选 pass 时介入，模型主动出的牌保持原样。
static func _response_guard(sim: Variant, s: int, opt: Dictionary,
		best_i: int) -> int:
	if sim.pending_counter.is_empty():
		return best_i
	var acts: Array = opt.get("actions", [])
	var pass_i := -1
	for i in range(acts.size()):
		if String((acts[i] as Dictionary).get("type", "")) == "pass":
			pass_i = i
			break
	if pass_i < 0 or best_i != pass_i:
		return best_i
	# 反制牌（蔑视/心眼刀等）：引擎的威胁估值已经会算「翻转 showdown」。
	var cp := int(sim._ai_pick_counter(s))
	if cp >= 0:
		for i in range(acts.size()):
			var a: Dictionary = acts[i]
			if String(a.get("type", "")) == "respond" \
					and String(a.get("kind", "")) == "counter" \
					and int(a.get("hi", -1)) == cp:
				return i
	# 非反制的 [反应] 续招。
	if sim.has_method("duel_react_options"):
		var ropts: Array = sim.duel_react_options(s)
		var rp := int(sim._ai_pick_reaction(s, ropts, sim._cycle_target_item()))
		if rp >= 0:
			for i in range(acts.size()):
				var a2: Dictionary = acts[i]
				if String(a2.get("type", "")) == "respond" \
						and String(a2.get("kind", "")) == "reaction" \
						and int(a2.get("hi", -1)) == rp:
					return i
	# 待命翻牌（走开这类战斗 trick）。
	if sim.has_method("_ai_ambush_flip_best"):
		var fb := int(sim._ai_ambush_flip_best(s))
		if fb >= 0:
			for i in range(acts.size()):
				var a3: Dictionary = acts[i]
				if String(a3.get("type", "")) == "respond" \
						and String(a3.get("kind", "")) == "ambush_flip" \
						and int(a3.get("idx", -1)) == fb:
					return i
	return best_i


## 选目标守卫：只在能明确纠错的新卡/击杀场景接管。
static func _target_guard(sim: Variant, s: int, opt: Dictionary,
		best_i: int) -> int:
	var pt: Dictionary = sim.pending_target
	if pt.is_empty():
		return best_i
	var kind := String(pt.get("kind", ""))
	if kind == "spell_damage":
		return _single_kill_pick(sim, opt, best_i)
	var acts: Array = opt.get("actions", [])
	var pick_uid := -1
	if kind == "heart_guard_ally":
		var hu: Dictionary = sim._ai_heart_guard_pick(s)
		if not hu.is_empty():
			pick_uid = int(hu["uid"])
	elif kind == "exhaust_ally_mighty":
		var eu: Dictionary = sim._ai_exhaust_ally_pick(sim._strong_ally_unit_list(s))
		if not eu.is_empty():
			pick_uid = int(eu["uid"])
	elif kind == "dock_exile_unit":
		# 优先放逐此处最强敌方；没有敌方则放逐最弱友方。
		var best_m := -1.0e30
		var fallback_uid := -1
		var fallback_m := 1.0e30
		for i in range(acts.size()):
			var a: Dictionary = acts[i]
			if String(a.get("type", "")) != "option" or not a.has("uid"):
				continue
			var u: Dictionary = sim.unit_by_id(int(a["uid"]))
			if u.is_empty():
				continue
			var m := float(sim._eff_might(u))
			if int(u.get("side", -1)) != s:
				if m > best_m:
					best_m = m
					pick_uid = int(a["uid"])
			elif m < fallback_m:
				fallback_m = m
				fallback_uid = int(a["uid"])
		if pick_uid < 0:
			pick_uid = fallback_uid
	elif kind == "destroy_unit":
		# 摧毁：优先高战力敌方（英雄 +6 估值），不改成友方。
		var dm := -1.0
		for i in range(acts.size()):
			var a2: Dictionary = acts[i]
			if String(a2.get("type", "")) != "option" or not a2.has("uid"):
				continue
			var u2: Dictionary = sim.unit_by_id(int(a2["uid"]))
			if u2.is_empty() or int(u2.get("side", -1)) == s:
				continue
			var mv := float(sim._eff_might(u2))
			if sim.has_method("_is_enemy_hero_unit") \
					and sim._is_enemy_hero_unit(u2, s):
				mv += 6.0
			if mv > dm:
				dm = mv
				pick_uid = int(a2["uid"])
	else:
		return best_i
	if pick_uid < 0:
		return best_i
	for i in range(acts.size()):
		var a3: Dictionary = acts[i]
		if String(a3.get("type", "")) == "option" \
				and int(a3.get("uid", -1)) == pick_uid:
			return i
	return best_i


## 调度守卫：模型换牌数与老师差 ≥2，或模型不换而老师认为该换 → 用老师。
static func guard_mulligan_index(sim: Variant, s: int, opt: Dictionary,
		best_i: int) -> int:
	if not sim.has_method("mulligan_heuristic_index"):
		return best_i
	var hi := int(sim.mulligan_heuristic_index(s))
	var cnt := int(opt.get("count", 0))
	if hi < 0 or hi >= cnt:
		return best_i
	var acts: Array = opt.get("actions", [])
	if best_i < 0 or best_i >= acts.size():
		return hi
	var mr := ((acts[best_i] as Dictionary).get("recycle", []) as Array).size()
	var hr := ((acts[hi] as Dictionary).get("recycle", []) as Array).size()
	if absi(mr - hr) >= 2 or (mr == 0 and hr > 0):
		return hi
	return best_i


## 多段伤害待决的击杀守卫：策略若想提前 finish，或把第二发继续打给
## 已经会死的目标，但场上还有「未被选、这一发能击杀」的敌人 → 强制改选它。
## 对应 2026-11-27 手评：比港 + 星落应能杀两个 4，而不是把伤害叠在同一个身上。
## 单目标伤害（暴雨的每一段 2 伤、火球等）：策略若在打一个打不死的目标，
## 而场上还有这一发能打死的人，强制改打可击杀目标（高价值优先）。
static func _single_kill_pick(sim: Variant, opt: Dictionary, best_i: int) -> int:
	var pt: Dictionary = sim.pending_target
	var n := int(pt.get("n", 0))
	if n <= 0:
		return best_i
	var side := int(pt.get("side", -1))
	var acts: Array = opt.get("actions", [])
	var kill_i := -1
	var kill_m := -1
	for i in range(acts.size()):
		var a: Dictionary = acts[i]
		if String(a.get("type", "")) != "option" or not a.has("uid"):
			continue
		var u: Dictionary = sim.unit_by_id(int(a["uid"]))
		if u.is_empty() or int(u.get("side", -1)) == side:
			continue
		var might := int(sim._eff_might(u))
		var rank_m := might
		if sim.has_method("_is_enemy_hero_unit") and sim._is_enemy_hero_unit(u, side):
			rank_m += 6
		if int(u.get("damage", 0)) + n >= might and rank_m > kill_m:
			kill_m = rank_m
			kill_i = i
	if kill_i < 0:
		return best_i
	if best_i >= 0 and best_i < acts.size():
		var cur: Dictionary = acts[best_i]
		if String(cur.get("type", "")) == "option" and cur.has("uid"):
			var cu: Dictionary = sim.unit_by_id(int(cur["uid"]))
			if not cu.is_empty() and int(cu.get("damage", 0)) + n \
					>= int(sim._eff_might(cu)):
				return best_i
	return kill_i


static func _multi_kill_pick(sim: Variant, opt: Dictionary, best_i: int) -> int:
	var pt: Dictionary = sim.pending_target
	if pt.is_empty():
		return best_i
	var kind := String(pt.get("kind", ""))
	if kind == "spell_damage":
		return _single_kill_pick(sim, opt, best_i)
	if kind != "spell_damage_multi" and kind != "rad_damage_multi":
		return best_i
	var n := int(pt.get("n", 0))
	if n <= 0:
		return best_i
	var chosen: Array = pt.get("chosen", [])
	var acts: Array = opt.get("actions", [])
	var kill_i := -1
	var kill_v := -1.0
	var setup_i := -1
	var setup_v := -1.0
	var side := int(pt.get("side", -1))
	var cur_cid := String(pt.get("cid", ""))
	for i in range(acts.size()):
		var a: Dictionary = acts[i]
		if String(a.get("type", "")) != "option" or not a.has("uid"):
			continue
		var uid := int(a["uid"])
		if chosen.has(uid):
			continue
		var u: Dictionary = sim.unit_by_id(uid)
		if u.is_empty() or int(u.get("side", -1)) == side:
			continue
		var might := int(sim._eff_might(u))
		var dealt := int(u.get("damage", 0)) + n
		if dealt >= might:
			if float(might) > kill_v:
				kill_v = float(might)
				kill_i = i
			continue
		# 第一发为后续补刀铺路：这一发打不死，但整手伤害/减益能补死。
		var budget := 0
		if sim.has_method("_ai_combo_budget"):
			budget = int(sim._ai_combo_budget(side, cur_cid, u))
		if budget > 0 and dealt + budget >= might and float(might) > setup_v:
			setup_v = float(might)
			setup_i = i
	if kill_i < 0 and setup_i < 0:
		return best_i
	# 策略当前选的是「未选中的可击杀/可补杀目标」→ 尊重它。
	if best_i >= 0 and best_i < acts.size():
		var cur: Dictionary = acts[best_i]
		if String(cur.get("type", "")) == "option" and cur.has("uid"):
			var cuid := int(cur["uid"])
			if not chosen.has(cuid):
				var cu: Dictionary = sim.unit_by_id(cuid)
				if not cu.is_empty():
					var cmight := int(sim._eff_might(cu))
					var cdealt := int(cu.get("damage", 0)) + n
					if cdealt >= cmight:
						return best_i
					var cbudget := 0
					if sim.has_method("_ai_combo_budget"):
						cbudget = int(sim._ai_combo_budget(side, cur_cid, cu))
					if cbudget > 0 and cdealt + cbudget >= cmight:
						return best_i
	if kill_i >= 0:
		return kill_i
	return setup_i


## 备牌阶段：返回 sideboard_options 的最佳下标；不可用返回 -1。
## 与 mulligan 同口径：DI.options(...,true) 会在 sideboard_actor()==s 时切到备牌选项。
static func pick_sideboard_index(sim: Variant, s: int, history: Array = []) -> int:
	var m := model_at(path_for_side(String(sim.ai_strength_for(s)), sim, s))
	if m.is_empty():
		return -1
	var opt: Dictionary = DI.options(sim, s, true)
	if int(opt.get("count", 0)) <= 0:
		return -1
	var logits := _scores(m, DI.observe(sim, s, history), opt)
	var best_i := -1
	var best_v := -INF
	for i in range(logits.size()):
		if logits[i] > best_v:
			best_v = logits[i]
			best_i = i
	if OS.get_environment("BC_DEBUG") == "1" and _pdbg < _dbg_cap():
		_pdbg += 1
		print("[GS_P] s=", s, " n=", int(opt.get("count", 0)), " idx=", best_i,
			" act=", (opt["actions"] as Array)[best_i] if best_i >= 0 else {})
	return best_i


## 开局调度：返回 DI.mulligan_options(sim,s) 的最佳下标；不可用返回 -1。
static func pick_mulligan_index(sim: Variant, s: int, history: Array = []) -> int:
	var m := model_at(path_for_side(String(sim.ai_strength_for(s)), sim, s))
	if m.is_empty():
		return -1
	var opt: Dictionary = DI.mulligan_options(sim, s)
	if int(opt.get("count", 0)) <= 0:
		return -1
	var logits := _scores(m, DI.observe(sim, s, history), opt)
	var best_i := -1
	var best_v := -INF
	for i in range(logits.size()):
		if logits[i] > best_v:
			best_v = logits[i]
			best_i = i
	return guard_mulligan_index(sim, s, opt, best_i)


## 动作身份键（与 tools/export_bc.gd 的 _akey 一致）。
static func action_key(a: Dictionary) -> String:
	var t := String(a.get("type", ""))
	match t:
		"move":
			return "move|%d|%d|%d" % [int(a.get("uid", -1)),
				int(a.get("c", -99)), int(a.get("r", -99))]
		"equip":
			return "equip|%d" % int(a.get("gu", -1))
		"play", "gear", "spell", "ambush_set":
			return "%s|%d" % [t, int(a.get("hi", -1))]
		"ambush_flip":
			return "ambush_flip|%d" % int(a.get("idx", -1))
		_:
			return t


## 守卫策略：老师动作落在 BC 的 top_rank 内就保持老师，否则采用 BC 首选。
## 用途：把 BC 挂到标准档时不劣于启发式（BC 未覆盖的局面交还给老师）。
## 返回 {} 表示 BC 不可用（调用方保持原动作）。
static func pick_guarded(sim: Variant, s: int, history: Array, teacher: Dictionary,
		top_rank: int = 2) -> Dictionary:
	var m := model_at(path_for_side(String(sim.ai_strength_for(s)), sim, s))
	if m.is_empty() or teacher.is_empty():
		return {}
	var opt: Dictionary = DI.options(sim, s, false)
	var n: int = int(opt["count"])
	# 只有一个合法动作（绝大多数 end）或老师在走 end：守卫无意义，省一次前向。
	if n <= 1 or String(teacher.get("type", "")) == "end":
		return teacher
	var logits := _scores(m, DI.observe(sim, s, history), opt)
	var order: Array = []
	for i in range(n):
		order.append(i)
	order.sort_custom(func(a, b): return logits[a] > logits[b])
	var acts: Array = opt["actions"]
	var tk := action_key(teacher)
	var t_rank := 999
	for r in range(order.size()):
		if action_key(acts[order[r]] as Dictionary) == tk:
			t_rank = r
			break
	if t_rank < top_rank:
		return teacher
	return acts[order[0]] as Dictionary


## 合法选项打分（长度 = opt.count）。推理与一致性测试共用。
static func _scores(m: Dictionary, obs: Dictionary, opt: Dictionary) -> PackedFloat32Array:
	var n: int = int(opt.get("count", 0))
	var out := PackedFloat32Array()
	out.resize(n)
	if n <= 0:
		return out
	var state := _encode_state(m, obs)
	var feats: PackedFloat32Array = _to_f32(opt["features"])
	var act_layers: Array = (m["trunks"] as Dictionary)["act"]
	var score_layers: Array = (m["trunks"] as Dictionary)["score"]
	for i in range(n):
		var a := feats.slice(i * DI.ACTION_DIM, (i + 1) * DI.ACTION_DIM)
		var act := _run(a, act_layers)
		var sc := _run(_concat(state, act), score_layers)
		out[i] = sc[0] if not sc.is_empty() else -INF
	return out


# ======================== 前向 ========================

static func _encode_state(m: Dictionary, obs: Dictionary) -> PackedFloat32Array:
	var t: Dictionary = m["trunks"]
	var hand := _concat(_to_f32(obs["hand"]), _to_f32(obs["hand_mask"]))
	var board := _concat(_to_f32(obs["board"]), _to_f32(obs["board_mask"]))
	var parts := [
		_run(_to_f32(obs["global"]), t["g"] as Array),
		_run(hand, t["h"] as Array),
		_run(board, t["b"] as Array),
		_run(_to_f32(obs["history"]), t["hist"] as Array),
	]
	return _run(_concat_many(parts), t["state"] as Array)


static func _run(x: PackedFloat32Array, layers: Array) -> PackedFloat32Array:
	for lv in layers:
		var l: Dictionary = lv
		match String(l.get("op", "")):
			"linear":
				x = _linear(x, l)
			"relu":
				var y := x.duplicate()
				for i in range(y.size()):
					if y[i] < 0.0:
						y[i] = 0.0
				x = y
			"layernorm":
				x = _layernorm(x, l)
	return x


static func _linear(x: PackedFloat32Array, l: Dictionary) -> PackedFloat32Array:
	var in_n: int = int(l["in"])
	var out_n: int = int(l["out"])
	var w: PackedFloat32Array = l["w"]
	var b: PackedFloat32Array = l["b"]
	var n: int = mini(in_n, x.size())
	var y := PackedFloat32Array()
	y.resize(out_n)
	for o in range(out_n):
		var acc: float = b[o] if b.size() > o else 0.0
		var base := o * in_n
		for i in range(n):
			acc += w[base + i] * x[i]
		y[o] = acc
	return y


static func _layernorm(x: PackedFloat32Array, l: Dictionary) -> PackedFloat32Array:
	var n := x.size()
	if n == 0:
		return x
	var mean := 0.0
	for v in x:
		mean += v
	mean /= float(n)
	var var_s := 0.0
	for v in x:
		var d: float = v - mean
		var_s += d * d
	var_s /= float(n)
	var inv := 1.0 / sqrt(var_s + float(l.get("eps", 1e-5)))
	var g: PackedFloat32Array = l["w"]
	var b: PackedFloat32Array = l["b"]
	var y := PackedFloat32Array()
	y.resize(n)
	for i in range(n):
		var gi: float = g[i] if g.size() > i else 1.0
		var bi: float = b[i] if b.size() > i else 0.0
		y[i] = (x[i] - mean) * inv * gi + bi
	return y


# ======================== 工具 ========================

static func _to_f32(a: Variant) -> PackedFloat32Array:
	if a is PackedFloat32Array:
		return a as PackedFloat32Array
	var out := PackedFloat32Array()
	if a is PackedByteArray:
		for v in (a as PackedByteArray):
			out.append(float(v))
	elif a is Array:
		for v in (a as Array):
			out.append(float(v))
	return out


static func _concat(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size() + b.size())
	for i in range(a.size()):
		out[i] = a[i]
	for i in range(b.size()):
		out[a.size() + i] = b[i]
	return out


static func _concat_many(parts: Array) -> PackedFloat32Array:
	var total := 0
	for p in parts:
		total += (p as PackedFloat32Array).size()
	var out := PackedFloat32Array()
	out.resize(total)
	var off := 0
	for p in parts:
		var a := p as PackedFloat32Array
		for i in range(a.size()):
			out[off + i] = a[i]
		off += a.size()
	return out


static func _flat(a: Variant) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if a is Array:
		for row in (a as Array):
			if row is Array:
				for v in (row as Array):
					out.append(float(v))
			else:
				out.append(float(row))
	return out


## 解析导出的 JSON。权重在加载时一次性展平，推理期不再碰 Variant。
static func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var raw: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var trunks_in: Dictionary = (raw as Dictionary).get("trunks", {})
	var trunks := {}
	for key in trunks_in:
		var layers_in: Array = trunks_in[key] as Array
		var layers: Array = []
		for lv in layers_in:
			var l: Dictionary = lv
			var op := String(l.get("op", ""))
			var d := {"op": op}
			match op:
				"linear":
					var rows: Array = l.get("w", []) as Array
					if rows.is_empty():
						return {}
					d["out"] = rows.size()
					d["in"] = (rows[0] as Array).size()
					d["w"] = _flat(rows)
					d["b"] = _flat(l.get("b", []))
				"layernorm":
					d["w"] = _flat(l.get("w", []))
					d["b"] = _flat(l.get("b", []))
					d["eps"] = float(l.get("eps", 1e-5))
			layers.append(d)
		trunks[key] = layers
	for need in ["g", "h", "b", "hist", "state", "act", "score"]:
		if not trunks.has(need):
			printerr("BCPolicy 权重缺少 trunk：", need)
			return {}
	var bad := _schema_mismatch(raw as Dictionary)
	if bad != "":
		# schema 1 与 schema 2 的卡面向量宽度不同（24 vs 40），前向会按权重 in 维
		# 「截断」到错位的偏移上，产出的是看似正常、实则垃圾的动作。宁可不用。
		printerr("BCPolicy 权重与当前观测 schema 不兼容（%s）：%s —— 回落到启发式" % [bad, path])
		return {}
	# 新策略权重若用满信念特征块（global > 1071），推理时必须补算同一块，
	# 否则线上喂 0、训练喂真实后验，分布对不上。
	var g_in := int(((trunks["g"] as Array)[0] as Dictionary).get("in", 0))
	# 显式标记优先：BC 权重可以在 1091 维上训练但喂 0（不付信念前向成本）；
	# 旧权重没有该字段时按维度推断。
	var want_bf := bool((raw as Dictionary).get("belief_features",
		g_in > DI.BASE_GLOBAL_DIM))
	if want_bf:
		DI.belief_feat_force = true
	return {"trunks": trunks, "best_val_top1": (raw as Dictionary).get("best_val_top1", 0.0),
		"value": (raw as Dictionary).get("value", {})}


## 权重声明的 dims 与当前 DecisionInterface 常量对账；一致返回 ""，否则返回差异说明。
static func _schema_mismatch(raw: Dictionary) -> String:
	var dims: Dictionary = raw.get("dims", {}) as Dictionary
	if dims.is_empty():
		return ""   # 早期权重没写 dims，交给逐层截断逻辑（行为与改动前一致）
	var want := {
		"hand": DI.MAX_HAND * DI.CARD_DIM,
		"hand_mask": DI.MAX_HAND,
		"board": DI.BF_SLOTS * DI.BOARD_FEAT_DIM,
		"board_mask": DI.BF_SLOTS * 23,
		"history": DI.HISTORY_LEN * DI.ACTION_DIM,
		"action": DI.ACTION_DIM,
		"max_options": DI.MAX_OPTIONS,
	}
	for k in want.keys():
		if not dims.has(k):
			continue
		if int(dims[k]) != int(want[k]):
			return "%s %s≠%s" % [k, str(dims[k]), str(want[k])]
	# global 维只要求「不超过当前」：新权重必须等宽，旧权重靠右侧补零仍可用。
	if dims.has("global") and int(dims["global"]) > DI.GLOBAL_DIM:
		return "global %s>%s" % [str(dims["global"]), str(DI.GLOBAL_DIM)]
	return ""