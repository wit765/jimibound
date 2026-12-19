extends Node
## 专用服务器对局：唯一权威 BattleSim，两个客户端都只是显示壳。
##
## 与局域网「房主权威」共用同一套意图白名单 / 归属校验（NetRules.gd）与快照推送；
## 区别只有两点：
##   1. 服务器没有本地玩家，side 由 peer 连接顺序分配（0/1）；
##   2. 服务器同时给两侧推快照，自己从不渲染 UI。

const NetRules := preload("res://scripts/NetRules.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const SIM := preload("res://scripts/BattleSim.gd")
const Report := preload("res://scripts/MatchReport.gd")

## 服务器房间状态变化（连接 / 准备 / 开局 / 终局 / 重赛）；控制台据此刷新。
signal room_changed(state: Dictionary)
## 一行服务器日志；控制台和 headless 入口都接这个。
signal log_line(line: String)

var net: Node = null
## 本 MatchServer 负责的桌号（"1".."N"）；多桌共用一个 NetMatch。
var table_id := "1"
var sim: Variant = null
var bundle: Dictionary = {}
var setup: Dictionary = {}
var seed_value := 0
## 双方各自提交的卡组配置（side 0/1）；缺省 = 卡池预构筑。
var _cfg := {0: {}, 1: {}}
## 客户端场景已就绪（send_ready），可以收开局数据。
var _loaded := [false, false]
## 玩家显式点了「准备」。双方都准备才开局。
var _ready := [false, false]
## 对局结束后双方的重赛投票。
var _rematch_vote := [false, false]
var _rematch_round := 0
var _awaiting_rematch := false
var _started := false
var _deck_names := ["", ""]
var _selector := {}

var _sb_done := [false, false]
var _dirty := false
var _push_queued := false
var _log_cb: Callable = Callable()

## 战报：逐帧快照 + 服务器侧导出。
var _snapshots: Array = []
var _snap_sig := ""
var _last_log_index := 0
var _last_fx_seq := 0
var _report_exported := false


func attach(n: Node, log_cb: Callable = Callable()) -> void:
	net = n
	_log_cb = log_cb
	if net.peer_side_assigned.is_connected(_on_peer_side):
		return
	net.peer_side_assigned.connect(_on_peer_side)
	net.client_ready.connect(_on_client_ready)
	net.intent_from_received.connect(_on_intent)
	net.join_config_received.connect(_on_join_config)
	net.report_requested_from.connect(_on_report_request)
	net.peer_left_from.connect(_on_peer_left_from)
	net.rematch_requested_from.connect(_on_rematch_request)
	_log("桌 %s 已就绪，等待双方入场…双方点「准备」后自动开局。" % table_id)


## 双方都 ready 后才建局：每侧使用自己提交的卡组 / 符文 / 传奇 / 战场。
func _build_sim() -> void:
	if _started:
		return
	if net != null:
		net.set_table_open(table_id, false)
	_awaiting_rematch = false
	_rematch_vote = [false, false]
	_rematch_round = maxi(_rematch_round, 0)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var c0: Dictionary = _cfg.get(0, {})
	var c1: Dictionary = _cfg.get(1, {})
	var f0 := String(c0.get("format", "wild"))
	var f1 := String(c1.get("format", "wild"))
	var fmt := "normal" if (f0 == "normal" and f1 == "normal") else "wild"

	var lid0 := String(c0.get("legend_id", ""))
	if lid0 == "":
		lid0 = DeckStore.default_legend_id(base)
	var lid1 := String(c1.get("legend_id", ""))
	if lid1 == "":
		lid1 = DeckStore.default_legend_id(base)
	var d0: Array = []
	var d1: Array = []
	if bool(c0.get("use_custom", true)):
		d0 = (c0.get("deck", []) as Array).duplicate()
	if bool(c1.get("use_custom", true)):
		d1 = (c1.get("deck", []) as Array).duplicate()

	# side 0 的身份（传奇/英雄/格式）由 bundle 决定；side 1 走 custom.opp_*。
	bundle = DeckStore.legend_bundle(base, lid0, String(c0.get("hero_id", "")), fmt)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	seed_value = int(rng.randi())
	var first_side := int(rng.randi_range(0, 1))
	setup = {
		"mode": "hotseat", "format": fmt, "defer_deal": true,
		"first_side": first_side,
	}
	if not d0.is_empty():
		setup["deck"] = d0
		var sb0: Array = (c0.get("sideboard", []) as Array).duplicate()
		if not sb0.is_empty():
			setup["sideboard"] = sb0
		var runes0: Array = (c0.get("runes", []) as Array).duplicate(true)
		if runes0.is_empty():
			runes0 = DeckStore.auto_runes(base, d0, lid0)
		if not runes0.is_empty():
			setup["runes"] = runes0
	var bf0: Array = (c0.get("battlefields", []) as Array).duplicate()
	if not bf0.is_empty():
		setup["battlefields"] = bf0

	if not d1.is_empty():
		setup["opp_deck"] = d1
		var sb1: Array = (c1.get("sideboard", []) as Array).duplicate()
		if not sb1.is_empty():
			setup["opp_sideboard"] = sb1
		var runes1: Array = (c1.get("runes", []) as Array).duplicate(true)
		if runes1.is_empty():
			runes1 = DeckStore.auto_runes(base, d1, lid1)
		if not runes1.is_empty():
			setup["opp_runes"] = runes1
	var lg1: Dictionary = DeckStore.legend_by_id(base, lid1)
	if not lg1.is_empty():
		setup["opp_legend"] = String(lg1.get("name", ""))
		setup["opp_legend_id"] = lid1
		setup["opp_legend_effect"] = String(lg1.get("effect_id", ""))
	var hero1 := String(c1.get("hero_id", ""))
	if hero1 != "":
		setup["opp_hero_id"] = hero1
	var bf1: Array = (c1.get("battlefields", []) as Array).duplicate()
	if not bf1.is_empty():
		setup["opp_battlefields"] = bf1

	_selector = {
		"pool_id": "ALL", "format": fmt, "use_custom": true,
		"legend_id": lid0, "hero_id": String(c0.get("hero_id", "")),
	}
	_deck_names = [String(c0.get("deck_name", "")), String(c1.get("deck_name", ""))]

	sim = SIM.new(bundle, seed_value, setup)
	# 与 BattleScreen 的联机壳保持一致：待决窗口（响应/选目标/伤害分配）要进快照。
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	sim.damage_assign_ui = true
	sim.damage_assign_hotseat = true
	if not sim.changed.is_connected(_mark_dirty):
		sim.changed.connect(_mark_dirty)
	_started = true
	_snapshots.clear()
	_snap_sig = ""
	_last_log_index = 0
	_last_fx_seq = 0
	_report_exported = false
	_record_snapshot("开局")
	_log("权威模拟已建好 · seed=%d · 先手=玩家 %d · 格式=%s" %
		[seed_value, first_side + 1, fmt])
	_log("卡组：玩家 1 = %s（%d 张） · 玩家 2 = %s（%d 张）" % [
		_name_or_default(_deck_names[0]), d0.size(),
		_name_or_default(_deck_names[1]), d1.size()])


# ---------------------------------------------------------------- 连接 / 大厅

func _mine(pid: int) -> bool:
	return net != null and String(net.table_of_peer(int(pid))) == table_id


func _on_peer_side(pid: int, side: int) -> void:
	if not _mine(pid):
		return
	_log("玩家 %d 入场（peer %d）" % [side + 1, pid])
	_broadcast_room()


## 客户端场景就绪：大厅里只记「已加载」；双方都准备才建局。
## 已开局时补发开局数据 + 当前快照（断线重连走这里）。
func _on_client_ready(pid: int) -> void:
	if not _mine(pid):
		return
	var side: int = int(net.side_of_peer(pid))
	if side < 0:
		return
	_loaded[side] = true
	# 重赛时双方复用原座位和卡组，场景一就绪就算准备（不需要再点一次）。
	if _awaiting_rematch:
		_ready[side] = true
	_log("客户端就绪 peer=%d side=%d" % [pid, side])
	if _started:
		_send_start_to(pid)
		_broadcast_room()
		return
	_maybe_start()
	_broadcast_room()


## 客户端提交自己这侧的卡组配置。对局已开始时忽略（重连不能改牌）。
func _on_join_config(pid: int, payload: Dictionary) -> void:
	if not _mine(pid):
		return
	var side: int = int(net.side_of_peer(pid))
	if side < 0:
		return
	if _started:
		_log("忽略迟到的卡组提交（side=%d，对局已开始）" % side)
		return
	_cfg[side] = payload.duplicate(true)
	_deck_names[side] = String(payload.get("deck_name", ""))
	_log("收到玩家 %d 卡组：%s（%d 张）" % [
		side + 1, _name_or_default(String(payload.get("deck_name", ""))),
		(payload.get("deck", []) as Array).size()])
	if _awaiting_rematch:
		_ready[side] = true
	_maybe_start()
	_broadcast_room()


func _send_start_to(pid: int) -> void:
	net.send_match_start_to(pid, bundle, setup, seed_value)
	net.send_state_to(pid, sim.capture_snapshot(true), _meta())


func _on_peer_left_from(pid: int) -> void:
	if not _mine(pid):
		return
	var side: int = int(net.side_of_peer(pid))
	if side >= 0:
		_loaded[side] = false
		_ready[side] = false
		_rematch_vote[side] = false
		if not _started and not _awaiting_rematch:
			_cfg[side] = {}
			_deck_names[side] = ""
			_log("玩家 %d 在开局前离开" % (side + 1))
		else:
			_log("玩家 %d 断开；对局保留，重连后按快照续上" % (side + 1))
	_broadcast_room()


## 双方都已加载且都已准备 → 建局。
func _maybe_start() -> void:
	if _started:
		return
	if not (_loaded[0] and _loaded[1] and _ready[0] and _ready[1]):
		return
	_build_sim()
	for p in net.table_peer_ids(table_id):
		_send_start_to(int(p))
	_broadcast_room()


## 控制台「强制开始」：跳过准备按钮，但仍要求双方客户端场景已就绪。
## 返回 false = 还有一方没进对局场景。
func force_start() -> bool:
	if _started:
		return true
	if not (_loaded[0] and _loaded[1]):
		_log("强制开始失败：还有玩家没进入对局场景")
		return false
	_ready = [true, true]
	_maybe_start()
	return _started


func reset_ready(side: int = -1) -> void:
	if _started:
		return
	# 重赛阶段「场景就绪 = 已准备」是自动的，清掉会让双方卡在等待。
	if _awaiting_rematch:
		_log("重赛准备阶段不能取消准备")
		return
	if side < 0:
		_ready = [false, false]
	else:
		_ready[clampi(side, 0, 1)] = false
	_broadcast_room()


func _set_ready(side: int, value: bool) -> void:
	if _started or side < 0 or side > 1:
		return
	if bool(_ready[side]) == value:
		return
	_ready[side] = value
	_log("玩家 %d %s" % [side + 1, "已准备" if value else "取消准备"])
	_maybe_start()
	_broadcast_room()


## 客户端 → 服务器：房间状态（座位 / 准备 / 进度）。控制台与客机 UI 共用。
func room_state() -> Dictionary:
	var sides: Array = []
	for s in [0, 1]:
		var cfg: Dictionary = _cfg.get(s, {})
		var d: Array = cfg.get("deck", []) as Array
		sides.append({
			"side": s,
			"pid": int(net.table_peer_of_side(table_id, s)) if net != null else 0,
			"present": _present(s),
			"loaded": bool(_loaded[s]),
			"ready": bool(_ready[s]),
			"rematch_vote": bool(_rematch_vote[s]),
			"deck_name": String(_deck_names[s]),
			"legend_id": String(cfg.get("legend_id", "")),
			"hero_id": String(cfg.get("hero_id", "")),
			"format": String(cfg.get("format", "")),
			"deck_size": d.size(),
			"custom": bool(cfg.get("use_custom", true)) and not d.is_empty(),
			"hand_size": (sim.ps[s]["hand"] as Array).size() if sim != null else 0,
			"deck_left": (sim.ps[s]["deck"] as Array).size() if sim != null else 0,
		})
	var phase := "lobby"
	if _awaiting_rematch:
		phase = "rematch"
	elif _started and sim != null:
		phase = "ended" if int(sim.winner) != -1 else "playing"
	elif not (_present(0) and _present(1)):
		phase = "waiting"
	return {
		"table_id": table_id,
		"phase": phase,
		"started": _started,
		"awaiting_rematch": _awaiting_rematch,
		"turn": int(sim.turn) if sim != null else 0,
		"active_side": int(sim.side) if sim != null else 0,
		"winner": int(sim.winner) if sim != null else -1,
		"phase_raw": String(sim.phase) if sim != null else "",
		"scores": [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])] if sim != null else [0, 0],
		"seed": seed_value,
		"rematch_round": _rematch_round,
		"port": int(net.port) if net != null else 0,
		"transport": String(net.transport) if net != null else "ws",
		"sides": sides,
	}


func _present(side: int) -> bool:
	if net == null or side < 0 or side > 1:
		return false
	return int(net.table_peer_of_side(table_id, side)) > 1


func _broadcast_room() -> void:
	if net == null or not net.is_server():
		return
	var st := room_state()
	for pid in net.table_peer_ids(table_id):
		net.send_room_state_to(int(pid), st)
	room_changed.emit(st)


# ---------------------------------------------------------------- 意图

func _on_intent(pid: int, method: String, args: Array) -> void:
	if not _mine(pid):
		return
	var side: int = int(net.side_of_peer(pid))
	if side < 0:
		return
	# 大厅手势：准备 / 取消准备。必须在 sim 为空时也能处理。
	if method == "__ready":
		_set_ready(side, true if args.is_empty() else bool(args[0]))
		return
	if method == "__rematch":
		_on_rematch_request(pid)
		return
	if sim == null:
		_log("对局尚未开始，忽略意图 %s" % method)
		return
	if method == "__move":
		if not _move_ok(side, args):
			_reject(pid, method)
			return
		var moved: bool = sim.move_unit_loc(int(args[0]), String(args[3]))
		if not moved:
			moved = sim.move_unit(int(args[0]), int(args[1]), int(args[2]))
		if moved:
			sim.log_line("[服务器] 玩家 %d 移动单位 %d" % [side + 1, int(args[0])], "muted")
		_after()
		return
	if method == "__sb_skip":
		_sb_done[side] = true
		_maybe_deal()
		return
	if method == "set_side_deck":
		if not NetRules.side_ok(sim, side, method, args) or args.size() < 2 \
				or typeof(args[1]) != TYPE_ARRAY:
			_reject(pid, method)
			return
		sim.set_side_deck(side, args[1] as Array)
		_sb_done[side] = true
		_maybe_deal()
		return
	if method == "set_manual_pay":
		if not NetRules.side_ok(sim, side, method, args) or args.size() < 6 \
				or typeof(args[1]) != TYPE_ARRAY or typeof(args[2]) != TYPE_ARRAY:
			_reject(pid, method)
			return
		if bool(args[5]):
			sim.set_manual_recycle(side, args[1] as Array, String(args[4]))
			sim.set_manual_tap(side, args[2] as Array, String(args[4]))
			sim.set_manual_coin(side, int(args[3]), String(args[4]))
		else:
			sim.clear_manual_recycle(side)
		return
	if method == "set_ai_takeover":
		_log("AI 接管暂未在专用服务器启用（side=%d）" % int(args[0]) if args.size() > 0 else "AI 接管暂未启用")
		_push_now()
		return
	if method == "empower_unit" or method == "empower_gear":
		if not NetRules.side_ok(sim, side, method, args) or args.is_empty():
			_reject(pid, method)
			return
		var euid := int(args[0])
		if method == "empower_unit":
			var eu: Dictionary = sim.unit_by_id(euid)
			if eu.is_empty() or int(eu.get("side", -1)) != side:
				_reject(pid, method)
				return
			sim.do_empower(side, eu)
		else:
			var eg: Dictionary = {}
			for gg in (sim.gear[side] as Array):
				if int((gg as Dictionary).get("uid", -1)) == euid:
					eg = gg
					break
			if eg.is_empty():
				_reject(pid, method)
				return
			sim.do_empower(side, eg)
		_after()
		return
	if not NetRules.INTENT_WHITELIST.has(method):
		_reject(pid, method)
		return
	if not NetRules.side_ok(sim, side, method, args):
		_reject(pid, method)
		return
	var ok: Variant = sim.callv(method, args)
	sim.log_line("[服务器] 玩家 %d 执行 %s → %s" % [side + 1, method, str(ok)], "muted")
	_after()


func _move_ok(side: int, args: Array) -> bool:
	if args.size() < 4 or int(sim.side) != side:
		return false
	var u: Dictionary = sim.unit_by_id(int(args[0]))
	return not u.is_empty() and int(u.get("side", -1)) == side


func _after() -> void:
	_maybe_finish_mulligan()
	_push_now()


func _maybe_finish_mulligan() -> void:
	if String(sim.phase) != "MULLIGAN":
		return
	if bool(sim.mulligan_done[0]) and bool(sim.mulligan_done[1]):
		sim.finish_mulligan()
		_log("双方调度完成 · 进入 MAIN")


## 两侧备牌都处理完才发牌（与局域网房主同一口径）。
func _maybe_deal() -> void:
	if bool(sim.hand_dealt):
		return
	if not (bool(_sb_done[0]) and bool(_sb_done[1])):
		_log("等待对方完成备牌")
		return
	sim.deal_opening()
	_log("双方备牌完成 · 发牌进入调度")
	_push_now()


func _reject(pid: int, method: String) -> void:
	_log("拒绝越权/未知意图 peer=%d method=%s" % [pid, method])
	_push_now()


# ---------------------------------------------------------------- 重赛

func _on_rematch_request(pid: int) -> void:
	if not _mine(pid):
		return
	var side: int = int(net.side_of_peer(pid))
	if side < 0:
		return
	if sim == null or int(sim.winner) == -1:
		_log("玩家 %d 请求重赛被忽略：对局尚未结束" % (side + 1))
		return
	if _awaiting_rematch:
		return
	_rematch_vote[side] = true
	_log("玩家 %d 请求重赛（%d/2）" % [side + 1, int(_rematch_vote[0]) + int(_rematch_vote[1])])
	if _rematch_vote[0] and _rematch_vote[1]:
		_begin_rematch()
	else:
		_broadcast_room()


## 控制台「立即重赛」：不等双方投票。
func force_rematch() -> bool:
	if sim == null or int(sim.winner) == -1 or _awaiting_rematch:
		return false
	_rematch_vote = [true, true]
	_begin_rematch()
	return true


## 保留座位与卡组，重置为「等待双方重新就绪」；客户端会收到 rematch_starting 并重开对局场景。
func _begin_rematch() -> void:
	if _awaiting_rematch:
		return
	_awaiting_rematch = true
	_started = false
	_rematch_round += 1
	_loaded = [false, false]
	_ready = [false, false]
	_sb_done = [false, false]
	_snapshots.clear()
	_snap_sig = ""
	_last_log_index = 0
	_last_fx_seq = 0
	_report_exported = false
	sim = null
	_log("重赛获准 · 保留双方卡组与座位，等待客户端重新进入…")
	for pid in net.table_peer_ids(table_id):
		net.send_rematch_to(int(pid), {"round": _rematch_round})
	_broadcast_room()


# ---------------------------------------------------------------- 快照

func _mark_dirty() -> void:
	if _push_queued:
		return
	_dirty = true
	_push_queued = true
	call_deferred("_flush_state")


func _flush_state() -> void:
	_push_queued = false
	if not _dirty or sim == null:
		return
	_dirty = false
	_record_snapshot()
	var snap: Dictionary = sim.capture_snapshot(true)
	var meta := _meta()
	for pid in net.table_peer_ids(table_id):
		net.send_state_to(int(pid), snap, meta)
	# 终局自动落盘一份，服务器目录里始终有完整战报。
	if int(sim.winner) != -1 and not _report_exported:
		_report_exported = true
		call_deferred("_export_report")
	_broadcast_room()


## 服务器侧逐帧复盘：只在稳定决策点记录，和 BattleScreen 的回放口径一致。
func _record_snapshot(label: String = "") -> void:
	if sim == null or not _sim_stable():
		return
	var sig := String(sim.snapshot_signature())
	if sig == _snap_sig:
		return
	_snap_sig = sig
	var log_index: int = (sim.battle_log as Array).size()
	if label == "" and log_index > _last_log_index:
		label = String((sim.battle_log[log_index - 1] as Dictionary).get("m", ""))
	_last_log_index = log_index
	var fx: Array = []
	for e in (sim.fx_journal as Array):
		if int((e as Dictionary).get("seq", 0)) > _last_fx_seq:
			fx.append((e as Dictionary).duplicate(true))
	if not fx.is_empty():
		_last_fx_seq = int((fx.back() as Dictionary).get("seq", _last_fx_seq))
	_snapshots.append({
		"seq": _snapshots.size(),
		"turn": int(sim.turn),
		"side": int(sim.side),
		"phase": String(sim.phase),
		"label": label,
		"log_index": log_index,
		"fx_seq": _last_fx_seq,
		"rng_state": int(sim.rng.state),
		"state": sim.capture_snapshot(),
		"fx": fx,
	})


func _sim_stable() -> bool:
	if sim == null:
		return false
	if not (sim.spell_chain as Array).is_empty() or not (sim.pending_counter as Dictionary).is_empty():
		return false
	if not (sim.pending_target as Dictionary).is_empty() or not (sim.pending_peek as Dictionary).is_empty():
		return false
	if not (sim.pending_discard as Dictionary).is_empty() or not (sim.pending_alt_play as Dictionary).is_empty():
		return false
	if not (sim.pending_extra_cost as Dictionary).is_empty() or not (sim.pending_blade_ready as Dictionary).is_empty():
		return false
	if not (sim.pending_wrist_choice as Array).is_empty():
		return false
	if not (sim.pending_echo_repeat as Dictionary).is_empty() or not (sim.pending_trash_replay as Dictionary).is_empty():
		return false
	if not (sim.pending_repeat_exec as Dictionary).is_empty() or not (sim.pending_attack as Dictionary).is_empty():
		return false
	if not (sim.pending_combat_showdown as Dictionary).is_empty() or not (sim.pending_zhonya_choice as Dictionary).is_empty():
		return false
	return true


func _name_or_default(nm: String) -> String:
	return nm if nm != "" else "卡池预构筑"


func _push_now() -> void:
	_dirty = true
	_flush_state()


func _meta() -> Dictionary:
	return {
		"turn": int(sim.turn), "side": int(sim.side), "phase": String(sim.phase),
		"winner": int(sim.winner),
	}


# ---------------------------------------------------------------- 战报

## 生成并落盘一份战报（JSON + Markdown）。返回给客户端回传用。
func _export_report() -> Dictionary:
	if sim == null:
		return {}
	_record_snapshot("导出")
	var data: Dictionary = Report.build(sim, seed_value, _selector, setup,
		_deck_names, _snapshots)
	var json_text := JSON.stringify(data, "  ") + "\n"
	var md_text := Report.markdown(data, sim, seed_value, _deck_names)
	var dt := Time.get_datetime_dict_from_system()
	var stem := "server_t%s_%04d%02d%02d_%02d%02d%02d" % [
		table_id, int(dt["year"]), int(dt["month"]), int(dt["day"]),
		int(dt["hour"]), int(dt["minute"]), int(dt["second"])]
	var base := stem
	var n := 0
	while FileAccess.file_exists("user://reports/%s.json" % base) \
			or FileAccess.file_exists("user://reports/%s.md" % base):
		n += 1
		base = "%s_%d" % [stem, n]
	DirAccess.make_dir_recursive_absolute("user://reports")
	var jf := FileAccess.open("user://reports/%s.json" % base, FileAccess.WRITE)
	var mf := FileAccess.open("user://reports/%s.md" % base, FileAccess.WRITE)
	if jf == null or mf == null:
		_log("战报导出失败：无法写入 user://reports")
		return {}
	jf.store_string(json_text)
	jf.close()
	mf.store_string(md_text)
	mf.close()
	var md_abs := ProjectSettings.globalize_path("user://reports/%s.md" % base)
	_log("战报已导出：%s（同目录 JSON 可回放）" % md_abs)
	return {"base": base, "json": json_text, "md": md_text}


## 客户端在对局菜单点「导出战报」→ 服务器生成后压缩回传。
func _on_report_request(pid: int) -> void:
	if not _mine(pid):
		return
	_log("玩家 %d 请求战报" % (int(net.side_of_peer(pid)) + 1))
	var r := _export_report()
	if r.is_empty():
		return
	var jb := String(r.get("json", "")).to_utf8_buffer()
	var mb := String(r.get("md", "")).to_utf8_buffer()
	net.send_report_to(pid, {
		"base": String(r.get("base", "")),
		"json_size": jb.size(),
		"json_gz": jb.compress(FileAccess.COMPRESSION_GZIP),
		"md_size": mb.size(),
		"md_gz": mb.compress(FileAccess.COMPRESSION_GZIP),
	})


## 控制台「清空此桌」：回到等待状态，并重新开放桌位。
func reset_table() -> void:
	_started = false
	_awaiting_rematch = false
	sim = null
	bundle = {}
	setup = {}
	seed_value = 0
	_cfg = {0: {}, 1: {}}
	_loaded = [false, false]
	_ready = [false, false]
	_sb_done = [false, false]
	_rematch_vote = [false, false]
	_rematch_round = 0
	_deck_names = ["", ""]
	_selector = {}
	_snapshots.clear()
	_snap_sig = ""
	_last_log_index = 0
	_last_fx_seq = 0
	_report_exported = false
	_dirty = false
	_push_queued = false
	if net != null:
		net.set_table_open(table_id, true)
	_log("桌 %s 已重置，重新开放" % table_id)
	_broadcast_room()


func _log(msg: String) -> void:
	var line := "[server] " + msg
	log_line.emit(line)
	if _log_cb.is_valid():
		_log_cb.call(line)