extends SceneTree
## 联机战报导出探针（房主端）：客机请求 → 房主生成完整战报并压缩回传。
## 与 tests/net_report_client.gd 同时跑。

const AppState := preload("res://scripts/AppState.gd")
const PORT := 28815

var net: Node
var inst: Control
var phase := 0
var t0 := 0
var skipped_sb := false
var skipped_mull := false
var requested_at := 0
var requested := false


func _initialize() -> void:
	net = root.get_node_or_null("NetMatch")
	if net == null:
		net = preload("res://scripts/NetMatch.gd").new()
		net.name = "NetMatch"
		root.add_child(net)
	AppState.mode = "hotseat"
	AppState.pregame_pending = false
	AppState.skip_pregame = true


func _process(_d: float) -> bool:
	var el := Time.get_ticks_msec() - t0
	match phase:
		0:
			t0 = Time.get_ticks_msec()
			print("HOST start=", net.start_host(PORT))
			var packed: PackedScene = load("res://scenes/Battle.tscn")
			inst = packed.instantiate()
			root.add_child(inst)
			net.report_requested.connect(func() -> void:
				requested = true
				requested_at = Time.get_ticks_msec()
				print("HOST report_requested"))
			phase = 1
		1:
			if inst.sim == null:
				return false
			if not skipped_sb and inst.sb_panel != null and inst.sb_panel.visible:
				skipped_sb = true
				inst._sb_skip()
			if not skipped_mull and bool(inst.sim.hand_dealt) \
					and String(inst.sim.phase) == "MULLIGAN":
				skipped_mull = true
				inst._skip_mulligan()
			if requested and Time.get_ticks_msec() - requested_at > 1500:
				var jl := String(inst._last_report_json).length()
				var ml := String(inst._last_report_md).length()
				print("HOST RESULT requested=true json_len=", jl, " md_len=", ml)
				return true
			if el > 22000:
				print("HOST RESULT timeout requested=", requested)
				return true
	return false