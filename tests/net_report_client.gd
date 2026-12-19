extends SceneTree
## 联机战报导出探针（客机端）：点「导出战报」→ 向房主请求 → 收到完整战报并落盘。
## 与 tests/net_report_host.gd 同时跑。

const AppState := preload("res://scripts/AppState.gd")
const PORT := 28815

var net: Node
var inst: Control
var phase := 0
var t0 := 0
var skipped_sb := false
var skipped_mull := false
var asked := false
var ask_at := 0


func _initialize() -> void:
	net = root.get_node_or_null("NetMatch")
	if net == null:
		net = preload("res://scripts/NetMatch.gd").new()
		net.name = "NetMatch"
		root.add_child(net)


func _process(_d: float) -> bool:
	var el := Time.get_ticks_msec() - t0
	match phase:
		0:
			t0 = Time.get_ticks_msec()
			print("CLIENT start=", net.start_client("127.0.0.1", PORT))
			phase = 1
		1:
			if net.connected:
				AppState.mode = "hotseat"
				AppState.pregame_pending = false
				AppState.skip_pregame = true
				var packed: PackedScene = load("res://scenes/Battle.tscn")
				inst = packed.instantiate()
				root.add_child(inst)
				phase = 2
			elif el > 9000:
				print("CLIENT RESULT connect_failed")
				return true
		2:
			if inst.sim == null:
				return false
			if not skipped_sb and inst.sb_panel != null and inst.sb_panel.visible:
				skipped_sb = true
				inst._sb_skip()
			if not skipped_mull and bool(inst.sim.hand_dealt) \
					and String(inst.sim.phase) == "MULLIGAN":
				skipped_mull = true
				inst._skip_mulligan()
			if not asked and String(inst.sim.phase) == "MAIN" and el > 1500:
				asked = true
				ask_at = Time.get_ticks_msec()
				print("CLIENT ask report")
				inst._export_report()
			if asked and String(inst.last_report_md).length() > 0:
				print("CLIENT RESULT ok md_len=", String(inst.last_report_md).length(),
					" segments=", inst.report_segments.size())
				return true
			if asked and Time.get_ticks_msec() - ask_at > 8000:
				print("CLIENT RESULT timeout md_len=", String(inst.last_report_md).length())
				return true
			if el > 20000:
				print("CLIENT RESULT timeout phase=", inst.sim.phase)
				return true
	return false