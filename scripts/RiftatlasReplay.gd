extends RefCounted
## RiftAtlas 官方回放（format: "riftatlas-replay", version 2）→ 本机战报复盘格式。
##
## 官方导出不是本机 `riftbound-replay` 的逐帧深拷贝，而是一张扁平节点表：
##   { nodes: { "0": ["a", [...]], "2": ["o", [[k, v], ...]] }, root: {"r": 2717} }
## 节点引用 {"r": idx} 指向 nodes[idx]，标量直接内联。解码出 root 后，
## root.frames 是逐动作快照：每条带 actionType / actorPlayerId / turnNumber /
## elapsedMs 和完整的 state（双方 board 各区域的卡牌、手牌、牌库、符文、分数、
## legendXp、日志等）。
##
## 本模块只做只读转换，把官方状态映射成本机 BattleSim 能 restore 的
## riftbound-replay v1 结构（snapshots[].state），让现有战报回放/分析直接可用：
##   · 卡号（含异画 A 后缀）→ 本地 cards.json 的卡 id；同名符文/战场/传奇同表。
##   · 官方 battlefieldA/B/Token 分别对应本机 bf0/bf1/bf2（男爵巢穴）。
##   · 官方 board.* 按卡牌 type 拆成本机的 units / gear / deployed / ambush，
##     手牌/牌库/废牌/放逐/符文区/符文库/比分/经验写进 ps[side] 与状态。
##   · 官方日志在每帧 state.log 里且只保留最近 100 条、新的在前：按帧去重
##     合并成完整时间线，作为本机 log（含 t/m/c），并记录每帧的 log_index。
##   · 官方没有公开伤害/临时战力/战场控制权等瞬态字段：这些不编造，保持中性
##     （伤害 0、控制权无），只还原棋盘上能读到的信息。
## 官方回放是外部对局记录，不支持「继续战斗」：meta.source 标记会在回放条禁用该按钮。

const DOMAIN_LABEL := {
	"fury": "炽烈", "calm": "翠意", "mind": "灵光",
	"body": "摧破", "chaos": "混沌", "order": "序理",
}

const TOKEN_UNIT_NAMES := {
	"Tentacle": "触手", "随从": "随从", "精灵": "精灵", "战鹰": "战鹰",
	"映像": "映像", "机器人": "机器人", "黄沙士兵": "黄沙士兵", "影分身": "影分身",
}

const ACTION_LABEL := {
	"game_start": "开局",
	"select_battlefield": "选择战场",
	"roll_initiative": "掷先手",
	"choose_first_player": "决定先后手",
	"request_sideboard_skip": "跳过备牌",
	"respond_sideboard_skip": "确认跳过备牌",
	"submit_sideboard": "提交备牌",
	"submit_mulligan": "调度",
	"end_beginning_phase": "结束开始阶段",
	"move_card": "移动卡牌",
	"payment_batch": "支付费用",
	"chain_resolve": "结算连锁",
	"end_turn": "结束回合",
	"battlefield_conquer_pass_focus": "让过争夺焦点",
	"battlefield_conquer_pass_response": "让过争夺响应",
	"battlefield_conquer_confirm": "确认占领",
	"move_cards_to_trash_batch": "移入废牌堆",
	"rune_batch": "符文操作",
	"draw_cards": "抽牌",
	"set_card_hidden": "盖放待命",
	"chain_set_resolve_vote": "连锁响应表决",
	"adjust_floating_resource": "调整池中资源",
	"create_token": "生成指示物",
	"set_card_revealed_to_opponent": "向对手亮出",
	"equip_card": "装配装备",
	"adjust_card_counter": "调整指示物/计数",
	"chain_add": "加入连锁",
	"target_arrow_add": "指定目标",
	"clear_card_counter": "清除计数",
	"take_top_from_deck": "取牌库顶",
	"transfer_card_control": "转移控制权",
	"peek_deck_top": "查看牌库顶",
	"take_card_from_deck": "从牌库取牌",
	"set_score": "记分",
	"rewind_last_action": "撤销上一步",
	"chain_set_flow": "设置连锁流程",
	"set_card_label": "标记卡牌",
	"toggle_exhausted": "横置/唤醒",
	"target_arrow_remove_from_source": "移除指向",
	"concession": "投降认负",
	"set_deck_peek_card_reveal": "亮出牌库顶",
	"clear_deck_peek": "关闭牌库顶查看",
	"dismiss_deck_peek": "关闭牌库顶查看",
	"send_to_deck": "放回牌库",
}

static var _catalog_cache: Dictionary = {}


## 是否 RiftAtlas 官方回放文件。
static func is_official(data: Dictionary) -> bool:
	return String(data.get("format", "")) == "riftatlas-replay"


## 节点表解码：返回 root 对应的完整对象（Array/Dictionary 引用共享，只读使用）。
static func decode(data: Dictionary) -> Variant:
	var nodes_v: Variant = data.get("nodes", {})
	# Godot 的 JSON 解析器会把键为连续 "0","1",… 的对象读成 Array；
	# 官方节点表的键恰好是 0..N-1，所以这里两种容器都要接受。
	if typeof(nodes_v) != TYPE_DICTIONARY and typeof(nodes_v) != TYPE_ARRAY:
		return null
	var cache: Dictionary = {}
	return _dec_value(nodes_v, data.get("root", null), cache)


static func _dec_value(nodes: Variant, v: Variant, cache: Dictionary) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d: Dictionary = v
			if d.has("r") and d.size() == 1:
				return _dec_ref(nodes, d["r"], cache)
			var out: Dictionary = {}
			for k in d.keys():
				out[k] = _dec_value(nodes, d[k], cache)
			return out
		TYPE_ARRAY:
			var a: Array = v
			var out_a: Array = []
			for x in a:
				out_a.append(_dec_value(nodes, x, cache))
			return out_a
		_:
			return v


static func _dec_ref(nodes: Variant, idx_v: Variant, cache: Dictionary) -> Variant:
	var idx := int(idx_v)
	if cache.has(idx):
		return cache[idx]
	var raw: Variant = null
	if typeof(nodes) == TYPE_ARRAY:
		var arr_nodes: Array = nodes
		if idx >= 0 and idx < arr_nodes.size():
			raw = arr_nodes[idx]
	elif typeof(nodes) == TYPE_DICTIONARY:
		var d_nodes: Dictionary = nodes
		raw = d_nodes.get(str(idx), d_nodes.get(idx, null))
	if typeof(raw) != TYPE_ARRAY:
		return raw
	var tag := String((raw as Array)[0]) if not (raw as Array).is_empty() else ""
	if tag == "a":
		var arr: Array = []
		cache[idx] = arr
		for x in ((raw as Array)[1] as Array):
			arr.append(_dec_value(nodes, x, cache))
		return arr
	if tag == "o":
		var obj: Dictionary = {}
		cache[idx] = obj
		for kv_v in ((raw as Array)[1] as Array):
			var kv: Array = kv_v
			if kv.size() < 2:
				continue
			obj[String(kv[0])] = _dec_value(nodes, kv[1], cache)
		return obj
	return raw


## 卡表索引（res://data/cards.json）：卡号（public_code 前缀，大写）→ 卡；id → 卡。
static func _catalog() -> Dictionary:
	if not _catalog_cache.is_empty():
		return _catalog_cache
	var by_code: Dictionary = {}
	var by_id: Dictionary = {}
	var f := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			for c_v in ((parsed as Dictionary).get("cards", []) as Array):
				if typeof(c_v) != TYPE_DICTIONARY:
					continue
				var cd: Dictionary = c_v
				var cid := String(cd.get("id", ""))
				if cid == "":
					continue
				by_id[cid] = cd
				var pc := String(cd.get("public_code", ""))
				var slash := pc.find("/")
				var code := (pc.substr(0, slash) if slash >= 0 else pc).strip_edges().to_upper()
				if code != "" and not by_code.has(code):
					by_code[code] = cd
	_catalog_cache = {"by_code": by_code, "by_id": by_id}
	return _catalog_cache


## 官方卡号 → 本地卡 id。异画后缀 A（如 SFD-029A）优先精确匹配，缺失再退回基础卡号。
static func _cid_for(code: String) -> String:
	var cat := _catalog()
	var by_code: Dictionary = cat["by_code"]
	var cu := code.strip_edges().to_upper()
	if by_code.has(cu):
		return String((by_code[cu] as Dictionary).get("id", ""))
	if cu.ends_with("A"):
		var base := cu.substr(0, cu.length() - 1)
		if by_code.has(base):
			return String((by_code[base] as Dictionary).get("id", ""))
	return ""


static func _card_of(cid: String) -> Dictionary:
	var by_id: Dictionary = _catalog()["by_id"]
	return by_id.get(cid, {}) as Dictionary


static func _rune_dict(card: Dictionary, exhausted: bool) -> Dictionary:
	var cid := String(card.get("id", ""))
	var dom := ""
	var doms: Variant = card.get("domains", [])
	if typeof(doms) == TYPE_ARRAY and not (doms as Array).is_empty():
		dom = String((doms as Array)[0])
	return {
		"id": cid,
		"domain": dom,
		"label": String(DOMAIN_LABEL.get(dom, dom)),
		"name": String(card.get("name", cid)),
		"thumb": "res://proto/thumbs/%s.jpg" % cid,
		"exhausted": exhausted,
	}


static func _expand_section_cids(entries: Variant) -> Array:
	var out: Array = []
	if typeof(entries) != TYPE_ARRAY:
		return out
	for e_v in (entries as Array):
		if typeof(e_v) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = e_v
		var cid := _cid_for(String(e.get("cardCode", "")))
		if cid == "":
			continue
		var n := maxi(1, int(e.get("count", 1)))
		for i in range(n):
			out.append(cid)
	return out


static func _expand_section_runes(entries: Variant) -> Array:
	var out: Array = []
	if typeof(entries) != TYPE_ARRAY:
		return out
	for e_v in (entries as Array):
		if typeof(e_v) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = e_v
		var cid := _cid_for(String(e.get("cardCode", "")))
		if cid == "":
			continue
		var card := _card_of(cid)
		if card.is_empty():
			continue
		var n := maxi(1, int(e.get("count", 1)))
		for i in range(n):
			out.append(_rune_dict(card, false))
	return out


## 兜底：从 deck.raw 文本解析分区（state 里没有 sections 时）。
static func _parse_deck_raw(raw: String) -> Dictionary:
	var out: Dictionary = {}
	var cur := ""
	var re := RegEx.new()
	re.compile("^(\\d+)\\s+(.+?)\\s+\\[([^\\]]+)\\]\\s*$")
	for line_v in raw.split("\n"):
		var line := String(line_v).strip_edges()
		if line == "":
			continue
		if line.ends_with(":"):
			cur = line.substr(0, line.length() - 1)
			out[cur] = []
			continue
		if cur == "":
			continue
		var m := re.search(line)
		if m != null:
			(out[cur] as Array).append({
				"count": int(m.get_string(1)),
				"name": m.get_string(2),
				"cardCode": m.get_string(3),
			})
	return out


## 优先用最后一帧里该坐次玩家的 deck.sections；没有则用 deck.raw 解析。
static func _deck_sections_for(frames: Array, seat: int) -> Dictionary:
	for fi in range(frames.size() - 1, -1, -1):
		var fr: Variant = frames[fi]
		if typeof(fr) != TYPE_DICTIONARY:
			continue
		var st_v: Variant = (fr as Dictionary).get("state", {})
		if typeof(st_v) != TYPE_DICTIONARY:
			continue
		for p_v in ((st_v as Dictionary).get("players", []) as Array):
			if typeof(p_v) != TYPE_DICTIONARY:
				continue
			var p: Dictionary = p_v
			if int(p.get("seat", -1)) != seat:
				continue
			var deck_v: Variant = p.get("deck", {})
			if typeof(deck_v) == TYPE_DICTIONARY:
				var deck: Dictionary = deck_v
				var secs_v: Variant = deck.get("sections", {})
				if typeof(secs_v) == TYPE_DICTIONARY and not (secs_v as Dictionary).is_empty():
					return secs_v as Dictionary
				var raw := String(deck.get("raw", ""))
				if raw != "":
					var parsed := _parse_deck_raw(raw)
					if not parsed.is_empty():
						return parsed
	return {}


static func _section(secs: Dictionary, names: Array) -> Array:
	for n in names:
		if secs.has(n):
			return secs[n] as Array
	return []


static func _seat_of_player(st: Dictionary, id_to_seat: Dictionary, key: String) -> int:
	var pid := String(st.get(key, ""))
	if pid != "" and id_to_seat.has(pid):
		return int(id_to_seat[pid])
	return -1


## 官方 playerId→战场布尔映射 转成本机 seat→战场列表。
## 保留原字段名（battlefieldA/B/C/Token）以便与日志里的官方战场名对齐。
static func _seat_bf_presence(src: Variant, id_to_seat: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if typeof(src) != TYPE_DICTIONARY:
		return out
	for pid_v in (src as Dictionary).keys():
		var pid := String(pid_v)
		if not id_to_seat.has(pid):
			continue
		var seat := int(id_to_seat[pid])
		var v: Variant = (src as Dictionary)[pid_v]
		if typeof(v) != TYPE_DICTIONARY:
			continue
		var zones: Array = []
		for zone_v in (v as Dictionary).keys():
			var zone := String(zone_v)
			var on: Variant = (v as Dictionary)[zone_v]
			var is_on := (typeof(on) == TYPE_BOOL and bool(on)) \
				or (typeof(on) == TYPE_INT and int(on) > 0)
			# 只收 true 的战场；turnNumber 是数字字段，不会被判为 on
			if is_on:
				zones.append(zone)
		out[str(seat)] = zones
	return out


static func _get_player_by_seat(st: Dictionary, seat: int) -> Dictionary:
	for p_v in (st.get("players", []) as Array):
		if typeof(p_v) == TYPE_DICTIONARY and int((p_v as Dictionary).get("seat", -1)) == seat:
			return p_v as Dictionary
	return {}


static func _cids_of(arr_v: Variant) -> Array:
	var out: Array = []
	if typeof(arr_v) != TYPE_ARRAY:
		return out
	for c_v in (arr_v as Array):
		if typeof(c_v) != TYPE_DICTIONARY:
			continue
		var code := String((c_v as Dictionary).get("cardCode", ""))
		if code == "":
			continue
		var cid := _cid_for(code)
		if cid != "":
			out.append(cid)
	return out


static func _runes_of(arr_v: Variant) -> Array:
	var out: Array = []
	if typeof(arr_v) != TYPE_ARRAY:
		return out
	for c_v in (arr_v as Array):
		if typeof(c_v) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = c_v
		var code := String(c.get("cardCode", ""))
		if code == "":
			continue
		var cid := _cid_for(code)
		if cid == "":
			continue
		var card := _card_of(cid)
		if card.is_empty():
			continue
		out.append(_rune_dict(card, bool(c.get("exhausted", false))))
	return out


static func _uid_for(uids: Dictionary, inst_id: String, next_uid_box: Array) -> int:
	if inst_id == "":
		return -1
	if uids.has(inst_id):
		return int(uids[inst_id])
	var uid := int(next_uid_box[0])
	next_uid_box[0] = uid + 1
	uids[inst_id] = uid
	return uid


static func _fmt_when(ms: int) -> String:
	if ms <= 0:
		return ""
	var dt := Time.get_datetime_dict_from_unix_time(int(ms / 1000))
	return "%04d-%02d-%02d %02d:%02d" % [
		int(dt.get("year", 0)), int(dt.get("month", 0)), int(dt.get("day", 0)),
		int(dt.get("hour", 0)), int(dt.get("minute", 0))]


## 从官方 mulligan 帧还原「洗牌完成、调度之前」的开局牌序：
##   decks[seat] = 该侧整副主牌堆（数组末尾是牌库顶：deal_opening 抽走 4 张即得官方起手，
##                 剩余牌库顺序与官方逐张一致；local draw_cards 用 pop_back 同口径）
##   runes[seat] = 该侧符文牌库（符文字典数组，末尾是符文库顶）
## 没有 mulligan 帧（半场录像等）返回 {}。
static func _extract_opening(frames: Array) -> Dictionary:
	for fi in range(frames.size()):
		if typeof(frames[fi]) != TYPE_DICTIONARY:
			continue
		var fr: Dictionary = frames[fi]
		var st_v: Variant = fr.get("state", {})
		if typeof(st_v) != TYPE_DICTIONARY:
			continue
		var st: Dictionary = st_v
		if String(st.get("phase", "")) != "mulligan":
			continue
		var pre_decks: Array = [[], []]
		var rune_decks: Array = [[], []]
		var ok := true
		for seat in [0, 1]:
			var p := _get_player_by_seat(st, seat)
			var b: Dictionary = {}
			if typeof(p.get("board", null)) == TYPE_DICTIONARY:
				b = p["board"] as Dictionary
			var raw_hand: Variant = b.get("hand", [])
			var raw_deck: Variant = b.get("deck", [])
			var raw_runes: Variant = b.get("runeDeck", [])
			if typeof(raw_hand) != TYPE_ARRAY or typeof(raw_deck) != TYPE_ARRAY \
					or typeof(raw_runes) != TYPE_ARRAY:
				ok = false
				break
			var hand_c := _cids_of(raw_hand)
			var deck_c := _cids_of(raw_deck)
			var rune_c := _runes_of(raw_runes)
			# 任意一张卡号映射不到本地卡池就整体放弃，避免悄悄少牌
			if hand_c.size() != (raw_hand as Array).size() \
					or deck_c.size() != (raw_deck as Array).size() \
					or rune_c.size() != (raw_runes as Array).size() \
					or hand_c.is_empty() or deck_c.is_empty() or rune_c.is_empty():
				ok = false
				break
			# 预发牌牌库 = 剩余牌库 + 起手牌逆序（deal_opening 从末尾 pop 4 张即得官方起手）
			var full: Array = deck_c.duplicate()
			for k in range(hand_c.size() - 1, -1, -1):
				full.append(String(hand_c[k]))
			pre_decks[seat] = full
			rune_decks[seat] = rune_c
		if ok:
			return {"decks": pre_decks, "runes": rune_decks, "frame": fi}
	return {}


## 官方回放 → 本机 riftbound-replay 字典。失败返回 {}。
static func to_replay(data: Dictionary) -> Dictionary:
	if not is_official(data):
		return {}
	var root_v: Variant = decode(data)
	if typeof(root_v) != TYPE_DICTIONARY:
		return {}
	var root: Dictionary = root_v
	var frames_v: Variant = root.get("frames", [])
	if typeof(frames_v) != TYPE_ARRAY or (frames_v as Array).is_empty():
		return {}
	var frames: Array = frames_v
	# 开局牌序（洗牌后/调度前）：供「同牌序开局」「种子导入」复现官方起手与牌库顺序。
	var opening := _extract_opening(frames)

	# ---- 玩家坐次 ----
	var seat_names: Array = ["玩家 1", "玩家 2"]
	var id_to_seat: Dictionary = {}
	for p_v in (root.get("players", []) as Array):
		if typeof(p_v) != TYPE_DICTIONARY:
			continue
		var p: Dictionary = p_v
		var seat := int(p.get("seat", 0))
		if seat < 0 or seat > 1:
			continue
		seat_names[seat] = String(p.get("name", seat_names[seat]))
		id_to_seat[String(p.get("id", ""))] = seat
	var viewer_side := -1
	var viewer_id := String(root.get("viewerPlayerId", ""))
	if id_to_seat.has(viewer_id):
		viewer_side = int(id_to_seat[viewer_id])

	# ---- 最后一帧（含玩家完整状态） ----
	var last_fi := frames.size() - 1
	while last_fi > 0 and typeof((frames[last_fi] as Dictionary).get("state", null)) != TYPE_DICTIONARY:
		last_fi -= 1
	var last_frame: Dictionary = frames[last_fi]
	var last_st: Dictionary = last_frame.get("state", {})
	var last_turn := int(last_frame.get("turnNumber", last_st.get("turnNumber", 1)))
	if last_turn < 1:
		last_turn = 1

	# ---- 双方牌表 ----
	var secs_by_seat: Array = [{}, {}]
	var deck_cids: Array = [[], []]
	var runes_tpl: Array = [[], []]
	var legend_cids: Array = ["", ""]
	var champ_cids: Array = ["", ""]
	var bf_cids: Array = ["", ""]
	var bf_names_off: Array = ["", ""]
	for seat in [0, 1]:
		var secs := _deck_sections_for(frames, seat)
		secs_by_seat[seat] = secs
		deck_cids[seat] = _expand_section_cids(_section(secs, ["mainDeck", "MainDeck", "Main"]))
		runes_tpl[seat] = _expand_section_runes(_section(secs, ["runes", "Runes", "Rune Pool"]))
		var lg_arr := _expand_section_cids(_section(secs, ["legend", "Legend"]))
		if not lg_arr.is_empty():
			legend_cids[seat] = String(lg_arr[0])
		var ch_arr := _expand_section_cids(_section(secs, ["champion", "Champion"]))
		if not ch_arr.is_empty():
			champ_cids[seat] = String(ch_arr[0])
		var p_last := _get_player_by_seat(last_st, seat)
		var bf_code := String(p_last.get("selectedBattlefieldCardCode", ""))
		if bf_code == "":
			# 早期帧可能只在 root 玩家对象里带 selectedBattlefield
			for p_v in (root.get("players", []) as Array):
				if typeof(p_v) == TYPE_DICTIONARY and int((p_v as Dictionary).get("seat", -1)) == seat:
					bf_code = String((p_v as Dictionary).get("selectedBattlefieldCardCode", ""))
					break
		bf_cids[seat] = _cid_for(bf_code)
		bf_names_off[seat] = String(p_last.get("selectedBattlefield", ""))
	# 早期帧 board.legend / 没有 sections 时的兜底
	if legend_cids[0] == "" or legend_cids[1] == "":
		for seat in [0, 1]:
			if legend_cids[seat] != "":
				continue
			var p0 := _get_player_by_seat(last_st, seat)
			var lg_list: Variant = (p0.get("board", {}) as Dictionary).get("legend", [])
			if typeof(lg_list) == TYPE_ARRAY and not (lg_list as Array).is_empty():
				legend_cids[seat] = _cid_for(String((lg_list[0] as Dictionary).get("cardCode", "")))

	# ---- 先手 / 胜者 / 比分 ----
	var first_seat := _seat_of_player(last_st, id_to_seat, "firstPlayerId")
	if first_seat < 0:
		first_seat = 0
	var last_action := String(last_frame.get("actionType", ""))
	var winner_side := -1
	if last_action == "concession":
		var actor_seat := -1
		var act_id := String(last_frame.get("actorPlayerId", ""))
		if id_to_seat.has(act_id):
			actor_seat = int(id_to_seat[act_id])
		if actor_seat >= 0:
			winner_side = 1 - actor_seat
	# 注意：winsByPlayerId 是 BO3 系列赛「已结束小局」的胜场数，不是当前这局的胜者。
	# 真人对局常从 BO3 第 2/3 局截取（如系列赛 1:0 时当前局 7:4 进行中），
	# 早先曾拿它当当前局胜者，会把 7:4 领先方误判成落后者获胜。只用当前局
	# 明确的投降动作或 8 分达线来判胜者，其余一律按「回放截止/未结束」处理。
	if winner_side < 0:
		var sc_last: Array = [0, 0]
		for seat in [0, 1]:
			var p_l := _get_player_by_seat(last_st, seat)
			sc_last[seat] = int((p_l.get("board", {}) as Dictionary).get("score", 0))
		if int(sc_last[0]) >= 8 or int(sc_last[1]) >= 8:
			if int(sc_last[0]) != int(sc_last[1]):
				winner_side = 0 if int(sc_last[0]) > int(sc_last[1]) else 1

	# ---- 日志时间线（state.log 新在前、上限 100 条，按帧合并去重） ----
	var log_body: Array = []
	var seen_log: Dictionary = {}
	var frame_meta: Dictionary = {}
	for fi in range(frames.size()):
		var fr: Dictionary = frames[fi] if typeof(frames[fi]) == TYPE_DICTIONARY else {}
		var st_v: Variant = fr.get("state", {})
		if typeof(st_v) != TYPE_DICTIONARY:
			continue
		var st: Dictionary = st_v
		var stlog: Variant = st.get("log", [])
		var new_entries: Array = []
		if typeof(stlog) == TYPE_ARRAY:
			var arr: Array = stlog
			for li in range(arr.size() - 1, -1, -1):
				if typeof(arr[li]) != TYPE_DICTIONARY:
					continue
				var le: Dictionary = arr[li]
				var lid := String(le.get("id", ""))
				if lid != "" and seen_log.has(lid):
					continue
				if lid != "":
					seen_log[lid] = true
				new_entries.append(le)
			for le_v in new_entries:
				var le2: Dictionary = le_v
				var tn := int(le2.get("turnNumber", fr.get("turnNumber", st.get("turnNumber", 1))))
				if tn < 1:
					tn = 1
				log_body.append({
					"t": "T%d" % tn,
					"m": String(le2.get("text", "")),
					"c": "doc" if fi == 0 else "",
				})
		var label := ""
		if not new_entries.is_empty():
			label = String((new_entries.back() as Dictionary).get("text", ""))
		frame_meta[fi] = {"log_body_len": log_body.size(), "label": label}

	var header_lines: Array = [
		{"t": "T1", "m": "RiftAtlas 官方回放 · %s vs %s · %s" % [
			String(seat_names[0]), String(seat_names[1]),
			"BO3" if String(last_st.get("matchFormat", "")) == "bo3" else "BO1"], "c": "gold"},
		{"t": "T1", "m": "规则：%s · 共 %d 回合 · 官方 riftatlas-replay v2 已转换为本机复盘" % [
			"标准" if String(last_st.get("deckRulesMode", "")) == "standard" else "狂野",
			last_turn], "c": "doc"},
		{"t": "T1", "m": "原始战报文本为官方英文日志；棋盘/手牌/牌库/符文/装备/比分按官方逐帧状态还原", "c": "doc"},
	]
	var header_n := header_lines.size()
	var full_log: Array = []
	full_log.append_array(header_lines)
	full_log.append_array(log_body)

	# ---- 逐帧 → snapshots ----
	var uids: Dictionary = {}
	var next_uid_box: Array = [1]
	var snapshots: Array = []
	var cat := _catalog()
	var by_id: Dictionary = cat["by_id"]

	# 帧内装备需要等双方单位 uid 都分配完再挂靠，所以先收同帧所有单位。
	for fi in range(frames.size()):
		if typeof(frames[fi]) != TYPE_DICTIONARY:
			continue
		var fr: Dictionary = frames[fi]
		var st_v: Variant = fr.get("state", {})
		if typeof(st_v) != TYPE_DICTIONARY:
			continue
		var st: Dictionary = st_v
		if String(st.get("phase", "")) != "in_game":
			continue
		var p0 := _get_player_by_seat(st, 0)
		var p1 := _get_player_by_seat(st, 1)
		if p0.is_empty() or p1.is_empty():
			continue
		var players_by_seat: Array = [p0, p1]

		var ps: Array = [{}, {}]
		var units: Array = []
		var gear: Array = [[], []]
		var deployed: Array = [[], []]
		var ambush: Array = [[], []]
		var ambush_loc: Array = [[], []]
		var ambush_turn: Array = [[], []]
		var ambush_paid: Array = [[], []]
		var banished: Array = [[], []]
		var xp: Array = [0, 0]
		var hero_played: Array = [true, true]
		var legend_used: Array = [false, false]
		var pit_active := false
		var unit_cards_by_seat: Array = [[], []]  # [{c, uid, ...}] 等第二遍挂装备

		for side in [0, 1]:
			var p: Dictionary = players_by_seat[side]
			var b_v: Variant = p.get("board", {})
			var b: Dictionary = b_v if typeof(b_v) == TYPE_DICTIONARY else {}
			var rune_field := _runes_of(b.get("runeArea", []))
			var rune_deck := _runes_of(b.get("runeDeck", []))
			var ready_n := 0
			for rf in rune_field:
				if not bool((rf as Dictionary).get("exhausted", false)):
					ready_n += 1
			var hand_cids := _cids_of(b.get("hand", []))
			var deck := _cids_of(b.get("deck", []))
			var trash := _cids_of(b.get("trash", []))
			banished[side] = _cids_of(b.get("banished", []))
			xp[side] = int(b.get("legendXp", 0))
			var champ_v: Variant = b.get("champion", [])
			hero_played[side] = (typeof(champ_v) == TYPE_ARRAY and (champ_v as Array).is_empty())
			var lg_v: Variant = b.get("legend", [])
			if typeof(lg_v) == TYPE_ARRAY and not (lg_v as Array).is_empty() \
					and typeof((lg_v as Array)[0]) == TYPE_DICTIONARY:
				legend_used[side] = bool(((lg_v as Array)[0] as Dictionary).get("exhausted", false))
			ps[side] = {
				"deck": deck,
				"hand": hand_cids,
				"trash": trash,
				"rune_deck": rune_deck,
				"rune_field": rune_field,
				"score": int(b.get("score", 0)),
				"mana": ready_n,
				"runes": rune_field.size(),
				"rune_total": 12,
			}

			var zones := [
				["base", "base"], ["battlefieldA", "bf0"],
				["battlefieldB", "bf1"], ["battlefieldToken", "bf2"],
			]
			for zd in zones:
				var zone := String(zd[0])
				var loc := String(zd[1])
				var arr_v: Variant = b.get(zone, [])
				if typeof(arr_v) != TYPE_ARRAY:
					continue
				for c_v in (arr_v as Array):
					if typeof(c_v) != TYPE_DICTIONARY:
						continue
					var c: Dictionary = c_v
					var code := String(c.get("cardCode", ""))
					var typ := String(c.get("type", "")).to_lower()
					var hidden := bool(c.get("hidden", false))
					var inst_id := String(c.get("id", ""))
					if hidden and loc != "base":
						var hcid := _cid_for(code)
						if hcid == "":
							continue
						(ambush[side] as Array).append(hcid)
						(ambush_loc[side] as Array).append(loc)
						(ambush_turn[side] as Array).append(int(fr.get("turnNumber", 1)))
						(ambush_paid[side] as Array).append(false)
						continue
					if code == "":
						# 指示物（无卡号）：Gold → 金币；Tentacle → 触手
						var nm := String(c.get("name", ""))
						if typ == "gear":
							var guid := _uid_for(uids, inst_id, next_uid_box)
							if guid < 0:
								continue
							(gear[side] as Array).append({
								"uid": guid, "cid": "coin_token", "side": side,
								"host_uid": -1, "empowered": 0, "deployed": false,
								"exhausted": bool(c.get("exhausted", false)),
								"token": true, "is_token": true, "name": "金币",
							})
						elif typ == "unit":
							var tuid := _uid_for(uids, inst_id, next_uid_box)
							if tuid < 0:
								continue
							var zh_name := String(TOKEN_UNIT_NAMES.get(nm, nm))
							var tloc := loc
							var tcol := 2
							var trow := 3
							if tloc == "base":
								tcol = 3
								trow = 0
							elif tloc == "bf1":
								tcol = 4
							elif tloc == "bf2":
								tcol = 3
								pit_active = true
							var tunit := _make_unit(tuid, "", side, tloc, tcol, trow,
								bool(c.get("exhausted", false)))
							tunit["is_token"] = true
							tunit["card"] = {
								"id": "", "name": zh_name, "types": ["Unit"],
								"card_type": "Unit", "might": 1, "is_token": true,
							}
							units.append(tunit)
						continue
					var cid := _cid_for(code)
					if cid == "":
						continue
					if typ == "unit":
						var uid := _uid_for(uids, inst_id, next_uid_box)
						if uid < 0:
							continue
						var loc2 := loc
						var col := 2
						var row := 3
						if loc2 == "base":
							col = 3
							row = 0
						elif loc2 == "bf1":
							col = 4
						elif loc2 == "bf2":
							col = 3
							pit_active = true
						units.append(_make_unit(uid, cid, side, loc2, col, row,
							bool(c.get("exhausted", false))))
					elif typ == "gear":
						(unit_cards_by_seat[side] as Array).append({
							"c": c, "cid": cid, "zone": zone, "loc": loc,
							"inst_id": inst_id, "exhausted": bool(c.get("exhausted", false)),
						})

		# 第二遍：装备 → 已装配（有宿主 uid）/ 基地装备 / 战场部署
		for side in [0, 1]:
			for g_v in (unit_cards_by_seat[side] as Array):
				var ge: Dictionary = g_v
				var gc: Dictionary = ge["c"]
				var guid := _uid_for(uids, String(ge["inst_id"]), next_uid_box)
				if guid < 0:
					continue
				var gcid := String(ge["cid"])
				var host_inst := String(gc.get("attachedToCardId", ""))
				var host_uid := -1
				if host_inst != "" and uids.has(host_inst):
					host_uid = int(uids[host_inst])
				var loc := String(ge["loc"])
				if host_uid >= 0:
					(gear[side] as Array).append({
						"uid": guid, "cid": gcid, "side": side, "host_uid": host_uid,
						"empowered": 0, "deployed": false,
						"exhausted": bool(ge["exhausted"]),
					})
				elif loc == "base":
					(gear[side] as Array).append({
						"uid": guid, "cid": gcid, "side": side, "host_uid": -1,
						"empowered": 0, "deployed": false,
						"exhausted": bool(ge["exhausted"]),
					})
				else:
					var bf_idx := 0 if loc == "bf0" else (1 if loc == "bf1" else 2)
					if bf_idx == 2:
						pit_active = true
						bf_idx = 1
					(deployed[bf_idx] as Array).append({
						"uid": guid, "cid": gcid, "side": side,
						"deployed": true, "exhausted": bool(ge["exhausted"]),
					})

		# 角度 / 行动方
		var active_seat := _seat_of_player(st, id_to_seat, "activeTurnPlayerId")
		if active_seat < 0:
			active_seat = _seat_of_player(st, id_to_seat, "activePlayerId")
		if active_seat < 0:
			active_seat = _seat_of_player(fr, id_to_seat, "actorPlayerId")
		if active_seat < 0:
			active_seat = 0
		var turn_n := int(fr.get("turnNumber", st.get("turnNumber", 1)))
		if turn_n < 1:
			turn_n = 1
		var is_last := fi == last_fi
		var state := {
			"turn": turn_n,
			"side": active_seat,
			"phase": "MAIN",
			"winner": winner_side if is_last else -1,
			"first_side": first_seat,
			"mode": "hotseat",
			"format": "wild",
			"ps": ps,
			"units": units,
			"gear": gear,
			"deployed": deployed,
			"ambush": ambush,
			"ambush_loc": ambush_loc,
			"ambush_turn": ambush_turn,
			"ambush_paid": ambush_paid,
			"banished": banished,
			"xp": xp,
			"hero_played": hero_played,
			"legend_ready": [not bool(legend_used[0]), not bool(legend_used[1])],
			"legend_t_used": legend_used,
			"control": [-1, -1, -1],
			"scored": {},
			"pit_active": pit_active,
			"mana_pool": [0, 0],
			"duel_mana_pool": [0, 0],
			"power_pool": [{}, {}],
			# 官方逐帧自带的局面细节（本机复盘格式原本没有）：
			# · 回合开始 / beginning 阶段结束时各战场是否有单位 —— 官方判断「推进较少」的直接依据
			# · 本回合在哪些战场得分 —— 据守回合归属的权威来源，不必再从征服历史猜
			# · 征服争夺、共享指示物战场 —— 场面争夺过程，首末帧看不出来
			"bf_presence_begin": _seat_bf_presence(st.get("beginningBattlefieldUnitPresenceByPlayer", {}), id_to_seat),
			"bf_presence_post": _seat_bf_presence(st.get("postBeginningBattlefieldUnitPresenceByPlayer", {}), id_to_seat),
			"bf_scored_turn": _seat_bf_presence(st.get("battlefieldScoredThisTurnByPlayer", {}), id_to_seat),
			"conquer_assist": st.get("pendingBattlefieldConquerAssist", {}),
			"shared_token": st.get("sharedBattlefieldToken", {}),
		}
		var fm: Dictionary = frame_meta.get(fi, {"log_body_len": 0, "label": ""})
		var label := String(fm["label"])
		var action_type := String(fr.get("actionType", ""))
		if label == "":
			label = String(ACTION_LABEL.get(action_type, action_type))
		var actor_seat := _seat_of_player(fr, id_to_seat, "actorPlayerId")
		if actor_seat < 0:
			actor_seat = _seat_of_player(fr, id_to_seat, "activePlayerId")
		snapshots.append({
			"seq": snapshots.size(),
			"turn": turn_n,
			"side": active_seat,
			"phase": "MAIN",
			"label": label,
			"log_index": header_n + int(fm["log_body_len"]),
			"rng_state": 0,
			"state": state,
			"fx": [],
			"rt_action": action_type,
			"rt_actor": actor_seat,
			"rt_ms": int(fr.get("elapsedMs", 0)),
		})

	if snapshots.is_empty():
		return {}

	# ---- meta / bundle / setup ----
	var final_scores: Array = [0, 0]
	for seat in [0, 1]:
		var pf := _get_player_by_seat(last_st, seat)
		final_scores[seat] = int((pf.get("board", {}) as Dictionary).get("score", 0))
	var w0_bf_name := ""
	var w1_bf_name := ""
	if bf_cids[0] != "":
		w0_bf_name = String(_card_of(String(bf_cids[0])).get("name", bf_names_off[0]))
	if bf_cids[1] != "":
		w1_bf_name = String(_card_of(String(bf_cids[1])).get("name", bf_names_off[1]))
	if w0_bf_name == "":
		w0_bf_name = String(bf_names_off[0])
	if w1_bf_name == "":
		w1_bf_name = String(bf_names_off[1])
	var deck_name := "%s vs %s" % [String(seat_names[0]), String(seat_names[1])]
	var win_label := "未结束"
	if winner_side >= 0:
		win_label = "%s 胜" % String(seat_names[winner_side])
	var legend0 := String(legend_cids[0])
	var legend1 := String(legend_cids[1])
	var legend1_name := String(_card_of(legend1).get("name", ""))
	var when := _fmt_when(int(root.get("createdAt", 0)))
	var setup := {
		"mode": "hotseat",
		"format": "wild",
		"defer_deal": false,
		"first_side": first_seat,
		"deck": deck_cids[0],
		"opp_deck": deck_cids[1],
		"runes": runes_tpl[0],
		"opp_runes": runes_tpl[1],
		"battlefields": ([bf_cids[0]] if bf_cids[0] != "" else []),
		"opp_battlefields": ([bf_cids[1]] if bf_cids[1] != "" else []),
		"opp_legend": legend1_name,
		"opp_legend_id": legend1,
		"opp_hero_id": String(champ_cids[1]),
	}
	var bundle_sel := {
		"pool_id": "ALL", "pool": "ALL", "format": "wild",
		"use_custom": true, "legend_id": legend0, "hero_id": String(champ_cids[0]),
	}
	var seed_local := 0
	if String(root.get("replayId", "")) != "":
		seed_local = (absi(String(root["replayId"]).hash()) % 2000000000) + 1
	var legend_counts: Array = _legend_ability_counts(frames)
	return {
		"format": "riftbound-replay",
		"version": 1,
		"created": Time.get_datetime_string_from_system(),
		"meta": {
			# 官方回放本身不带本地种子：用 replay_id 派生一个确定性种子，
			# 供本机重建 / 种子码 / 导出战报口径统一（不影响官方帧内容）。
			"seed": seed_local,
			"seed_code": "",
			"ai_strength": "",
			"card_sig": "",
			"mode": "hotseat",
			"first_side": first_seat,
			"winner": winner_side,
			"score": final_scores,
			"turns": last_turn,
			"deck_name": deck_name,
			"deck_name_0": String(seat_names[0]),
			"deck_name_1": String(seat_names[1]),
			"format": "wild",
			"app": "riftatlas-import",
			"source": "riftatlas-replay",
			"source_version": int(data.get("version", 2)),
			"replay_id": String(root.get("replayId", "")),
			"viewer_side": viewer_side,
			"when": when,
			"win_label": win_label,
			"battlefields": [w0_bf_name, w1_bf_name],
			"battlefields_off": [bf_names_off[0], bf_names_off[1]],
			"game_variant": String(last_st.get("gameVariant", "")),
			"match_format": String(last_st.get("matchFormat", "")),
			"deck_rules_mode": String(last_st.get("deckRulesMode", "")),
			"game_number": int(last_st.get("gameNumber", 1)),
		},
		"bundle": bundle_sel,
		"setup": setup,
		"battlefields": [w0_bf_name, w1_bf_name],
		"battlefields_ids": [String(bf_cids[0]), String(bf_cids[1])],
		"opening": opening,
		"decks": {
			"side0": deck_cids[0],
			"side1": deck_cids[1],
			"side0_runes": runes_tpl[0],
			"side1_runes": runes_tpl[1],
		},
		"log": full_log,
		"snapshots": snapshots,
		"legend_counts": legend_counts,
	}


## 传奇技能计数（对齐符文知知 checks.legend.counts 的 activate / empower）：
##   · activate：图例卡 exhausted false→true；同一回合内重复 toggle 只计一次，
##     且跳过 rewind_last_action 帧（避免逐帧状态回滚被当成再次发动）。
##   · empower：图例卡 customLabels 出现 "Empowered" 的次数。
static func _legend_ability_counts(frames: Array) -> Array:
	var counts: Array = [{"activate": 0, "empower": 0}, {"activate": 0, "empower": 0}]
	var prev_ex: Array = [false, false]
	var prev_emp: Array = [false, false]
	var seen: Array = [false, false]
	var act_turns: Array = [{}, {}]
	for fr_v in frames:
		if typeof(fr_v) != TYPE_DICTIONARY:
			continue
		var fr: Dictionary = fr_v
		var st_v: Variant = fr.get("state", null)
		if typeof(st_v) != TYPE_DICTIONARY:
			continue
		var st: Dictionary = st_v
		var act_type := String(fr.get("actionType", ""))
		var turn_n := int(fr.get("turnNumber", st.get("turnNumber", 1)))
		for p_v in (st.get("players", []) as Array):
			if typeof(p_v) != TYPE_DICTIONARY:
				continue
			var p: Dictionary = p_v
			var seat := int(p.get("seat", -1))
			if seat < 0 or seat > 1:
				continue
			var b_v: Variant = p.get("board", {})
			if typeof(b_v) != TYPE_DICTIONARY:
				continue
			var b: Dictionary = b_v
			var lg_v: Variant = b.get("legend", [])
			if typeof(lg_v) != TYPE_ARRAY or (lg_v as Array).is_empty():
				continue
			var l0_v: Variant = (lg_v as Array)[0]
			if typeof(l0_v) != TYPE_DICTIONARY:
				continue
			var l0: Dictionary = l0_v
			var ex := bool(l0.get("exhausted", false))
			var emp := false
			var labels_v: Variant = l0.get("customLabels", [])
			if typeof(labels_v) == TYPE_ARRAY and (labels_v as Array).has("Empowered"):
				emp = true
			if not bool(seen[seat]):
				seen[seat] = true
				prev_ex[seat] = ex
				prev_emp[seat] = emp
				continue
			if act_type != "rewind_last_action":
				if ex and not bool(prev_ex[seat]) and not (act_turns[seat] as Dictionary).has(turn_n):
					(act_turns[seat] as Dictionary)[turn_n] = true
					(counts[seat] as Dictionary)["activate"] = int((counts[seat] as Dictionary)["activate"]) + 1
				if emp and not bool(prev_emp[seat]):
					(counts[seat] as Dictionary)["empower"] = int((counts[seat] as Dictionary)["empower"]) + 1
			prev_ex[seat] = ex
			prev_emp[seat] = emp
	return counts


static func _make_unit(uid: int, cid: String, side: int, loc: String, col: int, row: int,
		exhausted: bool) -> Dictionary:
	return {
		"uid": uid, "cid": cid, "side": side, "loc": loc, "col": col, "row": row,
		"exhausted": exhausted, "damage": 0, "buff_s": 0, "gain": 0, "empowered": 0,
		"assault_s": 0, "defender_s": 0, "attacking": false, "defending": false,
		"stunned": false, "immune": false, "prevent_d": 0, "prevent_next_d": false,
		"spell_damaged": false, "t_used": false, "wander_s": false, "move_count": 0,
		"match_turn": -1, "conquer_ready_done": false, "ns_done": false,
		"untargetable_turn": 0, "xp_on_win": 0, "damage_double": false,
		"exhaust_modes_used": [],
	}