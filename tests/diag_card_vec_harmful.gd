extends SceneTree
## 诊断续 2：区分「有害碰撞」与「无害碰撞」。
## 无害 = 同 24 维向量的这几张牌，规则签名（数值/类型/领域/op+数值）也完全一样
##        —— 对玩家来说本来就是同一张牌，看不见没损失。
## 有害 = 向量相同但规则签名不同 —— 模型无法表达偏好差异。
## godot --headless --path . --script res://tests/diag_card_vec_harmful.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")


func _ops_of(s: Variant, cid: String) -> Array:
	var eff: Dictionary = s.eff_of(cid)
	var ops: Array = (eff.get("ops", []) as Array).duplicate()
	ops.append_array(eff.get("on_play", []) as Array)
	var hooks: Dictionary = eff.get("hooks", {}) as Dictionary
	for k in hooks.keys():
		for o in (hooks[k] as Array):
			ops.append(o)
	var sp: Dictionary = s.spell_of(cid)
	ops.append_array(sp.get("ops", []) as Array)
	return ops


func _rules_sig(s: Variant, cid: String) -> String:
	var c: Dictionary = s.cards[cid]
	var parts: Array = []
	for op_v in _ops_of(s, cid):
		var op: Dictionary = op_v
		var nums: Array = []
		for k in op.keys():
			var val: Variant = op[k]
			if typeof(val) == TYPE_INT or typeof(val) == TYPE_FLOAT:
				nums.append("%s=%s" % [String(k), str(val)])
			elif typeof(val) == TYPE_STRING and String(op[k]).length() < 24:
				nums.append("%s=%s" % [String(k), String(op[k])])
		nums.sort()
		parts.append(String(op.get("op", "")) + "(" + ",".join(nums) + ")")
	parts.sort()
	var doms: Array = []
	for d in (c.get("domains", []) as Array):
		doms.append(String(d))
	doms.sort()
	return "%s/%s/%s/%s/%s/%s/%s" % [
		str(c.get("energy", 0)), str(c.get("power", 0)), str(c.get("might", 0)),
		str(c.get("move", 1)), String(s.primary_type(c)), ",".join(doms), "|".join(parts)]


func _init() -> void:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	var uniq: Dictionary = {}
	for cid_v in (s.cards.keys() as Array):
		var cid := String(cid_v)
		var c: Dictionary = s.cards[cid]
		var key := "%s|%s" % [String(c.get("name", "")), String(c.get("description", ""))]
		if not uniq.has(key):
			uniq[key] = cid
	var ids: Array = []
	for k in uniq.keys():
		ids.append(String(uniq[k]))
	_bench(s, ids, "全卡池")
	_bench(s, _pool(s), "卡组池")
	quit(0)


func _vkey(v: PackedFloat32Array) -> String:
	var p: Array = []
	for x in v:
		p.append("%.3f" % x)
	return ",".join(p)


func _pool(s: Variant) -> Array:
	var f := FileAccess.open("res://data/seed_decks.json", FileAccess.READ)
	var seen: Dictionary = {}
	if f != null:
		var sd: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(sd) == TYPE_DICTIONARY:
			for k in (sd as Dictionary).keys():
				for dv in ((sd as Dictionary)[k] as Array):
					var d: Dictionary = dv
					for cid_v in (d.get("deck", []) as Array):
						seen[String(cid_v)] = true
					for cid_v in (d.get("battlefields", []) as Array):
						seen[String(cid_v)] = true
	var out: Array = []
	for cid_v in seen.keys():
		if s.cards.has(String(cid_v)):
			out.append(String(cid_v))
	return out


func _bench(s: Variant, ids: Array, label: String) -> void:
	var g: Dictionary = {}
	for cid_v in ids:
		var cid := String(cid_v)
		var k := _vkey(DI._card_vec(s, cid))
		if not g.has(k):
			g[k] = []
		(g[k] as Array).append(cid)
	var harm_groups := 0
	var harm_cards := 0
	var same_groups := 0
	var same_cards := 0
	for k in g.keys():
		var arr: Array = g[k] as Array
		if arr.size() < 2:
			continue
		var sigs: Dictionary = {}
		for cid in arr:
			sigs[_rules_sig(s, String(cid))] = true
		if sigs.size() > 1:
			harm_groups += 1
			harm_cards += arr.size()
		else:
			same_groups += 1
			same_cards += arr.size()
	print("=== %s（%d 张）===" % [label, ids.size()])
	print("  有害碰撞：%d 组 / %d 张（%.0f%% 的牌彼此无法区分）" % [
		harm_groups, harm_cards, 100.0 * float(harm_cards) / maxf(1.0, float(ids.size()))])
	print("  无害碰撞：%d 组 / %d 张（数值与能力完全相同，只是同名异卡）" % [
		same_groups, same_cards])
