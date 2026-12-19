extends RefCounted
## 卡组签名 → 已训练权重（2026-11-24）。
##
## 签名 = 排序后主牌 id 列表的 SHA-256 前 16 位（主牌哈希，不含传奇 id）。
## 这样同一传奇的异画/异名版本、不同卡表会得到不同签名；训练成果只对
## 训练时实际使用的那份主牌生效。
##
## 注册表 data/policy_bc/deck_models.json（version 2，扁平按签名）：
## {
##   "version": 2,
##   "normal": {
##     "<sig>": {"label":"腕豪","legend":"ogn-310-298",
##               "bc":"res://...model_bc_std.json",
##               "ppo":"res://...model_ppo_std.json"}
##   },
##   "wild": { ... }
## }
##
## 未登记签名 = 该卡组没有 BC/PPO 档，只保留入门。

const REGISTRY := "res://data/policy_bc/deck_models.json"
const DECKSTORE := preload("res://scripts/DeckStore.gd")

static var _cache: Dictionary = {}
static var _loaded: bool = false


static func _load() -> Dictionary:
	if _loaded:
		return _cache
	_loaded = true
	_cache = {}
	if not FileAccess.file_exists(REGISTRY):
		return _cache
	var f := FileAccess.open(REGISTRY, FileAccess.READ)
	if f == null:
		return _cache
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		_cache = parsed as Dictionary
	return _cache


## 主牌哈希：先把每张卡归一化到「印刷组基卡身份」（异画/异名版本不影响），
## 再按排序后的基卡键做 SHA-256 前 16 位。
static func signature(deck: Array, bundle: Dictionary = {}) -> String:
	var ids: Array = []
	for cid in deck:
		var key := String(cid)
		if not bundle.is_empty():
			key = DECKSTORE.print_group_key(bundle, key)
		ids.append(key)
	ids.sort()
	if ids.is_empty():
		return ""
	return ",".join(ids).sha256_text().substr(0, 16)


static func entry(format: String, sig: String) -> Dictionary:
	if sig == "":
		return {}
	var root := _load()
	var fmt := "normal" if format == "normal" else "wild"
	var by_fmt: Variant = root.get(fmt, {})
	if typeof(by_fmt) != TYPE_DICTIONARY:
		return {}
	var e: Variant = (by_fmt as Dictionary).get(sig, {})
	return (e as Dictionary).duplicate(true) if typeof(e) == TYPE_DICTIONARY else {}


static func model_path(kind: String, format: String, sig: String) -> String:
	var e := entry(format, sig)
	# 档位键：专家/联赛 = ppo；标准/纯 BC/守卫 = bc。
	var key := "ppo" if kind in ["ppo", "league"] else "bc"
	return String(e.get(key, ""))


## 该签名在该格式下是否有可加载的该档权重。
static func has_model(kind: String, format: String, sig: String) -> bool:
	var p := model_path(kind, format, sig)
	return p != "" and FileAccess.file_exists(p)


## 某一侧的主牌（自定义优先，否则卡池预构筑）。
static func deck_for_side(sim: Variant, s: int) -> Array:
	if sim == null:
		return []
	var key := "custom_opp_deck" if s == 1 else "custom_player_deck"
	var d: Variant = sim.get(key)
	if d is Array and not (d as Array).is_empty():
		return d as Array
	var dt: Variant = sim.get("deck_template")
	return dt as Array if dt is Array else []


## 运行时按侧计算主牌签名（用 sim 的卡池做异画归一化）。
static func signature_for_side(sim: Variant, s: int) -> String:
	var b: Variant = sim.get("_bundle") if sim != null else null
	var bundle: Dictionary = b as Dictionary if b is Dictionary else {}
	return signature(deck_for_side(sim, s), bundle)