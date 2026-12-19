extends "res://tests/EffectTestBase.gd"
## 回归：天界双足龙 rad-092 的 rune_channel_bonus + 动员/万世催化石 channel_or_draw。
##
## FAQ：控制天界双足龙时打出「动员」，符文牌堆只剩 1 枚，还能抽牌吗？
##   → 不能。额外那枚休眠符文是光环追加的，不计入「本次召出数」；
##     本次召出 1 枚正好满足动员的 n=1，因此不触发抽牌 fallback。
##
## 断言口径：
##   · 额外符文只在「正常召出 n 枚」成功且符文牌堆仍非空时追加；
##   · 抽牌 fallback 只看「本次正常召出数 < n」，与额外那枚无关；
##   · 抽牌边界：动员 n=1（牌堆 0/1 枚）、万世催化石 n=2（牌堆 0/1/2/3 枚）。
##
## godot --headless --path . --script res://tests/verify_channel_or_draw_dragon.gd

const DRAGON := "rad-092-167"     # 天界双足龙：rune_channel_bonus 1
const MOBILIZE := "ogn-134-298"   # 动员：channel_or_draw n=1
const CATALYST := "ogn-138-298"   # 万世催化石：channel_or_draw n=2


func _mk_case(deck_n: int) -> Variant:
	var sim: Variant = et_mk()
	et_add_unit(sim, DRAGON, 0, 0, sim.DEPLOY[0])
	# 符文牌堆只留可控数量的 body 符文；场上符文清空。
	var rd: Array = []
	for _i in range(deck_n):
		rd.append({"domain": "body", "exhausted": false})
	sim.ps[0]["rune_deck"] = rd
	(sim.ps[0]["rune_field"] as Array).clear()
	sim.sync_rune_counters(0)
	return sim


func _field_n(sim: Variant) -> int:
	return (sim.ps[0]["rune_field"] as Array).size()


func _hand_n(sim: Variant) -> int:
	return (sim.ps[0]["hand"] as Array).size()


## 从 from_idx 起的所有符文都应处于休眠（channel_or_draw 的 exhausted=true）。
func _all_new_exhausted(sim: Variant, from_idx: int) -> bool:
	var rf: Array = sim.ps[0]["rune_field"]
	for i in range(from_idx, rf.size()):
		if not bool((rf[i] as Dictionary).get("exhausted", false)):
			return false
	return true


func run() -> void:
	# ---------- 动员 n=1 ----------
	# A. 牌堆 2 枚：正常召出 1 枚 + 天界双足龙额外 1 枚；召满 n → 不抽牌。
	var a: Variant = _mk_case(2)
	var ah := _hand_n(a)
	a._apply_spell(0, MOBILIZE)
	check(_field_n(a) == 2, "A 动员+双足龙：场上应 1 正常 + 1 额外 = 2（实际 %d）" % _field_n(a))
	check(_hand_n(a) == ah, "A 召满 1 枚 → 不应抽牌（手牌 %d→%d）" % [ah, _hand_n(a)])
	check(_all_new_exhausted(a, 0), "A 正常符文与额外符文都应休眠")

	# A2. FAQ 原场景：牌堆只剩 1 枚 → 正常召出 1 枚（额外那枚已无符文可召），
	#     召满 n=1 → 不抽牌。
	var a2: Variant = _mk_case(1)
	var a2h := _hand_n(a2)
	a2._apply_spell(0, MOBILIZE)
	check(_field_n(a2) == 1, "A2 牌堆仅 1 枚：只能召出 1 枚（实际 %d）" % _field_n(a2))
	check(_hand_n(a2) == a2h, "A2 召满 1/1 → 不抽牌（FAQ：不能抽，手牌 %d→%d）" % [
		a2h, _hand_n(a2)])
	check(_all_new_exhausted(a2, 0), "A2 召出的符文应休眠")

	# B. 牌堆 0 枚：召出 0/1 → 抽 1。
	var b: Variant = _mk_case(0)
	var bh := _hand_n(b)
	b._apply_spell(0, MOBILIZE)
	check(_field_n(b) == 0, "B 动员无符文可召：场上应 0（实际 %d）" % _field_n(b))
	check(_hand_n(b) == bh + 1, "B 召出 0/1 → 抽 1（手牌 %d→%d）" % [bh, _hand_n(b)])

	# ---------- 万世催化石 n=2 ----------
	# C. 牌堆 2 枚：正常召满 2；牌堆抽空 → 无额外，也不抽牌。
	var c: Variant = _mk_case(2)
	var ch := _hand_n(c)
	c._apply_spell(0, CATALYST)
	check(_field_n(c) == 2, "C 催化石牌堆 2：应召出 2 枚（实际 %d）" % _field_n(c))
	check(_hand_n(c) == ch, "C 正常召满 2 → 不应抽牌（手牌 %d→%d）" % [ch, _hand_n(c)])
	check(_all_new_exhausted(c, 0), "C 两枚休眠")

	# D. 牌堆 3 枚：正常 2 + 额外 1；不抽牌。
	var d: Variant = _mk_case(3)
	var dh := _hand_n(d)
	d._apply_spell(0, CATALYST)
	check(_field_n(d) == 3, "D 催化石牌堆 3：应 2 正常 + 1 额外 = 3（实际 %d）" % _field_n(d))
	check(_hand_n(d) == dh, "D 召满 2（外加 1 枚）→ 不应抽牌（手牌 %d→%d）" % [dh, _hand_n(d)])
	check(_all_new_exhausted(d, 0), "D 三枚（含额外）都应休眠")

	# E. 牌堆 1 枚：额外符文不能补足「本次召出数」；召出 1/2 → 抽 1。
	var e: Variant = _mk_case(1)
	var eh := _hand_n(e)
	e._apply_spell(0, CATALYST)
	check(_field_n(e) == 1, "E 催化石牌堆 1：只能召出 1 枚（实际 %d）" % _field_n(e))
	check(_hand_n(e) == eh + 1, "E 额外符文不计入本次召出数 → 抽 1（手牌 %d→%d）" % [
		eh, _hand_n(e)])
	check(_all_new_exhausted(e, 0), "E 召出的 1 枚应休眠")

	# F. 牌堆 0 枚：召出 0/2 → 抽 2。
	var f: Variant = _mk_case(0)
	var fh := _hand_n(f)
	f._apply_spell(0, CATALYST)
	check(_field_n(f) == 0, "F 催化石无符文可召：场上应 0（实际 %d）" % _field_n(f))
	check(_hand_n(f) == fh + 2, "F 召出 0/2 → 抽 2（手牌 %d→%d）" % [fh, _hand_n(f)])

	finish("verify_channel_or_draw_dragon")