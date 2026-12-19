extends RefCounted
## 种子码（2026-11-24）：把「种子 + 卡池选择器 + BattleSim 构造参数」压成一段
## 可粘贴文本，供开始页「种子导入」复现同一开局。
##
## 格式：SEED1-<base64url(zstd(JSON))>
##   JSON = {"v":1, "seed":int, "bundle":selector, "setup":setup}
##
## 只放重建对局必需的字段：卡池/传奇/英雄、双方卡组与符文、战场、先后手、
## 模式/赛制/AI 档位。卡面整表不入码，导入端按本机卡池重建。
##
## 兼容：解码时允许整段战报/多行文本一起粘贴，会自动截取 SEED1- 之后的第一段
## base64url 字符（忽略其中的换行与空格）。

const PREFIX := "SEED1-"
const VERSION := 1


static func encode(seed_value: int, selector: Dictionary, setup: Dictionary,
		meta: Dictionary = {}) -> String:
	var payload := {
		"v": VERSION,
		"seed": int(seed_value),
		"bundle": selector.duplicate(true),
		"setup": setup.duplicate(true),
		"meta": meta.duplicate(true),
	}
	var raw := JSON.stringify(payload).to_utf8_buffer()
	# 4 字节原始长度 + ZSTD 压缩体：Godot 的 decompress 需要显式大小。
	var comp: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var blob := PackedByteArray()
	blob.resize(4)
	blob.encode_u32(0, raw.size())
	blob.append_array(comp)
	var b64 := Marshalls.raw_to_base64(blob)
	b64 = b64.replace("+", "-").replace("/", "_").replace("=", "")
	return PREFIX + b64


## 卡表签名：只覆盖这局用到的牌（双方主牌/备牌/符文/战场），
## 用于提示「导出时的卡表与当前版本不同」。bf_cards 传入战场卡数据。
static func card_sig(setup: Dictionary, cards: Dictionary, bf_cards: Array = []) -> String:
	var ids: Dictionary = {}
	for key in ["deck", "opp_deck", "sideboard", "opp_sideboard"]:
		for cid in (setup.get(key, []) as Array):
			ids[String(cid)] = true
	for key in ["battlefields", "opp_battlefields"]:
		for bid in (setup.get(key, []) as Array):
			ids[String(bid)] = true
	var sorted: Array = ids.keys()
	sorted.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for cid in sorted:
		var cd: Dictionary = cards.get(String(cid), {}) as Dictionary
		ctx.update((String(cid) + "|").to_utf8_buffer())
		ctx.update(JSON.stringify(cd).to_utf8_buffer())
	for bf in bf_cards:
		ctx.update(JSON.stringify(bf).to_utf8_buffer())
	for key in ["runes", "opp_runes"]:
		ctx.update((String(key) + "|").to_utf8_buffer())
		ctx.update(JSON.stringify(setup.get(key, [])).to_utf8_buffer())
	return ctx.finish().hex_encode().substr(0, 16)


## 从复盘 JSON 取种子码；老战报没有 seed_code 时，用 decks/battlefields 重建。
static func from_replay(data: Dictionary, bundle: Dictionary = {}) -> Dictionary:
	var meta: Dictionary = data.get("meta", {}) as Dictionary
	var code := String(meta.get("seed_code", ""))
	if code != "":
		var d := decode(code)
		if not d.is_empty():
			return d
	var sel: Dictionary = (data.get("bundle", {}) as Dictionary).duplicate(true)
	var setup: Dictionary = (data.get("setup", {}) as Dictionary).duplicate(true)
	if setup.is_empty():
		# 旧复盘兼容：v1 一直带 decks/battlefields，可重建最小构造参数。
		var decks: Dictionary = data.get("decks", {}) as Dictionary
		setup = {
			"mode": String(meta.get("mode", "AI")),
			"format": String(meta.get("format", sel.get("format", "wild"))),
			"first_side": int(meta.get("first_side", 0)),
			"defer_deal": true,
		}
		if String(meta.get("ai_strength", "")) != "":
			setup["ai_strength"] = String(meta["ai_strength"])
		var pairs := [["deck", "side0"], ["opp_deck", "side1"],
			["runes", "side0_runes"], ["opp_runes", "side1_runes"]]
		for p in pairs:
			var v: Variant = decks.get(String(p[1]), [])
			if v is Array and not (v as Array).is_empty():
				setup[String(p[0])] = (v as Array).duplicate(true)
		# 新战报存 ID；老战报的 battlefields 是显示名，按 bundle 做一次名称→ID 映射。
		var name2id: Dictionary = {}
		if not bundle.is_empty():
			for x in ((bundle.get("game", {}) as Dictionary).get("battlefields", []) as Array):
				var xd: Dictionary = x as Dictionary
				var bid_x := String(xd.get("id", ""))
				if bid_x != "":
					name2id[String(xd.get("name", bid_x))] = bid_x
		var bf_ids: Array = data.get("battlefields_ids", []) as Array
		if bf_ids.is_empty():
			for raw in (data.get("battlefields", []) as Array):
				var key := String(raw)
				var mapped := String(name2id.get(key, key))
				# 名称映射不到、且不像卡牌 id（不含 '-'）→ 丢弃，避免把中文名当 ID。
				if name2id.has(key) or mapped.find("-") >= 0:
					bf_ids.append(mapped)
		if bf_ids.size() > 0:
			setup["battlefields"] = [String(bf_ids[0])]
		if bf_ids.size() > 1:
			setup["opp_battlefields"] = [String(bf_ids[1])]
	if setup.is_empty() or sel.is_empty():
		return {}
	# 官方 RiftAtlas 回放转出的数据带 opening（洗牌后/调度前的完整牌序）：
	# 种子复现按「同牌序开局」用 AI 模式并延迟发牌，调度窗调 deal_opening() 时
	# 从预设牌库末尾抽出与官方完全相同的起手，余下牌库顺序也一致。
	var opening_v: Variant = data.get("opening", null)
	if typeof(opening_v) == TYPE_DICTIONARY and not (opening_v as Dictionary).is_empty():
		var op: Dictionary = opening_v
		setup["opening"] = op.duplicate(true)
		setup["mode"] = "AI"
		setup["defer_deal"] = true
		if String(setup.get("format", "")) == "":
			setup["format"] = String(sel.get("format", "wild"))
		# 卡组/符文也以官方开局帧为准（含换备后的实际牌表与符文库），与预设牌序一致。
		var op_decks: Variant = op.get("decks", null)
		if typeof(op_decks) == TYPE_ARRAY and (op_decks as Array).size() >= 2:
			if typeof((op_decks as Array)[0]) == TYPE_ARRAY and not ((op_decks as Array)[0] as Array).is_empty():
				setup["deck"] = ((op_decks as Array)[0] as Array).duplicate()
			if typeof((op_decks as Array)[1]) == TYPE_ARRAY and not ((op_decks as Array)[1] as Array).is_empty():
				setup["opp_deck"] = ((op_decks as Array)[1] as Array).duplicate()
		var op_runes: Variant = op.get("runes", null)
		if typeof(op_runes) == TYPE_ARRAY and (op_runes as Array).size() >= 2:
			if typeof((op_runes as Array)[0]) == TYPE_ARRAY and not ((op_runes as Array)[0] as Array).is_empty():
				setup["runes"] = ((op_runes as Array)[0] as Array).duplicate(true)
			if typeof((op_runes as Array)[1]) == TYPE_ARRAY and not ((op_runes as Array)[1] as Array).is_empty():
				setup["opp_runes"] = ((op_runes as Array)[1] as Array).duplicate(true)
	# 官方回放没有本地种子（meta.seed=0）：用 replay_id 派生确定性种子（只影响后续抽牌）。
	var seed_out := int(meta.get("seed", 0))
	if seed_out == 0 and String(meta.get("replay_id", "")) != "":
		seed_out = (absi(String(meta["replay_id"]).hash()) % 2000000000) + 1
	return {
		"seed": seed_out,
		"bundle": sel,
		"setup": setup,
		"meta": {
			"deck_name": String(meta.get("deck_name", "")),
			"card_sig": String(meta.get("card_sig", "")),
		},
	}


## 返回 {"seed": int, "bundle": Dictionary, "setup": Dictionary}；失败返回 {}。
static func decode(code: String) -> Dictionary:
	var text := String(code)
	var at := text.find(PREFIX)
	if at < 0:
		return {}
	var rest := text.substr(at + PREFIX.length())
	var buf := ""
	for ch in rest:
		if ch == "\n" or ch == "\r" or ch == " " or ch == "\t":
			continue
		var ok := (ch >= "A" and ch <= "Z") or (ch >= "a" and ch <= "z") \
			or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_"
		if not ok:
			break
		buf += ch
	if buf.length() < 8:
		return {}
	var b64 := buf.replace("-", "+").replace("_", "/")
	while b64.length() % 4 != 0:
		b64 += "="
	var blob: PackedByteArray = Marshalls.base64_to_raw(b64)
	if blob.size() < 5:
		return {}
	var raw_size := int(blob.decode_u32(0))
	if raw_size <= 0 or raw_size > 4 * 1024 * 1024:
		return {}
	var raw: PackedByteArray = blob.slice(4).decompress(
		raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.is_empty() or raw.size() != raw_size:
		return {}
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	if int(d.get("v", 0)) != VERSION:
		return {}
	if not d.has("seed"):
		return {}
	if typeof(d.get("bundle")) != TYPE_DICTIONARY:
		return {}
	if typeof(d.get("setup")) != TYPE_DICTIONARY:
		return {}
	return {
		"seed": int(d["seed"]),
		"bundle": (d["bundle"] as Dictionary).duplicate(true),
		"setup": (d["setup"] as Dictionary).duplicate(true),
		"meta": (d.get("meta", {}) as Dictionary).duplicate(true),
	}