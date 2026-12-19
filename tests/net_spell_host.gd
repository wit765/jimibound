extends SceneTree
## 联机法术探针（房主端）：客机用法术 → 房主执行 → 客机收到快照。
## 与 tests/net_spell_client.gd 同时跑。
##   godot --headless --path . --script res://tests/net_spell_host.gd
##   godot --headless --path . --script res://tests/net_spell_client.gd

const AppState := preload("res://scripts/AppState.gd")
const PORT := 28814

var net: Node
var inst: Control
var phase := 0
var t0 := 0
var skipped_sb := false
var skipped_mull := false
var forced := false
var hand_before := 0
var trash_before := 0
var forced_cid := ""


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
			phase = 1
		1:
			if inst.sim == null:
				return false
			if not skipped_sb and inst.sb_panel != null and inst.sb_panel.visible:
				skipped_sb = true
				print("HOST skip sideboard")
				inst._sb_skip()
			if not skipped_mull and bool(inst.sim.hand_dealt) \
					and String(inst.sim.phase) == "MULLIGAN":
				skipped_mull = true
				print("HOST skip mulligan")
				inst._skip_mulligan()
			if not forced and String(inst.sim.phase) == "MAIN" and net.connected:
				forced = true
				inst.sim.side = 1
				inst.sim.add_resource(1, 30, 30)
				var hand: Array = inst.sim.ps[1]["hand"]
				var deck: Array = inst.sim.ps[1]["deck"]
				for c2 in hand:
					if inst.sim.is_spell(String(c2)) \
							and inst.sim.play_block_reason(1, String(c2)) == "":
						forced_cid = String(c2)
						break
				if forced_cid == "":
					for j in range(deck.size()):
						var dj := String(deck[j])
						if inst.sim.is_spell(dj) and inst.sim.play_block_reason(1, dj) == "":
							forced_cid = dj
							hand.append(dj)
							deck.remove_at(j)
							break
				hand_before = hand.size()
				trash_before = (inst.sim.ps[1]["trash"] as Array).size()
				print("HOST forced side=1 cid=", forced_cid, " hand=", hand_before)
				inst._net_push_now()
			if forced and (el > 800):
				var hand_n: int = (inst.sim.ps[1]["hand"] as Array).size()
				var trash_n: int = (inst.sim.ps[1]["trash"] as Array).size()
				var applied: bool = hand_n < hand_before or trash_n > trash_before
				if applied or el > 16000:
					print("HOST RESULT applied=", applied, " hand=", hand_n,
						"/", hand_before, " trash=", trash_n, "/", trash_before,
						" phase=", inst.sim.phase)
					return true
	return false