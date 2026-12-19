extends "res://tests/EffectTestBase.gd"
## 统一决策接口回归（2026-11-20）：
##   · observe/options 固定形状、掩码对齐；
##   · 隐藏信息：只含己方手牌，对手只有数量；
##   · apply 按选项下标执行；
##   · snapshot/restore/clone 在稳定点保持状态与 RNG 一致，可分叉。
## godot --headless --path . --script res://tests/verify_decision_interface.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261120)
	s.ui_reactions = false
	s.log_enabled = false
	s.fx_enabled = false
	s.mulligan(0, [])
	s.auto_mulligan(1)
	s.finish_mulligan()
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	return s


func same_f32(a: PackedFloat32Array, b: PackedFloat32Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if not is_equal_approx(a[i], b[i]):
			return false
	return true


func run() -> void:
	var s: Variant = mk()
	var obs: Dictionary = DI.observe(s, 0)
	check(int(obs.get("schema", 0)) == DI.SCHEMA, "1 schema 应为 %d" % DI.SCHEMA)
	check((obs["global"] as PackedFloat32Array).size() == DI.GLOBAL_DIM,
		"2 global 维度固定")
	# 2b) 末尾 16 维是卡组身份 one-hot（10 套 + unknown）。
	s.legend_name_side[0] = "虚空之女"
	var obs_deck: Dictionary = DI.observe(s, 0)
	var gd: PackedFloat32Array = obs_deck["global"]
	var kai_i: int = DI.DECK_COND_ORDER.find("kaisa")
	check(kai_i >= 0 and is_equal_approx(gd[32 + kai_i], 1.0),
		"2b 虚空之女应写入卡组身份 one-hot")
	var hot_n := 0
	for i in range(32, 32 + DI.DECK_DIM):
		if gd[i] > 0.5:
			hot_n += 1
	check(hot_n == 1, "2c 卡组身份只能有一个 hot 位（实际 %d）" % hot_n)
	check((obs["hand"] as PackedFloat32Array).size() == DI.MAX_HAND * DI.CARD_DIM,
		"3 hand 维度固定")
	check((obs["board"] as PackedFloat32Array).size()
		== DI.BF_SLOTS * DI.BOARD_FEAT_DIM, "4 board 维度固定")
	check(not obs.has("foe_hand"), "5 观测不得包含对手手牌张量")
	var hm: PackedByteArray = obs["hand_mask"]
	var hand_n: int = (s.ps[0]["hand"] as Array).size()
	var hm_sum := 0
	for x in hm:
		hm_sum += int(x)
	check(hm_sum == mini(hand_n, DI.MAX_HAND),
		"6 hand_mask 应只标记己方手牌（%d/%d）" % [hm_sum, hand_n])
	var g: PackedFloat32Array = obs["global"]
	check(is_equal_approx(g[9], float((s.ps[1]["hand"] as Array).size()) / 12.0),
		"7 对手手牌只保留数量")

	var opt: Dictionary = DI.options(s, 0)
	var mask: PackedByteArray = opt["mask"]
	var cnt := 0
	for x in mask:
		cnt += int(x)
	check(int(opt["count"]) == cnt, "8 options.count 应与 mask 一致")
	check((opt["features"] as PackedFloat32Array).size()
		== DI.MAX_OPTIONS * DI.ACTION_DIM, "9 options.features 维度固定")
	check((opt["actions"] as Array).size() == int(opt["count"]),
		"10 actions 数量应与 count 一致")

	# apply：优先选一个非 end 动作，验证状态确实推进。
	var acts: Array = opt["actions"]
	var pick := -1
	for i in range(acts.size()):
		if String((acts[i] as Dictionary).get("type", "")) != "end":
			pick = i
			break
	if pick < 0:
		pick = 0
	var before_hand: int = (s.ps[0]["hand"] as Array).size()
	var kind: String = DI.apply(s, 0, pick)
	check(kind != "invalid", "11 apply 合法下标应执行（kind=%s）" % kind)
	check(DI.apply(s, 0, 99999) == "invalid", "12 apply 越界应返回 invalid")
	# 不强制断言手牌变化（可能选的是移动/结束）；只要求调用没有破坏状态。

	# 克隆：稳定点状态与 RNG 完全一致。
	var s2: Variant = mk()
	check(DI.is_stable(s2), "13 开局应为稳定点")
	var snap: Dictionary = DI.snapshot(s2)
	var c1: Variant = DI.clone(s2)
	var c2: Variant = DI.clone(s2)
	var o1: Dictionary = DI.observe(c1, 0)
	var o2: Dictionary = DI.observe(c2, 0)
	check(same_f32(o1["global"] as PackedFloat32Array,
		o2["global"] as PackedFloat32Array), "14 两个克隆观测一致")
	check(same_f32(o1["hand"] as PackedFloat32Array,
		o2["hand"] as PackedFloat32Array), "15 两个克隆手牌一致")
	check(c1.rng.state == c2.rng.state, "16 克隆应复制 RNG 状态")
	check(c1.rng.state == s2.rng.state, "17 克隆 RNG 应等于原状态")
	# 分叉后走同一动作 → 观测仍一致（确定性）。
	var acts1: Array = DI.options(c1, 0).get("actions", [])
	if not acts1.is_empty():
		DI.apply(c1, 0, 0)
		DI.apply(c2, 0, 0)
		var oa: Dictionary = DI.observe(c1, 0)
		var ob: Dictionary = DI.observe(c2, 0)
		check(same_f32(oa["global"] as PackedFloat32Array,
			ob["global"] as PackedFloat32Array),
			"18 同动作后两个克隆仍一致")
	# restore 回到快照 → 与原状态一致。
	DI.restore(c1, snap)
	var orr: Dictionary = DI.observe(c1, 0)
	var os: Dictionary = DI.observe(s2, 0)
	check(same_f32(orr["board"] as PackedFloat32Array,
		os["board"] as PackedFloat32Array), "19 restore 应还原棋盘")
	check(c1.rng.state == s2.rng.state, "20 restore 应还原 RNG")

	print("verify_decision_interface PASS=%d FAIL=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(1 if not fails.is_empty() else 0)