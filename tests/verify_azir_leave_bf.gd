extends "res://tests/EffectTestBase.gd"
## 阿兹尔·帝君（SFD-177/221）进攻触发回归（FAQ 359.3.f.1 / 359.3.f.2）：
##   「当我进攻时，你可以选择将自己任意数量的指示物单位移动到此战场。」
##   触发条件不检查战场信息；「此战场」在触发式技能结算时才检查。
##   若结算时阿兹尔不在任何战场 → 所有与战场相关的指示都被忽略（不移动指示物）。
## 运行：
##   godot --headless --path . --script res://tests/verify_azir_leave_bf.gd

const AZIR := "sfd-177-221"


func _pick_move_action(sim: Variant) -> int:
	var acts: Array = sim.pending_target.get("option_actions", [])
	for i in range(acts.size()):
		if String((acts[i] as Dictionary).get("type", "")) == "azir_move_tokens":
			return i
	return -1


func _setup() -> Dictionary:
	var sim: Variant = et_mk()
	sim.ui_reactions = true
	sim.mode = "hotseat"
	var azir := et_add_unit(sim, AZIR, 0, 0, sim.DEPLOY[0])
	var t1 := et_add_dummy(sim, 0, 1, sim.DEPLOY[0], 2)
	var t2 := et_add_dummy(sim, 0, 2, sim.DEPLOY[0], 2)
	return {"sim": sim, "azir": azir, "t1": t1, "t2": t2}


func run() -> void:
	# ---------- A 对照：阿兹尔仍在战场 → 指示物正常移动到该战场 ----------
	var a := _setup()
	var sim: Variant = a["sim"]
	var azir: Dictionary = a["azir"]
	var t1: Dictionary = a["t1"]
	var t2: Dictionary = a["t2"]
	check(sim.move_unit_loc(int(azir["uid"]), "bf0", true),
		"A 阿兹尔应从基地移动到战场（进攻）")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"A 阿兹尔进攻应弹出「移动哪些指示物」选择")
	check(sim.bf_of(int(t1["col"]), int(t1["row"])) == -1
			and sim.bf_of(int(t2["col"]), int(t2["row"])) == -1,
		"A 选择结算前指示物应仍在基地")
	var pick_a := _pick_move_action(sim)
	check(pick_a >= 0, "A 应存在「移动指示物」选项")
	if pick_a >= 0:
		sim.resolve_target_index(0, pick_a)
	check(sim.bf_of(int(t1["col"]), int(t1["row"])) == 0
			and sim.bf_of(int(t2["col"]), int(t2["row"])) == 0,
		"A 阿兹尔仍在战场 → 指示物应移动到该战场")

	# ---------- B 结算时阿兹尔不在任何战场 → 忽略战场指示 ----------
	var b := _setup()
	var sim2: Variant = b["sim"]
	var azir2: Dictionary = b["azir"]
	var b1: Dictionary = b["t1"]
	var b2: Dictionary = b["t2"]
	check(sim2.move_unit_loc(int(azir2["uid"]), "bf0", true),
		"B 阿兹尔应进攻到战场并触发选择")
	var pick_b := _pick_move_action(sim2)
	check(pick_b >= 0, "B 应存在「移动指示物」选项")
	# 触发已入待决；在结算前让阿兹尔离开所有战场（例如被效果移回基地）。
	sim2.place_unit(azir2, sim2.LOC_BASE)
	check(sim2.bf_of(int(azir2["col"]), int(azir2["row"])) == -1,
		"B 结算前阿兹尔应已不在任何战场")
	if pick_b >= 0:
		sim2.resolve_target_index(0, pick_b)
	check(sim2.bf_of(int(b1["col"]), int(b1["row"])) == -1
			and sim2.bf_of(int(b2["col"]), int(b2["row"])) == -1,
		"B 阿兹尔不在战场 → 指示物不应移动（此战场指示被忽略）")

	finish("verify_azir_leave_bf")