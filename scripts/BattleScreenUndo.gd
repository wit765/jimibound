extends RefCounted
## BattleScreenUndo（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _undo_target_index(screen: Variant) -> int:
	if screen.sim == null or screen.replay_snapshots.size() < 2:
		return -1
	var vs: Variant = screen._view_side()
	var human: Array = []
	for i in range(screen.replay_snapshots.size()):
		var s: Dictionary = screen.replay_snapshots[i]
		if int(s.get("side", -1)) != vs:
			continue
		if String(s.get("phase", "")) != "MAIN":
			continue
		var st: Dictionary = (s.get("state", {}) as Dictionary)
		if int(st.get("winner", -1)) != -1:
			continue
		human.append(i)
	if human.size() < 2:
		return -1
	# 最新一帧我方快照 = 当前状态；撤销目标是它前面那一帧。
	var idx = int(human[human.size() - 2])
	# 两帧之间没有任何战报推进 → 实际上没有动作可撤。
	if int((screen.replay_snapshots[idx] as Dictionary).get("log_index", 0)) \
			>= (screen.sim.battle_log as Array).size():
		return -1
	return idx




static func _undo_available(screen: Variant) -> bool:
	if screen.sim == null or screen.replay_mode or screen.sim.winner != -1:
		return false
	if String(screen.sim.phase) != "MAIN":
		return false
	if screen.discard_pending or screen.fx_open or not screen.sim.pending_damage.is_empty():
		return false
	if not screen.haste_pending.is_empty() or not screen.ambush_pick.is_empty() or screen.peek_play_pick:
		return false
	if screen.drag_active or not screen.drag_pending.is_empty():
		return false
	# 战报/规则等阅读浮层打开时不抢 Ctrl+Z（菜单本身除外：菜单里就是悔步入口）。
	if screen.info_overlay != null and screen.info_overlay.visible:
		return false
	if screen.sim.mode == "AI" and screen.sim._ai_side_of(screen.sim.side):
		return false
	if not screen._sim_stable() or screen._pending_chain_block():
		return false
	return screen._undo_target_index() >= 0




static func _refresh_undo_btns(screen: Variant) -> void:
	var ok: Variant = screen._undo_available()
	if screen.undo_btn != null:
		screen.undo_btn.disabled = not ok
	if screen.menu_undo_btn != null:
		screen.menu_undo_btn.disabled = not ok




static func _undo_last_action(screen: Variant) -> void:
	if screen.replay_mode:
		return
	screen._toggle_menu(false)
	if screen.sim == null or screen.sim.winner != -1:
		screen.hint("对局已结束，不能悔步")
		return
	if not screen._undo_available():
		screen.hint("当前不能悔步：请先处理完选择/结算，或已经没有上一步")
		return
	var idx: Variant = screen._undo_target_index()
	if idx < 0:
		screen.hint("没有可悔的步")
		return
	var snap: Dictionary = screen.replay_snapshots[idx]
	screen._apply_undo_snapshot(idx, snap)
	var label = String(snap.get("label", "")).strip_edges()
	screen.hint("已悔步%s" % (("：回到「%s」" % label) if label != "" else "，回到上一步"))




static func _apply_undo_snapshot(screen: Variant, idx: int, snap: Dictionary) -> void:
	# 停掉所有计时器 / 飞卡动画 / 浮层，避免“撤销后 AI 或旧动画继续跑”。
	if screen.ai_timer != null:
		screen.ai_timer.stop()
	if screen.prompt_timer != null:
		screen.prompt_timer.stop()
	if screen.key_pass_timer != null:
		screen.key_pass_timer.stop()
	screen._fx_reset()
	screen._close_target_picker()
	screen._reset_haste_dialog()
	for p in [screen.info_overlay, screen.pick_panel, screen.discard_panel, screen.peek_panel, screen.counter_panel,
			screen.damage_panel, screen.sb_panel, screen.mulligan_panel, screen.echo_choice_panel, screen.blade_panel,
			screen.wrist_panel, screen.morde_panel, screen.win_overlay, screen.menu_pop, screen.menu_dismiss]:
		if p != null:
			(p as Control).visible = false
	screen.discard_pending = false
	# 引擎状态回滚（restore_snapshot 会清空所有待决/结算链）。
	screen.sim.restore_snapshot(snap.get("state", {}))
	screen.sim.rng.state = int(snap.get("rng_state", screen.sim.rng.state))
	# 战报日志截断到该帧；视觉事件日志同步截断，导出的复盘不会带上被撤销的分支。
	var full_log: Array = (screen.sim.battle_log as Array).duplicate(true)
	var upto = clampi(int(snap.get("log_index", full_log.size())), 0, full_log.size())
	screen.sim.battle_log = full_log.slice(0, upto)
	screen.sim.lines = (screen.sim.battle_log as Array).slice(maxi(0, screen.sim.battle_log.size() - 240))
	var fx_upto = int(snap.get("fx_seq", 0))
	var kept_fx: Array = []
	for e in (screen.sim.fx_journal as Array):
		if int((e as Dictionary).get("seq", 0)) <= fx_upto:
			kept_fx.append(e)
	screen.sim.fx_journal = kept_fx
	screen.sim.fx_seq = fx_upto
	screen.sim.fx_queue = []
	# 快照历史截断：被撤销的那一段不能再出现在复盘/下一次悔步里。
	screen.replay_snapshots = screen.replay_snapshots.slice(0, idx + 1)
	screen._last_log_index = (screen.sim.battle_log as Array).size()
	screen._last_fx_seq = fx_upto
	screen._snap_sig = screen.sim.snapshot_signature()
	# UI 选择态复位。
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_uids.clear()
	screen.ambush_place = {}
	screen.reach.clear()
	screen.reach_attack.clear()
	screen.drag_pending = {}
	screen.drag_active = false
	screen.drag_idx = -1
	screen.drag_cid = ""
	screen._unit_prev_pos.clear()
	# 悔步会回退战力：清空基线，下一帧只重建不飘字，避免把"撤销"误报成战力变化。
	screen._might_sim_ref = null
	screen._might_prev.clear()
	screen._cancel_long_press()
	screen.win_shown = false
	# 悔步后回合号可能倒退：让下一次稳定渲染重新写自动存档，避免存档停在旧分支。
	screen._last_saved_turn = -1
	screen._sync_scrim()
	screen.render()




static func _end_turn_pressed(screen: Variant) -> void:
	if screen.replay_mode:
		return
	# 联机：只能结束自己的回合，客机不能替房主过回合。
	if screen._net_active() and int(screen.sim.side) != screen._net_local_side():
		screen.hint("现在不是你的回合")
		return
	if not screen.manual_pay_pending.is_empty():
		screen.hint("先完成或取消「手动回费」浮层，再结束回合")
		return
	if screen.fx_open or not screen.sim.pending_extra_cost.is_empty() or screen._pending_chain_block():
		return
	screen.armed_bf = -1
	if screen.sim.phase != "MAIN" or screen.sim.winner != -1:
		return
	if screen.discard_pending:
		screen.hint("先完成弃牌再继续")
		return
	if not screen.sim.pending_damage.is_empty():
		screen.hint("先完成战斗伤害分配（点单位选择先打谁）")
		return
	if screen._pending_mine(screen.sim.pending_target) or screen._pending_mine(screen.sim.pending_alt_play) \
			or not screen.sim.pending_peek.is_empty() or not screen.ambush_pick.is_empty() or screen.peek_play_pick \
			or not screen.sim.pending_extra_cost.is_empty() or screen._pending_chain_block():
		screen.hint("先结算/取消当前待决效果（或点「取消待决」）")
		return
	if screen.sim.mode == "AI" and screen.sim._ai_side_of(screen.sim.side):
		screen.hint("AI 主阶段进行中")
		return
	# 结算链/响应窗没收口就换边：链窗的 actor 会变成「上一方」，之后没人能点「让过」。
	if not screen.sim.spell_chain.is_empty() or not screen.sim.pending_counter.is_empty() \
			or not screen.sim.pending_combat_showdown.is_empty():
		screen.hint("先完成当前结算链响应（点「让过」）再结束回合")
		return
	screen.ai_timer.stop()
	screen.ambush_place = {}
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen._reset_haste_dialog()
	screen.reach.clear()
	if screen._net_intent("end_turn", []):
		return
	if screen.sim.mode != "AI" or screen.sim.side == 0:
		screen.sim.record_human_action(screen._view_side(), {"type": "end"})
	screen.sim.end_turn()
	screen._after_turn()




static func _auto_step(screen: Variant) -> void:
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return
	if screen.discard_pending:
		screen.hint("先完成弃牌再继续")
		return
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen.reach.clear()
	var a: Dictionary = screen.sim.plan_action(screen.sim.side)
	var kind: String = screen.sim.apply_action(a)
	screen.render()
	if kind == "end":
		screen._after_turn()
	else:
		screen.hint("代走一步完成（快速验证玩法节奏）")




static func _toggle_mode(screen: Variant) -> void:
	if screen.discard_pending:
		screen.hint("先完成弃牌再继续")
		return
	screen.ai_timer.stop()
	# 快速切换恢复默认口径：AI = side 1 接管；热座 = 两侧人类。
	if screen.sim.mode == "AI":
		screen.sim.mode = "hotseat"
		screen.sim.ai_sides = [false, false]
	else:
		screen.sim.mode = "AI"
		screen.sim.ai_sides = [false, true]
	screen.hint("对手切换为：" + ("AI" if screen.sim.mode == "AI" else "纯自对弈"))
	screen.render()
	screen._after_turn()


## AI 接管：把任意一侧交给 AI / 收回人类。联机客机发意图由房主改。


static func _toggle_ai_takeover(screen: Variant, side: int) -> void:
	screen._toggle_menu(false)
	if screen.sim == null:
		return
	screen._ensure_ai_sides()
	var on: bool = not screen.sim._ai_side_of(side)
	if screen._net_client():
		if screen._net_intent("set_ai_takeover", [side, on]):
			screen.hint("已请求房主：side %d %s" % [side, "交给 AI" if on else "收回人类"])
		return
	screen._apply_ai_takeover(side, on)




static func _ensure_ai_sides(screen: Variant) -> void:
	if screen.sim == null:
		return
	if screen.sim.ai_sides.size() != 2:
		screen.sim.ai_sides = [false, true] if screen.sim.mode == "AI" else [false, false]




static func _apply_ai_takeover(screen: Variant, side: int, on: bool) -> void:
	screen._ensure_ai_sides()
	screen.sim.ai_sides[side] = on
	var any_ai: Variant = bool(screen.sim.ai_sides[0]) or bool(screen.sim.ai_sides[1])
	screen.sim.mode = "AI" if any_ai else "hotseat"
	screen.sim.ai_both_sides = false
	screen.ai_timer.stop()
	# 切回人类侧时，清掉可能残留的 AI 展示窗。
	if not any_ai and screen.ai_reveal_panel != null:
		screen.ai_reveal_timer.stop()
		screen.ai_reveal_stage = 0
		screen.ai_reveal_panel.visible = false
	screen.hint("side %d：%s" % [side, "AI 接管" if on else "收回人类"])
	screen.render()
	screen._after_turn()


## 默认系列切换：换战场 / AI 预构筑 / 符文美术来源。
## 构筑卡牌已全系列混用，自建卡组与传奇身份跟着走，不丢弃。


static func _toggle_pool(screen: Variant) -> void:
	var pools: Variant = screen.CardDB.available_pools()
	if pools.size() < 2:
		screen.hint("只有一个可用系列")
		return
	var cur: Variant = String(screen.bundle.get("pool", "OGN"))
	var idx = pools.find(cur)
	var nxt = String(pools[(idx + 1) % pools.size()])
	screen.ai_timer.stop()
	screen._fx_reset()
	if screen.discard_pending:
		screen.discard_panel.visible = false
		screen.discard_pending = false
	var kept_custom: Variant = screen.AppState.use_custom
	# 旧存档可能没有 legend_id：锁定当前传奇身份，切系列后卡组仍然合法
	if kept_custom and screen.AppState.legend_id == "":
		screen.AppState.legend_id = screen.DeckStore.default_legend_id(screen.bundle)
	screen.AppState.pool_id = nxt
	screen.bundle = screen._bundle_for_state()
	screen.seed_value = screen._new_seed()
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen._reset_haste_dialog()
	screen.echo_selected = false
	screen.ambush_pick = {}
	screen.peek_play_pick = false
	screen.reach.clear()
	screen.win_shown = false
	screen.info_overlay.visible = false
	var setup_sw: Variant = screen.AppState.battle_setup()
	setup_sw["defer_deal"] = true
	screen.sim = screen.BattleSim.new(screen.bundle, screen.seed_value, setup_sw)
	screen.sim.ui_reactions = true
	screen.sim.finished.connect(screen._on_finished)
	screen._attach_audio(screen.sim)
	screen._begin_replay_recording(setup_sw)
	screen._record_replay_snapshot("开局")
	screen.render()
	screen._maybe_sideboard_then_mulligan()
	var tail = "（自建卡组与传奇继续沿用）" if kept_custom else ""
	screen.hint("已切换到默认系列 %s（%s）%s" % [nxt, String((screen.sim.meta.get("set_name", ""))), tail])




static func _back_to_menu(screen: Variant) -> void:
	screen.ai_timer.stop()
	if screen.ai_reveal_timer != null:
		screen.ai_reveal_timer.stop()
	screen.ai_reveal_stage = 0
	# 回开始页时同步当前卡池与模式，开始页据此恢复选择。
	# 自建卡组保存在原默认系列下；对局中切过系列也要回到原系列，才能恢复卡组列表。
	screen.AppState.pool_id = screen.DeckStore.ALL_POOL
	screen.AppState.mode = screen.sim.mode
	screen.get_tree().change_scene_to_file("res://scenes/Start.tscn")




static func _new_game_pressed(screen: Variant) -> void:
	if screen.replay_mode:
		screen._replay_exit()
		return
	# 专用服务器：重赛必须双方同意，由服务器统一重开；不能本地各开一局。
	if screen._net_client() and screen._net_is_dedicated():
		screen._net_request_rematch()
		return
	screen.ai_timer.stop()
	if screen.ai_reveal_timer != null:
		screen.ai_reveal_timer.stop()
	screen.ai_reveal_stage = 0
	if screen.ai_reveal_panel != null:
		screen.ai_reveal_panel.visible = false
	screen._fx_reset()
	screen._end_victory_cine()
	if screen.discard_pending:
		screen.discard_panel.visible = false
		screen.discard_pending = false
	screen.seed_value = screen._new_seed()
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen._reset_haste_dialog()
	screen.echo_selected = false
	screen.ambush_pick = {}
	screen.peek_play_pick = false
	screen.reach.clear()
	screen.win_shown = false
	screen.info_overlay.visible = false
	var keep_mode: String = String(screen.sim.mode) if screen.sim != null else "AI"
	var setup: Variant = screen._pregame_setup(screen.AppState.battle_setup())
	setup["mode"] = keep_mode
	screen.sim = screen.BattleSim.new(screen.bundle, screen.seed_value, setup)
	screen.sim.ui_reactions = true
	screen.sim.finished.connect(screen._on_finished)
	screen._attach_audio(screen.sim)
	screen._begin_replay_recording(setup)
	screen._record_replay_snapshot("开局")
	screen.render()
	screen._maybe_sideboard_then_mulligan()




static func _after_turn(screen: Variant) -> void:
	screen.render()
	if screen.sim.phase != "MAIN":
		return
	if screen.sim.mode == "AI" and not screen._net_client() and screen.sim._ai_side_of(screen.sim.side) and screen.sim.winner == -1:
		screen.ai_timer.start()
	elif screen.sim.mode == "hotseat" and screen.sim.winner == -1:
		# 自对弈：一方结束回合就直接交到另一方——视角/手牌/可操作侧都已按 sim.side 切好。
		screen.hint("轮到玩家 %d：点手牌 → 点基地 / 战场出牌  ·  点棋子 → 点亮的落点移动" % (int(screen.sim.side) + 1))
	else:
		screen.hint("点手牌 → 点基地 / 战场出牌（可叠放）  ·  点棋子 → 点亮起的位置移动")




static func _ai_tick(screen: Variant) -> void:
	if screen.replay_mode or screen._net_client():
		return
	# Claude 档正在等异步响应：这一拍什么都不做，回调回来会重启 ai_timer。
	if screen.llm_waiting:
		return
	# AI 展示窗（虚空遁地兽）计时中：等展示/亮选择的计时器走完再继续。
	if screen.ai_reveal_stage > 0:
		return
	# 结算呈现弹窗期间完全冻结 AI：击杀/回响还没被玩家确认，不许继续往下走。
	# 确认按钮清空队列后会自行重启 timer，这里不重排、也不 render（避免弹窗闪烁）。
	# 额外费用浮层同理：玩家还没决定，AI 不得抢跑。
	if screen.fx_open or not screen.sim.pending_extra_cost.is_empty() or screen._pending_chain_block():
		return
	# 2026-12-01：支付偏好浮层（pending_payment）必须单独收口。
	# 它不在 _ai_side_pending 的列表里，漏掉的话：PPO/BC 档出牌时引擎先挂
	# pending_payment 选支付方案，本拍 apply_action 返回 "pending" 牌没打出；
	# 下一拍这里认不出、又走 plan_action → 再挂浮层……死循环。
	# 表现就是战报「AI 决策：打出单位X」反复出现、手牌/战场却纹丝不动。
	# 2026-12-02：必须排在 pending_counter 之前——响应窗里的反应牌也可能挂支付方案，
	# 两窗同时存在时若先走响应窗，payment 永远没人收，表现为「等待 AI 响应…」卡死。
	if not screen.sim.pending_payment.is_empty():
		var pp_side: Variant = int(screen.sim.pending_payment.get("side", -1))
		if pp_side >= 0 and screen.sim._ai_side_of(pp_side):
			# 先让 PPO/BC 钩子选支付方案；钩子拒答（权重缺该决策点）时
			# _ai_cycle_decide 不碰 payment，必须显式兜底收口，否则死循环。
			screen.sim._ai_cycle_decide(pp_side)
			if not screen.sim.pending_payment.is_empty():
				screen.sim._auto_resolve_pending()
		else:
			screen.sim._auto_resolve_pending()
		screen.render()
		return
	# 反制/结算响应窗（pending_counter）：必须在「当前是不是 AI 的回合」门槛之前处理。
	# AI 的响应窗常出现在**玩家回合**——玩家出牌上链后，结算链把优先行动权交给 AI
	# （例如「大副」触发技能进入结算链）。此时 sim.side 还是玩家，下面那道
	# 「_ai_side_of(sim.side)」门槛会直接 return，AI 永远不响应，链窗停在
	# 「等待 AI 响应…」卡死（2026-12-01 维护者截图）。
	# 窗口 actor 是 AI → 这一拍跑掉策略决策；是玩家 → AI 停手，等玩家点让过。
	if not screen.sim.pending_counter.is_empty():
		var pc_actor: Variant = int(screen.sim.pending_counter.get("actor", -1))
		if pc_actor >= 0 and screen.sim._ai_side_of(pc_actor):
			screen.sim._ai_cycle_decide(pc_actor)
			# 同一拍决策后可能留下 AI 侧支付/选目标待决（[灵便] 装备贴附等），
			# 必须显式收口，否则窗口关了但 pending 悬着——下一拍门槛又不对口，卡死。
			if screen.sim.winner == -1 and screen.sim.pending_counter.is_empty() and screen.sim._ai_side_pending():
				screen.sim._auto_resolve_pending()
			# 任何仍是 AI 的待决都续节拍；不能只在「窗口仍非空」时重排。
			if screen.sim.winner == -1 and (not screen.sim.pending_counter.is_empty() \
					or not screen.sim.pending_payment.is_empty() or screen.sim._ai_side_pending()
					or not screen.sim.spell_chain.is_empty()):
				screen.ai_timer.start()
		screen.render()
		return
	# 玩家回合里也会出现「AI 侧待决」：玩家进攻触发 Showdown（AI 守方要分配伤害）、
	# AI 伏击/反应牌选目标、AI 侧弃牌/看顶等。这类待决没有 counter 窗口包着，
	# 若被下面那道「是不是 AI 的回合」门槛挡住，就永远没人收口。
	# 2026-12-02 维护者战报（battle_20261202_200011）：你 6 战力进攻 → 守方 AI 4 战力
	# → 「AI：请分配战斗伤害（4 点）」→ 画面停在结算前，结束回合也点不动。
	# 这里按 pending_actor() 只看「当前该谁做决定」：是 AI 就交给 _auto_resolve_pending
	# （内部优先走 BC/PPO 钩子，拒答再走启发式默认序），玩家侧待决一律不碰。
	var pend_side: int = int(screen.sim.pending_actor())
	if pend_side >= 0 and screen.sim._ai_side_of(pend_side):
		if screen._present_ai_peek2():
			return
		screen.sim._auto_resolve_pending()
		screen.render()
		# 收口后如果还挂着 AI 侧待决（例如两段分配的第二段）就续一拍；
		# 清干净了则**不要 return**：AI 自己回合要继续走 plan_action，
		# 玩家回合由下面的门槛自然 return（2026-12-02 verify_ai_takeover 回归）。
		var pa2: int = int(screen.sim.pending_actor())
		if screen.sim.winner == -1 and pa2 >= 0 and screen.sim._ai_side_of(pa2):
			if screen.ai_timer != null and screen.ai_timer.is_stopped() and not screen._pending_chain_block():
				screen.ai_timer.start()
			return
	if screen.sim.winner != -1 or not screen.sim._ai_side_of(screen.sim.side) or screen.sim.mode != "AI" or screen.sim.phase != "MAIN":
		screen.render()
		return
	# 玩家侧有待决（选目标 / 弃牌 / 看顶 / 额外费用 / 待命 / 重播 / 刀锋舞者）→ AI 停手等玩家。
	# 不能只检查弃牌/看顶：apply_action 的自动收决会把玩家的「选目标」一起结算掉。
	if not screen.sim.pending_target.is_empty() or not screen.sim.pending_peek.is_empty() \
			or not screen.sim.pending_discard.is_empty() or not screen.sim.pending_extra_cost.is_empty() \
			or not screen.sim.pending_alt_play.is_empty() or not screen.sim.pending_trash_replay.is_empty() \
			or not screen.sim.pending_repeat_exec.is_empty() or not screen.sim.pending_blade_ready.is_empty() \
			or not screen.sim.pending_wrist_choice.is_empty() \
			or not screen.sim.pending_morde_choice.is_empty():
		if screen._ai_side_pending():
			if screen._present_ai_peek2():
				return
			screen.sim._auto_resolve_pending()
			screen.render()
		return
	# AI 自己还挂着待决（选目标 / 回响 / 刀锋舞者等）→ 先自动收口，
	# 不在半途状态上继续 plan_action。
	if screen._ai_side_pending():
		if screen._present_ai_peek2():
			return
		screen.sim._auto_resolve_pending()
		screen.render()
		return
	# 进攻触发把 showdown 挂起了（pending_attack）→ 必须收尾，否则战斗/计分停摆。
	if not screen.sim.pending_attack.is_empty():
		screen.sim._auto_resolve_pending()
		screen.render()
		return
	# 人类正在分配战斗伤害 / 战斗对决已挂起 → AI 必须等玩家，不能 end_turn 跳过战斗
	# （2026-11-21 战报：AI 移动进攻 → 玩家待分配伤害 → AI 下一拍直接结束回合）。
	if not screen.sim.pending_damage.is_empty() or not screen.sim.pending_combat_showdown.is_empty():
		screen.render()
		return
	# Claude 档：异步发请求，主线程立刻返回；响应回调里再落子。
	if String(screen.sim.ai_strength_for(screen.sim.side)) == "claude":
		screen._request_claude_action(screen.sim.side)
		return
	screen._ai_apply_planned(screen.sim.side)


## AI 侧虚空遁地兽（挖机）传奇：展示牌库顶 2 张 → 亮出 AI 的选择 → 才结算。
## 返回 true = 已由展示窗接管，调用方本轮不要再自动结算。


static func _present_ai_peek2(screen: Variant) -> bool:
	if screen.sim == null or screen.replay_mode or screen.ai_reveal_panel == null or screen._net_client():
		return false
	var pt: Dictionary = screen.sim.pending_target
	if screen.sim.mode != "AI" or String(pt.get("kind", "")) != "peek2" \
			or not screen.sim._ai_side_of(int(pt.get("side", -1))):
		return false
	if screen.ai_reveal_stage != 0:
		return true
	screen.ai_reveal_cards = (pt.get("cards", []) as Array).duplicate()
	if screen.ai_reveal_cards.is_empty():
		# 兼容旧待决结构：从 option_actions 里还原两张展示牌。
		for a in (pt.get("option_actions", []) as Array):
			var d: Dictionary = a
			if String(d.get("type", "")) == "peek2_play":
				for k in ["cid", "other"]:
					var cid = String(d.get(k, ""))
					if cid != "" and not screen.ai_reveal_cards.has(cid):
						screen.ai_reveal_cards.append(cid)
			elif String(d.get("type", "")) == "peek2_skip":
				for c in (d.get("cards", []) as Array):
					var cs = String(c)
					if cs != "" and not screen.ai_reveal_cards.has(cs):
						screen.ai_reveal_cards.append(cs)
	if screen.ai_reveal_cards.is_empty():
		return false
	# AI 的选择 = 待决里的第一个动作（auto_resolve_target 同样取 index 0）。
	screen.ai_reveal_pick_cid = ""
	screen.ai_reveal_pick_text = "不打出 → 两张全部回收到牌库底"
	var acts: Array = pt.get("option_actions", [])
	if not acts.is_empty():
		var a0: Dictionary = acts[0]
		if String(a0.get("type", "")) == "peek2_play":
			screen.ai_reveal_pick_cid = String(a0.get("cid", ""))
			screen.ai_reveal_pick_text = "放逐并打出「%s」" % screen.sim.card_name(screen.ai_reveal_pick_cid)
	screen.ai_reveal_stage = 1
	screen.ai_reveal_title.text = "虚空遁地兽 · 展示牌库顶 %d 张" % screen.ai_reveal_cards.size()
	screen.ai_reveal_hint.text = "挖机正在查看牌库顶…"
	screen._fill_ai_reveal_cards(false)
	screen.ai_reveal_panel.visible = true
	screen.ai_reveal_timer.start(screen.AI_REVEAL_SHOW_SEC)
	screen.render()
	return true




static func _fill_ai_reveal_cards(screen: Variant, chosen: bool) -> void:
	for ch in screen.ai_reveal_box.get_children():
		screen.ai_reveal_box.remove_child(ch)
		ch.queue_free()
	for cid_v in screen.ai_reveal_cards:
		var cid = String(cid_v)
		var v = VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		var tex = TextureRect.new()
		tex.texture = screen._tex(cid)
		tex.custom_minimum_size = Vector2(120, 168)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var is_pick: bool = chosen and cid == screen.ai_reveal_pick_cid
		if is_pick:
			tex.modulate = Color(1.0, 0.92, 0.55)
		v.add_child(tex)
		var nm: Variant = screen._label(screen.sim.card_name(cid) + ("  ← 挖机选择" if is_pick else ""),
			11, screen.C_GOLD if is_pick else screen.C_TEXT)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nm.custom_minimum_size = Vector2(120, 0)
		v.add_child(nm)
		screen.ai_reveal_box.add_child(v)




static func _on_ai_reveal_timeout(screen: Variant) -> void:
	if screen.ai_reveal_stage == 1:
		# 亮牌 1.25s → 标出 AI 的选择，再给 1s 让玩家看清。
		screen.ai_reveal_stage = 2
		screen._fill_ai_reveal_cards(true)
		screen.ai_reveal_hint.text = "挖机选择：%s" % screen.ai_reveal_pick_text
		screen.ai_reveal_timer.start(screen.AI_REVEAL_PICK_SEC)
		return
	if screen.ai_reveal_stage == 2:
		screen.ai_reveal_stage = 0
		screen.ai_reveal_timer.stop()
		screen.ai_reveal_panel.visible = false
		if screen.sim != null and not screen.sim.pending_target.is_empty() \
				and String(screen.sim.pending_target.get("kind", "")) == "peek2":
			screen.sim.auto_resolve_target(int(screen.sim.pending_target.get("side", 1)))
		screen.render()
		if screen.sim != null and screen.sim.mode == "AI" and not screen._net_client() \
				and screen.sim._ai_side_of(screen.sim.side) \
				and screen.sim.winner == -1 and screen.ai_timer != null:
			screen.ai_timer.start()






static func _on_finished(screen: Variant, who: int) -> void:
	if screen.win_shown:
		return
	screen.win_shown = true
	screen.BattleSave.clear()
	# 胜负演出按「本端视角」：联机客机是 side 1，赢了要播 victory 而不是 defeat。
	var me: Variant = screen._view_side() if screen.sim != null else 0
	screen._cue("victory" if who == me else "defeat", {"who": who})
	screen.ai_timer.stop()
	screen.render()
	# 终局先收掉所有待决 / 结算链 / 结算呈现浮层：它们 z 高于结算窗，
	# 否则会在手机上盖住胜利弹窗。sim 瞬态延后一帧清（见函数注释）。
	screen._victory_clear_board_ui()
	screen.call_deferred("_victory_clear_sim_transients")
	# 胜利演出编排（维护者 2026-11-24 三段式拍板）：
	#   ① 奥义演出（照片全屏做旧 + 震屏 + 字幕）≈1.35s → 0.3s 淡出回战斗界面；
	#   ② 弹结算窗；③ 金涟最后从奖杯涌出。两项在设置里各自可关。
	var delay_win = 0.0
	var fx_play = false
	var fx_delay = 0.0
	if who == me and not screen.DisplayFit.is_headless():
		# 两项都过一遍「动画与特效总闸」：总闸关 = 获胜后直接进结算弹窗。
		if screen.AppState.victory_cine_on():
			screen._play_victory_cine()
			delay_win = 1.65          # 1.35 演出 + 0.3 淡出，回战斗界面后弹窗
			fx_play = screen.AppState.victory_fx_on()
			fx_delay = delay_win + 0.3   # 弹窗落定后金涟再起
		elif screen.AppState.victory_fx_on():
			screen._play_victory_fx()
	if fx_play and fx_delay > 0.0:
		var tfx = screen.create_tween()
		tfx.tween_interval(fx_delay)
		tfx.tween_callback(screen._play_victory_fx)
	if delay_win > 0.0:
		var tw = screen.create_tween()
		tw.tween_interval(delay_win)
		tw.tween_callback(func() -> void: screen._show_win(who))
	else:
		screen._show_win(who)


## 胜负已分：把所有待决 / 结算链 / 结算呈现浮层收掉，只留结算窗。
## 只动 UI，不动 sim；sim 的瞬态由 _victory_clear_sim_transients() 延后一帧清，
## 避免在 finished 信号的同步结算栈里改掉调用方还在读的 pending_*。


static func _victory_clear_board_ui(screen: Variant) -> void:
	screen.ai_timer.stop()
	if screen.ai_reveal_timer != null:
		screen.ai_reveal_timer.stop()
	if screen.fx_auto_timer != null:
		screen.fx_auto_timer.stop()
	screen.fx_open = false
	if screen.fx_panel != null:
		screen.fx_panel.visible = false
	if screen.fx_box != null:
		for ch in screen.fx_box.get_children():
			screen.fx_box.remove_child(ch)
			ch.queue_free()
	screen._hide_fx_glow()
	for p in [screen.chain_win, screen.target_picker_panel, screen.mulligan_panel, screen.discard_panel, screen.peek_panel,
			screen.pick_panel, screen.multi_pick_panel, screen.haste_panel, screen.echo_choice_panel, screen.blade_panel,
			screen.wrist_panel, screen.morde_panel, screen.counter_panel, screen.manual_pay_panel, screen.damage_panel, screen.zhonya_panel,
			screen.ai_reveal_panel, screen.info_overlay, screen.sb_panel, screen.menu_pop, screen.menu_dismiss]:
		if p != null and is_instance_valid(p):
			(p as CanvasItem).visible = false
	if screen.target_picker_scrim != null:
		screen.target_picker_scrim.visible = false
	if screen.manual_pay_scrim != null:
		screen.manual_pay_scrim.visible = false
	screen._close_card_preview()
	screen._close_leave_dialog()
	screen._net_clear_wait_layer()
	screen._net_clear_lobby_layer()
	if screen._net_retry_bar != null:
		screen._net_retry_bar.visible = false
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen.reach.clear()
	screen.reach_attack.clear()
	screen.ambush_place = {}
	screen.drag_active = false
	screen.drag_pending = {}
	screen.drag_idx = -1
	screen.drag_cid = ""
	screen.drag_standby = false
	screen._clear_drag_visuals()
	screen._sync_scrim()


## finished 信号已经返回、结算栈退出后再清 sim 的瞬态；保留 battle_log / 分数。


static func _victory_clear_sim_transients(screen: Variant) -> void:
	if screen.sim == null or int(screen.sim.winner) == -1:
		return
	screen.sim.clear_transients_for_victory()


## 专用胜负弹窗：大字徽记 + 超大比分 + 四项统计卡片。


static func _show_win(screen: Variant, who: int) -> void:
	if screen.win_overlay == null:
		screen._show_info("🏆 对局结束", "", true)
		return
	# 奥义演出/延迟期间可能又有浮层被拉起，弹结算窗前再收一次。
	screen._victory_clear_board_ui()
	# 结算窗永远以「本端玩家」为「你」：联机客机是 side 1，不能显示成房主的比分。
	var me: Variant = screen._view_side()
	var mine_p: Dictionary = screen.sim.ps[me]
	var foe_p: Dictionary = screen.sim.ps[1 - me]
	var my_score = int(mine_p["score"])
	var foe_score = int(foe_p["score"])
	var won = who == me
	screen.win_badge.text = "胜利" if won else "落败"
	screen.win_badge.add_theme_color_override("font_color", screen.C_GOLD_HI if won else screen.C_VERMILION)
	screen.win_trophy.modulate = Color.WHITE if won else Color(0.46, 0.52, 0.64, 0.90)
	screen.win_score.text = "你 %d  :  %d 对手" % [my_score, foe_score]
	# 统计卡片：每项一个大数字 + 一行小标题，替代原来挤成一行的文字。
	for ch in screen.win_stat_grid.get_children():
		screen.win_stat_grid.remove_child(ch)
		ch.queue_free()
	# 结算页只显示本端玩家个人数据。全局 stat_* 是双方合计，
	# 直接拿来展示会出现「据守+征服 > 自己比分」的穿帮（二者之和恰好是全场比分）。
	var mine: Dictionary = screen.sim.stat_side[me] if screen.sim.stat_side.size() > me else {}
	var stats = [
		["对决", int(mine.get("showdowns", 0))], ["据守", int(mine.get("holds", 0))],
		["征服", int(mine.get("conquers", 0))], ["传奇触发", int(mine.get("legend_draws", 0))],
	]
	for st in stats:
		var card = PanelContainer.new()
		card.custom_minimum_size = Vector2(165, 92)   # 4列×165 + 3间距×10 = 690，撑满弹窗内宽
		card.add_theme_stylebox_override("panel",
			screen._sb(Color(0.09, 0.14, 0.23, 0.92), Color(0.62, 0.76, 0.95, 0.28), 1, 8))
		var cv = VBoxContainer.new()
		cv.add_theme_constant_override("separation", 2)
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(cv)
		var num: Variant = screen._label(str(st[1]), 30, screen.C_GOLD_HI)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(num)
		var cap: Variant = screen._label(str(st[0]), 14, screen.C_MUTED)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(cap)
		screen.win_stat_grid.add_child(card)
	screen.win_overlay.visible = true
	screen._sync_scrim()




static func _hide_win(screen: Variant) -> void:
	if screen.win_overlay != null:
		screen.win_overlay.visible = false
	screen._end_victory_cine()
	screen._sync_scrim()


## 从胜利弹窗切到完整战报回溯（复用原 info_overlay 的分段/导出设施）。


static func _win_view_report(screen: Variant) -> void:
	screen._hide_win()
	screen._show_log()   # 实时战报入口（不依赖导出生成的 last_report_md）


## 胜利特效「金涟·收束」：单圈柔光涟漪从弹窗顶部的双龙奖杯涌出扩散 + 少量金色微尘上浮。
## 美术口径见 jimibound-胜利特效美术规格.md：加法混合、一次播放不循环、
## 生命周期 ≤1.7s、全屏闪光 0 次；维护者 2026-11-24 改口——涟漪中心对准奖杯、
## 层级提到弹窗(100)之上，金环从奖杯"涌出"扫过弹窗，ADD 柔光加色不遮文字。
## 胜利特效的发射中心：优先取奖杯控件的实际布局（弹窗边距 / 奖杯尺寸调整后不再漂移）。
## 弹窗尚未显示时退回构建公式：奖杯是 VBox 首个子项，顶部内容边距 18 + 半高 70。


static func _win_fx_center(screen: Variant) -> Vector2:
	if screen.win_trophy != null and is_instance_valid(screen.win_trophy) \
			and screen.win_trophy.is_visible_in_tree() and screen.win_trophy.size.y > 0.0:
		# VictoryInkFx / VictoryGoldFx 是 BattleScreen 的 Node2D 子节点，
		# 用局部坐标。get_global_rect() 是画布/视口坐标：手机安全区把
		# BattleScreen 整体居中后，直接拿全局中心会让特效用在奖杯右侧。
		var global_center: Variant = screen.win_trophy.get_global_rect().get_center()
		return screen.get_global_transform_with_canvas().affine_inverse() * global_center
	return Vector2(screen._gcx(760.0) + 380.0, (screen.DESIGN_H - 676.0) * 0.5 + 18.0 + 70.0)




static func _play_victory_fx(screen: Variant) -> void:
	# 设置门禁（总闸 / 胜利特效开关）：关闭时什么都不挂。
	if not screen.AppState.victory_fx_on():
		return
	if screen.victory_fx_layer != null and is_instance_valid(screen.victory_fx_layer):
		screen.victory_fx_layer.queue_free()
		screen.victory_fx_layer = null
	# 中心对准弹窗顶部的双龙奖杯（取实际布局，避免边距改动后特效偏到奖杯下方）。
	var center: Variant = screen._win_fx_center()
	# 样式分流（设置「个性化」页）：两种特效都是自成一体的节点，
	# 生命周期/层级/清理口径一致，弹窗与奥义演出都不用知道。
	if screen.AppState.victory_fx_style == screen.AppState.VICTORY_FX_INK:
		# 冲击帧：整屏盖满 + 从奖杯向外扩散 + 收尾镀金成金屑。
		var ink_fx: Node2D = preload("res://scripts/VictoryInkFx.gd").new()
		ink_fx.set("center", center)
		ink_fx.z_index = 105
		screen.add_child(ink_fx)
		screen.victory_fx_layer = ink_fx
		# 金涟合并进来：同一中心、同一时刻起扩，挂在冲击帧里面当金色冲击波；
		# 冲击帧收掉时它跟着一起销毁（z 相对 +1，压在冲击帧之上）。
		var ring: Node2D = preload("res://scripts/VictoryGoldFx.gd").new()
		ring.set("center", center)
		ring.set("reach", 780.0)
		ring.z_index = 1
		ink_fx.add_child(ring)
		return
	# 金涟单独：中心奖杯、半径 640，与原口径一致。
	var gold: Node2D = preload("res://scripts/VictoryGoldFx.gd").new()
	gold.set("center", center)
	gold.z_index = 105
	screen.add_child(gold)
	screen.victory_fx_layer = gold


## 胜利奥义演出「忍界宣言·收束」（维护者 2026-11-24 拍板，样式同 skill
## fade-caption-poster：照片/画面正常、整体做旧颗粒、底部羽化黑垫字幕）：
##   1) 全屏奥义背景图渐入（AppState.VICTORY_PHOTO_DEFAULT，当前 victory_photo_v1，
##      z=98 压在弹窗之下）；
##   2) 做旧滤镜渐入（降饱和/灰黄/噪点/暗角，z=103）；
##   3) 1.2s 轻微震屏（振幅 ~7px 衰减）+ 底部羽化黑垫字幕（z=106，白字清晰）；
##   4) 1.35s 后整层 0.3s 淡出，退回战斗界面——弹窗与金涟由 _on_finished 接续。
## 设置项 AppState.victory_cine=false 时整段跳过；关弹窗/开新局立即清理。


static func _play_victory_cine(screen: Variant) -> void:
	# 设置门禁（总闸 / 奥义演出开关）：关闭时整段跳过。
	if not screen.AppState.victory_cine_on():
		return
	screen._end_victory_cine(true)
	var layer = Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 103
	screen.add_child(layer)
	screen.cine_layer = layer

	# 奥义图要铺到「整窗」而不是 16:9 舞台：宽屏手机舞台两侧多出来的画布会漏出战斗界面。
	# 先垫一整块纯黑，再让奥义图按比例完整显示（KEEP_ASPECT_CENTERED）——
	# 图片放不满的两侧由黑底托住，不会再漏出战场。
	var wr: Variant = screen.DisplayFit.window_rect_local(screen)
	var black = ColorRect.new()
	black.position = wr.position
	black.size = wr.size
	black.color = Color(0, 0, 0, 1)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	black.z_index = -6
	layer.add_child(black)

	# 奥义图全屏背景：设置抽屉「导入奥义图」优先（AppState.victory_photo_texture），
	# 缺省回退内置 S15 夺冠噤声照（1920x1371）。
	# z_index=-5（层内相对）→ 有效 z=98，压在结算弹窗(100)之下、战斗画面之上：
	# 演出期间整屏是奥义图，弹窗 1.35s 后入场时浮在照片上，背景氛围不中断。
	var photo = TextureRect.new()
	photo.texture = screen.AppState.victory_photo_texture()
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo.position = wr.position
	photo.size = wr.size
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	photo.z_index = -5
	photo.modulate.a = 0.0
	layer.add_child(photo)
	var tp = screen.create_tween()
	tp.tween_property(photo, "modulate:a", 1.0, 0.2)

	# 做旧滤镜：整窗 ColorRect 采样背屏加色，strength 0→1 渐入 0.35s。
	var grade = ColorRect.new()
	grade.position = wr.position
	grade.size = wr.size
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh = Shader.new()
	sh.code = screen.CINE_GRADE_SHADER
	var mat = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("strength", 0.0)
	grade.material = mat
	layer.add_child(grade)
	screen.cine_grade = grade
	var tg = screen.create_tween()
	tg.tween_property(mat, "shader_parameter/strength", 1.0, 0.35)

	# 轻微震屏 1.2s：振幅 7px 线性衰减，频率 ~11.5Hz（维护者 2026-11-24 拍板调高），结束后精确归位。
	# 设置「震屏」关闭：演出保留滤镜与字幕，只是不抖（对晕动症友好）。
	var origin = screen.position
	if screen.AppState.fx_shake_on():
		var ts = screen.create_tween()
		ts.tween_method(screen._cine_shake_step.bind(origin), 0.0, 1.0, 1.2)

	# 底部字幕条：羽化黑垫贴图 + 白字（带细描边），0.5s 延迟淡入；文案设置里可自定义。
	var band = TextureRect.new()
	band.texture = load("res://assets/ui/fx/cine_band.png")
	band.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	band.stretch_mode = TextureRect.STRETCH_SCALE
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.position = Vector2((screen.DESIGN_W - 1240.0) * 0.5, screen.DESIGN_H - 208.0)
	band.size = Vector2(1240, 218)
	band.modulate.a = 0.0
	layer.add_child(band)
	var capt: Variant = screen._label(screen.AppState.victory_caption, 46, Color(0.96, 0.96, 0.94))
	capt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	capt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	capt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	capt.add_theme_constant_override("outline_size", 6)
	capt.size = Vector2(1240, 218)
	capt.position = band.position
	capt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(capt)
	screen.cine_capt = capt
	var tc = screen.create_tween()
	tc.tween_interval(0.5)
	tc.tween_property(band, "modulate:a", 1.0, 0.45)

	# 演出生命周期：1.35s（震屏 1.2s 走完 + 字幕停留一拍）后整层 0.3s 淡出，
	# 退回战斗界面；弹窗与金涟由 _on_finished 按 delay_win/fx_delay 接续。
	var life = screen.create_tween()
	life.tween_interval(1.35)
	life.tween_callback(screen._end_victory_cine)


## 震屏插值：t∈[0,1]，双频正弦扰动 + 振幅线性衰减到 0，终点精确复位 origin。
## 时长 1.2s（维护者拍板），频率：88/74 rad ÷ 1.2s ≈ 11.7/9.8Hz（与上轮调高后的手感一致）。


static func _cine_shake_step(screen: Variant, t: float, origin: Vector2) -> void:
	var amp = 7.0 * (1.0 - t)
	screen.position = origin + Vector2(sin(t * 88.0), cos(t * 74.0)) * amp


## 结束奥义演出：instant=true 直接销毁（换局/重播入口），否则整层 0.3s 淡出
## （滤镜+照片+字幕一起退场，露出底下战斗画面）。


static func _end_victory_cine(screen: Variant, instant: bool = false) -> void:
	var layer: Variant = screen.cine_layer
	screen.cine_layer = null
	screen.cine_grade = null
	screen.cine_capt = null
	if layer == null or not is_instance_valid(layer):
		return
	if instant or screen.DisplayFit.is_headless():
		layer.queue_free()
		return
	var tf = screen.create_tween()
	tf.tween_property(layer, "modulate:a", 0.0, 0.3)
	tf.tween_callback(func() -> void:
		if is_instance_valid(layer):
			layer.queue_free())


## 弃牌特效「碎笺入篓」：手牌化作缩小的卡背，沿抛物线飞向该侧弃牌堆，
## 落点散一簇米金微尘后淡出。与胜利「金涟·收束」同源但克制——无涟漪环、
## 无全屏闪光、单次 ≤0.9s、最多 4 张错峰、层级压在弹窗与胜利特效之下。
## 美术口径：飞行主体用卡背原色（不染色），微尘复用胜利特效同款贴图低透明度，
## 保证跨特效风格一致；「舍弃」语义 ≠「胜利」，故不用浓金与扩散环。


static func _deck_center(screen: Variant, side: int) -> Vector2:
	var node: Control = screen.pile_deck_img if side == screen._view_side() else screen.foe_pile_deck_img
	if node != null and is_instance_valid(node):
		var r = node.get_global_rect()
		if r.size.x > 1.0 and r.size.y > 1.0:
			return r.get_center()
	if side == screen._view_side():
		return Vector2(screen.PILE_X + screen.PILE_W * 0.5, screen.PILE_Y + screen.PILE_H * 0.5)
	return Vector2(10.0 + screen.CARD_SMALL_W * 0.5, 146.0 + screen.CARD_SMALL_H * 0.5)


## 递归找挂了 gear_uid 的装备卡（基地装备 / 战场 [部署] 装备）。


static func _find_gear_visual(screen: Variant, n: Node, uid: int) -> Control:
	if n is Control and n.has_meta("gear_uid") \
			and int(n.get_meta("gear_uid", -1)) == uid:
		return n
	for ch in n.get_children():
		var hit: Variant = screen._find_gear_visual(ch, uid)
		if hit != null:
			return hit
	return null


## 铁砧装备卡在屏幕上的真实中心（本地坐标）；找不到返回哨兵。


static func _gear_visual_center(screen: Variant, uid: int) -> Vector2:
	if uid < 0:
		return Vector2(-1.0e9, -1.0e9)
	var roots: Array = [screen.gear_box, screen.foe_gear_box]
	roots.append_array(screen.bf_boxes)
	for root in roots:
		if root == null or not is_instance_valid(root):
			continue
		var node: Variant = screen._find_gear_visual(root as Node, uid)
		if node == null:
			continue
		var r = node.get_global_rect()
		if r.size.x > 1.0 and r.size.y > 1.0:
			return r.get_center()
	return Vector2(-1.0e9, -1.0e9)


## 符刃铁砧：牌库顶被放逐 → 牌面从抽牌堆位置飞出，落到铁砧装备位上。
## 优先读 cue 的 anvil_uid，找不到时回落到棋盘中央（旧行为）。


static func _play_banish_from_deck_fx(screen: Variant, side: int, cid: String, anvil_uid: int = -1) -> void:
	if screen.sim == null or not screen.is_inside_tree() or screen.DisplayFit.is_headless():
		return
	# 设置「战斗特效」关闭：放逐照常结算，只是不播飞卡 / 短闪 / 「放逐」字。
	if not screen.AppState.fx_battle_on():
		return
	var tex: Texture2D = screen._tex(cid)
	if tex == null:
		tex = screen.TEX_CARDBACK_DECK
	if tex == null:
		return
	var from: Variant = screen._deck_center(side)
	var to: Variant = Vector2(screen.DESIGN_W * 0.5, screen.DESIGN_H * 0.42)
	var found = false
	if anvil_uid >= 0:
		var gp: Variant = screen._gear_visual_center(anvil_uid)
		if gp.x < -1.0e8:
			# 打出触发的 cue 可能早于本帧的装备卡渲染；等一帧再找。
			await screen.get_tree().process_frame
			gp = screen._gear_visual_center(anvil_uid)
		if gp.x > -1.0e8:
			to = gp
			found = true
	var size: Variant = Vector2(screen.CARD_SMALL_W * 0.92, screen.CARD_SMALL_H * 0.92)
	var layer = Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 17
	screen.add_child(layer)
	var card = TextureRect.new()
	card.texture = tex
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.size = size
	card.pivot_offset = size * 0.5
	card.position = from - size * 0.5
	card.scale = Vector2(0.55, 0.55)
	card.modulate = Color(1, 1, 1, 0.0)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(card)
	var dist = from.distance_to(to)
	var ctrl = Vector2(lerpf(from.x, to.x, 0.5), minf(from.y, to.y) - clampf(dist * 0.12, 24.0, 70.0))
	var p0 = from - size * 0.5
	var p2 = to - size * 0.5
	var dur = 0.32
	var tw = screen.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.08)
	tw.tween_method(func(t: float) -> void:
		var u = 1.0 - t
		card.position = u * u * p0 + 2.0 * u * t * ctrl + t * t * p2,
		0.0, 1.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "scale", Vector2(0.86, 0.86), dur) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 0.0, 0.16)
	tw.tween_callback(card.queue_free)
	# 落点金色短闪 +「放逐」提示：与弃牌落点微尘同贴图，但更克制。
	var mote_tex: Texture2D = load("res://assets/ui/fx/fx_victory_mote_v1_alpha.png")
	if mote_tex != null:
		var flash = Sprite2D.new()
		flash.texture = mote_tex
		var mat = CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		flash.material = mat
		flash.position = to
		flash.scale = Vector2(1.1, 1.1)
		flash.modulate = Color(1.0, 0.88, 0.58, 0.0)
		layer.add_child(flash)
		var ft = screen.create_tween()
		ft.tween_interval(dur + 0.04)
		ft.tween_property(flash, "modulate:a", 0.5, 0.06)
		ft.tween_property(flash, "modulate:a", 0.0, 0.20)
		ft.parallel().tween_property(flash, "scale", Vector2(1.7, 1.7), 0.24)
		ft.tween_callback(flash.queue_free)
	var tag = Label.new()
	tag.text = "放逐"
	tag.add_theme_font_size_override("font_size", 20)
	tag.add_theme_color_override("font_color", screen.C_GOLD)
	tag.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	tag.add_theme_constant_override("shadow_offset_x", 0)
	tag.add_theme_constant_override("shadow_offset_y", 2)
	tag.position = to + Vector2(-22.0, 34.0)
	tag.modulate.a = 0.0
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(tag)
	var tt = screen.create_tween()
	tt.tween_interval(dur * 0.55)
	tt.tween_property(tag, "modulate:a", 1.0, 0.10)
	tt.tween_interval(0.22)
	tt.tween_property(tag, "modulate:a", 0.0, 0.18)
	tt.tween_callback(tag.queue_free)
	var life = screen.create_tween()
	life.tween_interval(dur + 0.65)
	life.tween_callback(func() -> void:
		if is_instance_valid(layer):
			layer.queue_free())




static func _play_discard_fx(screen: Variant, side: int, count: int) -> void:
	if screen.sim == null or screen.pile_trash_img == null:
		return
	# 设置「战斗特效」关闭：弃牌照常进堆，只是不播飞卡与落点微尘。
	if not screen.AppState.fx_battle_on():
		return
	var n = clampi(count, 1, 4)
	var from: Variant = screen._hand_fan_center(side)
	var to: Variant = screen._trash_center(side)
	if from.distance_to(to) < 12.0:
		return
	var layer = Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 16   # 飞卡层(15)之上，弹窗(100)/胜利特效(95)之下
	screen.add_child(layer)
	var tex_mote: Texture2D = load("res://assets/ui/fx/fx_victory_mote_v1_alpha.png")
	var size: Variant = Vector2(screen.CARD_SMALL_W * 0.78, screen.CARD_SMALL_H * 0.78)
	var rng = RandomNumberGenerator.new()
	rng.seed = 20261124 + side * 97 + screen.sim.turn
	var dist = from.distance_to(to)
	var arc = clampf(dist * 0.16, 20.0, 90.0)
	var ctrl = Vector2(lerpf(from.x, to.x, 0.5), lerpf(from.y, to.y, 0.5) - arc)
	var p0 = from - size * 0.5
	var p2 = to - size * 0.5
	var dur = clampf(0.24 + dist / 2600.0, 0.26, 0.42)
	for i in range(n):
		var bit = TextureRect.new()
		bit.texture = screen.TEX_CARDBACK_BF
		bit.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bit.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		bit.size = size
		bit.pivot_offset = size * 0.5
		bit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bit.position = p0
		bit.rotation = deg_to_rad(rng.randf_range(-12.0, 12.0))
		bit.modulate.a = 0.0
		layer.add_child(bit)
		var delay = float(i) * 0.06
		var tw = screen.create_tween()
		tw.tween_interval(delay)
		tw.tween_property(bit, "modulate:a", 1.0, 0.08)
		tw.tween_method(func(t: float) -> void:
			var u = 1.0 - t
			bit.position = u * u * p0 + 2.0 * u * t * ctrl + t * t * p2,
			0.0, 1.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(bit, "rotation", 0.0, dur)
		tw.chain().tween_callback(func() -> void:
			screen._discard_land_dust(to, layer, tex_mote, rng)
			bit.queue_free())
	# 整层自毁：最后一张起飞延迟 + 飞行时长 + 落点微尘 + 缓冲
	var life = screen.create_tween()
	life.tween_interval(float(n) * 0.06 + dur + 0.7)
	life.tween_callback(func() -> void:
		if is_instance_valid(layer):
			layer.queue_free())


## 弃牌落点微尘：3 粒淡金光点向外轻扬后淡出，复用胜利特效贴图保持风格同源。
## 只清理自己生成的光点，不碰同一 layer 里仍在飞行的其它纸片。


static func _discard_land_dust(screen: Variant, at: Vector2, layer: Control, tex: Texture2D,
		rng: RandomNumberGenerator) -> void:
	if tex == null or not is_instance_valid(layer):
		return
	var motes: Array[Sprite2D] = []
	# 落点中心一次极淡暖白短闪：给「弃入」明确的落点反馈（不闪屏）。
	# alpha 的淡入/淡出拆成两条**时间不重叠**的 tween：同一属性并行写会互相覆盖。
	var flash = Sprite2D.new()
	flash.texture = tex
	var fm = CanvasItemMaterial.new()
	fm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	flash.material = fm
	flash.position = at
	flash.scale = Vector2(0.9, 0.9)
	flash.modulate = Color(1.0, 0.92, 0.72, 0.0)
	layer.add_child(flash)
	motes.append(flash)
	var tf = screen.create_tween()
	tf.tween_property(flash, "modulate:a", 0.34, 0.06)
	tf.tween_property(flash, "modulate:a", 0.0, 0.16)
	var tfs = screen.create_tween()
	tfs.tween_property(flash, "scale", Vector2(1.4, 1.4), 0.22) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in range(3):
		var m = Sprite2D.new()
		m.texture = tex
		var mat = CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		m.material = mat
		# 三粒按固定角度均分再抖动，避免随机扎堆成一团亮斑
		var ang = TAU * float(i) / 3.0 + rng.randf_range(-0.4, 0.4)
		var rad = rng.randf_range(14.0, 26.0)
		var start = at + Vector2(cos(ang), sin(ang)) * rad
		m.position = start
		var sc = rng.randf_range(0.5, 0.8)
		m.scale = Vector2(sc, sc)
		m.modulate = Color(1.0, 0.9, 0.62, 0.0)
		layer.add_child(m)
		motes.append(m)
		var peak = rng.randf_range(0.55, 0.8)
		var tw_in = screen.create_tween()
		tw_in.tween_property(m, "modulate:a", peak, 0.08)
		var tw_out = screen.create_tween()
		tw_out.tween_interval(0.14)
		tw_out.tween_property(m, "modulate:a", 0.0, 0.32)
		var tw_move = screen.create_tween()
		tw_move.tween_property(m, "position:y", start.y - rng.randf_range(40.0, 70.0), 0.54) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# 0.7s 后统一销毁微尘（只清自己生成的光点，不碰同 layer 里仍在飞的纸片）
	var cleanup = screen.create_tween()
	cleanup.tween_interval(0.7)
	cleanup.tween_callback(func() -> void:
		for m in motes:
			if is_instance_valid(m):
				m.queue_free())


## 弃牌堆落点：优先取运行时节点 rect 中心（布局改动不用同步改特效），常量兜底。


static func _trash_center(screen: Variant, side: int) -> Vector2:
	# 下方弃牌堆属于当前视角方；对手的在左上。
	var node: Control = screen.pile_trash_img if side == screen._view_side() else screen.foe_pile_trash_img
	if node != null and is_instance_valid(node):
		var r = node.get_global_rect()
		if r.size.x > 1.0 and r.size.y > 1.0:
			return r.get_center()
	if side == screen._view_side():
		return Vector2(screen.PILE_X + screen.PILE_W + 8.0 + screen.PILE_W * 0.5, screen.PILE_Y + screen.PILE_H * 0.5)
	return Vector2(102.0 + screen.CARD_SMALL_W * 0.5, 146.0 + screen.CARD_SMALL_H * 0.5)


## 加分特效「积分流光·拾级」：得分从旧分跃到新分时，一串暖金光点沿阶梯轨
## 从旧分节点爬升到新分节点，落点在节点炸开一小簇金尘 + 短闪。
## 与胜利「金涟」、弃牌「碎笺」同源——复用同一张微尘贴图、ADD 混合，但更克制：
## 无涟漪环、无全屏闪光、单次 ≤0.8s、层级压在弹窗与胜利之下。
## 挂载 score_up cue（普通得分/额外得分/burnout 全路径），headless 不播。


static func _play_score_up_fx(screen: Variant, side: int, new_score: int) -> void:
	if not screen.is_inside_tree():
		return
	# 设置「战斗特效」关闭：分数照常刷新，只是不播流光 / 冲击环 / +1。
	if not screen.AppState.fx_battle_on():
		return
	var to_i: Variant = clampi(new_score, 0, screen.RAIL_GOAL)
	var from_i: Variant = clampi(new_score - 1, 0, screen.RAIL_GOAL)
	var flip = side == 1
	var rail_x: Variant = screen.RAIL_LEFT_X if side == 0 else screen.RAIL_X
	var from: Variant = screen._rail_pt(rail_x, from_i, flip)
	var to: Variant = screen._rail_pt(rail_x, to_i, flip)
	var tex: Texture2D = load("res://assets/ui/fx/fx_victory_mote_v1_alpha.png")
	if tex == null:
		return
	var layer = Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 17   # 弃牌层(16)之上，弹窗(100)/胜利(95)之下
	screen.add_child(layer)
	# 阵营色：我方蓝、对手朱砂；光点主体仍是暖金，只用阵营色微调，避免抢节点本身的颜色语义
	var col: Color = screen.C_P0 if side == 0 else screen.C_P1
	var gold = Color(1.0, 0.88, 0.58)
	var tint = gold.lerp(col, 0.26)
	var rng = RandomNumberGenerator.new()
	rng.seed = 20261124 + side * 131 + new_score * 17
	# 0) 得分节点冲击环：金/阵营色的圆环从节点向外扩散，立刻读成「拿到分了」。
	var ring = Sprite2D.new()
	ring.texture = screen.TEX_SCORE_RING
	var rmat = CanvasItemMaterial.new()
	rmat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	ring.material = rmat
	ring.position = to
	ring.scale = Vector2(0.35, 0.35)
	ring.modulate = Color(gold.r, gold.g, gold.b, 0.0)
	ring.z_index = 1
	layer.add_child(ring)
	var rtw = screen.create_tween()
	rtw.tween_property(ring, "modulate:a", 0.85, 0.06)
	rtw.parallel().tween_property(ring, "scale", Vector2(2.4, 2.4), 0.46) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rtw.tween_property(ring, "modulate:a", 0.0, 0.18)
	rtw.tween_callback(ring.queue_free)
	# 0b) 大号「+1」：从节点上方弹出、上浮淡出，手机端也能一眼看到。
	var plus = Label.new()
	plus.text = "+1"
	plus.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(34))
	plus.add_theme_color_override("font_color", gold)
	plus.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	plus.add_theme_constant_override("outline_size", 6)
	plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plus.size = Vector2(100.0, 48.0)
	plus.pivot_offset = plus.size * 0.5
	plus.position = to + Vector2(-50.0, -58.0)
	plus.scale = Vector2(0.55, 0.55)
	plus.modulate.a = 0.0
	plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plus.z_index = 2
	layer.add_child(plus)
	var ptw = screen.create_tween()
	ptw.tween_property(plus, "modulate:a", 1.0, 0.06)
	ptw.parallel().tween_property(plus, "scale", Vector2(1.15, 1.15), 0.16) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	ptw.tween_property(plus, "position", plus.position + Vector2(0, -26), 0.42) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	ptw.parallel().tween_property(plus, "modulate:a", 0.0, 0.34)
	ptw.tween_callback(plus.queue_free)
	# 1) 沿轨道爬升的光点串：9 粒依次起飞，走轻微上拱弧线，越靠后越大
	var n = 9
	var dist = from.distance_to(to)
	var arc = clampf(dist * 0.22, 10.0, 40.0)
	var ctrl = Vector2(lerpf(from.x, to.x, 0.5), lerpf(from.y, to.y, 0.5) - arc)
	var travel = 0.42
	for i in range(n):
		var m = Sprite2D.new()
		m.texture = tex
		var mat = CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		m.material = mat
		var sc = lerpf(0.34, 0.52, float(i) / float(maxi(n - 1, 1)))
		m.scale = Vector2(sc, sc)
		m.modulate = Color(tint.r, tint.g, tint.b, 0.0)
		layer.add_child(m)
		var delay = float(i) * 0.045
		var tw = screen.create_tween()
		tw.tween_interval(delay)
		tw.tween_property(m, "modulate:a", 0.7, 0.07)
		tw.tween_method(func(t: float) -> void:
				var u = 1.0 - t
				m.position = u * u * from + 2.0 * u * t * ctrl + t * t * to,
			0.0, 1.0, travel).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(m, "modulate:a", 0.0, 0.16)
	# 2) 落点小爆发：短闪 + 4 粒金尘向外轻扬
	var land = screen.create_tween()
	land.tween_interval(travel + float(n) * 0.045 - 0.02)
	land.tween_callback(func() -> void:
		screen._score_land_burst(to, layer, tex, tint, rng))
	# 整层自毁：光点串时长 + 落点爆发 + 缓冲
	var life = screen.create_tween()
	life.tween_interval(float(n) * 0.045 + travel + 0.85)
	life.tween_callback(func() -> void:
		if is_instance_valid(layer):
			layer.queue_free())


## 加分落点爆发：一次暖金短闪 + 4 粒金尘向外轻扬，复用胜利贴图保持风格同源。
## alpha 淡入/淡出拆成不重叠的两条 tween，避免同属性并行写互相覆盖（与弃牌同口径）。


static func _score_land_burst(screen: Variant, at: Vector2, layer: Control, tex: Texture2D,
		tint: Color, rng: RandomNumberGenerator) -> void:
	if not is_instance_valid(layer):
		return
	var motes: Array[Sprite2D] = []
	var flash = Sprite2D.new()
	flash.texture = tex
	var fm = CanvasItemMaterial.new()
	fm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	flash.material = fm
	flash.position = at
	flash.scale = Vector2(0.7, 0.7)
	flash.modulate = Color(tint.r, tint.g, tint.b, 0.0)
	layer.add_child(flash)
	motes.append(flash)
	var tf = screen.create_tween()
	tf.tween_property(flash, "modulate:a", 0.5, 0.05)
	tf.tween_property(flash, "modulate:a", 0.0, 0.18)
	var tfs = screen.create_tween()
	tfs.tween_property(flash, "scale", Vector2(1.35, 1.35), 0.23) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in range(4):
		var m = Sprite2D.new()
		m.texture = tex
		var mat = CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		m.material = mat
		var ang = TAU * float(i) / 4.0 + rng.randf_range(-0.3, 0.3)
		var rad = rng.randf_range(10.0, 18.0)
		var start = at + Vector2(cos(ang), sin(ang)) * rad
		m.position = start
		var sc = rng.randf_range(0.42, 0.62)
		m.scale = Vector2(sc, sc)
		m.modulate = Color(tint.r, tint.g, tint.b, 0.0)
		layer.add_child(m)
		motes.append(m)
		var tw_in = screen.create_tween()
		tw_in.tween_property(m, "modulate:a", rng.randf_range(0.55, 0.8), 0.06)
		var tw_out = screen.create_tween()
		tw_out.tween_interval(0.12)
		tw_out.tween_property(m, "modulate:a", 0.0, 0.32)
		var tw_move = screen.create_tween()
		tw_move.tween_property(m, "position",
			start + Vector2(cos(ang), sin(ang)) * rng.randf_range(16.0, 28.0),
			0.48).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var cleanup = screen.create_tween()
	cleanup.tween_interval(0.62)
	cleanup.tween_callback(func() -> void:
		for m in motes:
			if is_instance_valid(m):
				m.queue_free())


## 安卓返回键 / 关闭请求：对局中二次确认，确认后保留存档并回主界面。


static func request_back(screen: Variant) -> void:
	if screen.replay_mode or screen.sim == null or int(screen.sim.winner) != -1:
		screen._leave_to_start()
		return
	if screen.leave_panel != null and is_instance_valid(screen.leave_panel) and screen.leave_panel.visible:
		# 返回键在确认框上 = 关闭确认框，继续对局。
		screen._close_leave_dialog()
		return
	screen._confirm_leave_battle()




static func _confirm_leave_battle(screen: Variant) -> void:
	if screen.leave_panel != null and is_instance_valid(screen.leave_panel):
		return
	var wr: Rect2 = screen.DisplayFit.window_rect_local(screen)
	screen.leave_scrim = ColorRect.new()
	screen.leave_scrim.position = wr.position
	screen.leave_scrim.size = wr.size
	screen.leave_scrim.color = Color(0, 0, 0, 0.58)
	screen.leave_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.leave_scrim.z_index = 210
	screen.add_child(screen.leave_scrim)
	screen.leave_panel = PanelContainer.new()
	# 手机弹窗加宽加高：触控按钮与两行说明都留足空间，不被面板边挤成窄条。
	var pw: Variant = 520.0 if screen.DisplayFit.is_mobile() else 460.0
	var ph: Variant = 280.0 if screen.DisplayFit.is_mobile() else 230.0
	screen.leave_panel.custom_minimum_size = Vector2(pw, ph)
	screen.leave_panel.size = Vector2(pw, ph)
	screen.leave_panel.position = wr.get_center() - Vector2(pw, ph) * 0.5
	screen.leave_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.leave_panel.z_index = 211
	screen.leave_panel.add_theme_stylebox_override("panel",
		screen._sb(Color(0.03, 0.05, 0.09, 0.98), screen.C_GOLD, 2, 14))
	screen.add_child(screen.leave_panel)
	var v = VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 20
	v.offset_top = 18
	v.offset_right = -20
	v.offset_bottom = -18
	v.add_theme_constant_override("separation", 14)
	# 内容整体垂直居中：旧版从面板顶往下堆，底部留出大块空档，看起来"文字偏上"。
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	screen.leave_panel.add_child(v)
	var title: Variant = screen._label("确定放弃本局？", 20, Color(1.0, 0.92, 0.70))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var body: Variant = screen._label("当前进度已自动保存，回到主界面后可以「继续对局」。", 13, screen.C_TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if screen.DisplayFit.is_mobile():
		body.custom_minimum_size = Vector2(0, 44)
	v.add_child(body)
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	var mobile: Variant = screen.DisplayFit.is_mobile()
	row.add_child(screen._btn("继续对局", Callable(screen, "_close_leave_dialog"),
		190.0 if mobile else 170.0, screen.DIALOG_BTN_H))
	row.add_child(screen._btn("放弃并回主界面", Callable(screen, "_leave_to_start"),
		210.0 if mobile else 190.0, screen.DIALOG_BTN_H, false, "danger"))
	v.add_child(row)




static func _close_leave_dialog(screen: Variant) -> void:
	if screen.leave_panel != null and is_instance_valid(screen.leave_panel):
		screen.leave_panel.queue_free()
	screen.leave_panel = null
	if screen.leave_scrim != null and is_instance_valid(screen.leave_scrim):
		screen.leave_scrim.queue_free()
	screen.leave_scrim = null




static func _leave_to_start(screen: Variant) -> void:
	screen.BattleSave.save_from_screen(screen)
	if screen.DisplayFit.is_mobile():
		DisplayServer.screen_set_keep_on(false)
	screen.get_tree().change_scene_to_file("res://scenes/Start.tscn")




static func _exit_tree(screen: Variant) -> void:
	if screen.DisplayFit.is_mobile():
		DisplayServer.screen_set_keep_on(false)
	# 离开联机对局（返回开始页 / 换场景）就关房，避免留一个连不上的幽灵房间。
	# 只由真正接管了这场联机会话的 BattleScreen 关：测试/预构建里的临时战斗
	# 被 queue_free 时不能顺手把别人刚开的房关掉。
	if screen._net_owned and screen._net_active():
		var m: Variant = screen._netm_ref()
		if m != null:
			m.shutdown()




static func _show_rules(screen: Variant) -> void:
	screen._show_info("规则口径 · 官方 ABCD 回合", screen.RULES_TEXT, false)




static func _on_trash_pile_input(screen: Variant, ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		screen._show_trash(screen._view_side())




static func _on_foe_trash_pile_input(screen: Variant, ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		screen._show_trash(1 - screen._view_side())


## 双方弃牌堆查看：弃牌堆是公开信息（官方规则 107.2.c 同级口径）。
## 同时展示该方的「放逐堆」——放逐牌不在废牌堆里，但同样是公开信息。


static func _show_trash(screen: Variant, side: int = 0) -> void:
	var trash: Array = (screen.sim.ps[side]["trash"] as Array)
	var banished: Array = []
	if side >= 0 and side < (screen.sim.banished as Array).size():
		banished = screen.sim.banished[side] as Array
	var lines_for = func(arr: Array) -> Array:
		var counts = {}
		for cid in arr:
			var nm: Variant = String(screen.sim.card_name(String(cid)))
			counts[nm] = int(counts.get(nm, 0)) + 1
		var out: Array = []
		for nm in counts.keys():
			out.append("%s ×%d" % [String(nm), int(counts[nm])])
		return out
	var tlines: Array = lines_for.call(trash)
	var blines: Array = lines_for.call(banished)
	var body = "弃牌堆：共 %d 张\n%s\n\n放逐堆：共 %d 张\n%s" % [
		trash.size(), "\n".join(tlines) if not tlines.is_empty() else "（空）",
		banished.size(), "\n".join(blines) if not blines.is_empty() else "（空）"]
	screen._show_info("我方弃牌堆 · 放逐堆" if side == screen._view_side() else "对手弃牌堆 · 放逐堆", body, false)




static func _show_log(screen: Variant) -> void:
	# 顺序不能反：_show_info 会把 info_body 清成 body（这里是空串）
	screen._show_info("战报 · 可回溯", "", false)
	screen._render_log_overlay()




static func _show_info(screen: Variant, title: String, body: String, again: bool) -> void:
	screen.info_title.text = title
	screen.info_body.text = body
	screen.info_again.visible = again
	screen.info_export.visible = again
	screen.info_copy.visible = false
	screen.info_seg_prev.visible = false
	screen.info_seg_next.visible = false
	screen.info_overlay.visible = true
	screen._sync_scrim()


## 长战报按段切分：优先在换行处断开，单段约 6000 字符。


static func _split_report_segments(screen: Variant, md: String, limit: int = 6000) -> PackedStringArray:
	var segs = PackedStringArray()
	var n = md.length()
	var pos = 0
	while pos < n:
		var end = mini(pos + limit, n)
		if end < n:
			var nl = md.rfind("\n", end)
			if nl > pos + limit / 2:
				end = nl + 1
		segs.append(md.substr(pos, end - pos))
		pos = end
	if segs.is_empty():
		segs.append("")
	return segs


## 手机端分享：复制当前段，并提供上一段 / 下一段。
## 不走文件路径，避免玩家在 Android/data 里翻文件。


static func _copy_last_report(screen: Variant) -> void:
	if screen.last_report_md == "":
		screen.hint("还没有导出过战报")
		return
	if not screen.report_segments.is_empty():
		DisplayServer.clipboard_set(screen.report_segments[screen.report_seg_idx])
		screen.hint("第 %d/%d 段已复制，可直接粘贴分享" % [
			screen.report_seg_idx + 1, screen.report_segments.size()])
	else:
		DisplayServer.clipboard_set(screen.last_report_md)
		screen.hint("战报全文已复制，可直接粘贴分享")




static func _show_report_segment(screen: Variant, i: int) -> void:
	if screen.report_segments.is_empty():
		return
	screen.report_seg_idx = clampi(i, 0, screen.report_segments.size() - 1)
	var seg: Variant = screen.report_segments[screen.report_seg_idx]
	DisplayServer.clipboard_set(seg)
	if screen.report_segments.size() > 1:
		screen.info_title.text = "战报已导出 · 第 %d/%d 段" % [
			screen.report_seg_idx + 1, screen.report_segments.size()]
	else:
		screen.info_title.text = "战报已导出"
	var preview = seg.substr(0, mini(320, seg.length()))
	var head = "战报全文已复制到剪贴板，直接粘贴到微信 / 备忘录即可分享。"
	if screen.report_segments.size() > 1:
		head = "战报较长，已按段复制。当前第 %d/%d 段已复制到剪贴板，" % [
			screen.report_seg_idx + 1, screen.report_segments.size()] \
			+ "直接粘贴到微信 / 备忘录即可分享。"
	screen.info_body.text = (head + "\n\n本段开头：\n%s%s\n\n"
		+ "粘贴完点「下一段」继续；每段都会自动复制。\n\n"
		+ "复盘 JSON 已保存在应用内，可从对局菜单「载入复盘」打开。") % [
			preview, "…" if seg.length() > 320 else ""]
	screen.info_again.visible = false
	screen.info_export.visible = false
	screen.info_copy.visible = true
	screen.info_seg_prev.visible = screen.report_seg_idx > 0
	screen.info_seg_next.visible = screen.report_seg_idx < screen.report_segments.size() - 1
	screen.info_overlay.visible = true
	# 复盘条在 z=200，会盖住弹窗；导出/翻段期间先收起，关闭时恢复。
	if screen.replay_mode and screen.replay_bar != null:
		screen.replay_bar.visible = false
	screen._sync_scrim()




static func _report_seg_prev(screen: Variant) -> void:
	screen._show_report_segment(screen.report_seg_idx - 1)




static func _report_seg_next(screen: Variant) -> void:
	screen._show_report_segment(screen.report_seg_idx + 1)




static func _hide_overlay(screen: Variant) -> void:
	screen.info_overlay.visible = false
	# 复盘导出时临时收起复盘条，关闭后恢复（复盘条 z=200 会盖住弹窗交互）。
	if screen.replay_mode and screen.replay_bar != null and not screen.replay_bar.visible:
		screen.replay_bar.visible = true
	screen._sync_scrim()


## 一键导出完整战报（Markdown，含双方卡表与全部日志）。
## 所有平台都复制「内容」而不是路径；超长战报按约 6000 字符分段，逐段粘贴分享。


static func _export_report(screen: Variant, silent: bool = false) -> void:
	if screen.sim == null:
		return
	# 联机客机：本地没有房主的完整 battle_log，向房主请求完整战报。
	if screen._net_client() and not silent:
		if not screen._net_connected():
			screen.hint("还没连上房主，暂时无法导出房主战报")
			return
		var nm: Variant = screen._netm_ref()
		if nm != null:
			nm.request_report()
			screen.hint("正在向房主请求完整战报…")
		return
	var dt = Time.get_datetime_dict_from_system()
	var base: Variant = screen._unique_report_base("battle_%04d%02d%02d_%02d%02d%02d" % [
		int(dt["year"]), int(dt["month"]), int(dt["day"]),
		int(dt["hour"]), int(dt["minute"]), int(dt["second"])])
	DirAccess.make_dir_recursive_absolute("user://reports")
	var data: Variant = screen._build_replay_data()
	# 1) 结构化复盘 JSON：整局状态快照 + 完整日志 + 视觉事件 + 构造参数。
	var json_text = JSON.stringify(data, "  ") + "\n"
	var json_path = "user://reports/%s.json" % base
	var jf = FileAccess.open(json_path, FileAccess.WRITE)
	if jf == null:
		screen.hint("战报导出失败：无法写入 user://reports")
		return
	jf.store_string(json_text)
	jf.close()
	screen._last_report_base = base
	screen._last_report_json = json_text
	# 2) 人读的 Markdown 战报：设置 / 卡表 / 完整时间线 / 复盘说明。
	var md_path = "user://reports/%s.md" % base
	var mf = FileAccess.open(md_path, FileAccess.WRITE)
	if mf == null:
		screen.hint("战报导出失败：无法写入 user://reports")
		return
	var out: Array = []
	out.append("# 对局战报 · %s · 种子 %d" % [base, screen.seed_value])
	out.append("")
	var meta_d: Dictionary = data.get("meta", {})
	out.append("- 模式：%s · 种子：%d · 先手：%s · 赛制：%s" % [
		String(screen.sim.mode), int(screen.seed_value), screen.sim.side_name(int(screen.sim.first_side)),
		"标准" if String(screen.replay_selector.get("format", screen.AppState.format)) == "normal" else "狂野"])
	# 回放时 AppState.deck_name 是当前大厅的选择，不是这局复盘里的卡组；
	# 优先用 replay meta 里记录的 deck_name。
	var deck_name_shown: String = screen.AppState.deck_name
	if screen.replay_mode:
		deck_name_shown = String(meta_d.get("deck_name", deck_name_shown))
	out.append("- 玩家卡组：%s" % (deck_name_shown if deck_name_shown != "" else "（卡池预构筑）"))
	var legend0: Variant = String(screen.sim.legend.get("name", ""))
	if screen.sim.legend_name_side.size() > 0 and String(screen.sim.legend_name_side[0]) != "":
		legend0 = String(screen.sim.legend_name_side[0])
	var legend1 = legend0
	if screen.sim.legend_name_side.size() > 1 and String(screen.sim.legend_name_side[1]) != "":
		legend1 = String(screen.sim.legend_name_side[1])
	out.append("- 传奇：%s / %s" % [legend0, legend1])
	out.append("- 英雄：%s" % (String(screen.sim.hero.get("name", "（无）")) if not screen.sim.hero.is_empty() else "（无）"))
	var bf_shown: Array = screen.sim.bf_names.slice(0, mini(2, screen.sim.bf_names.size()))
	out.append("- 战场：%s" % " / ".join(bf_shown))
	var win_d: int = int(meta_d.get("winner", screen.sim.winner))
	var score_d: Array = meta_d.get("score", [int(screen.sim.ps[0]["score"]), int(screen.sim.ps[1]["score"])])
	out.append("- 结果：%s · 比分 %d:%d · 共 %d 回合 · 战报快照 %d 帧" % [
		("未结束" if win_d < 0 else screen.sim.side_name(win_d)),
		int(score_d[0]) if score_d.size() > 0 else 0,
		int(score_d[1]) if score_d.size() > 1 else 0,
		int(meta_d.get("turns", screen.sim.turn)), (data.get("snapshots", []) as Array).size()])
	out.append("")
	# 种子复现：码里带种子 + 卡组/战场/先后手，开始页「种子导入」可直接重开同一局。
	var seed_code_shown = String(meta_d.get("seed_code", ""))
	if seed_code_shown == "":
		seed_code_shown = screen.SeedCode.encode(screen.seed_value, screen.replay_selector, screen.replay_setup,
			{"deck_name": String(meta_d.get("deck_name", screen.AppState.deck_name))})
	out.append("## 种子复现")
	out.append("")
	out.append("- 种子：`%d`" % screen.seed_value)
	out.append("- 开始页 →「种子导入」粘贴下面整段种子码：只复现卡组、战场、先后手和牌序；换备/调度由你自选。")
	out.append("- 要连换备/调度结果一起还原：开始页「战报回放」选本战报 →「继续战斗」。")
	out.append("")
	out.append("```")
	out.append(seed_code_shown)
	out.append("```")
	out.append("")
	out.append("## 卡表")
	out.append("")
	out.append("### 你（side 0）")
	out.append_array(screen._deck_list_lines(screen._initial_deck(0)))
	out.append("")
	out.append("### 对手（side 1）")
	out.append_array(screen._deck_list_lines(screen._initial_deck(1)))
	out.append("")
	out.append("## 战报")
	out.append("")
	var log_all: Array = data.get("log", screen.sim.battle_log)
	for e in log_all:
		var m = String((e as Dictionary).get("m", ""))
		if m.begins_with("──"):
			out.append("")
			out.append("### " + m.trim_prefix("──").trim_suffix("──").strip_edges())
		else:
			out.append("- " + m)
	out.append("")
	out.append("## 复盘")
	out.append("")
	out.append("同目录的 %s.json 是完整复盘文件（含逐帧棋盘状态、符文/手牌/装备/比分，" % base)
	out.append("以及击杀/回响/飞卡等视觉事件）。开始页「战报回放」或对局菜单 →「载入复盘」")
	out.append("选中该 JSON 即可回放整局：步进模式每点一次走一步；自动模式播放 / 暂停、")
	out.append("上一步 / 下一步、0.5x/1x/2x 调速。")
	var md_text = "\n".join(out) + "\n"
	mf.store_string(md_text)
	mf.close()
	screen._last_report_md = md_text
	screen.last_report_md = md_text
	if silent:
		return
	# 所有平台统一：复制战报内容（按段），不复制文件路径。
	# 超长文本一次性进剪贴板在部分输入法/聊天工具里会被截断，所以分段。
	screen.report_segments = screen._split_report_segments(md_text)
	screen.report_seg_idx = 0
	screen._show_report_segment(0)


## 文件名去重：联机房主/客机可能在同一秒导出同名的战报。


static func _unique_report_base(screen: Variant, base: String) -> String:
	var b = base
	var n = 0
	while FileAccess.file_exists("user://reports/%s.json" % b) \
			or FileAccess.file_exists("user://reports/%s.md" % b):
		n += 1
		b = "%s_%d" % [base, n]
	return b


## 房主：客机请求完整战报 → 本地生成后压缩回传。


static func _net_on_report_requested(screen: Variant) -> void:
	if not screen._net_host() or screen.sim == null:
		return
	var m: Variant = screen._netm_ref()
	if m == null:
		return
	screen._last_report_json = ""
	screen._last_report_md = ""
	screen._export_report(true)
	if screen._last_report_json == "" or screen._last_report_md == "":
		return
	var jb: Variant = screen._last_report_json.to_utf8_buffer()
	var mb: Variant = screen._last_report_md.to_utf8_buffer()
	m.send_report({
		"base": screen._last_report_base,
		"json_size": jb.size(),
		"json_gz": jb.compress(FileAccess.COMPRESSION_GZIP),
		"md_size": mb.size(),
		"md_gz": mb.compress(FileAccess.COMPRESSION_GZIP),
	})
	screen.hint("已把完整战报发给客机")


## 客机：收到房主回传的战报 → 解压落盘并打开分享面板。


static func _net_on_report_received(screen: Variant, payload: Dictionary) -> void:
	var jsz = int(payload.get("json_size", 0))
	var msz = int(payload.get("md_size", 0))
	if jsz <= 0 or msz <= 0:
		screen.hint("战报接收失败：数据为空")
		return
	var jg: Variant = payload.get("json_gz", PackedByteArray())
	var mg: Variant = payload.get("md_gz", PackedByteArray())
	if not (jg is PackedByteArray) or not (mg is PackedByteArray):
		screen.hint("战报接收失败：数据格式不对")
		return
	var jb: PackedByteArray = (jg as PackedByteArray).decompress(
		jsz, FileAccess.COMPRESSION_GZIP)
	var mb: PackedByteArray = (mg as PackedByteArray).decompress(
		msz, FileAccess.COMPRESSION_GZIP)
	var json_text = jb.get_string_from_utf8()
	var md_text = mb.get_string_from_utf8()
	if json_text == "" or md_text == "":
		screen.hint("战报接收失败：解压失败")
		return
	var base: Variant = screen._unique_report_base(String(payload.get("base", "battle_net")))
	DirAccess.make_dir_recursive_absolute("user://reports")
	var jf = FileAccess.open("user://reports/%s.json" % base, FileAccess.WRITE)
	if jf == null:
		screen.hint("战报接收失败：无法写入 user://reports")
		return
	jf.store_string(json_text)
	jf.close()
	var mf = FileAccess.open("user://reports/%s.md" % base, FileAccess.WRITE)
	if mf != null:
		mf.store_string(md_text)
		mf.close()
	screen.last_report_md = md_text
	screen.report_segments = screen._split_report_segments(md_text)
	screen.report_seg_idx = 0
	screen._show_report_segment(0)
	screen.hint("房主战报已保存：%s.json / .md" % base)


## 复盘文件：整局构造参数 + 全量日志 + 逐帧快照。


static func _build_replay_data(screen: Variant) -> Dictionary:
	if screen.replay_mode and not screen.replay_data.is_empty():
		# 旧复盘 / 官方回放转换件没有种子码（或为空串）：导出时按 seed/bundle/setup 补一条，
		# 便于分享复现（官方转换件会带上 opening 官方开局牌序）。
		var rd: Dictionary = screen.replay_data.duplicate(true)
		var rm: Dictionary = rd.get("meta", {}) as Dictionary
		if String(rm.get("seed_code", "")) == "":
			# 老复盘没有码：优先用 from_replay 从 decks/battlefields 重建完整码。
			var payload: Variant = screen.SeedCode.from_replay(rd, screen.bundle)
			if not payload.is_empty():
				rm["seed_code"] = screen.SeedCode.encode(int(payload.get("seed", 0)),
					payload.get("bundle", {}) as Dictionary,
					payload.get("setup", {}) as Dictionary,
					payload.get("meta", {}) as Dictionary)
			else:
				rm["seed_code"] = screen.SeedCode.encode(int(rm.get("seed", 0)),
					rd.get("bundle", {}) as Dictionary,
					rd.get("setup", {}) as Dictionary,
					{"deck_name": String(rm.get("deck_name", "")),
						"card_sig": String(rm.get("card_sig", ""))})
			rd["meta"] = rm
		return rd
	var card_sig: Variant = screen.SeedCode.card_sig(screen.replay_setup, screen.sim.cards, screen.sim.bf_cards)
	var bf_ids: Array = []
	for c in (screen.sim.bf_cards as Array):
		bf_ids.append(String((c as Dictionary).get("id", "")))
	screen._record_replay_snapshot("导出")
	return {
		"format": "riftbound-replay",
		"version": 1,
		"created": Time.get_datetime_string_from_system(),
		"meta": {
			"seed": int(screen.seed_value),
			"seed_code": screen.SeedCode.encode(screen.seed_value, screen.replay_selector, screen.replay_setup,
				{"deck_name": String(screen.AppState.deck_name), "card_sig": card_sig}),
			"ai_strength": String(screen.replay_setup.get("ai_strength", "")),
			"card_sig": card_sig,
			"mode": String(screen.sim.mode),
			"first_side": int(screen.sim.first_side),
			"winner": int(screen.sim.winner),
			"score": [int(screen.sim.ps[0]["score"]), int(screen.sim.ps[1]["score"])],
			"turns": int(screen.sim.turn),
			"deck_name": String(screen.AppState.deck_name),
			"format": String(screen.replay_selector.get("format", screen.AppState.format)),
			"app": "jimibound",
		},
		"bundle": screen.replay_selector.duplicate(true),
		"setup": screen.replay_setup.duplicate(true),
		"battlefields": (screen.sim.bf_names as Array).duplicate(),
		"battlefields_ids": bf_ids,
		"decks": {
			"side0": screen._initial_deck(0),
			"side1": screen._initial_deck(1),
			"side0_runes": (screen.sim.custom_player_runes if not screen.sim.custom_player_runes.is_empty() else screen.sim.rune_deck_template).duplicate(true),
			"side1_runes": (screen.sim.custom_opp_runes if not screen.sim.custom_opp_runes.is_empty() else screen.sim.rune_deck_template).duplicate(true),
		},
		"log": (screen.sim.battle_log as Array).duplicate(true),
		"snapshots": (screen.replay_snapshots as Array).duplicate(true),
	}




static func _initial_deck(screen: Variant, side: int) -> Array:
	if side == 0:
		return (screen.sim.custom_player_deck if not screen.sim.custom_player_deck.is_empty() else screen.sim.deck_template).duplicate()
	return (screen.sim.custom_opp_deck if not screen.sim.custom_opp_deck.is_empty() else screen.sim.deck_template).duplicate()


## 卡表按首次出现顺序分组计数，避免 39 行同名卡刷屏。


static func _deck_list_lines(screen: Variant, deck: Array) -> Array:
	var out: Array = []
	var order: Array = []
	var counts = {}
	for cid in deck:
		var c = String(cid)
		if not counts.has(c):
			order.append(c)
			counts[c] = 0
		counts[c] = int(counts[c]) + 1
	for c in order:
		out.append("- %s ×%d" % [screen.sim.card_name(String(c)), int(counts[c])])
	if out.is_empty():
		out.append("- （使用卡池预构筑）")
	return out


## ---- 中娅沙漏：多单位同死时让玩家选保谁 ----
