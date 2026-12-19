extends SceneTree
## FAQ 46 / 黑心商人（ven-082-166）：人类真实选择「解除谁的强化」「谁获得强化」。
##   · 两步选择；来源可以是单位 / 装备 / 传奇；
##   · 目标可以是单位 / 装备 / 传奇；凯尔可叠加（empower_max=3）；
##   · AI / 无头保持自动（最高战力优先）。
## godot --headless --path . --script res://tests/verify_black_market_choice.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const BM := "ven-082-166"
const AMBESSA := "ven-187-166"
const KAYLE := "ven-185-166"

var passc: int = 0
var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


func mk(human: bool = true) -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261209)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat" if human else "AI"
	if not human:
		s.ai_both_sides = true
	s.ui_reactions = true
	s.units.clear()
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.legend = {"id": "test-leg", "name": "未来守护者", "description": ""}
	s.legend_effect = ""
	s.legend_empowered[0] = false
	s.legend_empowered[1] = false
	(s.gear[0] as Array).clear()
	(s.gear[1] as Array).clear()
	return s


func add_unit(sim: Variant, cid: String, side: int, emp: int = 0, might: int = -1) -> Dictionary:
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_deploy_col(side), "row": sim.DEPLOY[side],
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": emp}
	sim.uid_seq += 1
	sim.units.append(u)
	if might >= 0:
		u["buff_s"] = might - int(sim._eff_might(u))
	return u


func find_src(acts: Array, kind: String, uid: int) -> int:
	for i in range(acts.size()):
		var src: Dictionary = (acts[i] as Dictionary).get("src", {}) as Dictionary
		if String(src.get("kind", "")) == kind and int(src.get("uid", -1)) == uid:
			return i
	return -1


func find_tgt(acts: Array, kind: String, uid: int) -> int:
	for i in range(acts.size()):
		var tgt: Dictionary = (acts[i] as Dictionary).get("tgt", {}) as Dictionary
		if String(tgt.get("kind", "")) == kind and int(tgt.get("uid", -1)) == uid:
			return i
	return -1


func has_line(sim: Variant, needle: String) -> bool:
	for l in sim.lines:
		if String((l as Dictionary).get("m", "")).contains(needle):
			return true
	return false


func run() -> void:
	# ---------- 1. 人类两步：安蓓萨 → 凯尔 ----------
	var s1: Variant = mk()
	var amb1 := add_unit(s1, AMBESSA, 0, 1, 5)
	var kayle1 := add_unit(s1, KAYLE, 0, 0, 4)
	s1._move_empower_offer(0, BM)
	check(not s1.pending_target.is_empty(), "1a 人类应看到「解除谁」选择")
	check(String(s1.pending_target.get("kind", "")) == "choice", "1b 第一步应为 choice")
	var acts1: Array = s1.pending_target.get("option_actions", [])
	var si1 := find_src(acts1, "unit", int(amb1["uid"]))
	check(si1 >= 0, "1c 来源列表应包含已强化的安蓓萨")
	s1.resolve_target_index(0, si1)
	check(not s1.pending_target.is_empty(), "1d 选完来源应进入「强化谁」选择")
	var acts2: Array = s1.pending_target.get("option_actions", [])
	var ti1 := find_tgt(acts2, "unit", int(kayle1["uid"]))
	check(ti1 >= 0, "1e 目标列表应包含凯尔")
	s1.resolve_target_index(0, ti1)
	check(int(amb1.get("empowered", 0)) == 0, "1f 安蓓萨应失去 1 个强化")
	check(int(kayle1.get("empowered", 0)) == 1, "1g 凯尔应获得 1 个强化")

	# ---------- 2. 凯尔可叠加：1 → 2（上限 3） ----------
	var s2: Variant = mk()
	var amb2 := add_unit(s2, AMBESSA, 0, 1, 5)
	var kayle2 := add_unit(s2, KAYLE, 0, 1, 4)
	s2._move_empower_offer(0, BM)
	var s2acts: Array = s2.pending_target.get("option_actions", [])
	s2.resolve_target_index(0, find_src(s2acts, "unit", int(amb2["uid"])))
	var s2t: Array = s2.pending_target.get("option_actions", [])
	var ti2 := find_tgt(s2t, "unit", int(kayle2["uid"]))
	check(ti2 >= 0, "2a 已 1 次强化的凯尔仍应可被继续强化")
	s2.resolve_target_index(0, ti2)
	check(int(kayle2.get("empowered", 0)) == 2, "2b 凯尔应叠加到 2 次强化")

	# ---------- 3. 传奇可作为强化目标 ----------
	var s3: Variant = mk()
	var amb3 := add_unit(s3, AMBESSA, 0, 1, 5)
	add_unit(s3, KAYLE, 0, 0, 4)
	s3._move_empower_offer(0, BM)
	var s3acts: Array = s3.pending_target.get("option_actions", [])
	s3.resolve_target_index(0, find_src(s3acts, "unit", int(amb3["uid"])))
	var s3t: Array = s3.pending_target.get("option_actions", [])
	var lg_idx := -1
	for i in range(s3t.size()):
		var tgt: Dictionary = (s3t[i] as Dictionary).get("tgt", {}) as Dictionary
		if String(tgt.get("kind", "")) == "legend":
			lg_idx = i
			break
	check(lg_idx >= 0, "3a 目标列表应包含传奇（你控制自己的传奇）")
	if lg_idx >= 0:
		s3.resolve_target_index(0, lg_idx)
		check(bool(s3.legend_empowered[0]), "3b 传奇应变为 [已强化]")
		check(int(amb3.get("empowered", 0)) == 0, "3c 来源强化应被移除")

	# ---------- 4. AI 仍自动（不挂人类选择） ----------
	var s4: Variant = mk(false)
	var amb4 := add_unit(s4, AMBESSA, 0, 1, 2)
	var kayle4 := add_unit(s4, KAYLE, 0, 0, 6)
	s4._move_empower_offer(0, BM)
	check(s4.pending_target.is_empty(), "4a AI 不应挂人类两步选择")
	check(int(amb4.get("empowered", 0)) == 0, "4b AI 应自动解除来源强化")
	check(int(kayle4.get("empowered", 0)) == 1, "4c AI 应自动强化目标")

	# ---------- 5. 没有可解除的强化 → 不发动 ----------
	var s5: Variant = mk()
	add_unit(s5, KAYLE, 0, 0, 4)
	s5._move_empower_offer(0, BM)
	check(s5.pending_target.is_empty(), "5a 无可解除强化时不应挂选择")
	check(has_line(s5, "没有可解除强化"), "5b 应记录「没有可解除强化」")

	print("BLACK_MARKET pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)


func _init() -> void:
	run()