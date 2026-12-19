extends SceneTree
## RAD 多传奇 demo 交互验收（无截图，走真实 UI 节点树 + 真实卡池切换 + 真实出牌）。
##
## 用法（headless 自检）：
##   godot --headless --path . --script res://tests/demo_rad_playthrough.gd
## 维护者肉眼验收（真实窗口）：
##   "godot" --path .
##   进入战斗后点右上角「卡池」按钮循环切换，14 个池里含 9 个 RAD 传奇变体。
##
## 失败信号：
##   ① 任一池切换后 UI 节点树崩坏（手牌卡 <4 / 传奇名不匹配 / 卡池按钮文本不对）
##   ② 9 个 RAD 变体无法通过按钮循环到达
##   ③ 真实出牌后 UI render 报错或盘面无单位

const SCENE := "res://scenes/Battle.tscn"
const CARDDB := preload("res://scripts/CardDB.gd")
const BATTLE := preload("res://scripts/BattleScreen.gd")

var fails: Array = []
var passc: int = 0


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


func collect(n: Node, cls: String, out: Array) -> void:
	if n.is_class(cls):
		out.append(n)
	for ch in n.get_children():
		collect(ch, cls, out)


func hand_card_count(inst: Control) -> int:
	var buttons: Array = []
	collect(inst, "Button", buttons)
	var n := 0
	for b in buttons:
		var btn: Button = b
		if absf(btn.custom_minimum_size.x - BATTLE.HAND_CARD_W) < 0.5 \
				and absf(btn.custom_minimum_size.y - BATTLE.HAND_CARD_H) < 0.5:
			n += 1
	return n


func _init() -> void:
	var packed: PackedScene = load(SCENE)
	if packed == null:
		print("DEMO FAIL Battle.tscn 无法加载")
		quit(1)
		return
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame

	var pools := CARDDB.available_pools()
	check(pools.size() == 14, "可用卡池应为 14 个（5 基础 + 9 RAD 变体），实际 %d" % pools.size())
	var visited: Dictionary = {}
	var rad_variants_seen := 0

	# 真实交互：反复点「卡池」按钮（_toggle_pool），遍历全部池
	for i in range(pools.size() + 1):
		var pid := String(inst.bundle.get("pool", ""))
		if not visited.has(pid):
			visited[pid] = true
			if pid.begins_with("RAD·"):
				rad_variants_seen += 1
		# 传奇名必须与数据一致（UI 不是残留的上一池）
		var lg: Dictionary = inst.sim.legend
		if not lg.is_empty() and inst.legend_name != null:
			check(String(inst.legend_name.text) == String(lg.get("name", "")),
				"%s 传奇名标签与数据不符：%s vs %s" % [pid,
					String(inst.legend_name.text), String(lg.get("name", ""))])
		# 系列选择已取消；这里只验证内部卡池循环/手牌渲染，规则按钮为只读标签。
		if inst.pool_btn != null:
			check(String(inst.pool_btn.text).begins_with("规则 "),
				"%s 规则按钮文本不符：%s" % [pid, String(inst.pool_btn.text)])
		# 手牌卡面必须渲染出来
		check(hand_card_count(inst) >= 4,
			"%s 手牌卡渲染不足 4 张（实际 %d）" % [pid, hand_card_count(inst)])
		inst._toggle_pool()
		await process_frame

	check(rad_variants_seen == 9,
		"按钮循环应能到达 9 个 RAD 传奇变体，实际 %d" % rad_variants_seen)

	# 真实出牌循环：切回某个 RAD 变体 → 备足符文 → 打出一张手牌 → render
	var target := "RAD·痛苦之拥"
	while String(inst.bundle.get("pool", "")) != target:
		inst._toggle_pool()
		await process_frame
	inst.sim.mulligan_done = [true, true]
	inst.sim.phase = "MAIN"
	inst.sim.side = 0
	inst.sim.winner = -1
	var rf: Array = []
	for j in range(14):
		rf.append({"domain": "body", "exhausted": false})
	for j in range(14):
		rf.append({"domain": "chaos", "exhausted": false})
	inst.sim.ps[0]["rune_field"] = rf
	inst.sim.start_turn(0)
	var hand_before: int = (inst.sim.ps[0]["hand"] as Array).size()
	check(hand_before > 0, "开局应有手牌")
	var played := false
	for k in range(hand_before):
		var cid := String((inst.sim.ps[0]["hand"] as Array)[k])
		if String(inst.sim.play_block_reason(0, cid)) == "":
			var ok_play: bool = inst.sim.play_card(k, 2)
			if ok_play:
				played = true
				break
	check(played, "%s 应能真实打出至少一张手牌" % target)
	inst.render()
	await process_frame
	check(hand_card_count(inst) >= 4, "出牌后手牌区仍应正常渲染")
	check(str(inst.sim.lines).find("打出") >= 0, "出牌应写入战斗日志")

	print("DEMO_RAD RESULT: PASS %d / FAIL %d | 遍历 %d 池 / %d 个 RAD 变体" % [
		passc, fails.size(), visited.size(), rad_variants_seen])
	for f in fails:
		print("DEMO FAIL " + String(f))
	quit()
