extends RefCounted
## 通用效果原语（EffectOps）。
##
## 目标：同一个 op 在 `apply_on_play` / `_apply_spell` / `_apply_rad_op` 里只保留
## 一份实现。这里只收「与结算路径无关」的原语；有路径差异的 op
## （damage / peek_pick / destroy_gear_optional / discard_draw 等）继续留在各自
## dispatcher，避免为了“统一”而改变语义。
##
## 新增原语时：
##   1. 在 COMMON_OPS 登记；
##   2. 三个 dispatcher 的对应 arm 改为调用这里；
##   3. 跑 `tests/verify_effect_schema.gd` 与 `tests/verify_card_fixes_20261202.gd`。
##
## RAD 旧词表：行为已确认一致的 5 个 op 通过 RAD_ALIASES 指向通用名；
## 其余 rad_* 与通用 op 语义不同，保持独立（不要为了去重硬并）。

const COMMON_OPS := {
	"draw": true, "predict": true, "gain_xp": true,
	"ready_all_units": true, "damage_all_units_bf": true,
	"opponent_top_play": true, "anvil_banish": true,
	"spawn_token": true, "spawn_coin": true, "destroy_gear": true,
	"channel_rune": true, "burn": true, "ready_runes": true,
}

const RAD_ALIASES := {
	"rad_draw": "draw",
	"rad_predict": "predict",
	"rad_spawn_token": "spawn_token",
	"rad_channel_rune": "channel_rune",
	"rad_ready_runes": "ready_runes",
}


static func draw(sim: Variant, s: int, cid: String, op: Dictionary,
		default_n: int = 0) -> void:
	sim.draw_cards(s, int(op.get("n", default_n)))


static func predict(sim: Variant, s: int, cid: String, op: Dictionary) -> void:
	sim.predict(s, int(op.get("n", 1)), cid)


static func gain_xp(sim: Variant, s: int, cid: String, op: Dictionary) -> void:
	var n := int(op.get("n", 1))
	sim.gain_xp(s, n)
	sim.log_line("%s「%s」：[获得] %d 经验" % [
		sim.side_name(s), sim.card_name(cid), n], "good")


static func spawn_token(sim: Variant, s: int, cid: String, op: Dictionary) -> void:
	var n := int(op.get("n", 1))
	var might := int(op.get("might", 1))
	# RAD 旧表写 name，通用表写 token_name；两种都认。
	var tname := String(op.get("token_name", op.get("name", "随从")))
	var kw: Dictionary = (op.get("kw", {}) as Dictionary).duplicate(true)
	if bool(op.get("spell_shield", false)):
		kw["spell_shield"] = true
	var active := bool(op.get("active", false))
	var fleeting := bool(op.get("fleeting", false))
	for _i in range(n):
		sim._spawn_token(s, might, tname, kw, active, fleeting)
	sim.log_line("%s「%s」：打出 %d 名 %d[S]「%s」%s" % [
		sim.side_name(s), sim.card_name(cid), n, might, tname,
		"（活跃）" if active else ""], "good")


static func spawn_coin(sim: Variant, s: int, cid: String, op: Dictionary,
		legacy_single: bool = false) -> void:
	# 旧 _apply_spell 路径固定只出 1 枚（忽略 n）；on_play/单位 [T] 才按 n。
	# 默认保持旧 on_play 口径；法术调用点显式传 legacy_single=true。
	var n := 1 if legacy_single else int(op.get("n", 1))
	var active := bool(op.get("active", false))
	# 过海费：若「你的回合」且「从正面朝下打出」→ 改为 N 枚活跃金币。
	if bool(op.get("if_ambush_on_turn", false)):
		var from_ambush := bool((sim.pending_spell as Dictionary).get("from_ambush", false))
		if from_ambush and int(sim.side) == s:
			n = int(op.get("n_ambush", n))
			active = true
	for _i in range(n):
		sim.deploy_coin(s, active)


static func ready_all_units(sim: Variant, s: int, cid: String, op: Dictionary) -> void:
	var n := 0
	for u in sim.units:
		if int(u["side"]) == s and bool(u.get("exhausted", false)):
			u["exhausted"] = false
			n += 1
	sim.log_line("%s「%s」：唤醒 %d 名单位" % [
		sim.side_name(s), sim.card_name(cid), n], "good")


static func damage_all_units_bf(sim: Variant, s: int, cid: String,
		op: Dictionary) -> void:
	var n := int(op.get("n", 0))
	var hit := 0
	for u in sim.units.duplicate():
		if sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if sim._outside_combat_immune(u):
			continue
		u["damage"] = int(u["damage"]) + n
		hit += 1
		if sim._lethal_or_replacement(u):
			sim.kill_unit(u)
	sim.log_line("%s「%s」：对战场上的单位各造成 %d 点伤害（%d 名）" % [
		sim.side_name(s), sim.card_name(cid), n, hit], "bad")


static func opponent_top_play(sim: Variant, s: int, cid: String,
		op: Dictionary) -> void:
	sim._opponent_top_free_play(s, cid)


static func anvil_banish(sim: Variant, s: int, cid: String, op: Dictionary,
		src_gear_uid: int = -1) -> void:
	sim.anvil_banish_top(s, cid, src_gear_uid)


static func destroy_gear(sim: Variant, s: int, cid: String, op: Dictionary,
		use_prechain: bool = true) -> bool:
	# 法术路径优先使用上链前选定的装备；on_play 旧实现忽略 prechain，显式传 false。
	var tgt: Dictionary = {}
	if use_prechain and int(sim._prechain_gear_uid) >= 0:
		tgt = sim._any_gear_by_uid(int(sim._prechain_gear_uid))
	if tgt.is_empty():
		tgt = sim._pick_gear_to_destroy(s)
	if tgt.is_empty():
		sim.log_line("「%s」：没有可摧毁的装备 → 效果落空" % sim.card_name(cid), "sys")
		return false
	sim._destroy_gear_by_uid(int(tgt["uid"]))
	return true


static func channel_rune(sim: Variant, s: int, cid: String, op: Dictionary,
		rad_legacy: bool = false) -> void:
	var n := int(op.get("n", 1))
	var before: int = (sim.ps[s]["rune_field"] as Array).size()
	sim.channel_runes(s, n)
	var rf: Array = sim.ps[s]["rune_field"]
	if bool(op.get("exhausted", false)):
		if rad_legacy:
			# 旧 rad_channel_rune：固定把「牌库顶/场上末尾 cn 枚」标休眠，
			# 包括符文不足时已有的符文、以及天界双足龙光环额外召出的休眠符文。
			for i in range(rf.size() - 1, maxi(-1, rf.size() - n - 1), -1):
				(rf[i] as Dictionary)["exhausted"] = true
		else:
			# 通用 channel_rune：只标记本次真正召出的符文。
			for i in range(rf.size() - 1, maxi(-1, before - 1), -1):
				(rf[i] as Dictionary)["exhausted"] = true
	sim.log_line("%s「%s」：召出 %d 枚%s符文" % [
		sim.side_name(s), sim.card_name(cid), rf.size() - before,
		"休眠" if bool(op.get("exhausted", false)) else ""], "good")


static func burn(sim: Variant, s: int, cid: String, op: Dictionary) -> void:
	var raw: Variant = op.get("target", 1 - s)
	var bside := 1 - s
	if raw is String:
		bside = s if String(raw) == "self" else 1 - s
	else:
		bside = int(raw)
	sim.burn_cards(bside, int(op.get("n", 0)))


static func ready_runes(sim: Variant, s: int, cid: String, op: Dictionary,
		default_n: int = 2) -> void:
	# 旧 on_play 默认 1，旧 rad 默认 2；调用点显式传各自默认值。
	var n := int(op.get("n", default_n))
	var rn: int = sim._ready_runes_n(s, n)
	sim.log_line("%s「%s」：唤醒 %d 枚符文" % [
		sim.side_name(s), sim.card_name(cid), rn], "good")