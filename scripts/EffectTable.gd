extends RefCounted
## 效果表查找（从 BattleSim 抽出，2026-12-09）。
##
## 只负责：
##   - 按卡池优先级查表（RAD 新旧表合并、UNL/SFD/RAD/VEN/EXTRA/OGN 回落）；
##   - 同文本重印 / 异画回落（EffectAliases）；
##   - 模板展开（CardTemplates）。
##
## 缓存仍在 BattleSim（_eff_cache / _spell_cache / _allkw_cache），
## 公开入口 `eff_of / spell_of / all_kw_of` 的签名与返回完全不变。
##
## 表常量由 BattleSim 以 `EFFECT_TABLES` / `EFFECT_TABLE_ORDER` 传入，
## 避免本模块反向依赖规则内核。

const CARD_TEMPLATES := preload("res://scripts/CardTemplates.gd")
const EFFECT_ALIASES := preload("res://scripts/EffectAliases.gd").MAP
const VARIANT_BASES := preload("res://scripts/EffectAliases.gd").VARIANT_BASES


## 法术表入口（含别名 / 异画 / 模板）。
static func spell_of(cid: String, tables: Dictionary) -> Dictionary:
	var sp := spell_of_raw(cid, tables)
	if sp.is_empty() and EFFECT_ALIASES.has(cid):
		sp = spell_of_raw(String(EFFECT_ALIASES[cid]), tables)
	if VARIANT_BASES.has(cid):
		var bsp: Dictionary = spell_of(String(VARIANT_BASES[cid]), tables)
		sp = sp.duplicate(true)
		for k in bsp.keys():
			if not sp.has(k):
				sp[k] = bsp[k]
	return CARD_TEMPLATES.expand(sp)


## 原样复刻 BattleSim._spell_of_raw 的优先级。
static func spell_of_raw(cid: String, tables: Dictionary) -> Dictionary:
	var u: Dictionary = (tables["UNL_SPELLS"] as Dictionary).get(cid, {})
	if not u.is_empty():
		return u
	var sf: Dictionary = (tables["SFD_SPELLS"] as Dictionary).get(cid, {})
	if not sf.is_empty():
		return sf
	var re: Dictionary = (tables["RAD_ALL"] as Dictionary).get(cid, {})
	if not re.is_empty() and (re.has("ops") or re.has("template")):
		return re
	var r: Dictionary = (tables["RAD_SPELLS"] as Dictionary).get(cid, {})
	if not r.is_empty():
		return r
	var v: Dictionary = (tables["VEN_SPELLS"] as Dictionary).get(cid, {})
	if not v.is_empty():
		return v
	var ex: Dictionary = (tables["EXTRA_ALL"] as Dictionary).get(cid, {})
	if not ex.is_empty() and (ex.has("ops") or ex.has("template")):
		return ex
	return (tables["SPELLS"] as Dictionary).get(cid, {})


## 全部关键词合并（单位表 + 装备表 + 法术表，按 ordered 顺序覆盖）。
static func all_kw_of(cid: String, ordered: Array) -> Dictionary:
	var merged := {}
	for src_v in ordered:
		var src: Dictionary = src_v
		var d: Dictionary = src.get(cid, {})
		for k in d.keys():
			merged[k] = d[k]
	if merged.is_empty() and EFFECT_ALIASES.has(cid):
		merged = all_kw_of(String(EFFECT_ALIASES[cid]), ordered)
	if VARIANT_BASES.has(cid):
		var bk: Dictionary = all_kw_of(String(VARIANT_BASES[cid]), ordered)
		for k2 in bk.keys():
			if not merged.has(k2):
				merged[k2] = bk[k2]
	return CARD_TEMPLATES.expand(merged)


## 单位/装备效果表入口（含别名 / 异画 / 法术表回落 / 模板 / [百炼] 修正）。
static func eff_of(cid: String, tables: Dictionary) -> Dictionary:
	var e := eff_of_raw(cid, tables)
	if e.is_empty() and EFFECT_ALIASES.has(cid):
		e = eff_of_raw(String(EFFECT_ALIASES[cid]), tables)
	if e.is_empty():
		e = spell_of_raw(cid, tables)
	if VARIANT_BASES.has(cid):
		var be: Dictionary = eff_of(String(VARIANT_BASES[cid]), tables)
		e = e.duplicate(true)
		for k in be.keys():
			if not e.has(k):
				e[k] = be[k]
	e = CARD_TEMPLATES.expand(e)
	# [百炼]：布尔标志与 on_play op 两种写法统一补齐（原 BattleSim.eff_of 同款）。
	if bool(e.get("weaponmaster", false)):
		var wm_ops: Array = e.get("on_play", []) as Array
		var wm_has_op := false
		for wm_op in wm_ops:
			if String((wm_op as Dictionary).get("op", "")) == "weaponmaster":
				wm_has_op = true
				break
		if not wm_has_op:
			e = e.duplicate(true)
			var wm_new: Array = wm_ops.duplicate(true)
			wm_new.append({"op": "weaponmaster"})
			e["on_play"] = wm_new
	return e


## 原样复刻 BattleSim._eff_of_raw 的优先级（RAD 新表与旧表合并）。
static func eff_of_raw(cid: String, tables: Dictionary) -> Dictionary:
	var ra: Dictionary = (tables["RAD_ALL"] as Dictionary).get(cid, {})
	if not ra.is_empty():
		var legacy: Dictionary = (tables["RAD_EFFECTS"] as Dictionary).get(cid, {})
		if legacy.is_empty():
			return ra
		var mix := legacy.duplicate(true)
		for rk in ra.keys():
			mix[rk] = ra[rk]
		return mix
	var ue: Dictionary = (tables["UNL_EFFECTS"] as Dictionary).get(cid, {})
	if not ue.is_empty():
		return ue
	var ug: Dictionary = (tables["UNL_GEAR"] as Dictionary).get(cid, {})
	if not ug.is_empty():
		return ug
	var sf: Dictionary = (tables["SFD_EFFECTS"] as Dictionary).get(cid, {})
	if not sf.is_empty():
		return sf
	var sg: Dictionary = (tables["SFD_GEAR"] as Dictionary).get(cid, {})
	if not sg.is_empty():
		return sg
	var r: Dictionary = (tables["RAD_EFFECTS"] as Dictionary).get(cid, {})
	if not r.is_empty():
		return r
	var rg: Dictionary = (tables["RAD_GEAR"] as Dictionary).get(cid, {})
	if not rg.is_empty():
		return rg
	var v: Dictionary = (tables["VEN_EFFECTS"] as Dictionary).get(cid, {})
	if not v.is_empty():
		return v
	var g: Dictionary = (tables["VEN_GEAR"] as Dictionary).get(cid, {})
	if not g.is_empty():
		return g
	var ex: Dictionary = (tables["EXTRA_ALL"] as Dictionary).get(cid, {})
	if not ex.is_empty():
		return ex
	return (tables["EFFECTS"] as Dictionary).get(cid, {})