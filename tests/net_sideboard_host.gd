extends SceneTree
## 联机备牌 + 重连探针（房主端）。
## 验证：
##   1) 房主侧换备（主牌↔备牌互换 → 锁定）能改到真牌库
##   2) 房主锁完后不自己发牌，要等客机那侧也提交（__sb_skip 或 set_side_deck）
##   3) 客机提交的主牌列表能落到房主手里的 side 1 牌库
## 用法：与 tests/net_sideboard_client.gd 同时跑。

const AppState := preload("res://scripts/AppState.gd")
const NetScript := preload("res://scripts/NetMatch.gd")

const PORT := 28811

var net: Node
var inst: Control
var probe: Control
var phase := 0
var t0 := 0
var deck_template: Array = []
var side_pick := ""
var main_pick := ""
var done_sb := false
var done_mull := false
var reported := false
var rejoin_count := 0

func _initialize() -> void:
	net = root.get_node_or_null("NetMatch")
	if net == null:
		net = NetScript.new()
		net.name = "NetMatch"
		root.add_child(net)
	AppState.mode = "AI"
	AppState.pregame_pending = false
	AppState.skip_pregame = true


func _process(_d: float) -> bool:
	var el := Time.get_ticks_msec() - t0
	match phase:
		0:
			# 先用一局普通 AI 对局当「探针」，拿到预构筑主牌（39 张）和卡池。
			t0 = Time.get_ticks_msec()
			var packed: PackedScene = load("res://scenes/Battle.tscn")
			probe = packed.instantiate()
			root.add_child(probe)
			phase = 1
		1:
			if probe != null and probe.sim != null:
				deck_template = (probe.sim.deck_template as Array).duplicate()
				var pool: Dictionary = probe.sim.cards
				var in_deck := {}
				for c in deck_template:
					in_deck[String(c)] = true
				for k in pool.keys():
					if not in_deck.has(String(k)):
						side_pick = String(k)
						break
				main_pick = String(deck_template[0])
				# 备牌必须真的能「换进来」：主牌里同名 0 张才安全。
				probe.queue_free()
				probe = null
				print("HOST probe deck=", deck_template.size(), " side_pick=", side_pick,
					" main_pick=", main_pick)
				_setup_and_start()
				phase = 2
		2:
			if not done_sb and inst != null and inst.sb_panel != null \
					and inst.sb_panel.visible:
				done_sb = true
				print("HOST sideboard open · main=", inst.sb_main.size(),
					" side=", inst.sb_side.size())
				# 真换一张：主 → 备，备 → 主（保持 39）
				inst._sb_move_main(main_pick)
				inst._sb_move_side(side_pick)
				print("HOST swapped · main=", inst.sb_main.size(),
					" side=", inst.sb_side.size())
				inst._sb_lock()
				print("HOST locked · net_sb_done=", inst._net_sb_done)
			if el > 20000:
				print("HOST RESULT timeout phase=", inst.sim.phase if inst.sim != null else "null")
				return true
			if inst != null and inst.sim != null and bool(inst.sim.hand_dealt):
				phase = 3
		3:
			if not done_mull:
				done_mull = true
				print("HOST skip mulligan · net_sb_done=", inst._net_sb_done)
				inst._skip_mulligan()
			if String(inst.sim.phase) == "MAIN" and not reported:
				reported = true
				_report()
			# 不立刻退出：客机会故意断线一次，房主要活着才测得出自动重连。
			if el > 30000:
				print("HOST RESULT final phase=", inst.sim.phase,
					" connected=", net.connected, " rejoin=", rejoin_count)
				return true
	return false


func _setup_and_start() -> void:
	AppState.use_custom = true
	AppState.deck = deck_template.duplicate()
	AppState.sideboard = [side_pick]
	# 客机那侧也要有备牌可换，才能覆盖「客机 set_side_deck 落到房主」这条路径。
	var f := FileAccess.open("res://data/seed_decks.json", FileAccess.READ)
	var rows: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var rec: Dictionary = {}
	for r in (rows.get("ALL", []) as Array):
		if (r.get("sideboard", []) as Array).size() >= 2 \
				and (r.get("deck", []) as Array).size() == 39:
			rec = r
			break
	if not rec.is_empty():
		AppState.opp_deck = (rec.get("deck", []) as Array).duplicate()
		AppState.opp_sideboard = (rec.get("sideboard", []) as Array).duplicate()
		print("HOST opp deck=", AppState.opp_deck.size(),
			" opp side=", AppState.opp_sideboard.size())
	AppState.mode = "hotseat"
	print("HOST start=", net.start_host(PORT), " ip=", net.local_ip())
	net.peer_joined.connect(func() -> void:
		rejoin_count += 1
		print("HOST peer_joined #", rejoin_count, " connected=", net.connected))
	net.peer_left.connect(func() -> void:
		print("HOST peer_left connected=", net.connected)
		# 对方离线期间房主照常推进一回合：重连后客机必须能收到最新快照追平。
		if inst != null and inst.sim != null and String(inst.sim.phase) == "MAIN":
			print("HOST advance while peer offline · before side=", int(inst.sim.side))
			inst._end_turn_pressed()
			print("HOST advance done · after side=", int(inst.sim.side)))
	var packed2: PackedScene = load("res://scenes/Battle.tscn")
	inst = packed2.instantiate()
	root.add_child(inst)


func _report() -> void:
	var s0: Array = []
	if inst.sim.ps[0]["deck"] is Array:
		s0 = (inst.sim.ps[0]["deck"] as Array) + (inst.sim.ps[0]["hand"] as Array)
	var s1: Array = (inst.sim.ps[1]["deck"] as Array) + (inst.sim.ps[1]["hand"] as Array)
	print("HOST phase=", inst.sim.phase, " hand_dealt=", bool(inst.sim.hand_dealt))
	print("HOST S0 has_swapped_in=", s0.has(side_pick), " has_swapped_out=", s0.has(main_pick))
	print("HOST S1 deck_after=", (inst.sim.ps[1]["deck"] as Array).size(),
		" hand=", (inst.sim.ps[1]["hand"] as Array).size())
	print("HOST S1 cids=", JSON.stringify(s1))
