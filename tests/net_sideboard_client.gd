extends SceneTree
## 联机备牌 + 重连探针（客机端）。
## 验证：
##   1) 客机也能打开自己那侧的备牌窗（读房主推来的 opp_deck/opp_sideboard）
##   2) 锁定后主牌列表走 set_side_deck 意图提交给房主
##   3) 中途断线后「自动重连」能接上，并收到最新快照继续打
## 用法：与 tests/net_sideboard_host.gd 同时跑。

const AppState := preload("res://scripts/AppState.gd")
const NetScript := preload("res://scripts/NetMatch.gd")

const PORT := 28811

var net: Node
var inst: Control
var phase := 0
var t0 := 0
var done_sb := false
var done_mull := false
var killed_once := false
var reported := false

func _initialize() -> void:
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
			print("CLIENT start=", net.start_client("127.0.0.1", PORT))
			phase = 1
		1:
			if net.connected:
				AppState.mode = "hotseat"
				AppState.pregame_pending = false
				var packed: PackedScene = load("res://scenes/Battle.tscn")
				inst = packed.instantiate()
				root.add_child(inst)
				print("CLIENT battle scene added")
				phase = 2
			elif el > 8000:
				print("CLIENT RESULT connect_failed")
				return true
		2:
			if inst != null and inst.sim != null and inst.sb_panel != null \
					and inst.sb_panel.visible and not done_sb:
				done_sb = true
				print("CLIENT sideboard open · main=", inst.sb_main.size(),
					" side=", inst.sb_side.size())
				# 客机换一张：备 → 主，再主 → 备。
				# 两种顺序都行：备牌满 10 张时也允许先「主→备」到 11，
				# 只有 _sb_lock 才要求主牌 39、备牌 ≤10。
				var m: String = String(inst.sb_main[0])
				var sd: String = String(inst.sb_side[0])
				inst._sb_move_side(sd)
				inst._sb_move_main(m)
				print("CLIENT swapped in=", sd, " out=", m, " main=", inst.sb_main.size())
				inst._sb_lock()
				print("CLIENT locked · net_sb_done=", inst._net_sb_done)
			if inst != null and inst.sim != null and bool(inst.sim.hand_dealt):
				phase = 3
				t0 = Time.get_ticks_msec()
			elif el > 20000:
				print("CLIENT RESULT timeout phase=",
					inst.sim.phase if inst.sim != null else "null")
				return true
		3:
			if not done_mull:
				done_mull = true
				print("CLIENT skip mulligan")
				inst._skip_mulligan()
			# 进 MAIN 后故意断线一次，验证自动重连。
			if not killed_once and String(inst.sim.phase) == "MAIN" and el > 1500:
				killed_once = true
				print("CLIENT force disconnect · my_side=", net.my_side)
				net._shutdown_peer()
				phase = 4
				t0 = Time.get_ticks_msec()
			if el > 12000:
				print("CLIENT RESULT stuck phase=", inst.sim.phase)
				return true
		4:
			if el % 3000 < 40:
				print("CLIENT waiting reconnect · el=", el, " connected=", net.connected,
					" at_ms=", inst._net_retry_at_ms, " count=", inst._net_retry_count,
					" bar=", inst._net_retry_bar != null and inst._net_retry_bar.visible)
			if net.connected:
				print("CLIENT reconnected · connected=", net.connected,
					" retry_count=", inst._net_retry_count)
				phase = 5
				t0 = Time.get_ticks_msec()
			elif el > 15000:
				print("CLIENT RESULT reconnect_failed")
				return true
		5:
			if el > 3500 and not reported:
				reported = true
				print("CLIENT RESULT phase=", inst.sim.phase,
					" turn=", int(inst.sim.turn), " side=", int(inst.sim.side),
					" connected=", net.connected,
					" hand=", (inst.sim.ps[1]["hand"] as Array).size(),
					" my_mana=", int(inst.sim.ps[1]["mana"]))
				print("CLIENT S1 cids=", JSON.stringify(
					(inst.sim.ps[1]["deck"] as Array) + (inst.sim.ps[1]["hand"] as Array)))
				return true
	return false
