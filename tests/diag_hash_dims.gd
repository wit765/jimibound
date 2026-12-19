extends SceneTree
## 诊断续 7：给卡面加「特征哈希桶」能消灭多少有害碰撞？
## 把 kw（关键词）+ 效果表布尔标志键 + op 名 全部当作 token，
## 哈希进 K 个桶（带符号），拼在现有 24 维后面。
## 统计不同 K 下的有害碰撞率，给出维数取值的依据。
## godot --headless --path . --script res://tests/diag_hash_dims.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")

const STRUCT_KEYS := ["ops", "on_play", "hooks", "spell", "keyword", "kw", "cost",
	"target", "mode", "modes", "choice", "choices", "text", "name", "id"]


func _tokens(s: Variant, cid: String) -> Array:
	var out: Array = []
	var card: Dictionary = s.cards.get(cid, {}) as Dictionary
	for k in (card.get("kw", []) as Array):
		out.append("kw:" + String(k))
	var eff: Dictionary = s.eff_of(cid)
	for ek in eff.keys():
		var nm := String(ek)
		if nm in STRUCT_KEYS:
			continue
		var val: Variant = eff[ek]
		if typeof(val) == TYPE_BOOL and bool(val):
			out.append("flag:" + nm)
	var ops: Array = (eff.get("ops", []) as Array).duplicate()
	ops.append_array(eff.get("on_play", []) as Array)
	var hooks: Dictionary = eff.get("hooks", {}) as Dictionary
	for hk in hooks.keys():
		for o in (hooks[hk] as Array):
			ops.append(o)
	var sp: Dictionary = s.spell_of(cid)
	ops.append_array(sp.get("ops", []) as Array)
	for op_v in ops:
		var op: Dictionary = op_v
		out.append("op:" + String(op.get("op", "")))
		# 数值幅度也进 token，区分 1 点伤害与 4 点伤害
		for nk in ["n", "amount", "value", "s", "might"]:
			if op.has(nk):
				out.append("mag:%s=%s" % [nk, str(op[nk])])
	return out


func _hash(tok: String, k: int) -> int:
	# FNV-1a 32 位，稳定可复现
	var h := 2166136261
	for i in range(tok.length()):
		h = h ^ tok.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	return int(h % k)


func _init() -> void:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	var uniq: Dictionary = {}
	for cid_v in (s.cards.keys() as Array):
		var cid := String(cid_v)
		var c: Dictionary = s.cards[cid]
		var key := "%s|%s" % [String(c.get("name", "")), String(c.get("desc", ""))]
		if not uniq.has(key):
			uniq[key] = cid
	var ids: Array = []
	for k in uniq.keys():
		ids.append(String(uniq[k]))
	var pool := _pool(s)
	for K in [8, 16, 24, 32, 48, 64]:
		_bench(s, ids, "全卡池", K)
		_bench(s, pool, "卡组池", K)
	quit(0)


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


func _spec(s: Variant, cid: String, K: int) -> String:
	var parts: Array = []
	for x in DI._card_vec(s, cid):
		parts.append("%.2f" % x)
	var buckets: Array = []
	buckets.resize(K)
	buckets.fill(0.0)
	for tok in _tokens(s, cid):
		buckets[_hash(String(tok), K)] += 1.0
	for b in buckets:
		parts.append("%.2f" % float(b))
	return ",".join(parts)


func _rules(s: Variant, cid: String) -> String:
	var c: Dictionary = s.cards.get(cid, {}) as Dictionary
	var toks: Array = _tokens(s, cid)
	toks.sort()
	return "%s/%s/%s/%s" % [str(c.get("energy", 0)), str(c.get("might", 0)),
		str(c.get("power", 0)), "|".join(toks)]


func _bench(s: Variant, ids: Array, label: String, K: int) -> void:
	var g: Dictionary = {}
	for cid_v in ids:
		var k := _spec(s, String(cid_v), K)
		if not g.has(k):
			g[k] = []
		(g[k] as Array).append(String(cid_v))
	var harm := 0
	var harm_cards := 0
	for k in g.keys():
		var arr: Array = g[k] as Array
		if arr.size() < 2:
			continue
		var sigs: Dictionary = {}
		for cid in arr:
			sigs[_rules(s, String(cid))] = true
		if sigs.size() > 1:
			harm += 1
			harm_cards += arr.size()
	print("  %s K=%-3d 有害碰撞 %d 组 / %d 张（%.1f%%）" % [
		label, K, harm, harm_cards, 100.0 * float(harm_cards) / maxf(1.0, float(ids.size()))])
