extends RefCounted
## 卡牌交互模板：把常用「选目标 / 上链 / 部署 / 装配 / 待命 / [T] / [绝念]」
## 固化成统一入口，后续新卡优先套模板，不再逐张手写交互。
##
## 用法（效果表里只写模板 + 参数）：
##   "ogn-029-298": {"template": "spell_multi_damage", "n": 3, "shots": 2}
##   "ogn-058-298": {"template": "spell_draw_single_buff", "draw": 1, "n": 2,
##                   "scope": "any", "reaction": true}
##   "rad-116-167": {"template": "deploy_gear",
##                   "on_play": [{"op": "rad_optional_pay_token"}], ...}
##
## 展开发生在 BattleSim._eff_of_raw / _spell_of_raw / all_kw_of 的出口，
## 因此模板卡在引擎里与手写效果表完全同构。新增模板时同步
## docs/card_templates.md 与 tests/verify_card_templates.gd。

## 模板 → 默认字段。参数用 $n / $draw / $shots / $scope 等占位，
## 由 expand() 从卡牌条目里取值替换。
const TEMPLATES := {
	# ---------- 法术 ----------
	# 单体友方/任意单位增益（训练有素同款交互：上链前选一个目标 + 指向线）
	"spell_single_buff": {
		"ops": [{"op": "buff_s", "n": "$n", "scope": "$scope"}],
	},
	# 先抽牌，再选一个单位增益（训练有素）
	"spell_draw_single_buff": {
		"ops": [{"op": "draw", "n": "$draw"},
			{"op": "buff_s", "n": "$n", "scope": "$scope"}],
	},
	# 单体敌方伤害
	"spell_single_damage": {
		"ops": [{"op": "damage", "n": "$n", "bf_only": "$bf_only", "scope": "enemy"}],
	},
	# 多段伤害（星落）：上链前一次性选满 shots 个目标。
	# 星落是两次独立伤害："对一名单位造成 3 伤。对一名单位造成 3 伤。" →
	# 允许两段打同一名单位；需要"另一名单位"的卡（透体圣光 / 风箱炎息）
	# 在自己的 op 里显式写 exclude_prev。
	"spell_multi_damage": {
		"ops": [{"op": "damage", "n": "$n", "shots": "$shots"}],
	},
	# 单体眩晕
	"spell_single_stun": {
		"ops": [{"op": "stun", "who": "$who", "bf_only": "$bf_only"}],
	},
	# 单体弹回手牌（责退 / 罡风同款）
	"spell_single_bounce": {
		"ops": [{"op": "bounce", "bf_only": "$bf_only", "scope": "$scope",
			"max_might": "$max_might", "allow_base": "$allow_base"}],
	},
	# 单体单位回基地（战或逃）
	"spell_single_move_base": {
		"ops": [{"op": "move_base", "bf_only": true}],
	},

	# ---------- 装备 ----------
	# [部署]：先选战场 → 部署完成 → on-play 入链（演出海报 / 好东西）
	"deploy_gear": {"deploy": true},
	# [装配]：打出进装备区，点击后支付装配费用选宿主
	"equip_gear": {"equip": true},

	# ---------- 单位 ----------
	# [待命]：右键布置 → 反应窗点击卡背翻开
	"ambush_unit": {"ambush": true},
	# [T] 主动技：unit_t 统一由 cost + op 描述
	"unit_t_skill": {"unit_t": "$skill"},
	# [绝念]：死亡触发 ops
	"unit_deathknell": {"deathknell": {"ops": "$ops"}},
}


## 展开模板。没有 template 字段时原样返回。
static func expand(entry: Dictionary) -> Dictionary:
	if not entry.has("template"):
		return entry
	var tname := String(entry.get("template", ""))
	# 显式列出模板名：既做白名单校验，也让静态审计能识别这些 key 被引擎读取。
	match tname:
		"spell_single_buff", "spell_draw_single_buff", "spell_single_damage", \
		"spell_multi_damage", "spell_single_stun", "spell_single_bounce", \
		"spell_single_move_base", "deploy_gear", "equip_gear", "ambush_unit", \
		"unit_t_skill", "unit_deathknell":
			pass
		_:
			push_warning("CardTemplates: 未知模板 " + tname)
			return entry
	if not TEMPLATES.has(tname):
		push_warning("CardTemplates: 模板未定义 " + tname)
		return entry
	var out: Dictionary = (TEMPLATES[tname] as Dictionary).duplicate(true)
	# 模板基础字段 + 卡牌条目里除 template 外的字段（卡牌条目优先）
	for k in entry.keys():
		if k == "template":
			continue
		out[k] = entry[k]
	# 参数替换
	var params := {
		"n": int(entry.get("n", 1)),
		"draw": int(entry.get("draw", 1)),
		"shots": int(entry.get("shots", 1)),
		"scope": String(entry.get("scope", "any")),
		"who": String(entry.get("who", "enemy")),
		"bf_only": bool(entry.get("bf_only", false)),
		"max_might": int(entry.get("max_might", 0)),
		"allow_base": bool(entry.get("allow_base", false)),
		"skill": entry.get("skill", {}),
		"ops": entry.get("ops", []),
	}
	return _subst(out, params)


static func _subst(v: Variant, params: Dictionary) -> Variant:
	if v is String:
		var s := String(v)
		if s.begins_with("$"):
			return params.get(s.substr(1), null)
		return s
	if v is Array:
		var arr: Array = []
		for x in v:
			arr.append(_subst(x, params))
		return arr
	if v is Dictionary:
		var d: Dictionary = {}
		for k in v.keys():
			d[k] = _subst(v[k], params)
		return d
	return v