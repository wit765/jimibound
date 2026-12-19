extends RefCounted
## 本地小模型牌手工具：把「合法动作列表」压成文本选择题。
##
## 状态（2026-11-20）：qwen 四档已从游戏难度列表下线，本文件不再接入对局主循环；
## 仅保留 build / parse_pick / describe 给离线推演、战报分析和回归测试使用。
##
## 设计口径：
##   · 模型只输出一个编号，永远不可能产生非法动作（真值由 enumerate_actions 给）；
##   · 局面压成 1–2k token 的纯文本，不塞卡面全文；
##   · 超时 / 非 200 / 解析失败 → 调用方回落 plan_action（这里不抛异常）。
##
## 后端走 OpenAI 兼容的 /chat/completions（Ollama、LM Studio、llama.cpp server、vLLM 都行）。

const AppState := preload("res://scripts/AppState.gd")
const DeckAI := preload("res://scripts/DeckAI.gd")

const MAX_ACTIONS := 32


## 当前强度是否要用模型。
static func enabled() -> bool:
	return AppState.ai_tier_mode() != "off"


## 旧版「每回合只问一次」开关；qwen 档下线后恒为 false，仅为兼容旧调用保留。
static func per_turn_only() -> bool:
	return AppState.ai_tier_mode() == "turn"


## 组装 system / user 两段提示。actions 来自 sim.enumerate_actions(s)。
static func build(sim: Variant, s: int, actions: Array) -> Dictionary:
	var sys := _system_prompt(sim, s)
	var lines: Array = []
	lines.append("【局面】")
	lines.append("第 %d 回合 · 你 %d : 对手 %d 分（%d 分获胜）" % [
		int(sim.turn), int(sim.ps[s]["score"]), int(sim.ps[1 - s]["score"]),
		int(sim.win_score())])
	lines.append("可用法力 %d · 手牌 %d 张：%s" % [
		int(sim.ready_runes(s)), (sim.ps[s]["hand"] as Array).size(),
		_hand_text(sim, s)])
	lines.append(_board_text(sim, s))
	lines.append("【可行动作】")
	var n := mini(actions.size(), MAX_ACTIONS)
	for i in range(n):
		lines.append("%d. %s" % [i + 1, describe(sim, s, actions[i] as Dictionary)])
	if actions.size() > n:
		lines.append("%d. （其余动作省略，选 结束回合 也可以）" % (n + 1))
	lines.append("")
	lines.append("只输出 JSON：{\"pick\": 编号, \"why\": \"不超过 20 字\"}")
	return {"system": sys, "user": "\n".join(lines), "count": n}


## 从模型回复里取出编号；1..n 之外一律返回 -1。
static func parse_pick(text: String, n: int) -> int:
	var t := text.strip_edges()
	# 允许模型夹带 markdown / 解释，抓第一个整数或 "pick": N。
	var re := RegEx.new()
	re.compile("\"pick\"\\s*:\\s*(\\d+)")
	var m := re.search(t)
	if m != null:
		var k := int(m.get_string(1))
		return k if k >= 1 and k <= n else -1
	re = RegEx.new()
	re.compile("\\b(\\d{1,3})\\b")
	m = re.search(t)
	if m != null:
		var k2 := int(m.get_string(1))
		return k2 if k2 >= 1 and k2 <= n else -1
	return -1


## 取出模型自己写的简短理由（不是隐藏思维链；没有就返回空）。
static func parse_why(text: String) -> String:
	var re := RegEx.new()
	re.compile("\"why\"\\s*:\\s*\"([^\"]*)\"")
	var m := re.search(text)
	return m.get_string(1) if m != null else ""


## 把一条动作翻成人话（模型与战报共用）。
static func describe(sim: Variant, s: int, a: Dictionary) -> String:
	var hand: Array = sim.ps[s]["hand"]
	match String(a.get("type", "end")):
		"hero":
			var hc: Dictionary = sim.hero_for_side(s)
			return "从英雄槽打出英雄「%s」（%d 费 %d 战力）→ 基地" % [
				sim.card_name(String(hc.get("id", ""))) if not hc.is_empty() else "?",
				int(hc.get("energy", 0)), int(hc.get("might", 0))]
		"play":
			var hi := int(a.get("hi", -1))
			var cid := String(hand[hi]) if hi >= 0 and hi < hand.size() else ""
			var nm := "?"
			if cid != "":
				nm = String(sim.card_name(cid))
			var c: Dictionary = sim.cards.get(cid, {})
			var col := int(a.get("col", 0))
			# col 只是部署列，不代表实际落点：开放/控制的战场才进战场，否则落基地。
			# 与 play_card 共用 unit_play_landing_bf，战报文案才不会被误读。
			var land := "基地"
			if cid != "":
				var lb := int(sim.unit_play_landing_bf(s, cid, col))
				if lb >= 0:
					land = "战场 %s" % (["A", "B", "巢穴"][clampi(lb, 0, 2)])
			return "打出单位「%s」（%d 费 %d 战力）→ %s" % [
				nm, int(c.get("energy", 0)), int(c.get("might", 0)), land]
		"spell":
			var shi := int(a.get("hi", -1))
			var scid := String(hand[shi]) if shi >= 0 and shi < hand.size() else ""
			var sc: Dictionary = sim.cards.get(scid, {})
			var tgt := ""
			var uid := int(a.get("uid", -1))
			if uid >= 0:
				tgt = " → 目标「%s」" % _uid_name(sim, uid)
			return "施放「%s」（%d 费）%s" % [
				sim.card_name(scid) if scid != "" else "?", int(sc.get("energy", 0)), tgt]
		"gear":
			var ghi := int(a.get("hi", -1))
			var gcid := String(hand[ghi]) if ghi >= 0 and ghi < hand.size() else ""
			return "打出装备「%s」" % (sim.card_name(gcid) if gcid != "" else "?")
		"equip":
			var equ := int(a.get("gu", -1))
			var eg: Dictionary = sim.gear_by_uid(equ)
			return "装配「%s」到收益最高的友方单位" % (
				sim.card_name(String(eg.get("cid", ""))) if not eg.is_empty() else "?")
		"move":
			var who := _uid_name(sim, int(a.get("uid", -1)))
			var tb := int(sim.bf_of(int(a.get("c", 0)), int(a.get("r", 0))))
			var extra := ""
			if tb >= 0:
				var foe_m := 0
				var foe_n := 0
				for x in sim.units_in_bf(1 - s, tb):
					foe_n += 1
					# 战报里的「对守军 N 战力」按防守身份算：否则漏掉 [坚守] /
					# 无极剑圣独守 +2，会写出「对守军 2 战力」而实际是 4。
					foe_m += int(sim._ai_defender_might(x))
				if foe_n > 0:
					# 把「这一脚能拿到什么」写进动作描述，模型档位也能权衡。
					extra = "（开战：对守军 %d 战力" % foe_m
					if int(sim.control[tb]) == 1 - s and sim._ai_holds_only(1 - s, tb):
						extra += "；打掉 = 剥夺对手唯一据守点）"
					else:
						extra += "）"
			return "移动「%s」→ %s%s" % [who,
				"战场 A" if tb == 0 else ("战场 B" if tb == 1 else "基地"), extra]
		"ambush_set":
			var ahi := int(a.get("hi", -1))
			var acid := String(hand[ahi]) if ahi >= 0 and ahi < hand.size() else ""
			return "把「%s」作为待命牌面朝下放置" % (sim.card_name(acid) if acid != "" else "?")
		"ambush_flip":
			var fi := int(a.get("idx", -1))
			var fcid := ""
			if fi >= 0 and fi < (sim.ambush[s] as Array).size():
				fcid = String((sim.ambush[s] as Array)[fi])
			return "翻开待命「%s」" % (sim.card_name(fcid) if fcid != "" else "?")
		"empower":
			var eu := int(a.get("uid", -1))
			var egid := int(a.get("guid", -1))
			if eu >= 0:
				return "强化单位「%s」" % _uid_name(sim, eu)
			if egid >= 0:
				var eg: Dictionary = sim.gear_by_uid(egid)
				return "强化装备「%s」" % (
					sim.card_name(String(eg.get("cid", ""))) if not eg.is_empty() else "?")
			return "强化"
		"legend_t":
			return "发动传奇技能（横置休眠）"
		"unit_skill":
			var su := int(a.get("uid", -1))
			var sk: Dictionary = a.get("skill", {})
			var op := String(sk.get("op", ""))
			return "发动「%s」的技能%s" % [
				_uid_name(sim, su), ("（%s）" % op) if op != "" else ""]
		"end":
			return "结束回合"
		_:
			return "执行「%s」" % String(a.get("type", "?"))


static func _uid_name(sim: Variant, uid: int) -> String:
	for u in sim.units:
		if int(u["uid"]) == uid:
			return "%s（%d 战力）" % [sim.unit_name(u),
				int(sim._eff_might(u))]
	return "?"


static func _hand_text(sim: Variant, s: int) -> String:
	var hand: Array = sim.ps[s]["hand"]
	if hand.is_empty():
		return "（空）"
	var parts: Array = []
	for cid in hand:
		var c: Dictionary = sim.cards.get(String(cid), {})
		var d := _short_desc(sim, String(cid))
		parts.append("%s(%d费/%d战力%s)" % [sim.card_name(String(cid)),
			int(c.get("energy", 0)), int(c.get("might", 0)),
			("：" + d) if d != "" else ""])
	return "、".join(parts)


static func _board_text(sim: Variant, s: int) -> String:
	var out: Array = []
	for b in range(3 if bool(sim.pit_active) else 2):
		var mine: Array = []
		for u in sim.units_in_bf(s, b):
			mine.append(_unit_text(sim, u))
		var foe: Array = []
		for u in sim.units_in_bf(1 - s, b):
			foe.append(_unit_text(sim, u))
		var ctrl := int(sim.control[b])
		out.append("战场 %s：我方 [%s] vs 敌方 [%s] · 控制：%s" % [
			"A" if b == 0 else ("B" if b == 1 else "男爵巢穴"),
			"、".join(mine) if not mine.is_empty() else "无",
			"、".join(foe) if not foe.is_empty() else "无",
			"你" if ctrl == s else ("对手" if ctrl == 1 - s else "无人")])
	var base: Array = []
	for u in sim.units:
		if int(u["side"]) == s and int(sim.bf_of(int(u["col"]), int(u["row"]))) < 0:
			base.append(_unit_text(sim, u))
	out.append("你的基地后备：%s" % ("、".join(base) if not base.is_empty() else "无"))
	out.append("对手手牌 %d 张 · 对手剩余法力 %d" % [
		(sim.ps[1 - s]["hand"] as Array).size(), int(sim.ready_runes(1 - s))])
	return "\n".join(out)


static func _unit_text(sim: Variant, u: Dictionary) -> String:
	var d := _short_desc(sim, String(u["cid"]))
	return "%s(%d%s%s)" % [sim.card_name(String(u["cid"])), int(sim._eff_might(u)),
		"·休" if bool(u.get("exhausted", false)) else "",
		("：" + d) if d != "" else ""]


## 卡面效果压成一行短文本；卡牌全名已在动作描述里，这里只补关键效果。
static func _short_desc(sim: Variant, cid: String) -> String:
	if cid == "":
		return ""
	var c: Dictionary = sim.cards.get(cid, {})
	var d := String(c.get("desc", c.get("description", ""))).replace("\n", " ").strip_edges()
	if d.length() > 80:
		d = d.substr(0, 80) + "…"
	return d


static func _system_prompt(sim: Variant, s: int) -> String:
	var lg := String((sim.legend as Dictionary).get("name", ""))
	var tip := ""
	if String(sim.deck_ai_kind) == "reksai" or lg == "虚空遁地兽":
		tip = "这局你打「挖机（雷克塞）」：靠征服触发传奇翻牌库顶、靠便宜单位铺频率抢分；" \
			+ "领先时别做亏本交换，落后时抢奇数分，最后一分必须靠据守或同回合控全场。"
	elif DeckAI.profile_for(sim, s) == "irelia":
		tip = "这局你打「刀锋舞者（艾瑞莉娅）」：前期用便宜单位（迅捷蟹）抢首分，" \
			+ "天角牧者早点站场靠移动抽牌；领先时别做亏本交换，" \
			+ "第 8 分必须靠据守或同回合控制全部战场。"
	return "你在打一局卡牌游戏（Riftbound 规则），需要从给定编号里选一个动作。\n" \
		+ tip + "\n" \
		+ "规则要点：每回合先据守控制中的战场得分（每战场每回合 1 分），" \
		+ "单位进入战场需要移动；战斗按双方战力总和比较，战力高的一方留在场上。" \
		+ "8 分获胜，但第 8 分必须来自据守，或同回合控制全部战场 / 两个战场都得分。\n" \
		+ "卡面效果已附在名称后的括号里；动作列表已经是引擎过滤后的合法动作，只能选列表里的编号。\n" \
		+ "只输出一个 JSON 对象：{\"pick\": 编号, \"why\": \"不超过 20 字\"}，不要解释其它内容。"