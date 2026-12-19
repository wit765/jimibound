extends "res://tests/EffectTestBase.gd"
## 回归 2026-11-17 维护者反馈：
##   A. 控潮者打出时应先问「是否使用技能」，且浮层必须是人话，而不是两张空白手牌。
##   B. 刀锋舞者「当你征服时，支付[1]让我活跃」——传奇本来就活跃时不询问、不开链。
##   C. 传奇 [T] 用完应休眠（横置），下个活跃阶段自动活跃。
## godot --headless --path . --script res://tests/verify_legend_tide_ui.gd


func runes(sim, n: int) -> void:
	var f: Array = sim.ps[0]["rune_field"]
	f.clear()
	for i in range(n):
		f.append({"domain": "chaos", "exhausted": false})
	sim.sync_rune_counters(0)

func pump(sim) -> void:
	var guard := 0
	while (not sim.pending_counter.is_empty() or not sim.spell_chain.is_empty()) and guard < 16:
		guard += 1
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
		else:
			sim._resolve_all_chain_now()

func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim

	# ---------- A. 控潮者：确认浮层 ----------
	sim.units.clear()
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	sim.spell_chain.clear()
	sim.deferred_trigger_items.clear()
	sim.pending_counter = {}
	sim.pending_target = {}
	sim.pending_discard = {}
	sim.recompute_control()
	runes(sim, 3)
	var ally: Dictionary = {
		"uid": 100, "cid": "ogn-001-298", "side": 0, "col": 1, "row": sim.BF_ROW,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards["ogn-001-298"], "empowered": 0,
	}
	sim.units.append(ally)
	sim.uid_seq = 101
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.recompute_control()
	check(bool(sim.play_card(0, 0, false, sim.DEPLOY[0])), "控潮者打出成功")
	check(String(sim.pending_target.get("kind", "")) == "swap_confirm",
		"控潮者应先挂「是否使用技能」确认（实际 %s）" % str(sim.pending_target.get("kind", "")))
	inst.render()
	await process_frame
	check(inst.pick_panel.visible, "确认浮层应可见")
	check(String(inst.pick_title.text).contains("控潮者"),
		"确认浮层标题应写明控潮者（实际 %s）" % inst.pick_title.text)
	var btn_texts: Array = []
	for ch in inst.pick_box.get_children():
		if ch is Button:
			# 纯文字选项按钮的文案在 RichTextLabel 里，Button.text 为空；
			# pick_text meta 保留同样的纯文本，供测试/无障碍读取。
			var b := ch as Button
			btn_texts.append(String(b.get_meta("pick_text", b.text)))
	check(btn_texts.has("使用技能") and btn_texts.has("不触发"),
		"确认浮层应是「使用技能 / 不触发」两个文字按钮（实际 %s）" % str(btn_texts))
	# 点「使用技能」→ 进入选目标。
	inst._on_pick_card(0)
	await process_frame
	check(String(sim.pending_target.get("kind", "")) == "swap_preconfirm",
		"确认使用技能后应进入选目标（实际 %s）" % str(sim.pending_target.get("kind", "")))
	sim.resolve_target(0, int(ally["uid"]))
	pump(sim)
	check(sim.pending_target.is_empty(), "选目标后待决应清空")
	check(sim.loc_of(ally) == sim.LOC_BASE, "友方应换到控潮者原来的基地位置")

	# ---------- B. 刀锋舞者：征服触发只在「传奇休眠」时有意义 ----------
	sim.units.clear()
	sim.spell_chain.clear()
	sim.deferred_trigger_items.clear()
	sim.pending_counter = {}
	sim.pending_target = {}
	runes(sim, 3)
	sim.legend["name"] = "刀锋舞者"
	sim.legend_name_side[0] = "刀锋舞者"
	sim.legend_ready[0] = true
	sim.legend_t_used[0] = false
	var t_ready := bool(sim.legend_trigger("conquer", 0, {"bf": 0}))
	check(not t_ready, "传奇已活跃时征服不应触发「支付[1]让我活跃」")
	check(sim.spell_chain.is_empty(), "传奇已活跃时不应开结算链/弹询问")
	sim.legend_ready[0] = false
	var t_sleep := bool(sim.legend_trigger("conquer", 0, {"bf": 0}))
	check(t_sleep, "传奇休眠时征服应可触发「支付[1]让我活跃」")
	check(not sim.spell_chain.is_empty(), "传奇休眠时触发式技能应上链")
	pump(sim)
	check(bool(sim.legend_ready[0]), "结算后传奇应变为活跃")
	sim.legend_ready[0] = false
	runes(sim, 0)
	check(not bool(sim.legend_trigger("conquer", 0, {"bf": 0})),
		"付不起[1]时不应弹询问")

	# ---------- C. 传奇 [T] 用完休眠 ----------
	sim.legend["name"] = "奥术先驱"
	sim.legend_name_side[0] = "奥术先驱"
	sim.legend_ready[0] = true
	sim.legend_t_used[0] = false
	runes(sim, 3)
	check(bool(sim.activate_legend(0)), "奥术先驱 [T] 应发动")
	check(not bool(sim.legend_ready[0]), "[T] 用完后传奇应休眠（横置）")
	pump(sim)
	check(not bool(sim.legend_ready[0]), "链结算后仍应保持休眠，等下一个活跃阶段")
	inst.render()
	await process_frame
	check(inst.legend_img.rotation != 0.0, "休眠传奇卡面应横置 90°")
	check(String(inst.legend_name.text).contains("休眠"), "休眠传奇名字应标注「休眠」")
	check(not inst.legend_hl.visible, "休眠传奇卡图不应有可用边框")

	# ---------- D. 传奇卡图本身是 [T] 按钮（不再另设按钮） ----------
	sim.legend["name"] = "虚空之女"
	sim.legend_name_side[0] = "虚空之女"
	sim.legend_ready[0] = true
	sim.legend_t_used[0] = false
	sim.spell_power[0] = 0
	runes(sim, 0)
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	inst.render()
	await process_frame
	check(inst.legend_hl.visible, "传奇可用时卡图外应显示金边")
	check(inst.legend_img.mouse_filter == Control.MOUSE_FILTER_STOP,
		"传奇卡图应接收点击")
	var lclick := InputEventMouseButton.new()
	lclick.button_index = MOUSE_BUTTON_LEFT
	lclick.pressed = true
	inst._on_legend_slot_input(lclick)
	check(int(sim.spell_power[0]) == 1, "点击传奇卡图应发动 [T] 并获得限法术符能")
	inst.render()
	await process_frame
	check(not inst.legend_hl.visible, "发动后传奇休眠 → 卡图边框应立即消失")

	print("===============================")
	print("verify_legend_tide_ui FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	root.remove_child(inst)
	inst.free()
	quit(1 if not fails.is_empty() else 0)