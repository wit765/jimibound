extends RefCounted
## 战报分析（复盘洞察）：输入本机 riftbound-replay 字典（含 RiftatlasReplay
## 转换后的官方回放），输出与「符文知知」对局复盘同维度的结构化分析：
##   · 逐回合比分/行动方/出牌/手牌/资源差/场面差
##   · 胜率走势（本机启发式估算，非符文知知模型）、关键回合与主要原因
##   · 高光时刻 / 解说要点 / 每回合中文解说
##   · 本局表现检查：法力利用率、英雄表现、传奇技能次数、抽牌数、战场得分
##   · 双方资源差距走势（符文/场面/手牌/比分）
## 注意：
##   · 官方回放缺少伤害/临时战力/控制权等瞬态字段，场面战力按牌面战力累计；
##   · 官方日志为英文，这里按固定句式翻成中文动作描述；
##   · 符文知知的「相似局面历史打法倾向（抢分/沉淀/留费威慑）」来自其历史库；
##     本机用根目录 8 局真人对局对位符文知知后整理的 56 个相似局面查表 + 分段回退，
##     明确标注来源，不冒充满血历史库。

const HUMAN_SAMPLE_GAMES := 8
const HUMAN_SAMPLE_TURNS := 85
## 真人对局历史局面查表（8 局 85 回合，键 = 回合,行动方回合前比分,对手回合前比分,行动方本回合得分,行动方是否视角方 p1）。
## 来自 2026-12-19 把根目录真人对局导入符文知知后的观察：官方 tactics 是按相似局面查历史库，
## 不是本回合动作归类；这里用这 56 个有倾向样本做近似查表，未见过的局面回退到分段均值。
const HUMAN_TACTICS_KEYS := {
	"10,2,6,2,1": [["抢分", 53], ["沉淀", 36], ["留费威慑", 11]],
	"10,3,5,2,0": [["抢分", 53], ["沉淀", 36], ["留费威慑", 11]],
	"10,3,5,3,1": [["抢分", 53], ["沉淀", 36], ["留费威慑", 11]],
	"10,4,3,1,0": [["抢分", 83], ["沉淀", 11], ["留费威慑", 6]],
	"10,4,5,3,0": [["抢分", 83], ["沉淀", 11], ["留费威慑", 6]],
	"10,4,6,1,1": [["抢分", 53], ["沉淀", 36], ["留费威慑", 11]],
	"11,5,5,2,1": [["抢分", 85], ["沉淀", 11], ["留费威慑", 4]],
	"11,5,6,0,0": [["抢分", 85], ["沉淀", 11], ["留费威慑", 4]],
	"11,6,4,1,0": [["抢分", 69], ["沉淀", 28], ["留费威慑", 3]],
	"12,5,5,0,0": [["抢分", 85], ["沉淀", 11], ["留费威慑", 4]],
	"3,0,0,0,0": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"3,0,0,1,0": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"3,0,0,1,1": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"4,0,0,1,0": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"4,0,0,1,1": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"4,0,1,0,0": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"4,0,1,0,1": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"4,0,1,1,0": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"4,0,1,1,1": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"4,0,1,2,0": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]],
	"5,0,1,1,1": [["抢分", 60], ["沉淀", 29], ["留费威慑", 11]],
	"5,0,1,2,0": [["抢分", 60], ["沉淀", 29], ["留费威慑", 11]],
	"5,0,1,2,1": [["抢分", 60], ["沉淀", 29], ["留费威慑", 11]],
	"5,1,0,1,0": [["抢分", 56], ["沉淀", 29], ["留费威慑", 15]],
	"5,1,0,1,1": [["抢分", 60], ["沉淀", 29], ["留费威慑", 11]],
	"5,1,1,0,1": [["留费威慑", 58], ["沉淀", 42]],
	"5,1,1,1,0": [["抢分", 60], ["沉淀", 29], ["留费威慑", 11]],
	"5,1,2,1,1": [["抢分", 60], ["沉淀", 29], ["留费威慑", 11]],
	"6,0,2,1,1": [["抢分", 59], ["沉淀", 22], ["留费威慑", 19]],
	"6,0,2,2,0": [["抢分", 59], ["沉淀", 22], ["留费威慑", 19]],
	"6,1,1,1,0": [["抢分", 56], ["沉淀", 29], ["留费威慑", 15]],
	"6,1,1,2,0": [["抢分", 56], ["沉淀", 29], ["留费威慑", 15]],
	"6,1,2,0,1": [["留费威慑", 58], ["沉淀", 42]],
	"6,1,2,1,1": [["抢分", 56], ["沉淀", 29], ["留费威慑", 15]],
	"6,1,2,3,0": [["抢分", 64], ["沉淀", 21], ["留费威慑", 15]],
	"6,2,2,2,0": [["抢分", 64], ["沉淀", 21], ["留费威慑", 15]],
	"7,1,2,2,1": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"7,1,3,1,1": [["抢分", 59], ["沉淀", 22], ["留费威慑", 19]],
	"7,2,1,2,0": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"7,2,2,1,1": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"7,2,2,2,0": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"7,2,4,1,1": [["抢分", 59], ["沉淀", 22], ["留费威慑", 19]],
	"8,1,4,1,1": [["抢分", 59], ["沉淀", 22], ["留费威慑", 19]],
	"8,1,4,2,1": [["抢分", 59], ["沉淀", 22], ["留费威慑", 19]],
	"8,2,3,1,0": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"8,2,3,2,0": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"8,2,4,2,1": [["抢分", 59], ["沉淀", 22], ["留费威慑", 19]],
	"8,3,2,1,0": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"8,4,3,3,0": [["抢分", 75], ["沉淀", 19], ["留费威慑", 6]],
	"9,2,4,1,1": [["抢分", 53], ["沉淀", 36], ["留费威慑", 11]],
	"9,3,3,2,1": [["抢分", 83], ["沉淀", 11], ["留费威慑", 6]],
	"9,3,4,2,1": [["抢分", 83], ["沉淀", 11], ["留费威慑", 6]],
	"9,3,7,1,1": [["抢分", 53], ["沉淀", 36], ["留费威慑", 11]],
	"9,4,2,2,0": [["抢分", 67], ["沉淀", 28], ["留费威慑", 5]],
	"9,4,3,1,0": [["抢分", 83], ["沉淀", 11], ["留费威慑", 6]],
	"9,4,4,2,0": [["抢分", 83], ["沉淀", 11], ["留费威慑", 6]],
}
## 观察到的「无历史倾向」局面（T1-T2 一律无；其余为当时无相似样本的 late/early 状态）
const HUMAN_TACTICS_ABSENT := ["3,0,0,0,1", "12,5,7,2,0", "11,5,7,0,1", "11,3,5,2,1"]
const HUMAN_TACTICS_FALLBACK := [
	{"max_turn": 4, "label": "T3-T4", "options": [["抢分", 71], ["沉淀", 22], ["留费威慑", 7]]},
	{"max_turn": 6, "label": "T5-T6", "options": [["抢分", 52], ["沉淀", 29], ["留费威慑", 19]]},
	{"max_turn": 8, "label": "T7-T8", "options": [["抢分", 69], ["沉淀", 20], ["留费威慑", 11]]},
	{"max_turn": 10, "label": "T9-T10", "options": [["抢分", 67], ["沉淀", 25], ["留费威慑", 8]]},
	{"max_turn": 999, "label": "T11+", "options": [["抢分", 81], ["沉淀", 15], ["留费威慑", 4]]},
]

const DOMAIN_LABEL := {
	"fury": "炽烈", "calm": "翠意", "mind": "灵光",
	"body": "摧破", "chaos": "混沌", "order": "序理",
}

static var _cat_cache: Dictionary = {}
static var _en_names_cache: Dictionary = {}


static func _catalog() -> Dictionary:
	if not _cat_cache.is_empty():
		return _cat_cache
	var by_id: Dictionary = {}
	var f := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			for c_v in ((parsed as Dictionary).get("cards", []) as Array):
				if typeof(c_v) == TYPE_DICTIONARY:
					var cid := String((c_v as Dictionary).get("id", ""))
					if cid != "":
						by_id[cid] = c_v
						var en := String((c_v as Dictionary).get("name_en", "")).strip_edges().to_lower()
						if en != "" and not _en_names_cache.has(en):
							_en_names_cache[en] = String((c_v as Dictionary).get("name", cid))
	_cat_cache = by_id
	return _cat_cache


static func _card(cid: String) -> Dictionary:
	return (_catalog().get(cid, {}) as Dictionary)


static func _en_card(name: String) -> String:
	var k := name.strip_edges().to_lower()
	return String(_en_names_cache.get(k, name))


static func _card_name(cid: String, fallback: String = "") -> String:
	if cid == "coin_token":
		return "金币"
	if cid == "bomb_token":
		return "炸弹"
	var cd := _card(cid)
	if not cd.is_empty():
		return String(cd.get("name", cid))
	return fallback if fallback != "" else cid


static func _card_might(cid: String, fallback: int = 0) -> int:
	var cd := _card(cid)
	if cd.is_empty():
		return fallback
	var mv: Variant = cd.get("might", fallback)
	if mv == null:
		return fallback
	return int(mv)


static func _card_types(cid: String) -> Array:
	var cd := _card(cid)
	return (cd.get("types", []) as Array) if not cd.is_empty() else []


# ---------- 状态读取 ----------

static func _score(st: Dictionary, side: int) -> int:
	var ps: Array = st.get("ps", [])
	if side < ps.size() and typeof(ps[side]) == TYPE_DICTIONARY:
		return int((ps[side] as Dictionary).get("score", 0))
	return 0


static func _ps_field(st: Dictionary, side: int, key: String) -> Array:
	var ps: Array = st.get("ps", [])
	if side < ps.size() and typeof(ps[side]) == TYPE_DICTIONARY:
		var v: Variant = (ps[side] as Dictionary).get(key, [])
		if typeof(v) == TYPE_ARRAY:
			return v as Array
	return []


static func _rune_count(st: Dictionary, side: int) -> int:
	return _ps_field(st, side, "rune_field").size()


static func _hand_count(st: Dictionary, side: int) -> int:
	return _ps_field(st, side, "hand").size()


static func _hand_names(st: Dictionary, side: int) -> Array:
	var out: Array = []
	for cid in _ps_field(st, side, "hand"):
		out.append(_card_name(String(cid)))
	return out


static func _units_of(st: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for u_v in (st.get("units", []) as Array):
		if typeof(u_v) == TYPE_DICTIONARY:
			var u: Dictionary = u_v
			out[int(u.get("uid", -1))] = u
	return out


static func _unit_name(u: Dictionary) -> String:
	var cid := String(u.get("cid", ""))
	var cd: Dictionary = u.get("card", {}) if typeof(u.get("card", {})) == TYPE_DICTIONARY else {}
	var fb := String(cd.get("name", ""))
	return _card_name(cid, fb)


static func _unit_might(u: Dictionary) -> int:
	var cid := String(u.get("cid", ""))
	var cd: Dictionary = u.get("card", {}) if typeof(u.get("card", {})) == TYPE_DICTIONARY else {}
	var fmv: Variant = cd.get("might", 0)
	var base := _card_might(cid, int(fmv) if fmv != null else 0)
	return base + int(u.get("buff_s", 0)) + int(u.get("gain", 0))


static func _might_sum(st: Dictionary, side: int) -> int:
	var total := 0
	for u_v in (st.get("units", []) as Array):
		if typeof(u_v) == TYPE_DICTIONARY and int((u_v as Dictionary).get("side", -1)) == side:
			total += maxi(0, _unit_might(u_v as Dictionary))
	return total


static func _ambush_list(st: Dictionary, side: int) -> Array:
	var out: Array = []
	var arr: Array = []
	if side < (st.get("ambush", []) as Array).size():
		arr = (st.get("ambush", []) as Array)[side] as Array
	var locs: Array = []
	if side < (st.get("ambush_loc", []) as Array).size():
		locs = (st.get("ambush_loc", []) as Array)[side] as Array
	for i in range(arr.size()):
		out.append({"cid": String(arr[i]), "loc": String(locs[i]) if i < locs.size() else "bf0"})
	return out


static func _gear_list(st: Dictionary) -> Array:
	var out: Array = []
	for side in [0, 1]:
		for g_v in (((st.get("gear", [[], []]) as Array)[side]) as Array):
			if typeof(g_v) == TYPE_DICTIONARY:
				var g: Dictionary = g_v
				out.append({"side": side, "cid": String(g.get("cid", "")),
					"host": int(g.get("host_uid", -1)), "zone": "gear"})
	for bf in range((st.get("deployed", []) as Array).size()):
		for g2_v in (((st.get("deployed", []) as Array)[bf]) as Array):
			if typeof(g2_v) == TYPE_DICTIONARY:
				var g2: Dictionary = g2_v
				out.append({"side": int(g2.get("side", 0)), "cid": String(g2.get("cid", "")),
					"host": -1, "zone": "bf%d" % bf})
	return out


static func _bf_cn(loc: String, meta: Dictionary) -> String:
	var bfs: Array = meta.get("battlefields", ["战场 A", "战场 B"])
	if loc == "base":
		return "基地"
	if loc == "bf0":
		return String(bfs[0]) if bfs.size() > 0 else "战场 A"
	if loc == "bf1":
		return String(bfs[1]) if bfs.size() > 1 else "战场 B"
	if loc == "bf2":
		return "男爵巢穴"
	return loc


## 官方英文战场名 → 中文名（meta.battlefields_off 是官方英文名）。
static func _off_bf_name(name: String, meta: Dictionary) -> String:
	var off: Array = meta.get("battlefields_off", [])
	var cn: Array = meta.get("battlefields", [])
	for i in range(off.size()):
		if String(off[i]).to_lower() == name.to_lower() and i < cn.size():
			return String(cn[i])
	# 日志里常见 "Baron Pit"
	if name.to_lower() == "baron pit":
		return "男爵巢穴"
	return name


static func _off_zone(name: String, meta: Dictionary) -> String:
	var low := name.to_lower()
	if low == "base":
		return "基地"
	if low == "hand":
		return "手牌"
	if low == "deck":
		return "牌库"
	if low == "trash":
		return "废牌堆"
	if low == "banished":
		return "放逐区"
	return _off_bf_name(name, meta)


# ---------- 本机战报兼容层 ----------
## 本机战报（MatchReport 导出）与官方 RiftAtlas 转换件的日志口径不同：
##  · 官方：英文 "Nicholas conquered ... and scored 1."，玩家名即行动方；
##  · 本机：中文 "AI 打出「X」…"，每回合双方各有一段，行动方不带名字。
## 分析器原本只认英文，导致本机战报的 plays/draws/法力/征服据守全为空，
## 「本局表现检查」出现 0% / 0 张 / 征服 0 的假数据。
## 兼容做法：用快照的 log_index → side 还原每条中文日志的行动方，再填进同一套 stats。

## 是否本机原生战报（官方转换件带 source=riftatlas-replay）。
static func _is_native(meta: Dictionary) -> bool:
	return String(meta.get("source", "")) != "riftatlas-replay"


## 由快照序列还原每条日志的行动方：快照在 log_index=L 处记录了 side，
## 则日志 [上一快照 log_index, L) 都属于该 side。
static func _build_log_side(snaps: Array, log_len: int) -> Array:
	var side_of: Array = []
	side_of.resize(log_len)
	side_of.fill(-1)
	var prev := 0
	var last_side := 0
	for sp_v in snaps:
		var sp: Dictionary = sp_v
		var li := int(sp.get("log_index", 0))
		var sd := int(sp.get("side", 0))
		if li > prev:
			for i in range(prev, mini(li, log_len)):
				side_of[i] = sd
			prev = li
		last_side = sd
	for i in range(prev, log_len):
		side_of[i] = last_side
	return side_of


## 本机中文日志里的「战场 A/B」→ 战报 meta.battlefields 的中文名。
static func _native_bf(raw: String, meta: Dictionary) -> String:
	var bfs: Array = meta.get("battlefields", [])
	var t := raw.strip_edges()
	if t == "战场 A" or t == "战场A":
		return String(bfs[0]) if bfs.size() > 0 else "战场 A"
	if t == "战场 B" or t == "战场B":
		return String(bfs[1]) if bfs.size() > 1 else "战场 B"
	if t.find("男爵") >= 0:
		return "男爵巢穴"
	return t


## 本机战报日志里的结算/系统噪音（不属于玩家动作，不进 plays）。
static func _native_noise(text: String) -> bool:
	var patterns := [
		"让过", "法术对决", "手牌快照", "优先行动权", "结算链", "进入战场",
		"结算链清空", "承伤", "唤醒", "本回合承伤", "Awaken", "Ending：",
		"开局：", "卡池 ", "构筑规则", "严格回合制", "同名英雄", "传奇「",
		"被指定为目标", "变为活跃", "效果落空", "未能", "增援己方",
		"该战场本就是你控制", "伤害分配完成", "守方全灭", "无单位",
		"本回合在战场", "上限", "回收符文支付符能", "资源池：支付",
		"回收 ", "生成 ", "被无效化", "返回", "查看", "效果结算",
		"新对局", "玩家使用自建卡组", "选择不调度", "调度", "──",
		"赛制", "先手", "对决结束", "对决开始", "焦点", "本单位",
		"全灭", "控制战场", "清空", "重置", "回合 T", "回合开始",
		"回合结束", "当时", "触发条件", "无效化", "不进入废牌堆",
	]
	for p in patterns:
		if text.find(p) >= 0:
			return true
	return false


## 本机中文日志 → 与官方同一套 stats / plays。
static func _parse_log_plays_native(lines: Array, gidx: Array, log_side: Array,
		names: Array, meta: Dictionary, stats: Dictionary) -> Array:
	var plays: Array = []
	for li in range(lines.size()):
		var text := String((lines[li] as Dictionary).get("m", "")).strip_edges()
		if text == "":
			continue
		var gi := int(gidx[li]) if li < gidx.size() else -1
		var side := int(log_side[gi]) if gi >= 0 and gi < log_side.size() else -1
		if side < 0 or side > 1:
			continue
		var who := _side_label(names, side)
		var mm: RegExMatch
		# 征服得分：+1 分 · 征服 Conquer · 战场 A → AI 1/9
		mm = _re("^\\+(\\d+) 分 · 征服 Conquer · (.*?) →", text)
		if mm != null:
			var bf := _native_bf(mm.get_string(2), meta)
			plays.append("%s 征服 %s，得 %s 分" % [who, bf, mm.get_string(1)])
			(stats["conquer"] as Array).append({"side": side, "bf": bf, "n": int(mm.get_string(1))})
			(stats["score_events"] as Array).append({"kind": "conquer", "side": side,
				"bf": bf, "n": int(mm.get_string(1))})
			continue
		# 据守得分：+1 分 · 据守 Hold · 战场 A → AI 2/9
		mm = _re("^\\+(\\d+) 分 · 据守 Hold · (.*?) →", text)
		if mm != null:
			var bf2 := _native_bf(mm.get_string(2), meta)
			plays.append("%s 据守 %s，得 %s 分" % [who, bf2, mm.get_string(1)])
			var hlist: Array = stats["hold"]
			hlist.append({"side": side, "bf": bf2, "n": int(mm.get_string(1))})
			(stats["score_events"] as Array).append({"kind": "hold", "side": side,
				"bf": bf2, "n": int(mm.get_string(1)), "ref": hlist.size() - 1,
				"bf_explicit": true})
			continue
		# 抽牌：Draw：抽 1 张，手牌 5 张
		mm = _re("^Draw：抽 (\\d+) 张", text)
		if mm != null:
			var n := int(mm.get_string(1))
			(stats["draws"] as Dictionary)[side] = int((stats["draws"] as Dictionary).get(side, 0)) + n
			(stats["draw_kinds"] as Dictionary)[str(side) + "|turn_draw"] = \
				int((stats["draw_kinds"] as Dictionary).get(str(side) + "|turn_draw", 0)) + n
			plays.append("%s 抽 %d 张牌" % [who, n])
			continue
		mm = _re("^Channel：召出 (\\d+) 枚符文", text)
		if mm != null:
			plays.append("%s 召出 %s 枚符文" % [who, mm.get_string(1)])
			continue
		# 打牌花费的法力即消耗的符文，计入能量使用（口径与官方 paid E 对齐）。
		mm = _re("法力 (\\d+)", text)
		if text.find("打出") >= 0 and mm != null:
			var cost := int(mm.get_string(1))
			(stats["paid_e"] as Dictionary)[side] = int((stats["paid_e"] as Dictionary).get(side, 0)) + cost
			var cm := _re("「([^」]+)」", text)
			var cname := _en_card(cm.get_string(1)) if cm != null and _en_card(cm.get_string(1)) != cm.get_string(1) \
				else (cm.get_string(1) if cm != null else "牌")
			plays.append("%s 打出 %s（法力 %d）" % [who, cname, cost])
			continue
		mm = _re("「([^」]+)」移动 (.*?) → (.*?)(?: ·|$)", text)
		if mm != null:
			plays.append("%s 把 %s 从 %s 移到 %s" % [who, mm.get_string(1),
				_native_bf(mm.get_string(2), meta), _native_bf(mm.get_string(3), meta)])
			continue
		if _native_noise(text):
			continue
		if plays.size() < 40:
			plays.append("%s：%s" % [who, text])
	return plays


# ---------- 官方英文日志 → 中文动作 ----------

static func _parse_log_plays(lines: Array, names: Array, meta: Dictionary, turn_actor: int,
		stats: Dictionary) -> Array:
	var plays: Array = []
	var poke: Dictionary = {}
	# 支付记录：真人对局有「rewound to before their last action」（撤销上一步），
	# 撤销时要回滚上一次 paid 的能量/符能，否则 7EV62 T9 会把 8 点已撤销的费用算进去。
	var last_pay: Array = [{"e": 0, "p": 0}, {"e": 0, "p": 0}]
	for le_v in lines:
		if typeof(le_v) != TYPE_DICTIONARY:
			continue
		var text := String((le_v as Dictionary).get("m", ""))
		if text == "":
			continue
		var side := -1
		for s in [0, 1]:
			var nm := String(names[s])
			if nm != "" and text.begins_with(nm + " "):
				side = s
				break
		if side < 0:
			continue
		var who := String(names[side])
		var body := text.substr(who.length() + 1)
		var mm: RegExMatch
		mm = _re("^conquered (.*?) and scored (\\d+)\\.$", body)
		if mm != null:
			var bf := _off_bf_name(mm.get_string(1), meta)
			plays.append("%s 征服 %s，得 %s 分" % [who, bf, mm.get_string(2)])
			(stats["conquer"] as Array).append({"side": side, "bf": bf, "n": int(mm.get_string(2))})
			(stats["score_events"] as Array).append({"kind": "conquer", "side": side, "bf": bf, "n": int(mm.get_string(2))})
			continue
		mm = _re("^scored (\\d+) at turn start\\.", body)
		if mm != null:
			plays.append("%s 据守得分 %s 分" % [who, mm.get_string(1)])
			(stats["hold"] as Array).append({"side": side, "bf": "", "n": int(mm.get_string(1))})
			(stats["score_events"] as Array).append({"kind": "hold", "side": side, "bf": "", "n": int(mm.get_string(1)), "ref": (stats["hold"] as Array).size() - 1})
			continue
		mm = _re("^drew (\\d+) cards?\\.$", body)
		if mm != null:
			(stats["draws"] as Dictionary)[side] = int((stats["draws"] as Dictionary).get(side, 0)) + int(mm.get_string(1))
			plays.append("%s 抽 %s 张牌" % [who, mm.get_string(1)])
			continue
		# 官方「抽牌数」把从牌库移入手牌也算抽牌（技能抽牌 / 检索）。
		# 日志句式："moved <card> from deck to hand." / "moved a card from deck to hand."
		# 与上面的 drew N 合计才是官方口径；只数 drew 会系统性少算一半以上。
		mm = _re("^moved (.+?) from deck to hand\\.$", body)
		if mm != null:
			(stats["draws"] as Dictionary)[side] = int((stats["draws"] as Dictionary).get(side, 0)) + 1
			(stats["draw_kinds"] as Dictionary)[str(side) + "|deck_to_hand"] = \
				int((stats["draw_kinds"] as Dictionary).get(str(side) + "|deck_to_hand", 0)) + 1
			plays.append("%s 从牌库抽 1 张牌（%s）" % [who, _en_card(mm.get_string(1))])
			continue
		# 起手调度重抽："finalized mulligan (N recycled, M redrawn)." 的 M 也是抽牌。
		mm = _re("^finalized mulligan \\(\\d+ recycled, (\\d+) redrawn\\)\\.\\.$", body)
		if mm == null:
			mm = _re("^finalized mulligan \\(\\d+ recycled, (\\d+) redrawn\\)\\.", body)
		if mm != null:
			var redrawn := int(mm.get_string(1))
			(stats["draws"] as Dictionary)[side] = int((stats["draws"] as Dictionary).get(side, 0)) + redrawn
			(stats["draw_kinds"] as Dictionary)[str(side) + "|mulligan"] = \
				int((stats["draw_kinds"] as Dictionary).get(str(side) + "|mulligan", 0)) + redrawn
			plays.append("%s 调度重抽 %d 张牌" % [who, redrawn])
			continue
		mm = _re("^channeled (\\d+) runes?\\.$", body)
		if mm != null:
			plays.append("%s 召出 %s 枚符文" % [who, mm.get_string(1)])
			continue
		mm = _re("^paid (\\d+)E(?: / (\\d+)P)?", body)
		if mm != null:
			var pe := int(mm.get_string(1))
			var pp := int(mm.get_string(2)) if mm.get_string(2).is_valid_int() else 0
			(stats["paid_e"] as Dictionary)[side] = int((stats["paid_e"] as Dictionary).get(side, 0)) + pe
			(stats["paid_p"] as Dictionary)[side] = int((stats["paid_p"] as Dictionary).get(side, 0)) + pp
			last_pay[side] = {"e": pe, "p": pp}
			continue
		mm = _re("^rewound to before their last action\\.$", body)
		if mm != null:
			var lp: Dictionary = last_pay[side]
			var le := int(lp.get("e", 0))
			var lpv := int(lp.get("p", 0))
			if le > 0:
				(stats["paid_e"] as Dictionary)[side] = maxi(0, int((stats["paid_e"] as Dictionary).get(side, 0)) - le)
			if lpv > 0:
				(stats["paid_p"] as Dictionary)[side] = maxi(0, int((stats["paid_p"] as Dictionary).get(side, 0)) - lpv)
			last_pay[side] = {"e": 0, "p": 0}
			plays.append("%s 撤销了上一步动作" % who)
			continue
		mm = _re("^exhausted (\\d+) (?:[A-Za-z]+ )?runes?\\.$", body)
		if mm != null:
			(stats["exhaust_runes"] as Dictionary)[side] = int((stats["exhaust_runes"] as Dictionary).get(side, 0)) + int(mm.get_string(1))
			continue
		mm = _re("^recycled (\\d+) (?:[A-Za-z]+ )?runes?\\.$", body)
		if mm != null:
			(stats["recycle_runes"] as Dictionary)[side] = int((stats["recycle_runes"] as Dictionary).get(side, 0)) + int(mm.get_string(1))
			continue
		mm = _re("^moved (.+?) from hand to trash\\.$", body)
		if mm != null:
			plays.append("%s 弃置 %s" % [who, _en_card(mm.get_string(1))])
			continue
		mm = _re("^moved (.+?) from (.*?) to trash\\.$", body)
		if mm != null:
			plays.append("%s 的 %s 离场（%s）" % [who, _en_card(mm.get_string(1)), _off_zone(mm.get_string(2), meta)])
			continue
		mm = _re("^moved a hidden card to (.*?)\\.$", body)
		if mm != null:
			plays.append("%s 暗置一张牌到 %s" % [who, _off_zone(mm.get_string(1), meta)])
			continue
		mm = _re("^moved (.+?) from (.+?) to (.+?)\\.$", body)
		if mm != null:
			plays.append("%s 把 %s 从 %s 移到 %s" % [who, _en_card(mm.get_string(1)),
				_off_zone(mm.get_string(2), meta), _off_zone(mm.get_string(3), meta)])
			continue
		mm = _re("^moved (.+?) to (.+?)\\.$", body)
		if mm != null:
			plays.append("%s 把 %s 移到 %s" % [who, _en_card(mm.get_string(1)), _off_zone(mm.get_string(2), meta)])
			continue
		mm = _re("^moved top card to trash\\.$", body)
		if mm != null:
			plays.append("%s 牌库顶牌进入废牌堆" % who)
			continue
		mm = _re("^played (.+?) from hand to (.+?)\\.$", body)
		if mm != null:
			plays.append("%s 在 %s 打出 %s" % [who, _off_zone(mm.get_string(2), meta), _en_card(mm.get_string(1))])
			continue
		mm = _re("^played (.+?) from trash to (.+?)\\.$", body)
		if mm != null:
			plays.append("%s 从废牌堆打出 %s 到 %s" % [who, _en_card(mm.get_string(1)), _off_zone(mm.get_string(2), meta)])
			continue
		mm = _re("^played (.*?) token to base\\.$", body)
		if mm != null:
			plays.append("%s 在基地生成 %s 指示物" % [who, _en_card(mm.get_string(1))])
			continue
		mm = _re("^equipped (.+?) to (.+?)\\.$", body)
		if mm != null:
			plays.append("%s 将 %s 装备给 %s" % [who, _en_card(mm.get_string(1)), _en_card(mm.get_string(2))])
			continue
		mm = _re("^revealed (.+?) on the board\\.$", body)
		if mm != null:
			plays.append("%s 翻开 %s" % [who, _en_card(mm.get_string(1))])
			continue
		mm = _re("^revealed (.+?) from looked-at deck cards\\.$", body)
		if mm != null:
			plays.append("%s 查看牌库顶并亮出 %s" % [who, _en_card(mm.get_string(1))])
			continue
		mm = _re("^put a hidden card to (.*?)\\.$", body)
		if mm != null:
			plays.append("%s 暗置一张牌到 %s" % [who, _off_zone(mm.get_string(1), meta)])
			continue
		mm = _re("^performed card activity\\.$", body)
		if mm != null:
			plays.append("%s 发动传奇技能" % who)
			continue
		if body.begins_with("looked at top "):
			poke[side] = who + " 查看牌库顶"
			continue
		if body.begins_with("exhausted ") or body.begins_with("closed deck peek") 				or body.begins_with("recycled ") or body.begins_with("readied ") 				or body.begins_with("passed focus") or body.begins_with("set score") 				or body.begins_with("adjusted floating") or body.begins_with("ended ") 				or body.begins_with("finished ") or body.begins_with("locked in") 				or body.begins_with("chose ") or body.begins_with("chooses ") 				or body.begins_with("finalized ") or body.begins_with("requested ") 				or body.begins_with("canceled ") or body.begins_with("conceded ") 				or body.begins_with("rolled ") or body.begins_with("wins initiative") 				or body.begins_with("must choose") or body.begins_with("moved a card") 				or body.begins_with("moved a hidden card"):
			continue
		if plays.size() < 40:
			plays.append("%s：%s" % [who, body])
	for k in poke.keys():
		plays.append(String(poke[k]))
	return plays


static func _re(pattern: String, text: String) -> RegExMatch:
	var re := RegEx.new()
	if re.compile(pattern) != OK:
		return null
	return re.search(text)


## 从官方逐帧快照里提取「首末帧看不到」的局面细节。
## 这些字段由 RiftatlasReplay 从官方帧原样带过来：
##   rt_action 分布（征服争夺/单位离场次数）、bf_presence_begin/post（战场存在变化）、
##   bf_scored_turn（本回合得分战场）、conquer_assist（争夺意图）。
static func _frame_details(group: Array, actor: int, meta: Dictionary) -> Dictionary:
	var acts: Dictionary = {}
	var presence_begin: Dictionary = {}
	var presence_post: Dictionary = {}
	var scored: Dictionary = {}
	var has_assist := false
	for g_v in group:
		var g: Dictionary = g_v
		var at := String(g.get("rt_action", ""))
		if at != "":
			acts[at] = int(acts.get(at, 0)) + 1
		var st: Dictionary = g.get("state", {})
		for key in ["bf_presence_begin", "bf_presence_post", "bf_scored_turn"]:
			var v: Variant = st.get(key, {})
			if typeof(v) != TYPE_DICTIONARY or (v as Dictionary).is_empty():
				continue
			var dst: Dictionary = presence_begin if key == "bf_presence_begin" 				else (presence_post if key == "bf_presence_post" else scored)
			for side_key in (v as Dictionary).keys():
				dst[str(side_key)] = (v as Dictionary)[side_key]
		if typeof(st.get("conquer_assist", {})) == TYPE_DICTIONARY 				and not (st.get("conquer_assist", {}) as Dictionary).is_empty():
			has_assist = true
	# 行动方本回合的争夺 / 离场次数
	var focus_fights := int(acts.get("battlefield_conquer_pass_focus", 0))
	var trashes := int(acts.get("move_cards_to_trash_batch", 0))
	return {
		"actions": acts,
		"focus_fights": focus_fights,
		"trash_batches": trashes,
		"presence_begin": presence_begin,
		"presence_post": presence_post,
		"scored_zones": scored,
		"had_conquer_assist": has_assist,
	}


static func _side_label(names: Array, side: int) -> String:
	if side >= 0 and side < names.size():
		return String(names[side])
	return "玩家 %d" % (side + 1)


# ---------- 胜率估算 ----------

## 局面特征（side 0 视角）。bf = 战场控制代理：双方各自主战力占优的战场数之差。
## 官方回放 control 字段全为 -1，故用「各 bf 上单位战力归属」近似场面控制。
static func _position_features(st: Dictionary) -> Dictionary:
	var bf_might: Dictionary = {}
	for u_v in (st.get("units", []) as Array):
		if typeof(u_v) != TYPE_DICTIONARY:
			continue
		var u: Dictionary = u_v
		var loc := String(u.get("loc", "base"))
		if not loc.begins_with("bf"):
			continue
		var side := int(u.get("side", 0))
		if not bf_might.has(loc):
			bf_might[loc] = [0, 0]
		(bf_might[loc] as Array)[side] = int((bf_might[loc] as Array)[side]) + maxi(0, _unit_might(u))
	var ctrl := [0, 0]
	for loc in bf_might.keys():
		var mm: Array = bf_might[loc]
		if int(mm[0]) > int(mm[1]):
			ctrl[0] += 1
		elif int(mm[1]) > int(mm[0]):
			ctrl[1] += 1
	return {
		"sd": float(_score(st, 0) - _score(st, 1)),
		"md": float(_might_sum(st, 0) - _might_sum(st, 1)),
		"rd": float(_rune_count(st, 0) - _rune_count(st, 1)),
		"hd": float(_hand_count(st, 0) - _hand_count(st, 1)),
		"bf": float(ctrl[0] - ctrl[1]),
	}


## 启发式胜率（side 0 视角，0..1）。
## 权重来自 tools/art_pipeline/fit_win_model.py 对官方三局 35 回合的反向试探：
##   局面基线 = 比分差 0.36 + 场面战力 0.13 + 符文 0.06 + 手牌 0.20 + 战场控制 0.17 + 行动方 0.15
##   极端领先时以 lead 系数继续放大（官方曲线在 8 分附近陡峭）。
## 明确不是符文知知的数千局模型；回合涨跌由基线随局面自然变化。
## 曾试探叠加投入动量修正，拟合出虚高胜率，已回退为 0（_tempo_adjust 保留接口）。
static func _board_parts(st: Dictionary, side: int) -> Dictionary:
	var base_m := 0
	var bf_m := 0
	var n_units := 0
	for u_v in (st.get("units", []) as Array):
		if typeof(u_v) != TYPE_DICTIONARY:
			continue
		var u: Dictionary = u_v
		if int(u.get("side", -1)) != side:
			continue
		var m := maxi(0, _unit_might(u))
		n_units += 1
		if String(u.get("loc", "base")) == "base":
			base_m += m
		else:
			bf_m += m
	# 待命（暗置）牌也占战场单位位：官方模型把它按单位战力计入（9H3TS T3 余火修士/短暂伙伴）
	for ab_v in _ambush_list(st, side):
		var ab: Dictionary = ab_v
		var am := maxi(0, _card_might(String(ab["cid"])))
		n_units += 1
		if String(ab["loc"]) == "base":
			base_m += am
		else:
			bf_m += am
	var gear_m := 0
	for g_v in _gear_list(st):
		if int((g_v as Dictionary).get("side", -1)) == side:
			gear_m += maxi(0, _card_might(String((g_v as Dictionary).get("cid", ""))))
	return {"base": base_m, "bf": bf_m, "gear": gear_m, "units": n_units}


## 启发式胜率（side 0 视角，0..1）。
## 2026-12-19 用根目录 8 局真人对局导入符文知知后的官方逐回合胜率（77 个可比回合）
## 重新拟合（统一按 side0 视角；leave-one-game-out 校验 MAE 9.5pp → 7.8pp，
## 全样本 MAE 7.0pp）：比分 0.72/分、场面战力 0.115/点、符文差 0.195/枚、
## 手牌差 0.115/张、下回合行动方 ±0.83、截距 +0.20。
## 对比旧探针权重（0.81 / 0.127 / 0.10 / 0.051 / ±0.76 / -0.03）：官方模型给比分
## 权重更低、给符文/手牌资源权重更高，旧权重在落后但手牌/符文占优的局会过度低估翻盘率。
## 仍不是符文知知的数千局 AMBER 模型；其模型还含单卡价值等未公开特征（残差 MAE≈7.0pp）。
static func _win_prob(st: Dictionary, next_actor: int) -> float:
	var s0 := _score(st, 0)
	var s1 := _score(st, 1)
	var sd := float(s0 - s1)
	var md := float(_might_sum(st, 0) - _might_sum(st, 1))
	var rd := float(_rune_count(st, 0) - _rune_count(st, 1))
	var hd := float(_hand_count(st, 0) - _hand_count(st, 1))
	var z := 0.72 * sd + 0.195 * rd + 0.115 * md + 0.115 * hd + (0.83 if next_actor == 0 else -0.83) + 0.20
	var p := 1.0 / (1.0 + exp(-z))
	return clampf(p, 0.01, 0.99)


## 回合动量修正（百分点）：保留接口。曾试探按「本回合投入/争夺」叠加动量，
## 但黑盒复核发现符号处理会系统性放大胜率（虚高到 81%），已回退为纯基线模型。
## low_tempo 判据仍用于 primary_cause 归因（见 analyze），只是不影响胜率数值。
static func _tempo_adjust(start_state: Dictionary, end_state: Dictionary, actor: int, stats: Dictionary) -> float:
	return 0.0


static func _pct(p: float) -> int:
	return int(round(p * 100.0))


# ---------- 主入口 ----------

static func analyze(data: Dictionary) -> Dictionary:
	var meta_in: Dictionary = data.get("meta", {}) as Dictionary
	var names: Array = [
		String(meta_in.get("deck_name_0", "玩家 1")),
		String(meta_in.get("deck_name_1", "玩家 2")),
	]
	if names[0] == "":
		names[0] = "玩家 1"
	if names[1] == "":
		names[1] = "玩家 2"
	var snaps: Array = data.get("snapshots", []) as Array
	if snaps.is_empty():
		return {}
	# 标题里的双方名（"a vs b" 时优先拆开）
	if String(meta_in.get("deck_name_0", "")) == "" and String(meta_in.get("deck_name", "")).find(" vs ") >= 0:
		var parts := String(meta_in.get("deck_name", "")).split(" vs ")
		names[0] = parts[0]
		names[1] = parts[1]
	var full_log: Array = data.get("log", []) as Array
	var bf_names: Array = meta_in.get("battlefields", [])
	if bf_names.is_empty():
		bf_names = data.get("battlefields", [])
	# 双方传奇 / 英雄名：给报告头（仿符文知知的双方名 + 传奇栏）用。
	var setup_in: Dictionary = data.get("setup", {}) as Dictionary
	var bundle_in: Dictionary = data.get("bundle", {}) as Dictionary
	var legend_ids: Array = [
		String(bundle_in.get("legend_id", setup_in.get("legend_id", ""))),
		String(setup_in.get("opp_legend_id", "")),
	]
	var legends: Array = []
	for side in [0, 1]:
		var lid := String(legend_ids[side])
		var lname := String(_card(lid).get("name", "")) if lid != "" else ""
		if lname == "" and side == 1:
			lname = String(setup_in.get("opp_legend", ""))
		legends.append(lname)
	var hero_ids: Array = [
		String(bundle_in.get("hero_id", setup_in.get("hero_id", ""))),
		String(setup_in.get("opp_hero_id", "")),
	]
	var heroes: Array = []
	for side in [0, 1]:
		var hid := String(hero_ids[side])
		heroes.append(String(_card(hid).get("name", "")) if hid != "" else "")
	var meta := {
		"names": names,
		"battlefields": bf_names,
		"battlefields_off": meta_in.get("battlefields_off", []),
		"score": meta_in.get("score", [0, 0]),
		"winner": int(meta_in.get("winner", -1)),
		"turns": int(meta_in.get("turns", 0)),
		"source": String(meta_in.get("source", "riftbound-replay")),
		"replay_id": String(meta_in.get("replay_id", "")),
		"viewer_side": int(meta_in.get("viewer_side", -1)),
		"when": String(meta_in.get("when", "")),
		"legend_ids": legend_ids,
		"legends": legends,
		"heroes": heroes,
	}
	var native := _is_native(meta)
	# 本机战报：按快照 log_index → side 还原每条日志的行动方。
	var log_side: Array = []
	if native:
		log_side = _build_log_side(snaps, full_log.size())

	# 按回合分组（官方转换帧：turn = 单方回合号）
	var by_turn: Dictionary = {}
	var turn_order: Array = []
	for sp_v in snaps:
		if typeof(sp_v) != TYPE_DICTIONARY:
			continue
		var sp: Dictionary = sp_v
		var t := int(sp.get("turn", 1))
		if not by_turn.has(t):
			by_turn[t] = []
			turn_order.append(t)
		(by_turn[t] as Array).append(sp)
	turn_order.sort()

	# 日志按 Tn 分组；同时保留全局下标（本机战报据此还原行动方）。
	var logs_by_turn: Dictionary = {}
	var logidx_by_turn: Dictionary = {}
	for li in range(full_log.size()):
		var le_v: Variant = full_log[li]
		if typeof(le_v) != TYPE_DICTIONARY:
			continue
		var le: Dictionary = le_v
		var ts := String(le.get("t", "T1")).trim_prefix("T")
		if ts == "" or not ts.is_valid_int():
			continue
		var tn := int(ts)
		if not logs_by_turn.has(tn):
			logs_by_turn[tn] = []
			logidx_by_turn[tn] = []
		(logs_by_turn[tn] as Array).append(le)
		(logidx_by_turn[tn] as Array).append(li)

	var turns: Array = []
	var prev_end: Dictionary = {}
	var prev_units: Dictionary = {}
	var prev_gear: Array = []
	var prev_ambush: Array = [[], []]
	var prev_prob := -1.0
	var prev_feat: Dictionary = {}
	var bf_owner: Dictionary = {}
	var legend_prev: Array = [false, false]
	var legend_uses: Array = [0, 0]
	var hero_cids: Array = [String((data.get("bundle", {}) as Dictionary).get("hero_id", "")),
		String((data.get("setup", {}) as Dictionary).get("opp_hero_id", ""))]
	var hero_first_turn: Array = [-1, -1]
	var hero_on_turns: Array = [0, 0]
	var hero_scored: Array = [0, 0]
	var hero_drops: Array = [0, 0]
	var hero_prev_has: Array = [false, false]
	var hero_seen_ever: Array = [false, false]
	var energy_avail: Array = [0, 0]
	var energy_used: Array = [0, 0]
	var power_used: Array = [0, 0]
	var offturn_energy: Array = [0, 0]
	var own_peak_end: Array = [0, 0]
	if not native:
		for t_pe in turn_order:
			var g_pe: Array = by_turn[t_pe]
			if g_pe.is_empty():
				continue
			var act_pe := int((g_pe[g_pe.size() - 1] as Dictionary).get("side", 0))
			var peak_pe := 0
			var end_pe := 0
			for sp_pe_v in g_pe:
				var st_pe: Dictionary = (sp_pe_v as Dictionary).get("state", {})
				var ps_pe: Array = st_pe.get("ps", [])
				if act_pe < ps_pe.size() and typeof(ps_pe[act_pe]) == TYPE_DICTIONARY:
					var m_pe := int((ps_pe[act_pe] as Dictionary).get("mana", 0))
					peak_pe = maxi(peak_pe, m_pe)
					end_pe = m_pe
			own_peak_end[act_pe] = int(own_peak_end[act_pe]) + maxi(0, peak_pe - end_pe)
	var draws_total: Array = [0, 0]
	# 官方回放：从逐帧手牌/牌库变化还原抽牌数。
	# 日志 state.log 只保留最近 100 条，事务多的回合会丢「drew / moved to hand」行，
	# 日志口径在真人对局里对比官方 checks.draws 会少 4–6 张；帧差分口径接近官方。
	var use_frame_draws := not native and snaps.size() > 2
	var frame_draws_by_turn: Dictionary = {}
	var frame_draws_total: Array = [0, 0]
	if use_frame_draws:
		var prev_h: Array = [-1, -1]
		var prev_d: Array = [-1, -1]
		for sp_d in snaps:
			if typeof(sp_d) != TYPE_DICTIONARY:
				continue
			var st_d: Dictionary = (sp_d as Dictionary).get("state", {})
			var t_d := int((sp_d as Dictionary).get("turn", 1))
			var rt_d := String((sp_d as Dictionary).get("rt_action", ""))
			for sd_d in [0, 1]:
				var h_n := _hand_count(st_d, sd_d)
				var d_n := _ps_field(st_d, sd_d, "deck").size()
				if int(prev_h[sd_d]) >= 0:
					var dh_d := h_n - int(prev_h[sd_d])
					var dd_d := d_n - int(prev_d[sd_d])
					var kd := "%d|%d" % [t_d, sd_d]
					if dh_d > 0 and dd_d < 0:
						var add_d := mini(dh_d, -dd_d)
						frame_draws_total[sd_d] = int(frame_draws_total[sd_d]) + add_d
						frame_draws_by_turn[kd] = int(frame_draws_by_turn.get(kd, 0)) + add_d
					elif rt_d == "rewind_last_action" and dh_d < 0 and dd_d > 0:
						# rewind 撤销上一步时把刚计入的抽牌回滚（UCNFP T6）
						var sub_d := mini(-dh_d, dd_d)
						frame_draws_total[sd_d] = maxi(0, int(frame_draws_total[sd_d]) - sub_d)
						frame_draws_by_turn[kd] = maxi(0, int(frame_draws_by_turn.get(kd, 0)) - sub_d)
				prev_h[sd_d] = h_n
				prev_d[sd_d] = d_n
		if not turn_order.is_empty():
			# 官方 draws 口径：先手 T1 起手比后手多 1 张（开局额外抽牌）也计入。
			var g0: Array = by_turn[turn_order[0]]
			var fa := int((g0[g0.size() - 1] as Dictionary).get("side", 0))
			frame_draws_total[fa] = int(frame_draws_total[fa]) + 1
			var kf := "%d|%d" % [int(turn_order[0]), fa]
			frame_draws_by_turn[kf] = int(frame_draws_by_turn.get(kf, 0)) + 1
	var conquer_total: Array = [0, 0]
	var hold_total: Array = [0, 0]
	var bf_scores: Dictionary = {}  # side -> {bf: {conquer, hold, conquer_turns, hold_turns}}
	var field_max_by_turn: Dictionary = {}
	for sp_v in snaps:
		if typeof(sp_v) != TYPE_DICTIONARY:
			continue
		var sp: Dictionary = sp_v
		var st: Dictionary = sp.get("state", {})
		var act := int(sp.get("side", 0))
		var t := int(sp.get("turn", 1))
		for side in [0, 1]:
			if side != act:
				continue
			var key := "%d|%d" % [t, side]
			field_max_by_turn[key] = maxi(int(field_max_by_turn.get(key, 0)), _rune_count(st, side))
	# 英雄登场：用官方状态 hero_played（英雄区是否已清空＝已登场）。
	# 不能只靠 units 里按 cid 找：暗置后翻开的英雄（如 9H3TS 凯南 T8）
	# 在登场前的快照里是 hidden，units 里没有，旧逻辑会判「未登场」。
	var hero_played_tracked: Array = [false, false]
	# 能量分母：用「未横置（ready）符文数」的回合峰值之和，而不是符文区总数。
	# 横置的符文本回合不能再用，计入分母会虚高（9H3TS 蓝方 28→27，正好对齐官方 24/27）。
	var field_ready_by_turn: Dictionary = {}
	for sp_v in snaps:
		if typeof(sp_v) != TYPE_DICTIONARY:
			continue
		var stp: Dictionary = (sp_v as Dictionary).get("state", {})
		var actp := int((sp_v as Dictionary).get("side", 0))
		var tp := int((sp_v as Dictionary).get("turn", 1))
		for side in [0, 1]:
			if side != actp:
				continue
			var ps_side: Array = stp.get("ps", []) if typeof(stp.get("ps", [])) == TYPE_ARRAY else []
			if side >= ps_side.size() or typeof(ps_side[side]) != TYPE_DICTIONARY:
				continue
			var ready_n := int((ps_side[side] as Dictionary).get("mana", 0))
			var kp := "%d|%d" % [tp, side]
			field_ready_by_turn[kp] = maxi(int(field_ready_by_turn.get(kp, 0)), ready_n)
	# 传奇技能使用次数：官方转换件直接读 raw 帧统计的 activate / empower；
	# 其他格式回退到 legend_t_used 的 false→true 跳变。
	var legend_abilities: Array = [[], []]
	var lc_v: Variant = data.get("legend_counts", null)
	if typeof(lc_v) == TYPE_ARRAY and (lc_v as Array).size() >= 2:
		for side in [0, 1]:
			var lc: Dictionary = (lc_v as Array)[side] as Dictionary
			var n_act := int(lc.get("activate", 0))
			var n_emp := int(lc.get("empower", 0))
			legend_uses[side] = n_act + n_emp
			var arr: Array = []
			if n_emp > 0:
				arr.append({"ability": "empower", "n": n_emp})
			if n_act > 0 or arr.is_empty():
				arr.append({"ability": "activate", "n": n_act})
			legend_abilities[side] = arr
	else:
		var lg_tracked: Array = []
		for sp_v in snaps:
			if typeof(sp_v) != TYPE_DICTIONARY:
				continue
			var st2: Dictionary = (sp_v as Dictionary).get("state", {})
			var used: Array = st2.get("legend_t_used", [false, false])
			for side in [0, 1]:
				var cur := bool(used[side]) if side < used.size() else false
				var pv := bool(lg_tracked[side]) if side < lg_tracked.size() else false
				if cur and not pv:
					legend_uses[side] = int(legend_uses[side]) + 1
				if lg_tracked.size() <= side:
					lg_tracked.append(cur)
				else:
					lg_tracked[side] = cur

	var decks_v: Variant = data.get("decks", {})
	var deck_lists: Array = [[], []]
	if typeof(decks_v) == TYPE_DICTIONARY:
		for ds in [0, 1]:
			var dv: Variant = (decks_v as Dictionary).get("side%d" % ds, [])
			if typeof(dv) == TYPE_ARRAY:
				deck_lists[ds] = dv

	for ti in range(turn_order.size()):
		var t := int(turn_order[ti])
		var group: Array = by_turn[t]
		var first_snap: Dictionary = group[0]
		var end_snap: Dictionary = group[group.size() - 1]
		var start_state: Dictionary = prev_end if not prev_end.is_empty() else (first_snap.get("state", {}) as Dictionary)
		var end_state: Dictionary = end_snap.get("state", {}) as Dictionary
		var actor := int(end_snap.get("side", 0))
		if group.size() > 1:
			# 取本回合出现最多的行动方（收尾帧偶尔已切换到对方）
			var cnt := {0: 0, 1: 0}
			for g_v in group:
				cnt[int((g_v as Dictionary).get("side", 0))] += 1
			actor = 0 if int(cnt[0]) >= int(cnt[1]) else 1
		var other := 1 - actor

		# ---- 状态差分 ----
		var units0 := _units_of(start_state)
		var units1 := _units_of(end_state)
		var in_units: Array = []
		var out_units: Array = []
		var moved: Array = []
		for uid in units1.keys():
			if not units0.has(uid):
				var u1: Dictionary = units1[uid]
				in_units.append({"side": int(u1.get("side", 0)), "name": _unit_name(u1),
					"loc": String(u1.get("loc", "base")), "cid": String(u1.get("cid", ""))})
			else:
				var a: Dictionary = units0[uid]
				var b: Dictionary = units1[uid]
				if String(a.get("loc", "base")) != String(b.get("loc", "base")):
					moved.append({"side": int(b.get("side", 0)), "name": _unit_name(b),
						"from": String(a.get("loc", "base")), "to": String(b.get("loc", "base"))})
		for uid in units0.keys():
			if not units1.has(uid):
				var u0: Dictionary = units0[uid]
				out_units.append({"side": int(u0.get("side", 0)), "name": _unit_name(u0),
					"loc": String(u0.get("loc", "base")), "cid": String(u0.get("cid", ""))})
		var gear1 := _gear_list(end_state)
		var gear_in: Array = []
		var gear_out: Array = []
		for g_v in gear1:
			if not prev_gear.has(g_v):
				gear_in.append(g_v)
		for g_v in prev_gear:
			if not gear1.has(g_v) and g_v is Dictionary:
				gear_out.append(g_v)
		prev_gear = gear1
		var amb1: Array = [_ambush_list(end_state, 0), _ambush_list(end_state, 1)]
		var amb_in: Array = []
		for side in [0, 1]:
			for ab_v in (amb1[side] as Array):
				if not (prev_ambush[side] as Array).has(ab_v):
					amb_in.append({"side": side, "cid": String((ab_v as Dictionary)["cid"]),
						"loc": String((ab_v as Dictionary)["loc"])})
		prev_ambush = amb1

		# ---- 官方逐帧细节（首末帧看不到的争夺/离场/战场存在）----
		var details := _frame_details(group, actor, meta)
		# ---- 日志解析 ----
		var stats := {"scores": {}, "draws": {}, "draw_kinds": {}, "paid_e": {}, "paid_p": {},
			"exhaust_runes": {}, "recycle_runes": {}, "conquer": [], "hold": [], "score_events": []}
		var lines: Array = logs_by_turn.get(t, [])
		var plays: Array
		if native:
			plays = _parse_log_plays_native(lines, logidx_by_turn.get(t, []), log_side, names, meta, stats)
		else:
			plays = _parse_log_plays(lines, names, meta, actor, stats)
		var conquer_events: Array = stats["conquer"]
		var hold_events: Array = stats["hold"]
		# 据守日志不带战场名：按历史征服归属推断（本回合的征服在日志时间线上更晚，不影响回合初据守）
		for se_v in (stats["score_events"] as Array):
			var se: Dictionary = se_v
			if String(se["kind"]) == "conquer":
				bf_owner[String(se["bf"])] = int(se["side"])
			elif bool(se.get("bf_explicit", false)):
				# 本机战报据守日志自带战场名，无需按征服历史猜测。
				continue
			else:
				var hs := int(se["side"])
				var owned: Array = []
				for bk2 in bf_owner.keys():
					if int(bf_owner[bk2]) == hs:
						owned.append(String(bk2))
				var chosen := ""
				var ev_h: Dictionary = hold_events[int(se["ref"])]
				if int(se["n"]) >= owned.size() and owned.size() > 1:
					ev_h["bfs"] = owned.duplicate()
					ev_h["bf"] = String(owned[0])
					continue
				if owned.size() == 1:
					chosen = String(owned[0])
				else:
					chosen = _guess_hold_bf(end_state, hs, meta)
				ev_h["bf"] = chosen
		for ev_v in conquer_events:
			var ev: Dictionary = ev_v
			conquer_total[int(ev["side"])] = int(conquer_total[int(ev["side"])]) + 1
			var bs: Dictionary = bf_scores.get(int(ev["side"]), {})
			var bk := String(ev["bf"])
			var rec: Dictionary = bs.get(bk, {"conquer": 0, "hold": 0, "conquer_turns": [], "hold_turns": []})
			rec["conquer"] = int(rec["conquer"]) + 1
			(rec["conquer_turns"] as Array).append(t)
			bs[bk] = rec
			bf_scores[int(ev["side"])] = bs
		for ev_v in hold_events:
			var ev2: Dictionary = ev_v
			var hs := int(ev2["side"])
			hold_total[hs] = int(hold_total[hs]) + 1
			var bf_list: Array = (ev2.get("bfs", []) as Array)
			if bf_list.is_empty():
				bf_list = [String(ev2.get("bf", _guess_hold_bf(end_state, hs, meta)))]
			for bf_guess in bf_list:
				var bs2: Dictionary = bf_scores.get(hs, {})
				var rec2: Dictionary = bs2.get(bf_guess, {"conquer": 0, "hold": 0, "conquer_turns": [], "hold_turns": []})
				rec2["hold"] = int(rec2["hold"]) + 1
				(rec2["hold_turns"] as Array).append(t)
				bs2[bf_guess] = rec2
				bf_scores[hs] = bs2

		# ---- 资源/表现指标 ----
		var feats := {
			"score_diff": float(_score(end_state, 0) - _score(end_state, 1)),
			"might_diff": float(_might_sum(end_state, 0) - _might_sum(end_state, 1)),
			"rune_diff": float(_rune_count(end_state, 0) - _rune_count(end_state, 1)),
			"hand_diff": float(_hand_count(end_state, 0) - _hand_count(end_state, 1)),
			"deck_diff": float(_ps_field(end_state, 0, "deck").size() - _ps_field(end_state, 1, "deck").size()),
		}
		# 法力 / 符能 / 抽牌 / 英雄
		var turn_draws: Array = [0, 0]
		for side in [0, 1]:
			var paid := int((stats["paid_e"] as Dictionary).get(side, 0))
			var exr := int((stats["exhaust_runes"] as Dictionary).get(side, 0))
			var paid_p := int((stats["paid_p"] as Dictionary).get(side, 0))
			var rec_r := int((stats["recycle_runes"] as Dictionary).get(side, 0))
			energy_used[side] = int(energy_used[side]) + paid + exr
			power_used[side] = int(power_used[side]) + paid_p + rec_r
			if side != actor:
				offturn_energy[side] = int(offturn_energy[side]) + paid + exr
			if use_frame_draws:
				turn_draws[side] = int(frame_draws_by_turn.get("%d|%d" % [t, side], 0))
			else:
				turn_draws[side] = int((stats["draws"] as Dictionary).get(side, 0))
				draws_total[side] = int(draws_total[side]) + int(turn_draws[side])
			var avail_t := int(field_ready_by_turn.get("%d|%d" % [t, side], 0))
			if avail_t <= 0:
				avail_t = int(field_max_by_turn.get("%d|%d" % [t, side], 0))
			if side == actor:
				energy_avail[side] = int(energy_avail[side]) + avail_t
			var hcid := String(hero_cids[side])
			# 英雄「在场回合」：真人对局复核（对齐符文知知 checks.champion）：
			# 只要该回合开始时或结束时英雄单位在场上就计在场（离场回合也算），
			# 避免旧版用 hero_played（英雄区清空后永远为真）把之后所有回合都算在场。
			var hero_start_has := false
			var hero_end_has := false
			if hcid != "":
				for u_v in (start_state.get("units", []) as Array):
					if typeof(u_v) == TYPE_DICTIONARY and int((u_v as Dictionary).get("side", -1)) == side \
							and String((u_v as Dictionary).get("cid", "")) == hcid:
						hero_start_has = true
						break
				for u_v in (end_state.get("units", []) as Array):
					if typeof(u_v) == TYPE_DICTIONARY and int((u_v as Dictionary).get("side", -1)) == side \
							and String((u_v as Dictionary).get("cid", "")) == hcid:
						hero_end_has = true
						break
				# 英雄也可以以暗置待命（ambush）形式在场，官方同样计入 turns_on_board
				if not hero_start_has:
					for ab_v in _ambush_list(start_state, side):
						if String((ab_v as Dictionary).get("cid", "")) == hcid:
							hero_start_has = true
							break
				if not hero_end_has:
					for ab_v in _ambush_list(end_state, side):
						if String((ab_v as Dictionary).get("cid", "")) == hcid:
							hero_end_has = true
							break
				if not hero_start_has and not hero_end_has:
					# 同一回合内登场又离开/回手（如 BBTJP T11 莫德凯撒）：扫逐帧快照
					for gsp_v in group:
						if typeof(gsp_v) != TYPE_DICTIONARY:
							continue
						var gst: Dictionary = (gsp_v as Dictionary).get("state", {})
						for u_v in (gst.get("units", []) as Array):
							if typeof(u_v) == TYPE_DICTIONARY and int((u_v as Dictionary).get("side", -1)) == side \
									and String((u_v as Dictionary).get("cid", "")) == hcid:
								hero_start_has = true
								break
						if not hero_start_has:
							for ab_v in _ambush_list(gst, side):
								if String((ab_v as Dictionary).get("cid", "")) == hcid:
									hero_start_has = true
									break
						if hero_start_has:
							break
			else:
				var hp_field: Variant = end_state.get("hero_played", null)
				if typeof(hp_field) == TYPE_ARRAY and side < (hp_field as Array).size():
					hero_start_has = bool((hp_field as Array)[side])
					hero_end_has = hero_start_has
			var hero_present := hero_start_has or hero_end_has
			if hero_present:
				if int(hero_first_turn[side]) < 0:
					hero_first_turn[side] = t
				hero_on_turns[side] = int(hero_on_turns[side]) + 1
				hero_seen_ever[side] = true
				var delta_score := _score(end_state, side) - _score(start_state, side)
				if delta_score > 0:
					hero_scored[side] = int(hero_scored[side]) + delta_score
			if bool(hero_prev_has[side]) and not hero_end_has and bool(hero_seen_ever[side]):
				# 回到手牌（return）不算离场；官方 leaves 只计被移出/消灭。
				var in_hand := false
				for hv in _ps_field(end_state, side, "hand"):
					if String(hv) == hcid:
						in_hand = true
						break
				if not in_hand:
					hero_drops[side] = int(hero_drops[side]) + 1
			hero_prev_has[side] = hero_end_has

		# ---- 胜率估算 ----
		var next_actor := 1 - actor
		var is_last := ti == turn_order.size() - 1
		var winner := int(meta["winner"])
		var base_prob := _win_prob(end_state, next_actor)
		# 局面基线给「谁领先」，动量修正给「这手棋干得好不好」；
		# 动量按 0.6 权重叠加，避免过拟合到判反的少数回合。
		var mom := _tempo_adjust(start_state, end_state, actor, stats) / 100.0
		var prob0 := clampf(base_prob + mom * 0.6, 0.02, 0.98)
		if is_last and winner >= 0:
			prob0 = 1.0 if winner == 0 else 0.0
		if prev_prob < 0.0:
			prev_prob = prob0
		var delta_p := 0.0
		if ti > 1:
			delta_p = prob0 - prev_prob
		# 原因分类
		var reasons: Array = []
		var cause_parts: Array = []
		var s_delta := (_score(end_state, 0) - _score(end_state, 1)) - (_score(start_state, 0) - _score(start_state, 1))
		if _score(end_state, 0) != _score(start_state, 0) or _score(end_state, 1) != _score(start_state, 1):
			var parts: Array = []
			for side in [0, 1]:
				var ds := _score(end_state, side) - _score(start_state, side)
				if ds > 0:
					parts.append("%s得 %d 分" % [_side_label(names, side), ds])
			if not parts.is_empty():
				reasons.append("比分")
				cause_parts.append("比分：" + "、".join(parts))
		# 单位起伏
		var unit_diff_change := float(_might_sum(end_state, 0) - _might_sum(end_state, 1)) - float(_might_sum(start_state, 0) - _might_sum(start_state, 1))
		var in_names: Array = []
		for u_v in in_units:
			var un: Dictionary = u_v
			in_names.append("%s 的 %s 上场" % [_side_label(names, int(un["side"])), String(un["name"])])
		var out_names: Array = []
		for u_v in out_units:
			var uo: Dictionary = u_v
			out_names.append("%s 的 %s 离场" % [_side_label(names, int(uo["side"])), String(uo["name"])])
		if absf(unit_diff_change) >= 2.0 or not in_names.is_empty() or not out_names.is_empty():
			reasons.append("单位")
			var desc_parts: Array = []
			desc_parts.append_array(in_names.slice(0, 2))
			desc_parts.append_array(out_names.slice(0, 2))
			if desc_parts.is_empty():
				desc_parts.append("%s单位占优" % (_side_label(names, 0) if unit_diff_change > 0 else _side_label(names, 1)))
			cause_parts.append("单位：" + "、".join(desc_parts))
		# 符文（真人对局复核：T2 双方各召 1 枚后差值天然为 ±1，T3 也常只是正常
		# 召符文节奏；把阈值提到 2，避免「每局 T2 主因都是符文」的噪声。）
		var rune_diff_change := float(_rune_count(end_state, 0) - _rune_count(end_state, 1)) - float(_rune_count(start_state, 0) - _rune_count(start_state, 1))
		# 真人局 T1-T3 的符文差多是正常召符文/后手节奏（每局 T2 都出现过），
		# 前期只有拉开 ≥3 枚才当作主因。
		var rune_sig := absf(rune_diff_change) >= 2.0 and (t > 3 or absf(float(_rune_count(end_state, 0) - _rune_count(end_state, 1))) >= 3.0)
		if rune_sig:
			reasons.append("符文")
			var rside := 0 if _rune_count(end_state, 0) > _rune_count(end_state, 1) else 1
			cause_parts.append("符文：%s符文领先" % _side_label(names, rside))
		# 手牌
		var hand_diff_change := float(_hand_count(end_state, 0) - _hand_count(end_state, 1)) - float(_hand_count(start_state, 0) - _hand_count(start_state, 1))
		if absf(hand_diff_change) >= 2.0:
			reasons.append("手牌")
			var hside := 0 if _hand_count(end_state, 0) > _hand_count(end_state, 1) else 1
			cause_parts.append("手牌：%s手牌资源占优" % _side_label(names, hside))
		# 节奏：行动方本回合没有推进局面（没得分、没新单位/装备、没移动/看见/弃牌）
		var made_progress := false
		if not in_units.is_empty() or not gear_in.is_empty() or not moved.is_empty() or not conquer_events.is_empty() or not hold_events.is_empty():
			made_progress = true
		if not made_progress and s_delta == 0.0:
			reasons.append("节奏")
			cause_parts.append("节奏：%s本回合推进较少" % _side_label(names, actor))
		if reasons.is_empty():
			reasons.append("场面")
			cause_parts.append("场面：%s单位占优" % _side_label(names, 0 if feats["might_diff"] >= 0 else 1))
		# ---- 回合指标（主因分类 / 高光选取 / 诊断） ----
		var invest_actor := int((stats["paid_e"] as Dictionary).get(actor, 0)) \
			+ int((stats["exhaust_runes"] as Dictionary).get(actor, 0))
		var actor_might_gain := float(_might_sum(end_state, actor)) - float(_might_sum(start_state, actor))
		var opp_might_gain := float(_might_sum(end_state, 1 - actor)) - float(_might_sum(start_state, 1 - actor))
		var detail_focus := int(details.get("focus_fights", 0))
		var detail_trash := int(details.get("trash_batches", 0))
		var tm_uin := 0
		var tm_uout_actor := 0
		var tm_uout_opp := 0
		for u_v in in_units:
			if int((u_v as Dictionary).get("side", -1)) == actor:
				tm_uin += 1
		for u_v in out_units:
			if int((u_v as Dictionary).get("side", -1)) == actor:
				tm_uout_actor += 1
			else:
				tm_uout_opp += 1
		var tm_s0_bf := float(_position_features(start_state).get("bf", 0.0))
		var tm_e0_bf := float(_position_features(end_state).get("bf", 0.0))
		var tm_bf_gain := (tm_e0_bf - tm_s0_bf) * (1.0 if actor == 0 else -1.0)
		var tm_score_actor := _score(end_state, actor) - _score(start_state, actor)
		var tm_score_opp := _score(end_state, 1 - actor) - _score(start_state, 1 - actor)
		var tm_sign := 1.0 if actor == 0 else -1.0
		var tm_ud := unit_diff_change * tm_sign
		var tm_rd := rune_diff_change * tm_sign
		var tm_hd := hand_diff_change * tm_sign
		var tm_swing := actor_might_gain - opp_might_gain
		var tm_actor_delta := delta_p * tm_sign
		var tm_before_diff := float(_score(start_state, actor) - _score(start_state, 1 - actor))
		var turn_metrics := {
			"actor_score_gain": tm_score_actor,
			"opp_score_gain": tm_score_opp,
			"actor_might_gain": actor_might_gain,
			"opp_might_gain": opp_might_gain,
			"unit_diff_change": unit_diff_change,
			"rune_diff_change": rune_diff_change,
			"hand_diff_change": hand_diff_change,
			"invest_actor": invest_actor,
			"detail_focus": detail_focus,
			"detail_trash": detail_trash,
			"actor_units_in": tm_uin,
			"actor_units_out": tm_uout_actor,
			"opp_units_out": tm_uout_opp,
			"bf_gain_actor": tm_bf_gain,
			"actor_win_delta": tm_actor_delta,
		}

		# ---- 单一主因（对齐符文知知 win_cause；T1-T2 为基线回合无主因） ----
		var primary_key := ""
		var cause_benefits := -1
		var reason_text := "—"
		if t > 2:
			cause_benefits = actor
			var cause_key := "unit"
			if tm_hd <= -3.0 and invest_actor <= 0:
				cause_key = "hand"
				cause_benefits = 0 if _hand_count(end_state, 0) > _hand_count(end_state, 1) else 1
			else:
				# 行动方这回合赢率跌了 → low_tempo（受益方为对手）；
				# 规则阈值按 8 局真人对局 + 符文知知 win_cause 拟合。
				var is_low := false
				if tm_actor_delta <= -0.0691:
					is_low = true
				elif tm_actor_delta <= -0.00557:
					if invest_actor <= 4.5:
						is_low = tm_rd > 2.5
					else:
						is_low = true
				else:
					if tm_before_diff <= -3.5:
						is_low = true
					elif tm_swing <= 3.5:
						is_low = tm_hd <= -0.5
					else:
						is_low = false
				if is_low:
					cause_key = "low_tempo"
					cause_benefits = 1 - actor
				elif tm_rd >= 2.0 and t <= 5 and actor_might_gain <= 4.0 						and tm_score_actor <= 2.0 and tm_ud <= 4.0:
					cause_key = "rune"
				elif tm_score_actor >= 2.0 and actor_might_gain <= 4.0 and invest_actor <= 6:
					cause_key = "score"
				elif actor_might_gain >= 5.0 or tm_swing >= 5.0 or tm_ud >= 5.0:
					cause_key = "unit"
				elif tm_rd >= 2.0:
					cause_key = "rune"
				elif tm_score_actor >= 2.0:
					cause_key = "score"
				else:
					cause_key = "unit"
			match cause_key:
				"low_tempo":
					primary_key = "tempo"
					reason_text = "%s本回合推进较少：花 %d 法力（%d 符能）却没换来场面优势" % [
						_side_label(names, actor), invest_actor,
						int((stats["paid_p"] as Dictionary).get(actor, 0)) + int((stats["recycle_runes"] as Dictionary).get(actor, 0))]
				"score":
					primary_key = "比分"
					var pp: Array = []
					for side in [0, 1]:
						var ds2 := _score(end_state, side) - _score(start_state, side)
						if ds2 > 0:
							pp.append("%s得 %d 分" % [_side_label(names, side), ds2])
					reason_text = "比分：" + "、".join(pp) if not pp.is_empty() else "比分：无变化"
				"rune":
					primary_key = "符文"
					var rside := actor if _rune_count(end_state, actor) >= _rune_count(end_state, 1 - actor) else (1 - actor)
					reason_text = "符文：%s符文领先" % _side_label(names, rside)
				"hand":
					primary_key = "手牌"
					reason_text = "手牌：%s手牌资源占优" % _side_label(names, cause_benefits)
				_:
					primary_key = "单位"
					var dp2: Array = []
					dp2.append_array(in_names.slice(0, 2))
					dp2.append_array(out_names.slice(0, 2))
					reason_text = "单位：" + "、".join(dp2) if not dp2.is_empty() else "单位：场面均势"

		# ---- 手牌 / 摘要 ----
		var hands := [_hand_names(end_state, 0), _hand_names(end_state, 1)]
		var hand_read := _hand_read_for(end_state, 1 - actor, deck_lists[1 - actor])
		var tactic := _classify_tactic(actor, conquer_events, hold_events, in_units, gear_in, moved,
			energy_used, energy_avail, end_state)
		var summary := _narrate_turn(t, start_state, end_state, actor, names, meta, plays,
			conquer_events, hold_events, in_units, out_units, moved, amb_in, hands, delta_p, winner, is_last, ti)
		var turn_rec := {
			"turn": t,
			"actor": actor,
			"score": [_score(end_state, 0), _score(end_state, 1)],
			"prob0": prob0,
			"prob0_pct": _pct(prob0),
			"delta_pct": _pct(delta_p) if ti > 1 else 0,
			"reasons": reasons,
			"primary_cause": primary_key,
			"cause_benefits": cause_benefits,
			"win_cause": {
				"t": ("low_tempo" if primary_key == "tempo" else ("" if primary_key == "" else (
					"score" if primary_key == "比分" else ("unit" if primary_key == "单位" else (
					"rune" if primary_key == "符文" else ("hand" if primary_key == "手牌" else "unit")))))),
				"benefits": cause_benefits,
			},
			"frame_details": {
				"focus_fights": int(details.get("focus_fights", 0)),
				"trash_batches": int(details.get("trash_batches", 0)),
				"presence_begin": details.get("presence_begin", {}),
				"presence_post": details.get("presence_post", {}),
				"scored_zones": details.get("scored_zones", {}),
				"had_conquer_assist": bool(details.get("had_conquer_assist", false)),
			},
			"reason_text": reason_text,
			"features": feats,
			"plays": plays,
			"hands": hands,
			"units_in": in_units,
			"units_out": out_units,
			"units_moved": moved,
			"ambush_in": amb_in,
			"gear_in": gear_in,
			"gear_out": gear_out,
			"conquer": conquer_events,
			"hold": hold_events,
			"summary": summary,
			"turn_metrics": turn_metrics,
			"tactic": tactic,
			"tactic_history": _tactic_history(t, start_state, end_state, actor, meta),
			"hand_read": hand_read,
			"is_key": ti > 1 and absf(delta_p) >= 0.12,
			"is_first_rated": ti <= 1,
			"mana_spent": int((stats["paid_e"] as Dictionary).get(actor, 0)) + int((stats["exhaust_runes"] as Dictionary).get(actor, 0)),
			"mana_spent_side0": int((stats["paid_e"] as Dictionary).get(0, 0)) + int((stats["exhaust_runes"] as Dictionary).get(0, 0)),
			"mana_spent_side1": int((stats["paid_e"] as Dictionary).get(1, 0)) + int((stats["exhaust_runes"] as Dictionary).get(1, 0)),
			"power_spent_side0": int((stats["paid_p"] as Dictionary).get(0, 0)) + int((stats["recycle_runes"] as Dictionary).get(0, 0)),
			"power_spent_side1": int((stats["paid_p"] as Dictionary).get(1, 0)) + int((stats["recycle_runes"] as Dictionary).get(1, 0)),
			"draws_side0": int(turn_draws[0]),
			"draws_side1": int(turn_draws[1]),
		}
		turns.append(turn_rec)
		prev_end = end_state
		prev_units = units1
		prev_prob = prob0
		prev_feat = feats
		prev_feat["s0"] = _score(end_state, 0)
		prev_feat["s1"] = _score(end_state, 1)
	if use_frame_draws:
		draws_total = frame_draws_total.duplicate()
	if not native:
		# 官方 checks.energy.used 口径：己方回合内 (可用符文峰值 - 回合末剩余) 之和
		# + 对手回合里己方打出的反应/响应牌花费（15/16 侧精确，XC9H4 一侧官方自身多 1）。
		for side in [0, 1]:
			energy_used[side] = int(own_peak_end[side]) + int(offturn_energy[side])

	# ---- 高光时刻（对齐符文知知：仅 unit/score 主因且 |胜率变化|≥20%，最多 3 条） ----
	var highlights: Array = []
	var cand: Array = []
	for tr_v in turns:
		var trc: Dictionary = tr_v
		if bool(trc.get("is_first_rated", false)):
			continue
		var wc: Dictionary = trc.get("win_cause", {})
		var ct := String(wc.get("t", ""))
		if ct != "unit" and ct != "score":
			continue
		var tmh: Dictionary = trc.get("turn_metrics", {})
		var d_abs := absf(float(tmh.get("actor_win_delta", 0.0))) * 100.0
		var h_sign := 1.0 if int(trc.get("actor", 0)) == 0 else -1.0
		var h_rd := float(tmh.get("rune_diff_change", 0.0)) * h_sign
		var h_sg := float(tmh.get("actor_score_gain", 0.0))
		var h_mg := float(tmh.get("actor_might_gain", 0.0))
		var h_bf := float(tmh.get("bf_gain_actor", 0.0))
		var h_trash := int(tmh.get("detail_trash", 0))
		var h_opp_out := int(tmh.get("opp_units_out", 0))
		var is_hl := false
		if d_abs <= 20.1:
			if h_rd <= -4.0 or h_rd > 2.5:
				is_hl = true
			elif d_abs >= 18.0 and h_sg >= 2.0 and h_trash >= 4:
				is_hl = true
			elif int(trc.get("turn", 0)) <= 6 and h_sg == 1.0 and h_mg >= 8.0 and h_bf >= 2.0 and h_opp_out >= 1:
				is_hl = true
		else:
			if h_mg <= 7.5 or h_bf > 3.5:
				is_hl = true
		if not is_hl:
			continue
		cand.append(trc)
	cand.sort_custom(func(a, b) -> bool: return absi(int((a as Dictionary)["delta_pct"])) > absi(int((b as Dictionary)["delta_pct"])))
	if cand.size() > 3:
		cand = cand.slice(0, 3)
	cand.sort_custom(func(a, b) -> bool: return int((a as Dictionary)["turn"]) < int((b as Dictionary)["turn"]))
	for i in range(cand.size()):
		var tr2: Dictionary = cand[i]
		var benefits := int(tr2.get("cause_benefits", -1))
		if benefits < 0:
			benefits = 0 if float(tr2["prob0"]) >= 0.5 else 1
		# 关键牌：本回合进出场单位中战力最高的一张（官方 highlight.card 口径）
		var best_cid := ""
		var best_name := ""
		var best_m := -1
		var hl_ct := String((tr2.get("win_cause", {}) as Dictionary).get("t", ""))
		if hl_ct != "score":
			for arr_v in [tr2.get("units_in", []), tr2.get("units_out", [])]:
				for u_v in (arr_v as Array):
					if typeof(u_v) != TYPE_DICTIONARY:
						continue
					var u: Dictionary = u_v
					var cid := String(u.get("cid", ""))
					var nm := String(u.get("name", ""))
					if nm == "":
						continue
					var mv := _card_might(cid) if cid != "" else 1
					if mv > best_m:
						best_m = mv
						best_cid = cid
						best_name = nm
		var h := {
			"rank": i + 1,
			"turn": int(tr2["turn"]),
			"turn_i": int(tr2["turn"]) - 1,
			"kind": "gain",
			"beneficiary": benefits,
			"actor": int(tr2["actor"]),
			"title": "%s发力 · %s" % [_side_label(names, benefits), _short_title(tr2, names, meta)],
			"delta_pct": int(tr2["delta_pct"]),
			"prob_from": _pct(float(tr2["prob0"]) - float(tr2["delta_pct"]) / 100.0),
			"prob_to": int(tr2["prob0_pct"]),
			"reason_text": String(tr2["reason_text"]),
			"summary": String(tr2["summary"]),
			"card": (best_name if best_cid != "" else null),
			"card_cid": (best_cid if best_cid != "" else null),
			"tactics": tr2.get("tactic_history", {}),
		}
		highlights.append(h)
		tr2["star"] = i + 1
	# 解说要点：每个高光 + 得分爆发（同回合拿 2 分以上）回合
	var points: Array = []
	for tr_v in turns:
		var tr: Dictionary = tr_v
		var rec: Dictionary = tr
		var score_gain0 := 0
		var score_gain1 := 0
		var prv0 := 0
		var prv1 := 0
		var pt := int(rec["turn"])
		# 用 turns 中的前一回合比分求本回合得分
		var found_prev := false
		for j in range(turns.size()):
			if int((turns[j] as Dictionary)["turn"]) == pt:
				if j > 0:
					prv0 = int(((turns[j - 1] as Dictionary)["score"] as Array)[0])
					prv1 = int(((turns[j - 1] as Dictionary)["score"] as Array)[1])
					found_prev = true
				break
		if found_prev:
			score_gain0 = int((rec["score"] as Array)[0]) - prv0
			score_gain1 = int((rec["score"] as Array)[1]) - prv1
		var gain_actor := score_gain0 if int(rec["actor"]) == 0 else score_gain1
		var big_gain := gain_actor >= 2
		if absi(int(rec["delta_pct"])) >= 8 or big_gain:
			var kind := "关键回合"
			if big_gain and absi(int(rec["delta_pct"])) < 8:
				kind = "控场"
			var title := _short_title(rec, names, meta)
			points.append({
				"turn": pt,
				"kind": kind,
				"title": title,
				"summary": String(rec["summary"]),
				"delta_pct": int(rec["delta_pct"]),
				"actor": int(rec["actor"]),
			})
	# 排序：变化大的在前，最多 4 条
	points.sort_custom(func(a, b) -> bool: return absi(int(a["delta_pct"])) > absi(int(b["delta_pct"])))
	if points.size() > 4:
		points = points.slice(0, 4)
	points.sort_custom(func(a, b) -> bool: return absi(int(a["turn"])) < absi(int(b["turn"])))
	# 手牌预估（超几何分布）：回合末对手手牌里关键牌的概率，参考符文知知 hand_read 点
	var best_hr: Dictionary = {}
	for tr_v in turns:
		var hr_v: Variant = (tr_v as Dictionary).get("hand_read", {})
		if typeof(hr_v) == TYPE_DICTIONARY and not (hr_v as Dictionary).is_empty():
			if best_hr.is_empty() or int((hr_v as Dictionary).get("pct", 0)) > int(best_hr.get("pct", 0)):
				best_hr = (hr_v as Dictionary).duplicate(true)
				best_hr["turn"] = int((tr_v as Dictionary)["turn"])
	if not best_hr.is_empty() and int(best_hr.get("pct", 0)) >= 35:
		points.append({
			"turn": int(best_hr["turn"]),
			"kind": "手牌预估",
			"title": "%s 手牌预估：%s 约 %d%%" % [_side_label(names, int(best_hr["side"])),
				String(best_hr["name"]), int(best_hr["pct"])],
			"summary": "%s 第 %d 回合结束后，%s 手里握有 %s 的概率约 %d%%（剩余 %d 张在牌库/手牌，手牌 %d 张），下回合约可用 %d 费。" % [
				_side_label(names, int(best_hr["side"])), int(best_hr["turn"]) - 1,
				_side_label(names, int(best_hr["side"])), String(best_hr["name"]),
				int(best_hr["pct"]), int(best_hr["remaining"]), int(best_hr["hand_n"]), int(best_hr["next_mana"])],
			"delta_pct": 0,
			"actor": int(best_hr["side"]),
		})

	# ---- 本机战报：用 sim 自带权威计数校准表现指标 ----
	# 中文日志只覆盖部分事件（缺调度/传奇抽牌、未逐条记录横置符文），
	# 直接用日志累加会低估。本机快照带 drawn_cards / stat_side / stat_power_paid，
	# 优先采用这些权威值，避免「抽牌 0 / 征服 0」的假数据。
	if native and not snaps.is_empty():
		var final_st: Dictionary = (snaps[snaps.size() - 1] as Dictionary).get("state", {})
		var drawn: Variant = final_st.get("drawn_cards", [])
		if typeof(drawn) == TYPE_ARRAY and (drawn as Array).size() >= 2:
			for side in [0, 1]:
				var darr: Variant = (drawn as Array)[side]
				if typeof(darr) == TYPE_ARRAY:
					draws_total[side] = (darr as Array).size()
		var stat_side_v: Variant = final_st.get("stat_side", [])
		if typeof(stat_side_v) == TYPE_ARRAY and (stat_side_v as Array).size() >= 2:
			for side in [0, 1]:
				var sdv: Variant = (stat_side_v as Array)[side]
				if typeof(sdv) == TYPE_DICTIONARY:
					var sd: Dictionary = sdv
					# 只在日志解析确实为空时回退，避免覆盖正确的逐回合明细口径。
					if int(conquer_total[side]) == 0:
						conquer_total[side] = int(sd.get("conquers", 0))
					if int(hold_total[side]) == 0:
						hold_total[side] = int(sd.get("holds", 0))
		# 传奇技能：以 legend_t_used 的最终态为准（含强化/抽牌等多种结算）。
		var lg_final: Variant = final_st.get("legend_t_used", [])
		if typeof(lg_final) == TYPE_ARRAY:
			legend_uses = [0, 0]
			for side in [0, 1]:
				if side < (lg_final as Array).size() and bool((lg_final as Array)[side]):
					legend_uses[side] = 1

	# ---- 表现检查 ----
	var perf: Array = []
	for side in [0, 1]:
		var avail := int(energy_avail[side])
		var used := int(energy_used[side])
		if avail <= 0:
			# 从回合快照兜底（同样优先 ready 符文数）
			avail = 0
			for tr_v in turns:
				if int((tr_v as Dictionary)["actor"]) == side:
					var tk := "%d|%d" % [int((tr_v as Dictionary)["turn"]), side]
					var ar := int(field_ready_by_turn.get(tk, 0))
					avail += ar if ar > 0 else int(field_max_by_turn.get(tk, 0))
		var pct_e := 0
		if avail > 0:
			pct_e = int(round(100.0 * float(mini(used, avail)) / float(avail)))
		var hero_cid2 := String(hero_cids[side])
		var hero_name := _card_name(hero_cid2) if hero_cid2 != "" else "未配置英雄"
		var hero_rec := {
			"cid": hero_cid2,
			"name": hero_name,
			"first_turn": int(hero_first_turn[side]),
			"on_turns": int(hero_on_turns[side]),
			"scored_while_on": int(hero_scored[side]),
			"drops": int(hero_drops[side]),
			"played": int(hero_first_turn[side]) > 0,
		}
		var bfs_out: Dictionary = {}
		var bs_side: Dictionary = bf_scores.get(side, {})
		var bf_conq_sum := 0
		var bf_hold_sum := 0
		for bk in bs_side.keys():
			var r: Dictionary = bs_side[bk]
			bfs_out[bk] = {
				"conquer": int(r.get("conquer", 0)),
				"hold": int(r.get("hold", 0)),
				"conquer_turns": r.get("conquer_turns", []),
				"hold_turns": r.get("hold_turns", []),
			}
			bf_conq_sum += int(r.get("conquer", 0))
			bf_hold_sum += int(r.get("hold", 0))
		# 合计以逐战场明细为准（日志「scored N at turn start」合并多战场时会少计 hold）
		if not bfs_out.is_empty():
			conquer_total[side] = bf_conq_sum
			hold_total[side] = bf_hold_sum
		perf.append({
			"side": side,
			"name": _side_label(names, side),
			"energy_used": used,
			"energy_avail": avail,
			"energy_pct": pct_e,
			"draws": int(draws_total[side]),
			"champion": hero_rec,
			"legend_uses": int(legend_uses[side]),
			"legend_abilities": (legend_abilities[side] if side < legend_abilities.size() else []),
			"conquer_total": int(conquer_total[side]),
			"hold_total": int(hold_total[side]),
			"battlefield_scores": bfs_out,
		})

	# ---- 解说段落（高光回合详细版）----
	var commentary: Array = []
	for h_v in highlights:
		var h2: Dictionary = h_v
		commentary.append({
			"turn": int(h2["turn"]),
			"title": String(h2["title"]),
			"text": String(h2["summary"]),
			"delta_pct": int(h2["delta_pct"]),
		})

	# ---- 资源差距走势 ----
	var resource_curve: Array = []
	for tr_v in turns:
		var tr2: Dictionary = tr_v
		var f: Dictionary = tr2["features"]
		resource_curve.append({
			"turn": int(tr2["turn"]),
			"actor": int(tr2["actor"]),
			"score_diff": int(f["score_diff"]),
			"might_diff": int(f["might_diff"]),
			"rune_diff": int(f["rune_diff"]),
			"hand_diff": int(f["hand_diff"]),
		})

	return {
		"meta": meta,
		"turns": turns,
		"performance": perf,
		"highlights": highlights,
		"points": points,
		"commentary": commentary,
		"resource_curve": resource_curve,
		"notes": [
			"胜率为本机启发式估算（比分差、场面战力差、符文/手牌资源差、先手），不是符文知知的数千局模型。",
			"官方回放没有伤害/临时战力/控制权等瞬态信息；场面战力按牌面战力累计。",
			"法力利用率 = (日志 paid E + 横置符文) / 每回合己方场上符文峰值之和，为近似口径。",
			"类似局面打法倾向来自 8 局真人对局对位整理的历史局面查表（未见过的局面回退到分段均值），不是符文知知的数千局历史库。",
		],
	}


static func _hand_read_for(st: Dictionary, side: int, deck_ids: Array) -> Dictionary:
	if deck_ids.is_empty():
		return {}
	var hand_n := _hand_count(st, side)
	if hand_n <= 0:
		return {}
	var deck_n := _ps_field(st, side, "deck").size()
	var unknown_n := hand_n + deck_n
	if unknown_n <= 0:
		return {}
	# 公开区已见到的牌（场上/装备/废牌/放逐/待命）
	var seen := {}
	for u_v in (st.get("units", []) as Array):
		if typeof(u_v) == TYPE_DICTIONARY and int((u_v as Dictionary).get("side", -1)) == side:
			var cid := String((u_v as Dictionary).get("cid", ""))
			seen[cid] = int(seen.get(cid, 0)) + 1
	for g_v in _gear_list(st):
		if int((g_v as Dictionary).get("side", -1)) == side:
			var gcid := String((g_v as Dictionary).get("cid", ""))
			seen[gcid] = int(seen.get(gcid, 0)) + 1
	for tr_cid in _ps_field(st, side, "trash"):
		seen[tr_cid] = int(seen.get(String(tr_cid), 0)) + 1
	if side < (st.get("banished", []) as Array).size():
		for bc in ((st.get("banished", []) as Array)[side] as Array):
			seen[String(bc)] = int(seen.get(String(bc), 0)) + 1
	for ab in _ambush_list(st, side):
		var ac := String((ab as Dictionary)["cid"])
		seen[ac] = int(seen.get(ac, 0)) + 1
	# 牌表剩余张数
	var total := {}
	for cid_v in deck_ids:
		var cid2 := String(cid_v)
		total[cid2] = int(total.get(cid2, 0)) + 1
	var avail_mana := _rune_count(st, side) + 1
	var best := {}
	for cid_k in total.keys():
		var cid3 := String(cid_k)
		var copies := int(total[cid_k])
		var rem := copies - int(seen.get(cid3, 0))
		if rem <= 0:
			continue
		var cd := _card(cid3)
		if cd.is_empty():
			continue
		var cost := int(cd.get("energy", 99))
		if cost > avail_mana or cost <= 0:
			continue
		var no_hit := 1.0
		if unknown_n - rem < hand_n:
			no_hit = 0.0
		else:
			for i in range(hand_n):
				no_hit *= float(unknown_n - rem - i) / float(unknown_n - i)
		var p := 1.0 - no_hit
		var pct := int(round(p * 100.0))
		if pct < 30:
			continue
		if best.is_empty() or pct > int(best.get("pct", 0)):
			best = {
				"side": side,
				"card": cid3,
				"name": String(cd.get("name", cid3)),
				"pct": pct,
				"remaining": rem,
				"hand_n": hand_n,
				"next_mana": avail_mana,
				"cost": cost,
			}
	return best


static func _guess_hold_bf(st: Dictionary, side: int, meta: Dictionary) -> String:
	# 官方据守日志不带战场名：取该方在战场上有单位的战场（优先 bf0/bf1）
	var cnt := {0: 0, 1: 0}
	for u_v in (st.get("units", []) as Array):
		if typeof(u_v) != TYPE_DICTIONARY:
			continue
		var u: Dictionary = u_v
		if int(u.get("side", -1)) != side:
			continue
		var loc := String(u.get("loc", "base"))
		if loc == "bf0":
			cnt[0] += 1
		elif loc == "bf1":
			cnt[1] += 1
	if int(cnt[0]) >= int(cnt[1]):
		return _bf_cn("bf0", meta)
	return _bf_cn("bf1", meta)


## 类似局面（按回合段）的历史打法倾向：来自根目录 8 局真人对局 85 回合。
static func _tactic_history(turn_no: int, start_state: Dictionary, end_state: Dictionary, actor: int, meta: Dictionary) -> Dictionary:
	if turn_no <= 2:
		return {}
	var before_act := _score(start_state, actor)
	var before_opp := _score(start_state, 1 - actor)
	var scored_act := _score(end_state, actor) - before_act
	var viewer := int(meta.get("viewer_side", -1))
	var vflag := 1 if viewer >= 0 and actor == viewer else 0
	var key := "%d,%d,%d,%d,%d" % [turn_no, before_act, before_opp, scored_act, vflag]
	if HUMAN_TACTICS_KEYS.has(key):
		var opts: Array = []
		for o_v in (HUMAN_TACTICS_KEYS[key] as Array):
			var o: Array = o_v
			opts.append({"action": String(o[0]), "pct": int(o[1])})
		return {
			"options": opts,
			"n": 1,
			"bucket": "T%d %d:%d" % [turn_no, before_act, before_opp],
			"source": "%d 局真人对局 · 相似局面查表" % HUMAN_SAMPLE_GAMES,
		}
	if HUMAN_TACTICS_ABSENT.has(key):
		return {}
	for b_v in HUMAN_TACTICS_FALLBACK:
		var b: Dictionary = b_v
		if turn_no <= int(b["max_turn"]):
			var opts2: Array = []
			for o_v in (b["options"] as Array):
				var o2: Array = o_v
				opts2.append({"action": String(o2[0]), "pct": int(o2[1])})
			return {"options": opts2, "n": 1, "bucket": String(b["label"]), "source": "%d 局真人对局 · 阶段回退" % HUMAN_SAMPLE_GAMES}
	return {}


static func _classify_tactic(actor: int, conquer: Array, hold: Array, in_units: Array,
		gear_in: Array, moved: Array, used: Array, avail: Array, st: Dictionary) -> String:
	if not conquer.is_empty() or not hold.is_empty():
		return "抢分"
	if not in_units.is_empty() or not gear_in.is_empty() or not moved.is_empty():
		return "沉淀"
	# 没动作：看是否留了可支配资源
	if _hand_count(st, actor) > 0:
		return "留费威慑"
	return "沉淀"


static func _short_title(tr: Dictionary, names: Array, meta: Dictionary) -> String:
	var actor := int(tr["actor"])
	var parts: Array = []
	for cv in (tr.get("conquer", []) as Array):
		if typeof(cv) == TYPE_DICTIONARY and int((cv as Dictionary)["side"]) == actor:
			parts.append("征服 %s" % String((cv as Dictionary)["bf"]))
	for hv in (tr.get("hold", []) as Array):
		if typeof(hv) == TYPE_DICTIONARY and int((hv as Dictionary)["side"]) == actor:
			parts.append("据守 %s" % String((hv as Dictionary)["bf"]))
	var in_names: Array = []
	for uv in (tr.get("units_in", []) as Array):
		if int((uv as Dictionary)["side"]) == actor:
			in_names.append(String((uv as Dictionary)["name"]))
	if not parts.is_empty():
		return "、".join(parts.slice(0, 2))
	if not in_names.is_empty():
		return "%s 上场" % in_names[0]
	var delta := int(tr.get("delta_pct", 0))
	if absi(delta) >= 10:
		var benef := 0 if float(tr.get("prob0", 0.5)) >= 0.5 else 1
		return "%s推进局势" % _side_label(names, benef)
	var rtxt := String(tr.get("reason_text", ""))
	if rtxt != "":
		return rtxt
	return "关键回合"


static func _narrate_turn(t: int, start_state: Dictionary, end_state: Dictionary, actor: int,
		names: Array, meta: Dictionary, plays: Array, conquer: Array, hold: Array,
		in_units: Array, out_units: Array, moved: Array, amb_in: Array, hands: Array,
		delta_p: float, winner: int, is_last: bool, ti: int) -> String:
	var out: Array = []
	var s0_prev := _score(start_state, 0)
	var s1_prev := _score(start_state, 1)
	var s0_end := _score(end_state, 0)
	var s1_end := _score(end_state, 1)
	var start_txt := "第 %d 回合开始时" % t
	if s0_prev == s1_prev:
		start_txt += "双方 %d:%d" % [s0_prev, s1_prev]
	else:
		var lead := 0 if s0_prev > s1_prev else 1
		var trail := 1 - lead
		start_txt += "%s %d:%d 领先，%s落后" % [_side_label(names, lead),
			maxi(s0_prev, s1_prev), mini(s0_prev, s1_prev), _side_label(names, trail)]
	out.append(start_txt + "。")
	# 得分动作
	var score_phrases: Array = []
	for cv in conquer:
		var c: Dictionary = cv
		score_phrases.append("%s征服 %s 得 %d 分" % [_side_label(names, int(c["side"])),
			String(c["bf"]), int(c["n"])])
	for hv in hold:
		var h: Dictionary = hv
		score_phrases.append("%s据守%s得 %d 分" % [_side_label(names, int(h["side"])),
			(" " + String(h["bf"])) if String((h as Dictionary).get("bf", "")) != "" else "",
			int(h["n"])])
	if not score_phrases.is_empty():
		out.append("，".join(score_phrases) + "。")
	# 单位进出 / 移动 / 暗置
	var evs: Array = []
	var actor_name := _side_label(names, actor)
	for uv in in_units:
		var u: Dictionary = uv
		if int(u["side"]) == actor:
			evs.append("%s 在 %s 上场" % [String(u["name"]), _bf_cn(String(u["loc"]), meta)])
	for uv in out_units:
		var o: Dictionary = uv
		evs.append("%s 的 %s 离场（%s）" % [_side_label(names, int(o["side"])),
			String(o["name"]), _bf_cn(String(o["loc"]), meta)])
	for mv in moved:
		var m: Dictionary = mv
		var to_loc := String(m["to"])
		evs.append("%s 的 %s 移到 %s" % [_side_label(names, int(m["side"])),
			String(m["name"]), _bf_cn(to_loc, meta)])
	for av in amb_in:
		var a: Dictionary = av
		evs.append("%s 在 %s 暗置一张牌" % [_side_label(names, int(a["side"])), _bf_cn(String(a["loc"]), meta)])
	if not evs.is_empty():
		out.append("，".join(evs.slice(0, 6)) + "。")
	# 其余动作（装备/弃牌/抽牌/查看/传奇等）挑两三条
	var extras: Array = []
	for p_v in plays:
		var p := String(p_v)
		if p.find("征服 ") >= 0 or p.find("据守得分") >= 0 or p.find("移到 ") >= 0 \
				or p.find(" 上场") >= 0 or p.find("暗置") >= 0 or p.find("离场（") >= 0:
			continue
		if p.find("抽 ") >= 0 or p.find("装备给") >= 0 or p.find("打出 ") >= 0 \
				or p.find("弃置 ") >= 0 or p.find("翻开 ") >= 0 or p.find("查看牌库顶") >= 0 \
				or p.find("生成 ") >= 0 or p.find("传奇技能") >= 0 or p.find("召出 ") >= 0:
			if not extras.has(p):
				extras.append(p)
	if not extras.is_empty():
		out.append("，".join(extras.slice(0, 4)) + "。")
	# 结论
	var ds0 := s0_end - s0_prev
	var ds1 := s1_end - s1_prev
	if winner >= 0 and is_last:
		out.append("%s以 %d:%d 获胜。" % [_side_label(names, winner), s0_end, s1_end])
		return "".join(out)
	var delta_pct := _pct(delta_p)
	if absi(delta_pct) >= 15:
		var benef := 0 if delta_p >= 0.0 else 1
		out.append("这一回合%s胜率大幅上升。" % _side_label(names, benef))
	elif absi(delta_pct) >= 6:
		var benef2 := 0 if delta_p >= 0.0 else 1
		out.append("这一回合%s胜率小幅%s。" % [_side_label(names, benef2), "上升" if delta_p >= 0.0 else "下降"])
	else:
		var ag := ds0 if actor == 0 else ds1
		if ag >= 2:
			out.append("%s这一回合连拿 %d 分，但局势仍在拉锯。" % [actor_name, ag])
		elif ag > 0:
			out.append("%s这一回合拿下 %d 分。" % [actor_name, ag])
		else:
			out.append("局势变化不大。")
	return "".join(out)


# ---------- Markdown 输出 ----------

static func to_markdown(ins: Dictionary) -> String:
	var meta: Dictionary = ins.get("meta", {})
	var names: Array = meta.get("names", ["玩家 1", "玩家 2"])
	var out: Array = []
	var score: Array = meta.get("score", [0, 0])
	var winner := int(meta.get("winner", -1))
	out.append("# 对局复盘：%s vs %s" % [String(names[0]), String(names[1])])
	out.append("")
	out.append("- 比分：%d : %d%s" % [int(score[0]), int(score[1]),
		(" · %s 获胜" % _side_label(names, winner)) if winner >= 0 else " · 未结束"])
	var bfs_out: Array = meta.get("battlefields", [])
	var bf0 := String(bfs_out[0]) if bfs_out.size() > 0 else "战场 A"
	var bf1 := String(bfs_out[1]) if bfs_out.size() > 1 else "战场 B"
	out.append("- 战场：%s（%s 的战场） / %s（%s 的战场）" % [
		bf0, String(names[0]), bf1, String(names[1])])
	if String(meta.get("when", "")) != "":
		out.append("- 时间：%s · 来源：%s" % [String(meta["when"]), String(meta.get("source", ""))])
	out.append("")
	# 胜率走势
	out.append("## 蓝方胜率（%s 视角）· 逐回合" % String(names[0]))
	out.append("")
	out.append("| 回合 | 行动方 | 比分 | 蓝方胜率 | 变化 |")
	out.append("| --- | --- | --- | --- | --- |")
	for tr_v in (ins.get("turns", []) as Array):
		var tr: Dictionary = tr_v
		var t := int(tr["turn"])
		var delta := int(tr["delta_pct"])
		var d_txt := "—" if bool(tr["is_first_rated"]) else ("%+d%%" % delta)
		out.append("| T%d | %s | %d:%d | %s | %s |" % [t,
			_side_label(names, int(tr["actor"])),
			int((tr["score"] as Array)[0]), int((tr["score"] as Array)[1]),
			("—" if bool(tr["is_first_rated"]) else "%d%%" % int(tr["prob0_pct"])), d_txt])
	out.append("")
	# 高光时刻
	var highlights: Array = ins.get("highlights", [])
	if not highlights.is_empty():
		out.append("## 高光时刻")
		out.append("")
		for hv in highlights:
			var h: Dictionary = hv
			out.append("%d. **第 %d 回合 · %s**（%+d%%）" % [int(h["rank"]), int(h["turn"]),
				String(h["title"]), int(h["delta_pct"])])
			out.append("   %s" % String(h["summary"]))
		out.append("")
	# 解说要点
	var points: Array = ins.get("points", [])
	if not points.is_empty():
		out.append("## 解说要点")
		out.append("")
		for pv in points:
			var p: Dictionary = pv
			out.append("- **T%d · %s**：%s" % [int(p["turn"]), String(p["title"]), String(p["summary"])])
		out.append("")
	# 表现检查
	out.append("## 本局表现检查")
	out.append("")
	out.append("| 项目 | %s | %s |" % [String(names[0]), String(names[1])])
	out.append("| --- | --- | --- |")
	var perf: Array = ins.get("performance", [])
	if perf.size() >= 2:
		var p0: Dictionary = perf[0]
		var p1: Dictionary = perf[1]
		out.append("| 法力利用率 | %d%% · 用掉 %d / 可支配 %d | %d%% · 用掉 %d / 可支配 %d |" % [
			int(p0["energy_pct"]), int(p0["energy_used"]), int(p0["energy_avail"]),
			int(p1["energy_pct"]), int(p1["energy_used"]), int(p1["energy_avail"])])
		out.append("| 英雄表现 | %s | %s |" % [
			_champion_desc(p0["champion"]), _champion_desc(p1["champion"])])
		out.append("| 传奇技能使用次数 | %s | %s |" % [
			_legend_desc(p0), _legend_desc(p1)])
		out.append("| 抽牌数 | %d | %d |" % [int(p0["draws"]), int(p1["draws"])])
		out.append("| 战场得分 | 征服 %d · 据守 %d | 征服 %d · 据守 %d |" % [
			int(p0["conquer_total"]), int(p0["hold_total"]),
			int(p1["conquer_total"]), int(p1["hold_total"])])
	out.append("")
	# 战场得分明细
	out.append("### 战场得分")
	out.append("")
	for pv in perf:
		var p2: Dictionary = pv
		out.append("- **%s**" % String(p2["name"]))
		var bs: Dictionary = p2["battlefield_scores"]
		if bs.is_empty():
			out.append("  - 无得分记录")
		for bk in bs.keys():
			var r: Dictionary = bs[bk]
			out.append("  - %s：征服 %d（%s）· 据守 %d（%s）" % [
				String(bk), int(r["conquer"]), _turns_txt(r["conquer_turns"]),
				int(r["hold"]), _turns_txt(r["hold_turns"])])
	out.append("")
	# 逐回合复盘
	out.append("## 逐回合复盘")
	out.append("")
	for tr_v in (ins.get("turns", []) as Array):
		var tr2: Dictionary = tr_v
		var t2 := int(tr2["turn"])
		var delta2 := int(tr2["delta_pct"])
		var head := "### 第 %d 回合 · %s · 比分 %d:%d" % [t2, _side_label(names, int(tr2["actor"])),
			int((tr2["score"] as Array)[0]), int((tr2["score"] as Array)[1])]
		if not bool(tr2["is_first_rated"]):
			head += " · 蓝方胜率 %d%%（%+d%%）" % [int(tr2["prob0_pct"]), delta2]
		out.append(head)
		out.append("")
		out.append("- 主要原因：%s" % String(tr2["reason_text"]))
		out.append("- 打法标签：%s（本回合动作归类）" % String(tr2["tactic"]))
		var th: Dictionary = tr2.get("tactic_history", {})
		if not th.is_empty():
			var oparts: Array = []
			for o_v in (th["options"] as Array):
				var o2: Dictionary = o_v
				oparts.append("%s %d%%" % [String(o2["action"]), int(o2["pct"])])
			out.append("- 类似局面倾向（%s，%s，n=%d）：%s" % [
				String(th["bucket"]), String(th["source"]), int(th["n"]), " · ".join(oparts)])
		if not (tr2["plays"] as Array).is_empty():
			out.append("- 出牌：%s" % "；".join(tr2["plays"]))
		var hr2: Dictionary = tr2.get("hand_read", {})
		if not hr2.is_empty():
			out.append("- 手牌预估：%s 握有 %s 的概率约 %d%%（下回合可用 %d 费）" % [_side_label(names, int(hr2["side"])), String(hr2["name"]), int(hr2["pct"]), int(hr2["next_mana"])])
		var hands2: Array = tr2["hands"]
		out.append("- 手牌：%s：%s ｜ %s：%s" % [String(names[0]),
			"、".join(hands2[0]) if not (hands2[0] as Array).is_empty() else "无",
			String(names[1]),
			"、".join(hands2[1]) if not (hands2[1] as Array).is_empty() else "无"])
		out.append("")
	out.append("## 口径说明")
	out.append("")
	for n in (ins.get("notes", []) as Array):
		out.append("- %s" % String(n))
	return "\n".join(out) + "\n"


static func _legend_desc(p: Dictionary) -> String:
	var parts: Array = []
	var ab_v: Variant = p.get("legend_abilities", [])
	if typeof(ab_v) == TYPE_ARRAY:
		for av in (ab_v as Array):
			if typeof(av) != TYPE_DICTIONARY:
				continue
			var ab: Dictionary = av
			var kind := String(ab.get("ability", ""))
			var nm := kind
			if kind == "activate":
				nm = "发动"
			elif kind == "empower":
				nm = "强化"
			elif kind == "draw":
				nm = "抽牌"
			elif kind == "draw_discard":
				nm = "抽牌弃牌"
			if int(ab.get("n", 0)) > 0:
				parts.append("%s %d 次" % [nm, int(ab.get("n", 0))])
	if parts.is_empty():
		return "发动 %d 次" % int(p.get("legend_uses", 0))
	return " · ".join(parts)


static func _champion_desc(c: Dictionary) -> String:
	if not bool(c.get("played", false)):
		return "%s · 未登场" % String(c.get("name", "英雄"))
	return "%s · 第 %d 回合登场 · 在场 %d 回合 · 在场期间得 %d 分 · 下场 %d 次" % [
		String(c.get("name", "英雄")), int(c.get("first_turn", 0)),
		int(c.get("on_turns", 0)), int(c.get("scored_while_on", 0)), int(c.get("drops", 0))]


static func _turns_txt(arr: Variant) -> String:
	if typeof(arr) != TYPE_ARRAY or (arr as Array).is_empty():
		return "无"
	var parts: Array = []
	for x in (arr as Array):
		parts.append("T%d" % int(x))
	return "、".join(parts)