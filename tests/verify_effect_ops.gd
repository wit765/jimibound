extends "res://tests/EffectTestBase.gd"
## EffectOps 通用原语回归（2026-12-09）。
## 目的：抽出到 scripts/EffectOps.gd 的原语，行为与迁移前一致。
## 运行：
##   godot --headless --path . --script res://tests/verify_effect_ops.gd

const EFFECT_OPS := preload("res://scripts/EffectOps.gd")


func run() -> void:
	_test_draw()
	_test_spawn_token()
	_test_spawn_coin()
	_test_destroy_gear()
	_test_channel_and_ready_runes()
	_test_burn()
	_test_damage_all_units_bf()
	_test_ready_all_units()
	_test_gain_xp()
	_test_rad_aliases()
	_test_rad_channel_legacy()
	_test_spawn_token_spell_shield()
	_test_path_defaults()
	_test_spawn_coin_ambush_conditional()
	finish("verify_effect_ops")


func _test_draw() -> void:
	var sim: Variant = et_mk()
	var before: int = (sim.ps[0]["hand"] as Array).size()
	EFFECT_OPS.draw(sim, 0, "", {"n": 2})
	check((sim.ps[0]["hand"] as Array).size() == before + 2, "draw 抽 2 张")
	# RAD 旧默认值：未写 n 时抽 1（不是 0）
	var before_rad: int = (sim.ps[0]["hand"] as Array).size()
	EFFECT_OPS.draw(sim, 0, "", {}, 1)
	check((sim.ps[0]["hand"] as Array).size() == before_rad + 1, "rad_draw 默认抽 1")


func _test_spawn_token() -> void:
	var sim: Variant = et_mk()
	var before: int = sim.units.size()
	EFFECT_OPS.spawn_token(sim, 0, "", {
		"n": 2, "might": 3, "token_name": "测试指示物"})
	check(sim.units.size() == before + 2, "spawn_token 打出 2 个")
	var t: Dictionary = et_last_token(sim)
	check(not t.is_empty() and int((t["card"] as Dictionary).get("might", 0)) == 3,
		"spawn_token 战力 3")


func _test_spawn_coin() -> void:
	var sim: Variant = et_mk()
	var before: int = (sim.gear[0] as Array).size()
	EFFECT_OPS.spawn_coin(sim, 0, "", {"n": 2})
	check((sim.gear[0] as Array).size() == before + 2, "spawn_coin 出 2 枚金币")


func _test_destroy_gear() -> void:
	var sim: Variant = et_mk()
	var g: Dictionary = et_add_gear(sim, "coin_token", 0)
	# 走 split/法术的前置目标路径，避免 _pick_gear_to_destroy 对金币指示物的打分差异。
	sim._prechain_gear_uid = int(g["uid"])
	var ok: bool = EFFECT_OPS.destroy_gear(sim, 0, "", {})
	check(ok, "destroy_gear 返回 true")
	check((sim.gear[0] as Array).is_empty(), "destroy_gear 移出装备区")


func _test_channel_and_ready_runes() -> void:
	var sim: Variant = et_mk()
	var rf: Array = sim.ps[0]["rune_field"]
	var before: int = rf.size()
	EFFECT_OPS.channel_rune(sim, 0, "", {"n": 1, "exhausted": true})
	check(rf.size() == before + 1, "channel_rune 召出 1 枚")
	check(bool((rf[rf.size() - 1] as Dictionary).get("exhausted", false)),
		"channel_rune exhausted=true 为休眠")
	# ready_runes：把所有场上符文横置，再唤醒 1 枚
	for r in rf:
		(r as Dictionary)["exhausted"] = true
	EFFECT_OPS.ready_runes(sim, 0, "", {"n": 1})
	var ready: int = 0
	for r in rf:
		if not bool((r as Dictionary).get("exhausted", false)):
			ready += 1
	check(ready == 1, "ready_runes 只唤醒 1 枚")


func _test_burn() -> void:
	var sim: Variant = et_mk()
	var before: int = (sim.ps[0]["trash"] as Array).size()
	EFFECT_OPS.burn(sim, 0, "", {"n": 2, "target": 0})
	check((sim.ps[0]["trash"] as Array).size() == before + 2,
		"burn target=self 烧自己牌库顶 2 张")


func _test_damage_all_units_bf() -> void:
	var sim: Variant = et_mk()
	var mine: Dictionary = et_add_dummy(sim, 0, 0, sim.BF_ROW, 10)
	var foe: Dictionary = et_add_dummy(sim, 1, 1, sim.BF_ROW, 10)
	EFFECT_OPS.damage_all_units_bf(sim, 0, "", {"n": 2})
	check(int(mine.get("damage", 0)) == 2, "damage_all_units_bf 打到友方")
	check(int(foe.get("damage", 0)) == 2, "damage_all_units_bf 打到敌方")


func _test_ready_all_units() -> void:
	var sim: Variant = et_mk()
	var u: Dictionary = et_add_dummy(sim, 0, 0, sim.BF_ROW, 2)
	u["exhausted"] = true
	EFFECT_OPS.ready_all_units(sim, 0, "", {})
	check(not bool(u.get("exhausted", true)), "ready_all_units 唤醒友方")


func _test_gain_xp() -> void:
	var sim: Variant = et_mk()
	var before: int = int(sim.xp[0])
	EFFECT_OPS.gain_xp(sim, 0, "", {"n": 3})
	check(int(sim.xp[0]) == before + 3, "gain_xp +3")


func _test_rad_aliases() -> void:
	# RAD_ALIASES 的目标必须都在 COMMON_OPS 里（validator 也会查一次）。
	for old_name in (EFFECT_OPS.RAD_ALIASES as Dictionary).keys():
		var target := String(EFFECT_OPS.RAD_ALIASES[old_name])
		check((EFFECT_OPS.COMMON_OPS as Dictionary).has(target),
			"RAD alias %s -> %s 已登记" % [old_name, target])


func _test_rad_channel_legacy() -> void:
	# 旧 rad_channel_rune：符文牌堆不足 n 时，固定把场上末尾 n 枚标休眠。
	var sim: Variant = et_mk()
	var rf: Array = sim.ps[0]["rune_field"]
	while rf.size() < 3:
		rf.append({"domain": "fury", "exhausted": false})
	for r in rf:
		(r as Dictionary)["exhausted"] = false
	sim.ps[0]["rune_deck"] = []
	EFFECT_OPS.channel_rune(sim, 0, "", {"n": 2, "exhausted": true}, true)
	var ex_rad := 0
	for r in rf:
		if bool((r as Dictionary).get("exhausted", false)):
			ex_rad += 1
	check(ex_rad == 2, "rad legacy channel 在牌堆为空时仍休眠末尾 2 枚")
	# 通用路径只休眠本次召出的（这里召出 0 枚 → 0 枚）
	for r in rf:
		(r as Dictionary)["exhausted"] = false
	EFFECT_OPS.channel_rune(sim, 0, "", {"n": 2, "exhausted": true}, false)
	var ex_gen := 0
	for r in rf:
		if bool((r as Dictionary).get("exhausted", false)):
			ex_gen += 1
	check(ex_gen == 0, "通用 channel 在牌堆为空时不休眠已有符文")


func _test_spawn_token_spell_shield() -> void:
	# rad_spawn_token 旧实现就支持 name + 顶层 spell_shield；统一后必须保留。
	var sim: Variant = et_mk()
	EFFECT_OPS.spawn_token(sim, 0, "", {
		"n": 1, "might": 1, "name": "战鹰", "spell_shield": true})
	var t: Dictionary = et_last_token(sim)
	var kw: Dictionary = (t.get("gift_kw", {}) as Dictionary)
	check(bool(kw.get("spell_shield", false)), "rad_spawn_token 保留 [法盾]")


func _test_path_defaults() -> void:
	# _apply_spell 的 spawn_coin 旧实现固定只出 1 枚（legacy_single）。
	var sim: Variant = et_mk()
	var before: int = (sim.gear[0] as Array).size()
	EFFECT_OPS.spawn_coin(sim, 0, "", {"n": 3}, true)
	check((sim.gear[0] as Array).size() == before + 1,
		"spell spawn_coin legacy 只出 1 枚")
	EFFECT_OPS.spawn_coin(sim, 0, "", {"n": 3}, false)
	check((sim.gear[0] as Array).size() == before + 4,
		"on_play spawn_coin 按 n 出 3 枚")

	# on_play 的 ready_runes 旧默认 n=1；RAD 旧默认 n=2。
	var sim2: Variant = et_mk()
	var rf: Array = sim2.ps[0]["rune_field"]
	while rf.size() < 2:
		rf.append({"domain": "fury", "exhausted": false})
	for r in rf:
		(r as Dictionary)["exhausted"] = true
	EFFECT_OPS.ready_runes(sim2, 0, "", {}, 1)
	var ready_1 := 0
	for r in rf:
		if not bool((r as Dictionary).get("exhausted", false)):
			ready_1 += 1
	check(ready_1 == 1, "on_play ready_runes 默认只唤醒 1 枚")
	for r in rf:
		(r as Dictionary)["exhausted"] = true
	EFFECT_OPS.ready_runes(sim2, 0, "", {}, 2)
	var ready_2 := 0
	for r in rf:
		if not bool((r as Dictionary).get("exhausted", false)):
			ready_2 += 1
	check(ready_2 == 2, "RAD ready_runes 默认唤醒 2 枚")


func _test_spawn_coin_ambush_conditional() -> void:
	# 过海费 rad-100：普通打出 1 枚休眠金币；你的回合 + 从正面朝下打出 → 3 枚活跃金币。
	var sim: Variant = et_mk()
	var before: int = (sim.gear[0] as Array).size()
	sim.pending_spell = {}
	EFFECT_OPS.spawn_coin(sim, 0, "", {
		"n": 1, "active": false, "if_ambush_on_turn": true, "n_ambush": 3}, true)
	check((sim.gear[0] as Array).size() == before + 1, "rad-100 普通打出 1 枚金币")
	check(bool(((sim.gear[0] as Array)[before] as Dictionary).get("exhausted", false)),
		"rad-100 普通金币休眠")
	sim.pending_spell = {"from_ambush": true}
	EFFECT_OPS.spawn_coin(sim, 0, "", {
		"n": 1, "active": false, "if_ambush_on_turn": true, "n_ambush": 3}, true)
	check((sim.gear[0] as Array).size() == before + 4, "rad-100 己方回合翻面打出 3 枚金币")
	var all_active := true
	for i in range(before + 1, before + 4):
		if bool(((sim.gear[0] as Array)[i] as Dictionary).get("exhausted", true)):
			all_active = false
	check(all_active, "rad-100 翻面金币全部活跃")
	# 对手回合翻面打出：仍只 1 枚休眠（卡面限「你的回合」）。
	sim.side = 1
	sim.pending_spell = {"from_ambush": true}
	EFFECT_OPS.spawn_coin(sim, 0, "", {
		"n": 1, "active": false, "if_ambush_on_turn": true, "n_ambush": 3}, true)
	check((sim.gear[0] as Array).size() == before + 5, "rad-100 对手回合翻面仍 1 枚")