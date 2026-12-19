extends RefCounted
## BattleScreenManualPay（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _manual_pay_gate(screen: Variant, kind: String, hi: int, args: Dictionary) -> bool:
	# 自动回费模式：整段跳过；sim 支付时先扣符能池（印产出的符能）与金币 [A]，
# 最后才回收符文（_coin_use_for 的 short 口径）。
	if not screen.AppState.manual_power_pay or screen.sim == null or screen.sim.winner != -1:
		return false
	if not screen.manual_pay_pending.is_empty():
		return true   # 已经有一个在等确认，别叠第二个
	var side = int(args.get("side", screen.sim.side)) if kind == "spell" else int(screen.sim.side)
	if not screen.sim._human_controls(side):
		return false
	if not screen.sim.pending_target.is_empty() or not screen.sim.pending_counter.is_empty():
		return false
	var hand: Array = screen.sim.ps[side]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var cid = String(hand[hi])
	var c: Dictionary = screen.sim.cards.get(cid, {})
	var pw = int(c.get("power", 0))
	var pd = String(c.get("power_domain", ""))
	var extra_energy = 0
	# [急速] 额外符能并进同一次支付：卡面无符能时颜色由急速费用决定。
	if kind == "card" and bool(args.get("haste", false)) and screen.sim.can_pay_haste(side, cid):
		var hc: Dictionary = screen.sim.haste_extra_cost(side, cid)
		var hp = int(hc.get("power", 0))
		extra_energy += int(hc.get("energy", 0))
		if hp > 0:
			if pw == 0:
				pd = String(hc.get("power_domain", ""))
			pw += hp
	# 猎风广场：落点在该处且本回合首张 → -[1]；预览与 spend_runes 同口径。
	var disc = 0
	if kind == "card" and int(args.get("row", -1)) == screen.sim.BF_ROW:
		var gbf: int = screen.sim.bf_of(int(args.get("col", -1)), screen.sim.BF_ROW)
		if gbf >= 0 and screen.sim.bf_id(gbf) == "rad-163-167" \
				and bool(screen.sim._gale_ready(side, gbf)):
			disc = 1
	var energy_need: int = screen.sim.energy_tap_preview(side, c, extra_energy, disc)
	var energy_total: int = screen.sim.energy_cost_total(side, c, extra_energy, disc)
	# 没有符能费用时，只有「法力横置 = 手动」才为纯法力费用弹窗。
	if pw <= 0 and (not screen.AppState.manual_mana_pay or energy_need <= 0):
		return false
	return screen._open_manual_pay(kind, side, pw, pd, cid, hi, args, energy_need, energy_total)


## 主动技能（传奇 [T]/[强化]/黑市/腕豪/刀锋舞者）的手动回费闸门。
## pw/pd 由 sim 的预览给出；resume = 玩家确认后要执行的技能动作。


static func _ability_pay_gate(screen: Variant, side: int, pw: int, pd: String, resume: Callable,
		energy_need: int = 0) -> bool:
	if screen.sim == null or screen.sim.winner != -1:
		return false
	# 法力池自动抵扣：这里拿到的是费用原值，弹窗只让选「池抵付后还缺」的横置符文。
	# （打牌路径的 energy_tap_preview 已经扣过池，本函数只管技能/装备/休眠触发等纯费用。）
	var raw_en = maxi(0, energy_need)
	var net_en: int = screen.sim.energy_tap_gap(side, raw_en)
	# 自动模式：金币在 sim 支付时自动补缺口，不为金币弹窗；
	# 纯法力段仍按「法力横置 = 手动」的开关走。
	if not screen.AppState.manual_power_pay:
		if not (net_en > 0 and screen.AppState.manual_mana_pay):
			return false
	if not screen.sim._human_controls(side):
		return false
	if not screen.manual_pay_pending.is_empty():
		return true   # 已有一个在等确认，别叠第二个
	if pw <= 0 and (net_en <= 0 or not screen.AppState.manual_mana_pay):
		return false
	# 只开了「法力横置 = 手动」时，弹窗只管法力段；符能仍交给 sim 自动补。
	var pw_ui: int = pw if screen.AppState.manual_power_pay else 0
	return screen._open_manual_pay("ability", side, pw_ui, pd, "", -1,
		{"resume": resume}, net_en, raw_en)


## 共用的「手动回费」弹窗：池不够、且有可回收符文时才真的弹出。


static func _open_manual_pay(screen: Variant, kind: String, side: int, pw: int, pd: String,
		cid: String, hi: int, args: Dictionary, energy_need: int = 0,
		energy_total: int = 0) -> bool:
	var pool: int = screen.sim.power_pool_for(side, pd)
	var need: int = maxi(0, pw - pool)
	var raw_energy_need: int = maxi(0, energy_need)
	# 纯法力费用（pw=0）只有在「法力横置=手动」且确实要横置时才弹。
	if need <= 0 and raw_energy_need <= 0:
		return false
	var field: Array = screen.sim.ps[side]["rune_field"]
	# 多色卡（"a|b" 键）两种颜色的符文都可以回收来支付（135.2.e.6.c）。
	var pd_list: Array = screen.sim.domain_key_list(pd)
	var idxs: Array = []
	var ex: Array = []
	var rd: Array = []
	for i in range(field.size()):
		if not pd_list.is_empty() and not pd_list.has(String(field[i]["domain"])):
			continue
		idxs.append(i)
		if bool(field[i]["exhausted"]):
			ex.append(i)
		else:
			rd.append(i)
	# 金币 [A]：任意色。包含已发动产出的金币符能与「场上活跃的金币指示物」——
	# 点选活跃金币时，支付阶段会替玩家横置并摧毁它换 [A]，不必先手动发动。
	# 2026-12-02 维护者：支付符能优先用印和金币，符文留到最后。
	# need 已经扣过符能池（印产出的符能），所以这里默认先把金币顶满，再让同色符文补。
	var coin_avail: int = screen.sim.available_coin_power(side)
	var coin_default: int = clampi(need, 0, mini(need, coin_avail))
	if need > 0 and idxs.is_empty() and coin_avail <= 0:
		return false
	# 法力段候选：所有活跃符文（横置才产法力）。
	var energy_idxs: Array = []
	for i in range(field.size()):
		if not bool(field[i]["exhausted"]):
			energy_idxs.append(i)
	if need <= 0 and energy_idxs.is_empty():
		return false
	screen.manual_pay_pending = {"kind": kind, "side": side, "cid": cid, "hi": hi,
		"args": args.duplicate(true), "pd": pd, "pw": pw, "pool": pool,
		"need": need, "idxs": idxs, "coin_avail": coin_avail,
		"coin_owned": int(screen.sim.coin_power[side]),
		"energy_need": raw_energy_need, "raw_energy_need": raw_energy_need,
		"energy_total": maxi(0, energy_total), "energy_idxs": energy_idxs}
	# 符能预选：还要付法力 → 优先活跃（回收活跃符文会抵 1 法力），否则休眠优先。
	# 金币预选只补缺口，剩下的由同色符文承担。
	screen.manual_pay_coin_selected = range(coin_default)
	var rune_need: int = maxi(0, need - coin_default)
	var pw_pick: Array = ((rd + ex) if raw_energy_need > 0 else (ex + rd)).slice(0, rune_need)
	screen.manual_pay_selected = pw_pick
	# 法力缺口要把「预选回收里的活跃符文」扣掉（回收它们会各产 1 法力）。
	var e_need: int = screen._manual_energy_need(screen.manual_pay_pending)
	screen.manual_pay_pending["energy_need"] = e_need
	# 法力预选：优先非符能色的活跃符文（别把要回收的颜色拿去横置），再符能色。
	var mana_pick: Array = []
	for want_same in [false, true]:
		for i in energy_idxs:
			if mana_pick.size() >= e_need:
				break
			if pw_pick.has(int(i)):
				continue
			var same = not pd_list.is_empty() and pd_list.has(String(field[i]["domain"]))
			if same != bool(want_same):
				continue
			mana_pick.append(int(i))
	screen.manual_pay_mana_selected = mana_pick
	screen.manual_pay_panel.visible = true
	screen.manual_pay_scrim.visible = true
	screen._sync_scrim()
	screen._refresh_manual_pay()
	screen.hint("手动支付：先选要横置的法力符文，再选要回收的符能符文")
	return true


## 当前法力缺口 = 原始缺口 - 当前符能回收里「活跃」符文产生的法力。
## 玩家改选休眠/活跃回收费符文时，法力段需求会同步变化。


static func _manual_energy_need(screen: Variant, p: Dictionary) -> int:
	var raw = int(p.get("raw_energy_need", p.get("energy_need", 0)))
	var field: Array = screen.sim.ps[int(p["side"])]["rune_field"]
	var active_recycled = 0
	for i in screen.manual_pay_selected:
		var ii = int(i)
		if ii >= 0 and ii < field.size() and not bool(field[ii]["exhausted"]):
			active_recycled += 1
	return maxi(0, raw - active_recycled)




static func _refresh_manual_pay(screen: Variant) -> void:
	if screen.manual_pay_pending.is_empty():
		screen.manual_pay_panel.visible = false
		if screen.manual_pay_scrim != null:
			screen.manual_pay_scrim.visible = false
		return
	var p: Variant = screen.manual_pay_pending
	var e_need_live: Variant = screen._manual_energy_need(p)
	p["energy_need"] = e_need_live
	while screen.manual_pay_mana_selected.size() > e_need_live:
		screen.manual_pay_mana_selected.pop_back()
	# 金币 [A] 点选的枚数决定同色符文还要回收几枚。
	var rune_need: int = maxi(0, int(p["need"]) - screen.manual_pay_coin_selected.size())
	while screen.manual_pay_selected.size() > rune_need:
		screen.manual_pay_selected.pop_back()
	var side = int(p["side"])
	var pd = String(p["pd"])
	var cid = String(p["cid"])
	if cid != "":
		screen.manual_pay_title.text = "手动支付 · 「%s」" % screen.sim.card_name(cid)
	else:
		screen.manual_pay_title.text = "手动支付 · 技能"
	var dom_txt: String = "任意色" if pd == "" else screen.sim.domain_label(pd)
	var e_need = int(p.get("energy_need", 0))
	var mana_idxs: Array = p.get("energy_idxs", [])
	# 法力段：需要横置才显示可选符文；本牌的 1 点法力被「回收活跃符文 / 法力池」
	# 抵掉时仍保留这一行（只说明已抵付），避免玩家以为漏掉了法力选项。
	var show_mana_pick = e_need > 0
	var show_mana_row = show_mana_pick or int(p.get("energy_total", 0)) > 0
	var show_power = int(p["need"]) > 0
	screen.manual_pay_mana_label.visible = show_mana_row
	screen.manual_pay_mana_grid.visible = show_mana_pick
	screen.manual_pay_power_row.visible = show_power
	screen.manual_pay_grid.visible = show_power
	if show_power:
		# pd 为空 = 任意色符能 → 彩虹符能图；多色牌把各领域图都列出来。
		for ch_pw in screen.manual_pay_power_icons.get_children():
			screen.manual_pay_power_icons.remove_child(ch_pw)
			ch_pw.queue_free()
		var first_icon = true
		for pdk in screen._rune_icon_domains(pd):
			var pw_icon: Variant = screen._make_power_icon_rect(String(pdk))
			screen.manual_pay_power_icons.add_child(pw_icon)
			if first_icon:
				screen.manual_pay_power_icon = pw_icon
				first_icon = false
	if show_mana_pick and show_power:
		screen.manual_pay_hint.text = "① 法力：先点选要横置的活跃符文（缺 %d 枚）；② 符能：默认先用金币 [A]（已选 %d 枚），不够的 [%s] 同色符文再补（缺 %d 枚）。\n可取消金币勾选改回符文支付；也可点「自动挑选」完全交给系统。" % [
			e_need, screen.manual_pay_coin_selected.size(), dom_txt, rune_need]
	elif show_power:
		var mana_note = ""
		if show_mana_row:
			mana_note = "法力已由回收的活跃符文 / 法力池抵付，无需额外横置。\n"
		screen.manual_pay_hint.text = "符能：默认先用金币 [A]（已选 %d 枚），不够的 [%s] 同色符文再补（缺 %d 枚）。\n%s也可点「自动挑选」完全交给系统。" % [
			screen.manual_pay_coin_selected.size(), dom_txt, rune_need, mana_note]
	elif show_mana_pick:
		screen.manual_pay_hint.text = "法力：点选要横置的活跃符文（缺 %d 枚）；也可点「自动挑选」交给系统。" % e_need
	else:
		screen.manual_pay_hint.text = ""
	if show_mana_row:
		screen.manual_pay_mana_label.text = ("① 法力：横置产出法力 · 还需 %d 枚" % e_need) \
			if show_mana_pick else "① 法力：已由回收的活跃符文 / 法力池抵付 · 无需横置"
	var mana_n: int = mana_idxs.size()
	screen.manual_pay_mana_grid.add_theme_constant_override("h_separation",
		screen._manual_rune_step(mana_n) - 96)
	for ch in screen.manual_pay_mana_grid.get_children():
		screen.manual_pay_mana_grid.remove_child(ch)
		ch.queue_free()
	if show_mana_pick:
		for i in mana_idxs:
			screen.manual_pay_mana_grid.add_child(screen._manual_pay_rune_button(side, int(i), true))
	var coin_avail = int(p.get("coin_avail", 0))
	var coin_owned = int(p.get("coin_owned", 0))
	var coin_txt = ""
	if coin_avail > 0:
		# 金币来源分两种：已发动产出的符能（coin_power）与场上活跃金币（支付时摧毁）。
		coin_txt = " · 金币 [A] ×%d（已获得 %d / 活跃金币 %d）已选 %d" % [
			coin_avail, coin_owned, coin_avail - coin_owned,
			screen.manual_pay_coin_selected.size()]
	screen.manual_pay_power_label.text = "② 符能：回收 [%s] 同色符文 · 还需 %d 枚（池已付 %d）%s" % [
		dom_txt, rune_need, int(p["pool"]), coin_txt]
	var power_n: int = coin_avail + (p["idxs"] as Array).size()
	screen.manual_pay_grid.add_theme_constant_override("h_separation",
		screen._manual_rune_step(power_n) - 96)
	for ch in screen.manual_pay_grid.get_children():
		screen.manual_pay_grid.remove_child(ch)
		ch.queue_free()
	for ci in range(coin_avail):
		screen.manual_pay_grid.add_child(screen._manual_pay_coin_button(side, ci))
	for i in (p["idxs"] as Array):
		screen.manual_pay_grid.add_child(screen._manual_pay_rune_button(side, int(i), false))
	screen.manual_pay_confirm_btn.text = "确认支付 · 横置 %d / 回收 %d / 金币 %d" % [
		screen.manual_pay_mana_selected.size(), screen.manual_pay_selected.size(),
		screen.manual_pay_coin_selected.size()]
	screen.manual_pay_confirm_btn.disabled = (screen.manual_pay_mana_selected.size() != e_need) \
		or (screen.manual_pay_selected.size() != rune_need)


## 弹窗符文排布步进：模仿符文区的单排；牌少时不叠、牌多时按面板宽度收拢，
## 下限 48px（最多 12 枚也能排成一条，且仍可点到左侧露出的部分）。


static func _manual_rune_step(screen: Variant, n: int) -> int:
	if n <= 1:
		return 96
	return int(clampf((760.0 - 96.0) / float(n - 1), 48.0, 96.0))


## 每枚候选符文直接复用**符文区**的卡面实现：`_rune_box_style` + 卡面，
## 活跃正放、横置的休眠符文转 90°；已选 = 金边 + 左上角 ✓。
## 不再在卡面里塞「横置 · +1法力」文字条（会挤压/重复）；状态看姿态与 tooltip。


static func _manual_pay_rune_button(screen: Variant, side: int, i: int, for_mana: bool = false) -> Button:
	var field: Array = screen.sim.ps[side]["rune_field"]
	if i < 0 or i >= field.size():
		return screen._btn("（符文已变化）", func() -> void: pass, 96, 132)
	var r: Dictionary = field[i]
	var dom = String(r.get("domain", ""))
	var ready = not bool(r["exhausted"])
	var dc: Variant = screen._domain_color(dom)
	var sel: Variant = screen.manual_pay_mana_selected.has(i) if for_mana else screen.manual_pay_selected.has(i)
	var w = 96.0
	var h = 132.0
	var b = Button.new()
	b.flat = true
	b.custom_minimum_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_contents = false
	if for_mana:
		b.tooltip_text = screen.UiText.wrap_tip("%s符文 · 活跃\n横置 = 法力 +1（点击选中/取消）" % [
			screen.sim.domain_label(dom)])
		b.pressed.connect(Callable(screen, "_manual_pay_toggle_mana").bind(i))
	else:
		b.tooltip_text = screen.UiText.wrap_tip("%s符文 · %s\n回收 = 同色符能 +1%s（点击选中/取消）" % [
			screen.sim.domain_label(dom), "活跃（可付 1 法力）" if ready else "已横置（不算法力）",
			"；回收后法力池 +1" if ready else ""])
		b.pressed.connect(Callable(screen, "_manual_pay_toggle").bind(i))
	# 与符文区同一个 slot：领域色底 + 细边 + 卡面；休眠横置 90°。
	var slot = PanelContainer.new()
	slot.custom_minimum_size = Vector2(w, h)
	slot.size = Vector2(w, h)
	slot.position = Vector2.ZERO
	slot.pivot_offset = Vector2(w, h) * 0.5
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st: Variant = screen._rune_box_style(dc, 1.0 if sel else 0.8)
	if sel:
		st.border_color = screen.C_GOLD_HI
		st.set_border_width_all(3)
	slot.add_theme_stylebox_override("panel", st)
	if not ready and not for_mana:
		slot.rotation = PI * 0.5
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
	b.add_child(slot)
	if sel:
		# 左上角勾选：叠卡时右侧会被下一张盖住，左上角始终可见。
		var chk: Variant = screen._label("✓", 16, screen.C_GOLD_HI)
		chk.position = Vector2(4, 2)
		chk.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(chk)
	return b


## 金币 [A] 筹码：一枚 = 1 点任意色符能（等价于任意色符文，但不消耗符文）。
## 前 coin_owned 枚 = 已发动产出的金币符能；之后 = 场上活跃金币指示物，
## 点选后支付时会替玩家横置并摧毁换 [A]（不必先手动发动）。
## 点选后同色符文回收需求自动减 1；全部取消则回到纯符文支付。


static func _manual_pay_coin_button(screen: Variant, side: int, idx: int) -> Button:
	var sel: Variant = screen.manual_pay_coin_selected.has(idx)
	var owned: Variant = int(screen.manual_pay_pending.get("coin_owned", 0))
	var is_token = idx >= owned
	var b = Button.new()
	b.custom_minimum_size = Vector2(96, 132)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = screen.UiText.wrap_tip(
		("场上活跃金币 · 任意色符能 1 点\n点选 = 支付时横置并摧毁此金币换 [A]（不消耗符文）"
			if is_token else
			"金币 [A] · 已发动产出的任意色符能 1 点\n点选 = 本笔支付用掉 1 点金币符能（不消耗符文）"))
	b.pressed.connect(Callable(screen, "_manual_pay_toggle_coin").bind(idx))
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.30, 0.24, 0.08, 0.96) if sel else Color(0.15, 0.12, 0.05, 0.96)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(3 if sel else 1)
	sb.border_color = screen.C_GOLD_HI if sel else Color(screen.C_GOLD.r, screen.C_GOLD.g, screen.C_GOLD.b, 0.7)
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, sb)
	var pic = TextureRect.new()
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.offset_left = 6
	pic.offset_top = 6
	pic.offset_right = -6
	pic.offset_bottom = -26
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = screen._tex(String(screen.TOKEN_ART.get("coin_token", "unl-t05")))
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pic)
	var cap = Label.new()
	cap.text = ("✓ " if sel else "") + ("活跃金币" if is_token else "金币符能")
	cap.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(11))
	cap.add_theme_color_override("font_color", screen.C_GOLD_HI if sel else screen.C_TEXT)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cap.offset_top = -24
	cap.offset_bottom = -2
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cap)
	return b


## 金币筹码点选：调高/调低动用枚数；随后自动补齐/裁剪同色回收符文与法力横置。


static func _manual_pay_toggle_coin(screen: Variant, idx: int) -> void:
	if screen.manual_pay_pending.is_empty():
		return
	if screen.manual_pay_coin_selected.has(idx):
		screen.manual_pay_coin_selected.erase(idx)
	else:
		screen.manual_pay_coin_selected.append(idx)
	screen.manual_pay_coin_selected.sort()
	var p: Variant = screen.manual_pay_pending
	var rune_need: int = maxi(0, int(p["need"]) - screen.manual_pay_coin_selected.size())
	var field: Array = screen.sim.ps[int(p["side"])]["rune_field"]
	while screen.manual_pay_selected.size() > rune_need:
		screen.manual_pay_selected.pop_back()
	if screen.manual_pay_selected.size() < rune_need:
		var ex: Array = []
		var rd: Array = []
		for i in (p["idxs"] as Array):
			var ii = int(i)
			if screen.manual_pay_selected.has(ii) or screen.manual_pay_mana_selected.has(ii):
				continue
			if bool(field[ii]["exhausted"]):
				ex.append(ii)
			else:
				rd.append(ii)
		for ii2 in ex + rd:
			if screen.manual_pay_selected.size() >= rune_need:
				break
			screen.manual_pay_selected.append(ii2)
	# 回收的活跃符文变少 → 法力缺口可能变大；按需补足横置段。
	var e_need: int = screen._manual_energy_need(p)
	while screen.manual_pay_mana_selected.size() > e_need:
		screen.manual_pay_mana_selected.pop_back()
	if screen.manual_pay_mana_selected.size() < e_need:
		for i3 in (p.get("energy_idxs", []) as Array):
			if screen.manual_pay_mana_selected.size() >= e_need:
				break
			var j = int(i3)
			if screen.manual_pay_selected.has(j) or screen.manual_pay_mana_selected.has(j):
				continue
			screen.manual_pay_mana_selected.append(j)
	screen._refresh_manual_pay()




static func _manual_pay_toggle(screen: Variant, i: int) -> void:
	if screen.manual_pay_pending.is_empty():
		return
	var need: int = maxi(0, int(screen.manual_pay_pending["need"]) - screen.manual_pay_coin_selected.size())
	if screen.manual_pay_selected.has(i):
		screen.manual_pay_selected.erase(i)
	else:
		# 同一枚符文不能既横置又回收：选进回收就从法力段里拿掉。
		if screen.manual_pay_mana_selected.has(i):
			screen.manual_pay_mana_selected.erase(i)
		screen.manual_pay_selected.append(i)
		# 选满后继续点别的 = 替换最早的选择（不再“点了没反应”）。
		while screen.manual_pay_selected.size() > need:
			screen.manual_pay_selected.pop_front()
	screen._refresh_manual_pay()




static func _manual_pay_toggle_mana(screen: Variant, i: int) -> void:
	if screen.manual_pay_pending.is_empty():
		return
	var need: Variant = int(screen.manual_pay_pending.get("energy_need", 0))
	if screen.manual_pay_mana_selected.has(i):
		screen.manual_pay_mana_selected.erase(i)
	else:
		if screen.manual_pay_selected.has(i):
			screen.manual_pay_selected.erase(i)
		screen.manual_pay_mana_selected.append(i)
		while screen.manual_pay_mana_selected.size() > need:
			screen.manual_pay_mana_selected.pop_front()
	screen._refresh_manual_pay()




static func _manual_pay_confirm(screen: Variant) -> void:
	screen._manual_pay_finish(true)




static func _manual_pay_auto(screen: Variant) -> void:
	screen._manual_pay_finish(false)




static func _manual_pay_cancel(screen: Variant) -> void:
	if screen.manual_pay_pending.is_empty():
		return
	var side: Variant = int(screen.manual_pay_pending["side"])
	var kind: Variant = String(screen.manual_pay_pending.get("kind", ""))
	var cancel_cb: Callable = (screen.manual_pay_pending.get("args", {}) as Dictionary) \
		.get("cancel", Callable())
	screen.manual_pay_pending = {}
	screen.manual_pay_selected = []
	screen.manual_pay_mana_selected = []
	screen.manual_pay_coin_selected = []
	screen.sim.clear_manual_recycle(side)
	screen.manual_pay_panel.visible = false
	if screen.manual_pay_scrim != null:
		screen.manual_pay_scrim.visible = false
	screen._sync_scrim()
	# sim 侧挂起的支付（可选效果 / 休眠触发）：取消回调负责把待决清掉并继续链。
	if cancel_cb.is_valid():
		cancel_cb.call()
		screen.hint("已取消支付")
		screen.render()
		return
	if kind == "equip_dyn":
		screen._net_or_call("cancel_equip_dynamic_pay", [side])
		screen.hint("已取消补付；装备留在装备区")
		screen.render()
		return
	if kind == "equip":
		screen._net_or_call("cancel_equip_pay", [side])
		screen.hint("已取消装配支付；装备留在装备区")
		screen.render()
		return
	if kind == "fizz":
		# 菲兹内部施法：取消 = 不从废牌堆打出这张法术。
		screen._net_or_call("cancel_fizz_pay", [side])
		screen.hint("已取消：菲兹不从废牌堆打出该法术")
		screen.render()
		return
	if kind == "exhaust":
		# 鲁莽的发明家等休眠效果：取消 = 不付 [C]、不抽牌。
		screen._net_or_call("cancel_exhaust_pay", [side])
		screen.hint("已取消支付 [C]；该休眠效果不结算")
		screen.render()
		return
	if kind == "react" or kind == "hero_react":
		# 响应窗出牌：取消支付 = 本次响应不成立，优先权仍在己方（可重新选牌 / 让过）。
		screen.hint("已取消本次响应；可以重新选牌或让过")
		screen.render()
		return
	screen.hint("已取消打出；可以重新选牌")
	screen.render()




static func _manual_pay_finish(screen: Variant, use_pref: bool) -> void:
	if screen.manual_pay_pending.is_empty():
		return
	var p: Variant = screen.manual_pay_pending
	screen.manual_pay_pending = {}
	screen.manual_pay_panel.visible = false
	if screen.manual_pay_scrim != null:
		screen.manual_pay_scrim.visible = false
	screen._sync_scrim()
	var side = int(p["side"])
	var cid = String(p["cid"])
	var kind = String(p["kind"])
	var recycle_key = cid
	if kind == "ability" or kind == "equip" or kind == "equip_dyn" \
			or kind == "exhaust":
		# 技能/装配/休眠触发费用没有手牌 id：用固定键，被 spend_runes / _pay_single 消费一次后清空。
		recycle_key = "__ability__"
	# 选项内部按卡牌 id 走 spend_runes 的（如虚空遁地兽 peek2_play）→ 用卡牌 id 登记。
	var key_override = String((p.get("args", {}) as Dictionary).get("recycle_key", ""))
	if key_override != "":
		recycle_key = key_override
	var use_prefs: bool = use_pref and (not screen.manual_pay_selected.is_empty() \
		or not screen.manual_pay_mana_selected.is_empty() \
		or not screen.manual_pay_coin_selected.is_empty())
	# 联机：把点选的支付偏好先发给房主；紧随其后的动作意图按这份偏好结算。
	if screen._net_client() and screen._net_connected():
		var nmm: Variant = screen._netm_ref()
		if nmm != null:
			nmm.send_intent("set_manual_pay", [side,
				screen.manual_pay_selected.duplicate(), screen.manual_pay_mana_selected.duplicate(),
				screen.manual_pay_coin_selected.size(), recycle_key, use_prefs])
	if use_prefs:
		screen.sim.set_manual_recycle(side, screen.manual_pay_selected.duplicate(), recycle_key)
		screen.sim.set_manual_tap(side, screen.manual_pay_mana_selected.duplicate(), recycle_key)
		screen.sim.set_manual_coin(side, screen.manual_pay_coin_selected.size(), recycle_key)
	else:
		screen.sim.clear_manual_recycle(side)
		screen.sim.clear_manual_tap(side)
	screen.manual_pay_selected = []
	screen.manual_pay_mana_selected = []
	screen.manual_pay_coin_selected = []
	var args: Dictionary = p["args"]
	if kind == "hero":
		screen._complete_play_hero_now(int(args.get("col", -1)), int(args.get("row", -1)),
			bool(args.get("haste", false)))
		screen.render()
		return
	if kind == "equip":
		# 放逐之锋等特殊装配费用：回收偏好已按 __ability__ 登记，继续装配。
		if not screen._net_intent("resolve_equip_pay", [side]):
			screen.sim.resolve_equip_pay(side)
		screen.render()
		return
	if kind == "equip_dyn":
		# 海克斯护手等动态补差：横置偏好已按 __ability__ 登记，补付并贴附。
		if not screen._net_intent("resolve_equip_dynamic_pay", [side]):
			screen.sim.resolve_equip_dynamic_pay(side)
		screen.render()
		return
	if kind == "fizz":
		# 菲兹内部施法：回收偏好已按法术 cid 登记，继续支付并压链。
		if not screen._net_intent("resolve_fizz_pay", [side]):
			screen.sim.resolve_fizz_pay(side)
		screen.render()
		return
	if kind == "exhaust":
		# 休眠触发付 [C]：回收偏好已按 __ability__ 登记，付清后继续抽牌。
		if not screen._net_intent("resolve_exhaust_pay", [side]):
			screen.sim.resolve_exhaust_pay(side)
		screen.render()
		return
	if kind == "ability":
		var resume: Callable = args.get("resume", Callable())
		if resume.is_valid():
			resume.call()
	elif kind == "react" or kind == "hero_react":
		# 响应窗出牌：回收/横置/金币偏好已按卡牌 cid 登记，继续入链/打出。
		var rr: Callable = args.get("resume", Callable())
		if rr.is_valid():
			rr.call()
	else:
		if kind == "spell":
			screen._cast_spell_now(side, int(p["hi"]), bool(args.get("echo", false)))
		else:
			screen._complete_play_now(int(p["hi"]), int(args.get("col", -1)),
				bool(args.get("haste", false)), int(args.get("row", -1)))




static func _black_market_pressed(screen: Variant) -> void:
	var vs: Variant = screen._view_side()
	if not screen.sim.black_market_usable(vs):
		screen.hint("「黑市」本回合不可用（已用过或符能不足）")
		return
	# 黑市：支付 [A][A]（回收 2 枚任意色符文）。
	if screen._ability_pay_gate(vs, 2, "", Callable(screen, "_black_market_do").bind(vs)):
		return
	screen._black_market_do(vs)




static func _black_market_do(screen: Variant, vs: int) -> void:
	if screen._net_intent("use_black_market", [vs]):
		screen.sim.clear_manual_recycle(vs)
		screen.render()
		return
	if screen.sim.use_black_market(vs):
		screen.hint("「黑市」：支付 [A][A] → 抽 1 张")
	screen.sim.clear_manual_recycle(vs)
	screen.render()


## 符刃铁砧：打开「放逐区可打出牌」选择浮层。


static func _trash_play_pressed(screen: Variant) -> void:
	var vs: Variant = screen._view_side()
	if screen.sim.trash_playable_cards(vs).is_empty():
		screen.hint("废牌堆没有可打出的牌")
		return
	if screen._net_intent("open_trash_play", [vs]):
		screen.selected_hand = -1
		screen.selected_uid = -1
		screen.selected_hero = false
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()
		return
	if screen.sim.open_trash_play_choice(vs):
		screen.selected_hand = -1
		screen.selected_uid = -1
		screen.selected_hero = false
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()




static func _anvil_pressed(screen: Variant) -> void:
	var vs: Variant = screen._view_side()
	if screen.sim.anvil_cards_for(vs).is_empty():
		screen.hint("铁砧放逐区没有可打出的牌")
		return
	if screen._net_intent("open_anvil_choice", [vs]):
		screen.selected_hand = -1
		screen.selected_uid = -1
		screen.selected_hero = false
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()
		return
	if screen.sim.open_anvil_choice(vs):
		screen.selected_hand = -1
		screen.selected_uid = -1
		screen.selected_hero = false
		screen.reach.clear()
		screen.reach_attack.clear()
		screen.render()




static func _ambush_react_pressed(screen: Variant) -> void:
	if screen.replay_mode:
		return
	var rs: int = screen._view_side() if screen.sim.mode == "AI" else 1 - int(screen.sim.side)
	if not screen.sim.has_flippable_ambush(rs, true):
		screen.hint("当前没有可翻开的待命卡（本回合刚放置的需下回合；或被诺克萨斯破坏者压制）")
		return
	var pick_idx = -1
	for i in range((screen.sim.ambush[rs] as Array).size()):
		if screen.sim.ambush_index_flippable(rs, i, true):
			pick_idx = i
			break
	if pick_idx < 0:
		screen.hint("当前没有可翻开的待命卡（本回合刚放置的需下回合；或被诺克萨斯破坏者压制）")
		return
	screen.ambush_pick = {"side": rs, "idx": pick_idx}
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen._reset_haste_dialog()
	screen.reach.clear()
	screen.reach_attack.clear()
	var drow: int = screen.sim.DEPLOY[rs]
	for c in range(screen.sim.W):
		if c != screen.sim.RIFT and not screen.sim.ambush_blocked_at(rs, c):
			screen.reach["%d_%d" % [c, drow]] = true
	var tname: String = screen.sim.card_name(String((screen.sim.ambush[rs] as Array)[pick_idx]))
	var sealed = ""
	for c in range(screen.sim.W):
		if c != screen.sim.RIFT and screen.sim.ambush_blocked_at(rs, c):
			sealed = "（%s 半区被破坏者压制）" % ("A" if screen.sim.bf_side_of_col(c) == 0 else "B")
			break
	screen.hint("反应窗：点我方基地或可增援战场 → 支付 [0] 翻开打出「%s」%s" % [tname, sealed])
	screen.render()




static func _cancel_pending_pressed(screen: Variant) -> void:
	screen.reach.clear()
	screen.reach_attack.clear()
	# 取消待决 = 放弃本次支付的偏好（手动回费 / 法力横置 / 金币 [A]），
	# 避免选择登记还挂着、串到下一次同名卡的支付。
	for _cs in [0, 1]:
		screen.sim.clear_manual_recycle(_cs)
	var was_casting: bool = not screen.sim._pending_spell_cast.is_empty() \
		and screen._pending_mine(screen.sim.pending_target)
	if screen._pending_mine(screen.sim.pending_target):
		screen._net_or_call("cancel_target", [int(screen.sim.pending_target["side"])])
	if screen._pending_mine(screen.sim.pending_peek):
		screen._net_or_call("abandon_peek", [int(screen.sim.pending_peek["side"])])
	if screen._pending_mine(screen.sim.pending_alt_play):
		screen._net_or_call("cancel_alt_play", [int(screen.sim.pending_alt_play["side"])])
	# UNL 第 14 批：废牌堆重播 / 重复执行 也可「取消待决」
	if screen._pending_mine(screen.sim.pending_trash_replay):
		screen._net_or_call("cancel_target", [int(screen.sim.pending_trash_replay["side"])])
	if screen._pending_mine(screen.sim.pending_repeat_exec):
		screen._net_or_call("cancel_target", [int(screen.sim.pending_repeat_exec["side"])])
	# 刀锋舞者 / [回响] 重复：浮层被其他窗口盖住时的兜底退出路径
	if screen._pending_mine(screen.sim.pending_blade_ready):
		screen._net_or_call("resolve_blade_ready", [int(screen.sim.pending_blade_ready["side"]), false])
	if not screen.sim.pending_wrist_choice.is_empty() and screen._pending_mine(screen.sim.pending_wrist_choice[0]):
		screen._net_or_call("resolve_wrist_choice", [false])
	if screen._pending_mine(screen.sim.pending_echo_repeat):
		var er_c: Dictionary = screen.sim.pending_echo_repeat
		if String(er_c.get("phase", "")) == "cost":
			screen._net_or_call("resolve_echo_repeat", [int(er_c["side"]),
				(er_c.get("options", []) as Array).size() - 1])
	# 额外费用放最后：选择「不支付」会恢复被打断的 play_card，可能立刻挂出新选项，
	# 不能再被上面的取消逻辑顺手清掉。
	if screen._pending_mine(screen.sim.pending_extra_cost):
		screen._net_or_call("resolve_extra_cost", [int(screen.sim.pending_extra_cost["side"]), false])
	# 纯 UI 选格态： [待命] 反打 / 右键待命布置 / 看顶打出 也要能退出
	screen.ambush_pick = {}
	screen.ambush_place = {}
	screen.peek_play_pick = false
	if screen._pending_mine(screen.sim.pending_target) or screen._pending_mine(screen.sim.pending_extra_cost) \
			or screen._pending_mine(screen.sim.pending_blade_ready) \
			or (not screen.sim.pending_wrist_choice.is_empty() and screen._pending_mine(screen.sim.pending_wrist_choice[0])) \
			or screen._pending_mine(screen.sim.pending_echo_repeat) \
			or screen._pending_mine(screen.sim.pending_alt_play):
		screen.hint("仍有必须完成的待决选择，请在浮层中确认")
	elif was_casting:
		screen.hint("已取消释放：费用已返还，卡牌回到手牌")
	else:
		screen.hint("已放弃当前待决效果")
	# 取消后必须主动重画一次：否则上一条指向线会一直留在屏幕上。
	if screen.target_line_layer != null:
		screen.target_line_layer.queue_redraw()
	screen.render()




static func _peek_recycle(screen: Variant) -> void:
	var pk: Dictionary = screen.sim.pending_peek
	if pk.is_empty():
		return
	if String(pk.get("stage", "")) == "predict":
		# 只看 1 张时，「放回牌底」= 直接回收这一张（不必先勾选）。
		var opts: Array = pk.get("options", [])
		if opts.size() == 1:
			screen.predict_recycle.clear()
			screen.predict_order.clear()
			screen.predict_selected = -1
			screen.predict_sig = ""
			screen._net_or_call("resolve_predict", [int(pk["side"]), [0]])
			screen.render()
			return
		screen._peek_predict_confirm()
		return
	screen._net_or_call("resolve_peek", [int(pk["side"]), true])
	screen.render()




static func _peek_keep(screen: Variant) -> void:
	var pk: Dictionary = screen.sim.pending_peek
	if pk.is_empty():
		return
	if String(pk.get("stage", "")) == "academy":
		screen._net_or_call("confirm_academy_reveal", [int(pk.get("side", screen._view_side()))])
		screen.render()
		return
	if String(pk.get("stage", "")) == "predict":
		var order: Array = screen.predict_order.duplicate()
		screen.predict_recycle.clear()
		screen.predict_order.clear()
		screen.predict_selected = -1
		screen.predict_sig = ""
		screen._net_or_call("resolve_predict", [int(pk["side"]), [], order])
		screen.render()
		return
	if String(pk.get("stage", "")) == "reveal":
		# 公开展示：人类看完牌顶后确认（法术牌会被抽取）。
		screen._net_or_call("confirm_reveal", [int(pk["side"])])
		screen.render()
		return
	screen._net_or_call("resolve_peek", [int(pk["side"]), false])
	screen.render()




static func _peek_play_pressed(screen: Variant) -> void:
	var pk: Dictionary = screen.sim.pending_peek
	if pk.is_empty():
		return
	screen.peek_play_pick = true
	screen.peek_panel.visible = false
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen.reach.clear()
	screen.reach_attack.clear()
	var s = int(pk["side"])
	var drow: int = screen.sim.DEPLOY[s]
	for c in range(screen.sim.W):
		if c != screen.sim.RIFT:
			screen.reach["%d_%d" % [c, drow]] = true
	screen.hint("点我方基地或可增援战场 → 支付 [A] 把「%s」从牌库顶打出" % screen.sim.card_name(String(pk["cid"])))
	screen.render()




static func _peek_abandon(screen: Variant) -> void:
	var pk: Dictionary = screen.sim.pending_peek
	if not pk.is_empty():
		# [洞察] 不能"放弃"（牌已经看过，必须放回牌堆），按全部保留结算。
		if String(pk.get("stage", "")) == "predict":
			var order: Array = screen.predict_order.duplicate()
			screen.predict_recycle.clear()
			screen.predict_order.clear()
			screen.predict_selected = -1
			screen.predict_sig = ""
			screen._net_or_call("resolve_predict", [int(pk["side"]), [], order])
		else:
			screen._net_or_call("abandon_peek", [int(pk["side"])])
	screen.render()


# ---------- 渲染 ----------

