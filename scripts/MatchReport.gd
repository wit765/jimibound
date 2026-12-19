extends RefCounted
## 专用服务器的战报生成：与 BattleScreen 导出的复盘 JSON / Markdown 同格式。
##
## 服务器没有 UI，所以这里只依赖 sim 本身 + 服务器记录的快照帧，
## 不碰 AppState / 控件。客户端收到战报后走原有 `_net_on_report_received` 落盘。

const SeedCode := preload("res://scripts/SeedCode.gd")


## 结构化复盘 JSON（开始页「战报回放」可直接读）。
static func build(sim: Variant, seed_value: int, selector: Dictionary, setup: Dictionary,
		deck_names: Array, snapshots: Array) -> Dictionary:
	var card_sig := SeedCode.card_sig(setup, sim.cards, sim.bf_cards)
	var bf_ids: Array = []
	for c in (sim.bf_cards as Array):
		bf_ids.append(String((c as Dictionary).get("id", "")))
	var name0 := String(deck_names[0]) if deck_names.size() > 0 else ""
	var name1 := String(deck_names[1]) if deck_names.size() > 1 else ""
	var combined := name0
	if name1 != "":
		combined = ("%s vs %s" % [name0, name1]) if name0 != "" else name1
	return {
		"format": "riftbound-replay",
		"version": 1,
		"created": Time.get_datetime_string_from_system(),
		"meta": {
			"seed": int(seed_value),
			"seed_code": SeedCode.encode(seed_value, selector, setup,
				{"deck_name": combined, "card_sig": card_sig}),
			"ai_strength": "",
			"card_sig": card_sig,
			"mode": String(sim.mode),
			"first_side": int(sim.first_side),
			"winner": int(sim.winner),
			"score": [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])],
			"turns": int(sim.turn),
			"deck_name": combined,
			"deck_name_0": name0,
			"deck_name_1": name1,
			"format": String(setup.get("format", "wild")),
			"app": "jimibound",
		},
		"bundle": selector.duplicate(true),
		"setup": setup.duplicate(true),
		"battlefields": (sim.bf_names as Array).duplicate(),
		"battlefields_ids": bf_ids,
		"decks": {
			"side0": _deck_of(sim, 0),
			"side1": _deck_of(sim, 1),
			"side0_runes": _runes_of(sim, 0),
			"side1_runes": _runes_of(sim, 1),
		},
		"log": (sim.battle_log as Array).duplicate(true),
		"snapshots": (snapshots as Array).duplicate(true),
	}


## 人读的 Markdown：设置 / 双方卡表 / 完整时间线 / 复盘说明。
static func markdown(data: Dictionary, sim: Variant, seed_value: int,
		deck_names: Array) -> String:
	var out: Array = []
	var meta_d: Dictionary = data.get("meta", {})
	var name0 := String(meta_d.get("deck_name_0", ""))
	var name1 := String(meta_d.get("deck_name_1", ""))
	if name0 == "":
		name0 = "（卡池预构筑）"
	if name1 == "":
		name1 = "（卡池预构筑）"
	out.append("# 对局战报 · 专用服务器 · 种子 %d" % int(seed_value))
	out.append("")
	out.append("- 模式：%s · 先手：玩家 %d · 赛制：%s" % [
		String(sim.mode), int(sim.first_side) + 1,
		"标准" if String(meta_d.get("format", "wild")) == "normal" else "狂野"])
	out.append("- 玩家 1 卡组：%s" % name0)
	out.append("- 玩家 2 卡组：%s" % name1)
	out.append("- 传奇：%s / %s" % [_legend_name(sim, 0), _legend_name(sim, 1)])
	out.append("- 英雄：%s / %s" % [_hero_name(sim, 0), _hero_name(sim, 1)])
	var bf_shown: Array = sim.bf_names.slice(0, mini(2, sim.bf_names.size()))
	out.append("- 战场：%s" % " / ".join(bf_shown))
	var win_d := int(meta_d.get("winner", sim.winner))
	var score_d: Array = meta_d.get("score", [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])])
	out.append("- 结果：%s · 比分 %d:%d · 共 %d 回合 · 战报快照 %d 帧" % [
		("未结束" if win_d < 0 else ("玩家 %d" % (win_d + 1))),
		int(score_d[0]) if score_d.size() > 0 else 0,
		int(score_d[1]) if score_d.size() > 1 else 0,
		int(meta_d.get("turns", sim.turn)),
		(data.get("snapshots", []) as Array).size()])
	out.append("")
	out.append("## 种子复现")
	out.append("")
	out.append("- 种子：`%d`" % int(seed_value))
	out.append("- 开始页「种子导入」粘贴下面的种子码可复现双方卡组 / 战场 / 牌序。")
	out.append("")
	out.append("```")
	out.append(String(meta_d.get("seed_code", "")))
	out.append("```")
	out.append("")
	out.append("## 卡表")
	out.append("")
	out.append("### 玩家 1（side 0）· %s" % name0)
	out.append_array(_deck_lines(sim, 0))
	out.append("")
	out.append("### 玩家 2（side 1）· %s" % name1)
	out.append_array(_deck_lines(sim, 1))
	out.append("")
	out.append("## 战报")
	out.append("")
	for e in (data.get("log", sim.battle_log) as Array):
		var m := String((e as Dictionary).get("m", ""))
		if m.begins_with("──"):
			out.append("")
			out.append("### " + m.trim_prefix("──").trim_suffix("──").strip_edges())
		else:
			out.append("- " + m)
	out.append("")
	out.append("## 复盘")
	out.append("")
	out.append("同目录的 JSON 是完整复盘文件（含逐帧棋盘状态与视觉事件），")
	out.append("开始页「战报回放」或对局菜单「载入复盘」选中即可回放。")
	return "\n".join(out) + "\n"


static func _deck_of(sim: Variant, side: int) -> Array:
	if side == 0:
		return (sim.custom_player_deck if not (sim.custom_player_deck as Array).is_empty() \
			else sim.deck_template).duplicate()
	return (sim.custom_opp_deck if not (sim.custom_opp_deck as Array).is_empty() \
		else sim.deck_template).duplicate()


static func _runes_of(sim: Variant, side: int) -> Array:
	if side == 0:
		return (sim.custom_player_runes if not (sim.custom_player_runes as Array).is_empty() \
			else sim.rune_deck_template).duplicate(true)
	return (sim.custom_opp_runes if not (sim.custom_opp_runes as Array).is_empty() \
		else sim.rune_deck_template).duplicate(true)


static func _deck_lines(sim: Variant, side: int) -> Array:
	var out: Array = []
	var order: Array = []
	var counts := {}
	for cid in _deck_of(sim, side):
		var c := String(cid)
		if not counts.has(c):
			order.append(c)
			counts[c] = 0
		counts[c] = int(counts[c]) + 1
	for c in order:
		out.append("- %s ×%d" % [sim.card_name(String(c)), int(counts[c])])
	if out.is_empty():
		out.append("- （使用卡池预构筑）")
	return out


static func _legend_name(sim: Variant, side: int) -> String:
	if (sim.legend_name_side as Array).size() > side \
			and String(sim.legend_name_side[side]) != "":
		return String(sim.legend_name_side[side])
	return String((sim.legend as Dictionary).get("name", "（无）"))


static func _hero_name(sim: Variant, side: int) -> String:
	var hero: Dictionary = {}
	if (sim.hero_side as Array).size() > side:
		hero = sim.hero_side[side] as Dictionary
	if hero.is_empty():
		return "（无）"
	return String(hero.get("name", "（无）"))