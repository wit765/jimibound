extends SceneTree
## UI 结构自检：godot --headless --path . --script res://tests/ui_smoke.gd
## 不截图，直接检查实例化后的节点树、卡面纹理、布局坐标与开局调度浮层。

const SCENE := "res://scenes/Battle.tscn"
const BATTLE := preload("res://scripts/BattleScreen.gd")


func collect(n: Node, cls: String, out: Array) -> void:
	if n.is_class(cls):
		out.append(n)
	for ch in n.get_children():
		collect(ch, cls, out)


func _init() -> void:
	var packed: PackedScene = load(SCENE)
	if packed == null:
		print("FAIL 场景无法加载")
		quit(1)
		return
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame

	var fails: Array = []
	var buttons: Array = []
	var labels: Array = []
	var panels: Array = []
	var grids: Array = []
	var texrects: Array = []
	collect(inst, "Button", buttons)
	collect(inst, "Label", labels)
	collect(inst, "PanelContainer", panels)
	collect(inst, "GridContainer", grids)
	collect(inst, "TextureRect", texrects)

	# 基地去格子化后：棋盘格只剩战场行 7 个（基地是整块区域按钮，不在按钮计数内）
	var cw: float = BATTLE.CELL_W
	var bh: float = BATTLE.BF_H
	var board_cells := 0
	var zero_size := 0
	var h_bf := 0
	for b in buttons:
		var btn: Button = b
		# 棋盘格按钮直接挂在根节点下；浮层里的同宽按钮不算棋盘格
		if btn.get_parent() == inst and absf(btn.size.x - cw) < 0.5:
			board_cells += 1
			if btn.position.x < 0 or btn.position.y < 0:
				zero_size += 1
			if absf(btn.size.y - bh) < 0.5:
				h_bf += 1
	if board_cells != 7:
		fails.append("棋盘格子数=%d (期望7)" % board_cells)
	if zero_size > 0:
		fails.append("格子坐标异常=%d" % zero_size)
	if h_bf != 7:
		fails.append("战场行高度异常 %d/7" % h_bf)

	# 手牌卡（100x136）：主手牌区 4 张 + 调度浮层 4 张
	var hcw: float = BATTLE.HAND_CARD_W
	var hch: float = BATTLE.HAND_CARD_H
	var hand_cards := 0
	var hand_with_icon := 0
	for b in buttons:
		var btn: Button = b
		if absf(btn.custom_minimum_size.x - hcw) < 0.5 \
			and absf(btn.custom_minimum_size.y - hch) < 0.5:
			hand_cards += 1
			if btn.icon != null:
				hand_with_icon += 1
	if hand_cards < 4:
		fails.append("手牌卡按钮数=%d" % hand_cards)
	if hand_with_icon < 4:
		fails.append("手牌卡面纹理加载数=%d" % hand_with_icon)

	# 格子不再有常驻文字标注（战力 label 只在有单位时可见）
	var visible_stat := 0
	for b in buttons:
		var btn: Button = b
		if btn.get_parent() == inst and absf(btn.size.x - cw) < 0.5 and btn.has_meta("stat"):
			var st: Label = btn.get_meta("stat")
			if st.visible:
				visible_stat += 1
	if visible_stat > 0:
		fails.append("空格仍有常驻文字=%d" % visible_stat)

	# 积分轨已改为 _draw 逐帧绘制（阶梯式 9 节点），不再有 root Control，
	# 因此断言改成校验几何口径：0 分在底 / 8 分在顶且居中 / 奇偶分左右交错 / 首末节点不出轨。
	var k: Dictionary = (inst.get_script() as GDScript).get_script_constant_map()
	var rx: float = float(k["RAIL_LEFT_X"])
	var rw: float = float(k["RAIL_W"])
	var ry: float = float(k["RAIL_Y"])
	var rh: float = float(k["RAIL_H"])
	var rr: float = float(k["RAIL_R"])
	var score_me: Label = inst.get("score_big")
	var score_foe_lb: Label = inst.get("score_foe")
	var y_bot: float = inst._rail_pt(rx, 0).y
	var y_top: float = inst._rail_pt(rx, 8).y
	var x_even: float = inst._rail_pt(rx, 2).x
	var x_odd: float = inst._rail_pt(rx, 3).x
	if y_bot <= y_top:
		fails.append("积分轨方向错误（0 分应在底：底 %.1f / 顶 %.1f）" % [y_bot, y_top])
	if absf(x_odd - x_even) < rr:
		fails.append("积分轨未左右交错（偶 %.1f / 奇 %.1f）" % [x_even, x_odd])
	if absf(inst._rail_pt(rx, 8).x - (rx + rw * 0.5)) > 0.5:
		fails.append("8 分节点未居中于轨道")
	if y_top - rr < ry or y_bot + rr > ry + rh:
		fails.append("积分轨节点越界（顶 %.1f / 底 %.1f）" % [y_top, y_bot])
	# 2026-11-25：积分轨旁不再显示「你的积分 / 对手积分」文字，只留经验计数器。
	var cap_me := 0
	var cap_foe := 0
	var xp_labels := 0
	for lb2 in labels:
		var l2: Label = lb2
		if l2.text == "你的积分":
			cap_me += 1
		elif l2.text == "对手积分":
			cap_foe += 1
		if String(l2.text).begins_with("经验"):
			xp_labels += 1
	if cap_me > 0 or cap_foe > 0:
		fails.append("积分轨标题应移除（你的积分 %d / 对手积分 %d）" % [cap_me, cap_foe])
	if xp_labels < 2:
		fails.append("双方经验计数器缺失（经验标签 %d）" % xp_labels)
	if score_me == null or score_foe_lb == null:
		fails.append("顶栏大比分标签缺失（score_big / score_foe）")
	# 符文托盘：一排堆叠的 Control，子节点 = 场上实际符文数（不画空槽占位）
	var rune_tray: Control = inst.get("rune_field_box")
	var field_n: int = (inst.sim.ps[0]["rune_field"] as Array).size()
	if rune_tray == null or rune_tray.get_child_count() != field_n:
		fails.append("符文托盘缺失或子节点数与场上符文数不符（托盘 %s / 场上 %d）" % [
			str(rune_tray.get_child_count()) if rune_tray != null else "null", field_n])

	# 传奇小卡：尺寸 <= 70x95，且纹理非空
	var legend_ok := false
	for t in texrects:
		var tr: TextureRect = t
		if tr.texture != null and tr.custom_minimum_size.x <= 70.0:
			legend_ok = true
	if not legend_ok:
		fails.append("左下小传奇卡纹理为空或尺寸过大")

	# 浮层：调度默认显示、规则浮层默认隐藏
	var mull_visible := false
	var info_hidden := false
	for p in panels:
		var pc: PanelContainer = p
		if pc.visible and pc.size.x > 600.0:
			mull_visible = true
		if not pc.visible and pc.size.x > 600.0:
			info_hidden = true
	if not mull_visible:
		fails.append("开局调度浮层未显示")
	if not info_hidden:
		fails.append("规则浮层未隐藏")

	# 顶栏状态
	var status_ok := false
	for l in labels:
		var lb: Label = l
		if lb.text.begins_with("第 1 回合"):
			status_ok = true
	if not status_ok:
		fails.append("顶栏回合状态未渲染")

	# 官方开局口径
	var hand_n: int = (inst.sim.ps[0]["hand"] as Array).size()
	var deck_n: int = (inst.sim.deck_template as Array).size()
	var phase: String = inst.sim.phase
	if hand_n != 4:
		fails.append("起手=%d (官方4)" % hand_n)
	if deck_n != 39:
		fails.append("主牌堆=%d (期望39)" % deck_n)
	if phase != "MULLIGAN":
		fails.append("开局阶段=%s (期望MULLIGAN)" % phase)

	# 领域身份 / 分色资源 / 卡面色标
	# 注：左栏身份盒已按维护者要求整体撤掉（2026-11-15），身份信息改由顶栏传奇/符文栏承载，
	# 因此不再断言「领域身份」小标题存在。
	# 2026-11-24：分色符文读数从战报栏移出（不入树），改由符文槽直接承载；
	# 节点 rune_label 仍被 _render_hud 写入摘要，直接取节点断言数据仍在。
	var rune_lb: Label = inst.get("rune_label")
	var rune_ok := rune_lb != null and rune_lb.text.begins_with("符文 ") \
		and rune_lb.text.find("炽烈") >= 0 and rune_lb.text.find("混沌") >= 0
	if not rune_ok:
		fails.append("分色符文资源数据缺失")
	# 卡面不再画领域色标（维护者 2026-11-21 取消，领域只留在 tooltip 与卡图名条）。
	var badges := 0
	for b in buttons:
		var btn: Button = b
		if absf(btn.custom_minimum_size.x - hcw) > 0.5:
			continue
		for ch in btn.get_children():
			if ch is Label:
				var t := String((ch as Label).text)
				if t.begins_with("◆"):
					badges += 1
	var rd_n: int = (inst.sim.ps[0]["rune_deck"] as Array).size()
	if rd_n != 12:
		fails.append("开局符文牌堆=%d (期望12)" % rd_n)
	if (inst.sim.domain_identity as Array).size() != 2:
		fails.append("领域身份不是两色")

	print("UI cells=%d hand_btns=%d(with_icon=%d) empty_cell_text=%d panels=%d grids=%d texrects=%d" % [
		board_cells, hand_cards, hand_with_icon, visible_stat, panels.size(), grids.size(), texrects.size()])
	print("RULES start_hand=%d deck=%d phase=%s viewport=%s" % [
		hand_n, deck_n, phase, str(Vector2(
			ProjectSettings.get_setting("display/window/size/viewport_width"),
			ProjectSettings.get_setting("display/window/size/viewport_height")))])
	print("DOMAIN ident=%s power_badges=%d rune_deck=%d split=%s" % [
		str(inst.sim.domain_identity), badges, rd_n,
		str(inst.sim.meta.get("rune_split", {}))])
	var code := 0
	if fails.is_empty():
		print("RESULT PASS")
	else:
		for f in fails:
			print("FAIL " + str(f))
		print("RESULT FAIL")
		code = 1
	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(code)
