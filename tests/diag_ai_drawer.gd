extends SceneTree
## 诊断：开始页 AI 难度抽屉。
## 右栏 320px 放不下全部档位 → 收起为「当前难度」按钮 + 居中抽屉竖排；
## 选择后收起抽屉并回填提示。当前档位 = 入门/标准/进阶·克隆守卫/困难·纯克隆。
## 运行：godot --headless --path . --script res://tests/diag_ai_drawer.gd

const AppState := preload("res://scripts/AppState.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func _init() -> void:
	# 先读盘再记录原值：否则 prev 只是静态默认，结束时会把玩家档位改回「标准」。
	AppState.load_settings()
	var prev := AppState.ai_strength
	var inst: Control = (load("res://scenes/Start.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	for i in range(6):
		await process_frame
	check(inst.ai_drawer != null and not inst.ai_drawer.visible,
		"AI 难度抽屉应存在且默认收起")
	check(inst.ai_strength_btn != null, "右栏应有「当前难度」切换按钮")
	AppState.ai_strength = "guard"
	inst._refresh_ai_ui()
	check(String(inst.ai_strength_btn.text).contains("标准"),
		"切换按钮应显示当前档位（实际「%s」）" % String(inst.ai_strength_btn.text))
	check(inst.ai_btns.size() == AppState.AI_TIERS.size(),
		"抽屉里应有全部 %d 个档位（实际 %d）" % [
			AppState.AI_TIERS.size(), inst.ai_btns.size()])
	var row: Button = inst.ai_btns.get("guard", null)
	check(row != null and String(row.text).begins_with("✓"),
		"当前档位行应带 ✓ 标记（实际「%s」）" % (String(row.text) if row != null else "null"))
	check(row != null and String(row.text).contains("\n"),
		"档位行应为两行（档位名 + 决策方式/延迟）")
	check(row != null and row.custom_minimum_size.y >= 50.0,
		"档位行应有足够高度（实际 %s）" % str(row.custom_minimum_size if row != null else Vector2.ZERO))

	inst._toggle_ai_drawer()
	check(inst.ai_drawer.visible, "点击切换按钮后抽屉应展开")

	inst._set_ai_strength("easy")
	check(not inst.ai_drawer.visible, "选完档位抽屉应自动收起")
	check(String(inst.ai_strength_btn.text).contains("入门"),
		"选择后按钮应回填「入门」（实际「%s」）" % String(inst.ai_strength_btn.text))
	var lrow: Button = inst.ai_btns.get("easy", null)
	check(lrow != null and String(lrow.text).begins_with("✓"),
		"「入门」行应带 ✓ 标记")

	# 2026-11-23：标准/狂野权重分流——按当前格式是否有 PPO 权重决定专家档。
	# 先选一个有 DeckAI 档案的对手，避免「随机/无卡组」把门控挡在档案判定上。
	var opp_i := -1
	for i in range(inst.opp_names.size()):
		if String(inst.opp_names[i]).find("腕豪") >= 0:
			opp_i = i
			break
	if opp_i < 0:
		opp_i = 0
	inst.opp_idx = opp_i
	inst._set_format("normal")
	await process_frame
	inst._refresh_ai_ui()
	var has_std_ppo := FileAccess.file_exists("res://data/policy_bc/model_ppo_std.json")
	check(inst._ai_tier_available("ppo") == has_std_ppo,
		"标准专家档可用性应跟随 model_ppo_std.json（有=%s，实际=%s）" % [
			has_std_ppo, inst._ai_tier_available("ppo")])
	inst._set_format("wild")
	await process_frame
	inst._refresh_ai_ui()
	# 2026-11-21 起玩家列表 = 入门 / 标准（guard）/ 专家·PPO（ppo）。
	inst._set_ai_strength("ppo")
	check(String(inst.ai_strength_btn.text).contains("专家"),
		"选择 ppo 后按钮应回填「专家」（实际「%s」）" % String(inst.ai_strength_btn.text))
	check(inst.ai_btns.has("guard") and inst.ai_btns.has("ppo"),
		"抽屉应包含 guard / ppo 两个模型档")
	var brow: Button = inst.ai_btns.get("guard", null)
	check(brow != null and String(brow.text).contains("标准"),
		"guard 档应显示为「标准」")
	var prow: Button = inst.ai_btns.get("ppo", null)
	check(prow != null and String(prow.text).contains("专家"),
		"ppo 档应显示为「专家 · PPO」")
	var has_llm := false
	for t in AppState.AI_TIERS:
		if String((t as Dictionary).get("key", "")) in ["advance", "hard", "expert", "master"]:
			has_llm = true
	check(not has_llm, "AI 难度列表不应再包含 qwen 四档")

	# 还原玩家原设置
	AppState.ai_strength = prev
	AppState.save_settings()

	print("===============================")
	print("diag_ai_drawer FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)