extends RefCounted
## 卡组数据层：传奇选择 / 可用卡筛选 / 构筑校验 / 符文分配 / user:// 持久化。
## 纯静态函数，UI 与测试共用；不依赖 Node。
##
## 构筑口径：
##   传奇先定 → 传奇的两色领域身份（domain identity）决定可入构筑的卡与符文；
##   卡牌 domains ⊆ 传奇身份（colorless 视为无颜色）才合法，不再依赖数据里
##   按「卡池默认传奇」预先算好的 legal 标记。

const CardDB := preload("res://scripts/CardDB.gd")

const FILE := "user://decks.json"
## 内置卡组种子：首次安装（user://decks.json 不存在）时复制到用户存档。
## 内容来自构建机的 decks.json（导入的 11 套卡组）；已存在用户存档时绝不覆盖。
const SEED_DECKS := "res://data/seed_decks.json"
## 内置卡组只合并一次；升级安装/已有存档也会补上，但绝不覆盖同名用户卡组。
## 2026-11-21b：新增放逐之刃 / 皎月女神，标记升版让已装旧包的用户也补上这两套。
## 2026-11-23：新增导入 · 虚空掠夺者（Kha'Zix）。
## 2026-11-23b：新增导入 · 荒漠屠夫（Renekton），并同步腕豪/虚空掠夺者的玩家侧修改。
## 2026-11-24：同步构建机 14 套卡组（新增标准 · 傲之追猎者 / 山隐之焰 / 含羞蓓蕾 /
## 虚空之女，移除旧的「导入 · 虚空之女」）。
const SEED_MARKER := "user://decks_seed_20261208.done"
const MAX_COPIES := 3
const RUNE_TOTAL := 12
const THUMB_DIR := "res://proto/thumbs/"
## 英文 / 中文卡名 → 卡 id 列表（tools/build_card_names.js 生成）。
const NAME_MAP := "res://data/card_names.json"
## 外号表（挖机 → 雷克塞 / 跳水 → 清理门户 …），并入卡名解析供搜索与导入使用。
const NICK_MAP := "res://data/card_nicknames.json"

const SCHEMA_VERSION := 1
const BAK_SUFFIX := ".bak"
const TMP_SUFFIX := ".tmp"

## 全系列混用后的统一卡组存档键；旧系列键只在迁移读取时使用。
const ALL_POOL := "ALL"
## 官方禁卡表（tools/fetch_banlist.js 生成）；正常模式用 standard，狂野模式不限。
const BANLIST := "res://data/banlist.json"
static var _ban_cache: Dictionary = {}

## 测试可覆盖存档路径（空 = 默认 user://decks.json）。
static var _file_override: String = ""

## 已接进 BattleSim.legend_effect 的传奇效果 id；其余传奇目前只提供颜色身份。
const IMPLEMENTED_LEGENDS := {
	"beginning_draw_if_hand_lt_2": true,
	"legend_unl_227_219": true,
	"legend_rad_141_167": true,
	"legend_rad_169_167": true,
	"legend_sfd_185_221": true,
}

## 已实装的传奇「名称」。BattleSim.LegendEffects 按名称索引，
## 因此同一传奇的异画 / 重印（不同 id）都能命中同一套效果。
const IMPLEMENTED_LEGEND_NAMES := {
	# 默认传奇（暴走萝莉）
	"暴走萝莉": true,
	# RAD 专用代码
	"时间刺客": true, "爆破鬼才": true, "铁铠冥魂": true, "发条魔灵": true,
	"纳祖芒荣耀": true, "放逐之刃": true, "星籁歌姬": true, "痛苦之拥": true,
	"德玛西亚皇子": true,
	# 已有特殊实现
	"傲之追猎者": true, "荣耀行刑官": true,
	# LegendEffects 补充表
	"赏金猎人": true, "德玛西亚之力": true, "腕豪": true, "无极剑圣": true,
	"盲僧": true, "九尾妖狐": true, "疾风剑豪": true, "曙光女神": true,
	"不灭狂雷": true, "诺克萨斯之手": true, "虚空之女": true, "迅捷斥候": true,
	"奥术先驱": true, "光辉女郎": true, "黑暗之女": true, "铁血狼母": true,
	"沙漠死神": true, "暮光之眼": true, "荒漠屠夫": true, "离群之刺": true,
	"影流之主": true, "未来守护者": true, "流光镜影": true, "狂暴之心": true,
	"战争女神": true, "无双剑姬": true, "武器大师": true, "刀锋舞者": true,
	"山隐之焰": true, "圣枪游侠": true, "机械公敌": true, "探险家": true,
	"沙漠皇帝": true, "炼金男爵": true, "虚空遁地兽": true, "虚空掠夺者": true,
	"圣锤之毅": true, "无极宗师": true, "愁云使者": true, "含羞蓓蕾": true,
	"血港鬼影": true, "戏命师": true, "皮城执法官": true, "皎月女神": true,
	"翠神": true, "诡术妖姬": true,
}

static func _name_implemented(nm: String) -> bool:
	if IMPLEMENTED_LEGEND_NAMES.has(nm):
		return true
	for k in IMPLEMENTED_LEGEND_NAMES.keys():
		if nm.begins_with(String(k)):
			return true
	return false

static var _legend_cache: Dictionary = {}
static var _card_cache: Dictionary = {}
static var _universe_cache: Array = []
static var _set_cache: Dictionary = {}
static var _name_cache: Dictionary = {}


## 合并时优先保留 play=true 的记录：各卡池的 play 是按“该池默认传奇”预计算的，
## 同一张卡在别的传奇身份下可能合法（例如 OGN 的翠意牌对 Riven 合法、对默认的
## 炽烈+混沌非法）。若先遇到 play=false 的池记录，后面的完整卡表补全不能丢。
## 卡池记录若带着未修正的卡型（RAD 的 36 张 → card_type_overrides.json），
## 以完整卡表的类型为准，否则法术会被当成装备 / 装备被当成单位结算。
static func _put_universe(by_id: Dictionary, c: Dictionary) -> void:
	var cid := String(c.get("id", ""))
	if cid == "":
		return
	if not by_id.has(cid):
		by_id[cid] = c
		return
	var old: Dictionary = by_id[cid]
	if not bool(old.get("play", true)) and bool(c.get("play", true)):
		by_id[cid] = c
		return
	if String(old.get("card_type", "")) != String(c.get("card_type", "")):
		old["types"] = (c.get("types", []) as Array).duplicate()
		old["card_type"] = String(c.get("card_type", ""))


## 全系列可玩卡合并（各卡池的 game.cards 按 id 去重）。
## 构筑不按卡池分割：传奇身份只限制颜色，卡牌可以跨系列混用。
static func universe_cards(bundle: Dictionary) -> Array:
	if not _universe_cache.is_empty():
		return _universe_cache
	var by_id := {}
	for pid in CardDB.available_pools():
		var g: Dictionary = CardDB.pool_data(String(pid))
		for c in (g.get("cards", []) as Array):
			_put_universe(by_id, c)
	# 当前包里的卡一定保留（测试或自定义数据可能不在 POOLS 里）
	for c in ((bundle.get("game", {}) as Dictionary).get("cards", []) as Array):
		_put_universe(by_id, c)
	# 预生成数据只覆盖各池默认身份；完整卡表补全跨身份 / 跨系列的构筑卡。
	for c in CardDB.enriched_cards():
		_put_universe(by_id, c)
	var out: Array = []
	for cid in by_id.keys():
		out.append(by_id[cid])
	_universe_cache = out
	return _universe_cache


## 卡牌所属系列代码（用于混搭时标注来源）。
static func set_of(bundle: Dictionary, card_id: String) -> String:
	if _set_cache.is_empty():
		for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
			var cd: Dictionary = c
			_set_cache[String(cd.get("id", ""))] = String(cd.get("set_id", ""))
	return String(_set_cache.get(card_id, ""))


# ---------- 卡池 / 规则 ----------

static func deck_size(bundle: Dictionary) -> int:
	var meta: Dictionary = (bundle.get("game", {}) as Dictionary).get("meta", {})
	return int(meta.get("deck_size", 39))


static func identity(bundle: Dictionary) -> Array:
	var meta: Dictionary = (bundle.get("game", {}) as Dictionary).get("meta", {})
	return (meta.get("domain_identity", []) as Array).duplicate()


static func default_legend(bundle: Dictionary) -> Dictionary:
	return ((bundle.get("game", {}) as Dictionary).get("legend", {}) as Dictionary)


static func default_legend_id(bundle: Dictionary) -> String:
	return String(default_legend(bundle).get("id", ""))


# ---------- 传奇 ----------

static func _has_type(cd: Dictionary, t: String) -> bool:
	for x in (cd.get("types", []) as Array):
		if String(x) == t:
			return true
	return false


static func _thumb_path(id: String) -> String:
	var p := THUMB_DIR + id + ".jpg"
	return p if ResourceLoader.exists(p) else ""


static func _legend_prefer(a: Dictionary, b: Dictionary, def_id: String) -> bool:
	var aid := String(a.get("id", ""))
	var bid := String(b.get("id", ""))
	if aid == def_id:
		return true
	if bid == def_id:
		return false
	# 同一传奇的异画/重印：优先效果已实装的那版
	var aimpl := IMPLEMENTED_LEGENDS.has("legend_" + aid.replace("-", "_")) \
		or _name_implemented(String(a.get("name", "")))
	var bimpl := IMPLEMENTED_LEGENDS.has("legend_" + bid.replace("-", "_")) \
		or _name_implemented(String(b.get("name", "")))
	if aimpl != bimpl:
		return aimpl
	var at := _thumb_path(aid) != ""
	var bt := _thumb_path(bid) != ""
	if at != bt:
		return at
	return aid < bid


static func _impl_text(effect_id: String, default_note: String = "",
		legend_name: String = "") -> String:
	if IMPLEMENTED_LEGENDS.has(effect_id) or (legend_name != "" and _name_implemented(legend_name)):
		return "传奇效果已实装"
	if default_note != "":
		return default_note
	return "传奇效果暂未实装（仅颜色身份生效）"


## 把 data/cards.json 的传奇记录整理成与卡池 legend 同形的字典。
static func _legend_view(bundle: Dictionary, raw: Dictionary) -> Dictionary:
	var def := default_legend(bundle)
	var nm := String(raw.get("name", ""))
	if not def.is_empty() and String(def.get("name", "")) == nm:
		var out := def.duplicate(true)
		out["default"] = true
		var meta: Dictionary = (bundle.get("game", {}) as Dictionary).get("meta", {})
		out["set"] = String(meta.get("set", ""))
		out["set_name"] = String(meta.get("set_name", ""))
		out["name_full"] = _field_str(raw, "name_full")
		out["subtitle"] = _field_str(raw, "subtitle")
		out["impl"] = _impl_text(String(out.get("effect_id", "")),
			String(def.get("impl", "")), nm)
		return out
	var game: Dictionary = bundle.get("game", {})
	var palette: Dictionary = (game.get("meta", {}) as Dictionary).get("domain_palette", {})
	var ident: Array = (raw.get("domains", []) as Array).duplicate()
	var labels: Array = []
	for d in ident:
		var dd := String(d)
		labels.append(String((palette.get(dd, {}) as Dictionary).get("name", dd)))
	var lid := String(raw.get("id", ""))
	var effect_id := "legend_" + lid.replace("-", "_")
	return {
		"id": lid,
		"name": nm,
		"name_full": _field_str(raw, "name_full"),
		"subtitle": _field_str(raw, "subtitle"),
		"code": String(raw.get("public_code", "")),
		"set": String(raw.get("set_id", "")),
		"set_name": String(raw.get("set_name", "")),
		"description": String(raw.get("description", "")),
		"domains": ident,
		"domain_labels": labels,
		"tags": (raw.get("tags", []) as Array).duplicate(),
		"thumb": _thumb_path(lid),
		"image": String(raw.get("image", "")),
		"effect_id": effect_id,
		"impl": _impl_text(effect_id, "", nm),
		"default": false,
	}


static func _tags_overlap(a: Array, b: Array) -> bool:
	for x in a:
		if b.has(x):
			return true
	return false


static func _hero_for_raw_legend(bundle: Dictionary, lg: Dictionary) -> Dictionary:
	if lg.is_empty():
		return {}
	if String(lg.get("id", "")) == default_legend_id(bundle):
		var dh: Dictionary = (bundle.get("game", {}) as Dictionary).get("hero", {})
		if not dh.is_empty():
			return dh.duplicate(true)
	var ident: Array = (lg.get("domains", []) as Array)
	var tags: Array = (lg.get("tags", []) as Array)
	var best: Dictionary = {}
	for c in universe_cards(bundle):
		var cd: Dictionary = c
		if not bool(cd.get("play", true)):
			continue
		var sup: Array = cd.get("super_types", [])
		if not sup.has("Champion"):
			continue
		if not _fits(cd, ident):
			continue
		if not _tags_overlap(cd.get("tags", []) as Array, tags):
			continue
		var cid := String(cd.get("id", ""))
		if best.is_empty() or cid < String(best.get("id", "")):
			best = cd
	return best.duplicate(true) if not best.is_empty() else {}


## 该传奇能凑满主牌吗（同色卡名至少 deck_size/3 个）。
static func _buildable(bundle: Dictionary, lg: Dictionary) -> bool:
	var ident: Array = (lg.get("domains", []) as Array)
	if ident.is_empty():
		return false
	var hero_name := String(_hero_for_raw_legend(bundle, lg).get("name", ""))
	var need := int(ceil(float(deck_size(bundle)) / float(MAX_COPIES)))
	var names := {}
	for c in universe_cards(bundle):
		var cd: Dictionary = c
		if not bool(cd.get("play", true)):
			continue
		if not _playable_type(cd):
			continue
		if not _fits(cd, ident):
			continue
		var nm := String(cd.get("name", ""))
		if hero_name != "" and nm == hero_name:
			continue
		names[nm] = true
		if names.size() >= need:
			return true
	return names.size() >= need


## 全部系列的可选传奇（按颜色对排序，只保留能凑满主牌的）。
## 判重键 = 完整卡名（主标题 + 副标题）+ 印刷族组键：
## 副标题不同的传奇是不同卡，绝不合并；同一张卡的异画/超编/重印合并成
## 一行，并把全部印刷放进 alts 供 UI 的 ⟳ 切换。
static func legends(bundle: Dictionary) -> Array:
	var key := "ALL2|" + default_legend_id(bundle)
	if _legend_cache.has(key):
		return (_legend_cache[key] as Array).duplicate(true)
	var def_id := default_legend_id(bundle)
	var by_name := {}
	var group_ids := {}
	var order: Array = []
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		var cd: Dictionary = c
		if not _has_type(cd, "Legend"):
			continue
		var cid := String(cd.get("id", ""))
		if cid == "" or full_card_name(cd) == "":
			continue
		var k := full_card_name(cd) + "|" + print_group_key(bundle, cid)
		if not group_ids.has(k):
			group_ids[k] = {}
		(group_ids[k] as Dictionary)[cid] = true
		if not by_name.has(k):
			by_name[k] = cd
			order.append(k)
		elif _legend_prefer(cd, by_name[k] as Dictionary, def_id):
			by_name[k] = cd
	var out: Array = []
	for k in order:
		var lg := _legend_view(bundle, by_name[k] as Dictionary)
		var ids: Array = []
		for id in (group_ids[k] as Dictionary).keys():
			ids.append(String(id))
		ids.sort()
		lg["alts"] = ids
		if _buildable(bundle, lg):
			out.append(lg)
	out.sort_custom(func(a, b):
		var da := "、".join((a as Dictionary).get("domains", []) as Array)
		var db := "、".join((b as Dictionary).get("domains", []) as Array)
		if da != db:
			return da < db
		return String((a as Dictionary).get("name", "")) < String((b as Dictionary).get("name", "")))
	_legend_cache[key] = out.duplicate(true)
	return out


static func legend_by_id(bundle: Dictionary, legend_id: String) -> Dictionary:
	var def := default_legend(bundle)
	if legend_id == "" or legend_id == String(def.get("id", "")):
		return def.duplicate(true)
	for lg in legends(bundle):
		if String((lg as Dictionary).get("id", "")) == legend_id:
			return (lg as Dictionary).duplicate(true)
	# legends() 按中文名去重，异画 / 重印可能被合并掉；直接从完整卡表补视图。
	for c in _legend_raw_cards(bundle):
		var cd: Dictionary = c
		if String(cd.get("id", "")) == legend_id:
			return _legend_view(bundle, cd)
	return {}


## 全卡池战场目录（去重、按名称排序）。卡组需要从中选 3 张。
static func battlefield_catalog(bundle: Dictionary) -> Array:
	var by_name := {}
	var order: Array = []
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		var cd: Dictionary = c
		if not _has_type(cd, "Battlefield"):
			continue
		if ((cd.get("super_types", []) as Array)).has("Token"):
			continue
		var nm := String(cd.get("name", ""))
		if nm == "":
			continue
		# 副标题不同的同名战场是不同卡，按完整卡名判重
		var k := full_card_name(cd)
		if not by_name.has(k):
			order.append(k)
		by_name[k] = cd
	var out: Array = []
	for k in order:
		var cd: Dictionary = by_name[k]
		out.append({
			"id": String(cd.get("id", "")),
			"name": String(cd.get("name", "")),
			"name_full": full_card_name(cd),
			"description": String(cd.get("description", "")),
			"set": String(cd.get("set_id", "")),
			"thumb": _thumb_path(String(cd.get("id", ""))),
		})
	out.sort_custom(func(a, b):
		return String((a as Dictionary).get("name", "")) < String((b as Dictionary).get("name", "")))
	return out


static func resolve_battlefield(bundle: Dictionary, name: String, code: String = "") -> String:
	var cat := battlefield_catalog(bundle)
	var want := _norm_name(name)
	var c := code.strip_edges().to_lower().replace("/", "-")
	for b in cat:
		var bid := String((b as Dictionary).get("id", "")).to_lower()
		if c != "" and bid.begins_with(c):
			return String((b as Dictionary).get("id", ""))
		if want != "" and _norm_name(String((b as Dictionary).get("name", ""))) == want:
			return String((b as Dictionary).get("id", ""))
	# 英文/别名：构筑站导出的牌表用英文战场名（Ruined Monastery / The Candlelit
	# Sanctum…），战场目录只存中文名，需再走一次双语名表。
	for cand in name_candidates(name):
		if not battlefield_by_id(bundle, String(cand)).is_empty():
			return String(cand)
	return ""


static func battlefield_by_id(bundle: Dictionary, bid: String) -> Dictionary:
	if bid == "":
		return {}
	# 直接查完整卡表：目录按卡名去重，可能只保留了异画 id（如 ogn-276a），
	# 而禁卡表 / 存档里仍可能是 ogn-276。
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		var cd: Dictionary = c
		if String(cd.get("id", "")) != bid or not _has_type(cd, "Battlefield"):
			continue
		return {
			"id": bid,
			"name": String(cd.get("name", bid)),
			"description": String(cd.get("description", "")),
			"set": String(cd.get("set_id", "")),
			"thumb": _thumb_path(bid),
		}
	for b in battlefield_catalog(bundle):
		if String((b as Dictionary).get("id", "")) == bid:
			return b as Dictionary
	return {}


## 战场牌同样在正常模式禁卡表内（如 ogn-284 力量方尖碑、ogn-276 攀圣长阶）。
## 战场不在 game.cards 里，得从战场目录取字典再判，不能用 card_by_id。
static func is_banned_battlefield(bundle: Dictionary, bid: String,
		format: String = "") -> bool:
	if format != "normal" or bid == "":
		return false
	return is_banned(battlefield_by_id(bundle, bid), format)


## 默认三战场：优先卡池预置的 battlefields，不足 3 张时从全目录补。
## format="normal" 时跳过禁卡战场；format 为空（纯数据/测试调用）保持旧口径。
static func default_battlefields(bundle: Dictionary, n: int = 3,
		format: String = "") -> Array:
	var out: Array = []
	var sources: Array = []
	var game: Dictionary = bundle.get("game", {})
	sources.append_array(game.get("battlefields", []) as Array)
	# 禁卡被剔除后需要补位：优先补当前系列的战场，避免默认战场突然跳到别的系列。
	var set_id := String((game.get("meta", {}) as Dictionary).get("set", ""))
	var same_set: Array = []
	var other_set: Array = []
	for b in battlefield_catalog(bundle):
		if set_id != "" and String((b as Dictionary).get("set", "")) == set_id:
			same_set.append(b)
		else:
			other_set.append(b)
	sources.append_array(same_set)
	sources.append_array(other_set)
	for x in sources:
		var bid := ""
		if x is Dictionary:
			bid = String((x as Dictionary).get("id", ""))
		else:
			bid = String(x)
		if bid == "" or out.has(bid):
			continue
		if is_banned_battlefield(bundle, bid, format):
			continue
		out.append(bid)
		if out.size() >= n:
			break
	return out


static func validate_battlefields(bundle: Dictionary, ids: Array,
		format: String = "") -> Array:
	var errs: Array = []
	if ids.size() != 3:
		errs.append("战场 %d/3 张" % ids.size())
	var seen := {}
	for x in ids:
		var bid := String(x)
		if seen.has(bid):
			errs.append("战场重复：「%s」" % battlefield_by_id(bundle, bid).get("name", bid))
			continue
		seen[bid] = true
		var info := battlefield_by_id(bundle, bid)
		if info.is_empty():
			errs.append("未知战场：「%s」" % bid)
			continue
		if is_banned_battlefield(bundle, bid, format):
			# 前缀与主牌禁卡保持一致：_refresh_start_state() 把「正常模式禁卡…」
			# 当软错误，允许点开始后自动切狂野，而不是把开始按钮禁用。
			errs.append("正常模式禁卡战场：「%s」" % String(info.get("name", bid)))
	return errs


static func hero_for_legend(bundle: Dictionary, lg: Dictionary) -> Dictionary:
	return _hero_for_raw_legend(bundle, lg)


# ---------- 英雄区（Chosen Champion 专用位） ----------
## 官方口径（APK 引擎文案实证）：「英雄也是单位。预先选定的一张放在英雄区」
## 「必须与传奇卡对应」。英雄区是独立 1 张槽位，不占 39 张主牌。
## 「同名」= 与该传奇默认英雄卡名完全一致；带副标题的异名版本（例如
## 「阿狸，天真绮梦」）不是同名英雄，不能进英雄区。
static var _hero_zone_cache: Dictionary = {}

## 该传奇允许放进英雄区的全部卡：同名英雄的所有印刷 / 异画 / 重印。
## 过滤条件：Champion 超类型 + 卡名一致 + 颜色在传奇身份内 + 角色标签与传奇对应。
## 默认传奇的 tags 为空（卡池预置），此时回落到默认英雄的 tags。
static func hero_candidates(bundle: Dictionary, legend_id: String = "") -> Array:
	var key := "ALL|" + legend_id + "|" + default_legend_id(bundle)
	if _hero_zone_cache.has(key):
		return (_hero_zone_cache[key] as Array).duplicate(true)
	var lg := legend_by_id(bundle, legend_id)
	var base := hero_for_legend(bundle, lg)
	var base_name := String(base.get("name", ""))
	var base_id := String(base.get("id", ""))
	# 英雄区是官方「同名英雄」口径：主标题一致即可，副标题不同的版本
	# （Vex, Apathetic / Vex, Cheerless）都是合法的同名英雄，导入卡表会用到。
	# 副标题不同的卡是不同卡：它们各自成行、名字带副标题区分，但「异画切换」
	# 只在同印刷族内循环（见 alts），绝不跨副标题。
	var out: Array = []
	if base_name != "":
		var ident := identity_for(bundle, legend_id)
		var role_tags: Array = lg.get("tags", [])
		if role_tags.is_empty():
			role_tags = base.get("tags", [])
		var seen := {}
		for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
			var raw: Dictionary = c
			if not (raw.get("super_types", []) as Array).has("Champion"):
				continue
			if String(raw.get("name", "")) != base_name:
				continue
			if not _fits(raw, ident):
				continue
			if not role_tags.is_empty() \
					and not _tags_overlap(raw.get("tags", []) as Array, role_tags):
				continue
			var cid := String(raw.get("id", ""))
			if cid == "" or seen.has(cid):
				continue
			seen[cid] = true
			var view := full_card_by_id(bundle, cid)
			if view.is_empty():
				view = raw.duplicate(true)
			view["thumb"] = _thumb_path(cid)
			view["set"] = String(raw.get("set_id", ""))
			view["set_name"] = String(raw.get("set_name", ""))
			view["code"] = String(raw.get("public_code", view.get("code", "")))
			view["name_zh"] = String(raw.get("name_zh", base_name))
			view["name_en"] = String(raw.get("name_en", ""))
			view["name_full"] = String(raw.get("name_full", base_name))
			out.append(view)
		# 默认英雄置顶，其余按「系列 + 卡号」稳定排序，保证 UI 顺序可复现。
		out.sort_custom(func(a, b):
			var ia := String((a as Dictionary).get("id", ""))
			var ib := String((b as Dictionary).get("id", ""))
			if ia == base_id:
				return true
			if ib == base_id:
				return false
			var sa := String((a as Dictionary).get("set", "")) + ia
			var sb := String((b as Dictionary).get("set", "")) + ib
			return sa < sb)
	# 同一张卡的所有印刷放进 alts，供英雄区 / 详情页 ⟳ 直接切换
	var cand_ids: Array = []
	for c in out:
		cand_ids.append(String((c as Dictionary).get("id", "")))
	for c in out:
		var cd: Dictionary = c
		var mine: Array = []
		for id in print_group(bundle, String(cd.get("id", ""))):
			var a := String(id)
			if a != String(cd.get("id", "")) and cand_ids.has(a):
				mine.append(a)
		cd["alts"] = mine
	_hero_zone_cache[key] = out.duplicate(true)
	return out


## 英雄槽是否合法。空字符串视作合法：旧存档 / 未指定时开局回落传奇默认英雄。
static func hero_is_legal(bundle: Dictionary, hero_id: String,
		legend_id: String = "") -> bool:
	if hero_id == "":
		return true
	for c in hero_candidates(bundle, legend_id):
		if String((c as Dictionary).get("id", "")) == hero_id:
			return true
	return false


## 英雄槽校验文案；空串 = 合法。
static func hero_error(bundle: Dictionary, hero_id: String,
		legend_id: String = "") -> String:
	if hero_is_legal(bundle, hero_id, legend_id):
		return ""
	var lg := legend_by_id(bundle, legend_id)
	var base := hero_for_legend(bundle, lg)
	return "英雄区只能放与传奇「%s」对应的同名英雄「%s」" % [
		String(lg.get("name", "?")), String(base.get("name", "?"))]


## 英雄区当前卡（未指定 / 旧存档时回落默认英雄）。
static func hero_for_deck(bundle: Dictionary, legend_id: String = "",
		hero_id: String = "") -> Dictionary:
	var cands := hero_candidates(bundle, legend_id)
	if cands.is_empty():
		return hero_for_legend(bundle, legend_by_id(bundle, legend_id))
	if hero_id != "":
		for c in cands:
			var cd: Dictionary = c
			if String(cd.get("id", "")) == hero_id:
				return cd
	return cands[0] as Dictionary


## 传奇身份颜色（传奇的两色领域）。空 / 默认传奇回落到卡池 meta。
static func identity_for(bundle: Dictionary, legend_id: String = "") -> Array:
	if legend_id == "" or legend_id == default_legend_id(bundle):
		return identity(bundle)
	var lg := legend_by_id(bundle, legend_id)
	if lg.is_empty():
		return identity(bundle)
	var d: Array = (lg.get("domains", []) as Array).duplicate()
	return d if not d.is_empty() else identity(bundle)


# ---------- 可用卡 ----------

static func _playable_type(cd: Dictionary) -> bool:
	var ct := card_type(cd)
	# Token 是标记卡（如 OGN-999「增益」），不可构筑，不能进主牌池。
	return ct != "Battlefield" and ct != "Legend" and ct != "Rune" and ct != "Token"


## 卡牌颜色是否落在传奇身份内；colorless / 无领域牌永远可入。
static func _fits(cd: Dictionary, ident: Array) -> bool:
	for x in (cd.get("domains", []) as Array):
		var d := String(x)
		if d == "" or d == "colorless":
			continue
		if not ident.has(d):
			return false
	return true


## 指定传奇身份下可入构筑的卡（按 id，同名异画都保留）。
## include_banned=true 时保留正常模式禁卡，供编辑器灰显与校验区分原因。
static func _legal_cards_for(bundle: Dictionary, legend_id: String,
		allow_hero: bool, format: String, include_banned: bool) -> Array:
	var ident := identity_for(bundle, legend_id)
	var hero_name := String(hero_for_legend(bundle, legend_by_id(bundle, legend_id)).get("name", ""))
	var out: Array = []
	for c in universe_cards(bundle):
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		if cid == "":
			continue
		if not bool(cd.get("play", true)):
			continue
		if not _fits(cd, ident):
			continue
		if not _playable_type(cd):
			continue
		# 同名英雄默认走独立英雄槽，不占 39 张主牌（与数据构建脚本口径一致）。
		# 导入的官方卡表会把 Chosen Champion 同时列进 MainDeck，此时由 allow_hero 放行。
		if not allow_hero and hero_name != "" and String(cd.get("name", "")) == hero_name:
			continue
		if not include_banned and is_banned(cd, format):
			continue
		out.append(cd)
	return out


static func all_legal_cards_for(bundle: Dictionary, legend_id: String = "",
		allow_hero: bool = false, format: String = "") -> Array:
	return _legal_cards_for(bundle, legend_id, allow_hero, format, false)


## 兼容旧调用：按卡池默认传奇筛选。
static func all_legal_cards(bundle: Dictionary) -> Array:
	return all_legal_cards_for(bundle, "")


## 编辑器展示用：同一张卡（完整卡名 + 印刷族）只留一个代表，优先用卡池
## 预构筑里出现过的 id。副标题不同的卡是不同卡，必须各自成行。
## 正常模式下禁卡仍返回，但带 banned=true，由 UI 灰显并禁止加入。
static func card_pool(bundle: Dictionary, legend_id: String = "",
		allow_hero: bool = false, format: String = "") -> Array:
	var game: Dictionary = bundle.get("game", {})
	var preset: Dictionary = {}
	for cid in (game.get("deck", []) as Array):
		preset[String(cid)] = true
	# 同名重印优先用当前卡池的版本（规则文案/缩略图更贴近所选默认系列）
	var local: Dictionary = {}
	for c in (game.get("cards", []) as Array):
		local[String((c as Dictionary).get("id", ""))] = true
	var source: Array = _legal_cards_for(bundle, legend_id, allow_hero, format, true)
	var src_ids := {}
	for c in source:
		src_ids[String((c as Dictionary).get("id", ""))] = true
	var by_name := {}
	var order: Array = []
	for c in source:
		var raw: Dictionary = c
		var cd: Dictionary = raw.duplicate(true)
		cd["banned"] = is_banned(raw, format)
		var cid := String(cd.get("id", ""))
		# 印刷族组键已含「完整卡名隔离 + 同族异画合并」：薇古丝三种副标题
		# 各有独立组键，各占一行；同一张卡的异画只留一个代表。
		# 不拼 full_card_name：运行时卡池有些记录缺 name_full / 缺 subtitle，
		# 会把同一印刷族误拆成两行。
		var nm := print_group_key(bundle, cid)
		if not by_name.has(nm):
			by_name[nm] = cd
			order.append(nm)
		else:
			var cur: Dictionary = by_name[nm]
			var cur_id := String(cur.get("id", ""))
			var cur_banned := bool(cur.get("banned", false))
			var cand_banned := bool(cd.get("banned", false))
			if cur_banned and not cand_banned:
				by_name[nm] = cd
			elif cand_banned and not cur_banned:
				pass
			elif preset.has(cid) and not preset.has(cur_id):
				by_name[nm] = cd
			elif local.has(cid) and not local.has(cur_id) and not preset.has(cur_id):
				by_name[nm] = cd
	var out: Array = []
	for nm in order:
		var entry: Dictionary = by_name[nm]
		var ids: Array = []
		for id in print_group(bundle, String(entry.get("id", ""))):
			var alt := String(id)
			if alt != String(entry.get("id", "")) and src_ids.has(alt):
				ids.append(alt)
		entry["alts"] = ids
		out.append(entry)
	out.sort_custom(func(a, b):
		var ea := _int_field(a as Dictionary, "energy")
		var eb := _int_field(b as Dictionary, "energy")
		if ea != eb:
			return ea < eb
		return String((a as Dictionary).get("name", "")) < String((b as Dictionary).get("name", "")))
	return out


static func _card_map(bundle: Dictionary) -> Dictionary:
	var key := "ALL"
	if _card_cache.has(key):
		return _card_cache[key] as Dictionary
	var m := {}
	for c in universe_cards(bundle):
		m[String((c as Dictionary).get("id", ""))] = c
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		var cid := String((c as Dictionary).get("id", ""))
		if not m.has(cid):
			m[cid] = c
	_card_cache[key] = m
	return m


static func card_by_id(bundle: Dictionary, cid: String) -> Dictionary:
	return (_card_map(bundle).get(cid, {}) as Dictionary)


## 完整卡表记录（含 subtitle / description）；运行时池里的精简记录没有这些字段。
static func full_card_by_id(bundle: Dictionary, cid: String) -> Dictionary:
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		if String((c as Dictionary).get("id", "")) == cid:
			return (c as Dictionary).duplicate(true)
	return {}


## 关键词标记集合（来自 data/keywords_apk.json 的 token 字段）。
## 卡面文本里以 [token] 形式出现，例如 [待命]、[法盾]。
const KEYWORD_TOKENS := [
	"反应","迅捷","急速","法盾","待命","伏击","游走","坚守","强攻","壁垒",
	"后排","部署","瞬息","狩猎","缴械","预知","强化","百炼","灵便","唯我",
	"流转","回响","绝念","洞察","亮出","鼓舞","燃烧","眩晕","横置","获得"]


## 卡组统计：供开始页「统计」标签页使用。
## 费用 = energy（符能/法力费用）；战力仅统计单位（Unit）；关键词按 [token] 检测。
static func deck_stats(bundle: Dictionary, deck: Array, legend_id: String = "") -> Dictionary:
	var stats := {
		"main": 0, "avg_cost": 0.0, "avg_power": 0.0, "energy_demand": 0,
		"curve_vals": [], "curve_labels": [],
		"power_vals": [], "power_labels": [],
		"domains": [], "keywords": [],
	}
	if deck.is_empty():
		return stats
	# deck 是 id 数组，每张副本一个元素 → 先计数
	var count_map := {}
	for cid in deck:
		var s := String(cid)
		count_map[s] = int(count_map.get(s, 0)) + 1
	var total := 0
	var cost_sum := 0.0
	var power_sum := 0.0
	var power_n := 0
	var energy_demand := 0
	var curve := {}
	var power_hist := {}
	var dom := {}   # domain -> {cards, energy}
	var kw := {}    # token -> count
	for cid in count_map.keys():
		var c: Dictionary = full_card_by_id(bundle, String(cid))
		if c.is_empty():
			continue
		var n: int = int(count_map[cid])
		var energy: int = _int_field(c, "energy")
		# 单位战力存于 `might`（OGN 卡表 power 字段对单位恒为 null），非单位不计入战力。
		var power: int = _int_field(c, "might")
		var types: Array = c.get("types", [])
		var is_unit: bool = (types.has("Unit"))
		var doms: Array = c.get("domains", [])
		var desc: String = String(c.get("description", ""))
		if desc == "":
			desc = String(c.get("description_zh", ""))
		total += n
		cost_sum += float(energy) * float(n)
		if energy > 0:
			energy_demand += n
		if not curve.has(energy):
			curve[energy] = 0
		curve[energy] += n
		if is_unit:
			power_sum += float(power) * float(n)
			power_n += n
			if not power_hist.has(power):
				power_hist[power] = 0
			power_hist[power] += n
		for d in doms:
			var ds := String(d)
			if not dom.has(ds):
				dom[ds] = {"cards": 0, "energy": 0}
			(dom[ds] as Dictionary)["cards"] += n
			(dom[ds] as Dictionary)["energy"] += energy * n
		for t in KEYWORD_TOKENS:
			if desc.find("[" + t + "]") != -1:
				kw[t] = int(kw.get(t, 0)) + n
	stats["main"] = total
	stats["avg_cost"] = cost_sum / float(total) if total > 0 else 0.0
	stats["avg_power"] = power_sum / float(power_n) if power_n > 0 else 0.0
	stats["energy_demand"] = energy_demand
	var costs := curve.keys()
	costs.sort()
	for cv in costs:
		(stats["curve_vals"] as Array).append(int(curve[cv]))
		(stats["curve_labels"] as Array).append(str(cv))
	var pws := power_hist.keys()
	pws.sort()
	for pv in pws:
		(stats["power_vals"] as Array).append(int(power_hist[pv]))
		(stats["power_labels"] as Array).append(str(pv))
	var dom_rows := []
	for d in dom.keys():
		var dd: Dictionary = dom[d]
		dom_rows.append({"label": _domain_label(bundle, String(d)),
			"value": int(dd["cards"]), "color": _domain_color(bundle, String(d)),
			# 保留领域 key：统计页「领域构成」据此挂对应符能图标（与对战页同一套）。
			"domain": String(d)})
	dom_rows.sort_custom(func(a, b): return int(a["value"]) > int(b["value"]))
	stats["domains"] = dom_rows
	var kw_rows := []
	for t in kw.keys():
		if int(kw[t]) > 0:
			kw_rows.append({"kw": String(t), "count": int(kw[t])})
	kw_rows.sort_custom(func(a, b): return int(a["count"]) > int(b["count"]))
	stats["keywords"] = kw_rows
	return stats


static func _domain_label(bundle: Dictionary, d: String) -> String:
	var palette: Dictionary = (bundle.get("game", {}).get("meta", {}) as Dictionary).get("domain_palette", {})
	if palette.has(d):
		return String((palette[d] as Dictionary).get("name", d))
	return d


static func _domain_color(bundle: Dictionary, d: String) -> Color:
	var palette: Dictionary = (bundle.get("game", {}).get("meta", {}) as Dictionary).get("domain_palette", {})
	if palette.has(d):
		var rgb: Array = (palette[d] as Dictionary).get("rgb", [0.7, 0.7, 0.7])
		if rgb.size() >= 3:
			return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))
	return Color(0.66, 0.76, 0.88)


static func card_type(cd: Dictionary) -> String:
	if cd.has("card_type"):
		return String(cd["card_type"])
	var ts: Array = cd.get("types", [])
	return String(ts[0]) if not ts.is_empty() else "Unit"


## 印刷组键：把公开卡号归一化到「基础卡号」。
##   SFD-227*/221（星标异画）→ SFD-227
##   SFD-057a/221（showcase） → SFD-057
##   OGN-119a/298            → OGN-119
##   VEN-SP3/006             → VEN-SP3（结尾是数字，字母后缀剥除不影响）
## 只用中文名分组会把同名不同编号 / 不同颜色的卡当成异画：
## 例如「阿狸」SFD-227（灵光）与 OGN-066（翠意）是两张不同的卡。
static func base_card_code(cd: Dictionary) -> String:
	var raw := String(cd.get("public_code", cd.get("code", "")))
	if raw == "":
		return ""
	var x := raw.strip_edges().to_upper().replace(" ", "")
	x = x.trim_prefix("[").trim_suffix("]")
	var slash := x.find("/")
	if slash >= 0:
		x = x.substr(0, slash)
	x = x.replace("*", "")
	return x.rstrip("ABCDEFGHIJKLMNOPQRSTUVWXYZ")


## 卡名按「完整卡名」比对：官方异画常带副标题（「阿狸，天真绮梦」），
## 副标题不同即为不同卡牌，绝不合并到「阿狸」的印刷组。
## 完整卡名 = 主标题 + 副标题。数据里 name 只存主标题，副标题在
## subtitle / name_full；「薇古丝」的玩世不恭 / 冷眼旁观 / 郁郁是 3 张
## 不同的卡，按 name 判重会把 UNL 两版全丢掉，只剩 SFD 那张。
## name_full 全表 100% 覆盖且含副标题，用它做判重键最稳。
## 卡表里有大量「键存在但值为 null」的字段（subtitle / name_full 等），
## 直接 String(null) 会抛 Invalid call 'String' constructor。
static func _field_str(cd: Dictionary, key: String) -> String:
	var v: Variant = cd.get(key, null)
	return "" if v == null else String(v)


## 卡表里 energy / power 等数值字段可能是 null（例如无威力值的英雄），
## int(null) 会抛 Invalid call. Nonexistent 'int' constructor，统一走这里。
static func _int_field(cd: Dictionary, key: String) -> int:
	var v: Variant = cd.get(key, 0)
	var t := typeof(v)
	if v == null or t == TYPE_ARRAY or t == TYPE_DICTIONARY:
		return 0
	return int(v)


static func full_card_name(cd: Dictionary) -> String:
	var f := _field_str(cd, "name_full")
	if f != "":
		return f
	var nm := _field_str(cd, "name")
	var sub := _field_str(cd, "subtitle")
	if sub != "" and nm.find(sub) < 0:
		return nm + "，" + sub
	return nm


## 印刷族映射缓存（按完整卡表签名区分，避免不同 bundle 串用）。
static var _print_family_cache: Dictionary = {}


## 同一张卡的「数值签名」（不含系列）：卡名 + 领域 + 费用/战力/威力 + 卡型。
## 刻意不含 description：异画 / 勘误印刷的括号提示写法不同，仍是同一张卡。
static func _card_stat(cd: Dictionary) -> String:
	# 必须用完整卡名（主标题 + 副标题）：name 只存主标题，
	# 副标题不同的卡是不同卡牌，不能靠 name 并组。
	return "%s|%s|%s|%s|%s|%s|%s" % [
		full_card_name(cd), str(cd.get("domains", [])),
		str(cd.get("energy")), str(cd.get("might")), str(cd.get("power")),
		str(cd.get("types", [])), str(cd.get("super_types", []))]


## 同系列分组用：系列 + 数值签名。
static func _print_stat(cd: Dictionary) -> String:
	return String(cd.get("set_id", "")) + "|" + _card_stat(cd)


## cid → 印刷组键。全表一次算完并缓存。
## 常规印刷：组键 = 基础卡号（SFD-227*/221 → SFD-227）。
## 第一步（同系列超编）：编号超过该系列 collector_number_max 的替代印刷，
##   例如 UNL-238/219「纳什男爵」与 UNL-147/219 是同一张卡的不同插画，
##   挂回「同系列 + 同签名 + 唯一低编号母卡」的组键。
## 第二步（跨系列重印）：有些超编异画的母卡在别的系列，
##   例如 SFD-227 阿狸 → OGN-119、VEN-175 杰斯 → SFD-084、SFD-235 亚索 → OGN-205。
##   要求完整卡名一致 + 同领域 + 同数值 + 母卡组键得票唯一最高，
##   整组同 base 印刷一起挂过去。
## 两步都要求至少一方是超编卡；完整卡名（含副标题）不一致 / 不同颜色 /
## 不同数值的卡绝不并组——副标题不同就是不同的卡牌。
## 找不到唯一母卡时保持自身基础卡号：宁漏勿串。
static func _print_families(bundle: Dictionary) -> Dictionary:
	var full: Dictionary = bundle.get("full", {}) as Dictionary
	var all: Array = full.get("cards", []) as Array
	if all.is_empty():
		return {}
	var stamp := "v2|%d|%s|%s" % [all.size(),
		String((all[0] as Dictionary).get("id", "")),
		String((all[all.size() - 1] as Dictionary).get("id", ""))]
	if _print_family_cache.has(stamp):
		return _print_family_cache[stamp] as Dictionary
	var max_by_set := {}
	for s in (full.get("sets", []) as Array):
		var sd: Dictionary = s
		max_by_set[String(sd.get("id", ""))] = int(sd.get("collector_number_max", 0))
	var groups: Dictionary = {}
	var bases: Dictionary = {}
	var cstats: Dictionary = {}
	var sets: Dictionary = {}
	var names: Dictionary = {}
	var overs: Dictionary = {}
	var base_names: Dictionary = {}
	for c in all:
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		if cid == "":
			continue
		var base := base_card_code(cd)
		var set_id := String(cd.get("set_id", ""))
		var cs := _card_stat(cd)
		var nm := full_card_name(cd)
		var is_over := int(cd.get("collector_number", 0)) \
				> int(max_by_set.get(set_id, 0))
		bases[cid] = base
		cstats[cid] = cs
		sets[cid] = set_id
		names[cid] = nm
		overs[cid] = is_over
		if not base_names.has(base):
			base_names[base] = {}
		(base_names[base] as Dictionary)[nm] = true
		var st := set_id + "|" + cs
		if not groups.has(st):
			groups[st] = {"ids": [], "low": {}, "over": {}}
		var g: Dictionary = groups[st]
		(g["ids"] as Array).append(cid)
		if is_over:
			(g["over"] as Dictionary)[base] = true
		else:
			(g["low"] as Dictionary)[base] = true
	# 自身组键：同基础卡号但完整卡名（含副标题）不同的卡是不同卡牌，
	# 组键必须带上完整卡名，否则详情页会把它们并成一行却切不动。
	var own_keys: Dictionary = {}
	for c in all:
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		if cid == "":
			continue
		var own := String(bases.get(cid, cid))
		if (base_names.get(own, {}) as Dictionary).size() > 1:
			own = own + "|" + String(names.get(cid, ""))
		own_keys[cid] = own
	# 第一步：同系列超编异画挂回唯一低编号母卡
	var fam: Dictionary = {}
	for st in groups.keys():
		var g2: Dictionary = groups[st]
		var low: Dictionary = g2["low"]
		var over: Dictionary = g2["over"]
		var has_cross := false
		for b in over.keys():
			if not low.has(b):
				has_cross = true
				break
		var key := ""
		if has_cross and low.size() == 1:
			key = String(low.keys()[0])
		for cid in (g2["ids"] as Array):
			var c := String(cid)
			fam[c] = key if key != "" else String(own_keys.get(c, c))
	# 第二步：跨系列重印。按「超编基础卡号 + 完整卡名」汇总母卡组键的投票，
	# 票数最高且唯一最高才算配对成功（避免 SP 特殊编号等噪声抢走母卡）。
	var votes: Dictionary = {}
	for c in all:
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		if cid == "" or not bool(overs.get(cid, false)):
			continue
		var b := String(bases.get(cid, ""))
		if String(fam.get(cid, "")) != String(own_keys.get(cid, "")):
			continue  # 已被第一步配对，不重复挂靠
		var cs := String(cstats.get(cid, ""))
		var nm := String(names.get(cid, ""))
		var ss := String(sets.get(cid, ""))
		var pid := b + "|" + nm
		if not votes.has(pid):
			votes[pid] = {}
		var v: Dictionary = votes[pid]
		for m in all:
			var md: Dictionary = m
			var mid := String(md.get("id", ""))
			if mid == "" or bool(overs.get(mid, false)):
				continue
			if String(sets.get(mid, "")) == ss \
					or String(names.get(mid, "")) != nm \
					or String(cstats.get(mid, "")) != cs:
				continue
			var mk := String(fam.get(mid, ""))
			if mk != "":
				v[mk] = int(v.get(mk, 0)) + 1
	var pair_key: Dictionary = {}
	for pid in votes.keys():
		var v2: Dictionary = votes[pid]
		var best := ""
		var best_n := 0
		var tie := false
		for k in v2.keys():
			var n := int(v2[k])
			if n > best_n:
				best = String(k)
				best_n = n
				tie = false
			elif n == best_n:
				tie = true
		if not tie and best != "":
			pair_key[String(pid)] = best
	for c in all:
		var cd2: Dictionary = c
		var cid2 := String(cd2.get("id", ""))
		if cid2 == "" or not bool(overs.get(cid2, false)):
			continue
		var b2 := String(bases.get(cid2, ""))
		var pid2 := b2 + "|" + String(names.get(cid2, ""))
		if pair_key.has(pid2) \
				and String(fam.get(cid2, "")) == String(own_keys.get(cid2, "")):
			fam[cid2] = String(pair_key[pid2])
	_print_family_cache[stamp] = fam
	return fam


## 某张卡的印刷组键；完整卡表缺失时退回 id，避免把无关卡错误并组。
static func print_group_key(bundle: Dictionary, cid: String) -> String:
	var fam := _print_families(bundle)
	if fam.has(cid):
		return String(fam[cid])
	var cd := full_card_by_id(bundle, cid)
	if cd.is_empty():
		cd = card_by_id(bundle, cid)
	var k := base_card_code(cd)
	return k if k != "" else cid


## 同一张卡的其它印刷（异画 / 星标 / showcase / 超编异画），不含自身，稳定排序。
## 判定：印刷组键一致 + 完整卡名（含副标题）一致 + 领域一致；缺一不可。
## 只有主标题与副标题都相同才算异画；「阿狸，天真绮梦」不并入「阿狸」。
## 组键同时覆盖「同卡号异画」「同系列超编异画」与「跨系列重印异画」。
static func alt_variants(bundle: Dictionary, cid: String) -> Array:
	var all: Array = ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array)
	var self_cd := full_card_by_id(bundle, cid)
	if self_cd.is_empty():
		self_cd = card_by_id(bundle, cid)
	if self_cd.is_empty():
		return []
	var fam := _print_families(bundle)
	var key := String(fam.get(cid, ""))
	if key == "":
		key = base_card_code(self_cd)
	var nm := full_card_name(self_cd)
	var domains := str(self_cd.get("domains", []))
	if key == "" or nm == "":
		return []
	var out: Array = []
	for c in all:
		var cc: Dictionary = c
		var other := String(cc.get("id", ""))
		if other == "" or other == cid:
			continue
		var okey := String(fam.get(other, ""))
		if okey == "":
			okey = base_card_code(cc)
		if okey != key or full_card_name(cc) != nm:
			continue
		if str(cc.get("domains", [])) != domains:
			continue
		out.append(other)
	out.sort()
	return out


## 同一张卡的全部印刷 id（含自身），稳定排序。
## 循环切换必须基于这个固定顺序，否则「把当前 id 放首位」会在两版之间来回跳。
static func print_group(bundle: Dictionary, cid: String) -> Array:
	var out: Array = [cid]
	out.append_array(alt_variants(bundle, cid))
	out.sort()
	return out


static func card_name(bundle: Dictionary, cid: String) -> String:
	var cd := card_by_id(bundle, cid)
	if not cd.is_empty():
		return String(cd.get("name", cid))
	var names: Dictionary = bundle.get("names", {})
	return String(names.get(cid, cid))


## 构筑校验：返回空数组 = 合法。错误文案直接给 UI 用。
static func validate_for(bundle: Dictionary, deck: Array, runes: Array,
		legend_id: String = "", allow_hero: bool = false,
		format: String = "", hero_id: String = "") -> Array:
	var errs: Array = []
	var hero_issue := hero_error(bundle, hero_id, legend_id)
	if hero_issue != "":
		errs.append("%s（当前「%s」）" % [hero_issue, card_name(bundle, hero_id)])
	var size := deck_size(bundle)
	if deck.size() != size:
		errs.append("主牌 %d/%d 张" % [deck.size(), size])
	var legal := {}
	# 校验时保留禁卡，先给出「正常模式禁卡」的明确原因；
	# 否则会被误报成「不在传奇身份内」。
	for c in _legal_cards_for(bundle, legend_id, allow_hero, format, true):
		legal[String((c as Dictionary).get("id", ""))] = c
	var by_name := {}
	for cid in deck:
		var key := String(cid)
		var cd := card_by_id(bundle, key)
		if is_banned(cd, format):
			errs.append("正常模式禁卡：「%s」" % card_name(bundle, key))
		if not legal.has(key):
			errs.append("不可用卡牌（不在传奇身份内）：「%s」" % card_name(bundle, key))
			continue
		var nm := String((legal[key] as Dictionary).get("name", key))
		by_name[nm] = int(by_name.get(nm, 0)) + 1
	for nm in by_name.keys():
		if int(by_name[nm]) > MAX_COPIES:
			errs.append("「%s」%d 张，最多 %d 张" % [nm, int(by_name[nm]), MAX_COPIES])
		# [唯我]（规则 825）：同名卡每个卡组最多 1 张。
		if int(by_name[nm]) <= 1:
			continue
		for cid in deck:
			var cdw := card_by_id(bundle, String(cid))
			if String(cdw.get("name", "")) != nm:
				continue
			if (cdw.get("kw", []) as Array).has("唯我"):
				errs.append("「%s」具有 [唯我]，同名卡最多 1 张" % nm)
				break
	var id_set := {}
	for d in identity_for(bundle, legend_id):
		id_set[String(d)] = true
	if runes.size() != RUNE_TOTAL:
		errs.append("符文 %d/%d 张" % [runes.size(), RUNE_TOTAL])
	for r in runes:
		var dd := String((r as Dictionary).get("domain", ""))
		if not id_set.has(dd):
			errs.append("符文领域「%s」不在传奇身份内" % dd)
			break
	return errs


static func validate(bundle: Dictionary, deck: Array, runes: Array) -> Array:
	return validate_for(bundle, deck, runes, "")


# ---------- 卡组导入（英文 / 中文卡名） ----------

static func _name_map() -> Dictionary:
	if not _name_cache.is_empty():
		return _name_cache
	var f := FileAccess.open(NAME_MAP, FileAccess.READ)
	if f == null:
		push_warning("DeckStore: 缺少 " + NAME_MAP + "，英文卡名导入不可用")
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) == TYPE_DICTIONARY:
		_name_cache = parsed as Dictionary
	# 外号并入同一张表：搜索框/导入解析都走 name_candidates，不必另外接线。
	var nf := FileAccess.open(NICK_MAP, FileAccess.READ)
	if nf != null:
		var np: Variant = JSON.parse_string(nf.get_as_text())
		if typeof(np) == TYPE_DICTIONARY:
			var nk: Variant = (np as Dictionary).get("nick", {})
			if typeof(nk) == TYPE_DICTIONARY:
				_name_cache["nick"] = nk
	return _name_cache


static func _norm_name(s: String) -> String:
	var x := s.replace("\t", " ").replace(" ", " ").strip_edges().to_lower()
	x = x.replace("’", "'").replace("‘", "'")
	x = x.replace("“", "\"").replace("”", "\"")
	var parts := x.split(" ", false)
	return " ".join(parts)


# ---------- 正常模式禁卡 ----------

static func _banlist() -> Dictionary:
	if not _ban_cache.is_empty():
		return _ban_cache
	var f := FileAccess.open(BANLIST, FileAccess.READ)
	if f == null:
		push_warning("DeckStore: 缺少 " + BANLIST + "，正常模式将不禁卡")
		return {"ids": {}, "names": {}}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	var ids := {}
	var names := {}
	if typeof(parsed) == TYPE_DICTIONARY:
		for id in ((parsed as Dictionary).get("standard", []) as Array):
			ids[String(id)] = true
		for key in ((parsed as Dictionary).get("standard_names", []) as Array):
			names[String(key)] = true
	_ban_cache = {"ids": ids, "names": names}
	return _ban_cache


static func _ban_key(name: String, subtitle: String) -> String:
	return _norm_name(name) + "|" + _norm_name(subtitle)


## format: "normal" = 标准禁卡生效；其它值（含空串 / "wild"）= 无限制。
static func is_banned(cd: Dictionary, format: String = "") -> bool:
	if format != "normal" or cd.is_empty():
		return false
	var bl := _banlist()
	if bool((bl.get("ids", {}) as Dictionary).get(String(cd.get("id", "")), false)):
		return true
	var key := _ban_key(String(cd.get("name", "")), String(cd.get("subtitle", "")))
	return bool((bl.get("names", {}) as Dictionary).get(key, false))


static func is_banned_id(bundle: Dictionary, cid: String, format: String = "") -> bool:
	return is_banned(card_by_id(bundle, cid), format)


## 卡名 → 候选 id（英文优先，其次中文；同名异画按卡表顺序）。
static func name_candidates(name: String) -> Array:
	var out: Array = []
	var m := _name_map()
	var key := _norm_name(name)
	for sec in ["en", "zh", "nick"]:
		var d: Variant = m.get(sec, {})
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var arr: Variant = (d as Dictionary).get(key, [])
		if typeof(arr) != TYPE_ARRAY:
			continue
		for id in (arr as Array):
			var cid := String(id)
			if cid != "" and not out.has(cid):
				out.append(cid)
	return out


## 构筑站卡号：[SFD-195A] / OGN-045 / SFD-195a/221 都算合法写法。
static func _looks_like_code(s: String) -> bool:
	var x := s.strip_edges()
	if x.length() < 3 or x.find("-") < 0 or x.find(" ") >= 0:
		return false
	for i in range(x.length()):
		var ch := x.unicode_at(i)
		var ok := (ch >= 48 and ch <= 57) \
			or (ch >= 65 and ch <= 90) \
			or (ch >= 97 and ch <= 122) \
			or ch == 45 or ch == 42 or ch == 47
		if not ok:
			return false
	return true


static func _norm_code(s: String) -> String:
	var x := s.strip_edges().to_upper().replace(" ", "")
	x = x.trim_prefix("[").trim_suffix("]")
	var slash := x.find("/")
	if slash >= 0:
		x = x.substr(0, slash)
	return x


## 未截断的卡号键（保留 /221、/221-P 后缀）。同一组卡号的异画可能只差
## 尾部 P（showcase 异画），_norm_code 截断后无法区分，精确解析先用它。
static func _raw_code_key(s: String) -> String:
	return s.strip_edges().to_upper().replace(" ", "") \
		.trim_prefix("[").trim_suffix("]")


## 完整卡表里的全部传奇（含被 legends() 按中文名去重掉的异画 / 重印）。
static func _legend_raw_cards(bundle: Dictionary) -> Array:
	var out: Array = []
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		if _has_type(c as Dictionary, "Legend"):
			out.append(c)
	return out


## 卡号 → 传奇 id。先精确匹配；带异画后缀（SFD-195A）时退回基础卡号并优先 showcase。
static func resolve_legend_code(bundle: Dictionary, code: String) -> String:
	var norm := _norm_code(code)
	if norm == "":
		return ""
	var raw := _raw_code_key(code)
	var base := norm.rstrip("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
	var base_hits: Array = []
	# 第一遍只认「完整卡号完全一致」：SFD-195A/221-P 与 SFD-195a/221 截断后
	# 同为 SFD-195A，若边扫边按截断号返回，会先命中前一张、拿不到 P 异画。
	for c in _legend_raw_cards(bundle):
		var cd: Dictionary = c
		var raw_pc := String(cd.get("code", cd.get("public_code", "")))
		var pub_pc := String(cd.get("public_code", raw_pc))
		if _raw_code_key(raw_pc) == raw or _raw_code_key(pub_pc) == raw:
			return String(cd.get("id", ""))
	for c in _legend_raw_cards(bundle):
		var cd: Dictionary = c
		var pc := _norm_code(String(cd.get("code", cd.get("public_code", ""))))
		if pc == norm:
			return String(cd.get("id", ""))
		if pc == base:
			base_hits.append(cd)
	if base_hits.is_empty():
		return ""
	if base != norm:
		var nm := String((base_hits[0] as Dictionary).get("name", ""))
		for c in _legend_raw_cards(bundle):
			var cd: Dictionary = c
			if String(cd.get("name", "")) == nm \
					and String(cd.get("rarity", "")) == "showcase":
				return String(cd.get("id", ""))
	return String((base_hits[0] as Dictionary).get("id", ""))


## 卡号 → 可构筑卡 id（主牌 / 英雄）。带异画后缀时优先同名 showcase。
static func resolve_card_code(bundle: Dictionary, code: String,
		legal: Dictionary = {}) -> String:
	var norm := _norm_code(code)
	if norm == "":
		return ""
	var raw := _raw_code_key(code)
	var base := norm.rstrip("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
	var base_hits: Array = []
	# 第一遍：完整卡号完全一致。同号异画截断后相同（SFD-118A/221 与 /221-P），
	# 必须整表走完再退回截断匹配，否则永远返回先扫到的那张。
	for c in universe_cards(bundle):
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		if cid == "" or not bool(cd.get("play", true)) or not _playable_type(cd):
			continue
		if not legal.is_empty() and not legal.has(cid):
			continue
		var raw_pc := String(cd.get("code", cd.get("public_code", "")))
		var pub_pc := String(cd.get("public_code", raw_pc))
		if _raw_code_key(raw_pc) == raw or _raw_code_key(pub_pc) == raw:
			return cid
	# 完整卡表里的 P 异画可能没进可玩卡池，仍允许按完整卡号解析回来。
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		var fd: Dictionary = c
		var fid := String(fd.get("id", ""))
		if fid == "" or not _playable_type(fd):
			continue
		if not legal.is_empty() and not legal.has(fid):
			continue
		var fraw := String(fd.get("code", fd.get("public_code", "")))
		var fpub := String(fd.get("public_code", fraw))
		if _raw_code_key(fraw) == raw or _raw_code_key(fpub) == raw:
			return fid
	# 第二遍：截断卡号（SFD-118A）匹配。
	for c in universe_cards(bundle):
		var cd: Dictionary = c
		var cid := String(cd.get("id", ""))
		if cid == "" or not bool(cd.get("play", true)) or not _playable_type(cd):
			continue
		if not legal.is_empty() and not legal.has(cid):
			continue
		var pc := _norm_code(String(cd.get("code", cd.get("public_code", ""))))
		if pc == norm:
			return cid
		if pc == base:
			base_hits.append(cd)
	if base_hits.is_empty():
		return ""
	if base != norm:
		for cd in base_hits:
			if String(cd.get("rarity", "")) == "showcase":
				return String(cd.get("id", ""))
	return String((base_hits[0] as Dictionary).get("id", ""))


## 传奇名解析：先按卡号精确匹配；"Vex, Gloomist" 这类构筑站写法再试逗号后的 "Gloomist"。
static func resolve_legend_name(bundle: Dictionary, name: String, code: String = "") -> String:
	if code != "":
		var by_code := resolve_legend_code(bundle, code)
		if by_code != "":
			return by_code
	var avail := {}
	for lg in legends(bundle):
		avail[String((lg as Dictionary).get("id", ""))] = true
	var tries: Array = [name]
	var nm := name.strip_edges()
	if nm.find(",") >= 0:
		var sub := nm.get_slice(",", 1).strip_edges()
		tries.append(sub)
		# 构筑站 "Yasuo, The Unforgiven" 与图鉴 "Unforgiven" 的 the 差异。
		if sub.to_lower().begins_with("the "):
			tries.append(sub.substr(4).strip_edges())
		else:
			tries.append("The " + sub)
		tries.append(nm.get_slice(",", 0).strip_edges())
	for t in tries:
		for id in name_candidates(String(t)):
			if avail.has(id):
				return id
	return _legend_alias_hit(bundle, avail, name)


## 传奇名的宽松匹配（精确匹配失败后的兜底）：
##   · 官方英文名常省略版本后缀："Master Yi, Wuju Bladesman"
##     对应图鉴的 "Wuju Bladesman - Starter"（副标题「入门」）；
##   · 中文界面常把「名 + 副标题」连写："无极剑圣入门"。
## 只对当前卡池里可构筑的传奇做比对，不会跨传奇乱配。
static func _legend_alias_hit(bundle: Dictionary, avail: Dictionary, name: String) -> String:
	var q := _norm_name(name)
	if q == "":
		return ""
	var suffixes := [" - starter", " (starter)", " starter"]
	var bare := q
	for suf in suffixes:
		if bare.ends_with(suf):
			bare = bare.substr(0, bare.length() - suf.length()).strip_edges()
			break
	var head := ""
	var tail := ""
	if q.find(",") >= 0:
		head = q.get_slice(",", 0).strip_edges()
		tail = q.get_slice(",", 1).strip_edges()
		for suf2 in suffixes:
			if tail.ends_with(suf2):
				tail = tail.substr(0, tail.length() - suf2.length()).strip_edges()
				break
	for lg in legends(bundle):
		var lg_id := String((lg as Dictionary).get("id", ""))
		if not avail.has(lg_id):
			continue
		var nm := _norm_name(String((lg as Dictionary).get("name", "")))
		var sub := _norm_name(String((lg as Dictionary).get("subtitle", "")))
		var nf := _norm_name(String((lg as Dictionary).get("name_full", "")))
		var raw := card_by_id(bundle, lg_id)
		var en := _norm_name(String(raw.get("name_en", "")))
		var en_bare := en
		for suf3 in suffixes:
			if en_bare.ends_with(suf3):
				en_bare = en_bare.substr(0, en_bare.length() - suf3.length()).strip_edges()
				break
		var aliases: Array = [nm, nf]
		if sub != "":
			aliases.append((nm + sub).strip_edges())
			aliases.append((nm + " " + sub).strip_edges())
		if en != "":
			aliases.append(en)
			aliases.append(en_bare)
		# 官方英文名 "Champion, Title"：前缀对上传奇标签、标题对上卡面英文名。
		if head != "" and tail != "":
			for tg in (lg.get("tags", []) as Array):
				var tn := _norm_name(String(tg))
				if tn != "" and tn == head and (tail == en_bare or tail == en):
					return lg_id
		for al in aliases:
			if String(al) == q or String(al) == bare:
				return lg_id
	return ""


static func _champion_fits(cd: Dictionary, ident: Array, lg_tags: Array) -> bool:
	if cd.is_empty():
		return false
	if not (cd.get("super_types", []) as Array).has("Champion"):
		return false
	if not _fits(cd, ident):
		return false
	return _tags_overlap(cd.get("tags", []) as Array, lg_tags)


## Champion 区名称 / 卡号 → 具体英雄卡 id（必须在传奇身份内、且与传奇同标签）。
## 同一英雄的异画按卡表顺序取第一张；找不到返回空串（回落自动英雄）。
static func resolve_champion(bundle: Dictionary, legend_id: String, name: String,
		code: String = "") -> String:
	var lg := legend_by_id(bundle, legend_id)
	if lg.is_empty():
		return ""
	var ident := identity_for(bundle, legend_id)
	var lg_tags: Array = lg.get("tags", [])
	if code != "":
		var by_code := resolve_card_code(bundle, code)
		if by_code != "":
			var hcd := card_by_id(bundle, by_code)
			if _champion_fits(hcd, ident, lg_tags):
				return by_code
	for cid in name_candidates(name):
		var cd := card_by_id(bundle, String(cid))
		if _champion_fits(cd, ident, lg_tags):
			return String(cid)
	return ""


static func _hero_matches(bundle: Dictionary, hero: Dictionary, name: String) -> bool:
	var hid := String(hero.get("id", ""))
	var hname := String(hero.get("name", ""))
	for id in name_candidates(name):
		if id == hid:
			return true
		# 同名英雄可能有多个异画 / 重印（id 不同、卡名相同），按中文卡名一并认。
		var cd := card_by_id(bundle, id)
		if not cd.is_empty() and String(cd.get("name", "")) == hname:
			return true
	return _norm_name(name) == _norm_name(hname)


static func _rune_domain(bundle: Dictionary, name: String) -> String:
	var n := _norm_name(name).replace(" rune", "").strip_edges()
	var table := {
		"calm": "calm", "chaos": "chaos", "fury": "fury",
		"body": "body", "mind": "mind", "order": "order",
		"翠意": "calm", "混沌": "chaos", "炽烈": "fury",
		"摧破": "body", "灵光": "mind", "序理": "order",
	}
	if table.has(n):
		return String(table[n])
	for id in name_candidates(name):
		var cd := card_by_id(bundle, id)
		if cd.is_empty() or not _has_type(cd, "Rune"):
			continue
		var ds: Array = cd.get("domains", [])
		if not ds.is_empty():
			return String(ds[0])
	return ""


## 主牌里是否含同名英雄（导入的官方卡表会把它也算进 39 张）。
static func deck_has_hero(bundle: Dictionary, deck: Array, legend_id: String) -> bool:
	var hero := hero_for_legend(bundle, legend_by_id(bundle, legend_id))
	var hname := String(hero.get("name", ""))
	if hname == "":
		return false
	for cid in deck:
		if String(card_by_id(bundle, String(cid)).get("name", "")) == hname:
			return true
	return false


## 解析官方构筑站导出的文本，返回 {ok, errors, warnings, record, stats}。
static func import_deck(bundle: Dictionary, text: String, format: String = "") -> Dictionary:
	var errors: Array = []
	var warnings: Array = []
	var sections := {}
	var cur := ""
	for raw_line in text.split("\n"):
		var line := raw_line.strip_edges()
		if line == "" or line.begins_with("#") or line.begins_with("//"):
			continue
		var low := line.to_lower().strip_edges()
		# 兼容 "MainDeck:" / "Main Deck (39)" / "Sideboard (15)" 等构筑站写法。
		var head_clean := low.get_slice(":", 0).strip_edges()
		var paren := head_clean.find("(")
		if paren > 0:
			head_clean = head_clean.substr(0, paren).strip_edges()
		var head_key := head_clean.replace(" ", "").replace("_", "")
		var header_map := {
			"legend": "legend", "champion": "champion",
			"maindeck": "maindeck", "main": "maindeck",
			"battlefields": "battlefields", "runepool": "runepool",
			"runes": "runepool", "sideboard": "sideboard",
		}
		if header_map.has(head_key):
			cur = String(header_map[head_key])
			if not sections.has(cur):
				sections[cur] = []
			continue
		var qty := 0
		var nm := ""
		var sp := line.find(" ")
		if sp > 0:
			var head := line.substr(0, sp)
			if head.is_valid_int():
				qty = int(head)
				nm = line.substr(sp + 1).strip_edges()
			elif head.to_lower().ends_with("x") \
					and head.substr(0, head.length() - 1).is_valid_int():
				qty = int(head.substr(0, head.length() - 1))
				nm = line.substr(sp + 1).strip_edges()
		if qty <= 0 or nm == "":
			warnings.append("无法识别的行：%s" % line)
			continue
		if cur == "":
			warnings.append("忽略不属于任何分区的行：%s" % line)
			continue
		# 构筑站格式：卡名后面跟 [OGN-045] / [SFD-195A] 这类卡号。
		var code := ""
		var lb := nm.rfind("[")
		if lb > 0 and nm.ends_with("]"):
			var maybe := nm.substr(lb + 1, nm.length() - lb - 2).strip_edges()
			if _looks_like_code(maybe):
				code = maybe
				nm = nm.substr(0, lb).strip_edges()
		(sections[cur] as Array).append({"qty": qty, "name": nm, "code": code})

	var legend_entries: Array = sections.get("legend", [])
	if legend_entries.is_empty():
		errors.append("缺少 Legend 区（第一行应为「Legend:」）")
	var lid := ""
	if not legend_entries.is_empty():
		var le: Dictionary = legend_entries[0]
		lid = resolve_legend_name(bundle, String(le.get("name", "")), String(le.get("code", "")))
		if lid == "":
			errors.append("找不到传奇：「%s」" % String(le.get("name", "")))
	var legend := legend_by_id(bundle, lid)
	var legend_name := String(legend.get("name", lid))
	var hero := hero_for_legend(bundle, legend)
	var default_hero := hero
	var champ_id := ""
	var champ_entries: Array = sections.get("champion", [])
	if not champ_entries.is_empty():
		var ce: Dictionary = champ_entries[0]
		var cname := String(ce.get("name", ""))
		champ_id = resolve_champion(bundle, lid, cname, String(ce.get("code", "")))
		if champ_id == "":
			warnings.append("Champion「%s」无法匹配到该传奇的可用英雄；使用默认英雄「%s」。" % [
				cname, String(hero.get("name", ""))])
		elif not hero_is_legal(bundle, champ_id, lid):
			# 英雄区只收「与传奇对应的同名英雄」；带副标题的异名版本 / 别角色英雄回落默认。
			warnings.append("Champion「%s」不是该传奇的同名英雄「%s」；已回落到默认同名英雄。" % [
				cname, String(default_hero.get("name", ""))])
			champ_id = ""
			hero = default_hero
		else:
			var hcd := card_by_id(bundle, champ_id)
			if not hcd.is_empty():
				hero = hcd

	var main_entries: Array = sections.get("maindeck", [])
	if main_entries.is_empty():
		errors.append("缺少 MainDeck 区")
	# Champion 区已明确指定英雄时，主牌里的英雄副本直接放行（官方卡表口径）。
	var allow_hero := champ_id != ""
	if not allow_hero:
		for e in main_entries:
			if _hero_matches(bundle, hero, String((e as Dictionary).get("name", ""))):
				allow_hero = true
				break

	var legal := {}
	# 导入时先让禁卡能解析出来，再由 validate_for 给出「正常模式禁卡」错误，
	# 避免把禁卡误判成「未找到可入构筑的卡」。
	for c in _legal_cards_for(bundle, lid, allow_hero, format, true):
		legal[String((c as Dictionary).get("id", ""))] = c
	var deck: Array = []
	for e in main_entries:
		var ename := String((e as Dictionary).get("name", ""))
		var ecode := String((e as Dictionary).get("code", ""))
		var eq := int((e as Dictionary).get("qty", 0))
		var cid := ""
		if ecode != "":
			cid = resolve_card_code(bundle, ecode, legal)
		if cid == "":
			for cand in name_candidates(ename):
				if legal.has(cand):
					cid = cand
					break
		if cid == "" and allow_hero and _hero_matches(bundle, hero, ename):
			cid = String(hero.get("id", ""))
		if cid == "":
			# 传奇没解析出来时不再逐张比较领域：legend_by_id("") 返回的是默认传奇
			# （暴走萝莉），继续报「颜色不在身份内」只会把真正的问题（传奇名）淹没。
			if lid == "":
				continue
			# 名字/卡号能对上、但颜色不在传奇身份内 → 给出可执行的错误，
			# 不要笼统写成“未找到”，否则会被误判成英文名没对齐。
			var known := ""
			if ecode != "":
				known = resolve_card_code(bundle, ecode)
			if known == "":
				for cand in name_candidates(ename):
					var kcd := card_by_id(bundle, cand)
					if not kcd.is_empty() and bool(kcd.get("play", true)) \
							and _playable_type(kcd):
						known = cand
						break
			if known != "":
				var kcd2 := card_by_id(bundle, known)
				var dl_map := {"fury": "炽烈", "calm": "翠意", "mind": "灵光",
					"body": "摧破", "chaos": "混沌", "order": "序理"}
				var dom_txt: Array = []
				for dd in (kcd2.get("domains", []) as Array):
					dom_txt.append(String(dl_map.get(String(dd), String(dd))))
				var lg_info := legend_by_id(bundle, lid)
				var lg_doms: Array = []
				for dd in (lg_info.get("domains", []) as Array):
					lg_doms.append(String(dl_map.get(String(dd), String(dd))))
				errors.append("「%s」领域为 %s，不在传奇「%s」的身份（%s）内，不能放入主牌" % [
					ename,
					"、".join(dom_txt) if not dom_txt.is_empty() else "无",
					String(lg_info.get("name", lid)),
					" + ".join(lg_doms) if not lg_doms.is_empty() else "—"])
			else:
				errors.append("未找到可入构筑的卡：「%s」" % ename)
			continue
		for i in range(eq):
			deck.append(cid)

	var split := {}
	var rune_entries: Array = sections.get("runepool", [])
	var rune_total := 0
	for e in rune_entries:
		var rname := String((e as Dictionary).get("name", ""))
		var rq := int((e as Dictionary).get("qty", 0))
		var d := _rune_domain(bundle, rname)
		if d == "":
			errors.append("未识别符文：「%s」" % rname)
			continue
		split[d] = int(split.get(d, 0)) + rq
		rune_total += rq
	var runes: Array = []
	if rune_entries.is_empty():
		runes = auto_runes(bundle, deck, lid)
		warnings.append("未提供 Rune Pool，已按牌表符能需求自动分配 12 张符文。")
	else:
		if rune_total != RUNE_TOTAL:
			errors.append("Rune Pool 共 %d 张（应为 %d 张）" % [rune_total, RUNE_TOTAL])
		runes = build_runes(bundle, split, lid)

	var bfs: Array = []
	for e in (sections.get("battlefields", []) as Array):
		var en := String((e as Dictionary).get("name", ""))
		var ec := String((e as Dictionary).get("code", ""))
		var bid := resolve_battlefield(bundle, en, ec)
		if bid == "":
			warnings.append("未识别战场：「%s」" % en)
			continue
		if not bfs.has(bid):
			bfs.append(bid)
	if bfs.is_empty():
		bfs = default_battlefields(bundle, 3, format)
		warnings.append("未提供 Battlefields 区，已使用卡池默认 3 张战场。")
	elif bfs.size() != 3:
		errors.append("Battlefields 共 %d 张（应为 3 张）" % bfs.size())
	var imported_sideboard: Array = []
	if not (sections.get("sideboard", []) as Array).is_empty():
		# 备牌（上限 10 张）：从文本解析为卡 id，存入记录 sideboard 字段。
		var sb_entries: Array = sections.get("sideboard", []) as Array
		for e2 in sb_entries:
			var scode := String((e2 as Dictionary).get("code", ""))
			var sname := String((e2 as Dictionary).get("name", ""))
			var sqty := int((e2 as Dictionary).get("qty", 1))
			var sid := ""
			if scode != "":
				sid = resolve_card_code(bundle, scode)
			if sid == "":
				for cand in name_candidates(sname):
					if card_by_id(bundle, cand).is_empty():
						continue
					sid = cand
					break
			if sid == "":
				warnings.append("备牌未识别：「%s」，已跳过" % sname)
				continue
			for i2 in range(maxi(1, sqty)):
				if imported_sideboard.size() >= 10:
					warnings.append("备牌超过 10 张，超出部分已忽略。")
					break
				imported_sideboard.append(sid)

	for e in validate_for(bundle, deck, runes, lid, allow_hero, format, champ_id):
		errors.append(String(e))

	var stats := {
		"legend": legend_name,
		"hero": String(hero.get("name", "")),
		"main": deck.size(),
		"runes": runes.size(),
		"battlefields": bfs.size(),
		"allow_hero": allow_hero,
	}
	if not errors.is_empty():
		return {"ok": false, "errors": errors, "warnings": warnings,
			"record": {}, "stats": stats}
	var record := {
		"name": "导入 · " + legend_name,
		"legend": lid,
		"hero": champ_id,
		"deck": deck,
		"runes": runes,
		"battlefields": bfs,
		"allow_hero": allow_hero,
		"sideboard": imported_sideboard,
	}
	return {"ok": true, "errors": [], "warnings": warnings,
		"record": record, "stats": stats}


# ---------- 符文 ----------

static func _rune_view(cd: Dictionary, d: String, label: String, thumb: String) -> Dictionary:
	return {
		"id": String(cd.get("id", "")),
		"name": String(cd.get("name", label + "符文")),
		"domain": d,
		"label": label,
		"thumb": thumb,
	}


static func _rune_source(bundle: Dictionary, d: String, legend_id: String = "") -> Dictionary:
	var game: Dictionary = bundle.get("game", {})
	# 1) 卡池自带符文优先（保持默认身份下的外观与旧存档一致）
	for r in (game.get("rune_deck", []) as Array):
		if String((r as Dictionary).get("domain", "")) == d:
			return (r as Dictionary).duplicate(true)
	var palette: Dictionary = (game.get("meta", {}) as Dictionary).get("domain_palette", {})
	var label := d
	if palette.has(d):
		label = String((palette[d] as Dictionary).get("name", d))
	# 2) 从全量卡表里找该颜色的符文，优先有缩略图的
	var set_id := String((game.get("meta", {}) as Dictionary).get("set", ""))
	var same_set := {}
	var any_thumb := {}
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		var cd: Dictionary = c
		if not _has_type(cd, "Rune"):
			continue
		if not (cd.get("domains", []) as Array).has(d):
			continue
		var thumb := _thumb_path(String(cd.get("id", "")))
		if thumb == "":
			continue
		if set_id != "" and String(cd.get("set_id", "")) == set_id:
			same_set = cd
			break
		if any_thumb.is_empty():
			any_thumb = cd
	if not same_set.is_empty():
		return _rune_view(same_set, d, label, _thumb_path(String(same_set.get("id", ""))))
	if not any_thumb.is_empty():
		return _rune_view(any_thumb, d, label, _thumb_path(String(any_thumb.get("id", ""))))
	# 3) 都没有就合成一张图鉴外的符文，保证规则可跑
	return {"id": "", "name": label + "符文", "domain": d, "label": label, "thumb": ""}


## 指定印刷的符文来源：rid 为空 / 非法时回落到该领域的默认符文。
static func rune_source_for(bundle: Dictionary, d: String, legend_id: String = "",
		rid: String = "") -> Dictionary:
	if rid != "":
		var cd := full_card_by_id(bundle, rid)
		if not cd.is_empty() and _has_type(cd, "Rune") \
				and (cd.get("domains", []) as Array).has(d):
			var palette: Dictionary = ((bundle.get("game", {}) as Dictionary).get("meta", {}) as Dictionary).get("domain_palette", {})
			var label := d
			if palette.has(d):
				label = String((palette[d] as Dictionary).get("name", d))
			return _rune_view(cd, d, label, _thumb_path(rid))
	return _rune_source(bundle, d, legend_id)


## 某领域所有可切换的符文印刷（含跨系列重印）。顺序稳定：
## 默认来源优先 → 当前系列 → 其余按 id 排序，供编辑器「⟳」循环。
static func rune_prints(bundle: Dictionary, d: String, legend_id: String = "") -> Array:
	var default_src := _rune_source(bundle, d, legend_id)
	var default_id := String(default_src.get("id", ""))
	var game: Dictionary = bundle.get("game", {})
	var set_id := String((game.get("meta", {}) as Dictionary).get("set", ""))
	var palette: Dictionary = (game.get("meta", {}) as Dictionary).get("domain_palette", {})
	var label := d
	if palette.has(d):
		label = String((palette[d] as Dictionary).get("name", d))
	var out: Array = []
	var seen := {}
	for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
		var cd: Dictionary = c
		if not _has_type(cd, "Rune"):
			continue
		if not (cd.get("domains", []) as Array).has(d):
			continue
		var cid := String(cd.get("id", ""))
		if cid == "" or seen.has(cid):
			continue
		seen[cid] = true
		var v := _rune_view(cd, d, label, _thumb_path(cid))
		v["code"] = _field_str(cd, "public_code")
		if cid == default_id:
			v["rank"] = 0
		elif set_id != "" and String(cd.get("set_id", "")) == set_id:
			v["rank"] = 1
		else:
			v["rank"] = 2
		out.append(v)
	if default_id != "" and not seen.has(default_id):
		var dv: Dictionary = default_src.duplicate(true)
		dv["code"] = ""
		dv["rank"] = 0
		out.append(dv)
	out.sort_custom(func(a, b):
		var ra := int((a as Dictionary).get("rank", 9))
		var rb := int((b as Dictionary).get("rank", 9))
		if ra != rb:
			return ra < rb
		return String((a as Dictionary).get("id", "")) < String((b as Dictionary).get("id", "")))
	for v in out:
		(v as Dictionary).erase("rank")
	return out


## 某领域符文的卡图（编辑器符文行用），与 build_runes() 共用同一来源。
## 注意：卡池自带的 game.rune_deck 只装了「默认传奇身份」两色的符文，
## 换成翠意/灵光/序理等身份时，只查 rune_deck 会取不到图，必须走 _rune_source
## 的全量卡表兜底，否则编辑器里会出现一个只有边框的空卡套。
static func rune_thumb_for(bundle: Dictionary, d: String, legend_id: String = "",
		rid: String = "") -> Texture2D:
	var src := rune_source_for(bundle, d, legend_id, rid)
	var path := String(src.get("thumb", ""))
	if path != "" and ResourceLoader.exists(path):
		var tex: Variant = load(path)
		if tex is Texture2D:
			return tex as Texture2D
	# 没有缩略图（开源版不带官方卡图 / 新系列尚未生成缩略图）时回退占位卡面。
	var rid2 := String(src.get("id", ""))
	if rid2 != "":
		return CardDB.thumb(rid2)
	return null


## 把「各领域张数」变成 12 张符文字典数组（每张从卡池模板复制）。
## picks 可按领域指定印刷 id（编辑器「⟳」选的异画）；缺省用默认印刷。
static func build_runes(bundle: Dictionary, split: Dictionary, legend_id: String = "",
		picks: Dictionary = {}) -> Array:
	var out: Array = []
	for d in identity_for(bundle, legend_id):
		var dd := String(d)
		var n := int(split.get(dd, 0))
		if n <= 0:
			continue
		var src := rune_source_for(bundle, dd, legend_id, String(picks.get(dd, "")))
		for i in range(n):
			out.append(src.duplicate(true))
	return out


static func rune_split(runes: Array) -> Dictionary:
	var split := {}
	for r in runes:
		var dd := String((r as Dictionary).get("domain", ""))
		split[dd] = int(split.get(dd, 0)) + 1
	return split


## 按卡组符能需求自动分配 12 张符文（与数据构建脚本同一套比例算法）。
static func auto_runes(bundle: Dictionary, deck: Array, legend_id: String = "") -> Array:
	var ids := identity_for(bundle, legend_id)
	if ids.is_empty():
		return []
	var legal := {}
	for c in all_legal_cards_for(bundle, legend_id):
		legal[String((c as Dictionary).get("id", ""))] = c
	var need := {}
	for d in ids:
		need[String(d)] = 0.0
	for cid in deck:
		var cd: Dictionary = legal.get(String(cid), {})
		# 多色卡的符能费用两种颜色任选（135.2.e.6.c）→ 需求按领域等分。
		var add_need := power_need_of(cd)
		for d in add_need.keys():
			if need.has(String(d)):
				need[String(d)] = float(need[String(d)]) + float(add_need[d])
	var total_need := 0.0
	for d in ids:
		total_need += float(need[String(d)])
	var split := {}
	if total_need <= 0:
		for d in ids:
			split[String(d)] = RUNE_TOTAL / ids.size()
	else:
		for d in ids:
			var dd := String(d)
			split[dd] = maxi(1, int(round(float(RUNE_TOTAL) * float(need[dd]) / float(total_need))))
	var sum := 0
	for d in split.keys():
		sum += int(split[d])
	while sum > RUNE_TOTAL:
		var big := String(ids[0])
		for d in ids:
			if int(split[String(d)]) > int(split[big]):
				big = String(d)
		if int(split[big]) <= 1:
			break
		split[big] = int(split[big]) - 1
		sum -= 1
	while sum < RUNE_TOTAL:
		var small := String(ids[0])
		for d in ids:
			if float(need[String(d)]) < float(need[small]):
				small = String(d)
		split[small] = int(split[small]) + 1
		sum += 1
	return build_runes(bundle, split, legend_id)


## 单张卡的符能需求（领域 → 点数）：多色卡的 [c] 两种颜色任选 → 等分。
static func power_need_of(card: Dictionary) -> Dictionary:
	var out := {}
	var pw := maxi(0, _int_field(card, "power"))
	if pw <= 0:
		return out
	var doms: Array = []
	for d in (card.get("domains", []) as Array):
		var dd := String(d)
		if dd != "" and dd != "colorless" and not doms.has(dd):
			doms.append(dd)
	if doms.is_empty():
		return out
	for d in doms:
		out[String(d)] = float(pw) / float(doms.size())
	return out


## 按身份颜色自动生成一套 39 张主牌（同名最多 3 张，按费用轮转铺开）。
static func auto_deck(bundle: Dictionary, legend_id: String = "",
		format: String = "") -> Array:
	var size := deck_size(bundle)
	var pool := card_pool(bundle, legend_id, false, format)
	var deck: Array = []
	var guard := 0
	while deck.size() < size and guard < 400:
		guard += 1
		var added := false
		for cd in pool:
			if deck.size() >= size:
				break
			if bool((cd as Dictionary).get("banned", false)):
				continue
			var nm := String((cd as Dictionary).get("name", ""))
			var n := 0
			for cid in deck:
				if card_name(bundle, String(cid)) == nm:
					n += 1
			if n < MAX_COPIES:
				deck.append(String((cd as Dictionary).get("id", "")))
				added = true
		if not added:
			break
	return deck


## 卡组是否含正常模式禁卡（不修改卡组，只用于分类 / 校验）。
static func deck_has_banned(bundle: Dictionary, deck: Array,
		format: String = "normal") -> bool:
	if format != "normal":
		return false
	for cid in deck:
		if is_banned_id(bundle, String(cid), format):
			return true
	return false


## 一条卡组记录是否含正常模式禁卡：主牌 + 携带的 3 张战场都要算。
static func record_has_banned(bundle: Dictionary, rec: Dictionary,
		format: String = "normal") -> bool:
	if format != "normal":
		return false
	if deck_has_banned(bundle, rec.get("deck", []), format):
		return true
	for bid in (rec.get("battlefields", []) as Array):
		if is_banned_battlefield(bundle, String(bid), format):
			return true
	return false


## 当前模式下可出现在「选择卡组 / 对手卡组」列表里的记录。
## 正常模式隐藏含禁卡卡组（它们只在狂野模式出现）；狂野模式返回全部。
static func visible_decks(bundle: Dictionary, records: Array,
		format: String = "normal") -> Array:
	if format != "normal":
		return records.duplicate()
	var out: Array = []
	for r in records:
		if not record_has_banned(bundle, r as Dictionary, format):
			out.append(r)
	return out


## 预设卡组 / 非自建路径的运行时 bundle：正常模式下把禁卡标记为非法，
## 但不替换玩家卡组；调用方应在检测到禁卡时自动切到狂野模式。
static func format_bundle(bundle: Dictionary, format: String = "") -> Dictionary:
	var game: Dictionary = (bundle.get("game", {}) as Dictionary).duplicate(true)
	var ident := identity_for(bundle, default_legend_id(bundle))
	for c in (game.get("cards", []) as Array):
		var cd: Dictionary = c
		cd["legal"] = bool(cd.get("play", true)) and _fits(cd, ident) \
			and not is_banned(cd, format)
	return {
		"game": game,
		"full": bundle.get("full", {}),
		"names": bundle.get("names", {}),
		"pool": String(bundle.get("pool", "")),
	}


## 把卡池包替换成「指定传奇」的运行时版本：
## legend / hero / meta.domain_identity 换掉，AI 预构筑与符文按该身份重新生成。
## hero_id 非空时优先使用导入卡组 Champion 区指定的英雄（同一传奇的异画）。
static func legend_bundle(bundle: Dictionary, legend_id: String, hero_id: String = "",
		format: String = "") -> Dictionary:
	var def_id := default_legend_id(bundle)
	var lid := legend_id if legend_id != "" else def_id
	var lg := legend_by_id(bundle, lid)
	if lg.is_empty():
		lid = def_id
		lg = default_legend(bundle)
	var is_default := lid == def_id
	var game: Dictionary = (bundle.get("game", {}) as Dictionary).duplicate(true)
	var ident: Array = identity_for(bundle, lid)
	# 全系列卡都进运行时牌库，玩家可以跨系列混搭（颜色仍受传奇身份约束）。
	var cards: Array = []
	for c in universe_cards(bundle):
		var cd: Dictionary = (c as Dictionary).duplicate(true)
		cd["legal"] = bool(cd.get("play", true)) and _fits(cd, ident) \
			and not is_banned(cd, format)
		cards.append(cd)
	game["cards"] = cards
	if not is_default:
		game["legend"] = lg.duplicate(true)
		game["hero"] = hero_for_legend(bundle, lg)
		var meta: Dictionary = (game.get("meta", {}) as Dictionary).duplicate(true)
		meta["domain_identity"] = ident.duplicate()
		game["meta"] = meta
		var ai_deck := auto_deck(bundle, lid, format)
		game["deck"] = ai_deck
		game["rune_deck"] = auto_runes(bundle, ai_deck, lid)
	elif format == "normal":
		# 默认传奇的 AI 预构筑可能含正常模式禁卡：只重生成 AI 模板，不改玩家卡组。
		game["deck"] = auto_deck(bundle, lid, format)
	if hero_id != "":
		var hcd := full_card_by_id(bundle, hero_id)
		if not hcd.is_empty():
			game["hero"] = hcd
	return {
		"game": game,
		"full": bundle.get("full", {}),
		"names": bundle.get("names", {}),
		"pool": String(bundle.get("pool", "")),
		"legend_id": lid,
	}


# ---------- 持久化（加固：schema 归一化 / 原子写 / 崩溃备份） ----------

static func new_deck_name(pool_id: String) -> String:
	var recs := decks_for(pool_id)
	var n := 1
	while true:
		var nm := "新卡组 %d" % n
		var dup := false
		for r in recs:
			if String((r as Dictionary).get("name", "")) == nm:
				dup = true
				break
		if not dup:
			return nm
		n += 1
	return "新卡组"

##
## 存档策略：
##   decks.json        主存档；
##   decks.json.bak    上一次成功保存前的主存档（写前自动转存）；
##   decks.json.tmp    本次写入的临时文件，成功后原子改名为主存档。
##   读取时主存档缺失或损坏自动回退 .bak；每条记录经 _norm_rec 归一化，
##   坏记录（缺名）丢弃、坏字段（类型不符）修复或过滤，保证上层拿到的永远是合法结构。


static func _file() -> String:
	return _file_override if _file_override != "" else FILE


## 单条卡组记录归一化：字段缺失/类型不对时尽量修复，修不好的返回 {}（调用方丢弃）。
static func _norm_rec(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var src: Dictionary = raw
	var name := String(src.get("name", ""))
	if name == "":
		return {}
	var deck: Array = []
	var deck_raw: Variant = src.get("deck", null)
	if typeof(deck_raw) == TYPE_ARRAY:
		for x in (deck_raw as Array):
			if typeof(x) in [TYPE_STRING, TYPE_STRING_NAME]:
				var cid := str(x)
				if cid != "":
					deck.append(cid)
	var runes: Array = []
	var runes_raw: Variant = src.get("runes", null)
	if typeof(runes_raw) == TYPE_ARRAY:
		for x in (runes_raw as Array):
			if typeof(x) == TYPE_DICTIONARY:
				runes.append(x)
	var bfs: Array = []
	var bfs_raw: Variant = src.get("battlefields", null)
	if typeof(bfs_raw) == TYPE_ARRAY:
		for x in (bfs_raw as Array):
			if typeof(x) in [TYPE_STRING, TYPE_STRING_NAME] and String(x) != "":
				bfs.append(String(x))
				if bfs.size() >= 3:
					break
	var sb: Array = []
	var sb_raw: Variant = src.get("sideboard", null)
	if typeof(sb_raw) == TYPE_ARRAY:
		for x in (sb_raw as Array):
			if typeof(x) in [TYPE_STRING, TYPE_STRING_NAME] and String(x) != "":
				sb.append(String(x))
				if sb.size() >= 10:
					break
	# 妮蔻（FAQ 2）：构筑时在起始传奇之外勾选的最多 3 名不同传奇。
	# 旧存档没有该字段 → 空数组，运行时回落到原有三选一。
	var neeko: Array = []
	var nk_raw: Variant = src.get("neeko_legends", null)
	if typeof(nk_raw) == TYPE_ARRAY:
		for x in (nk_raw as Array):
			if typeof(x) in [TYPE_STRING, TYPE_STRING_NAME] and String(x) != "":
				if not neeko.has(String(x)):
					neeko.append(String(x))
				if neeko.size() >= 3:
					break
	return {
		"v": SCHEMA_VERSION,
		"name": name,
		"legend": String(src.get("legend", "")),
		# Champion 区解析出的英雄卡 id；空 = 使用传奇默认英雄。
		"hero": String(src.get("hero", "")),
		"deck": deck,
		"runes": runes,
		"battlefields": bfs,
		# 导入的官方卡表可能把 Chosen Champion 同时算在主牌 39 张里。
		"allow_hero": bool(src.get("allow_hero", false)),
		"sideboard": sb,
		# 妮蔻候选传奇（最多 3 个 id）；空 = 未配置，运行时回落三选一。
		"neeko_legends": neeko,
		# 手动排序位（0 = 最前）；-1 = 尚未调整过，沿用合并列表的原始顺序。
		"order": int(src.get("order", -1)),
		# 玩家标记：true = 该卡组不参与自对弈/BC 数据导出等训练流程。
		"no_train": bool(src.get("no_train", false)),
	}


## 整个存档结构归一化：pool 值非数组整池丢弃，池内逐条 _norm_rec。
static func _norm_all(parsed: Dictionary) -> Dictionary:
	var out := {}
	for pool in parsed.keys():
		var arr: Variant = parsed[pool]
		if typeof(arr) != TYPE_ARRAY:
			continue
		var recs: Array = []
		for r in (arr as Array):
			var rec := _norm_rec(r)
			if not rec.is_empty():
				recs.append(rec)
		out[String(pool)] = recs
	return out


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("DeckStore: 无法读取 " + path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("DeckStore: 存档损坏（非 JSON 对象）: " + path)
		return {}
	return parsed as Dictionary


## 首次启动：把内置卡组种子复制到 user://decks.json。
## 只在主存档不存在时执行；测试的 _file_override 不参与。
static func _copy_seed_decks_to(pf: String) -> bool:
	if pf == "" or not FileAccess.file_exists(SEED_DECKS):
		return false
	var text := FileAccess.get_file_as_string(SEED_DECKS)
	if text.strip_edges() == "":
		return false
	if typeof(JSON.parse_string(text)) != TYPE_DICTIONARY:
		push_warning("DeckStore: 内置卡组种子不是合法 JSON，跳过")
		return false
	var dst := FileAccess.open(pf, FileAccess.WRITE)
	if dst == null:
		push_warning("DeckStore: 无法写入内置卡组种子 " + pf)
		return false
	dst.store_string(text)
	dst = null
	return true


static func _ensure_seed_decks() -> void:
	if _file_override != "":
		return
	var pf := _file()
	if FileAccess.file_exists(pf):
		return
	if _copy_seed_decks_to(pf):
		push_warning("DeckStore: 首次启动，已导入内置卡组 " + SEED_DECKS)


## 一次性把内置卡组合并进用户存档：同名卡组保留用户版本；
## 升级安装（user:// 里已有旧存档）也能看到新内置的卡组。
## 纯合并：同名卡组保留 data 里的版本，只补 seed 里缺失的名字。
static func _merge_deck_dict(data: Dictionary, seed: Dictionary) -> Dictionary:
	var merged := data.duplicate(true)
	for pool in seed.keys():
		var recs: Array = seed[pool] as Array
		if not merged.has(pool) or not (merged[pool] is Array):
			merged[pool] = []
		var names := {}
		for rec in (merged[pool] as Array):
			names[String((rec as Dictionary).get("name", ""))] = true
		for rec in recs:
			var nm := String((rec as Dictionary).get("name", ""))
			if nm != "" and names.has(nm):
				continue
			(merged[pool] as Array).append((rec as Dictionary).duplicate(true))
			names[nm] = true
	return merged


static func _merge_seed_decks_once(data: Dictionary) -> Dictionary:
	if _file_override != "":
		return data
	if FileAccess.file_exists(SEED_MARKER):
		return data
	if not FileAccess.file_exists(SEED_DECKS):
		return data
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SEED_DECKS))
	if typeof(parsed) != TYPE_DICTIONARY:
		return data
	var seed := parsed as Dictionary
	var before := _deck_count(data)
	var merged := _merge_deck_dict(data, seed)
	var ok := true
	if _deck_count(merged) > before:
		ok = save_all(merged)
	if ok:
		var mf := FileAccess.open(SEED_MARKER, FileAccess.WRITE)
		if mf != null:
			mf.store_string("1")
			mf = null
	return merged


static func _deck_count(data: Dictionary) -> int:
	var n := 0
	for pool in data.keys():
		if data[pool] is Array:
			n += (data[pool] as Array).size()
	return n


static func load_all() -> Dictionary:
	_ensure_seed_decks()
	var pf := _file()
	var data: Dictionary = {}
	if not FileAccess.file_exists(pf):
		# 主存档不存在（首次游玩 / 被误删）：尝试回退上一份备份。
		var bak := _read_json(pf + BAK_SUFFIX)
		if not bak.is_empty():
			push_warning("DeckStore: 主存档缺失，已回退备份 " + pf + BAK_SUFFIX)
			data = _norm_all(bak)
	else:
		var parsed := _read_json(pf)
		if parsed.is_empty():
			# 主存档存在但损坏（半截写入 / 手改坏）：同样尝试备份。
			var bak2 := _read_json(pf + BAK_SUFFIX)
			if not bak2.is_empty():
				push_warning("DeckStore: 主存档损坏，已回退备份 " + pf + BAK_SUFFIX)
				data = _norm_all(bak2)
		else:
			data = _norm_all(parsed)
	return _merge_seed_decks_once(data)


static func save_all(data: Dictionary) -> bool:
	var pf := _file()
	var tmp := pf + TMP_SUFFIX
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("DeckStore: 无法写入 " + tmp)
		return false
	f.store_string(JSON.stringify(_norm_all(data), "  "))
	f = null  # 释放引用即 flush，确保改名前临时文件内容完整
	# 写入成功后：旧主存档转备份（覆盖旧备份），再原子改名。
	if FileAccess.file_exists(pf):
		DirAccess.remove_absolute(pf + BAK_SUFFIX)
		DirAccess.copy_absolute(pf, pf + BAK_SUFFIX)
	var err := DirAccess.rename_absolute(tmp, pf)
	if err != OK:
		push_error("DeckStore: 替换存档失败 err=%d (%s)" % [err, tmp])
		return false
	return true


static func decks_for(pool_id: String) -> Array:
	var all := load_all()
	var v: Variant = all.get(pool_id, [])
	if typeof(v) != TYPE_ARRAY:
		return []
	return (v as Array).duplicate(true)


## 全系列混用后的卡组列表：合并旧系列存档 + ALL；同名以 ALL 为准。
static func decks_for_all() -> Array:
	var all := load_all()
	var by_name := {}
	var order: Array = []
	for pool in all.keys():
		if String(pool) == ALL_POOL:
			continue
		for r in (all[pool] as Array):
			var nm := String((r as Dictionary).get("name", ""))
			if nm == "":
				continue
			if not by_name.has(nm):
				order.append(nm)
			by_name[nm] = r
	for r in ((all.get(ALL_POOL, []) as Array)):
		var nm2 := String((r as Dictionary).get("name", ""))
		if nm2 == "":
			continue
		if not by_name.has(nm2):
			order.append(nm2)
		by_name[nm2] = r
	var out: Array = []
	for nm in order:
		out.append(by_name[nm])
	# 玩家手动排过序（order >= 0）就按 order 排；没排过的记录沿用原合并顺序往后放。
	var pos := {}
	for i in range(out.size()):
		pos[String((out[i] as Dictionary).get("name", ""))] = i
	var has_order := false
	for r in out:
		if int((r as Dictionary).get("order", -1)) >= 0:
			has_order = true
			break
	if has_order:
		out.sort_custom(func(a, b):
			var oa := int(a.get("order", -1))
			var ob := int(b.get("order", -1))
			if oa < 0:
				oa = pos[String(a.get("name", ""))] + 100000
			if ob < 0:
				ob = pos[String(b.get("name", ""))] + 100000
			return oa < ob)
	return out


## 保存玩家手动排序：按 names 的顺序给每条记录写 order 字段（跨池同步，同名一致）。
static func set_deck_order(names: Array) -> void:
	var all := load_all()
	var rank := {}
	for i in range(names.size()):
		rank[String(names[i])] = i
	for pool in all.keys():
		var arr: Array = all[pool]
		for r in arr:
			var nm := String((r as Dictionary).get("name", ""))
			(r as Dictionary)["order"] = int(rank.get(nm, names.size() + 1))
		all[pool] = arr
	save_all(all)


static func upsert(pool_id: String, rec: Dictionary) -> void:
	var norm := _norm_rec(rec)
	if norm.is_empty():
		push_error("DeckStore.upsert: 记录缺少有效名称，已忽略")
		return
	var all := load_all()
	var arr: Array = (all.get(pool_id, []) as Array)
	var nm := String(norm.get("name", ""))
	var replaced := false
	for i in range(arr.size()):
		if String((arr[i] as Dictionary).get("name", "")) == nm:
			arr[i] = norm
			replaced = true
			break
	if not replaced:
		arr.append(norm)
	all[pool_id] = arr
	save_all(all)


static func remove(pool_id: String, name: String) -> void:
	var all := load_all()
	var arr: Array = (all.get(pool_id, []) as Array)
	for i in range(arr.size()):
		if String((arr[i] as Dictionary).get("name", "")) == name:
			arr.remove_at(i)
			break
	all[pool_id] = arr
	save_all(all)


## 全系列混用：删除同名卡组时清掉所有旧系列键，避免旧记录再次出现在合并列表里。
static func remove_all(name: String) -> void:
	var all := load_all()
	for pool in all.keys():
		var arr: Array = []
		for r in (all[pool] as Array):
			if String((r as Dictionary).get("name", "")) != name:
				arr.append(r)
		all[pool] = arr
	save_all(all)