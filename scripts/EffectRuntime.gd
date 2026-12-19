extends RefCounted
## 效果运行时共享层（从 BattleSim 拆分）。
## 只含无状态的静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。
const EFFECT_CHOICE := preload("res://scripts/EffectChoice.gd")
const EFFECT_ON_PLAY := preload("res://scripts/EffectOnPlay.gd")
## 执行一条 RAD op（radial 卡表）。调用方可显式传入 from_spell。
static func apply_rad_op(sim: Variant, s: int, cid: String, op: Dictionary, uid: int, from_spell: bool) -> void:
	var nm := String(op.get("op", ""))
	# 通用「亮出才结算」：优先读亮出时钉进 op 的 _showoff，回落到全局 last_showoff。
	# 战前仪式的符文激活、辉映同心的额外两名随从都走这条。
	if bool(op.get("if_showoff", false)):
		var so_gate: Dictionary = op.get("_showoff", {}) as Dictionary
		if so_gate.is_empty():
			so_gate = sim.last_showoff
		if so_gate.is_empty():
			return
	var chosen_u := -1
	if op.has("chosen_uid"):
		chosen_u = int(op["chosen_uid"])
	match nm:
		# ---------- 直接结算 ----------
		"rad_draw":
			sim.EFFECT_OPS.draw(sim, s, cid, op, 1)
		"rad_discard_draw":
			# 好东西（rad-106-167）：当你打出此牌时，弃置一张手牌，然后抽三张。
			# 手牌为空时弃牌无事可做，「然后」抽牌照常结算。
			var dd_d := int(op.get("d", 1))
			var dd_w := int(op.get("w", 3))
			if (sim.ps[s]["hand"] as Array).is_empty():
				sim.draw_cards(s, dd_w)
				sim.log_line("%s「%s」：手牌为空 → 直接抽 %d 张" % [
					sim.side_name(s), sim.card_name(cid), dd_w], "good")
			else:
				sim._queue_discard(s, cid, dd_d, dd_w)
		"rad_channel_rune":
			sim.EFFECT_OPS.channel_rune(sim, s, cid, op, true)
		"rad_ready_runes":
			sim.EFFECT_OPS.ready_runes(sim, s, cid, op)
		"rad_recycle_all_runes":
			var rf2: Array = sim.ps[s]["rune_field"]
			while not rf2.is_empty():
				var rx: Dictionary = rf2.pop_back() as Dictionary
				rx["exhausted"] = false
				(sim.ps[s]["rune_deck"] as Array).append(rx)
			sim.sync_rune_counters(s)
			sim.log_line("  「%s」：回收场上全部符文" % sim.card_name(cid), "sys")
		"rad_draw_channel":
			sim.draw_cards(s, 1)
			sim.channel_runes(s, 1)
		"rad_ban_opponent_spell":
			sim.spell_ban[1 - s] = true
			sim.log_line("  「%s」：对手本回合无法打出法术" % sim.card_name(cid), "good")
		"rad_burn":
			var bn := int(op.get("n", 2))
			for bi in range(bn):
				var dk: Array = sim.ps[s]["deck"]
				if dk.is_empty():
					break
				(sim.ps[s]["trash"] as Array).append(String(dk.pop_back()))
			sim.log_line("  「%s」[燃烧%d]：牌库顶 %d 张进入废牌堆" % [
				sim.card_name(cid), bn, bn], "bad")
		"rad_predict":
			sim.EFFECT_OPS.predict(sim, s, cid, op)
		"dock_replay":
			sim._dock_replay(s, uid)
		"rad_spawn_token":
			sim.EFFECT_OPS.spawn_token(sim, s, cid, op)
		"rad_spawn_coin_if_control":
			var gself = sim.gear_by_uid(uid)
			var gbf := int(gself.get("bf", -1))
			if gbf >= 0 and sim.control[gbf] == s:
				sim.deploy_coin(s, false)
				sim.log_line("  「%s」：控制战场 → 打出一个休眠「金币」" % sim.card_name(cid), "good")
		"rad_gain_power":
			sim.add_resource(s, 0, int(op.get("n", 1)), "")
			sim.log_line("  「%s」：[获得][A] ×%d" % [sim.card_name(cid), int(op.get("n", 1))], "good")
		"rad_ready_self":
			var rs = sim._rad_self(uid)
			if not rs.is_empty():
				rs["exhausted"] = false
				sim.log_line("  「%s」：我变为活跃状态" % sim.card_name(cid), "good")
		"rad_buff_self":
			var bs = sim._rad_self(uid)
			if not bs.is_empty():
				bs["buff_s"] = int(bs.get("buff_s", 0)) + int(op.get("n", 1))
		"rad_persistent":
			var pl: Array = sim.rad_persistent[s]
			if not pl.has(cid):
				pl.append(cid)
			sim.log_line("  「%s」：持续效果生效（本局在场期间持续触发）" % sim.card_name(cid), "sys")
		"rad_next_unit_any_bf_gain":
			sim.rad_next_unit_any_bf[s] = true
			sim.log_line("  「%s」：你本回合打出的下一名单位可打到任意战场，并获得[增益]" % sim.card_name(cid), "gold")
		"rad_ready_legend":
			sim.legend_t_used[s] = false
			sim.log_line("  「%s」：一名友方传奇变为活跃状态" % sim.card_name(cid), "good")
		"rad_move_self_base":
			var ms = sim._rad_self(uid)
			if not ms.is_empty():
				sim.place_unit(ms, sim.LOC_BASE)
				sim.recompute_control()
				sim.log_line("  「%s」：[迅捷] 移动到基地" % sim.card_name(cid), "good")
		"rad_return_self_hand":
			var gs = sim.gear_by_uid(uid)
			if not gs.is_empty():
				sim._destroy_gear_by_uid(uid)
				(sim.ps[s]["hand"] as Array).append(String(gs["cid"]))
				sim.log_line("  「%s」：返回其所属手牌" % sim.card_name(cid), "good")
		"rad_exhaust_self_draw":
			var es = sim.gear_by_uid(uid)
			if not es.is_empty() and not bool(es.get("exhausted", false)):
				es["exhausted"] = true
				sim.draw_cards(s, 1)
				sim.log_line("  「%s」：休眠自身 → 抽 1 张" % sim.card_name(cid), "good")
		"rad_set_base_might_to_cost":
			var sb = sim._rad_self(uid)
			var cost_v = int(sim.last_played_energy)
			if not sb.is_empty() and cost_v > 0:
				sb["eff_might"] = cost_v
				sim.log_line("  「%s」：基础战力本回合变为 %d（所打出卡牌的法力费用）" % [
					sim.card_name(cid), cost_v], "good")
		"rad_reveal_top_strong":
			var dk3: Array = sim.ps[s]["deck"]
			if not dk3.is_empty():
				var tc := String(dk3.pop_back())
				var td: Dictionary = sim.cards.get(tc, {})
				var strong = sim.primary_type(td) == sim.CT_UNIT and int(td.get("might", 0)) >= 5
				if strong:
					(sim.ps[s]["hand"] as Array).append(tc)
					sim._mark_drawn(s, tc)
					sim.log_line("  「%s」：展示「%s」为[强力]单位 → 抽取" % [sim.card_name(cid), sim.card_name(tc)], "good")
				else:
					dk3.insert(0, tc)
					sim.log_line("  「%s」：展示「%s」非[强力] → 回收" % [sim.card_name(cid), sim.card_name(tc)], "sys")
		"rad_zero_point":
			var zh: Array = sim.ps[s]["hand"]
			for zc in zh.duplicate():
				(sim.ps[s]["trash"] as Array).append(String(zc))
			zh.clear()
			var zpl: Array = sim.rad_persistent[s]
			zpl.erase(cid)
			sim._grant_bonus_score(1 - s, "临界零点：对手获得 1 分")
			sim.log_line("  「%s」：弃掉手牌、摧毁自身，对手获得 1 分" % sim.card_name(cid), "bad")
		"rad_guess_top":
			var dk4: Array = sim.ps[s]["deck"]
			if dk4.is_empty():
				return
			var gtc := String(dk4.pop_back())
			var gtd: Dictionary = sim.cards.get(gtc, {})
			var guess = sim.primary_type(gtd)   # 对手猜测：原型取「类型与展示牌相同」为猜中
			sim.log_line("  「%s」：对手猜测「%s」→ 展示牌库顶「%s」（%s）" % [sim.card_name(cid),
				guess, sim.card_name(gtc), guess], "sys")
			# 猜中则回收、猜错则抽取；原型按猜中处理（信息对称）
			dk4.insert(0, gtc)
			sim.stat_runes_recycled += 1
		"rad_peek_pick", "rad_peek4_unit_gear", "rad_peek5_gear":
			var pk_n := 2
			if nm == "rad_peek4_unit_gear":
				pk_n = 4
			elif nm == "rad_peek5_gear":
				pk_n = 5
			var dk5: Array = sim.ps[s]["deck"]
			var seen: Array = []
			for pi in range(mini(pk_n, dk5.size())):
				seen.append(String(dk5.pop_back()))
			var legal: Array = []
			for sc in seen:
				var sd: Dictionary = sim.cards.get(String(sc), {})
				var pt = sim.primary_type(sd)
				var ok := true
				if nm == "rad_peek4_unit_gear":
					ok = (pt == sim.CT_UNIT or pt == sim.CT_GEAR) \
						and int(sd.get("energy", 99)) <= 3 and int(sd.get("power", 99)) <= 1
				elif nm == "rad_peek5_gear":
					ok = pt == sim.CT_GEAR
				if ok:
					legal.append(String(sc))
			if legal.is_empty():
				if sim._human_controls(s):
					# 真人「查看牌库顶 N 张」：即使一张都不符合条件，
					# 也要把看过的牌全部展示出来（灰显），等玩家自己确认回收。
					var pick_none := {"op": "rad_peek_take", "_cid": cid,
						"seen": seen, "_rule": nm, "_show_none": true}
					sim._rad_pick(s, cid, [], pick_none, uid, "card",
						"查看牌库顶 %d 张" % seen.size(),
						"没有符合条件的牌（灰色不可选）；点「放弃选择」把全部牌回收。")
				else:
					for sc2 in seen:
						dk5.insert(0, String(sc2))
					sim.log_line("  「%s」：没有符合条件的牌 → 全部回收" % sim.card_name(cid), "sys")
			else:
				var pick_op := {"op": "rad_peek_take", "_cid": cid, "seen": seen,
					"_rule": nm}
				# 崔法利队长：拿走的单位/装备要公开展示，并入链等对手让过；
				# 不能在挑选瞬间直接进手牌（对手看不到、也没有响应时点）。
				if nm == "rad_peek4_unit_gear":
					pick_op["_chain"] = true
				var hint_txt := "其余卡牌回收到牌库底。"
				if nm == "rad_peek4_unit_gear":
					hint_txt = "灰色牌不符合条件（需为单位或装备，法力 ≤3 且符能 ≤1），无法选择；其余卡牌回收到牌库底。"
				elif nm == "rad_peek5_gear":
					hint_txt = "灰色牌不是装备，无法选择；其余卡牌回收到牌库底。"
				sim._rad_pick(s, cid, legal, pick_op, uid, "card", "选择一张加入手牌",
					hint_txt)
		"rad_peek_take":
			var gotc := String(op.get("chosen_cid", ""))
			if gotc != "":
				(sim.ps[s]["hand"] as Array).append(gotc)
				sim._mark_drawn(s, gotc)
				sim.log_line("  「%s」：抽取「%s」" % [sim.card_name(cid), sim.card_name(gotc)], "good")
			# 只跳过多余的「一张」同名牌：顶上四张里可能有同名重复，
			# 按字符串全排除会把没抽走的另一张也一起吞掉。
			var took_one := false
			for sc3 in (op.get("seen", []) as Array):
				if not took_one and String(sc3) == gotc:
					took_one = true
					continue
				(sim.ps[s]["deck"] as Array).insert(0, String(sc3))
		# ---------- 需要挑选目标 ----------
		"rad_damage", "rad_might", "rad_might_scale_exhausted", "rad_gain", "rad_gain_or_buff", "rad_set_base_might", "rad_bounce", "rad_banish_small", "rad_gear_cost_damage", "rad_showoff_damage":
			# 多目标预选（比港追捕者「最多两名」）：上链前已收齐名单，结算时一次性打完。
			var pre_chosen: Array = (sim._prechain_extra.get("chosen", []) as Array)
			if nm == "rad_damage" and not pre_chosen.is_empty():
				sim._prechain_consumed = true
				for cu in pre_chosen:
					if chosen_u == int(cu):
						continue
					var pu = sim.unit_by_id(int(cu))
					if pu.is_empty():
						sim.log_line("  「%s」：所选目标已离场 → 该段伤害落空" % sim.card_name(cid), "sys")
						continue
					sim._rad_hit(pu, int(op.get("n", 0)), cid)
				return
			# 选目标先于入链：命中预选目标时直接使用，不再重复选。
			var pre_sel := false
			if chosen_u < 0 and sim._prechain_target >= 0 and not sim._prechain_consumed:
				chosen_u = sim._prechain_target
				sim._prechain_consumed = true
				pre_sel = true
			if chosen_u < 0:
				var scope := String(op.get("scope", "any"))
				if nm == "rad_gain":
					scope = String(op.get("scope", "own"))
				if nm == "rad_set_base_might":
					scope = String(op.get("scope", "own"))
				if nm == "rad_bounce":
					scope = "own"
				var cands = sim._rad_units(s, scope, bool(op.get("bf_only", false)))
				# 「最多 N 名单位」：多段伤害不能重复指定同一名单位。
				var hit_uids: Array = op.get("hit_uids", []) as Array
				if not hit_uids.is_empty():
					var cf: Array = []
					for cu in cands:
						if not hit_uids.has(int(cu)):
							cf.append(cu)
					cands = cf
				if nm == "rad_damage":
					# [法盾]：付不起 [A] 的目标不能作为可选目标（否则点完才发现白打）。
					var shield_cf: Array = []
					for cu_s in cands:
						var us_s = sim.unit_by_id(int(cu_s))
						if us_s.is_empty() or sim.shield_ok(s, us_s):
							shield_cf.append(cu_s)
					cands = shield_cf
				if cands.is_empty():
					sim.log_line("  「%s」：已没有其他可指定的单位 → 剩余伤害落空" % sim.card_name(cid), "sys")
					return
				# 「最多 N 名单位」（optional）= 可少选：候选尾部加「停止」哨兵（-1）
				if bool(op.get("optional", false)):
					cands = cands.duplicate()
					cands.append(-1)
				if nm == "rad_gear_cost_damage":
					# 先选一件友方装备，伤害值取其法力费用
					var gopts: Array = []
					for g in (sim.gear[s] as Array):
						gopts.append(int((g as Dictionary)["uid"]))
					sim._rad_pick(s, cid, gopts, op, uid, "gear", "选择一件友方装备")
					return
				if nm == "rad_showoff_damage":
					# 优先读亮出时钉进 op 的 _showoff（入链后可能被别的 [亮出] 覆盖）；
					# 战力用亮出时的快照（_eff_might），没有快照再回落到卡面战力。
					var so: Dictionary = (op.get("_showoff", {}) as Dictionary).duplicate(true)
					if so.is_empty():
						so = sim.last_showoff.duplicate(true)
					var show_might := int(so.get("might", -1))
					if show_might < 0:
						var so_cid := String(so.get("cid", so.get("id", "")))
						show_might = int((sim.cards.get(so_cid, {}) as Dictionary).get("might", 0))
					if show_might <= 0:
						sim.log_line("  「%s」：未[亮出]单位 → 伤害落空" % sim.card_name(cid), "sys")
						return
					var d2 := op.duplicate(true)
					d2["op"] = "rad_damage"
					d2["n"] = show_might
					sim._apply_rad_op(s, cid, d2, uid, false)
					return
				sim._rad_pick(s, cid, cands, op, uid, "unit", "选择一名单位")
				return
			var tu: Dictionary = sim.unit_by_id(chosen_u)
			if tu.is_empty():
				return
			if nm == "rad_damage":
				# 预选阶段已经付过 [法盾]；普通 pending/rad_pick 路径在这里付。
				if not pre_sel and int(tu["side"]) != s and sim.spell_shield_cost(tu) > 0 \
						and not sim.shield_gate(s, tu):
					sim.log_line("  「%s」：无法支付 [法盾] → 该段伤害落空" % sim.card_name(cid), "sys")
					return
				sim._rad_hit(tu, int(op.get("n", 0)), cid)
				var shots2 := int(op.get("shots", 1)) - 1
				if shots2 > 0:
					var d3 := op.duplicate(true)
					d3.erase("chosen_uid")
					var hit_list: Array = (op.get("hit_uids", []) as Array).duplicate()
					hit_list.append(int(tu["uid"]))
					d3["hit_uids"] = hit_list
					d3["shots"] = shots2
					sim._apply_rad_op(s, cid, d3, uid, false)
			elif nm == "rad_might" or nm == "rad_might_scale_exhausted":
				var mv := int(op.get("n", 0))
				if nm == "rad_might_scale_exhausted":
					var ex := 0
					for eu in sim.units:
						if int(eu["side"]) == s and bool(eu.get("exhausted", false)):
							ex += 1
					mv = -ex
				tu["buff_s"] = int(tu.get("buff_s", 0)) + mv
				sim.log_line("  「%s」：「%s」本回合 [S]%+d（现 %d）" % [sim.card_name(cid),
					sim.unit_name(tu), mv, sim._eff_might(tu)], "good")
				if mv < 0:
					sim._rad_hook("on_enemy_might_reduced", s, {"cid": cid, "uid": uid})
			elif nm == "rad_gain" or nm == "rad_gain_or_buff":
				if int(tu.get("gain", 0)) > 0:
					tu["buff_s"] = int(tu.get("buff_s", 0)) + (2 if nm == "rad_gain_or_buff" else 0)
					sim.log_line("  「%s」：「%s」已有[增益] → 改为本回合 [S]+2" % [
						sim.card_name(cid), sim.card_name(String(tu["cid"]))], "good")
				else:
					sim._grant_gain(tu)
					sim.log_line("  「%s」：「%s」获得[增益]（[S]+1）" % [
						sim.card_name(cid), sim.card_name(String(tu["cid"]))], "good")
			elif nm == "rad_set_base_might":
				tu["eff_might"] = int(op.get("n", 5))
				sim.log_line("  「%s」：「%s」基础战力本回合变为 %d" % [sim.card_name(cid),
					sim.card_name(String(tu["cid"])), int(op.get("n", 5))], "good")
			elif nm == "rad_bounce":
				sim.units.erase(tu)
				(sim.ps[int(tu["side"])]["hand"] as Array).append(String(tu["cid"]))
				sim.log_line("  「%s」：「%s」返回其所属手牌" % [sim.card_name(cid),
					sim.card_name(String(tu["cid"]))], "good")
			elif nm == "rad_banish_small":
				if sim._eff_might(tu) <= 3:
					sim._banish_unit(tu)
					sim.log_line("  「%s」：放逐「%s」" % [sim.card_name(cid), sim.card_name(String(tu["cid"]))], "sys")
			elif nm == "rad_gear_cost_damage":
				var gg = sim.gear_by_uid(chosen_u)
				var gcost := int((gg.get("card", {}) as Dictionary).get("energy", 0))
				sim._rad_hit(tu, gcost, cid)
		# ---------- 全体伤害 ----------
		"rad_damage_all_base":
			for bu in sim.units.duplicate():
				if sim.bf_of(int(bu["col"]), int(bu["row"])) < 0:
					sim._rad_hit(bu, int(op.get("n", 3)), cid)
		"rad_damage_all_here", "rad_damage_all_enemies_here_self_might":
			var hu = sim._rad_self(uid)
			var hbf = sim.bf_of(int(hu.get("col", sim.RIFT)), int(hu.get("row", sim.DEPLOY[s]))) if not hu.is_empty() else -1
			var hn := int(op.get("n", 2))
			if nm == "rad_damage_all_enemies_here_self_might" and not hu.is_empty():
				hn = sim._eff_might(hu)
			for eu2 in sim.units.duplicate():
				if int(eu2["side"]) == s or sim.bf_of(int(eu2["col"]), int(eu2["row"])) != hbf:
					continue
				sim._rad_hit(eu2, hn, cid)
		"rad_damage_enemy_here_self_might", "rad_damage_base_enemy_self_might":
			var su = sim._rad_self(uid)
			if su.is_empty():
				return
			var sn = sim._eff_might(su)
			var sb2 = sim.bf_of(int(su["col"]), int(su["row"]))
			var best: Dictionary = {}
			for eu3 in sim.units:
				if int(eu3["side"]) == s:
					continue
				var eb = sim.bf_of(int(eu3["col"]), int(eu3["row"]))
				if nm == "rad_damage_enemy_here_self_might" and eb != sb2:
					continue
				if nm == "rad_damage_base_enemy_self_might" and eb >= 0:
					continue
				if best.is_empty() or sim._eff_might(eu3) > sim._eff_might(best):
					best = eu3
			if not best.is_empty():
				sim._rad_hit(best, sn, cid)
		"rad_buff_attacker_here":
			var au = sim._rad_self(uid)
			var abf = sim.bf_of(int(au.get("col", sim.RIFT)), int(au.get("row", sim.DEPLOY[s]))) if not au.is_empty() else -1
			for fu in sim.units:
				if int(fu["side"]) == s and sim.bf_of(int(fu["col"]), int(fu["row"])) == abf:
					fu["buff_s"] = int(fu.get("buff_s", 0)) + int(op.get("n", 2))
					sim.log_line("  「%s」：进攻此处 → 「%s」本回合 [S]+%d" % [sim.card_name(cid),
						sim.card_name(String(fu["cid"])), int(op.get("n", 2))], "good")
					break
		# ---------- 选择效果 / 额外费用 ----------
		"rad_choose":
			var modes: Array = op.get("modes", [])
			var idxs: Array = []
			var used2: Array = sim.rad_choice_used.get("%s_%d" % [cid, s], [])
			for mi in range(modes.size()):
				if not (bool(op.get("no_repeat", false)) and used2.has(mi)):
					idxs.append(mi)
			if idxs.is_empty():
				sim.log_line("  「%s」：所有效果均已选过 → 跳过" % sim.card_name(cid), "sys")
				return
			sim._rad_pick(s, cid, idxs, op, uid, "mode", "选择一个效果",
				"官方原文：选择一个效果。")
		"rad_extra":
			# 额外费用是强制成本（官方原文：作为打出此牌的额外费用，须完成该动作
			# 才能结算后续效果）。不再弹「支付/放弃」——直接进入代价目标选择。
			# 付不起时 play_block_reason 已拦下整张牌。
			sim._rad_finish_text(s, cid, op, uid, 0)
		# ---------- 其余可选 / 复合效果 ----------
		"rad_defender_here":
			sim._rad_pick(s, cid, [0, 1], op, uid, "bf", "选择一处战场",
				"该处友方单位本回合获得 [坚守]。")
		"rad_defender_then_damage":
			var al = sim._rad_units(s, "own", false)
			if al.is_empty():
				return
			var d4 := op.duplicate(true)
			d4["op"] = "rad_defender_then_damage_pick"
			sim._rad_pick(s, cid, al, d4, uid, "unit", "选择一名友方单位获得 [坚守]")
		"rad_defender_then_damage_pick":
			var du = sim.unit_by_id(chosen_u)
			if du.is_empty():
				return
			du["defender_s"] = int(op.get("n", 2))
			var foes: Array = sim._rad_units(s, "enemy", false)
			if not foes.is_empty():
				sim._rad_hit(sim.unit_by_id(int(foes[0])), int(op.get("n", 2)), cid)
		"rad_fight":
			var rf_deb := int(op.get("debuff", -2))
			var rf_buf := int(op.get("buff", 2))
			# 上链前已选好敌方目标：直接进入友方目标选择，不再重复选。
			if chosen_u < 0 and sim._prechain_target >= 0 \
					and sim._prechain_kind == "rad_fight_enemy" and not sim._prechain_consumed:
				chosen_u = sim._prechain_target
				sim._prechain_consumed = true
			if chosen_u < 0:
				var rf_foes = sim._rad_units(s, "enemy", false)
				if rf_foes.is_empty():
					sim.log_line("  「%s」：没有敌方单位 → 法术空放" % sim.card_name(cid), "sys")
					return
				sim.pending_target = {"side": s, "kind": "rad_fight_enemy",
					"src_uid": -1, "cid": cid, "spell": true, "scope": "enemy",
					"debuff": rf_deb, "buff": rf_buf}
				sim.log_line("%s「%s」：选择一名敌方单位（本回合 [S]-%d）" % [
					sim.side_name(s), sim.card_name(cid), maxi(0, -rf_deb)], "sys")
				return
			var rf_allies = sim._rad_units(s, "own", false)
			if rf_allies.is_empty():
				sim.log_line("  「%s」：没有友方单位 → 后续效果不结算" % sim.card_name(cid), "sys")
				return
			sim.pending_target = {"side": s, "kind": "rad_fight_ally",
				"src_uid": chosen_u, "cid": cid, "spell": true, "scope": "own",
				"debuff": rf_deb, "buff": rf_buf}
			sim.log_line("%s「%s」：再选择一名友方单位（本回合 [S]+%d）" % [
				sim.side_name(s), sim.card_name(cid), maxi(0, rf_buf)], "sys")
		"rad_move_ally_enemy_bf":
			var enemy_bfs: Array = []
			for bi in range(2):
				if sim.control[bi] == (1 - s):
					enemy_bfs.append(bi)
			if not enemy_bfs.is_empty():
				var ma = sim._rad_units(s, "own", false)
				if not ma.is_empty():
					var mu = sim.unit_by_id(int(ma[0]))
					sim._effect_move_to(mu, "bf%d" % int(enemy_bfs[0]))
					sim.recompute_control()
					sim.log_line("  「%s」：将「%s」移动到敌方占领的战场" % [sim.card_name(cid),
						sim.card_name(String(mu["cid"]))], "good")
		"rad_move_deploy_gear":
			for gd in (sim.gear[s] as Array):
				if bool((gd as Dictionary).get("deploy", false)):
					var gdu := int((gd as Dictionary)["uid"])
					sim.deploy_gear(gdu, 0)
					sim.log_line("  「%s」：一件[部署]装备移动到战场" % sim.card_name(cid), "good")
					return
		"rad_trash_play_multi":
			var tmul: Array = []
			for tc2 in (sim.ps[s]["trash"] as Array):
				var td2: Dictionary = sim.cards.get(String(tc2), {})
				var pt2 = sim.primary_type(td2)
				if (pt2 == sim.CT_UNIT or pt2 == sim.CT_GEAR) \
						and int(td2.get("energy", 99)) <= int(op.get("max_energy", 3)) \
						and int(td2.get("power", 99)) <= int(op.get("max_power", 1)):
					tmul.append(String(tc2))
			sim.log_line("  「%s」：废牌堆有 %d 张符合条件的单位/装备（无视费用打出）" % [
				sim.card_name(cid), tmul.size()], "sys")
			for tc3 in tmul.slice(0, int(op.get("max", 3))):
				(sim.ps[s]["trash"] as Array).erase(String(tc3))
				sim._play_revealed_free(s, String(tc3))
		"rad_time_warp":
			var own: Array = sim._rad_units(s, "own", false)
			var pw = int(sim.field_runes_of(s, ""))
			var cnt := mini(pw, own.size())
			sim.log_line("  「%s」：支付 %d 点符能 → 放逐并打回 %d 名单位" % [
				sim.card_name(cid), cnt, cnt], "sys")
			for wi in range(cnt):
				var wu = sim.unit_by_id(int(own[wi]))
				sim.spend_runes(s, {"energy": 0, "power": 1, "power_domain": ""})
				var wc := String(wu["cid"])
				sim._banish_unit(wu)
				(sim.banished[s] as Array).erase(wc)
				sim._play_revealed_free(s, wc)
		"rad_showoff_predict_draw":
			# 苍穹腾蛟：文档原文「如果你亮出了一张卡牌，则 [洞察] 等同于其符能费用
			# 数量的牌，然后抽两张牌」——没亮出就什么都不发生（不再拿上一次残留的
			# last_showoff 硬凑 1 张洞察）。
			var so2: Dictionary = (op.get("_showoff", {}) as Dictionary).duplicate(true)
			if so2.is_empty():
				so2 = sim.last_showoff.duplicate(true)
			if so2.is_empty():
				sim.log_line("  「%s」：未[亮出]任何卡牌 → 不[洞察]、不抽牌" % sim.card_name(cid), "sys")
				return
			# last_showoff 写的是 "cid" 键（以前这里读 "id" → 恒为 0 → 洞察永远 1 张）。
			var soc := String(so2.get("cid", so2.get("id", "")))
			var son = int((sim.cards.get(soc, {}) as Dictionary).get("power", 0))
			sim.log_line("  「%s」：[亮出]「%s」（符能 %d）→ [洞察] %d，然后抽 2" % [
				sim.card_name(cid), sim.card_name(soc), son, son], "good")
			var peek_started := false
			if son > 0:
				sim.predict(s, son, cid)
				peek_started = not sim.pending_peek.is_empty() \
					and int(sim.pending_peek.get("side", -1)) == s
			if peek_started:
				# 官方顺序：先[洞察]，玩家决定回收/顺序并放回，再抽 2。
				sim.pending_peek["then_draw"] = int(sim.pending_peek.get("then_draw", 0)) + 2
			else:
				sim.draw_cards(s, 2)
		"rad_optional_pay_token", "rad_optional_discard_destroy", "rad_optional_move_ally_here", "rad_return_self_hand_optional", "rad_destroy_here_optional", "rad_offer_gear_return", "rad_offer_trash_replay", "rad_extra_return_gear", "rad_extra_return_gear_discount", "rad_extra_destroy_ally":
			sim._rad_optional(s, cid, op, uid)
		"rad_odd_discard_pick":
			var odd_dc := String(op.get("chosen_cid", ""))
			var odd_hd: Array = sim.ps[s]["hand"]
			if odd_dc != "" and odd_hd.has(odd_dc):
				odd_hd.erase(odd_dc)
				sim._trash_add(s, odd_dc)
				sim.log_line("  「%s」：弃置「%s」" % [sim.card_name(cid), sim.card_name(odd_dc)], "sys")
				sim._rad_odd_ask_target(s, cid)
		"rad_odd_unit":
			var odd_u = sim.unit_by_id(chosen_u)
			if not odd_u.is_empty():
				sim.kill_unit(odd_u)
				sim.log_line("  「%s」：摧毁单位「%s」" % [
					sim.card_name(cid), sim.card_name(String(odd_u["cid"]))], "good")
		"rad_odd_gear":
			var odd_g = sim.gear_by_uid(chosen_u)
			sim._destroy_gear_by_uid(chosen_u)
			if not odd_g.is_empty():
				sim.log_line("  「%s」：摧毁装备「%s」" % [
					sim.card_name(cid), sim.card_name(String(odd_g["cid"]))], "good")
		# ---------- 传奇异能 ----------
		"rad_legend_banish_power":
			var bc := String(op.get("chosen_cid", ""))
			if bc != "":
				(sim.ps[s]["trash"] as Array).erase(bc)
				(sim.banished[s] as Array).append(bc)
				sim.rad_restricted_power[s] = int(sim.rad_restricted_power[s]) + 1
				sim.log_line("  传奇「铁铠冥魂」：放逐「%s」→ [获得][A]（限定单位/装备）" % sim.card_name(bc), "gold")
		"rad_legend_assault_defender":
			var lu = sim.unit_by_id(chosen_u)
			if not lu.is_empty():
				var dv = int(sim.eff_of(String(lu["cid"])).get("defender", 0)) \
					+ int(lu.get("defender_s", 0))
				lu["assault_s"] = int(lu.get("assault_s", 0)) + maxi(0, dv)
				sim.log_line("  传奇「纳祖芒荣耀」：「%s」本回合获得 [强攻%d]" % [
					sim.card_name(String(lu["cid"])), dv], "gold")
		"rad_legend_animate_gear":
			var gc := String(op.get("chosen_cid", ""))
			if gc == "" or sim.available_energy(s) < 1:
				return
			sim.spend_runes(s, {"energy": 1, "power": 0})
			# 撤掉上一件活化的装备单位
			var old_uid = int(sim.rad_animated_uid[s])
			if old_uid >= 0:
				var ou = sim.unit_by_id(old_uid)
				if not ou.is_empty():
					sim.units.erase(ou)
			var gd2: Dictionary = sim.cards.get(gc, {})
			var nu = {"uid": sim.uid_seq, "cid": gc, "side": s, "col": sim.RIFT,
				"row": sim.DEPLOY[s], "exhausted": true, "damage": 0, "buff_s": 0,
				"card": gd2, "eff_might": int(gd2.get("energy", 0)),
				"gear_animated": true}
			sim.units.append(nu)
			sim.rad_animated_uid[s] = sim.uid_seq
			sim.uid_seq += 1
			sim.log_line("  传奇「发条魔灵」：「%s」变为 %d[S] 单位装备" % [
				sim.card_name(gc), int(gd2.get("energy", 0))], "gold")
		_:
			sim._note_unknown_op(cid, nm, "rad")

## 记录未识别的 op（按 cid/op/where 去重，只在首见时写日志）。
static func note_unknown_op(sim: Variant, cid: String, op_name: String, where: String) -> void:
	for e_v in sim.unknown_ops:
		var e: Dictionary = e_v
		if String(e.get("cid", "")) == cid \
				and String(e.get("op", "")) == op_name \
				and String(e.get("where", "")) == where:
			return
	sim.unknown_ops.append({"cid": cid, "op": op_name, "where": where, "turn": sim.turn})
	sim.log_line("  [effect-debt] %s：未识别 op「%s」（%s）→ 已忽略" % [
		sim.card_name(cid), op_name, where], "sys")

static func apply_spell(sim: Variant, s: int, cid: String, override_ops: Array = [],
		src_gear_uid: int = -1) -> void:
	var sp: Dictionary = sim.spell_of(cid)
	if sp.is_empty() and override_ops.is_empty():
		sim.log_line("「%s」：法术效果尚未实装" % sim.card_name(cid), "sys")
		return
	var echo_now = bool(sim.spell_echo_this_cast) and not sim.spell_echo_suppress
	var op_list: Array = override_ops if not override_ops.is_empty() else (sp.get("ops", []) as Array)
	# [亮出] 法术（战前仪式等）：先选亮出对象再结算效果。
	# 单位路径在 apply_on_play 里已处理；法术走 _apply_spell。
	# 没有合法候选时 start_showoff 返回 false → 按「未亮出」继续正常结算。
	var so_spec = sim.showoff_of(cid)
	if not so_spec.is_empty() and override_ops.is_empty():
		var so_s = so_spec.duplicate(true)
		so_s["after_ops"] = op_list.duplicate(true)
		so_s["unit_uid"] = -1
		so_s["active_if_showoff"] = false
		sim.last_showoff = {}
		if sim.start_showoff(s, cid, so_s):
			return
	# 合并后的多段伤害（艾卡西亚暴雨）：第一段消费预选目标后，其余同名 op 已包含
	# 在 shots 里，不能再逐段弹选。这里记录剩余要跳过的 op 数。
	var merged_skip := int(sim._prechain_extra.get("merged_ops", 0)) \
		if sim._prechain_kind == "spell_damage_multi" else 0
	for op in op_list:
		var name := String(op.get("op", ""))
		# 可选额外费用未支付 → 跳过标了 only_if_paid 的效果段
		if bool(op.get("only_if_paid", false)) \
				and not bool(sim.last_play_extra.get("extra_paid", false)):
			sim.log_line("  「%s」：未支付额外费用 → 跳过「%s」" % [sim.card_name(cid), name], "sys")
			continue
		# RAD 全量补完表统一走通用解释器
		if name.begins_with("rad_"):
			sim._apply_rad_op(s, cid, op as Dictionary, -1, true)
			continue
		match name:
			"anvil_banish":
				sim.EFFECT_OPS.anvil_banish(sim, s, cid, op, src_gear_uid)
			"extra_turn":
				# 规则 734-738：在当前回合结束后，该玩家再进行一个完整回合。
				# 735：生成额外回合并插入回合队列中当前回合之后；
				# 737：不改变原本回合顺序，完成额外回合后即从队列移除。
				sim.extra_turns.append(s)
				sim.log_line("%s「%s」：本回合结束后再进行一个回合（额外回合入队）" % [
					sim.side_name(s), sim.card_name(cid)], "gold")
			"draw":
				sim.EFFECT_OPS.draw(sim, s, cid, op)
			"channel_rune":
				sim.EFFECT_OPS.channel_rune(sim, s, cid, op)
			"channel_or_draw":
				# 动员 / 万世催化石：召出 N 枚休眠符文；不足则改为抽等量的牌
				var cn2 := int(op.get("n", 1))
				var before_c2: int = (sim.ps[s]["rune_field"] as Array).size()
				sim.channel_runes(s, cn2)
				var rf_c2: Array = sim.ps[s]["rune_field"]
				var got_c2: int = rf_c2.size() - before_c2
				if bool(op.get("exhausted", false)):
					for ri2 in range(rf_c2.size() - 1, maxi(-1, before_c2 - 1), -1):
						(rf_c2[ri2] as Dictionary)["exhausted"] = true
				if got_c2 < cn2:
					sim.draw_cards(s, cn2 - got_c2)
					sim.log_line("%s「%s」：只召出 %d/%d 枚符文 → 改为抽 %d 张" % [
						sim.side_name(s), sim.card_name(cid), got_c2, cn2, cn2 - got_c2], "good")
				else:
					sim.log_line("%s「%s」：召出 %d 枚休眠符文" % [
						sim.side_name(s), sim.card_name(cid), got_c2], "good")
			"gain_xp":
				sim.EFFECT_OPS.gain_xp(sim, s, cid, op)
			"spawn_token":
				sim.EFFECT_OPS.spawn_token(sim, s, cid, op)
			"duel":
				# 暴走：选择一名友方与一名敌方；可选支付[C]给友方 +2[S]，然后相互造成等同战力的伤害
				if sim._spell_targets(s, false, 0, "own").is_empty() \
						or sim._spell_targets(s, false, 0, "enemy").is_empty():
					sim.log_line("「%s」：场上须同时有友方与敌方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "duel_ally", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("buff", 0)),
					"pay_power": int(op.get("pay_power", 0))}
				sim.log_line("%s「%s」：选择一名友方单位（之后选择一名敌方单位互拼）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"final_duel":
				# 末日决斗：每名玩家保留自己战力最高的一名单位，摧毁其余所有单位
				var keep_f: Array = [{}, {}]
				for sd_f in range(2):
					var best_f: Dictionary = {}
					for uf in sim.units:
						if int(uf["side"]) != sd_f:
							continue
						if best_f.is_empty() or sim._eff_might(uf) > sim._eff_might(best_f):
							best_f = uf
					keep_f[sd_f] = best_f
				var killed_f := 0
				for uf in sim.units.duplicate():
					var keep_d: Dictionary = keep_f[int(uf["side"])]
					if not keep_d.is_empty() and int(keep_d["uid"]) == int(uf["uid"]):
						continue
					sim.kill_unit(uf)
					killed_f += 1
				sim.log_line("%s「%s」：每名玩家保留最强的一名单位，摧毁其余 %d 名" % [
					sim.side_name(s), sim.card_name(cid), killed_f], "bad")
			"spawn_shadow_clone":
				# 禁奥义！瞬狱影杀阵：打出一名 0[S]「影分身」（进攻时可放逐废牌堆单位 → [强攻4]）
				sim._spawn_shadow_clone_token(s)
				sim.log_line("%s「%s」：打出一名 0[S]「影分身」" % [
					sim.side_name(s), sim.card_name(cid)], "good")
			"double_might":
				# 终极统治：选择一名单位，本回合战力翻倍并获得 [A][A] 唤醒技能
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				# AI 已按计划选好目标（链项里的 target_uid）→ 直接结算。
				if sim._prechain_target >= 0 and sim._prechain_kind == "double_might" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "double_might", -1, sim._prechain_target,
						{"make_fleeting": bool(op.get("make_fleeting", false))})
					continue
				sim.pending_target = {"side": s, "kind": "double_might", "src_uid": -1,
					"cid": cid, "spell": true,
					"make_fleeting": bool(op.get("make_fleeting", false))}
				sim.log_line("%s「%s」：选择一名单位，本回合战力翻倍" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"strip_empower_destroy":
				# 血戮：选择一名单位；[已强化] 则解除强化，然后战力 ≤N 则摧毁
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "strip_destroy", "src_uid": -1,
					"cid": cid, "spell": true, "max_might": int(op.get("max_might", 3))}
				sim.log_line("%s「%s」：选择一名单位（解除强化，战力 ≤%d 则摧毁）" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("max_might", 3))], "sys")
			"banish_or_bounce":
				# 风灵瞬转：战场上的一名单位；战力 ≤N → 放逐，否则返回手牌
				if sim._spell_targets(s, true, 0, "any").is_empty():
					sim.log_line("「%s」：战场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "banish_or_bounce", "src_uid": -1,
					"cid": cid, "spell": true, "max_might": int(op.get("max_might", 3))}
				sim.log_line("%s「%s」：选择战场上的一名单位（≤%d[S] 放逐，否则弹回手牌）" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("max_might", 3))], "sys")
			"banish_replay":
				# 时空裂隙：放逐一名单位，然后其拥有者将其无视费用打回同一位置
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "banish_replay" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "banish_replay", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "banish_replay", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名单位，放逐后由拥有者无视费用打回同一位置" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"dig_play_discount":
				# 狂野钩爪：看顶 5，放逐一个费用 ≤5 的单位/装备并免费打出，其余回收；然后强化该牌
				if (sim.ps[s]["deck"] as Array).is_empty():
					sim.log_line("「%s」：主牌堆为空 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var look_w: Array = []
				for _wi in range(5):
					if (sim.ps[s]["deck"] as Array).is_empty():
						break
					look_w.append(String((sim.ps[s]["deck"] as Array).pop_back()))
				var pick_w := -1
				var best_w := -1
				for _wj in range(look_w.size()):
					var wc: Dictionary = sim.cards.get(String(look_w[_wj]), {})
					var wpt = sim.primary_type(wc)
					if wpt != sim.CT_UNIT and wpt != sim.CT_GEAR:
						continue
					if int(wc.get("energy", 0)) > 5:
						continue
					var wsc := int(wc.get("energy", 0)) * 100 + int(wc.get("might", 0))
					if wsc > best_w:
						best_w = wsc
						pick_w = _wj
				if pick_w < 0:
					sim.log_line("「%s」：查看牌库顶 %d 张，没有费用 ≤[5] 的单位/装备 → 全部回收" % [
						sim.card_name(cid), look_w.size()], "sys")
				else:
					var wcid := String(look_w[pick_w])
					look_w.remove_at(pick_w)
					(sim.banished[s] as Array).append(wcid)
					sim.log_line("%s「%s」：放逐「%s」，将其法力费用 -[5] 后打出" % [
						sim.side_name(s), sim.card_name(cid), sim.card_name(wcid)], "good")
					var pre_u = sim.uid_seq
					var pre_g = sim.gear_uid_seq
					sim._play_revealed_free(s, wcid)
					var wcard: Dictionary = sim.cards.get(wcid, {})
					if sim.primary_type(wcard) == sim.CT_UNIT:
						var pw_u = sim.unit_by_id(pre_u)
						if not pw_u.is_empty():
							pw_u["empowered"] = maxi(1, int(pw_u.get("empowered", 0)))
							sim.log_line("  → 「%s」获得 [已强化]" % sim.card_name(wcid), "gold")
					elif sim.primary_type(wcard) == sim.CT_GEAR:
						for pg in (sim.gear[s] as Array):
							if int((pg as Dictionary).get("uid", -1)) == pre_g:
								(pg as Dictionary)["empowered"] = maxi(1,
									int((pg as Dictionary).get("empowered", 0)))
								sim.log_line("  → 「%s」获得 [已强化]" % sim.card_name(wcid), "gold")
								break
				for _wr in look_w:
					(sim.ps[s]["deck"] as Array).insert(0, String(_wr))
				sim.log_line("  → 其余 %d 张放回主牌堆底" % look_w.size(), "sys")
				sim._on_cards_recycled(s, look_w.size())
			"buff_s_untargetable":
				if sim._spell_targets(s, false, 0, "own").is_empty():
					sim.log_line("「%s」：没有友方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "buff_s_untargetable" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "buff_s_untargetable", -1, sim._prechain_target, sim._prechain_extra)
				else:
					sim.pending_target = {"side": s, "kind": "buff_s_untargetable",
						"src_uid": -1, "cid": cid, "spell": true,
						"n": int(op.get("n", 0))}
					sim.log_line("%s「%s」：选择一名友方单位，本回合 [S]+%d，且无法被敌方法术/技能指定" % [
						sim.side_name(s), sim.card_name(cid), int(op.get("n", 0))], "sys")
			"damage":
				# 多段伤害在上链前已收齐目标（星落）→ 直接统一结算，不再二次弹选。
				if sim._prechain_kind == "spell_damage_multi" and sim._prechain_target >= 0 \
						and not sim._prechain_consumed:
					var pc_ch: Array = sim._prechain_extra.get("chosen", [])
					if not pc_ch.is_empty():
						sim._prechain_consumed = true
						sim._multi_damage_apply(s, cid, pc_ch, sim._prechain_extra)
						merged_skip = maxi(0, merged_skip - 1)
						continue
				# 合并 op 的后续同名 damage：已由 shots 统一打过了，跳过。
				if merged_skip > 0:
					merged_skip -= 1
					continue
				var bf_only := bool(op.get("bf_only", false))
				# VEN：领域限定（「对一名具有[G]特性的敌方单位」）
				var dom := String(op.get("domain", ""))
				var scope := String(op.get("scope", "any"))
				var cands: Array = []
				if dom != "":
					cands = sim._spell_targets_domain(s, bf_only, dom, scope)
				else:
					cands = sim._spell_targets(s, bf_only, 0, scope)
				# SFD 火箭轰击：只对「基地中的」单位造成伤害
				var base_only := bool(op.get("base_only", false))
				if base_only:
					var bc2: Array = []
					for cc2 in cands:
						if sim.bf_of(int(cc2["col"]), int(cc2["row"])) == -1:
							bc2.append(cc2)
					cands = bc2
				if cands.is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					# 我流奥义！隼舞：即使伤害无目标，「然后移动一名友方单位」仍可结算
					if bool(op.get("then_move_ally", false)) \
							and not sim._spell_targets(s, false, 0, "own").is_empty():
						sim.pending_target = {"side": s, "kind": "move_ready", "src_uid": -1,
							"cid": cid, "spell": true, "ready_after": false}
						sim.log_line("  → 伤害无目标，改为直接移动一名友方单位", "sys")
					continue
				# VEN：废牌堆每有一张同名 → 伤害 +1（蚀骨诅咒）
				var dmg := int(op.get("n", 0))
				# 安妮：你的法术和技能造成的伤害 +N（每段都 +）
				var sdp := 0
				for u_sd in sim.units:
					if int(u_sd["side"]) == s:
						sdp += int(sim.eff_of(String(u_sd["cid"])).get("spell_damage_plus", 0))
				dmg += sdp
				# 汲魂痛击：控制符文 ≥N 枚 → 改为造成 n_if_runes 点伤害
				var nir := int(op.get("n_if_runes", 0))
				if nir > 0 and (sim.ps[s]["rune_field"] as Array).size() >= int(op.get("runes", 7)):
					dmg = nir
					sim.log_line("%s「%s」：控制 %d 枚符文（≥%d）→ 伤害改为 %d" % [
						sim.side_name(s), sim.card_name(cid),
						(sim.ps[s]["rune_field"] as Array).size(), int(op.get("runes", 7)),
						nir], "gold")
				if int(op.get("scale_same_name_trash", 0)) > 0:
					var same := 0
					for tcid in (sim.ps[s]["trash"] as Array):
						if String(tcid) == cid:
							same += 1
					dmg += same * int(op["scale_same_name_trash"])
					if same > 0:
						sim.log_line("%s「%s」：废牌堆有 %d 张同名 → 伤害提升为 %d" % [
							sim.side_name(s), sim.card_name(cid), same, dmg], "gold")
				# UNL 渊海狩咒：控制一张正面朝下的牌 → 伤害提升
				var fdb := int(op.get("face_down_bonus", 0))
				if fdb > 0 and not (sim.ambush[s] as Array).is_empty():
					dmg += fdb
					sim.log_line("%s「%s」：你控制正面朝下的牌 → 伤害提升为 %d" % [
						sim.side_name(s), sim.card_name(cid), dmg], "gold")
				var shots_n := int(op.get("shots", 1))
				var pt: Dictionary = {"side": s, "kind": "spell_damage", "src_uid": -1,
					"cid": cid, "spell": true, "n": dmg,
					"bf_only": bf_only, "scope": scope,
					"bf_only_first": bool(op.get("bf_only_first", false)),
					"base_only": bool(op.get("base_only", false)),
					"n_if_attacker": int(op.get("n_if_attacker", 0)),
					"unless_draw": int(op.get("unless_draw", 0)),
					"draw_on_kill": bool(op.get("draw_on_kill", false)),
					"banish_on_kill": bool(op.get("banish_on_kill", false)),
					"channel_on_kill": bool(op.get("channel_on_kill", false)),
					"coin_on_kill": bool(op.get("coin_on_kill", false)),
					"then_move_ally": bool(op.get("then_move_ally", false)),
					"shots": shots_n,
					"exclude_uid": int(op.get("exclude_uid", -1)),
					"exclude_prev": bool(op.get("exclude_prev", false)),
					"same_loc": bool(op.get("same_loc", false)),
					"splash_n": int(op.get("splash_n", 0)),
					"splash_same_bf": bool(op.get("splash_same_bf", false)),
					# UNL 第 14 批：曼舞手雷的「重复执行」与基础伤害
					"base_n": int(op.get("n", 0)),
					"repeat_by_target_controller": bool(op.get("repeat_by_target_controller", false)),
					"repeat_cost": op.get("repeat_cost", {"power_any": 1})}
				# 官方 FAQ（VEN 77-79 / SFD 对应问答）：多段伤害法术在打出时
				# 一次性选好全部目标，然后才在结算时逐段造成伤害。不能先结算
				# 第一段、再让玩家选第二段（否则对手获得了错误的响应窗口）。
				if shots_n > 1:
					pt["kind"] = "spell_damage_multi"
					pt["chosen"] = []
				# 单段指向法术：上链前已选好目标 → 直接按预选目标结算，不再二次弹选。
				# （链路：play_spell 先开 prechain 选目标 → 入链 → 结算时 _dispatch_spell_item
				#   把 target_uid 恢复成 _prechain_target；此处消费它。）
				if sim._prechain_target >= 0 and sim._prechain_kind == "spell_damage" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					var pdmg_extra: Dictionary = pt.duplicate(true)
					pdmg_extra["src_cid"] = cid
					sim._do_target(s, "spell_damage", -1, sim._prechain_target, pdmg_extra)
					continue
				sim.pending_target = pt
				var shots_txt := ""
				if int(op.get("shots", 1)) > 1:
					shots_txt = "（共 %d 次）" % int(op.get("shots", 1))
				sim.log_line("%s「%s」：选择一名%s单位，造成 %d 点伤害%s%s" % [
					sim.side_name(s), sim.card_name(cid), "战场上的" if bf_only else "",
					dmg, shots_txt,
					"（若被摧毁则抽 1 张）" if bool(op.get("draw_on_kill", false)) else ""], "sys")
			"bounce":
				var bf2 := bool(op.get("bf_only", true))
				var mm := int(op.get("max_might", 0))
				var bsc := String(op.get("scope", "any"))
				var etag_b := String(op.get("exclude_tag", ""))
				# 上链前已选好目标（霞阵同款流程）：直接结算，结算后不再二次弹选目标。
				if sim._prechain_target >= 0 and sim._prechain_kind == "bounce" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "bounce", -1, sim._prechain_target, sim._prechain_extra)
				else:
					var b_cands: Array = sim._spell_targets(s, bf2, mm, bsc)
					if etag_b != "":
						var b_filt: Array = []
						for bc in b_cands:
							var btags: Array = ((bc as Dictionary).get("card", {}) as Dictionary).get("tags", [])
							if not btags.has(etag_b):
								b_filt.append(bc)
						b_cands = b_filt
					if b_cands.is_empty():
						sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
						continue
					sim.pending_target = {"side": s, "kind": "bounce", "src_uid": -1,
						"cid": cid, "spell": true, "bf_only": bf2, "max_might": mm,
						"scope": bsc, "exclude_tag": etag_b,
						"allow_base": bool(op.get("allow_base", false))}
					sim.log_line("%s「%s」：选择一名%s单位，令其返回其所属手牌" % [
						sim.side_name(s), sim.card_name(cid),
						"战场上战力不高于 %d 的" % mm if mm > 0 else "战场上的"], "sys")
			"move_base":
				var mb_scope := String(op.get("scope", "any"))
				var mb_n := int(op.get("n", 1))
				if mb_scope == "own" and mb_n > 1:
					sim._offer_move_base_own_multi(s, cid, mb_n)
					continue
				if sim._spell_targets(s, true, 0, mb_scope).is_empty():
					sim.log_line("「%s」：战场上没有合法单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "move_base" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "move_base", -1, sim._prechain_target, sim._prechain_extra)
				else:
					sim.pending_target = {"side": s, "kind": "move_base", "src_uid": -1,
						"cid": cid, "spell": true, "scope": mb_scope}
					sim.log_line("%s「%s」：选择一名战场上的单位，令其移回所属基地" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"assault":
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：没有单位可获得 [强攻] → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "assault_s" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "assault_s", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "assault_s", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 0))}
				sim.log_line("%s「%s」：选择一名单位，使其本回合获得 [强攻%d]" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 0))], "sys")
			"assault_wander":
				# UNL 强能冲拳：一名单位本回合 [强攻N] 与 [游走]
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "assault_wander", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 0))}
				sim.log_line("%s「%s」：选择一名单位，使其本回合获得 [强攻%d] 与 [游走]" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 0))], "sys")
			"damage_double":
				# UNL 莲花陷阱：本回合该单位受到的所有伤害翻倍
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "damage_double" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "damage_double", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "damage_double", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名单位，本回合其受到的伤害翻倍" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"buff_s_xp_win":
				# UNL 视死如归：友方本回合 [S]+N；该单位本回合赢得战斗 → 获得 N 经验
				var own_targets = sim._spell_targets(s, false, 0, "own")
				if own_targets.is_empty():
					sim.log_line("「%s」：没有友方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "buff_s_xp_win", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 0)),
					"xp": int(op.get("xp", 2))}
				sim.log_line("%s「%s」：选择一名友方单位，本回合 [S]+%d；其赢得战斗时获得 %d 经验" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 0)),
					int(op.get("xp", 2))], "sys")
			"counter_note":
				# UNL 击退：[反应] 时机已支持；法术链反制在原型中记录为提示。
				sim.log_line("%s「%s」：[反应] 已打出，反制效果需法术链（原型暂记为提示）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"trash_to_hand":
				var tr: Array = sim.ps[s]["trash"]
				var opts: Array = []
				for tcid in tr:
					var tc := String(tcid)
					if not bool(op.get("unit_only", false)) or sim._is_unit_card(tc):
						opts.append(tc)
				if opts.is_empty():
					sim.log_line("「%s」：废牌堆里没有可返回的%s → 法术空放" % [
						sim.card_name(cid), "单位" if bool(op.get("unit_only", false)) else "牌"], "sys")
					continue
				sim.pending_target = {"side": s, "kind": "trash_to_hand", "src_uid": -1,
					"cid": cid, "spell": true, "options": opts}
				sim.log_line("%s「%s」：从废牌堆选择 1 张返回手牌（共 %d 张可选）" % [
					sim.side_name(s), sim.card_name(cid), opts.size()], "sys")
			# ---------- OGN 补充 op ----------
			"discard_damage":
				# Get Excited!：弃一张手牌，伤害 = 所弃牌的法力费用（战场单位）
				if (sim.ps[s]["hand"] as Array).is_empty():
					sim.log_line("「%s」：手牌为空 → 无法弃牌，法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._spell_targets(s, true, 0, "any").is_empty():
					sim.log_line("「%s」：战场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "discard_damage", "src_uid": -1,
					"cid": cid, "spell": true, "options": (sim.ps[s]["hand"] as Array).duplicate()}
				sim.log_line("%s「%s」：选择一张手牌弃置，伤害 = 其法力费用" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"steal":
				# 据为己有：夺取一名敌方战场单位，召回你的基地
				# 「强制征召」：未支付 5 经验额外费用时只能选 ≤3[S] 的单位
				var steal_cap := 0
				if int(op.get("might_cap_unpaid", 0)) > 0 \
						and not bool(sim.last_play_extra.get("extra_paid", false)):
					steal_cap = int(op["might_cap_unpaid"])
				if sim._spell_targets(s, true, steal_cap, "enemy").is_empty():
					sim.log_line("「%s」：战场上没有%s → 法术空放" % [
						sim.card_name(cid), ("不高于 %d[S] 的敌方单位" % steal_cap) \
							if steal_cap > 0 else "敌方单位"], "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "steal" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "steal", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "steal", "src_uid": -1,
					"cid": cid, "spell": true, "bf_only": true, "max_might": steal_cap}
				sim.log_line("%s「%s」：选择一名战场上的%s，获得其控制权并召回你的基地" % [
					sim.side_name(s), sim.card_name(cid),
					("不高于 %d[S] 的敌方单位" % steal_cap) if steal_cap > 0 \
						else "任意敌方单位"], "sys")
			"wheel":
				# 反转时间线：每名玩家弃置所有手牌，然后抽 N 张
				var wheel_draw := int(op.get("draw", 4))
				for sd2 in range(2):
					var hd: Array = sim.ps[sd2]["hand"]
					var cnt_d: int = hd.size()
					for card_d in hd:
						(sim.ps[sd2]["trash"] as Array).append(String(card_d))
					hd.clear()
					sim.discarded_this_turn[sd2] = int(sim.discarded_this_turn[sd2]) + cnt_d
					sim.log_line("%s 弃置全部手牌（%d 张）" % [sim.side_name(sd2), cnt_d], "sys")
				for sd2 in range(2):
					sim.draw_cards(sd2, wheel_draw)
					sim.log_line("%s 抽 %d 张" % [sim.side_name(sd2), wheel_draw], "good")
			"fleeting":
				# 逝水如镜：让一名战场单位获得 [瞬息]
				if sim._spell_targets(s, true, 0, "any").is_empty():
					sim.log_line("「%s」：战场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "fleeting", "src_uid": -1,
					"cid": cid, "spell": true, "bf_only": true}
				sim.log_line("%s「%s」：选择一名战场单位，使其获得 [瞬息]" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"peek_pick":
				# 卡牌骗术：看主牌堆顶 N 张，选 1 张入手，其余回收（牌库底）
				var deck_p: Array = sim.ps[s]["deck"]
				var take_n: int = mini(int(op.get("n", 3)), deck_p.size())
				if take_n <= 0:
					sim.log_line("「%s」：主牌堆为空 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var peek_opts: Array = []
				var peek_seen: Array = []
				# 「龙虎双雄」只能展示单位；「命运编织者」只能展示法力 ≥N 的法术
				var only_unit := bool(op.get("only_unit", false))
				var only_gear := bool(op.get("only_gear", false))
				var min_spell_e := int(op.get("only_spell_min_energy", 0))
				for pi in range(deck_p.size() - take_n, deck_p.size()):
					var pc_id := String(deck_p[pi])
					peek_seen.append(pc_id)
					if only_unit and not sim._is_unit_card(pc_id):
						continue
					if only_gear and sim.primary_type(sim.cards.get(pc_id, {})) != sim.CT_GEAR:
						continue
					if min_spell_e > 0:
						var pc_c: Dictionary = sim.cards.get(pc_id, {})
						if not sim._is_spell_card(pc_c) \
								or int(pc_c.get("energy", 0)) < min_spell_e:
							continue
					peek_opts.append(pc_id)
				# 没有符合条件的牌也要弹窗（牌面暗置 + 全部回收），不再静默跳过。
				sim.pending_target = {"side": s, "kind": "peek_pick", "src_uid": -1,
					"cid": cid, "spell": true, "options": peek_opts, "take": take_n,
					"seen": peek_seen, "only_unit": only_unit, "only_gear": only_gear,
					"min_spell_e": min_spell_e,
					"animal_gain": bool(op.get("animal_gain", false))}
				sim.log_line("%s「%s」：查看主牌堆顶 %d 张，展示 1 张符合%s条件的牌并抽取（符合 %d 张），其余回收" % [
					sim.side_name(s), sim.card_name(cid), take_n,
					"单位" if only_unit else ("法力 ≥%d 的法术" % min_spell_e) \
						if min_spell_e > 0 else ("装备" if only_gear else "任意"),
					peek_opts.size()], "sys")
			"trash_play_power":
				# 蚀魂夜：从废牌堆选一名单位打出，无视法力费用（符能在结算时支付）
				var tr4: Array = sim.ps[s]["trash"]
				var opts4: Array = []
				for tcid in tr4:
					if sim._is_unit_card(String(tcid)):
						opts4.append(String(tcid))
				if opts4.is_empty():
					sim.log_line("「%s」：废牌堆里没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "trash_play_power", "src_uid": -1,
					"cid": cid, "spell": true, "options": opts4}
				sim.log_line("%s「%s」：从废牌堆选择 1 名单位打出（无视法力，仍需支付符能）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"destroy_gear_each":
				# 折戟再战：每名玩家摧毁自己的一件装备
				var destroyed_any := false
				for sd3 in range(2):
					if (sim.gear[sd3] as Array).is_empty():
						sim.log_line("%s 没有装备可摧毁" % sim.side_name(sd3), "sys")
						continue
					var g3: Dictionary = (sim.gear[sd3] as Array)[0]
					sim.log_line("%s 选择摧毁自己的装备「%s」" % [
						sim.side_name(sd3), sim.card_name(String(g3["cid"]))], "sys")
					sim._destroy_gear_by_uid(int(g3["uid"]))
					destroyed_any = true
				if not destroyed_any:
					sim.log_line("「%s」：场上没有装备 → 无效果" % sim.card_name(cid), "sys")
			"destroy_gear_all":
				# 热电光束：摧毁所有装备
				var g_total := (sim.gear[0] as Array).size() + (sim.gear[1] as Array).size()
				if g_total == 0:
					sim.log_line("「%s」：场上没有装备 → 无效果" % sim.card_name(cid), "sys")
				else:
					for sd4 in range(2):
						while not (sim.gear[sd4] as Array).is_empty():
							sim._destroy_gear_by_uid(int((sim.gear[sd4] as Array)[0]["uid"]))
					sim.log_line("「%s」：摧毁了 %d 件装备" % [sim.card_name(cid), g_total], "bad")
			# ---------- VEN 新增 op ----------
			"buff_s":
				# 「给予一名单位在本回合内[S]+N」
				var sc_b := String(op.get("scope", "any"))
				var ven040 := bool(op.get("ven040_target", false))
				var bf_cands: Array = sim._spell_targets(s, bool(op.get("bf_only", false)), 0, sc_b)
				if ven040:
					var vf_cands: Array = []
					for vu in bf_cands:
						if sim._ven040_target_ok(s, vu):
							vf_cands.append(vu)
					bf_cands = vf_cands
				if bf_cands.is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var bn := int(op.get("n", 0))
				if op.has("level") and sim.level_ok(s, int(op.get("level", 0))):
					bn = int(op.get("n_level", bn))
				# 上链前已选好目标（训练有素等）：直接结算，不再让玩家点第二次。
				if sim._prechain_target >= 0 and sim._prechain_kind == "buff_s" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._prechain_extra["n"] = bn
					sim._prechain_extra["solo_extra"] = int(op.get("solo_extra", 0))
					sim._prechain_extra["ven040"] = ven040
					sim._do_target(s, "buff_s", -1, sim._prechain_target, sim._prechain_extra)
				else:
					sim.pending_target = {"side": s, "kind": "buff_s", "src_uid": -1,
						"cid": cid, "spell": true, "n": bn,
						"n_empowered": int(op.get("n_empowered", 0)), "scope": sc_b,
						"solo_extra": int(op.get("solo_extra", 0)),
						"bulwark": bool(op.get("bulwark", false)),
						"ven040": ven040}
					sim.log_line("%s「%s」：选择一名单位，使其本回合 [S]+%d" % [
						sim.side_name(s), sim.card_name(cid), bn], "sys")
			"draw_per_control":
				# 占山为王：抽 1 张；你每控制一处战场便再抽 1 张
				var dpc_n := int(op.get("n", 1))
				var dpc_ctrl := 0
				for b_pc in range(sim.control.size()):
					if int(sim.control[b_pc]) == s:
						dpc_ctrl += 1
				sim.draw_cards(s, dpc_n + dpc_ctrl)
				sim.log_line("%s「%s」：抽 %d 张（控制 %d 处战场）" % [
					sim.side_name(s), sim.card_name(cid), dpc_n + dpc_ctrl, dpc_ctrl], "good")
			"discard_draw":
				# 月神恩赐：弃 1 张手牌，然后抽 N 张
				if (sim.ps[s]["hand"] as Array).is_empty():
					sim.log_line("「%s」：手牌为空 → 跳过弃牌" % sim.card_name(cid), "sys")
				else:
					sim._auto_discard(s, int(op.get("d", 1)))
				sim.draw_cards(s, int(op.get("w", 2)))
				sim.log_line("%s「%s」：弃牌后抽 %d 张" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("w", 2))], "good")
			"opp_trash_recycle_or_draw":
				# 处置命令：将对手废牌堆最多 N 张回收；没有可回收者则抽 1 张
				var otr_side := 1 - s
				var otr_trash: Array = sim.ps[otr_side]["trash"]
				var otr_n: int = mini(int(op.get("n", 3)), otr_trash.size())
				if otr_n <= 0:
					sim.draw_cards(s, int(op.get("w", 1)))
					sim.log_line("「%s」：对手废牌堆为空 → 抽 %d 张" % [
						sim.card_name(cid), int(op.get("w", 1))], "good")
				else:
					for _ot in range(otr_n):
						var otc := String(otr_trash.pop_back())
						(sim.ps[otr_side]["deck"] as Array).insert(0, otc)
					sim._on_cards_recycled(otr_side, otr_n)
					sim.log_line("「%s」：将对手废牌堆 %d 张牌回收（放回牌库底）" % [
						sim.card_name(cid), otr_n], "good")
			"gear_fleeting":
				# 化为灰烬：让一件装备获得 [瞬息]（上链前已选目标则用该目标）
				var gf_g: Dictionary = {}
				if sim._prechain_gear_uid >= 0:
					gf_g = sim._any_gear_by_uid(sim._prechain_gear_uid)
					if not gf_g.is_empty() and bool(gf_g.get("fleeting", false)):
						gf_g = {}
				if gf_g.is_empty():
					for gs_f in [1 - s, s]:
						for g_f2 in (sim.gear[gs_f] as Array):
							if bool((g_f2 as Dictionary).get("fleeting", false)):
								continue
							if gf_g.is_empty() or int((g_f2 as Dictionary).get("host_uid", -1)) >= 0:
								gf_g = g_f2
						if not gf_g.is_empty():
							break
				if gf_g.is_empty():
					sim.log_line("「%s」：没有可指定的装备 → 法术空放" % sim.card_name(cid), "sys")
					continue
				gf_g["fleeting"] = true
				# 区分「赋予的瞬息」与卡面印刷的瞬息：已贴附武装的印刷规则文本
				# 处于未激活状态，但赋予的关键词仍然生效（UNL FAQ 4-5）。
				gf_g["fleeting_granted"] = true
				sim.log_line("「%s」：装备「%s」获得 [瞬息]" % [
					sim.card_name(cid), sim.card_name(String(gf_g["cid"]))], "good")
			"buff_s_stun_here":
				# 英勇冲锋：选择一名友方 +[S]N，并眩晕其所在位置的敌方单位
				if sim._spell_targets(s, false, 0, "own").is_empty():
					sim.log_line("「%s」：没有合法友方目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "buff_s_stun_here", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 1))}
				sim.log_line("%s「%s」：选择一名友方单位，使其本回合 [S]+%d 并眩晕同处敌人" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 1))], "sys")
			"draw_if_not_ambush":
				# 走开：从手牌打出时抽 N 张（[待命] 翻开结算时不抽）
				if bool(sim.pending_spell.get("from_ambush", false)):
					sim.log_line("「%s」：[待命] 翻开结算 → 不抽牌" % sim.card_name(cid), "sys")
				else:
					sim.draw_cards(s, int(op.get("n", 1)))
			"debuff_s":
				# 「给予一名单位在本回合内[S]-N，不得低于1[S]」
				# scope 默认 enemy（卡面「一名敌方单位」）；官方原文只写「一名单位」
				# （敲诈 / 烟幕弹 / 封冻 / 月蚀 …）的显式写 scope=any，可对友方减益。
				var ddom := String(op.get("domain", ""))
				var dscope := String(op.get("scope", "enemy"))
				var amb_bf_db := int(sim.pending_spell.get("ambush_bf", -1)) \
					if bool(sim.pending_spell.get("from_ambush", false)) else -1
				var d_cands: Array = []
				if ddom != "":
					d_cands = sim._spell_targets_domain(s, bool(op.get("bf_only", false)),
						ddom, dscope)
				else:
					d_cands = sim._spell_targets(s, bool(op.get("bf_only", false)), 0, dscope)
				if amb_bf_db >= 0:
					var db_kept: Array = []
					for u_db in d_cands:
						if sim.bf_of(int(u_db["col"]), int(u_db["row"])) == amb_bf_db:
							db_kept.append(u_db)
					d_cands = db_kept
				if d_cands.is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				# 上链前已选好目标（敲诈 / 烟幕弹等）：直接结算，不再让玩家点第二次。
				# 之前这个分支漏了 prechain 消费，导致「点一次目标 → 上链 → 又要求点一次」。
				if sim._prechain_target >= 0 and sim._prechain_kind == "debuff_s" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "debuff_s", -1, sim._prechain_target, {
						"n": int(op.get("n", 0)), "spell": true, "domain": ddom,
						"scope": dscope, "floor": int(op.get("floor", 0)), "src_cid": cid,
						"then_predict": bool(op.get("then_predict", false)),
						"then_predict_n": int(op.get("then_predict_n", 1)),
					})
					continue
				sim.pending_target = {"side": s, "kind": "debuff_s", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 0)),
					"domain": ddom, "scope": dscope, "floor": int(op.get("floor", 0)),
					"then_predict": bool(op.get("then_predict", false)),
					"then_predict_n": int(op.get("then_predict_n", 1))}
				if amb_bf_db >= 0:
					sim.pending_target["only_bf"] = amb_bf_db
				var fl_note := "（不低于 %d）" % int(op.get("floor", 1)) \
					if int(op.get("floor", 0)) > 0 else ""
				sim.log_line("%s「%s」：选择一名%s单位，使其本回合 [S]-%d%s" % [
					sim.side_name(s), sim.card_name(cid),
					"敌方" if dscope == "enemy" else ("友方" if dscope == "own" else "任意"),
					int(op.get("n", 0)), fl_note], "sys")
			"stun":
				# 「眩晕一名单位」（使其本回合内无法造成战斗伤害）
				var who := String(op.get("who", "enemy"))
				var amb_bf_st := int(sim.pending_spell.get("ambush_bf", -1)) \
					if bool(sim.pending_spell.get("from_ambush", false)) else -1
				var st_cands = sim._spell_targets(s, bool(op.get("bf_only", false)), 0, who)
				if amb_bf_st >= 0:
					var st_kept: Array = []
					for u_st in st_cands:
						if sim.bf_of(int(u_st["col"]), int(u_st["row"])) == amb_bf_st:
							st_kept.append(u_st)
					st_cands = st_kept
				if st_cands.is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "stun_s" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "stun_s", -1, sim._prechain_target, sim._prechain_extra)
				else:
					sim.pending_target = {"side": s, "kind": "stun_s", "src_uid": -1,
						"cid": cid, "spell": true, "scope": who,
						"bounce_if_stunned": bool(op.get("bounce_if_stunned", false))}
					if amb_bf_st >= 0:
						sim.pending_target["only_bf"] = amb_bf_st
					sim.log_line("%s「%s」：选择一名%s单位，眩晕它%s" % [
						sim.side_name(s), sim.card_name(cid),
						"敌方" if who == "enemy" else "任意",
						"（已眩晕则改为返回手牌）" \
							if bool(op.get("bounce_if_stunned", false)) else ""], "sys")
			"destroy":
				# 「摧毁一名战力低于 X 的单位」（友/敌可选）
				var maxm := int(op.get("max_might", 0))
				var scope := String(op.get("scope", "enemy"))
				if sim._spell_targets(s, bool(op.get("bf_only", true)), maxm, scope).is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "destroy_unit" \
						and not sim._prechain_consumed \
						and int(op.get("coin_if_enemy", 0)) == 0 \
						and int(op.get("coin_if_own", 0)) == 0 \
						and int(op.get("trash_replay_if_might_le", 0)) == 0:
					sim._prechain_consumed = true
					sim._do_target(s, "destroy_unit", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "destroy_unit", "src_uid": -1,
					"cid": cid, "spell": true, "max_might": maxm, "scope": scope,
					"bf_only": bool(op.get("bf_only", true)),
					"coin_if_enemy": int(op.get("coin_if_enemy", 0)),
					"coin_if_own": int(op.get("coin_if_own", 0)),
					# UNL 第 14 批：涌泉之恨的「≤3[S] → 从废牌堆重播」
					"trash_replay_if_might_le": int(op.get("trash_replay_if_might_le", 0)),
					"trash_replay_cost": op.get("trash_replay_cost", {"power_any": 1})}
				sim.log_line("%s「%s」：选择一名%s单位摧毁它%s" % [
					sim.side_name(s), sim.card_name(cid), "敌方" if scope == "enemy" else "",
					("（战力低于 %d）" % maxm) if maxm > 0 else ""], "sys")
			"each_player_destroy_unit":
				# 清理门户（跳水，法术）：每名玩家选择并摧毁自己的一名单位。
				# 人类侧弹出选单位浮层；AI 侧自动弃最弱单位。
				sim._begin_cleanup_destroy(s, cid)
			"add":
				# 「[获得]N 点法力 / 符能」
				sim.add_resource(s, int(op.get("energy", 0)), int(op.get("power", 0)),
					String(op.get("domain", "")))
			"predict":
				sim.EFFECT_OPS.predict(sim, s, cid, op)
			"burn":
				sim.EFFECT_OPS.burn(sim, s, cid, op)
			"buff_ally_all":
				# 「给予所有友方单位本回合 [S]+N」（不需要选目标）
				var nn := int(op.get("n", 0))
				var cnt := 0
				for u in sim.units:
					if int(u["side"]) == s:
						u["buff_s"] = int(u.get("buff_s", 0)) + nn
						cnt += 1
				sim.log_line("%s「%s」：%d 名友方单位本回合 [S]+%d" % [
					sim.side_name(s), sim.card_name(cid), cnt, nn], "good")
			"damage_all_units_bf":
				sim.EFFECT_OPS.damage_all_units_bf(sim, s, cid, op)
			"reinforce":
				# 增援：看顶 N 张，可放逐其中一名单位并减费打出，其余回收。
				var rf_deck: Array = sim.ps[s]["deck"]
				if rf_deck.is_empty():
					sim.log_line("「%s」：主牌堆为空 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var rf_n := mini(int(op.get("n", 5)), rf_deck.size())
				var rf_top: Array = []
				for _rf_i in range(rf_n):
					rf_top.append(String(rf_deck.pop_back()))
				var rf_opts: Array = []
				var rf_acts: Array = []
				for rf_cid_v in rf_top:
					var rf_cid := String(rf_cid_v)
					if not sim._is_unit_card(rf_cid):
						continue
					rf_opts.append("放逐并减费打出「%s」" % sim.card_name(rf_cid))
					var rf_others: Array = rf_top.duplicate()
					rf_others.erase(rf_cid)
					rf_acts.append({"type": "reinforce_play", "cid": rf_cid,
						"others": rf_others, "discount": int(op.get("discount", 5))})
				rf_opts.append("不打出（全部回收）")
				rf_acts.append({"type": "reinforce_skip", "cards": rf_top})
				sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
					"options": rf_opts, "option_actions": rf_acts,
					"title": "增援：查看牌堆顶 %d 张" % rf_n}
				sim.log_line("%s「%s」：查看牌堆顶 %d 张，可放逐一名单位并减费打出" % [
					sim.side_name(s), sim.card_name(cid), rf_n], "sys")
			"deny_spell_damage":
				# 坚毅不倒：本回合内所有法术或技能的伤害被无效化。
				sim.deny_spell_damage_turn = sim.turn
				sim.log_line("%s「%s」：本回合内所有法术或技能的伤害被无效化" % [
					sim.side_name(s), sim.card_name(cid)], "gold")
			"sanctify":
				# 圣裁之刻：每名玩家保留 2 单位 / 2 装备 / 2 符文 / 2 手牌，其余回收。
				for sd_s in [s, 1 - s]:
					sim._sanctify_side(sd_s)
			"guillotine":
				# 诺克萨斯断头台：选择一名单位，本回合下次受到伤害时摧毁；
				# [鼓舞]（本回合已打出过其他牌）→ 改为立即摧毁。
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if int(sim.plays_this_turn[s]) >= 2:
					sim.pending_target = {"side": s, "kind": "destroy_unit", "src_uid": -1,
						"cid": cid, "spell": true, "scope": "any"}
					sim.log_line("%s「%s」：[鼓舞] 已发动 → 立即摧毁所选单位" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "death_mark", "src_uid": -1,
						"cid": cid, "spell": true, "scope": "any"}
					sim.log_line("%s「%s」：所选单位本回合下次受到伤害时被摧毁" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"split_damage":
				# 灼热焦土：选择一处战场，把 N 点伤害分摊到该处单位上。
				var sd_opts: Array = []
				var sd_acts: Array = []
				var sd_scored: Array = []
				for sd_bf in [0, 1]:
					var sd_foes := 0
					var sd_any := false
					for sd_u in sim.units:
						if sim.bf_of(int(sd_u["col"]), int(sd_u["row"])) != sd_bf:
							continue
						sd_any = true
						if int(sd_u["side"]) != s:
							sd_foes += 1
					if sd_any:
						sd_scored.append({"bf": sd_bf, "foes": sd_foes})
				# AI / 默认顺序：敌方单位多的战场优先。
				sd_scored.sort_custom(func(a, b): return int(a["foes"]) > int(b["foes"]))
				for sd_e in sd_scored:
					var sd_bf := int((sd_e as Dictionary)["bf"])
					sd_opts.append("战场 %s" % sim.bf_label(sd_bf))
					sd_acts.append({"type": "split_bf", "bf": sd_bf,
						"n": int(op.get("n", 5)), "cid": cid})
				if sd_opts.is_empty():
					sim.log_line("「%s」：战场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
					"src_uid": -1, "options": sd_opts, "option_actions": sd_acts,
					"title": "灼热焦土：选择分摊伤害的战场"}
			"barrage":
				# 弹幕时间：支付任意数量 [C] → 对一处战场上的所有敌方单位造成等量伤害。
				var bar_avail = sim.available_power(s, "") + sim.available_coin_power(s)
				if bar_avail <= 0:
					sim.log_line("「%s」：没有可支付的符能 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var bar_opts: Array = []
				var bar_acts: Array = []
				for bar_x in range(1, bar_avail + 1):
					bar_opts.append("支付 %d [A]" % bar_x)
					bar_acts.append({"type": "barrage_x", "n": bar_x, "cid": cid})
				sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
					"options": bar_opts, "option_actions": bar_acts,
					"title": "弹幕时间：选择要支付的符能数量"}
				sim.log_line("%s「%s」：选择支付任意数量 [A]（最多 %d）" % [
					sim.side_name(s), sim.card_name(cid), bar_avail], "sys")
			"damage_all_enemies_bf", "damage_all_enemies_combat":
				# 对一处战场 / 战斗中所有敌方单位各造成 N 点伤害
				var dae_n := int(op.get("n", 0))
				var dae_bf := -1
				if name == "damage_all_enemies_combat":
					# 加农炮幕：只打「战斗中」的敌方，不波及另一处战场。
					if not sim.pending_combat_showdown.is_empty():
						dae_bf = int(sim.pending_combat_showdown.get("bf", -1))
					if dae_bf < 0:
						sim.log_line("「%s」：当前没有战斗 → 效果空放" % sim.card_name(cid), "sys")
						continue
				var dae_hit := 0
				for u in sim.units.duplicate():
					if int(u["side"]) == s:
						continue
					var u_bf = sim.bf_of(int(u["col"]), int(u["row"]))
					if u_bf == -1:
						continue
					if dae_bf >= 0 and u_bf != dae_bf:
						continue
					u["damage"] = int(u["damage"]) + dae_n
					dae_hit += 1
					if sim._lethal_or_replacement(u):
						sim.kill_unit(u)
				sim.log_line("%s「%s」：对%s所有敌方单位各造成 %d 点伤害（%d 名）" % [
					sim.side_name(s), sim.card_name(cid),
					("战斗中" if dae_bf >= 0 else "战场上"), dae_n, dae_hit], "bad")
			"move_unit":
				# 移动一名单位（魅惑妖术：移动一名敌方单位）。目标可来自基地或战场；
				# 落点由施法者选择，不强制回基地：上链前选好目标后，第二段调用 _offer_move_dest。
				var mv_scope := String(op.get("scope", "any"))
				var mv_bf_only := bool(op.get("bf_only", false))
				if sim._prechain_kind == "move_unit" and sim._prechain_target >= 0 \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					if not sim.unit_by_id(sim._prechain_target).is_empty():
						sim._offer_move_dest(s, cid, sim._prechain_target, true)
						continue
				if sim._spell_targets(s, mv_bf_only, 0, mv_scope).is_empty():
					sim.log_line("「%s」：没有符合条件的单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_unit", "src_uid": -1,
					"cid": cid, "spell": true, "scope": mv_scope, "bf_only": mv_bf_only}
				sim.log_line("%s「%s」：选择一名%s单位移动" % [
					sim.side_name(s), sim.card_name(cid),
					"敌方" if mv_scope == "enemy" else ("友方" if mv_scope == "own" else "")], "sys")
			"move_then_mutual":
				# 猛龙摆尾 ogn-258：移动一名敌方单位（终点由施法者按效果移动 355.4.a 选择），
				# 然后在终点处选另一名敌方单位与被移动者互伤。
				if sim._spell_targets(s, true, 0, "enemy").is_empty():
					sim.log_line("「%s」：战场上没有敌方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_mutual_first", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名敌方战场单位移动" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"move_ready":
				# 驭风而行：先选一名友方单位（需有可移动落点），再选落点；移动后变活跃。
				# 落点按效果移动 355.4.a：不要求 [游走]，战场 → 任意另一处战场均可。
				var any_mv := false
				for u in sim.units:
					if int(u["side"]) == s \
							and not sim.effect_move_cells(int(u["uid"])).is_empty():
						any_mv = true
						break
				if not any_mv:
					sim.log_line("「%s」：没有可移动的友方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_ready", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名友方单位移动，然后令其变为活跃" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"opponent_top_play":
				sim.EFFECT_OPS.opponent_top_play(sim, s, cid, op)
			"bounce_each":
				# 飓风席卷：从下一名玩家开始，每名玩家可选择弹回一名战场单位
				if sim._spell_targets(s, true, 0, "any").is_empty():
					sim.log_line("「%s」：战场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim._start_bounce_each(s, cid)
			"flow":
				# 两种含义按 flow 字段区分：
				#   {"op":"flow","flow":"<FLOWS 里的 id>"} → 声明式效果流程
				#   {"op":"flow"}（无 id 或 id 不存在）  → 卡面「[流转]」说明
				var fl_id := String(op.get("flow", ""))
				if sim.EffectFlow.has_flow(fl_id):
					sim.EffectFlow.start(sim, s, fl_id, {"uid": -1, "cid": cid})
				else:
					sim.log_line("%s「%s」：具 [流转] 能力，可支付流转费用从废牌堆打出" % [
						sim.side_name(s), sim.card_name(cid)], "gold")
			"return_hand":
				# 「让一名单位从你的废牌堆返回其所属的手牌」（可指定多张）
				var tr2: Array = sim.ps[s]["trash"]
				if tr2.is_empty():
					sim.log_line("「%s」：废牌堆为空 → 无牌可取" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "trash_to_hand", "src_uid": -1,
					"cid": cid, "spell": true, "options": tr2.duplicate()}
				sim.log_line("%s「%s」：从废牌堆选择 1 张返回手牌" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"damage_marked":
				# 莫甘娜：对一名单位造成其已标记伤害数值的伤害
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "damage_marked" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "damage_marked", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "damage_marked", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名单位，造成等同于其已标记伤害的伤害" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"destroy_gear":
				sim.EFFECT_OPS.destroy_gear(sim, s, cid, op)
			"trash_play_unit_free":
				# 披尾女族长：从废牌堆选一名单位打出（无视费用）
				var tr: Array = sim.ps[s]["trash"]
				var opts: Array = []
				# 「强行复活」：上限不写死，而取本张牌额外费用所摧毁友方单位的费用
				var dc_lim: Dictionary = sim.last_play_extra.get("destroyed_cost", {})
				var use_dc := bool(op.get("use_destroyed_cost", false)) \
					and not dc_lim.is_empty()
				for tcid in tr:
					var tc := String(tcid)
					if not sim._is_unit_card(tc):
						continue
					var tc2: Dictionary = sim.cards.get(tc, {})
					if int(tc2.get("energy", 0)) > int(op.get("max_energy", 3)):
						continue
					if int(tc2.get("power", 0)) > int(op.get("max_power", 99)):
						continue
					if use_dc and (int(tc2.get("energy", 0)) > int(dc_lim.get("energy", 0)) \
							or int(tc2.get("power", 0)) > int(dc_lim.get("power", 0))):
						continue
					opts.append(tc)
				if opts.is_empty():
					sim.log_line("「%s」：废牌堆里没有符合条件的单位 → 跳过" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "trash_play_free", "src_uid": -1,
					"cid": cid, "options": opts}
				sim.log_line("%s「%s」：从废牌堆选择 1 名单位打出（无视费用）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"banish_unit":
				# 梅尔：放逐战场上不高于 N[S] 的敌方单位
				var cands = sim._spell_targets(s, true, int(op.get("max_might", 0)), "enemy")
				if cands.is_empty():
					sim.log_line("「%s」：无合法目标 → 跳过" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "banish_unit" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "banish_unit", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "banish_unit", "src_uid": -1,
					"cid": cid, "spell": true, "bf_only": bool(op.get("bf_only", true)),
					"max_might": int(op.get("max_might", 0))}
				sim.log_line("%s「%s」：选择一名敌方单位将其放逐" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"ready_no_move":
				# 气敛神聚：让一名友方单位变活跃，但其本回合无法移动。
				if sim._spell_targets(s, false, 0, "own").is_empty():
					sim.log_line("「%s」：没有友方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "ready_unit", "src_uid": -1,
					"cid": cid, "spell": true, "no_move": true}
				sim.log_line("%s「%s」：选择一名友方单位变为活跃（本回合无法移动）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"ready_unit":
				# 表里杀缭乱：让一名单位变为活跃
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "ready_unit" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "ready_unit", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "ready_unit", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名单位令其变为活跃" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"bounce_group":
				# 不和箴言：把若干敌方单位返回手牌（总计战力 ≤ N）
				var grp = sim._pick_group_by_total_might(s, String(op.get("domain", "")),
					int(op.get("max_total_might", 5)))
				if grp.is_empty():
					sim.log_line("「%s」：无合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				for g2 in grp:
					sim._bounce_to_hand(g2)
			"banish_hand_and_trash":
				# 无尽秘藏：放逐你的手牌和废牌堆里的卡牌
				var p: Dictionary = sim.ps[s]
				var h: Array = p["hand"]
				var tr: Array = p["trash"]
				var n := h.size() + tr.size()
				for c2 in h:
					(sim.banished[s] as Array).append(String(c2))
				for c2 in tr:
					(sim.banished[s] as Array).append(String(c2))
				h.clear()
				tr.clear()
				sim.log_line("%s「%s」：放逐手牌与废牌堆共 %d 张" % [
					sim.side_name(s), sim.card_name(cid), n], "bad")
			# ---------- RAD（辉耀群星）法术 op ----------
			"move_moved_enemy":
				# 海妖之歌 [反应]：移动一名本回合内移动过的敌方单位
				var cands := []
				for u in sim.units:
					if int(u["side"]) != s and int(u.get("move_count", 0)) > 0:
						cands.append(int(u["uid"]))
				if cands.is_empty():
					sim.log_line("%s「%s」：没有本回合移动过的敌方单位 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_enemy", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名本回合移动过的敌方单位，令其移动" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"bomb_recycle_arm":
				# 海克斯爆破雷区 [迅捷]：摧毁任意数量友方「炸弹」；回合结束时同数量「炸弹」部署到单一战场
				var total := 0
				for b in range(sim.deployed.size()):
					total += sim.bomb_count(s, b)
				if total == 0:
					sim.log_line("%s「%s」：场上没有友方「炸弹」→ 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim.pending_target = {"side": s, "kind": "bomb_count", "src_uid": -1,
					"cid": cid, "spell": true, "n": total, "options": [0, 1]}
				sim.log_line("%s「%s」：选择要摧毁的友方「炸弹」数量（上限 %d）" % [
					sim.side_name(s), sim.card_name(cid), total], "sys")
			"assault_equal_might":
				# 乱殴 [迅捷]：给予一名单位本回合等同于其战力的[强攻]
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("%s「%s」：没有单位 → 法术空放" % [sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim.pending_target = {"side": s, "kind": "assault_equal", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名单位，给予其本回合等同于其战力的[强攻]" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"choice_damage_or_gear":
				# 葬身沙海 [迅捷]：选择 → 对战场单位 4 伤 / 摧毁一件装备
				var has_unit = not sim._spell_targets(s, true, 0, "any").is_empty()
				var has_gear = not sim._pick_gear_to_destroy(s).is_empty()
				if not has_unit and not has_gear:
					sim.log_line("%s「%s」：没有可选目标 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim.pending_target = {"side": s, "kind": "choice_dmg_or_gear", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 4))}
				sim.log_line("%s「%s」：选择效果 —— ①对战场单位造成 %d 点伤害 ②摧毁一件装备" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 4))], "sys")
			"move_ally_then_bomb":
				# 定点爆破 [迅捷]：移动一名友方单位 → 一个「炸弹」部署到一处战场
				var allies := []
				for u in sim.units:
					if int(u["side"]) == s:
						allies.append(int(u["uid"]))
				if allies.is_empty():
					sim.log_line("%s「%s」：没有友方单位可移动 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_ally_bomb", "src_uid": -1,
					"cid": cid, "spell": true, "options": allies}
				sim.log_line("%s「%s」：选择一名友方单位移动（随后部署「炸弹」）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"move_ally_open_bf":
				# 恶魔魅影 [待命][游走]：选择友方单位 → 移动到开放战场，或获得本回合[游走]
				var allies := []
				for u in sim.units:
					if int(u["side"]) == s:
						allies.append(int(u["uid"]))
				if allies.is_empty():
					sim.log_line("%s「%s」：没有友方单位 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_ally_open", "src_uid": -1,
					"cid": cid, "spell": true, "options": allies}
				sim.log_line("%s「%s」：选择一名友方单位（移动到开放战场或获得[游走]）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"destroy_gear_then_coin":
				# 无法拒绝的提议：摧毁一件装备 → 其控制者打出休眠「金币」
				# 人类且有多件候选时自己选（卡面「摧毁一件装备」不限定敌我）。
				var tg: Dictionary = {}
				if sim._prechain_gear_uid >= 0:
					tg = sim._any_gear_by_uid(sim._prechain_gear_uid)
				var any_gears = sim._all_gears_for_scope(s, "any")
				if tg.is_empty() and sim._human_controls(s) and any_gears.size() > 1 \
						and sim.pending_target.is_empty():
					var dgc_opts: Array = []
					var dgc_acts: Array = []
					for g_v in any_gears:
						var g: Dictionary = g_v
						dgc_opts.append("摧毁「%s」（%s）" % [
							sim.card_name(String(g["cid"])),
							sim.side_name(int(g.get("side", 0)))])
						dgc_acts.append({"type": "destroy_gear_then_coin_pick",
							"s": s, "uid": int(g["uid"]), "cid": cid})
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": -1, "title": "无法拒绝的提议：选择要摧毁的装备",
						"options": dgc_opts, "option_actions": dgc_acts}
					sim.log_line("%s「%s」：选择要摧毁的装备（%d 件候选）" % [
						sim.side_name(s), sim.card_name(cid), any_gears.size()], "sys")
					continue
				if tg.is_empty():
					tg = sim._pick_gear_to_destroy(s)
				if tg.is_empty():
					sim.log_line("%s「%s」：没有装备可摧毁 → 效果落空" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim._destroy_gear_then_coin(s, cid, int(tg["uid"]))
			# ---------- SFD（铸魂淬炼）新增 op ----------
			"destroy_gear_draw2":
				# 印爆术：摧毁一件装备，其控制者抽 2 张
				if sim._prechain_gear_uid >= 0 and not sim._any_gear_by_uid(
						sim._prechain_gear_uid).is_empty():
					var pgd: Dictionary = sim._any_gear_by_uid(sim._prechain_gear_uid)
					var pgd_side := int(pgd.get("side", 0))
					sim._destroy_gear_by_uid(sim._prechain_gear_uid)
					sim.draw_cards(pgd_side, 2)
					sim.log_line("%s「%s」：摧毁「%s」→ 其控制者%s抽 2 张" % [
						sim.side_name(s), sim.card_name(cid),
						sim.card_name(String(pgd.get("cid", ""))),
						sim.side_name(pgd_side)], "good")
					continue
				var gopts: Array = []
				var guids: Array = []
				for gs2 in range(2):
					for g2 in (sim.gear[gs2] as Array):
						gopts.append(String(g2["cid"]))
						guids.append(int(g2["uid"]))
				for g2d in sim._all_gears_for_scope(s, "any"):
					if guids.has(int((g2d as Dictionary).get("uid", -1))):
						continue
					gopts.append(String((g2d as Dictionary).get("cid", "")))
					guids.append(int((g2d as Dictionary).get("uid", -1)))
				if gopts.is_empty():
					sim.log_line("「%s」：场上没有装备 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "destroy_gear_draw2",
					"src_uid": -1, "cid": cid, "spell": true,
					"options": gopts, "option_uids": guids}
				sim.log_line("%s「%s」：选择一件装备摧毁，其控制者抽 2 张" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"return_gear_hand":
				# 紧急召回：一件装备返回其所属手牌
				if sim._prechain_gear_uid >= 0 and not sim._any_gear_by_uid(
						sim._prechain_gear_uid).is_empty():
					sim._return_gear_to_hand(sim._prechain_gear_uid)
					continue
				var gopts2: Array = []
				var guids2: Array = []
				for gs3 in range(2):
					for g3 in (sim.gear[gs3] as Array):
						gopts2.append(String(g3["cid"]))
						guids2.append(int(g3["uid"]))
				for g3d in sim._all_gears_for_scope(s, "any"):
					if guids2.has(int((g3d as Dictionary).get("uid", -1))):
						continue
					gopts2.append(String((g3d as Dictionary).get("cid", "")))
					guids2.append(int((g3d as Dictionary).get("uid", -1)))
				if gopts2.is_empty():
					sim.log_line("「%s」：场上没有装备 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "return_gear_hand",
					"src_uid": -1, "cid": cid, "spell": true,
					"options": gopts2, "option_uids": guids2}
				sim.log_line("%s「%s」：选择一件装备返回其所属手牌" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"buff_s_per_enemy_here":
				# 矢志不退：友方战场单位本回合 [S]+N × 此处敌方单位数
				var allies_b: Array = []
				for u in sim.units:
					if int(u["side"]) == s and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
						allies_b.append(int(u["uid"]))
				if allies_b.is_empty():
					sim.log_line("「%s」：没有友方战场单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "buff_s_per_enemy",
					"src_uid": -1, "cid": cid, "spell": true,
					"n": int(op.get("n", 0)), "options": allies_b}
				sim.log_line("%s「%s」：选择一名友方战场单位，使其本回合 [S]+%d × 此处敌方单位数" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 0))], "sys")
			"mass_active_entry":
				# 丛林伏击：本回合友方单位均以活跃状态进场
				sim.mass_active_entry[s] = true
				sim.log_line("%s「%s」：本回合友方单位均以活跃状态进场" % [
					sim.side_name(s), sim.card_name(cid)], "good")
			"spawn_coin":
				sim.EFFECT_OPS.spawn_coin(sim, s, cid, op, true)
			"attach_or_detach_draw":
				# 取放自如：为一名单位贴附/卸除一件装备；抽 1（声明式流程）
				sim.log_line("%s「%s」：选择一件装备贴附或卸除（随后抽 1）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
				sim.EffectFlow.start(sim, s, "sfd011_attach_or_detach", {"cid": cid})
			# ---------- 宇宙卡池补充 op（ExtraEffects） ----------
			"set_base_might":
				# 龙化：指定一名单位，其本回合基础战力变为 N
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "set_base", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 5))}
				sim.log_line("%s「%s」：选择一名单位，其本回合基础战力变为 %d" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 5))], "sys")
			"destroy_below_chosen_friendly":
				# 公开处刑：选择一名友方单位 → 摧毁一名战力低于它的敌方单位
				if sim._spell_targets(s, false, 0, "own").is_empty():
					sim.log_line("「%s」：没有友方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "destroy_below_ally", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名友方单位作为参照" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"promising_future":
				# 光明未来：看顶 5 / 放逐 1 / 其余回收 → 双方免费打出。
				sim._start_promising_future(s, cid)
			"ready_many":
				# 加速之门：让最多 N 个单位/装备/符文变为活跃。人类逐个选择，AI 自动取最优。
				var limit := int(op.get("n", 4))
				if sim._human_controls(s) and sim.ui_reactions:
					if sim.begin_ready_object_pick(s, limit,
							"加速之门 · 选择最多 %d 个单位/装备/符文变为活跃" % limit,
							-1, false):
						continue
					sim.log_line("%s「%s」：没有休眠的物体 → 效果落空" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				var done = sim._auto_ready_best(s,
					sim._ready_object_candidates(s, -1, false), limit)
				sim.sync_rune_counters(s)
				sim.log_line("%s「%s」：%d 个物体变为活跃状态" % [
					sim.side_name(s), sim.card_name(cid), done], "good")
			"enemy_hand_recycle_calm":
				# 力量箴言 / 暗中破坏：对手展示手牌 → 你指定一张符合筛选的牌 → 对手将其回收
				# 筛选：domain = 指定领域（力量箴言）；filter = "non_unit"（暗中破坏）。
				var foeh: Array = sim.ps[1 - s]["hand"]
				# 规则是「展示手牌」——即使没有合法候选，viewer 也已经看到了整手牌。
				sim.mark_hand_revealed(s, 1 - s)
				var opts_c: Array = []
				var dom_c := String(op.get("domain", ""))
				var filter_c := String(op.get("filter", ""))
				for hc in foeh:
					var hc_d: Dictionary = sim.cards.get(String(hc), {})
					# 多色卡的 power_domain 是 "a|b" 键 → 用 domains 判「是否具有该领域」。
					if dom_c != "" and not sim.card_has_domain(hc_d, dom_c):
						continue
					if filter_c == "non_unit" and sim.primary_type(hc_d) == sim.CT_UNIT:
						continue
					opts_c.append(String(hc))
				if opts_c.is_empty():
					# 展示手牌本身是规则的一部分：即使没有可指定的牌，
					# 也把整手牌名写进战报，别让玩家觉得「什么都没看到就落空」。
					var fh_names: Array = []
					for hc in foeh:
						fh_names.append(sim.card_name(String(hc)))
					sim.log_line("「%s」：对手展示手牌（%s）——没有非单位牌可指定，全部暗置，效果落空" % [
						sim.card_name(cid),
						"、".join(fh_names) if not fh_names.is_empty() else "空手牌"], "sys")
					# 维护者 2026-12-01：看牌弹窗必须出现——「展示手牌」是法的无条件部分，
					# 哪怕对手手牌全是单位（一张都丢不了）也要摊开给玩家看。
					# 挂 options=[] 的待决 → UI 画整手揭示网格（不符合的牌灰显=暗置），
					# 玩家点「知道了」走 cancel_target 收尾，不卡结算链。
					# 仅人类侧 + 有 UI 时有意义：无头/AI 侧保持原样直接结算，避免训练卡死。
					if not sim._ai_side_of(s) and sim.ui_reactions and not foeh.is_empty():
						sim.pending_target = {"side": s, "kind": "enemy_hand_recycle",
							"src_uid": -1, "cid": cid, "spell": true, "foe": 1 - s,
							"options": [], "reveal": foeh.duplicate(),
							"filter": filter_c, "no_pick": true, "no_pick_done": true}
					continue
				sim.pending_target = {"side": s, "kind": "enemy_hand_recycle",
					"src_uid": -1, "cid": cid, "spell": true, "foe": 1 - s,
					"options": opts_c,
					# 规则是「展示手牌」：把整手快照一并交给 UI，
					# 让玩家看全对手手牌后再指定，而不是只看到筛选后的那几张。
					"reveal": foeh.duplicate(), "filter": filter_c}
				sim.log_line("%s「%s」：对手展示 %d 张手牌，由你指定其中 1 张回收" % [
					sim.side_name(s), sim.card_name(cid), foeh.size()], "sys")
			"destroy_domain":
				# 团结箴言：摧毁一个具有指定领域（默认混沌 [P]）的敌方单位或装备
				var dom_x := String(op.get("domain", "chaos"))
				var cands_x: Array = []
				for u in sim.units:
					if int(u["side"]) == s:
						continue
					if sim.card_has_domain(u.get("card", {}), dom_x):
						cands_x.append(u)
				if not cands_x.is_empty():
					sim.pending_target = {"side": s, "kind": "destroy_unit", "src_uid": -1,
						"cid": cid, "spell": true, "scope": "enemy", "max_might": 0,
						"domain": dom_x}
					sim.log_line("%s「%s」：选择一名具有 [%s] 的敌方单位摧毁" % [
						sim.side_name(s), sim.card_name(cid), sim.domain_label(dom_x)], "sys")
				else:
					var gx: Dictionary = {}
					for g in (sim.gear[1 - s] as Array):
						var gd0: Dictionary = sim.cards.get(String((g as Dictionary).get("cid", "")), {})
						var gdm := String(gd0.get("power_domain", ""))
						if gdm == dom_x or (gd0.get("domains", []) as Array).has(dom_x):
							gx = g
							break
					if gx.is_empty():
						sim.log_line("「%s」：敌方没有具有 [%s] 的单位或装备 → 效果落空" % [
							sim.card_name(cid), sim.domain_label(dom_x)], "sys")
					else:
						sim.log_line("%s「%s」：摧毁具有 [%s] 的敌方装备「%s」" % [
							sim.side_name(s), sim.card_name(cid), sim.domain_label(dom_x),
							sim.card_name(String(gx["cid"]))], "bad")
						sim._destroy_gear_by_uid(int(gx["uid"]))
			"echo_strike":
				# 回音击：选择一处你控制的战场 → 再选择一名其他位置的友方单位
				var ctrl_opts: Array = []
				for b in range(2):
					if int(sim.control[b]) == s:
						ctrl_opts.append(b)
				if ctrl_opts.is_empty():
					sim.log_line("「%s」：你没有控制的战场 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "echo_bf", "src_uid": -1,
					"cid": cid, "spell": true, "options": ctrl_opts,
					"title": "选择一处你控制的战场"}
				sim.log_line("%s「%s」：选择一处你控制的战场" % [sim.side_name(s), sim.card_name(cid)], "sys")
			"move_enemy_to_own_bf":
				# 奥义！影缚：把一名敌方单位移动到一处你有单位的战场
				if sim._spell_targets(s, true, 0, "enemy").is_empty():
					sim.log_line("「%s」：战场上没有敌方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_enemy_own_bf", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名敌方单位，将其移动到一处你有单位的战场" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"peek_pick_trash":
				# 奥义！雷铠：查看牌库顶 N 张，可指定一张入手，其余置入废牌堆
				var deck_p2: Array = sim.ps[s]["deck"]
				var take_p2 := mini(int(op.get("n", 3)), deck_p2.size())
				if take_p2 <= 0:
					sim.log_line("「%s」：主牌堆为空 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var popts2: Array = []
				for pi in range(deck_p2.size() - take_p2, deck_p2.size()):
					popts2.append(String(deck_p2[pi]))
				sim.pending_target = {"side": s, "kind": "peek_pick_trash", "src_uid": -1,
					"cid": cid, "spell": true, "options": popts2, "take": take_p2}
				sim.log_line("%s「%s」：查看主牌堆顶 %d 张，可选择 1 张加入手牌，其余置入废牌堆" % [
					sim.side_name(s), sim.card_name(cid), take_p2], "sys")
			"trash_to_hand_any":
				# 往日阴影：让最多 N 名单位从任意废牌堆返回其所属手牌
				var popts3: Array = []
				for sd in range(2):
					for tcid in (sim.ps[sd]["trash"] as Array):
						if sim._is_unit_card(String(tcid)):
							popts3.append(String(tcid))
				if popts3.is_empty():
					sim.log_line("「%s」：任意废牌堆都没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "trash_to_hand_any", "src_uid": -1,
					"cid": cid, "spell": true, "options": popts3,
					"n": int(op.get("n", 2))}
				sim.log_line("%s「%s」：从任意废牌堆选择单位返回其所属手牌（最多 %d 名）" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 2))], "sys")
			"prevent_damage":
				# 忍法！气合盾：选择一名单位，抵挡其本回合将受到的 N 点伤害
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "prevent_damage", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 7))}
				sim.log_line("%s「%s」：选择一名单位，抵挡其本回合将受到的 %d 点伤害" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 7))], "sys")
			"temp_empower":
				# 念化盈虚：强化一名单位（回合结束解除）/ 解除一名单位的强化（回合结束恢复）
				var dir_te := int(op.get("dir", 1))
				var any_te := false
				for u in sim.units:
					if dir_te > 0 or sim.is_empowered(u):
						any_te = true
						break
				if not any_te:
					sim.log_line("「%s」：没有合法目标 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s,
					"kind": "temp_empower_up" if dir_te > 0 else "temp_empower_down",
					"src_uid": -1, "cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名单位%s" % [sim.side_name(s), sim.card_name(cid),
					"强化（回合结束时解除）" if dir_te > 0 else "解除其强化（回合结束时恢复）"], "sys")
			# ---------- SFD 第 2 批（法术） ----------
			"ready_all_units":
				sim.EFFECT_OPS.ready_all_units(sim, s, cid, op)
			"draw_per_strong":
				var dps_n := 0
				for u in sim.units:
					if int(u["side"]) == s and sim._eff_might(u) >= 5:
						dps_n += 1
				sim.draw_cards(s, dps_n)
				sim.log_line("%s「%s」：强力单位 %d 名 → 抽 %d 张" % [
					sim.side_name(s), sim.card_name(cid), dps_n, dps_n], "good")
			"buff_tag_s":
				var btag := String(op.get("tag", "Mech"))
				var bn := int(op.get("n", 1))
				var bcnt := 0
				for u in sim.units:
					if int(u["side"]) != s:
						continue
					var tags_u: Array = ((u.get("card", {}) as Dictionary).get("tags", [])) as Array
					if tags_u.has(btag):
						u["buff_s"] = int(u.get("buff_s", 0)) + bn
						bcnt += 1
				sim.log_line("%s「%s」：%d 名[%s]单位本回合 [S]+%d" % [
					sim.side_name(s), sim.card_name(cid), bcnt, btag, bn], "good")
			"buff_s_group":
				var gcnt := int(op.get("count", 2))
				var gn := int(op.get("n", 0))
				var gscope := String(op.get("scope", "own"))
				var gcands = sim._spell_targets(s, false, 0, gscope)
				gcands.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
				var gdone := 0
				for gu2 in gcands:
					if gdone >= gcnt:
						break
					gu2["buff_s"] = int(gu2.get("buff_s", 0)) + gn
					gdone += 1
				sim.log_line("%s「%s」：%d 名单位本回合 [S]+%d" % [
					sim.side_name(s), sim.card_name(cid), gdone, gn], "good")
			"sand_soldiers_per_gear":
				# 第一段：你每控制一件武装，便打出一名 2[S] 黄沙士兵。
				var ssn := 0
				for _g5 in (sim.gear[s] as Array):
					sim._spawn_token(s, 2, "黄沙士兵")
					ssn += 1
				# FAQ 93：「然后进行一次」是新的内嵌触发，第一段结算后入链，
				# 对手可响应；有 UI 时人类再真实选择唤醒数量。
				if ssn <= 0:
					sim.log_line("%s「%s」：没有武装 → 不打出黄沙士兵" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				elif sim._use_trigger_chain():
					sim._place_trigger_items([{"owner": s, "cid": cid,
						"kind": "sand_soldiers_ready",
						"payload": {"side": s, "n": ssn}}])
				else:
					sim._resolve_sand_soldiers_ready(s, ssn, cid)
			"bounce_all_units_gear":
				var bu_n := 0
				for u in sim.units.duplicate():
					var owner_u := int(u["side"])
					sim.detach_gear_of(int(u["uid"]))
					sim.units.erase(u)
					if String(u["cid"]) != "":
						(sim.ps[owner_u]["hand"] as Array).append(String(u["cid"]))
					bu_n += 1
				var bg_n := 0
				for sd_g in range(2):
					while not (sim.gear[sd_g] as Array).is_empty():
						var g5: Dictionary = (sim.gear[sd_g] as Array)[0]
						var gcid5 := String(g5["cid"])
						sim._destroy_gear_by_uid(int(g5["uid"]))
						if gcid5 != "coin_token" and sim.cards.has(gcid5):
							(sim.ps[sd_g]["hand"] as Array).append(gcid5)
						bg_n += 1
				# [部署] 在战场上的装备同样返回其控制者手牌（炸弹指示物除外）
				for bf_d in range(sim.deployed.size()):
					for g6 in (sim.deployed[bf_d] as Array).duplicate():
						var dcid6 := String((g6 as Dictionary).get("cid", ""))
						var dside6 := int((g6 as Dictionary).get("side", 0))
						sim.destroy_deployed_gear(g6 as Dictionary)
						if dcid6 != "bomb_token" and sim.cards.has(dcid6):
							(sim.ps[dside6]["hand"] as Array).append(dcid6)
						bg_n += 1
				sim.log_line("%s「%s」：所有单位与装备返回其所属手牌（%d 名单位 / %d 件装备）" % [
					sim.side_name(s), sim.card_name(cid), bu_n, bg_n], "good")
			"retreat_all_bf":
				# 禁军之墙：选择「一处」有友方单位的战场，把该处任意数量友方移回基地。
				# 原型把「任意数量」按全选处理；有多个候选战场时先让玩家选。
				var rt_bfs: Array = []
				for rt_b in range(3 if sim.pit_active else 2):
					if not sim.units_in_bf(s, rt_b).is_empty():
						rt_bfs.append(rt_b)
				if rt_bfs.is_empty():
					sim.log_line("「%s」：没有友方战场单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if rt_bfs.size() == 1:
					sim._retreat_friendly_bf(s, int(rt_bfs[0]), cid)
				else:
					sim.pending_target = {"side": s, "kind": "retreat_bf",
						"src_uid": -1, "cid": cid, "spell": true,
						"options": rt_bfs}
					sim.log_line("%s「%s」：选择一处战场，将该处友方单位移回基地" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"buff_and_debuff":
				# 距破之舞（官方文本）：「让一名单位 [S]+2，另一名单位 [S]-2」——
				# 两个目标都由玩家自由指定（敌我皆可，可含基地单位），且两次「选择单位
				# 作为效果目标」都要触发刀锋舞者传奇。旧实现取战力最高友方/敌方自动结算，
				# 玩家无从选目标、传奇永不触发 → 改为两段 pending_target（对齐 sacrifice 范式）。
				if sim.units.is_empty():
					sim.log_line("「%s」：场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				# 上链前已选好 +N 目标（反应牌 / 普通施放同理）：直接结算第一段。
				if sim._prechain_target >= 0 and sim._prechain_kind == "buff_debuff_plus" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "buff_debuff_plus", -1, sim._prechain_target, sim._prechain_extra)
					continue
				sim.pending_target = {"side": s, "kind": "buff_debuff_plus", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 2))}
				sim.log_line("%s「%s」：选择一名单位获得 [S]+%d" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 2))], "sys")
			"swap_might":
				# 换换乐：同一战场两名单位本回合战力互换。
				# 人类：两步真实选择（任意两名单位、同一战场）；AI：自动取收益最大的一对。
				if sim.ui_reactions and not sim._ai_decides(s):
					sim._chain_open(s, cid, {
						"steps": [
							# 第一步只列出「同战场还有另一名单位」的候选：换换乐必须
							# 成对互换，孤立单位不该出现在第一步里（否则选完第二名无候选）。
							{"kind": "unit", "scope": "any", "bf_only": true,
								"has_same_bf_partner": true,
								"title": "换换乐：选择第一名单位（敌我均可）",
								"hint": "选择要互换战力的一名单位。第一步只能选「同一处战场还有另一名单位」的目标；第二步再选同一战场上的另一名单位。"},
							{"kind": "unit", "scope": "any", "bf_only": true,
								"same_bf_as_first": true,
								"title": "换换乐：选择同一战场的第二名单位（敌我均可）",
								"hint": "只能选择与第一名单位同一处战场上的另一名单位（我方或敌方都可以）；两名单位本回合战力互换。"},
						],
						"then": "swap_might_pair"})
					continue
				var pair_a: Dictionary = {}
				var pair_b: Dictionary = {}
				var best_gain := -999
				for bf_i in range(2):
					for oa in sim.units_in_bf(s, bf_i):
						for eb in sim.units_in_bf(1 - s, bf_i):
							var gain_i = sim._eff_might(oa) - sim._eff_might(eb)
							if gain_i > best_gain:
								best_gain = gain_i
								pair_a = oa
								pair_b = eb
				if pair_a.is_empty() or pair_b.is_empty():
					sim.log_line("「%s」：同一战场没有敌我单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim._swap_might_between(s, pair_a, pair_b, cid)
			# ---------- SFD 第 3 批（法术） ----------
			"sand_soldier_pay_ready":
				# Guards!：打出一名 2[S]「黄沙士兵」；**可以选择**支付 [C] 让其活跃。
				# 人类弹可选；AI 按收益决定（不再「付得起就自动付」）。
				var pre_u = sim.uid_seq
				sim._spawn_token(s, 2, "黄沙士兵")
				var tok_sr = sim.unit_by_id(pre_u)
				var ready_paid := false
				var pd_sr = sim.domain_key_of(sim.cards.get(cid, {}))
				var can_sr = not tok_sr.is_empty() 					and sim._cost_affordable(s, {"power": 1, "domain": pd_sr})
				if (can_sr and (sim._human_controls(s) or sim._policy_controls(s))
						and sim.pending_target.is_empty() and sim.pending_discard.is_empty()
						and sim.pending_peek.is_empty() and sim.pending_counter.is_empty()):
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": int(tok_sr["uid"]),
						"title": "护驾：是否支付 [C] 让黄沙士兵活跃？",
						"options": ["支付 [C] → 活跃", "不支付 → 休眠"],
						"option_actions": [
							{"type": "sand_ready_pay", "s": s,
								"uid": int(tok_sr["uid"]), "cid": cid},
							{"type": "skip"}]}
					sim.log_line("%s「%s」：黄沙士兵可支付 [C] 活跃 → 等待确认" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					sim.changed.emit()
				else:
					# AI：局面还紧、且有可交手目标时才付，别无条件烧符能。
					var enemy_here := false
					for e_sr in sim.units:
						if int(e_sr["side"]) != s 								and sim.bf_of(int(e_sr["col"]), int(e_sr["row"])) >= 0:
							enemy_here = true
							break
					var want_sr = can_sr 						and (sim.win_score() - int(sim.ps[s]["score"]) <= 4) and enemy_here
					if want_sr:
						sim._pay_single(s, {"power": 1, "domain": pd_sr})
						tok_sr["exhausted"] = false
						ready_paid = true
					sim.log_line("%s「%s」：打出一名 2[S]「黄沙士兵」%s" % [
						sim.side_name(s), sim.card_name(cid),
						"（支付 [C] → 活跃）" if ready_paid else "（休眠）"], "good")
			"pull_enemy_to_allies":
				# 诱饵：把一名敌方单位移动到其控制者的其他单位所在的一处位置
				var pulled := 0
				for u in sim.units:
					var u_side_p := int(u["side"])
					if u_side_p == s:
						continue
					var fb_p = sim.bf_of(int(u["col"]), int(u["row"]))
					if fb_p == -1:
						continue
					var dest_p := -1
					for bf_i in range(2):
						if bf_i == fb_p or sim.units_in_bf(u_side_p, bf_i).is_empty():
							continue
						dest_p = bf_i
						break
					if dest_p < 0:
						continue
					if sim._effect_move_to(u, "bf%d" % dest_p):
						pulled += 1
					sim.log_line("%s「%s」：将%s「%s」移到其友军所在的%s" % [
						sim.side_name(s), sim.card_name(cid), sim.side_name(u_side_p),
						sim.card_name(String(u["cid"])), sim.bf_label(dest_p)], "good")
					break
				if pulled == 0:
					sim.log_line("「%s」：没有可移动到友军位置的敌方战场单位 → 法术空放" % [
						sim.card_name(cid)], "sys")
			"mass_gain_play":
				# 集结部队：本回合友方单位被打出时获得 [增益]
				sim.mass_gain_play[s] = true
				sim.log_line("%s「%s」：本回合友方单位被打出时获得 [增益]" % [
					sim.side_name(s), sim.card_name(cid)], "good")
			"prevent_next_damage":
				# 反击风暴：抵挡一名单位下一次受到的伤害；然后抽 1
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "prevent_next_d", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名单位，抵挡其下一次受到的伤害" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"sacrifice_buff":
				# 断魂一扼（官方 FAQ VEN 98-99）：先选择要摧毁的友方单位，再选择
				# 获得其战力的另一名友方；两者在法术结算时一起确定。
				var own_sb = sim._spell_targets(s, false, 0, "own")
				if own_sb.size() < 2:
					sim.log_line("「%s」：友方单位不足两名 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "sacrifice_pick",
					"src_uid": -1, "cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名要摧毁的友方单位" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"dig2_play_discount":
				# 虚空猛冲：展示牌库顶 N 张，减费打出其中一张，其余入手
				var look2: Array = []
				for _i2 in range(mini(int(op.get("n", 2)), (sim.ps[s]["deck"] as Array).size())):
					look2.append(String((sim.ps[s]["deck"] as Array).pop_back()))
				var disc2 := int(op.get("discount", 2))
				var pi2 := -1
				var bv2 := -9999
				for i2 in range(look2.size()):
					var cd2: Dictionary = sim.cards.get(String(look2[i2]), {})
					var pt2 = sim.primary_type(cd2)
					if pt2 != sim.CT_UNIT and pt2 != sim.CT_GEAR and pt2 != sim.CT_SPELL:
						continue
					var cost2 := {"energy": maxi(0, int(cd2.get("energy", 0)) - disc2),
						"power": int(cd2.get("power", 0)),
						"domain": String(cd2.get("power_domain", ""))}
					if not sim._cost_affordable(s, cost2):
						continue
					var val2 := int(cd2.get("energy", 0)) * 10 + int(cd2.get("might", 0))
					if val2 > bv2:
						bv2 = val2
						pi2 = i2
				if pi2 >= 0:
					var pcid2 := String(look2[pi2])
					look2.remove_at(pi2)
					sim.log_line("%s「%s」：展示牌库顶牌，减费打出「%s」" % [
						sim.side_name(s), sim.card_name(cid), sim.card_name(pcid2)], "good")
					sim._play_revealed_paid(s, pcid2, disc2)
				else:
					sim.log_line("「%s」：展示的牌都无法减费打出 → 全部加入手牌" % sim.card_name(cid), "sys")
				for rc2 in look2:
					(sim.ps[s]["hand"] as Array).append(String(rc2))
					sim._mark_drawn(s, String(rc2))
				if not look2.is_empty():
					sim.log_line("  → 其余 %d 张加入手牌" % look2.size(), "sys")
			"arcane_shift":
				# 奥术跃迁：放逐一名友方单位并让其拥有者无视费用打出；
				# 对战场上一名敌方单位造成 3 点伤害；放逐此牌
				var as_own = sim._spell_targets(s, false, 0, "own")
				var as_foe = sim._spell_targets(s, true, 0, "enemy")
				if as_own.is_empty() or as_foe.is_empty():
					sim.log_line("「%s」：须同时有友方单位与敌方战场单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var as_u: Dictionary = as_own[0]
				for u in as_own:
					if sim._eff_might(u) > sim._eff_might(as_u):
						as_u = u
				var as_cid := String(as_u["cid"])
				var as_side2 := int(as_u["side"])
				sim.detach_gear_of(int(as_u["uid"]))
				sim.units.erase(as_u)
				(sim.banished[as_side2] as Array).append(as_cid)
				sim.log_line("  放逐友方「%s」并由其拥有者无视费用打出" % sim.card_name(as_cid), "sys")
				var as_uid = sim.uid_seq
				sim.uid_seq += 1
				var as_card: Dictionary = sim.cards.get(as_cid, {})
				sim.units.append({
					"uid": as_uid, "cid": as_cid, "side": as_side2,
					"col": sim._first_deploy_col(as_side2), "row": sim.DEPLOY[as_side2],
					"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
					"immune": false, "card": as_card
				})
				sim.apply_on_play(as_side2, as_card, as_uid)
				sim.pending_target = {"side": s, "kind": "spell_damage", "src_uid": -1,
					"cid": cid, "spell": true, "n": 3, "bf_only": true, "scope": "enemy"}
				sim.log_line("%s「%s」：随后对一名敌方战场单位造成 3 点伤害" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"equipped_strike":
				# 击倒：选一名配装友方 → 对一名敌方单位造成等同其战力的伤害，然后卸除一件武装
				var eq_pick: Dictionary = {}
				for u in sim.units:
					if int(u["side"]) != s:
						continue
					for g in (sim.gear[s] as Array):
						if int((g as Dictionary).get("host_uid", -1)) == int(u["uid"]):
							if eq_pick.is_empty() or sim._eff_might(u) > sim._eff_might(eq_pick):
								eq_pick = u
							break
				if eq_pick.is_empty() or sim._spell_targets(s, false, 0, "enemy").is_empty():
					sim.log_line("「%s」：需要一名配装友方与一名敌方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "equipped_strike",
					"src_uid": int(eq_pick["uid"]), "cid": cid, "spell": true,
					"n": sim._eff_might(eq_pick)}
				sim.log_line("%s「%s」：选择一名敌方单位，造成等同于「%s」战力（%d）的伤害" % [
					sim.side_name(s), sim.card_name(cid), sim.card_name(String(eq_pick["cid"])),
					sim._eff_might(eq_pick)], "sys")
			"recruit_discount":
				# 前来相助：从手牌选一名单位，减 [N] 费打到受你控制的一处战场。
				# FAQ 45：龙属性单位多一个「支付龙栖峰 [A][A]」的授权落点；
				# 若该单位自身有限制（栖息的冥龙）导致无法完成确认，提交时撤销。
				var rec_disc := int(op.get("discount", 3))
				var rec_bfs: Array = []
				for bf_r in range(2):
					if int(sim.control[bf_r]) == s:
						rec_bfs.append(bf_r)
				var rec_roost_bf := -1
				for bf_r in range(3 if sim.pit_active else 2):
					if sim.bf_id(bf_r) == "ven-157-166" \
							and int(sim.control[bf_r]) != s:
						rec_roost_bf = bf_r
						break
				var rec_roost_ok: bool = rec_roost_bf >= 0 \
					and bool(sim._cost_affordable(s, {"power_any": 2}))
				if rec_bfs.is_empty() and not rec_roost_ok:
					sim.log_line("「%s」：你没有控制战场，也付不起龙栖峰 [A][A] → 跳过" % [
						sim.card_name(cid)], "sys")
					continue
				var hand_r: Array = sim.ps[s]["hand"]
				var rec_units: Array = []
				var best_cid := ""
				var best_val := -9999
				for hi_r in range(hand_r.size()):
					var rc: Dictionary = sim.cards.get(String(hand_r[hi_r]), {})
					if sim.primary_type(rc) != sim.CT_UNIT:
						continue
					var cost_r := {"energy": maxi(0, int(rc.get("energy", 0)) - rec_disc),
						"power": int(rc.get("power", 0)),
						"domain": String(rc.get("power_domain", ""))}
					var base_aff: bool = bool(sim._cost_affordable(s, cost_r))
					var roost_aff: bool = rec_roost_ok \
						and ((rc.get("tags", []) as Array).has("Dragon"))
					if not base_aff and not roost_aff:
						continue
					var cid_r := String(hand_r[hi_r])
					rec_units.append(cid_r)
					if base_aff:
						var val_r := int(rc.get("might", 0)) * 10 - int(rc.get("energy", 0))
						if val_r > best_val:
							best_val = val_r
							best_cid = cid_r
				if rec_units.is_empty():
					sim.log_line("「%s」：手牌里没有可减费打出的单位 → 跳过" % sim.card_name(cid), "sys")
					continue
				var rec_auto = not sim.ui_reactions \
					or (sim.mode == "AI" and (sim._ai_side_of(s))) \
					or not sim.pending_target.is_empty()
				if rec_auto:
					# AI / 无头保持旧口径：只打到受控战场，不走龙栖峰。
					if rec_bfs.is_empty() or best_cid == "":
						sim.log_line("「%s」：没有可打出的受控战场 / 单位 → 跳过" % [
							sim.card_name(cid)], "sys")
					else:
						sim._recruit_commit(s, cid, best_cid, int(rec_bfs[0]), rec_disc)
				else:
					var rec_opts: Array = []
					var rec_acts: Array = []
					for cid_r2 in rec_units:
						var rc2: Dictionary = sim.cards.get(String(cid_r2), {})
						var cost_r2 := {"energy": maxi(0, int(rc2.get("energy", 0)) - rec_disc),
							"power": int(rc2.get("power", 0)),
							"domain": String(rc2.get("power_domain", ""))}
						if not rec_bfs.is_empty() and sim._cost_affordable(s, cost_r2):
							rec_opts.append("打出「%s」到受控战场（费 %d）" % [
								sim.card_name(String(cid_r2)),
								maxi(0, int(rc2.get("energy", 0)) - rec_disc)])
							rec_acts.append({"type": "recruit_pick", "spell": cid,
								"unit": String(cid_r2), "disc": rec_disc})
						if rec_roost_ok \
								and ((rc2.get("tags", []) as Array).has("Dragon")):
							rec_opts.append("支付 [A][A] 打出「%s」到龙栖峰" % [
								sim.card_name(String(cid_r2))])
							rec_acts.append({"type": "recruit_pick", "spell": cid,
								"unit": String(cid_r2), "disc": rec_disc,
								"roost": true, "bf": rec_roost_bf})
					if rec_opts.is_empty():
						sim.log_line("「%s」：没有合法的落点 → 跳过" % sim.card_name(cid), "sys")
						continue
					rec_opts.append("不打出")
					rec_acts.append({"type": "skip"})
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": -1, "options": rec_opts, "option_actions": rec_acts,
						"title": "前来相助：选择要减费打出的单位",
						"description": "官方原文：你可以选择将一名单位从手牌打出到你控制的一处战场，其费用减少[3]。龙属性单位也可支付龙栖峰 [A][A] 打出到龙栖峰。"}
					sim.log_line("「%s」：选择要减费打出的手牌单位（或跳过）" % [
						sim.card_name(cid)], "sys")
			"skirmish_move_attach":
				# 冷酷追击：移动一名友方单位；可为其贴附一件武装；本回合其征服后可移回基地
				# 落点按效果移动 355.4.a：不要求 [游走]/未横置。
				var sm_u: Dictionary = {}
				for u in sim.units:
					if int(u["side"]) != s:
						continue
					if sim.effect_move_cells(int(u["uid"])).is_empty():
						continue
					if sm_u.is_empty() or sim._eff_might(u) > sim._eff_might(sm_u):
						sm_u = u
				if sm_u.is_empty():
					sim.log_line("「%s」：没有可移动的友方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				var cells_sm = sim.effect_move_cells(int(sm_u["uid"]))
				var dest_sm: Dictionary = cells_sm[0]
				for c_sm in cells_sm:
					if bool((c_sm as Dictionary).get("attack", false)):
						dest_sm = c_sm
				sim._effect_move_at(sm_u, int(dest_sm["c"]), int(dest_sm["r"]))
				sm_u["conquer_move_base"] = true
				sim.log_line("%s「%s」：移动「%s」到 (%d,%d)；本回合其征服后可移回基地" % [
					sim.side_name(s), sim.card_name(cid), sim.card_name(String(sm_u["cid"])),
					int(sm_u["col"]), int(sm_u["row"])], "good")
				var att_g: Dictionary = {}
				for g in (sim.gear[s] as Array):
					if int((g as Dictionary).get("host_uid", -1)) < 0 							and bool(sim.gear_eff_of(g).get("equip", false)):
						att_g = g
						break
				if not att_g.is_empty():
					sim.attach_gear(int(att_g["uid"]), int(sm_u["uid"]))
					sim.log_line("  → 为其贴附「%s」" % sim.card_name(String(att_g["cid"])), "good")
			"buff_s_per_tags":
				# 动物之友：统计你的单位拥有的指定标签种类数 → 所选单位 [S]+N
				var tag_list: Array = op.get("tags", [])
				var have_tags := {}
				for u in sim.units:
					if int(u["side"]) != s:
						continue
					for tg in ((u.get("card", {}) as Dictionary).get("tags", []) as Array):
						if tag_list.has(String(tg)):
							have_tags[String(tg)] = true
				var tag_n: int = have_tags.size() * int(op.get("per", 1))
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("「%s」：场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "buff_s", "src_uid": -1,
					"cid": cid, "spell": true, "n": tag_n, "scope": "any"}
				sim.log_line("%s「%s」：你的单位拥有 %d 种指定标签 → 所选单位本回合 [S]+%d" % [
					sim.side_name(s), sim.card_name(cid), have_tags.size(), tag_n], "sys")
			"duel_any":
				# 巨人之战：选择两名单位，相互以自身战力造成伤害
				if sim._spell_targets(s, false, 0, "any").size() < 2:
					sim.log_line("「%s」：场上单位不足 2 名 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "duel_any_a", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择第一名单位（之后选择第二名单位互拼）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"to_deck":
				# 持卫的裁决：敌方战场单位 → 其拥有者置于牌库顶或牌库底
				if sim._spell_targets(s, true, 0, "enemy").is_empty():
					sim.log_line("「%s」：没有敌方战场单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "to_deck_unit", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名敌方战场单位，其拥有者将其置于牌库顶或底" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"give_fleeting_draw":
				# 暗影的召唤：未拥有 [瞬息] 的友方获得 [瞬息]；抽 N 张
				var fg_cands: Array = []
				for u in sim.units:
					if int(u["side"]) == s and not bool(u.get("fleeting", false)):
						fg_cands.append(u)
				if fg_cands.is_empty():
					sim.log_line("「%s」：没有未拥有 [瞬息] 的友方单位 → 仅抽 %d 张" % [
						sim.card_name(cid), int(op.get("n", 2))], "sys")
					sim.draw_cards(s, int(op.get("n", 2)))
					continue
				sim.pending_target = {"side": s, "kind": "fleeting_own_draw", "src_uid": -1,
					"cid": cid, "spell": true, "n": int(op.get("n", 2))}
				sim.log_line("%s「%s」：选择一名未拥有 [瞬息] 的友方单位，其获得 [瞬息]，然后抽 %d 张" % [
					sim.side_name(s), sim.card_name(cid), int(op.get("n", 2))], "sys")
			"destroy_all_units":
				# 破败之咒：摧毁所有单位
				var dk_all := 0
				for u in sim.units.duplicate():
					if sim.unit_by_id(int(u["uid"])).is_empty():
						continue
					sim.kill_unit(u)
					dk_all += 1
				sim.log_line("%s「%s」：摧毁场上所有单位（共 %d 名）" % [
					sim.side_name(s), sim.card_name(cid), dk_all], "bad")
			"move_enemy_base_draw_solo":
				# 隔绝：敌方战场单位移回其基地；若该战场有落单的敌方单位则抽 N 张
				if sim._spell_targets(s, true, 0, "enemy").is_empty():
					sim.log_line("「%s」：没有敌方战场单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "move_enemy_base_draw_solo",
					"src_uid": -1, "cid": cid, "spell": true,
					"n": int(op.get("n", 1))}
				sim.log_line("%s「%s」：选择一名敌方战场单位移回其基地" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"bounce_friendly_then_enemy":
				# 造化弄人：一名友方与一名敌方返回其所属手牌（官方未限定战场，基地单位也可）
				var bft_ok := false
				var bfe_ok := false
				for u in sim.units:
					if int(u["side"]) == s:
						bft_ok = true
					else:
						bfe_ok = true
				if not bft_ok or not bfe_ok:
					sim.log_line("「%s」：须同时有友方与敌方单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "bounce_friendly_then_enemy",
					"src_uid": -1, "cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名友方单位返回手牌（之后再选一名敌方）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"hire_on":
				# 恶意收购：获得一名敌方战场单位的控制权直到回合结束
				if sim._spell_targets(s, true, 0, "enemy").is_empty():
					sim.log_line("「%s」：没有敌方战场单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "steal_temp", "src_uid": -1,
					"cid": cid, "spell": true}
				sim.log_line("%s「%s」：选择一名敌方战场单位夺取控制权（回合结束归还）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"echo_repeat":
				# 完美谢幕 [回响]：三种额外费用各可付一次，重复「选一个未选过的效果」
				var er_modes: Array = op.get("modes", [])
				if er_modes.is_empty():
					continue
				# 无 UI（无头回归 / AI 侧）退化为单次 choose_mode：浮层没人点会死锁。
				if not sim.ui_reactions or sim._ai_side_of(sim.side):
					var er_lab: Array = []
					for er_md in er_modes:
						er_lab.append(String((er_md as Dictionary).get("text", "效果")))
					sim.pending_target = {"side": s, "kind": "spell_mode", "src_uid": -1,
						"cid": cid, "spell": true, "options": er_lab, "modes": er_modes,
						"title": String(op.get("title", "选择一个效果")), "auto_pick": 0}
					sim.log_line("%s「%s」：选择一个效果（%s）" % [
						sim.side_name(s), sim.card_name(cid), " / ".join(er_lab)], "sys")
					continue
				sim.echo_repeat = {"side": s, "cid": cid,
					"costs": (op.get("costs", []) as Array).duplicate(true),
					"modes": er_modes.duplicate(true),
					"used_costs": [], "used_modes": [], "casts": 0, "await": false,
					"title": String(op.get("title", "选择一个未选过的效果"))}
				sim._er_open_mode(s)
			"choose_mode":
				# 通用「选择一个效果」：modes = [{text, ops:[...]}, ...]
				var modes: Array = op.get("modes", [])
				if modes.is_empty():
					continue
				var labels: Array = []
				for md in modes:
					labels.append(String((md as Dictionary).get("text", "效果")))
				sim.pending_target = {"side": s, "kind": "spell_mode", "src_uid": -1,
					"cid": cid, "spell": true, "options": labels, "modes": modes,
					"title": String(op.get("title", "选择一个效果")),
					"auto_pick": int(op.get("auto_pick", 0))}
				sim.log_line("%s「%s」：选择一个效果（%s）" % [
					sim.side_name(s), sim.card_name(cid), " / ".join(labels)], "sys")
			# =================================================================
			# UNL 第 9 批：通用复合 op
			# 口径：同步结算、自动挑选最优目标，每一步都写战报；不挂 pending_target，
			# 因此不会与 [回响] / 时机链 / 结算呈现弹窗的排队互相干扰。
			# =================================================================
			"spawn_copy":
				# 镜花水月 / 映像：以一名单位为样板打出其复制体（可指定活跃 / [瞬息]）
				var cp_src: Dictionary = {}
				for u in sim.units:
					if int(u["side"]) != s and not bool(op.get("any_side", false)):
						continue
					if cp_src.is_empty() or sim._eff_might(u) > sim._eff_might(cp_src):
						cp_src = u
				if cp_src.is_empty():
					sim.log_line("%s「%s」：场上没有可复制的单位 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sim._spawn_copy_of(s, cp_src, cid, op)
			"alpha_strike":
				# 阿尔法突袭：所选友方对战场敌方合计造成等同其战力的伤害，可分摊；
				# 每摧毁一名单位获得 1 经验。自动选己方最强单位为来源。
				var as_src: Dictionary = {}
				for u in sim.units:
					if int(u["side"]) == s \
							and (as_src.is_empty() or sim._eff_might(u) > sim._eff_might(as_src)):
						as_src = u
				if as_src.is_empty():
					sim.log_line("%s「%s」：没有友方单位 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				var as_pool = sim._eff_might(as_src)
				var as_foes: Array = []
				for u in sim.units:
					if int(u["side"]) != s and sim.bf_of(int(u["col"]), int(u["row"])) >= 0:
						as_foes.append(u)
				as_foes.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
				var as_kills := 0
				for f in as_foes:
					if as_pool <= 0:
						break
					var as_need: int = maxi(1, sim._eff_might(f) - int(f.get("damage", 0)))
					var as_give: int = mini(as_pool, as_need)
					f["damage"] = int(f.get("damage", 0)) + as_give
					as_pool -= as_give
					sim.log_line("  「%s」分摊 %d 点伤害（累计 %d/%d）" % [
						sim.card_name(String(f["cid"])), as_give,
						int(f["damage"]), sim._eff_might(f)], "bad")
					if sim._lethal_or_replacement(f):
						sim.kill_unit(f)
						as_kills += 1
				if as_kills > 0:
					sim.gain_xp(s, as_kills)
				sim.log_line("%s「%s」：「%s」%d[S] 分摊完毕，摧毁 %d 名单位 → 获得 %d 经验" % [
					sim.side_name(s), sim.card_name(cid), sim.card_name(String(as_src["cid"])),
					sim._eff_might(as_src), as_kills, as_kills], "good")
			"moon_fall":
				# 月之降临：选一处己方有单位的战场，可把一名敌方移到该处，该处敌方本回合 [S]-N
				var mf_dest := -1
				for b in [0, 1]:
					if not sim.units_in_bf(s, b).is_empty():
						mf_dest = b
						break
				if mf_dest < 0:
					sim.log_line("%s「%s」：你没有任何战场单位 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				var mf_pull: Dictionary = {}
				for u in sim.units:
					if int(u["side"]) == s \
							or sim.bf_of(int(u["col"]), int(u["row"])) == mf_dest:
						continue
					if mf_pull.is_empty() or sim._eff_might(u) < sim._eff_might(mf_pull):
						mf_pull = u
				if not mf_pull.is_empty():
					sim._effect_move_to(mf_pull, "bf%d" % mf_dest)
					sim.log_line("  「%s」被拉入「%s」" % [
						sim.card_name(String(mf_pull["cid"])), sim.bf_label(mf_dest)], "sys")
				var mf_dn := int(op.get("n", 2))
				# 梅尔 [已强化]：被选作目标（拉入）的单位额外 -1；其他敌人仍 -2。
				var mf_pull_uid := int(mf_pull.get("uid", -1))
				var mf_mel: int = int(sim._controller_debuff_extra(s))
				var mf_hit := 0
				for u in sim.units:
					if int(u["side"]) == s \
							or sim.bf_of(int(u["col"]), int(u["row"])) != mf_dest:
						continue
					var mf_this := mf_dn
					if mf_pull_uid >= 0 and int(u["uid"]) == mf_pull_uid:
						mf_this += mf_mel
					u["buff_s"] = int(u.get("buff_s", 0)) - mf_this
					mf_hit += 1
				sim.log_line("%s「%s」：「%s」的 %d 名敌方单位本回合 [S]-%d" % [
					sim.side_name(s), sim.card_name(cid), sim.bf_label(mf_dest), mf_hit, mf_dn], "good")
			"save_next_death":
				# 战术撤退：本回合内所选友方单位下次被摧毁 → 清除伤害、休眠、召回基地
				var sd_guard: Dictionary = {}
				for u in sim.units:
					if int(u["side"]) == s \
							and (sd_guard.is_empty() or sim._eff_might(u) > sim._eff_might(sd_guard)):
						sd_guard = u
				if sd_guard.is_empty():
					sim.log_line("%s「%s」：没有友方单位 → 法术空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					continue
				sd_guard["save_next_death"] = true
				sim.log_line("%s「%s」：「%s」获得撤退保护（下次被摧毁时改为休眠召回）" % [
					sim.side_name(s), sim.card_name(cid),
					sim.card_name(String(sd_guard["cid"]))], "good")
			"pick_chain":
				# 通用多步挑选：把官方「选 A 和 B」「选战场 + 选单位」「任意数量」
				# 全部挂成真实浮层，选完由 _chain_finish 按 then 一次性结算。
				if not sim.pick_chain.is_empty():
					sim.log_line("「%s」：上一条挑选链尚未结算 → 忽略本次" % sim.card_name(cid), "sys")
				else:
					sim._chain_open(s, cid, op as Dictionary)
			"destroy_unit_draw_owner":
				# 暗刃：摧毁战场中的一名单位，然后让其控制者抽 N 张。
				var ddo_n := int(op.get("n", 2))
				if sim._spell_targets(s, true, 0, "any").is_empty():
					sim.log_line("「%s」：战场上没有单位 → 法术空放" % sim.card_name(cid), "sys")
					continue
				if sim._prechain_target >= 0 and sim._prechain_kind == "destroy_unit" \
						and not sim._prechain_consumed:
					sim._prechain_consumed = true
					var ddo_ex: Dictionary = sim._prechain_extra.duplicate(true)
					ddo_ex["draw_owner"] = ddo_n
					sim._do_target(s, "destroy_unit", -1, sim._prechain_target, ddo_ex)
					continue
				sim.pending_target = {"side": s, "kind": "destroy_unit", "src_uid": -1,
					"cid": cid, "spell": true, "bf_only": true, "scope": "any",
					"draw_owner": ddo_n}
				sim.log_line("%s「%s」：选择战场上的一名单位摧毁，其控制者抽 %d 张" % [
					sim.side_name(s), sim.card_name(cid), ddo_n], "sys")
			"trash_standby_to_hand":
				# 游击战：让最多 N 张 [待命] 卡牌从废牌堆返回手牌（纯收益，自动取满）。
				var ts_n := int(op.get("n", 2))
				var ts_taken := 0
				var ts_tr: Array = sim.ps[s]["trash"]
				for ts_i in range(ts_tr.size() - 1, -1, -1):
					if ts_taken >= ts_n:
						break
					var ts_cid := String(ts_tr[ts_i])
					if not bool(sim.eff_of(ts_cid).get("ambush", false)):
						continue
					ts_tr.remove_at(ts_i)
					(sim.ps[s]["hand"] as Array).append(ts_cid)
					ts_taken += 1
					sim.log_line("  「%s」：从废牌堆取回 [待命] 牌「%s」到手牌" % [
						sim.card_name(cid), sim.card_name(ts_cid)], "good")
				if ts_taken == 0:
					sim.log_line("「%s」：废牌堆里没有 [待命] 卡牌 → 跳过取回" % sim.card_name(cid), "sys")
			"ambush_free_turn":
				# 游击战：本回合内可以无视费用地正面朝下布置 [待命] 卡牌。
				sim.ambush_free_turn[s] = sim.turn
				sim.log_line("%s「%s」：本回合可无视费用正面朝下布置 [待命] 牌" % [
					sim.side_name(s), sim.card_name(cid)], "gold")
			"gain_bonus_turn":
				# 秘奥义！慈悲度魂落：本回合内所有 [增益] 额外 +1[S]。
				sim.gain_bonus_turn[s] = sim.turn
				sim.log_line("%s「%s」：本回合内 [增益] 额外给予友方单位 [S]+1" % [
					sim.side_name(s), sim.card_name(cid)], "gold")
			"damage_destroys_turn":
				# 帝国谕令：本回合内，每当任意单位承受伤害时，直接将其摧毁。
				# 「每当……时」是触发式技能（383.1）→ 后续伤害把它放进结算链。
				sim.damage_destroys_turn = sim.turn
				sim.damage_destroys_side = s
				sim.damage_destroys_src = cid
				sim.log_line("%s「%s」：本回合内，每当任意单位承受伤害，直接将其摧毁" % [
					sim.side_name(s), sim.card_name(cid)], "gold")
			"gain_friendly":
				# 秘奥义！慈悲度魂落：选择一名友方单位获得 [增益]。
				if sim._spell_targets(s, false, 0, "own").is_empty():
					sim.log_line("「%s」：没有友方单位 → 跳过获得 [增益]" % sim.card_name(cid), "sys")
					continue
				sim.pending_target = {"side": s, "kind": "grant_gain_unit", "src_uid": -1,
					"cid": cid, "spell": true, "remaining": 1, "chosen": []}
				sim.log_line("%s「%s」：选择一名友方单位获得 [增益]" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			"destroy_gear_optional":
				# 废物利用：你可以选择摧毁最多一件装备（敌方装备优先；可放弃）。
				var dgo_gears: Array = []
				var dgo_max_e := int(op.get("max_energy", 0))
				for dgo_sd in [1 - s, s]:
					for dgo_g in (sim.gear[dgo_sd] as Array):
						if dgo_max_e > 0:
							var dgo_card: Dictionary = sim.cards.get(
								String((dgo_g as Dictionary).get("cid", "")), {})
							if int(dgo_card.get("energy", 0)) > dgo_max_e:
								continue
						dgo_gears.append(int((dgo_g as Dictionary)["uid"]))
				if dgo_gears.is_empty():
					sim.log_line("「%s」：场上没有装备 → 跳过摧毁" % sim.card_name(cid), "sys")
					continue
				if not sim._human_controls(s) or (sim.mode == "AI" and (sim._ai_side_of(s))):
					# AI / 无头：有敌方装备就自动摧毁一件（与既有 destroy_gear 同口径）。
					var dgo_pick = sim._pick_gear_to_destroy(s)
					if dgo_max_e > 0:
						if dgo_gears.is_empty():
							dgo_pick = {}
						else:
							dgo_pick = {"uid": int(dgo_gears[0])}
					if not dgo_pick.is_empty():
						sim._destroy_gear_by_uid(int(dgo_pick["uid"]))
						sim.log_line("  「%s」：摧毁装备「%s」" % [
							sim.card_name(cid), sim.card_name(String(dgo_pick["cid"]))], "good")
					continue
				var dgo_labels: Array = []
				var dgo_acts: Array = []
				for dgo_uid in dgo_gears:
					var dgo_g2 = sim._gear_by_uid(int(dgo_uid))
					if dgo_g2.is_empty():
						continue
					dgo_labels.append("摧毁「%s」（%s）" % [
						sim.card_name(String(dgo_g2["cid"])), sim.side_name(int(dgo_g2["side"]))])
					dgo_acts.append({"type": "destroy_gear_by_uid", "uid": int(dgo_uid)})
				dgo_labels.append("不摧毁")
				dgo_acts.append({"type": "skip"})
				sim.pending_target = {"side": s, "kind": "choice", "cid": cid, "src_uid": -1,
					"options": dgo_labels, "option_actions": dgo_acts,
					"title": "废物利用：是否摧毁一件装备？"}
				sim.log_line("%s「%s」：可选择摧毁一件装备（可放弃）" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
			_:
				sim._note_unknown_op(cid, name, "spell")
	# [百炼] 人类确认：法术打出的黄沙士兵先弹出「是否/装哪件武装」，再收尾法术。
	if sim.pending_target.is_empty() and not sim.pending_weaponmaster.is_empty():
		sim._process_weaponmaster_queue()
	# [回响]：有目标的效果会在目标结算后重复；无目标效果立刻再结算一次
	if echo_now and sim.pending_target.is_empty():
		sim._replay_spell_echo(s, cid)
	elif echo_now and not sim.pending_target.is_empty():
		sim.pending_target["echo_again"] = true
		if not sim.pick_chain.is_empty():
			sim.pick_chain["echo_again"] = true

static func apply_on_play(sim: Variant, s: int, c: Dictionary, uid: int = -1, ops_only: bool = false,
		earlier_snap: bool = false, paid_snap: bool = false,
		src_gear_uid: int = -1) -> void:
	return EFFECT_ON_PLAY.apply_on_play(sim, s, c, uid, ops_only, earlier_snap, paid_snap, src_gear_uid)
static func resolve_choice_action(sim: Variant, s: int, act: Dictionary) -> void:
	return EFFECT_CHOICE.resolve_choice_action(sim, s, act)
