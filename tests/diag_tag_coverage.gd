extends SceneTree
## 诊断续 6：8 个效果桶到底覆盖了多少牌、多少种 op。
## godot --headless --path . --script res://tests/diag_tag_coverage.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")


func _ops_all(s: Variant, cid: String) -> Array:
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


func _init() -> void:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	var uniq: Dictionary = {}
	for cid_v in (s.cards.keys() as Array):
		var cid := String(cid_v)
		var c: Dictionary = s.cards[cid]
		var key := "%s|%s" % [String(c.get("name", "")), String(c.get("desc", ""))]
		if not uniq.has(key):
			uniq[key] = cid

	var n := 0
	var tag_nonempty := 0
	var has_op := 0
	var op_hit := 0      # 有 op 且至少一个 op 落进桶
	var op_miss := 0     # 有 op 但全部不在桶里
	var op_names: Dictionary = {}
	var op_bucketed: Dictionary = {}
	for k in uniq.keys():
		var cid := String(uniq[k])
		n += 1
		var tags: Dictionary = DI._effect_tag_set(s, cid)
		if not tags.is_empty():
			tag_nonempty += 1
		var ops := _ops_all(s, cid)
		if ops.is_empty():
			continue
		has_op += 1
		var hit := false
		for op_v in ops:
			var on := String((op_v as Dictionary).get("op", ""))
			op_names[on] = int(op_names.get(on, 0)) + 1
			if _mapped(on):
				hit = true
				op_bucketed[on] = int(op_bucketed.get(on, 0)) + 1
		if hit:
			op_hit += 1
		else:
			op_miss += 1
	print("规则唯一卡 %d" % n)
	print("  效果位非空（8 桶命中）：%d（%.0f%%）" % [tag_nonempty, 100.0 * float(tag_nonempty) / float(n)])
	print("  效果位全零：%d（%.0f%%）" % [n - tag_nonempty, 100.0 * float(n - tag_nonempty) / float(n)])
	print("  有 op 的牌：%d；其中至少一个 op 进桶 %d，全部不进桶 %d" % [has_op, op_hit, op_miss])
	print("  op 名称 %d 种，能进桶的 %d 种（%.0f%%）" % [
		op_names.size(), op_bucketed.size(),
		100.0 * float(op_bucketed.size()) / maxf(1.0, float(op_names.size()))])
	var miss: Array = []
	for on2 in op_names.keys():
		if not op_bucketed.has(on2):
			miss.append([int(op_names[on2]), String(on2)])
	miss.sort_custom(func(x, y): return int(x[0]) > int(y[0]))
	print("  未进桶的高频 op（前 20）：")
	for i in range(mini(20, miss.size())):
		print("    %-38s %d" % [String((miss[i] as Array)[1]), int((miss[i] as Array)[0])])
	quit(0)


func _mapped(op: String) -> bool:
	match op:
		"damage", "rad_damage", "damage_marked", "damage_double", "damage_all_enemies_bf":
			return true
		"destroy", "destroy_unit", "destroy_all_units", "banish_unit", "rad_banish_small":
			return true
		"bounce", "return_hand", "move_base", "rad_bounce":
			return true
		"draw", "rad_draw", "peek_draw", "peek_pick":
			return true
		"buff_s", "buff_ally_all", "grant_gain", "rad_gain", "gain_unit":
			return true
		"debuff_s", "debuff_attacker", "rad_might", "stun_s":
			return true
		"spawn_token", "create_token", "rad_token", "token":
			return true
		"move_unit", "move_ready", "move_between", "move_to_bf":
			return true
	return false
