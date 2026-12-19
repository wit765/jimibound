extends SceneTree
## 行为克隆（BC）数据导出（2026-11-20）。
##
## 每个决策一行 JSON：
##   obs      = DecisionInterface.observe（固定形状，隐藏信息已遮蔽）
##   opts     = DecisionInterface.options（定长 features + mask）
##   chosen   = 实际选择在 opts.actions 里的下标
##   win      = 该决策方最终是否获胜（局末回填）
##
## 文件模式：--out=res://data/bc/shard.jsonl
## 在线模式：--out=tcp://127.0.0.1:5555  （每局结束把该局行流式发给训练端）
## --pending=1：同时导出响应窗/待决决策（启发式老师标签），供 P0 冷启动。
## 备牌计划始终导出（chosen_type="sideboard"），不受 --pending 影响。
## --format=normal|wild：按标准/狂野格式开局（默认 wild）。
##
## godot --headless --path . --script res://tools/export_bc.gd -- \
##   --a=虚空之女 --b=腕豪 --games=1 --seed=200000 --out=res://data/bc/test.jsonl

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const BCPolicy := preload("res://scripts/BCPolicy.gd")

var args: Dictionary = {}
var unmatched := 0
var out_file: FileAccess = null
var _pend_rows: bool = false
var _active_rows: Array = []
var _cur_seed: int = 0
var _cur_lid_a: String = ""
var _cur_lid_b: String = ""
var _cur_name_a: String = ""
var _cur_name_b: String = ""
## --belief=1：额外记录对手当前手牌（训练信念模型用；不进 BC 训练输入）。
var _belief_on: bool = false


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


## 信念标签：当前决策方的对手手牌（仅 --belief=1 写入）。
func _opp_hand(sim: Variant, s: int) -> Array:
	if not _belief_on:
		return []
	return (sim.ps[1 - s]["hand"] as Array).duplicate()


func _find(recs: Array, key: String) -> Dictionary:
	if key == "":
		return {}
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _akey(a: Dictionary) -> String:
	# 只比较动作身份；play/gear 的 col 可能由 apply_action 默认补上。
	var t := String(a.get("type", ""))
	match t:
		"move":
			return "move|%d|%d|%d" % [int(a.get("uid", -1)),
				int(a.get("c", -99)), int(a.get("r", -99))]
		"equip":
			return "equip|%d" % int(a.get("gu", -1))
		"play", "gear", "spell", "ambush_set":
			return "%s|%d" % [t, int(a.get("hi", -1))]
		"hero":
			# 英雄现在可能有「基地 / 战场」两个候选：必须带 col/row，
			# 否则 chosen 会永远匹配到第一个（基地）候选。
			return "hero|%d|%d" % [int(a.get("col", -99)), int(a.get("row", -99))]
		"unit_skill":
			var sk := a.get("skill", {}) as Dictionary
			return "unit_skill|%d|%s|%s|%s" % [int(a.get("uid", -1)),
				String(sk.get("source_cid", "")), String(sk.get("op", "")),
				str(sk.get("n", ""))]
		_:
			return t


func _packed(v: Variant) -> Array:
	return Array(v) if v is PackedFloat32Array or v is PackedByteArray else v


func _obs_json(obs: Dictionary) -> Dictionary:
	return {
		"global": _packed(obs["global"]),
		"hand": _packed(obs["hand"]),
		"hand_mask": _packed(obs["hand_mask"]),
		"board": _packed(obs["board"]),
		"board_mask": _packed(obs["board_mask"]),
		"history": _packed(obs["history"]),
		"history_len": int(obs["history_len"]),
	}


func _opts_json(opt: Dictionary) -> Dictionary:
	return {"count": int(opt["count"]), "mask": _packed(opt["mask"]),
		"features": _packed(opt["features"])}


## 待决决策钩子：--pending=1 时按启发式老师写 BC 行并执行；否则交给引擎自动收尾。
func _record_pending(sim: Variant, s: int) -> bool:
	if not _pend_rows:
		return false
	var opts: Array = sim.pending_choice_options(s)
	if opts.is_empty():
		return false
	var chosen: int = int(sim.pending_heuristic_index(s))
	if chosen < 0 or chosen >= opts.size():
		return false
	var obs: Dictionary = DI.observe(sim, s, sim.bc_history)
	var opt: Dictionary = DI.options(sim, s)
	if not sim.pending_choice_apply(s, chosen):
		return false
	_active_rows.append({
		"schema": DI.SCHEMA, "seed": _cur_seed, "side": s,
		"opp_hand": _opp_hand(sim, s),
		"turn": int(sim.turn), "actor": _cur_lid_a if s == 0 else _cur_lid_b,
			"opp_deck": _cur_name_b if s == 0 else _cur_name_a,
		"obs": _obs_json(obs), "opts": _opts_json(opt),
		"chosen": chosen,
		"chosen_type": String((opts[chosen] as Dictionary).get("type", "")),
	})
	return true


## 备牌钩子：换备计划永远记 BC 行（它是标准局的第一决策，与 --pending 无关）。
func _record_sideboard(sim: Variant, s: int) -> bool:
	var opts: Array = sim.sideboard_options(s)
	if opts.is_empty():
		return false
	var chosen: int = int(sim.sideboard_heuristic_index(s))
	if chosen < 0 or chosen >= opts.size():
		return false
	var obs: Dictionary = DI.observe(sim, s, sim.bc_history)
	var opt: Dictionary = DI.options(sim, s)
	if not sim.sideboard_apply(s, chosen):
		return false
	_active_rows.append({
		"schema": DI.SCHEMA, "seed": _cur_seed, "side": s,
		"opp_hand": _opp_hand(sim, s),
		"turn": int(sim.turn), "actor": _cur_lid_a if s == 0 else _cur_lid_b,
			"opp_deck": _cur_name_b if s == 0 else _cur_name_a,
		"obs": _obs_json(obs), "opts": _opts_json(opt),
		"chosen": chosen, "chosen_type": "sideboard",
	})
	return true


## 开局调度钩子：--pending=1 时按启发式老师写 BC 行并执行。
func _record_mulligan(sim: Variant, s: int) -> bool:
	if not _pend_rows:
		return false
	var opts: Array = sim.mulligan_options(s)
	if opts.is_empty():
		return false
	var chosen: int = int(sim.mulligan_heuristic_index(s))
	if chosen < 0 or chosen >= opts.size():
		return false
	var obs: Dictionary = DI.observe(sim, s, sim.bc_history)
	var opt: Dictionary = DI.mulligan_options(sim, s)
	if not sim.mulligan_apply(s, chosen):
		return false
	_active_rows.append({
		"schema": DI.SCHEMA, "seed": _cur_seed, "side": s,
		"opp_hand": _opp_hand(sim, s),
		"turn": int(sim.turn), "actor": _cur_lid_a if s == 0 else _cur_lid_b,
			"opp_deck": _cur_name_b if s == 0 else _cur_name_a,
		"obs": _obs_json(obs), "opts": _opts_json(opt),
		"chosen": chosen, "chosen_type": "mulligan",
	})
	return true


func _run_one(bundle: Dictionary, da: Dictionary, db: Dictionary, seed_v: int,
		first: int) -> Array:
	var custom := {
		"mode": "AI", "format": _arg("format", "wild"),
		"ai_strength": _arg("strength", "normal"),
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"sideboard": da.get("sideboard", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(db.get("legend", "")),
		"opp_sideboard": db.get("sideboard", []),
		"first_side": first,
		"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
	}
	var sim: Variant = SIM.new(bundle, seed_v, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.log_enabled = false
	sim.fx_enabled = false
	# BC 采样默认关掉走位评分的随机抖动：默认老师在近分走位上随机 tie-break，
	# 标签本身就是噪声（Move Top-1 卡在 ~67%，Top-3 却有 97%）。
	sim.ai_move_noise = float(_arg("move-noise", "0"))
	sim.stalemate_limit = int(_arg("stalemate", "20"))
	sim.force_attack_after = int(_arg("force-attack", "8"))
	var lid_a := String(da.get("legend", ""))
	var lid_b := String(db.get("legend", ""))
	var rows: Array = []
	var guard := 0
	var pending_rows := _arg("pending", "0") == "1"
	# 待决行由引擎钩子记录：apply_action 内部触发 pending 时，外层循环根本看不到。
	_pend_rows = pending_rows
	_active_rows = rows
	_cur_seed = seed_v
	_cur_lid_a = lid_a
	_cur_lid_b = lid_b
	_cur_name_a = String(da.get("name", ""))
	_cur_name_b = String(db.get("name", ""))
	# 备牌/调度发生在 new_game 内部，钩子必须先挂。
	sim.external_pending_policy = Callable(self, "_record_pending")
	sim.external_sideboard_policy = Callable(self, "_record_sideboard")
	if pending_rows:
		sim.external_mulligan_policy = Callable(self, "_record_mulligan")
		# --pending=1：把人类专属决策点也交给老师打标签（未来 BC/PPO 共用）。
		sim.external_pending_sides = [0, 1]
	sim.new_game(true)
	while int(sim.winner) == -1 and guard < 6000:
		guard += 1
		# 待决决策（P0）：响应窗 / 选目标 / 可选费用 / 弃牌 / 看顶等。
		# --pending=1 时按「启发式老师」写 BC 行；选项集与应用顺序和 PPO 完全一致。
		if pending_rows:
			var pa := int(sim.pending_actor())
			if pa >= 0:
				var pacts: Array = sim.pending_choice_options(pa)
				if not pacts.is_empty():
					var pchosen: int = int(sim.pending_heuristic_index(pa))
					if pchosen >= 0 and pchosen < pacts.size():
						var pobs: Dictionary = DI.observe(sim, pa, sim.bc_history)
						var popt: Dictionary = DI.options(sim, pa)
						rows.append({
							"schema": DI.SCHEMA, "seed": seed_v, "side": pa,
							"opp_hand": _opp_hand(sim, pa),
							"turn": int(sim.turn), "actor": lid_a if pa == 0 else lid_b,
							"obs": _obs_json(pobs), "opts": _opts_json(popt),
							"chosen": pchosen,
							"chosen_type": String((pacts[pchosen] as Dictionary).get("type", "")),
						})
						sim.pending_choice_apply(pa, pchosen)
						continue
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
			sim._auto_resolve_pending()
			continue
		if not sim.pending_counter.is_empty():
			var who := int(sim.pending_counter.get("actor", int(sim.side)))
			if who >= 0:
				sim._ai_cycle_decide(who)
			else:
				sim.pending_counter = {}
			continue
		var sd: int = int(sim.side)
		if String(sim.phase) == "MULLIGAN":
			sim.auto_mulligan(0)
			sim.auto_mulligan(1)
			sim.finish_mulligan()
			continue
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		var obs: Dictionary = DI.observe(sim, sd, sim.bc_history)
		var opt: Dictionary = DI.options(sim, sd, false)
		var acts: Array = opt["actions"]
		# act=teacher：老师选、老师走（普通 BC）。
		# act=bc：老师只给标签，实际走 BC 自己的动作（DAgger），
		#         这样观测覆盖 BC 会走到的局面，纠正 BC 的累积漂移。
		var act_mode := _arg("act", "teacher")
		var chosen_action: Dictionary
		var play_action: Dictionary
		if act_mode == "bc":
			chosen_action = sim._plan_action_heuristic(sd)
			play_action = BCPolicy.pick(sim, sd, sim.bc_history)
			if play_action.is_empty():
				play_action = chosen_action
		else:
			chosen_action = sim.plan_action(sd)
			play_action = chosen_action
		var chosen := -1
		var ak := _akey(chosen_action)
		for i in range(acts.size()):
			if _akey(acts[i] as Dictionary) == ak:
				chosen = i
				break
		if chosen < 0:
			unmatched += 1
			# 启发式可能选了 enumerate_actions 没列出的合法动作（例如走位评分
			# 有随机抖动）。把它追加为最后一个选项，保证 BC 标签不丢。
			var added: int = DI.append_option(opt, sim, sd, chosen_action)
			if added >= 0:
				chosen = added
			else:
				chosen = 0
				chosen_action = acts[0] as Dictionary if not acts.is_empty() else {"type": "end"}
		rows.append({
			"schema": DI.SCHEMA, "seed": seed_v, "side": sd,
			"opp_hand": _opp_hand(sim, sd),
			"turn": int(sim.turn), "actor": lid_a if sd == 0 else lid_b,
			"opp_deck": _cur_name_b if sd == 0 else _cur_name_a,
			"obs": _obs_json(obs), "opts": _opts_json(opt),
			"chosen": chosen,
			"chosen_type": String(chosen_action.get("type", "")),
		})
		if act_mode == "bc":
			sim.note_decision(play_action)
		var kind: String = sim.apply_action(play_action)
		if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
			sim.end_turn()
	var win := int(sim.winner)
	for r in rows:
		var rr: Dictionary = r
		rr["win"] = 1 if (win == int(rr["side"]) and win != -1) else 0
		rr["final_score"] = [int(sim.ps[0]["score"]), int(sim.ps[1]["score"])]
	return rows


func _write_rows(rows: Array) -> void:
	if out_file == null:
		return
	for r in rows:
		out_file.store_line(JSON.stringify(r))


func _emit_tcp(rows: Array, url: String) -> bool:
	var hp := url.trim_prefix("tcp://")
	var ci := hp.rfind(":")
	if ci <= 0:
		printerr("BC TCP 地址应为 tcp://host:port")
		return false
	var host := hp.substr(0, ci)
	var port := int(hp.substr(ci + 1))
	var peer := StreamPeerTCP.new()
	if peer.connect_to_host(host, port) != OK:
		printerr("BC TCP 连接失败 ", url)
		return false
	var guard := 0
	while guard < 200:
		guard += 1
		peer.poll()
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTING:
			printerr("BC TCP 连接未建立 ", url)
			return false
		OS.delay_msec(10)
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		printerr("BC TCP 连接超时 ", url)
		return false
	for r in rows:
		peer.put_data((JSON.stringify(r) + "\n").to_utf8_buffer())
	peer.poll()
	OS.delay_msec(80)
	peer.disconnect_from_host()
	return true


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	_belief_on = _arg("belief", "0") == "1"
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = _find(recs, _arg("a", ""))
	var db: Dictionary = _find(recs, _arg("b", ""))
	if da.is_empty() or db.is_empty():
		printerr("BC 找不到卡组 a=%s b=%s" % [_arg("a", ""), _arg("b", "")])
		quit(2)
		return
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), "wild")
	var games := maxi(1, int(_arg("games", "1")))
	var seed0 := int(_arg("seed", "200000"))
	var out := _arg("out", "res://data/bc/out.jsonl")
	var tcp := out.begins_with("tcp://")
	var out_path := out
	var gzip := _arg("gzip", "0") == "1"
	if not tcp:
		if gzip and not out_path.ends_with(".gz"):
			out_path += ".gz"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_path).get_base_dir())
		if gzip:
			out_file = FileAccess.open_compressed(out_path, FileAccess.WRITE,
				FileAccess.COMPRESSION_GZIP)
		else:
			out_file = FileAccess.open(out_path, FileAccess.WRITE)
		if out_file == null:
			printerr("BC 无法写 ", out_path)
			quit(2)
			return
	var total := 0
	for gi in range(games):
		var rows: Array = _run_one(bundle, da, db, seed0 + gi, gi % 2)
		total += rows.size()
		if tcp:
			if not _emit_tcp(rows, out):
				break
		else:
			_write_rows(rows)
	if out_file != null:
		out_file.close()
	print("BC done games=%d rows=%d unmatched=%d out=%s" % [
		games, total, unmatched, out_path])
	quit(0)