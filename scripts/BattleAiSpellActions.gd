extends RefCounted
## BattleAiSpellActions（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _ai_spell_action(sim: Variant, s: int, hi: int) -> Dictionary:
	var hs: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hs.size():
		return {}
	var scid = String(hs[hi])
	# [反应] 反制牌只在反制窗口中使用，AI 不主动施放。
	if sim.COUNTER_SPELLS.has(scid):
		return {}
	if not sim.is_spell(scid) or not sim.can_play_for(s, scid):
		return {}
	var sp: Dictionary = sim.spell_of(scid)
	if sp.is_empty():
		return {}
	var need_target = false
	var skip_spell = false
	var best_uid = -1
	var best_v = -1.0
	for op in (sp.get("ops", []) as Array):
		var on = String(op.get("op", ""))
		var bf_only = bool(op.get("bf_only", false))
		var mm = int(op.get("max_might", 0))
		if on == "assault":
			skip_spell = true
		elif on == "damage":
			need_target = true
			for u in sim._spell_targets(s, bf_only, mm, "enemy"):
				# 致死判定要把目标已有的伤害标记算进去（风箱 1 伤补刀 1[S] 单位）
				var um: Variant = float(sim._eff_might(u))
				if int(op.get("n", 0)) + int(u.get("damage", 0)) < int(um):
					continue
				# v2：都能杀时优先杀「留场收益最高」的单位（引擎 > 白板大块头）。
				var dv: Variant = um if sim._heur_v(s) < 2 else sim._damage_kill_value(u)
				if dv > best_v:
					best_v = dv
					best_uid = int(u["uid"])
			# v2：没有直接致死目标时，允许「打残守军 → 本回合进攻拿下」。
			if best_uid < 0 and sim._heur_v(s) >= 2:
				var en_uid: Variant = sim._ai_damage_enabler(s, int(op.get("n", 0)),
					sim._spell_targets(s, bf_only, mm, "enemy"))
				if en_uid >= 0:
					best_uid = en_uid
					best_v = 1.0
		elif on == "bounce" or on == "move_base" or on == "steal":
			need_target = true
			# 「让一名友方单位返回手牌」（择日再战）不能按敌方目标估值：
			# 选最弱的友方回手，代价最小；其他弹回仍选最强敌方。
			var bscope_ai = String(op.get("scope", "any"))
			var bwho = "own" if bscope_ai == "own" else "enemy"
			for u in sim._spell_targets(s, bf_only, mm, bwho):
				var um: Variant = float(sim._eff_might(u))
				if best_uid < 0 or (bwho == "own" and um < best_v) \
						or (bwho != "own" and um > best_v):
					best_v = um
					best_uid = int(u["uid"])
		elif on == "fleeting":
			# 逝水如镜：给敌方战场单位 [瞬息]（下个开始阶段摧毁）。
			# 已经带 [瞬息] 的单位再贴一次是空放 → 跳过。
			need_target = true
			for u in sim._spell_targets(s, true, mm, "enemy"):
				if bool(u.get("fleeting", false)):
					continue
				var um: Variant = float(sim._eff_might(u))
				if um > best_v:
					best_v = um
					best_uid = int(u["uid"])
		# ---------- VEN 新 op 的 AI 目标选择 ----------
		elif on == "debuff_s" or on == "stun_s":
			# 只选「减益能改变战斗结果」的目标：本来会死/不会死都不空放。
			# 2026-11-21 战报：3 战力进攻 vs 2 战力守军仍交烟幕弹。
			var db_n = int(op.get("n", 0))
			var db_found = false
			for u in sim._spell_targets(s, bf_only, 0, "enemy"):
				var db_val: Variant = sim._debuff_fight_value(s, u, db_n, on == "stun_s")
				if db_val <= 0.0:
					continue
				db_found = true
				if db_val > best_v:
					best_v = db_val
					best_uid = int(u["uid"])
			if db_found:
				need_target = true
			else:
				skip_spell = true
		elif on == "destroy_unit":
			need_target = true
			for u in sim._spell_targets(s, true, mm, "enemy"):
				var um: Variant = float(sim._eff_might(u))
				# v2：同样按「留场收益」选目标，而不是单纯战力。
				var dv: Variant = um if sim._heur_v(s) < 2 else sim._damage_kill_value(u)
				if dv > best_v:
					best_v = dv
					best_uid = int(u["uid"])
		elif on == "damage_marked":
			# 莫甘娜：造成等同于目标已标记伤害的伤害。只打敌方，且优先已受伤最多的敌方；
			# 没有带伤害标记的敌方就跳过——打自己/打 0 伤单位都是空放。
			need_target = true
			for u in sim._spell_targets(s, bf_only, 0, "enemy"):
				var marked = int(u.get("damage", 0))
				if marked <= 0:
					continue
				if float(marked) > best_v:
					best_v = float(marked)
					best_uid = int(u["uid"])
			if best_uid < 0:
				skip_spell = true
		elif on == "banish_unit":
			# 放逐只能选敌方；不按 any 选，避免把候选指到自己单位上。
			need_target = true
			for u in sim._spell_targets(s, bf_only, mm, "enemy"):
				var um: Variant = float(sim._eff_might(u))
				var dv: Variant = um if sim._heur_v(s) < 2 else sim._damage_kill_value(u)
				if dv > best_v:
					best_v = dv
					best_uid = int(u["uid"])
		elif on == "move_unit":
			# 魅惑妖术（scope=enemy）：只把「战场上的敌方单位」拉回基地才有收益；
			# 把敌方基地单位送进战场等于帮对手铺场，直接跳过。
			need_target = true
			var mv_who = String(op.get("scope", "any"))
			for u in sim._spell_targets(s, bf_only, mm, mv_who):
				var ub: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
				if mv_who == "enemy" and ub < 0:
					continue
				var um: Variant = float(sim._eff_might(u))
				if mv_who == "enemy" and int(sim.control[ub]) == 1 - s:
					um += 4.0  # 移走对手据守/控制点上的单位价值更高
				if um > best_v:
					best_v = um
					best_uid = int(u["uid"])
		elif on == "move_ready":
			# 驭风而行：彗 + 手里有单位可弃时，优先让彗再动一次叠 +3[S]
			# （多次移动可叠加；彗本身战力不够时靠这个滚起来）。
			var combo_u: Variant = sim._ai_comet_combo_pick(s)
			var combo_uid = int(combo_u.get("uid", -1)) if not combo_u.is_empty() else -1
			var other_uid = -1
			var other_m = -1.0
			for u in sim._spell_targets(s, false, 0, "own"):
				if int(u["uid"]) == combo_uid:
					continue
				if sim.effect_move_cells(int(u["uid"])).is_empty():
					continue
				var um: Variant = float(sim._eff_might(u))
				if um > other_m:
					other_m = um
					other_uid = int(u["uid"])
			if combo_uid >= 0 \
					and (other_uid < 0 or float(sim._eff_might(combo_u)) + 3.0 >= other_m):
				best_uid = combo_uid
				best_v = float(sim._eff_might(combo_u)) + 3.0
			elif other_uid >= 0:
				best_uid = other_uid
				best_v = other_m
			need_target = true   # 没有可再动的单位 → 按「无目标」跳过
		elif on == "ready_unit":
			# 让己方最强单位变活跃；只对「已横置且还能行动」的单位有收益
			for u in sim._spell_targets(s, false, 0, "own"):
				if not bool(u.get("exhausted", false)):
					continue
				if sim.reachable(int(u["uid"]), true).is_empty():
					continue
				var um: Variant = float(sim._eff_might(u))
				if um > best_v:
					best_v = um
					best_uid = int(u["uid"])
			need_target = true
		elif on == "buff_s":
			# 本回合 +S 只在「随后真的冲进一处有敌军的战场并赢下/扳平」时有收益。
			# 目标可以是基地或别的战场里的活跃单位：场上战力不够、交完法术正好
			# 打得过，正是该打的时候。用 _ai_buff_commit 模拟加 buff 后的走位，
			# 只有最优走位就是这次进攻才打——避免「贴给基地休眠单位 / 加完却去
			# 空场拿分」的浪费。战斗中的加 buff 另由 _ai_react_value 在法术对决
			# 窗口处理。
			var bn_plan = int(op.get("n", 0))
			var solo_plan = int(op.get("solo_extra", 0))
			need_target = true
			for u in sim._spell_targets(s, false, 0, "own"):
				# 决斗架势的「该处唯一友方」额外加成要计入模拟增益，
				# 否则 AI 会低估这张牌。
				var plan_gain = bn_plan
				if solo_plan > 0 and sim.units_at_loc(sim.loc_of(u), s).size() == 1:
					plan_gain += solo_plan
				var committed: Variant = sim._ai_buff_commit(s, u, plan_gain)
				if committed.is_empty():
					continue
				var cb: Variant = sim.bf_of(int(committed.get("c", -1)), int(committed.get("r", -1)))
				# 同一走位里，目标战场收益越高越优先（抢帝柳 / 剥夺对手据守）。
				var cv: Variant = 60.0 + sim._ai_bf_value(cb)
				if int(sim.control[cb]) == 1 - s:
					cv += sim._ai_bf_value(cb)
				if cv > best_v:
					best_v = cv
					best_uid = int(u["uid"])
		elif on == "assault":
			skip_spell = true
		# ---------- SFD 新 op 的 AI 目标选择 ----------
		elif on == "buff_s_per_enemy" or on == "buff_s_per_enemy_here":
			# 只有目标所在战场真有敌人时，+2/敌人 才有意义
			var found_spe = false
			for u in sim._spell_targets(s, true, 0, "own"):
				var bfu: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
				var en_n: Variant = sim.units_in_bf(1 - s, bfu).size()
				if en_n <= 0:
					continue
				found_spe = true
				var vv: Variant = float(sim._eff_might(u) + en_n * 10)
				if vv > best_v:
					best_v = vv
					best_uid = int(u["uid"])
			if not found_spe:
				skip_spell = true
		elif on == "buff_and_debuff":
			# 距破之舞：本回合 +N / -N。只有「某处战场正在劣势、且这 ±N 能把
			# 战力对比扳回来」时才有收益；否则 AI 会在回合末尾无脑爆费打这张反应牌。
			var bnd_n = int(op.get("n", 2))
			var bnd_ok = false
			for bnd_bf in range(3 if sim.pit_active else 2):
				var own_t = 0
				var foe_t = 0
				for u in sim.units_in_bf(s, bnd_bf):
					own_t += sim._eff_might(u)
				for u in sim.units_in_bf(1 - s, bnd_bf):
					foe_t += sim._eff_might(u)
				if foe_t <= 0 or own_t <= 0:
					continue
				if own_t <= foe_t and own_t + bnd_n * 2 >= foe_t:
					bnd_ok = true
					break
			if not bnd_ok:
				skip_spell = true
		elif on == "swap_might":
			# 换换乐：至少要有两名单位可供互换，否则无收益
			if sim.units.size() < 2:
				skip_spell = true
		elif on == "destroy_all_units" or on == "damage_all_units_bf":
			# 会连自己的单位一起清除的法术：原型 AI 不主动使用
			skip_spell = true
		elif on == "destroy_gear_draw2" or on == "return_gear_hand" \
				or on == "destroy_gear":
			# 只对敌方装备有收益；没有敌方装备就不打（别拆自己的）
			if (sim.gear[1 - s] as Array).is_empty():
				skip_spell = true
		elif on == "attach_or_detach_draw":
			# 需要至少一件装备和一名己方单位，否则白付费用
			if sim.gear_count(s) + sim.gear_count(1 - s) == 0 \
					or sim._spell_targets(s, false, 0, "own").is_empty():
				skip_spell = true
		elif on == "stun":
			var swho = String(op.get("who", "enemy"))
			if swho == "any":
				swho = "enemy"   # AI 不主动眩晕自己的单位
			need_target = true
			for u in sim._spell_targets(s, bool(op.get("bf_only", false)), 0, swho):
				var um: Variant = float(sim._eff_might(u))
				if um > best_v:
					best_v = um
					best_uid = int(u["uid"])
			# 本回合的 [眩晕] 只有在自己能打过去的战场才有收益（阻止守方战斗伤害）
			var stun_ok = false
			for sb in range(3 if sim.pit_active else 2):
				var have_atk = false
				for u in sim.units_in_bf(s, sb):
					if not bool(u.get("exhausted", false)):
						have_atk = true
						break
				if have_atk and not sim.units_in_bf(1 - s, sb).is_empty():
					stun_ok = true
					break
			if not stun_ok:
				skip_spell = true
		elif on == "destroy":
			var dscope = String(op.get("scope", "enemy"))
			if dscope == "own":
				skip_spell = true
			else:
				if dscope == "any":
					dscope = "enemy"   # AI 不主动摧毁自己的单位
				need_target = true
				for u in sim._spell_targets(s, bool(op.get("bf_only", true)),
						int(op.get("max_might", 0)), dscope):
					var um: Variant = float(sim._eff_might(u))
					if um > best_v:
						best_v = um
						best_uid = int(u["uid"])
		elif on == "each_player_destroy_unit":
			# 清理门户（跳水）：双方各摧毁自己最弱的一名单位。
			# 对手有中娅沙漏时先不打——会白送一次替换，等星落把中娅打掉再跳。
			# 对手最弱单位仍是小怪（<4[S]）时也不打：先让星落清掉，跳水只换关键单位。
			if sim._has_zhonya(1 - s) or sim._each_player_destroy_gain(s) < 2.0 \
					or sim._weakest_enemy_might(s) < 4:
				skip_spell = true
		elif on == "double_might":
			# 本回合战力翻倍：与 buff_s 同一套「模拟后确实打得进去」判定。
			need_target = true
			for u in sim._spell_targets(s, false, 0, "own"):
				var committed_dm: Variant = sim._ai_buff_commit(s, u, sim._eff_might(u))
				if committed_dm.is_empty():
					continue
				var cdb: Variant = sim.bf_of(int(committed_dm.get("c", -1)),
					int(committed_dm.get("r", -1)))
				var cdv: Variant = 60.0 + sim._ai_bf_value(cdb)
				if int(sim.control[cdb]) == 1 - s:
					cdv += sim._ai_bf_value(cdb)
				if cdv > best_v:
					best_v = cdv
					best_uid = int(u["uid"])
		elif on == "buff_ally_all" or on == "buff_s_group":
			if sim._spell_targets(s, false, 0, "own").is_empty():
				skip_spell = true
		elif on == "ready_all_units" or on == "ready_many":
			# 没有横置的友方单位 → 唤醒类法术无收益
			var any_ex = false
			for u in sim.units:
				if int(u["side"]) == s and bool(u.get("exhausted", false)):
					any_ex = true
					break
			if not any_ex:
				skip_spell = true
		elif on == "barrage":
			# 弹幕时间：可支付任意 [A] → 判断当前符能是否足以击杀至少一名敌方。
			var br_t: Array = sim._spell_targets(s, true, 0, "enemy")
			if br_t.is_empty():
				skip_spell = true
			elif sim._heur_v(s) >= 2:
				# 旧口径下弹幕按 1 点 AoE 估值：至少要能补刀/击杀一个目标才施放；
				# 具体支付 X 在施放时由操作者决定，不在规划期假设会为一个大单位全额付费。
				var br_kill = false
				for br_u in br_t:
					if 1 + int((br_u as Dictionary).get("damage", 0)) >= sim._eff_might(br_u):
						br_kill = true
						break
				if not br_kill:
					skip_spell = true
		elif on == "damage_all_enemies_bf" or on == "damage_all_enemies_combat":
			var ae_t: Array = sim._spell_targets(s, true, 0, "enemy")
			if ae_t.is_empty():
				skip_spell = true
			elif sim._heur_v(s) >= 2:
				# v2：AoE 至少要杀掉一个（或补刀已受伤单位），否则等于白付费用。
				var ae_n = int(op.get("n", 0))
				var ae_kill = false
				for ae_u in ae_t:
					if ae_n + int((ae_u as Dictionary).get("damage", 0)) >= sim._eff_might(ae_u):
						ae_kill = true
						break
				if not ae_kill:
					skip_spell = true
		elif on == "pick_chain":
			# 虚空来袭：链内落点由 _ai_chain_move_loc 估值；这里只决定「值不值得
			# 施放」——友方单位能到空且不受控战场拿分，或到能赢的战场继续击杀。
			var ch_then = String(op.get("then", ""))
			if ch_then == "void_rush":
				if sim._ai_void_rush_value(s) <= 0.0:
					skip_spell = true
			elif ch_then == "moon_fall":
				# 月之降临：选一处我方有单位的战场，该处敌方各 -2。
				# 只有能削减到「改变战斗结果」时才交（2026-12-03 战报 T5：
				# 彗 8 打 15，月之降临后 8 打 7，直接清场）。
				if sim._ai_moon_fall_value(s) <= 0.0:
					skip_spell = true
			else:
				skip_spell = true
		elif on == "peek_pick" or on == "mass_active_entry" \
				or on == "draw" or on == "add" or on == "predict" \
				or on == "burn" or on == "bounce_group" \
				or on == "return_hand" or on == "flow" \
				or on == "opponent_top_play" \
				or on == "spawn_token" or on == "spawn_coin" \
				or on == "channel_rune" or on == "channel_or_draw" \
				or on == "draw_if_not_ambush" or on == "discard_draw":
			# 无需目标且不吃亏的效果：直接可打
			pass
		else:
			# 未识别的 op：宁可这回合不打，也不要把法力倒在可能自伤/空放的效果上
			# （旧行为是无条件施放，AI 会爆费乱打「距破之舞」这类牌）。
			skip_spell = true
	# 手牌压力 / 费用溢出：训练有素、敲诈这类 1–2 费「抽牌 + 加/减战力」
	# 即使不改变战斗结果，也值得把死费用换成防守战力 + 手牌循环。
	if skip_spell and sim._ai_spell_pressure(s, scid):
		skip_spell = false
		if need_target and best_uid < 0:
			best_uid = sim._ai_pressure_target(s, scid)
	# 手牌压力也不允许空放「需要目标却没有目标」的法术。
	if skip_spell:
		return {}
	if need_target and best_uid < 0:
		return {}
	# 卡组专用 AI：某些法术的利弊要看局面（例：清理门户/跳水 几乎总是自伤）。
	if sim.DeckAI.enabled_for(sim, s) and not sim.DeckAI.spell_allowed(sim, s, scid):
		return {}
	return {"type": "spell", "hi": hi, "uid": best_uid}




static func _ai_comet_combo_pick(sim: Variant, s: int) -> Dictionary:
	var hand: Array = sim.ps[s]["hand"]
	var has_unit = false
	for cid_v in hand:
		if sim._is_unit_card(String(cid_v)):
			has_unit = true
			break
	if not has_unit:
		return {}
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if String(u.get("cid", "")) != "unl-080-219":
			continue
		if sim.effect_move_cells(int(u["uid"])).is_empty():
			continue
		return u
	return {}




static func _ai_comet_swap_pick(sim: Variant, s: int, src_uid: int) -> Dictionary:
	if sim.DeckAI.profile_for(sim, s) != "diana":
		return {}
	var src: Variant = sim.unit_by_id(src_uid)
	if src.is_empty() or sim.loc_bf(sim.loc_of(src)) < 0:
		return {}
	var hand: Array = sim.ps[s]["hand"]
	var has_unit = false
	for cid_v in hand:
		if sim._is_unit_card(String(cid_v)):
			has_unit = true
			break
	if not has_unit:
		return {}
	var src_loc: Variant = sim.loc_of(src)
	for u in sim.units:
		if int(u["side"]) != s or int(u["uid"]) == src_uid:
			continue
		if String(u.get("cid", "")) != "unl-080-219":
			continue
		if sim.loc_of(u) == src_loc or sim.unit_move_locked(u):
			continue
		return u
	return {}


