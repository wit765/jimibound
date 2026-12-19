extends RefCounted
## 结算呈现队列（从 BattleSim 拆分，2026-12-10）。
##
## 引擎是同步结算的：一次移动可能瞬间跑完 showdown，结果只落进战报文本，
## 人类玩家点完那一下就被吞掉了。这里把「必须让玩家看见」的结算事实
## 结构化地排进队列，由 UI 逐条弹窗呈现、玩家点确认后才继续。
## 无头测试不消费队列，仅断言其内容。
##
## 状态仍在 sim：fx_queue / fx_journal / fx_seq / fx_enabled；
## 本模块只含无状态静态函数，通过首参 sim 访问，避免反向 preload 循环。

const FX_MAX := 96


## 对手（AI）打出卡牌 → 压一条展示事件进呈现队列：玩家确认后才继续，
## 留出看清牌面、决定是否接反应的时间。玩家侧与热座模式不弹（本来就看得到）。
static func notify_play(sim: Variant, s: int, cid: String, pay: Dictionary) -> void:
	if not sim.ui_reactions or sim.mode != "AI" or s != 1:
		return
	push(sim, "foe_reveal", {"side": s, "cid": cid, "name": sim.card_name(cid),
		"cost": sim._cost_desc([{"energy": int(pay.get("energy", 0)),
			"power": int(pay.get("power", 0))}])})


## 对手（AI）把法术 / 技能 / [待命] 的效果指向「你的单位」→ 压一条展示事件。
## 维护者 2026-12-07：对面翻开「走开」看不出它指了谁；战报有结算结果，
## 但反应窗里必须直接看到指向。复用它同时覆盖 AI 回合与 AI 在玩家回合的反应。
static func note_foe_target(sim: Variant, s: int, kind: String, t: Dictionary,
		src_cid: String) -> void:
	if not sim.ui_reactions or sim.mode != "AI" or not sim._ai_side_of(s):
		return
	if int(t.get("side", -1)) == s:
		return   # 对手指自己人不弹出（结果本来就看得见）
	if kind in ["equip", "swap", "swap_preconfirm"]:
		return
	var tbf: Variant = sim.bf_of(int(t.get("col", -1)), int(t.get("row", -1)))
	push(sim, "foe_target", {
		"side": s,
		"cid": src_cid,
		"name": sim.card_name(src_cid) if src_cid != "" else "对手",
		"tuid": int(t.get("uid", -1)),
		"tcid": String(t.get("cid", "")),
		# 镜像/指示物没有 cid：带上解析后的卡图 id，弹窗才能画出目标。
		"tart_cid": sim.unit_art_id(t),
		"tname": sim.unit_name(t),
		"tside": int(t.get("side", -1)),
		"tmight": sim._eff_might(t),
		"bf": tbf,
		"op": kind,
	})


## 压入一条结算呈现事件（kind: combat_kill / bomb_kill / echo）。
static func push(sim: Variant, kind: String, data: Dictionary) -> void:
	if not sim.fx_enabled:
		return
	var ev: Dictionary = data.duplicate(true)
	ev["kind"] = kind
	ev["turn"] = sim.turn
	sim.fx_queue.append(ev)
	# 队列只服务于「刚发生的事」，长时间无头模拟不应该无限增长
	while sim.fx_queue.size() > FX_MAX:
		sim.fx_queue.pop_front()
	# 复盘：视觉事件单独留档（带单调序号），回放时按快照区间重新灌进 fx_queue，
	# 击杀/回响/飞卡等呈现也能按原顺序播出。
	sim.fx_seq += 1
	var jev: Dictionary = ev.duplicate(true)
	jev["seq"] = sim.fx_seq
	sim.fx_journal.append(jev)
	while sim.fx_journal.size() > 4000:
		sim.fx_journal.pop_front()


## UI 查看队首事件但不消费：用于「非阻塞动画事件要立刻播、弹窗事件要等」
## 的分流判断（拿不到队首就没法决定要不要 take）。
static func peek(sim: Variant) -> Dictionary:
	if sim.fx_queue.is_empty():
		return {}
	return sim.fx_queue[0]


## UI 取走一条事件；空队列返回空字典。
static func take(sim: Variant) -> Dictionary:
	if sim.fx_queue.is_empty():
		return {}
	var ev: Dictionary = sim.fx_queue.pop_front()
	return ev


static func pending(sim: Variant) -> int:
	return sim.fx_queue.size()


static func clear(sim: Variant) -> void:
	sim.fx_queue.clear()