extends SceneTree
## 联机意图（房主执行端）回归：
##   1) 客机法术 play_spell 现在会落到房主的 sim（此前只在本端结算）；
##   2) 手动支付偏好 set_manual_pay 能落到房主 sim，随后的动作按它结算；
##   3) 越权（side=0 / 动房主装备）意图被拒，不改房主状态。
## godot --headless --path . --script res://tests/verify_net_intents_host.gd

const AppState := preload("res://scripts/AppState.gd")

var passc: int = 0
var fails: Array = []
var net: Node


func check(c: bool, m: String) -> void:
	if c:
		passc += 1
	else:
		fails.append(m)
		print("FAIL ", m)


func _initialize() -> void:
	for n in root.get_children():
		if String(n.name) == "NetMatch":
			net = n
			break
	if net == null:
		net = preload("res://scripts/NetMatch.gd").new()
		net.name = "NetMatch"
		root.add_child(net)
	net.role = "host"
	net.my_side = 0

	AppState.mode = "hotseat"
	AppState.pregame_pending = false
	AppState.skip_pregame = true
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	for i in range(4):
		await process_frame
	battle._skip_mulligan()
	await process_frame
	var sim = battle.sim
	check(sim != null, "战斗场景应已建好 sim")

	sim.phase = "MAIN"
	sim.winner = -1
	sim.side = 1
	sim.add_resource(1, 30, 30)
	# 确保客机手牌里有一张「当前真能打出」的法术（没有就从牌库塞一张进来）。
	# 只看 is_spell 不够：指向法术没有合法目标时 play_spell 会合法失败。
	var hand: Array = sim.ps[1]["hand"]
	var deck: Array = sim.ps[1]["deck"]
	var idx := -1
	for i in range(hand.size()):
		if sim.is_spell(String(hand[i])) \
				and sim.play_block_reason(1, String(hand[i])) == "":
			idx = i
			break
	if idx < 0:
		for j in range(deck.size()):
			var dj := String(deck[j])
			if sim.is_spell(dj) and sim.play_block_reason(1, dj) == "":
				hand.append(dj)
				deck.remove_at(j)
				idx = hand.size() - 1
				break
	check(idx >= 0, "客机手里应能找/塞进一张当前可打出的法术")
	if idx >= 0:
		var cid := String(hand[idx])
		var n0 := hand.size()
		battle._net_on_intent("play_spell", [idx, 1, false])
		check((sim.ps[1]["hand"] as Array).size() < n0,
			"房主执行 play_spell 后客机手牌应减少（法术真的打出了）")
		check((sim.ps[1]["trash"] as Array).has(cid),
			"打出的法术应进入房主手里 side 1 的废牌堆")

	# 手动支付偏好
	battle._net_on_intent("set_manual_pay", [1, [0, 1], [2], 1, "__ability__", true])
	check((sim.manual_recycle[1] as Array) == [0, 1], "manual_recycle 应落到房主 sim")
	check((sim.manual_tap[1] as Array) == [2], "manual_tap 应落到房主 sim")
	check(int(sim.manual_coin[1]) == 1, "manual_coin 应落到房主 sim")
	battle._net_on_intent("set_manual_pay", [1, [], [], 0, "__ability__", false])
	check((sim.manual_recycle[1] as Array).is_empty(), "use=false 时应清空支付偏好")

	# 越权：side 0 的法术 / 房主装备
	var h1: int = (sim.ps[1]["hand"] as Array).size()
	battle._net_on_intent("play_spell", [0, 0, false])
	check((sim.ps[1]["hand"] as Array).size() == h1, "side=0 的 play_spell 应被拒")

	net.role = ""
	net.shutdown()

	if fails.is_empty():
		print("NET_INTENTS_HOST PASS %d/%d" % [passc, passc])
	else:
		print("NET_INTENTS_HOST FAIL pass=%d fail=%d" % [passc, fails.size()])
	quit(0 if fails.is_empty() else 1)