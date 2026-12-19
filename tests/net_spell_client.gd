extends SceneTree
## 联机法术探针（客机端）：在客机 UI 里施放一张法术，检查房主真的执行了。
## 与 tests/net_spell_host.gd 同时跑。

const AppState := preload("res://scripts/AppState.gd")
const PORT := 28814

var net: Node
var inst: Control
var phase := 0
var t0 := 0
var skipped_sb := false
var skipped_mull := false
var cast_done := false
var cast_at := 0
var hand_before := 0
var cast_cid := ""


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
				print("CLIENT battle scene added")
				phase = 2
			elif el > 9000:
				print("CLIENT RESULT connect_failed")
				return true
		2:
			if inst.sim == null:
				return false
			if not skipped_sb and inst.sb_panel != null and inst.sb_panel.visible:
				skipped_sb = true
				print("CLIENT skip sideboard")
				inst._sb_skip()
			if not skipped_mull and bool(inst.sim.hand_dealt) \
					and String(inst.sim.phase) == "MULLIGAN":
				skipped_mull = true
				print("CLIENT skip mulligan")
				inst._skip_mulligan()
			if not cast_done and String(inst.sim.phase) == "MAIN" \
					and int(inst.sim.side) == 1:
				var hand: Array = inst.sim.ps[1]["hand"]
				for i in range(hand.size()):
					var hid := String(hand[i])
					if inst.sim.is_spell(hid) \
							and inst.sim.play_block_reason(1, hid) == "":
						cast_done = true
						cast_at = Time.get_ticks_msec()
						hand_before = hand.size()
						cast_cid = String(hand[i])
						print("CLIENT cast idx=", i, " cid=", cast_cid, " hand=", hand_before)
						inst._cast_spell_now(1, i, false)
						break
			if cast_done and Time.get_ticks_msec() - cast_at > 2500:
				var hand_n: int = (inst.sim.ps[1]["hand"] as Array).size()
				print("CLIENT RESULT hand=", hand_n, "/", hand_before,
					" trash_has=", (inst.sim.ps[1]["trash"] as Array).has(cast_cid),
					" phase=", inst.sim.phase)
				return true
			if not cast_done and el > 18000:
				print("CLIENT RESULT timeout phase=", inst.sim.phase,
					" side=", int(inst.sim.side))
				return true
	return false