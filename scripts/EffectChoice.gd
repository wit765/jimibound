extends RefCounted
## EffectChoice（从 EffectRuntime.gd 拆分，2026-12-11）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态。

static func resolve_choice_action(sim: Variant, s: int, act: Dictionary) -> void:
	var typ := String(act.get("type", "skip"))
	match typ:
		"aphelios_pick":
			# FAQ 132：按技能实例结算所选效果；然后继续排队中的复制技能实例。
			var ap_u = sim.unit_by_id(int(act.get("uid", -1)))
			if not ap_u.is_empty():
				sim._apply_aphelios_effect(ap_u, int(act.get("pick", 0)),
					String(act.get("key", "unit")))
			sim._open_next_aph_choice()
		"trash_place":
			# 咂魂者 / 强行复活：选好落点后真正把废牌堆单位打出。
			sim._trash_play_place(int(act.get("s", s)), String(act.get("cid", "")),
				act.get("cell", {}) as Dictionary, String(act.get("mode", "power")),
				int(act.get("src_uid", -1)),
				sim.card_name(String(act.get("src_cid", ""))))
		"janna_bounce_enemy":
			var jb_u = sim.unit_by_id(int(act.get("uid", -1)))
			if jb_u.is_empty():
				sim.log_line("  「迦娜」：目标已离场 → 不移回", "sys")
			else:
				sim.place_unit(jb_u, sim.LOC_BASE)
				jb_u["exhausted"] = true
				sim.log_line("  「迦娜」：敌方「%s」被移回其基地" % [
					sim.unit_name(jb_u)], "good")
		"attach_night_blade":
			var nb_gu := int(act.get("gu", -1))
			var nb_hu := int(act.get("uid", -1))
			var nb_u = sim.unit_by_id(nb_hu)
			if nb_u.is_empty() or nb_gu < 0:
				sim.log_line("  「夜之锋刃」：目标已离场 → 留在装备区", "sys")
			else:
				sim.attach_gear(nb_gu, nb_hu)
				sim.log_line("  「夜之锋刃」：装配到「%s」" % sim.unit_name(nb_u), "good")
		"destroy_gear_then_coin_pick":
			sim._destroy_gear_then_coin(int(act.get("s", s)),
				String(act.get("cid", "")), int(act.get("uid", -1)))
		"ambush_flip_empower":
			var afe_s := int(act.get("s", s))
			var afe_obj = sim._object_by_kind(String(act.get("kind", "")),
				int(act.get("uid", -1)))
			if afe_obj.is_empty():
				sim.log_line("  「旋风武者」：所选物体已失效 → 不强化", "sys")
			else:
				sim.do_empower(afe_s, afe_obj, true)
		"weaponmaster_pick":
			var wm_u = sim.unit_by_id(int(act.get("uid", -1)))
			var wm_g = sim._gear_by_uid(int(act.get("gear_uid", -1)))
			if wm_u.is_empty() or wm_g.is_empty():
				sim.log_line("  [百炼]：单位或武装已失效 → 不装配", "sys")
			else:
				sim._weaponmaster_apply(int(act.get("s", s)), int(act.get("uid", -1)), wm_g)
			sim._process_weaponmaster_queue()
		"weaponmaster_skip":
			sim.log_line("  [百炼]：「%s」选择不装配" % sim.unit_name(sim.unit_by_id(
				int(act.get("uid", -1)))), "sys")
			sim._process_weaponmaster_queue()
		"azir_move_tokens":
			var az_bf := int(act.get("bf", -1))
			var az_src = sim.unit_by_id(int(act.get("src_uid", -1)))
			if az_src.is_empty() or sim.bf_of(int(az_src["col"]), int(az_src["row"])) == -1:
				sim.log_line("  「阿兹尔」已不在任何战场 → 忽略本次指示物移动", "sys")
			else:
				var az_n := 0
				for az_uid in (act.get("uids", []) as Array):
					var az_mu = sim.unit_by_id(int(az_uid))
					if az_mu.is_empty():
						continue
					sim._effect_move_to(az_mu, "bf%d" % az_bf)
					az_n += 1
				if az_n > 0:
					sim.log_line("  「阿兹尔」：将 %d 名指示物移动到战场 %s" % [
						az_n, sim.bf_label(az_bf)], "good")

		"sand_soldiers_ready":
			var ssr_n := int(act.get("n", 0))
			var ssr_done := 0
			for ssr_u in sim.units:
				if ssr_done >= ssr_n:
					break
				if (int(ssr_u["side"]) == s and bool(ssr_u.get("is_token", false))
						and String((ssr_u.get("card", {}) as Dictionary).get("name", "")) == "黄沙士兵"
						and bool(ssr_u.get("exhausted", false))):
					ssr_u["exhausted"] = false
					ssr_done += 1
			sim.log_line("  「沙兵现身」：%d 名黄沙士兵变为活跃" % ssr_done, "good")
		"azir_move_skip":
			sim.log_line("  「阿兹尔」：不移动指示物", "sys")
		"sand_ready_pay":
			var su_sr = sim.unit_by_id(int(act.get("uid", -1)))
			var scid_sr := String(act.get("cid", ""))
			var pd_sr2 = sim.domain_key_of(sim.cards.get(scid_sr, {}))
			if (not su_sr.is_empty()
					and sim._cost_affordable(s, {"power": 1, "domain": pd_sr2})):
				sim._pay_single(s, {"power": 1, "domain": pd_sr2})
				su_sr["exhausted"] = false
				sim.log_line("  「%s」：支付 [C] → 黄沙士兵活跃" % sim.card_name(scid_sr), "good")
		"bf_hall_buff":
			# 废弃大厅：让选中的此处单位本回合 [S]+1。
			var hbu = sim.unit_by_id(int(act.get("uid", -1)))
			if not hbu.is_empty() and int(hbu["side"]) == s:
				hbu["buff_s"] = int(hbu.get("buff_s", 0)) + 1
				sim.log_line("  「废弃大厅」：「%s」本回合 [S]+1" % [
					sim.card_name(String(hbu["cid"]))], "good")
		"lab_sacrifice":
			var lu = sim.unit_by_id(int(act.get("uid", -1)))
			if lu.is_empty() or sim.bf_of(int(lu["col"]), int(lu["row"])) < 0 \
					or sim.bf_id(sim.bf_of(int(lu["col"]), int(lu["row"]))) != "unl-209-219":
				sim.log_line("  「暮色玫瑰实验室」：所选单位已不在实验室 → 不摧毁", "sys")
			else:
				sim.log_line("  「暮色玫瑰实验室」：献祭「%s」→ 抽 1 张" % [
					sim.card_name(String(lu["cid"]))], "good")
				# 摧毁是费用：确认时先支付；抽 1 作为触发式技能入链，允许响应。
				sim.kill_unit(lu)
				if sim._use_trigger_chain():
					sim._place_trigger_items([{"owner": s, "cid": "unl-209-219",
						"kind": "lab_draw", "payload": {"n": 1}}])
					sim.pending_start_resume = s
					sim.pending_start_stage = 0
					return
				sim.draw_cards(s, 1)
			sim._resume_start_after_lab(s)
		"lab_decline":
			sim.log_line("  「暮色玫瑰实验室」：不发动", "sys")
			sim._resume_start_after_lab(s)
		"khazix_mode":
			# 虚空掠夺者 [T]：人类在二选一浮层里选定后执行。
			sim._khazix_do_mode(s, String(act.get("mode", "gain")))
		"khazix_apply":
			# 选定模式后再选目标。
			sim._khazix_apply(s, String(act.get("mode", "gain")),
				int(act.get("uid", -1)))
		"khazix_attack_pay":
			# 进化猎手：玩家选择消耗经验 → 伤害效果上链。
			var kp_side := int(act.get("side", s))
			var kp_uid := int(act.get("uid", -1))
			var kp_bf := int(act.get("bf", -1))
			var kp_xp := int(act.get("xp", 3))
			if not sim.unit_by_id(kp_uid).is_empty() and kp_bf >= 0 \
					and int(sim.xp[kp_side]) >= kp_xp:
				sim._place_trigger_items([{
					"owner": kp_side, "cid": String((sim.unit_by_id(kp_uid) as Dictionary).get("cid", "")),
					"kind": "khazix_attack_xp",
					"payload": {"side": kp_side, "uid": kp_uid,
						"bf": kp_bf, "xp": kp_xp},
				}])
			else:
				sim.log_line("  「卡兹克」：经验不足/已离场 → 不消耗", "sys")
		"khazix_attack_skip":
			sim.log_line("  「卡兹克」：选择不消耗经验", "sys")
		"bf_optional_do":
			# 可选战场触发已确认：带 force_optional 重入，跳过选发询问直接结算。
			var bf_o := int(act.get("bf", -1))
			var bid_o := String(act.get("bid", ""))
			if String(act.get("trigger", "conquer")) == "hold":
				sim._bf_on_hold(bf_o, s, true)
			else:
				sim._bf_on_conquer(bf_o, s, true)
				sim._bf_powerful_conquer_draw(bf_o, s, true)
		"flow_choice":
			sim.EffectFlow.choose(sim, int(act.get("index", 0)))
		"flow_pick_unit":
			sim.EffectFlow.pick_unit(sim, int(act.get("uid", -1)))
		"flow_pick_card":
			sim.EffectFlow.pick_card(sim, String(act.get("cid", "")))
		"flow_pick_gear":
			sim.EffectFlow.pick_gear(sim, int(act.get("uid", -1)))
		"flow_pick_tag":
			sim.EffectFlow.pick_tag(sim, String(act.get("tag", "")))
		"flow_skip":
			sim.EffectFlow.skip(sim)
		"flow_declare_tag":
			# 夺命名单 / 艾翁：流程里选中的标签落到装备 cid 或单位额外标签上。
			var fdt_tag := String(act.get("tag", ""))
			if fdt_tag == "":
				sim.log_line("  流程：没有选中标签 → 跳过", "sys")
			elif bool(act.get("gain", false)):
				var fdt_u = sim.unit_by_id(int(act.get("uid", -1)))
				if fdt_u.is_empty():
					sim.log_line("  流程：所选单位已离场 → 无法获得标签", "sys")
				else:
					var fdt_arr: Array = (sim.unit_extra_tags.get(
						int(fdt_u["uid"]), []) as Array).duplicate()
					if not fdt_arr.has(fdt_tag):
						fdt_arr.append(fdt_tag)
					sim.unit_extra_tags[int(fdt_u["uid"])] = fdt_arr
					sim.log_line("%s「%s」获得属性标签「%s」" % [
						sim.side_name(s), sim.card_name(String(fdt_u["cid"])),
						sim.tag_display(fdt_tag)], "good")
			else:
				sim.declared_tag[String(act.get("tag_key", ""))] = fdt_tag
				sim.log_line("%s 宣告属性标签「%s」" % [
					sim.side_name(s), sim.tag_display(fdt_tag)], "gold")
		"forge_confirm":
			# 未来熔炉：确认发动 → 摧毁自身，开始选牌。
			var fgc_g: Dictionary = {}
			for fgc_g2 in (sim.gear[s] as Array):
				if String((fgc_g2 as Dictionary).get("cid", "")) == "ogn-212-298":
					fgc_g = fgc_g2
			if fgc_g.is_empty():
				sim.log_line("  「未来熔炉」：装备已不在场 → 不发动", "sys")
			else:
				sim._destroy_gear_by_uid(int(fgc_g["uid"]))
				sim._forge_open_pick(s, int(act.get("n", 4)))
		"forge_pick":
			var fgp_own := int(act.get("owner", s))
			var fgp_cid := String(act.get("cid", ""))
			var fgp_arr: Array = sim.ps[fgp_own]["trash"]
			var fgp_at := fgp_arr.rfind(fgp_cid)
			if fgp_at >= 0:
				fgp_arr.remove_at(fgp_at)
				(sim.ps[s]["hand"] as Array).append(fgp_cid)
				sim.log_line("  「未来熔炉」：回收「%s」到手牌" % sim.card_name(fgp_cid), "good")
			sim._forge_open_pick(s, int(act.get("left", 0)))
		"banish_trash_pick":
			var btp_owner := int(act.get("owner", s))
			var btp_cid := String(act.get("cid", ""))
			var btp_tr: Array = sim.ps[btp_owner]["trash"]
			var btp_at := btp_tr.rfind(btp_cid)
			if btp_at >= 0:
				btp_tr.remove_at(btp_at)
				sim.to_banish(btp_owner, btp_cid, "劲风修士放逐")
				sim.log_line("  「劲风修士」：放逐%s废牌堆的「%s」" % [
					sim.side_name(btp_owner), sim.card_name(btp_cid)], "good")
			var btp_n := int(act.get("n", 2))
			if sim._spell_targets(s, false, 0, "any").is_empty():
				sim.log_line("  「劲风修士」：场上没有单位 → [强攻] 落空", "sys")
			elif sim._ai_decides(s):
				var btp_self: Dictionary = {}
				for btp_u in sim.units:
					if int(btp_u["side"]) != s:
						continue
					if btp_self.is_empty() or sim._eff_might(btp_u) > sim._eff_might(btp_self):
						btp_self = btp_u
				if not btp_self.is_empty():
					btp_self["assault_s"] = int(btp_self.get("assault_s", 0)) + btp_n
					sim.log_line("  「劲风修士」：让「%s」本回合获得 [强攻%d]" % [
						sim.card_name(String(btp_self["cid"])), btp_n], "good")
			else:
				sim.pending_target = {"side": s, "kind": "assault_s", "src_uid": -1,
					"cid": "ven-101-166", "spell": true, "n": btp_n, "scope": "any"}
				sim.log_line("  「劲风修士」：选择一名单位获得本回合 [强攻%d]" % btp_n, "sys")
		"riven_exhaust":
			var rvx_u = sim.unit_by_id(int(act.get("uid", -1)))
			var rvx_cid := String(act.get("cid", ""))
			if rvx_u.is_empty():
				sim.log_line("  「锐雯」：所选单位已离场 → 不发动", "sys")
			else:
				sim._exhaust_unit(rvx_u)
				var rvr_opts: Array = []
				var rvr_acts: Array = []
				for rvr_u in sim.units:
					if int(rvr_u["side"]) != s:
						continue
					rvr_opts.append("唤醒「%s」" % sim.card_name(String(rvr_u["cid"])))
					rvr_acts.append({"type": "riven_ready", "uid": int(rvr_u["uid"])})
				if rvr_opts.is_empty():
					sim.log_line("  「锐雯」：没有可唤醒的友方单位", "sys")
				else:
					sim.pending_target = {"side": s, "kind": "choice", "cid": rvx_cid,
						"src_uid": -1, "options": rvr_opts, "option_actions": rvr_acts,
						"title": "锐雯：选择要变为活跃的单位"}
		"riven_ready":
			var rvy_u = sim.unit_by_id(int(act.get("uid", -1)))
			if not rvy_u.is_empty():
				rvy_u["exhausted"] = false
				sim._on_unit_ready(rvy_u)
				sim.log_line("  「锐雯」：「%s」变为活跃" % [
					sim.card_name(String(rvy_u["cid"]))], "good")
		"move_all_draw":
			sim.draw_cards(0, 1)
			sim.draw_cards(1, 1)
			sim.log_line("  「米娜·捷足」：每名玩家各抽一张牌", "good")
		"move_all_discard":
			for mv_sd in [0, 1]:
				var mv_hand: Array = sim.ps[mv_sd]["hand"]
				if mv_hand.is_empty():
					continue
				var mv_pick := 0
				var mv_low := 1.0e30
				for mv_i in range(mv_hand.size()):
					var mv_v = sim.ai_discard_value(mv_sd, String(mv_hand[mv_i]))
					if mv_v < mv_low:
						mv_low = mv_v
						mv_pick = mv_i
				var mv_cid := String(mv_hand[mv_pick])
				mv_hand.remove_at(mv_pick)
				sim._trash_add(mv_sd, mv_cid)
				sim.discarded_this_turn[mv_sd] = int(sim.discarded_this_turn[mv_sd]) + 1
				sim.log_line("  「米娜·捷足」：%s 弃置「%s」" % [
					sim.side_name(mv_sd), sim.card_name(mv_cid)], "sys")
		"kennen_flow_play":
			var knp_cid := String(act.get("cid", ""))
			var knp_src := String(act.get("src", ""))
			var knp_card: Dictionary = sim.cards.get(knp_cid, {})
			var knp_e := int(knp_card.get("energy", 0))
			if knp_card.is_empty() or not sim._cost_affordable(s, {"energy": knp_e}):
				sim.log_line("  「凯南」：法力不足以支付 [流转] 费用 → 不打出「%s」" % [
					sim.card_name(knp_cid)], "sys")
			else:
				if knp_e > 0:
					sim._pay_single(s, {"energy": knp_e})
					sim.sync_rune_counters(s)
				sim._kennen_banish_cid = knp_cid
				sim.log_line("  「凯南」：支付 %d 法力作为 [流转] 费用" % knp_e, "sys")
				sim._fizz_play_trash_spell(s, knp_src, knp_cid)
		"rumble_recycle":
			var rr_u = sim.unit_by_id(int(act.get("uid", -1)))
			var rr_src := String(act.get("cid", ""))
			if rr_u.is_empty():
				sim.log_line("  「兰博」：所选友方已离场 → 不发动", "sys")
			else:
				var rr_disc = sim._eff_might(rr_u)
				var rr_cid := String(rr_u.get("cid", ""))
				sim.detach_gear_of(int(rr_u["uid"]))
				sim.units.erase(rr_u)
				if rr_cid != "":
					(sim.ps[s]["deck"] as Array).insert(0, rr_cid)
					sim._on_cards_recycled(s, 1)
				sim.log_line("  「兰博」：回收「%s」（战力 %d）" % [
					sim.card_name(rr_cid), rr_disc], "sys")
				sim.recompute_control()
				# 从废牌堆找「机械」单位，按减费后的费用是否付得起筛选。
				var rr_opts: Array = []
				var rr_acts: Array = []
				var rr_best := ""
				var rr_best_v := -1.0
				for rr_t in (sim.ps[s]["trash"] as Array):
					var rr_tc := String(rr_t)
					var rr_card: Dictionary = sim.cards.get(rr_tc, {})
					if sim.primary_type(rr_card) != sim.CT_UNIT:
						continue
					if not (((rr_card.get("tags", [])) as Array).has("Mech")):
						continue
					var rr_cost := {"energy": maxi(0, int(rr_card.get("energy", 0)) - rr_disc),
						"power": int(rr_card.get("power", 0)),
						"domain": String(rr_card.get("power_domain", ""))}
					if not sim._cost_affordable(s, rr_cost):
						continue
					rr_opts.append("打出「%s」（减费后 %d 费）" % [
						sim.card_name(rr_tc), int(rr_cost["energy"])])
					rr_acts.append({"type": "rumble_play", "cid": rr_tc,
						"discount": rr_disc})
					var rv := float(int(rr_card.get("might", 0)))
					if rv > rr_best_v:
						rr_best_v = rv
						rr_best = rr_tc
				if rr_opts.is_empty():
					sim.log_line("  「兰博」：废牌堆没有可支付的「机械」单位 → 不打出", "sys")
				elif sim._ai_decides(s):
					sim._play_trash_unit_reduced(s, rr_best, rr_disc)
				else:
					rr_opts.append("不打出")
					rr_acts.append({"type": "skip"})
					sim.pending_target = {"side": s, "kind": "choice", "cid": rr_src,
						"src_uid": -1, "options": rr_opts, "option_actions": rr_acts,
						"title": "兰博：从废牌堆打出一名「机械」单位"}
					sim.log_line("  「兰博」：选择一张「机械」单位从废牌堆打出（或跳过）", "sys")
		"rumble_play":
			sim._play_trash_unit_reduced(s, String(act.get("cid", "")),
				int(act.get("discount", 0)))
		"udyr_do":
			var ud_u = sim.unit_by_id(int(act.get("uid", -1)))
			var ud_mode := String(act.get("mode", ""))
			var ud_cid := String(act.get("cid", ""))
			if ud_u.is_empty():
				sim.log_line("  「乌迪尔」：所选单位已离场 → 效果空放", "sys")
			else:
				if int(ud_u.get("udyr_turn", -1)) != sim.turn:
					ud_u["udyr_turn"] = sim.turn
					ud_u["udyr_used"] = []
				var ud_used: Array = ud_u.get("udyr_used", []) as Array
				if not ud_used.has(ud_mode):
					ud_used.append(ud_mode)
				ud_u["udyr_used"] = ud_used
				match ud_mode:
					"damage":
						sim.pending_target = {"side": s, "kind": "spell_damage",
							"src_uid": int(ud_u["uid"]), "cid": ud_cid, "spell": false,
							"n": 2, "bf_only": true, "scope": "any", "shots": 1}
						sim.log_line("  「乌迪尔」：选择战场上的一名单位造成 2 点伤害", "sys")
					"stun":
						sim.pending_target = {"side": s, "kind": "stun_s",
							"src_uid": int(ud_u["uid"]), "cid": ud_cid, "spell": false,
							"scope": "any", "bf_only": true}
						sim.log_line("  「乌迪尔」：选择战场上的一名单位眩晕", "sys")
					"ready":
						if bool(ud_u.get("exhausted", false)):
							ud_u["exhausted"] = false
							sim._on_unit_ready(ud_u)
						sim.log_line("  「乌迪尔」：变为活跃", "good")
					"wander":
						ud_u["wander_s"] = true
						sim.log_line("  「乌迪尔」：本回合获得 [游走]", "good")
		"reinforce_play":
			var rg_cid := String(act.get("cid", ""))
			var rg_others: Array = act.get("others", []) as Array
			for rg_o in rg_others:
				(sim.ps[s]["deck"] as Array).insert(0, String(rg_o))
			sim._on_cards_recycled(s, rg_others.size())
			# 放逐后由你打出（仍须支付减费后的法力与符能）。
			sim.to_banish(s, rg_cid, "增援放逐")
			var rg_b: Array = sim.banished[s]
			var rg_at := rg_b.rfind(rg_cid)
			if rg_at >= 0:
				rg_b.remove_at(rg_at)
			if sim._play_revealed_paid(s, rg_cid, int(act.get("discount", 5))):
				sim.log_line("  「增援」：「%s」被放逐后减费打出" % sim.card_name(rg_cid), "good")
			else:
				sim.to_banish(s, rg_cid, "增援：无法支付费用，保持放逐")
				sim.log_line("  「增援」：「%s」费用不足 → 保持放逐" % sim.card_name(rg_cid), "sys")
		"reinforce_skip":
			for rg_o2 in (act.get("cards", []) as Array):
				(sim.ps[s]["deck"] as Array).insert(0, String(rg_o2))
			sim._on_cards_recycled(s, (act.get("cards", []) as Array).size())
			sim.log_line("  「增援」：不打出，全部回收" , "sys")
		"trash_play_card":
			if not sim.play_card_from_trash(s, String(act.get("cid", ""))):
				sim.log_line("  「无尽秘藏」：无法从废牌堆打出所选牌", "sys")
		"unl044_mode":
			var u44_hi := int(act.get("hi", -1))
			var u44_s := int(act.get("s", s))
			sim._counter_mode_choice = {"hi": u44_hi, "cid": "unl-044-219",
				"mode": String(act.get("mode", "counter"))}
			sim.cycle_react(u44_s, u44_hi)
		"phoenix_play":
			sim._phoenix_play(s)
		"harpoon_victim":
			var hv = sim.unit_by_id(int(act.get("uid", -1)))
			sim._harpoon_after_victim(s, String(act.get("gcid", "")), hv)
		"harpoon_play":
			var hp_cid := String(act.get("cid", ""))
			sim._play_revealed_free(s, hp_cid)
			sim.log_line("  「海兽钓钩」：放逐并免费打出「%s」" % sim.card_name(hp_cid), "good")
			for ho in (act.get("others", []) as Array):
				(sim.ps[s]["deck"] as Array).insert(0, String(ho))
			sim._on_cards_recycled(s, (act.get("others", []) as Array).size())
		"harpoon_skip":
			for hs in (act.get("cards", []) as Array):
				(sim.ps[s]["deck"] as Array).insert(0, String(hs))
			sim._on_cards_recycled(s, (act.get("cards", []) as Array).size())
			sim.log_line("  「海兽钓钩」：不打出，翻顶牌全部回收", "sys")
		"overkill_damage":
			var ok_u = sim.unit_by_id(int(act.get("uid", -1)))
			var ok_n := int(act.get("n", 0))
			if ok_u.is_empty() or ok_n <= 0:
				sim.log_line("  「希维尔」：目标已离场 → 伤害落空", "sys")
			else:
				ok_u["damage"] = int(ok_u["damage"]) + ok_n
				sim.log_line("  「希维尔」：对「%s」造成 %d 点过量伤害" % [
					sim.card_name(String(ok_u["cid"])), ok_n], "bad")
				if sim._lethal_or_replacement(ok_u):
					sim.kill_unit(ok_u)
		"split_bf":
			var sp_bf := int(act.get("bf", 0))
			var sp_left := int(act.get("n", 5))
			var sp_cid := String(act.get("cid", ""))
			var sp_hits := 0
			while sp_left > 0:
				var sp_pool: Array = []
				for sp_u in sim.units:
					if sim.bf_of(int(sp_u["col"]), int(sp_u["row"])) != sp_bf:
						continue
					sp_pool.append(sp_u)
				if sp_pool.is_empty():
					break
				sp_pool.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
				var sp_t: Dictionary = sp_pool[0]
				var sp_need: int = maxi(1, sim._eff_might(sp_t) - int(sp_t.get("damage", 0)))
				var sp_give: int = mini(sp_left, sp_need)
				sp_t["damage"] = int(sp_t.get("damage", 0)) + sp_give
				sp_left -= sp_give
				sp_hits += 1
				if sim._lethal_or_replacement(sp_t):
					sim.kill_unit(sp_t)
			sim.log_line("%s「%s」：对 %s 的 %d 个单位分摊 %d 点伤害" % [
				sim.side_name(s), sim.card_name(sp_cid), sim.bf_label(sp_bf), sp_hits,
				int(act.get("n", 5))], "bad")
		"barrage_x":
			# 弹幕时间第一步：确定支付数量，再选一处战场。
			var bx_n := int(act.get("n", 0))
			var bx_cid := String(act.get("cid", ""))
			var bx_opts: Array = []
			var bx_acts: Array = []
			for bx_bf in [0, 1]:
				bx_opts.append("战场 %s" % sim.bf_label(bx_bf))
				bx_acts.append({"type": "barrage_bf", "bf": bx_bf, "n": bx_n,
					"cid": bx_cid})
			sim.pending_target = {"side": s, "kind": "choice", "cid": bx_cid,
				"options": bx_opts, "option_actions": bx_acts,
				"title": "弹幕时间：选择造成伤害的战场"}
			sim.log_line("  → 支付 %d [A]，选择一处战场" % bx_n, "sys")
		"barrage_bf":
			var bb_bf := int(act.get("bf", 0))
			var bb_n := int(act.get("n", 0))
			var bb_cid := String(act.get("cid", ""))
			if bb_n > 0 and sim.pay_power_any(s, bb_n):
				var bb_hit := 0
				for bb_u in sim.units.duplicate():
					if int(bb_u["side"]) == s or sim.bf_of(int(bb_u["col"]),
							int(bb_u["row"])) != bb_bf:
						continue
					sim._rad_hit(bb_u, bb_n, bb_cid)
					bb_hit += 1
				sim.log_line("%s「%s」：支付 %d [A] → 对 %s 的 %d 名敌方各造成 %d 点伤害" % [
					sim.side_name(s), sim.card_name(bb_cid), bb_n, sim.bf_label(bb_bf), bb_hit,
					bb_n], "bad")
			else:
				sim.log_line("  「弹幕时间」：符能支付失败 → 伤害落空", "sys")
		"grant_gain_uid":
			var ggu = sim.unit_by_id(int(act.get("uid", -1)))
			if ggu.is_empty():
				sim.log_line("  所选单位已离场 → 不给予 [增益]", "sys")
			else:
				sim._grant_gain(ggu)
				sim.log_line("  「%s」获得 [增益]" % sim.card_name(String(ggu["cid"])), "good")
		"pouch_return_unit":
			var pr_u = sim.unit_by_id(int(act.get("uid", -1)))
			if pr_u.is_empty():
				sim.log_line("  「奇妙行囊」：所选单位已离场 → 不收回", "sys")
			else:
				sim._return_unit_to_hand(pr_u)
		"pouch_return_gear":
			sim._return_gear_to_hand(int(act.get("gu", -1)))
		"pouch_return_facedown":
			if not sim._return_facedown_to_hand(s, int(act.get("idx", -1))):
				sim.log_line("  「奇妙行囊」：所选正面朝下的卡牌已不在此处", "sys")
		"flow_attach_detach_draw":
			# 取放自如：选中装备 → 已装配则卸除，否则装配到最强友方 → 抽 1。
			var fad_g = sim._gear_by_uid(int(act.get("uid", -1)))
			if fad_g.is_empty():
				sim.log_line("  「取放自如」：所选装备已不在场，仍抽 1 张", "sys")
				sim.draw_cards(s, 1)
			else:
				var fad_host := int(fad_g.get("host_uid", -1))
				if fad_host >= 0:
					sim.detach_gear_of(fad_host)
					sim.log_line("  「取放自如」：卸除「%s」的装配" % [
						sim.card_name(String(fad_g["cid"]))], "good")
				else:
					var fad_best: Dictionary = {}
					var fad_m := -1
					for fad_u in sim.units:
						if int(fad_u["side"]) == s and sim._eff_might(fad_u) > fad_m:
							fad_m = sim._eff_might(fad_u)
							fad_best = fad_u
					if fad_best.is_empty() 							or not bool(sim.gear_eff_of(fad_g).get("equip", false)):
						sim.log_line("  「取放自如」：没有可装配的武装", "sys")
					else:
						sim.attach_gear(int(fad_g["uid"]), int(fad_best["uid"]))
				sim.draw_cards(s, 1)
		"gain_unit":
			var gu_choice = sim.unit_by_id(int(act.get("uid", -1)))
			if not gu_choice.is_empty():
				sim._grant_gain(gu_choice)
				sim.log_line("  选择：获得 [增益]（现 %d）" % int(gu_choice.get("gain", 0)), "good")
		"recruit_pick":
			# 前来相助：选好单位；若有多处己方战场，再让玩家选落点。
			# roost=true = 已选择支付龙栖峰 [A][A]（FAQ 45）。
			var rp_unit := String(act.get("unit", ""))
			var rp_disc := int(act.get("disc", 3))
			var rp_spell := String(act.get("spell", ""))
			var rp_roost := bool(act.get("roost", false))
			if rp_roost:
				sim._recruit_commit(s, rp_spell, rp_unit, int(act.get("bf", -1)),
					rp_disc, true)
			else:
				var rp_bfs: Array = []
				for rp_b in [0, 1]:
					if int(sim.control[rp_b]) == s:
						rp_bfs.append(rp_b)
				if rp_bfs.is_empty():
					sim.log_line("  选择：没有受你控制的战场 → 不打出", "sys")
				elif rp_bfs.size() == 1:
					sim._recruit_commit(s, rp_spell, rp_unit, int(rp_bfs[0]), rp_disc)
				else:
					var rp_opts: Array = []
					var rp_acts: Array = []
					for rp_b2 in rp_bfs:
						rp_opts.append("打出到 %s" % sim.bf_label(int(rp_b2)))
						rp_acts.append({"type": "recruit_place", "spell": rp_spell,
							"unit": rp_unit, "bf": int(rp_b2), "disc": rp_disc})
					sim.pending_target = {"side": s, "kind": "choice", "cid": rp_spell,
						"src_uid": -1, "options": rp_opts, "option_actions": rp_acts,
						"title": "前来相助：选择打出的战场"}
		"recruit_place":
			sim._recruit_commit(s, String(act.get("spell", "")),
				String(act.get("unit", "")), int(act.get("bf", -1)),
				int(act.get("disc", 3)), bool(act.get("roost", false)))
		"prechain_gear":
			var pg_uid := int(act.get("uid", -1))
			var pg_s := int(act.get("s", s))
			if not sim._pending_spell_cast.is_empty():
				var psc = sim._pending_spell_cast
				sim._pending_spell_cast = {}
				sim._prechain_gear_uid = pg_uid
				sim._prechain_target = -1
				sim._prechain_kind = "gear_target"
				sim._prechain_extra = {"gear_uid": pg_uid, "spell": true,
					"src_cid": String(psc.get("cid", ""))}
				if not sim._open_counter_window(pg_s, String(psc["cid"]),
						int(psc["paid"]), "play_spell", bool(psc["echo"])):
					sim._continue_play_spell(pg_s, String(psc["cid"]),
						int(psc["paid"]), bool(psc["echo"]))
				sim._prechain_gear_uid = -1
				sim._prechain_target = -1
				sim._prechain_kind = ""
				sim._prechain_extra = {}
			elif not sim._react_prechain.is_empty():
				var rpc = sim._react_prechain
				sim._react_prechain = {}
				sim._prechain_gear_uid = pg_uid
				sim._prechain_target = -1
				sim._prechain_kind = "gear_target"
				sim._prechain_extra = {"gear_uid": pg_uid, "spell": true,
					"src_cid": String(rpc.get("cid", ""))}
				sim._react_prechain_commit = rpc.duplicate(true)
				var rpg_ok = sim.cycle_react(int(rpc.get("side", pg_s)),
					int(rpc.get("hi", -1)))
				if not rpg_ok or not sim._react_prechain_commit.is_empty():
					sim._react_prechain_commit = {}
					sim._react_extra_decision = {}
					sim.log_line("  [反应] 装备目标已选，但时机已变 → 本次响应作废", "sys")
				sim._prechain_gear_uid = -1
				sim._prechain_target = -1
				sim._prechain_kind = ""
				sim._prechain_extra = {}
		"equip_alt_pay":
			# 选「支付费用」后：人类且手动支付开启 → 先挂起选符文，再真正装配。
			var ep_gu := int(act.get("gear_uid", -1))
			var ep_s := int(act.get("s", s))
			var ep_g = sim._gear_by_uid(ep_gu)
			var ep_ec: Dictionary = sim._equip_cost_for(ep_g) if not ep_g.is_empty() else {}
			if sim.manual_pay_ui and sim._human_controls(ep_s) and not ep_ec.is_empty() \
					and (int(ep_ec.get("power", 0)) > 0 or int(ep_ec.get("energy", 0)) > 0):
				sim.pending_target = {"side": ep_s, "kind": "equip_pay",
					"gear_uid": ep_gu, "s": ep_s,
					"pw": int(ep_ec.get("power", 0)),
					"pd": String(ep_ec.get("domain", "")),
					"en": int(ep_ec.get("energy", 0))}
				sim.log_line("  [装配]：请选择回收/横置的符文支付费用", "sys")
			else:
				sim.begin_equip(ep_gu, ep_s, false, "pay")
		"equip_alt_exhaust":
			sim.begin_equip(int(act.get("gear_uid", -1)), int(act.get("s", s)),
				false, "exhaust")
		"equip_destroy_cost":
			# 破败王者之刃：人类选定摧毁的友方单位后继续装配。
			var ed_u = sim.unit_by_id(int(act.get("uid", -1)))
			var ed_gu := int(act.get("gear_uid", -1))
			var ed_s := int(act.get("s", s))
			if ed_u.is_empty() or int(ed_u["side"]) != ed_s:
				sim.log_line("  [装配]：所选友方单位已离场 → 取消装配", "sys")
			else:
				sim.log_line("  [装配] 费用：「%s」摧毁友方单位「%s」" % [
					sim.card_name(String((sim._gear_by_uid(ed_gu) as Dictionary).get("cid", ""))),
					sim.card_name(String(ed_u["cid"]))], "bad")
				sim.kill_unit(ed_u)
				sim.begin_equip(ed_gu, ed_s, false, "", true)
		"equip_alt_exhaust_pick":
			var eep_u = sim.unit_by_id(int(act.get("uid", -1)))
			var eep_s := int(act.get("s", s))
			var eep_gu := int(act.get("gear_uid", -1))
			if eep_u.is_empty() or int(eep_u["side"]) != eep_s \
					or bool(eep_u.get("exhausted", false)):
				sim.log_line("  [装配]：所选友方单位已离场/已休眠 → 费用未支付", "sys")
			else:
				sim._exhaust_unit(eep_u)
				sim.log_line("  [装配]「%s」：让「%s」休眠作为费用" % [
					sim.card_name(String(sim._gear_by_uid(eep_gu).get("cid", ""))),
					sim.unit_name(eep_u)], "sys")
				sim.begin_equip(eep_gu, eep_s, false, "exhaust_paid")
		"portal_ready":
			# 便携传送门：支付 [C]，让此处一名单位变为活跃。
			var pr_u2 = sim.unit_by_id(int(act.get("uid", -1)))
			var pr_bf2 := int(act.get("bf", -1))
			var pr_c2 := {"power": 1, "domain": ""}
			if pr_u2.is_empty() or sim.bf_of(int(pr_u2["col"]), int(pr_u2["row"])) != pr_bf2:
				sim.log_line("  选择：所选单位已不在该战场 → 不唤醒", "sys")
			elif not sim._cost_affordable(s, pr_c2):
				sim.log_line("  选择：付不起 [C] → 不唤醒", "sys")
			else:
				sim._pay_single(s, pr_c2)
				sim.sync_rune_counters(s)
				pr_u2["exhausted"] = false
				sim._on_unit_ready(pr_u2)
				sim.log_line("  选择：支付 [C] → 「%s」变为活跃" % [
					sim.card_name(String(pr_u2["cid"]))], "good")
		"replay_haste":
			# 时空裂隙：被打回的 [急速] 单位由拥有者决定是否支付额外费用。
			# 支付 → 活跃进场；不支付 / 付不起 → 休眠进场。之后才结算打出效果。
			var rh_s := int(act.get("s", s))
			var rh_uid := int(act.get("uid", -1))
			var rh_cid := String(act.get("cid", ""))
			var rh_u = sim.unit_by_id(rh_uid)
			if rh_u.is_empty():
				sim.log_line("  时空裂隙：被打回的单位已离场 → 跳过 [急速] 选择", "sys")
			else:
				var rh_pay := bool(act.get("pay", false))
				var rh_hc = sim.haste_extra_cost(rh_s, rh_cid)
				var rh_cost := {"energy": int(rh_hc["energy"]),
					"power": int(rh_hc["power"]),
					"domain": String(rh_hc["power_domain"])}
				if rh_pay and sim._cost_affordable(rh_s, rh_cost):
					sim._pay_single(rh_s, rh_cost)
					sim.sync_rune_counters(rh_s)
					rh_u["exhausted"] = false
					sim.log_line("  「%s」：支付 [急速] 额外费用 → 活跃进场" % [
						sim.card_name(rh_cid)], "good")
				else:
					rh_u["exhausted"] = true
					sim.log_line("  「%s」：%s → 休眠进场" % [
						sim.card_name(rh_cid),
						"付不起 [急速] 额外费用" if rh_pay else "不支付 [急速]"], "sys")
				sim.apply_on_play(rh_s, sim.cards.get(rh_cid, {}), rh_uid)
		"offhand_haste":
			# 雷克塞光环：从手牌以外打出的单位（含指示物）由拥有者决定是否支付
			# [急速] 额外费用。支付 → 活跃进场；不支付 / 付不起 → 休眠进场。
			# 打出效果已在进场时结算，这里不再 apply_on_play。
			var oh_s := int(act.get("s", s))
			var oh_uid := int(act.get("uid", -1))
			var oh_u = sim.unit_by_id(oh_uid)
			if oh_u.is_empty():
				sim.log_line("  「雷克塞」：选中的单位已离场 → 跳过 [急速] 选择", "sys")
			else:
				var oh_pay := bool(act.get("pay", false))
				var oh_cost: Dictionary = (act.get("cost", {}) as Dictionary).duplicate(true)
				if oh_cost.is_empty():
					oh_cost = sim._offhand_haste_cost_for(oh_s, oh_u)
				if oh_pay and sim._cost_affordable(oh_s, oh_cost):
					sim._pay_single(oh_s, oh_cost)
					sim.sync_rune_counters(oh_s)
					oh_u["exhausted"] = false
					sim.log_line("  %s：支付 [急速] 额外费用 → 活跃进场" % [
						sim._offhand_subject(oh_u)], "good")
				else:
					oh_u["exhausted"] = true
					sim.log_line("  %s：%s → 休眠进场" % [
						sim._offhand_subject(oh_u),
						"付不起 [急速] 额外费用" if oh_pay else "不支付 [急速]"], "sys")
			sim._pump_offhand_haste()
		"move_ally_base":
			# 冷面摆渡人：将所选友方单位移回其基地。
			var mab_ch = sim.unit_by_id(int(act.get("uid", -1)))
			if mab_ch.is_empty() or int(mab_ch["side"]) != s:
				sim.log_line("  选择：所选友方单位已离场 → 不移动", "sys")
			else:
				sim._move_unit_to_base(mab_ch)
				sim.log_line("  选择：将友方「%s」移回基地" % [
					sim.card_name(String(mab_ch["cid"]))], "good")
		"move_base_own_pick":
			sim._move_base_own_pick(s, act)
		"move_base_own_done":
			var mboc := String(act.get("cid", ""))
			sim.log_line("「%s」：选择完成，移回基地结算结束" % sim.card_name(mboc), "sys")
			sim._finish_spell_owner(s, mboc)
		"bounce_enemy_unit":
			# 祸心陌客：所选敌方单位返回其所属手牌（[法盾] 按常规当场支付）。
			var beu = sim.unit_by_id(int(act.get("uid", -1)))
			if beu.is_empty() or int(beu["side"]) == s:
				sim.log_line("  选择：所选敌方单位已离场 → 不弹回", "sys")
			elif not sim.shield_gate(s, beu):
				sim.log_line("  选择：付不起 [法盾] → 不弹回", "sys")
			else:
				var beu_name = sim.unit_name(beu)
				if bool(beu.get("is_token", false)) or String(beu["cid"]) == "":
					# 指示物不是实体卡：返回手牌 = 移出游戏（不能往手牌塞空 cid）
					sim.detach_gear_of(int(beu["uid"]))
					for ch in sim.units:
						if int(ch["uid"]) == int(beu["uid"]):
							sim.units.erase(ch)
							break
					sim.log_line("  选择：敌方指示物「%s」移出游戏" % beu_name, "good")
				else:
					sim._return_unit_to_hand(beu)
					sim.log_line("  选择：敌方「%s」返回其所属手牌" % beu_name, "good")
		"swap_shadow_clone":
			sim._swap_with_shadow_clone(s, int(act.get("src_uid", -1)),
				int(act.get("clone_uid", -1)))
		"shadow_clone_banish":
			# 影分身「你可以选择放逐」：选完后（链上结算时才）放逐并给予 [强攻N]。
			var scb_u = sim.unit_by_id(int(act.get("uid", -1)))
			var scb_cid := String(act.get("cid", ""))
			var scb_n := int(act.get("n", 4))
			if scb_u.is_empty():
				sim.log_line("  「影分身」进攻：影分身已离场 → 不放逐", "sys")
			elif not (sim.ps[int(scb_u["side"])]["trash"] as Array).has(scb_cid):
				sim.log_line("  「影分身」进攻：所选「%s」已不在废牌堆 → 不放逐" % [
					sim.card_name(scb_cid)], "sys")
			elif sim._use_trigger_chain():
				var scb_s := int(scb_u["side"])
				sim._place_trigger_items([{"owner": scb_s, "cid": "ven-t05",
					"display_cid": "ven-t05",
					"kind": "shadow_clone_banish_assault",
					"payload": {"side": scb_s, "uid": int(scb_u["uid"]),
						"banish_cid": scb_cid, "n": scb_n}}])
				sim.log_line("  「影分身」进攻：放逐废牌堆「%s」的触发进入结算链" % [
					sim.card_name(scb_cid)], "sys")
			else:
				var scb_s2 := int(scb_u["side"])
				(sim.ps[scb_s2]["trash"] as Array).erase(scb_cid)
				sim.to_banish(scb_s2, scb_cid)
				scb_u["assault_s"] = int(scb_u.get("assault_s", 0)) + scb_n
				sim.log_line("  「影分身」进攻：放逐废牌堆的「%s」→ 本回合 [强攻%d]" % [
					sim.card_name(scb_cid), scb_n], "good")
		"exhaust_mode":
			sim._apply_exhaust_mode(s, int(act.get("uid", -1)),
				String(act.get("cid", "")), String(act.get("mode", "")))
		"exhaust_choice":
			sim._apply_exhaust_choice(s, int(act.get("uid", -1)),
				String(act.get("cid", "")), String(act.get("id", "")))
		"fizz_play_trash":
			sim._fizz_play_trash_spell(s, String(act.get("src", "")),
				String(act.get("cid", "")))
		"stun_enemy_unit":
			var seu = sim.unit_by_id(int(act.get("uid", -1)))
			if seu.is_empty() or int(seu["side"]) == s:
				sim.log_line("  选择：所选敌方单位已离场 → 不眩晕", "sys")
			elif sim._untargetable_by_enemy(seu):
				sim.log_line("  选择：该敌方单位无法被指定 → 不眩晕", "sys")
			elif not sim.shield_gate(s, seu):
				sim.log_line("  选择：付不起 [法盾] → 不眩晕", "sys")
			else:
				seu["stunned"] = true
				sim.log_line("  选择：「%s」被眩晕（本回合无法造成战斗伤害）" % [
					sim.card_name(String(seu["cid"]))], "bad")
		"pay_debuff":
			var pd_cost: Dictionary = act.get("cost", {})
			if not sim._cost_affordable(s, pd_cost):
				sim.log_line("  选择支付减益：费用不足 → 不支付", "sys")
			else:
				sim._pay_single(s, pd_cost)
				sim.sync_rune_counters(s)
				var pd_u = sim.unit_by_id(int(act.get("uid", -1)))
				if not pd_u.is_empty():
					var pd_n2 := int(act.get("n", 1))
					pd_u["buff_s"] = int(pd_u.get("buff_s", 0)) - pd_n2
					var pd_fl := int(act.get("floor", 0))
					if pd_fl > 0 and int(sim._base_card_might(pd_u)) + int(pd_u.get("buff_s", 0)) < pd_fl:
						pd_u["buff_s"] = pd_fl - int(sim._base_card_might(pd_u))
					sim.log_line("  选择：支付费用 → 「%s」本回合 [S]-%d（现 %d）" % [
						sim.card_name(String(pd_u["cid"])), pd_n2, sim._eff_might(pd_u)], "bad")
					sim._kill_lethal_damaged()
		"declare_ban":
			var db_cid := String(act.get("cid", ""))
			if db_cid != "":
				sim.spell_ban_name[1 - s] = sim.card_name(db_cid)
				sim.log_line("  选择：宣告法术「%s」→ 对手无法打出同名法术" % [
					sim.card_name(db_cid)], "gold")
		"legend_op_confirm":
			# 可选传奇技能确认「使用」：按正常费用/休眠口径执行该 op。
			sim._legend_busy = true
			var lo_conf_did = sim._legend_apply_op(s, act.get("op", {}) as Dictionary,
				act.get("ctx", {}) as Dictionary)
			sim._legend_busy = false
			if lo_conf_did:
				sim.cue_fired.emit("legendary", {"side": s, "event": "trigger"})
		"legend_event_confirm":
			# 可选触发式传奇确认「发动」：按原始事件重新走上链/即时结算。
			var le_event := String(act.get("event", ""))
			var le_side := int(act.get("side", s))
			var le_ctx: Dictionary = (act.get("ctx", {}) as Dictionary).duplicate(true)
			le_ctx["_legend_confirmed"] = true
			sim._legend_resolve_event(le_side, le_event,
				act.get("ops", []) as Array, le_ctx)
		"legend_siren_confirm", "legend_siren_skip":
			# 星籁歌姬减费确认：确认则休眠；随后从支付前重新进入 _play_spell。
			var ls_s := int(act.get("s", s))
			var lq: Dictionary = sim.pending_siren_play
			sim.pending_siren_play = {}
			if String(act.get("type", "")) == "legend_siren_confirm":
				sim._apply_legend_siren(ls_s)
			sim.siren_skip[ls_s] = true
			if not lq.is_empty():
				var lq_cid := String(lq.get("cid", ""))
				sim._play_spell(int(lq.get("hi", -1)), lq_cid,
					sim.cards.get(lq_cid, {}), sim.eff_of(lq_cid))
		"legend_event_target":
			var leu_s := int(act.get("side", s))
			var que: Dictionary = (act.get("ctx", {}) as Dictionary).duplicate(true)
			que["uid"] = int(act.get("uid", -1))
			que["_legend_target_picked"] = true
			sim._legend_resolve_event(leu_s, String(act.get("event", "")),
				act.get("ops", []) as Array, que)
		"legend_t_pick":
			var lt_s := int(act.get("s", s))
			var lt_uid := int(act.get("uid", -1))
			sim.pending_legend_t = {}
			sim.legend_t_target[lt_s] = lt_uid
			if not sim._activate_table_legend(lt_s):
				sim.legend_t_target[lt_s] = -1
				sim.clear_manual_recycle(lt_s)
		"legend_t_cancel":
			var lc_s := int(act.get("s", s))
			sim.pending_legend_t = {}
			sim.legend_t_target[lc_s] = -1
			# 目标选择阶段取消 → 之前手动回费点选的符文不再适用。
			sim.clear_manual_recycle(lc_s)
			sim.log_line("  传奇 [T]：取消目标选择", "sys")
		"ambush_pay_energy", "ambush_pay_power":
			var ab_s := int(act.get("s", s))
			var aq: Dictionary = sim.pending_ambush_cost
			sim.pending_ambush_cost = {}
			if not aq.is_empty():
				sim._finish_ambush_set(ab_s, int(aq.get("hi", -1)),
					String(aq.get("loc", "")),
					String(act.get("type", "")) == "ambush_pay_energy")
		"peek2_play":
			# 虚空遁地兽：放逐并打出展示的一张，其余回收；传奇休眠。
			var p2_cid := String(act.get("cid", ""))
			var p2_other := String(act.get("other", ""))
			var p2_deck: Array = sim.ps[s]["deck"]
			var p2_c: Dictionary = sim.cards.get(p2_cid, {})
			if p2_c.is_empty():
				if p2_other != "":
					p2_deck.insert(0, p2_other)
					sim._on_cards_recycled(s, 1)
				return
			var p2_cost := {"energy": int(p2_c.get("energy", 0)),
				"power": int(p2_c.get("power", 0)),
				"domain": String(p2_c.get("power_domain", ""))}
			if not sim._cost_affordable(s, p2_cost):
				p2_deck.insert(0, p2_cid)
				if p2_other != "":
					p2_deck.insert(0, p2_other)
				sim._on_cards_recycled(s, 1 + (1 if p2_other != "" else 0))
				sim.log_line("  传奇「虚空遁地兽」：费用不足 → 「%s」与其余卡回收" % [
					sim.card_name(p2_cid)], "sys")
				return
			var p2_pay := p2_c.duplicate(true)
			p2_pay["id"] = p2_cid
			sim.spend_runes(s, p2_pay)
			(sim.banished[s] as Array).append(p2_cid)
			sim._play_revealed_free(s, p2_cid)
			(sim.banished[s] as Array).erase(p2_cid)
			sim.log_line("  传奇「虚空遁地兽」：放逐并打出「%s」" % [
				sim.card_name(p2_cid)], "good")
			if p2_other != "":
				p2_deck.insert(0, p2_other)
				sim._on_cards_recycled(s, 1)
		"peek2_skip":
			# 选择不打出：两张牌回收；传奇休眠已是发动费用，不因放弃而恢复。
			var p2s_cards: Array = act.get("cards", [])
			for cid3 in p2s_cards:
				(sim.ps[s]["deck"] as Array).insert(0, String(cid3))
			sim._on_cards_recycled(s, p2s_cards.size())
			sim.log_line("  传奇「虚空遁地兽」：选择不打出 → 全部回收（传奇保持休眠）", "sys")
		"trash_spell":
			var ts_cid := String(act.get("cid", ""))
			var tr: Array = sim.ps[s]["trash"]
			var at := tr.rfind(ts_cid)
			if at < 0:
				sim.log_line("  「%s」已不在废牌堆 → 不打出" % sim.card_name(ts_cid), "sys")
				return
			tr.remove_at(at)
			var tc: Dictionary = sim.cards.get(ts_cid, {})
			var ts_pw := int(tc.get("power", 0))
			if ts_pw > 0:
				sim._pay_single(s, {"power": ts_pw,
					"domain": String(tc.get("power_domain", ""))})
				sim.sync_rune_counters(s)
			sim.log_line("  从废牌堆打出法术「%s」（无视法力，支付符能）" % [
				sim.card_name(ts_cid)], "good")
			sim.pending_spell = {"side": s, "cid": ts_cid}
			sim.apply_on_play(s, tc, -1)
			sim.pending_spell = {}
			(sim.ps[s]["deck"] as Array).insert(0, ts_cid)
			sim._on_cards_recycled(s, 1)
			sim._on_spell_cast_triggers(s, ts_cid, 0)
		"draw":
			sim.draw_cards(s, int(act.get("n", 1)))
			sim.log_line("  选择：抽 %d 张" % int(act.get("n", 1)), "good")
		"channel":
			var ch_n = sim.channel_exhausted_rune(s, int(act.get("n", 1)))
			sim.log_line("  选择：召出 %d 枚休眠符文" % ch_n, "good")
		"ready_unit":
			var ru = sim.unit_by_id(int(act.get("uid", -1)))
			if not ru.is_empty():
				ru["exhausted"] = false
				sim._on_unit_ready(ru)
				sim.log_line("  选择：让「%s」变为活跃" % sim.card_name(String(ru["cid"])), "good")
		"ready_legend":
			sim.legend_ready[s] = true
			sim.log_line("  选择：传奇变为活跃", "good")
		"ready_rune":
			var rr = sim._ready_runes_n(s, int(act.get("n", 1)))
			sim.log_line("  选择：唤醒 %d 枚符文" % rr, "good")
		"destroy_gear":
			var dg = sim._gear_by_uid(int(act.get("uid", -1)))
			if not dg.is_empty():
				var dg_cid := String(dg["cid"])
				sim._destroy_gear_by_uid(int(dg["uid"]))
				sim.log_line("  选择：摧毁装备「%s」" % sim.card_name(dg_cid), "bad")
				var dg_gain_uid := int(act.get("gain_uid", -1))
				var dg_gain_u = sim.unit_by_id(dg_gain_uid)
				if not dg_gain_u.is_empty():
					sim._grant_gain(dg_gain_u)
					sim.log_line("  →「%s」获得 [增益]（现 %d）" % [
						sim.card_name(String(dg_gain_u["cid"])), int(dg_gain_u["gain"])], "good")
				if bool(act.get("gain_power", false)):
					sim.add_resource(s, 0, 2, "")
					sim.log_line("  → [获得][A][A]", "good")
		"destroy_unit":
			var du = sim.unit_by_id(int(act.get("uid", -1)))
			if not du.is_empty():
				var du_cid := String(du["cid"])
				sim.kill_unit(du)
				sim.log_line("  选择：摧毁「%s」" % sim.card_name(du_cid), "bad")
				var du_gain = sim.unit_by_id(int(act.get("gain_uid", -1)))
				if not du_gain.is_empty() or bool(act.get("gain_power", false)):
					sim.add_resource(s, 0, 2, "")
					sim.log_line("  → [获得][A][A]", "good")
		"consume_gains_channel":
			var cgc_want := int(act.get("n", 0))
			var cgc_got := 0
			for cg_u in sim.units:
				if int(cg_u["side"]) != s:
					continue
				while cgc_got < cgc_want and int(cg_u.get("gain", 0)) > 0:
					cg_u["gain"] = int(cg_u["gain"]) - 1
					cgc_got += 1
			if cgc_got > 0:
				var cgc_rn = sim.channel_exhausted_rune(s, cgc_got)
				sim.log_line("  选择：消耗 %d 个 [增益] → 召出 %d 枚休眠符文" % [
					cgc_got, cgc_rn], "good")
		"anvil_play":
			sim.play_anvil_card(s, String(act.get("cid", "")),
				int(act.get("anvil_uid", -1)))
		"gear_activate":
			# 符刃铁砧弹窗 → 选择发动 [T]（费用由 choice_pay 支付页处理）。
			sim.activate_gear(int(act.get("gu", -1)), s)
		"preplay_gain":
			var pg_s := int(act.get("s", s))
			var pg_need := int(act.get("n", 0))
			var pg_left := pg_need
			for pg_u in sim.units:
				if int(pg_u["side"]) != pg_s or pg_left <= 0:
					continue
				while pg_left > 0 and int(pg_u.get("gain", 0)) > 0:
					pg_u["gain"] = int(pg_u["gain"]) - 1
					pg_left -= 1
			sim.preplay_discount[pg_s] = pg_need
			sim.preplay_decided[pg_s] = true
			sim.log_line("  「海妖猎手」：消耗 %d 个 [增益] → 费用 -%d" % [pg_need, pg_need], "good")
			sim._resume_preplay(pg_s)
		"preplay_tag_destroy":
			# 追猎雪狼：带上玩家选定的单位重入 play_card（额外费用在 prepay 里结算）。
			var ptd_s := int(act.get("s", s))
			sim.preplay_tag_destroy_uid[ptd_s] = int(act.get("uid", -1))
			sim.preplay_tag_destroy_decided[ptd_s] = true
			sim.play_card(int(act.get("hi", -1)), int(act.get("col", -1)),
				bool(act.get("haste", false)), int(act.get("row", -1)))
			sim.preplay_tag_destroy_decided[ptd_s] = false
			sim.preplay_tag_destroy_uid[ptd_s] = -1
		"preplay_destroy":
			var pd_s := int(act.get("s", s))
			if bool(act.get("unit", false)):
				var pd_u = sim.unit_by_id(int(act.get("uid", -1)))
				if not pd_u.is_empty():
					sim.log_line("  「莱卓斯」：摧毁友方「%s」作为额外费用" % [
						sim.card_name(String(pd_u["cid"]))], "bad")
					sim.kill_unit(pd_u)
			else:
				var pd_g = sim._gear_by_uid(int(act.get("uid", -1)))
				if not pd_g.is_empty():
					sim.log_line("  「莱卓斯」：摧毁友方装备「%s」作为额外费用" % [
						sim.card_name(String(pd_g["cid"]))], "bad")
					sim._destroy_gear_by_uid(int(pd_g["uid"]))
			sim.preplay_discount[pd_s] = int(sim.preplay_discount[pd_s]) + 1
			sim._open_preplay_choice(pd_s)
		"preplay_done":
			var pdone_s := int(act.get("s", s))
			sim.preplay_decided[pdone_s] = true
			sim._resume_preplay(pdone_s)
		"preplay_cancel":
			var pc_s := int(act.get("s", s))
			sim.preplay_choice = {}
			sim.preplay_decided[pc_s] = false
			sim.preplay_discount[pc_s] = 0
			sim.log_line("  「莱卓斯」：取消打出", "sys")
		"standby_play":
			# 艾娃：支付 [A] → 从手牌正面打出待命单位到当前战场
			var sp_cid := String(act.get("cid", ""))
			var sp_bf := int(act.get("bf", -1))
			var sp_hand: Array = sim.ps[s]["hand"]
			var sp_at := sp_hand.rfind(sp_cid)
			if sp_at >= 0 and sim._cost_affordable(s, {"power_any": 1}) \
					and sim._is_unit_card(sp_cid):
				sim.pay_extra_cost(s, {"power_any": 1})
				sp_hand.remove_at(sp_at)
				var sp_card: Dictionary = sim.cards[sp_cid]
				var sp_uid = sim.uid_seq
				sim.uid_seq += 1
				sim.units.append({"uid": sp_uid, "cid": sp_cid, "side": s,
					"col": int(sim.RIFT) if sp_bf == 2 else int(sim._first_bf_col(sp_bf)),
					"row": sim.BF_ROW, "exhausted": true, "damage": 0, "buff_s": 0,
					"move_count": 0, "immune": false, "card": sp_card, "empowered": 0})
				sim.log_line("  「艾娃」：支付 [A] → 从手牌打出 [待命]「%s」" % [
					sim.card_name(sp_cid)], "good")
				sim.apply_on_play(s, sp_card, sp_uid)
		"consume_gain_ready":
			for cg_u2 in sim.units:
				if int(cg_u2["side"]) == s and int(cg_u2.get("gain", 0)) > 0:
					cg_u2["gain"] = int(cg_u2["gain"]) - 1
					break
			var cgr_u = sim.unit_by_id(int(act.get("uid", -1)))
			if not cgr_u.is_empty():
				cgr_u["exhausted"] = false
				sim._on_unit_ready(cgr_u)
				sim._grant_gain(cgr_u)
				sim.log_line("  选择：消耗 1 个 [增益] →「%s」获得 [增益] 并变为活跃" % [
					sim.card_name(String(cgr_u["cid"]))], "good")
		"springs_move":
			# 流星疗泉：玩家确认并选定要移回基地的那名单位。
			var sm_u = sim.unit_by_id(int(act.get("uid", -1)))
			if sm_u.is_empty() or int(sm_u["side"]) != s:
				sim.log_line("  流星疗泉：所选单位已离场 → 不移动", "sys")
			else:
				sim.log_line("  「流星疗泉」：「%s」移回基地" % [
					sim.card_name(String(sm_u["cid"]))], "good")
				# 关键：必须走移动流程，才会触发「移动时」效果（天角牧者抽牌等）。
				sim.move_unit_loc(int(sm_u["uid"]), sim.LOC_BASE, true)
		"duel_start_predict_pay":
			# 黛安娜「对决在此处开始」：人类选「支付」后再扣费并 [洞察]。
			sim._pay_duel_start_predict(int(act.get("owner", s)),
				String(act.get("cid", "")), int(act.get("n", 0)))
		"move_empower_src":
			# 黑心商人第一步：已选「解除谁」→ 再让人类选「强化谁」。
			var me_s := int(act.get("s", s))
			var me_src: Dictionary = act.get("src", {}) as Dictionary
			var me_tgts: Array = sim._move_empower_tgt_candidates(me_s)
			var me_opts: Array = []
			var me_acts: Array = []
			for dv in me_tgts:
				var d: Dictionary = dv
				me_opts.append("强化%s" % String(d.get("label", "")))
				me_acts.append({"type": "move_empower_tgt", "s": me_s,
					"cid": String(act.get("cid", "")),
					"src": me_src.duplicate(true), "tgt": d.duplicate(true)})
			if me_opts.is_empty():
				sim._move_empower_remove(me_s, me_src)
				sim.log_line("  「%s」：没有可强化的友方单位/装备 → 强化转移落空" % [
					sim.card_name(String(act.get("cid", "")))], "sys")
			else:
				sim.pending_target = {"side": me_s, "kind": "choice",
					"cid": String(act.get("cid", "")), "src_uid": -1,
					"title": "黑心商人：强化哪个友方物体？",
					"options": me_opts, "option_actions": me_acts}
				sim.log_line("%s「%s」：选择要强化的目标" % [
					sim.side_name(me_s), sim.card_name(String(act.get("cid", "")))], "sys")
		"move_empower_tgt":
			# 黑心商人第二步：解除来源强化，再把强化给所选目标（含传奇）。
			var me2_s := int(act.get("s", s))
			var me2_src: Dictionary = act.get("src", {}) as Dictionary
			var me2_tgt: Dictionary = act.get("tgt", {}) as Dictionary
			sim._move_empower_remove(me2_s, me2_src)
			sim._move_empower_grant(me2_s, me2_tgt)
			sim.log_line("  「%s」：解除「%s」的强化 → 强化「%s」" % [
				sim.card_name(String(act.get("cid", ""))),
				sim._move_empower_name(me2_s, me2_src),
				sim._move_empower_name(me2_s, me2_tgt)], "gold")
		"banish_replay_land":
			# 时空裂隙 FAQ 44：拥有者在冲突落点中选择其一（原位置 / 龙栖峰）。
			sim._banish_replay_land(int(act.get("s", s)), String(act.get("cid", "")),
				int(act.get("col", -1)), int(act.get("row", -1)),
				bool(act.get("roost", false)), int(act.get("owner", -1)))
		"ekko_recall_pay":
			# FAQ 17 艾克：人类选好弃哪张手牌后，弃牌 → 付 [1]+[C] → 横置 → 入链。
			sim._ekko_recall_pay(int(act.get("s", s)), int(act.get("uid", -1)),
				act.get("skill", {}) as Dictionary, int(act.get("hi", -1)))
		"ekko_recall_cancel":
			# 取消弃牌 = 本次技能不发动（不付款、不横置）。
			sim.clear_manual_recycle(int(act.get("s", s)))
			sim.log_line("  「艾克」：取消发动技能（不付款、不横置）", "sys")
		"skip":
			sim.log_line("  选择：不执行", "sys")
		"extra_cost_gain_pick":
			# 荣耀召唤：玩家选好消耗谁的 [增益]，继续走额外费用支付 / 打出流程。
			sim._resume_extra_cost(s, act.get("q", {}) as Dictionary, true,
				int(act.get("uid", -1)))
		"extra_cost_gain_cancel":
			sim.log_line("  「%s」：取消支付额外费用" % sim.card_name(String(
				(act.get("q", {}) as Dictionary).get("cid", ""))), "sys")
			sim._resume_extra_cost(s, act.get("q", {}) as Dictionary, false)
		"extra_cost_destroy_pick":
			# 牺牲：玩家选好要摧毁的友军，记下 uid 并回到响应窗入链付款处精确摧毁。
			var ecd_cid := String(act.get("cid", ""))
			var ecd_hi := int(act.get("hi", -1))
			sim._react_extra_decision = {"cid": ecd_cid, "hi": ecd_hi, "paid": true,
				"destroy_uid": int(act.get("uid", -1))}
			sim.cycle_react(s, ecd_hi)
		"extra_cost_destroy_cancel":
			# 牺牲：放弃 → 按「不支付强制费用」处理（play_block_reason 会撤销本次响应）。
			var ecc_cid := String(act.get("cid", ""))
			var ecc_hi := int(act.get("hi", -1))
			sim._react_extra_decision = {"cid": ecc_cid, "hi": ecc_hi, "paid": false}
			sim.cycle_react(s, ecc_hi)
		"destroy_gear_by_uid":
			# 废物利用：摧毁所选装备（可选）
			var dgb = sim._gear_by_uid(int(act.get("uid", -1)))
			if dgb.is_empty():
				sim.log_line("  选择：所选装备已不在场 → 不摧毁", "sys")
			else:
				var dgb_name = sim.card_name(String(dgb["cid"]))
				sim._destroy_gear_by_uid(int(act.get("uid", -1)))
				sim.log_line("  选择：摧毁装备「%s」" % dgb_name, "good")
		"unit_skill":
			# 技能菜单：执行所选技能（费用已在 _defer_choice_pay / activate_unit 支付）。
			sim.activate_unit(int(act.get("uid", -1)), s, act.get("skill", {}) as Dictionary)
		"promise_banish":
			# 光明未来：放逐所选牌并回收其余顶牌。
			sim._promise_banish_apply(int(act.get("side", s)), String(act.get("card", "")))
		"ready_object":
			# 加速之门 / 杰斯：唤醒一个休眠的物体；还有次数就继续弹选择页。
			var ro_s := int(act.get("side", s))
			var ro_cand := {"kind": String(act.get("kind", "")),
				"uid": int(act.get("uid", -1)), "idx": int(act.get("idx", -1))}
			sim._ready_object_apply(ro_s, ro_cand)
			var ro_left := int(act.get("left", 0))
			if ro_left > 0:
				sim.begin_ready_object_pick(ro_s, ro_left, String(act.get("title", "")),
					int(act.get("exclude_uid", -1)),
					bool(act.get("include_legend", true)))
		"gear_recycle_pick":
			# 拾荒小能手：逐张选择要回收的废牌；选满后继续发动装备 [T]。
			var grp_side := int(act.get("side", s))
			var grp_gu := int(act.get("gu", -1))
			var grp_i := int(act.get("trash_index", -1))
			var grp_trash: Array = sim.ps[grp_side]["trash"]
			if grp_i >= 0 and grp_i < grp_trash.size():
				var grp_cid := String(grp_trash[grp_i])
				grp_trash.remove_at(grp_i)
				(sim.ps[grp_side]["deck"] as Array).insert(0, grp_cid)
				sim._on_cards_recycled(grp_side, 1)
				sim.log_line("  回收「%s」到主牌堆底（发动费用）" % sim.card_name(grp_cid), "sys")
			var grp_left := int(act.get("left", 0))
			if grp_left > 0:
				sim.begin_gear_recycle_pick(grp_gu, grp_side, grp_left)
			else:
				sim.gear_recycle_prepaid[str(grp_gu)] = true
				sim.activate_gear(grp_gu, grp_side)
