extends "res://tests/EffectTestBase.gd"
## OGN（起源）全量补完回归：17 张此前未接效果的卡（含异画）。
## 覆盖：效果表齐全、废牌堆动态费用、弃牌减费、第二张牌触发、
##       弃置触发、待命翻面增益、进攻分摊伤害、废牌堆单位付符能打出。
## godot --headless --path . --script res://tests/verify_ogn_full.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

const IDS := [
	"ogn-030a-298", "ogn-039a-298", "ogn-197a-298", "ogn-202-298",
	"ogn-202a-298", "ogn-205a-298", "ogn-041-298", "ogn-041a-298",
	"ogn-167-298", "ogn-193a-298", "ogn-196-298", "ogn-174-298",
	"ogn-027-298", "ogn-027a-298", "ogn-002-298", "ogn-035-298",
	"ogn-195-298",
]



func new_sim() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("OGN"), 20261110)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	return s


func add_unit(sim: Variant, cid: String, side: int, col: int, row: int,
		exhausted: bool = true) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": exhausted, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func chaos_runes(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": "chaos", "exhausted": false})
	return out


func run() -> void:
	# ---------- T1 17 张全部有表项 ----------
	var sim: Variant = new_sim()
	for cid in IDS:
		check(not sim.eff_of(cid).is_empty(), "T1 %s 效果表为空" % cid)
	check(bool(sim.eff_of("ogn-041-298").get("spell_shield_n", 0)) == true, "T1 沃利贝尔 [法盾2] 缺失")
	check(bool(sim.eff_of("ogn-041a-298").get("spell_shield_n", 0)) == true, "T1 沃利贝尔异画 [法盾2] 缺失")

	# ---------- T2 裂魂者喇煞：废牌堆每张 -1 ----------
	sim = new_sim()
	sim.ps[0]["trash"] = []
	var c0: int = int(sim.unit_energy_cost(0, "ogn-195-298"))
	sim.ps[0]["trash"] = ["ogn-010-298", "ogn-011-298", "ogn-012-298", "ogn-013-298"]
	var c4: int = int(sim.unit_energy_cost(0, "ogn-195-298"))
	check(c0 == 10, "T2 废牌堆为空时费用应为 10，实际 %d" % c0)
	check(c4 == 6, "T2 废牌堆 4 张时费用应为 6，实际 %d" % c4)

	# ---------- T3 粗鲁的海盗：可弃 1 张 → 费用 -2 ----------
	sim = new_sim()
	sim.ps[0]["hand"] = ["ogn-002-298", "ogn-010-298"]
	var c_red: int = int(sim.unit_energy_cost(0, "ogn-002-298"))
	sim.ps[0]["hand"] = ["ogn-002-298"]
	var c_full: int = int(sim.unit_energy_cost(0, "ogn-002-298"))
	check(c_red == 4, "T3 手牌有可弃牌时费用应为 4，实际 %d" % c_red)
	check(c_full == 6, "T3 无牌可弃时费用应为 6，实际 %d" % c_full)

	# ---------- T4 德莱厄斯：本回合第二张牌 → [S]+2 且活跃 ----------
	sim = new_sim()
	var dar: Dictionary = add_unit(sim, "ogn-027-298", 0, 1, 5, true)
	sim.plays_this_turn[0] = 2
	sim._trigger_second_card_play(0)
	check(int(dar["buff_s"]) == 2, "T4 第二张牌应 [S]+2，实际 buff=%d" % int(dar["buff_s"]))
	check(not bool(dar["exhausted"]), "T4 第二张牌应变为活跃")
	# 只打出一张时不触发
	sim = new_sim()
	dar = add_unit(sim, "ogn-027-298", 0, 1, 5, true)
	sim.plays_this_turn[0] = 1
	sim._trigger_second_card_play(0)
	check(int(dar["buff_s"]) == 0, "T4 仅打出 1 张时不应触发")

	# ---------- T5 金克丝：弃置手牌 → 活跃 + [S]+1 ----------
	sim = new_sim()
	var jinx: Dictionary = add_unit(sim, "ogn-202-298", 0, 1, 5, true)
	sim._trigger_discard_ready_buff(0)
	check(int(jinx["buff_s"]) == 1, "T5 弃牌触发应 [S]+1，实际 %d" % int(jinx["buff_s"]))
	check(not bool(jinx["exhausted"]), "T5 弃牌触发应变为活跃")
	var sim2: Variant = new_sim()
	var jinx2: Dictionary = add_unit(sim2, "ogn-202a-298", 0, 1, 5, true)
	sim2._trigger_discard_ready_buff(0)
	check(int(jinx2["buff_s"]) == 1, "T5 金克丝异画同样应触发")

	# ---------- T6 余火修士：从正面朝下 [待命] 打出 → [S]+2 ----------
	sim = new_sim()
	sim.side = 1
	# 对手回合翻 [待命] 必须先有响应窗（优先行动权在翻牌方）。
	sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": "ogn-003-298", "energy": 0, "power": 0}
	sim.priority_side = 0
	var monk: Dictionary = add_unit(sim, "ogn-167-298", 0, 1, 5, true)
	sim.ambush[0] = ["ogn-197a-298"]
	var ok_flip: bool = sim.ambush_flip(0, 0, 2)
	check(ok_flip, "T6 待命翻开应成功")
	check(int(monk["buff_s"]) == 2, "T6 余火修士应 [S]+2，实际 %d" % int(monk["buff_s"]))
	var flipped: Dictionary = {}
	for u in sim.units:
		if str(u["cid"]) == "ogn-197a-298":
			flipped = u
	check(not flipped.is_empty(), "T6 提莫应已翻面进场")
	if not flipped.is_empty():
		check(int(flipped["buff_s"]) == 3, "T6 提莫打出时应自身 [S]+3，实际 %d" % int(flipped["buff_s"]))

	# ---------- T7 沃利贝尔：进攻分摊 5 点伤害 ----------
	sim = new_sim()
	var atk: Dictionary = add_unit(sim, "ogn-041-298", 0, 1, 4, false)
	var d1: Dictionary = add_unit(sim, "ogn-035-298", 1, 0, 3, true)   # 薇恩 2[S]
	var d2: Dictionary = add_unit(sim, "ogn-041-298", 1, 1, 3, true)   # 沃利贝尔 9[S]
	sim._attack_spread_damage(0, 0, atk, 5)
	var d1_dead: bool = sim.unit_by_id(int(d1["uid"])).is_empty()
	var d2_dmg: int = int(d2.get("damage", 0))
	check(d1_dead, "T7 战力最低的守军应被分摊伤害摧毁")
	check(not sim.unit_by_id(int(d2["uid"])).is_empty(), "T7 第二名守军应存活")
	check(d2_dmg == 3, "T7 溢出 3 点应落到第二名守军，实际承伤 %d" % d2_dmg)

	# ---------- T8 咂魂者：从废牌堆打出一名单位（付符能） ----------
	sim = new_sim()
	sim.ps[0]["trash"] = ["ogn-167-298", "ogn-009-298"]
	sim.ps[0]["rune_field"] = chaos_runes(4)
	var uid_z: int = 0
	sim.apply_on_play(0, sim.cards["ogn-196-298"], uid_z)
	check(str(sim.pending_target.get("kind", "")) == "trash_play_power",
		"T8 应进入废牌堆选单位流程，实际 %s" % str(sim.pending_target.get("kind", "")))
	var opts: Array = sim.pending_target.get("options", [])
	check(opts.size() == 1 and str(opts[0]) == "ogn-167-298",
		"T8 候选项应仅含废牌堆里的单位")
	var played: bool = sim.resolve_target_index(0, 0)
	var got := false
	for u in sim.units:
		if str(u["cid"]) == "ogn-167-298":
			got = true
	check(played and got, "T8 应从废牌堆打出余火修士")
	check(not (sim.ps[0]["trash"] as Array).has("ogn-167-298"), "T8 打出后应移出废牌堆")
	check((sim.ps[0]["trash"] as Array).has("ogn-009-298"), "T8 法术牌不应被选中")

	# ---------- T9 异画共享机制 ----------
	sim = new_sim()
	check(str(sim.eff_of("ogn-030a-298").get("assault", 0)) == "2", "T9 金克丝异画应 [强攻2]")
	check(bool(sim.eff_of("ogn-030a-298").get("haste", false)), "T9 金克丝异画应 [急速]")
	check(bool(sim.eff_of("ogn-193a-298").get("open_bf_ally", false)), "T9 厄运小姐异画应开放友方战场")
	check(bool(sim.eff_of("ogn-193a-298").get("open_bf_deploy", false)) \
		and bool(sim.eff_of("ogn-193-298").get("open_bf_deploy", false)),
		"T9 厄运小姐正版/异画都应能打出到开放战场")
	check(bool(sim.eff_of("ogn-205a-298").get("third_move_score", false)), "T9 亚索异画应第三次移动得分")
	check(bool(sim.eff_of("ogn-035-298").get("active_if_opponent_controls_bf", false)), "T9 薇恩活跃进场条件缺失")

	print("OGN_FULL pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL " + str(f))
	quit(0)
