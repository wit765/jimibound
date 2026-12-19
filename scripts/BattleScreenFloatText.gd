extends RefCounted
## BattleScreenFloatText（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _current_might_map(screen: Variant) -> Dictionary:
	var cur: Dictionary = {}
	if screen.sim == null:
		return cur
	for u in screen.sim.units:
		var uu: Dictionary = u as Dictionary
		var uid = int(uu.get("uid", -1))
		if uid >= 0:
			cur[uid] = {"might": int(screen.sim.eff_might_display(uu)),
				"damage": int(uu.get("damage", 0))}
	return cur


## 重绘后调用：对比战力波动，在每张变化单位卡上飘 +N/-N。


static func _sync_might_change_fx(screen: Variant) -> void:
	var cur: Variant = screen._current_might_map()
	# 换对局 / 重开 / 悔步重建 sim：uid 会复用，旧基线失效，本次只建基线不飘字。
	if screen._might_sim_ref != screen.sim:
		screen._might_sim_ref = screen.sim
		screen._might_prev = cur
		return
	var events: Variant = screen.might_events(screen._might_prev, cur)
	screen._might_prev = cur
	if events.is_empty():
		return
	# 无头/测试环境不建 UI 特效（与 AudioDirector 的纪律一致）。
	if OS.has_feature("headless") or DisplayServer.get_name() == "headless":
		return
	for uid in events:
		var ev: Dictionary = events[uid]
		screen._spawn_might_float(int(uid), int(ev["delta"]), String(ev["kind"]))


## 变化浮字：加战绿 / 减战紫 / 法术伤害红，0.1s 内靠色相即可分辨。
## 字号 40 + 30×log10(|N|)，120px 封顶；正数 +N、负数 -N（中正粗体，无旋转无发光）。
## 0.2s 弹簧（放大→回弹→回正），随后上飘 + 重力回落 + 随机水平漂移；同 uid 多字交替左右散开。


static func _spawn_might_float(screen: Variant, uid: int, delta: int, kind: String = "") -> void:
	var c: Variant = screen._find_unit_node(uid)
	if c == null:
		return
	# 设置「战斗特效」关闭：不飘 +N/-N（战力角标仍按设置显示，信息不丢）。
	if not screen.AppState.fx_battle_on():
		return
	if screen._might_fx_layer == null or not is_instance_valid(screen._might_fx_layer):
		screen._might_fx_layer = Control.new()
		screen._might_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		screen._might_fx_layer.z_index = 42
		screen.add_child(screen._might_fx_layer)
	# kind 缺省时按符号推断（兼容旧调用与测试）
	var k: String = kind
	if k.is_empty():
		k = "gain" if delta > 0 else "loss"
	# 字号：对数放大 + 120px 封顶，见 might_font_size()
	var amount: int = absi(delta)
	var fsize: int = screen.might_font_size(delta)
	var col: Color
	match k:
		"gain":
			col = Color(0.30, 1.0, 0.48)
		"spell":
			# 法术伤害用红（危险/受创语义），减战用紫，二者色相远离绿色加战。
			col = Color(1.0, 0.34, 0.29)
		_:
			col = Color(0.72, 0.46, 1.0)
	var txt: String = "+%d" % amount if k == "gain" else "-%d" % amount

	# 同 uid 存活浮字：交替左右散开；超过 4 个撤最老的，避免连锁结算刷屏。
	var alive: int = 0
	var oldest: Node = null
	for ch in screen._might_fx_layer.get_children():
		if ch.has_meta("might_uid") and int(ch.get_meta("might_uid")) == uid:
			alive += 1
			if oldest == null:
				oldest = ch
	if alive >= 4 and oldest != null:
		oldest.queue_free()
		alive -= 1
	var side: float = 1.0 if alive % 2 == 0 else -1.0
	var spread_x: float = side * (10.0 + float(alive) * 12.0) + randf_range(-8.0, 8.0)

	var lbl = Label.new()
	lbl.set_meta("might_uid", uid)
	lbl.set_meta("might_kind", k)
	lbl.text = txt
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 艺术字纪律：粗体水平、深色描边 + 柔和投影；不倾斜、不旋转、不发光。
	lbl.add_theme_font_size_override("font_size", fsize)
	if screen._font_bold != null:
		lbl.add_theme_font_override("font", screen._font_bold)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_constant_override("outline_size", 6)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.96))
	lbl.add_theme_constant_override("shadow_offset_x", 2)
	lbl.add_theme_constant_override("shadow_offset_y", 3)
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.45))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sz = Vector2(float(fsize) * 2.2 + 20.0, float(fsize) * 1.5 + 10.0)
	lbl.size = sz
	var center: Variant = screen._card_visual_center(c)
	var start = center + Vector2(-sz.x * 0.5 + spread_x, -sz.y * 0.5 - 22.0)
	lbl.position = start
	lbl.pivot_offset = sz * 0.5
	lbl.scale = Vector2(0.55, 0.55)
	lbl.modulate.a = 0.0
	screen._might_fx_layer.add_child(lbl)

	# 弹簧：0.20s 内 0.55 → 峰值(1.5~1.8) → 0.94 → 1.0（三段严格串行）。
	var peak: float = randf_range(1.5, 1.8)
	var tw_scale = screen.create_tween()
	tw_scale.tween_property(lbl, "scale", Vector2(peak, peak), 0.07) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw_scale.tween_property(lbl, "scale", Vector2(0.94, 0.94), 0.06) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw_scale.tween_property(lbl, "scale", Vector2.ONE, 0.07) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	# 运动：0.20s 上冲 54px → 0.34s 重力回落 36px；水平随机漂移散开；末段淡出。
	var tw_motion = screen.create_tween()
	tw_motion.set_parallel(true)
	tw_motion.tween_property(lbl, "modulate:a", 1.0, 0.06)
	tw_motion.tween_property(lbl, "position:y", start.y - 54.0, 0.20) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw_motion.tween_property(lbl, "position:y", start.y - 18.0, 0.34) \
		.set_delay(0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw_motion.tween_property(lbl, "position:x", start.x + randf_range(-34.0, 34.0), 0.54) \
		.set_trans(Tween.TRANS_LINEAR)
	tw_motion.tween_property(lbl, "modulate:a", 0.0, 0.22).set_delay(0.52)
	tw_motion.chain().tween_callback(lbl.queue_free)




static func _show_fx(screen: Variant, ev: Dictionary) -> void:
	# 结算弹窗必须压在一切浮层之上，否则「确认·继续」会被下面的链窗/遮罩吃掉点击。
	if screen.fx_panel != null:
		screen.fx_panel.z_index = 200
		screen.fx_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	for ch in screen.fx_box.get_children():
		screen.fx_box.remove_child(ch)
		ch.queue_free()
	# 常规呈现卡间距；手牌展示会按张数临时压成负间距叠放。
	screen.fx_box.add_theme_constant_override("separation", 10)
	screen.fx_open = true
	if screen.ai_timer != null:
		screen.ai_timer.stop()
	var kind = String(ev.get("kind", ""))
	var bf = int(ev.get("bf", -1))
	var lines: Array = []
	if kind == "foe_reveal":
		# 对手打出卡牌的展示环节：摊牌 + 留出反应决策的时间（确认后 AI 才继续）
		screen.fx_title.text = "对手打出 · %s" % String(ev.get("name", "?"))
		var fcost = String(ev.get("cost", ""))
		lines.append("%s 打出这张牌%s。" % [
			screen.sim.side_name(int(ev.get("side", 1))),
			"（费用 %s）" % fcost if fcost != "" else ""])
		var cinfo: Dictionary = screen.sim.cards.get(String(ev.get("cid", "")), {}) as Dictionary
		# 卡池数据用 desc（完整卡表补全也用 desc）；description 是旧字段。
		var dsc = String(cinfo.get("desc", cinfo.get("description", ""))).strip_edges()
		if dsc != "":
			# 卡面文本里的 [部署]/[反应]/[S] 不是 BBCode，转义后方括号才能原样显示。
			lines.append(dsc.replace("[", "[lb]"))
		lines.append("需要 [反应] / 反制时，结算链窗会先给出时点；点「确认」继续对局。")
		if dsc == "":
			lines.append("（该牌卡池数据没有文本描述，请以卡面为准。）")
		screen._fx_add_card(String(ev.get("cid", "")), 0, false, "对手打出")
	elif kind == "hand_reveal":
		# 迅捷蟹 [绝念]：让对手展示手牌。把展示的手牌正面摊开，
		# 谁看谁都要经过一次「确认」——展示过程本身就是双方可见的信息。
		var rcards: Array = ev.get("cards", []) as Array
		var rv_viewer = int(ev.get("viewer", 0))
		var rv_side = int(ev.get("side", 1))
		var rv_src = String(ev.get("src", "迅捷蟹"))
		var rv_tag = "对方手牌"
		if rv_viewer != 0:
			# AI 控制迅捷蟹、让「你」展示手牌：玩家也要确认这件事发生过。
			screen.fx_title.text = "手牌展示 · %s 查看了你的手牌" % screen.sim.side_name(1 - rv_side)
			lines.append("%s 的「%s」[绝念]：你展示了手牌。" % [
				screen.sim.side_name(1 - rv_side), rv_src])
			lines.append("你展示了 [b]%d[/b] 张手牌（按展示时的快照）；%s 本回合还可以查看你正面朝下的卡牌。" % [
				rcards.size(), screen.sim.side_name(1 - rv_side)])
			rv_tag = "你展示的手牌"
		else:
			screen.fx_title.text = "对手展示手牌"
			lines.append("「%s」[绝念]：选择一名对手，让其展示手牌。" % rv_src)
			lines.append("对方手牌 [b]%d[/b] 张（按展示时的快照）。本回合内，你还可以查看其正面朝下的卡牌。" % rcards.size())
		var rnames: Array = []
		for rcid in rcards:
			rnames.append(screen.sim.card_name(String(rcid)))
		if not rnames.is_empty():
			lines.append("　" + "、".join(rnames))
		# 780 宽面板塞 168 宽的卡：张数多时用负间距叠放，保证每张都能辨认。
		if rcards.size() > 1:
			var sep_f = minf(14.0, (720.0 - 168.0 * float(rcards.size()))
				/ float(rcards.size() - 1))
			screen.fx_box.add_theme_constant_override("separation", int(floorf(sep_f)))
		for rcid in rcards:
			screen._fx_add_card(String(rcid), 0, false, rv_tag)
	elif kind == "reveal_card":
		# 拉文布鲁姆学院等「展示牌库顶」：双方都该看到翻出的那张牌。
		var rv_side = int(ev.get("side", 1))
		var rv_cid = String(ev.get("cid", ""))
		screen.fx_title.text = "%s · 展示" % String(ev.get("src", "亮牌"))
		lines.append("%s 展示了主牌堆顶：「%s」。" % [
			screen.sim.side_name(rv_side), screen.sim.card_name(rv_cid)])
		lines.append("法术牌 → 加入其手牌；非法术牌 → 放回其主牌堆底。")
		screen._fx_add_card(rv_cid, 0, false, "展示")
	elif kind == "counter_negate":
		# 反制结算反馈：点明「缄默术/蔑视」确实生效，而不是看起来没实装。
		var cn_side = int(ev.get("side", 0))
		var cn_caster = int(ev.get("caster", 1))
		var cn_ccid = String(ev.get("ccid", ""))
		var cn_orig = String(ev.get("orig_cid", ""))
		screen.fx_title.text = "反制 · %s" % screen.sim.card_name(cn_ccid)
		lines.append("%s 以 [反应]「%s」无效化 %s 的法术「%s」。" % [
			screen.sim.side_name(cn_side), screen.sim.card_name(cn_ccid),
			screen.sim.side_name(cn_caster), screen.sim.card_name(cn_orig)])
		lines.append("被无效化的法术不会结算效果（具体去向以战报为准）。")
		screen._fx_add_card(cn_ccid, 0, false, "反制")
		screen._fx_add_card(cn_orig, 0, false, "被无效化")
	elif kind == "foe_target":
		# 对手指向：AI 的法术 / 技能 / [待命] 翻牌选了谁，必须让玩家一眼看到
		# （维护者 2026-12-07：对面「走开」待命指了谁，弹窗要显示）。
		var ft_src = String(ev.get("name", "对手"))
		var ft_tname = String(ev.get("tname", "单位"))
		var ft_tside = int(ev.get("tside", 1))
		var ft_bf = int(ev.get("bf", -1))
		var ft_op = String(ev.get("op", ""))
		var ft_verb: String = String({
			"stun_s": "眩晕", "debuff_s": "本回合降低战力",
			"spell_damage": "造成伤害", "spell_damage_multi": "造成伤害",
			"rad_damage": "造成伤害", "rad_damage_multi": "造成伤害",
			"damage_marked": "造成伤害", "destroy_unit": "摧毁",
			"bounce": "返回手牌", "move_base": "移回基地",
			"move_unit": "移动", "mutual_damage": "互相造成伤害",
			"steal": "夺取控制权", "banish_unit": "放逐",
			"banish_replay": "放逐后打回", "buff_s": "获得战力",
			"assault_s": "获得 [强攻]", "buff_s_stun_here": "增益并眩晕",
			"ready_unit": "唤醒", "prevent_next_d": "抵挡伤害",
		}.get(ft_op, "指向"))
		var ft_loc: String = String(screen.sim.bf_label(ft_bf)) if ft_bf >= 0 else "基地"
		screen.fx_title.text = "对手指向 · %s" % ft_src
		lines.append("%s 的「%s」%s %s「%s」（%d 战力）。" % [
			screen.sim.side_name(int(ev.get("side", 1))), ft_src, ft_verb,
			"你的" if ft_tside == screen._view_side() else "对手的",
			ft_tname, int(ev.get("tmight", 0))])
		lines.append("目标位置：%s。" % ft_loc)
		lines.append("点「确认」继续对局。")
		# 事件已带解析好的图 id（镜像用 copied_from / 指示物按卡名）；旧回放无该键时兜底。
		var ft_cid = String(ev.get("tart_cid", ev.get("tcid", "")))
		if ft_cid == "":
			ft_cid = String(screen.TOKEN_UNIT_ART.get(ft_tname, ""))
		if ft_cid != "":
			screen._fx_add_card(ft_cid, int(ev.get("tmight", 0)), false, "目标")
	elif kind == "combat_kill":
		var kills: Array = ev.get("kills", []) as Array
		var mine = 0
		for k in kills:
			if int((k as Dictionary).get("side", 0)) == 0:
				mine += 1
		var foe = kills.size() - mine
		screen.fx_title.text = "战斗结算 · %s" % String(ev.get("land", "战场"))
		lines.append("攻方 %s [b]%d[/b] 战力　vs　守方 %s [b]%d[/b] 战力" % [
			screen.sim.side_name(int(ev.get("atk", 0))), int(ev.get("ap", 0)),
			screen.sim.side_name(int(ev.get("def", 1))), int(ev.get("dp", 0))])
		lines.append("两侧伤害同时分配：[壁垒] 先承伤 → 高战力先承伤；承伤 ≥ 战力即被摧毁。")
		lines.append("本场被摧毁：[color=#ff6b62]你方 %d 名 · 对方 %d 名[/color]" % [mine, foe])
		for k in kills:
			var kd: Dictionary = k
			# 指示物 / 镜像复制体 cid 为空：用事件里解析好的 art_cid；
			# 旧事件没有该键时再按卡名映射官方 token 卡图，避免结算窗出现黑卡。
			var kc = String(kd.get("art_cid", kd.get("cid", "")))
			if kc == "":
				kc = String(screen.TOKEN_UNIT_ART.get(String(kd.get("name", "")), ""))
			screen._fx_add_card(kc, int(kd.get("might", 0)),
				true, "战力 %d" % int(kd.get("might", 0)))
	elif kind == "bomb_kill":
		screen.fx_title.text = "炸弹引爆 · %s" % String(ev.get("land", "战场"))
		var tgt_might = int(ev.get("might", 0))
		var tgt_dmg = int(ev.get("damage", 0))
		lines.append("「炸弹」被摧毁 → 对此处一名敌方单位造成 [b]2[/b] 点伤害。")
		lines.append("目标「%s」战力 %d · 累计承伤 %d → [color=#ff6b62]%d ≥ %d，已摧毁[/color]" % [
			String(ev.get("name", "?")), tgt_might, tgt_dmg, tgt_dmg, tgt_might])
		var chain = int(ev.get("chain", 0))
		if chain > 0:
			lines.append("同一战场还有 [b]%d[/b] 颗炸弹随之连锁引爆。" % chain)
		var bk_cid = String(ev.get("art_cid", ev.get("cid", "")))
		if bk_cid == "":
			bk_cid = String(screen.TOKEN_UNIT_ART.get(String(ev.get("name", "")), ""))
		screen._fx_add_card(bk_cid, tgt_might, true, "被炸毁")
	elif kind == "trash_replay":
		screen.fx_title.text = "废牌堆重播 · %s" % String(ev.get("name", "?"))
		var trc = String(ev.get("cost", ""))
		lines.append("%s从自己的废牌堆中再次打出这张牌%s。" % [
			screen.sim.side_name(int(ev.get("side", 0))),
			"（费用 %s）" % trc if trc != "" else ""])
		lines.append("官方口径：法术结算后进入废牌堆，此后可以支付费用把它再次打出——这是一次[b]完整的新施放[/b]。")
		lines.append("单位牌则从废牌堆重新进场，费用照付。")
		screen._fx_add_card(String(ev.get("cid", "")), 0, false, "从废牌堆打出")
	elif kind == "repeat_exec":
		screen.fx_title.text = "重复执行 · %s" % String(ev.get("name", "?"))
		var rec = String(ev.get("cost", ""))
		lines.append("支付额外费用%s后，本法术的指令额外执行一次。" % [
			"（%s）" % rec if rec != "" else ""])
		lines.append("官方 Core Rules 820.3.a：无论执行几次，整张牌[b]只算施放一次[/b]，不会重复触发「施放法术时」。")
		lines.append("本次造成的伤害：[b]%d[/b] 点（按「此法术本回合已造成伤害次数」逐次递增）。" % int(ev.get("damage", 0)))
		screen._fx_add_card(String(ev.get("cid", "")), 0, false, "重复执行")
	else:
		screen.fx_title.text = "回响 · %s" % String(ev.get("name", "?"))
		var cost = String(ev.get("cost", ""))
		lines.append("支付额外费用%s后，本法术效果[b]额外结算一次[/b]。" % [
			"（%s）" % cost if cost != "" else ""])
		lines.append("这是第二次结算，不是把整张牌再打一遍：基础费用不会重复支付。")
		lines.append("观战时看到同一段效果播两次，是 [回响] 正常触发，不是 bug。")
		screen._fx_add_card(String(ev.get("cid", "")), 0, false, "回响 ×2")
	screen.fx_body.text = "\n".join(lines)
	# 内容可能把面板撑高（长卡面文本 / 多张展示卡）→ 可见前按实际高度重新居中，
	# 否则底部会压到操作区，视觉重心也偏下。
	screen.fx_panel.reset_size()
	screen.fx_panel.position.y = (screen.DESIGN_H - screen.fx_panel.size.y) * 0.5
	screen.fx_panel.visible = true
	# AI 回合的「对手打出」信息窗：若一直没人确认，超时自动继续。
	if screen.fx_auto_timer != null:
		screen.fx_auto_timer.stop()
		# 展示/反制类事件必须由玩家点「确认」推进：展示过程不能 10 秒后自己消失，
		# 否则玩家还没看清手牌/翻出的牌，AI 就已经继续行动了。
		var must_confirm = kind in ["hand_reveal", "reveal_card", "counter_negate"]
		# AI 回合里其他信息窗（对手打出 / 战斗击杀 / 炸弹击杀 / 回响）都不能
		# 把对局永久卡住：10 秒无人确认自动继续。
		if not must_confirm and screen.sim != null and screen.sim.mode == "AI" and screen.sim._ai_side_of(screen.sim.side) \
				and screen.sim.pending_counter.is_empty() \
				and screen.sim.pending_target.is_empty():
			screen.fx_auto_timer.start(10.0)
	screen._fx_glow_at(bf)
	screen._sync_scrim()
	screen.queue_redraw()


## 呈现卡图：边框按「是否被摧毁」区分，摧毁件打斜盖章，避免与常规卡面混淆。


static func _fx_add_card(screen: Variant, cid: String, might: int, killed: bool, tag: String) -> void:
	if screen.fx_box == null:
		return
	# 维护者 2026-11-21：结算窗卡图从 128×176 放大到 168×230（同 0.73 比例），
	# 让被摧毁/打出的单位在弹窗里是主角而非小图标。
	var w = 168.0
	var h = 230.0
	var holder = Control.new()
	holder.custom_minimum_size = Vector2(w, h)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card = Panel.new()
	card.position = Vector2.ZERO
	card.size = Vector2(w, h)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var edge: Variant = screen.C_P1 if killed else screen.C_GOLD
	card.add_theme_stylebox_override("panel", screen._sb(Color(0.03, 0.05, 0.09, 0.96), edge, 2, 5))
	holder.add_child(card)
	var pic = TextureRect.new()
	pic.position = Vector2(3, 3)
	pic.size = Vector2(w - 6, h - 6)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = screen._tex(cid)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(pic)
	if killed:
		var st = Label.new()
		st.text = "已摧毁"
		st.position = Vector2(3, h * 0.5 - 16)
		st.size = Vector2(w - 6, 32)
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		st.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		st.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(18))
		st.add_theme_color_override("font_color", Color(1.0, 0.42, 0.38))
		st.add_theme_stylebox_override("normal",
			screen._sb(Color(0.10, 0.02, 0.02, 0.86), Color(1.0, 0.35, 0.30, 0.9), 1, 3))
		st.rotation = -PI / 9.0
		st.pivot_offset = Vector2((w - 6) * 0.5, 13)
		st.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(st)
	if tag != "":
		var lb = Label.new()
		lb.text = tag
		lb.position = Vector2(0, h + 4)
		lb.size = Vector2(w, 22)
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(14))
		lb.add_theme_color_override("font_color", screen.C_MUTED)
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(lb)
	# 卡图缺失时给个明确占位，别让玩家对着一块黑
	if pic.texture == null:
		var miss = Label.new()
		miss.text = cid if cid != "" else "?"
		miss.position = Vector2(3, h * 0.5 - 10)
		miss.size = Vector2(w - 6, 20)
		miss.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		miss.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		miss.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(12))
		miss.add_theme_color_override("font_color", screen.C_DIM)
		miss.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(miss)
	screen.fx_box.add_child(holder)


## 战场红框脉冲：点明确「刚才这一下发生在哪」。


static func _fx_glow_at(screen: Variant, bf: int) -> void:
	if screen.fx_glow == null:
		return
	if bf < 0 or bf > 1:
		screen.fx_glow.visible = false
		return
	screen.fx_glow.position = Vector2(screen.BOARD_X + (0.0 if bf == 0 else 4.0) * screen.CELL_W, screen._row_y(screen.BF_ROW))
	screen.fx_glow.size = Vector2(3.0 * screen.CELL_W, screen.BF_H)
	screen.fx_glow.visible = true
	screen.fx_glow.modulate = Color(1, 1, 1, 1)
	if screen.fx_glow_tween != null and screen.fx_glow_tween.is_valid():
		screen.fx_glow_tween.kill()
	# 设置「战斗特效」关闭：红框只做静态提示，不脉冲（提示本身是信息，保留）。
	if not screen.AppState.fx_battle_on():
		screen.fx_glow_tween = null
		return
	screen.fx_glow_tween = screen.create_tween()
	screen.fx_glow_tween.set_loops(5)
	screen.fx_glow_tween.tween_property(screen.fx_glow, "modulate:a", 0.28, 0.26)
	screen.fx_glow_tween.tween_property(screen.fx_glow, "modulate:a", 1.0, 0.26)




static func _hide_fx_glow(screen: Variant) -> void:
	if screen.fx_glow == null:
		return
	if screen.fx_glow_tween != null and screen.fx_glow_tween.is_valid():
		screen.fx_glow_tween.kill()
	screen.fx_glow.visible = false


## 玩家点「确认」：收起本条，队列还有就接着弹，否则把节奏还给 AI。


static func _on_fx_auto_timeout(screen: Variant) -> void:
	if screen.fx_open:
		screen.hint("展示窗自动继续（10 秒未确认）")
		screen._fx_confirm()




static func _fx_confirm(screen: Variant) -> void:
	if screen.fx_auto_timer != null:
		screen.fx_auto_timer.stop()
	screen.fx_open = false
	if screen.fx_panel != null:
		screen.fx_panel.visible = false
	for ch in screen.fx_box.get_children():
		screen.fx_box.remove_child(ch)
		ch.queue_free()
	screen._hide_fx_glow()
	screen._sync_scrim()
	if screen.sim == null:
		return
	if screen.sim.fx_pending() > 0:
		screen._drain_fx()
		return
	if screen.sim.mode == "AI" and not screen._net_client() and screen.sim._ai_side_of(screen.sim.side) and screen.sim.phase == "MAIN" and screen.sim.winner == -1 \
			and not screen.replay_mode:
		screen.gear_quick_pending_ai = false
		screen.ai_timer.start()


## 新局 / 换系列时清掉残留弹窗，避免上一局的击杀卡留在屏幕上。


static func _fx_reset(screen: Variant) -> void:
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
	# 换局后 uid 会从 1 重新分配，飞行标记必须清掉，否则新单位会被误判成「正在飞」而隐形。
	screen._fx_moving_uids.clear()
	screen.pick_is_extra_cost = false
	screen.pick_is_echo_repeat = false
	screen.pick_is_trash_replay = false
	screen.pick_is_repeat_exec = false
	if screen.sim != null:
		screen.sim.fx_clear()
		screen.sim.pending_extra_cost = {}
		screen.sim.extra_cost_decision = {}
		screen.sim.pending_trash_replay = {}
		screen.sim.pending_replay_req = {}
		screen.sim.pending_repeat_exec = {}
		screen.sim.trash_replay_queue = []


## 响应窗（完整结算链 337–340）：
## · 闭环窗（phase="closed"）：链尾法术待结算，拥有优先行动权的玩家可反制 / 出
##   [反应] 法术 / 让过。
## · 法术对决开环窗（phase="duel_open"）：你拥有焦点（313.1），可打出 [迅捷]/[反应]
##   法术续招（点手牌），或让过结束对决。


static func _refresh_counter_panel(screen: Variant) -> void:
	# 旧反制弹窗已由「法术链弹窗」取代（链彻底结算才自动关闭）。
	screen.counter_panel.visible = false
	if screen.sim != null and int(screen.sim.winner) != -1:
		if screen.chain_win != null:
			screen.chain_win.visible = false
		if screen.blade_panel != null:
			screen.blade_panel.visible = false
		if screen.wrist_panel != null:
			screen.wrist_panel.visible = false
		return
	screen._update_chain_window()
	screen._update_blade_dialog()
	screen._update_wrist_dialog()
	screen._update_morde_dialog()


static func _counter_cast(screen: Variant, hi: int) -> void:
	if screen.sim == null or screen.sim.pending_counter.is_empty():
		return
	if screen._net_intent("cast_counter", [hi]):
		screen.counter_panel.visible = false
		screen.render()
		return
	var ok: bool = screen.sim.cast_counter(hi)
	screen._after_counter(ok, "响应已加入结算链")




static func _counter_decline(screen: Variant) -> void:
	if screen.sim == null or screen.sim.pending_counter.is_empty():
		return
	var actor: Variant = int(screen.sim.pending_counter.get("actor", 0))
	if screen._net_intent("decline_counter", [actor]):
		screen.counter_panel.visible = false
		screen.render()
		return
	var ok: bool = screen.sim.decline_counter(actor)
	screen._after_counter(ok, "已让过优先行动权")




static func _after_counter(screen: Variant, ok: bool, msg: String) -> void:
	screen.counter_panel.visible = false
	screen.render()
	if not ok:
		screen.hint("反制未能执行（状态已变化）")
		return
	screen.hint(msg + "。")
	if screen.sim.phase == "MAIN" and screen.sim.mode == "AI" and not screen._net_client() and screen.sim._ai_side_of(screen.sim.side) and screen.sim.winner == -1:
		screen.ai_timer.start()


## 链窗响应行里的「翻开 [待命] 牌」：直接翻开第一张（落点由放置时的战场决定，
## 见 _ambush_flip_impl 的 face_loc 覆写），翻开即用掉本步优先行动权（338.1.a）。


static func _chain_ambush_flip(screen: Variant) -> void:
	if screen.replay_mode or screen.sim == null:
		return
	var vs: int = screen._view_side()
	if not screen.sim.has_flippable_ambush(vs, true):
		screen.hint("当前没有可翻开的待命卡（本回合刚放置的需下回合；或被诺克萨斯破坏者压制）")
		return
	var pick_idx = -1
	for i in range((screen.sim.ambush[vs] as Array).size()):
		if screen.sim.ambush_index_flippable(vs, i, true):
			pick_idx = i
			break
	if pick_idx < 0:
		screen.hint("当前没有可翻开的待命卡（本回合刚放置的需下回合；或被诺克萨斯破坏者压制）")
		return
	if screen._net_intent("ambush_flip", [vs, pick_idx, 0]):
		screen.ambush_pick = {}
		screen.render()
		return
	if screen.sim.ambush_flip(vs, pick_idx, 0):
		screen.ambush_pick = {}
		if String(screen.sim.pending_target.get("kind", "")) == "ambush_pull":
			screen.hint("伊芙琳：选择要拉到「%s」的敌方单位（或点「不移动敌方单位」）" % [
				screen.sim.bf_label(int(screen.sim.pending_target.get("to_bf", -1)))])
		else:
			screen.hint("已翻开 [待命] 牌（支付 [0]，按 [反应] 打出）")
		screen.render()
	else:
		screen.hint("无法翻开：刚在本回合放置的 [待命] 牌不能立刻打出")


## ---------- 备牌调整（对局开始前，官方 103–118 准备流程的备牌互换） ----------
## 主牌 39 张与备牌（≤10）自由互换；互换过程中允许任意中间态
## （先「主→备」再「备→主」也行，哪怕备牌先到 11 张），
## 只有「锁定」时要求主牌 39、备牌 ≤10；不满足就禁用锁定。
## 备牌调整发生在**发牌之前**（sim.defer_deal）：锁定后才抽起手，
## 所以互换真的会改变起手，而不是只改后面的抽牌堆。
