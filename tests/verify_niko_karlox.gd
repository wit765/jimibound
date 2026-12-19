extends "res://tests/EffectTestBase.gd"
## FAQ 2（VEN-114 卡洛克斯 / RAD-167 妮蔻 - 完美伪装）：
##   对手通过卡洛克斯从你的废牌堆打出你的妮蔻时，获得的是「该对手自己卡组
##   选定的传奇」，不是你选的；对手主牌/备牌没有妮蔻则整段忽略。
##   临时传奇按玩家（side）记录，妮蔻离场只撤掉它自己那一侧。
## 运行：
##   godot --headless --path . --script res://tests/verify_niko_karlox.gd

const NIKO := "rad-167-167"
const APP_STATE := preload("res://scripts/AppState.gd")


func _mk_neeko(sim: Variant, side: int, col: int) -> Dictionary:
	return et_add_unit(sim, NIKO, side, col, sim.DEPLOY[side])


func _choose(sim: Variant, side: int, uid: int) -> void:
	sim.apply_on_play(side, sim.cards.get(NIKO, {}), uid, true)


func run() -> void:
	# ---------- A 两侧各用自己勾选的传奇 ----------
	var s0: Variant = et_mk()
	s0.set_neeko_legend_options(0, ["rad-168-167", "rad-169-167"])
	var n0 := _mk_neeko(s0, 0, 0)
	_choose(s0, 0, int(n0["uid"]))
	check(String(s0.pending_target.get("kind", "")) == "choose_legend",
		"A side 0 妮蔻应挂起传奇选择")
	var opts0: Array = s0.pending_target.get("options", [])
	check(opts0 == ["rad-168-167", "rad-169-167"],
		"A side 0 候选应只来自自己的构筑选择（实际 %s）" % str(opts0))
	s0.resolve_target_index(0, 1)
	check(String(s0.extra_legend_effect_side[0]) == "legend_rad_169_167",
		"A side 0 应获得自己选的爆破鬼才")
	check(String(s0.extra_legend_effect) == "legend_rad_169_167",
		"A 旧单值字段应保持 side 0 镜像（兼容旧调用）")

	var s1: Variant = et_mk()
	s1.set_neeko_legend_options(1, ["rad-170-167", "rad-171-167"])
	s1.custom_opp_legend_id = "rad-168-167"   # 对手起始传奇不在自己的妮蔻选项里
	var n1 := _mk_neeko(s1, 1, 4)
	_choose(s1, 1, int(n1["uid"]))
	check(String(s1.pending_target.get("kind", "")) == "choose_legend",
		"B side 1 妮蔻应挂起传奇选择")
	var opts1: Array = s1.pending_target.get("options", [])
	check(opts1 == ["rad-170-167", "rad-171-167"],
		"B side 1 候选应只来自自己的构筑选择（实际 %s）" % str(opts1))
	s1.resolve_target_index(1, 1)
	check(String(s1.extra_legend_effect_side[1]) == "legend_rad_171_167",
		"B side 1 应获得自己选的发条魔灵，而不是 side 0 选的")
	check(String(s1.extra_legend_effect) == "",
		"B side 1 的选择不应写进全局单值（那是 side 0 的镜像）")

	# ---------- C 对手主牌/备牌没有妮蔻 → 不触发 ----------
	var sn: Variant = et_mk()
	sn.set_neeko_legend_options(1, [])
	sn.custom_opp_deck = []
	sn.custom_opp_sideboard = []
	sn.ps[1]["deck"] = []
	sn.ps[1]["hand"] = []
	sn.ps[1]["trash"] = []
	sn.ps[1]["banished"] = []
	var nn := _mk_neeko(sn, 1, 4)
	_choose(sn, 1, int(nn["uid"]))
	check(sn.pending_target.is_empty(),
		"C 对手卡组不含妮蔻 → 不应挂起传奇选择")
	check(String(sn.extra_legend_effect_side[1]) == "",
		"C 对手卡组不含妮蔻 → 不应获得传奇")

	# ---------- D 妮蔻离场只清理自己一侧 ----------
	var sd: Variant = et_mk()
	sd.set_neeko_legend_options(0, ["rad-168-167", "rad-169-167"])
	sd.set_neeko_legend_options(1, ["rad-170-167", "rad-171-167"])
	var d0 := _mk_neeko(sd, 0, 0)
	var d1 := _mk_neeko(sd, 1, 4)
	_choose(sd, 0, int(d0["uid"]))
	sd.resolve_target_index(0, 0)
	_choose(sd, 1, int(d1["uid"]))
	sd.resolve_target_index(1, 0)
	check(String(sd.extra_legend_effect_side[0]) == "legend_rad_168_167" \
			and String(sd.extra_legend_effect_side[1]) == "legend_rad_170_167",
		"D 两侧应各自持有临时传奇")
	sd.kill_unit(sd.unit_by_id(int(d1["uid"])))
	check(String(sd.extra_legend_effect_side[1]) == "",
		"D side 1 妮蔻离场 → side 1 的临时传奇移除")
	check(String(sd.extra_legend_effect_side[0]) == "legend_rad_168_167",
		"D side 1 妮蔻离场不应影响 side 0 的临时传奇")
	sd.kill_unit(sd.unit_by_id(int(d0["uid"])))
	check(String(sd.extra_legend_effect_side[0]) == "",
		"D side 0 妮蔻离场 → side 0 的临时传奇移除")

	# ---------- E DeckStore：构筑勾选的最多 3 名传奇可持久化 ----------
	var tmp_path := "user://verify_niko_decks.json"
	ET_DECK_STORE._file_override = tmp_path
	var rec := {
		"name": "妮蔻持久化测试",
		"legend": "rad-168-167",
		"deck": [NIKO],
		"runes": [],
		"battlefields": [],
		"neeko_legends": ["rad-169-167", "rad-170-167", "rad-171-167",
			"rad-169-167", "rad-172-167"],
	}
	ET_DECK_STORE.upsert(ET_DECK_STORE.ALL_POOL, rec)
	var got := {}
	for r in ET_DECK_STORE.decks_for(ET_DECK_STORE.ALL_POOL):
		if String((r as Dictionary).get("name", "")) == "妮蔻持久化测试":
			got = r
			break
	var nk_saved: Array = got.get("neeko_legends", [])
	check(nk_saved == ["rad-169-167", "rad-170-167", "rad-171-167"],
		"E 妮蔻候选应持久化、去重并截断到 3 名（实际 %s）" % str(nk_saved))
	# 旧存档没有该字段 → 归一化为空数组（运行时回落三选一）。
	var old_norm: Dictionary = ET_DECK_STORE._norm_rec({"name": "旧卡组", "deck": []})
	check(old_norm.has("neeko_legends") and (old_norm["neeko_legends"] as Array).is_empty(),
		"E 旧存档缺少 neeko_legends 时应归一化为空数组")
	ET_DECK_STORE._file_override = ""
	for suf in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(tmp_path + suf):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path + suf))

	# ---------- F BattleSim：按 side 读取构筑时的候选 ----------
	var b: Dictionary = ET_DECK_STORE.legend_bundle(
		ET_CARDDB.bundle_of("OGN"), "", "", "wild")
	var sim_nk: Variant = ET_SIM.new(b, 424242, {
		"mode": "hotseat",
		"neeko_legends": ["rad-168-167", "rad-169-167"],
		"opp_neeko_legends": ["rad-170-167", "rad-171-167", "rad-172-167"],
	})
	check(sim_nk.neeko_legend_options_for(0) == ["rad-168-167", "rad-169-167"],
		"F side 0 应使用自己的妮蔻候选")
	check(sim_nk.neeko_legend_options_for(1)
			== ["rad-170-167", "rad-171-167", "rad-172-167"],
		"F side 1 应使用对手卡组记录的妮蔻候选")
	check(sim_nk._side_has_neeko(0) and sim_nk._side_has_neeko(1),
		"F 显式配置候选应视为卡组包含妮蔻")

	# ---------- G AppState：候选进入 battle_setup ----------
	APP_STATE.neeko_legends = ["rad-168-167"]
	APP_STATE.opp_neeko_legends = ["rad-170-167"]
	var setup := APP_STATE.battle_setup()
	check((setup.get("neeko_legends", []) as Array) == ["rad-168-167"],
		"G battle_setup 应带上玩家侧妮蔻候选")
	check((setup.get("opp_neeko_legends", []) as Array) == ["rad-170-167"],
		"G battle_setup 应带上对手侧妮蔻候选")

	finish("verify_niko_karlox")