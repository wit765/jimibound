extends RefCounted
## 只读数据层：把 tools/build_ogn_proto.py 产出的卡池交给 Godot。
## 卡面缩略图用 proto/thumbs/*.jpg（3.42 MB），不碰 assets/cards/images/ 的 1.33 GB 原图。

const GAME := "res://data/godot_game_data.json"
const GAME_VEN := "res://data/godot_game_data_ven.json"
const GAME_RAD := "res://data/godot_game_data_rad.json"
const GAME_SFD := "res://data/godot_game_data_sfd.json"
const GAME_UNL := "res://data/godot_game_data_unl.json"
## RAD 9 传奇变体（tools/build_rad_all_legends.py 生成）：
## 每个变体以该传奇的两色领域身份构建 39 主牌 + 12 符文，并错开 2 张战场。
## 9 个变体合计覆盖全部 127 张可编组卡与全部 10 张战场。
const GAME_RAD_L1 := "res://data/godot_game_data_rad_L1.json"
const GAME_RAD_L2 := "res://data/godot_game_data_rad_L2.json"
const GAME_RAD_L3 := "res://data/godot_game_data_rad_L3.json"
const GAME_RAD_L4 := "res://data/godot_game_data_rad_L4.json"
const GAME_RAD_L5 := "res://data/godot_game_data_rad_L5.json"
const GAME_RAD_L6 := "res://data/godot_game_data_rad_L6.json"
const GAME_RAD_L7 := "res://data/godot_game_data_rad_L7.json"
const GAME_RAD_L8 := "res://data/godot_game_data_rad_L8.json"
const GAME_RAD_L9 := "res://data/godot_game_data_rad_L9.json"
const FULL := "res://data/cards.json"
const THUMB_DIR := "res://proto/thumbs/"
## 安卓随包高清图（tools/gen_mobile_art.gd 生成，.gdignore 不导入）。
const MOBILE_ART_DIR := "res://assets/mobile/cards/%s.bin"

## 可选卡池：id → 数据文件路径
##   OGN = 起源（第一版，39 张纯单位主牌）
##   VEN = 化神争锋（第二版，5 种卡型，主牌混编法术）
##   RAD = 辉耀群星（第五版 Set 5「Radiance」，6 种卡型 + [部署]/[缴械]/[亮出]）
##   SFD = 铸魂淬炼（第六版，装备/[百炼]/[回响] 主题）
##   UNL = 破限（第三弹，UNL 数据无自带符文，符文牌堆复用 OGN 六色符文）
const POOLS := {
	"OGN": GAME,
	"VEN": GAME_VEN,
	"RAD": GAME_RAD,
	"SFD": GAME_SFD,
	"UNL": GAME_UNL,
	"RAD·时间刺客": GAME_RAD_L1,
	"RAD·爆破鬼才": GAME_RAD_L2,
	"RAD·铁铠冥魂": GAME_RAD_L3,
	"RAD·发条魔灵": GAME_RAD_L4,
	"RAD·纳祖芒荣耀": GAME_RAD_L5,
	"RAD·放逐之刃": GAME_RAD_L6,
	"RAD·星籁歌姬": GAME_RAD_L7,
	"RAD·痛苦之拥": GAME_RAD_L8,
	"RAD·德玛西亚皇子": GAME_RAD_L9,
}


static func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("CardDB: cannot open " + path)
		return {}
	var text := f.get_as_text()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("CardDB: invalid JSON " + path)
		return {}
	return parsed as Dictionary


## 读取指定卡池的数据（默认 OGN）
static func pool_data(pool_id: String) -> Dictionary:
	var path: String = String(POOLS.get(pool_id, GAME))
	return _json(path)


## 卡池清单（供 UI 切换）
static func available_pools() -> Array:
	var out := []
	for k in POOLS.keys():
		var pid := String(k)
		if ResourceLoader.exists(String(POOLS[pid])):
			out.append(pid)
	return out


static func bundle() -> Dictionary:
	return bundle_of("OGN")


static func bundle_of(pool_id: String) -> Dictionary:
	var game := pool_data(pool_id)
	var full := _json(FULL)
	var names := {}
	for c in full.get("cards", []):
		names[String(c["id"])] = String(c.get("name", c["id"]))
	# 各卡池的 game.cards 只预生成了「默认传奇身份」的构筑子集。导入/混搭需要
	# 其它颜色的卡（例如 Vex 的翠意/混沌），用完整卡表补全，字段口径与构建脚本一致。
	game["cards"] = _merge_full_cards(game.get("cards", []))
	# 预生成卡池沿用本地图鉴的卡型；RiftRef 修正过的 36 张（RAD）在运行时统一改回。
	_apply_type_overrides(game["cards"])
	return {"game": game, "full": full, "names": names, "pool": pool_id}


static func _apply_type_overrides(cards: Array) -> void:
	var overrides := _type_overrides()
	if overrides.is_empty():
		return
	for c in cards:
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		var ov: Variant = overrides.get(cid, [])
		if typeof(ov) != TYPE_ARRAY or (ov as Array).is_empty():
			continue
		var types: Array = (ov as Array).duplicate()
		var ct := ""
		for t in ["Unit", "Spell", "Gear"]:
			if types.has(t):
				ct = t
				break
		if ct == "":
			continue
		cd["types"] = types
		cd["card_type"] = ct


# ---------- 完整卡表补全 ----------

const DOMAIN_PALETTE := {
	"fury": {"name": "炽烈", "hex": "#D9483E"},
	"calm": {"name": "翠意", "hex": "#48A87A"},
	"mind": {"name": "灵光", "hex": "#3E9BE0"},
	"body": {"name": "摧破", "hex": "#E0873A"},
	"chaos": {"name": "混沌", "hex": "#A45CD6"},
	"order": {"name": "序理", "hex": "#E5C04A"},
}

const TYPE_OVERRIDES := "res://data/card_type_overrides.json"
static var _enriched_cache: Array = []
static var _type_override_cache: Dictionary = {}


## RiftRef 与本地图鉴在 36 张 RAD 卡上卡型不一致（如 Hunting Blind 实为装备，
## 本地误标 Unit 且无战力）。以 RiftRef 为准修正，否则这些卡无法导入/构筑。
static func _type_overrides() -> Dictionary:
	if not _type_override_cache.is_empty():
		return _type_override_cache
	var f := FileAccess.open(TYPE_OVERRIDES, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) == TYPE_DICTIONARY:
		var ov: Variant = (parsed as Dictionary).get("overrides", {})
		if typeof(ov) == TYPE_DICTIONARY:
			_type_override_cache = ov as Dictionary
	return _type_override_cache


## 完整卡表 → 与 game.cards 同口径的可构筑卡（Unit/Spell/Gear）。
static func enriched_cards() -> Array:
	if not _enriched_cache.is_empty():
		return _enriched_cache
	var full := _json(FULL)
	var kw_re := RegEx.new()
	kw_re.compile("\\[([^\\]]+)\\]")
	var overrides := _type_overrides()
	var out: Array = []
	for c in full.get("cards", []):
		var cd: Dictionary = c
		var types: Array = cd.get("types", [])
		var ov: Variant = overrides.get(str(cd.get("id", "")), [])
		if typeof(ov) == TYPE_ARRAY and not (ov as Array).is_empty():
			types = (ov as Array).duplicate()
		var ct := ""
		for t in ["Unit", "Spell", "Gear"]:
			if types.has(t):
				ct = t
				break
		if ct == "":
			continue
		if (cd.get("super_types", []) as Array).has("Token") \
				or (cd.get("super_types", []) as Array).has("Basic"):
			continue
		var energy: Variant = cd.get("energy")
		var might: Variant = cd.get("might")
		var power: Variant = cd.get("power")
		if ct == "Unit" and might == null:
			continue
		if ct != "Unit" and energy == null:
			continue
		var desc := str(cd.get("description", ""))
		var kw: Array = []
		for m in kw_re.search_all(desc):
			var tok := m.get_string(1).strip_edges()
			if tok == "" or tok == "无文本" or kw.has(tok):
				continue
			var cjk := false
			for i in range(tok.length()):
				var code := tok.unicode_at(i)
				if code >= 0x4E00 and code <= 0x9FFF:
					cjk = true
					break
			if cjk:
				kw.append(tok)
		var wander := false
		var mobile := false
		for k in kw:
			if str(k).begins_with("游走"):
				wander = true
			if str(k).begins_with("游走") or str(k).begins_with("急速"):
				mobile = true
		var doms: Array = []
		var labels: Array = []
		var colors: Array = []
		for d in (cd.get("domains", []) as Array):
			var dd := str(d)
			if dd == "" or dd == "colorless":
				continue
			doms.append(dd)
			var pal: Dictionary = DOMAIN_PALETTE.get(dd, {})
			labels.append(str(pal.get("name", dd)))
			colors.append(str(pal.get("hex", "#888888")))
		var pd: String = str(doms[0]) if not doms.is_empty() else ""
		out.append({
			"id": str(cd.get("id", "")),
			"name": str(cd.get("name", "")),
			"code": str(cd.get("public_code", "")),
			"types": types,
			"card_type": ct,
			"rarity": str(cd.get("rarity", "")),
			"domains": cd.get("domains", []),
			"domain_colors": colors,
			"domain_labels": labels,
			"legal": false,
			"energy": int(energy if energy != null else 0),
			"might": int(might if might != null else 0),
			# 注意：这里不能用 `cd.get("power") or 0` —— GDScript 的 or 返回 bool，
			# 任意非零符能费用都会被折成 1（例如时间扭曲 4 → 1，苍穹腾蛟只洞察 1 张）。
			"power": int(power) if power != null and str(power) != "" else 0,
			"power_domain": pd,
			"power_label": str(labels[0]) if not labels.is_empty() else "",
			"desc": desc,
			"desc_zh": "",
			"lang": "zh",
			"face": "zh",
			"tags": cd.get("tags", []),
			"super_types": cd.get("super_types", []),
			"subtitle": str(cd.get("subtitle", "")),
			"play": true,
			"move": 2 if mobile else 1,
			"wander": wander,
			"kw": kw,
			"impl": "完整卡表补全（跨系列构筑 / 导入用）",
			"thumb": "res://proto/thumbs/%s.jpg" % str(cd.get("id", "")),
			"image": str(cd.get("image", "")),
		})
	_enriched_cache = out
	return _enriched_cache


static func _merge_full_cards(existing_raw: Variant) -> Array:
	var by_id := {}
	var out: Array = []
	if typeof(existing_raw) == TYPE_ARRAY:
		for c in (existing_raw as Array):
			var cd: Dictionary = c
			var cid := String(cd.get("id", ""))
			if cid != "" and not by_id.has(cid):
				by_id[cid] = true
				out.append(cd)
	for c in enriched_cards():
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		if cid != "" and not by_id.has(cid):
			by_id[cid] = true
			out.append(cd)
	return out


## 卡 id → 大图路径（res://assets/cards/images/*.png）的懒加载索引。
## 只用于缩略图缺失时的兜底，不参与正常卡池读取。
static var _big_img_index: Dictionary = {}
static var _big_tex_cache: Dictionary = {}
static var _big_tex_hi_cache: Dictionary = {}
## 移动端 WebP 原图缓存（Image）；与磁盘大图缓存分开，避免 null 哨兵互相干扰。
static var _mobile_img_cache: Dictionary = {}


static func _big_image_index() -> Dictionary:
	if not _big_img_index.is_empty():
		return _big_img_index
	var full := _json(FULL)
	for c in full.get("cards", []):
		var cd: Dictionary = c
		var p := String(cd.get("image", ""))
		if p != "":
			_big_img_index[String(cd.get("id", ""))] = p
	return _big_img_index


## 移动端随包 WebP（512px）解码：Android 上磁盘大图不可用时的唯一高清来源。
static func mobile_image(id: String) -> Image:
	if _mobile_img_cache.has(id):
		return _mobile_img_cache[id] as Image
	_mobile_img_cache[id] = null
	var path := MOBILE_ART_DIR % id
	if not FileAccess.file_exists(path):
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_webp_from_buffer(bytes) != OK:
		return null
	_mobile_img_cache[id] = img
	return img


static func mobile_art(id: String) -> Texture2D:
	var img := mobile_image(id)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


## 兜底：直接从磁盘解码大图并缩到缩略图规格。
## 注意 assets/cards/images/ 刻意不进 Godot 导入管线（1.33 GB），
## 所以这里走 FileAccess 而非 ResourceLoader；导出后 res:// 指向 pck 会安全返回 null，
## 此时回退到随包的 assets/mobile/cards/<id>.webp。
static func _big_thumb(id: String) -> Texture2D:
	if _big_tex_cache.has(id):
		return _big_tex_cache[id] as Texture2D
	_big_tex_cache[id] = null
	var p := String(_big_image_index().get(id, ""))
	var img: Image = null
	if p != "":
		var disk := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(disk):
			img = Image.load_from_file(disk)
	if img == null or img.is_empty():
		img = mobile_image(id)
	if img == null or img.is_empty():
		return null
	img = img.duplicate() as Image
	img.resize(150, 210, Image.INTERPOLATE_LANCZOS)
	var tex := ImageTexture.create_from_image(img)
	_big_tex_cache[id] = tex
	return tex


## 卡面缩略图。优先 proto/thumbs/<id>.jpg；
## 该系列没生成缩略图时（如 OGS 试炼之地 24 张此前完全缺失）用大图兜底，
## 保证传奇选择列表与战斗界面传奇区不会出现空白卡图。
## 高分辨率卡图（不缩放），用于概览区放大的卡面。
## 与 _big_thumb 共用磁盘大图索引，只是不 resize。导出后 res:// 指向 pck 会安全返回 null。
static func image_hi(id: String) -> Texture2D:
	if _big_tex_hi_cache.has(id):
		return _big_tex_hi_cache[id] as Texture2D
	_big_tex_hi_cache[id] = null
	var p := String(_big_image_index().get(id, ""))
	var img: Image = null
	if p != "":
		var disk := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(disk):
			img = Image.load_from_file(disk)
	if img == null or img.is_empty():
		img = mobile_image(id)
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_big_tex_hi_cache[id] = tex
	return tex


static func thumb(id: String) -> Texture2D:
	var path := THUMB_DIR + id + ".jpg"
	if ResourceLoader.exists(path):
		var tex: Variant = load(path)
		if tex is Texture2D:
			return tex as Texture2D
	var big := _big_thumb(id)
	if big != null:
		return big
	return placeholder(id)


## 无卡图时的程序化占位卡面。
## 开源仓库不随附官方卡图：本地把图片放到 assets/cards/images/<id>.png
## 或 proto/thumbs/<id>.jpg 即自动生效；没有图时用带领域配色与卡型徽记的占位面，
## 保证构筑、对局与回放界面都能正常显示且不依赖任何受版权保护的素材。
static var _ph_cache: Dictionary = {}
static var _meta_cache: Dictionary = {}


static func _card_meta(id: String) -> Dictionary:
	if _meta_cache.is_empty():
		var full := _json(FULL)
		for c in full.get("cards", []):
			var cd: Dictionary = c
			var cid := String(cd.get("id", ""))
			if cid != "":
				_meta_cache[cid] = cd
	return _meta_cache.get(id, {}) as Dictionary


static func _ph_diamond(img: Image, cx: int, cy: int, r: int, color: Color) -> void:
	for dy in range(-r, r + 1):
		var half := r - absi(dy)
		img.fill_rect(Rect2i(cx - half, cy + dy, half * 2 + 1, 1), color)


static func _ph_triangle(img: Image, cx: int, cy: int, r: int, color: Color) -> void:
	for i in range(r * 2):
		var half := int(float(i) * float(r) / float(r * 2))
		img.fill_rect(Rect2i(cx - half, cy - r + i, half * 2 + 1, 1), color)


static func _ph_ring(img: Image, cx: int, cy: int, r: int, thick: int, color: Color) -> void:
	var inner := maxi(0, r - thick)
	var inner2 := inner * inner
	var outer2 := r * r
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var d2 := dx * dx + dy * dy
			if d2 <= outer2 and d2 >= inner2:
				img.set_pixel(cx + dx, cy + dy, color)


static func placeholder(id: String, w: int = 150, h: int = 210) -> Texture2D:
	var key := "%s|%d|%d" % [id, w, h]
	if _ph_cache.has(key):
		return _ph_cache[key] as Texture2D
	var meta := _card_meta(id)
	var domains: Array = meta.get("domains", [])
	var types: Array = meta.get("types", [])
	var base := Color(0.24, 0.27, 0.34)
	var accent := Color(0.85, 0.72, 0.42)
	if domains.size() > 0 and DOMAIN_PALETTE.has(String(domains[0])):
		base = Color(String((DOMAIN_PALETTE[String(domains[0])] as Dictionary).get("hex", "#3D4557")))
	if domains.size() > 1 and DOMAIN_PALETTE.has(String(domains[1])):
		accent = Color(String((DOMAIN_PALETTE[String(domains[1])] as Dictionary).get("hex", "#D9B86A")))
	var dark := base.darkened(0.62)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(dark)
	var band_h := maxi(4, int(h * 0.16))
	img.fill_rect(Rect2i(0, 0, w, band_h), base.darkened(0.22))
	img.fill_rect(Rect2i(0, band_h, w, maxi(1, int(h * 0.012))), accent)
	var bw := maxi(2, int(w * 0.035))
	var frame := base.lerp(Color.WHITE, 0.18)
	img.fill_rect(Rect2i(0, 0, w, bw), frame)
	img.fill_rect(Rect2i(0, h - bw, w, bw), frame)
	img.fill_rect(Rect2i(0, 0, bw, h), frame)
	img.fill_rect(Rect2i(w - bw, 0, bw, h), frame)
	var cx := w / 2
	var cy := int(h * 0.42)
	var r := maxi(6, int(minf(float(w), float(h)) * 0.20))
	var cardinal := "Unit"
	for x in types:
		var ts := String(x)
		if ts == "Unit" or ts == "Spell" or ts == "Gear" or ts == "Rune" or ts == "Battlefield":
			cardinal = ts
			break
	var glyph := base.lerp(Color.WHITE, 0.55)
	if cardinal == "Rune":
		_ph_ring(img, cx, cy, r, maxi(2, r / 5), glyph)
	elif cardinal == "Spell":
		_ph_triangle(img, cx, cy, r, glyph)
	elif cardinal == "Gear":
		img.fill_rect(Rect2i(cx - r, cy - r, r * 2, r * 2), glyph)
		var hole := maxi(2, r / 3)
		img.fill_rect(Rect2i(cx - r + hole, cy - r + hole, r * 2 - hole * 2, r * 2 - hole * 2), dark)
	elif cardinal == "Battlefield":
		var half_w := int(r * 1.3)
		var bar := maxi(2, r / 3)
		img.fill_rect(Rect2i(cx - half_w, cy - r, half_w * 2, bar), glyph)
		img.fill_rect(Rect2i(cx - half_w, cy, half_w * 2, bar), glyph)
		img.fill_rect(Rect2i(cx - half_w, cy + r - bar, half_w * 2, bar), glyph)
	else:
		_ph_diamond(img, cx, cy, r, glyph)
		if (meta.get("super_types", []) as Array).has("Champion"):
			img.fill_rect(Rect2i(cx - r / 2, cy - maxi(1, r / 6), r, maxi(2, r / 3)), dark)
	var hsh := absi(hash(id))
	var line_y := int(h * 0.68)
	var line_w := int(w * 0.62)
	var bar_h := maxi(2, int(h * 0.022))
	var line_col := base.lerp(Color.WHITE, 0.35)
	for i in range(3):
		var lw := line_w
		if i > 0:
			lw = int(float(line_w) * (0.5 + float((hsh >> (i * 4)) & 7) / 14.0))
		if lw > 6:
			img.fill_rect(Rect2i((w - lw) / 2, line_y + i * (bar_h * 2 + 3), lw, bar_h),
				line_col.darkened(0.1 * float(i)))
	var tex := ImageTexture.create_from_image(img)
	_ph_cache[key] = tex
	return tex
