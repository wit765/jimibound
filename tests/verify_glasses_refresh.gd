extends "res://tests/EffectTestBase.gd"
## FAQ 28：可疑的眼镜复制所得技能是新的技能实例。
## 黄沙士兵装配眼镜成为阿兹尔的复制体 → 使用复制来的主动技 → 卸下眼镜 →
## 再贴附同一件眼镜 → 主动技应刷新（不能再用单位级 t_used 判定）。
## godot --headless --path . --script res://tests/verify_glasses_refresh.gd

const HOST := "ogn-001-298"       # 普通单位（会被复制成阿兹尔）
const AZIR := "sfd-050-221"
const GLASSES := "ven-137-166"


func runes(sim: Variant, n: int, dom: String = "calm") -> void:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false})
	sim.ps[0]["rune_field"] = out


func run() -> void:
	var sim: Variant = et_mk()
	sim.ui_reactions = false
	sim.phase = "MAIN"
	sim.side = 0
	var host := et_add_unit(sim, HOST, 0, sim._first_bf_col(0), sim.BF_ROW)
	et_add_unit(sim, AZIR, 0, sim._first_bf_col(1), sim.BF_ROW)
	var glasses := et_add_gear(sim, GLASSES, 0)
	sim.attach_gear(int(glasses["uid"]), int(host["uid"]))
	check(String(host.get("cid", "")) == AZIR, "0 眼镜应能贴附到黄沙士兵")
	check(String(host["cid"]) == AZIR, "1 黄沙士兵应变为阿兹尔的复制体")
	var entries: Array = sim.unit_skill_entries(int(host["uid"]))
	check(entries.size() == 1 and bool((entries[0] as Dictionary).get("copy_instance", false)),
		"2 复制所得主动技应标记为复制实例")
	var sk: Dictionary = entries[0] if not entries.is_empty() else {}
	runes(sim, 3, "calm")
	check(sim.unit_skill_block_reason(int(host["uid"]), sk) == "", "3 首次使用前应可用")
	check(sim.activate_unit(int(host["uid"])), "4 复制所得主动技应能发动")
	check(not bool(host.get("t_used", false)),
		"5 复制技能不应写单位级 t_used（否则刷新会失败）")
	sim.pending_target = {}
	check(sim.unit_skill_block_reason(int(host["uid"]), sk) != "",
		"6 同一复制实例本回合第二次使用应被阻止")

	# 卸下后再贴附同一件眼镜：新贴附世代 → 新技能实例，应重新可用。
	sim.detach_gear_of(int(host["uid"]))
	check(String(host["cid"]) == HOST, "7 卸下眼镜后应还原")
	check(String(host["cid"]) == HOST, "8 卸下后应还原原卡面")
	sim.attach_gear(int(glasses["uid"]), int(host["uid"]))
	check(String(host.get("cid", "")) == AZIR, "9 重新贴附同一件眼镜")
	check(String(host["cid"]) == AZIR, "10 重新复制为阿兹尔")
	var entries2: Array = sim.unit_skill_entries(int(host["uid"]))
	var sk2: Dictionary = entries2[0] if not entries2.is_empty() else {}
	check(bool(sk2.get("copy_instance", false)), "11 新复制应产生新的技能实例")
	check(sim.unit_skill_block_reason(int(host["uid"]), sk2) == "",
		"12 卸下再贴附后主动技应刷新（FAQ 28）")

	finish("verify_glasses_refresh")