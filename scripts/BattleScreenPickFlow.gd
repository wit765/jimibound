extends RefCounted
## BattleScreenPickFlow（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _refresh_pick(screen: Variant) -> void:
	if screen.sim == null or int(screen.sim.winner) != -1:
		if screen.pick_panel != null:
			screen.pick_panel.visible = false
		return
	# 完美谢幕：模式内的选目标浮层结算完后，幂等续上「是否支付费用重复」询问。
	# 客机不本地续链：等房主快照（否则会在本端提前吃掉一次待决）。
	if not screen._net_client():
		screen.sim.resume_echo_repeat()
	# 提示浮层延迟（官方：等最近一次拖拽/点牌松手 + delayMs 再弹）。
	# 只延迟「刚操作完立刻要弹」的这一刻，避免手指还没松开界面就跳变；
	# 到点由 prompt_timer 重新 render 一次。
	var since_release: int = Time.get_ticks_msec() - screen._last_card_release_ms
	if screen.PROMPT_DELAY_MS > 0 and since_release >= 0 and since_release < screen.PROMPT_DELAY_MS:
		screen.pick_panel.visible = false
		if screen.prompt_timer != null and screen.prompt_timer.is_stopped():
			screen.prompt_timer.start(float(screen.PROMPT_DELAY_MS - since_release) / 1000.0)
		return
	# 反制目标列表用更高的 VBox；其他挑选恢复默认单行高度。
	screen.pick_box.custom_minimum_size = Vector2(0, 150)
	screen._pick_base_h = 150.0
	# ---------- [回响] 多费用重复结算浮层（UNL 第 12 批） ----------
	var erq: Dictionary = screen.sim.pending_echo_repeat
	if not erq.is_empty() and screen.sim.pending_target.is_empty() and screen._pending_mine(erq):
		screen.pick_is_extra_cost = false
		screen.pick_is_echo_repeat = true
		screen.pick_side = int(erq.get("side", 0))
		screen.pick_title.text = String(erq.get("title", "完美谢幕"))
		screen.pick_hint.text = String(erq.get("hint", ""))
		for ch_er in screen.pick_box.get_children():
			screen.pick_box.remove_child(ch_er)
			ch_er.queue_free()
		var er_opts: Array = erq.get("options", [])
		var er_idxs: Array = erq.get("indices", [])
		var er_costs: Array = screen.sim.echo_repeat.get("costs", [])
		for ei in range(er_opts.size()):
			# 每种「支付 X 再重复」的选项按该笔费用的实际领域挂图标。
			var er_dom = ""
			if ei < er_idxs.size():
				var er_ci = int(er_idxs[ei])
				if er_ci >= 0 and er_ci < er_costs.size():
					er_dom = screen._spec_power_domain(er_costs[er_ci] as Dictionary,
						String(erq.get("cid", "")))
			screen.pick_box.add_child(screen._make_text_pick_button(String(er_opts[ei]), ei,
				false, er_dom))
		screen.pick_panel.visible = true
		screen._fit_pick_panel(310.0)
		return
	screen.pick_is_echo_repeat = false
	# ---------- UNL 第 14 批：废牌堆重播 / 重复执行 确认浮层 ----------
	# 涌泉之恨：摧毁 ≤3[S] 的单位后「支付[A] 从废牌堆打出此牌」
	# 不死军团：[鼓舞] 条件下「支付[3]和[C] 把自己从废牌堆打出」
	var tr14: Dictionary = screen.sim.pending_trash_replay
	if not tr14.is_empty() and screen.sim.pending_target.is_empty() and screen._pending_mine(tr14):
		screen.pick_is_extra_cost = false
		screen.pick_is_echo_repeat = false
		screen.pick_is_trash_replay = true
		screen.pick_is_repeat_exec = false
		screen.pick_side = int(tr14.get("side", 0))
		screen.pick_title.text = String(tr14.get("title", "从废牌堆打出"))
		var tr_cost: String = String(screen.sim.extra_cost_desc(tr14.get("cost", {})))
		screen.pick_hint.text = "%s\n\n费用：%s" % [
			String(tr14.get("hint", "")), tr_cost]
		for ch14 in screen.pick_box.get_children():
			screen.pick_box.remove_child(ch14)
			ch14.queue_free()
		var tr_opts: Array = tr14.get("options", [])
		if tr_opts.is_empty():
			tr_opts = [String(tr14.get("cid", ""))]
		var tr_dom: Variant = screen._spec_power_domain(tr14.get("cost", {}) as Dictionary,
			String(tr14.get("cid", "")))
		for ti in range(tr_opts.size()):
			var tr_c = String(tr_opts[ti])
			if screen.sim.cards.has(tr_c):
				# 重播的是具体一张牌：给卡面（纯文字分不清同名/异画牌）。
				screen.pick_box.add_child(screen._make_card_pick_button(tr_c, ti,
					"支付 %s" % tr_cost,
					"从废牌堆打出「%s」" % screen.sim.card_name(tr_c)))
			else:
				screen.pick_box.add_child(screen._make_text_pick_button(
					"支付 %s\n从废牌堆打出「%s」" % [tr_cost, screen.sim.card_name(tr_c)],
					ti, false, tr_dom))
		screen.pick_box.add_child(screen._make_text_pick_button("放弃，不从废牌堆打出", tr_opts.size()))
		screen.pick_panel.visible = true
		screen._fit_pick_panel(330.0)
		return
	screen.pick_is_trash_replay = false
	# 曼舞手雷：被伤害单位的控制者「支付[A] 再次打出此法术」
	var re14: Dictionary = screen.sim.pending_repeat_exec
	if not re14.is_empty() and screen.sim.pending_target.is_empty() and screen._pending_mine(re14):
		screen.pick_is_extra_cost = false
		screen.pick_is_echo_repeat = false
		screen.pick_is_trash_replay = false
		screen.pick_is_repeat_exec = true
		screen.pick_side = int(re14.get("side", 0))
		screen.pick_title.text = String(re14.get("title", "再次打出此法术"))
		var re_cost: String = String(screen.sim.extra_cost_desc(re14.get("cost", {})))
		screen.pick_hint.text = "%s\n\n费用：%s　本次伤害：%d" % [
			String(re14.get("hint", "")), re_cost, int(re14.get("n", 0))]
		for ch14b in screen.pick_box.get_children():
			screen.pick_box.remove_child(ch14b)
			ch14b.queue_free()
		var re_dom: Variant = screen._spec_power_domain(re14.get("cost", {}) as Dictionary,
			String(re14.get("cid", "")))
		screen.pick_box.add_child(screen._make_text_pick_button(
			"支付 %s\n再次打出此法术" % re_cost, 0, false, re_dom))
		screen.pick_box.add_child(screen._make_text_pick_button("放弃，不再打出", 1))
		screen.pick_panel.visible = true
		screen._fit_pick_panel(330.0)
		return
	screen.pick_is_repeat_exec = false
	# ---------- 额外费用确认（UNL 第 10 批） ----------
	# 「你可以选择支付 X，作为打出此牌的额外费用」：由玩家决定，不自动代付。
	var ec: Dictionary = screen.sim.pending_extra_cost
	if not ec.is_empty() and screen._pending_mine(ec):
		screen.pick_is_extra_cost = true
		screen.pick_side = int(ec.get("side", 0))
		screen.pick_title.text = "%s · 额外费用" % String(ec.get("title", "打出此牌"))
		screen.pick_hint.text = "官方原文：你可以选择支付 %s，作为打出此牌的额外费用。支付后获得加强效果；不支付则按基础效果结算。" \
			% screen.sim.extra_cost_desc(ec.get("spec", {}))
		for ch0 in screen.pick_box.get_children():
			screen.pick_box.remove_child(ch0)
			ch0.queue_free()
		var ec_opts: Array = ec.get("options", [])
		# 额外费用里有符能时，支付选项挂对应符能图标（[C] → 来源牌领域）。
		var ec_dom: Variant = screen._spec_power_domain(ec.get("spec", {}) as Dictionary,
			String(ec.get("cid", "")))
		for ei in range(ec_opts.size()):
			var ec_txt = String(ec_opts[ei])
			var ec_show = ec_dom if ec_txt.begins_with("支付") else ""
			screen.pick_box.add_child(screen._make_text_pick_button(ec_txt, ei, false, ec_show))
		screen.pick_panel.visible = true
		screen._fit_pick_panel(292.0)
		return
	screen.pick_is_extra_cost = false
	screen.pick_is_echo_repeat = false
	var pt: Dictionary = screen.sim.pending_target
	if pt.is_empty() or not pt.has("options") or not screen._pending_mine(pt):
		screen.pick_panel.visible = false
		return
	# 单位候选（比港追捕者第二发 / 装配宿主等）：直接点场上金边单位结算，
	# 不再弹一个挡住棋盘的选项浮层 —— 否则就是「先点一次人，又弹框再点一次」。
	# 想少选/跳过剩余时点右栏「取消待决」。
	if screen._options_unit_uids(pt):
		screen.pick_panel.visible = false
		if String(pt.get("kind", "")) == "flexible_target":
			screen.hint("[灵便]：点场上金色描边的己方单位直接贴附；点「不贴附」则结算后留在装备区")
		elif String(pt.get("kind", "")) == "equip":
			if bool(pt.get("from_flexible", false)):
				screen.hint("[灵便]：点场上金色描边的己方单位 → 直接贴附（无需支付 [装配] 费用）；点「留在装备区」不贴附")
			else:
				screen.hint("[装配]：点场上金色描边的己方单位作为宿主（支付装配费用）；点「取消装配」放弃")
		else:
			screen.hint("选择目标：点场上金色描边的单位（点「取消待决」跳过剩余）")
		return
	screen.pick_side = int(pt.get("side", 0))
	var kind = String(pt.get("kind", ""))
	# [亮出] 候选多时的网格高度（面板高度按它算；其它挑选保持单行）。
	var showoff_box_h = 0.0
	# 「对手展示手牌后指定一张」的网格高度（整手摊开，单位牌灰显）。
	var hand_grid_h = 0.0
	var opts: Array = pt.get("options", [])
	var src_name: String = screen.sim.card_name(str(pt.get("cid", "")))
	# 反制（蔑视等）：弹窗选择模式下用统一浮层列出链上法术；
	# 指向选择模式仍保留链窗点卡（点金色描边的链项）。
	if kind == "counter_target":
		if not screen.AppState.target_picker:
			screen.pick_panel.visible = false
			return
		screen.pick_title.text = "%s · 选择要反制的法术" % src_name
		screen.pick_hint.text = "链上可反制的法术（包括你自己的）。选择后「%s」会加入结算链并无效化该法术。" % src_name
		for ch_ct in screen.pick_box.get_children():
			screen.pick_box.remove_child(ch_ct)
			ch_ct.queue_free()
		var ct_cids: Array = pt.get("option_cids", [])
		var ct_caps: Array = pt.get("option_captions", [])
		if not ct_cids.is_empty():
			# 链上法术用卡面按钮：标题已写「选择要反制的法术」，卡图是最直观的区分。
			for ci_ct in range(opts.size()):
				var ct_cid = String(ct_cids[ci_ct]) if ci_ct < ct_cids.size() else ""
				var ct_cap = String(ct_caps[ci_ct]) if ci_ct < ct_caps.size() else ""
				if ct_cid != "" and screen.sim.cards.has(ct_cid):
					screen.pick_box.add_child(screen._make_card_pick_button(ct_cid, ci_ct,
						ct_cap, String(opts[ci_ct])))
				else:
					screen.pick_box.add_child(screen._make_text_pick_button(
						String(opts[ci_ct]), ci_ct))
			screen._pick_base_h = 156.0
			screen.pick_box.custom_minimum_size = Vector2(0, screen._pick_base_h)
			screen._fit_pick_panel(screen._pick_base_h + 138.0)
		else:
			var ct_v = VBoxContainer.new()
			ct_v.add_theme_constant_override("separation", 6)
			ct_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			screen.pick_box.add_child(ct_v)
			for ci_ct in range(opts.size()):
				var ctb: Variant = screen._make_text_pick_button(String(opts[ci_ct]), ci_ct)
				ctb.custom_minimum_size = Vector2(600, 56)
				ctb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				ct_v.add_child(ctb)
			screen._pick_base_h = maxf(92.0, float(opts.size()) * 62.0)
			screen.pick_box.custom_minimum_size = Vector2(0, screen._pick_base_h)
			var ct_h = 230.0 + float(opts.size()) * 62.0
			screen._fit_pick_panel(ct_h)
		screen.pick_panel.visible = true
		return
	match kind:
		"trash_to_hand":
			screen.pick_title.text = "%s · 从废牌堆取回一张" % src_name
			screen.pick_hint.text = "官方原文：让一名单位从你的废牌堆返回手牌。选择 1 张加入手牌。"
		"trash_recycle_buff":
			screen.pick_title.text = "%s · 从废牌堆回收一张" % src_name
			screen.pick_hint.text = "官方原文：从你的废牌堆回收一张卡牌，给予我在本回合内 [S]+1。回收 = 放回主牌堆底部。"
		"enemy_hand_pick":
			screen.pick_title.text = "%s · 指定对手弃置一张" % src_name
			screen.pick_hint.text = "官方原文：让一名对手展示手牌，然后从中选择一张，让对手将其弃置。"
		"enemy_hand_recycle":
			# 暗中破坏 / 力量箴言：对手先展示手牌，再由施法者指定一张回收。
			screen.pick_title.text = "%s · 指定对手回收一张" % src_name
			if bool(pt.get("no_pick", false)):
				# 维护者 2026-12-01：一张都丢不了时也要看牌——手牌照常摊开，
				# 不符合条件的牌暗置灰显，点「知道了」收尾，不是"什么都没发生"。
				screen.pick_title.text = "%s · 对手展示手牌" % src_name
				screen.pick_hint.text = "官方原文：指定一名对手，让其展示手牌，并从中选择一张非单位卡牌，让对手将其回收。\n对手手牌已全部摊开；其中没有可指定的非单位牌，全部暗置。看完点「知道了」继续。"
			elif String(pt.get("filter", "")) == "non_unit":
				screen.pick_hint.text = "官方原文：指定一名对手，让其展示手牌，并从中选择一张非单位卡牌，让对手将其回收。\n对手手牌已全部摊开，点选你要指定的非单位牌；灰色的单位牌不能选择。"
			else:
				screen.pick_hint.text = "对手展示手牌，由你指定其中一张回收（放回其主牌堆顶）。\n对手手牌已全部摊开，点选你要指定的牌；灰色的牌不符合此卡条件，无法指定。"
		"discard_damage":
			screen.pick_title.text = "%s · 弃一张手牌" % src_name
			screen.pick_hint.text = "官方原文：弃置一张手牌。对战场上的一名单位造成等同于所弃置卡牌法力费用的伤害。选择要弃置的牌。"
		"peek_pick":
			var pk_seen_n = (pt.get("seen", opts) as Array).size()
			screen.pick_title.text = "%s · 查看牌库顶 %d 张" % [src_name, pk_seen_n]
			var pk_filter = "任意牌"
			if bool(pt.get("only_gear", false)):
				pk_filter = "装备牌"
			elif bool(pt.get("only_unit", false)):
				pk_filter = "单位牌"
			elif int(pt.get("min_spell_e", 0)) > 0:
				pk_filter = "法力 ≥%d 的法术" % int(pt.get("min_spell_e", 0))
			screen.pick_hint.text = "查看主牌堆顶 %d 张：只能选择 %s 加入手牌，其余回收（放回牌库底）。不符合条件的牌暗置；即使一张都不符合，也点「全部回收」继续。" % [
				pk_seen_n, pk_filter]
		"trash_play_power":
			screen.pick_title.text = "%s · 从废牌堆打出一名单位" % src_name
			screen.pick_hint.text = "官方原文：从你的废牌堆中打出一名单位，无视其法力费用（仍需支付所有符能费用）。符能在结算时回收对应颜色的符文。"
		"exile_play_unit":
			screen.pick_title.text = "%s · 从放逐区打出一名单位" % src_name
			screen.pick_hint.text = "官方原文：[T]：打出一名以此方式放逐的单位。（必须支付卡牌费用。）被放逐的单位真正离开废牌堆，打出后从放逐区移除。"
		"destroy_gear_draw2":
			screen.pick_title.text = "%s · 摧毁一件装备" % src_name
			screen.pick_hint.text = "选择一件装备摧毁，其控制者随后抽 2 张。"
		"gear_strip":
			screen.pick_title.text = "%s · 选择一件敌方装备" % src_name
			screen.pick_hint.text = "官方原文：选择一件敌方装备。如果该装备 [已强化]，则解除其强化；否则将其摧毁。"
		"return_gear_hand":
			screen.pick_title.text = "%s · 召回一件装备" % src_name
			screen.pick_hint.text = "选择一件装备，使其返回其所属手牌。"
		"attach_or_detach_draw":
			screen.pick_title.text = "%s · 贴附 / 卸除装备" % src_name
			screen.pick_hint.text = "选择你的一件装备：若已装配则卸除，若未装配则装配到你最强的单位；随后抽 1 张。"
		"equip":
			screen.pick_title.text = "%s · [装配] 选择宿主" % src_name
			screen.pick_hint.text = "官方原文：[装配]（支付对应费用：将此牌贴附到你控制的一名单位上。）选择一名己方单位作为宿主。"
		"cleanup_destroy_own":
			screen.pick_title.text = "%s · 选择要摧毁的自己单位" % src_name
			screen.pick_hint.text = "官方原文：每名玩家选择并摧毁一名自己的单位。这是你的选择。"
		"rad_extra_unit_cost":
			var re_verb = "休眠" if String(pt.get("mode", "")) == "exhaust_ally" else "返回手牌"
			screen.pick_title.text = "%s · 选择一名友方单位%s" % [src_name, re_verb]
			screen.pick_hint.text = "官方原文：让一名友方单位%s，作为打出此牌的额外费用。" % re_verb
		# ---------- RAD（辉耀群星）----------
		"deploy_bf":
			screen.pick_title.text = "%s · [部署] 选择战场" % src_name
			screen.pick_hint.text = "官方原文：[部署]（仅能将此牌打出到战场上。当对手据守此处时，摧毁此牌。）选择一处战场放下此装备。"
		"ambush_bf":
			screen.pick_title.text = "%s · [伏击] 选择战场" % src_name
			screen.pick_hint.text = String(pt.get("description",
				"选择一处有己方单位的战场，把该单位作为 [反应] 牌打出。"))
		"retreat_bf":
			screen.pick_title.text = "%s · 选择战场（该处友方移回基地）" % src_name
			screen.pick_hint.text = "官方原文：将一处战场上任意数量的友方单位移动到其所属的基地。选择一处有友方单位的战场。"
		"deploy_bomb":
			screen.pick_title.text = "%s · 部署「炸弹」指示物" % src_name
			screen.pick_hint.text = "官方原文：将一个「炸弹」装备指示物打出到一处战场。选择一处战场。"
		"bomb_count":
			screen.pick_title.text = "%s · 选择战场回收「炸弹」" % src_name
			screen.pick_hint.text = "官方原文：摧毁任意数量友方「炸弹」；回合结束时同数量「炸弹」部署到单一战场。选择战场。"
		"enemy_bf":
			screen.pick_title.text = "%s · 选择敌方占领的战场" % src_name
			screen.pick_hint.text = "官方原文：选择一处敌方占领的战场，在该处打出三名 1[S]「随从」指示物。"
		"showoff":
			screen.pick_title.text = "%s · [亮出]（可不亮出）" % src_name
			var so_note = ""
			match String(pt.get("cid", "")):
				"rad-060-167":
					so_note = "\n[洞察] 张数 = 所亮出卡牌的符能费用（例：时间扭曲符能 4 → 洞察 4）。"
				"rad-032-167":
					so_note = "\n亮出成功 → 让最多两枚符文变为活跃；不亮出仍会给予一名单位 [S]+2。"
				"rad-082-167":
					so_note = "\n亮出成功 → 对一名单位造成等同于所亮出单位战力的伤害；不亮出则无伤害。"
				"rad-127-167":
					so_note = "\n只能亮出法力费用 ≥7 的卡牌；亮出成功 → 随从改为四名（否则两名）。"
			screen.pick_hint.text = "官方原文：从手牌展示一张符合条件的卡牌，或挑选场上另一个符合条件的友方对象（装备也算）。\n[亮出]是「你可以」，也可选择不亮出。%s" % so_note
		"rad_pick":
			screen.pick_title.text = "%s · %s" % [src_name, String(pt.get("title", "选择"))]
			screen.pick_hint.text = String(pt.get("hint", "官方原文：选择其一结算。也可点「放弃选择」跳过。"))
		"replacement_chain":
			# FAQ 29 / 规则 372：多个替换效果同时适用 → 受影响单位的控制者选顺序。
			screen.pick_title.text = "%s · 选择替换效果" % src_name
			screen.pick_hint.text = String(pt.get("description",
				"同一个摧毁事件上有多个替换效果同时适用。选一个替换效果；选「不替换」则该单位被摧毁。"))
		# ---------- UNL 第 15 批：喷射球果三段链（可选移动 → 选单位 → 选落点 → 可选眩晕）----------
		"fruit_move_choice", "fruit_pick_unit", "fruit_pick_dest", "fruit_stun_choice":
			screen.pick_title.text = String(pt.get("title", "喷射球果"))
			screen.pick_hint.text = String(pt.get("hint", ""))
		# ---------- UNL 第 16 批：守门者马杜里 [T] 选落点 ----------
		"gatekeeper_bf":
			screen.pick_title.text = String(pt.get("title", "守门者马杜里 · 选择移动落点"))
			screen.pick_hint.text = String(pt.get("hint", ""))
		# ---------- UNL 第 17 批：峡谷先锋 [绝念] 选手牌单位 ----------
		"dk_hand_unit":
			screen.pick_title.text = String(pt.get("title", "峡谷先锋 [绝念]"))
			screen.pick_hint.text = String(pt.get("hint", ""))
		"spell_mode":
			screen.pick_title.text = "%s · %s" % [src_name, String(pt.get("title", "选择一个效果"))]
			screen.pick_hint.text = "官方原文：选择一个效果结算。"
		"to_deck_choice":
			screen.pick_title.text = "%s · %s" % [src_name, String(pt.get("title", "置于牌库顶或底"))]
			screen.pick_hint.text = "官方原文：该单位的拥有者将其放到其主牌堆的顶部或底部。"
		# ---------- 完整选择性：四处「可以」+ 妮蔻传奇候选 ----------
		"declare_tag":
			screen.pick_title.text = "%s · 宣告一种属性标签" % src_name
			screen.pick_hint.text = "官方原文：打出此牌时，宣告一种属性标签。（「德玛西亚」「魄罗」「鸟类」等均为属性标签。）"
		"debuff_tag":
			screen.pick_title.text = "%s · 选择具有该标签的单位" % src_name
			screen.pick_hint.text = "官方原文：[T]：让一名具有该属性标签的单位在本回合内 [S]-2。此处只列出符合条件的单位。"
		"ambush_pull":
			screen.pick_title.text = "%s · 从正面朝下打出" % src_name
			screen.pick_hint.text = "官方原文：当你在你的回合中将我从正面朝下的状态打出时，你可以选择移动任意一名位于不同位置的敌方单位到我所在的战场。"
		"pick_unit_move":
			screen.pick_title.text = "%s · 指定对手须移动的单位" % src_name
			screen.pick_hint.text = "官方原文：选一名对手，该对手须将其控制的一名单位移动到我所在战场。选择其中一名单位（2 人局对手唯一，故由你指定其单位）。"
		"pick_free_unit":
			screen.pick_title.text = "%s · 免费打出一名单位" % src_name
			screen.pick_hint.text = "官方原文：你可以免费打出一名战力低于刚才弹回单位的单位（无视费用）。选择一张，或点「放弃选择」跳过。"
		"pick_gear_destroy":
			screen.pick_title.text = "%s · 摧毁一件友方装备" % src_name
			screen.pick_hint.text = "官方原文：防守时你可以摧毁一件友方装备，令本回合 [S]+N。选择要摧毁的装备，或点「放弃选择」保留装备。"
		"destroy_friendly":
			screen.pick_title.text = "%s · 摧毁一个友方单位或装备" % src_name
			screen.pick_hint.text = "选择一个友方单位或装备将其摧毁；单位与装备候选都显示卡面。"
		"pick_revealed_play":
			screen.pick_title.text = "%s · [绝念] 是否免费打出" % src_name
			screen.pick_hint.text = "官方原文：放逐己方牌库顶一张，可以无视其法力费用打出。该牌已放逐，请选择是否打出。"
		"charm_dest":
			screen.pick_title.text = "%s · 选择移动落点" % src_name
			screen.pick_hint.text = "选择要把该敌方单位移动到的位置：基地或另一处战场。"
		"move_mutual_dest":
			screen.pick_title.text = "%s · 选择移动落点" % src_name
			screen.pick_hint.text = "选择要把该敌方单位移动到的位置：基地或另一处战场；之后在该位置选另一名敌方单位互伤。"
		"flow_pick":
			# 声明式效果流程的通用选项浮层（EffectFlow）
			screen.pick_title.text = String(pt.get("title", "选择一个选项"))
			screen.pick_hint.text = String(pt.get("description", ""))
		"permutation":
			# 官方交互：同方多个触发同时结算 → 人类决定结算顺序
			screen.pick_title.text = String(pt.get("title", "选择技能执行顺序"))
			screen.pick_hint.text = String(pt.get("description", "从上到下依次执行。"))
		"counter_target":
			# 反制牌：链上任意法术（含自己的）都可以指定
			screen.pick_title.text = String(pt.get("title", "选择要反制的法术"))
			screen.pick_hint.text = String(pt.get("description",
				"法术链上的任意法术都可以被反制（包括你自己的）。"))
		"peek2":
			# 虚空遁地兽：展示牌库顶 2 张，选一张放逐并打出（或全部回收）
			var p2_n = 0
			for p2_a in (pt.get("option_actions", []) as Array):
				if String((p2_a as Dictionary).get("type", "")) == "peek2_play":
					p2_n += 1
			screen.pick_title.text = String(pt.get("title",
				"虚空遁地兽：展示顶 %d 张" % p2_n))
			screen.pick_hint.text = "选择一张放逐并打出（需支付其费用）；费用不足的牌会灰显、无法选择。选择「不打出」则展示的牌全部回收到牌库底，传奇保持活跃。"
		"choice":
			# 通用「选择一项」浮层（卡莎 / 奇亚娜 / 厄运小姐 / 自适应机器人 / 玛尔扎哈）
			screen.pick_title.text = String(pt.get("title", "选择一个选项"))
			screen.pick_hint.text = String(pt.get("description", "选择一个选项；「不执行 / 不打出 / 不唤醒」会跳过。"))
		"swap_confirm":
			# 控潮者：先问「是否使用技能」，确认后才进入选目标。
			# 旧实现落到默认分支，用两张空白手牌按钮显示「使用技能 / 不触发」，
			# 标题还是「选择一张牌」——维护者反馈「技能逻辑看不懂，很怪」。
			screen.pick_title.text = String(pt.get("title", "控潮者：是否使用换位技能？"))
			screen.pick_hint.text = "官方原文：当你打出我时，你可以选择受你控制的一名单位，然后把我移动到其所在位置，再将其移动到我原来的位置。\n\n选择「使用技能」后，点选一名位于其他位置的友方单位。"
		"steal_pay":
			# 灵魂折镜：支付 [A] 的确认页（不能「付得起就自动付」）。
			screen.pick_title.text = String(pt.get("title", "灵魂折镜：是否支付符能？"))
			screen.pick_hint.text = String(pt.get("description", ""))
		"chain_pick":
			# 多步挑选链：标题带步数进度，提示逐步给出官方要求
			var cp_info: Dictionary = screen.sim.chain_step_info()
			screen.pick_title.text = "%s · 第 %d/%d 步 · %s" % [src_name,
				int(cp_info.get("index", 0)) + 1, int(cp_info.get("total", 1)),
				String(pt.get("title", "选择目标"))]
			screen.pick_hint.text = String(pt.get("hint", ""))
		_:
			screen.pick_title.text = "选择一张牌"
			screen.pick_hint.text = "选择要结算的目标卡牌。"
	for ch in screen.pick_box.get_children():
		screen.pick_box.remove_child(ch)
		ch.queue_free()
	screen.pick_box.custom_minimum_size = Vector2(0, 150)
	screen._pick_base_h = 150.0
	# RAD 的 options 不是卡牌 id：战场选择型是 int 下标，[亮出]是候选字典。
	# 这里按类型分派，绝不能无条件 str(opts[i])（对 int/Dictionary 会崩）。
	match kind:
		"steal_pay":
			# 文案选项；支付/不支付都是显式按钮。
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i,
					false, screen._spec_power_domain({"power": 1, "domain": "any"},
						String(pt.get("spell_cid", ""))) if i == 0 else ""))
		"deploy_bf", "deploy_bomb", "bomb_count", "enemy_bf", "retreat_bf", "ambush_bf":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_bf_pick_button(int(opts[i]), i))
		"showoff":
			# [亮出] 的候选可能是一次 8–12 张手牌：单行会超出 680 宽面板，卡面被裁。
			# 改成 4 列网格；候选多时缩小卡面，保证每张卡面完整可见。
			var so_total = opts.size() + 1   # + 「不亮出」
			var so_cols = 4
			var so_rows = int(ceil(float(so_total) / float(so_cols)))
			var so_cw = 128.0
			var so_ch = 176.0
			if so_total > 8:
				so_cw = 92.0
				so_ch = 126.0
			var so_grid = GridContainer.new()
			so_grid.columns = so_cols
			so_grid.add_theme_constant_override("h_separation", 8)
			so_grid.add_theme_constant_override("v_separation", 8)
			for i in range(opts.size()):
				var sod: Dictionary = opts[i] as Dictionary
				var so_btn: Button = screen._make_showoff_button(opts[i], i)
				# 卡面按钮（手牌 / 场上单位 / 场上装备）跟着网格缩放；文字按钮保持 150×92。
				if so_btn.get_child_count() > 0:
					so_btn.custom_minimum_size = Vector2(so_cw, so_ch)
				so_grid.add_child(so_btn)
			# [亮出] 是「你可以」：显式给一个跳过入口（哨兵下标 = 候选数）。
			# 跳过 ≠ 放弃效果：战前仪式即使不亮出也仍然 +2。
			so_grid.add_child(screen._make_text_pick_button("不亮出\n（跳过）", opts.size()))
			showoff_box_h = float(so_rows) * so_ch \
				+ float(maxi(0, so_rows - 1)) * 8.0
			screen.pick_box.custom_minimum_size = Vector2(0, showoff_box_h)
			screen._pick_base_h = showoff_box_h
			screen.pick_box.add_child(so_grid)
		"rad_pick":
			var rpk = String(pt.get("pick_kind", ""))
			var rmo: Dictionary = pt.get("op", {})
			var rmm: Array = rmo.get("modes", [])
			# 「查看牌库顶 N 张」：把看到的牌全部亮出，不符合条件的灰显，
			# 让玩家先看完整的一手再挑（崔法利队长等）。
			var rseen: Array = rmo.get("seen", []) if rpk == "card" else []
			var rwhy = "不符合此卡的条件，无法选择"
			match String(rmo.get("_rule", "")):
				"rad_peek4_unit_gear":
					rwhy = "需为单位或装备，且法力费用 ≤3、符能费用 ≤1，无法选择"
				"rad_peek5_gear":
					rwhy = "不是装备牌，无法选择"
			for sv in rseen:
				var sc = String(sv)
				var si = opts.find(sc)
				if si >= 0:
					screen.pick_box.add_child(screen._make_hand_card(sc, si, false,
						Callable(screen, "_on_pick_card").bind(si)))
				else:
					var db: Variant = screen._make_hand_card(sc, -1, false)
					db.disabled = true
					db.modulate = Color(0.58, 0.58, 0.62, 0.9)
					db.tooltip_text = rwhy
					screen.pick_box.add_child(db)
			for i in range(opts.size()):
				match rpk:
					"unit":
						if int(opts[i]) < 0:
							# 「最多 N 名单位」的「停止」哨兵：不再造成剩余伤害
							screen.pick_box.add_child(screen._make_text_pick_button("■ 停止造成伤害", i))
						else:
							screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
					"gear":
						screen.pick_box.add_child(screen._make_gear_pick_button(int(opts[i]), i))
					"card":
						if rseen.is_empty():
							screen.pick_box.add_child(screen._make_hand_card(str(opts[i]), i, false,
								Callable(screen, "_on_pick_card").bind(i)))
					"bf":
						screen.pick_box.add_child(screen._make_bf_pick_button(int(opts[i]), i))
					"mode", "mode2":
						var mmi = int(opts[i])
						var mtxt = "效果 %d" % (mmi + 1)
						if mmi >= 0 and mmi < rmm.size():
							mtxt = String((rmm[mmi] as Dictionary).get("text", mtxt))
						screen.pick_box.add_child(screen._make_text_pick_button(mtxt, i))
					_:
						screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
		"spell_mode":
			for i in range(opts.size()):
				var sm_txt = str(opts[i])
				var sm_dom: Variant = screen._option_power_domain(pt, sm_txt, i)
				screen.pick_box.add_child(screen._make_text_pick_button(sm_txt, i, false, sm_dom))
		"to_deck_choice":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
		"declare_tag":
			# 16 个候选：HBox 一行放不下，改 4×4 网格
			var dt_grid = GridContainer.new()
			dt_grid.columns = 4
			dt_grid.add_theme_constant_override("h_separation", 6)
			dt_grid.add_theme_constant_override("v_separation", 6)
			for i in range(opts.size()):
				dt_grid.add_child(screen._make_text_pick_button(screen.sim.tag_display(str(opts[i])), i))
			screen.pick_box.add_child(dt_grid)
		"debuff_tag":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
		"ambush_pull":
			for i in range(opts.size()):
				if int(opts[i]) < 0:
					screen.pick_box.add_child(screen._make_text_pick_button("不移动敌方单位", i))
				else:
					screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
		"pick_unit_move":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
		"equip":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
		"cleanup_destroy_own":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
		"rad_extra_unit_cost":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
		"pick_gear_destroy":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_gear_pick_button(int(opts[i]), i))
		"destroy_friendly":
			# 爆破增幅器：候选混着单位与装备 uid，按实际类型画对应卡面。
			for i in range(opts.size()):
				var df_uid = int(opts[i])
				if not screen.sim.unit_by_id(df_uid).is_empty():
					screen.pick_box.add_child(screen._make_unit_pick_button(df_uid, i))
				elif not screen.sim.gear_by_uid(df_uid).is_empty():
					screen.pick_box.add_child(screen._make_gear_pick_button(df_uid, i,
						"摧毁这件装备"))
				else:
					screen.pick_box.add_child(screen._make_text_pick_button(
						"目标 #%d（已离场）" % df_uid, i))
		"gear_strip":
			var gsuids: Array = pt.get("option_uids", [])
			for i in range(opts.size()):
				var gt_cap = "选择这件装备"
				var gs_uid = int(gsuids[i]) if i < gsuids.size() else -1
				if gs_uid >= 0:
					var gtg: Dictionary = screen.sim._gear_by_uid(gs_uid)
					if not gtg.is_empty() and int(gtg.get("empowered", 0)) > 0:
						gt_cap = "[已强化] → 解除"
					else:
						gt_cap = "未强化 → 摧毁"
				if gs_uid >= 0:
					screen.pick_box.add_child(screen._make_gear_pick_button(gs_uid, i, gt_cap))
				else:
					screen.pick_box.add_child(screen._make_text_pick_button(
						"%s\n%s" % [screen.sim.card_name(str(opts[i])), gt_cap], i))
		# 以「装备 cid 列表 + option_uids」给出的选择（杰斯 / 摧毁抽 2 / 返回手牌）：
		# 以前落到兜底分支，金币的 coin_token 会原样显示成文字，连卡图都没有。
		"jes_free_gear", "destroy_gear_draw2", "return_gear_hand":
			var geuids: Array = pt.get("option_uids", [])
			var gecap = "摧毁这件装备"
			if kind == "destroy_gear_draw2":
				gecap = "摧毁 → 其控制者抽 2"
			elif kind == "return_gear_hand":
				gecap = "返回其手牌"
			for i in range(opts.size()):
				var ge_uid = int(geuids[i]) if i < geuids.size() else -1
				if ge_uid >= 0:
					screen.pick_box.add_child(screen._make_gear_pick_button(ge_uid, i, gecap))
				else:
					screen.pick_box.add_child(screen._make_text_pick_button(
						"%s\n%s" % [screen.sim.card_name(str(opts[i])), gecap], i))
		# UNL 第 15 批：喷射球果。选单位那一步 options 是 uid（走 _options_unit_uids
# 直接点场上金边单位）；其余步骤是文案/落点标签，用文字按钮。
		"fruit_pick_unit":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_unit_pick_button(int(opts[i]), i))
		"fruit_move_choice", "fruit_pick_dest", "fruit_stun_choice":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
		# UNL 第 16 批：守门者马杜里 —— 用 labels（战场名+敌方总和）渲染文字按钮
		"gatekeeper_bf":
			var gk_labs: Array = pt.get("labels", [])
			for i in range(opts.size()):
				var gk_txt = str(opts[i])
				if i < gk_labs.size():
					gk_txt = str(gk_labs[i])
				screen.pick_box.add_child(screen._make_text_pick_button(gk_txt, i))
		# UNL 第 17 批：峡谷先锋 [绝念] —— 从手牌选单位，用卡牌按钮渲染
		"dk_hand_unit":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_hand_card(str(opts[i]), i, false,
					Callable(screen, "_on_pick_card").bind(i)))
		"pick_revealed_play":
			for i in range(opts.size()):
				var rp_cid = str(opts[0]) if i == 0 else ""
				if rp_cid != "" and screen.sim.cards.has(rp_cid):
					screen.pick_box.add_child(screen._make_card_pick_button(rp_cid, i,
						"无视费用打出", screen.sim.card_name(rp_cid)))
				else:
					screen.pick_box.add_child(screen._make_text_pick_button("仅放逐，不打出", i))
		"prechain_shield":
			screen.pick_title.text = String(pt.get("title", "是否支付 [法盾]？"))
			screen.pick_hint.text = "回收对应数量的任意符文（已横置也可）支付 [法盾] 后，该技能放入结算链；不支付则技能取消、不上链。"
			for i in range(opts.size()):
				var sh_txt = str(opts[i])
				var sh_dom: Variant = screen._option_power_domain(pt, sh_txt, i)
				screen.pick_box.add_child(screen._make_text_pick_button(sh_txt, i, false, sh_dom))
		"flow_pick":
			# 声明式流程的通用浮层：按 pick_kind 选渲染方式，
			# 单位/装备给真实卡面按钮，标签用 4 列网格，其余文字按钮。
			var fp_acts: Array = pt.get("option_actions", [])
			var fp_kind = String(pt.get("pick_kind", "text"))
			if fp_kind == "unit" or fp_kind == "gear":
				for i in range(opts.size()):
					var fp_a: Dictionary = fp_acts[i] if i < fp_acts.size() else {}
					var fp_t = String(fp_a.get("type", ""))
					if fp_t == "flow_pick_unit":
						screen.pick_box.add_child(screen._make_unit_pick_button(
							int(fp_a.get("uid", -1)), i))
					elif fp_t == "flow_pick_gear":
						screen.pick_box.add_child(screen._make_gear_pick_button(
							int(fp_a.get("uid", -1)), i))
					else:
						screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
			elif fp_kind == "tag":
				var fp_grid = GridContainer.new()
				fp_grid.columns = 4
				fp_grid.add_theme_constant_override("h_separation", 6)
				fp_grid.add_theme_constant_override("v_separation", 6)
				for i in range(opts.size()):
					fp_grid.add_child(screen._make_text_pick_button(str(opts[i]), i))
				screen.pick_box.add_child(fp_grid)
			else:
				for i in range(opts.size()):
					screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
		"permutation":
			# 多个触发的结算顺序：每个按钮 = 下一个结算的触发。带卡面时用卡图 +
			# 「先结算」角标，纯文字名在触发多时容易看混。
			var pm_cids: Array = pt.get("option_cids", [])
			for i in range(opts.size()):
				var pm_cid = String(pm_cids[i]) if i < pm_cids.size() else ""
				if pm_cid != "" and screen.sim.cards.has(pm_cid):
					screen.pick_box.add_child(screen._make_card_pick_button(pm_cid, i,
						"先结算", str(opts[i])))
				else:
					screen.pick_box.add_child(screen._make_text_pick_button(
						"先结算：%s" % str(opts[i]), i))
		"counter_target":
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
		"peek_pick":
			# 看顶 N 张选 1 张：整批牌都摊开，不符合条件的暗置；
			# 即使一张都不符合也给「全部回收」出口（奥恩 / 艾翁 / 命运编织者）。
			var pk_seen: Array = pt.get("seen", opts)
			if pk_seen.is_empty():
				pk_seen = opts
			for i in range(pk_seen.size()):
				var pk_cid = str(pk_seen[i])
				var pk_oi: int = opts.find(pk_cid)
				if pk_oi >= 0:
					screen.pick_box.add_child(screen._make_hand_card(pk_cid, pk_oi, false,
						Callable(screen, "_on_pick_card").bind(pk_oi)))
				else:
					var pk_db: Variant = screen._make_hand_card(pk_cid, -1, false)
					pk_db.disabled = true
					pk_db.modulate = Color(0.58, 0.58, 0.62, 0.9)
					pk_db.tooltip_text = "不符合此卡条件，无法选择"
					screen.pick_box.add_child(pk_db)
			screen.pick_box.add_child(screen._make_text_pick_button(
				"全部回收\n不拿任何牌", opts.size()))
		"peek2":
			# 展示的两张牌都要亮出来：付得起的可点，付不起的灰显并说明原因。
			var p2_acts: Array = pt.get("option_actions", [])
			var p2_cards: Array = pt.get("cards", [])
			if p2_cards.is_empty():
				for p2_a0 in p2_acts:
					if String((p2_a0 as Dictionary).get("type", "")) == "peek2_play":
						p2_cards.append(String((p2_a0 as Dictionary).get("cid", "")))
			for cid_v in p2_cards:
				var cid_p2 = String(cid_v)
				var act_i = -1
				for j in range(p2_acts.size()):
					var a_p2: Dictionary = p2_acts[j]
					if String(a_p2.get("type", "")) == "peek2_play" \
							and String(a_p2.get("cid", "")) == cid_p2:
						act_i = j
						break
				if act_i >= 0:
					screen.pick_box.add_child(screen._make_hand_card(cid_p2, act_i, false,
						Callable(screen, "_on_pick_card").bind(act_i)))
				else:
					var dcd: Dictionary = screen.sim.cards.get(cid_p2, {})
					var db: Variant = screen._make_hand_card(cid_p2, -1, false)
					db.disabled = true
					db.modulate = Color(0.58, 0.58, 0.62, 0.9)
					db.tooltip_text = "费用不足：需要 %d 法力%s；当前可用 %d，无法选择" % [
						int(dcd.get("energy", 0)),
						(" + 符能 %d" % int(dcd.get("power", 0)))
							if int(dcd.get("power", 0)) > 0 else "",
						screen.sim.ready_runes(int(pt.get("side", 0)))]
					screen.pick_box.add_child(db)
			var skip_i = -1
			for j2 in range(p2_acts.size()):
				if String((p2_acts[j2] as Dictionary).get("type", "")) == "peek2_skip":
					skip_i = j2
					break
			if skip_i < 0:
				skip_i = opts.size()
			screen.pick_box.add_child(screen._make_text_pick_button(
				"不打出\n展示的牌全部回收到牌库底", skip_i))
		"choice":
			# 通用选择项：opts 已经是文案（优先用 option_labels）。
			# option_disabled：该选项当前不可用 → 暗置不可点（虚空掠夺者二选一）。
			var c_labels: Array = pt.get("option_labels", opts)
			var c_dis: Array = pt.get("option_disabled", [])
			var c_hints: Array = pt.get("option_hints", [])
			# option_cids：有卡面可展示的选项（如放逐废牌堆单位）→ 显示卡图按钮。
			var c_cids: Array = pt.get("option_cids", [])
			var c_caps: Array = pt.get("option_captions", [])
			var c_inferred = false
			if c_cids.is_empty():
				# 动作里带单位/装备/卡牌、且选项文案点了名的，自动补卡面
				# （破败王者之刃 / 放逐之锋 / 希维尔等「选一名单位」类选择）。
				c_cids = screen._choice_option_cids(pt, opts)
				c_inferred = true
			for i in range(opts.size()):
				var c_txt = str(c_labels[i]) if i < c_labels.size() else str(opts[i])
				var c_disabled: bool = i < c_dis.size() and bool(c_dis[i])
				var c_hint = str(c_hints[i]) if i < c_hints.size() else ""
				# 需支付符能的选项挂对应领域图标（鲁莽的发明家 [C] → 紫符能）。
				# 按原始文案判断，别被后面的暗置原因干扰。
				var c_power: Variant = screen._option_power_domain(pt, c_txt, i)
				# 触屏没有 hover，暗置原因直接写进按钮文案，不只靠 tooltip。
				if c_disabled and c_hint != "":
					c_txt += "\n（%s）" % c_hint
				var c_btn: Button
				var c_pic = String(c_cids[i]) if i < c_cids.size() else ""
				if c_pic != "":
					if c_inferred:
						# 自动补的卡面：选项文案本身是有效信息（伤害/摧毁/回收），
						# 保留成卡图下方的文字条，不能只留一张图和 tooltip。
						c_btn = screen._make_card_option_button(c_pic, i, c_txt, c_disabled)
					else:
						var c_cap = str(c_caps[i]) if i < c_caps.size() else ""
						c_btn = screen._make_card_pick_button(c_pic, i, c_cap, c_txt, c_disabled)
				else:
					c_btn = screen._make_text_pick_button(c_txt, i, c_disabled, c_power)
				if c_disabled and c_hint != "":
					c_btn.tooltip_text = c_hint
				screen.pick_box.add_child(c_btn)
		"swap_confirm":
			# 选项是文案（使用技能 / 不触发），不是手牌 id。
			for i in range(opts.size()):
				screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
		"chain_pick":
			var cp_pk: String = String(pt.get("pick_kind", ""))
			var cp_sel: Array = screen.sim.chain_multiselected()
			match cp_pk:
				"bf":
					for i in range(opts.size()):
						screen.pick_box.add_child(screen._make_bf_pick_button(int(opts[i]), i))
				"move_loc":
					# 效果移动落点：战场画战场按钮，回基地画文字按钮（基地是单位所属者的）。
					for i in range(opts.size()):
						var ml_loc = String(opts[i])
						if ml_loc == "base":
							screen.pick_box.add_child(screen._make_text_pick_button(
								"回其基地（所属者的基地）", i))
						else:
							screen.pick_box.add_child(screen._make_bf_pick_button(
								int(ml_loc.substr(2)), i))
				"foe_card":
					for i in range(opts.size()):
						screen.pick_box.add_child(screen._make_hand_card(str(opts[i]), i, false,
							Callable(screen, "_on_pick_card").bind(i)))
				"mode":
					for i in range(opts.size()):
						screen.pick_box.add_child(screen._make_text_pick_button(str(opts[i]), i))
				"optional_unit":
					for i in range(opts.size()):
						if int(opts[i]) < 0:
							var ou_skip = String(pt.get("skip_label", ""))
							if ou_skip == "":
								ou_skip = "不移动敌方单位"
							screen.pick_box.add_child(screen._make_text_pick_button(ou_skip, i))
						else:
							screen.pick_box.add_child(screen._make_chain_unit_button(int(opts[i]), i, false, false))
				"units_multi":
					for i in range(opts.size()):
						screen.pick_box.add_child(screen._make_chain_unit_button(int(opts[i]), i,
							true, cp_sel.has(int(opts[i]))))
					var cp_done = Button.new()
					screen._pick_button_style(cp_done)
					cp_done.text = "完成选择\n（已勾选 %d 名）" % cp_sel.size()
					cp_done.add_theme_color_override("font_color", screen.C_GOLD)
					cp_done.pressed.connect(Callable(screen, "_on_chain_multi_done"))
					screen.pick_box.add_child(cp_done)
				_:
					for i in range(opts.size()):
						screen.pick_box.add_child(screen._make_chain_unit_button(int(opts[i]), i, false, false))
		"enemy_hand_recycle":
			# 官方口径是「对手展示手牌」——整手摊开给玩家看，只有符合筛选的牌可点，
			# 不符合的（暗中破坏里的单位牌 / 力量箴言的异领域牌）灰显并说明原因。
			# 手牌通常 5–8 张，单行会横向滚动、手机上根本滑不动，改用网格一次看全。
			var rvh: Array = pt.get("reveal", [])
			if rvh.is_empty():
				rvh = opts.duplicate()
			var rvn = rvh.size()
			var rv_cols = 4 if rvn > 4 else maxi(1, rvn)
			var rv_w = 128.0
			var rv_h = 176.0
			if rvn > 8:
				rv_cols = 6
				rv_w = 92.0
				rv_h = 126.0
			var rv_rows = int(ceil(float(rvn) / float(rv_cols)))
			var rv_grid = GridContainer.new()
			rv_grid.columns = rv_cols
			rv_grid.add_theme_constant_override("h_separation", 8)
			rv_grid.add_theme_constant_override("v_separation", 8)
			for i in range(rvn):
				var rv_cid = String(rvh[i])
				var rv_idx: int = opts.find(rv_cid)
				var rv_btn: Button
				if rv_idx >= 0:
					rv_btn = screen._make_hand_card(rv_cid, rv_idx, false,
						Callable(screen, "_on_pick_card").bind(rv_idx))
				else:
					rv_btn = screen._make_hand_card(rv_cid, -1, false)
					rv_btn.disabled = true
					rv_btn.modulate = Color(0.58, 0.58, 0.62, 0.9)
					rv_btn.tooltip_text = "这张牌不符合此卡的条件，无法指定"
				rv_btn.custom_minimum_size = Vector2(rv_w, rv_h)
				rv_grid.add_child(rv_btn)
			hand_grid_h = float(rv_rows) * rv_h + float(maxi(0, rv_rows - 1)) * 8.0
			screen.pick_box.custom_minimum_size = Vector2(0, hand_grid_h)
			screen._pick_base_h = hand_grid_h
			screen.pick_box.add_child(rv_grid)
			# 一张都丢不了（options 为空）时没有可点卡面 → 给一个明确的收尾出口，
			# 否则玩家只能靠右栏「取消待决」，看起来就像"弹窗卡死"。
			if bool(pt.get("no_pick", false)):
				var done_btn: Variant = screen._btn("知道了（继续对局）",
					Callable(screen, "_on_hand_reveal_done"), 0, 40, true)
				screen.pick_box.add_child(done_btn)
				hand_grid_h += 48.0
		_:
			# 兜底分支：options 不一定都是卡牌 id（旧/新效果可能塞卡名或其它值）。
			# 只有真能在卡池里找到时才画卡面；否则画文字按钮——
			# 没有卡图/没有文字的空白 Button 会让玩家以为「按钮不可点/点错位置」。
			for i in range(opts.size()):
				var o_fb = str(opts[i])
				if screen.sim.cards.has(o_fb):
					screen.pick_box.add_child(screen._make_hand_card(o_fb, i, false,
						Callable(screen, "_on_pick_card").bind(i)))
				else:
					screen.pick_box.add_child(screen._make_text_pick_button(o_fb, i))
	screen.pick_panel.visible = true
	# 面板高度按常量算、整体垂直居中。不能用 get_combined_minimum_size()：
	# pick_hint 开了 autowrap，未布局时按 1px 宽换行，min 高度会报到 586，面板会撑满全屏。
	var ph = 292.0
	if kind == "showoff":
		# 亮出有双行说明 + 卡面候选网格；候选多时按网格实际高度加高，避免卡面被裁。
		ph = maxf(380.0, showoff_box_h + 170.0)
	elif kind == "enemy_hand_recycle":
		# 对手整手摊开成网格：按行数加高面板，否则第二行卡面会被裁掉。
		ph = maxf(360.0, hand_grid_h + 180.0)
	elif kind == "declare_tag" \
			or (kind == "flow_pick" and String(pt.get("pick_kind", "")) == "tag"
				and opts.size() > 8):
		ph = 430.0
	screen._fit_pick_panel(ph)


## 选项浮层尺寸：宽度恒定 680，选项**折行**排布；折完仍超过屏幕才出纵向滚动。
## 2026-12-03 维护者：「多行显示不行吗，非得一行位子搞那么宽」——上一版为塞 3 件武装
## 把面板拉到 978/1480 宽，横跨大半屏。改为流式换行，面板永远 680。


static func _fit_pick_panel(screen: Variant, ph: float) -> void:
	# chrome = 标题 + 说明 + 底部按钮 + 内边距。各分支的 ph 都是「单行内容高度 + chrome」，
	# 减掉自己声明的单行内容高就还原出 chrome，避免再手写一堆魔法数。
	var chrome: float = maxf(120.0, ph - screen._pick_base_h)
	var inner_w: float = screen.PICK_PANEL_W - 60.0
	var content_h: float = maxf(screen._pick_base_h, screen._pick_flow_height(inner_w))
	var want_h: float = chrome + content_h
	var panel_h: float = minf(want_h, screen.PICK_MAX_H)
	var scroll_h: float = maxf(80.0, panel_h - chrome)
	if screen.pick_scroll != null:
		screen.pick_scroll.custom_minimum_size = Vector2(inner_w, scroll_h)
		# 横向永远不滚（宽度够用就折行）；只有内容真的超高才让纵向滚起来。
		screen.pick_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		screen.pick_scroll.vertical_scroll_mode = \
			ScrollContainer.SCROLL_MODE_AUTO if want_h > screen.PICK_MAX_H + 0.5 \
			else ScrollContainer.SCROLL_MODE_DISABLED
	if screen.pick_holder != null:
		screen.pick_holder.custom_minimum_size = Vector2(inner_w, content_h)
	# 说明文字按面板宽度换行，不要停在写死的 620。
	screen.pick_hint.custom_minimum_size = Vector2(screen.PICK_PANEL_W - 60.0, 20)
	screen.pick_panel.size = Vector2(screen.PICK_PANEL_W, panel_h)
	screen.pick_panel.position = Vector2(screen._gcx(screen.PICK_PANEL_W), (screen.DESIGN_H - panel_h) * 0.5)


## 按给定可用宽度模拟 HFlowContainer 的排布，返回折行后的总高度。
## 不能直接读流式容器的 get_combined_minimum_size()：它按**单行**上报（Godot 已知行为），
## 折了行也只会给出最高那一行的高度，第二行会被当成溢出。


static func _pick_flow_height(screen: Variant, inner_w: float) -> float:
	var hsep: Variant = float(screen.pick_box.get_theme_constant("h_separation"))
	var vsep: Variant = float(screen.pick_box.get_theme_constant("v_separation"))
	var total = 0.0
	var row_w = 0.0
	var row_h = 0.0
	for ch in screen.pick_box.get_children():
		var c = ch as Control
		if c == null or not c.visible:
			continue
		var ms: Vector2 = c.get_combined_minimum_size()
		if row_w > 0.0 and row_w + hsep + ms.x > inner_w + 0.5:
			total += row_h + vsep
			row_w = ms.x
			row_h = ms.y
		else:
			row_w += (hsep if row_w > 0.0 else 0.0) + ms.x
			row_h = maxf(row_h, ms.y)
	if row_w > 0.0:
		total += row_h
	return total


## 提示延迟到点：重新走一遍渲染，让浮层在松手之后出现。


static func _on_prompt_delay_done(screen: Variant) -> void:
	if not screen.is_inside_tree() or screen.sim == null:
		return
	# 拖曳/按住手牌期间不能 render：_render_hand 会释放 drag_source，
	# 导致「拖回手牌取消」判定失效、源卡半透明状态丢失。松手后再补渲染。
	if screen.drag_active or not screen.drag_pending.is_empty():
		if screen.prompt_timer != null:
			screen.prompt_timer.start(float(screen.PROMPT_DELAY_MS) / 1000.0)
		return
	screen.render()


## 选项浮层里「支付费用」的分支：人类手动回费 → 先弹符能支付页，确认后再继续。
## 只处理确实含 power/energy 的费用；其余费用（弃牌 / 消耗增益等）仍走原流程。


static func _pay_cost_then(screen: Variant, side: int, cost: Dictionary, resume: Callable) -> bool:
	if cost.is_empty():
		return false
	var pw = int(cost.get("power", 0)) + int(cost.get("power_any", 0))
	var en = int(cost.get("energy", 0))
	if pw <= 0 and en <= 0:
		return false
	var pd = String(cost.get("domain", ""))
	if int(cost.get("power_any", 0)) > 0 and int(cost.get("power", 0)) <= 0:
		pd = ""
	return screen._ability_pay_gate(side, pw, pd, resume, en)


## 看牌窗（暗中破坏等「0 合法候选」）唯一的收尾出口：等价于放弃指定，
## 走引擎 cancel_target 清待决 + 收尾结算链（_chain_tick），不能只关 UI。


static func _on_hand_reveal_done(screen: Variant) -> void:
	if not screen.pick_panel.visible:
		return
	screen.pick_panel.visible = false
	if screen._pending_mine(screen.sim.pending_target):
		screen._net_or_call("cancel_target", [int(screen.sim.pending_target["side"])])
	screen.render()




static func _on_pick_card(screen: Variant, idx: int) -> void:
	if screen.pick_panel.visible:
		if screen.pick_is_extra_cost:
			screen.pick_is_extra_cost = false
			screen.pick_is_echo_repeat = false
			# 响应窗的额外费用会在 cycle_react 入链时按卡牌 id 付款（不走 __ability__ 键），
			# 这里不挂手动支付，避免玩家点选的符文被忽略。
			if idx == 0 \
					and String(screen.sim.pending_extra_cost.get("via", "")) != "react" \
					and screen._pay_cost_then(screen.pick_side,
						screen.sim.pending_extra_cost.get("spec", {}) as Dictionary,
						Callable(screen, "_net_or_call").bind(
							"resolve_extra_cost", [screen.pick_side, true])):
				return
			screen._net_or_call("resolve_extra_cost", [screen.pick_side, idx == 0])
		elif screen.pick_is_echo_repeat:
			screen.pick_is_echo_repeat = false
			var er_q: Dictionary = screen.sim.pending_echo_repeat
			if String(er_q.get("phase", "")) == "cost":
				var er_idxs: Array = er_q.get("indices", [])
				var er_pick = int(er_idxs[idx]) if idx >= 0 and idx < er_idxs.size() else -1
				var er_costs: Array = screen.sim.echo_repeat.get("costs", [])
				if er_pick >= 0 and er_pick < er_costs.size() \
						and screen._pay_cost_then(screen.pick_side, er_costs[er_pick] as Dictionary,
							Callable(screen, "_net_or_call").bind(
								"resolve_echo_repeat", [screen.pick_side, idx])):
					return
			screen._net_or_call("resolve_echo_repeat", [screen.pick_side, idx])
		elif screen.pick_is_trash_replay:
			# UNL 第 14 批：前 N 个按钮是候选卡（支付并打出），最后一个是放弃
			screen.pick_is_trash_replay = false
			var tr_opts: Array = screen.sim.pending_trash_replay.get("options", [])
			if tr_opts.is_empty():
				tr_opts = [String(screen.sim.pending_trash_replay.get("cid", ""))]
			if idx < tr_opts.size():
				if screen._pay_cost_then(screen.pick_side,
						screen.sim.pending_trash_replay.get("cost", {}) as Dictionary,
						Callable(screen, "_net_or_call").bind(
							"resolve_trash_replay", [screen.pick_side, true, String(tr_opts[idx])])):
					return
				screen._net_or_call("resolve_trash_replay", [screen.pick_side, true, String(tr_opts[idx])])
			else:
				screen._net_or_call("resolve_trash_replay", [screen.pick_side, false])
		elif screen.pick_is_repeat_exec:
			# UNL 第 14 批：0 = 支付费用重复执行，1 = 放弃
			screen.pick_is_repeat_exec = false
			if idx == 0 and screen._pay_cost_then(screen.pick_side,
					screen.sim.pending_repeat_exec.get("cost", {}) as Dictionary,
					Callable(screen, "_net_or_call").bind(
						"resolve_repeat_exec", [screen.pick_side, true])):
				return
			screen._net_or_call("resolve_repeat_exec", [screen.pick_side, idx == 0])
		else:
			screen._net_or_resolve_target_index(screen.pick_side, idx)
		screen.render()


## 多步挑选链专用单位按钮：单步直接提交，多选步只切换勾选态。
## 不能复用 _make_unit_pick_button，因为它已经把 pressed 绑到 _on_pick_card。
## 2026-12-03 维护者：挑选链（换换乐等）也要有卡图，并区分敌我——纯文字列表
## 分不清「要互换的是谁」，第二步候选只剩一个红/蓝混杂的按钮很容易点错。


static func _make_chain_unit_button(screen: Variant, uid: int, idx: int, multi: bool, selected: bool) -> Button:
	var cb = Button.new()
	cb.custom_minimum_size = Vector2(114, 156)
	cb.focus_mode = Control.FOCUS_ALL
	cb.clip_contents = true
	var ctu: Dictionary = {}
	for cu in screen.sim.units:
		if int(cu["uid"]) == uid:
			ctu = cu
			break
	if ctu.is_empty():
		screen._pick_button_style(cb)
		cb.text = "单位 #%d\n（已离场）" % uid
	else:
		var mine: bool = int(ctu["side"]) == screen._view_side()
		# 敌我配色与棋盘金边同口径：我方蓝、敌方红；选中再叠金边 + ✓。
		var side_col: Color = Color(0.55, 0.78, 1.0) if mine \
			else Color(1.0, 0.50, 0.46)
		var edge_col: Color = screen.C_GOLD_HI if selected else side_col
		var edge_w: int = 3 if selected else 2
		var img = TextureRect.new()
		img.texture = screen._unit_tex(ctu)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img.set_anchors_preset(Control.PRESET_FULL_RECT)
		cb.add_child(img)
		var hs: Variant = screen._sb(Color(0.07, 0.12, 0.20, 0.72), edge_col, edge_w, 8)
		hs.shadow_color = Color(0, 0, 0, 0.38)
		hs.shadow_size = 6
		hs.shadow_offset = Vector2(0, 3)
		cb.add_theme_stylebox_override("normal", hs)
		cb.add_theme_stylebox_override("hover",
			screen._sb(Color(0.10, 0.18, 0.30, 0.72), edge_col, edge_w + 1, 8))
		cb.add_theme_stylebox_override("pressed",
			screen._sb(Color(0.16, 0.24, 0.36, 0.96), screen.C_GOLD_HI, edge_w + 1, 8))
		var cbf: int = screen.sim.bf_of(int(ctu["col"]), int(ctu["row"]))
		var info = Label.new()
		info.text = "%s · [S]%d · %s" % [
			"我方" if mine else "敌方", screen.sim._eff_might(ctu),
			("战场 %s" % ("A" if cbf == 0 else "B")) if cbf >= 0 else "基地"]
		info.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		info.offset_top = -20.0
		info.offset_bottom = -2.0
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		info.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(11))
		info.add_theme_color_override("font_color", side_col)
		info.add_theme_stylebox_override("normal",
			screen._sb(Color(0.03, 0.05, 0.09, 0.88), Color(0, 0, 0, 0), 0, 4))
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cb.add_child(info)
		if selected:
			var chk = Label.new()
			chk.text = "✓"
			chk.offset_left = 6.0
			chk.offset_top = 2.0
			chk.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(22))
			chk.add_theme_color_override("font_color", screen.C_GOLD_HI)
			chk.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
			chk.add_theme_constant_override("shadow_offset_x", 1)
			chk.add_theme_constant_override("shadow_offset_y", 1)
			chk.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cb.add_child(chk)
		cb.tooltip_text = "%s「%s」（当前战力 %d）" % [
			"我方" if mine else "敌方", screen.sim.unit_name(ctu),
			screen.sim._eff_might(ctu)]
	if multi:
		cb.pressed.connect(Callable(screen, "_on_chain_multi_toggle").bind(idx))
		if ctu.is_empty():
			cb.tooltip_text = "点击勾选 / 取消；合计战力不得超过上限，且控制者必须相同"
	else:
		cb.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
		if ctu.is_empty():
			cb.tooltip_text = "选择此单位作为本步目标"
	return cb




static func _on_chain_multi_toggle(screen: Variant, idx: int) -> void:
	var mt_pt: Dictionary = screen.sim.pending_target
	var mt_opts: Array = mt_pt.get("options", [])
	if idx < 0 or idx >= mt_opts.size():
		return
	if screen._net_intent("chain_toggle_multi", [int(mt_opts[idx])]):
		screen.render()
		return
	screen.sim.chain_toggle_multi(int(mt_opts[idx]))
	screen.render()




static func _on_chain_multi_done(screen: Variant) -> void:
	screen._net_or_call("resolve_chain_multi", [screen.pick_side])
	screen.render()


## RAD 战场选择按钮：[部署] / 「炸弹」部署 / 炸弹回收 / 敌方战场 都需要选战场。
## options 存的是战场下标（0=A / 1=B），不是卡牌 id。


static func _make_bf_pick_button(screen: Variant, bf: int, idx: int) -> Button:
	var b = Button.new()
	b.custom_minimum_size = Vector2(150, 92)
	b.focus_mode = Control.FOCUS_ALL
	b.text = "战场 %s\n%s" % [["A", "B", "巢穴"][clampi(bf, 0, 2)], screen.sim.bf_label(bf)]
	b.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(14))
	b.add_theme_color_override("font_color", screen.C_GOLD)
	b.add_theme_stylebox_override("normal", screen._sb(Color(0.06, 0.10, 0.17, 0.90), screen.C_GOLD, 2, 8))
	b.add_theme_stylebox_override("hover", screen._sb(Color(0.14, 0.22, 0.33, 0.95), screen.C_GOLD, 3, 8))
	b.add_theme_stylebox_override("focus", UISkin.focus_ring(8))
	b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
	# 战场现状提示：该处敌方单位数 / 已部署装备数 / 炸弹数
	var foes: int = screen.sim.units_in_bf(1 - screen._view_side(), bf).size()
	var dep: int = (screen.sim.deployed[bf] as Array).size()
	b.tooltip_text = "此处敌方单位 %d 名 · 已部署装备 %d 件 · 「炸弹」%d 个" % [
		foes, dep, screen.sim.bomb_count(screen._view_side(), bf)]
	return b


## RAD [亮出] 候选按钮：手牌/场上单位/场上装备都画卡面。
## opt 结构：{"id": cid, "where": "hand"|"board"|"gear", "uid": uid}


static func _make_showoff_button(screen: Variant, opt: Variant, idx: int) -> Button:
	var od: Dictionary = opt as Dictionary
	var cid = String(od.get("id", ""))
	var where = String(od.get("where", "hand"))
	var o_uid = int(od.get("uid", -1))
	var cdict: Dictionary = screen.sim.cards.get(cid, {}) as Dictionary
	var pw = int(cdict.get("power", 0))
	var tip = "亮出「%s」（符能费用 %d → [洞察] %d 张；信息在亮出时锁定）" % [
		screen.sim.card_name(cid), pw, pw]
	if where == "hand":
		# 手牌候选：有卡面就画卡面，和其他选牌浮层视觉一致
		if screen.sim.cards.has(cid):
			var hb: Variant = screen._make_hand_card(cid, idx, false,
				Callable(screen, "_on_pick_card").bind(idx))
			hb.tooltip_text = tip
			return hb
	if where == "board" and o_uid >= 0 and not screen.sim.unit_by_id(o_uid).is_empty():
		var ub: Variant = screen._make_unit_pick_button(o_uid, idx)
		ub.tooltip_text = tip
		return ub
	if where == "gear" and o_uid >= 0 and not screen.sim.gear_by_uid(o_uid).is_empty():
		var gb: Variant = screen._make_gear_pick_button(o_uid, idx, "场上的装备")
		gb.tooltip_text = tip
		return gb
	var b = Button.new()
	b.custom_minimum_size = Vector2(150, 92)
	b.focus_mode = Control.FOCUS_ALL
	b.text = "%s\n%s\n符能 %d" % [
		"场上装备" if where == "gear" else "场上对象", screen.sim.card_name(cid), pw]
	b.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(12))
	b.add_theme_color_override("font_color", screen.C_TEXT)
	b.add_theme_stylebox_override("normal", screen._sb(Color(0.06, 0.10, 0.17, 0.90), screen.C_EDGE, 2, 8))
	b.add_theme_stylebox_override("hover", screen._sb(Color(0.14, 0.22, 0.33, 0.95), screen.C_GOLD, 3, 8))
	b.add_theme_stylebox_override("focus", UISkin.focus_ring(8))
	b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
	b.tooltip_text = tip
	return b


## 挑选浮层的四种专用按钮：单位 / 装备 / 文字选项 / 传奇候选。
## 统一 150x92 尺寸与既有 [亮出]/战场按钮一致，点击都走 _on_pick_card(idx)。


static func _pick_button_style(screen: Variant, b: Button) -> void:
	b.custom_minimum_size = Vector2(150, 92)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(12))
	b.add_theme_color_override("font_color", screen.C_TEXT)
	b.add_theme_stylebox_override("normal", screen._sb(Color(0.06, 0.10, 0.17, 0.90), screen.C_EDGE, 2, 8))
	b.add_theme_stylebox_override("hover", screen._sb(Color(0.14, 0.22, 0.33, 0.95), screen.C_GOLD, 3, 8))
	b.add_theme_stylebox_override("focus", UISkin.focus_ring(8))


## 单位候选按钮：显示单位的卡面（而不是纯文字框），底部叠一条战力/位置信息。
## 所有「选单位」的浮层（装配宿主 / 减益标签 / 强制移动 / 链目标）统一走这里。
## 维护者 2026-11-17：装配宿主候选只显示文字框，看不到单位卡面 → 改为卡面按钮。


static func _make_unit_pick_button(screen: Variant, uid: int, idx: int) -> Button:
	var b = Button.new()
	b.custom_minimum_size = Vector2(114, 156)
	b.focus_mode = Control.FOCUS_ALL
	b.clip_contents = true
	var tu: Dictionary = {}
	for u in screen.sim.units:
		if int(u["uid"]) == uid:
			tu = u
			break
	if tu.is_empty():
		screen._pick_button_style(b)
		b.text = "单位 #%d\n（已离场）" % uid
		b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
		return b
	# 卡面：竖版缩略图等比铺满，和手牌/场上单位卡同一套视觉（指示物/镜像走 token 回退）。
	var img = TextureRect.new()
	img.texture = screen._unit_tex(tu)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(img)
	var hs: Variant = screen._sb(Color(0.07, 0.12, 0.20, 0.72), Color(0.64, 0.78, 0.95, 0.35), 1, 8)
	hs.shadow_color = Color(0, 0, 0, 0.38)
	hs.shadow_size = 6
	hs.shadow_offset = Vector2(0, 3)
	b.add_theme_stylebox_override("normal", hs)
	b.add_theme_stylebox_override("hover", screen._sb(Color(0.10, 0.18, 0.30, 0.72), screen.C_GOLD, 2, 8))
	# 底部信息条：敌我 + 战力 + 所在位置，半透明压在卡面下沿
	var bf: int = int(screen.sim.bf_of(int(tu["col"]), int(tu["row"])))
	var u_mine: bool = int(tu["side"]) == screen._view_side()
	var info = Label.new()
	info.text = "%s · [S]%d · %s" % [
		"我方" if u_mine else "敌方", screen.sim._eff_might(tu),
		("战场 %s" % ("A" if bf == 0 else "B")) if bf >= 0 else "基地"]
	info.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	info.offset_top = -20.0
	info.offset_bottom = -2.0
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(11))
	info.add_theme_color_override("font_color",
		Color(0.55, 0.78, 1.0) if u_mine else Color(1.0, 0.50, 0.46))
	info.add_theme_stylebox_override("normal",
		screen._sb(Color(0.03, 0.05, 0.09, 0.88), Color(0, 0, 0, 0), 0, 4))
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(info)
	b.tooltip_text = "%s「%s」（当前战力 %d）" % [
		"我方" if u_mine else "敌方", screen.sim.unit_name(tu), screen.sim._eff_might(tu)]
	b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
	return b


## 装备候选按钮：与单位候选同一套卡面视觉（2026-12-03 维护者：装备/挑选链
## 弹窗也要有卡图，纯文字分不清具体是哪件）。caption 用来标「解除强化/摧毁」等。


static func _make_gear_pick_button(screen: Variant, uid: int, idx: int, caption: String = "") -> Button:
	var b = Button.new()
	var g: Dictionary = screen.sim.gear_by_uid(uid)
	if g.is_empty():
		screen._pick_button_style(b)
		b.text = "装备 #%d\n（已离场）" % uid
		b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
		return b
	var cid = String(g.get("cid", ""))
	# 衍生物内部 id 映射到官方 token 卡图（金币 coin_token → unl-t05）。
	var art_id: Variant = String(screen.TOKEN_ART.get(cid, cid))
	var gt: Texture2D = screen._tex(art_id) if art_id != "" else null
	if gt == null:
		# 没有卡图资源的指示物（目前只有「炸弹」）→ 文字按钮，别画一张黑卡。
		screen._pick_button_style(b)
		var gname: String = screen.sim.card_name(cid)
		if (gname == cid or gname == "") and String(g.get("name", "")) != "":
			gname = String(g["name"])
		b.text = "%s\n法力 %d" % [gname,
			int((g.get("card", {}) as Dictionary).get("energy", 0))]
		if caption != "":
			b.text += "\n" + caption
		b.tooltip_text = caption if caption != "" else "选择这件装备"
		b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
		return b
	var gside = -1
	for si in range(2):
		for gg in (screen.sim.gear[si] as Array):
			if int((gg as Dictionary).get("uid", -1)) == uid:
				gside = si
	var mine: bool = gside == screen._view_side()
	var side_col: Color = Color(0.55, 0.78, 1.0) if mine \
		else Color(1.0, 0.50, 0.46)
	b.custom_minimum_size = Vector2(114, 156)
	b.focus_mode = Control.FOCUS_ALL
	b.clip_contents = true
	var img = TextureRect.new()
	img.texture = gt
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(img)
	var hs: Variant = screen._sb(Color(0.07, 0.12, 0.20, 0.72), side_col, 2, 8)
	hs.shadow_color = Color(0, 0, 0, 0.38)
	hs.shadow_size = 6
	hs.shadow_offset = Vector2(0, 3)
	b.add_theme_stylebox_override("normal", hs)
	b.add_theme_stylebox_override("hover",
		screen._sb(Color(0.10, 0.18, 0.30, 0.72), side_col, 3, 8))
	b.add_theme_stylebox_override("pressed",
		screen._sb(Color(0.16, 0.24, 0.36, 0.96), screen.C_GOLD_HI, 3, 8))
	var info = Label.new()
	info.text = caption if caption != "" else ("我方装备" if mine else "敌方装备")
	info.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	info.offset_top = -20.0
	info.offset_bottom = -2.0
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(11))
	info.add_theme_color_override("font_color", side_col)
	info.add_theme_stylebox_override("normal",
		screen._sb(Color(0.03, 0.05, 0.09, 0.88), Color(0, 0, 0, 0), 0, 4))
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(info)
	b.tooltip_text = "%s「%s」%s" % [
		"我方" if mine else "敌方", screen.sim.card_name(cid),
		("· " + caption) if caption != "" else ""]
	b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
	return b


## 领域键 → 符能图标。空 / "own" / "any" / 多色（任一领域都可付）→ 彩虹。


static func _rune_icon_texture(screen: Variant, domain_key: String) -> Texture2D:
	var d = String(domain_key)
	if d == "" or d == "own" or d.contains("|"):
		d = "any"
	if d == "any":
		return screen.RUNE_ICON_TEX["rainbow"]
	return screen.RUNE_ICON_TEX.get(d, screen.RUNE_ICON_TEX["rainbow"])


## 领域键 → 实际要显示的符能领域列表：多色卡拆成多个图标；
## 空 / "own" / "any" → 彩虹（任意色）。


static func _rune_icon_domains(screen: Variant, domain_key: String) -> Array:
	var d = String(domain_key)
	if d == "" or d == "own" or d == "any":
		return ["rainbow"]
	var parts = d.split("|", false)
	return parts if not parts.is_empty() else ["rainbow"]


## 把一个或多个领域符能图按空格排进富文本（多色卡两个都显示）。


static func _add_rtl_power_icons(screen: Variant, rtl: RichTextLabel, domain_key: String, icon_px: int) -> void:
	var doms: Variant = screen._rune_icon_domains(domain_key)
	for i in range(doms.size()):
		if i > 0:
			rtl.add_text(" ")
		rtl.add_image(screen._rune_icon_texture(String(doms[i])), icon_px, icon_px)


## 单张领域符能图（支付页 / 固定浮层用）。


static func _make_power_icon_rect(screen: Variant, domain_key: String, px: float = 24.0) -> TextureRect:
	var icon = TextureRect.new()
	icon.texture = screen._rune_icon_texture(domain_key)
	icon.custom_minimum_size = Vector2(px, px)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


## 给按钮挂符能图标：图标原位替换文案里的 [C] / [A]（没有占位符时插在
## 「支付 / 回收」后面），不再把图标整体挂到按钮最左侧。文案其余部分不变。


static func _apply_power_icon_to_button(screen: Variant, b: Button, domain_key: String,
		_strip_markers: bool = true) -> void:
	if b == null:
		return
	b.icon = null
	var txt = String(b.text)
	if txt == "":
		# 没文案（纯图标按钮）：退回按钮自带 icon。
		# 两个坑（2026-12-09 与开始页 ⟳ 按钮同源）：
		#   ① 不能沿用文字按钮的 12px 左右内衬——30px 方框里只剩 6px 可用宽，
		#      图标先被压到 6px 再放大绘制，必然发虚；
		#   ② expand_icon=false 会让图标按原始像素绘制，超出可用区就被裁掉一角。
		# 改为按框高等比缩放（expand_icon=true + icon_max_width）并把内衬收到 4px。
		b.icon = screen._rune_icon_texture(domain_key)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var box_h = b.custom_minimum_size.y
		if box_h <= 0.0:
			box_h = 30.0
		b.add_theme_constant_override("icon_max_width",
			int(clampf(box_h * 0.62, 16.0, 40.0)))
		# 符能图是 72px PNG，缩到十几像素显示时用 mipmap 采样，圆环边缘不发毛。
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		# 样式盒在 UISkin 里是共享缓存，克隆一份只改本按钮的内衬（纹理仍共享）。
		for st in ["normal", "hover", "pressed", "disabled"]:
			var src = b.get_theme_stylebox(st)
			if src is StyleBoxTexture:
				var pad = (src as StyleBoxTexture).duplicate() as StyleBoxTexture
				pad.content_margin_left = 4
				pad.content_margin_right = 4
				pad.content_margin_top = 2
				pad.content_margin_bottom = 2
				b.add_theme_stylebox_override(st, pad)
		return
	b.text = ""
	screen._clear_button_inline(b)
	b.clip_contents = true
	var wrap = VBoxContainer.new()
	wrap.name = "PowerInline"
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.offset_left = 8
	wrap.offset_right = -8
	wrap.offset_top = 4
	wrap.offset_bottom = -4
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(wrap)
	var rtl = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var fs = b.get_theme_font_size("font_size")
	if fs <= 0:
		fs = 16
	rtl.add_theme_font_size_override("normal_font_size", fs)
	rtl.add_theme_color_override("default_color", b.get_theme_color("font_color"))
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(rtl)
	screen._fill_option_rtl(rtl, txt, domain_key, clampi(fs + 4, 18, 34))


## 清掉按钮里的内嵌图标排版（文案由调用方另行设置）。


static func _clear_button_inline(screen: Variant, b: Button) -> void:
	if b == null:
		return
	var old = b.get_node_or_null("PowerInline")
	if old != null:
		old.free()


## 选项文案对应的符能领域：
##   1) 待决显式给了 option_power_domains[i] → 用它；
##   2) 文案含 [A] → 任意色；
##   3) 文案含 [C] → 来源牌的领域（[C] = 该牌自身领域）；
##   4) 文案同时提到「符能」与「支付/回收」→ 任意色。
## 返回 "" = 这个选项不付符能，不挂图标。


static func _option_power_domain(screen: Variant, pt: Dictionary, txt: String, i: int) -> String:
	var doms: Array = pt.get("option_power_domains", [])
	if i >= 0 and i < doms.size():
		var d0 = String(doms[i])
		if d0 != "":
			return d0
	var t = String(txt)
	if t.contains("[A]"):
		return "any"
	if t.contains("[C]"):
		var cid = String(pt.get("cid", ""))
		if cid == "":
			var uid = int(pt.get("src_uid", -1))
			if uid >= 0:
				var u: Dictionary = screen.sim.unit_by_id(uid)
				if not u.is_empty():
					cid = String(u.get("cid", ""))
		if cid != "":
			var d1: String = String(screen.sim.domain_key_of(screen.sim.cards.get(cid, {})))
			if d1 != "":
				return d1
		return "any"
	if t.contains("符能") and (t.contains("支付") or t.contains("回收")):
		return "any"
	# 兜底：文案带「回收符文」的支付选项（法盾等）→ 任意色。
	# 注意别把「支付 [1]（横置 N 枚符文）」误判成符能费：法力是横置，符能才回收。
	if t.contains("符文") and t.contains("回收"):
		return "any"
	return ""


## 费用字典 → 符能领域（额外费用 / 废牌堆重播 / 回响重复共用）。


static func _spec_power_domain(screen: Variant, spec: Dictionary, cid: String = "") -> String:
	if int(spec.get("power", 0)) > 0:
		var d = String(spec.get("domain", ""))
		if d == "" and cid != "":
			d = screen.sim.domain_key_of(screen.sim.cards.get(cid, {}))
		return d if d != "" else "any"
	if int(spec.get("power_any", 0)) > 0:
		return "any"
	return ""




static func _make_text_pick_button(screen: Variant, txt: String, idx: int, disabled: bool = false,
		power_domain: String = "") -> Button:
	var b = Button.new()
	screen._pick_button_style(b)
	b.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(13))
	b.set_meta("power_domain", power_domain)
	b.text = ""
	b.clip_contents = true
	# 文字搬进 RichTextLabel 后，测试/无障碍仍需要一个可读的纯文本入口。
	b.set_meta("pick_text", txt)
	# 维护者 2026-12-03：「字也可以两行显示没必要非要一行」——纯文字选项也走
	# 富文本自动换行（和付费选项同一套），按钮宽度封顶，不再被长文案撑成 300px+。
	var wrap = VBoxContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.offset_left = 8
	wrap.offset_right = -8
	wrap.offset_top = 4
	wrap.offset_bottom = -4
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(wrap)
	var rtl = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.add_theme_font_size_override("normal_font_size", screen.DisplayFit.ui_font(13))
	rtl.add_theme_color_override("default_color", screen.C_TEXT)
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(rtl)
	screen._fill_option_rtl(rtl, txt, power_domain)
	# 按「文字长度 → 预计行数」抬最低高度，避免两行以上的文案在 92 高里被裁。
	# 168 宽 − 左右内边 16 ≈ 152px 可用宽；UI 字号 13 时单行约 11 个汉字。
	var line_chars = 11
	var lines = maxi(1, ceili(float(txt.length()) / float(line_chars)))
	var need_h = float(lines) * 20.0 + 16.0
	b.custom_minimum_size = Vector2(
		maxf(b.custom_minimum_size.x, 168.0), maxf(b.custom_minimum_size.y, need_h))
	screen._connect_pick_button(b, idx, disabled)
	return b




static func _connect_pick_button(screen: Variant, b: Button, idx: int, disabled: bool) -> void:
	if disabled:
		# 当前不可用的选项（费用/目标不足）：暗置且不可点，仍保留位置让玩家
		# 看到「有这一项，但现在用不了」。
		b.disabled = true
		b.modulate = Color(0.52, 0.52, 0.58, 0.85)
	else:
		b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))


## 选项文案 → 富文本：把 [C] / [A] 原位换成对应领域符文图标；
## 没有占位符但确实要付符能时，把图标插在「支付 / 回收」后面。


static func _fill_option_rtl(screen: Variant, rtl: RichTextLabel, txt: String, domain_key: String,
		icon_px: int = 22) -> void:
	var icon_paths: Array = []
	for dk in screen._rune_icon_domains(domain_key):
		icon_paths.append(screen._rune_icon_texture(String(dk)).resource_path)
	rtl.set_meta("power_icon", ",".join(icon_paths))
	rtl.append_text("[center]")
	var rest = txt
	var replaced = false
	var guard = 0
	while guard < 6:
		guard += 1
		var m1 = rest.find("[C]")
		var m2 = rest.find("[A]")
		var at = -1
		if m1 >= 0 and (m2 < 0 or m1 <= m2):
			at = m1
		elif m2 >= 0:
			at = m2
		if at < 0:
			break
		replaced = true
		var head = rest.substr(0, at).strip_edges(false, true)
		if head != "":
			rtl.add_text(head + " ")
		screen._add_rtl_power_icons(rtl, domain_key, icon_px)
		rest = rest.substr(at + 3)
		if rest.strip_edges() != "":
			rtl.add_text(" ")
	if replaced:
		var tail = rest.strip_edges(true, false)
		if tail != "":
			rtl.add_text(tail)
	else:
		var pay_at = rest.find("支付")
		var rec_at = rest.find("回收")
		var at2 = pay_at
		if at2 < 0 or (rec_at >= 0 and rec_at < at2):
			at2 = rec_at
		if at2 >= 0:
			rtl.add_text(rest.substr(0, at2 + 2).strip_edges(false, true) + " ")
			screen._add_rtl_power_icons(rtl, domain_key, icon_px)
			rtl.add_text(" " + rest.substr(at2 + 2).strip_edges(true, false))
		else:
			screen._add_rtl_power_icons(rtl, domain_key, icon_px)
			rtl.add_text(" " + rest.strip_edges(true, false))
	rtl.append_text("[/center]")


## 卡表里的紧凑卡面按钮（放逐废牌堆选牌等）：竖版缩略图 + 底部说明条。


static func _make_card_pick_button(screen: Variant, cid: String, idx: int, caption: String, desc: String,
		disabled: bool = false) -> Button:
	var b = Button.new()
	b.custom_minimum_size = Vector2(112, 148)
	b.clip_contents = true
	b.focus_mode = Control.FOCUS_ALL
	var img = TextureRect.new()
	img.texture = screen._tex(String(screen.TOKEN_ART.get(cid, cid)))
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(img)
	var hs: Variant = screen._sb(Color(0.07, 0.12, 0.20, 0.72), Color(0.64, 0.78, 0.95, 0.35), 1, 8)
	hs.shadow_color = Color(0, 0, 0, 0.38)
	hs.shadow_size = 6
	hs.shadow_offset = Vector2(0, 3)
	b.add_theme_stylebox_override("normal", hs)
	b.add_theme_stylebox_override("hover",
		screen._sb(Color(0.10, 0.18, 0.30, 0.72), screen.C_GOLD, 2, 8))
	b.add_theme_stylebox_override("pressed",
		screen._sb(Color(0.16, 0.24, 0.36, 0.96), screen.C_GOLD_HI, 2, 8))
	b.tooltip_text = desc
	if caption != "":
		var cap = Label.new()
		cap.text = caption
		cap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		cap.offset_top = -20.0
		cap.offset_bottom = -2.0
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cap.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(11))
		cap.add_theme_color_override("font_color", screen.C_GOLD_HI)
		cap.add_theme_stylebox_override("normal",
			screen._sb(Color(0.03, 0.05, 0.09, 0.88), Color(0, 0, 0, 0), 0, 4))
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(cap)
	if disabled:
		b.disabled = true
		b.modulate = Color(0.52, 0.52, 0.58, 0.85)
	else:
		b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
	return b


## 「选一张牌」的卡图 + 文字条按钮：卡面在上、完整选项文案在下。
## 用于没有 option_cids、但能从动作推断出具体卡牌的 choice 浮层。


static func _make_card_option_button(screen: Variant, cid: String, idx: int, label: String,
		disabled: bool = false) -> Button:
	var b = Button.new()
	b.custom_minimum_size = Vector2(132, 212)
	b.focus_mode = Control.FOCUS_ALL
	b.clip_contents = true
	var img = TextureRect.new()
	img.texture = screen._tex(String(screen.TOKEN_ART.get(cid, cid)))
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	img.offset_bottom = -50.0
	b.add_child(img)
	var hs: Variant = screen._sb(Color(0.07, 0.12, 0.20, 0.72), Color(0.64, 0.78, 0.95, 0.35), 1, 8)
	hs.shadow_color = Color(0, 0, 0, 0.38)
	hs.shadow_size = 6
	hs.shadow_offset = Vector2(0, 3)
	b.add_theme_stylebox_override("normal", hs)
	b.add_theme_stylebox_override("hover",
		screen._sb(Color(0.10, 0.18, 0.30, 0.72), screen.C_GOLD, 2, 8))
	b.add_theme_stylebox_override("pressed",
		screen._sb(Color(0.16, 0.24, 0.36, 0.96), screen.C_GOLD_HI, 2, 8))
	var cap = Label.new()
	cap.text = label
	cap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cap.offset_top = -50.0
	cap.offset_bottom = -2.0
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(10))
	cap.add_theme_color_override("font_color", screen.C_TEXT)
	cap.add_theme_stylebox_override("normal",
		screen._sb(Color(0.03, 0.05, 0.09, 0.90), Color(0, 0, 0, 0), 0, 4))
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cap)
	b.tooltip_text = label
	if disabled:
		b.disabled = true
		b.modulate = Color(0.52, 0.52, 0.58, 0.85)
	else:
		b.pressed.connect(Callable(screen, "_on_pick_card").bind(idx))
	return b


## choice 浮层的自动卡面：从 option_actions 里找出这一步实际指向的单位/装备/卡牌。
## 只有选项文案里确实写了这张牌的名字才采用，避免把「是否支付」这类文案
## 错配成来源牌的图（如卡兹克「消耗经验」）。


static func _choice_option_cids(screen: Variant, pt: Dictionary, opts: Array) -> Array:
	var out: Array = []
	for i in range(opts.size()):
		out.append("")
	var acts: Array = pt.get("option_actions", [])
	for i in range(mini(opts.size(), acts.size())):
		var act: Dictionary = acts[i] as Dictionary
		var cid: Variant = screen._choice_action_cid(act)
		if cid == "":
			continue
		var nm: String = screen.sim.card_name(cid)
		if nm == "" or nm == cid:
			continue
		if str(opts[i]).find(nm) < 0:
			continue
		out[i] = cid
	return out


## 单个 choice 动作指向的卡牌 id；找不到返回空串。
## 优先看 uid（目标单位/装备），其次 gear_uid/gu，最后 cid（废牌堆/手牌里的牌）。


static func _choice_action_cid(screen: Variant, act: Dictionary) -> String:
	var uid = int(act.get("uid", -1))
	if uid >= 0:
		var u: Dictionary = screen.sim.unit_by_id(uid)
		if not u.is_empty():
			return screen._unit_art_id(u)
		var g: Dictionary = screen.sim.gear_by_uid(uid)
		if not g.is_empty():
			return String(g.get("cid", ""))
	var gu = int(act.get("gear_uid", act.get("gu", -1)))
	if gu >= 0:
		var g2: Dictionary = screen.sim.gear_by_uid(gu)
		if not g2.is_empty():
			return String(g2.get("cid", ""))
	var cid2 = String(act.get("cid", ""))
	if cid2 != "" and screen.sim.card_name(cid2) != cid2:
		return cid2
	return ""




static func _refresh_peek(screen: Variant) -> void:
	if screen.sim == null or int(screen.sim.winner) != -1:
		if screen.peek_panel != null:
			screen.peek_panel.visible = false
		return
	var pk: Dictionary = screen.sim.pending_peek
	if pk.is_empty() or not screen._pending_mine(pk) or screen.peek_play_pick:
		screen.peek_panel.visible = false
		# [洞察] 结束后清空多选状态，避免下次同组合时残留上次的选择。
		if pk.is_empty():
			screen.predict_recycle.clear()
			screen.predict_order.clear()
			screen.predict_selected = -1
			screen.predict_sig = ""
		return
	var cid = String(pk["cid"])
	var stage = String(pk["stage"])
	# [洞察] 多一行选牌按钮，面板加高；其他看顶模式恢复原高度。
	# 高度变化后重新垂直居中（否则预测模式会比普通模式偏下/偏上）。
	screen.peek_panel.size = Vector2(560, 360 if stage == "predict" else 268)
	screen.peek_panel.position.y = (screen.DESIGN_H - screen.peek_panel.size.y) * 0.5
	screen.peek_img.texture = screen._tex(cid)
	screen.peek_name.text = screen.sim.card_name(cid)
	# [洞察N]：来源牌（战场/法术）卡面没有信息量，改在 pred_box 里直接展示
	# 预知到的 N 张牌卡面；其他看顶模式仍显示来源牌。
	screen.peek_ph.visible = stage != "predict"
	if stage == "academy":
		screen.peek_title.text = "拉文布鲁姆学院 · 防守展示"
		screen.peek_hint.text = "展示主牌堆顶「%s」→ %s。点击「确认」后进入战斗法术对决。" % [
			screen.sim.card_name(cid),
			"法术牌加入手牌" if bool(pk.get("is_spell", false)) \
				else "非法术牌回收（放回牌库底）"]
		screen.peek_recycle_btn.visible = false
		screen.peek_keep_btn.text = "确认"
		screen.peek_keep_btn.visible = true
		screen.peek_play_btn.visible = false
		screen.peek_abandon_btn.visible = false
		screen.peek_pred_box.visible = false
		screen.peek_up_btn.visible = false
		screen.peek_down_btn.visible = false
	elif stage == "view":
		screen.peek_title.text = "[预知]  ·  主牌堆顶"
		screen.peek_hint.text = "查看主牌堆顶 1 张：可将其回收（放回主牌堆底），或保留在牌库顶。"
		screen.peek_recycle_btn.text = "回收到底部"
		screen.peek_keep_btn.text = "保留在牌库顶"
		screen.peek_recycle_btn.visible = true
		screen.peek_keep_btn.visible = true
		screen.peek_play_btn.visible = false
		screen.peek_abandon_btn.visible = false   # [预知] 必须选顶或底，没有「放弃」
		screen.peek_pred_box.visible = false
		screen.peek_up_btn.visible = false
		screen.peek_down_btn.visible = false
	elif stage == "predict":
		screen._refresh_predict_panel(pk)
	elif stage == "reveal":
		# 黛安娜 · 皎月化身：[洞察] 后的公开展示——先让人类看到牌面，再确认。
		var rcid = String(pk.get("revealed", ""))
		screen.peek_img.texture = screen._tex(rcid)
		screen.peek_name.text = screen.sim.card_name(rcid)
		screen.peek_ph.visible = true
		screen.peek_title.text = "[展示]  ·  主牌堆顶"
		screen.peek_hint.text = "展示主牌堆顶「%s」→ %s。点击「确认」继续。" % [
			screen.sim.card_name(rcid),
			"是法术牌，确认后加入手牌" if bool(pk.get("is_spell", false)) \
				else "不是法术牌，留在牌库顶"]
		screen.peek_recycle_btn.visible = false
		screen.peek_keep_btn.text = "确认"
		screen.peek_keep_btn.visible = true
		screen.peek_play_btn.visible = false
		screen.peek_abandon_btn.visible = false
		screen.peek_pred_box.visible = false
		screen.peek_up_btn.visible = false
		screen.peek_down_btn.visible = false
	else:
		screen.peek_title.text = "[预知]  ·  主牌堆顶"
		screen.peek_hint.text = "看顶见到「%s」→ 可支付 [A]（1 法力）直接打出（替代其费用），或放弃。" % screen.sim.card_name(cid)
		screen.peek_recycle_btn.text = "回收到底部"
		screen.peek_keep_btn.text = "保留在牌库顶"
		screen.peek_recycle_btn.visible = false
		screen.peek_keep_btn.visible = false
		screen.peek_play_btn.visible = true
		screen.peek_abandon_btn.visible = true
		screen.peek_pred_box.visible = false
		screen.peek_up_btn.visible = false
		screen.peek_down_btn.visible = false
	screen.peek_panel.visible = true


## [洞察N]：牌堆顶的 N 张逐张切换是否回收，确认后交给 resolve_predict。


static func _refresh_predict_panel(screen: Variant, pk: Dictionary) -> void:
	var opts: Array = pk.get("options", [])
	var cid = String(pk.get("cid", ""))
	var sig = "%s|%s" % [cid, ",".join(opts.map(func(x): return String(x)))]
	if sig != screen.predict_sig:
		screen.predict_sig = sig
		screen.predict_recycle.clear()
		screen.predict_order = Array(range(opts.size()))
		screen.predict_selected = -1
	# 只看 1 张（黛安娜等）时用「放回牌顶 / 放回牌底」两句直白选项，
	# 不再用「勾选回收」的多人式界面——玩家一眼就知道这一步在决定顶还是底。
	var single = opts.size() == 1
	screen.peek_title.text = "[洞察%d]  ·  主牌堆顶 %d 张" % [int(pk.get("n", opts.size())), opts.size()]
	if single:
		screen.peek_hint.text = "看牌顶「%s」：选择「放回牌顶」或「放回牌底」，确认后展示新牌顶。" % [
			screen.sim.card_name(str(opts[0]))]
	else:
		screen.peek_hint.text = "点卡面或下方按钮切换「回收到底部 / 保留在牌顶」；点 ↑/↓ 调整保留牌的顺序。确认后按 1→%d 放回牌顶，再继续后续效果。" % opts.size()
	screen.peek_play_btn.visible = false
	screen.peek_abandon_btn.visible = false   # [洞察] 必须选顶或底，「放弃」会让人以为牌被扔掉
	screen.peek_keep_btn.visible = true
	screen.peek_keep_btn.text = "放回牌顶" if single else "全部保留"
	screen.peek_recycle_btn.visible = true
	screen.peek_recycle_btn.text = "放回牌底" if single else "确认回收（%d 张）" % screen.predict_recycle.size()
	screen.peek_pred_box.visible = true
	screen.peek_up_btn.visible = not single
	screen.peek_down_btn.visible = not single
	for ch in screen.peek_pred_box.get_children():
		screen.peek_pred_box.remove_child(ch)
		ch.queue_free()
	# 预知到的牌直接展示卡面（不再只显示来源牌/文字按钮）。
	# 洞察 5 也要塞得下：卡宽按张数收窄，不把 HBox 挤出面板。
	var bw: float = minf(120.0, (504.0 - 8.0 * float(maxi(0, opts.size() - 1)))
		/ float(maxi(1, opts.size())))
	var bh = bw * 1.377
	for pos in range(screen.predict_order.size()):
		var i: Variant = int(screen.predict_order[pos])
		var ocid = str(opts[i])
		var on: Variant = screen.predict_recycle.has(i)
		var sel: Variant = screen.predict_selected == i
		var col = VBoxContainer.new()
		col.custom_minimum_size = Vector2(bw, 0)
		col.add_theme_constant_override("separation", 4)
		# 卡面：点图本身也能切换回收 / 保留。
		var cp = PanelContainer.new()
		cp.custom_minimum_size = Vector2(bw, bh)
		cp.mouse_filter = Control.MOUSE_FILTER_STOP if not single else Control.MOUSE_FILTER_IGNORE
		cp.mouse_default_cursor_shape = Control.CURSOR_ARROW if single else Control.CURSOR_POINTING_HAND
		cp.tooltip_text = screen.sim.card_name(ocid) if single \
			else "第 %d 张：%s\n点击切换回收 / 保留" % [pos + 1, screen.sim.card_name(ocid)]
		cp.add_theme_stylebox_override("panel", screen._sb(
			Color(0.14, 0.22, 0.33, 0.95) if on else Color(0.06, 0.10, 0.17, 0.90),
			screen.C_GOLD if on else (Color(0.55, 0.72, 1.0) if sel else screen.C_EDGE),
			3 if sel else 2, 8))
		var pic = TextureRect.new()
		pic.texture = screen._tex(ocid)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 已回收：压暗卡面（仍能看清是哪张牌）。
		pic.modulate = Color(1.0, 1.0, 1.0, 0.55) if on else Color.WHITE
		cp.add_child(pic)
		if not single:
			cp.gui_input.connect(screen._on_predict_face_input.bind(i))
		col.add_child(cp)
		if not single:
			var b = Button.new()
			# 触控高度按手机口径反推；[洞察5] 时卡面会自动收窄，按钮保持可点。
			b.custom_minimum_size = Vector2(bw, screen.DisplayFit.touch_target(30.0, 44.0))
			b.focus_mode = Control.FOCUS_ALL
			b.add_theme_stylebox_override("focus", UISkin.focus_ring(8))
			b.text = "%s%d · %s" % ["◆ " if sel else "", pos + 1,
				"回收" if on else "保留"]
			b.tooltip_text = screen.sim.card_name(ocid)
			b.clip_text = true
			b.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(11))
			b.add_theme_color_override("font_color", screen.C_GOLD if on else screen.C_TEXT)
			b.add_theme_stylebox_override("normal", screen._sb(
				Color(0.14, 0.22, 0.33, 0.95) if on else Color(0.06, 0.10, 0.17, 0.90),
				screen.C_GOLD if on else (Color(0.55, 0.72, 1.0) if sel else screen.C_EDGE),
				3 if sel else 2, 8))
			b.add_theme_stylebox_override("hover", screen._sb(Color(0.14, 0.22, 0.33, 0.95), screen.C_GOLD, 3, 8))
			b.pressed.connect(Callable(screen, "_toggle_predict_card").bind(i))
			col.add_child(b)
		screen.peek_pred_box.add_child(col)


## [洞察] 点击预知到的卡面 = 切换该张回收 / 保留。


static func _on_predict_face_input(screen: Variant, ev: InputEvent, idx: int) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		screen._toggle_predict_card(idx)




static func _toggle_predict_card(screen: Variant, idx: int) -> void:
	screen.predict_selected = idx
	if screen.predict_recycle.has(idx):
		screen.predict_recycle.erase(idx)
	else:
		screen.predict_recycle[idx] = true
	screen.render()


## [洞察] 顺序调整：把当前选中的牌上移/下移一位。


static func _predict_move(screen: Variant, delta: int) -> void:
	if screen.predict_selected < 0:
		screen.hint("先点一张要调整顺序的牌，再点 ↑/↓")
		return
	var pos: Variant = screen.predict_order.find(screen.predict_selected)
	if pos < 0:
		return
	var np = pos + delta
	if np < 0 or np >= screen.predict_order.size():
		return
	var tmp: Variant = screen.predict_order[pos]
	screen.predict_order[pos] = screen.predict_order[np]
	screen.predict_order[np] = tmp
	screen.render()


## [洞察] 确认：把选中的下标交给核心结算（空表示全部保留）。


static func _peek_predict_confirm(screen: Variant) -> void:
	var pk: Dictionary = screen.sim.pending_peek
	if pk.is_empty() or String(pk.get("stage", "")) != "predict":
		return
	var idx: Array = screen.predict_recycle.keys()
	idx.sort()
	var order: Array = screen.predict_order.duplicate()
	screen.predict_recycle.clear()
	screen.predict_order.clear()
	screen.predict_selected = -1
	screen.predict_sig = ""
	screen._net_or_call("resolve_predict", [int(pk["side"]), idx, order])
	screen.render()




static func _empower_gear(screen: Variant, gu: int, gs: int) -> void:
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	var g: Dictionary = {}
	for gg in (screen.sim.gear[gs] as Array):
		if int(gg.get("uid", -1)) == gu:
			g = gg
			break
	if g.is_empty():
		return
	if screen._net_intent("empower_gear", [gu, gs]):
		screen.render()
		return
	if screen.sim.do_empower(gs, g):
		screen.hint("装备已 [已强化]")
		screen.render()
	else:
		screen.hint("无法强化：费用不足或已达上限")




static func _begin_equip_gear(screen: Variant, gu: int) -> void:
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	# 手动支付闸门：静态 [装配] 费用（无 either / 摧毁友方 / 休眠友方等特殊费用）
	# 先让玩家选横置哪几枚法力、回收哪几枚符能。
	var eg: Dictionary = {}
	for gg in (screen.sim.gear[screen._view_side()] as Array):
		if int((gg as Dictionary).get("uid", -1)) == gu:
			eg = gg
			break
	if not eg.is_empty():
		var geff: Dictionary = screen.sim.gear_eff_of(eg)
		var ec: Dictionary = screen.sim._equip_cost_for(eg)
		var plain = not ec.is_empty() and not ec.has("either") \
			and not bool(geff.get("equip_cost_or_exhaust_ally", false)) \
			and not bool(geff.get("equip_cost_destroy_unit", false))
		if plain:
			var epw = int(ec.get("power", 0))
			var epd = String(ec.get("domain", ""))
			var een = int(ec.get("energy", 0))
			if screen._ability_pay_gate(screen._view_side(), epw, epd,
					Callable(screen, "_begin_equip_gear_do").bind(gu), een):
				return
	screen._begin_equip_gear_do(gu)




static func _begin_equip_gear_do(screen: Variant, gu: int) -> void:
	if screen._net_intent("begin_equip", [gu, screen._view_side()]):
		screen.render()
		return
	if screen.sim.begin_equip(gu, screen._view_side()):
		screen.hint("支付装配费用后选择一名己方单位")
		screen.render()
	else:
		screen.hint("无法装配：费用不足、没有己方单位，或该装备已装配")




static func _activate_gear(screen: Variant, gu: int) -> void:
	# 金币是 [反应] 能力：对手回合/响应窗也能发动，且不占链头。
	var g0: Dictionary = screen.sim._gear_by_uid(gu)
	var is_coin = String(g0.get("cid", "")) == "coin_token"
	# [迅捷→] 能力（官方 806.1.d）：可在对手回合 / 法术对决启动，但必须占链头。
	var quick_gear: bool = bool(screen.sim.gear_action_timing(gu)) and not screen._human_turn()
	# [反应→] 能力（剑头蛟的卵）：对手回合也能发动，且不要求占链头。
	var react_gear: bool = bool(screen.sim.gear_reaction_timing(gu))
	if not screen._human_turn() and not quick_gear and not is_coin and not react_gear:
		screen.hint("现在不是你的回合")
		return
	if quick_gear and not is_coin and not screen.sim.chain_is_head():
		screen.hint("[迅捷] 能力不能插队：先让链上待结算项结算完")
		return
	# 符刃铁砧：点卡面 → 弹窗「是否打出放逐区的牌？」。
	# 同一浮层里保留「发动 [T]」，否则铁砧在场时点它只会出弹窗，[T] 没入口。
	var vs_a: Variant = screen._view_side()
	if String(g0.get("cid", "")) == "rad-012-167" \
			and int(g0.get("side", -1)) == vs_a \
			and not screen.sim.anvil_cards_for(vs_a, gu).is_empty() \
			and screen.sim.phase == "MAIN" and screen.sim.pending_target.is_empty() \
			and not bool(g0.get("exhausted", false)):
		if screen._net_intent("open_anvil_choice", [vs_a, gu]):
			screen.render()
			return
		if screen.sim.open_anvil_choice(vs_a, gu):
			screen.selected_hand = -1
			screen.selected_uid = -1
			screen.selected_hero = false
			screen.render()
			return
	# 拾荒小能手：回收 3 张废牌是发动费用，人类先手动挑（AI / 无头由引擎自动回收）。
	if screen.sim.gear_needs_recycle_pick(gu) and not screen.sim.gear_recycle_prepaid.has(str(gu)):
		if screen._net_intent("activate_gear", [gu, screen._view_side()]):
			screen.render()
			return
		var ginf: Dictionary = screen.sim.gear_eff_of(g0)
		var gt_pick: Dictionary = ginf.get("gear_t", {}) as Dictionary
		var need_n = int(gt_pick.get("recycle_trash", 3))
		# 先确认 [1] 法力付得起，避免选完 3 张才发现发动不了、白白消耗废牌。
		if screen.sim.available_energy(screen._view_side()) < int(gt_pick.get("energy", 0)):
			screen.hint("法力不足，无法发动「%s」" % screen.sim.card_name(String(g0.get("cid", ""))))
			return
		screen.sim.begin_gear_recycle_pick(gu, screen._view_side(), need_n)
		screen.hint("「%s」：从废牌堆选择 %d 张回收（点击选择）" % [
			screen.sim.card_name(String(g0.get("cid", ""))), need_n])
		screen.render()
		return
	# 手动回费：装备 [T] 自带的符能费用（海克斯异常体 / 预时之门 / 装配架）先弹支付页。
	var gpay: Dictionary = screen.sim.gear_activate_pay_preview(gu)
	if screen._ability_pay_gate(screen._view_side(),
			int(gpay.get("power", 0)) + int(gpay.get("power_any", 0)),
			String(gpay.get("domain", "")),
			Callable(screen, "_activate_gear_do").bind(gu, quick_gear, is_coin),
			int(gpay.get("energy", 0))):
		return
	screen._activate_gear_do(gu, quick_gear, is_coin)




static func _activate_gear_do(screen: Variant, gu: int, quick_gear: bool, is_coin: bool) -> void:
	if quick_gear:
		screen.gear_quick_pending_ai = true
	if screen._net_intent("activate_gear", [gu, screen._view_side()]):
		screen.render()
		return
	if screen.sim.activate_gear(gu, screen._view_side()):
		if is_coin:
			screen.hint("金币已横置并摧毁 → [获得][A]（支付时可在符能弹窗里自选用不用）")
		else:
			screen.hint("装备已横置；如有目标，请点选高亮单位")
		screen.render()
	else:
		# 发动失败（费用/时机已变）→ 丢弃未消费的支付偏好，避免串到下一次支付。
		if quick_gear:
			screen.gear_quick_pending_ai = false
		screen.sim.clear_manual_recycle(screen._view_side())




static func _on_legend_slot_input(screen: Variant, ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton):
		return
	var mb = ev as InputEventMouseButton
	if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		screen._activate_legend()
		screen.accept_event()




static func _activate_legend(screen: Variant) -> void:
	var vs: Variant = screen._view_side()
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	var reason: String = screen.sim.legend_t_block_reason(vs)
	if reason != "":
		screen.hint("传奇 [T] 暂不可用：%s" % reason)
		return
	# 手动回费：传奇 [T] / [强化] 的符能费需要回收符文时先弹窗。
	var pv: Dictionary = screen.sim.legend_pay_preview(vs)
	if screen._ability_pay_gate(vs, int(pv.get("power", 0)),
			String(pv.get("power_domain", "")), Callable(screen, "_activate_legend_do").bind(vs),
			int(pv.get("energy", 0))):
		return
	screen._activate_legend_do(vs)




static func _activate_legend_do(screen: Variant, vs: int) -> void:
	if screen._net_intent("activate_legend", [vs]):
		screen.render()
		return
	screen.sim.record_human_action(vs, {"type": "legend_t"})
	if screen.sim.activate_legend(vs):
		var tdef: Dictionary = screen.sim.legend_def_for(vs).get("t", {}) as Dictionary
		var ops: Array = tdef.get("ops", []) as Array
		var res_txt = ""
		if screen.sim._legend_ops_resource_only(ops):
			# 卡莎：资源立刻入池。若正处在对手的法术对决响应窗，
			# 玩家仍可用这笔「限法术」资源继续打出 [迅捷]/[反应] 法术。
			res_txt = "：已获得限法术资源，可继续从手牌打出法术"
		screen.hint("传奇 [T] 已发动%s" % res_txt)
		screen.render()
	else:
		screen.hint("传奇 [T] 暂不可用（费用不足 / 已用过 / 非此传奇）")
	# 目标选择型 [T] 还没真正付钱：偏好留到 legend_t_pick 再消费；
	# 取消/失败由模拟层清掉。其余同步付完的直接清，避免串到后一次支付。
	if screen.sim.pending_target.is_empty() and screen.sim.pending_legend_t.is_empty():
		screen.sim.clear_manual_recycle(vs)




static func _activate_unit_t(screen: Variant) -> void:
	if screen.selected_uid < 0:
		screen.hint("先点选一个我方单位，再使用 [T]")
		return
	var uid: Variant = screen.selected_uid
	var entries: Array = screen.sim.unit_skill_entries(uid, screen._view_side())
	if entries.is_empty():
		screen.hint("该单位没有可发动的技能")
		return
	# 多技能（黑默丁格 / 烈娜塔）：先让玩家选一项；AI 由引擎自动取第一个可用项。
	if entries.size() > 1:
		if screen._net_client():
			screen._net_intent("activate_unit", [uid, screen._view_side()])
			return
		if screen.sim.activate_unit(uid, screen._view_side()):
			screen.hint("请选择要发动的技能")
			screen.render()
		return
	var ut: Dictionary = entries[0]
	var reason: String = screen.sim.unit_skill_block_reason(uid, ut, screen._view_side())
	if reason != "":
		screen.hint(reason)
		return
	# 手动回费：单位 [T] 的符能费用也先弹支付页（[C] = 该牌自身领域）。
	var u: Dictionary = screen.sim.unit_by_id(uid)
	var cost: Dictionary = screen.sim._unit_t_cost(u, ut)
	if screen._ability_pay_gate(screen._view_side(), int(cost.get("power", 0)),
			String(cost.get("domain", "")),
			Callable(screen, "_activate_unit_t_do").bind(uid, ut),
			int(cost.get("energy", 0))):
		return
	screen._activate_unit_t_do(uid, ut)




static func _activate_unit_t_do(screen: Variant, uid: int, ut: Dictionary = {}) -> void:
	if screen._net_intent("activate_unit", [uid, screen._view_side(), ut]):
		screen.selected_uid = -1
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()
		return
	if screen.sim.activate_unit(uid, screen._view_side(), ut):
		screen.selected_uid = -1
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.hint("单位 [T] 已使用；如有目标，请点选高亮单位")
		screen.render()
	else:
		screen.sim.clear_manual_recycle(screen._view_side())




static func _activate_unit_empower(screen: Variant, uid: int = -1) -> void:
	var puid: Variant = uid if uid >= 0 else screen.selected_uid
	if puid < 0:
		screen.hint("先点选一个我方单位，再使用 [强化]")
		return
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	var u: Dictionary = screen.sim.unit_by_id(puid)
	if u.is_empty() or int(u["side"]) != screen._view_side():
		return
	var reason: String = screen.sim.empower_block_reason(screen._view_side(), u)
	if reason != "":
		screen.hint(reason)
		return
	# 手动回费：[强化] 的符能费用也先弹支付页（[C] = 该牌自身领域）。
	var cost: Dictionary = screen.sim.empower_cost_of(screen.sim.kw_of(u), screen._view_side(), u)
	if screen._ability_pay_gate(screen._view_side(), int(cost.get("power", 0)),
			String(cost.get("domain", "")),
			Callable(screen, "_activate_unit_empower_do").bind(puid),
			int(cost.get("energy", 0))):
		return
	screen._activate_unit_empower_do(puid)




static func _activate_unit_empower_do(screen: Variant, puid: int) -> void:
	var u: Dictionary = screen.sim.unit_by_id(puid)
	if u.is_empty():
		screen.sim.clear_manual_recycle(screen._view_side())
		return
	if screen._net_intent("empower_unit", [puid, screen._view_side()]):
		screen.render()
		return
	if screen.sim.do_empower(screen._view_side(), u):
		screen.hint("单位已 [强化]（第 %d 次）" % int(u.get("empowered", 0)))
		screen.render()
	else:
		screen.sim.clear_manual_recycle(screen._view_side())
		screen.hint("无法强化：费用不足或已达上限")




static func _toggle_echo(screen: Variant) -> void:
	screen.echo_selected = not screen.echo_selected
	screen._refresh_interaction()
	screen.hint("[回响] %s：下一张回响法术将支付额外费用并重复一次效果" % [
		"开" if screen.echo_selected else "关"])


## 打出带 [急速] 的单位时，先弹确认窗：支付额外费用 → 活跃进场；不支付 → 休眠进场。
## 返回 true 表示已挂起弹窗（本次出牌尚未执行）。


static func _try_open_haste_dialog(screen: Variant, hi: int, col: int, row: int = -1) -> bool:
	var vs: Variant = screen._view_side()
	var hand: Array = screen.sim.ps[vs]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var cid = String(hand[hi])
	var eff: Dictionary = screen.sim.eff_of(cid)
	if not bool(eff.get("haste", false)) or bool(eff.get("aura_active_entry", false)):
		return false
	# 官方额外费用 = 1 法力 + 1 枚对应色符能（伊泽瑞尔等减费按同一口径算）。
	var hc: Dictionary = screen.sim.haste_extra_cost(vs, cid)
	var extra_e = int(hc["energy"])
	var extra_pw = int(hc["power"])
	var extra_dom = String(hc["power_domain"])
	# 额外费用被减免到 0 时没有可选项，不必打扰玩家。
	if extra_e <= 0 and extra_pw <= 0:
		return false
	# 付不起「基础 + 额外」时不弹窗，直接按普通休眠进场，避免让玩家选一个必然失败的分支。
	if not screen.sim.can_pay_haste(vs, cid):
		return false
	var pay_parts: Array = []
	var btn_parts: Array = []
	if extra_e > 0:
		pay_parts.append("%d 法力" % extra_e)
		btn_parts.append("%d 法力" % extra_e)
	if extra_pw > 0:
		pay_parts.append("%d 枚%s符能" % [extra_pw, screen.sim.domain_label(extra_dom)])
		btn_parts.append("%d 枚[C]" % extra_pw)
	var pay_txt = "支付 " + " + ".join(pay_parts)
	screen.haste_pending = {"hi": hi, "col": col, "row": row, "cid": cid,
		"side": screen.sim.side, "extra": hc.duplicate(true)}
	screen.haste_title.text = "急速 · 是否支付额外费用？"
	screen.haste_hint.text = "「%s」带有 [急速]。\n\n额外支付：%s → 以活跃状态进场，本回合即可移动 / 进攻。\n不支付 → 按常规休眠进场，下回合唤醒后才能行动。\n\n当前已准备符文 %d 枚" % [
		screen.sim.card_name(cid), pay_txt.trim_prefix("支付 "), screen.sim.ready_runes(vs)]
	# 按钮里把符能色换成对应的符文图标（图标原位，保留「枚」等文字）。
	screen.haste_pay_btn.text = "支付 " + " + ".join(btn_parts) + " · 活跃进场"
	if extra_pw > 0:
		screen._apply_power_icon_to_button(screen.haste_pay_btn, extra_dom)
	else:
		screen._clear_button_inline(screen.haste_pay_btn)
	screen.haste_skip_btn.text = "不支付 · 休眠进场"
	screen.haste_panel.visible = true
	screen._lock_haste_buttons_briefly()
	screen._sync_scrim()
	return true


## 英雄槽打出 [急速] 英雄（卡莎等）：与手牌单位同一套确认窗。
## 以前英雄槽直接 play_hero()，[急速] 被完全忽略 —— 玩家从没被问过是否活跃进场。


static func _try_open_hero_haste_dialog(screen: Variant, col: int, row: int) -> bool:
	var vs: Variant = screen._view_side()
	var hs: Dictionary = screen.sim.hero_for_side(vs)
	if hs.is_empty():
		return false
	var cid = String(hs.get("id", ""))
	var eff: Dictionary = screen.sim.eff_of(cid)
	if not bool(eff.get("haste", false)) or bool(eff.get("aura_active_entry", false)):
		return false
	# 与手牌单位同一口径：1 法力 + 1 枚对应色符能。
	var hc: Dictionary = screen.sim.haste_extra_cost(vs, cid)
	var extra_e = int(hc["energy"])
	var extra_pw = int(hc["power"])
	var extra_dom = String(hc["power_domain"])
	if (extra_e <= 0 and extra_pw <= 0) or not screen.sim.can_pay_haste(vs, cid):
		return false
	var pay_parts: Array = []
	var btn_parts: Array = []
	if extra_e > 0:
		pay_parts.append("%d 法力" % extra_e)
		btn_parts.append("%d 法力" % extra_e)
	if extra_pw > 0:
		pay_parts.append("%d 枚%s符能" % [extra_pw, screen.sim.domain_label(extra_dom)])
		btn_parts.append("%d 枚[C]" % extra_pw)
	var pay_txt = "支付 " + " + ".join(pay_parts)
	screen.haste_pending = {"hero": true, "hi": -1, "col": col, "row": row, "cid": cid,
		"side": screen.sim.side, "extra": hc.duplicate(true)}
	screen.haste_title.text = "急速 · 是否支付额外费用？"
	screen.haste_hint.text = "英雄「%s」带有 [急速]。\n\n额外支付：%s → 以活跃状态进场，本回合即可移动 / 进攻。\n不支付 → 按常规休眠进场，下回合唤醒后才能行动。\n\n当前可用法力 %d（已准备符文 %d + 法力池 %d）" % [
		screen.sim.card_name(cid), pay_txt.trim_prefix("支付 "), screen.sim.available_energy(vs),
		screen.sim.ready_runes(vs), int(screen.sim.mana_pool[vs]) + int(screen.sim.duel_mana_pool[vs])]
	screen.haste_pay_btn.text = "支付 " + " + ".join(btn_parts) + " · 活跃进场"
	if extra_pw > 0:
		screen._apply_power_icon_to_button(screen.haste_pay_btn, extra_dom)
	else:
		screen._clear_button_inline(screen.haste_pay_btn)
	screen.haste_skip_btn.text = "不支付 · 休眠进场"
	screen.haste_panel.visible = true
	screen._lock_haste_buttons_briefly()
	screen._sync_scrim()
	return true


## 急速窗刚弹出时短暂禁用按钮：打开面板的同一手势 / 连点不能替玩家做决定
## （维护者 2026-12-07「没看到急速窗就直接活跃」）。程序化调用不受影响。


static func _lock_haste_buttons_briefly(screen: Variant) -> void:
	screen._haste_arm_gen += 1
	var gen: Variant = screen._haste_arm_gen
	if screen.haste_pay_btn != null:
		screen.haste_pay_btn.disabled = true
	if screen.haste_skip_btn != null:
		screen.haste_skip_btn.disabled = true
	var tree: Variant = screen.get_tree()
	if tree == null:
		screen._arm_haste_buttons(gen)
		return
	var t = tree.create_timer(0.18)
	t.timeout.connect(screen._arm_haste_buttons.bind(gen))




static func _arm_haste_buttons(screen: Variant, gen: int) -> void:
	if gen != screen._haste_arm_gen:
		return
	if screen.haste_pay_btn != null:
		screen.haste_pay_btn.disabled = false
	if screen.haste_skip_btn != null:
		screen.haste_skip_btn.disabled = false




static func _haste_choice(screen: Variant, pay: bool) -> void:
	if screen.haste_pending.is_empty():
		return
	var p: Variant = screen.haste_pending
	screen.haste_pending = {}
	screen.haste_panel.visible = false
	screen._sync_scrim()
	if bool(p.get("hero", false)):
		screen._complete_play_hero(int(p["col"]), int(p["row"]), pay)
		return
	screen._complete_play(int(p["hi"]), int(p["col"]), pay, int(p.get("row", -1)))


## 英雄槽打出收尾（急速确认后回到这里）。


static func _complete_play_hero(screen: Variant, col: int, row: int, haste_pay: bool) -> void:
	if screen._hero_pay_gate(col, row, haste_pay):
		return
	screen._complete_play_hero_now(col, row, haste_pay)




static func _complete_play_hero_now(screen: Variant, col: int, row: int, haste_pay: bool) -> void:
	var hs: int = screen._view_side()
	if screen._net_active():
		hs = screen._net_local_side()
	if screen._net_intent("play_hero", [col, hs, row, haste_pay]):
		return
	screen.sim.record_human_action(hs, {"type": "hero", "col": col, "row": row})
	screen.selected_hero = false
	screen.reach.clear()
	screen.reach_attack.clear()
	var okh: bool = screen.sim.play_hero(col, hs, row, haste_pay)
	if okh:
		if haste_pay:
			screen.hint("英雄已上场 · 已支付急速费用，以活跃状态进场（本回合可立即行动）")
		elif row == screen.BF_ROW:
			screen.hint("英雄已进入战场（每局一次，之后从英雄槽移除）")
		else:
			screen.hint("英雄已上场（每局一次，之后从英雄槽移除）")
		if not screen.sim.pending_discard.is_empty() \
				and int(screen.sim.pending_discard.get("side", -1)) == hs:
			screen._show_discard(int(screen.sim.pending_discard["side"]),
				int(screen.sim.pending_discard["count"]))
			return
	else:
		screen.hint("英雄只能打在金色高亮的位置（己方基地，或己方控制 / 开放战场），且需满足法力/符能")
	screen.render()




static func _cancel_haste(screen: Variant) -> void:
	if screen.haste_pending.is_empty() and not screen.haste_panel.visible:
		return
	screen.haste_pending = {}
	screen.haste_panel.visible = false
	screen._sync_scrim()
	screen.hint("已取消「急速」费用确认；可重新点一张牌或换一个落点")


## 无提示地清理急速确认（切回合 / 新局 / 换卡池 / 选中其他牌时调用）。


static func _reset_haste_dialog(screen: Variant) -> void:
	screen.haste_pending = {}
	if screen.haste_panel != null:
		screen.haste_panel.visible = false
		screen._sync_scrim()


## 刀锋舞者可选费用浮层：跟模拟层 pending_blade_ready 走（谁挂待决谁弹窗）。
## 内容里写清「付什么 / 换来什么 / 传奇会休眠」，玩家不需要翻战报就能判断值不值。


static func _update_blade_dialog(screen: Variant) -> void:
	if screen.blade_panel == null:
		return
	if screen.sim != null and int(screen.sim.winner) != -1:
		screen.blade_panel.visible = false
		return
	var pb: Dictionary = screen.sim.pending_blade_ready if screen.sim != null else {}
	# 用待决自身的 side（热座时双方都是真人玩家，不能写死 0）。
	var want: bool = not pb.is_empty() and screen._pending_mine(pb)
	if not want:
		if screen.blade_panel.visible:
			screen.blade_panel.visible = false
			screen._sync_scrim()
		return
	var pb_side = int(pb.get("side", 0))
	screen.blade_hint.text = "你以「%s」为目标触发了传奇「%s」。\n\n支付 [%d] 符能 + 传奇休眠 → 该单位立即变为活跃（可移动 / 进攻）。\n不支付 → 什么都不发生，传奇保持活跃。\n\n当前可用符能 %d（符文 + 符能池）" % [
		screen.sim.card_name(String(pb.get("cid", ""))), screen.sim.legend_name_for(pb_side),
		int(pb.get("cost_power", 0)), screen.sim.available_power(pb_side, "")]
	screen.blade_panel.visible = true
	screen._sync_scrim()


## 刀锋舞者浮层选择：交给模拟层结算（扣符能 / 休眠传奇 / 活跃单位）。


static func _blade_choice(screen: Variant, accept: bool) -> void:
	if screen.sim == null or screen.sim.pending_blade_ready.is_empty():
		return
	var pb_side: Variant = int(screen.sim.pending_blade_ready.get("side", 0))
	# 接受要回收符能（cost_power，任意色）→ 先走手动回费弹窗。
	if accept:
		# 先收起本浮层，免得它压在手动回费遮罩上还能点（取消后 render 会再弹回）。
		screen.blade_panel.visible = false
		screen._sync_scrim()
		if screen._ability_pay_gate(pb_side,
				int(screen.sim.pending_blade_ready.get("cost_power", 0)), "",
				Callable(screen, "_blade_choice_do").bind(true)):
			return
	screen._blade_choice_do(accept)




static func _blade_choice_do(screen: Variant, accept: bool) -> void:
	screen.blade_panel.visible = false
	var pb_side: Variant = int(screen.sim.pending_blade_ready.get("side", 0))
	screen._net_or_call("resolve_blade_ready", [pb_side, accept])
	screen.sim.clear_manual_recycle(pb_side)
	screen.hint("传奇「刀锋舞者」：已支付 [A] → 单位活跃" if accept else "已选择不支付；传奇保持活跃")
	screen.render()


## 腕豪可选替换浮层：跟 sim.pending_wrist_choice 走（模拟层先移入待决区，再等确认）。


static func _update_wrist_dialog(screen: Variant) -> void:
	if screen.wrist_panel == null:
		return
	if screen.sim != null and int(screen.sim.winner) != -1:
		screen.wrist_panel.visible = false
		return
	var wq: Array = screen.sim.pending_wrist_choice if screen.sim != null else []
	var cur: Dictionary = wq[0] if not wq.is_empty() else {}
	var want: bool = not cur.is_empty() and screen._pending_mine(cur)
	if not want:
		if screen.wrist_panel.visible:
			screen.wrist_panel.visible = false
			screen._sync_scrim()
		return
	var wside = int(cur.get("side", 0))
	screen.wrist_hint.text = "「%s」拥有 [增益]，即将被摧毁。\n\n支付 1 枚符文 + 传奇休眠 → 消耗 [增益]，改为休眠召回基地（不算移动）。\n不发动 → 单位正常被摧毁。\n\n当前可回收符文 %d 枚 · 传奇：%s" % [
		screen.sim.card_name(String(cur.get("cid", ""))), screen.sim.ready_runes(wside),
		("活跃" if bool(screen.sim.legend_ready[wside]) else "休眠")]
	screen.wrist_panel.visible = true
	screen._sync_scrim()


## 腕豪浮层选择：交给模拟层结算（扣符文 / 休眠传奇 / 召回或摧毁）。


static func _wrist_choice(screen: Variant, accept: bool) -> void:
	if screen.sim == null or screen.sim.pending_wrist_choice.is_empty():
		return
	# 接受要回收 1 枚任意色符文 → 先走手动回费弹窗。
	if accept:
		# 先收起本浮层，免得它压在手动回费遮罩上还能点（取消后 render 会再弹回）。
		screen.wrist_panel.visible = false
		screen._sync_scrim()
		if screen._ability_pay_gate(
				int((screen.sim.pending_wrist_choice[0] as Dictionary).get("side", 0)), 1, "",
				Callable(screen, "_wrist_choice_do").bind(true)):
			return
	screen._wrist_choice_do(accept)




static func _wrist_choice_do(screen: Variant, accept: bool) -> void:
	screen.wrist_panel.visible = false
	var wside = 0
	if not screen.sim.pending_wrist_choice.is_empty():
		wside = int((screen.sim.pending_wrist_choice[0] as Dictionary).get("side", 0))
	screen._net_or_call("resolve_wrist_choice", [accept])
	screen.sim.clear_manual_recycle(wside)
	screen.hint("传奇「腕豪」：已回收 1 枚符文并休眠 → 单位召回基地" if accept else "已选择不发动；单位被摧毁")
	screen.render()


## 红铁男替死确认浮层：是否发动（发动后再走通用选目标窗）。


static func _update_morde_dialog(screen: Variant) -> void:
	if screen.morde_panel == null:
		return
	if screen.sim != null and int(screen.sim.winner) != -1:
		screen.morde_panel.visible = false
		return
	var mq: Array = screen.sim.pending_morde_choice if screen.sim != null else []
	var cur: Dictionary = mq[0] if not mq.is_empty() else {}
	var want: bool = not cur.is_empty() and screen._pending_mine(cur)
	if not want:
		if screen.morde_panel.visible:
			screen.morde_panel.visible = false
			screen._sync_scrim()
		return
	screen.morde_hint.text = "「%s」即将被摧毁。\n\n可以改为摧毁一名友方单位：移除铁男所受伤害、让他休眠并召回基地。\n发动后选择替死友方（和铁男一起阵亡的友方也可选）；不发动 → 铁男正常被摧毁。\n\n当前可选替死友方 %d 名" % [
		screen.sim.card_name(String(cur.get("cid", ""))),
		(cur.get("candidates", []) as Array).size()]
	screen.morde_panel.visible = true
	screen._sync_scrim()




static func _morde_choice(screen: Variant, accept: bool) -> void:
	if screen.sim == null or screen.sim.pending_morde_choice.is_empty():
		return
	var mside: Variant = int((screen.sim.pending_morde_choice[0] as Dictionary).get("side", 0))
	screen.morde_panel.visible = false
	screen._sync_scrim()
	screen.sim.pending_choice_apply(mside, 0 if accept else 1)
	screen.hint("莫德凯撒：选择替死友方" if accept else "莫德凯撒：不发动替死")
	screen.render()


## 手牌单位的实际打出（急速确认弹窗选择后也统一走这里）。
## 位置制：把一次棋盘点击解析成「位置」，并返回该位置的代表格 (col,row)。
## 官方模型里基地/战场都是整块位置，场内无坐标——点区域内任意位置都等同于点该位置。


static func _click_loc(screen: Variant, c: int, r: int) -> String:
	var bf: int = screen.sim.bf_of(c, r)
	return "base" if bf < 0 else ("bf%d" % bf)




static func _loc_rep_cell(screen: Variant, c: int, r: int) -> Array:
	var bf: int = screen.sim.bf_of(c, r)
	if bf < 0:
		return [screen.sim._first_deploy_col(screen.sim.side), int(screen.sim.DEPLOY[screen.sim.side])]
	if bf == 2:
		return [int(screen.sim.RIFT), int(screen.sim.BF_ROW)]
	return [screen.sim._first_bf_col(bf), int(screen.sim.BF_ROW)]


## 音频接线：单例缺失时静默跳过，保证 UI 测试与无头运行不被音频拖累。
## BattleSim 是 RefCounted（不是 Node），参数用 Variant 才能接到引擎实例。
