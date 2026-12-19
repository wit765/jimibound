extends SceneTree
## 黛安娜 · 皎月化身（unl-079-219）「对决在此处开始」支付选择回归：
##   卡面是可支付：人类必须先选择「支付 [1] 进行洞察 / 不支付」；
##   AI / 策略侧保持原自动支付口径（不新增训练动作）。
## godot --headless --path . --script res://tests/verify_diana_duel_pay_choice.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DIANA := "unl-079-219"

var passc: int = 0
var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("OGN"), 20261124)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = true
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	return s


func add_unit(sim: Variant, side: int, cid: String, col: int, row: int) -> Dictionary:
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": sim.cards.get(cid, {}), "empowered": 0}
	sim.units.append(u)
	sim.uid_seq += 1
	return u


func setup(human: bool, runes: int) -> Variant:
	var s: Variant = mk()
	if not human:
		s.mode = "AI"
		s.ai_both_sides = true
	add_unit(s, 0, DIANA, 0, 3)
	for _i in range(runes):
		(s.ps[0]["rune_field"] as Array).append({"domain": "mind", "exhausted": false})
	s.ps[0]["deck"] = ["ogn-001-298", "ogn-002-298"]
	s.pending_combat_showdown = {"bf": 0, "atk": 0, "control_before": -1}
	return s


func rune_exhausted(s: Variant) -> bool:
	var rf: Array = s.ps[0]["rune_field"]
	return rf.size() > 0 and bool((rf[0] as Dictionary).get("exhausted", false))


func run() -> void:
	# ---------- 1. 人类：出现支付选择；选「支付」→ 扣 1 法力并进入洞察 ----------
	var s1: Variant = setup(true, 1)
	s1._trigger_duel_start(0)
	check(not s1.pending_target.is_empty(), "人类应出现支付选择")
	check(String(s1.pending_target.get("kind", "")) == "choice",
		"支付选择应以 pending_target choice 挂起")
	var opts: Array = s1.pending_target.get("options", [])
	check(opts.size() == 2, "支付选择应有 2 个选项（实际 %d）" % opts.size())
	check(opts.size() > 0 and String(opts[0]).contains("支付"), "选项 0 应为「支付」")
	check(opts.size() > 1 and String(opts[1]) == "不支付", "选项 1 应为「不支付」")
	check(String(s1.pending_target.get("title", "")).contains("是否支付"),
		"选择标题应询问是否支付")
	check(s1.pending_peek.is_empty(), "选择未定时不应提前进入洞察")
	s1.resolve_target_index(0, 0)   # 选择支付
	check(rune_exhausted(s1), "支付分支应横置 1 点法力")
	check(String(s1.pending_peek.get("stage", "")) == "predict",
		"支付分支应进入 [洞察] 看顶（实际 %s）" % String(s1.pending_peek.get("stage", "")))

	# ---------- 2. 人类：选「不支付」→ 不扣费、不进入洞察 ----------
	var s2: Variant = setup(true, 1)
	s2._trigger_duel_start(0)
	check(not s2.pending_target.is_empty(), "不支付对照应先出现支付选择")
	s2.resolve_target_index(0, 1)   # 不支付
	check(not rune_exhausted(s2), "不支付分支不应横置法力")
	check(s2.pending_peek.is_empty(), "不支付分支不应进入 [洞察]")

	# ---------- 3. 人类：法力不足时选「支付」→ 日志不足、不进入洞察、不崩溃 ----------
	var s3: Variant = setup(true, 0)
	s3._trigger_duel_start(0)
	check(not s3.pending_target.is_empty(), "缺费时仍应先出现支付选择")
	s3.resolve_target_index(0, 0)   # 尝试支付
	check(s3.pending_peek.is_empty(), "法力不足时不应进入 [洞察]")
	check((s3.ps[0]["rune_field"] as Array).is_empty(), "法力不足时不应产生符文")

	# ---------- 4. AI：仍自动支付，不挂人类选择 ----------
	var s4: Variant = setup(false, 1)
	s4._trigger_duel_start(0)
	check(s4.pending_target.is_empty(), "AI 不应出现支付选择")
	check(rune_exhausted(s4), "AI 应自动支付并横置法力")
	check(String(s4.pending_peek.get("stage", "")) == "predict",
		"AI 自动支付后应进入 [洞察]（实际 %s）" % String(s4.pending_peek.get("stage", "")))

	print("RESULT pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(0 if fails.is_empty() else 1)


func _init() -> void:
	run()