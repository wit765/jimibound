extends SceneTree
## 回归：AI 打出一张需要展示的牌（装备/法术）时，结算链/响应窗先交给玩家
## 操作；玩家让过后立刻弹出展示大窗（含效果描述），而不是等 AI 继续移动/征服。
## 2026-11-19 口径：大窗不再抢在链窗之前弹出（否则「好东西」必须先点大窗才点得到链）。
## godot --path . --script res://tests/diag_foe_reveal_timing.gd   （带窗口，需真实渲染控件）

const SCENE := "res://scenes/Battle.tscn"
const REPLAY := "user://reports/battle_20261117_230007.json"

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var f := FileAccess.open(REPLAY, FileAccess.READ)
	var data: Variant = JSON.parse_string(f.get_as_text())
	var AppState = load("res://scripts/AppState.gd")
	AppState.pending_replay = data as Dictionary
	var inst: Control = load(SCENE).instantiate()
	root.add_child(inst)
	for i in range(3):
		await process_frame
	# 第 9 帧 = AI T3 手牌快照；下一步就是打出「中娅沙漏」/「好东西」
	inst._replay_goto(9)
	for i in range(2):
		await process_frame
	inst._fx_confirm()
	inst._fx_confirm()
	await process_frame
	var sim = inst.sim
	var found_reveal := false
	for step in range(6):
		if not inst.sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 1)))
			inst.render()
			await process_frame
			continue
		var a: Dictionary = sim.plan_action(1)
		var cid := ""
		if String(a.get("type", "")) == "play":
			cid = String(a.get("cid", ""))
		sim.apply_action(a)
		inst.render()
		await process_frame
		# 新口径：响应窗未走完时大窗不抢焦点；此处模拟玩家让过。
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
			inst.render()
			await process_frame
		await process_frame
		print("[%d] action=%s cid=%s -> fx_open=%s title=%s" % [
			step, String(a.get("type", "")), cid, str(inst.fx_open), inst.fx_title.text])
		if String(a.get("type", "")) == "play" and inst.fx_open:
			found_reveal = true
			break
	print("VERDICT=", "PASS" if found_reveal else "FAIL")
	quit(0 if found_reveal else 1)