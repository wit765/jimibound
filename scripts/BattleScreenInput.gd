extends RefCounted
## BattleScreenInput（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _input(screen: Variant, event: InputEvent) -> void:
	if event is InputEventKey:
		var key = event as InputEventKey
		# Ctrl/Cmd + Z：悔步上一步（与右下角「悔步」/菜单同一入口）。
		if key.pressed and key.keycode == KEY_Z and (key.ctrl_pressed or key.meta_pressed):
			screen._undo_last_action()
			return
		if key.pressed and key.keycode == KEY_ESCAPE:
			if screen.echo_choice_panel != null and screen.echo_choice_panel.visible:
				screen._cancel_echo_choice()
			elif screen.drag_active:
				screen._cancel_drag()
			elif not screen.ambush_place.is_empty():
				screen.ambush_place = {}
				screen.reach.clear()
				screen.reach_attack.clear()
				screen.hint("已取消 [待命] 布置，卡牌仍在手牌")
				screen.render()
		return
	if event is InputEventMouseMotion:
		var mm = event as InputEventMouseMotion
		var mp: Variant = screen._event_pos(mm)
		if not screen.drag_pending.is_empty() and not screen.drag_active \
				and mp.distance_to(screen.drag_start) >= screen._drag_threshold():
			screen._cancel_long_press()
			screen._begin_drag(mp)
		if screen.drag_active:
			screen._update_drag(mp)
		return
	if event is InputEventMouseButton:
		var mb = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			screen.drag_just_finished = false
			screen.unit_press_consumed = false
			# 选目标兜底：先于 GUI 命中做一次「压到合法目标卡面」判定。
			# 任何浮层/容器误吞点击时，这一层保证选目标照样能点中（维护者
			# 2026-11-18：「金色描边的都吸附上了，按很多下左键选不中」）。
			if screen._try_target_click(screen._event_pos(mb)):
				screen.unit_press_consumed = true
				screen.get_viewport().set_input_as_handled()
			return
		if screen.drag_active:
			screen._drop_drag(screen._event_pos(mb))
		elif not screen.drag_pending.is_empty():
			screen.drag_pending = {}


## 对局内快捷切换：与开始页共用 AppState.play_mode，改动立即写盘。


static func _toggle_play_mode(screen: Variant) -> void:
	if screen.drag_active:
		screen._cancel_drag()
	screen.AppState.play_mode = "drag" if screen.AppState.play_mode == "click" else "click"
	screen.AppState.save_settings()
	screen._sync_play_mode_btn()
	var tip = "点单位牌 → 点基地/战场落点完成打出"
	if screen.AppState.play_mode == "drag":
		tip = "按住单位牌拖到基地/战场松手"
	screen.hint("单位打出方式已设为「%s」（已保存）· %s" % [screen.AppState.play_mode_label(), tip])




static func _sync_play_mode_btn(screen: Variant) -> void:
	# 打出方式按钮已从右下角搬进顶栏菜单，这里只负责刷新菜单内的那一行。
	screen._sync_menu_labels()


## 战力角标显示方式：常驻 ↔ 战力有变化才显示。改动立即写盘并重绘棋盘。


static func _toggle_might_display(screen: Variant) -> void:
	screen.AppState.might_display = "changed" if screen.AppState.might_display == "always" else "always"
	screen.AppState.save_settings()
	screen._sync_menu_labels()
	screen.render()
	var tip = "每名单位都显示当前战力"
	if screen.AppState.might_display == "changed":
		tip = "只在战力与卡面印刷值不同时显示（绿=提升 / 红=降低）"
	screen.hint("战力标记已设为「%s」（已保存）· %s" % [screen.AppState.might_mode_label(), tip])




static func _human_turn(screen: Variant) -> bool:
	if screen.replay_mode:
		return false
	if screen.sim.phase != "MAIN" or screen.sim.winner != -1:
		return false
	# 完整结算链循环（338）：响应窗属于当前视角玩家时（拥有优先行动权），
	# 即使不是其回合（如 AI 回合中拿到焦点轮转）也可自决行动。
	if not screen.sim.pending_counter.is_empty():
		var actor_w: int = int(screen.sim.pending_counter.get("actor", -1))
		var view_w: int = screen._view_side()
		return actor_w == view_w
	# 联机：各端只能操作自己的 side（房主 0 / 客机 1），不像热座那样双方共控。
	if screen._net_active():
		return screen.sim.side == screen._net_local_side() \
			and not screen.sim._ai_side_of(screen._net_local_side())
	return true if screen.sim.mode == "hotseat" else not screen.sim._ai_side_of(screen.sim.side)




static func _on_hero_slot_input(screen: Variant, ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		screen._on_hero_slot()
		screen.accept_event()


## 点左下英雄槽：选中同名英雄并高亮部署格（与点手牌同一套落点规则）。


static func _on_hero_slot(screen: Variant) -> void:
	if screen.replay_mode:
		return
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	var hero_why: String = screen.InteractionPolicy.can_click_hero(screen)
	if hero_why != "":
		screen.hint(hero_why + "（或点「取消待决」）")
		return
	var view_side: int = screen._view_side()
	# 响应窗：英雄槽里的 [伏击]/[反应] 英雄作为 [反应] 牌打出（822.1.b）。
	# 手动回费模式：先弹支付窗（含金币 [A] 筹码），确认后再打出。
	if not screen.sim.pending_counter.is_empty():
		if screen._react_hero_pay_gate(view_side,
				Callable(screen, "_do_cycle_react_hero").bind(view_side)):
			return
		screen._do_cycle_react_hero(view_side)
		return
	var why: String = screen.sim.hero_block_reason(view_side)
	if why != "":
		screen.hint("英雄无法打出：" + why)
		return
	screen.selected_hero = true
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_uids.clear()
	screen._reset_haste_dialog()
	screen.reach.clear()
	screen.reach_attack.clear()
	var hslot: Dictionary = screen.sim.hero_for_side(view_side)
	var hid = String(hslot.get("id", ""))
	var dep: int = screen.DEPLOY[view_side]
	for c in range(screen.W):
		if c != screen.RIFT:
			screen.reach["%d_%d" % [c, dep]] = true
	for cell in screen.sim.open_bf_cells(view_side, hid):
		screen.reach["%d_%d" % [int(cell["c"]), int(cell["r"])]] = true
	var hc: Dictionary = screen.sim.cards.get(hid, {})
	var extra = ""
	if int(hc.get("power", 0)) > 0:
		extra = " · 另需回收 %d 枚符文" % int(hc.get("power", 0))
	screen.hint("英雄「%s」法力 %d%s → 点金色高亮的位置打出（每局一次）" % [
		String(hslot.get("name", "?")), int(hc.get("energy", 0)), extra])
	screen.render()




static func _on_hand(screen: Variant, idx: int) -> void:
	if screen.replay_mode:
		return
	if screen.sim != null and not screen.sim.pending_damage.is_empty():
		screen.hint("先完成战斗伤害分配")
		return
	# 拖曳松手那一刻，被销毁的手牌 Button 可能残留一次 pressed，必须吞掉。
	if screen.drag_just_finished:
		screen.drag_just_finished = false
		return
	# 响应窗：优先把手牌当 [反应]/反制牌打进结算链。
	if screen.sim != null and not screen.sim.pending_counter.is_empty():
		# 热座：响应牌属于当前持有优先权的 actor，不一定等于 action side。
		var vside: int = screen._view_side() if screen.sim.mode == "AI" \
			else int(screen.sim.pending_counter.get("actor", screen.sim.side))
		var actor: int = int(screen.sim.pending_counter.get("actor", -1))
		if actor == vside:
			# 手动回费模式：先弹支付窗（含金币 [A] 筹码），确认后再真正入链。
			if screen._react_pay_gate(vside, idx,
					Callable(screen, "_do_cycle_react").bind(vside, idx)):
				return
			screen._do_cycle_react(vside, idx)
			return
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	var hand_why: String = screen.InteractionPolicy.can_click_hero(screen)
	if hand_why != "":
		screen.hint(hand_why + "（或点「取消待决」）")
		return
	var view_side: int = screen._view_side()
	var hand: Array = screen.sim.ps[view_side]["hand"]
	if idx < 0 or idx >= hand.size():
		return
	var cid = String(hand[idx])
	# 带 [待命] 且付得起：第一次点击只选中（显示待命区），第二次点非待命区才正常打出。
	# 注意：[待命] 用 [A]（回收任意符文，含已横置），与正常打出的费用是两套账；
	# 正常费用付不起时仍必须能选中去待命（2026-11-21 反馈：符文全休眠时金身待命不了）。
	var can_standby: bool = bool(screen.sim.eff_of(cid).get("ambush", false)) \
		and screen.sim.ambush_card_ok(view_side, idx)
	if can_standby:
		# 第二次点同一张待命法术 = 直接施放。
		if screen.sim.is_spell(cid) and not screen.ambush_place.is_empty() \
				and int(screen.ambush_place.get("idx", -1)) == idx:
			screen.ambush_place = {}
			if screen._should_offer_echo(view_side, cid):
				screen._open_echo_choice(view_side, idx, cid)
				return
			screen._cast_spell_from_hand(view_side, idx, false)
			return
		if not screen.sim.is_spell(cid):
			screen.armed_bf = -1
			screen._enter_placement(idx,
				"已选中「%s」→ 点金色落点正常打出，或点战场外侧的待命区待命" % [
					screen.sim.card_name(cid)])
			screen.ambush_place = {"idx": idx, "cid": cid}
			screen.render()
			return
		# [待命] 法术：第一次点击只选中，点待命区待命；点其他区域/再点此牌施放。
		screen.selected_hand = -1
		screen.selected_uid = -1
		screen.selected_hero = false
		screen._reset_haste_dialog()
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.ambush_place = {"idx": idx, "cid": cid}
		screen.hint("「%s」已选中：点战场外侧的待命区待命；点棋盘/基地或再点此牌施放" % [
			screen.sim.card_name(cid)])
		screen.render()
		return
	# 不是 [待命] 选中态 → 再校验正常打出的时机/费用。
	var why: String = String(screen.sim.play_block_reason(view_side, cid))
	if why != "":
		screen.hint("无法打出：" + why)
		return
	# 普通牌：退出待命选中态，走原有出牌流程。
	screen.ambush_place = {}
	# 单位/装备：点击/拖曳都先进入「选落点」，不再默认一键落到基地。
	# 法术没有落点概念，仍点击即施放（下面单独处理）。
	if not screen.sim.is_spell(cid):
		screen.armed_bf = -1
		screen._enter_placement(idx, "已选中「%s」→ 点金色高亮的基地/战场落点完成打出" % [
			screen.sim.card_name(cid)])
		return
	# 法术：没有落点概念，点手牌即施放；需要目标的法术随后进入选目标态。
	# 带 [回响] 且付得起时，先在屏幕中心询问「支付回响 / 普通施放」。
	if screen.sim.is_spell(cid):
		if screen._should_offer_echo(view_side, cid):
			screen._open_echo_choice(view_side, idx, cid)
			return
		screen._cast_spell_from_hand(view_side, idx, false)
		return
	# ---- 兜底：正常点击/拖曳已在上面进入放置态；这里只在放置态未能启动时使用 ----
	# 默认打到基地首个空位；若已预设战场落点（点击战场区域）则打到该战场。
	var arm: int = screen.armed_bf
	screen.armed_bf = -1
	var play_targets: Array = screen.sim.open_bf_cells(view_side, cid)
	var dep: int = screen.DEPLOY[view_side]
	var rep_c: int = screen.sim._first_deploy_col(view_side)
	var rep_r: int = dep
	if arm >= 0:
		rep_c = screen.sim.RIFT if arm == 2 else screen.sim._first_bf_col(arm)
		rep_r = screen.BF_ROW
	elif not play_targets.is_empty() and play_targets.size() > 0:
		pass  # 基地默认
	var reason_play: String = screen.sim.play_block_reason(view_side, cid)
	if reason_play != "":
		screen.hint("无法打出：" + reason_play)
		screen.render()
		return
	# [急速] 确认窗 / 直接打出
	if screen._try_open_haste_dialog(idx, rep_c, rep_r):
		screen.hint("打出中…" if arm >= 0 else "单位正在打出（基地）…")
		screen.render()
		return
	screen._complete_play(idx, rep_c, false, rep_r)
	# 打出成功则收尾；失败（如基地满）→ 回退放置模式
	if screen.selected_hand == -1 and screen.sim.ps[view_side]["hand"].size() >= 0:
		var still_in_hand = false
		for hh in screen.sim.ps[view_side]["hand"]:
			if String(hh) == cid:
				still_in_hand = true
				break
		if not still_in_hand:
			return
	# 回退：放置模式（基地满 / 打到战场的选择）。与拖曳模式共用同一套高亮逻辑。
	screen._enter_placement(idx)


## 「完成选择」：多段伤害可少选 —— 已选目标照常结算，剩余发数不再询问。
## 是否在施放前询问 [回响]：法术带 [回响] 且额外费用付得起。


static func _should_offer_echo(screen: Variant, side: int, cid: String) -> bool:
	if not screen.sim.is_spell(cid):
		return false
	var cost: Dictionary = screen.sim._echo_cost_of(cid, side)
	if cost.is_empty():
		return false
	return screen.sim._echo_affordable(side, cid)




static func _open_echo_choice(screen: Variant, side: int, hi: int, cid: String) -> void:
	screen.echo_pending = {"side": side, "hi": hi, "cid": cid}
	var cost: Dictionary = screen.sim._echo_cost_of(cid, side)
	screen.echo_choice_hint.text = "「%s」带有 [回响]。\n\n支付额外 %s → 法术效果额外结算一次。\n不支付 → 按普通法术施放一次。" % [
		screen.sim.card_name(cid), screen.sim._cost_desc([cost])]
	screen.echo_choice_pay_btn.text = "支付回响 · 结算两次"
	# 回响费的符能领域随法术而异：有符能费才挂图标（任意色 = 彩虹）。
	if int(cost.get("power", 0)) > 0:
		screen._apply_power_icon_to_button(screen.echo_choice_pay_btn,
			String(cost.get("domain", "")) if String(cost.get("domain", "")) != "" else "any",
			false)
	else:
		screen.echo_choice_pay_btn.icon = null
		screen._clear_button_inline(screen.echo_choice_pay_btn)
	screen.echo_choice_panel.visible = true
	screen._sync_scrim()




static func _cancel_echo_choice(screen: Variant) -> void:
	screen.echo_pending = {}
	screen.echo_choice_panel.visible = false
	screen._sync_scrim()
	screen.hint("已取消施放，卡牌仍在手牌")




static func _echo_choice(screen: Variant, pay_echo: bool) -> void:
	if screen.echo_pending.is_empty():
		return
	var p: Variant = screen.echo_pending
	screen.echo_pending = {}
	screen.echo_choice_panel.visible = false
	screen._sync_scrim()
	screen._cast_spell_from_hand(int(p.get("side", 0)), int(p.get("hi", -1)), pay_echo)


## 从手牌施放法术（[回响] 选择后也走这里）。


static func _cast_spell_from_hand(screen: Variant, view_side: int, idx: int, pay_echo: bool) -> void:
	# 手动回费：符能费用需要回收符文时先弹窗自选。
	if screen._manual_pay_gate("spell", idx, {"side": view_side, "echo": pay_echo}):
		return
	screen._cast_spell_now(view_side, idx, pay_echo)


## 施放的实际执行段（手动回费确认后也回到这里，只执行一次）。


static func _cast_spell_now(screen: Variant, view_side: int, idx: int, pay_echo: bool) -> void:
	var hand: Array = screen.sim.ps[view_side]["hand"]
	if idx < 0 or idx >= hand.size():
		return
	if screen._net_intent("play_spell", [idx, view_side, pay_echo]):
		screen.ambush_place = {}
		screen.selected_hand = -1
		screen.selected_hero = false
		screen._reset_haste_dialog()
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.echo_selected = false
		screen.render()
		return
	var cid = String(hand[idx])
	screen.sim.record_human_action(view_side, {"type": "spell", "hi": idx})
	screen.ambush_place = {}
	screen.selected_hand = -1
	screen.selected_hero = false
	screen._reset_haste_dialog()
	screen.reach.clear()
	screen.reach_attack.clear()
	var ok_s: bool = screen.sim.play_spell(idx, view_side, pay_echo)
	screen.echo_selected = false
	if not ok_s:
		screen.sim.clear_manual_recycle(view_side)
		screen.hint("法术未能打出（费用不足或仍有待决效果）")
	elif screen.sim.last_cast_countered:
		screen.hint("「%s」被对手 [反应] 反制，效果未结算（详见战报）" % screen.sim.card_name(cid))
	elif not screen.sim.pending_discard.is_empty() \
			and int(screen.sim.pending_discard.get("side", -1)) == view_side:
		# 暴怒冲动等「由法术免费打出」的单位可能触发弃牌
		screen._show_discard(view_side, int(screen.sim.pending_discard["count"]))
	elif screen.sim.pending_target.has("options"):
		screen.hint("法术「%s」：请在上方浮层选择一张牌（或点「取消待决」）" % screen.sim.card_name(cid))
	elif not screen.sim.pending_target.is_empty():
		screen.hint("法术「%s」：点金色描边的单位作为目标（或点「取消待决」放弃）" % screen.sim.card_name(cid))
	else:
		screen.hint("已施放法术「%s」" % screen.sim.card_name(cid))
	# 从响应窗续招（闭环 [反应] / 法术对决开环 [迅捷]）后：窗口已收口且轮到 AI
	# → 恢复 AI 节拍；仍有待决（新窗口 / 选目标）则保持暂停。
	if screen.sim.mode == "AI" and not screen._net_client() and screen.sim._ai_side_of(screen.sim.side) and screen.sim.winner == -1 \
			and screen.sim.phase == "MAIN" and screen.sim.pending_counter.is_empty() \
			and screen.sim.pending_target.is_empty() and screen.sim.pending_peek.is_empty() \
			and screen.sim.pending_discard.is_empty():
		screen.ai_timer.start()
	screen.render()
	# 指向法术：打出后立即弹窗（带法术卡图与目标卡图），不再需要先空点战场。
	# 多段伤害由 _pick_target_uid 在每段选完后自动再次弹出。
	if screen._target_picker_applicable():
		screen._open_target_picker(true)




static func _finish_pick_pressed(screen: Variant) -> void:
	if screen.replay_mode:
		return
	var vs: int = screen._view_side()
	if screen._net_intent("finalize_multi_damage_pick", [vs]):
		screen.render()
		return
	if screen.sim.finalize_multi_damage_pick(vs):
		screen.hint("已结束选择：已选目标照常结算")
		screen.render()


## 点棋盘格子时，把「自己的待决选目标」结算掉。
## 返回 true = 这次点击已经属于选目标流程（无论成功还是给出了提示）。
## move_dest（驭风而行第二段）是选落点不是选单位 → 返回 false，交给后面的可达格处理。


static func _resolve_pending_cell(screen: Variant, c: int, r: int) -> bool:
	var pt: Dictionary = screen.sim.pending_target
	if String(pt.get("kind", "")) == "move_dest":
		return false
	if String(pt.get("kind", "")) == "counter_target":
		return false  # 反制目标在链窗里点，板面点格子不参与
	var occ_t: Array = screen._zone_units(screen._zone_of(r, c)) if r == screen.BF_ROW else screen.sim.units_at(c, r)
	# 基地带是「一整块」：手机点到空位也应能选中该基地里任意合法目标。
	if occ_t.is_empty() and r != screen.BF_ROW:
		for bu in screen.sim.units:
			if int(bu["row"]) == r:
				occ_t.append(bu)
	if pt.has("options"):
		if not screen._options_unit_uids(pt):
			screen.hint("请在上方浮层里点选一张牌（或点「放弃选择」）")
			return true
		var opts: Array = pt.get("options", [])
		for ou in occ_t:
			var oi = opts.find(int(ou["uid"]))
			if oi < 0:
				continue
			screen._net_or_resolve_target_index(int(pt.get("side", -1)), oi)
			screen._after_target_hint(screen.sim.unit_name(ou))
			screen.render()
			return true
		screen.hint("请在上方浮层里点选一张牌（或点「放弃选择」）")
		return true
	if occ_t.is_empty():
		screen.hint("选目标：点金色描边的单位")
		return true
	for ou in occ_t:
		if screen._target_ok(ou):
			screen._net_or_resolve_target(int(pt.get("side", -1)), int(ou["uid"]))
			screen._after_target_hint(screen.sim.unit_name(ou))
			screen.render()
			return true
	screen.hint("该单位不是合法目标：请点金色描边的单位")
	return true




static func _on_cell(screen: Variant, c: int, r: int) -> void:
	if screen.replay_mode:
		return
	if screen.sim.winner != -1:
		return
	if not screen.sim.pending_damage.is_empty():
		screen.hint("先完成战斗伤害分配")
		return
	# 急速确认窗未关闭前不接受棋盘点击（遮罩通常已挡住，这里再做一层防护）。
	if screen.haste_panel != null and screen.haste_panel.visible:
		return
	if screen.blade_panel != null and screen.blade_panel.visible:
		return
	if screen.wrist_panel != null and screen.wrist_panel.visible:
		return
	if screen.morde_panel != null and screen.morde_panel.visible:
		return
	# 选目标优先于「回合/弃牌」门禁：响应窗里、甚至对手回合里点棋盘，
	# 也必须能把自己挂起的待决目标结算掉（否则点格子只会提示「现在不是你的回合」）。
	# 但真正的模态浮层（弃牌 / 选牌 / 调度）仍在操作中时让给它们。
	if screen._pending_mine(screen.sim.pending_target) and not screen.discard_pending and not screen._modal_blocking():
		if screen._open_target_picker():
			return
		if screen._resolve_pending_cell(c, r):
			return
	# 法术移动第二段（驭风而行 / 魅惑妖术等）：选落点也属于待决，
	# 必须在「是不是你的回合」门禁之前处理。否则在对手回合的响应窗里
	# 打出驭风而行后，点战场只会提示「现在不是你的回合」（2026-12-03 战报）。
	if screen._pending_mine(screen.sim.pending_target) \
			and String(screen.sim.pending_target.get("kind", "")) == "move_dest":
		var mv_pt0: Dictionary = screen.sim.pending_target
		var mv_enemy0 = bool(mv_pt0.get("enemy_move", false))
		var mv_name0: String = screen.sim.card_name(String(mv_pt0.get("cid", "")))
		if screen._net_intent("resolve_move_dest", [int(mv_pt0["side"]), c, r]):
			screen.reach.clear()
			screen.reach_attack.clear()
			screen.render()
			return
		var mv_ok0: bool = screen.sim.resolve_move_dest(int(mv_pt0["side"]), c, r)
		if mv_ok0:
			screen.hint("「%s」：单位已移动%s" % [mv_name0,
				"（横置）" if mv_enemy0 else "，并变为活跃状态"])
			screen.reach.clear()
			screen.reach_attack.clear()
		else:
			screen.hint("请点金色高亮的落点格（红=进入敌方战场开战）")
		screen.render()
		return
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	if screen.discard_pending:
		screen.hint("先完成弃牌再继续")
		return
	# 待命选中态：第二次点非待命区。
	# 法术直接施放；非待命单位继续走普通落点（成功后 _complete_play 清理）。
	if not screen.ambush_place.is_empty():
		var vs_ap: Variant = screen._view_side()
		var idx_ap: Variant = int(screen.ambush_place.get("idx", -1))
		var cid_ap: Variant = String(screen.ambush_place.get("cid", ""))
		var hand_ap: Array = screen.sim.ps[vs_ap]["hand"]
		if idx_ap < 0 or idx_ap >= hand_ap.size() or String(hand_ap[idx_ap]) != cid_ap:
			screen.ambush_place = {}
			screen.reach.clear()
			screen.reach_attack.clear()
			screen.hint("手牌已变化，已取消 [待命] 布置")
			screen.render()
			return
		if screen.sim.is_spell(cid_ap):
			screen.ambush_place = {}
			screen.reach.clear()
			screen.reach_attack.clear()
			if screen._should_offer_echo(vs_ap, cid_ap):
				screen._open_echo_choice(vs_ap, idx_ap, cid_ap)
			else:
				screen._cast_spell_from_hand(vs_ap, idx_ap, false)
			return
	if not screen.ambush_pick.is_empty():
		var rs: int = int(screen.ambush_pick["side"])
		var blocked: bool = c != screen.sim.RIFT and screen.sim.ambush_blocked_at(rs, c)
		if screen._net_intent("ambush_flip", [rs, int(screen.ambush_pick["idx"]), c]):
			screen.ambush_pick = {}
			screen.render()
			return
		var did: bool = screen.sim.ambush_flip(rs, int(screen.ambush_pick["idx"]), c)
		screen.ambush_pick = {}
		if did:
			screen.hint("反应打出完成（[待命] 翻开）")
		elif blocked:
			screen.hint("该半区被对手「诺克萨斯破坏者」压制 —— 换另一处战场")
		else:
			screen.hint("反应打出失败（格子无效或窗口已关闭）")
		screen.render()
		return
	if screen._pending_mine(screen.sim.pending_alt_play):
		if screen._net_intent("alt_play", [int(screen.sim.pending_alt_play["side"]), c]):
			screen.render()
			return
		var did2: bool = screen.sim.alt_play(int(screen.sim.pending_alt_play["side"]), c)
		screen.hint("「嚼火者」已改为打出" if did2 else "点我方基地或可增援战场完成「改为打出」，或点「取消待决」放弃")
		screen.render()
		return
	if screen.peek_play_pick and not screen.sim.pending_peek.is_empty():
		if screen._net_intent("forecast_play", [int(screen.sim.pending_peek["side"]), c]):
			screen.peek_play_pick = false
			screen.render()
			return
		var did3: bool = screen.sim.forecast_play(int(screen.sim.pending_peek["side"]), c)
		screen.peek_play_pick = false
		screen.hint("「魔腾」已从牌库顶打出" if did3 else "打出失败（格子无效或法力不足）")
		screen.render()
		return
	if screen.selected_hero:
		var hs: int = screen._view_side()
		# [急速] 英雄（卡莎等）：先弹确认窗，玩家决定是否支付额外费用。
		if screen._try_open_hero_haste_dialog(c, r):
			return
		if screen._net_active():
			hs = screen._net_local_side()
		if screen._net_intent("play_hero", [c, hs, r]):
			screen.selected_hero = false
			screen.reach.clear()
			screen.reach_attack.clear()
			screen.render()
			return
		screen.selected_hero = false
		var okh: bool = screen.sim.play_hero(c, hs, r)
		screen.reach.clear()
		screen.reach_attack.clear()
		if okh:
			if r == screen.BF_ROW:
				screen.hint("英雄已进入战场（每局一次，之后从英雄槽移除）")
			else:
				screen.hint("英雄已上场（每局一次，之后从英雄槽移除）")
			# 金克丝英雄的 on-play 弃牌同样走浮层
			if not screen.sim.pending_discard.is_empty() and int(screen.sim.pending_discard.get("side", -1)) == hs:
				screen._show_discard(int(screen.sim.pending_discard["side"]), int(screen.sim.pending_discard["count"]))
				return
		else:
			screen.hint("英雄只能打在金色高亮的位置（己方基地，或己方控制 / 开放战场），且需满足法力/符能")
		screen.render()
		return
	if screen.selected_hand >= 0:
		var hi: Variant = screen.selected_hand
		# 位置制：点基地/战场区域内任意位置都算选中该位置，落点取代表格
		var rep: Array = screen._loc_rep_cell(c, r)
		var rc = int(rep[0])
		var rr = int(rep[1])
		if not screen.reach.has("%d_%d" % [rc, rr]):
			# 放置无效时若点到的是友方单位 → 改为选中该单位（取消卡牌选择），
			# 避免出现“点单位没反应、被当成非法落点”的体验。
			var occ_u: Array = screen._zone_units(screen._zone_of(r, c)) if r == screen.BF_ROW \
				else screen.sim.units_at(c, r)
			var pick_u: Dictionary = {}
			for ou in occ_u:
				if int(ou["side"]) == screen._view_side():
					pick_u = ou
					break
			screen.ambush_place = {}
			screen.selected_hand = -1
			screen.reach.clear()
			screen.reach_attack.clear()
			if not pick_u.is_empty():
				screen._select_unit(pick_u)
				screen.render()
				return
			screen.hint("只能打在金色高亮的位置上（己方基地，或己方控制 / 开放的战场）；点其他区域可取消出牌")
			screen.render()
			return
		# [急速]：先弹确认窗，由玩家决定是否支付额外费用。
		if screen._try_open_haste_dialog(hi, rc, rr):
			return
		screen._complete_play(hi, rc, false, rr)
		return
	# 编队同时移动：点高亮的共同落点 → 所有已选单位一起进入，只开一次对决/战斗。
	if screen.selected_uids.size() > 1:
		var g_block: String = screen.sim._standard_move_block_reason()
		if g_block != "":
			screen.hint(g_block)
			screen.selected_uids.clear()
			screen.selected_uid = -1
			screen.squad_mode = false
			screen.reach.clear()
			screen.reach_attack.clear()
			screen.render()
			return
		var g_rep: Array = screen._loc_rep_cell(c, r)
		if not screen.reach.has("%d_%d" % [int(g_rep[0]), int(g_rep[1])]):
			screen.hint("请点亮起的共同落点（所有已选单位都能到达的位置）")
			screen.render()
			return
		var g_loc: Variant = screen._click_loc(c, r)
		var g_n: Variant = screen.selected_uids.size()
		var g_uids: Array = screen.selected_uids.duplicate()
		if screen._net_intent("move_group", [g_uids, g_loc]):
			screen.hint("已提交编队移动（%d 名单位）…" % g_n)
			screen.selected_uids.clear()
			screen.selected_uid = -1
			screen.squad_mode = false
			screen.reach.clear()
			screen.reach_attack.clear()
			screen.render()
			return
		if screen.sim.move_group(g_uids, g_loc):
			screen.hint("已同时移动 %d 名单位 → %s" % [g_n, screen.sim.loc_label(g_loc)])
		else:
			screen.hint("无法同时移动：请确认所有单位都未行动且都能到达该位置")
		screen.selected_uids.clear()
		screen.selected_uid = -1
		screen.squad_mode = false
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()
		return
	if screen.selected_uid >= 0:
		var m_block: String = screen.sim._standard_move_block_reason()
		if m_block != "":
			screen.hint(m_block)
			screen.selected_uid = -1
			screen.reach.clear()
			screen.reach_attack.clear()
			screen.render()
			return
		if screen._net_intent("__move", [screen.selected_uid, c, r, screen._click_loc(c, r)]):
			screen.selected_uid = -1
			screen.reach.clear()
			screen.reach_attack.clear()
			screen.render()
			return
		var before_units: Variant = screen._unit_side_snapshot()
		# 位置制：整块战场/基地都是同一个落点，直接按位置移动
		var click_loc: Variant = screen._click_loc(c, r)
		# 人类决策采集：只记录「确实在可达列表里」的移动，避免误点污染训练数据
		for t_rec in screen.sim.reachable(screen.selected_uid):
			if int(t_rec["c"]) == c and int(t_rec["r"]) == r:
				screen.sim.record_human_action(screen.sim.side, {"type": "move",
					"uid": screen.selected_uid, "c": c, "r": r})
				break
		var moved: bool = screen.sim.move_unit_loc(screen.selected_uid, click_loc)
		if not moved:
			var rep_m: Array = screen._loc_rep_cell(c, r)
			if screen.sim.move_unit(screen.selected_uid, int(rep_m[0]), int(rep_m[1])):
				moved = true
		if moved:
			# 编队模式下只选了 1 名就移动 = 普通移动，顺手退出编队模式。
			if screen.squad_mode:
				screen.squad_mode = false
				screen.selected_uids.clear()
			# 对决会同时结算双方伤害；明确报出离场数量，避免单位被摧毁时看起来像“凭空消失”。
			var lost_mine = 0
			var lost_foe = 0
			var after_units: Variant = screen._unit_side_snapshot()
			for buid in before_units.keys():
				if after_units.has(buid):
					continue
				if int(before_units[buid]) == screen._view_side():
					lost_mine += 1
				else:
					lost_foe += 1
			if lost_mine + lost_foe > 0:
				screen.hint("对决结算：你方被摧毁 %d 名 · 对方被摧毁 %d 名（伤害 ≥ 战力即摧毁，回合末承伤清零）" % [
					lost_mine, lost_foe])
			else:
				screen.hint("单位已行动（横置）· 结束回合后才会唤醒")
		else:
			if screen.sim.bf_of(c, r) < 0 and r < int(screen.sim.BF_ROW):
				# 规则 144.4：标准移动终点只有己方基地 ↔ 战场（+ [游走]）；
				# 战斗只发生在战场（190.3）→ 对面基地本来就不是合法移动/攻击目标。
				screen.hint("对面基地不是移动终点（规则 144.4：标准移动只能去己方基地或战场，[游走] 才能跨战场；战斗只发生在战场 190.3）—— 点战场与敌方单位交战")
			else:
				screen.hint("请点亮起的位置（红色=进入敌方战场开战）")
		screen.selected_uid = -1
		screen.selected_uids.clear()
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()
		return
	# 战场内的空位格 → 预设落点（下一张单位/装备卡直接打到此处）；
	# 有单位的格 → 选中单位（精确格优先，其次区域内优选我方未行动单位）。
	if r == screen.BF_ROW and screen.sim.units_at(c, r).is_empty():
		var z0: int = screen._zone_of(r, c)
		if z0 >= 0:
			screen.armed_bf = -1 if screen.armed_bf == z0 else z0
			screen.reach.clear()
			screen.reach_attack.clear()
			if screen.armed_bf >= 0:
				for zc in screen._zone_cols(z0):
					screen.reach["%d_%d" % [zc, screen.BF_ROW]] = true
				screen.hint("已预设落点：%s —— 现在点一张单位/装备卡，将直接打到此处（再点一次取消）" % [
					"战场 A" if z0 == 0 else ("战场 B" if z0 == 1 else "男爵巢穴")])
			else:
				screen.hint("已取消预设落点")
			screen.render()
			return
	var occ: Array = screen._zone_units(screen._zone_of(r, c)) if r == screen.BF_ROW else screen.sim.units_at(c, r)
	if occ.is_empty():
		screen.hint("先点一张手牌，或点我方未行动的单位")
		return
	# 同格可敌我混叠：优先选我方未行动单位；只有敌方单位时提示
	var u: Dictionary = {}
	for ou in occ:
		if int(ou["side"]) != screen._view_side():
			continue
		if u.is_empty() or (bool(u["exhausted"]) and not bool(ou["exhausted"])):
			u = ou
	if u.is_empty():
		screen.hint("该格只有对方的单位（可先出牌/移动叠到同格）")
		return
	if bool(u["exhausted"]):
		screen.hint("该单位本回合已行动（横置），下回合唤醒")
		return
	screen._select_unit(u, r)


## 战场单位卡片的点击：把「点了哪一张」精确带进来。
## 战场是「一大格」语义 —— 同区所有单位的 col 都被 place_unit 归一成同一列
## （bf0→0 / bf1→4），原路由只传 col，_on_cell 只能按区域取「第一个未行动的我方
## 单位」，于是点右边那张会选到左边那张，看起来就是「点不中」。


static func _on_bf_unit_click(screen: Variant, u: Dictionary) -> void:
	if screen.replay_mode:
		return
	# 待决选目标优先于一切选择态：点哪张就结算哪张（同区多单位时不再取第一个合法目标）。
	# move_dest 是选「落点」而不是选单位，交回 _on_cell 按可达格处理。
	# 带 options 的挑选（比港追捕者第二发 / 装配宿主 / 减益标签…）同样支持直接点卡：
	# 只要被点的这张在候选里就按候选下标结算，不必非得点浮层按钮。
	if screen._pending_mine(screen.sim.pending_target) \
			and String(screen.sim.pending_target.get("kind", "")) != "move_dest" \
			and String(screen.sim.pending_target.get("kind", "")) != "counter_target":
		# 指向选择弹窗：点单位先列出全部合法目标（设置项默认开）。
		if screen._open_target_picker():
			screen.render()
			return
		if screen._try_resolve_pending_pick(u):
			screen.render()
			return
		if not screen.sim.pending_target.has("options"):
			# 手机点选容错：点到的这张不是合法目标时，改用整块战场挑第一个合法目标，
			# 不再要求手指精确命中某张金边单位卡。
			screen._on_cell(int(u["col"]), screen.BF_ROW)
			return
	# Shift/Ctrl + 点击：把己方单位加入/移出编队（多选同时移动）。
	if screen._multi_modifier() and screen.sim.pending_target.is_empty() \
			and int(u["side"]) == screen._view_side():
		if bool(u["exhausted"]):
			screen.hint("该单位本回合已行动，不能编队移动")
			return
		screen._toggle_multi_unit(u)
		return
	# 有选中单位 / 选牌 / 待命布置 / 待命反打 / 待决流程时，仍按大格语义走原逻辑
	# （例如「选中基地单位 → 点战场 = 移动过去」）。
	if screen.selected_uid >= 0 or screen.selected_hand >= 0 or screen.selected_hero \
			or not screen.ambush_place.is_empty() or not screen.ambush_pick.is_empty() \
			or screen.peek_play_pick or screen.sim.winner != -1:
		screen._on_cell(int(u["col"]), screen.BF_ROW)
		return
	# 其余待决 / 门禁状态（响应窗、看顶、弃牌、非我方回……）统一交回原路由出提示。
	if not screen.sim.pending_target.is_empty() \
			or not screen.sim.pending_alt_play.is_empty() or screen.peek_play_pick \
			or screen.discard_pending or not screen._human_turn() \
			or (screen.haste_panel != null and screen.haste_panel.visible) \
			or (screen.blade_panel != null and screen.blade_panel.visible) \
			or (screen.wrist_panel != null and screen.wrist_panel.visible) \
			or (screen.morde_panel != null and screen.morde_panel.visible):
		screen._on_cell(int(u["col"]), screen.BF_ROW)
		return
	# 普通点击：选中被点的那一张；点敌方单位保持原提示。
	if int(u["side"]) != screen._view_side():
		screen.hint("该单位是对方的，不能选中")
		return
	if bool(u["exhausted"]):
		screen.hint("该单位本回合已行动（横置），下回合唤醒")
		return
	screen._select_unit(u, screen.BF_ROW)


## 基地单位卡片的点击：待决选目标时优先当作目标结算；
## 基地单位由 base_boxes 单独排布、不在棋盘格上，原来的 _select_unit
## 会吞掉点击，导致控潮者「选一名在其他位置的友方」点不到基地里的单位。


static func _on_base_unit_click(screen: Variant, u: Dictionary) -> void:
	if screen.replay_mode:
		return
	if screen._pending_mine(screen.sim.pending_target) \
			and String(screen.sim.pending_target.get("kind", "")) != "counter_target":
		if screen._open_target_picker():
			screen.render()
			return
		if screen._try_resolve_pending_pick(u):
			screen.render()
			return
		if not screen.sim.pending_target.has("options"):
			# 手机点选容错：点基地单位卡未命中时，改走该格目标结算。
			screen._on_cell(int(u["col"]), int(u["row"]))
			return
	# Shift/Ctrl + 点击：把己方单位加入/移出编队（多选同时移动）。
	if screen._multi_modifier() and screen.sim.pending_target.is_empty() \
			and int(u["side"]) == screen._view_side():
		if bool(u["exhausted"]):
			screen.hint("该单位本回合已行动，不能编队移动")
			return
		screen._toggle_multi_unit(u)
		return
	# 有选中单位 / 选牌 / 英雄，或待命布置进行中：点基地里的单位卡等于「点基地」——
	# 交给 _on_cell 把当前选择落到基地。否则基地单位卡会吞掉点击，
	# 「战场单位 → 点基地回基地」永远点不中（维护者 2026-11-16 反馈）。
	if screen.selected_uid >= 0 or screen.selected_hand >= 0 or screen.selected_hero \
			or not screen.ambush_place.is_empty() or not screen.ambush_pick.is_empty() \
			or screen.peek_play_pick or not screen.sim.pending_target.is_empty():
		screen._on_cell(int(u["col"]), int(u["row"]))
		return
	screen._select_unit(u)


## 多选编队：Shift/Ctrl + 点击己方单位加入/移出；手机用「编队」按钮进入 squad_mode。


static func _multi_modifier(screen: Variant) -> bool:
	return screen.squad_mode or Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL)


## 编队增减的提示口径：手机/编队模式没有修饰键，别让玩家去按 Shift。


static func _squad_mod_hint(screen: Variant) -> String:
	if screen.squad_mode or screen.DisplayFit.is_mobile():
		return "点单位增减"
	return "Shift/Ctrl 点击增减"




static func _toggle_multi_unit(screen: Variant, u: Dictionary) -> void:
	var uid = int(u["uid"])
	if screen.selected_uids.has(uid):
		screen.selected_uids.erase(uid)
	else:
		screen.selected_uids.append(uid)
	screen.selected_uid = int(screen.selected_uids[screen.selected_uids.size() - 1]) if not screen.selected_uids.is_empty() else -1
	screen.selected_hand = -1
	screen.selected_hero = false
	screen.ambush_place = {}
	screen.reach.clear()
	screen.reach_attack.clear()
	if screen.selected_uids.is_empty():
		if screen.squad_mode:
			screen.squad_mode = false
			screen.hint("编队已结束（没有选中单位）")
		else:
			screen.hint("已取消多选")
		screen.render()
		return
	var has_common: Variant = screen._refresh_squad_reach()
	if not has_common:
		screen.hint("已选 %d 名单位，但没有共同可到达的位置" % screen.selected_uids.size())
	else:
		screen.hint("已选 %d 名单位 · %s · 点高亮位置同时进入" % [
			screen.selected_uids.size(), screen._squad_mod_hint()])
	screen.render()


## 重新计算「所有已选单位的共同可达位置」并写入 reach / reach_attack。
## 返回 false = 没有任何共同落点（此时 reach 为空，点哪里都不会移动）。


static func _refresh_squad_reach(screen: Variant) -> bool:
	screen.reach.clear()
	screen.reach_attack.clear()
	if screen.selected_uids.is_empty():
		return false
	# 交集：所有已选单位都能到达的位置，才可以「同时进入」。
	var common: Dictionary = {}
	for i in range(screen.selected_uids.size()):
		var locs: Array = screen.sim.reachable_locs(int(screen.selected_uids[i]))
		if i == 0:
			for p in locs:
				common[String(p["loc"])] = true
		else:
			var keep: Dictionary = {}
			for p in locs:
				var l = String(p["loc"])
				if common.has(l):
					keep[l] = true
			common = keep
	for loc_v in common.keys():
		var loc = String(loc_v)
		if loc == screen.sim.LOC_BASE:
			for c in range(screen.W):
				if c != screen.RIFT:
					screen.reach["%d_%d" % [c, int(screen.DEPLOY[screen._view_side()])]] = true
		else:
			var bf: int = screen.sim.loc_bf(loc)
			if bf < 0:
				continue
			var atk: bool = not screen.sim.units_in_bf(1 - screen._view_side(), bf).is_empty()
			for zc in screen._zone_cols(bf):
				screen.reach["%d_%d" % [zc, screen.BF_ROW]] = true
				if atk:
					screen.reach_attack["%d_%d" % [zc, screen.BF_ROW]] = true
	return not common.is_empty()


## 「编队」按钮：进入/退出编队模式（PC 与手机共用；PC 的 Shift/Ctrl 仍保留）。


static func _squad_toggle_pressed(screen: Variant) -> void:
	if screen.squad_mode:
		screen._squad_exit()
	else:
		screen._squad_enter()




static func _squad_enter(screen: Variant) -> void:
	if not screen._human_turn() or not screen.sim.pending_target.is_empty():
		return
	screen.squad_mode = true
	# 已经在点的单位直接成为 1 号；没有选中单位时等玩家点第一张。
	if screen.selected_uid >= 0 and not screen.selected_uids.has(screen.selected_uid):
		var su: Dictionary = screen.sim.unit_by_id(screen.selected_uid)
		if not su.is_empty() and int(su["side"]) == screen._view_side() \
				and not bool(su["exhausted"]):
			screen.selected_uids.append(screen.selected_uid)
	screen.selected_hand = -1
	screen.selected_hero = false
	screen.ambush_place = {}
	if screen.selected_uids.is_empty():
		screen.selected_uid = -1
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.hint("编队模式：点未行动的己方单位加入，再点高亮位置一起移动")
	else:
		var has_common: Variant = screen._refresh_squad_reach()
		if has_common:
			screen.hint("编队模式：已选 %d 名 · 点单位增减 · 点高亮位置同时进入" % [
				screen.selected_uids.size()])
		else:
			screen.hint("编队模式：已选 %d 名，但没有共同可到达的位置" % screen.selected_uids.size())
	screen.render()




static func _squad_exit(screen: Variant) -> void:
	screen.squad_mode = false
	screen.selected_uids.clear()
	screen.selected_uid = -1
	screen.reach.clear()
	screen.reach_attack.clear()
	screen.hint("已退出编队")
	screen.render()


## 「全选同处」：把与 1 号（或当前选中）同位置的其它未行动友军一次选上。
## 基地里几个单位一起进战场的最短路径：点一个 → 编队 → 全选同处 → 点战场。


static func _squad_select_same_loc(screen: Variant) -> void:
	if not screen.squad_mode:
		return
	var anchor_uid: Variant = int(screen.selected_uids[0]) if not screen.selected_uids.is_empty() else screen.selected_uid
	if anchor_uid < 0:
		screen.hint("先点一名单位作为编队基准")
		return
	var anchor: Dictionary = screen.sim.unit_by_id(anchor_uid)
	if anchor.is_empty():
		return
	var loc: String = String(screen.sim.loc_of(anchor))
	var added = 0
	for u in screen.sim.units:
		if int(u["side"]) != screen._view_side() or bool(u["exhausted"]):
			continue
		if screen.sim.loc_of(u) != loc:
			continue
		if screen.selected_uids.has(int(u["uid"])):
			continue
		screen.selected_uids.append(int(u["uid"]))
		added += 1
	if added == 0:
		screen.hint("同处没有其它可行动单位")
		return
	screen.selected_uid = int(screen.selected_uids[screen.selected_uids.size() - 1])
	var has_common: Variant = screen._refresh_squad_reach()
	if has_common:
		screen.hint("已选 %d 名单位（全选同处 +%d）· 点高亮位置同时进入" % [
			screen.selected_uids.size(), added])
	else:
		screen.hint("已选 %d 名单位，但没有共同可到达的位置" % screen.selected_uids.size())
	screen.render()


## 选中一个友方单位并高亮可达区域（_on_cell 点击单位 / 放置重定向共用）。


static func _select_unit(screen: Variant, u: Dictionary, from_row: int = -1) -> void:
	# 编队模式下点单位 = 加入/移出编队，不能把已选编队清成单选。
	# （点战场格子也会走到这里；_on_bf_unit_click 的编队分支只覆盖卡片点击。）
	if screen.squad_mode and int(u["side"]) == screen._view_side():
		if bool(u["exhausted"]):
			screen.hint("该单位本回合已行动，不能编队移动")
			return
		screen._toggle_multi_unit(u)
		return
	screen.squad_mode = false
	screen.selected_uid = int(u["uid"])
	screen.selected_uids = [int(u["uid"])]
	screen.selected_hero = false
	screen.selected_hand = -1
	screen.reach.clear()
	screen.reach_attack.clear()
	for t in screen.sim.reachable(screen.selected_uid):
		var tc = int(t["c"])
		var tr = int(t["r"])
		# 战场可达 → 整块区域一起高亮（大格语义）；男爵巢穴只有中缝一列
		var keys: Array = ["%d_%d" % [tc, tr]]
		if tr == screen.BF_ROW and tc != screen.RIFT:
			keys = []
			for zc in screen._zone_cols(0 if tc < screen.RIFT else 1):
				keys.append("%d_%d" % [zc, tr])
		elif tr == screen.BF_ROW and tc == screen.RIFT and screen.sim.pit_active:
			keys = []
			for zc in screen._zone_cols(2):
				keys.append("%d_%d" % [zc, tr])
		for k in keys:
			screen.reach[k] = true
			if bool(t.get("attack", false)):
				screen.reach_attack[k] = true
	var cd: Dictionary = u["card"]
	var mv: int = maxi(1, int(cd.get("move", 1)))
	var r = from_row if from_row >= 0 else int(u["row"])
	var dist: int = absi(screen.BF_ROW - r)
	var turns: int = maxi(1, int(ceil(float(maxi(1, dist)) / float(mv))))
	var squad_tip = "点「编队」可多选同时移动" if screen.DisplayFit.is_mobile() \
		else "Shift/Ctrl+点击或点「编队」可编队同时移动"
	screen.hint("「%s」· 移速 %d 格/回合 · 距战场 %d 格 → 约 %d 回合抵达%s · %s" % [
		String(cd.get("name", "?")), mv, maxi(1, dist), turns,
		" · [游走] 可跨战场" if screen.sim.unit_wander_ok(u) else "", squad_tip])
	screen.render()


## 每帧安全网 v2：结算链卡死检测 —— 链非空、无任何待决/窗口/挂起时，强制推进。
## 正常流程由各结算完成点回调 _chain_tick；这里兜底漏掉回调的路径，
## 避免「法术对决尚未结算完毕」永久卡死玩家（2026-11-14 用户实测）。
## v2 要点：链尾 resolving=true 时效果早已执行，只补收尾回调 _chain_tick，
## 绝不重放效果（v1 的 _resolve_all_chain_now 会每帧重复执行 → 卡死根源）。


static func _process(screen: Variant, _delta: float) -> void:
	# 回放是只读的：不跑链看门狗、不自动结算 AI 待决、不弹弃牌窗。
	if screen.replay_mode:
		return
	# 联机客机：断线时挂重连条（自动重试 + 手动按钮）。非联机时是空转。
	screen._net_update_retry_ui()
	# AI 回合看门狗：某些收尾路径漏掉 render/重启计时器时，AI 会永久停手。
	# 只要轮到 AI、没有待决/链/信息窗，就确保 ai_timer 在跑（LLM 等待中除外）。
	if screen.sim != null and screen.sim.mode == "AI" and not screen._net_client() \
			and screen.sim._ai_side_of(screen.sim.side) \
			and String(screen.sim.phase) == "MAIN" and int(screen.sim.winner) == -1 \
			and not screen.fx_open and screen.ai_timer != null \
			and not screen.llm_waiting \
			and screen.sim.pending_damage.is_empty() \
			and screen.ai_timer.is_stopped() \
			and screen.sim.pending_target.is_empty() and screen.sim.pending_counter.is_empty() \
			and screen.sim.pending_discard.is_empty() and screen.sim.pending_peek.is_empty() \
			and screen.sim.pending_extra_cost.is_empty() and screen.sim.pending_blade_ready.is_empty() \
			and screen.sim.pending_wrist_choice.is_empty() and screen.sim.pending_morde_choice.is_empty() \
			and screen.sim.spell_chain.is_empty() and not screen._pending_chain_block():
		screen.ai_timer.start()
	# 玩家回合里的 AI 响应窗/普通待决兜底：链在结算内部把优先行动权交给 AI 时
	# 不一定再走 render()，只靠 render 里的唤醒会漏拍 → AI 窗口永远不收口，
	# 链窗停在「结算中/等待 AI」。每帧检查：当前决策方是 AI、没有玩家侧待决 → 起拍。
	if screen.sim != null and screen.sim.mode == "AI" and not screen._net_client() \
			and int(screen.sim.winner) == -1 and not screen.fx_open and screen.ai_timer != null \
			and not screen.llm_waiting \
			and screen.ai_timer.is_stopped() and not screen._pending_chain_block():
		var wake_counter: Variant = int(screen.sim.pending_counter.get("actor", -1))
		var wake_pending: Variant = int(screen.sim.pending_actor())
		if (wake_counter >= 0 and screen.sim._ai_side_of(wake_counter)) \
				or (wake_pending >= 0 and screen.sim._ai_side_of(wake_pending)):
			screen.ai_timer.start()
	# 弃牌待决的兜底入口：结算链/AI 收尾可能在 _process 里挂上 pending_discard，
	# 那一帧不一定走 render()。不在这里主动开浮层，就会出现「链窗停在结算中」。
	if screen.sim != null and screen.discard_panel != null and not screen.discard_pending \
			and not screen.sim.pending_discard.is_empty() \
			and int(screen.sim.pending_discard.get("side", -1)) == screen._view_side():
		screen._show_discard(screen._view_side(), int(screen.sim.pending_discard.get("count", 1)))
	# 选目标弹窗兜底：结算链/定时器可能在 _process 里挂出 pending_target 却没走
	# render()（链窗停在「结算中」，只剩鼠标指向线）。这里每帧补一次，指纹去重。
	if screen.sim != null and not screen.replay_mode:
		screen._auto_open_target_picker()
	if screen.target_line_layer != null and screen.sim != null:
		# 每帧重画：选目标时连线跟随鼠标；取消释放 / 待决清空时同一帧擦掉旧线。
		# （以前只在 pending_target 非空时重画，取消后最后一条线会一直留在屏幕上。）
		screen.target_line_layer.queue_redraw()
	if screen.sim != null:
		# 经验可能在结算链/对手让过后才变化，不一定走 render()；HUD 每帧同步一次，
		# 避免「德玛西亚使节」这类触发加经验后计数器仍停在旧值。
		if screen.xp_mine != null:
			screen.xp_mine.text = "经验 %d" % screen.sim.xp_of(screen._view_side())
		if screen.xp_foe != null:
			screen.xp_foe.text = "经验 %d" % screen.sim.xp_of(1 - screen._view_side())
		screen._sync_zhonya_choice()
		# 结算链状态变化 → 强制刷新链窗（避免开了窗但没按钮/没更新）。
		var sig = "%d|%d|%s|%s" % [screen.sim.spell_chain.size(), int(screen.sim.pending_counter.get("actor", -1)), String(screen.sim.pending_counter.get("phase", "")), str(screen.sim.spell_chain.size() > 0 and bool((screen.sim.spell_chain.back() as Dictionary).get("resolving", false)))]
		if sig != screen._chain_sig:
			screen._chain_sig = sig
			screen._update_chain_window()
			screen._chain_stall_tick = 0
		# 链安全网：顶项 resolving 且没有任何待决，持续 300ms 未推进 → 强制收尾。
		var chain_stuck: bool = not screen.sim.spell_chain.is_empty() and bool((screen.sim.spell_chain.back() as Dictionary).get("resolving", false)) and screen.sim.pending_target.is_empty() and screen.sim.pending_discard.is_empty() and screen.sim.pending_peek.is_empty() and screen.sim.pending_counter.is_empty() and screen.sim.pending_extra_cost.is_empty() and screen.sim.pending_blade_ready.is_empty() and screen.sim.pending_wrist_choice.is_empty() and screen.sim.pending_morde_choice.is_empty() and screen.sim.pending_echo_repeat.is_empty()
		if chain_stuck and not screen._net_client():
			var now_ms = Time.get_ticks_msec()
			if screen._chain_stall_tick == 0:
				screen._chain_stall_tick = now_ms
			elif now_ms - screen._chain_stall_tick > 300:
				screen._chain_stall_tick = 0
				screen.sim.log_line("[安全网] 结算链停滞 300ms → 强制收尾", "sys")
				screen.sim._chain_tick()
		else:
			screen._chain_stall_tick = 0
	# 结算链看门狗：链顶已标记 resolving 且没有待决选择时，主动补一次收尾，避免卡在「结算中」。
	if screen.sim != null and not screen.sim.spell_chain.is_empty():
		var top_ch: Dictionary = screen.sim.spell_chain.back()
		# 客机只是显示壳：链推进只等房主快照，不能在本端重复结算。
		if not screen._net_client() and bool(top_ch.get("resolving", false)) and screen.sim.pending_target.is_empty() and screen.sim.pending_discard.is_empty() and screen.sim.pending_peek.is_empty() and screen.sim.pending_counter.is_empty() and screen.sim.pending_extra_cost.is_empty() and screen.sim.pending_blade_ready.is_empty() and screen.sim.pending_wrist_choice.is_empty() and screen.sim.pending_morde_choice.is_empty() and screen.sim.pending_echo_repeat.is_empty():
			screen.sim._chain_tick()
		# 单位打出/移动的飞卡动画要跟着模拟即时播，不能被结算窗压后
		screen._consume_anim_fx()
		screen._heal_stuck_fx_moving()
	# AI 侧的待决选择（选目标/弃牌/看顶）：UI 不归玩家操作 → 每帧自动结算，避免结算链卡死。
	# 联机例外：对面是真人，选目标必须等对面发 resolve_target 意图，房主不能替它选。
	if screen.sim != null and not screen._net_active() \
			and not screen.sim.pending_target.is_empty() and not screen._pending_mine(screen.sim.pending_target):
		# 虚空遁地兽：先把牌库顶 2 张亮给玩家看，再亮出 AI 的选择，最后才结算。
		if screen._present_ai_peek2():
			return
		# 对手的「选择目标」也给出短暂视觉反馈：高亮目标 0.45s 再自动结算。
		var pt_ai: Dictionary = screen.sim.pending_target
		var opts_ai: Array = pt_ai.get("options", [])
		var key_ai = "%s|%d|%d" % [String(pt_ai.get("kind", "")), opts_ai.size(), int(screen.sim.turn)]
		if key_ai != screen._ai_pending_key:
			screen._ai_pending_key = key_ai
			screen._ai_pending_until = Time.get_ticks_msec() + 450
			if not opts_ai.is_empty() and typeof(opts_ai[0]) == TYPE_INT:
				screen.selected_uid = int(opts_ai[0])
				screen.render()
		if Time.get_ticks_msec() < screen._ai_pending_until:
			return
		screen.sim.auto_resolve_target(int(pt_ai.get("side", 1)))
	# 非当前视角方的待决才自动推进（热座下视角方会换边，不能写死 side 0）。
	# 联机不做这个兜底：对面是真人，弃牌/选目标必须由对面自己发意图；
	# 房主替 side 1 自动弃牌会把客机的选择吞掉（客机只能看到牌被丢掉）。
	if screen.sim != null and not screen._net_active() and not screen.sim.pending_discard.is_empty() \
			and int((screen.sim.pending_discard as Dictionary).get("side", -1)) != screen._view_side():
		screen.sim.auto_resolve_discard(int((screen.sim.pending_discard as Dictionary).get("side", 1)))
	if screen.sim != null and not screen._net_active() and not screen.sim.pending_peek.is_empty() \
			and int((screen.sim.pending_peek as Dictionary).get("side", -1)) != screen._view_side():
		screen.sim.auto_resolve_peek(int((screen.sim.pending_peek as Dictionary).get("side", 1)))
	if screen.sim == null or screen.sim.winner != -1 or not screen.sim.ui_reactions:
		return
	if screen.sim.spell_chain.is_empty() or not screen.sim.pending_counter.is_empty():
		return
	var pendings_busy: bool = (
		not screen.sim.pending_target.is_empty() or not screen.sim.pending_peek.is_empty()
		or not screen.sim.pending_discard.is_empty() or not screen.sim.pending_repeat_exec.is_empty()
		or not screen.sim.pending_alt_play.is_empty() or not screen.sim.pending_trash_replay.is_empty()
		or not screen.sim.pending_extra_cost.is_empty()
		or (screen.sim.pending_echo_repeat != null and not screen.sim.pending_echo_repeat.is_empty())
	)
	if pendings_busy:
		if screen.sim.mode == "AI" and screen._ai_side_pending():
			screen.sim._auto_resolve_pending()
			screen.render()
		return
	# fx_open 不再拦截：结算弹窗只是信息展示（玩家稍后确认），
	# 链推进在其下方继续，否则法术会永远卡在弹窗背后（_dbg_stuck3 实证）。
	if screen._net_client():
		return
	var net_top: Dictionary = screen.sim.spell_chain.back()
	if bool(net_top.get("resolving", false)):
		screen.sim._chain_tick()  # 补上漏掉的收尾回调（弹出该项 + 340 后续判定）
	else:
		screen.sim._resolve_all_chain_now()  # 尾项尚未分发：正常分发一次
	screen.render()

## 是否存在 AI 侧的待决（玩家回合中 AI 响应法术留下的目标选择等）


static func _ai_side_pending(screen: Variant) -> bool:
	# 腕豪待确认永远是真人决策（AI 侧在引擎内直接判定），AI 不得越过它自动推进。
	if not screen.sim.pending_wrist_choice.is_empty():
		return false
	for pd in [screen.sim.pending_target, screen.sim.pending_discard, screen.sim.pending_peek,
			screen.sim.pending_repeat_exec, screen.sim.pending_alt_play, screen.sim.pending_trash_replay,
			screen.sim.pending_echo_repeat, screen.sim.pending_blade_ready, screen.sim.pending_extra_cost,
			screen.sim.pending_damage]:
		var d: Dictionary = pd
		if d.is_empty():
			continue
		if screen.sim._ai_side_of(int(d.get("side", -1))):
			return true
	return false

## ---------- 悔步（撤销上一步） ----------
## 复用战报快照：每个「稳定状态」一帧。悔步 = 回到上一帧我方稳定决策点，
## 并丢弃被撤销分支的战报快照 / 日志 / 视觉事件。

