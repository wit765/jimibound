extends "res://tests/EffectTestBase.gd"
## [装配] 开链回归（维护者口径 2026-11-17）：
##   · 装配选定宿主后作为技能项进入结算链，对手有响应机会；
##   · 「把友方单位选为目标」的传奇（刀锋舞者）随后入链 → 后发先至，
##     先让宿主活跃，再结算装配贴附；
##   · 对手可以反制装配项 → 装备不贴附。
## godot --headless --path . --script res://tests/verify_equip_chain.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const GEAR := "unl-096-219"      # 猎人的宽刃刀 [装配][C]
const COUNTER := "ogn-045-298"   # 蔑视（1 费 calm）



func runes(n: int, dom: String) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false})
	return out


func mk(legend_name: String = "刀锋舞者") -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("UNL"), 20261117)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = true
	s.legend = {"id": "test-leg", "name": legend_name, "description": ""}
	s.legend_effect = ""
	return s


func add_host(sim: Variant) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": "ogn-010-298", "side": 0, "col": 1, "row": sim.BF_ROW,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards["ogn-010-298"], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func add_gear(sim: Variant) -> int:
	var gu: int = sim.gear_uid_seq
	sim.gear_uid_seq += 1
	(sim.gear[0] as Array).append({
		"uid": gu, "cid": GEAR, "side": 0, "host_uid": -1, "empowered": 0,
		"exhausted": false, "card": sim.cards[GEAR], "deploy": false,
		"deployed": false, "bf": -1, "fleeting": false,
	})
	return gu


func pump(sim: Variant) -> void:
	var guard := 0
	while guard < 20:
		guard += 1
		if not sim.pending_blade_ready.is_empty():
			sim.resolve_blade_ready(0, true)
			continue
		if not sim.pending_counter.is_empty():
			var who := int(sim.pending_counter.get("actor", 0))
			sim.decline_counter(who)
			continue
		break


func log_index(sim: Variant, needle: String) -> int:
	for i in range(sim.lines.size()):
		if String(sim.lines[i]["m"]).contains(needle):
			return i
	return -1


func run() -> void:
	# ---------- A 装配入链 → 刀锋触发后发先至 ----------
	var sim: Variant = mk()
	sim.ps[0]["rune_field"] = runes(4, "body")
	sim.ps[1]["rune_field"] = runes(4, "calm")
	sim.ps[1]["hand"] = [COUNTER]
	var host := add_host(sim)
	var gu: int = add_gear(sim)
	check(sim.begin_equip(gu, 0), "A1 未装配的装备应能发动 [装配]")
	check(String(sim.pending_target.get("kind", "")) == "equip",
		"A2 装配应先选择宿主目标")
	check(sim.resolve_target(0, int(host["uid"])), "A3 选择宿主应生效")
	check(sim.spell_chain.size() == 2, "A4 装配与刀锋触发都应入链（实际 %d）"
		% sim.spell_chain.size())
	var top: Dictionary = sim.spell_chain.back() if not sim.spell_chain.is_empty() else {}
	check(String(top.get("trigger_kind", "")) == "legend_optional",
		"A5 刀锋舞者触发应压在装配项上方（后发先至）")
	var equip_item: Dictionary = sim.spell_chain[0] if sim.spell_chain.size() > 0 else {}
	check(String(equip_item.get("via", "")) == "equip_ability",
		"A6 链上应有装配技能项")
	check(String(equip_item.get("via", "")) == "equip_ability",
		"A6b 装配项字段")
	pump(sim)
	var g_after: Dictionary = sim.gear_by_uid(gu)
	check(not g_after.is_empty() and int(g_after.get("host_uid", -1)) == int(host["uid"]),
		"A7 装配应在链结算后贴附到宿主")
	check(not bool(host.get("exhausted", true)), "A8 刀锋舞者应让宿主先变为活跃")
	check(not bool(sim.legend_ready[0]), "A9 刀锋舞者应已休眠")
	var i_ready := log_index(sim, "变为活跃（支付")
	var i_attach := log_index(sim, "贴附到")
	check(i_ready >= 0 and i_attach >= 0 and i_ready < i_attach,
		"A10 刀锋先结算、装配后贴附（log %d < %d）" % [i_ready, i_attach])
	check(sim.spell_chain.is_empty(), "A11 结算后链应清空")

	# ---------- B 对手可反制装配项 → 不贴附 ----------
	sim = mk("测试传奇")   # 无传奇效果，链上只有装配项
	sim.ps[0]["rune_field"] = runes(4, "body")
	sim.ps[1]["rune_field"] = runes(4, "calm")
	sim.ps[1]["hand"] = [COUNTER]
	var host_b := add_host(sim)
	var gu_b: int = add_gear(sim)
	check(sim.begin_equip(gu_b, 0), "B1 装配应能发动")
	check(sim.resolve_target(0, int(host_b["uid"])), "B2 选择宿主应生效")
	check(sim.spell_chain.size() == 1
		and String((sim.spell_chain[0] as Dictionary).get("via", "")) == "equip_ability",
		"B3 无触发时链上只有装配项")
	# 控制者让过 → 对手响应窗 → 蔑视反制装配项
	var guard := 0
	while guard < 6 and not sim.pending_counter.is_empty() \
			and int(sim.pending_counter.get("actor", -1)) != 1:
		guard += 1
		sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
	check(not sim.pending_counter.is_empty()
		and int(sim.pending_counter.get("actor", -1)) == 1,
		"B4 对手应获得响应窗")
	check((sim.counter_options(1) as Array).size() == 1,
		"B5 蔑视应能反制装配技能项")
	check(sim.cast_counter(0), "B6 蔑视应能成功反制")
	pump(sim)
	var g_b: Dictionary = sim.gear_by_uid(gu_b)
	check(not g_b.is_empty() and int(g_b.get("host_uid", -1)) == -1,
		"B7 装配被反制后装备不应贴附")
	check(sim.spell_chain.is_empty(), "B8 反制后链应清空")

	print("verify_equip_chain PASS=%d FAIL=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(1 if not fails.is_empty() else 0)