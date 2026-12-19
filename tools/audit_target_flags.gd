extends SceneTree

## 全卡牌目标限定审计：官方描述文字 vs 实现的 scope/bf_only/base_only 标志。
## 排查「比港追捕者（敌我限定错）/ 风箱炎息（位置限定错）」同类问题。
##
## 判读规则（按目标短语里的限定词）：
##   「敌方单位」→ scope=enemy        「友方单位」→ scope=own
##   目标短语无敌我限定        → scope=any（比港教训）
##   「战场上的单位」          → bf_only=true
##   目标短语无「战场」限定    → bf_only=false，基地单位同样可打（风箱教训）
##   「同一位置」              → same_loc
## 运行：Godot --headless --path . --script res://tools/audit_target_flags.gd

const SIM = preload("res://scripts/BattleSim.gd")
const CARDDB = preload("res://scripts/CardDB.gd")

const POOLS := ["OGN", "UNL", "SFD", "VEN", "RAD"]


func _ops_of(eff: Dictionary, out: Array, src: String) -> void:
	# 收集所有会「选单位为目标」的 op 及其来源（on_play / hooks.* / 顶层 ops）
	for key in eff.keys():
		var v: Variant = eff[key]
		if key == "on_play" or key == "ops" or key.begins_with("on_"):
			if v is Array:
				for op in (v as Array):
					if op is Dictionary and (op as Dictionary).has("op"):
						var d: Dictionary = (op as Dictionary).duplicate()
						d["_src"] = key
						out.append(d)
			elif v is Dictionary and (v as Dictionary).has("ops"):
				for op in ((v as Dictionary)["ops"] as Array):
					if op is Dictionary and (op as Dictionary).has("op"):
						var d2: Dictionary = (op as Dictionary).duplicate()
						d2["_src"] = key
						out.append(d2)


func _target_phrase(desc: String) -> String:
	# 从描述里截取与目标相关的短语（含「单位」的最近一句片段）
	var keys := ["最多", "一名", "两名", "三名", "任意数量的", "各造成", "指定", "选择一名"]
	var best := ""
	for k in keys:
		var i := desc.find(k)
		if i >= 0:
			var j := desc.find("单位", i)
			if j < 0:
				j = desc.find("装备", i)
			if j >= 0:
				var seg := desc.substr(maxi(0, i - 12), j - maxi(0, i - 12) + 4)
				if best == "" or seg.length() < best.length():
					best = seg
	return best


func _init() -> void:
	var sim: Variant = SIM.new(CARDDB.bundle_of("OGN"), 1)
	var flags := []
	var checked := 0
	for pool in POOLS:
		var bundle: Dictionary = CARDDB.bundle_of(pool)
		var cards: Array = (bundle.get("game", {}) as Dictionary).get("cards", [])
		for c in cards:
			var cd: Dictionary = c
			var cid := String(cd.get("id", ""))
			if cid == "":
				continue
			var desc := String(cd.get("description", "")).replace("\n", " ")
			if desc == "":
				continue
			var eff: Dictionary = sim.eff_of(cid)
			var ops: Array = []
			_ops_of(eff, ops, cid)
			if ops.is_empty():
				continue
			for op in ops:
				var on := String(op.get("op", ""))
				# 只审「指向单位」的目标类 op
				if not (on in ["damage", "buff_s", "debuff_s", "stun_s", "destroy",
						"destroy_unit", "bounce", "move_base", "ready_unit",
						"rad_damage", "rad_might", "rad_bounce", "rad_banish_small",
						"rad_gain", "rad_set_base_might", "spell_damage"]):
					continue
				checked += 1
				var scope := String(op.get("scope", ""))
				var bf_only := bool(op.get("bf_only", false))
				var phrase := _target_phrase(desc)
				if phrase == "":
					continue
				# 敌我限定
				var want_scope := ""
				if phrase.find("敌方") >= 0:
					want_scope = "enemy"
				elif phrase.find("友方") >= 0:
					want_scope = "own"
				if want_scope != "" and scope != "" and scope != want_scope and scope != "any":
					flags.append({"id": cid, "name": String(cd.get("name", "")),
						"why": "敌我限定不符：描述「%s」→ 应 %s，实现 scope=%s" % [phrase, want_scope, scope],
						"op": on, "src": String(op.get("_src", ""))})
				elif want_scope == "" and scope != "" and scope != "any":
					flags.append({"id": cid, "name": String(cd.get("name", "")),
						"why": "描述无敌我限定 → 应 any，实现 scope=%s（比港同类）" % scope,
						"op": on, "src": String(op.get("_src", ""))})
				# 位置限定
				var want_bf := phrase.find("战场") >= 0
				if want_bf and not bf_only:
					flags.append({"id": cid, "name": String(cd.get("name", "")),
						"why": "描述「战场上的单位」→ 应 bf_only=true，实现未限（可能过宽）",
						"op": on, "src": String(op.get("_src", ""))})
				elif not want_bf and bf_only:
					flags.append({"id": cid, "name": String(cd.get("name", "")),
						"why": "描述无「战场」限定 → 基地单位也应可打，实现 bf_only=true（风箱同类）",
						"op": on, "src": String(op.get("_src", ""))})
	print("=== 目标类 op 审计：检查 %d 项，疑似 %d 项 ===" % [checked, flags.size()])
	for f in flags:
		print("  [%s] %s\n      %s\n      op=%s src=%s" % [
			String(f["id"]), String(f["name"]), String(f["why"]),
			String(f["op"]), String(f["src"])])
	# 存 JSON 供人工复核
	var fh := FileAccess.open("res://reports/audit_target_flags.json", FileAccess.WRITE)
	if fh != null:
		fh.store_string(JSON.stringify(flags, "  "))
		fh = null
		print("明细已写入 reports/audit_target_flags.json")
	quit(0)
