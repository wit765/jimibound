extends SceneTree
## 联机真实对局探针（房主端）：起 ENet 房 + 建真实 Battle.tscn，验证
##   1) 客机连上后收到 bundle/setup/快照
##   2) 调度确认能通过网络往返，对局推进到 MAIN
## 用法：与 tests/net_match_client.gd 同时跑。

const AppState := preload("res://scripts/AppState.gd")
const NetScript := preload("res://scripts/NetMatch.gd")

var net: Node
var inst: Control
var phase := 0
var t0 := 0
var skipped := false

func _initialize() -> void:
	# autoload 在 --script 模式下也会实例化（只是全局名不进编译期作用域），
	# 所以这里直接取 /root/NetMatch，绝不能再 new 一个（会因重名被改名成 @Node@N）。
	net = root.get_node_or_null("NetMatch")
	if net == null:
		net = NetScript.new()
		net.name = "NetMatch"
		root.add_child(net)


func _process(_d: float) -> bool:
	var el := Time.get_ticks_msec() - t0
	match phase:
		0:
			t0 = Time.get_ticks_msec()
			print("HOST start=", net.start_host(28800, "", OS.get_environment("NET_TRANSPORT")),
				" ip=", net.local_ip(), " transport=", net.transport)
			phase = 1
		1:
			AppState.mode = "hotseat"
			AppState.pregame_pending = false
			AppState.skip_pregame = true
			var packed: PackedScene = load("res://scenes/Battle.tscn")
			inst = packed.instantiate()
			root.add_child(inst)
			print("HOST battle scene added")
			phase = 2
		2:
			if el > 2000:
				print("HOST sim phase=", inst.sim.phase if inst.sim != null else "null")
				phase = 3
		3:
			# 联机现在有备牌阶段：必须等两侧备牌都提交、房主发完牌再调度。
			if not skipped and net.connected and el > 1000 \
					and inst.sim != null and bool(inst.sim.hand_dealt):
				skipped = true
				print("HOST skip mulligan · net_sb_done=", inst._net_sb_done)
				inst._skip_mulligan()
			if el > 17000:
				var ph := String(inst.sim.phase) if inst.sim != null else "null"
				var side := int(inst.sim.side) if inst.sim != null else -1
				print("HOST RESULT connected=", net.connected, " phase=", ph, " side=", side)
				if inst.sim != null:
					print("HOST TURN=", int(inst.sim.turn), " rng=", int(inst.sim.rng.state))
					print("HOST H0=", str(inst.sim.ps[0]["hand"]))
					print("HOST H1=", str(inst.sim.ps[1]["hand"]))
					print("HOST DECK0=", (inst.sim.ps[0]["deck"] as Array).size(),
						" DECK1=", (inst.sim.ps[1]["deck"] as Array).size())
				return true
	return false
