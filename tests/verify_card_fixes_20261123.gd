extends "res://tests/EffectTestBase.gd"
## 回归（2026-11-23「导入 · 荒漠屠夫」审计发现并修复）：
##   1) 雷克顿（ven-019-166）：进攻时符文 ≤4 → 此处所有敌方各受 2 点伤害
##   2) 莫德凯撒（rad-020-167）：每回合限一次，被摧毁时改为摧毁一名友军并召回
##   3) 暴怒箴言（ven-015-166）：此牌无法被无效化（反制候选与结算两侧都拦）
##   4) [获得]符能不再复制符文（符文总数恒为 12）
##   5) 荒漠屠夫传奇 [T]：支付[A][A] → [获得][2]，且这 2 点法力只能用于单位/单位主动技
## godot --headless --path . --script res://tests/verify_card_fixes_20261123.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func chain_item(side: int, seq: int, cid: String, energy: int, power: int = 0) -> Dictionary:
	return {
		"side": side, "cid": cid, "timing": "normal", "seq": seq,
		"confirmed": true, "resolving": false, "via": "play_spell",
		"echo": false, "paid_energy": energy, "trashed": true,
		"energy": energy, "power": power, "counter": false,
		"counter_target_seq": -1, "target_uid": -1,
	}


func mk(mode: String = "hotseat") -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("UNL"), 20261123)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = mode
	s.ui_reactions = false
	return s


func runes(n: int, dom: String = "fury", exhausted: bool = true) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": exhausted})
	return out


func add_unit(sim: Variant, cid: String, side: int, col: int, row: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func log_has(sim: Variant, needle: String) -> bool:
	for row in (sim.battle_log as Array):
		if String((row as Dictionary).get("m", "")).find(needle) >= 0:
			return true
	return false


func run() -> void:
	# ---------- 1) 雷克顿：进攻时符文 ≤4 → 此处所有敌方各受 2 点伤害 ----------
	# 注：随后 showdown 会把战斗伤害补到致命，终值不可比较，只看触发日志里的
	# 「各受 2 点伤害（…承伤 2）」是否出现。
	for case in [{"runes": 3, "expect": true}, {"runes": 6, "expect": false}]:
		var sim: Variant = mk()
		sim.units.clear()
		var ren := add_unit(sim, "ven-019-166", 0, 1, 4)
		add_unit(sim, "ogn-030-298", 1, 1, 3)
		var n_runes := int(case["runes"])
		sim.ps[0]["rune_field"] = runes(n_runes)
		sim.ps[0]["rune_deck"] = runes(12 - n_runes)
		sim.ps[1]["rune_field"] = runes(5, "fury")
		sim.ps[1]["rune_deck"] = runes(7, "fury")
		sim.recompute_control()
		sim.move_unit(int(ren["uid"]), 1, 3)
		var hit_log := log_has(sim, "承伤 2")
		var trig_log := log_has(sim, "进攻：此处所有敌方各受 2 点伤害")
		if bool(case["expect"]):
			check(trig_log and hit_log, "雷克顿符文≤4时应触发 2 点伤害")
		else:
			check(not trig_log and not hit_log, "雷克顿符文>4时不应触发")

	# ---------- 2) 莫德凯撒：被摧毁时改为牺牲友军 ----------
	var sim2: Variant = mk()
	sim2.units.clear()
	var morde := add_unit(sim2, "rad-020-167", 0, 1, 4)
	var ally := add_unit(sim2, "ogn-030-298", 0, 0, 4)
	morde["damage"] = 99
	sim2.kill_unit(morde)
	var m2: Dictionary = sim2.unit_by_id(int(morde["uid"]))
	check(not m2.is_empty(), "莫德凯撒应被替换效果救下（未离场）")
	check(sim2.unit_by_id(int(ally["uid"])).is_empty(), "友方单位应被摧毁作为代价")
	check(int(m2.get("damage", -1)) == 0, "莫德凯撒的伤害应被移除")
	check(bool(m2.get("exhausted", false)), "莫德凯撒应休眠")
	check(log_has(sim2, "改为摧毁友方"), "应输出替换日志")
	# 每回合限一次：本回合再次被摧毁 → 不再替换
	sim2.kill_unit(m2)
	check(sim2.unit_by_id(int(morde["uid"])).is_empty(), "同一回合第二次应正常被摧毁")

	# ---------- 3) 暴怒箴言：无法被无效化 ----------
	var sim3: Variant = mk("hotseat")
	check(sim3._spell_uncounterable("ven-015-166"), "暴怒箴言应标记为无法被无效化")
	var item := chain_item(1, 0, "ven-015-166", 2)
	var block: String = sim3._counter_target_block(0, "ogn-045-298", item)
	check(block.find("无法被无效化") >= 0, "蔑视不应能指定暴怒箴言（实际：%s）" % block)
	# 结算侧：即使强行上链也落空
	sim3.spell_chain = [item, chain_item(0, 1, "ogn-045-298", 1)]
	(sim3.spell_chain[1] as Dictionary)["counter_target_seq"] = 0
	sim3._resolve_counter_item(sim3.spell_chain[1])
	check(sim3.spell_chain.size() == 2, "反制落空后暴怒箴言应仍在链上")
	# 对照组：普通法术仍能被反制
	var sim3b: Variant = mk("hotseat")
	var plain := chain_item(1, 0, "ogn-029-298", 3)
	var block2: String = sim3b._counter_target_block(0, "ogn-045-298", plain)
	check(block2 == "", "普通法术应可被反制（实际：%s）" % block2)

	# ---------- 4) [获得]符能：符文总数守恒 12 ----------
	var sim4: Variant = mk()
	sim4.ps[0]["rune_field"] = runes(6)
	sim4.ps[0]["rune_deck"] = runes(6)
	var dom := String((sim4.ps[0]["rune_field"] as Array)[0]["domain"])
	sim4.add_resource(0, 0, 1, dom)
	var total := (sim4.ps[0]["rune_field"] as Array).size() \
		+ (sim4.ps[0]["rune_deck"] as Array).size()
	check(total == 12, "[获得]符能后符文总数应为 12（实际 %d）" % total)
	sim4.add_resource(0, 0, 2, "")
	var total2 := (sim4.ps[0]["rune_field"] as Array).size() \
		+ (sim4.ps[0]["rune_deck"] as Array).size()
	check(total2 == 12, "任意色 [获得]符能后符文总数应为 12（实际 %d）" % total2)

	# ---------- 5) 荒漠屠夫传奇 [T]：限单位法力 ----------
	var sim5: Variant = mk()
	sim5.legend = {"id": "ven-141-166", "name": "荒漠屠夫", "description": ""}
	sim5.legend_effect = ""
	sim5.legend_ready[0] = true
	sim5.ps[0]["rune_field"] = runes(4, "fury", false)
	sim5.ps[0]["rune_deck"] = runes(8)
	var ok5: bool = sim5.activate_legend(0)
	check(ok5, "荒漠屠夫 [T] 应发动成功")
	check(int(sim5.unit_mana[0]) == 2, "发动后应有 2 点限单位法力（实际 %d）" % int(sim5.unit_mana[0]))
	check(not bool(sim5.legend_ready[0]), "[T] 后传奇应休眠")
	check(bool(sim5.legend_t_used[0]), "[T] 应标记本回合已用")
	# 符文清空后仍能付 2 费单位（限单位法力可抵付）。
	# 注：[T] 的 [C] 费用回收了 2 枚活跃符文 → 按新池规则会浮空 2 点法力，
	# 本用例只验证「限单位法力」这条通道，故先把浮空法力清掉。
	sim5.mana_pool[0] = 0
	sim5.ps[0]["rune_field"] = []
	check(sim5._cost_affordable(0, {"energy": 2}, true), "2 费单位应可用限单位法力支付")
	check(not sim5._cost_affordable(0, {"energy": 2}, false),
		"非单位费用不应动用限单位法力")
	check(not sim5._cost_affordable(0, {"energy": 3}, true), "3 费单位不应够付")
	# 实际支付：限单位法力被消耗，且不横置任何符文
	sim5.spend_runes(0, {"types": ["Unit"], "energy": 2, "power": 0})
	check(int(sim5.unit_mana[0]) == 0, "支付单位费用后限单位法力应清空（实际 %d）" % int(sim5.unit_mana[0]))
	check((sim5.ps[0]["rune_field"] as Array).is_empty(), "支付时不应横置符文")

	# ---------- 6) 金币：活跃后才能横置发动；费用 = 摧毁自己 + 横置，无法力（187.5） ----------
	var sim6: Variant = mk()
	sim6.deploy_coin(0, false)   # 官方多数来源：打出休眠金币
	var coin_uid := int((sim6.gear[0] as Array)[0]["uid"])
	sim6.ps[0]["rune_field"] = runes(1, "fury", false)
	sim6.ps[0]["rune_deck"] = runes(11)
	# 休眠中：不能发动（要等下个活跃阶段）
	check(not sim6.gear_activatable(coin_uid), "休眠中的金币不应可用")
	check(not sim6.activate_gear(coin_uid), "休眠中的金币不应发动")
	check((sim6.gear[0] as Array).size() == 1, "休眠金币应保留在场上")
	# 唤醒后（模拟下个活跃阶段）：可发动，且发动即摧毁自己；不横置/消耗符文
	(sim6.gear[0] as Array)[0]["exhausted"] = false
	var e_before: int = sim6.available_energy(0)
	check(sim6.gear_activatable(coin_uid), "活跃金币应有可用动作")
	check(sim6.activate_gear(coin_uid), "活跃金币应发动成功")
	check((sim6.gear[0] as Array).is_empty(), "金币应被摧毁（不留在场上，不能下回合复用）")
	check(int(sim6.coin_power[0]) == 1, "应获得 1 点 [A]（实际 %d）" % int(sim6.coin_power[0]))
	check(int(sim6.available_energy(0)) == e_before, "发动金币不应消耗法力/符文（187.5 费用只有横置+摧毁）")
	# 没有任何已准备符文也能发动
	var sim6b: Variant = mk()
	sim6b.deploy_coin(0, true)
	var cbu := int((sim6b.gear[0] as Array)[0]["uid"])
	sim6b.ps[0]["rune_field"] = []
	sim6b.ps[0]["rune_deck"] = runes(12)
	check(sim6b.activate_gear(cbu), "没有准备符文时金币也应能发动（无需法力）")
	check(int(sim6b.coin_power[0]) == 1, "无符文发动也应获得 1 点 [A]")

	# ---------- 7) 金币 [A] 的支付：优先金币，符文留到最后（2026-12-02 维护者） ----------
	var sim7: Variant = mk()
	sim7.ui_reactions = true
	sim7.manual_pay_ui = true
	sim7.domain_identity = ["fury", "calm", "mind", "body", "chaos", "order"]
	sim7.ps[0]["rune_field"] = runes(2, "body", false)
	sim7.sync_rune_counters(0)
	sim7.coin_power[0] = 1
	sim7.spend_runes(0, sim7.cards["unl-106-219"])   # 击退：1 法力 + 1 body 符能
	check(int(sim7.coin_power[0]) == 0, "默认应优先用金币 [A] 抵符能")
	check((sim7.ps[0]["rune_field"] as Array).size() == 2, "金币够付时不应回收符文")
	# 手动点选金币：符能用金币抵，不再回收符文
	sim7.ps[0]["rune_field"] = runes(2, "body", false)
	sim7.sync_rune_counters(0)
	sim7.coin_power[0] = 1
	sim7.set_manual_coin(0, 1, "unl-106-219")
	sim7.spend_runes(0, sim7.cards["unl-106-219"])
	check(int(sim7.coin_power[0]) == 0, "点选金币后应动用 [A]")
	check((sim7.ps[0]["rune_field"] as Array).size() == 2, "点选金币后不应再回收符文")
	# 兜底：没有同色符文时自动用金币补缺口（否则付不起）
	sim7.ps[0]["rune_field"] = []
	sim7.mana_pool[0] = 1
	sim7.coin_power[0] = 1
	sim7.spend_runes(0, sim7.cards["unl-106-219"])
	check(int(sim7.coin_power[0]) == 0, "没有同色符文时金币 [A] 应兜底支付")
	# 自动模式（关闭手动回费）：优先用金币，即便符文够也先烧金币
	sim7.ps[0]["rune_field"] = runes(2, "body", false)
	sim7.sync_rune_counters(0)
	sim7.manual_pay_ui = false
	sim7.coin_power[0] = 1
	sim7.spend_runes(0, sim7.cards["unl-106-219"])
	check(int(sim7.coin_power[0]) == 0, "自动模式应优先使用金币 [A]")
	check((sim7.ps[0]["rune_field"] as Array).size() == 2, "自动模式用金币后不应再回收符文")

	if fails.is_empty():
		print("[fixes] 通过 %d / 失败 0" % passc)
		quit(0)
	else:
		print("[fixes] 通过 %d / 失败 %d" % [passc, fails.size()])
		quit(1)