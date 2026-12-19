extends RefCounted
## 与 BattleScreen 同步的布局常量（默认参数用）。
const CELL_W := 185.4
## BattleScreenRender（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func render(screen: Variant) -> void:
	if screen.sim == null or screen.turn_label == null:
		return
	# 菲兹等内部施法：把「手动支付」开关同步给 sim，并检查是否要弹窗。
	screen.sim.manual_pay_ui = screen.AppState.manual_power_pay
	screen.sim.manual_mana_ui = screen.AppState.manual_mana_pay
	# 终局不再弹任何待决窗：结算链/支付窗会盖住胜利弹窗。
	if int(screen.sim.winner) == -1:
		screen._maybe_open_fizz_pay()
		screen._maybe_open_exhaust_pay()
		screen._maybe_open_choice_pay()
		screen._maybe_open_equip_pay()
	if screen.target_picker_panel != null and screen.target_picker_panel.visible \
			and not screen._target_picker_applicable():
		screen._close_target_picker()
	# 顶栏副标题：全卡池 + 当前规则模式
	if screen.sub_label != null:
		screen.sub_label.text = "全卡池 · %s · 回合制战棋原型" % [
			"正常模式" if screen.AppState.format == "normal" else "狂野模式"]
		if not screen.sim.custom_player_deck.is_empty():
			screen.sub_label.text += " · 自建卡组「%s」" % screen.AppState.deck_name
	screen._render_hud()
	screen._render_sidebar()
	screen._render_runes()
	screen._render_board()
	# 战力变化浮字：卡片已按新战力重建，这里对比上次 render 的战力并飘字。
	screen._sync_might_change_fx()
	screen._render_standby_zones()
	screen._render_hand()
	screen._refresh_interaction()
	screen._refresh_undo_btns()
	screen._update_chain_window()
	screen._update_blade_dialog()
	screen._update_wrist_dialog()
	screen._update_morde_dialog()
	screen._refresh_counter_panel()
	screen._sync_scrim()
	# 结算呈现：任何一次 render 之后都先看引擎有没有「玩家必须看见」的击杀/回响结算。
	screen._drain_fx()
	# 「弹窗选择」设置：新出现的我方选目标待决 → 自动弹窗（单位 on_play 也覆盖）。
	screen._auto_open_target_picker()
	# [迅捷→] 装备 / 玩家侧待决：玩家在对手回合做完决策后，必须把 AI 唤回来继续，
	# 否则 _ai_tick 被 _pending_chain_block() 挡掉一次后就再没人重排 timer。
	if screen.sim.mode == "AI" and not screen._net_client() and screen.sim._ai_side_of(screen.sim.side) and screen.sim.phase == "MAIN" and screen.sim.winner == -1 \
			and not screen.replay_mode and not screen.fx_open and screen.sim.pending_target.is_empty() \
			and screen.sim.pending_counter.is_empty() and screen.ai_timer != null \
			and screen.ai_timer.is_stopped() and not screen._pending_chain_block():
		screen.gear_quick_pending_ai = false
		screen.ai_timer.start()
	# AI 的响应窗常在**玩家回合**打开：玩家出牌/打出 [反应] 装备上链后，
	# 结算链把优先行动权交给 AI（维护者 2026-12-02 战报：玩家 [反应] 打出
	# 挑战护手 → 选完宿主 → 「AI 获得优先行动权（闭环响应窗）」→ 卡死）。
	# 上面那道唤醒守卫要求 sim.side 是 AI 且 pending_counter 为空，两条都不满足，
	# ai_timer 永不启动 → _ai_tick 从不执行 → 窗口永远停在「等待 AI 响应…」。
	# 这里专门补：窗口 actor 是 AI 就唤回节拍，_ai_tick 的 pending_counter 分支
	# 会按 actor 决策/让过，human 侧窗口（actor=玩家）不碰。
	if screen.sim.mode == "AI" and not screen._net_client() and screen.sim.winner == -1 \
			and not screen.replay_mode and not screen.fx_open and screen.ai_timer != null and screen.ai_timer.is_stopped():
		var wake_actor: Variant = int(screen.sim.pending_counter.get("actor", -1))
		if wake_actor >= 0 and screen.sim._ai_side_of(wake_actor) and not screen._pending_chain_block():
			screen.ai_timer.start()
		else:
			# 同一条病根的另一半：**玩家回合**里打开的 AI 侧普通待决（守方伤害分配、
			# 伏击选目标等，见 _ai_tick 顶部新分支）。没有这一步，timer 只在
			# 「轮到 AI 且没有 counter 窗」时才启动，这些待决会一直悬着。
			var wake_pend: int = int(screen.sim.pending_actor())
			if wake_pend >= 0 and screen.sim._ai_side_of(wake_pend) \
					and not screen._pending_chain_block():
				screen.ai_timer.start()
	# 战报录制：稳定状态才存快照（渲染是全部状态变化的统一落点）。
	if not screen.replay_mode:
		screen._record_replay_snapshot()
		# 自动存档：每回合开始写一次，切后台/返回键另由 PlatformMobile 补写。
		if screen.sim != null and int(screen.sim.winner) == -1 and String(screen.sim.phase) == "MAIN" \
				and screen._sim_stable() and int(screen.sim.turn) != screen._last_saved_turn:
			screen._last_saved_turn = int(screen.sim.turn)
			screen.BattleSave.save_from_screen(screen)


## 待命区显隐：拖动可待命牌、或点击模式选中了可待命牌时，只亮你控制的战场。
## 拖拽中 button 不接点击（松手由 _drop_drag 统一处理），避免和 drop 双触发。


static func _render_standby_zones(screen: Variant) -> void:
	var active: Variant = not screen.ambush_place.is_empty() or (screen.drag_active and screen.drag_standby)
	var vs: Variant = screen._view_side()
	for bf in range(mini(2, screen.standby_zones.size())):
		var zb: Button = screen.standby_zones[bf]
		# 待命区域容量 1（107.3.b）：已有待命牌的战场不再显示放置热区。
		var show: bool = active and bf < screen.sim.control.size() \
			and int(screen.sim.control[bf]) == vs \
			and not screen.sim.ambush_zone_used("bf%d" % bf, vs)
		zb.visible = show
		if show:
			var sr: Variant = screen._standby_strip_rect(bf)
			zb.position = sr.position
			zb.size = sr.size
			zb.mouse_filter = Control.MOUSE_FILTER_IGNORE if screen.drag_active \
				else Control.MOUSE_FILTER_STOP
		else:
			zb.mouse_filter = Control.MOUSE_FILTER_IGNORE


## 点击待命区：选中态 / 已选中的可待命牌 → 落到对应战场。


static func _on_standby_zone_pressed(screen: Variant, bf: int) -> void:
	if screen.replay_mode or screen.drag_active:
		return
	if screen.ambush_place.is_empty() and screen.selected_hand >= 0:
		var vs: Variant = screen._view_side()
		var hand: Array = screen.sim.ps[vs]["hand"]
		if screen.selected_hand < hand.size():
			var cid: Variant = String(hand[screen.selected_hand])
			if bool(screen.sim.eff_of(cid).get("ambush", false)):
				screen.ambush_place = {"idx": screen.selected_hand, "cid": cid}
	if screen.ambush_place.is_empty():
		screen.hint("先选中一张带 [待命] 的手牌")
		return
	screen._try_place_ambush_at(bf)


## 统一的待命落位：点击（ambush_place）与拖拽（drag_standby）共用。
## idx_override/cid_override 供 _drop_drag 在清空 drag_* 之前传入。


static func _try_place_ambush_at(screen: Variant, bf: int, idx_override: int = -1,
		cid_override: String = "") -> bool:
	if screen.replay_mode:
		return false
	if not screen._human_turn():
		screen.hint("现在不是你的回合")
		return false
	var vs: Variant = screen._view_side()
	var idx = idx_override
	var cid = cid_override
	if idx < 0:
		if not screen.ambush_place.is_empty():
			idx = int(screen.ambush_place.get("idx", -1))
			cid = String(screen.ambush_place.get("cid", ""))
		elif screen.drag_active:
			idx = screen.drag_idx
			cid = screen.drag_cid
	var hand: Array = screen.sim.ps[vs]["hand"]
	if idx < 0 or idx >= hand.size() or String(hand[idx]) != cid:
		screen.ambush_place = {}
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.hint("手牌已变化，已取消 [待命] 布置")
		screen.render()
		return false
	if not bool(screen.sim.eff_of(cid).get("ambush", false)):
		screen.hint("「%s」没有 [待命]，不能待命" % screen.sim.card_name(cid))
		return false
	if bf < 0 or bf >= screen.sim.control.size() or int(screen.sim.control[bf]) != vs:
		screen.hint("[待命] 只能布置到你控制的战场")
		return false
	if screen.sim.ambush_zone_used("bf%d" % bf, vs):
		screen.hint("[待命] %s的待命区域已有正面朝下的卡牌（每处战场只能有 1 张）"
			% screen.sim.loc_label("bf%d" % bf))
		return false
	if not screen.sim.ambush_card_ok(vs, idx):
		screen.hint("无法待命：需要支付 [A]（任意特性 1 点符能，回收 1 枚符文）")
		return false
	# 手动回费：[待命] 的 [A] 费用先弹支付页。
	# 迅捷斥候会再弹「[1] 或 [C]」二选一（其中 [C] 分支由 choice_pay 再弹支付页），
	# 这里不能先替他付 [A]，否则会多收一笔。
	var teemo_choice: bool = screen.sim.legend_name_for(vs) == "迅捷斥候" \
		and screen.sim._cost_affordable(vs, {"energy": 1}) \
		and screen.sim._cost_affordable(vs, {"power_any": 1})
	var loc = "bf%d" % bf
	if not teemo_choice and screen._ability_pay_gate(vs, 1, "",
			Callable(screen, "_place_ambush_do").bind(vs, idx, cid, loc), 0):
		return true
	return screen._place_ambush_do(vs, idx, cid, loc)


## 真正布置 [待命]（手动支付确认后也回到这里）。


static func _place_ambush_do(screen: Variant, vs: int, idx: int, cid: String, loc: String) -> bool:
	if screen._net_intent("ambush_set", [vs, idx, loc]):
		screen.ambush_place = {}
		screen.drag_standby = false
		screen.selected_hand = -1
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()
		return true
	var did: bool = screen.sim.ambush_set(vs, idx, loc)
	if did:
		screen.ambush_place = {}
		screen.drag_standby = false
		screen.selected_hand = -1
		screen.reach.clear()
		screen.reach_attack.clear()
		if not screen.sim.pending_ambush_cost.is_empty():
			screen.hint("迅捷斥候：请选择 [待命] 的支付方式")
		else:
			screen.hint("已支付 [A]：「%s」面朝下布置到 %s · 长按可查看/同回合撤回" % [
				screen.sim.card_name(cid), screen.sim.loc_label(loc)])
	else:
		# 时机/费用已变：丢弃未消费的支付偏好，避免串到下一次支付。
		screen.sim.clear_manual_recycle(vs)
		screen.hint("[待命] 布置失败（需支付 [A]，且只能放在你控制的战场）")
	screen.render()
	return did


## 符文格的底板样式：必须用 StyleBoxFlat 手绘。
## 不能借用 `_glass`（E1 九宫格面板）——那套九宫格里衬 44px，直接把 42×58 的
## 格子撑成 88×88 并把卡图挤成 0×0（符文只剩一块空底板）。


static func _rune_box_style(screen: Variant, dc: Color, border_a: float = 0.95) -> StyleBoxFlat:
	var st = StyleBoxFlat.new()
	st.bg_color = Color(dc.r * 0.16, dc.g * 0.16, dc.b * 0.22, 0.94)
	# 休眠只靠「横置 90°」表达；边框/底色不跟着变暗（维护者：直接横置就够了）。
	st.border_color = Color(dc.r, dc.g, dc.b, border_a)
	st.set_border_width_all(1)
	st.set_corner_radius_all(6)
	st.content_margin_left = 2.0
	st.content_margin_right = 2.0
	st.content_margin_top = 2.0
	st.content_margin_bottom = 2.0
	return st


## 符文区读数徽章：总数（已召出到场上的枚数 / 12）与当前活跃（可付法力）枚数。
## 我方左下 / 对手右上共用，位置由各栏自己摆。


static func _rune_zone_counter(screen: Variant, edge: Color) -> Label:
	var l: Variant = screen._label("符文 0/12 · 活跃 0", 12, screen.C_TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.size = Vector2(206.0, 24.0)
	var st: Variant = screen._badge(Color(0.045, 0.075, 0.13, 0.82), 9, 3)
	st.content_margin_left = 10.0
	st.content_margin_right = 10.0
	st.content_margin_top = 2.0
	st.content_margin_bottom = 2.0
	st.border_color = Color(edge.r, edge.g, edge.b, 0.60)
	l.add_theme_stylebox_override("normal", st)
	l.tooltip_text = screen.UiText.wrap_tip(
		"符文区读数：总数 = 已召出到场上的符文枚数（场上 + 符文库恒为 12）；" +
		"活跃 = 当前可支付 1 点法力的符文（休眠横置的不算）。")
	return l


## 单枚符文的视觉单元（面板 + 卡图 + tooltip）。场上格位与飞行中的幻影卡共用，
## 保证「飞过去的那张」和「落位后的那张」长得完全一样，落位时不跳变。


static func _make_rune_slot(screen: Variant, r: Dictionary, w: float, h: float) -> PanelContainer:
	var d = String(r.get("domain", ""))
	var dc: Variant = screen._domain_color(d)
	var ex = bool(r.get("exhausted", false))
	var slot = PanelContainer.new()
	slot.custom_minimum_size = Vector2(w, h)
	slot.size = Vector2(w, h)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	slot.add_theme_stylebox_override("panel", screen._rune_box_style(dc))
	var pic = TextureRect.new()
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.offset_left = 2
	pic.offset_top = 2
	pic.offset_right = -2
	pic.offset_bottom = -2
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = screen._rune_tex(r)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(pic)
	# 休眠不再压暗：横置 90° 本身就是休眠的语言，压暗会让「活跃/休眠」多出一种冗余色差。
	# 身份 + 自然不透明度：重绘后靠它把「还在飞的那枚」重新认出来并保持隐形
	slot.set_meta("rune", r)
	slot.set_meta("nat_a", slot.modulate.a)
	slot.tooltip_text = screen.UiText.wrap_tip("%s符文 · %s\n%s" % [
		screen.sim.domain_label(d),
		"已横置（不算法力）" if ex else "已准备（可付 1 法力）",
		"已准备：可支付 1 法力；回收可换 1 点同色符能" if not ex else
		"下回合唤醒后恢复为法力"])
	return slot


## 回合召出符文：堆顶轻弹一下 + 每枚符文从堆顶逐张飞出、落位、爆光环。
## 时序：抽牌 0.10 + 抬起 0.14 + 飞行 0.26 ≈ 0.5 秒，多张之间错开 0.10 秒。


static func _play_rune_channel_fx(screen: Variant, pending: Array, foe: bool = false) -> void:
	# 双方共用同一套：从各自符文堆顶抽出 → 划弧飞向格位 → 落位爆光环。
	# 对手侧只是起点/落点/图层换成右上的那套控件，参数完全对称。
	var layer: Control = screen.foe_rune_fx_layer if foe else screen.rune_fx_layer
	if layer == null or not screen.AppState.fx_card_anim_on():
		# 没有特效层 / 设置「卡牌动效」关闭：符文直接就位。
		# 这一步不能省 —— 渲染时新格位是隐形的（等飞牌落位才显形），
		# 不恢复就会永久看不见。顺带清掉飞行标记：不会再有落位回调。
		screen._restore_all_rune_slots()
		return
	if foe:
		screen.foe_rune_channel_fx_count += pending.size()
	else:
		screen.rune_channel_fx_count += pending.size()
	var from: Variant = screen._rune_pile_center(foe)
	screen._flash_rune_pile(foe)
	var field: Control = screen.foe_rune_field if foe else screen.rune_field_box
	if field == null:
		field = screen.rune_field_box
	if field == null:
		return
	for k in range(pending.size()):
		var slot = pending[k][0] as Control
		var r: Dictionary = pending[k][1]
		if slot == null or not is_instance_valid(slot):
			continue
		var to_c: Vector2 = field.position + slot.position + slot.size * 0.5
		# 对手侧动画层是全屏坐标，格位坐标要加上符文区的偏移
		if foe and field == screen.foe_rune_field:
			to_c += screen.foe_rune_zone.position
		# 落位姿态跟真实格位一致（格位若带旋转/缩放，飞牌最后也要转过去），
		# 否则落地瞬间会「啪」地一下跳一下。
		# 错开 0.09 秒出场，但最多错 5 档：一次召出很多张（[获得] N 法力）时
		# 不能让第 12 张等 1 秒以上，否则场上看起来像「符文没画全」。
		# 对手符文堆紧挨着统计文字，抬升别太高，免得幻影卡整块压住「准备 N/12」
		screen._fly_rune_card(r, from, to_c, 0.09 * float(mini(k, 5)), layer,
			slot.rotation, slot.scale, 12.0 if foe else 30.0)


## 把所有符文格位恢复成自然不透明度，并清空飞行标记。
## 用于「卡牌动效关闭 / 没有特效层」的直达路径：不会再有落位回调来显形，
## 隐藏着的格位必须在这里就地恢复（否则符文会永久看不见）。
## 注意：pending 里每项是 [slot, r] 两元素，格位的自然不透明度存在 meta "nat_a"。


static func _restore_all_rune_slots(screen: Variant) -> void:
	screen._fx_flying_runes.clear()
	for box in [screen.rune_field_box, screen.foe_rune_field]:
		if box == null or not is_instance_valid(box):
			continue
		for ch in (box as Control).get_children():
			var c = ch as Control
			if c != null:
				c.modulate.a = float(c.get_meta("nat_a", 1.0))


## 飞行幻影卡：从堆顶被「抽」出来 → 抬升 → 划弧飞向格位 → 落位时真实格位显形 + 光环。
## 回调里只带 instance_id（整数），不捕获节点：render 中途重建格位时，
## 已释放的节点不会把 lambda 捕获变成空引用而报错。


static func _fly_rune_card(screen: Variant, r: Dictionary, from_c: Vector2, to_c: Vector2, delay: float,
		layer: Control = null, end_rot: float = 0.0,
		end_scale: Vector2 = Vector2.ONE, lift_px: float = 30.0) -> void:
	if layer == null:
		layer = screen.rune_fx_layer
	if layer == null:
		return
	if not screen._fx_is_flying(r):
		screen._fx_flying_runes.append(r)
	var ghost: Variant = screen._make_rune_slot(r, screen.RUNE_RACK_SLOT_W, screen.RUNE_RACK_SLOT_H)
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.size = Vector2(screen.RUNE_RACK_SLOT_W, screen.RUNE_RACK_SLOT_H)
	ghost.pivot_offset = ghost.size * 0.5
	ghost.position = from_c - ghost.size * 0.5
	ghost.scale = Vector2(0.55, 0.55)
	ghost.rotation = deg_to_rad(-18.0) + end_rot
	# 幻影卡沿用该符文自己的自然不透明度（横置符文 0.92），落位时不跳变
	var ghost_a: float = ghost.modulate.a
	ghost.modulate.a = 0.0
	ghost.z_index = 5
	layer.add_child(ghost)
	var lift = from_c - ghost.size * 0.5 + Vector2(0.0, -lift_px)
	# 飞行途中升到 128 宽的大卡面：抽出来是一张正常大小的牌，
	# 落位时再缩回 84 宽的小卡槽——避免"半张小卡飞过去"的糊感
	var std_sc: Variant = 128.0 / screen.RUNE_RACK_SLOT_W
	var tw: Variant = screen.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(ghost, "modulate:a", ghost_a, 0.10)
	tw.parallel().tween_property(ghost, "scale", Vector2.ONE * std_sc, 0.16) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(ghost, "position", lift, 0.14) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(ghost, "rotation", end_rot, 0.22)
	tw.tween_property(ghost, "position", to_c - ghost.size * 0.5, 0.26) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(ghost, "scale", end_scale, 0.26)
	tw.tween_callback(screen._rune_card_landed.bind(
		ghost.get_instance_id(), r, to_c, layer))




static func _rune_card_landed(screen: Variant, ghost_id: int, r: Dictionary, at: Vector2,
		layer: Control = null) -> void:
	var ghost = instance_from_id(ghost_id) as Node
	if ghost != null:
		ghost.queue_free()
	screen._fx_unmark_flying(r)
	# 落位时按符文身份重新找格位：飞行途中只要重绘过一次，格位节点就是新造的，
	# 之前捕获的 instance_id 已经失效。找不到 = 这枚符文已被消耗，幻影卡飞完即散。
	var slot: Variant = screen._find_rune_slot(r)
	if slot != null:
		slot.modulate.a = float(slot.get_meta("nat_a", 1.0))
	screen._rune_land_ring(at, layer)
	# 星辉符文激活：符能徽记弹出 + 金环外扩（字形用官方符能图标）
	screen._play_star_fx_rune(String(r.get("domain", "")), at, layer)


## 该符文是否还在飞（按字典身份比较，避免重绘后重复播动画）。


static func _fx_is_flying(screen: Variant, r: Dictionary) -> bool:
	for x in screen._fx_flying_runes:
		if is_same(x, r):
			return true
	return false




static func _fx_unmark_flying(screen: Variant, r: Dictionary) -> void:
	for i in range(screen._fx_flying_runes.size() - 1, -1, -1):
		if is_same(screen._fx_flying_runes[i], r):
			screen._fx_flying_runes.remove_at(i)


## 按符文身份在双侧格位里找当前节点。


static func _find_rune_slot(screen: Variant, r: Dictionary) -> Control:
	for box in [screen.rune_field_box, screen.foe_rune_field]:
		if box == null or not is_instance_valid(box):
			continue
		for ch in (box as Control).get_children():
			if ch.has_meta("rune") and is_same(ch.get_meta("rune"), r):
				return ch as Control
	return null


## 落位光环：金色描边方框从 0.8 倍扩散到 1.7 倍并淡出，给「这枚是新召出的」一个落点反馈。
## 落点反馈：一团很淡的金色柔光（径向渐变贴图），只「亮一下」表示东西落地了。
## 旧版是金色描边圆角框从 0.8 扩散到 1.7 倍 —— 维护者 2026-11-16 反馈「黄框扩散
## 太显眼太丑」，改为无边框、无扩散位移的柔光呼吸。


static func _rune_land_ring(screen: Variant, at: Vector2, layer: Control = null) -> void:
	if layer == null:
		layer = screen.rune_fx_layer
	if layer == null:
		return
	# 设置「战斗特效」关闭：不播落位柔光（落位本身仍由卡牌动效/显形保证）。
	if not screen.AppState.fx_battle_on():
		return
	var glow = TextureRect.new()
	glow.texture = screen.TEX_RAIL_GLOW
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.modulate = Color(1.0, 0.92, 0.70, 0.42)
	var sz: Variant = Vector2(screen.RUNE_RACK_SLOT_W, screen.RUNE_RACK_SLOT_H) * 1.35
	glow.size = sz
	glow.position = at - sz * 0.5
	glow.pivot_offset = sz * 0.5
	glow.scale = Vector2(0.92, 0.92)
	glow.z_index = 6
	layer.add_child(glow)
	var tw: Variant = screen.create_tween()
	tw.set_parallel(true)
	tw.tween_property(glow, "scale", Vector2(1.04, 1.04), 0.26) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(glow, "modulate:a", 0.0, 0.26).set_delay(0.03)
	tw.chain().tween_callback(glow.queue_free)


## 符文堆被抽卡的反馈：整体轻弹一下（缩放回弹），暗示「堆顶少了一张」。


static func _flash_rune_pile(screen: Variant, foe: bool = false) -> void:
	var root: Control = screen.foe_rune_pile_root if foe else screen.rune_pile_root
	if root == null:
		return
	# 设置「卡牌动效」关闭：堆顶不弹。
	if not screen.AppState.fx_card_anim_on():
		return
	var tw: Variant = screen.create_tween()
	tw.tween_property(root, "scale", Vector2(1.10, 1.10), 0.10) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "scale", Vector2.ONE, 0.26) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)




static func _render_runes(screen: Variant) -> void:
	# AI 模式下始终显示「你（side 0）」的符文资源；热座模式下显示当前行动方。
	var s: int = screen._view_side()
	var p: Dictionary = screen.sim.ps[s]
	var field: Array = p["rune_field"]
	var deck: Array = p["rune_deck"]
	# 横向网格：只画场上实际存在的符文（不画空槽占位/影子），使用过的横置 90°。
	# 参考客户端底部条：符文在牌堆上方 4 列排开，一眼能数出准备了几枚。
	for ch in screen.rune_field_box.get_children():
		screen.rune_field_box.remove_child(ch)
		ch.queue_free()
	var n: int = field.size()
	# 「本回合召出」判定：与本侧上一次渲染的符文数比较，尾部多出来的那几枚
	# 就是刚 channel 进场的符文（引擎永远 append 到 rune_field 末尾）。
	# 换边（热座）/ 首次渲染不播动画，避免开局一次性闪一片。
	var fresh_from: int = n
	if screen._prev_rune_side == s and screen._prev_rune_count >= 0 and n > screen._prev_rune_count:
		fresh_from = screen._prev_rune_count
	screen._prev_rune_count = n
	screen._prev_rune_side = s
	var pending: Array = []   # [[slot, rune, 落位后的 alpha], ...]
	# 单排堆叠步进：≤6 枚用宽松步进基本不叠；更多时按区宽收拢（12 枚 ≈45px），
	# 永远只排一排（维护者拍板：不许两排）。
	var rack_step: Variant = screen.RUNE_RACK_STEP_X
	if n > 1:
		rack_step = minf(rack_step,
			(screen.RUNE_ZONE_W - screen.RUNE_RACK_SLOT_W - 16.0) / float(n - 1))
		rack_step = maxf(rack_step, screen.RUNE_RACK_MIN_STEP)
	for i in range(n):
		var r: Dictionary = field[i]
		var ex = bool(r["exhausted"])
		var slot: Variant = screen._make_rune_slot(r, screen.RUNE_RACK_SLOT_W, screen.RUNE_RACK_SLOT_H)
		# 单排贴区底：休眠横置 90° 后按比例缩小，占位宽恰好回到槽宽，不额外压邻卡
		slot.position = Vector2(float(i) * rack_step,
			screen.RUNE_ZONE_H - screen.RUNE_RACK_SLOT_H - 16.0)
		slot.pivot_offset = Vector2(screen.RUNE_RACK_SLOT_W, screen.RUNE_RACK_SLOT_H) * 0.5
		# 休眠 = 真实横置（顺时针转 90°，卡牌游戏的视觉母语）；
		# 转完按 SLOT_W/SLOT_H 缩小，横置后的占位宽恰好回到 SLOT_W，不额外压邻卡
		if ex:
			# 休眠只做横置旋转，不再缩小：活跃/休眠符文视觉尺寸保持一致。
			slot.rotation = PI * 0.5
		screen.rune_field_box.add_child(slot)
		if screen._fx_is_flying(r):
			# 上一次重绘时这枚还在飞：新格位继续隐形，落位回调会按身份认到它
			slot.modulate.a = 0.0
		elif i >= fresh_from and not screen.fx_open:
			# 先隐形，等飞牌真正落到格位才显形（否则会「先出现再飞过来」穿帮）
			pending.append([slot, r])
			slot.modulate.a = 0.0
	# 堆叠厚度随符文库剩余张数变化：剩 12 张最厚，抽空变半透明底
	screen._sync_rune_pile_depth(deck.size())
	if not pending.is_empty():
		screen._play_rune_channel_fx(pending)
	var ready: int = screen.sim.ready_runes(s)
	if screen.rune_total_label != null:
		screen.rune_total_label.text = "符文 %d/12 · 活跃 %d" % [field.size(), ready]
	screen._render_pool_label(s)
	screen.rune_energy_label.text = "法力 %d · 准备 %d/12" % [ready, ready]
	# 标题只留三个字：符文张数由上方的符文堆角标表达，这里不再重复「牌堆 N」
	screen.rune_count_label.text = "符文区"
	# 分色符能：某色可付点数 = 场上该色符文数（横置/未横置均可回收）
	for ch in screen.rune_power_box.get_children():
		screen.rune_power_box.remove_child(ch)
		ch.queue_free()
	for d in screen.sim.domain_identity:
		var dd = String(d)
		var total: int = screen.sim.field_runes_of(s, dd)
		var rdy: int = 0
		for r in field:
			if String(r["domain"]) == dd and not bool(r["exhausted"]):
				rdy += 1
		var txt = "● %s 符能 %d (备 %d)" % [screen.sim.domain_label(dd), total, rdy]
		var chip: Variant = screen._label(txt, 9, screen._domain_color(dd))
		screen.rune_power_box.add_child(chip)
	screen._render_foe_runes()


## 法力池 / 符能池视觉化：法力 = SVG 圈 + 中心数字；符能池 = 各领域符能图 + 数量。
## 符能图按 power_pool 字典的领域键动态生成（单域名 / any 全覆盖 7 张图）。


static func _render_pool_label(screen: Variant, s: int) -> void:
	if screen.rune_pool_label == null:
		return
	var mp: Variant = int(screen.sim.mana_pool[s])
	var dp: Variant = int(screen.sim.duel_mana_pool[s])
	var pp: int = int(screen.sim.power_pool_total(s))
	# 法力为 0 时整块隐藏法力圈（含中心数字），符能图标自动左移补位；不为 0 才显示。
	if screen.pool_mana_wrap != null:
		screen.pool_mana_wrap.visible = (mp + dp) > 0
	# 法力圈：普通池 + 对决专用池合并显示（对决部分在对决面板另有细项，不在此重复）
	if screen.pool_mana_label != null:
		screen.pool_mana_label.text = str(mp + dp)
	if screen.pool_mana_ring != null:
		# 圈本体恒定蓝色 SVG；对决专用法力只把中心数字染金，避免整圈被 modulate 染绿
		screen.pool_mana_ring.modulate = Color.WHITE
	if screen.pool_mana_label != null:
		screen.pool_mana_label.add_theme_color_override("font_color",
			Color(1.0, 0.86, 0.55) if dp > 0 else Color(0.82, 0.93, 1.0))

	# 符能图标条：先清空上一帧，再按当前池内容重建。
	if screen.pool_power_icons == null:
		return
	for ch in screen.pool_power_icons.get_children():
		screen.pool_power_icons.remove_child(ch)
		ch.queue_free()
	var pool: Dictionary = screen.sim.power_pool[s]
	# 稳定排序：any 排最前，其余按领域 palette 顺序，避免每帧重排闪动。
	var keys: Array = pool.keys()
	keys.sort_custom(func(a, b) -> bool:
		var ka = String(a)
		var kb = String(b)
		if ka == "any":
			return true
		if kb == "any":
			return false
		return ka < kb)
	for k in keys:
		var domain = String(k)
		var n = int(pool[k])
		if n <= 0:
			continue
		screen.pool_power_icons.add_child(screen._make_pool_power_chip(domain, n))
	# 金币 [A]：独立的任意色符能储备（支付弹窗里可自选，自动模式优先使用）。
	var coin_n: Variant = int(screen.sim.coin_power[s])
	if coin_n > 0:
		screen.pool_power_icons.add_child(screen._make_coin_chip(coin_n))
	# 限装备符能（山隐之焰的 [A]）：与通用符能分开显示，金色调制提示用途受限。
	var gear_n: Variant = int(screen.sim.gear_power[s])
	if gear_n > 0:
		screen.pool_power_icons.add_child(screen._make_gear_power_chip(gear_n))

	var parts: Array = []
	for k in keys:
		var d = String(k)
		parts.append("%s %d" % ["任意" if d == "any" else screen.sim.domain_label(d),
			int(pool[d])])
	var detail = "符能池：" + ("、".join(parts) if not parts.is_empty() else "空")
	if coin_n > 0:
		detail += " · 金币 [A] %d" % coin_n
	if gear_n > 0:
		detail += " · 限装备 [A] %d" % gear_n
	screen.rune_pool_label.tooltip_text = screen.UiText.wrap_tip(
		"法力池 %d（对决专用 %d）+ 符能池 %d\n%s\n\n" % [mp, dp, pp, detail] +
		"法力显示在上方的蓝色圈内；符能按领域显示对应符能图 + 数量。\n" +
		"符文产出的资源先进入池，付款时优先扣池，回合结束清零。\n" +
		"· 横置一枚符文 → 法力 +1\n" +
		"· 回收一枚符文 → 符能 +1（按领域）\n" +
		"· 回收一枚活跃符文 → 符能 +1 且法力 +1\n" +
		"· 金币 [A]：发动金币指示物获得，任意色符能；手动模式在支付弹窗里自选，自动模式优先使用")


## 金币 [A] 储备格：发动金币换来的就是「任意色符能」，直接复用彩色符能图 + 数量角标。
## 和符能池同一套视觉，不再用金币指示物的小卡图（太小、和符能图标风格不统一）。


static func _make_coin_chip(screen: Variant, n: int) -> Control:
	var chip: Variant = screen._make_pool_power_chip("any", n)
	chip.tooltip_text = screen.UiText.wrap_tip(
		"金币 [A] ×%d\n任意色符能，支付时抵 1 点；本回合结束清零。" % n)
	return chip


## 限装备符能格（山隐之焰）：只能付装备 / [装配] / 装备技能，金色调制与通用符能区分。


static func _make_gear_power_chip(screen: Variant, n: int) -> Control:
	var chip: Variant = screen._make_pool_power_chip("any", n)
	chip.modulate = Color(1.0, 0.86, 0.55)
	chip.tooltip_text = screen.UiText.wrap_tip(
		"限装备符能 ×%d
山隐之焰的 [A]：只能用于打出装备、支付 [装配] 费用或发动装备技能；本回合结束清零。" % n)
	return chip


## 单个符能池格子：符能图（领域对应）+ 右下角数量角标。


static func _make_pool_power_chip(screen: Variant, domain: String, n: int) -> Control:
	var chip = Control.new()
	chip.custom_minimum_size = Vector2(44.0, 50.0)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.tooltip_text = "任意符能" if domain == "any" else (screen.sim.domain_label(domain) + "符能")
	var tex_path = "res://assets/ui/runes/rune_%s.png" % ("rainbow" if domain == "any" else domain)
	var icon = TextureRect.new()
	icon.texture = load(tex_path)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# 红符能（fury）是空心三角，视觉面积天然小于其他图形，单独放大到 44px 补齐观感。
	var is_fury = domain == "fury"
	var icon_sz = 44.0 if is_fury else 32.0
	icon.position = Vector2((44.0 - icon_sz) * 0.5, -3.0 if is_fury else 1.0)
	icon.size = Vector2(icon_sz, icon_sz)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(icon)
	# 数量角标：图标下方独立深色圆角底 + 金色数字，从符能图里跳出来
	var badge_bg = Panel.new()
	badge_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bsb = StyleBoxFlat.new()
	bsb.bg_color = Color(0.03, 0.06, 0.11, 0.92)
	bsb.set_corner_radius_all(7)
	bsb.border_color = Color(0.85, 0.70, 0.38, 0.85)
	bsb.set_border_width_all(1)
	badge_bg.add_theme_stylebox_override("panel", bsb)
	# 角标下移到图标正下方（图标底部 y≈33-41，角标从 y=34 起），只轻贴不叠压图案。
	# 框高 18 + 数字同高居中，修正字形基线导致的「数字贴框底」错位。
	badge_bg.position = Vector2(7.0, 33.0)
	badge_bg.size = Vector2(24.0, 18.0)
	chip.add_child(badge_bg)
	var badge = Label.new()
	badge.text = str(n)
	badge.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(13))
	badge.add_theme_color_override("font_color", Color(1.0, 0.92, 0.66))
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.position = Vector2(7.0, 33.0)
	badge.size = Vector2(24.0, 18.0)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(badge)
	return chip


## 对手符文栏：与我的符文栏同尺寸、同槽位，只是从右往左铺（水平镜像）。
## 符文是公开信息（107.2.c），对局时能直接读出「对手这回合攒了几枚」。


static func _render_foe_runes(screen: Variant) -> void:
	if screen.foe_rune_field == null:
		return
	for ch in screen.foe_rune_field.get_children():
		screen.foe_rune_field.remove_child(ch)
		ch.queue_free()
	var s: int = 1 - screen._view_side()
	var p: Dictionary = screen.sim.ps[s]
	var field: Array = p["rune_field"]
	var rdy: int = screen.sim.ready_runes(s)
	if screen.foe_rune_info != null:
		screen.foe_rune_info.text = "%s · 法力 %d · 准备 %d/12 · 池 %d/%d" % [
			screen._side_label(s), rdy, field.size(),
			int(screen.sim.mana_pool[s]) + int(screen.sim.duel_mana_pool[s]),
			screen.sim.power_pool_total(s)]
	if screen.foe_rune_deck_label != null:
		screen.foe_rune_deck_label.text = str((p["rune_deck"] as Array).size())
	if screen.foe_rune_total_label != null:
		# 敌方手牌数从顶部红字移入此标签（维护者 2026-11-24）：手牌是公开信息。
		screen.foe_rune_total_label.text = "符文 %d/12 · 活跃 %d · 手牌 %d" % [
			field.size(), rdy, screen.foe_hand_n]
	var n: int = field.size()
	# 与我的符文栏同一套「新增即为召出」判定：多出来的尾部几枚从对手符文堆顶飞过来。
	var fresh_from: int = n
	if screen._prev_foe_rune_side == s and screen._prev_foe_rune_count >= 0 and n > screen._prev_foe_rune_count:
		fresh_from = screen._prev_foe_rune_count
	screen._prev_foe_rune_count = n
	screen._prev_foe_rune_side = s
	var pending: Array = []
	# 与我方同一套单排收拢步进；锚定区右缘、从右往左铺（180° 镜像我方的从左往右）。
	# 敌方基地带右端就是装备区（同一水平带），装备卡右对齐铺在区右缘——
	# 符文格位因此按装备实际占用宽度让出右缘，否则 12 枚符文会压到敌方装备上。
	var foe_gear_gap: float = 0.0
	var foe_base_gear: Variant = screen._base_gear(screen._band_side(1))
	if foe_base_gear.size() > 0:
		foe_gear_gap = minf(screen.GEAR_ZONE_RESERVE,
			12.0 + 90.0 * float(foe_base_gear.size()))
	var foe_rack_w: float = screen.RUNE_ZONE_W - foe_gear_gap
	var foe_step: Variant = screen.RUNE_RACK_STEP_X
	if n > 1:
		foe_step = minf(foe_step,
			(foe_rack_w - screen.RUNE_RACK_SLOT_W - 16.0) / float(n - 1))
		foe_step = maxf(foe_step, screen.RUNE_RACK_MIN_STEP)
	for i in range(n):
		var r: Dictionary = field[i]
		var slot: Variant = screen._make_rune_slot(r, screen.RUNE_RACK_SLOT_W, screen.RUNE_RACK_SLOT_H)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.position = Vector2(
			foe_rack_w - screen.RUNE_RACK_SLOT_W - float(i) * foe_step,
			screen.RUNE_ZONE_H - screen.RUNE_RACK_SLOT_H - 16.0)
		slot.pivot_offset = Vector2(screen.RUNE_RACK_SLOT_W, screen.RUNE_RACK_SLOT_H) * 0.5
		# 对手侧同样休眠横置（与我方同一套表达，规则 107.2.c 公开信息）：
		# 只旋转、不缩小/压暗，活跃与休眠的卡面尺寸保持一致。
		if bool(r.get("exhausted", false)):
			slot.rotation = PI * 0.5
		screen.foe_rune_field.add_child(slot)
		if screen._fx_is_flying(r):
			slot.modulate.a = 0.0
		elif i >= fresh_from and not screen.fx_open:
			pending.append([slot, r])
			slot.modulate.a = 0.0
	screen._sync_foe_rune_pile_depth((p["rune_deck"] as Array).size())
	if not pending.is_empty():
		screen._play_rune_channel_fx(pending, true)


## 基地装备区只展示「还在基地」的装备：
## [部署] 装备已经挂在战场上；[装配] 装备已经贴附到宿主单位上——跟随宿主渲染在
## 单位卡右下角（点击小卡即可使用其 [强化]/[T]）。两类都不再在基地里重复显示
## （维护者 2026-11-17：已装配装备不该再出现在基地）。


static func _base_gear(screen: Variant, s: int) -> Array:
	var out: Array = []
	for g in (screen.sim.gear[s] as Array):
		var gd = g as Dictionary
		if bool(gd.get("deployed", false)) or int(gd.get("host_uid", -1)) >= 0:
			continue
		out.append(gd)
	return out


## 2026-12-02 维护者：装备像单位一样叠放。卡面固定中间尺寸，不再按件数收窄。


static func _gear_card_w(screen: Variant, cnt: int, zone_w: float) -> float:
	if cnt <= 0:
		return 0.0
	return screen.CARD_MID_W


## 装备叠放步进：与单位 _unit_overlap_ratio 同口径（叠压 42% / 手机 22%），
## 区间不足时再按可用宽度自动加大重叠，保证任意件数都排得下。


static func _gear_step(screen: Variant, cnt: int, zone_w: float) -> float:
	if cnt <= 1:
		return 0.0
	var avail: float = maxf(0.0, zone_w - 16.0)
	var overlap: float = screen.CARD_MID_W * screen._unit_overlap_ratio()
	var total: float = float(cnt) * screen.CARD_MID_W - float(cnt - 1) * overlap
	if total > avail:
		overlap = (float(cnt) * screen.CARD_MID_W - avail) / float(cnt - 1)
	# 最少露 22px（维护者：露太多不算叠、太少点不到）
	overlap = minf(overlap, screen.CARD_MID_W - 22.0)
	return screen.CARD_MID_W - overlap


## 装备区贴右对齐时实际铺开的宽度（固定卡宽 + 重叠步进）：单位带只需让开这段。


static func _gear_occupied_w(screen: Variant, cnt: int, zone_w: float) -> float:
	if cnt <= 0:
		return 0.0
	return screen.CARD_MID_W + screen._gear_step(cnt, zone_w) * float(cnt - 1)


## 本侧基地里「还留在基地」的装备实际占用的右缘宽度（0 = 无装备）。


static func _base_gear_reserve(screen: Variant, sd: int) -> float:
	var cnt: int = screen._base_gear(screen._band_side(sd)).size()
	if cnt <= 0:
		return 0.0
	return screen._gear_occupied_w(cnt, screen.GEAR_ZONE_RESERVE if sd == 0 else screen.FOE_GEAR_W)




static func _render_hud(screen: Variant) -> void:
	var p0: Dictionary = screen.sim.ps[0]
	var p1: Dictionary = screen.sim.ps[1]
	var cur: Dictionary = screen.sim.ps[screen.sim.side]
	var view_side: int = screen._view_side()
	var foe_side: int = 1 - view_side
	var who: String = screen.sim.side_name(screen.sim.side)
	# 纯自对弈没有「你/对手」的固定归属：回合横幅按坐次写「玩家 1/2」，
	# 否则换边后会把当前行动方标成「对手的回合」（2026-11-27 坐次切换）。
	var hotseat_names: bool = screen.sim.mode == "hotseat"
	if hotseat_names:
		who = "玩家 %d" % (int(screen.sim.side) + 1)
	# 调度阶段还没开始回合：第一回合归掷硬币定下的先手方（sim.first_side）
	if screen.sim.phase == "MULLIGAN":
		who = ("玩家 %d" % (int(screen.sim.first_side) + 1)) if hotseat_names \
			else screen.sim.side_name(int(screen.sim.first_side))
	screen.turn_label.text = "第 %d 回合 · %s 的回合%s" % [
		screen.sim.turn, who, " · 开局调度" if screen.sim.phase == "MULLIGAN" else ""]
	# 右栏内宽约 260px：拆成两行，避免窄容器把「比分 1:0」拆成「1」和「: 0」。
	screen.res_label.text = "法力 %d（符文）· 池 法%d/符%d · 牌库 %d · 手牌 %d\n比分 %d:%d" % [
		int(cur["mana"]), int(screen.sim.mana_pool[screen.sim.side]) + int(screen.sim.duel_mana_pool[screen.sim.side]),
		screen.sim.power_pool_total(screen.sim.side), (cur["deck"] as Array).size(),
		(cur["hand"] as Array).size(), int(p0["score"]), int(p1["score"])]
	screen.rune_label.text = "符文 %d/12 · %s\n符文库 %d" % [
		int(cur["runes"]), screen.sim.rune_summary(screen.sim.side),
		(cur["rune_deck"] as Array).size()]
	var bf_parts: Array = []
	for b in range(3 if screen.sim.pit_active else 2):
		var ctrl = "无"
		if screen.sim.control[b] == 0:
			ctrl = "你控"
		elif screen.sim.control[b] == 1:
			ctrl = "敌控"
		var mine_bf: Array = screen.sim.units_in_bf(0, b)
		var foe_bf: Array = screen.sim.units_in_bf(1, b)
		var part = "%s %s %s %d/%d" % [
			"A" if b == 0 else ("B" if b == 1 else "巢"),
			screen.sim.bf_label(b), ctrl, mine_bf.size(), foe_bf.size()]
		# 有人的战场显示双方总战力（Might 汇总），空战场不占篇幅。
		if not mine_bf.is_empty() or not foe_bf.is_empty():
			part += " 战力 %d:%d" % [
				screen._combat_total_might(mine_bf), screen._combat_total_might(foe_bf)]
		bf_parts.append(part)
	screen.bf_label.text = " · ".join(bf_parts)
	screen._update_bf_might_labels()
	screen.score_big.text = str(int(p0["score"]))
	screen.score_foe.text = str(int(p1["score"]))
	if screen.xp_mine != null:
		screen.xp_mine.text = "经验 %d" % screen.sim.xp_of(view_side)
	if screen.xp_foe != null:
		screen.xp_foe.text = "经验 %d" % screen.sim.xp_of(foe_side)
	screen.score_big.add_theme_color_override("font_color", screen.C_GOLD if screen.sim.side == 0 else screen.C_P0)
	screen.score_foe.add_theme_color_override("font_color", screen.C_GOLD if screen.sim.side == 1 else screen.C_P1)
	screen._render_points_rail(int(p0["score"]), int(p1["score"]))
	# 牌堆显示「下方基地带所属玩家」的牌：纯自对弈换坐次时跟着视角切。
	# 角标只放数字，标题/说明已在卡背下方单独标注
	if screen.pile_deck_cnt != null:
		screen.pile_deck_cnt.text = str((screen.sim.ps[view_side]["deck"] as Array).size())
	if screen.foe_pile_deck_cnt != null:
		screen.foe_pile_deck_cnt.text = str((screen.sim.ps[foe_side]["deck"] as Array).size())
	if screen.foe_pile_trash_cnt != null:
		var ft_n: int = (screen.sim.ps[foe_side]["trash"] as Array).size()
		screen.foe_pile_trash_cnt.text = str(ft_n)
		if screen.foe_pile_trash_frame != null:
			screen.foe_pile_trash_frame.visible = ft_n == 0
		if screen.foe_pile_trash_img != null:
			screen.foe_pile_trash_img.visible = ft_n > 0
	if screen.pile_rune_cnt != null:
		screen.pile_rune_cnt.text = str((screen.sim.ps[view_side]["rune_deck"] as Array).size())
	# 弃牌堆：空 → 虚框，有牌 → 顶牌正面
	screen._sync_trash_pile()
	# 右栏牌堆信息：符文堆右侧只有 110px 宽，拆成三行短句，避免「待命 0」被挤成孤字换行
	var pview: Dictionary = screen.sim.ps[view_side]
	screen.pile_label.text = "牌库 %d · 废 %d\n符文库 %d\n待命 %d" % [
		(pview["deck"] as Array).size(), (pview["trash"] as Array).size(),
		(pview["rune_deck"] as Array).size(), (screen.sim.ambush[view_side] as Array).size()]
	# VEN 装备区：装备卡直接用正常卡图铺在基地带右段（不再用文字按钮）。
	# 点击卡面 = 该装备当前可用的主动作：优先 [装配]，其次 [强化]，最后 [T]
	# （同时有强化与横置技的装备，先强化到上限，再点就是横置发动）。
	for ch2 in screen.gear_box.get_children():
		screen.gear_box.remove_child(ch2)
		ch2.queue_free()
	for ch2f in screen.foe_gear_box.get_children():
		screen.foe_gear_box.remove_child(ch2f)
		ch2f.queue_free()
	var mine_view: int = screen._view_side()
	# 双方装备各自排在所属基地带：下方 gear_box、上方 foe_gear_box。
	# 纯自对弈时「所属基地带」= 当前视角方在下、对手在上（坐次跟着视角切）。
	# 卡图尺寸按各自数量在预留区内等比收窄（牌少时 106×146 中间尺寸）。
	for band in range(2):
		var s2: int = screen._band_side(band)
		var box2: Control = screen.gear_box if band == 0 else screen.foe_gear_box
		# [部署] 装备已挂在战场上，基地装备区不再重复显示（也不占预留宽度）。
		var base_gear: Variant = screen._base_gear(s2)
		var cnt2: int = base_gear.size()
		# 下方装备区 380px（最右），上方 210px（最左）；固定卡宽 + 重叠步进。
		var zone_w: float = screen.GEAR_ZONE_RESERVE if band == 0 else screen.FOE_GEAR_W
		# 卡宽与单位让位共用 _gear_card_w，避免两处口径漂移。
		var gw2: float = screen._gear_card_w(cnt2, zone_w) if cnt2 > 0 else screen.CARD_MID_W
		var gh2: float = roundf(gw2 * screen.CARD_MID_H / screen.CARD_MID_W)
		var gstep2: float = screen._gear_step(cnt2, zone_w)
		var gtotal2: float = screen._gear_occupied_w(cnt2, zone_w)
		var gx0: float = maxf(0.0, zone_w - gtotal2) if band == 0 else 0.0
		# 倒序加子节点：左侧（我方贴右时靠内的那张）压住右侧卡缘，视觉与单位叠放一致。
		var gi_order: Array = []
		for gi2 in range(cnt2 - 1, -1, -1):
			gi_order.append(gi2)
		for gi2 in gi_order:
			var g: Dictionary = base_gear[gi2] as Dictionary
			var cid = String(g["cid"])
			var geff: Dictionary = screen.sim.eff_of(cid)
			var gact: Dictionary = geff.get("add_active", {})
			var gxt: Dictionary = geff.get("gear_t", {})
			var gemp: Dictionary = geff.get("empower_cost", {})
			var huid = int(g.get("host_uid", -1))
			var host_txt = "未装配"
			if huid >= 0:
				var hu: Dictionary = screen.sim.unit_by_id(huid)
				if not hu.is_empty():
					host_txt = "→ " + String(screen.sim.card_name(String(hu["cid"])))
			var emp_txt = ""
			if int(g.get("empowered", 0)) > 0:
				emp_txt = " [已强化]"
			var gtxt = "%s %s%s · %s" % [
				"你" if s2 == mine_view else "敌", screen.sim.card_name(cid), emp_txt, host_txt]
			# [装配]：未装配的装备可支付装配费用贴附到我方单位（需要先选宿主）。
			var g_is_equip: bool = bool(geff.get("equip", false)) and huid < 0
			var g_equip_now: bool = g_is_equip and s2 == mine_view and screen.sim.phase == "MAIN"
			# [强化]：支付费用让装备进入 [已强化]（可疑之书 / 发光石等）。
			var g_emp_now: bool = not gemp.is_empty() \
				and int(g.get("empowered", 0)) < int(geff.get("empower_max", 1)) \
				and s2 == mine_view and screen.sim.side == s2 and screen.sim.phase == "MAIN"
			# [T]：横置装备发动主动技。金币：活跃时横置并摧毁自己换 [A]（休眠中不可点）。
			var is_coin = cid == "coin_token"
			var g_tap_now: bool = false
			if is_coin:
				g_tap_now = s2 == mine_view and not bool(g.get("exhausted", false))
			else:
				g_tap_now = (not gact.is_empty() or not gxt.is_empty()) \
					and s2 == mine_view and not bool(g.get("exhausted", false))
			var act = ""
			if g_equip_now:
				act = "equip"
			elif g_emp_now:
				act = "empower"
			elif g_tap_now:
				act = "tap"
			# 点击提示：把「卡面即按钮」的当前动作写清楚，避免玩家以为只是展示卡
			var tip = gtxt
			match act:
				"equip":
					tip += "\n点击卡面：[装配] 支付费用，将此装备贴附到你控制的一名单位上"
				"tap":
					if is_coin:
						tip += "\n点击卡面：横置并摧毁此牌 → [获得][A]（[反应] 时机）"
					elif cid == "rad-012-167" \
							and not screen.sim.anvil_cards_for(s2).is_empty():
						tip += "\n点击卡面：是否打出它放逐的牌？（也可选发动 [T] 摧毁自身）"
					elif not gxt.is_empty():
						tip += "\n点击卡面：横置此装备，消耗 %d 经验让一名单位变为活跃" % int(gxt.get("xp", 0))
					else:
						tip += "\n点击卡面：横置此装备，[获得] 法力 +%d / 符能 +%d" % [
							int(gact.get("energy", 0)), int(gact.get("power", 0))]
				"empower":
					tip += "\n点击卡面：支付强化费用，使此装备变为 [已强化]"
				_:
					# 休眠的装备/金币：横置中，下个活跃阶段自己会竖起来，不需要点击。
					if bool(g.get("exhausted", false)):
						tip += "\n休眠中（已横置）：下个活跃阶段自动唤醒"
					# 纯被动装备（如中娅沙漏）：没有主动技，不提供点击动作，
					# tooltip 写清它的触发式替代效果，避免读成「点了没反应」。
					elif bool(geff.get("zhonya_replace", false)):
						tip += "\n被动触发替代（无主动技）：一名友方单位被摧毁时 → " \
							+ "改为摧毁此装备，移除该单位所受伤害、让其休眠并召回基地"
					else:
						tip += "\n（被动装备，无需主动使用）"
			var gcard: Control = screen._make_gear_card(g, s2, act, tip, gw2, gh2)
			gcard.position = Vector2(gx0 + gstep2 * float(gi2), 0.0)
			box2.add_child(gcard)
	if screen.gear_row != null:
		# 装备卡已挪到基地带右段，手牌条不再保留「装备区」空标签。
		screen.gear_row.visible = false
	screen._sync_menu_labels()   # 对手模式文案在顶栏菜单里
	# 传奇按「当前视角方」取：纯自对弈换坐次时，右下角要显示轮到你操作的那名玩家的传奇，
	# 否则卡面是 side 0 的传奇、[T] 却按 side 1 结算（2026-11-27 坐次切换一并修正）。
	var lg_id: String = screen.sim.legend_id_for(view_side)
	var lg_nm: String = screen.sim.legend_name_for(view_side)
	var lg_desc: Variant = String(screen.sim.legend.get("description", ""))
	if view_side != 0:
		var lc_v: Dictionary = screen.sim.cards.get(lg_id, {})
		lg_desc = String(lc_v.get("desc", lc_v.get("description", ""))).strip_edges()
	# 传奇「已使用」= 休眠：卡面横置 90° + 压暗，下个活跃阶段自动恢复竖置。
	var lg_ex: bool = not bool(screen.sim.legend_ready[view_side]) \
		or bool(screen.sim.legend_t_used[view_side])
	screen.legend_img.texture = screen._tex(lg_id)
	screen.legend_img.rotation = PI * 0.5 if lg_ex else 0.0
	screen.legend_img.scale = Vector2.ONE * (screen.HERO_SLOT_W / screen.HERO_SLOT_H) if lg_ex else Vector2.ONE
	screen.legend_img.modulate = Color(0.62, 0.64, 0.72, 0.78) if lg_ex else Color.WHITE
	screen.legend_name.text = lg_nm + ("（休眠）" if lg_ex else "")
	# 传奇卡面即按钮（不再另做「传奇 [T]」按钮）：
	# 可用 → 卡图外亮金边；休眠 / 本回合已用 / 无主动技 → 完全无边框。
	var lg_has_t: bool = screen.sim.has_legend_t(view_side)
	var lg_reason: String = screen.sim.legend_t_block_reason(view_side) if lg_has_t else ""
	var lg_usable: bool = lg_has_t and lg_reason == ""
	var ltip = "传奇 · %s%s\n%s" % [lg_nm,
		"\n休眠：下个活跃阶段自动变为活跃" if lg_ex else "",
		lg_desc]
	if lg_usable:
		ltip += "\n\n点击卡面：发动传奇 [T] 主动技"
	elif lg_has_t:
		ltip += "\n\n当前不可发动：%s" % lg_reason
	else:
		ltip += "\n\n（被动传奇，无主动技）"
	screen.legend_img.tooltip_text = screen.UiText.wrap_tip(ltip)
	screen.legend_name.tooltip_text = screen.UiText.wrap_tip(ltip)
	screen.legend_img.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if screen.legend_hl != null:
		screen.legend_hl.visible = lg_usable
		if lg_usable:
			var lhl: Variant = screen._sb(Color(0.90, 0.73, 0.32, 0.10), screen.C_GOLD, 2, 8)
			lhl.shadow_color = Color(screen.C_GOLD.r, screen.C_GOLD.g, screen.C_GOLD.b, 0.38)
			lhl.shadow_size = 6
			screen.legend_hl.add_theme_stylebox_override("panel", lhl)
		else:
			screen.legend_hl.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	# 单位 [T]：仅在选中带主动技的我方单位时出现
	if screen.unit_t_btn != null:
		var su: Dictionary = screen.sim.unit_by_id(screen.selected_uid) if screen.selected_uid >= 0 else {}
		var entries: Array = []
		if not su.is_empty() and int(su["side"]) == view_side:
			entries = screen.sim.unit_skill_entries(screen.selected_uid, view_side)
		screen.unit_t_btn.visible = not entries.is_empty()
		if not entries.is_empty():
			var any_ok = false
			var first_reason = ""
			for sk_v in entries:
				var sk_r: String = screen.sim.unit_skill_block_reason(screen.selected_uid,
					sk_v as Dictionary, view_side)
				if sk_r == "":
					any_ok = true
				elif first_reason == "":
					first_reason = sk_r
			screen.unit_t_btn.disabled = not any_ok
			screen.unit_t_btn.text = "单位 [T] · %s" % String(su["card"].get("name", "?"))
			var ut_tip = String(su["card"].get("desc", "")).replace("\n", " ")
			screen.unit_t_btn.tooltip_text = ut_tip if any_ok else first_reason
	# 同名英雄槽：默认显示与传奇共享 tag 的 Champion 单位
	var hg: Dictionary = screen.sim.hero_for_side(view_side)
	if screen.hero_img != null:
		if hg.is_empty():
			screen.hero_img.texture = null
			screen.hero_img.modulate = Color(1, 1, 1, 1)
			screen.hero_img.tooltip_text = "未配置同名英雄"
			screen.hero_name.text = "无英雄"
			screen.hero_name.tooltip_text = "未配置同名英雄"
		else:
			screen.hero_img.texture = screen._tex(String(hg.get("id", "")))
			var used: Variant = bool(screen.sim.hero_played[view_side])
			screen.hero_img.modulate = Color(1, 1, 1, 0.32) if used else Color(1, 1, 1, 1)
			screen.hero_name.text = ("已上场" if used else String(hg.get("name", "?")))
			var hsub = String(hg.get("subtitle", ""))
			var htip = "同名英雄 · %s%s\n战力 %d · 法力 %d · 移速 2\n%s" % [
				String(hg.get("name", "?")), (" · " + hsub) if hsub != "" else "",
				int(hg.get("might", 0)), int(hg.get("energy", 0)), String(hg.get("description", ""))]
			htip += "\n\n本局已上场（每局一次）" if used else "\n\n点击卡面 → 高亮部署格 → 点格打出（每局一次）"
			screen.hero_img.tooltip_text = screen.UiText.wrap_tip(htip)
			screen.hero_name.tooltip_text = screen.UiText.wrap_tip(htip)
	# 右上敌方面板：以 sim 的 1 号位传奇/英雄为准（有对手卡组时不再镜像玩家）。
	# 之前 tooltip 用玩家侧 lg / AppState，导致鼠标放到敌方传奇上显示的是玩家侧
	# 的传奇（甚至英雄）——双边身份必须从 legend_name_side[1] / hero_side[1] 取。
	if screen.foe_legend_img != null:
		var fl_id: String = String(screen.sim.legend_id_for(foe_side))
		var fl_nm: Variant = String(screen.sim.legend_name_for(foe_side))
		var fl_card: Dictionary = screen.sim.cards.get(fl_id, {})
		var fl_desc = String(fl_card.get("desc", fl_card.get("description", ""))).strip_edges()
		var fl_ex: bool = not bool(screen.sim.legend_ready[foe_side]) \
			or bool(screen.sim.legend_t_used[foe_side])
		screen.foe_legend_img.texture = screen._tex(fl_id)
		screen.foe_legend_name.text = fl_nm + ("（休眠）" if fl_ex else "")
		screen.foe_legend_img.rotation = PI * 0.5 if fl_ex else 0.0
		screen.foe_legend_img.scale = Vector2.ONE * (screen.CARD_SMALL_W / screen.CARD_SMALL_H) if fl_ex else Vector2.ONE
		screen.foe_legend_img.modulate = Color(0.62, 0.64, 0.72, 0.78) if fl_ex else Color.WHITE
		var fltip = "敌方传奇 · %s%s" % [fl_nm,
			("\n\n" + fl_desc) if fl_desc != "" else ""]
		if fl_ex:
			fltip += "\n\n休眠：下个活跃阶段自动变为活跃"
		screen.foe_legend_img.tooltip_text = screen.UiText.wrap_tip(fltip)
		screen.foe_legend_name.tooltip_text = screen.UiText.wrap_tip(fltip)
		# 同名英雄：对手侧英雄槽（纯自对弈时随坐次翻转）；没有就明确显示「无英雄」。
		var fh_card: Dictionary = screen.sim.hero_for_side(foe_side)
		if not fh_card.is_empty():
			screen.foe_hero_img.texture = screen._tex(String(fh_card.get("id", "")))
			screen.foe_hero_name.text = screen.sim.card_name(String(fh_card.get("id", "")))
		else:
			screen.foe_hero_img.texture = null
			screen.foe_hero_name.text = "无英雄"
		var fhtip = "敌方英雄 · %s" % String(fh_card.get("name", "无"))
		screen.foe_hero_img.tooltip_text = screen.UiText.wrap_tip(fhtip)
		screen.foe_hero_name.tooltip_text = screen.UiText.wrap_tip(fhtip)
		var ep: Dictionary = screen.sim.ps[foe_side]
		# 牌库/弃牌张数由敌方专门的牌堆（卡背+角标）显示，这里只留符文与法力
		screen.foe_rune_label.text = "符文 %d / 12 · 法力 %d" % [
			(ep["rune_field"] as Array).size(), screen.sim.ready_runes(foe_side)]
	# 顶部敌方手牌：宽扇形卡背，只露背面（张数本身是公开信息，全部摆出）
	if screen.foe_hand_box != null:
		for ch in screen.foe_hand_box.get_children():
			screen.foe_hand_box.remove_child(ch)
			ch.queue_free()
		var fh: Array = (screen.sim.ps[foe_side]["hand"] as Array)
		var show_n: int = mini(fh.size(), 11)
		var step_x = 34.0
		var fan_w = step_x * float(maxi(show_n - 1, 0)) + 128.0
		var x0 = (480.0 - fan_w) * 0.5
		for i in range(show_n):
			var fb: Variant = screen._cardback_panel(128, 176, screen.TEX_CARDBACK_DECK)
			# 挂扇：支点在卡顶（屏幕外上方），右侧卡逆时针、左侧卡顺时针，
			# 底缘向外展开、顶缘收拢 —— 越界部分正好被屏幕顶裁掉
			fb.pivot_offset = Vector2(64.0, 10.0)
			var ft = float(i) - (float(show_n) - 1.0) * 0.5
			fb.rotation = deg_to_rad(clampf(-ft * 3.5, -11.0, 11.0))
			fb.position = Vector2(x0 + step_x * float(i), -80.0)
			screen.foe_hand_box.add_child(fb)
		screen.foe_hand_n = fh.size()
		screen.foe_hand_count.text = "手牌 %d" % screen.foe_hand_n
	var ids = ""
	for d in screen.sim.domain_identity:
		if ids != "":
			ids += " + "
		ids += screen.sim.domain_label(String(d))
	var ill: Variant = int(screen.sim.meta.get("illegal_units", 0))
	screen.domain_label.text = "领域身份  %s" % ids
	screen.domain_label.tooltip_text = "主牌与符文仅限 %s\n域外 %d 张不可编入" % [ids, ill]


## 选完一个目标后的提示：多段目标法术要明确「已选 x/y，请继续」。


static func _after_target_hint(screen: Variant, name: String) -> void:
	var pt: Dictionary = screen.sim.pending_target
	if not pt.is_empty() and String(pt.get("kind", "")) == "spell_damage_multi":
		var chosen: Array = pt.get("chosen", [])
		screen.hint("已选定目标「%s」· 已选 %d/%d，请继续点下一个目标" % [
			name, chosen.size(), int(pt.get("shots", 2))])
	else:
		screen.hint("已选定目标「%s」" % name)


## 当前是否有「由我方决定、且落到场上单位」的待决选目标（决定是否给单位打金边）。


static func _targeting_pending(screen: Variant) -> bool:
	var pt: Dictionary = screen.sim.pending_target
	if pt.is_empty() or not screen._pending_mine(pt):
		return false
	if String(pt.get("kind", "")) == "move_dest":
		return false
	if pt.has("options"):
		return screen._options_unit_uids(pt)
	return true


## 待决里的 options 是否就是「单位 uid 列表」。
## 很多 options 是战场下标 / 卡牌 id / 文字（部署战场、选模式、反制链项…），
## 把它们当 uid 用会把「点到 uid=1 的单位」误判成「选战场 B」。


static func _options_unit_uids(screen: Variant, pt: Dictionary) -> bool:
	var kind = String(pt.get("kind", ""))
	if kind == "rad_pick":
		return String(pt.get("pick_kind", "")) == "unit"
	return kind in ["equip", "flexible_target", "cleanup_destroy_own", "pick_unit_move",
		"debuff_tag", "ambush_pull", "rad_extra_unit_cost",
		"exhaust_ally_mighty", "heart_guard_ally", "dock_exile_unit",
		# 2026-12-03：以下待决的 options 也是单位 uid，之前落到兜底分支
		# 画成「12」这种原始 uid 文字；统一改成点场上金边单位。
		"move_ally_bomb", "move_ally_open", "buff_s_per_enemy", "fruit_pick_unit"]


## 点某张单位卡 = 结算当前待决目标。两种待决都支持：
##   · 不带 options（预选目标 / 法术选目标）：按 _target_ok 判定后 resolve_target；
##   · 带 options（挑选浮层）：被点单位在候选里就按候选下标 resolve_target_index。
## 返回 true 表示这张牌确实被当成目标交出去了（调用方负责 render）。


static func _try_resolve_pending_pick(screen: Variant, u: Dictionary) -> bool:
	if u.is_empty() or screen.sim.pending_target.is_empty():
		return false
	var pt: Dictionary = screen.sim.pending_target
	if not screen._pending_mine(pt):
		return false
	var uid = int(u["uid"])
	if pt.has("options"):
		if not screen._options_unit_uids(pt):
			return false
		var opts: Array = pt.get("options", [])
		var idx = opts.find(uid)
		if idx < 0:
			return false
		screen._net_or_resolve_target_index(int(pt.get("side", -1)), idx)
		screen._after_target_hint(screen.sim.unit_name(u))
		return true
	if not screen._target_ok(u):
		return false
	if not screen._net_or_resolve_target(int(pt.get("side", -1)), uid):
		return false
	screen._after_target_hint(screen.sim.unit_name(u))
	return true


## 当前待选目标是否可作为合法目标（决定格子上是否画金环）


static func _target_ok(screen: Variant, u: Dictionary) -> bool:
	var pt: Dictionary = screen.sim.pending_target
	if pt.is_empty():
		return false
	var kind = String(pt.get("kind", ""))
	var s = int(pt.get("side", -1))
	var src = int(pt.get("src_uid", -1))
	var uid = int(u["uid"])
	# 敌方「无法被法术/技能选为目标」的单位不画金环、不可点。
	# 只拦敌方；己方增益仍可指向自己场上的沙墟啸匪/纳什男爵。
	if int(u["side"]) != s and screen.sim._untargetable_by_enemy(u):
		return false
	var bf: int = int(screen.sim.bf_of(int(u["col"]), int(u["row"])))
	var mm_t = int(pt.get("max_might", 0))
	# 811.1.d.2：翻开[待命]时的目标只能落在原待命战场。
	var only_bf = int(pt.get("only_bf", -2))
	if only_bf >= 0 and bf != only_bf:
		return false
	# 带候选列表的待决（浮层点选）：板上只有列进 options 的单位才画金环/可点。
	# 比港追捕者等 rad_pick 的「停止」哨兵（-1）不是单位，自然不匹配。
	# options 不是单位 uid（战场下标 / 卡牌 id / 文字）时一律不算单位目标。
	if pt.has("options"):
		if not screen._options_unit_uids(pt):
			return false
		return (pt.get("options", []) as Array).has(uid)
	match kind:
		"swap", "swap_preconfirm":
			# 控潮者（官方勘误）：须为「在其他位置」的受你控制单位
			if int(u["side"]) != s or uid == src:
				return false
			var sw_src: Dictionary = screen.sim.unit_by_id(src)
			return not sw_src.is_empty() and screen.sim.loc_of(u) != screen.sim.loc_of(sw_src)
		"move_base", "bounce":
			var sc_mb = String(pt.get("scope", "any"))
			if sc_mb == "own" and int(u["side"]) != s:
				return false
			if sc_mb == "enemy" and int(u["side"]) == s:
				return false
			# 付不起 [法盾] 的敌方目标不能点：否则点完只会被 resolve_target 拒绝，
			# 待决仍停在选目标（2026-11-21 责退反馈「选目标后无法继续」）。
			if int(u["side"]) != s and not screen.sim.shield_ok(s, u):
				return false
			if mm_t > 0 and screen.sim.eff_might_display(u) > mm_t:
				return false
			var ex_tag = String(pt.get("exclude_tag", ""))
			var ucard_t: Dictionary = u.get("card", {})
			var utags_t: Array = ucard_t.get("tags", [])
			if ex_tag != "" and utags_t.has(ex_tag):
				return false
			if bool(pt.get("allow_base", false)):
				return true
			return bf != -1
		"banish_replay":
			return true
		"duel_ally":
			return int(u["side"]) == s
		"duel_enemy":
			return int(u["side"]) != s
		"duel_any_a":
			return true
		"duel_any_b":
			return uid != src
		"pull_enemy_to_bf":
			# 诱人仙灵 / 娅希拉：任意敌方单位（基地/战场都行），但必须在别的战场
			# 且付得起其 [法盾]；付不起的点了也会被 resolve_target 拒绝。
			if int(u["side"]) == s or bf == int(pt.get("to_bf", -2)):
				return false
			return screen.sim.shield_ok(s, u)
		"to_deck_unit", "move_enemy_base_draw_solo":
			return int(u["side"]) != s and bf != -1
		"fleeting_own_draw":
			return int(u["side"]) == s and not bool(u.get("fleeting", false))
		"buff_s", "assault_s", "buff_s_stun_here", "save_death_ward":
			# 增益法术可限制为己方 / 敌方 / 任意
			var b_scope = String(pt.get("scope", "any"))
			if bool(pt.get("ven040", false)) and not screen.sim._ven040_target_ok(s, u):
				return false
			if b_scope == "own":
				return int(u["side"]) == s
			if b_scope == "enemy":
				return int(u["side"]) != s
			return true
		"debuff_s", "stun_s", "destroy_unit", "death_mark":
			# 敌方指向：debuff/stun 只对敌方；destroy 可指定 scope
			var req_dom = String(pt.get("domain", ""))
			if req_dom != "":
				var uc_dom: Dictionary = u.get("card", {})
				var udoms: Array = uc_dom.get("domains", [])
				if not udoms.has(req_dom):
					return false
			var scope = String(pt.get("scope", "enemy"))
			if scope == "enemy" and int(u["side"]) == s:
				return false
			if scope == "own" and int(u["side"]) != s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			# 「当我进攻时眩晕此处一名敌方」：付不起 [法盾] 的敌人不可点。
			if bool(pt.get("shield_gate", false)) and int(u["side"]) != s \
					and not screen.sim.shield_ok(s, u):
				return false
			var allowed_u: Array = pt.get("allowed_uids", [])
			if not allowed_u.is_empty() and not allowed_u.has(uid):
				return false
			if mm_t > 0 and screen.sim.eff_might_display(u) > mm_t:
				return false
			return true
		"set_base":
			# 龙化 / 璐璐：任意单位改基础战力；exclude_self 时不能选自己。
			if bool(pt.get("exclude_self", false)) and uid == src:
				return false
			return true
		"move_unit":
			# 魅惑妖术：敌方基地里的单位也能选（不限于战场）；bf_only 才限制战场。
			var mv_scope = String(pt.get("scope", "any"))
			if mv_scope == "enemy" and int(u["side"]) == s:
				return false
			if mv_scope == "own" and int(u["side"]) != s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			return true
		"move_mutual_first":
			# 猛龙摆尾第一段：只让敌方战场单位亮金环（之后选终点）。
			return int(u["side"]) != s and bf != -1
		"ready_unit":
			# 大副：另一名休眠友方单位
			return int(u["side"]) == s and uid != src and bool(u.get("exhausted", false))
		"grant_gain_unit":
			if int(u["side"]) != s or uid == src:
				return false
			if (pt.get("chosen", []) as Array).has(uid):
				return false
			if bool(pt.get("exclude_self", false)) and uid == src:
				return false
			return true
		"mutual_damage":
			# 食肉蛇藤：任意敌方；猛龙摆尾第二段：排除已被移动的 src/exclude_uid，
			# 且第二目标必须位于被移动者的终点位置。
			if int(u["side"]) == s:
				return false
			var md_ex = int(pt.get("exclude_uid", -1))
			if uid == md_ex or uid == src:
				return false
			var md_same = int(pt.get("same_loc_uid", -1))
			if md_same >= 0:
				var md_same_u: Dictionary = screen.sim.unit_by_id(md_same)
				if not md_same_u.is_empty() and screen.sim.loc_of(u) != screen.sim.loc_of(md_same_u):
					return false
			return true
		"pull_enemy_here":
			return int(u["side"]) != s and bf != int(pt.get("bf", -2))
		"sacrifice_pick":
			return int(u["side"]) == s
		"sacrifice_target":
			return int(u["side"]) == s and uid != src
		"buff_debuff_plus":
			# 距破之舞第一段：[S]+2 目标，敌我皆可（官方「一名单位」）
			return true
		"buff_debuff_minus":
			# 距破之舞第二段：[S]-2 目标，仍敌我皆可，但不能与第一段同一单位
			return uid != src
		"move_ready":
			# 效果移动 355.4.a：不要求 [游走]，战场 → 任意另一处战场都可选
			return int(u["side"]) == s and not screen.sim.effect_move_cells(uid).is_empty()
		"bounce_choice":
			return bf != -1
		"equip":
			return int(u["side"]) == s
		"spell_damage", "spell_damage_multi":
			if uid == int(pt.get("exclude_uid", -1)):
				return false
			# VEN 领域限定（暴怒箴言「具有[G]特性的敌方单位」）：只给真正合法的单位打金边，
			# 避免「点得到却打不出效果」/「只能打友方」的错觉（维护者 2026-11-18 实测）。
			var req_dom_d = String(pt.get("domain", ""))
			if req_dom_d != "" \
					and not (((u.get("card", {}) as Dictionary).get("domains", [])) as Array).has(req_dom_d):
				return false
			# 「同一位置」（风箱炎息）：第 2/3 发必须与第一发同位置（位置=基地或战场）
			if String(pt.get("kind", "")) == "spell_damage_multi" \
					and bool(pt.get("same_loc", false)) \
					and not (pt.get("chosen", []) as Array).is_empty():
				var t0s: Dictionary = screen.sim.unit_by_id(int((pt.get("chosen", []) as Array)[0]))
				if not t0s.is_empty() and screen.sim.loc_of(u) != screen.sim.loc_of(t0s):
					return false
			if String(pt.get("kind", "")) == "spell_damage_multi" \
					and bool(pt.get("exclude_prev", false)) \
					and (pt.get("chosen", []) as Array).has(uid):
				return false
			if String(pt.get("scope", "any")) == "enemy" and int(u["side"]) == s:
				return false
			# 透体圣光：第一发限战场，第二发「另一名单位」可点基地单位。
			var bf_req_u = bool(pt.get("bf_only", false))
			if String(pt.get("kind", "")) == "spell_damage_multi" \
					and bool(pt.get("bf_only_first", false)) \
					and not (pt.get("chosen", []) as Array).is_empty():
				bf_req_u = false
			if bf_req_u and bf == -1:
				return false
			if bool(pt.get("base_only", false)) and bf != -1:
				return false
			return true
		"prevent_next_d":
			return true
		"equipped_strike", "steal_temp":
			return int(u["side"]) != s and bf != -1
		"buff_s_per_enemy":
			return int(u["side"]) == s and bf != -1
		"bounce_friendly_then_enemy":
			return int(u["side"]) == s and uid != src
		"bounce_enemy_partner":
			return int(u["side"]) != s
		"steal":
			return int(u["side"]) != s and bf != -1
		"fleeting":
			return bf != -1
		"reveal_dmg", "reveal_stun":
			return int(u["side"]) != s and bf == int(pt.get("bf", -1))
		"double_might", "strip_destroy":
			return true
		"banish_or_bounce":
			return bf != -1
		# RAD 通用挑选（上链前预选）：与结算期 _rad_units / _prechain_has_candidate 同口径。
		# 缺这些分支时默认 return false → 上链前点任何单位都报「不是合法目标」
		# （比港追捕者 2026-11-18 用户实测：想打对面基地的单位点不了）。
		# 原文写「单位」无敌我/位置限定（bf_only=false）→ 基地里的单位同样是合法目标。
		"rad_damage", "rad_damage_multi", "rad_might", "rad_set_base_might", "rad_bounce", "rad_banish_small", "buff_s_untargetable", "damage_double":
			var r_scope = String(pt.get("scope", "any"))
			if kind == "rad_might" or kind == "rad_set_base_might":
				r_scope = String(pt.get("scope", "own"))
			if kind == "rad_bounce":
				r_scope = "own"
			if kind == "buff_s_untargetable":
				r_scope = "own"
			if r_scope == "own" and int(u["side"]) != s:
				return false
			if r_scope == "enemy" and int(u["side"]) == s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			if mm_t > 0 and screen.sim.eff_might_display(u) > mm_t:
				return false
			return true
		_:
			# 兜底（2026-11-18 用户实测：很多东西选不到目标最后只能取消待决）：
			# 未显式处理的 kind 按待决里的通用限制字段判定，而不是一律非法。
			var g_scope = String(pt.get("scope", "any"))
			if g_scope == "own" and int(u["side"]) != s:
				return false
			if g_scope == "enemy" and int(u["side"]) == s:
				return false
			if bool(pt.get("bf_only", false)) and bf == -1:
				return false
			if bool(pt.get("base_only", false)) and bf != -1:
				return false
			var g_dom = String(pt.get("domain", ""))
			if g_dom != "" and not ((u.get("card", {}) as Dictionary).get("domains", []) as Array).has(g_dom):
				return false
			if mm_t > 0 and screen.sim.eff_might_display(u) > mm_t:
				return false
			return true


## 目标弹窗里「看起来该能选、但被规则挡下」的单位 + 原因。
## 只报玩家需要知道的限制（[法盾] 付不起 / 战力上限 / 基地位置 / 不可指定），
## 不报「敌我阵营不符」这类一眼就知道的情况。2026-11-21 责退选不到绿刀妹的反馈。


static func _target_block_notes(screen: Variant, pt: Dictionary) -> Array:
	var out: Array = []
	var seen = {}
	if pt.is_empty():
		return out
	var s = int(pt.get("side", -1))
	var kind = String(pt.get("kind", ""))
	var mm = int(pt.get("max_might", 0))
	for u in screen.sim.units:
		if screen._target_ok(u):
			continue
		var cid = String(u.get("cid", ""))
		var bf: Variant = int(screen.sim.bf_of(int(u.get("col", 0)), int(u.get("row", 0))))
		var why = ""
		match kind:
			"move_base", "bounce", "bounce_unit":
				var sc = String(pt.get("scope", "any"))
				if sc == "own" and int(u["side"]) != s:
					continue
				if sc == "enemy" and int(u["side"]) == s:
					continue
				if int(u["side"]) != s and screen.sim._untargetable_by_enemy(u):
					why = "无法被敌方指定"
				elif int(u["side"]) != s and not screen.sim.shield_ok(s, u):
					why = "有 [法盾]，需回收 %d 枚符文支付符能（当前不足）" % screen.sim.spell_shield_cost(u)
				elif mm > 0 and screen.sim.eff_might_display(u) > mm:
					why = "战力 %d 高于此牌上限 %d" % [screen.sim.eff_might_display(u), mm]
				elif not bool(pt.get("allow_base", false)) and bf == -1:
					why = "在基地；此牌只能选战场单位"
			"spell_damage", "spell_damage_multi", "destroy_unit", "debuff_s", "stun_s":
				var sc2 = String(pt.get("scope", "enemy"))
				if sc2 == "enemy" and int(u["side"]) == s:
					continue
				if sc2 == "own" and int(u["side"]) != s:
					continue
				if int(u["side"]) != s and screen.sim._untargetable_by_enemy(u):
					why = "无法被敌方指定"
				elif int(u["side"]) != s and not screen.sim.shield_ok(s, u):
					why = "有 [法盾]，需回收 %d 枚符文支付符能（当前不足）" % screen.sim.spell_shield_cost(u)
				elif mm > 0 and screen.sim.eff_might_display(u) > mm:
					why = "战力 %d 高于上限 %d" % [screen.sim.eff_might_display(u), mm]
				elif bool(pt.get("bf_only", false)) and bf == -1:
					why = "在基地；此牌只能选战场单位"
				elif bool(pt.get("base_only", false)) and bf != -1:
					why = "在战场；此牌只能选基地单位"
		if why == "":
			continue
		var nm: String = screen.sim.card_name(cid) if cid != "" else "指示物"
		var key: String = nm + "|" + why
		if seen.has(key):
			continue
		seen[key] = true
		out.append("%s（%s）" % [nm, why])
	return out




static func _zone_of(screen: Variant, r: int, c: int) -> int:
	if r != screen.BF_ROW:
		return -1
	# 纳什男爵 [精确]：「男爵巢穴」添置后中缝格为第三战场（bf 2）
	if c == screen.RIFT:
		return 2 if screen.sim.pit_active else -1
	return 0 if c < screen.RIFT else 1




static func _zone_cols(screen: Variant, bf: int) -> Array:
	if bf == 2:
		return [screen.RIFT]
	return [0, 1, 2] if bf == 0 else [4, 5, 6]


## 场上单位 uid → side 快照；行动前后对比即可知道这次对决实际摧毁了谁。


static func _unit_side_snapshot(screen: Variant) -> Dictionary:
	var out = {}
	for u in screen.sim.units:
		out[int(u["uid"])] = int(u["side"])
	return out


## 一处战场内的全部单位（按 uid 排序，保证叠放顺序稳定）


static func _zone_units(screen: Variant, bf: int) -> Array:
	var out: Array = []
	if bf < 0:
		return out
	for cc in screen._zone_cols(bf):
		for u in screen.sim.units_at(cc, screen.BF_ROW):
			out.append(u)
	out.sort_custom(func(a, b): return int(a["uid"]) < int(b["uid"]))
	return out


## 战场是「一个大格」：单位在整块区域内像实体牌一样横向压叠，而不是分三小格摆。
## 敌方单位贴大格上沿（敌方一侧），我方单位贴下沿，避免敌方棋子跑到我方半场。
## 战场卡的悬停说明（卡名 + 官方效果原文）。数据优先取 sim.bf_cards，
## 自建卡组分支可能只带 id → 回落到全卡表 sim.cards。


static func _bf_effect_tip(screen: Variant, bf: int) -> String:
	if screen.sim == null or bf < 0 or bf >= (screen.sim.bf_cards as Array).size():
		return ""
	var info: Dictionary = (screen.sim.bf_cards as Array)[bf]
	var nm = String(info.get("name", ""))
	var desc = String(info.get("description", "")).strip_edges()
	if desc == "":
		var bc: Dictionary = (screen.sim.cards as Dictionary).get(
			String(info.get("id", "")), {})
		desc = String(bc.get("description", bc.get("desc", ""))).strip_edges()
	if nm == "" and desc == "":
		return ""
	if desc == "":
		return "「%s」" % nm
	return "「%s」\n%s" % [nm, desc]




static func _render_bf_zone(screen: Variant, bf: int) -> void:
	if bf < 0 or bf >= screen.bf_boxes.size():
		return
	var z: Control = screen.bf_boxes[bf]
	for ch in z.get_children():
		z.remove_child(ch)
		ch.queue_free()
	# RAD [部署]：部署装备挂在这处战场（征服之旗 / 幻梦之根等）。
	# 「炸弹」也是带 [部署] 的装备衍生物，同样显示在这里。
	screen._render_bf_deployed(bf, z)
	screen._render_bf_ambush(bf, z)
	var zu: Variant = screen._zone_units(bf)
	if zu.is_empty():
		return
	var mine: Array = []
	var foes: Array = []
	# 纯自对弈：屏幕下半永远是「当前视角方」的单位（坐次随视角切换），
	# 基地带和战场行必须同向翻转，否则单位从基地进战场会横跨整块棋盘。
	for u in zu:
		if screen._scr_side(int(u["side"])) == 0:
			mine.append(u)
		else:
			foes.append(u)
	if bf == 2:
		# 男爵巢穴只有 1 格宽；顶部留出横排名条的空间
		screen._place_bf_row(z, foes, 1, screen.CELL_W, 20.0)
		screen._place_bf_row(z, mine, 0, screen.CELL_W)
	else:
		screen._place_bf_row(z, foes, 1)
		screen._place_bf_row(z, mine, 0)


## 在战场大格上沿画一排部署装备缩略牌（[部署] 装备 + 「炸弹」指示物）。
## 官方：[部署] 装备是「战场的一部分」，它随战场存在、对手据守时被摧毁，
## 因此必须画在战场上而不是装备区列表里，玩家才能看出哪处战场有装备。
## [待命] 面朝下牌：以卡背形式显示在其被放置的战场上（左右两侧分属双方）。


static func _render_bf_ambush(screen: Variant, bf: int, z: Control) -> void:
	var top = 2.0
	var viewer: Variant = screen._view_side()
	for side in range(2):
		var arr: Array = screen.sim.ambush[side] as Array
		var locs: Array = screen.sim.ambush_loc[side] as Array
		var shown = 0
		for i in range(arr.size()):
			if i >= locs.size() or screen.loc_b_f(String(locs[i])) != bf:
				continue
			var w: Variant = screen.CARD_SMALL_W
			var h: Variant = screen.CARD_SMALL_H
			# 待命卡贴战场「外侧」（A 靠左、B 靠右，与待命条同边），
			# 内侧留给 [部署] 装备竖列——链窗压中段，待命放外侧才不会被盖住。
			var x: float = (6.0 + float(shown) * (w + 6.0)) \
				if bf == 0 else (z.size.x - 6.0 - float(shown + 1) * (w + 6.0))
			# 视角方的待命卡放在自己单位一侧（屏幕下沿），对手放上沿。
			var cy: Variant = (z.size.y - h - 2.0) if screen._scr_side(side) == 0 else top
			# 迅捷蟹 [绝念]：本回合可查看对手正面朝下的卡牌 → 直接翻开卡面。
			var viewable: bool = side != viewer and screen.sim.can_view_foe_facedown(viewer)
			if viewable:
				var seen_cid = String(arr[i])
				var fp = Panel.new()
				fp.position = Vector2(x, cy)
				fp.size = Vector2(w, h)
				fp.custom_minimum_size = Vector2(w, h)
				fp.z_index = 25
				# 已查看的待命牌：点一下/长按都能看大图（迅捷蟹 [绝念] 后
				# 光有「已查看」角标、卡面太小，玩家还是看不清效果）。
				screen._bind_card_hold_preview(fp, seen_cid,
					func() -> void: screen._show_card_preview(seen_cid))
				fp.set_meta("ambush_viewed", true)
				fp.set_meta("ambush_side", side)
				fp.tooltip_text = screen.UiText.wrap_tip("已查看（迅捷蟹[绝念]）\n%s\n%s" % [
					screen.sim.card_name(seen_cid),
					String((screen.sim.cards.get(seen_cid, {}) as Dictionary).get("desc",
						(screen.sim.cards.get(seen_cid, {}) as Dictionary).get("description", "")))])
				fp.add_theme_stylebox_override("panel",
					screen._sb(Color(0.05, 0.07, 0.12, 0.95), screen.C_GOLD, 2, 6))
				var pic = TextureRect.new()
				pic.set_anchors_preset(Control.PRESET_FULL_RECT)
				pic.offset_left = 2.0
				pic.offset_top = 2.0
				pic.offset_right = -2.0
				pic.offset_bottom = -2.0
				pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				pic.texture = screen._tex(seen_cid)
				pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
				fp.add_child(pic)
				var badge = Label.new()
				badge.text = "已查看"
				badge.position = Vector2(1.0, 1.0)
				badge.size = Vector2(w - 2.0, 13.0)
				badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				badge.add_theme_font_size_override("font_size", 9)
				badge.add_theme_color_override("font_color", Color(1.0, 0.90, 0.55, 1.0))
				badge.add_theme_stylebox_override("normal",
					screen._sb(Color(0.03, 0.05, 0.09, 0.86), Color(0, 0, 0, 0), 0, 4))
				badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
				fp.add_child(badge)
				var nmv = Label.new()
				nmv.text = screen.sim.card_name(seen_cid)
				nmv.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
				nmv.offset_left = 1.0
				nmv.offset_right = -1.0
				nmv.offset_top = -15.0
				nmv.offset_bottom = -1.0
				nmv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				nmv.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				nmv.clip_text = true
				nmv.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				nmv.add_theme_font_size_override("font_size", 9)
				nmv.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 0.96))
				nmv.add_theme_stylebox_override("normal",
					screen._sb(Color(0.045, 0.08, 0.14, 0.92), Color(0, 0, 0, 0), 0, 3))
				nmv.mouse_filter = Control.MOUSE_FILTER_IGNORE
				fp.add_child(nmv)
				z.add_child(fp)
				shown += 1
				continue
			var cb: Variant = screen._cardback_panel(w, h, screen.TEX_CARDBACK_DECK)
			cb.position = Vector2(x, cy)
			# 待命卡背压在单位卡之上，避免单位叠在左下角时把点击吃掉。
			cb.z_index = 25
			cb.set_meta("ambush_viewed", false)
			# 维护者 2026-11-17：待命牌必须能直接点击反应打出。
			if side == viewer:
				cb.mouse_filter = Control.MOUSE_FILTER_STOP
				cb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				cb.tooltip_text = "你的 [待命] 牌 · 长按查看牌面 / 同回合可撤回 · 点击翻开（支付 [0]，按 [反应] 打出）"
				cb.gui_input.connect(screen._on_bf_ambush_clicked.bind(side, i))
			else:
				cb.mouse_filter = Control.MOUSE_FILTER_IGNORE
			z.add_child(cb)
			shown += 1


## 点击战场上的己方 [待命] 卡背 → 直接翻开（等同「待命反打」选定这张）。


static func _on_bf_ambush_clicked(screen: Variant, ev: InputEvent, side: int, idx: int) -> void:
	if screen.replay_mode:
		return
	if ev is InputEventMouseMotion:
		screen._cancel_long_press()
		return
	if not (ev is InputEventMouseButton):
		return
	var mb = ev as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if mb.pressed:
		if side == screen._view_side():
			screen._start_long_press({"kind": "ambush", "side": side, "idx": idx})
		screen.accept_event()
		return
	# 松手：长按已弹出预览 → 吞掉本次点击，不翻牌。
	var lp_fired: Variant = screen.long_press_fired
	screen._cancel_long_press()
	if lp_fired:
		screen.accept_event()
		return
	if side != screen._view_side():
		return
	# 其他待决（选目标/看顶/弃牌）先处理；但响应窗（pending_counter）正是
	# 待命牌该反应打出的时机，不能拦。
	if not screen.sim.pending_target.is_empty() or not screen.sim.pending_peek.is_empty() \
			or not screen.sim.pending_discard.is_empty():
		screen.hint("先结算/取消当前待决效果，再翻开 [待命] 牌")
		screen.accept_event()
		return
	if not screen.sim.has_flippable_ambush(side, true):
		screen.hint("当前没有可翻开的待命卡（本回合刚放置的需下回合；或被诺克萨斯破坏者压制）")
		screen.accept_event()
		return
	if screen._net_intent("ambush_flip", [side, idx, 0]):
		screen.ambush_pick = {}
		screen.render()
		return
	if screen.sim.ambush_flip(side, idx, 0):
		screen.ambush_pick = {}
		if String(screen.sim.pending_target.get("kind", "")) == "ambush_pull":
			screen.hint("伊芙琳：选择要拉到「%s」的敌方单位（或点「不移动敌方单位」）" % [
				screen.sim.bf_label(int(screen.sim.pending_target.get("to_bf", -1)))])
		else:
			screen.hint("已翻开 [待命] 牌（支付 [0]，按 [反应] 打出）")
		screen.render()
	else:
		screen.hint("无法翻开：刚在本回合放置的 [待命] 牌不能立刻打出")
	screen.accept_event()


## 长按预览：手牌 / 自己的待命牌共用。withdraw_side >= 0 时显示「撤回」。


static func _show_card_preview(screen: Variant, cid: String, withdraw_side: int = -1,
		withdraw_idx: int = -1) -> void:
	screen._close_card_preview()
	if cid == "" or screen.sim == null:
		return
	var wr: Rect2 = screen.DisplayFit.window_rect_local(screen)
	screen.card_preview_scrim = ColorRect.new()
	screen.card_preview_scrim.position = wr.position
	screen.card_preview_scrim.size = wr.size
	screen.card_preview_scrim.color = Color(0, 0, 0, 0.56)
	screen.card_preview_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.card_preview_scrim.z_index = 200
	screen.card_preview_scrim.gui_input.connect(screen._on_preview_scrim_input)
	screen.add_child(screen.card_preview_scrim)

	# 大图预览只保留卡面本身：不加外框、不叠卡名/描述/关闭按钮。
	# 卡图按窗口可用区域等比放到最大；点卡面或背景任意处关闭。
	var hi: Texture2D = screen.CardDB.image_hi(cid)
	var tex: Texture2D = hi if hi != null else screen._tex(cid)
	var aspect = 744.0 / 1040.0
	if tex != null:
		var ts = tex.get_size()
		if ts.x > 0.0 and ts.y > 0.0:
			aspect = ts.x / ts.y
	var avail: Vector2 = wr.size * 0.92
	var dh: float = avail.y
	var dw: float = dh * aspect
	if dw > avail.x:
		dw = avail.x
		dh = dw / aspect
	var disp = Vector2(dw, dh)
	var root = Control.new()
	root.position = wr.position + (wr.size - disp) * 0.5
	root.size = disp
	root.custom_minimum_size = disp
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.z_index = 201
	screen.add_child(root)
	screen.card_preview_panel = root
	var pic = TextureRect.new()
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = tex
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pic)
	# 待命牌的「撤回」是功能入口，不能被纯图预览吞掉：
	# 只在这一种情况下保留一颗小按钮，其他卡面完全无字无框。
	if withdraw_side >= 0 and withdraw_idx >= 0 \
			and screen.sim.ambush_can_withdraw(withdraw_side, withdraw_idx):
		var wb: Variant = screen._btn("撤回（返还费用）",
			Callable(screen, "_withdraw_ambush").bind(withdraw_side, withdraw_idx), 160, 44)
		wb.position = Vector2((dw - 160.0) * 0.5, dh - 54.0)
		wb.size = Vector2(160, 44)
		wb.z_index = 5
		root.add_child(wb)




static func _on_preview_scrim_input(screen: Variant, ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed \
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		screen._close_card_preview()




static func _close_card_preview(screen: Variant) -> void:
	if screen.card_preview_panel != null and is_instance_valid(screen.card_preview_panel):
		screen.card_preview_panel.queue_free()
	screen.card_preview_panel = null
	if screen.card_preview_scrim != null and is_instance_valid(screen.card_preview_scrim):
		screen.card_preview_scrim.queue_free()
	screen.card_preview_scrim = null




static func _show_standby_preview(screen: Variant, side: int, idx: int) -> void:
	var arr: Array = screen.sim.ambush[side] if side >= 0 and side < screen.sim.ambush.size() else []
	if idx < 0 or idx >= arr.size():
		return
	screen._show_card_preview(String(arr[idx]), side, idx)




static func _withdraw_ambush(screen: Variant, side: int, idx: int) -> void:
	var arr: Array = screen.sim.ambush[side]
	if idx < 0 or idx >= arr.size():
		screen._close_card_preview()
		return
	var cid = String(arr[idx])
	if screen._net_intent("ambush_withdraw", [side, idx]):
		screen._close_card_preview()
		screen.render()
		return
	if screen.sim.ambush_withdraw(side, idx):
		screen._close_card_preview()
		screen.hint("已撤回「%s」：费用已返还，卡牌回到手牌" % screen.sim.card_name(cid))
		screen.render()
	else:
		screen.hint("这张待命牌不能撤回（只有本回合盖下的牌可以）")


## loc 字符串（"bf0"/"bf1"）→ 战场下标；非法返回 -1。


static func loc_b_f(screen: Variant, loc: String) -> int:
	if not loc.begins_with("bf"):
		return -1
	return int(loc.substr(2))


## [部署] 装备画在战场「内侧」：左战场（A）贴右内缘、右战场（B）贴左内缘，
## 竖排成一列装备栏；敌方自上往下、我方自下往上（沿用「上敌下我」的分法）。
## 2026-11-30 维护者：外侧让给 [待命] 卡（待命在内侧会被链窗盖住看不到）。
## 卡面比手牌小一号（DEPLOYED_GEAR_SCALE），不再压中央战场图与单位行。
## 基地装备区不再显示这些牌（见 _base_gear）。


static func _render_bf_deployed(screen: Variant, bf: int, z: Control) -> void:
	if bf < 0 or bf >= (screen.sim.deployed as Array).size():
		return
	var arr: Array = screen.sim.deployed[bf] as Array
	if arr.is_empty():
		return
	var hand: Variant = screen._hand_card_size()
	var w: Variant = roundf(hand.x * screen.DEPLOYED_GEAR_SCALE)
	var h: Variant = roundf(hand.y * screen.DEPLOYED_GEAR_SCALE)
	var zone_h: Variant = z.size.y if z.size.y > 0.0 else screen.BF_H - 6.0
	# 区宽：首次布局前 z.size.x 可能是 0 → 用战场几何口径兜底。
	var area_w = z.size.x
	if area_w <= 0.0:
		area_w = screen.CELL_W if bf == 2 else screen._bf_zone_rect(bf).size.x
	# 内侧边：A（左战场）贴右内缘，B（右战场）贴左内缘；
	# 男爵巢穴夹在两块战场中间的一格，靠右缘排，避开左上角的巢穴名条。
	var col_x = (area_w - w - 8.0) if bf != 1 else 8.0
	var mine: Array = []
	var foes: Array = []
	for g in arr:
		if screen._scr_side(int((g as Dictionary).get("side", 0))) == 1:
			foes.append(g)
		else:
			mine.append(g)
	# 敌方从外缘上方往下、我方从下往上；两侧共用一套步距，
	# 保证两端排满时也不在中段撞在一起（多件时压缩步距，只露窄条）。
	var pad = 8.0
	var n_all = foes.size() + mine.size()
	var step = h * 0.62
	if n_all > 2:
		step = minf(step, maxf(14.0, (zone_h - pad * 2.0 - h * 2.0) / float(n_all - 2)))
	screen._place_deploy_column(z, foes, bf, col_x, w, h, pad, step, true)
	screen._place_deploy_column(z, mine, bf, col_x, w, h, pad, step, false, zone_h)


## 一侧的部署装备沿战场外缘竖向叠放：from_top=true 从外缘上方往下，
## false 从外缘下方往上。步距由 _render_bf_deployed 统一算好，保证两侧不重叠。


static func _place_deploy_column(screen: Variant, z: Control, group: Array, bf: int, x: float,
		w: float, h: float, pad: float, step: float, from_top: bool,
		zone_h: float = 0.0) -> void:
	var n = group.size()
	if n == 0:
		return
	for i in range(n):
		var y = (pad + step * float(i)) if from_top \
			else (zone_h - pad - h - step * float(i))
		# 先放的那张压在上面（与单位行同一套阅读顺序），点击优先命中它。
		var card: Variant = screen._make_deployed_card(group[i] as Dictionary, bf,
			Vector2(x, y), w, h, 6 + (n - i))
		z.add_child(card)


## 单张部署装备缩略牌：卡面 + 「已部署」角标 + 底部卡名。


static func _make_deployed_card(screen: Variant, gd: Dictionary, bf: int, pos: Vector2,
		w: float, h: float, zidx: int) -> Panel:
	var gcid = String(gd.get("cid", ""))
	var is_bomb = gcid == "bomb_token"
	var side = int(gd.get("side", 0))
	var side_col: Color = screen.C_P1 if side == 1 else screen.C_P0
	var bcol: Color = Color(0.85, 0.35, 0.30) if is_bomb else side_col
	var card = Panel.new()
	card.position = pos
	card.size = Vector2(w, h)
	card.custom_minimum_size = Vector2(w, h)
	# PASS：不抢单位点击，但保留 tooltip 查看卡面。
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.set_meta("deployed_gear", true)
	card.set_meta("deployed_side", side)
	card.set_meta("gear_uid", int(gd.get("uid", -1)))
	card.z_index = zidx
	var bf_name = "A" if bf == 0 else ("B" if bf == 1 else "男爵巢穴")
	card.tooltip_text = screen.UiText.wrap_tip("[部署] · %s\n已部署在战场 %s（%s侧）" % [
		screen.sim.card_name(gcid), bf_name, "你" if side == screen._view_side() else "敌"])
	card.add_theme_stylebox_override("panel",
		screen._sb(Color(0.05, 0.07, 0.12, 0.94), bcol, 2, 5))
	var pic = TextureRect.new()
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.offset_left = 2.0
	pic.offset_top = 2.0
	pic.offset_right = -2.0
	pic.offset_bottom = -2.0
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = screen._tex(gcid)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(pic)
	# 「炸弹」已补官方 token 卡图（assets/mobile/cards/bomb_token.bin）；
	# 只有取不到图时才用文字兜底，避免卡图被「炸弹」两个字盖住。
	if is_bomb and pic.texture == null:
		var lb = Label.new()
		lb.text = "炸弹"
		lb.set_anchors_preset(Control.PRESET_FULL_RECT)
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.add_theme_font_size_override("font_size", 16)
		lb.add_theme_color_override("font_color", bcol)
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(lb)
	var badge = Label.new()
	badge.text = "已部署"
	badge.position = Vector2(2.0, 2.0)
	badge.size = Vector2(w - 4.0, 14.0)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", 9)
	badge.add_theme_color_override("font_color", screen.C_TEXT)
	badge.add_theme_stylebox_override("normal",
		screen._sb(Color(0.03, 0.05, 0.09, 0.86), Color(0, 0, 0, 0), 0, 4))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(badge)
	var nm = Label.new()
	nm.text = "炸弹" if is_bomb else screen.sim.card_name(gcid)
	nm.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	nm.offset_left = 1.0
	nm.offset_right = -1.0
	nm.offset_top = -16.0
	nm.offset_bottom = -1.0
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.add_theme_font_size_override("font_size", 9)
	nm.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 0.96))
	nm.add_theme_stylebox_override("normal",
		screen._sb(Color(0.045, 0.08, 0.14, 0.92), Color(0, 0, 0, 0), 0, 3))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(nm)
	return card


## 同一阵营的战场单位排成一行并水平居中；side=1 贴上沿，side=0 贴下沿。


static func _place_bf_row(screen: Variant, z: Control, zu: Array, side: int,
		area_w: float = 3.0 * CELL_W, top_pad: float = 0.0) -> void:
	var n = zu.size()
	if n == 0:
		return
	var any_held = false
	for u in zu:
		if bool(u["exhausted"]):
			any_held = true
			break
	# 横向卡占位更宽；混排时按最宽占位算，避免横置牌溢出区域
	var foot: Variant = screen.UNIT_H if any_held else screen.UNIT_W
	var avail = area_w - 14.0
	var overlap: Variant = foot * screen._unit_overlap_ratio()
	var total = float(n) * foot - float(n - 1) * overlap
	if n > 1 and total > avail:
		overlap = (float(n) * foot - avail) / float(n - 1)
	var step = foot - overlap
	var total_w = foot + step * float(n - 1)
	var x0 = (area_w - total_w) * 0.5
	# 标准卡尺寸：不再按数量缩放（BF_H 366 = 两排 176 + 14px 缝，正好放下）
	var sc = 1.0
	# 选目标时战场单位和基地单位一样要打金边：基地侧早就传了 targetable，
	# 战场侧漏传 → 只有战场卡自己（常驻金边）看着像目标，玩家一直点那张死图。
	var targeting: bool = screen._targeting_pending()
	# 从左到右排；倒序加入让左牌压住右牌左缘，最左张在最上层
	for i in range(n - 1, -1, -1):
		var u: Dictionary = zu[i]
		var card: Variant = screen._make_unit_card(u, sc, func() -> void: screen._on_bf_unit_click(u),
			targeting and screen._target_ok(u))
		var w: Variant = (screen.UNIT_H if bool(u["exhausted"]) else screen.UNIT_W) * sc
		var h: Variant = (screen.UNIT_W if bool(u["exhausted"]) else screen.UNIT_H) * sc
		var y: Variant = (top_pad + 4.0) if side == 1 else (screen.BF_H - 4.0 - h)
		card.position = Vector2(x0 + step * float(i) + (foot - w) * 0.5, y)
		z.add_child(card)


## 基地区域渲染：把 loc=base 的单位在基地区域内横排（官方：基地是整块位置，无坐标）。
## 基地「单位落点」条带：与 _render_base_zone 的左右让位完全一致。
## 只框这条中间带（而不是整段基地），否则框边会与棋盘外框重合、看起来没画。


static func _base_hl_rect(screen: Variant, sd: int) -> Rect2:
	var rows_s: Array = [4, 6] if sd == 0 else [0, 2]
	var y0: Variant = screen._row_y(int(rows_s[0]))
	var hz: float = screen._row_y(int(rows_s[1])) + screen._row_h(int(rows_s[1])) - y0
	# 2026-12-02 维护者：符文区缩窄 640→470，让出的 170px 全给基地单位带。
	var lpad = 490.0 if sd == 0 else 210.0
	var rpad = 650.0 if sd == 1 else 0.0
	if sd == 0:
		# 只按本侧基地装备区「实际占用宽度」预留：对手的装备在对手基地带，
		# 把它算进来会把「我的基地选定框」无端缩小一大截（用户 2026-11-19 反馈）。
		# 装备已改成叠放，多件也只占一套卡宽 + 叠压步进，单位区随之更宽。
		rpad = screen._base_gear_reserve(sd)
	var x: Variant = screen.BOARD_X + lpad + 4.0
	var w: float = float(screen.W) * screen.CELL_W - lpad - rpad - 8.0
	# 极端窄布局（装备很多）时保底，别把框缩成一条线。
	w = maxf(w, 220.0)
	return Rect2(x, y0 + 8.0, w, hz - 16.0)




static func _render_base_zone(screen: Variant, sd: int) -> void:
	if sd < 0 or sd >= screen.base_boxes.size():
		return
	var z: Control = screen.base_boxes[sd]
	for ch in z.get_children():
		z.remove_child(ch)
		ch.queue_free()
	var arr: Array = []
	for u in screen.sim.units:
		# 纯自对弈：下方基地带放当前视角方的单位，上方放对手（坐次跟着视角切）。
		if screen._scr_side(int(u["side"])) != sd:
			continue
		if screen.sim.loc_bf(screen.sim.loc_of(u)) >= 0:
			continue
		arr.append(u)
	if arr.is_empty():
		return
	# 区域高度：单位排在上方 62%，下方留给装备排
	# 符文栏占着基地带的一角（我方左下 / 对手右上），基地单位让开这段，别压到符文上。
	# 2026-12-02：符文区 640→470，我方让位同步 660→490，单位区加宽 170px。
	var area_w: float = z.size.x
	# 敌方基地还要让开左上角的传奇/英雄/牌堆竖排组（x124..388 → 区相对 ~198）
	var lpad = 490.0 if sd == 0 else 210.0
	var rpad = 650.0 if sd == 1 else 0.0
	# 装备区卡图铺在基地带右段（见 _render_hud），基地单位要给装备让出这段宽度，
	# 否则大卡图会直接盖住装备卡，点不到也看不清。
	if sd == 0:
		# 同 _base_hl_rect：按装备实际占用宽度让位，让单位尽量舒展。
		rpad = screen._base_gear_reserve(sd)
	screen._place_bf_row_area(z, arr, area_w, 0.0, z.size.y, lpad, rpad)


## 在任意高度的区域容器里横排一组单位（复用战场排布的比例逻辑）。


static func _place_bf_row_area(screen: Variant, z: Control, zu: Array, area_w: float,
		top_pad: float, area_h: float, left_pad: float = 0.0,
		right_pad: float = 0.0) -> void:
	var n = zu.size()
	if n == 0:
		return
	var any_held = false
	for u in zu:
		if bool(u["exhausted"]):
			any_held = true
			break
	var foot: Variant = screen.UNIT_H if any_held else screen.UNIT_W
	var avail = area_w - left_pad - right_pad - 24.0
	var overlap: Variant = foot * screen._unit_overlap_ratio()
	var total = float(n) * foot - float(n - 1) * overlap
	if n > 1 and total > avail:
		overlap = (float(n) * foot - avail) / float(n - 1)
	var step = foot - overlap
	var total_w = foot + step * float(n - 1)
	var x0 = left_pad + (area_w - left_pad - right_pad - total_w) * 0.5
	if x0 < left_pad:
		x0 = left_pad
	var sc = 1.0
	# 基地单位不在棋盘格上：待决选目标时必须走目标路由，
	# 否则点击只会「选中单位」，控潮者等「选一名在其他位置的友方」永远点不到基地里的单位。
	var targeting: bool = screen._targeting_pending()
	for i in range(n - 1, -1, -1):
		var u: Dictionary = zu[i]
		var card: Variant = screen._make_unit_card(u, sc, func() -> void: screen._on_base_unit_click(u),
			targeting and screen._target_ok(u))
		var w: Variant = (screen.UNIT_H if bool(u["exhausted"]) else screen.UNIT_W) * sc
		var h: Variant = (screen.UNIT_W if bool(u["exhausted"]) else screen.UNIT_H) * sc
		var y = maxf(top_pad + 4.0, (area_h - h) * 0.5)
		card.position = Vector2(x0 + step * float(i) + (foot - w) * 0.5, y)
		z.add_child(card)




static func _render_board(screen: Variant) -> void:
	# 先记下各单位此刻的屏幕位置（清空重建之前）：移动动画的起飞点要用移动前的位置
	screen._capture_unit_prev_pos()
	# 驭风而行第二段：把该单位的所有可达格画成金色（红=进入敌方战场开战）
	if screen._pending_mine(screen.sim.pending_target) \
			and String(screen.sim.pending_target.get("kind", "")) == "move_dest":
		screen.reach.clear()
		screen.reach_attack.clear()
		for t in screen.sim.effect_move_cells(int(screen.sim.pending_target.get("src_uid", -1))):
			var mk = "%d_%d" % [int(t["c"]), int(t["r"])]
			if bool(t.get("attack", false)):
				screen.reach_attack[mk] = true
			else:
				screen.reach[mk] = true
	var targeting: bool = screen._targeting_pending()
	var nbf: int = 3 if screen.sim != null and screen.sim.pit_active else 2
	for bf in range(screen.bf_boxes.size()):
		var z: Control = screen.bf_boxes[bf]
		z.visible = bf < nbf
		screen.bf_hl[bf].visible = bf < nbf
		for ch in z.get_children():
			z.remove_child(ch)
			ch.queue_free()
	# 基地区域：单位在区域内横排（位置制，基地无坐标）
	for sd in range(screen.base_boxes.size()):
		screen._render_base_zone(sd)
	# 整块战场高亮（目标 / 可达 / 开战）统一画在大格面板上
	for bf in range(nbf):
		var ztgt = false
		var zatk = false
		var zrch = false
		for zc in screen._zone_cols(bf):
			var zk = "%d_%d" % [zc, screen.BF_ROW]
			if screen.reach_attack.has(zk):
				zatk = true
			if screen.reach.has(zk):
				zrch = true
		if targeting:
			for ou in screen._zone_units(bf):
				if screen._target_ok(ou):
					ztgt = true
					break
		var st: StyleBox = StyleBoxEmpty.new()
		if zatk:
			st = screen._sb(Color(0.95, 0.32, 0.32, 0.14), Color(0.96, 0.40, 0.40, 0.75), 2, 8)
		elif zrch:
			st = screen._sb(Color(0.90, 0.73, 0.32, 0.10), Color(0.90, 0.73, 0.32, 0.60), 2, 8)
		elif ztgt:
			st = screen._sb(Color(0.90, 0.73, 0.32, 0.16), Color(0.90, 0.73, 0.32, 0.85), 2, 8)
		if bf < screen.bf_hl.size():
			screen.bf_hl[bf].add_theme_stylebox_override("panel", st)
	# 基地区域与战场同款整块金框：打出单位 / 移动单位到基地时不再「没有框」。
	for sd in range(screen.base_hl.size()):
		# 该屏幕基地带里坐的是哪个逻辑 side（纯自对弈时随视角翻转）。
		var b_side: int = screen._band_side(sd)
		var brow: int = screen.DEPLOY[b_side]
		var b_rch = false
		# 不只看 reach 键：选中的手牌 / 选中单位的可移动位置都能直接判断，
		# 避免某个交互路径漏写 base 键时框不亮（实机「基地永远没有框」）。
		if (screen.selected_hand >= 0 or screen.selected_hero) and b_side == screen._view_side():
			# [部署] 装备只能打到战场：基地不亮、也不能被当成落点。
			var sel_deploy = false
			if screen.selected_hand >= 0:
				var hs_base: Array = screen.sim.ps[screen._view_side()]["hand"]
				if screen.selected_hand < hs_base.size():
					sel_deploy = bool(screen.sim.eff_of(String(hs_base[screen.selected_hand])).get("deploy", false))
			if not sel_deploy:
				b_rch = true
		elif screen.selected_uid >= 0 and b_side == int(screen.sim.unit_by_id(screen.selected_uid).get("side", -1)):
			for mloc in screen.sim.reachable_locs(screen.selected_uid):
				if String(mloc.get("loc", "")) == screen.sim.LOC_BASE:
					b_rch = true
					break
		if not b_rch:
			for bc in range(screen.W):
				if screen.reach.has("%d_%d" % [bc, brow]):
					b_rch = true
					break
		var b_tgt = false
		if targeting:
			for bu in screen.sim.units:
				if screen._scr_side(int(bu["side"])) != sd:
					continue
				if screen.sim.loc_bf(screen.sim.loc_of(bu)) >= 0:
					continue
				if screen._target_ok(bu):
					b_tgt = true
					break
		var bst: StyleBox = StyleBoxEmpty.new()
		var show_b: bool = b_rch or b_tgt
		if b_rch:
			bst = screen._sb(Color(0.90, 0.73, 0.32, 0.06), Color(0.96, 0.80, 0.36, 0.98), 3, 10)
		elif b_tgt:
			bst = screen._sb(Color(0.90, 0.73, 0.32, 0.08), Color(0.96, 0.80, 0.36, 1.0), 3, 10)
		var bhl: Variant = screen.base_hl[sd] as Panel
		bhl.visible = show_b
		if show_b:
			# 关键：框必须落在「基地单位实际落点」的中间条带，而不是整个基地带。
			# 整个基地带的四条边与棋盘外框重合，看上去就像没有框（用户实机反馈）。
			var br: Variant = screen._base_hl_rect(sd)
			bhl.position = br.position
			bhl.size = br.size
		bhl.add_theme_stylebox_override("panel", bst)
	for r in range(screen.H):
		for c in range(screen.W):
			if r != screen.BF_ROW or screen.cells[r][c] == null:
				continue
			var b: Button = screen.cells[r][c]
			var box: HBoxContainer = b.get_meta("box")
			for ch in box.get_children():
				box.remove_child(ch)
				ch.queue_free()
			var rk = "%d_%d" % [c, r]
			var zone: Variant = screen._zone_of(r, c)
			var normal: StyleBox = StyleBoxEmpty.new()
			var hover: StyleBox = screen._sb(Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.09), 1, 3)
			if zone >= 0:
				# 整块战场由 bf_hl 统一描边；小格自身不描边，避免看成三小格
				hover = normal
			else:
				if targeting:
					var hit = false
					for ou in screen.sim.units_at(c, r):
						if screen._target_ok(ou):
							hit = true
							break
					if hit:
						normal = screen._sb(Color(0.90, 0.73, 0.32, 0.16), Color(0.90, 0.73, 0.32, 0.85), 2, 4)
						hover = screen._sb(Color(0.90, 0.73, 0.32, 0.26), screen.C_GOLD, 2, 4)
				if screen.reach_attack.has(rk):
					# 敌方战场格：红色高亮 = 进入即开战
					normal = screen._sb(Color(0.95, 0.32, 0.32, 0.14), Color(0.96, 0.40, 0.40, 0.75), 1, 3)
					hover = screen._sb(Color(0.95, 0.32, 0.32, 0.24), screen.C_P1, 1, 3)
				elif screen.reach.has(rk):
					normal = screen._sb(Color(0.90, 0.73, 0.32, 0.10), Color(0.90, 0.73, 0.32, 0.55), 1, 3)
					hover = screen._sb(Color(0.90, 0.73, 0.32, 0.18), screen.C_GOLD, 1, 3)
			b.add_theme_stylebox_override("normal", normal)
			b.add_theme_stylebox_override("hover", hover)
			b.add_theme_stylebox_override("pressed", normal)
			b.add_theme_stylebox_override("disabled", normal)
			if zone >= 0:
				# 大格：单位由 _render_bf_zone 统一叠放；这里只给整块区域挂提示
				var zu: Variant = screen._zone_units(zone)
				# 悬停战场＝同时看战场卡效果：只写「战场 A（整块区域）」会让玩家
				# 想知道帝柳之林/虚空之门到底做什么时无从查起。
				var bf_tip: Variant = screen._bf_effect_tip(zone)
				if zu.is_empty():
					var btip = "%s（整块战场区域，可叠放多张单位）" % screen.sim.zone_label(c, r)
					if bf_tip != "":
						btip += "\n" + bf_tip
					b.tooltip_text = screen.UiText.wrap_tip(btip)
				else:
					var names: Array = []
					for ou in zu:
						names.append(String((ou["card"] as Dictionary).get("name", "?")))
					var btip2 = "%s（整块战场区域）\n%s\n共 %d 名单位" % [
						screen.sim.zone_label(c, r), "、".join(names), zu.size()]
					if bf_tip != "":
						btip2 += "\n\n" + bf_tip
					b.tooltip_text = screen.UiText.wrap_tip(btip2)
				continue
			var occ: Array = screen.sim.units_at(c, r)
			# 位置制：基地是整块区域，单位由 _render_base_zone 统一横排；格内不再重复画
			if r != screen.BF_ROW and zone < 0:
				occ = []
			if occ.is_empty():
				b.tooltip_text = screen.sim.zone_label(c, r)
				continue
			var n = occ.size()
			var sc = 1.0
			var gap = 2
			if n > 1:
				var foot: Variant = screen.UNIT_W
				for k in range(n):
					if bool(occ[k]["exhausted"]):
						foot = screen.UNIT_H
						break
				var total: float = float(n) * foot * sc + float(n - 1) * float(gap)
				var avail: Variant = screen.CELL_W - 8.0
				if total > avail:
					gap = -int(ceil((total - avail) / float(n - 1)))
			box.add_theme_constant_override("separation", gap)
			for k in range(n):
				box.add_child(screen._make_unit_card(occ[k], sc))
			var u: Dictionary = occ[0]
			var cd: Dictionary = u["card"]
			var dtxt = ""
			for d in (cd.get("domains", []) as Array):
				var dd = String(d)
				if dd != "" and dd != "colorless":
					if dtxt != "":
						dtxt += " + "
					dtxt += screen.sim.domain_label(dd)
			var dom_show: String = dtxt if dtxt != "" else "无色"
			var cdesc: String = String(cd.get("desc", "")).strip_edges()
			b.tooltip_text = screen.UiText.wrap_tip("%s  ·  %s\n%s\n战力 %d · 移速 %d · 本回合承伤 %d%s" % [
				String(cd.get("name", "?")), screen.sim.zone_label(c, r), dom_show,
				int(cd.get("might", 0)), int(cd.get("move", 1)), int(u["damage"]),
				("\n\n" + cdesc) if cdesc != "" else ""])
	for bf in range(nbf):
		screen._render_bf_zone(bf)


## 扇形手牌布局。
## 每张牌以「底边中心」为枢轴：水平按间距排开、角度由中心向两侧递增、
## 垂直落在一条很缓的下凸弧上（两侧下沉 HAND_FAN_DROP）。
## 于是卡片顶部向外散开、底部收拢，读起来就是一把张开的扇子。
## 牌多到放不下时压缩间距（允许叠压），z 序左→右递增，右边的牌压住左边的。


static func _layout_hand_fan(screen: Variant) -> void:
	var n: Variant = screen.hand_box.get_child_count()
	if n == 0:
		return
	var card_sz: Variant = screen._hand_card_size()
	var card_w = card_sz.x
	var card_h = card_sz.y
	var avail: Variant = screen.hand_box.size.x
	if avail < 2.0:
		avail = screen._hand_band_w() - 24.0
	# 角度：牌少按步长放开，牌多压到封顶跨度
	var span: Variant = screen.HAND_FAN_STEP * float(n - 1)
	if span > screen.HAND_FAN_MAX_SPAN:
		span = screen.HAND_FAN_MAX_SPAN
	# 旋转会让卡片「顶部」横向外扩，可用宽度要先扣掉这部分，否则最边上的牌会压出面板
	var over = card_h * sin(deg_to_rad(span) * 0.5)
	var avail_eff = maxf(card_w, avail - over * 2.0 - 8.0)
	# 水平间距：桌面 0.84 卡宽（叠 ~20px，保留牌摞厚度感）；
	# 手机放宽到 0.92 且下限抬到 0.72，卡面角标/费用不再被整片盖住。
	var gap_ratio: Variant = 0.92 if screen.DisplayFit.is_mobile() else 0.84
	var min_ratio: Variant = 0.72 if screen.DisplayFit.is_mobile() else 0.46
	var gap = card_w * gap_ratio
	if n > 1:
		gap = minf(gap, (avail_eff - card_w) / float(n - 1))
		gap = maxf(gap, card_w * min_ratio)
	var drop: Variant = screen.HAND_FAN_DROP if n > 1 else 0.0
	var mid = float(n - 1) * 0.5
	var cx = avail * 0.5
	# 扇弧：中间卡顶到最高、两侧按 |t|² 往下沉，形成「中间高两侧低」的展开扇面。
	# 反过来（两侧抬高）就是碗形，看着像牌从桌上翘起来。
	for i in range(n):
		var c: Variant = screen.hand_box.get_child(i) as Control
		if c == null:
			continue
		var t = float(i) - mid
		var norm = 0.0 if mid <= 0.0 else t / mid   # -1 .. 1
		var ang = deg_to_rad(span) * 0.5 * norm
		var y = drop * norm * norm
		c.pivot_offset = Vector2(card_w * 0.5, card_h)
		c.size = Vector2(card_w, card_h)
		c.position = Vector2(cx + gap * t - card_w * 0.5, y)
		c.rotation = ang
		c.z_index = 10 + i
		# 悬停要能回到原始扇形姿态，把基准值挂在节点上
		c.set_meta("fan_rot", ang)
		c.set_meta("fan_y", y)
		c.set_meta("fan_z", 10 + i)




static func _render_hand(screen: Variant) -> void:
	for ch in screen.hand_box.get_children():
		screen.hand_box.remove_child(ch)
		ch.queue_free()
	var view_side: int = screen._view_side()
	var hand: Array = screen.sim.ps[view_side]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		var b: Variant = screen._make_hand_card(cid, i, true)
		var why: String = String(screen.sim.play_block_reason(view_side, cid))
		if why != "":
			b.modulate = Color(0.56, 0.58, 0.64)
			b.tooltip_text += "\n⚠ " + why
		else:
			# 可打出的牌用暖金细边标出来，一眼区分「现在能出 / 还不能出」
			var ok_style: Variant = screen._sb(Color(0.02, 0.04, 0.08, 0.66),
				Color(0.90, 0.73, 0.32, 0.42), 1, 8)
			ok_style.shadow_color = Color(0, 0, 0, 0.38)
			ok_style.shadow_size = 6
			ok_style.shadow_offset = Vector2(0, 3)
			b.add_theme_stylebox_override("normal", ok_style)
		if screen.selected_hand == i or (not screen.ambush_place.is_empty() \
				and int(screen.ambush_place.get("idx", -1)) == i):
			b.add_theme_stylebox_override("normal", screen._sb(Color(0, 0, 0, 0), screen.C_GOLD, 2))
		screen.hand_box.add_child(b)
	screen._layout_hand_fan()
	# 抽卡动画：手牌变多 → 新增的牌从牌堆飞入（调度阶段不播，热座换观看方时重置快照）
	var hand_ids: Array = (hand as Array).duplicate()
	if view_side != screen._prev_hand_view or screen.sim.phase == "MULLIGAN":
		screen._prev_hand_view = view_side
		screen._prev_hand_ids = hand_ids
	elif hand_ids.size() > screen._prev_hand_ids.size():
		var deck_from: Variant = Vector2(screen.PILE_X + 4.0, screen.PILE_Y)
		for k in range(screen._prev_hand_ids.size(), hand_ids.size()):
			var node: Variant = screen.hand_box.get_child(mini(k, screen.hand_box.get_child_count() - 1)) as Control
			if node != null:
				screen._spawn_draw_fx(String(hand_ids[k]), node,
					deck_from + Vector2(0.0, 10.0 * float(k - screen._prev_hand_ids.size())))
		screen._prev_hand_ids = hand_ids
	else:
		screen._prev_hand_ids = hand_ids


## 抽卡动画：卡面从牌堆位置飞向手牌里的真实落点，落位后移除。
## 真实卡牌由 _render_hand 正常创建；这里只做一段 0.3 秒的视觉补间。


static func _spawn_draw_fx(screen: Variant, cid: String, target: Control, from: Vector2) -> void:
	if screen.fx_open:
		return  # 结算弹窗打开时不叠加飞行动画
	# 设置「卡牌动效」关闭：抽到的牌直接出现在手牌里。
	if not screen.AppState.fx_card_anim_on():
		return
	var tex: Variant = screen._tex(cid)
	if tex == null:
		return
	var fx = TextureRect.new()
	fx.texture = tex
	fx.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fx.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var fx_sz: Variant = screen._hand_card_size()
	fx.custom_minimum_size = fx_sz
	fx.size = fx_sz
	fx.position = from
	fx.pivot_offset = fx_sz * 0.5
	fx.scale = Vector2(0.55, 0.55)
	fx.modulate = Color(1, 1, 1, 0.0)
	fx.z_index = 60
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(fx)
	# 等一帧让手牌布局稳定，再取真实落点（节点可能已被下一次渲染释放）。
	# 这里不能 await：调用方（_render_hand / render）是同步的，await 会触发
	# 「Trying to call an async function without await」并丢掉后续补间。
	# 同一帧可能抽多张牌：每张 fx 的落点登记到 pending，只挂一次 process_frame
	# （此前直接 bind 连接同一静态函数，Godot 会判成重复连接 → 后面的飞牌直接不播）。
	var tree: SceneTree = screen.get_tree()
	if tree == null:
		fx.queue_free()
		return
	var pend_v: Variant = screen.get_meta("_draw_fx_pending", [])
	var pend: Array = pend_v if typeof(pend_v) == TYPE_ARRAY else []
	pend.append({"fx": fx, "target": target})
	screen.set_meta("_draw_fx_pending", pend)
	if bool(screen.get_meta("_draw_fx_scheduled", false)):
		return
	screen.set_meta("_draw_fx_scheduled", true)
	tree.process_frame.connect(_flush_draw_fx.bind(screen), CONNECT_ONE_SHOT)


## 下一帧统一结算本帧登记的抽牌飞行动画。
static func _flush_draw_fx(screen: Variant) -> void:
	if not is_instance_valid(screen):
		return
	screen.set_meta("_draw_fx_scheduled", false)
	var pend_v: Variant = screen.get_meta("_draw_fx_pending", [])
	screen.set_meta("_draw_fx_pending", [])
	if typeof(pend_v) != TYPE_ARRAY:
		return
	for item_v in (pend_v as Array):
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_v
		_finish_draw_fx(screen, item.get("fx", null), item.get("target", null))


## 注意：参数必须保持 Variant —— 手牌节点可能在下一帧前已被重建释放，
## 若声明成 Control，传参阶段就会因已释放对象报「Cannot convert argument」。
static func _finish_draw_fx(screen: Variant, fx: Variant, target: Variant) -> void:
	if not is_instance_valid(fx) or not is_instance_valid(screen):
		return
	var to: Variant = screen.hand_box.global_position if screen.hand_box != null else Vector2(960.0, 990.0)
	var rot = 0.0
	if is_instance_valid(target):
		# 扇形手牌里卡片是带旋转的：按「中心」对齐并把角度补过去，
		# 否则飞牌会以未旋转的左上角落位，落到倾斜的牌上明显错位。
		to = target.global_position + target.size * 0.5 - fx.size * 0.5
		rot = target.rotation
	var tw: Variant = screen.create_tween()
	tw.tween_property(fx, "modulate:a", 1.0, 0.10)
	tw.parallel().tween_property(fx, "scale", Vector2.ONE, 0.30) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(fx, "position", to, 0.30) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(fx, "rotation", rot, 0.30) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(fx.queue_free)


## 战报回溯（全屏）：这里保留**全部**记录，包括侧栏过滤掉的子步骤与开局规则。
## 排版与侧栏一致——按回合分组，按事件类型分色，否则几百行同色小字等于没有回溯。
## 注意不要开 bbcode：规则正文里全是 [A]/[T]/[0] 这类方括号，会被当标签吞掉。


static func _render_log_overlay(screen: Variant) -> void:
	screen.info_body.text = ""
	var last_turn = ""
	for l in screen.sim.lines:
		var t = String(l["t"])
		if t != last_turn:
			if last_turn != "":
				screen.info_body.add_text("\n")
			last_turn = t
			screen.info_body.push_color(screen.C_GOLD)
			screen.info_body.push_font_size(15)
			screen.info_body.add_text("第 %s 回合" % t.trim_prefix("T"))
			screen.info_body.pop()
			screen.info_body.pop()
			screen.info_body.add_text("\n")
		var k = String(l.get("c", ""))
		match k:
			"doc": screen.info_body.push_color(screen.C_DIM)
			"good": screen.info_body.push_color(screen.C_JADE)
			"bad": screen.info_body.push_color(screen.C_VERMILION)
			"gold": screen.info_body.push_color(screen.C_GOLD)
			_: screen.info_body.push_color(screen.C_TEXT)
		screen.info_body.add_text("  " + String(l["m"]) + "\n")
		screen.info_body.pop()




static func hint(screen: Variant, msg: String) -> void:
	# 连接早期（UI 还没建好）就可能收到断线/错误提示，别让提示条本身炸掉流程。
	if screen.hint_label == null:
		print("[hint] ", msg)
		return
	screen.hint_label.text = msg


# ---------- 输入 ----------

## 进入「选中一张手牌 → 点金色高亮落点」的放置态。
## 点击模式下基地满时会回退到这里；拖曳模式的单击 / 拖起也都走这里。


static func _enter_placement(screen: Variant, idx: int, note: String = "") -> void:
	var view_side: int = screen._view_side()
	var hand: Array = screen.sim.ps[view_side]["hand"]
	if idx < 0 or idx >= hand.size():
		return
	var cid = String(hand[idx])
	var dep: int = screen.DEPLOY[view_side]
	# 普通出牌选择与 [待命] 布置互斥：进入放置态即退出待命布置
	screen.ambush_place = {}
	screen.selected_hand = idx
	screen.selected_uid = -1
	screen.selected_uids.clear()
	screen.selected_hero = false
	screen._reset_haste_dialog()
	screen.reach.clear()
	screen.reach_attack.clear()
	var is_deploy_gear: Variant = bool(screen.sim.eff_of(cid).get("deploy", false))
	var open_cells: Array = []
	if is_deploy_gear:
		# [部署] 只能打到战场（官方：部署装备可打到任何战场，敌我控制皆可）。
		# 不再点亮基地，也不需要「先点基地再选战场」。
		for bf_pick in range(3 if screen.sim.pit_active else 2):
			var bc_pick: int = screen.sim.RIFT if bf_pick == 2 else screen.sim._first_bf_col(bf_pick)
			screen.reach["%d_%d" % [bc_pick, screen.sim.BF_ROW]] = true
	else:
		for c in range(screen.W):
			if c != screen.RIFT:
				screen.reach["%d_%d" % [c, dep]] = true
		open_cells = screen.sim.open_bf_cells(view_side, cid)
		for cell in open_cells:
			screen.reach["%d_%d" % [int(cell["c"]), int(cell["r"])]] = true
	if note != "":
		screen.hint(note)
	else:
		var chosen: Dictionary = screen.sim.cards.get(cid, {})
		var extra = ""
		if int(chosen.get("power", 0)) > 0:
			extra = " · 另需回收 %d 枚%s符文" % [
				int(chosen.get("power", 0)),
				screen.sim.domain_label(String(chosen.get("power_domain", "")))]
		var haste_note = ""
		if screen.sim.eff_of(cid).get("haste", false):
			var hc_note: Dictionary = screen.sim.haste_extra_cost(view_side, cid)
			haste_note = " · 打出时可额外支付 %d 法力 + %d 枚%s符能（活跃进场）" % [
				int(hc_note["energy"]), int(hc_note["power"]),
				screen.sim.domain_label(String(hc_note["power_domain"]))]
		var where_txt = "基地/战场均可"
		if is_deploy_gear:
			where_txt = "[部署] 只能点战场（任意战场均可）"
		elif open_cells.is_empty():
			where_txt = "当前只能打到基地（战场需要由你控制或已开放）"
		screen.hint("「%s」→ 点金色高亮区域完成打出（%s，无需精确格子）%s%s" % [
			screen.sim.card_name(cid), where_txt, extra, haste_note])
	screen.render()




static func _cancel_placement(screen: Variant) -> void:
	screen.ambush_place = {}
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_uids.clear()
	screen.selected_hero = false
	screen.reach.clear()
	screen.reach_attack.clear()
	screen.render()


## 当前是否允许发起拖曳：判定集中在 InteractionPolicy（官方 getHandCardGesturePolicy）。


static func _drag_allowed(screen: Variant) -> bool:
	return screen.InteractionPolicy.can_start_drag(screen)


## 手牌 Button 的左键按下：先记为「待判定」，越过阈值才真正开始拖曳；
## 这样单击仍然走 Button.pressed（选中放置 / 施放法术）。


static func _on_hand_card_input(screen: Variant, ev: InputEvent, idx: int, cid: String) -> void:
	if screen.replay_mode:
		return
	if ev is InputEventMouseButton:
		var mb = ev as InputEventMouseButton
		# 记录最近一次手牌松手时刻：提示浮层要等它之后再弹（官方同款防跳变）。
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			screen._last_card_release_ms = Time.get_ticks_msec()
			var lp_fired: Variant = screen.long_press_fired
			screen._cancel_long_press()
			if lp_fired:
				# 长按预览已经打开，松手不要再触发 Button.pressed 的出牌。
				screen.drag_just_finished = true
			return
		# 任何可见手牌都能长按看大图：旧实现只在「可拖曳」时启动计时，
		# 导致法术牌 / 点击模式下长按完全没反应（2026-11-21 反馈）。
		screen.drag_just_finished = false
		screen._start_long_press({"kind": "hand", "idx": idx, "cid": cid})
		# 手势策略集中在 InteractionPolicy（官方 getHandCardGesturePolicy）：
		# 拖曳是否可用、法术是否只能点击，都由策略给出，组件不单独判。
		if not bool(screen.InteractionPolicy.hand_card_gesture(screen, cid)["drag"]):
			return
		screen.drag_start = screen._event_pos(mb)
		screen.drag_pending = {"idx": idx, "cid": cid}


## 事件的 viewport 坐标 → 本 Control 的画布坐标（canvas_items 拉伸下也成立）。
## 刻意不读 get_global_mouse_position()：自动化注入的输入事件不会更新系统鼠标位置。


static func _event_pos(screen: Variant, ev: InputEventMouse) -> Vector2:
	return screen.get_global_transform_with_canvas().affine_inverse() * ev.global_position


## 画布坐标 → 落点。只认我方基地与三处战场，敌方半场一律无效。
## 返回 {c, r, rect, name}；rect 用来画金色落点框。


static func _drop_target(screen: Variant, pos: Vector2) -> Dictionary:
	# 拖的是可待命牌：两块战场外侧的待命区优先于普通战场/男爵巢穴。
	if screen.drag_active and screen.drag_standby:
		for bf in range(2):
			var sr: Variant = screen._standby_strip_rect(bf)
			if sr.has_point(pos):
				return {"c": int(screen.sim._first_bf_col(bf)), "r": screen.BF_ROW,
					"rect": sr, "name": "待命区", "kind": "ambush_strip", "bf": bf}
	# 战场落点必须落在本次放置的高亮区内（即 _enter_placement 用 open_bf_cells
	# 算出的合法落点）：敌方 / 无主战场不能因为「画面上是战场」就亮金框，
	# 否则松手才发现非法。基地不受此限（普通出牌总能落到基地）。
	if screen.sim.pit_active and screen._bf_zone_rect(2).has_point(pos) \
			and screen.reach.has("%d_%d" % [screen.RIFT, screen.BF_ROW]):
		return {"c": screen.RIFT, "r": screen.BF_ROW, "rect": screen._bf_zone_rect(2), "name": "男爵巢穴"}
	for bf in range(2):
		var rb: Variant = screen._bf_zone_rect(bf)
		if rb.has_point(pos) \
				and screen.reach.has("%d_%d" % [int(screen.sim._first_bf_col(bf)), screen.BF_ROW]):
			return {"c": int(screen.sim._first_bf_col(bf)), "r": screen.BF_ROW,
				"rect": rb, "name": "战场 %s" % ("A" if bf == 0 else "B")}
	var y0: Variant = screen._row_y(4)
	var base_rect: Variant = Rect2(screen.BOARD_X, y0, float(screen.W) * screen.CELL_W,
		screen._row_y(6) + screen._row_h(6) - y0)
	var dep_rep: int = int(screen.DEPLOY[screen._view_side()])
	if base_rect.has_point(pos) \
			and screen.reach.has("%d_%d" % [int(screen.sim._first_deploy_col(screen._view_side())), dep_rep]):
		return {"c": int(screen.sim._first_deploy_col(screen._view_side())),
			"r": dep_rep, "rect": base_rect, "name": "我方基地"}
	return {}




static func _begin_drag(screen: Variant, pos: Vector2) -> void:
	if screen.drag_pending.is_empty():
		return
	screen.drag_idx = int(screen.drag_pending["idx"])
	screen.drag_cid = String(screen.drag_pending["cid"])
	screen.drag_pending = {}
	screen.drag_active = true
	screen.drag_standby = bool(screen.sim.eff_of(screen.drag_cid).get("ambush", false)) \
		and screen.sim.ambush_card_ok(screen._view_side(), screen.drag_idx)
	if screen.drag_standby and screen.sim.is_spell(screen.drag_cid):
		# [待命] 法术没有普通落点：只显示待命区，拖到别处视为取消。
		screen.selected_hand = -1
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.hint("拖到战场外侧的待命区待命；拖回手牌/其他区域取消")
	else:
		screen._enter_placement(screen.drag_idx,
			"拖曳「%s」→ 松手落在金色高亮的基地 / 战场，或战场外侧的待命区；拖回手牌或按 Esc 取消" % [
				screen.sim.card_name(screen.drag_cid)])
	screen.drop_marker = Panel.new()
	screen.drop_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.drop_marker.z_index = 110
	screen.drop_marker.add_theme_stylebox_override("panel",
		screen._sb(Color(0.94, 0.78, 0.38, 0.14), screen.C_GOLD, 3, 10))
	screen.add_child(screen.drop_marker)
	screen.drag_ghost = TextureRect.new()
	screen.drag_ghost.texture = screen._tex(screen.drag_cid)
	screen.drag_ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.drag_ghost.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var ghost_sz: Variant = screen._hand_card_size()
	screen.drag_ghost.size = ghost_sz
	screen.drag_ghost.custom_minimum_size = ghost_sz
	screen.drag_ghost.modulate = Color(1, 1, 1, 0.88)
	screen.drag_ghost.z_index = 120
	screen.drag_ghost.pivot_offset = ghost_sz * 0.5
	screen.drag_ghost.scale = Vector2(1.10, 1.10)
	screen.drag_ghost.rotation = deg_to_rad(-3.0)
	screen.drag_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(screen.drag_ghost)
	# 原位留一张半透明「空位」，避免和拖影看起来像两张牌
	if screen.hand_box != null and screen.drag_idx < screen.hand_box.get_child_count():
		screen.drag_source = screen.hand_box.get_child(screen.drag_idx) as Control
		if screen.drag_source != null:
			screen.drag_source.modulate = Color(1, 1, 1, 0.32)
	screen._update_drag(pos)




static func _update_drag(screen: Variant, pos: Vector2) -> void:
	if screen.drag_ghost != null and is_instance_valid(screen.drag_ghost):
		screen.drag_ghost.position = pos - screen.drag_ghost.size * 0.5
	var t: Variant = screen._drop_target(pos)
	if screen.drop_marker != null and is_instance_valid(screen.drop_marker):
		screen.drop_marker.visible = not t.is_empty()
		if not t.is_empty():
			var rr: Rect2 = t["rect"]
			screen.drop_marker.position = rr.position
			screen.drop_marker.size = rr.size
			if String(t.get("kind", "")) == "ambush_strip":
				screen.drop_marker.add_theme_stylebox_override("panel",
					screen._sb(Color(0.95, 0.80, 0.36, 0.22), Color(1.0, 0.88, 0.48, 1.0), 3, 8))
			else:
				screen.drop_marker.add_theme_stylebox_override("panel",
					screen._sb(Color(0.94, 0.78, 0.38, 0.14), screen.C_GOLD, 3, 10))




static func _clear_drag_visuals(screen: Variant) -> void:
	if screen.drag_ghost != null and is_instance_valid(screen.drag_ghost):
		screen.remove_child(screen.drag_ghost)
		screen.drag_ghost.queue_free()
	screen.drag_ghost = null
	if screen.drop_marker != null and is_instance_valid(screen.drop_marker):
		screen.remove_child(screen.drop_marker)
		screen.drop_marker.queue_free()
	screen.drop_marker = null
	if screen.drag_source != null and is_instance_valid(screen.drag_source):
		screen.drag_source.modulate = Color(1, 1, 1, 1.0)
	screen.drag_source = null




static func _cancel_drag(screen: Variant) -> void:
	screen._last_card_release_ms = Time.get_ticks_msec()
	screen._clear_drag_visuals()
	screen.drag_active = false
	screen.drag_pending = {}
	screen.drag_idx = -1
	screen.drag_cid = ""
	screen.drag_standby = false
	screen.drag_just_finished = true
	screen._cancel_placement()
	screen.hint("已取消拖曳，卡牌仍在手牌")


## 松手：合法落点直接复用 _on_cell 的放置分支（含急速确认 / 合法性校验），
## 非法落点则取消，不消耗任何资源。


static func _drop_drag(screen: Variant, pos: Vector2) -> void:
	screen._last_card_release_ms = Time.get_ticks_msec()
	var t: Variant = screen._drop_target(pos)
	var di: Variant = screen.drag_idx
	var dc: Variant = screen.drag_cid
	var was_standby: Variant = screen.drag_standby
	# 拖回原手牌位置 = 取消（手机/PC 统一的取消手势）。
	var back_to_source = false
	if screen.drag_source != null and is_instance_valid(screen.drag_source):
		var gpos: Vector2 = screen.get_global_transform_with_canvas() * pos
		back_to_source = screen.drag_source.get_global_rect().has_point(gpos)
	screen._clear_drag_visuals()
	screen.drag_active = false
	screen.drag_pending = {}
	screen.drag_just_finished = true  # 抑制本次 release 残留的 Button.pressed
	screen.drag_idx = -1
	screen.drag_cid = ""
	screen.drag_standby = false
	if back_to_source:
		screen._cancel_placement()
		screen.hint("已拖回手牌，取消出牌")
		return
	if t.is_empty():
		screen._cancel_placement()
		if was_standby and screen.sim.is_spell(dc):
			screen.hint("待命法术只能拖到战场外侧的待命区")
		else:
			screen.hint("拖曳取消：请落到金色高亮的位置（己方基地 / 可用的战场 / 待命区）")
		return
	if String(t.get("kind", "")) == "ambush_strip":
		if not was_standby:
			screen._cancel_placement()
			if bool(screen.sim.eff_of(dc).get("ambush", false)):
				screen.hint("无法待命：「%s」需要支付 [A]，或你目前没有可控制的战场" % screen.sim.card_name(dc))
			else:
				screen.hint("「%s」没有 [待命]，不能放进待命区" % screen.sim.card_name(dc))
			return
		screen._try_place_ambush_at(int(t.get("bf", -1)), di, dc)
		return
	if was_standby and screen.sim.is_spell(dc):
		screen._cancel_placement()
		screen.hint("待命法术只能拖到战场外侧的待命区")
		return
	screen._on_cell(int(t["c"]), int(t["r"]))




static func _ensure_long_press_timer(screen: Variant) -> void:
	if screen.long_press_timer != null:
		return
	screen.long_press_timer = Timer.new()
	screen.long_press_timer.one_shot = true
	screen.long_press_timer.wait_time = screen.LONG_PRESS_SEC_TOUCH if screen.DisplayFit.is_mobile() \
		else screen.LONG_PRESS_SEC
	screen.long_press_timer.timeout.connect(screen._on_long_press_timeout)
	screen.add_child(screen.long_press_timer)




static func _drag_threshold(screen: Variant) -> float:
	return screen.DRAG_THRESHOLD_TOUCH if screen.DisplayFit.is_mobile() else screen.DRAG_THRESHOLD


## 按下时启动长按计时；移动超过拖拽阈值 / 松手时取消。


static func _start_long_press(screen: Variant, ctx: Dictionary) -> void:
	screen._ensure_long_press_timer()
	screen.long_press_ctx = ctx
	screen.long_press_fired = false
	screen.long_press_timer.start()




static func _cancel_long_press(screen: Variant) -> void:
	if screen.long_press_timer != null:
		screen.long_press_timer.stop()
	screen.long_press_ctx = {}
	screen.long_press_fired = false




static func _on_long_press_timeout(screen: Variant) -> void:
	if screen.long_press_ctx.is_empty():
		return
	screen.long_press_fired = true
	var kind: Variant = String(screen.long_press_ctx.get("kind", ""))
	if kind == "hand":
		# 长按已弹出预览，松手时不要再触发 Button.pressed 的出牌。
		screen.drag_pending = {}
		screen.drag_just_finished = true
		screen._show_card_preview(String(screen.long_press_ctx.get("cid", "")))
	elif kind == "ambush":
		screen._show_standby_preview(int(screen.long_press_ctx.get("side", 0)),
			int(screen.long_press_ctx.get("idx", 0)))
	elif kind == "card":
		# 单位 / 装备卡面长按：打开大图，松手不再触发该卡的点击动作。
		screen.drag_just_finished = true
		screen._show_card_preview(String(screen.long_press_ctx.get("cid", "")))


