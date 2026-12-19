extends "res://tests/EffectTestBase.gd"
## 回归：装备的「本回合」战力加成
## 1) 远见面具：独自进攻/防守 → +1 必须进 _eff_might（移动进场就显示，不只在伤害分配）。
## 2) 残暴之力：装配后固有 +1；若本回合贴附，额外 +2；下个回合只剩 +1。
##   godot --headless --path . --script res://tests/verify_equip_might.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = false
	s.domain_identity = ["fury", "calm", "mind", "body", "chaos", "order"]
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	return s


func add_unit(sim: Variant, cid: String, side: int, bf: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim.RIFT if bf == 2 else sim._first_bf_col(bf),
		"row": sim.BF_ROW,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func add_gear(sim: Variant, cid: String, side: int, host_uid: int = -1) -> Dictionary:
	var g: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"host_uid": host_uid, "card": sim.cards.get(cid, {})}
	sim.uid_seq += 1
	sim.gear[side].append(g)
	return g


func run() -> void:
	# ---------- 1. 远见面具：独战 +1 是触发式技能，必须上链 ----------
	var s: Variant = mk()
	s.ui_reactions = true   # 触发式技能上链
	var u := add_unit(s, "ogn-003-298", 0, 0)
	add_gear(s, "ogn-060-298", 0)   # 装备光环：独自进攻/防守 +1
	s.recompute_control()
	var base0: int = int(s._eff_might(u))
	u["attacking"] = true
	s._trigger_far_sight_solo(0)
	check(not s.spell_chain.is_empty(), "1a 远见面具独战触发应上链")
	check(int(u.get("buff_s", 0)) == 0, "1b 链结算前不应提前加战力")
	s._resolve_all_chain_now()
	check(int(u.get("buff_s", 0)) == 1, "1c 链结算后写入本回合 +1")
	check(int(s._eff_might(u)) == base0 + 1,
		"1d 链结算后战力应 +1（%d → %d）" % [base0, int(s._eff_might(u))])
	# 同处有第二名友方 → 不「独自」，不触发
	var s1b: Variant = mk()
	add_unit(s1b, "ogn-003-298", 0, 0)
	add_unit(s1b, "ogn-039-298", 0, 0)
	add_gear(s1b, "ogn-060-298", 0)
	s1b.recompute_control()
	s1b._trigger_far_sight_solo(0)
	check(s1b.spell_chain.is_empty(), "1e 有两名友方时不应触发独战加成")

	# ---------- 2. 残暴之力：贴附当回合 +1+2，下回合只剩 +1 ----------
	var s2: Variant = mk()
	var host := add_unit(s2, "ogn-003-298", 0, 0)
	s2.recompute_control()
	var b0: int = int(s2._eff_might(host))
	s2.own_turns = [1, 1]
	var g := add_gear(s2, "sfd-042-221", 0)
	# 走真实装配入口（会写 host_uid / attached_turn_total 并让缓存失效）。
	s2.attach_gear(int(g["uid"]), int(host["uid"]))
	var this_turn: int = int(s2._eff_might(host))
	check(this_turn == b0 + 3,
		"2a 残暴贴附当回合应 +3（固有 +1、本回合 +2；%d → %d）" % [b0, this_turn])
	# 下一位玩家开始回合 → 全局回合序号 +1 → 本回合加成消失
	s2.own_turns[0] = int(s2.own_turns[0]) + 1
	var next_turn: int = int(s2._eff_might(host))
	check(next_turn == b0 + 1,
		"2b 下个回合应只剩固有的 +1（%d → %d）" % [b0, next_turn])

	print("EQUIP_MIGHT pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)