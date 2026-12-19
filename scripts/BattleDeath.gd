extends RefCounted
## BattleDeath（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _check_fiona(sim: Variant) -> void:
	# 先做一次廉价的存在性检查：场上没有菲奥娜就完全跳过，
	# 否则每次清理/控制重算都要对每个横置单位算一遍 _eff_might（很贵）。
	var has = [false, false]
	for a in sim.units:
		if bool(sim.eff_of(String(a["cid"])).get("fiona_powerful_ready", false)):
			has[int(a["side"])] = true
	if not has[0] and not has[1]:
		return
	for u in sim.units:
		var us = int(u["side"])
		if not bool(has[us]):
			continue
		if not bool(u.get("exhausted", false)) or sim._eff_might(u) < 5:
			continue
		if int(u.get("fiona_turn", -1)) == sim.turn:
			continue
		if sim.field_runes_of(us, "order") < 1:
			continue
		u["fiona_turn"] = sim.turn
		sim._pay_single(us, {"power": 1, "domain": "order"})
		sim.sync_rune_counters(us)
		u["exhausted"] = false
		sim._on_unit_ready(u)
		sim.log_line("  菲奥娜：你的单位变为 [强力] → 支付 [C] 使其变为活跃", "good")


## 传奇「腕豪」替换效果的可用性：该侧传奇是腕豪 + 单位有 [增益] + 传奇活跃 + 有符文。


static func _wrist_eligible(sim: Variant, u: Dictionary) -> bool:
	var us = int(u.get("side", -1))
	if us < 0 or sim.legend_name_for(us) != "腕豪":
		return false
	if int(u.get("gain", 0)) <= 0:
		return false
	if not bool(sim.legend_ready[us]):
		return false
	# 官方费用是「彩虹符文」= 回收任意 1 枚符文，不是限定 chaos。
	# 旧实现按 chaos 色检查/支付，腕豪卡组（摧破+序理）永远付不起 → 传奇像没生效。
	if (sim.ps[us]["rune_field"] as Array).is_empty():
		return false
	return true


## 这次摧毁是否该由真人决定（AI 模式只有 side 1 是 AI；热座两边都是真人）。


static func _wrist_should_ask(sim: Variant, s: int) -> bool:
	return sim._human_controls(s)


## AI 收益判断：太便宜的单位 / 指示物不值得耗一枚符文 + 睡传奇。


static func _wrist_worth_it(sim: Variant, u: Dictionary) -> bool:
	if bool(u.get("is_token", false)):
		return false
	if not sim.gear_of_unit(int(u.get("uid", -1))).is_empty():
		return true
	var us = int(u["side"])
	var bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if bf >= 0 and sim.units_in_bf(us, bf).size() <= 1:
		return true
	var m: Variant = sim._eff_might(u)
	if m >= 3:
		return true
	var ec: Variant = int((sim.cards.get(String(u.get("cid", "")), {}) as Dictionary).get("energy", 0))
	return m >= 2 and ec >= 2


## 真人侧：先把单位移出 units 进待决区（避免它被当作活单位参与控制权/连杀判定），
## 浮层确认后再召回或按正常摧毁继续。


static func _queue_wrist_choice(sim: Variant, board_u: Dictionary) -> void:
	var uid = int(board_u["uid"])
	for i in range(sim.units.size()):
		if int(sim.units[i]["uid"]) == uid:
			sim.units.remove_at(i)
			break
	board_u["damage"] = 0
	board_u["spell_damaged"] = false
	sim.pending_wrist_choice.append({
		"uid": uid, "side": int(board_u["side"]),
		"cid": String(board_u["cid"]), "gain": int(board_u.get("gain", 0)),
		"unit": board_u,
	})
	sim.log_line("%s：传奇「腕豪」可召回「%s」→ 等待确认" % [
		sim.side_name(int(board_u["side"])), sim.card_name(String(board_u["cid"]))], "sys")
	sim.changed.emit()


## 传奇「腕豪」替换效果：支付 [C] + 休眠传奇 → 消耗该单位的 [增益]，
## 改为以休眠状态召回基地（不算移动）。返回是否替换成功。


static func _legend_wrist_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	if not sim._wrist_eligible(u):
		return false
	var us = int(u["side"])
	var wr_key: Variant = sim._replacement_key("wrist", us)
	if sim._replacement_key_used(used, wr_key):
		return false
	var nm: Variant = sim.card_name(String(u["cid"]))
	# 召回只清除伤害标记；本回合的加减战力（千尾监视者 -3 等）跟着回合走，
	# 不会因为换区被抹掉（2026-11-23 战报：腕豪召回后雷恩加尔的 -3 被清零，
	# 随后被魅惑妖术拉回战场时按满战力 6 结算）。
	u["gain"] = 0
	u["damage"] = 0
	u["spell_damaged"] = false
	u["exhausted"] = true
	if sim.unit_by_id(int(u["uid"])).is_empty():
		sim.units.append(u)
	sim.place_unit(u, sim.LOC_BASE)
	sim.legend_ready[us] = false
	sim._pay_single(us, {"power_any": 1})
	sim._mark_replacement_used(used, wr_key)
	sim.log_line("  传奇「腕豪」：回收 1 枚符文并休眠 → 消耗「%s」的 [增益]，改为休眠召回基地" % nm, "gold")
	sim.cue_fired.emit("legendary", {"side": us, "event": "wrist"})
	return true


## 真人侧浮层确认：accept=true → 召回；false → 放回场上按正常流程摧毁
## （会重新经过其余替换效果，如鲜血祭坛/索拉卡）。


static func resolve_wrist_choice(sim: Variant, accept: bool) -> bool:
	if sim.pending_wrist_choice.is_empty():
		return false
	var q: Dictionary = sim.pending_wrist_choice.pop_front()
	var board_u: Dictionary = q.get("unit", {})
	var us = int(q.get("side", -1))
	var nm: Variant = sim.card_name(String(q.get("cid", "")))
	if board_u.is_empty():
		sim.changed.emit()
		return true
	if accept and sim._wrist_eligible(board_u):
		sim._legend_wrist_replace(board_u)
	else:
		sim.log_line("  传奇「腕豪」：选择不发动 → 「%s」被摧毁" % nm, "sys")
		board_u["wrist_declined"] = true
		if sim.unit_by_id(int(board_u["uid"])).is_empty():
			sim.units.append(board_u)
		sim.kill_unit(board_u)
	sim.changed.emit()
	if sim.pending_wrist_choice.is_empty():
		sim._chain_tick()
	# FAQ 29：腕豪待决清空后，若有排队中的替换链待决 → 继续下一层。
	sim._present_next_replacement_chain()
	# 战斗伤害因替换待决而暂停时，所有替换类待决都收口后继续第二段伤害。
	sim._resume_combat_after_morde()
	return true


## 逆转碎片：每回合首次，己方单位在「你的开始阶段」被摧毁 →
## 每名对手必须摧毁自己的一名单位（2 人局即唯一对手，挑战力最低者）。


static func _on_start_first_destroy(sim: Variant, s: int, dead_uid: int) -> void:
	var shard: Dictionary = {}
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("start_first_destroy_each_opponent", false)):
			shard = g
			break
	if shard.is_empty():
		return
	sim.log_line("「%s」：%s 本回合首次友方单位在开始阶段被摧毁 → 每名对手须摧毁自己一名单位" % [
		sim.card_name(String(shard["cid"])), sim.side_name(s)], "gold")
	var opp: int = 1 - s
	var victim: Dictionary = {}
	for u in sim.units:
		if int(u["side"]) != opp or int(u["uid"]) == dead_uid:
			continue
		if victim.is_empty() or sim._eff_might(u) < sim._eff_might(victim):
			victim = u
	if victim.is_empty():
		sim.log_line("  %s 没有单位可摧毁" % sim.side_name(opp), "sys")
	else:
		sim.log_line("  %s 摧毁「%s」" % [
			sim.side_name(opp), sim.card_name(String(victim["cid"]))], "bad")
		sim.kill_unit(victim)


## 艾希：被放逐的牌在其拥有者据守成功时返回手牌（即使艾希已不在场）。


static func _return_exiled_on_hold(sim: Variant, s: int) -> void:
	if sim.exiled_return_on_hold.is_empty():
		return
	var keep: Array = []
	for e in sim.exiled_return_on_hold:
		var ed: Dictionary = e
		if int(ed.get("owner", -1)) != s:
			keep.append(ed)
			continue
		var ecid: String = String(ed.get("cid", ""))
		(sim.ps[s]["hand"] as Array).append(ecid)
		sim.log_line("  「艾希」：%s 据守成功 → 被放逐的「%s」返回其手牌" % [
			sim.side_name(s), sim.card_name(ecid)], "good")
	sim.exiled_return_on_hold = keep


## 地沟区地图：当一名对手得分时抽 1 张（挂在真实得分结算之后）。


static func _opponent_score_hooks(sim: Variant, scorer: int) -> void:
	sim.BATTLE_SCORE._opponent_score_hooks(sim, scorer)


## 中娅沙漏（OGN-077，规则 369.1 替换效果）：
## 「如果一名友方单位被摧毁，则改为将此牌摧毁。移除该单位所受伤害，让其进入休眠状态，并将其召回。」
## 返回 true 表示摧毁事件已被替换，调用方不得再执行摧毁。


static func _zhonya_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	var us = int(u["side"])
	for g in (sim.gear[us] as Array).duplicate():
		if not bool(sim.gear_eff_of(g).get("zhonya_replace", false)):
			continue
		var key: Variant = sim._replacement_key("zhonya", int(g["uid"]))
		if sim._replacement_key_used(used, key):
			continue
		sim._destroy_gear_by_uid(int(g["uid"]))
		sim._mark_replacement_used(used, key)
		u["damage"] = 0
		u["spell_damaged"] = false
		u["exhausted"] = true
		sim._move_unit_to_base(u)
		sim.log_line("  「中娅沙漏」替换效果：摧毁此牌 → 「%s」清除伤害、休眠并召回基地（未被摧毁）" % [
			sim.card_name(String(u.get("cid", "")))], "gold")
		sim.changed.emit()
		return true
	return false


## 某侧在当前战斗里是否有「替死」单位（莫德凯撒/中娅等替换效果）。


static func _side_has_death_replace(sim: Variant, s: int, bf: int) -> bool:
	for u in sim.units_in_bf(s, bf):
		if bool(sim.eff_of(String(u.get("cid", ""))).get("death_sacrifice_replace", false)):
			return true
	return false


## 一名单位当前能贡献的战斗伤害（与 showdown 的 ap/dp 口径一致）。


static func _combat_contrib(sim: Variant, u: Dictionary, bf: int) -> int:
	if bool(u.get("stunned", false)):
		return 0
	if bool((sim.eff_of(String(u.get("cid", ""))).get("aura", {}) as Dictionary)
			.get("no_combat_damage", false)):
		return 0
	if bool(sim.eff_of(String(u.get("cid", ""))).get("no_damage_unless_solo_ally", false)):
		if sim.units_in_bf(int(u["side"]), bf).size() - 1 != 1:
			return 0
	if sim._combat_damage_suppressed(u, bf):
		return 0
	return maxi(0, int(u.get("eff_might", sim._eff_might(u))))


## 莫德凯撒（规则替换效果）：每回合限一次，我将被摧毁 → 改为摧毁一名友方单位，
## 以此移除我的伤害、让我休眠并召回基地。
## 人类 / 策略侧先弹「是否发动」，发动后再让玩家选替死目标；AI 侧自动评估。


static func _mordekaiser_eligible(sim: Variant, u: Dictionary) -> bool:
	if not bool(sim.eff_of(String(u.get("cid", ""))).get("death_sacrifice_replace", false)):
		return false
	# 每回合限一次（按真实回合数记录，跨回合自动恢复）。
	if int(u.get("morde_replace_turn", -1)) == sim.turn:
		return false
	return true


## 铁男当前可选的替死友方。同批伤害里一起被摧毁的友方（可能已被先移出 units）
## 也是合法候选：否则「铁男和随从一起死」会被判成没有可替死目标。
## 返回值里 batch_victims 是「本批就死」的子集，AI 优先用它（零代价）。


static func _mordekaiser_victims(sim: Variant, u: Dictionary, second_pass: bool = false) -> Array:
	var us = int(u.get("side", -1))
	var hero_uid = int(u.get("uid", -2))
	var victims: Array = []
	var victim_uids: Dictionary = {}
	for o in sim.units:
		if int(o.get("side", -1)) != us or int(o.get("uid", -1)) == hero_uid:
			continue
		if second_pass and not sim._second_pass_sacrifice_safe(o):
			continue
		victims.append(o)
		victim_uids[int(o["uid"])] = true
	for o in sim._death_batch_dying:
		var ouid = int(o.get("uid", -1))
		if ouid < 0 or ouid == hero_uid or int(o.get("side", -1)) != us:
			continue
		if victim_uids.has(ouid):
			continue
		if second_pass and not sim._second_pass_sacrifice_safe(o):
			continue
		victims.append(o)
	return victims


## FAQ 29 嵌套：第二段战斗伤害期间允许的替死目标。
## 替死会把这名友方的战斗贡献从本侧伤害里扣除；第一段伤害若已结算，
## 贡献 >0 的替死就需要回滚重算。非本战场 / 本场零贡献的友方不改变已结算伤害。


static func _second_pass_sacrifice_safe(sim: Variant, v: Dictionary) -> bool:
	if sim._combat_bf < 0:
		return true
	if sim.bf_of(int(v.get("col", -1)), int(v.get("row", -1))) != sim._combat_bf:
		return true
	return sim._combat_contrib(v, sim._combat_bf) <= 0




static func _mordekaiser_replace(sim: Variant, u: Dictionary, used: Dictionary = {},
		second_pass: bool = false) -> bool:
	if not sim._mordekaiser_eligible(u):
		return false
	if sim._replacement_key_used(used, sim._replacement_key("morde", int(u.get("uid", -1)))):
		return false
	var us = int(u.get("side", -1))
	var hero_uid = int(u.get("uid", -2))
	var victims: Array = sim._mordekaiser_victims(u, second_pass)
	if victims.is_empty():
		if second_pass and not sim._mordekaiser_victims(u, false).is_empty():
			sim.log_line("  规则边界：第二段战斗伤害触发的替死需要回滚已结算伤害 → 本段不发动", "sys")
		return false
	var batch_victims: Array = []
	for o in sim._death_batch_dying:
		if int(o.get("uid", -1)) == hero_uid or int(o.get("side", -1)) != us:
			continue
		if victims.has(o):
			batch_victims.append(o)
	# 真人 / PPO 策略：把铁男先离场进待决队列，确认发动后再选替死单位。
	if sim._human_controls(us) or sim._policy_controls(us):
		sim._queue_morde_choice(u, victims)
		return true
	# AI：同批就死的友方先选（零代价，直接救铁男）；否则挑战力最低的友军，
	# 没有比铁男更便宜的友军时不发动。
	var victim: Dictionary = {}
	for o in batch_victims:
		if victim.is_empty() or sim._eff_might(o) < sim._eff_might(victim):
			victim = o
	if not victim.is_empty():
		sim._mordekaiser_execute(u, victim, used)
		return true
	for o in victims:
		if victim.is_empty() or sim._eff_might(o) < sim._eff_might(victim):
			victim = o
	if victim.is_empty() or sim._eff_might(victim) >= sim._eff_might(u):
		return false
	sim._mordekaiser_execute(u, victim, used)
	return true


## 铁男替死队列项（确认窗 / 链内选目标窗共用同一份结构）。


static func _build_morde_choice(sim: Variant, u: Dictionary, victims: Array) -> Dictionary:
	var cands: Array = []
	var cand_units: Array = []
	for v in victims:
		cands.append(int((v as Dictionary)["uid"]))
		# 记录候选单位本身：同批阵亡的友方会在选择前离开 units，
		# 只存 uid 会让选目标窗变成「0 个合法目标」。
		cand_units.append(v)
	return {"side": int(u["side"]), "uid": int(u["uid"]),
		"cid": String(u["cid"]), "unit": u, "candidates": cands,
		"candidate_units": cand_units}




static func _queue_morde_choice(sim: Variant, u: Dictionary, victims: Array) -> void:
	var uid = int(u["uid"])
	for i in range(sim.units.size()):
		if int(sim.units[i]["uid"]) == uid:
			sim.units.remove_at(i)
			break
	u["damage"] = 0
	u["spell_damaged"] = false
	sim.pending_morde_choice.append(sim._build_morde_choice(u, victims))
	sim.log_line("%s：「%s」将被摧毁 → 可发动替死，等待选择" % [
		sim.side_name(int(u["side"])), sim.card_name(String(u["cid"]))], "sys")
	sim.changed.emit()


## 替换链里选中「莫德凯撒替死」→ 跳过确认，直接进入原有「选替死友方」窗口。
## 单位已由 kill_unit 移出 units，这里不再重复移除。


static func _start_morde_pick_from_chain(sim: Variant, u: Dictionary, victims: Array,
		used: Dictionary) -> bool:
	if not sim._mordekaiser_eligible(u) or victims.is_empty():
		return false
	var q: Variant = sim._build_morde_choice(u, victims)
	q["from_chain"] = true
	q["batch_used"] = used
	sim.pending_target = {"side": int(u.get("side", -1)), "kind": "morde_replace_pick",
		"src_uid": int(u.get("uid", -1)), "cid": String(u.get("cid", "")),
		"spell": true, "scope": "own", "morde": q}
	sim.log_line("  「%s」：选择一名友方单位替死" % sim.card_name(String(u.get("cid", ""))), "sys")
	sim.changed.emit()
	return true


## 发动确认（accept=true）后进入替死目标选择；放弃则按正常摧毁。


static func _resolve_morde_choice(sim: Variant, s: int, accept: bool) -> bool:
	if sim.pending_morde_choice.is_empty():
		return false
	var q: Dictionary = sim.pending_morde_choice.pop_front()
	if int(q.get("side", -1)) != s:
		sim.pending_morde_choice.push_front(q)
		return false
	if not accept:
		sim._finish_morde_choice(q, false, {})
		return true
	var hero: Dictionary = q.get("unit", {})
	if hero.is_empty():
		return true
	sim.pending_target = {"side": s, "kind": "morde_replace_pick",
		"src_uid": int(hero.get("uid", -1)), "cid": String(q.get("cid", "")),
		"spell": true, "scope": "own", "morde": q}
	sim.log_line("  「%s」：选择一名友方单位替死" % sim.card_name(String(q.get("cid", ""))), "sys")
	sim.changed.emit()
	return true




static func _finish_morde_choice(sim: Variant, q: Dictionary, accept: bool, victim: Dictionary) -> void:
	var hero: Dictionary = q.get("unit", {})
	var us = int(q.get("side", -1))
	if hero.is_empty():
		sim.changed.emit()
		return
	if accept and not victim.is_empty() and int(victim.get("side", -1)) == us:
		sim._mordekaiser_execute(hero, victim, q.get("batch_used", {}))
	else:
		# 不发动 / 目标已离场 → 铁男按正常流程被摧毁。
		hero["morde_replace_turn"] = sim.turn
		if sim.unit_by_id(int(hero.get("uid", -1))).is_empty():
			sim.units.append(hero)
		sim.log_line("  「%s」：不发动替死 → 被摧毁" % sim.card_name(String(q.get("cid", ""))), "sys")
		# 来自替换链：链内其他替换已被放弃，直接摧毁；独立确认窗保持旧口径
		# （铁男不发动后仍可经过鲜血祭坛/索拉卡等其他替换）。
		sim.kill_unit(hero, bool(q.get("from_chain", false)))
	sim.changed.emit()
	# FAQ 29：铁男替死结算完，若有排队中的替换链待决 → 继续下一层。
	sim._present_next_replacement_chain()
	if not sim._combat_resume.is_empty():
		sim._resume_combat_after_morde()
		return
	if sim.pending_morde_choice.is_empty():
		sim._chain_tick()




static func _mordekaiser_execute(sim: Variant, u: Dictionary, victim: Dictionary,
		used: Dictionary = {}) -> void:
	var us = int(u.get("side", -1))
	# 替死随从在本场战斗中不造成伤害：记下它的战斗贡献，稍后从该侧伤害里扣除。
	if sim._combat_active and sim._combat_bf >= 0 \
			and sim.bf_of(int(victim.get("col", -1)), int(victim.get("row", -1))) == sim._combat_bf:
		var vc: Variant = sim._combat_contrib(victim, sim._combat_bf)
		if vc > 0:
			sim._combat_sacrifice_might[us] = int(sim._combat_sacrifice_might.get(us, 0)) + vc
	sim._mark_replacement_used(used, sim._replacement_key("morde", int(u.get("uid", -1))))
	u["morde_replace_turn"] = sim.turn
	sim.log_line("  「%s」：我将被摧毁 → 改为摧毁友方「%s」，移除伤害、休眠并召回基地" % [
		sim.card_name(String(u.get("cid", ""))), sim.card_name(String(victim.get("cid", "")))], "gold")
	u["damage"] = 0
	u["spell_damaged"] = false
	u["exhausted"] = true
	sim.kill_unit(victim)
	if sim.unit_by_id(int(u.get("uid", -1))).is_empty():
		sim.units.append(u)
	sim.place_unit(u, sim.LOC_BASE)
	sim.changed.emit()


## 玩家选择中娅要保的单位 → 执行替换并继续结算本批剩余摧毁。


static func resolve_zhonya_choice(sim: Variant, uid: int) -> bool:
	if sim.pending_zhonya_choice.is_empty():
		return false
	var pc: Variant = sim.pending_zhonya_choice
	sim.pending_zhonya_choice = {}
	var side = int(pc.get("side", -1))
	var pick: Dictionary = sim.unit_by_id(uid)
	if pick.is_empty() or int(pick.get("side", -1)) != side:
		# 选择无效 → 回落到战力最高者
		var best: Dictionary = {}
		for id in (pc.get("uids", []) as Array):
			var cu: Dictionary = sim.unit_by_id(int(id))
			if cu.is_empty():
				continue
			if best.is_empty() or sim._eff_might(cu) > sim._eff_might(best):
				best = cu
		pick = best
	if not pick.is_empty():
		sim._zhonya_replace(pick)
	for id in (pc.get("dying", []) as Array):
		var u: Dictionary = sim.unit_by_id(int(id))
		if u.is_empty() or int(u["uid"]) == int(pick.get("uid", -1)):
			continue
		sim.kill_unit(u)
	sim._death_batch_depth = maxi(0, sim._death_batch_depth - 1)
	if sim._death_batch_depth <= 0:
		sim._flush_death_triggers()
	# FAQ 29：中娅选保结算完，若有排队中的替换链待决 → 继续下一层。
	sim._present_next_replacement_chain()
	# 战斗伤害因替换待决而暂停时，所有替换类待决都收口后继续第二段伤害。
	sim._resume_combat_after_morde()
	sim.changed.emit()
	return true


## 该方是否还有中娅沙漏（可替换一次摧毁）。


static func _has_zhonya(sim: Variant, s: int) -> bool:
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("zhonya_replace", false)):
			return true
	return false

## 同一事件里一起被摧毁的单位：先把整批快照进 _death_batch_dying，再逐个 kill_unit。
## 铁男的替死候选因此包含「先一步离场的同批友方」——一起死时可以用同伴保铁男，
## 不会因为销毁顺序不同而漏掉窗口或选目标窗变空。
## 规则 373.2：整批共享同一个「已用替换」字典（见 _death_batch_used）。


static func _kill_units_together(sim: Variant, list: Array) -> void:
	var prev: Variant = sim._death_batch_dying
	sim._death_batch_dying = []
	for u in list:
		# 浅拷贝足够：uid/战力/位置/承伤都在顶层字段，card 字典只读共享。
		sim._death_batch_dying.append((u as Dictionary).duplicate())
	sim._begin_death_batch()
	for u in list:
		sim.kill_unit(u)
	sim._end_death_batch()
	sim._death_batch_dying = prev


## 规则 373.2：开启一个批次的已用替换集合。返回的字典由本批所有链项共享。


static func _begin_death_batch(sim: Variant) -> Dictionary:
	sim._death_batch_seq += 1
	sim._death_batch_used_stack.append(sim._death_batch_used)
	sim._death_batch_used = {}
	sim._death_batch_scope += 1
	return sim._death_batch_used


## 结束当前批次，恢复外层批次的已用集合（嵌套时）。


static func _end_death_batch(sim: Variant) -> void:
	if sim._death_batch_scope <= 0:
		sim._death_batch_used = {}
		return
	sim._death_batch_scope -= 1
	if sim._death_batch_used_stack.is_empty():
		sim._death_batch_used = {}
	else:
		sim._death_batch_used = sim._death_batch_used_stack.pop_back()


## 某个替换实例的稳定键：同批里同键只能应用一次（373.2）。


static func _replacement_key(sim: Variant, rid: String, owner: int) -> String:
	if rid == "" or owner < 0:
		return ""
	return "%s:%d" % [rid, owner]




static func _replacement_key_used(sim: Variant, used: Dictionary, key: String) -> bool:
	return key != "" and bool(used.get(key, false))




static func _mark_replacement_used(sim: Variant, used: Dictionary, key: String) -> void:
	if key != "":
		used[key] = true


## 伤害标记 + 临时减力后，立即处理「伤害 ≥ 当前战力」的致死（323.4）。
## 典型组合：风箱炎息 1 伤 + 千尾监视者 -3[S] → 4[S] 单位变 1[S]，1 点伤害即致死。


static func _kill_lethal_damaged(sim: Variant) -> void:
	var doomed: Array = []
	for u in sim.units:
		if int(u.get("damage", 0)) > 0 and int(u["damage"]) >= sim._eff_might(u):
			doomed.append(u)
	sim._kill_units_together(doomed)


## 战术撤退（UNL「战术撤退」/「来路不明的武器」）：本回合该单位下次被摧毁 →
## 清除伤害、休眠并召回基地。来路不明的武器需要支付 [A]；付不起则保护失效。


static func _retreat_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	if not bool(u.get("save_next_death", false)):
		return false
	var sd_key: Variant = sim._replacement_key("retreat", int(u.get("uid", -1)))
	if sim._replacement_key_used(used, sd_key):
		return false
	var sd_pw = int(u.get("save_death_power", 0))
	var sd_side = int(u["side"])
	if sd_pw > 0:
		if not sim._cost_affordable(sd_side, {"power_any": sd_pw}, false, true):
			u.erase("save_next_death")
			u.erase("save_death_power")
			sim.log_line("  「%s」的撤退保护需要支付 [A]，符能不足 → 保护失效" % [
				sim.card_name(String(u.get("cid", "")))], "sys")
		else:
			sim._pay_single(sd_side, {"power_any": sd_pw}, "", true)
			sim.sync_rune_counters(sd_side)
			sim.log_line("  → 支付 [A] 发动撤退保护", "gold")
	if not bool(u.get("save_next_death", false)):
		return false
	u.erase("save_next_death")
	u.erase("save_death_power")
	sim._mark_replacement_used(used, sd_key)
	u["damage"] = 0
	u["spell_damaged"] = false
	u["exhausted"] = true
	sim._move_unit_to_base(u)
	sim.log_line("  「%s」触发撤退保护 → 清除伤害、休眠并召回基地（未被摧毁）" % [
		sim.card_name(String(u.get("cid", "")))], "good")
	sim.changed.emit()
	return true


## 索拉卡：此处另一名战力更低的友方单位将被摧毁 → 改为移除伤害、横置并召回基地。
## 返回可提供替换的索拉卡；没有则返回空字典。


static func _soraka_provider(sim: Variant, u: Dictionary, used: Dictionary = {}) -> Dictionary:
	var sr_side = int(u.get("side", -1))
	var sr_bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if sr_bf < 0:
		return {}
	for sr in sim.units:
		if int(sr.get("side", -1)) != sr_side \
				or int(sr.get("uid", -1)) == int(u.get("uid", -2)):
			continue
		if not bool(sim.eff_of(String(sr.get("cid", ""))).get("soraka_redirect", false)):
			continue
		# 规则 373.2：同一批同时摧毁事件里，同一名索拉卡只能救一次。
		if sim._replacement_key_used(used, sim._replacement_key("soraka", int(sr.get("uid", -1)))):
			continue
		if sim.bf_of(int(sr.get("col", -1)), int(sr.get("row", -1))) != sr_bf:
			continue
		if sim._eff_might(u) >= sim._eff_might(sr):
			continue
		return sr
	return {}




static func _soraka_redirect(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	var sr: Variant = sim._soraka_provider(u, used)
	if sr.is_empty():
		return false
	sim._mark_replacement_used(used, sim._replacement_key("soraka", int(sr.get("uid", -1))))
	u["damage"] = 0
	u["spell_damaged"] = false
	u["exhausted"] = true
	sim.place_unit(u, sim.LOC_BASE)
	sim.log_line("  「%s」：此处另一名友方「%s」将被摧毁 → 移除其伤害、横置并召回基地" % [
		sim.card_name(String(sr.get("cid", ""))), sim.card_name(String(u.get("cid", "")))], "gold")
	return true


## 中娅沙漏：找一件本批尚未用过的中娅（规则 373.2 同批只应用一次）。


static func _zhonya_gear_uid(sim: Variant, u: Dictionary, used: Dictionary = {}) -> int:
	var side = int(u.get("side", -1))
	if side < 0:
		return -1
	for g in (sim.gear[side] as Array):
		if not bool(sim.gear_eff_of(g).get("zhonya_replace", false)):
			continue
		if sim._replacement_key_used(used, sim._replacement_key("zhonya", int(g["uid"]))):
			continue
		return int(g["uid"])
	return -1


## 鲜血祭坛：仅当单位在「鲜血祭坛」战场且在战斗中（与 kill_unit 旧判定一致）。


static func _altar_bf_for(sim: Variant, u: Dictionary) -> int:
	if not sim._combat_active:
		return -1
	var bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if bf < 0 or sim.bf_id(bf) != "unl-206-219":
		return -1
	return bf


## 鲜血祭坛替换：控制者支付 [A][A][A] → 移除伤害、休眠并召回基地。
## 付费仍是自动口径（与旧实现一致）；只有多个替换冲突时才由人类选顺序。


static func _altar_replace(sim: Variant, u: Dictionary, used: Dictionary = {}) -> bool:
	var bf: Variant = sim._altar_bf_for(u)
	if bf < 0:
		return false
	var key: Variant = sim._replacement_key("altar", bf)
	if sim._replacement_key_used(used, key):
		return false
	var side = int(u.get("side", -1))
	if side < 0 or not sim._cost_affordable(side, {"power_any": 3}):
		return false
	sim._pay_single(side, {"power_any": 3})
	sim.sync_rune_counters(side)
	sim._mark_replacement_used(used, key)
	u["damage"] = 0
	u["spell_damaged"] = false
	u["exhausted"] = true
	sim.place_unit(u, sim.LOC_BASE)
	sim.log_line("  「鲜血祭坛」：支付 [A][A][A] → 「%s」免于摧毁并召回基地" % [
		sim.card_name(String(u["cid"]))], "good")
	sim.changed.emit()
	return true


## FAQ 29 / 规则 372：列出同一摧毁事件上可选择的替换效果（按旧固定顺序排列）。
## 包含「战术撤退 / 中娅沙漏 / 莫德凯撒替死 / 腕豪 / 鲜血祭坛 / 索拉卡」。
## used = 本批已用替换集合（规则 373.2），命中的实例不再列出。


static func _replacement_chain_candidates(sim: Variant, u: Dictionary, used: Dictionary = {},
		morde_victims: Array = [], second_pass: bool = false) -> Array:
	var out: Array = []
	var side = int(u.get("side", -1))
	if side < 0:
		return out
	var uid = int(u.get("uid", -1))
	# 战术撤退
	var sd_key: Variant = sim._replacement_key("retreat", uid)
	if bool(u.get("save_next_death", false)) \
			and not sim._replacement_key_used(used, sd_key):
		var sd_pw = int(u.get("save_death_power", 0))
		if sd_pw <= 0:
			out.append({"id": "retreat", "key": sd_key,
				"label": "战术撤退：清除伤害、休眠并召回基地"})
		elif sim._cost_affordable(side, {"power_any": sd_pw}, false, true):
			out.append({"id": "retreat", "key": sd_key,
				"label": "战术撤退：支付 [A]×%d → 清除伤害、休眠并召回基地" % sd_pw})
		# 付不起时保留旧口径：由 _retreat_replace 结算时失效。
	# 中娅沙漏
	var zg_uid: Variant = sim._zhonya_gear_uid(u, used)
	if zg_uid >= 0:
		out.append({"id": "zhonya", "key": sim._replacement_key("zhonya", zg_uid),
			"label": "中娅沙漏：摧毁此装备 → 清除伤害、休眠并召回基地"})
	# 莫德凯撒替死（需先确认/选替死目标）
	var md_key: Variant = sim._replacement_key("morde", uid)
	if sim._mordekaiser_eligible(u) and not sim._replacement_key_used(used, md_key):
		var mv: Array = morde_victims
		if mv.is_empty():
			mv = sim._mordekaiser_victims(u, second_pass)
		if not mv.is_empty():
			out.append({"id": "morde", "key": md_key, "victims": mv,
				"label": "莫德凯撒替死：改为摧毁一名友方单位 → 清除伤害、休眠并召回基地"})
	# 传奇「腕豪」
	var wr_key: Variant = sim._replacement_key("wrist", side)
	if sim._wrist_eligible(u) and not bool(u.get("wrist_declined", false)) \
			and not sim._replacement_key_used(used, wr_key):
		out.append({"id": "wrist", "key": wr_key,
			"label": "腕豪：回收 1 枚符文 + 休眠传奇 → 消耗 [增益] 并召回基地"})
	# 鲜血祭坛
	var abf: Variant = sim._altar_bf_for(u)
	var ba_key: Variant = sim._replacement_key("altar", abf)
	if abf >= 0 and not sim._replacement_key_used(used, ba_key) \
			and sim._cost_affordable(side, {"power_any": 3}):
		out.append({"id": "altar", "key": ba_key, "bf": abf,
			"label": "鲜血祭坛：支付 [A][A][A] → 清除伤害、休眠并召回基地"})
	# 索拉卡
	var sr: Variant = sim._soraka_provider(u, used)
	if not sr.is_empty():
		out.append({"id": "soraka", "key": sim._replacement_key("soraka", int(sr["uid"])),
			"label": "索拉卡：移除伤害、横置并召回基地"})
	return out


## 把替换链队列的队首挂成 pending_target，等控制者选择。
## 有其他待决（莫德凯撒/腕豪/中娅选保）时先让路，结算完会再次调用。
## 候选会按链项共享的「本批已用替换」重新过滤（规则 373.2）。


static func _present_next_replacement_chain(sim: Variant) -> void:
	if sim.pending_replacement_chain.is_empty() or not sim.pending_target.is_empty():
		return
	if not sim.pending_morde_choice.is_empty() or not sim.pending_wrist_choice.is_empty() \
			or not sim.pending_zhonya_choice.is_empty():
		return
	var item: Dictionary = sim.pending_replacement_chain[0]
	var u: Dictionary = item.get("unit", {})
	var used: Dictionary = item.get("batch_used", {})
	var sp = bool(item.get("second_pass", false))
	var cands: Variant = sim._replacement_chain_candidates(u, used, item.get("morde_victims", []), sp)
	if cands.is_empty():
		# 本批所有替换都已被别的事件用掉 → 直接按正常摧毁收口。
		sim.pending_replacement_chain.pop_front()
		if sim.unit_by_id(int(u.get("uid", -1))).is_empty():
			sim.units.append(u)
		sim.kill_unit(u, true)
		sim._present_next_replacement_chain()
		return
	var opts: Array = []
	for c in cands:
		opts.append(String((c as Dictionary).get("label", "")))
	opts.append("不替换（单位被摧毁）")
	sim.pending_target = {
		"side": int(item.get("side", -1)), "kind": "replacement_chain",
		"src_uid": int(item.get("uid", -1)),
		"cid": String(item.get("cid", "")),
		"options": opts,
		"title": "选择替换效果",
		"description": "「%s」同时适用 %d 个替换效果。官方规则 372：由受影响单位的控制者决定生效顺序。" % [
			sim.unit_name(u), cands.size()],
	}
	sim.log_line("  「%s」同时适用 %d 个替换效果 → 等待控制者选择结算顺序" % [
		sim.unit_name(u), cands.size()], "sys")
	sim.changed.emit()


## 把已选中的替换应用到待决单位（待决期间单位已移出 units，先放回）。
## used = 该链项所属批次共享的已用替换集合。


static func _apply_replacement_choice(sim: Variant, u: Dictionary, cand: Dictionary,
		used: Dictionary) -> bool:
	if u.is_empty() or cand.is_empty():
		return false
	var rid = String(cand.get("id", ""))
	# 莫德凯撒替死保持「待决期间不在场」的旧口径；其余替换要先回到 units 才能结算。
	if rid != "morde" and sim.unit_by_id(int(u.get("uid", -1))).is_empty():
		sim.units.append(u)
	match rid:
		"retreat":
			return sim._retreat_replace(u, used)
		"zhonya":
			return sim._zhonya_replace(u, used)
		"wrist":
			return sim._legend_wrist_replace(u, used)
		"soraka":
			return sim._soraka_redirect(u, used)
		"morde":
			return sim._start_morde_pick_from_chain(u, cand.get("victims", []), used)
		"altar":
			return sim._altar_replace(u, used)
	return false


## 结算替换链选择：idx < 候选数 = 应用该替换；否则「不替换」→ 正常摧毁。


static func _resolve_replacement_chain(sim: Variant, s: int, idx: int) -> bool:
	if sim.pending_replacement_chain.is_empty():
		return false
	var item: Dictionary = sim.pending_replacement_chain[0]
	if int(item.get("side", -1)) != s:
		return false
	sim.pending_replacement_chain.pop_front()
	sim.pending_target = {}
	var u: Dictionary = item.get("unit", {})
	var uid = int(item.get("uid", -1))
	var used: Dictionary = item.get("batch_used", {})
	var sp = bool(item.get("second_pass", false))
	var cands: Variant = sim._replacement_chain_candidates(u, used, item.get("morde_victims", []), sp)
	var ok = false
	if idx >= 0 and idx < cands.size():
		ok = sim._apply_replacement_choice(u, cands[idx], used)
		if not ok:
			sim.log_line("  替换效果已不可用 → 「%s」按正常流程被摧毁" % sim.unit_name(u), "sys")
	if not ok:
		# 不替换 / 所选替换失效：放回场上按正常摧毁继续。链已经把本事件上
		# 所有可用替换都列过（含莫德凯撒 / 鲜血祭坛），skip_chain 跳过整链。
		if sim.unit_by_id(uid).is_empty():
			sim.units.append(u)
		sim.kill_unit(u, true)
	sim._present_next_replacement_chain()
	# FAQ 29：战斗伤害因替换待决而暂停时，选完（含「不替换」/ 多单位队列）
	# 后继续第二段伤害；若铁男进入选目标窗，则等 _finish_morde_choice 再续跑。
	sim._resume_combat_after_morde()
	sim.changed.emit()
	return true


## AI / 自动兜底的替换顺序：保持旧固定顺序（战术撤退 → 中娅 → 莫德凯撒 →
## 腕豪 → 鲜血祭坛 → 索拉卡）。腕豪仍按收益判断，不值得就跳过。


static func _ai_replacement_chain_index(sim: Variant, s: int) -> int:
	if sim.pending_replacement_chain.is_empty():
		return 0
	var item: Dictionary = sim.pending_replacement_chain[0]
	var u: Dictionary = item.get("unit", {})
	var used: Dictionary = item.get("batch_used", {})
	var sp = bool(item.get("second_pass", false))
	var cands: Variant = sim._replacement_chain_candidates(u, used, item.get("morde_victims", []), sp)
	for i in range(cands.size()):
		var rid = String((cands[i] as Dictionary).get("id", ""))
		if rid == "wrist" and not sim._wrist_worth_it(u):
			continue
		return i
	return cands.size()


## 独立摧毁也视为一个「批」；同批调用（_kill_units_together）共用一个已用替换集合。


static func kill_unit(sim: Variant, u: Dictionary, skip_chain: bool = false) -> void:
	var owned: Variant = sim._death_batch_scope <= 0
	if owned:
		sim._begin_death_batch()
	sim._kill_unit_impl(u, skip_chain)
	if owned:
		sim._end_death_batch()




static func _kill_unit_impl(sim: Variant, u: Dictionary, skip_chain: bool = false) -> void:
	var uid = int(u["uid"])
	# 幂等保护：一次对决里两侧伤害同时结算，[绝念]（如克格莫 4 伤）还会连环触发；
	# 同一个 uid 可能被重复传进来。若它已不在场就直接返回，否则会重复进废牌堆、
	# 重复触发[绝念]，把本不该被摧毁的单位一起带走（表现为场上单位“莫名消失”）。
	var at = -1
	for i in range(sim.units.size()):
		if int(sim.units[i]["uid"]) == uid:
			at = i
			break
	if at < 0:
		return
	# 以场上的真实数据为准，避免调用方持有的是移动/强化前的旧字典。
	var board_u: Dictionary = sim.units[at]
	# 规则 373.2：本批同时摧毁事件共享「已用替换」集合。
	var used: Dictionary = sim._death_batch_used
	var second_pass: Variant = bool(sim._combat_second_pass)
	# FAQ 29 / 规则 372：人类/策略侧，同一摧毁事件有多个替换效果同时适用时，
	# 由受影响单位的控制者选择生效顺序；不能静默按固定顺序结算。
	if not skip_chain \
			and (sim._human_controls(int(board_u["side"])) or sim._policy_controls(int(board_u["side"]))):
		var morde_victims: Array = []
		if sim._mordekaiser_eligible(board_u):
			morde_victims = sim._mordekaiser_victims(board_u, second_pass)
		var chain_candidates: Variant = sim._replacement_chain_candidates(
			board_u, used, morde_victims, second_pass)
		if chain_candidates.size() >= 2 \
				and (sim.pending_target.is_empty() \
					or String(sim.pending_target.get("kind", "")) == "replacement_chain"):
			# 待决期间先把单位移出 units，避免它继续参与战斗/控制权判定。
			sim.units.remove_at(at)
			board_u["damage"] = 0
			board_u["spell_damaged"] = false
			sim.pending_replacement_chain.append({
				"side": int(board_u["side"]), "uid": int(board_u["uid"]),
				"cid": String(board_u.get("cid", "")), "unit": board_u,
				"batch_used": used,
				"morde_victims": morde_victims,
				"second_pass": second_pass,
			})
			sim._present_next_replacement_chain()
			sim.changed.emit()
			return
	# UNL「战术撤退」：本回合内该单位下次被摧毁 → 改为清除伤害、休眠并召回基地。
	# 必须在一切 [绝念]/摧毁钩子之前拦截，否则会误触发绝念与连锁伤害。
	if not skip_chain and sim._retreat_replace(board_u, used):
		return
	# 中娅沙漏（规则 369.1 替换效果）：一名友方单位将被摧毁 → 改为摧毁此牌、
	# 移除该单位所受伤害、让其休眠并召回基地（召回不算移动）。
	if not skip_chain and sim._zhonya_replace(board_u, used):
		return
	# 莫德凯撒：每回合限一次，我将被摧毁 → 改为摧毁一名友方单位，休眠召回基地。
	# 已纳入替换链：链内「不替换 / 选了别的」时 skip_chain 会跳过它。
	if not skip_chain and sim._mordekaiser_replace(board_u, used, second_pass):
		return
	# 传奇「腕豪」：拥有 [增益] 的友方单位将被摧毁时 → 回收 1 枚任意符文并休眠传奇，
	# 消耗其 [增益]、改为以休眠状态召回基地。
	# 人类侧弹「是否发动」确认；AI 侧按收益自动决定（太便宜的单位不值得睡传奇）。
	if not skip_chain and sim._wrist_eligible(board_u) \
			and not bool(board_u.get("wrist_declined", false)):
		if sim._wrist_should_ask(int(board_u["side"])):
			sim._queue_wrist_choice(board_u)
			return
		if sim._wrist_worth_it(board_u) and sim._legend_wrist_replace(board_u, used):
			return
	# 鲜血祭坛：在战斗中被摧毁的单位，控制者可支付 [A][A][A] 改为移除伤害、
	# 休眠并召回基地。付费自动；多替换冲突时由替换链提供顺序选择。
	if not skip_chain and sim._altar_replace(board_u, used):
		return
	# 索拉卡：此处另一名战力更低的友方单位将被摧毁 → 改为移除伤害、横置并召回基地
	if not skip_chain and sim._soraka_redirect(board_u, used):
		return
	# 黑色玫瑰圣所：每名玩家每回合首次有非指示物单位在此处被摧毁 → 打 1[S] 随从。
	var kb: Variant = sim.bf_of(int(board_u.get("col", -1)), int(board_u.get("row", -1)))
	if kb >= 0 and not bool(board_u.get("is_token", false)) \
			and (sim.bf_id(kb) == "rad-159-167" or sim.bf_id(kb) == "rad-159p-167") \
			and sim._bf_first(int(board_u.get("side", 0)), kb, "blackrose"):
		sim._spawn_token(int(board_u["side"]), 1, "随从")
		sim.log_line("  「黑色玫瑰圣所」：此处首次摧毁单位 → 打出 1[S]「随从」", "good")
	sim.units.remove_at(at)
	sim.cue_fired.emit("unit_destroyed", {"side": int(board_u["side"])})
	var cid = String(board_u["cid"])
	sim._rad_hook("on_friendly_destroyed", int(board_u["side"]), {"cid": cid})
	if bool(board_u.get("stunned", false)):
		sim._rad_hook("on_stunned_enemy_destroyed_here", 1 - int(board_u["side"]), {"cid": cid})
	# 烈阳圣坛（装备）：你摧毁一名被眩晕的敌方单位 → 可横置此牌，抽 N 张。
	var dead_side = int(board_u["side"])
	if bool(board_u.get("stunned", false)):
		for g_sk in (sim.gear[1 - dead_side] as Array):
			var skd: Variant = int(sim.gear_eff_of(g_sk).get("on_stun_kill_draw", 0))
			if skd <= 0 or bool(g_sk.get("exhausted", false)):
				continue
			g_sk["exhausted"] = true
			sim.draw_cards(1 - dead_side, skd)
			sim.log_line("  「%s」：摧毁被眩晕的敌方单位 → 横置并抽 %d 张" % [
				sim.card_name(String((g_sk as Dictionary)["cid"])), skd], "good")
	# 先锋之盔（装备）：拥有 [增益] 的友方单位被摧毁 → 给予另一名友方单位 [增益]。
	if int(board_u.get("gain", 0)) > 0:
		for g_gg in (sim.gear[dead_side] as Array):
			if not bool(sim.gear_eff_of(g_gg).get("on_gain_unit_destroyed_grant_gain", false)):
				continue
			var gg_to: Dictionary = {}
			for gg_u in sim.units:
				if int(gg_u["side"]) != dead_side or int(gg_u["uid"]) == uid:
					continue
				if gg_to.is_empty() or sim._eff_might(gg_u) < sim._eff_might(gg_to):
					gg_to = gg_u
			if gg_to.is_empty():
				sim.log_line("  「%s」：没有其他友方单位可获得 [增益]" % [
					sim.card_name(String((g_gg as Dictionary)["cid"]))], "sys")
				continue
			sim._grant_gain(gg_to)
			sim.log_line("  「%s」：拥有 [增益] 的友方单位被摧毁 → 给予「%s」[增益]" % [
				sim.card_name(String((g_gg as Dictionary)["cid"])),
				sim.card_name(String(gg_to["cid"]))], "good")
			break
	# 妮蔻离场 → 只撤掉「它自己那一侧」的临时传奇（官方 FAQ 2：按玩家）。
	if cid == "rad-167-167" and sim.extra_legend_effect_for(int(board_u["side"])) != "":
		var nk_side = int(board_u["side"])
		sim.log_line("  「妮蔻」离场 → %s 的传奇「%s」离开传奇区域" % [
			sim.side_name(nk_side), sim.extra_legend_name_for(nk_side)], "sys")
		sim._set_extra_legend(nk_side, "")
	var us = int(board_u["side"])
	# 汲魂痛击：被标记的单位本回合内被摧毁 → 施法者召出一枚休眠符文
	var cds_death = int(board_u.get("channel_death_side", -1))
	if cds_death >= 0:
		var got_cd: Variant = sim.channel_exhausted_rune(cds_death, 1)
		sim.log_line("  「汲魂痛击」：该单位本回合内被摧毁 → %s 召出 %d 枚休眠符文" % [
			sim.side_name(cds_death), got_cd], "good")
	# 致命华彩：被标记的单位本回合内被摧毁 → 施法者打出一枚休眠「金币」
	var coin_death = int(board_u.get("coin_death_side", -1))
	if coin_death >= 0 and int(board_u.get("coin_death_turn", -1)) == sim.turn:
		sim.deploy_coin(coin_death, false)
		sim.log_line("  「致命华彩」：该单位本回合内被摧毁 → %s 打出一枚休眠「金币」" % [
			sim.side_name(coin_death)], "good")
	var dead_bf: Variant = sim.bf_of(int(board_u["col"]), int(board_u["row"]))
	sim.log_line("  ✖ %s「%s」被摧毁%s" % [
		sim.side_name(us), sim.card_name(cid) if cid != "" else "随从",
		(" · 战场 %s" % sim.bf_label(dead_bf)) if dead_bf != -1 else ""], "bad")
	var p: Dictionary = sim.ps[us]
	# 指示物（cid 为空）与衍生物不进废牌堆；否则废牌堆会被空 id 污染。
	if cid != "" and not bool(board_u.get("is_token", false)):
		sim._trash_add(sim.unit_owner(board_u), cid)
	sim.units_destroyed_turn += 1
	sim.enemy_units_destroyed_turn[1 - us] = int(sim.enemy_units_destroyed_turn[1 - us]) + 1
	# 残响之魂：每回合首次你的友方单位被摧毁 → 抽 1
	var first_fd: Variant = int(sim.rad_friendly_destroyed[us]) == 0
	sim.rad_friendly_destroyed[us] = int(sim.rad_friendly_destroyed[us]) + 1
	if first_fd:
		for fd_u in sim.units:
			if int(fd_u["side"]) != us:
				continue
			var fd_n: Variant = int(sim.eff_of(String(fd_u["cid"])).get("on_first_friendly_destroyed_draw", 0))
			if fd_n > 0:
				sim.draw_cards(us, fd_n)
				sim.log_line("  「%s」：本回合首次友方单位被摧毁 → 抽 %d 张" % [
					sim.card_name(String(fd_u["cid"])), fd_n], "good")
				break
	# UNL：开始阶段被摧毁的记录（倾颓宫殿 / 冷血追击者等按「开始阶段」判断）
	if sim.in_start_phase and us == sim.side:
		sim.start_phase_destroyed[us] = int(sim.start_phase_destroyed[us]) + 1
		if int(sim.start_phase_destroyed[us]) == 1 and not bool(sim.reverse_shard_fired[us]):
			sim.reverse_shard_fired[us] = true
			sim._on_start_first_destroy(us, uid)
	# UNL 凶残颚鱼 / 幽魂半人马：另一名友方单位被摧毁时 → 获得经验 / 本回合 [S]+N
	for ou in sim.units:
		if int(ou["side"]) != us or int(ou["uid"]) == uid:
			continue
		var ox: Variant = int(sim.eff_of(String(ou["cid"])).get("on_other_friendly_destroyed_gain_xp", 0))
		if ox > 0:
			sim.gain_xp(us, ox)
			sim.log_line("  「%s」：另一名友方单位被摧毁 → 获得 %d 经验" % [
				sim.card_name(String(ou["cid"])), ox], "good")
		var ob: Variant = int(sim.eff_of(String(ou["cid"])).get("on_other_friendly_destroyed_buff_s", 0))
		if ob > 0:
			ou["buff_s"] = int(ou.get("buff_s", 0)) + ob
			sim.log_line("  「%s」：另一名友方单位被摧毁 → 本回合 [S]+%d（现 %d）" % [
				sim.card_name(String(ou["cid"])), ob, sim._eff_might(ou)], "good")
	# 内瑟斯：此处有一名敌方单位被摧毁 → 每回合一次召出一枚休眠符文
	if dead_bf >= 0:
		for cu in sim.units:
			var cn: Variant = int(sim.eff_of(String(cu["cid"])).get("on_enemy_destroyed_here_channel", 0))
			if cn > 0 and int(cu["side"]) == 1 - us and not bool(cu.get("ns_done", false)) \
					and sim.bf_of(int(cu["col"]), int(cu["row"])) == dead_bf:
				cu["ns_done"] = true
				var got_r: Variant = sim.channel_exhausted_rune(int(cu["side"]), cn)
				sim.log_line("  「%s」：此处敌方单位被摧毁 → 召出 %d 枚休眠符文" % [
					sim.card_name(String(cu["cid"])), got_r], "good")
	# 传奇补充表：单位被摧毁事件（战争女神 / 腕豪等）
	sim.legend_trigger("friendly_unit_destroyed", us, {"cid": cid, "bf": dead_bf})
	sim.legend_trigger("enemy_unit_destroyed", 1 - us, {"cid": cid, "bf": dead_bf})
	# UNL 派克：每回合限一次，若位于战场上，敌方单位被摧毁 → 打出一个休眠「金币」
	for pk in sim.units:
		if int(pk["side"]) == us or sim.bf_of(int(pk["col"]), int(pk["row"])) < 0:
			continue
		if not bool(sim.eff_of(String(pk["cid"])).get("on_enemy_destroyed_gold_once", false)):
			continue
		# 「如果我位于战场上」：与敌方同时被摧毁时（战斗伤害已致死）不再触发。
		# 战报 2026-11-25：派克与敌方同归于尽，仍打出了金币，应按同时死亡处理。
		if int(pk.get("damage", 0)) >= sim._eff_might(pk):
			sim.log_line("  「%s」：与敌方同时被摧毁 → 不打出「金币」" % [
				sim.card_name(String(pk["cid"]))], "sys")
			continue
		if int(pk.get("gold_turn", -1)) == sim.turn:
			break
		pk["gold_turn"] = sim.turn
		sim.deploy_coin(int(pk["side"]), false)
		sim.log_line("  「%s」：一名敌方单位被摧毁 → 打出一个休眠「金币」" % [
			sim.card_name(String(pk["cid"]))], "good")
		break
	# 追忆祭坛：一名友方单位被摧毁 → 可横置此装备，抽 1 张，然后将一张手牌放到牌库顶
	for g_m in (sim.gear[us] as Array):
		var gm = g_m as Dictionary
		if bool(gm.get("exhausted", false)) \
				or not bool(sim.gear_eff_of(gm).get("on_friendly_destroyed_draw_cycle", false)):
			continue
		gm["exhausted"] = true
		sim.draw_cards(us, 1)
		var hand_m: Array = sim.ps[us]["hand"]
		if hand_m.is_empty():
			sim.log_line("  「%s」：抽 1 张（手牌为空，无牌可放回牌库）" % [
				sim.card_name(String(gm["cid"]))], "good")
		else:
			var mv_c = String(hand_m.pop_back())
			(sim.ps[us]["deck"] as Array).insert(0, mv_c)
			sim.log_line("  「%s」：抽 1 张，并将手牌「%s」放到牌库底" % [
				sim.card_name(String(gm["cid"])), sim.card_name(mv_c)], "good")
		break
	# 阿克尚：来源单位离场 → 归还被夺取的敌方装备
	sim._revert_stolen_gear(uid)
	# 宿主单位离场 → 其上的装备回到装备区
	sim.detach_gear_of(uid)
	# SFD 德莱文（英雄槽）：当我在战斗中被摧毁时，选择一名对手，让其获得 1 分
	var hero_us: Dictionary = sim.hero_for_side(us)
	if sim._combat_active and not hero_us.is_empty() and cid == String(hero_us.get("id", "")) \
			and bool(sim.eff_of(cid).get("hero_death_combat_opp_score", false)):
		sim._grant_bonus_score(1 - us, "德莱文·战斗中被摧毁")
	# [绝念] 等死亡触发（383.3）：交互模式下作为触发式技能入链；
	# 同一事件同时被摧毁的多个 [绝念] 先收集，事件结束后再按 383.3.d 一起入链。
	var dk_start_snap: Variant = sim.in_start_phase and us == sim.side
	# 没有 [绝念]/死亡触发的单位不必入链：以前每次单位阵亡都会生成一个空的
	# deathknell 链项 + 响应窗（战报里「没有绝念的龙死了也上链」就是这么来的）。
	if sim._use_trigger_chain() and sim._has_death_trigger(cid):
		var dk_item = {
			"owner": us, "cid": cid, "kind": "deathknell",
			"payload": {"uid": uid, "cid": cid,
				"unit": board_u.duplicate(true), "bf": dead_bf,
				"start_phase": dk_start_snap},
		}
		# [绝念] 需要选单位目标（如伤害）→ 上链前先选对象；[法盾] 当场决定，不交则技能取消。
		# 同批次多人同时死亡时按批次整体入链，不逐项打断（保持 383.3.d 排序）。
		var dk_ops: Array = (sim.eff_of(cid).get("deathknell", {}) as Dictionary).get("ops", [])
		var dk_spec: Variant = sim._prechain_spec_for_ops(dk_ops, cid)
		if not dk_spec.is_empty() and sim._death_batch_depth <= 0 \
				and sim.pending_death_triggers.is_empty():
			var dpt: Dictionary = (dk_spec["pt"] as Dictionary).duplicate(true)
			dpt["side"] = us
			dpt["kind"] = String(dk_spec["kind"])
			dpt["src_uid"] = uid
			dpt["cid"] = cid
			dpt["prechain"] = true
			dpt["scope"] = "enemy"
			var dextra: Dictionary = (dk_spec["extra"] as Dictionary).duplicate(true)
			dextra["scope"] = "enemy"
			dpt["prechain_extra"] = dextra
			dpt["title"] = String(dk_spec["title"])
			if sim._prechain_has_candidate(us, uid, dpt):
				sim.pending_trigger_placement = [dk_item]
				sim.pending_target = dpt
				sim.log_line("%s 「%s」[绝念]：上链前先选择目标（[法盾] 当场决定）" % [
					sim.side_name(us), sim.card_name(cid)], "sys")
				return
		sim.pending_death_triggers.append(dk_item)
		if sim._death_batch_depth <= 0:
			sim._flush_death_triggers()
	else:
		sim._run_deathknell_effects(us, board_u, cid, dead_bf, dk_start_snap)


## 这张卡被摧毁时是否真的有需要上链的死亡触发（[绝念] 等）。
## 没有触发却仍入链时，战报会出现「没有绝念的单位死了也上链 + 对手响应窗」的噪音。


static func _has_death_trigger(sim: Variant, cid: String) -> bool:
	var e: Dictionary = sim.eff_of(cid)
	if not (e.get("deathknell", {}) as Dictionary).is_empty():
		return true
	for k in ["on_death_aoe4", "on_death_discard_draw", "deathknell_if_solo_draw",
			"deathknell_if_powerful_draw", "deathknell_if_not_solo_draw",
			"deathknell_draw_start_phase"]:
		if e.has(k):
			return true
	return false


## [绝念] 效果结算（同步路径与链项结算共用；u 为被摧毁时的快照）。


static func _run_deathknell_effects(sim: Variant, us: int, board_u: Dictionary, cid: String,
		dead_bf: int, dk_start_snap: bool) -> void:
	var eff_d: Dictionary = sim.eff_of(cid)
	# 卡尔萨斯：你的所有 [绝念] 效果额外触发一次。
	var dk_times = 1
	for au_dk in sim.units:
		if int(au_dk["side"]) == us \
				and bool(sim.eff_of(String(au_dk["cid"])).get("deathknell_double", false)):
			dk_times = 2
			break
	# 爆破增幅器（[部署] 装备）：此处所有友方的 [绝念] 额外触发一次。
	if dead_bf >= 0 and dead_bf < sim.deployed.size():
		for dk_g in (sim.deployed[dead_bf] as Array):
			if int((dk_g as Dictionary).get("side", -1)) == us \
					and bool(sim.eff_of(String((dk_g as Dictionary).get("cid", "")))
						.get("extra_deathknell_here", false)):
				dk_times += 1
				break
	# VEN 通用 [绝念]：被摧毁时触发（可带条件，如「在已强化状态下被摧毁」）
	var dk: Dictionary = eff_d.get("deathknell", {})
	if not dk.is_empty():
		# 条件：仅在已强化状态下被摧毁
		if bool(dk.get("require_empowered", false)) and int(board_u.get("empowered", 0)) <= 0:
			sim.log_line("  「%s」[绝念]：未处于 [已强化] 状态 → 不触发" % sim.card_name(cid), "sys")
		else:
			for _dk_t in range(dk_times):
				for op in (dk.get("ops", []) as Array):
					sim._run_death_op(us, board_u, op)
			if dk_times > 1:
				sim.log_line("  「%s」[绝念]：卡尔萨斯 → 额外触发一次" % sim.card_name(cid), "gold")
	if eff_d.get("on_death_aoe4", false):
		# 克格莫：[绝念]「对我所处战场上的所有单位各造成4点伤害」→ 含双方（自身已移除）
		var victims = []
		for o in sim.units:
			if sim.bf_of(int(o["col"]), int(o["row"])) == dead_bf:
				victims.append(o)
		for o in victims:
			o["damage"] = int(o["damage"]) + 4
			if sim._lethal_or_replacement(o):
				sim.kill_unit(o)
	if eff_d.has("on_death_discard_draw"):
		var dd: Dictionary = eff_d["on_death_discard_draw"]
		sim._auto_discard(us, int(dd.get("d", 0)))
		sim.draw_cards(us, int(dd.get("w", 0)))
	# 哀哀魄罗：[绝念] 此处没有其他友方单位 → 抽 N
	var dk_solo = int(eff_d.get("deathknell_if_solo_draw", 0))
	if dk_solo > 0:
		var solo_ok = true
		for so in sim.units:
			if int(so["side"]) == us and sim.bf_of(int(so["col"]), int(so["row"])) == dead_bf:
				solo_ok = false
				break
		if solo_ok:
			sim.draw_cards(us, dk_solo)
			sim.log_line("  「%s」[绝念]：此处没有其他友方 → 抽 %d 张" % [
				sim.card_name(cid), dk_solo], "good")
	# 无名英雄：[绝念] 若我为 [强力] 单位 → 抽 N
	var dk_pow = int(eff_d.get("deathknell_if_powerful_draw", 0))
	if dk_pow > 0:
		if sim._eff_might(board_u) >= 5:
			sim.draw_cards(us, dk_pow)
			sim.log_line("  「%s」[绝念]：战力 %d ≥ 5 → 抽 %d 张" % [
				sim.card_name(cid), sim._eff_might(board_u), dk_pow], "good")
		else:
			sim.log_line("  「%s」[绝念]：不是 [强力] 单位 → 不抽牌" % sim.card_name(cid), "sys")
	# UNL 忠忠魄罗：[绝念] 被摧毁时未处于落单状态 → 抽 N
	var dk_nsolo = int(eff_d.get("deathknell_if_not_solo_draw", 0))
	if dk_nsolo > 0:
		var nsolo = false
		for so2 in sim.units:
			if int(so2["side"]) == us and sim.bf_of(int(so2["col"]), int(so2["row"])) == dead_bf:
				nsolo = true
				break
		if nsolo:
			sim.draw_cards(us, dk_nsolo)
			sim.log_line("  「%s」[绝念]：未落单 → 抽 %d 张" % [sim.card_name(cid), dk_nsolo], "good")
		else:
			sim.log_line("  「%s」[绝念]：处于落单状态 → 不抽牌" % sim.card_name(cid), "sys")
	# UNL 乐芙兰：[绝念] 抽 1 张；若在开始阶段被摧毁则改为抽 2 张
	var dk_sp = int(eff_d.get("deathknell_draw_start_phase", 0))
	if dk_sp > 0:
		var dk_n = dk_sp + 1 if dk_start_snap else dk_sp
		sim.draw_cards(us, dk_n)
		sim.log_line("  「%s」[绝念]：抽 %d 张%s" % [sim.card_name(cid), dk_n,
			"（开始阶段）" if dk_n > dk_sp else ""], "good")


## [绝念] 死亡触发的 op 执行


static func _run_death_op(sim: Variant, s: int, u: Dictionary, op: Dictionary) -> void:
	var name = String(op.get("op", ""))
	var cid = String(u["cid"])
	if name.begins_with("rad_"):
		sim._apply_rad_op(s, cid, op, int(u["uid"]), false)
		return
	match name:
		"hand_unit_free_base":
			# 峡谷先锋 [绝念]：从你的手牌中打出一名单位到你的基地，无视其法力费用
			# （官方为强制触发：手牌中有单位即必须打出；多张时由控制者选）
			var hcards: Array = []
			for hc in (sim.ps[s]["hand"] as Array):
				if sim._is_unit_card(String(hc)):
					hcards.append(String(hc))
			if hcards.is_empty():
				sim.log_line("  「%s」[绝念]：手牌中没有单位 → 不触发" % sim.card_name(cid), "sys")
				return
			sim.pending_target = {"side": s, "kind": "dk_hand_unit", "src_uid": -1,
				"cid": cid, "options": hcards,
				"title": "峡谷先锋 [绝念] · 从手牌打出一名单位",
				"hint": "官方原文：从你的手牌中打出一名单位到你的基地，无视其法力费用。"}
			sim.log_line("  「%s」[绝念]：从手牌打出一名单位到基地（无视费用）" % [
				sim.card_name(cid)], "good")
		"draw":
			sim.draw_cards(s, int(op.get("n", 0)))
			sim.log_line("  「%s」[绝念]：抽 %d 张牌" % [sim.card_name(cid), int(op.get("n", 0))], "good")
		"damage":
			# 破败大鲨炮 [绝念]：对一名敌方单位造成 N 点伤害
			var dkn_dmg = int(op.get("n", 0))
			if sim._prechain_target >= 0 and sim._prechain_kind == "spell_damage" and not sim._prechain_consumed:
				sim._prechain_consumed = true
				var pre_t: Variant = sim.unit_by_id(sim._prechain_target)
				if not pre_t.is_empty():
					sim._rad_hit(pre_t, dkn_dmg, cid)
			else:
				var dkn_v: Dictionary = {}
				for dkn_u in sim.units:
					if int(dkn_u["side"]) == s:
						continue
					if dkn_v.is_empty() or sim._eff_might(dkn_u) > sim._eff_might(dkn_v):
						dkn_v = dkn_u
				if dkn_v.is_empty():
					sim.log_line("  「%s」[绝念]：没有敌方单位 → %d 点伤害落空" % [
						sim.card_name(cid), dkn_dmg], "sys")
				elif sim.shield_gate(s, dkn_v):
					sim._rad_hit(dkn_v, dkn_dmg, cid)
		"spawn_token":
			# 打出 N 名 1[S] 的随从到基地（诺克萨斯使节 [绝念][>]）
			var n = int(op.get("n", 1))
			var might = int(op.get("might", 1))
			var dkn_name = String(op.get("token_name", "随从"))
			var dkn_kw: Dictionary = op.get("kw", {})
			for i in range(n):
				sim._spawn_token(s, might, dkn_name, dkn_kw)
				if op.has("active") and not (sim.units as Array).is_empty():
					var dkn_tok: Dictionary = sim.units[sim.units.size() - 1]
					dkn_tok["exhausted"] = not bool(op.get("active", false))
			sim.log_line("  「%s」[绝念]：打出 %d 名 %d[S] 随从到基地" % [
				sim.card_name(cid), n, might], "good")
		"predict":
			# 戏精远见家 [绝念]：洞察 N
			sim.predict(s, int(op.get("n", 1)), cid)
			sim.log_line("  「%s」[绝念]：洞察 %d" % [sim.card_name(cid), int(op.get("n", 1))], "good")
			if sim._ai_side_of(s) and not sim.pending_peek.is_empty():
				sim._auto_resolve_pending()
		"reveal_hand_gain_xp":
			# UNL 迅捷蟹 [绝念]：让一名对手展示手牌，本回合可查看其正面朝下的卡牌，获得 N 经验
			var rv_foe = 1 - s
			var rh: Array = sim.ps[rv_foe]["hand"]
			sim.mark_hand_revealed(s, rv_foe)
			if rh.is_empty():
				sim.log_line("  「%s」[绝念]：%s 手牌为空 → 无需展示" % [
					sim.card_name(cid), sim.side_name(rv_foe)], "sys")
			else:
				var rh_names: Array = []
				for hc in rh:
					rh_names.append(sim.card_name(String(hc)))
				sim.log_line("  「%s」[绝念]：%s 展示手牌（%s）；本回合可查看其正面朝下的卡牌" % [
					sim.card_name(cid), sim.side_name(rv_foe), ", ".join(rh_names)], "good")
				# 展示给技能控制者（viewer）看：UI 弹一张「对手手牌」呈现窗。
				if sim.ui_reactions:
					sim.fx_push("hand_reveal", {"viewer": s, "side": rv_foe,
						"cards": rh.duplicate(), "src": sim.card_name(cid)})
			# 本回合内可查看该对手的 [待命]（正面朝下）卡牌
			sim.view_foe_facedown_turn[s] = sim.turn
			sim.gain_xp(s, int(op.get("n", 1)))
		"channel_rune":
			# 召出休眠符文（枯爪巴凯 [绝念][>]）
			sim.channel_runes(s, int(op.get("n", 1)))
			sim.log_line("  「%s」[绝念]：召出 %d 枚休眠符文" % [sim.card_name(cid), int(op.get("n", 1))], "good")
		"spawn_coin":
			# SFD 诚实掮客 [绝念]：打出一个休眠「金币」
			var dcn = int(op.get("n", 1))
			for _dci in range(dcn):
				sim.deploy_coin(s, bool(op.get("active", false)))
			sim.log_line("  「%s」[绝念]：打出 %d 个「金币」" % [sim.card_name(cid), dcn], "good")
		"play_trash_unit_cheap":
			# 戈拉斯克调酒师：从废牌堆无视费用打出一名（法力 ≤N 且符能 ≤P）单位
			var ptc_e = int(op.get("max_energy", 3))
			var ptc_p = int(op.get("max_power", 1))
			var trash_arr: Array = sim.ps[s]["trash"]
			var pick_i = -1
			for i_pt in range(trash_arr.size() - 1, -1, -1):
				var tc: Dictionary = sim.cards.get(String(trash_arr[i_pt]), {})
				if tc.is_empty() or sim.primary_type(tc) != sim.CT_UNIT:
					continue
				if int(tc.get("energy", 0)) > ptc_e or int(tc.get("power", 0)) > ptc_p:
					continue
				pick_i = i_pt
				break
			if pick_i < 0:
				sim.log_line("  「%s」[绝念]：废牌堆没有符合条件的单位 → 不打出" % [
					sim.card_name(cid)], "sys")
			else:
				var ptc_cid = String(trash_arr[pick_i])
				trash_arr.remove_at(pick_i)
				var ptc_card: Dictionary = sim.cards[ptc_cid]
				var ptc_col: Variant = sim._first_deploy_col(s)
				var ptc_uid: Variant = sim.uid_seq
				sim.uid_seq += 1
				sim.units.append({
					"uid": ptc_uid, "cid": ptc_cid, "side": s, "col": ptc_col,
					"row": sim.DEPLOY[s], "exhausted": true,
					"damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
					"card": ptc_card, "empowered": 0
				})
				# 真实卡不是指示物：吃雷克塞光环的 [急速] 可选费用，但不吃「指示物活跃」。
				sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
				sim.log_line("  「%s」[绝念]：从废牌堆无视费用打出「%s」" % [
					sim.card_name(cid), sim.card_name(ptc_cid)], "good")
				sim.apply_on_play(s, ptc_card, ptc_uid)
		"anvil_banish":
			sim.anvil_banish_top(s, cid)
		"banish_top_play":
			# 钟塔守护者 [绝念][>]：放逐己方牌库顶一张（强制），「可以」无视法力费用打出（可选）。
			# 完整选择性：浮层给出「免费打出 / 仅放逐」两个真实按钮。
			var dk_deck: Array = sim.ps[s]["deck"]
			if dk_deck.is_empty():
				sim.log_line("  「%s」[绝念]：主牌堆为空 → 无可放逐卡牌" % sim.card_name(cid), "sys")
			else:
				var top_cid = String(dk_deck.pop_back())
				(sim.banished[s] as Array).append(top_cid)
				sim.log_line("  「%s」[绝念]：放逐牌库顶「%s」" % [sim.card_name(cid), sim.card_name(top_cid)], "sys")
				sim.pending_target = {"side": s, "kind": "pick_revealed_play",
					"cid": cid, "options": [top_cid, "__skip__"], "revealed": top_cid}
				sim.log_line("  → 可选择无视费用打出「%s」，或仅放逐" % sim.card_name(top_cid), "sys")
		_:
			sim.log_line("  「%s」[绝念] 效果「%s」未实现 → 跳过" % [sim.card_name(cid), name], "sys")


## 莉莉娅：当你打出一名指示物单位时，让我本回合 [S]+N。
