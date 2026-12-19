extends RefCounted
## 效果表静态校验（只读）。
##
## 目标：把以前 `reports/_opscan*.js` 的一次性审计固化成回归测试，专门抓
##   1. 数据里声明了但引擎没有处理分支的 op（会静默空放）；
##   2. 同一张卡同时出现在多张效果表（可能互相覆盖）；
##   3. `template` / `flow` 引用了不存在的 id；
##   4. `EffectOps.RAD_ALIASES` 指向了未登记的原语。
##
## 入口：tests/verify_effect_schema.gd
## 说明：这是源码级扫描，不是运行时；它不替代 tests/audit_effects_full.gd
##      （后者查「有卡面文本但完全没有效果入口」）。

const CARD_TEMPLATES := preload("res://scripts/CardTemplates.gd")
const EFFECT_FLOWS := preload("res://scripts/EffectFlows.gd")
const EFFECT_OPS := preload("res://scripts/EffectOps.gd")

const BATTLE_SIM_TABLES := [
	"EFFECTS", "SPELLS",
	"VEN_EFFECTS", "VEN_SPELLS", "VEN_GEAR",
	"RAD_EFFECTS", "RAD_SPELLS", "RAD_GEAR",
	"SFD_EFFECTS", "SFD_SPELLS", "SFD_GEAR",
	"UNL_EFFECTS", "UNL_SPELLS", "UNL_GEAR",
]



static func audit() -> Dictionary:
	var sources := _read_sources()
	var errors: Array = []
	var warnings: Array = []

	# 1) op -> 数据文件；handler -> 是否有处理分支。
	var data_ops := _collect_data_ops(sources)
	var handlers := _collect_handlers(sources)
	var prefixes := _collect_prefixes(sources)
	for op in data_ops.keys():
		if handlers.has(op):
			continue
		var covered := false
		for p in prefixes:
			if String(op).begins_with(String(p)):
				covered = true
				break
		if not covered:
			errors.append("OPS-NO-HANDLER: %s（%s）" % [
				op, ", ".join(data_ops[op] as Array)])

	# 2) 同卡跨卡池（同池内的 *_EFFECTS / *_GEAR / *_SPELLS 是设计内的按类型拆分）
	var dup := _duplicate_card_ids(sources)
	for key in dup.keys():
		var pools: Dictionary = dup[key]
		var desc: Array = []
		for p in pools.keys():
			desc.append("%s:%s" % [p, ", ".join(pools[p] as Array)])
		errors.append("CARD-IN-MULTIPLE-POOLS: %s -> %s" % [key, "; ".join(desc)])

	# 3) template / flow id
	var bad_tpl := _bad_template_ids(sources)
	for t in bad_tpl:
		errors.append("TEMPLATE-NOT-FOUND: %s" % t)
	var bad_flow := _bad_flow_ids(sources)
	for f in bad_flow:
		errors.append("FLOW-NOT-FOUND: %s" % f)

	# 4) EffectOps 的 RAD 别名必须指向已登记原语
	for old_name in (EFFECT_OPS.RAD_ALIASES as Dictionary).keys():
		var target := String(EFFECT_OPS.RAD_ALIASES[old_name])
		if not (EFFECT_OPS.COMMON_OPS as Dictionary).has(target):
			errors.append("RAD-ALIAS-NOT-COMMON: %s -> %s" % [old_name, target])

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"stats": {
			"data_ops": data_ops.size(),
			"handlers": handlers.size(),
			"duplicate_ids": dup.size(),
			"templates": (CARD_TEMPLATES.TEMPLATES as Dictionary).size(),
			"flows": (EFFECT_FLOWS.FLOWS as Dictionary).size(),
		},
	}


static func _read_sources() -> Dictionary:
	var out := {}
	var d := DirAccess.open("res://scripts")
	if d == null:
		return out
	for f in d.get_files():
		if not f.ends_with(".gd"):
			continue
		var fa := FileAccess.open("res://scripts/" + f, FileAccess.READ)
		if fa == null:
			continue
		out[f] = fa.get_as_text()
		fa.close()
	return out


static func _collect_data_ops(sources: Dictionary) -> Dictionary:
	var out := {}
	var re := RegEx.new()
	re.compile("\"op\"\\s*:\\s*\"([a-zA-Z0-9_]+)\"")
	for f in sources.keys():
		for m in re.search_all(_non_comment(String(sources[f]))):
			var op := m.get_string(1)
			if not out.has(op):
				out[op] = []
			if not (out[op] as Array).has(String(f)):
				(out[op] as Array).append(String(f))
	return out


static func _collect_handlers(sources: Dictionary) -> Dictionary:
	var out := {}
	var arm_re := RegEx.new()
	# match 分支：整行只有（可能多个）带引号的标签 + 冒号。
	arm_re.compile("(?m)^[ \\t]*((?:\"[a-zA-Z0-9_]+\"[ \\t]*,[ \\t]*)*\"[a-zA-Z0-9_]+\")[ \\t]*:[ \\t]*$")
	var cmp_re := RegEx.new()
	# 变量名比较：name / op / nm / opn == "x"（之前只扫 name/op，漏了 nm）。
	cmp_re.compile("\\b(?:name|op|nm|opn)\\s*==\\s*\"([a-zA-Z0-9_]+)\"")
	var get_re := RegEx.new()
	get_re.compile("get\\(\\s*\"op\"\\s*\\)[^\\n]*?==\\s*\"([a-zA-Z0-9_]+)\"")
	var q_re := RegEx.new()
	q_re.compile("\"([a-zA-Z0-9_]+)\"")
	for f in sources.keys():
		var text := String(sources[f])
		for m in arm_re.search_all(text):
			for q in q_re.search_all(m.get_string(1)):
				out[q.get_string(1)] = true
		for m in cmp_re.search_all(text):
			out[m.get_string(1)] = true
		for m in get_re.search_all(text):
			out[m.get_string(1)] = true
	return out


static func _collect_prefixes(sources: Dictionary) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("begins_with\\(\\s*\"([a-zA-Z0-9_]+)\"\\s*\\)")
	for f in sources.keys():
		for m in re.search_all(String(sources[f])):
			var p := m.get_string(1)
			if not out.has(p):
				out.append(p)
	return out


static func _dict_body(src: String, const_name: String) -> String:
	var at := src.find("const " + const_name)
	if at < 0:
		return ""
	var open_at := src.find("{", at)
	if open_at < 0:
		return ""
	var depth := 0
	var i := open_at
	while i < src.length():
		var ch := src[i]
		if ch == "{":
			depth += 1
		elif ch == "}":
			depth -= 1
			if depth == 0:
				return src.substr(open_at, i - open_at + 1)
		i += 1
	return ""


static func _keys_of(src: String, const_name: String) -> Array:
	var body := _dict_body(src, const_name)
	var out: Array = []
	if body == "":
		return out
	var re := RegEx.new()
	re.compile("(?m)^\\t\"([^\"]+)\"\\s*:")
	for m in re.search_all(body):
		out.append(m.get_string(1))
	return out


static func _duplicate_card_ids(sources: Dictionary) -> Dictionary:
	# cid -> {卡池: [表名...]}；同池内的按类型拆表不算重复。
	var owners := {}
	var data_src := String(sources.get("EffectData.gd", ""))
	for t in BATTLE_SIM_TABLES:
		var pool := _pool_of(String(t))
		for cid in _keys_of(data_src, String(t)):
			_add_owner(owners, String(cid), pool, String(t))
	for pair in [["ExtraEffects.gd", "ALL", "EXTRA"],
			["RadEffects.gd", "ALL", "RAD"]]:
		var src := String(sources.get(String(pair[0]), ""))
		for cid in _keys_of(src, String(pair[1])):
			_add_owner(owners, String(cid), String(pair[2]), String(pair[0]))
	var dup := {}
	for cid in owners.keys():
		var pools: Dictionary = owners[cid]
		if pools.size() > 1:
			dup[cid] = pools
	return dup


static func _pool_of(table_name: String) -> String:
	if table_name.begins_with("VEN_"):
		return "VEN"
	if table_name.begins_with("RAD_"):
		return "RAD"
	if table_name.begins_with("SFD_"):
		return "SFD"
	if table_name.begins_with("UNL_"):
		return "UNL"
	return "OGN"


static func _add_owner(owners: Dictionary, cid: String, pool: String,
		table_name: String) -> void:
	if not owners.has(cid):
		owners[cid] = {}
	var pools: Dictionary = owners[cid]
	if not pools.has(pool):
		pools[pool] = []
	(pools[pool] as Array).append(table_name)


static func _bad_template_ids(sources: Dictionary) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("\"template\"\\s*:\\s*\"([^\"]+)\"")
	for f in sources.keys():
		for m in re.search_all(_non_comment(String(sources[f]))):
			var id := m.get_string(1)
			if not (CARD_TEMPLATES.TEMPLATES as Dictionary).has(id) and not out.has(id):
				out.append(id)
	return out


static func _bad_flow_ids(sources: Dictionary) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("\"op\"\\s*:\\s*\"flow\"\\s*,\\s*\"flow\"\\s*:\\s*\"([^\"]+)\"")
	for f in sources.keys():
		for m in re.search_all(_non_comment(String(sources[f]))):
			var id := m.get_string(1)
			if not (EFFECT_FLOWS.FLOWS as Dictionary).has(id) and not out.has(id):
				out.append(id)
	return out


## 去注释行：注释里的示例 `{"op":"flow","flow":"<id>"}` 不应被当成真实引用。
static func _non_comment(src: String) -> String:
	var out := ""
	for line in src.split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		out += line + "\n"
	return out