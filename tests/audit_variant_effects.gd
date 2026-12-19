extends SceneTree
## 全卡型异画/重印一致性审计（只读）。
## 异画卡面只印词条、常省略完整效果文字，但实际效果必须与原画完全相同。
## 覆盖：单位 / 法术 / 装备 / 传奇 / 战场 / 符文（不再只审可编入主牌的单位）。
## 同一张卡（name_full 括号内的英文名相同）的每个印刷逐一与基准印刷比对：
##   * 单位/法术/装备：逐键比效果表；
##   * 传奇：比 legend_def_for + legend_effect_for 解析结果；
##   * 战场：比 bf_id 归一化后的基础 id；
##   * 符文：比领域（无效果表）。
## godot --headless --path . --script res://tests/audit_variant_effects.gd

const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")

var issues: Array = []

## 已知的「同功能、不同实现」差异（卡面相同，引擎用不同 op/key 表达）：
## forecast↔predict、gear_t↔add_active、discard_draw↔discard+then_draw、
## aphelios_attach↔rad hooks、n:7 缺省即 7、weaponmaster key↔on_play op。
const KNOWN_EQUIVALENT := {
	"unl-224-219": true,
	"sfd-234-221": true,
	"sfd-226-221": true,
	"sfd-149a-221": true,
	"rad-179-167": true,
	"rad-179-star-167": true,
	"rad-179s-167": true,
	"ven-175-166": true,
	"rad-181-167": true,
	# 瑟提[壁垒]：老印刷写 defender:1，VEN/RAD 用 shield_s:1，_eff_might 两者都计入。
	"ven-184-166": true,
	# 瑟提(Kingpin)光环：RAD 写在嵌套 aura 里，OGN 写顶层；_eff_might 两条路径都读。
	"rad-183-167": true,
	"rad-183-star-167": true,
	"rad-183s-167": true,
}



## 卡牌身份：优先用 name_full 括号里的英文名（异画的中文副标题可能改成
## 「阿狸，天真绮梦」，但英文仍是 Ahri, Inquisitive；同名不同副标题的卡
## 英文名也不同，不会被误并组）。
func card_identity(fcd: Dictionary, c: Dictionary) -> String:
	var nf := String(fcd.get("name_full", ""))
	var lp := nf.rfind("(")
	var rp := nf.rfind(")")
	if lp >= 0 and rp > lp:
		var en := nf.substr(lp + 1, rp - lp - 1).strip_edges()
		if en != "":
			return en
	if nf != "":
		return nf
	return String(c.get("name", "")) + "|" + String(c.get("subtitle", ""))


func diff_keys(a: Dictionary, b: Dictionary, path: String, out: Array) -> void:
	for k in a.keys():
		var p := path + "." + String(k) if path != "" else String(k)
		if not b.has(k):
			out.append("%s 缺失（基础=%s）" % [p, str(a[k])])
			continue
		var av: Variant = a[k]
		var bv: Variant = b[k]
		if av is Dictionary and bv is Dictionary:
			diff_keys(av, bv, p, out)
		elif av is Array and bv is Array:
			if av != bv:
				out.append("%s 数组不同（基础=%s，异画=%s）" % [p, str(av), str(bv)])
		elif av != bv:
			out.append("%s 不同（基础=%s，异画=%s）" % [p, str(av), str(bv)])
	for k2 in b.keys():
		if not a.has(k2):
			var p2 := path + "." + String(k2) if path != "" else String(k2)
			out.append("%s 多出（异画=%s）" % [p2, str(b[k2])])


func add_group(groups: Dictionary, key: String, cid: String) -> void:
	if key == "":
		return
	if not groups.has(key):
		groups[key] = []
	(groups[key] as Array).append(cid)


func _init() -> void:
	var sim = BattleSim.new(CardDB.bundle(), 20261115)
	# 全部引擎源码文本：用于判断某传奇的 effect_id 是否真的被特殊分支引用
	#（未被任何代码引用的传奇 = 尚未实装，异画之间没有可比性）。
	var script_text := ""
	var da := DirAccess.open("res://scripts")
	if da != null:
		for fn in da.get_files():
			if String(fn).ends_with(".gd"):
				script_text += FileAccess.get_file_as_string("res://scripts/" + String(fn))
	var full_by_id: Dictionary = {}
	var ff := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if ff != null:
		var parsed: Variant = JSON.parse_string(ff.get_as_text())
		if parsed is Dictionary:
			for fc in ((parsed as Dictionary).get("cards", []) as Array):
				var fcd: Dictionary = fc
				full_by_id[String(fcd.get("id", ""))] = fcd

	# 单位 / 法术 / 装备
	var eq_groups: Dictionary = {}
	# 传奇 / 战场 / 符文
	var lg_groups: Dictionary = {}
	var bf_groups: Dictionary = {}
	var rn_groups: Dictionary = {}
	for cid_v in full_by_id.keys():
		var cid := String(cid_v)
		var cd: Dictionary = full_by_id[cid]
		var cty: Array = cd.get("types", []) as Array
		var st: Array = cd.get("super_types", []) as Array
		var key := card_identity(cd, cd).strip_edges()
		if cty.has("Legend"):
			add_group(lg_groups, key, cid)
		elif cty.has("Battlefield"):
			add_group(bf_groups, key, cid)
		elif cty.has("Rune"):
			add_group(rn_groups, key, cid)
		elif (cty.has("Unit") or cty.has("Spell") or cty.has("Gear")) \
				and not st.has("Token") and not st.has("Basic"):
			add_group(eq_groups, key, cid)

	print("PHASE groups eq=%d lg=%d bf=%d rn=%d script_bytes=%d" % [
		eq_groups.size(), lg_groups.size(), bf_groups.size(), rn_groups.size(),
		script_text.length()])
	var groups_checked := 0
	var variants_checked := 0

	# ---------- 单位 / 法术 / 装备：逐键比效果表 ----------
	for key in eq_groups.keys():
		var ids: Array = eq_groups[key]
		if ids.size() < 2:
			continue
		groups_checked += 1
		var base := ""
		var base_n := -1
		for cid_v2 in ids:
			var cid2 := String(cid_v2)
			var e: Dictionary = sim.eff_of(cid2)
			var score := e.size()
			if String((full_by_id[cid2] as Dictionary).get("rarity", "")) == "showcase":
				score -= 1000
			if score > base_n:
				base_n = score
				base = cid2
		if base == "":
			continue
		var base_eff: Dictionary = sim.eff_of(base)
		for cid_v3 in ids:
			var cid3 := String(cid_v3)
			if cid3 == base or KNOWN_EQUIVALENT.has(cid3):
				continue
			variants_checked += 1
			var d: Array = []
			diff_keys(base_eff, sim.eff_of(cid3), "", d)
			if not d.is_empty():
				issues.append("[单位/法术/装备] %s（基准 %s）" % [cid3, base])
				for line in d:
					issues.append("    " + String(line))

	# ---------- 传奇：比解析结果（名称 → LegendEffects / RAD canon / effect alias） ----------
	for key in lg_groups.keys():
		var ids: Array = lg_groups[key]
		if ids.size() < 2:
			continue
		groups_checked += 1
		var base_id := ""
		for cid_b in ids:
			if String((full_by_id[String(cid_b)] as Dictionary).get("rarity", "")) != "showcase":
				base_id = String(cid_b)
				break
		if base_id == "":
			base_id = String(ids[0])
		var base_sig := legend_signature(sim, full_by_id[base_id])
		# 基准传奇若在源码里没有任何特殊分支引用，说明它本身尚未实装；
		# 此时异画/原画都没有效果，不属于「异画丢效果」，跳过比对。
		if base_sig.has("eff"):
			var base_eff := String(base_sig["eff"])
			var base_ascii := base_eff.replace("legend_", "").replace("_", "-")
			if not script_text.contains(base_eff) and not script_text.contains(base_ascii):
				continue
		for cid_v4 in ids:
			var cid4 := String(cid_v4)
			if cid4 == base_id or KNOWN_EQUIVALENT.has(cid4):
				continue
			variants_checked += 1
			var sig := legend_signature(sim, full_by_id[cid4])
			var d: Array = []
			diff_keys(base_sig, sig, "", d)
			if not d.is_empty():
				issues.append("[传奇] %s（基准 %s）" % [cid4, base_id])
				for line in d:
					issues.append("    " + String(line))

	# ---------- 战场：bf_id 必须归一到同一基础 id ----------
	for key in bf_groups.keys():
		var ids: Array = bf_groups[key]
		if ids.size() < 2:
			continue
		groups_checked += 1
		var base_bf := ""
		var base_bf_id := ""
		for cid_b in ids:
			if String((full_by_id[String(cid_b)] as Dictionary).get("rarity", "")) != "showcase":
				base_bf_id = String(cid_b)
				break
		if base_bf_id == "":
			base_bf_id = String(ids[0])
		base_bf = battlefield_canonical(sim, full_by_id[base_bf_id])
		for cid_v5 in ids:
			var cid5 := String(cid_v5)
			var sig5 := battlefield_canonical(sim, full_by_id[cid5])
			if cid5 == base_bf_id:
				continue
			if sig5 != base_bf:
				variants_checked += 1
				issues.append("[战场] %s（基础 id=%s，异画归一为 %s）" % [
					cid5, base_bf, sig5])

	# ---------- 符文：领域必须一致（无效果表） ----------
	for key in rn_groups.keys():
		var ids: Array = rn_groups[key]
		if ids.size() < 2:
			continue
		groups_checked += 1
		var base_dom := str_domains(full_by_id[String(ids[0])])
		for cid_v6 in ids:
			var cid6 := String(cid_v6)
			if cid6 == String(ids[0]):
				continue
			variants_checked += 1
			var dom := str_domains(full_by_id[cid6])
			if dom != base_dom:
				issues.append("[符文] %s 领域 %s ≠ 基准 %s" % [
					cid6, dom, base_dom])

	# ---------- showcase 覆盖：每个 showcase 都必须能在同卡组里找到基准 ----------
	var showcase_total := 0
	var no_base_showcases: Array = []
	for cid_v7 in full_by_id.keys():
		var cid7 := String(cid_v7)
		var c7: Dictionary = full_by_id[cid7]
		if String(c7.get("rarity", "")) != "showcase":
			continue
		showcase_total += 1
		var key7 := card_identity(c7, c7)
		var has_base := false
		for g in [eq_groups, lg_groups, bf_groups, rn_groups]:
			var arr: Array = (g as Dictionary).get(key7, [])
			for sib in arr:
				if String(sib) != cid7:
					has_base = true
					break
			if has_base:
				break
		if not has_base:
			no_base_showcases.append(cid7)
	print("SHOWCASE COVERAGE: showcase %d · 无基准 %d %s" % [
		showcase_total, no_base_showcases.size(), str(no_base_showcases)])
	# 无基准的独立传奇异画（KDA/SGN）：确认它们能靠名称别名解析到正主。
	for nb in no_base_showcases:
		var nbc: Dictionary = full_by_id[String(nb)]
		if (nbc.get("types", []) as Array).has("Legend"):
			var nbsig := legend_signature(sim, nbc)
			if nbsig.has("def"):
				print("  NO-BASE LEGEND OK " + String(nb))
			else:
				var nb_eff := str(nbsig.get("eff", ""))
				var nb_ascii := nb_eff.replace("legend_", "").replace("_", "-")
				if script_text.contains(nb_eff) or script_text.contains(nb_ascii):
					print("  NO-BASE LEGEND OK（特殊分支）%s eff=%s" % [
						String(nb), nb_eff])
				else:
					print("  NO-BASE LEGEND UNSOLVED %s eff=%s" % [
						String(nb), nb_eff])

	print("VARIANT AUDIT: 卡片组 %d · 异画比对 %d · 有差异 %d" % [
		groups_checked, variants_checked, issues.size()])
	for it in issues:
		print("  DIFF " + String(it))
	quit(0 if issues.is_empty() else 1)


## 传奇解析签名：模拟 StartScreen 的 legend_effect 选择（RAD 九位按名称归一）。
func legend_signature(sim: Variant, cd: Dictionary) -> Dictionary:
	var cid := String(cd.get("id", ""))
	var nm := String(cd.get("name", ""))
	var eff := "legend_" + cid.replace("-", "_")
	if BattleSim.RAD_LEGEND_CANON.has(nm):
		eff = String(BattleSim.RAD_LEGEND_CANON[nm])
	sim.legend = {"id": cid, "name": nm}
	sim.legend_effect = eff
	sim.legend_effect_side[0] = eff
	sim.legend_name_side[0] = nm
	var resolved_eff := String(sim.legend_effect_for(0))
	var def: Dictionary = sim.legend_def_for(0)
	# 名称能命中 LegendEffects（含别名）→ 所有印刷都按名称取同一份定义，
	# effect_id 只是存储 id，不影响行为，不比。
	if not def.is_empty():
		return {"def": def}
	# 名称解析不到 → 只能靠 effect_id 走引擎特殊分支；此时各印刷的 effect 必须
	# 归一（RAD_LEGEND_CANON / LEGEND_EFFECT_ALIAS），否则异画会丢效果。
	return {"eff": resolved_eff}


func battlefield_canonical(sim: Variant, cd: Dictionary) -> String:
	var cid := String(cd.get("id", ""))
	sim.bf_cards = [{"id": cid, "name": String(cd.get("name", ""))}]
	sim.bf_grass = [false, false, false]
	return String(sim.bf_id(0))


func str_domains(cd: Dictionary) -> String:
	var d: Array = (cd.get("domains", []) as Array).duplicate()
	d.sort()
	return str(d)