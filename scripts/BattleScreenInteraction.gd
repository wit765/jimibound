extends RefCounted
## BattleScreenInteraction（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _view_side(screen: Variant) -> int:
	# 联机：客机恒看 side 1，房主恒看 side 0（与自对弈的「按当前行动方切视角」不同）。
	if screen._net_active():
		return screen._net_local_side()
	if screen.sim == null:
		return 0
	if screen.sim.mode == "AI":
		# 默认 Human=side 0；战报继续/接管允许 AI 在 side 0，此时视角跟 human 侧。
		if screen.sim._ai_side_of(0) and not screen.sim._ai_side_of(1):
			return 1
		return 0
	# 自对弈：调度阶段还没有「当前行动方」，视角跟着正在调度的玩家走；
	# 进入 MAIN 后按 sim.side 切换（一方结束回合 → 直接交到另一方操作）。
	if String(screen.sim.phase) == "MULLIGAN":
		return screen.mulligan_side
	# 法术对决/响应窗：坐次跟着优先行动权走（338.1.b）。
	# 一方让过 → 优先权交给另一方 → 手牌/符文/基地整体切到响应方，
	# 否则响应方看到的是对手的手牌，自己「有反制牌却打不出」（2026-11-27 反馈）。
	if not screen.sim.pending_counter.is_empty():
		var actor_w: int = int(screen.sim.pending_counter.get("actor", -1))
		if actor_w >= 0:
			return actor_w
	return screen.sim.side


## 纯自对弈「坐次」映射：逻辑 side → 屏幕上的基地带 / 战场行（0=下方视角方，1=上方对手）。
## AI 模式 / 联机保持原样（side 0 恒在下方，玩家恒看 side 0）。


static func _scr_side(screen: Variant, sd: int) -> int:
	if screen.sim == null or screen.sim.mode != "hotseat":
		return sd
	return 0 if sd == screen._view_side() else 1


## _scr_side 的逆映射：屏幕基地带 → 该带里坐的是哪个逻辑 side。


static func _band_side(screen: Variant, sd: int) -> int:
	if screen.sim == null or screen.sim.mode != "hotseat":
		return sd
	return screen._view_side() if sd == 0 else 1 - screen._view_side()


## 屏幕上的玩家称呼：纯自对弈按坐次写「玩家 1/2」，其余沿用引擎的「你/对手」。


static func _side_label(screen: Variant, side: int) -> String:
	if screen.sim != null and screen.sim.mode == "hotseat":
		return "玩家 %d" % (side + 1)
	return screen.sim.side_name(side) if screen.sim != null else ""


## 待决效果是否属于「当前视角玩家」（AI 模式恒看 side 0；热座双方共用一块屏）。


static func _pending_mine(screen: Variant, d: Dictionary) -> bool:
	if d.is_empty():
		return false
	if screen.sim.mode == "AI":
		return not screen.sim._ai_side_of(int(d.get("side", -1)))
	return true


## UNL 第 14 批：是否有「需要玩家决定」的废牌堆重播 / 重复执行待决。
## AI 侧的待决由引擎自动推进（_auto_resolve_pending），只有玩家侧才冻结操作。


static func _pending_chain_block(screen: Variant) -> bool:
	if not screen.sim.pending_trash_replay.is_empty() and screen._pending_mine(screen.sim.pending_trash_replay):
		return true
	if not screen.sim.pending_repeat_exec.is_empty() and screen._pending_mine(screen.sim.pending_repeat_exec):
		return true
	# 玩家在对手回合用 [迅捷→] 装备开出「选目标」时，同样不许 AI 抢跑
	# （否则引擎的自动结算会替玩家挑掉这个目标）。
	if not screen.sim.pending_target.is_empty() and screen._pending_mine(screen.sim.pending_target):
		return true
	# 其他「玩家必须做决定」的引擎待决：同样要冻结 AI / 操作入口，
	# 否则 AI 会在浮层还开着的时候继续行动，把半途状态踩坏。
	if not screen.sim.pending_alt_play.is_empty() and screen._pending_mine(screen.sim.pending_alt_play):
		return true
	if not screen.sim.pending_extra_cost.is_empty() and screen._pending_mine(screen.sim.pending_extra_cost):
		return true
	if not screen.sim.pending_blade_ready.is_empty() and screen._pending_mine(screen.sim.pending_blade_ready):
		return true
	if not screen.sim.pending_wrist_choice.is_empty() and screen._pending_mine(screen.sim.pending_wrist_choice[0]):
		return true
	if not screen.sim.pending_echo_repeat.is_empty() and screen._pending_mine(screen.sim.pending_echo_repeat):
		return true
	# 中娅沙漏选保谁：玩家未确认前 AI 不能继续推进（否则会踩半途死亡结算）。
	if not screen.sim.pending_zhonya_choice.is_empty() and screen._pending_mine(screen.sim.pending_zhonya_choice):
		return true
	# 战斗伤害分配：人类未确认前冻结 AI / 结束回合 / 手牌操作。
	# 用 _pending_mine 而不是写死 side==0：接管 AI 侧（战报继续）时玩家坐在 side 1，
	# 写死 0 会漏判，AI 抢跑替玩家确认伤害分配。
	if not screen.sim.pending_damage.is_empty() and screen._pending_mine(screen.sim.pending_damage):
		return true
	return false




static func _refresh_interaction(screen: Variant) -> void:
	var vs: Variant = screen._view_side()
	# 待决选目标：清掉「已选中单位 / 已选牌 / 英雄槽」这些棋盘选择态。
	# 否则点单位会先命中 _on_bf_unit_click 的「已选中 → 点格子」分支，
	# 看起来就是「目标点不到」（距破之舞第二段点对手没反应的同类问题）。
	# 带 options 的挑选（比港追捕者第二发等）同样要清：残留的 selected_uid 会把
	# 点单位改路由成「点格子」，棋盘上直接点目标就一律失效。
	if screen._pending_mine(screen.sim.pending_target) or screen._pending_mine(screen.sim.pending_alt_play) \
			or screen._pending_mine(screen.sim.pending_extra_cost):
		if screen.selected_uid >= 0 or screen.selected_hand >= 0 or screen.selected_hero \
				or screen.squad_mode or not screen.selected_uids.is_empty():
			screen.selected_uid = -1
			screen.selected_hand = -1
			screen.selected_hero = false
			screen.squad_mode = false
			screen.selected_uids.clear()
			screen.reach.clear()
			screen.reach_attack.clear()
	# 结算链里产生的弃牌（如「好东西」弃 1 抽 3）：以前只有「打出牌的那一刻」
	# 检查 pending_discard，链结算后才挂上的弃牌没有任何 UI 路径打开浮层，
	# 链窗就会永远停在「结算中」。这里统一兜底：谁的弃牌待决就弹谁的浮层。
	var pd: Dictionary = screen.sim.pending_discard
	if screen.discard_panel != null and not pd.is_empty() \
			and int(pd.get("side", -1)) == vs and not screen.discard_pending:
		screen._show_discard(vs, int(pd.get("count", 1)))
		# 弃牌浮层与其它选牌浮层互斥：破败修道院确认「发动」后先挂起弃牌，
		# 上一层的「可选触发」pick_panel 还留着就会和弃牌窗叠在一起。
		if screen.pick_panel != null:
			screen.pick_panel.visible = false
		return
	# 控潮者确认「使用技能」后的选目标阶段：没有选牌浮层，必须明确告诉玩家点单位。
	if screen.sim.pending_target.has("kind") \
			and String(screen.sim.pending_target.get("kind", "")) == "swap_preconfirm" \
			and screen._pending_mine(screen.sim.pending_target):
		screen.hint("控潮者：点选一名位于其他位置的友方单位换位（或点「取消待决」放弃）")
	var can_act: Variant = screen._human_turn()
	# 编队模式只在可操作的己方主阶段有效：回合结束/进入结算后自动收起，避免按钮残留。
	if screen.squad_mode and not can_act:
		screen.squad_mode = false
		screen.selected_uids.clear()
		screen.selected_uid = -1
		screen.reach.clear()
		screen.reach_attack.clear()
	# 热座换边 / 单位离场后，编队里残留的旧单位会让 move_group 整体失败 → 自动复位。
	if screen.squad_mode:
		for uid_q in screen.selected_uids:
			var uq: Dictionary = screen.sim.unit_by_id(int(uid_q))
			if uq.is_empty() or int(uq["side"]) != screen._view_side():
				screen.squad_mode = false
				screen.selected_uids.clear()
				screen.selected_uid = -1
				screen.reach.clear()
				screen.reach_attack.clear()
				break
	# [回响]：手牌里有本次付得起的回响法术时显示开关；开启后下一张法术自动回响
	var show_echo = false
	if can_act:
		var hand_e: Array = screen.sim.ps[vs]["hand"]
		for i in range(hand_e.size()):
			var ce = String(hand_e[i])
			if screen.sim.is_spell(ce) and not screen.sim._echo_cost_of(ce, vs).is_empty() \
					and screen.sim._echo_affordable(vs, ce):
				show_echo = true
				break
	# [回响] 不再用右栏开关：改为施放时在屏幕中心询问。
	show_echo = false
	screen.echo_btn.visible = false
	screen.echo_btn.text = "回响 %s" % ("开" if screen.echo_selected else "关")
	# 待命反打：反应窗可用（对手主阶段 / 有搁置卡 / 未被压制）
	var rs: int = vs if screen.sim.mode == "AI" else 1 - int(screen.sim.side)
	screen.react_btn.visible = screen.sim.has_flippable_ambush(rs, true)
	# 符刃铁砧：可点的铁砧自己出弹窗；它的牌由它自己打，不与其他铁砧共通。
	# 快捷按钮只在「有牌不属于任何场上可点铁砧」时兜底（铁砧已离场 / 休眠）。
	var clickable_anvils = {}
	for ag_v in (screen.sim.gear[vs] as Array):
		var ag: Dictionary = ag_v
		if String(ag.get("cid", "")) == "rad-012-167" \
				and not bool(ag.get("exhausted", false)):
			clickable_anvils[int(ag.get("uid", -1))] = true
	var anvil_btn_needed = false
	var anvil_now: int = int(screen.sim.own_turn_number(vs))
	for ae_v in (screen.sim.anvil_entries as Array):
		var ae: Dictionary = ae_v
		if int(ae.get("side", -1)) != vs:
			continue
		if anvil_now > int(ae.get("expire", 0)):
			continue
		if not (screen.sim.banished[vs] as Array).has(String(ae.get("cid", ""))):
			continue
		if not clickable_anvils.has(int(ae.get("anvil_uid", -1))):
			anvil_btn_needed = true
			break
	var ap_pocket: Array = screen.sim.anvil_cards_for(vs)
	screen.anvil_btn.visible = anvil_btn_needed and screen._human_turn() \
		and screen.sim.pending_target.is_empty()
	if screen.anvil_btn.visible:
		screen.anvil_btn.text = "打出放逐牌 (%d)" % ap_pocket.size()
	# 无尽秘藏：废牌堆里有付得起的牌 → 显示「从废牌堆打出」入口。
	var tp_cards: Array = screen.sim.trash_playable_cards(vs)
	screen.trash_btn.visible = not tp_cards.is_empty() and screen._human_turn() \
		and screen.sim.pending_target.is_empty()
	if screen.trash_btn.visible:
		screen.trash_btn.text = "废牌堆打出 (%d)" % tp_cards.size()
	# 取消待决：引擎待决 + 纯 UI 的「待命反打 / 看顶打出 / 右键待命」选格态。
	# 这些 UI 态同样会冻结手牌与结束回合，没有出口就是卡死。
	var show_cancel: bool = screen._pending_mine(screen.sim.pending_target) \
		or screen._pending_mine(screen.sim.pending_alt_play) \
		or screen._pending_chain_block() \
		or (not screen.sim.pending_peek.is_empty() and not screen.peek_panel.visible) \
		or not screen.ambush_pick.is_empty() or not screen.ambush_place.is_empty() or screen.peek_play_pick
	screen.cancel_btn.visible = show_cancel
	# 法术「选目标」阶段取消 = 取消释放（费用返还 + 卡牌回手），而不是只放弃效果。
	var cancelling_cast: bool = not screen.sim._pending_spell_cast.is_empty() \
		and screen._pending_mine(screen.sim.pending_target)
	var picking_board_unit: bool = screen._pending_mine(screen.sim.pending_target) \
		and screen.sim.pending_target.has("options") \
		and screen._options_unit_uids(screen.sim.pending_target)
	if cancelling_cast:
		screen.cancel_btn.text = "取消释放"
		screen.cancel_btn.tooltip_text = "取消本次释放：返还已支付费用，卡牌回到手牌"
	elif String(screen.sim.pending_target.get("kind", "")) == "flexible_target":
		screen.cancel_btn.text = "基地（不贴附）"
		screen.cancel_btn.tooltip_text = "不贴附到单位：装备仍会上链，结算后进入装备区"
	elif String(screen.sim.pending_target.get("kind", "")) == "equip":
		if bool(screen.sim.pending_target.get("from_flexible", false)):
			screen.cancel_btn.text = "留在装备区"
			screen.cancel_btn.tooltip_text = "不贴附：装备留在你的装备区，之后仍可支付 [装配] 费用贴附"
		else:
			screen.cancel_btn.text = "取消装配"
			screen.cancel_btn.tooltip_text = "放弃本次装配：装备留在装备区"
	elif picking_board_unit:
		screen.cancel_btn.text = "跳过剩余"
		screen.cancel_btn.tooltip_text = "跳过这次挑选的剩余目标（已选的目标照常结算）"
	elif String(screen.sim.pending_target.get("kind", "")) == "rad_damage_multi":
		screen.cancel_btn.text = "取消选择"
		screen.cancel_btn.tooltip_text = "不造成伤害（已选目标也一并取消）"
	else:
		screen.cancel_btn.text = "取消待决"
		screen.cancel_btn.tooltip_text = "放弃当前待决效果"
	# 多段伤害「最多 N 名」可少选：已选 ≥1 时给「完成选择」提前收手（风箱炎息 / 比港）。
	var finish_kind: Variant = String(screen.sim.pending_target.get("kind", ""))
	var show_finish: bool = screen._pending_mine(screen.sim.pending_target) \
		and finish_kind in ["spell_damage_multi", "rad_damage_multi",
			"each_location_damage"] \
		and not (screen.sim.pending_target.get("chosen", []) as Array).is_empty()
	# 「完成选择 / 只打一下」挪到屏幕中心，不再放右栏。
	screen.finish_pick_btn.visible = false
	if screen.multi_pick_panel != null:
		# 指向弹窗里已经有「完成选择 / 取消释放」，两者同时出现会互相盖住。
		screen.multi_pick_panel.visible = show_finish \
			and not (screen.target_picker_panel != null and screen.target_picker_panel.visible)
		if show_finish:
			# 实际高度由内容撑开（86 → 92），按真实高度重新垂直居中。
			screen.multi_pick_panel.position.y = (screen.DESIGN_H - screen.multi_pick_panel.size.y) * 0.5
			var mp_n: Variant = (screen.sim.pending_target.get("chosen", []) as Array).size()
			if finish_kind == "each_location_damage":
				screen.multi_pick_label.text = "已选 %d 个位置" % mp_n
				screen.multi_pick_finish_btn.text = "完成选择 · 只打 %d 个位置" % mp_n
			else:
				screen.multi_pick_label.text = "已选 %d 名目标" % mp_n
				screen.multi_pick_finish_btn.text = "完成选择 · 只打 %d 名" % mp_n
			screen.multi_pick_cancel_btn.text = "取消释放" if cancelling_cast else "取消选择"
	if finish_kind == "rad_damage_multi" and screen._pending_mine(screen.sim.pending_target):
		var rm_chosen: Array = screen.sim.pending_target.get("chosen", []) as Array
		var rm_max: Variant = int(screen.sim.pending_target.get("shots", 2))
		screen.hint("比港追捕者：点场上金边单位选择目标（已选 %d/%d）· 点「完成选择」只打已选目标 · 点「取消选择」不造成伤害" % [
			rm_chosen.size(), rm_max])
	elif finish_kind == "spell_damage_multi" and screen._pending_mine(screen.sim.pending_target):
		var sm_chosen: Array = screen.sim.pending_target.get("chosen", []) as Array
		var sm_max: Variant = int(screen.sim.pending_target.get("shots", 2))
		var sm_rule = "须选不同单位" if bool(screen.sim.pending_target.get("exclude_prev", false)) \
			else "同一单位可选两次"
		screen.hint("多段伤害：选择目标（已选 %d/%d，%s）· 「完成选择」只打已选目标 · 「取消释放」返还费用" % [
			sm_chosen.size(), sm_max, sm_rule])
	elif finish_kind == "each_location_damage" and screen._pending_mine(screen.sim.pending_target):
		screen.hint("远古巨龙：每个位置最多一名敌方单位（可选 0 名）· 目标弹窗里可点「跳过此位置」·「完成选择」只打已选位置")
	# 编队入口（PC 与手机通用）：选中己方单位或已在编队模式时出现。
	# 手机没有 Shift/Ctrl，靠这颗按钮进入「点单位增减」的编队模式。
	if screen.squad_btn != null:
		var own_ready = 0
		for u_q in screen.sim.units:
			if int(u_q["side"]) == screen._view_side() and not bool(u_q["exhausted"]):
				own_ready += 1
		var show_squad: bool = can_act and screen.sim.pending_target.is_empty() \
			and (screen.squad_mode or screen.selected_uid >= 0) and own_ready > 0
		screen.squad_btn.visible = show_squad
		screen.squad_btn.text = "退出编队" if screen.squad_mode else "编队"
		screen.squad_btn.tooltip_text = "退出编队模式（已选单位不会移动）" if screen.squad_mode \
			else "多选几名己方单位一起移动（桌面也可 Shift/Ctrl+点击）"
		screen.squad_all_btn.visible = show_squad and screen.squad_mode and not screen.selected_uids.is_empty()
		screen.squad_all_btn.tooltip_text = "把与 1 号同位置的其它未行动单位一次选上"
	# 整块收起：没有任何可用即时动作时不留空标题（取消待决已移出本块，见指令区）
	if screen.quick_box != null:
		var any_act: bool = show_echo or screen.react_btn.visible \
			or (screen.anvil_btn != null and screen.anvil_btn.visible) \
			or (screen.trash_btn != null and screen.trash_btn.visible) \
			or (screen.finish_pick_btn != null and screen.finish_pick_btn.visible) \
			or (screen.unit_t_btn != null and screen.unit_t_btn.visible) \
			or (screen.squad_btn != null and screen.squad_btn.visible)
		screen.quick_box.visible = any_act
	screen._refresh_peek()
	screen._refresh_pick()
	screen._refresh_damage_panel()


## 战斗伤害分配浮层：人类侧决定「先打谁/杀谁」，[壁垒]先、[后排]后。


static func _refresh_damage_panel(screen: Variant) -> void:
	if screen.damage_panel == null:
		return
	if screen.sim == null or int(screen.sim.winner) != -1:
		screen.damage_panel.visible = false
		return
	var pd: Dictionary = screen.sim.pending_damage
	var pd_side = int(pd.get("side", -1)) if not pd.is_empty() else -1
	# 谁来看到分配面板：联机 = 本端 side；热座 = 共享屏两侧都看；AI = 人类 side 0。
	var show_here = false
	if screen._net_active():
		show_here = pd_side == screen._net_local_side() \
			and not screen.sim._ai_side_of(screen._net_local_side())
	elif screen.sim != null and screen.sim.mode == "hotseat":
		# 热座共享屏；若某一侧已被 AI 接管，AI 侧不弹面板。
		show_here = not screen.sim._ai_side_of(pd_side)
	else:
		show_here = pd_side == screen._view_side() and not screen.sim._ai_side_of(pd_side)
	if screen.replay_mode or pd.is_empty() or not show_here:
		screen.damage_panel.visible = false
		return
	# 战斗结算/分配面板必须始终可见：进场动画或重复 render 不能把它留在透明态，
	# 否则玩家看不到「确认结算」按钮，战斗就卡在那里（2026-12-07 战报：
	# 千尾/仙灵进攻、学生进权能之座后都要再点一下别的才结算）。
	if not screen.damage_panel.visible:
		screen.damage_panel.visible = true
	screen.damage_panel.modulate.a = 1.0
	var ctx: Dictionary = pd.get("ctx", {})
	var atk = int(ctx.get("atk", 0))
	var def = int(ctx.get("def", 1))
	var ap = int(ctx.get("ap", 0))
	var dp = int(ctx.get("dp", 0))
	var my_dmg = ap if atk == pd_side else dp
	var bf = int(ctx.get("bf", 0))
	var confirm_only = bool(pd.get("confirm_only", false))
	if confirm_only:
		screen.damage_title.text = "战斗结算预览 · %s" % screen.sim.bf_label(bf)
		screen.damage_hint.text = "攻方 %s %d 战力 vs 守方 %s %d 战力。\n攻方 %d 伤害 → 守方；守方 %d 伤害 → 攻方。承伤 ≥ 战力即摧毁；确认后按默认序结算。" % [
			screen.sim.side_name(atk), ap, screen.sim.side_name(def), dp, ap, dp]
		screen.damage_order_lbl.text = "攻方：%s ｜ 守方：%s" % [
			screen._combat_side_desc(ctx.get("A", [])), screen._combat_side_desc(ctx.get("D", []))]
		screen.damage_auto_btn.visible = false
		screen.damage_confirm_btn.text = "确认结算"
	else:
		screen.damage_title.text = "战斗伤害分配 · %s" % screen.sim.bf_label(bf)
		screen.damage_hint.text = "%s %d 伤害 vs %s %d 伤害｜你分配 %d 点：点单位决定先打谁（[壁垒]必须先承担，[后排]最后）；再次点击可取消。" % [
			screen.sim.side_name(atk), ap, screen.sim.side_name(def), dp, my_dmg]
		screen.damage_auto_btn.visible = true
		screen.damage_confirm_btn.text = "确认分配"
	screen.damage_bar_atk.size_flags_stretch_ratio = maxf(0.01, float(ap))
	screen.damage_bar_def.size_flags_stretch_ratio = maxf(0.01, float(dp))
	var lead = "进攻方占优" if ap > dp else ("防守方占优" if dp > ap else "战力持平")
	screen.damage_bar_lbl.text = "%s %d  ·  %s %d    // %s" % [
		screen.sim.side_name(atk), ap, screen.sim.side_name(def), dp, lead]
	var order: Array = pd.get("order", []) as Array
	# 战场双方总战力：之前只有伤害数，看不出"我这边总共多少战力"。
	var might_txt = "战场总战力：%s %d ／ %s %d" % [
		screen.sim.side_name(atk), screen._combat_total_might(ctx.get("A", [])),
		screen.sim.side_name(def), screen._combat_total_might(ctx.get("D", []))]
	if not confirm_only:
		var onames: Array = []
		for ou in order:
			var ou2: Dictionary = screen.sim.unit_by_id(int(ou))
			if not ou2.is_empty():
				onames.append(screen.sim.unit_name(ou2))
		screen.damage_order_lbl.text = "%s ｜ 分配顺序：%s" % [might_txt,
			(" → ".join(onames) if not onames.is_empty() else "（未选择，按默认序）")]
	else:
		screen.damage_order_lbl.text = might_txt + " ｜ " + screen.damage_order_lbl.text
	for ch in screen.damage_box.get_children():
		screen.damage_box.remove_child(ch)
		ch.queue_free()
	# 预览模式展示双方全部单位；交互模式只展示可分配的目标。
	var show_units: Array = (ctx.get("A", []) as Array) + (ctx.get("D", []) as Array) \
		if confirm_only else (pd.get("targets", []) as Array)
	for tu in show_units:
		var u: Dictionary = tu if tu is Dictionary else screen.sim.unit_by_id(int(tu))
		if u.is_empty():
			continue
		var tags: Array = []
		if screen.sim._is_bulwark_unit(u):
			tags.append("[壁垒]")
		if screen.sim._is_backline_unit(u):
			tags.append("[后排]")
		if bool(u.get("immune", false)):
			tags.append("免疫")
		# [眩晕]：本回合不造成战斗伤害。结算预览/分配窗也要标出来，
		# 否则只看战力数字会以为这是能正常打伤害的单位。
		if bool(u.get("stunned", false)):
			tags.append("眩晕")
		var idx_o = order.find(int(u.get("uid", -1)))
		var b = Button.new()
		b.custom_minimum_size = Vector2(150, 206)
		b.focus_mode = Control.FOCUS_ALL
		b.clip_contents = true
		# 卡面：与场上/手牌同一套缩略图，让"打的是谁"一眼可见。
		var img = TextureRect.new()
		img.texture = screen._unit_tex(u)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(img)
		# 与棋盘一致的橙「晕」角标：结算窗里也常驻，避免「明明眩晕了还在算伤害」的错觉。
		if bool(u.get("stunned", false)):
			var smark = Label.new()
			smark.name = "stun_mark"
			smark.text = "晕"
			smark.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			smark.offset_left = -24.0
			smark.offset_top = 2.0
			smark.offset_right = -2.0
			smark.offset_bottom = 16.0
			smark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			smark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			smark.add_theme_font_size_override("font_size", 9)
			smark.add_theme_color_override("font_color", Color(0.16, 0.08, 0.01))
			smark.add_theme_stylebox_override("normal",
				screen._badge(Color(0.97, 0.63, 0.20, 0.99), 6, 3))
			smark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(smark)
		# 阵营一眼可分：你方青绿 / AI 方朱红。AI 把玩家单位拉进战斗时，
		# 分配窗里全是卡面，没阵营色就分不清哪张是自己的（2026-12-01 维护者反馈）。
		var u_side = int(u.get("side", 0))
		var side_col: Color = screen.C_JADE if u_side == screen._view_side() else screen.C_VERMILION
		var edge: Color = screen.C_GOLD if idx_o >= 0 else Color(
			side_col.r, side_col.g, side_col.b, 0.72)
		var normal_sb: Variant = screen._sb(Color(0.07, 0.12, 0.20, 0.66), edge, 3 if idx_o >= 0 else 1, 8)
		b.add_theme_stylebox_override("normal", normal_sb)
		b.add_theme_stylebox_override("hover",
			screen._sb(Color(0.10, 0.18, 0.30, 0.80), screen.C_GOLD, 3, 8))
		b.add_theme_stylebox_override("focus", UISkin.focus_ring(8))
		# 底部信息条：战力 + 阵营 + 标签 + 分配顺位，压在卡面下沿。
		# 交互模式也要写阵营名（原先只有预览模式写）——否则玩家在分配窗里
		# 只看到一排战力数字，分不清哪张是自己的单位。
		var info_txt: String
		if confirm_only:
			info_txt = "[S]%d · %s" % [screen.sim._eff_might(u), screen.sim.side_name(u_side)]
		else:
			info_txt = "[S]%d · %s%s" % [screen.sim._eff_might(u), screen.sim.side_name(u_side),
				("　第 %d 顺位" % (idx_o + 1)) if idx_o >= 0 else ""]
		if not tags.is_empty():
			info_txt += "\n" + " ".join(tags)
		var info = Label.new()
		info.text = info_txt
		info.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		info.offset_top = (-(44.0 if not tags.is_empty() else 26.0))
		info.offset_bottom = -2.0
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		info.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(13))
		info.add_theme_color_override("font_color",
			screen.C_GOLD_HI if idx_o >= 0 else side_col.lightened(0.32))
		info.add_theme_stylebox_override("normal",
			screen._sb(Color(0.03, 0.05, 0.09, 0.90), Color(0, 0, 0, 0), 0, 4))
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(info)
		b.tooltip_text = "%s（战力 %d%s%s）" % [
			screen.sim.unit_name(u), screen.sim._eff_might(u),
			"，免疫伤害" if bool(u.get("immune", false)) else "",
			"，眩晕（本回合不造成战斗伤害）" if bool(u.get("stunned", false)) else ""]
		if confirm_only:
			b.disabled = true
		else:
			b.disabled = bool(u.get("immune", false))
			b.pressed.connect(Callable(screen, "_damage_pick").bind(int(u.get("uid", -1))))
		screen.damage_box.add_child(b)
	screen.damage_panel.visible = true




static func _combat_side_desc(screen: Variant, units: Array) -> String:
	var parts: Array = []
	for u in units:
		var d: Dictionary = u
		parts.append("%s %d" % [screen.sim.unit_name(d),
			int(d.get("eff_might", screen.sim._eff_might(d)))])
	return "、".join(parts) if not parts.is_empty() else "（无）"


## 一组参战单位的当前总战力（Might 汇总）。ctx 里可能是单位字典或 uid。


static func _combat_total_might(screen: Variant, units: Array) -> int:
	var total = 0
	for u in units:
		var d: Dictionary = u if u is Dictionary else screen.sim.unit_by_id(int(u))
		if not d.is_empty():
			total += screen.sim._eff_might(d)
	return total


## 战场总战力牌匾：深色玻璃底 + 阵营色描边 + 轻投影，不再是裸文字。


static func _make_bf_might_badge(screen: Variant, prefix: String, col: Color) -> Dictionary:
	var pc = PanelContainer.new()
	var sb: Variant = screen._sb(Color(0.035, 0.06, 0.10, 0.88),
		Color(col.r, col.g, col.b, 0.86), 1, 8)
	sb.shadow_color = Color(0, 0, 0, 0.46)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	pc.add_theme_stylebox_override("panel", sb)
	pc.custom_minimum_size = Vector2(74.0, 24.0)
	pc.size = Vector2(74.0, 24.0)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.z_index = 31
	var lab: Variant = screen._label(prefix + " 0", 13, col)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.add_theme_constant_override("outline_size", 2)
	lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.78))
	pc.add_child(lab)
	return {"panel": pc, "label": lab}




static func _update_bf_might_labels(screen: Variant) -> void:
	if screen.sim == null or screen.bf_might_labels.is_empty():
		return
	var bfs: int = 3 if screen.sim.pit_active else 2
	for bf in range(screen.bf_might_labels.size()):
		var pair: Dictionary = screen.bf_might_labels[bf]
		var ml: Label = pair.get("mine")
		var fl: Label = pair.get("foe")
		var mp: PanelContainer = pair.get("mine_panel")
		var fp: PanelContainer = pair.get("foe_panel")
		if ml == null or fl == null or mp == null or fp == null:
			continue
		if bf >= bfs:
			mp.visible = false
			fp.visible = false
			continue
		var mine: Array = screen.sim.units_in_bf(0, bf)
		var foes: Array = screen.sim.units_in_bf(1, bf)
		var show = not mine.is_empty() or not foes.is_empty()
		mp.visible = show
		fp.visible = show
		if not show:
			continue
		ml.text = "我 %d" % screen._combat_total_might(mine)
		fl.text = "敌 %d" % screen._combat_total_might(foes)




static func _damage_pick(screen: Variant, uid: int) -> void:
	var ds: Variant = int(screen.sim.pending_damage.get("side", 0))
	if screen._net_intent("choose_damage_target", [ds, uid]):
		screen.render()
		return
	screen.sim.choose_damage_target(ds, uid)
	screen.render()




static func _damage_auto_pressed(screen: Variant) -> void:
	var ds: Variant = int(screen.sim.pending_damage.get("side", 0))
	if screen._net_intent("auto_damage_assign", [ds]):
		screen.render()
		return
	screen.sim.auto_damage_assign(ds)
	screen.render()




static func _damage_confirm_pressed(screen: Variant) -> void:
	var ds: Variant = int(screen.sim.pending_damage.get("side", 0))
	if screen._net_intent("confirm_damage_assign", [ds]):
		screen.render()
		return
	screen.sim.confirm_damage_assign(ds)
	screen.render()


## 选牌浮层：pending_target 带 options 时（废牌堆取回 / 回收 / 指定对手手牌）
