extends "res://tests/EffectTestBase.gd"
## FAQ 27：阿克尚偷走已装配的「可疑的眼镜」。
##   * 偷装备时先把眼镜从原宿主分离 → 原宿主立即失去复制效果、还原卡面；
##   * 再把眼镜贴附到阿克尚，然后执行「变复制体」事件（贴附事件先于复制事件）；
##   * 阿克尚变成其控制者选择的友方复制体；
##   * 若复制的是厄斐琉斯，复制事件本身不触发厄斐琉斯的贴附技能。
## godot --headless --path . --script res://tests/verify_akshan_glasses.gd

const AKSHAN := "sfd-109-221"
const GLASSES := "ven-137-166"
const APHELIOS := "sfd-224-221"
const OTHER := "ogn-001-298"


func runes(sim: Variant, n: int, dom: String = "order") -> void:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false})
	sim.ps[0]["rune_field"] = out


func gear_of(sim: Variant, gu: int) -> Dictionary:
	for sd in range(2):
		for g in (sim.gear[sd] as Array):
			if int((g as Dictionary).get("uid", -1)) == gu:
				return g
	return {}


func log_index(sim: Variant, needle: String, from: int = 0) -> int:
	for i in range(maxi(0, from), sim.lines.size()):
		if String((sim.lines[i] as Dictionary).get("m", "")).contains(needle):
			return i
	return -1


func run() -> void:
	# ---------- A 无交互路径：偷取 → 原宿主还原 → 贴附 → 复制 ----------
	var sim: Variant = et_mk()
	sim.ui_reactions = false
	sim.phase = "MAIN"
	sim.side = 0
	var akshan := et_add_unit(sim, AKSHAN, 0, sim._first_deploy_col(0), sim.DEPLOY[0])
	var friendly := et_add_unit(sim, APHELIOS, 0, sim._first_deploy_col(0), sim.DEPLOY[0])
	friendly["buff_s"] = 2   # 让厄斐琉斯成为最高战力候选（复制对象）
	var host := et_add_unit(sim, APHELIOS, 1, 2, sim.DEPLOY[1])
	et_add_unit(sim, OTHER, 1, 3, sim.DEPLOY[1])
	var glasses := et_add_gear(sim, GLASSES, 1)
	sim.attach_gear(int(glasses["uid"]), int(host["uid"]))
	check(int(gear_of(sim, int(glasses["uid"])).get("host_uid", -1)) == int(host["uid"]), "A0 眼镜应能贴附到原宿主")
	check(String(host["cid"]) == OTHER, "A1 原宿主先成为其他友方单位的复制体")

	runes(sim, 2, "order")
	var mark: int = sim.lines.size()
	sim.apply_on_play(0, sim.cards[AKSHAN], int(akshan["uid"]))
	var g := gear_of(sim, int(glasses["uid"]))
	check(int(g.get("host_uid", -1)) == int(akshan["uid"]), "A2 眼镜应被阿克尚夺取并贴附")
	check(String(host["cid"]) == APHELIOS, "A3 原宿主应还原为厄斐琉斯（失去复制效果）")
	check(String(akshan["cid"]) == APHELIOS, "A4 阿克尚应变为其控制者选择的友方复制体")
	check(akshan.get("aph_used_by", {}).is_empty(), "A5 复制厄斐琉斯不应触发厄斐琉斯技能")
	check(sim.pending_target.is_empty(), "A6 复制事件后不应遗留厄斐琉斯选择")
	var i_detach := log_index(sim, "离开战场 → 回到装备区", mark)
	var i_attach := log_index(sim, "已装配到「阿克尚」", mark)
	var i_copy := log_index(sim, "装配单位变为友方", mark)
	check(i_detach >= 0 and i_attach >= 0 and i_copy >= 0,
		"A7 战报应记录分离、贴附、复制三个事件")
	check(i_detach < i_attach and i_attach < i_copy,
		"A8 事件顺序必须是：先分离原宿主 → 再贴附 → 最后复制")

	# ---------- B 人类选择复制对象 ----------
	var s2: Variant = et_mk("hotseat")
	s2.ui_reactions = true
	s2.phase = "MAIN"
	s2.side = 0
	var ak2 := et_add_unit(s2, AKSHAN, 0, 0, s2.DEPLOY[0])
	var ap2 := et_add_unit(s2, APHELIOS, 0, 1, s2.DEPLOY[0])
	et_add_unit(s2, OTHER, 0, 2, s2.DEPLOY[0])
	var gl2 := et_add_gear(s2, GLASSES, 0)
	s2.attach_gear(int(gl2["uid"]), int(ak2["uid"]))
	check(int(gear_of(s2, int(gl2["uid"])).get("host_uid", -1)) == int(ak2["uid"]), "B1 阿克尚装配眼镜应成功")
	check(String(s2.pending_target.get("kind", "")) == "gear_copy_pick",
		"B2 人类应真实选择复制对象")
	check(s2.resolve_target(0, int(ap2["uid"])), "B3 应能选定厄斐琉斯作为复制体")
	check(String(ak2["cid"]) == APHELIOS, "B4 阿克尚变成所选友方的复制体")
	check(ak2.get("aph_used_by", {}).is_empty(), "B5 复制厄斐琉斯仍不触发其技能")

	finish("verify_akshan_glasses")