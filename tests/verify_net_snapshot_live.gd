extends SceneTree
## 联机快照「带瞬态」回归：
##   1) 普通快照（存档/战报）不得包含瞬态/待决（回放要干净）
##   2) capture_snapshot(true) 必须带上 pending_* / spell_chain / lines
##   3) restore_snapshot(st, true) 必须还原它们（客机重连能看到响应窗/对决）
##   4) restore_snapshot(st) 必须清掉它们（回放口径不变）
## godot --headless --path . --script res://tests/verify_net_snapshot_live.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

var passc: int = 0
var fails: Array = []


func check(c: bool, m: String) -> void:
	if c:
		passc += 1
	else:
		fails.append(m)
		print("FAIL ", m)


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261126)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ui_reactions = true
	s.in_start_phase = false
	return s


func _initialize() -> void:
	var s: Variant = mk()

	# --- 1) 普通快照：不含瞬态
	s.pending_counter = {"actor": 1, "phase": "closed", "opts": []}
	s.spell_chain = [{"cid": "ogn-175-298", "side": 0, "resolving": false}]
	s.log_line("测试行", "sys")
	var plain: Dictionary = s.capture_snapshot()
	check(not plain.has("pending_counter"), "普通快照不应包含 pending_counter")
	check(not plain.has("spell_chain"), "普通快照不应包含 spell_chain")
	check(not plain.has("lines"), "普通快照不应包含 lines")
	check(plain.has("ps") and plain.has("turn"), "普通快照仍应包含主状态")

	# --- 2) 联机快照：必须带上
	var live: Dictionary = s.capture_snapshot(true)
	check(live.has("pending_counter"), "联机快照应包含 pending_counter")
	check(live.has("spell_chain"), "联机快照应包含 spell_chain")
	check(live.has("lines"), "联机快照应包含 lines")
	check(live.has("pending_discard") and live.has("pending_target"),
		"联机快照应包含其余 pending_*")
	check(String((live["pending_counter"] as Dictionary).get("phase", "")) == "closed",
		"pending_counter 内容应被深拷贝保留")

	# --- 3) keep_live 还原
	s.pending_counter = {}
	s.spell_chain = []
	s.restore_snapshot(live, true)
	check(int((s.pending_counter as Dictionary).get("actor", -1)) == 1,
		"keep_live 还原后 pending_counter 应恢复")
	check((s.spell_chain as Array).size() == 1, "keep_live 还原后 spell_chain 应恢复")
	check((s.lines as Array).size() > 0, "keep_live 还原后 lines 应恢复")

	# --- 4) 普通还原：清空瞬态
	s.restore_snapshot(plain)
	check((s.pending_counter as Dictionary).is_empty(),
		"普通还原应清空 pending_counter（回放口径不变）")
	check((s.spell_chain as Array).is_empty(), "普通还原应清空 spell_chain")

	# --- 5) 普通还原也不能被快照里的瞬态污染（即使传了 live 快照）
	s.restore_snapshot(live)
	check((s.pending_counter as Dictionary).is_empty(),
		"未开 keep_live 时，快照里的 pending_counter 必须被忽略")

	if fails.is_empty():
		print("NET_SNAPSHOT_LIVE PASS %d/%d" % [passc, passc])
	else:
		print("NET_SNAPSHOT_LIVE FAIL pass=%d fail=%d" % [passc, fails.size()])
	quit()
