extends SceneTree
## 诊断续 5：为什么 55% 的牌在观测里是黑盒 —— 效果表用「布尔标志键」写法，
## 而 _effect_tag_set 只认 ops / on_play / hooks / spell.ops 三种数组写法。
## 量化：布尔标志键有多少种、覆盖多少张牌、能否落进现有 8 个桶。
## godot --headless --path . --script res://tests/diag_flag_keys.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")

## 结构性键：不是「效果」，不参与统计。
const STRUCT_KEYS := ["ops", "on_play", "hooks", "spell", "keyword", "kw", "cost",
	"target", "mode", "modes", "choice", "choices", "text", "name", "id"]


func _init() -> void:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	var uniq: Dictionary = {}
	for cid_v in (s.cards.keys() as Array):
		var cid := String(cid_v)
		var c: Dictionary = s.cards[cid]
		var key := "%s|%s" % [String(c.get("name", "")), String(c.get("desc", ""))]
		if not uniq.has(key):
			uniq[key] = cid

	var flag_freq: Dictionary = {}
	var cards_noop_flagonly := 0
	var cards_noop_nothing := 0
	var covered_by_flag := 0
	for k in uniq.keys():
		var cid := String(uniq[k])
		var eff: Dictionary = s.eff_of(cid)
		var tags_before: Dictionary = DI._effect_tag_set(s, cid)
		var flags: Array = []
		for ek in eff.keys():
			var name := String(ek)
			if name in STRUCT_KEYS:
				continue
			var val: Variant = eff[ek]
			if typeof(val) == TYPE_BOOL and bool(val):
				flags.append(name)
				flag_freq[name] = int(flag_freq.get(name, 0)) + 1
		if tags_before.is_empty():
			if flags.is_empty():
				cards_noop_nothing += 1
			else:
				cards_noop_flagonly += 1
				# 这些标志键里有没有能落进现有 8 桶的
				for f in flags:
					if _bucket_of(String(f)) != "":
						covered_by_flag += 1
						break
	var rows: Array = []
	for k2 in flag_freq.keys():
		rows.append([int(flag_freq[k2]), String(k2)])
	rows.sort_custom(func(x, y): return int(x[0]) > int(y[0]))
	print("规则唯一卡 %d" % uniq.size())
	print("  效果桶为空（黑盒）：%d；其中" % (cards_noop_flagonly + cards_noop_nothing))
	print("    有布尔标志键（可救）：%d" % cards_noop_flagonly)
	print("    布尔标志键也能落进现有 8 桶：%d" % covered_by_flag)
	print("    完全没有效果数据（真白板/无实现）：%d" % cards_noop_nothing)
	print("  不同布尔标志键：%d 种；前 25：" % rows.size())
	for i in range(mini(25, rows.size())):
		print("    %-38s %d" % [String((rows[i] as Array)[1]), int((rows[i] as Array)[0])])
	quit(0)


func _bucket_of(k: String) -> String:
	if k.contains("damage"):
		return "damage"
	if k.contains("destroy") or k.contains("banish"):
		return "destroy"
	if k.contains("bounce") or k.contains("return_hand"):
		return "bounce"
	if k.contains("draw") or k.contains("peek"):
		return "draw"
	if k.contains("buff") or k.contains("gain") or k.contains("might_up"):
		return "buff"
	if k.contains("debuff") or k.contains("stun"):
		return "debuff"
	if k.contains("token") or k.contains("spawn"):
		return "token"
	if k.contains("move"):
		return "move"
	return ""
