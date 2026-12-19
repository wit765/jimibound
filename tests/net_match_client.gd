extends SceneTree
## 联机真实对局探针（客机端）：连上房主 → 进 Battle.tscn → 等房主推来
## bundle/setup/快照 → 建显示壳 → 调度确认走网络 → 看对局是否推进到 MAIN。
## 用法：与 tests/net_match_host.gd 同时跑。

const AppState := preload("res://scripts/AppState.gd")
const NetScript := preload("res://scripts/NetMatch.gd")
const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

var net: Node
var inst: Control
var phase := 0
var t0 := 0
var skipped := false
var sb_skipped := false
var ended := false
var report_asked := false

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
			var prt := int(OS.get_environment("NET_PORT"))
			if prt <= 0 or OS.get_environment("NET_PORT") == "":
				prt = 28800
			print("CLIENT start=", net.start_client("127.0.0.1", prt,
				OS.get_environment("NET_TRANSPORT")), " transport=", net.transport,
				" port=", prt)
			phase = 1
		1:
			if net.connected:
				AppState.mode = "hotseat"
				AppState.pregame_pending = false
				_apply_test_deck()
				var packed: PackedScene = load("res://scenes/Battle.tscn")
				inst = packed.instantiate()
				root.add_child(inst)
				print("CLIENT battle scene added (waiting for host data)")
				phase = 2
			elif el > 8000:
				print("CLIENT RESULT connect_failed")
				return true
		2:
			if inst.sim != null:
				print("CLIENT shell ready · phase=", inst.sim.phase,
					" my_hand=", (inst.sim.ps[1]["hand"] as Array).size(),
					" opp_hand=", (inst.sim.ps[0]["hand"] as Array).size())
				phase = 3
			elif el > 12000:
				print("CLIENT RESULT no_shell (host never sent match_start)")
				return true
		3:
			# 自建卡组会弹备牌窗（热座口径），无头探针直接点「跳过备牌调整」。
			if not sb_skipped and el > 1500 and inst.sb_panel != null \
					and inst.sb_panel.visible:
				sb_skipped = true
				print("CLIENT skip sideboard · sb_side=", int(inst.sb_side_idx))
				inst._sb_skip()
			# 房主发牌（hand_dealt）后才有手牌可调度；备牌阶段先等。
			if not skipped and String(inst.sim.phase) == "MULLIGAN" and el > 1200 \
					and bool(inst.sim.hand_dealt):
				skipped = true
				print("CLIENT skip mulligan · net_sb_done=", inst._net_sb_done)
				inst._skip_mulligan()
			if not ended and String(inst.sim.phase) == "MAIN" and el > 5000:
				ended = true
				print("CLIENT call end_turn · before turn=", int(inst.sim.turn),
					" side=", int(inst.sim.side))
				inst._end_turn_pressed()
			if not report_asked and String(inst.sim.phase) == "MAIN" and el > 7000:
				report_asked = true
				print("CLIENT request report · side=", int(inst.sim.side))
				inst._export_report()
			if el > 18000:
				var ph := String(inst.sim.phase)
				print("CLIENT RESULT phase=", ph, " turn=", int(inst.sim.turn),
					" side=", int(inst.sim.side),
					" hand=", (inst.sim.ps[1]["hand"] as Array).size(),
					" hero_slot=", String(inst.sim.hero_for_side(1).get("id", "")))
				print("CLIENT TURN=", int(inst.sim.turn), " rng=", int(inst.sim.rng.state))
				print("CLIENT H0=", str(inst.sim.ps[0]["hand"]))
				print("CLIENT H1=", str(inst.sim.ps[1]["hand"]))
				print("CLIENT DECK0=", (inst.sim.ps[0]["deck"] as Array).size(),
					" DECK1=", (inst.sim.ps[1]["deck"] as Array).size())
				print("CLIENT LEG=", str(inst.sim.legend_name_side),
					" CD0=", (inst.sim.custom_player_deck as Array).size(),
					" CD1=", (inst.sim.custom_opp_deck as Array).size())
				return true
	return false


## 可选：NET_DECK=a/b 给两个客户端各配一套不同传奇的卡组，验证服务器按 side 落座。
func _apply_test_deck() -> void:
	var tag := OS.get_environment("NET_DECK")
	if tag == "":
		return
	var base: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var lid := String(DeckStore.default_legend_id(base))
	if tag == "b":
		for lg in DeckStore.legends(base):
			var x := String((lg as Dictionary).get("id", ""))
			if x != "" and x != lid:
				lid = x
				break
	var d: Array = DeckStore.auto_deck(base, lid, "wild")
	AppState.use_custom = true
	AppState.deck = d
	AppState.runes = DeckStore.auto_runes(base, d, lid)
	AppState.legend_id = lid
	AppState.hero_id = ""
	AppState.deck_name = "测试卡组 " + tag.to_upper()
	AppState.format = "wild"
	AppState.pool_id = DeckStore.ALL_POOL
	print("CLIENT deck tag=", tag, " legend=", lid, " size=", d.size())
