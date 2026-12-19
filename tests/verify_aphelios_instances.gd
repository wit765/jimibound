extends "res://tests/EffectTestBase.gd"
## FAQ 132：厄斐琉斯「本回合未选过的效果」按技能实例独立记账。
##   * 给厄斐琉斯贴附斯弗尔尚歌：原技能 + 复制技能两份实例都触发；
##   * 两份实例可以各选同一个选项（分别记账）；
##   * 人类真实选择（不再自动取第一个未选效果）。
## godot --headless --path . --script res://tests/verify_aphelios_instances.gd

const APHELIOS := "sfd-224-221"
const SIVIR_SONG := "sfd-059-221"   # 装备：复制宿主技能文本
const PLAIN_GEAR := "sfd-124-221"


func active_runes(sim: Variant) -> int:
	var n := 0
	for r in (sim.ps[0]["rune_field"] as Array):
		if not bool((r as Dictionary).get("exhausted", true)):
			n += 1
	return n


func has_option_label(sim: Variant, needle: String) -> bool:
	for o in (sim.pending_target.get("options", []) as Array):
		if String(o).contains(needle):
			return true
	return false


func run() -> void:
	var sim: Variant = et_mk("hotseat")
	sim.ui_reactions = true
	sim.phase = "MAIN"
	sim.side = 0
	var aph := et_add_unit(sim, APHELIOS, 0, sim._first_bf_col(0), sim.BF_ROW)
	sim.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": true},
		{"domain": "calm", "exhausted": true},
		{"domain": "calm", "exhausted": true},
		{"domain": "calm", "exhausted": true},
	]
	var song := et_add_gear(sim, SIVIR_SONG, 0)
	sim.attach_gear(int(song["uid"]), int(aph["uid"]))
	check(String(sim.pending_target.get("kind", "")) == "choice", "1 斯弗尔尚歌应能贴附并触发技能")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"2 原技能应让人类真实选择效果")
	check((sim.pending_target.get("options", []) as Array).size() == 3,
		"3 三个效果本回合都未选过")

	# 原技能：选「让两枚符文变为活跃」。
	sim.resolve_target_index(0, 0)
	check(active_runes(sim) == 2, "4 原技能应唤醒两枚符文")
	check(String(sim.pending_target.get("kind", "")) == "choice" \
			and has_option_label(sim, "斯弗尔尚歌"),
		"5 复制技能实例应接着询问（可各选同一选项）")
	# 复制技能：同样选「让两枚符文变为活跃」。
	sim.resolve_target_index(0, 0)
	check(active_runes(sim) == 4, "6 复制技能也应能选同一选项并结算")
	check(sim.pending_target.is_empty(), "7 两个实例都选完后不应遗留待决")
	var used_by: Dictionary = aph.get("aph_used_by", {})
	check(used_by.size() == 2, "8 应按两个技能实例分别记账")
	var keys := used_by.keys()
	for k in keys:
		check((used_by[k] as Array).has(0), "9 每个实例都应记录自己选过效果 0")

	# 再贴附另一件普通武装：原技能第三次触发，效果 0 本回合已用过 →
	# 不应再出现在选项里；复制技能只在复制当次触发，不重复。
	var g2 := et_add_gear(sim, PLAIN_GEAR, 0)
	sim.attach_gear(int(g2["uid"]), int(aph["uid"]))
	check(String(sim.pending_target.get("kind", "")) == "choice", "10 第二件武装应能贴附")
	check(String(sim.pending_target.get("kind", "")) == "choice", "11 原技能应再次触发")
	check(not has_option_label(sim, "两枚符文"),
		"12 原技能已选过效果 0 → 本回合不应再提供该选项")
	check((sim.pending_target.get("options", []) as Array).size() == 2,
		"13 只剩两个未选过的效果")

	finish("verify_aphelios_instances")