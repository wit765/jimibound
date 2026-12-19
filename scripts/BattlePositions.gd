extends RefCounted
## BattlePositions（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func loc_of(sim: Variant, u: Dictionary) -> String:
	var l = String(u.get("loc", ""))
	if l != "":
		return l
	var bf: Variant = sim.bf_of(int(u.get("col", 0)), int(u.get("row", 0)))
	return sim.LOC_BASE if bf < 0 else ("bf%d" % bf)




static func loc_bf(sim: Variant, loc: String) -> int:
	if loc == sim.LOC_BASE or loc == "":
		return -1
	return int(loc.trim_prefix("bf"))




static func is_base_loc(sim: Variant, loc: String) -> bool:
	return loc == sim.LOC_BASE




static func loc_label(sim: Variant, loc: String) -> String:
	if loc == sim.LOC_BASE:
		return "基地"
	var bf: Variant = sim.loc_bf(loc)
	if bf == 2:
		return "男爵巢穴"
	return "战场 A" if bf == 0 else "战场 B"




static func units_at_loc(sim: Variant, loc: String, side_filter: int = -1) -> Array:
	var out = []
	for u in sim.units:
		if sim.loc_of(u) != loc:
			continue
		if side_filter >= 0 and int(u["side"]) != side_filter:
			continue
		out.append(u)
	return out


## 把单位放进某个位置：写 loc，并把显示序号对齐到该位置合法列
## （base → 部署列、bf0 → 0..2、bf1 → 4..6、bf2 → 中缝列）。


static func place_unit(sim: Variant, u: Dictionary, loc: String) -> void:
	var us = int(u["side"])
	u["loc"] = loc
	if loc == sim.LOC_BASE:
		u["row"] = sim.HOME_ROWS[us]
		u["col"] = sim._first_deploy_col(us)
	else:
		var bf: Variant = sim.loc_bf(loc)
		u["row"] = sim.BF_ROW
		if bf == 2:
			u["col"] = sim.RIFT
		else:
			u["col"] = sim._first_bf_col(bf)
		# 323.8 自动开战时，最后进入战场的单位所属方作为进攻方（兜底）。
		if bf >= 0 and bf < sim._bf_last_entrant.size():
			sim._bf_last_entrant[bf] = us
			# 190.3.a.1：进入一处「尚未争夺、且该玩家尚未控制」的战场 →
			# 该玩家令战场进入争夺状态 → 他就是本场战斗的进攻方（466.2.c.1）。
			# 争夺期间（含对决/战斗）后续进场的单位不改变进攻方（190.3.b）。
			if bf < sim._bf_contested_by.size() and int(sim._bf_contested_by[bf]) < 0 \
					and int(sim.control[bf]) != us:
				sim._bf_contested_by[bf] = us


## 效果移动用：由显示格换算规则位置后落位。
## 旧代码大量直接改 col/row，会让 u["loc"] 过期；统一走本函数即可保留原落点语义。


static func place_unit_at(sim: Variant, u: Dictionary, c: int, r: int) -> void:
	var bf: Variant = sim.bf_of(c, r)
	sim.place_unit(u, sim.LOC_BASE if bf < 0 else ("bf%d" % bf))


## 移动后：更新 loc 并对齐显示序号（与 place_unit 同口径）。


static func move_unit_to_loc(sim: Variant, u: Dictionary, loc: String) -> void:
	var from: Variant = sim.loc_of(u)
	sim.place_unit(u, loc)
	if from != loc:
		sim.fx_push("unit_move", {"uid": int(u["uid"]), "cid": String(u["cid"]),
			"side": int(u["side"]), "from": from, "to": loc})


## 交换两名单位的「位置」。官方位置制下位置只有基地 / 各处战场（战场内无子坐标），
## 因此必须走 loc，而不是只对调 col/row——否则被移动过的单位（带显式 loc）
## 规则位置不变、UI 又会把它从原区域里剔除，换位看着就像没发生（控潮者实测）。
## 返回 false 表示两者已在同一位置（不满足官方「在其他位置」），不交换。


static func swap_unit_locs(sim: Variant, a: Dictionary, b: Dictionary) -> bool:
	var la: Variant = sim.loc_of(a)
	var lb: Variant = sim.loc_of(b)
	if la == lb:
		return false
	sim.place_unit(a, lb)
	sim.place_unit(b, la)
	# 换位双方各发一条移动事件（UI 播对飞动画）
	sim.fx_push("unit_move", {"uid": int(a["uid"]), "cid": String(a["cid"]),
		"side": int(a["side"]), "from": la, "to": lb})
	sim.fx_push("unit_move", {"uid": int(b["uid"]), "cid": String(b["cid"]),
		"side": int(b["side"]), "from": lb, "to": la})
	return true


## 换换乐：把两名单位的本回合战力互换（含普朗克 [已强化] 的替代事件）。


static func _swap_might_between(sim: Variant, s: int, a: Dictionary, b: Dictionary, cid: String) -> void:
	if a.is_empty() or b.is_empty():
		return
	if int(a["uid"]) == int(b["uid"]):
		sim.log_line("「%s」：不能对同一名单位互换两次" % sim.card_name(cid), "sys")
		return
	if sim.bf_of(int(a["col"]), int(a["row"])) < 0 \
			or sim.bf_of(int(b["col"]), int(b["row"])) != sim.bf_of(int(a["col"]), int(a["row"])):
		sim.log_line("「%s」：两名单位必须在同一处战场" % sim.card_name(cid), "sys")
		return
	var ma_sw: Variant = sim._eff_might(a)
	var mb_sw: Variant = sim._eff_might(b)
	var da_sw = mb_sw - ma_sw
	var db_sw = ma_sw - mb_sw
	# 普朗克 [已强化]（VEN FAQ 38）：互换中「给予我 -[M]」的事件被替换为
	# 本回合 [M]+3；另一名单位的 +[M] 事件不受影响。
	var ra_sw: Variant = int(sim.kw_of(a).get("redirect_debuff_to_buff", 0))
	var rb_sw: Variant = int(sim.kw_of(b).get("redirect_debuff_to_buff", 0))
	if da_sw < 0 and sim.is_empowered(a) and ra_sw > 0:
		da_sw = ra_sw
	if db_sw < 0 and sim.is_empowered(b) and rb_sw > 0:
		db_sw = rb_sw
	a["buff_s"] = int(a.get("buff_s", 0)) + da_sw
	b["buff_s"] = int(b.get("buff_s", 0)) + db_sw
	sim.log_line("%s「%s」：「%s」(%d) 与「%s」(%d) 本回合战力互换" % [
		sim.side_name(s), sim.card_name(cid), sim.card_name(String(a["cid"])),
		ma_sw, sim.card_name(String(b["cid"])), mb_sw], "good")


## 实现见 BattleSkills。


static func _swap_with_shadow_clone(sim: Variant, s: int, zed_uid: int, clone_uid: int) -> bool:
	return sim.BATTLE_SKILLS._swap_with_shadow_clone(sim, s, zed_uid, clone_uid)




static func zone_key(sim: Variant, c: int, r: int) -> String:
	if r == sim.HOME_ROWS[0] or r == sim.HOME_ROWS[1]:
		return "base"
	if r == sim.BF_ROW:
		# 纳什男爵 [精确]：「男爵巢穴」添置后，中缝格成为合法战场格
		if c == sim.RIFT and not sim.pit_active:
			return "rift"
		return "bf"
	if r == sim.DEPLOY[0] or r == sim.DEPLOY[1]:
		return "deploy"
	return "advance"




static func zone_label(sim: Variant, c: int, r: int) -> String:
	match sim.zone_key(c, r):
		"base":
			return "我方基地" if r == sim.HOME_ROWS[0] else "敌方基地"
		"rift":
			return "裂隙"
		"bf":
			if c == sim.RIFT and sim.pit_active:
				return "男爵巢穴"
			return "战场 A" if c < sim.RIFT else "战场 B"
		"deploy":
			return "我方部署" if r == sim.DEPLOY[0] else "敌方部署"
		_:
			return "我方推进" if r == sim.ADVANCE[0] else "敌方推进"
	return ""




static func bf_label(sim: Variant, b: int) -> String:
	if b == 2:
		return "男爵巢穴" if sim.pit_active else "?"
	if b >= 0 and b < sim.bf_grass.size() and bool(sim.bf_grass[b]):
		return "草丛"
	if b < 0 or b >= sim.bf_names.size():
		return "?"
	return String(sim.bf_names[b])


## 当前战场位的卡牌 id（用于战场效果判定）。


static func bf_id(sim: Variant, b: int) -> String:
	if b >= 0 and b < sim.bf_grass.size() and bool(sim.bf_grass[b]):
		return "grass"
	if b < 0 or b >= sim.bf_cards.size():
		return ""
	var id: Variant = String((sim.bf_cards[b] as Dictionary).get("id", ""))
	# 异画 / 重印统一到基础战场 id，效果表只维护一份。
	match id:
		"ogn-276a-298": return "ogn-276-298"
		"ogn-278a-298": return "ogn-278-298"
		"ogn-293a-298": return "ogn-293-298"
		"rad-157p-167": return "rad-157-167"
		"rad-159p-167": return "rad-159-167"
		"rad-184-167": return "rad-164-167"
	return id


## 黑市：支付 [A][A] 抽一张牌，每名玩家每回合一次（不要求控制该战场）。


static func black_market_usable(sim: Variant, s: int) -> bool:
	if bool(sim.bf_black_market_used[s]) or sim.winner != -1:
		return false
	for b in range(3 if sim.pit_active else 2):
		if sim.bf_id(b) == "rad-158-167":
			return sim._cost_affordable(s, {"power_any": 2})
	return false




static func use_black_market(sim: Variant, s: int) -> bool:
	if not sim.black_market_usable(s):
		return false
	sim._pay_single(s, {"power_any": 2})
	sim.sync_rune_counters(s)
	sim.bf_black_market_used[s] = true
	sim.draw_cards(s, 1)
	sim.log_line("  「黑市」：支付 [A][A] → 抽 1 张", "good")
	sim.changed.emit()
	return true


## 攀圣长阶：使赢得游戏所需的分数加 +1。


static func win_score(sim: Variant) -> int:
	return sim.BATTLE_SCORE.win_score(sim)


## 遗忘丰碑（SFD-209）：每名玩家在各自第三回合开始前，不能从此处得分，
## 也不会触发征服/据守效果（官方 FAQ VEN 114-115）。


static func _bf_blocks_scoring(sim: Variant, bf: int, s: int) -> bool:
	return sim.BATTLE_SCORE._bf_blocks_scoring(sim, bf, s)


## 沉没神庙（SFD-218）：以 [强力] 单位征服此处时，可支付 [1] 抽一张牌。


static func _bf_powerful_conquer_draw(sim: Variant, bf: int, s: int, force_optional: bool = false) -> bool:
	if sim.bf_id(bf) != "sfd-218-221":
		return false
	var powerful = false
	for u in sim.units_in_bf(s, bf):
		if sim._eff_might(u) >= 5:
			powerful = true
			break
	if not powerful or not sim._cost_affordable(s, {"energy": 1}):
		return false
	if not force_optional \
			and sim._bf_offer_optional(s, bf, "sfd-218-221", "conquer",
				"此战场上留存至少一名 [强力] 单位。你可以选择支付 [1]，以此抽一张牌。"):
		return true
	sim._pay_single(s, {"energy": 1})
	sim.draw_cards(s, 1)
	sim.log_line("  「沉没神庙」：以 [强力] 单位征服 → 支付 [1] 抽 1 张", "good")
	return true


## 通用战场「征服」触发。未列出的战场目前只有文本、没有实装。
## 猎风广场：查询本回合该玩家是否已在此处享受过「首个单位/装备 -1」。
## 只查询、不占用；真正付款成功后再用 _bf_first 记为本回合已用。


static func _gale_ready(sim: Variant, s: int, bf: int) -> bool:
	return not sim.bf_turn_flags.has("%d|%d|%d|%s" % [sim.turn, s, bf, "gale"])




static func _bf_first(sim: Variant, s: int, bf: int, key: String) -> bool:
	var k = "%d|%d|%d|%s" % [sim.turn, s, bf, key]
	if sim.bf_turn_flags.has(k):
		return false
	sim.bf_turn_flags[k] = true
	return true


## 黑焰祭坛：此处拥有 [瞬息] 的单位获得 [壁垒]。


static func _bf_grants_bulwark(sim: Variant, u: Dictionary) -> bool:
	var b: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if b < 0:
		return false
	if bool(u.get("fleeting", false)) and sim.bf_id(b) == "unl-208-219":
		return true
	# 塔里克：此处的其他友方单位获得 [壁垒]（光环，自身不吃）
	for au in sim.units_in_bf(int(u.get("side", -1)), b):
		if int(au["uid"]) == int(u.get("uid", -1)):
			continue
		if bool(sim.eff_of(String(au["cid"])).get("aura_bulwark_here", false)):
			return true
	return false


## 已实装「征服 / 据守」触发效果的战场 id。只有这些才需要上结算链；
## 未实装效果的战场直接跳过，避免每处战场都凭空多一个空触发窗。


static func _bf_place_trigger(sim: Variant, bf: int, s: int, trigger: String) -> bool:
	if not sim._use_trigger_chain():
		return false
	var bid: Variant = sim.bf_id(bf)
	var pool: Array = sim.BF_HOLD_EFFECTS if trigger == "hold" else sim.BF_CONQUER_EFFECTS
	if not pool.has(bid):
		return false
	sim._place_trigger_items([{
		"owner": s, "cid": bid, "kind": "bf_" + trigger,
		"payload": {"bf": bf},
	}])
	return true


## 可选战场触发（选发）：官方文本写着「你可以选择……」的效果，人类必须先确认；
## AI / 无交互路径维持原来的「有条件就发动」，避免 AI 行为回归。
## 返回 true = 已经挂起确认，调用方应直接 return，等玩家选完再由 bf_optional_do 重入。


static func _bf_offer_optional(sim: Variant, s: int, bf: int, bid: String, trigger: String, desc: String) -> bool:
	if not sim.ui_reactions or sim._ai_decides(s):
		return false
	# 同一次结算里已经有别的待决（例如链上的选目标）：不叠第二层浮层，
	# 否则玩家看到的是两个互相覆盖的按钮组。可选效果按「不发动」处理——
	# 自动替玩家支付费用是违规的，跳过才是合法选择。
	if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
			or not sim.pending_peek.is_empty() or not sim.pending_counter.is_empty():
		sim.log_line("%s：战场「%s」可选触发因其它待决未结算 → 本次不发动" % [
			sim.side_name(s), sim.bf_label(bf)], "sys")
		return true
	sim.pending_target = {
		"side": s, "kind": "choice",
		"title": "战场「%s」· 可选触发" % sim.bf_label(bf),
		"description": desc,
		"options": ["发动", "不发动"],
		"option_actions": [
			{"type": "bf_optional_do", "bf": bf, "bid": bid,
				"trigger": trigger, "side": s},
			{"type": "skip"}],
	}
	sim.log_line("%s：战场「%s」可选触发 → 等待确认" % [
		sim.side_name(s), sim.bf_label(bf)], "sys")
	sim.changed.emit()
	return true


## 流星疗泉（unl-215-219）：在此处打出单位时的「可选」移回基地。
## 候选 = 自己在此处控制的「另一名」单位（不含刚打出的那张）。
## 返回 true = 已处理（自动移动 / 已挂起确认 / 因其它待决跳过）。


static func _offer_springs_move(sim: Variant, s: int, bf: int, new_uid: int) -> bool:
	var cands: Array = []
	for u_s in sim.units_in_bf(s, bf):
		if int(u_s["uid"]) != new_uid:
			cands.append(u_s)
	if cands.is_empty():
		return false
	if not sim.ui_reactions or sim._ai_decides(s):
		# AI 不能无脑把第一只移回基地。值得发动的情况：
		#   · 黄（序理）乐芙兰的复制体：移回基地避开战斗击杀，保留到开始阶段由
		#     [瞬息] 摧毁 → [绝念] 抽 2（平时只抽 1）；
		#   · 其他复制体：本身活跃、且「基地 → 另一处战场」存在可打/可拿分的落点
		#     （疗泉把分身送回基地后，它还能正常移动去另一个战场）。
		# 普通单位/没有出路的复制体一律不发动。
		var pick_sm: Dictionary = {}
		var pick_v = -1.0
		var n_bf_sm: int = 3 if sim.pit_active else 2
		for u_s in cands:
			if not bool(u_s.get("legend_mirror", false)):
				continue
			if bool(u_s.get("exhausted", false)) or sim.unit_move_locked(u_s):
				continue
			var um_sm: Variant = sim._eff_might(u_s)
			if um_sm <= 0:
				continue
			var copied = String(u_s.get("copied_from", ""))
			if copied == "unl-172-219" or copied == "unl-172a-219":
				sim.log_line("  「流星疗泉」：「%s」（黄妖姬复制体）移回基地 → 保留到开始阶段，"
					% sim.card_name(String(u_s["cid"])) + "由[瞬息]触发[绝念]抽 2", "good")
				# 走真正的移动流程：横置 + 移动触发（天角牧者抽牌等）。
				sim.move_unit_loc(int(u_s["uid"]), sim.LOC_BASE, true)
				return true
			# 是否有一个「从基地能打进去」的其他战场？
			var viable = false
			for tb_sm in range(n_bf_sm):
				if tb_sm == bf:
					continue
				var enemy_sm = 0
				for eu_sm in sim.units_in_bf(1 - s, tb_sm):
					enemy_sm += sim._eff_might(eu_sm)
				var mine_sm = 0
				for mu_sm in sim.units_in_bf(s, tb_sm):
					mine_sm += sim._eff_might(mu_sm)
				if int(sim.control[tb_sm]) != s or enemy_sm > 0:
					if um_sm + mine_sm >= enemy_sm:
						viable = true
						break
			if viable and um_sm > pick_v:
				pick_sm = u_s
				pick_v = um_sm
		if pick_sm.is_empty():
			sim.log_line("  「流星疗泉」：AI 选择不发动（没有值得重新部署的复制体）", "sys")
			return true
		sim.log_line("  「流星疗泉」：「%s」（复制体）移回基地 → 之后可移动到另一处战场"
			% sim.card_name(String(pick_sm["cid"])), "good")
		sim.move_unit_loc(int(pick_sm["uid"]), sim.LOC_BASE, true)
		return true
	# 与 _bf_offer_optional 同口径：同一次结算里已有待决时不叠第二层浮层，
	# 可选效果按「不发动」处理（跳过是合法选择）。
	if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
			or not sim.pending_peek.is_empty() or not sim.pending_counter.is_empty():
		sim.log_line("%s：战场「流星疗泉」可选触发因其它待决未结算 → 本次不发动" % [
			sim.side_name(s)], "sys")
		return true
	var opts: Array = ["不移动"]
	var acts: Array = [{"type": "skip"}]
	for u_c in cands:
		var uc = u_c as Dictionary
		opts.append("移回「%s」" % sim.card_name(String(uc["cid"])))
		acts.append({"type": "springs_move", "bf": bf, "uid": int(uc["uid"])})
	sim.pending_target = {
		"side": s, "kind": "choice",
		"title": "战场「%s」· 可选触发" % sim.bf_label(bf),
		"description": "你可以选择将自己在此处控制的另一名单位移动到其基地。",
		"options": opts, "option_actions": acts,
	}
	sim.log_line("%s：战场「%s」可选触发 → 等待确认" % [sim.side_name(s), sim.bf_label(bf)], "sys")
	sim.changed.emit()
	return true




static func _bf_on_conquer(sim: Variant, bf: int, s: int, force_optional: bool = false) -> void:
	return sim.BATTLE_BF._bf_on_conquer(sim, bf, s, force_optional)
## 通用战场「据守」触发。未列出的战场目前只有文本、没有实装。


static func _bf_on_hold(sim: Variant, bf: int, s: int, force_optional: bool = false) -> void:
	return sim.BATTLE_BF._bf_on_hold(sim, bf, s, force_optional)
## 部署带落点：优先空格（保持旧行为），整条带都叠满时允许落在第 0 列。
## 单位不再受「一格一单位」限制，因此永远有合法落点。


static func _first_deploy_col(sim: Variant, s: int) -> int:
	var drow: int = sim.DEPLOY[s]
	for cc in range(sim.W):
		if cc != sim.RIFT and sim.units_at(cc, drow).is_empty():
			return cc
	return 0


# ---------- 领域 / 分色符文 ----------

## 领域键：单色 = "fury"；多色 = "fury|chaos"；无色 = ""。
## 规则 135.2.e.6.c：多色卡上的 [c] 可以用其**任一**领域的符能支付——
## 例如 距破之舞（翠意+混沌）[1][c] → [g] 或 [p] 均可；[急速] 同理（805.1.b.1）。
## 卡牌进 sim 时把 power_domain 归一成这个键（见 _init 的 _normalize_card）。
