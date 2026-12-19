extends SceneTree
## 关键词生效审计：把卡面「印刷关键词」与引擎效果表的实现入口逐张对照。
##   godot --headless --path . --script res://tests/audit_keywords.gd
## 只报告「卡面印了关键词、引擎里找不到任何对应入口」的卡；不修改任何东西。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

## 印刷关键词 → 引擎入口判定（任一键命中即算有入口）
const KW_KEYS := {
	"急速": ["haste"],
	"迅捷": ["quick"],
	"强攻": ["assault", "assault_n", "assault_if_discarded"],
	"绝念": ["deathknell", "deathknell_if"],
	"法盾": ["spell_shield", "spell_shield_n", "level_spell_shield",
		"spell_shield_if_mighty"],
	"游走": ["wander", "wander_s", "begin_rune_less_wander", "wander_if_discarded",
		"wander_if_power_spent", "wander_if_xp_turn", "level_wander"],
	"待命": ["ambush"],
	"鼓舞": ["legion", "require_earlier_play", "active_if_played_other",
		"active_if_not_first_play"],
	"反应": ["reaction"],
	"坚守": ["defender", "defender_n", "defender_if_mighty"],
	"壁垒": ["bulwark"],
	"瞬息": ["fleeting"],
	"预知": ["forecast", "forecast_play", "predict", "on_play_predict"],
	"装配": ["equip"],
	"灵便": ["flexible"],
	"回响": ["echo", "echo_repeat"],
	"百炼": ["weaponmaster"],
	"伏击": ["ambush_play", "vanguard", "ambush_deploy"],
	"狩猎": ["hunt"],
	"等级": ["level", "level_might_plus", "level_spell_shield", "level_wander",
		"unit_level_ok"],
	"唯我": ["unique"],
	"后排": ["backline"],
	"强化": ["empower_cost", "empower_max"],
	"流转": ["flow"],
}

## 有些关键词入口写成 op / 光环字段，不在效果字典的顶层：用整段 JSON 子串匹配兜底
const KW_CONTAINS := {
	"百炼": ["weaponmaster"],
	"预知": ["forecast", "predict"],
	"法盾": ["aura_friendly_spell_shield"],
	"伏击": ["vanguard"],
	"强攻": ["aura_assault"],
	"坚守": ["shield_s"],
}


func _init() -> void:
	var sim: Variant = SIM.new(CARDDB.bundle_of("OGN"), 1)
	var re := RegEx.new()
	re.compile("\\[([^\\]]+)\\]（")   # 带提示文本的印刷关键词（条件提及通常不带全角括号）
	var all: Array = CARDDB.enriched_cards()
	var total := 0
	var missing := 0
	var no_entry := 0
	var report := {}
	for c in all:
		total += 1
		var cid := String((c as Dictionary).get("id", ""))
		var desc := String((c as Dictionary).get("desc", ""))
		var eff: Dictionary = sim.eff_of(cid)
		# 整张牌没有任何效果入口 → 属于「未实装卡」，不在这里按关键词逐项算
		if eff.is_empty():
			no_entry += 1
			continue
		var printed: Array = []
		for m in re.search_all(desc):
			var tok := m.get_string(1).strip_edges()
			if KW_KEYS.has(tok) and not printed.has(tok):
				printed.append(tok)
		var blob := JSON.stringify(eff)
		for kw in printed:
			var keys: Array = KW_KEYS[kw]
			var hit := false
			for k in keys:
				if eff.has(String(k)):
					hit = true
					break
			if not hit:
				for sub in (KW_CONTAINS.get(kw, []) as Array):
					if blob.find(String(sub)) >= 0:
						hit = true
						break
			# [游走] 有一批牌靠数据层从描述解析出的常驻标记（引擎未显式 wander=false 时）
			if not hit and kw == "游走" \
					and bool((c as Dictionary).get("wander", false)) \
					and not (eff.has("wander") and not bool(eff.get("wander", true))):
				hit = true
			# [迅捷]/[反应]：效果表没写时机时，引擎按卡面描述兜底（_timing_flags）。
			if not hit and (kw == "迅捷" or kw == "反应") \
					and bool(sim._timing_flags(cid).get("quick" if kw == "迅捷" else "reaction", false)):
				hit = true
			if hit:
				continue
			# [装配]/[灵便] 等只对装备有意义；[反应] 也常出现在法术表
			missing += 1
			if not report.has(kw):
				report[kw] = []
			(report[kw] as Array).append("%s %s（%s）" % [
				cid, String((c as Dictionary).get("name", "")),
				String((c as Dictionary).get("card_type", ""))])
	print("CARDS total=%d no_engine_entry=%d printed_keyword_missing=%d" % [
		total, no_entry, missing])
	var kws: Array = report.keys()
	kws.sort()
	for kw in kws:
		var arr: Array = report[kw]
		print("== [%s] 缺入口 %d 张" % [kw, arr.size()])
		for line in arr:
			print("   ", line)
	quit(0)