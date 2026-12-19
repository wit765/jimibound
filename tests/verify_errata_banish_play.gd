extends "res://tests/EffectTestBase.gd"
## FAQ 87：暴怒冲动 / 光明未来的勘误。
##   * 暴怒冲动：先把展示牌放逐，然后当作自己的牌打出；打出失败则留在放逐区。
##   * 光明未来：从下一名玩家开始依次免费打出（无视法力，仍付符能）；
##     付不起符能时退回放逐区。
## godot --headless --path . --script res://tests/verify_errata_banish_play.gd

const BLIND_FURY := "ogn-025-298"
const PROMISE := "ogn-115-298"
const UNIT := "ogn-001-298"
const POWER_UNIT := "sfd-224-221"   # 4 费 / 1 符能（calm）


func log_index(sim: Variant, needle: String, from: int = 0) -> int:
	for i in range(maxi(0, from), sim.lines.size()):
		if String((sim.lines[i] as Dictionary).get("m", "")).contains(needle):
			return i
	return -1


func unit_of(sim: Variant, cid: String) -> Dictionary:
	for u in sim.units:
		if String(u.get("cid", "")) == cid:
			return u
	return {}


func run() -> void:
	# ---------- A 暴怒冲动：先放逐，再免费打出 ----------
	var s1: Variant = et_mk()
	s1.ps[1]["deck"] = [UNIT]
	var mark: int = s1.lines.size()
	s1._opponent_top_free_play(0, BLIND_FURY)
	check(not (s1.banished[0] as Array).has(UNIT),
		"A1 成功打出后展示牌应离开放逐区")
	check(not unit_of(s1, UNIT).is_empty(), "A2 展示牌应被当作己方单位打出")
	var i_b := log_index(s1, "被放逐", mark)
	var i_p := log_index(s1, "当作自己的单位免费打出", mark)
	check(i_b >= 0 and i_p >= 0, "A3 战报应记录放逐与打出")
	check(i_b < i_p, "A4 必须先放逐、再打出（勘误顺序）")

	# ---------- B 暴怒冲动：打不出的牌留在放逐区 ----------
	var s2: Variant = et_mk()
	s2.ps[1]["deck"] = ["not-a-real-card"]
	s2._opponent_top_free_play(0, BLIND_FURY)
	check((s2.banished[0] as Array).has("not-a-real-card"),
		"B1 打出失败 → 牌应退回/保持放逐区")

	# ---------- C 光明未来：下一名玩家先免费打出，且仍付符能 ----------
	var s3: Variant = et_mk("hotseat")
	s3.ui_reactions = true
	s3.ps[0]["deck"] = [UNIT]
	s3.ps[1]["deck"] = [POWER_UNIT]
	s3.ps[1]["rune_field"] = [{"domain": "calm", "exhausted": false}]
	var m3: int = s3.lines.size()
	s3._start_promising_future(0, PROMISE)
	check(String(s3.pending_target.get("kind", "")) == "choice",
		"C1 人类应选择要放逐的牌")
	s3.resolve_target_index(0, 0)
	check(int(s3.pending_target.get("side", -1)) == 1,
		"C2 第二名玩家也应选择要放逐的牌")
	s3.resolve_target_index(1, 0)
	check((s3.banished[0] as Array).has(UNIT) \
			and (s3.banished[1] as Array).has(POWER_UNIT),
		"C3 双方应各自放逐看顶选中的一张")
	s3._resolve_all_chain_now()
	check(not unit_of(s3, UNIT).is_empty(), "C4 施法者放逐的单位应被免费打出")
	var pu := unit_of(s3, POWER_UNIT)
	check(not pu.is_empty(), "C5 下一名玩家放逐的单位也应被免费打出")
	check((s3.ps[1]["rune_field"] as Array).is_empty() and int(s3.stat_power_paid) > 0,
		"C6 免费打出仍须支付符能（符文被回收）")
	var i_next := log_index(s3, "下一名玩家开始", m3)
	var i_p1 := log_index(s3, "减费打出展示的「%s」" % s3.card_name(POWER_UNIT), m3)
	var i_p0 := log_index(s3, "减费打出展示的「%s」" % s3.card_name(UNIT), m3)
	check(i_next >= 0 and i_p1 >= 0 and i_p0 >= 0, "C7 战报应记录双方打出")
	check(i_p1 < i_p0, "C8 下一名玩家应先于施法者打出")

	# ---------- D 光明未来：付不起符能 → 退回放逐区 ----------
	var s4: Variant = et_mk("hotseat")
	s4.ui_reactions = true
	s4.ps[0]["deck"] = [UNIT]
	s4.ps[1]["deck"] = [POWER_UNIT]
	s4.ps[1]["rune_field"] = []
	s4._start_promising_future(0, PROMISE)
	s4.resolve_target_index(0, 0)
	s4.resolve_target_index(1, 0)
	s4._resolve_all_chain_now()
	check((s4.banished[1] as Array).has(POWER_UNIT),
		"D1 付不起符能 → 展示牌留在放逐区")
	check(unit_of(s4, POWER_UNIT).is_empty(), "D2 未支付符能时不得打出")

	finish("verify_errata_banish_play")