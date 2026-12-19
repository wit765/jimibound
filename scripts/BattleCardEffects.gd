extends RefCounted
## BattleCardEffects（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _apply_aura_key(sim: Variant) -> Array:
	var key: Variant = [sim.units.size(), sim.uid_seq, (sim.gear[0] as Array).size(),
		(sim.gear[1] as Array).size(), sim.gear_uid_seq, sim._gear_attach_gen, sim._cid_gen,
		sim._deployed_gen]
	# 每处战场的双方单位数：远见面具/独战类加成取决于「此处是否只有我」，
	# 单位在战场之间移动时 units.size() 不变，必须把占位人数也放进 key。
	var occ = [[0, 0, 0], [0, 0, 0]]
	# 凯南「此处有被眩晕的敌方 → [S]+N」：眩晕状态不是单位自身字段，
	# 光靠 uid/位置/占位人数无法让缓存失效（敌人被眩晕后仍返回旧战力）。
	var stun_occ = [[0, 0, 0], [0, 0, 0]]
	for ou in sim.units:
		var ob: Variant = sim.loc_bf(sim.loc_of(ou))
		if ob >= 0 and ob < 3:
			occ[int(ou["side"])][ob] += 1
			if bool(ou.get("stunned", false)):
				stun_occ[int(ou["side"])][ob] += 1
	key.append_array(occ[0])
	key.append_array(occ[1])
	key.append_array(stun_occ[0])
	key.append_array(stun_occ[1])
	# 翠神草丛：战场被草丛替换会改变 Bird/Cat/Dog/Poro 的战力，必须进缓存 key。
	for gi in range(sim.bf_grass.size()):
		key.append(1 if bool(sim.bf_grass[gi]) else 0)
		key.append(int(sim.bf_grass_owner[gi]))
	# 秘奥义：增益额外 +1[S] 的回合标记同样影响战力
	key.append(int(sim.gain_bonus_turn[0]))
	key.append(int(sim.gain_bonus_turn[1]))
	return key



static func _eff_might(sim: Variant, u: Dictionary) -> int:
	if not sim.might_cache_enabled:
		return sim._eff_might_uncached(u)
	if sim._might_memo_on:
		var mk = "%d|%d|%d|%d|%d|%d|%d|%d" % [
			int(u.get("uid", -1)), int(u.get("col", -1)), int(u.get("row", -1)),
			int(u.get("buff_s", 0)), int(u.get("gain", 0)),
			int(u.get("empowered", 0)), int(u.get("damage", 0)),
			1 if bool(u.get("exhausted", false)) else 0]
		if sim._might_memo.has(mk):
			return int(sim._might_memo[mk])
		var mv2: Variant = sim._eff_might_uncached(u)
		sim._might_memo[mk] = mv2
		return mv2
	# apply 阶段：状态 key 命中就复用，避免战斗/结算循环里对同一单位反复
	# 扫光环、装备、关键词。key 含单位字段 + 全场单位/装备序列。
	var uid = int(u.get("uid", -1))
	var key = [uid, int(u.get("col", -1)), int(u.get("row", -1)),
		int(u.get("buff_s", 0)), int(u.get("gain", 0)),
		int(u.get("empowered", 0)), int(u.get("damage", 0)),
		1 if bool(u.get("exhausted", false)) else 0,
		int(u.get("eff_might", -999)),
		int(u.get("assault_s", 0)), int(u.get("defender_s", 0)),
		int(u.get("disarm_s", 0)),
		1 if bool(u.get("defending", false)) else 0,
		1 if bool(u.get("attacking", false)) else 0,
		1 if bool(u.get("stunned", false)) else 0,
		int(sim.ps[0]["score"]), int(sim.ps[1]["score"]),
		# [等级N] 战力随经验变化：经验不在单位字段里，必须进缓存 key，
		# 否则玩家经验上涨后仍会命中旧战力（踏苔蜥/风行狐实测）。
		int(sim.xp[0]), int(sim.xp[1]),
		# 「本回合贴附」类装备加成按全局回合序号判断：回合推进必须让缓存失效。
		int(sim.own_turns[0]), int(sim.own_turns[1]),
		(sim.ps[0]["rune_field"] as Array).size(), (sim.ps[1]["rune_field"] as Array).size(),
		int(sim.xp_gained_turn[0]), int(sim.xp_gained_turn[1]),
		int(sim.power_spent_this_turn[0]), int(sim.power_spent_this_turn[1]),
		# 晋升信徒「本回合法术消耗 ≥N」/ 蒙多「战力=废牌堆张数」等全局条件
		int(sim.spell_energy_spent_turn[0]), int(sim.spell_energy_spent_turn[1]),
		(sim.ps[0]["trash"] as Array).size(), (sim.ps[1]["trash"] as Array).size(),
		String(u.get("cid", "")).hash()]
	key.append_array(sim._apply_aura_key())
	var rec: Dictionary = sim._might_global_memo.get(uid, {})
	if not rec.is_empty() and (rec.get("key", []) as Array) == key:
		if sim.verify_might_cache:
			sim._verify_might_cached(u, int(rec["v"]))
		return int(rec["v"])
	var mv: Variant = sim._eff_might_uncached(u)
	sim._might_global_memo[uid] = {"key": key, "v": mv}
	if sim.verify_might_cache:
		sim._verify_might_cached(u, mv)
	return mv




static func _verify_might_cached(sim: Variant, u: Dictionary, cached: int) -> void:
	var sa: Variant = sim._apply_aura_cache
	var sg: Variant = sim._apply_gear_cache
	sim._apply_aura_cache = {}
	sim._apply_gear_cache = {}
	var fresh: Variant = sim._eff_might_uncached(u)
	sim._apply_aura_cache = sa
	sim._apply_gear_cache = sg
	if fresh != cached:
		var old_aura: Dictionary = sa.get(int(u.get("side", 0)), {})
		var new_aura: Dictionary = sim._apply_aura_cache.get(int(u.get("side", 0)), {})
		printerr("MIGHT_CACHE_MISMATCH uid=%s cid=%s cached=%d fresh=%d u=%s kw=%s score=%d:%d runes=%d:%d key=%s" % [
			str(u.get("uid", "?")), String(u.get("cid", "")), cached, fresh,
			str(u), str(sim.kw_of(u)),
			int(sim.ps[0]["score"]), int(sim.ps[1]["score"]),
			(sim.ps[0]["rune_field"] as Array).size(), (sim.ps[1]["rune_field"] as Array).size(),
			str(sim._apply_aura_key())])




static func _plan_aura_data(sim: Variant, s: int) -> Dictionary:
	if sim.might_cache_enabled and sim._might_memo_on and sim._aura_memo.has(s):
		return sim._aura_memo[s]
	# apply 阶段也缓存：key 只依赖「单位/装备的增删与贴附」，buff/伤害变化不影响
	# aura_might_plus / aura_might_tag / 装备光环，所以不需要每次重扫全场。
	var akey: Variant = [sim.units.size(), sim.uid_seq, (sim.gear[s] as Array).size(), sim.gear_uid_seq,
		sim._gear_attach_gen]
	var ac: Dictionary = sim._apply_aura_cache.get(s, {}) if sim.might_cache_enabled else {}
	if not ac.is_empty() and (ac.get("key", []) as Array) == akey:
		return ac["data"]
	var plus = 0
	var tags: Dictionary = {}
	for a in sim.units:
		if int(a["side"]) != s:
			continue
		var ae: Dictionary = sim.eff_of(String(a["cid"]))
		plus += int(ae.get("aura_might_plus", 0))
		var amt: Dictionary = ae.get("aura_might_tag", {})
		if not amt.is_empty():
			var tg = String(amt.get("tag", ""))
			tags[tg] = int(tags.get(tg, 0)) + int(amt.get("n", 0))
	var d = {"plus": plus, "tags": tags, "gear": sim.gear_aura_might(s)}
	if sim.might_cache_enabled:
		if sim._might_memo_on:
			sim._aura_memo[s] = d
		else:
			sim._apply_aura_cache[s] = {"key": akey, "data": d}
	return d




static func _plan_gear_of(sim: Variant, uid: int) -> Array:
	if not sim.might_cache_enabled:
		return sim.gear_of_unit(uid)
	if sim._might_memo_on:
		if not sim._gear_unit_memo.has(uid):
			sim._gear_unit_memo[uid] = sim.gear_of_unit(uid)
		return sim._gear_unit_memo[uid]
	var gkey: Variant = [sim.gear_uid_seq, sim._gear_attach_gen, sim._cid_gen, sim._deployed_gen]
	var gc: Dictionary = sim._apply_gear_cache.get(uid, {})
	if not gc.is_empty() and (gc.get("key", []) as Array) == gkey:
		return gc["arr"]
	var arr: Variant = sim.gear_of_unit(uid)
	sim._apply_gear_cache[uid] = {"key": gkey, "arr": arr}
	return arr




static func _unit_is_mighty(sim: Variant, u: Dictionary) -> bool:
	if u.is_empty() or sim._mighty_eval_busy:
		return false
	sim._mighty_eval_busy = true
	var m: Variant = sim._eff_might(u)
	sim._mighty_eval_busy = false
	return m >= 5




static func _base_card_might(sim: Variant, u: Dictionary) -> int:
	var c: Variant = u.get("card")
	if c is Dictionary:
		return int((c as Dictionary).get("might", 0))
	return int(u.get("might", 0))




static func _power_floor_of(sim: Variant, cid: String) -> int:
	if cid == "":
		return 0
	var c: Dictionary = sim.cards.get(cid, {})
	var txt = String(c.get("desc", c.get("description", "")))
	if txt == "":
		return 0
	var compact = txt.replace(" ", "").replace("　", "")
	if compact.contains("不得低于1"):
		return 1
	return 0




static func _eff_might_uncached(sim: Variant, u: Dictionary) -> int:
	var base: int
	if u.has("eff_might"):
		base = int(u["eff_might"])
	else:
		base = sim._base_card_might(u) + int(u.get("buff_s", 0))
	# 蒙多医生：我的战力 = 你废牌堆的卡牌数量
	if bool(sim.kw_of(u).get("might_equals_trash", false)):
		base = (sim.ps[int(u["side"])]["trash"] as Array).size() + int(u.get("buff_s", 0))
	# [增益]：每个增益给 +1[S]（RAD）；秘奥义！慈悲度魂落：本回合所有增益额外 +1[S]
	var gain_n = int(u.get("gain", 0))
	if gain_n > 0:
		base += gain_n
		if int(sim.gain_bonus_turn[int(u["side"])]) == sim.turn:
			base += gain_n
	# 翠神·草丛：位于草丛的 Bird/Cat/Dog/Poro/Ivern 单位 +1[S]
	var gb_iv: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if gb_iv >= 0 and gb_iv < sim.bf_grass.size() and bool(sim.bf_grass[gb_iv]):
		var g_tags: Array = (u.get("card", {}) as Dictionary).get("tags", [])
		for g_tg in ["Bird", "Cat", "Dog", "Poro", "Ivern"]:
			if g_tags.has(g_tg):
				base += 1
				break
	var cid = String(u.get("cid", ""))
	var kw: Variant = sim.kw_of(u)
	# 俄洛伊：你每控制一名指示物单位 → [S]+N
	var tcb = int(kw.get("token_count_bonus", 0))
	if tcb > 0:
		var tok_n = 0
		for tu_c in sim.units:
			if int(tu_c["side"]) == int(u["side"]) and bool(tu_c.get("is_token", false)):
				tok_n += 1
		base += tcb * tok_n
	# 小蜘蛛：此处每有一名同名的其他友方单位 → [S]+N
	var snb = int(kw.get("same_name_bf_bonus", 0))
	if snb > 0:
		var sn_name = String((u.get("card", {}) as Dictionary).get("name", ""))
		var sn_bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
		if sn_name != "" and sn_bf >= 0:
			for su_c in sim.units:
				if int(su_c["uid"]) == int(u["uid"]) \
						or int(su_c["side"]) != int(u["side"]):
					continue
				if sim.bf_of(int(su_c["col"]), int(su_c["row"])) != sn_bf:
					continue
				if String((su_c.get("card", {}) as Dictionary).get("name", "")) == sn_name:
					base += snb
	# 易：拥有不少于 N 枚符文 → [S]+M
	var rq = int(kw.get("might_if_runes_ge", 0))
	if rq > 0 and (sim.ps[int(u["side"])]["rune_field"] as Array).size() >= rq:
		base += int(kw.get("might_if_runes_ge_plus", 0))
	if kw.get("might_plus_score", false):
		base += int(sim.ps[int(u["side"])]["score"])
	# [已强化] 分支可能给永久战力加成（凶暴的岩熊 [已强化][>] 我获得[S]+3）
	if sim.is_empowered(u):
		var emp: Dictionary = sim.eff_of(cid).get("on_empowered", {})
		base += int(emp.get("might_plus", 0))
		# [已强化] 给予的临时强化（部分卡在强化瞬间给 buff_s，此处不重复计）
	# 凯尔：每拥有 1 个 [已强化] → [S]+N（上限外的累积会自然体现在次数上）
	var mpe = int(kw.get("might_per_empower", 0))
	if mpe > 0:
		base += mpe * int(u.get("empowered", 0))
	# 凯南：此处有一名被眩晕的敌方单位 → [S]+N
	var mse = int(kw.get("might_if_stunned_enemy_here", 0))
	if mse > 0 and sim.bf_of(int(u["col"]), int(u["row"])) >= 0:
		var here_b: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		for eo in sim.units:
			if int(eo["side"]) != int(u["side"]) \
					and sim.bf_of(int(eo["col"]), int(eo["row"])) == here_b \
					and bool(eo.get("stunned", false)):
				base += mse
				break
	# [等级] Level：经验 ≥ N 时的附加战力（复用已算好的 kw，避免再调一次 kw_of）
	var lv_n = int(kw.get("level", 0))
	if lv_n > 0 and sim.level_ok(int(u["side"]), lv_n):
		base += int(sim.eff_of(cid).get("level_might_plus", 0))
	# UNL 狡猾的蝾螈：如果你已在本回合内获得过经验 → [S]+N
	var xp_need = int(kw.get("might_plus_if_xp_turn", 0))
	if xp_need > 0 and int(sim.xp_gained_turn[int(u["side"])]) > 0:
		base += xp_need
	# SFD 希维尔：本回合支付过 [A][A] → 本回合 [S]+2
	var spend_need = int(kw.get("might_if_power_spent", 0))
	if spend_need > 0 and int(sim.power_spent_this_turn[int(u["side"])]) >= spend_need:
		base += int(sim.eff_of(cid).get("might_if_power_spent", 0))
	var au_d: Variant = sim._plan_aura_data(int(u["side"]))
	# 装备光环（怒火放大器：你的单位获得[S]+N）
	base += int(au_d["gear"])
	# UNL 第 17 批：场上友方单位的 aura_might_plus（纳什男爵「其他友方单位
	# 获得[S]+2」——光环来源自身不吃；离场即失效）
	base += int(au_d["plus"]) - int(sim.eff_of(cid).get("aura_might_plus", 0))
	# 锯齿弯刀等武装：装配在我身上的装备提供 [S]+N
	# 机械迷：贴附在我身上的每件武装提供双倍基础战力加成
	var gdm_mult = 2 if bool(kw.get("gear_double_might", false)) else 1
	var turn_total_now: Variant = int(sim.own_turns[0]) + int(sim.own_turns[1])
	for gg in sim._plan_gear_of(int(u["uid"])):
		var gge: Dictionary = sim.gear_eff_of(gg)
		base += int(gge.get("equipped_might_plus", 0)) * gdm_mult
		# 残暴之力：如果此牌是在本回合贴附到我身上的，额外 +N。
		var attach_now = int(gge.get("equipped_might_plus_if_attached_this_turn", 0))
		if attach_now > 0 and int(gg.get("attached_turn_total", -1)) == turn_total_now:
			base += attach_now * gdm_mult
		# 灵魂之剑：达到 [等级 N] 后额外 [S]+M
		var glv: Dictionary = gge.get("equipped_might_if_level", {})
		if not glv.is_empty() and sim.level_ok(int(u["side"]), int(glv.get("level", 99))):
			base += int(glv.get("n", 0)) * gdm_mult
	# 奥恩：每有一件友方装备 → [S]+N
	var mpg = int(kw.get("might_per_gear", 0))
	if mpg > 0:
		base += mpg * sim.gear_count(int(u["side"]))
	# 兰博：你的「机械」属性单位（包括我）获得 [S]+N
	var my_tags: Array = ((u.get("card", {}) as Dictionary).get("tags", []))
	var tag_sums: Dictionary = au_d["tags"]
	if not tag_sums.is_empty():
		for mt in my_tags:
			base += int(tag_sums.get(String(mt), 0))
	# RAD [缴械]：被缴械的单位本回合 [S]-N（官方：本回合让所在战场的敌方单位-1[M]）
	base -= int(u.get("disarm_s", 0))
	# RAD [坚守]：防守方（当前正被进攻的战场上的单位）获得 [S]+N
	# 用 kw_of 而非 eff_of：[已强化] 分支也可能授予 [坚守]（凶暴的岩熊）。
	if bool(u.get("defending", false)):
		base += int(kw.get("defender", 0))
		# 装备授予的 [坚守N]（纳祖芒陀斧 / 布甲）
		for gg_d in sim._plan_gear_of(int(u["uid"])):
			base += int(sim.gear_eff_of(gg_d).get("equipped_defender", 0))
		# 菲奥娜：[强力]（战力 ≥5）时获得 [坚守]
		if bool(kw.get("defender_if_mighty", false)) and sim._unit_is_mighty(u):
			base += 1
		# VEN/SFD 用 shield_s 表示 [坚守N]；必须在平时也计入，否则战斗后
		# 清理阶段会用未加坚守的战力误判致命伤害（M7 变异猫咪）。
		base += int(kw.get("shield_s", 0))
		# RAD：法术/异能临时授予的 [坚守N]（为了德玛西亚！/陀斧打击）
		base += int(u.get("defender_s", 0))
		# 狩猎掩体（[部署] 装备）：此处的友方单位具有 [坚守N]
		var dbf_g: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		if dbf_g >= 0:
			base += sim.deployed_gear_sum(int(u["side"]), dbf_g, "defender")
	# RAD 常驻光环：同战场友军数 / 增益数 / 休眠数 / 部署装备
	var my_side = int(u["side"])
	var my_bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	# 崔法利兵营：此处的所有单位 [S]+1（含进攻方）。
	if my_bf >= 0 and sim.bf_id(my_bf) == "ogn-294-298":
		base += 1
	# 草丛：此处的鸟类/猫科/犬形/魄罗/艾翁属性单位 [S]+1。
	if my_bf >= 0 and sim.bf_id(my_bf) == "unl-t03":
		var mtags: Array = ((u.get("card", {}) as Dictionary).get("tags", []))
		for mt in ["Bird", "Cat", "Dog", "Poro", "Ivern", "鸟类", "猫科", "犬形", "魄罗", "艾翁"]:
			if mtags.has(mt):
				base += 1
				break
	if my_bf >= 0:
		var bid_m: Variant = sim.bf_id(my_bf)
		# 均衡寺院：此处拥有 [壁垒] 的单位 [S]+1。
		if bid_m == "ven-159-166" and bool(kw.get("bulwark", false)):
			base += 1
		# 星耀殿堂：此处的英雄单位 [S]+1。
		if (bid_m == "rad-164-167" or bid_m == "rad-184-167") \
				and ((u.get("card", {}) as Dictionary).get("super_types", []) as Array).has("Champion"):
			base += 1
		# 禁忌荒原：防守此处的单位落单 → [S]-2。
		if bid_m == "unl-210-219" and bool(u.get("defending", false)):
			var alone = true
			for u_o in sim.units_in_bf(int(u["side"]), my_bf):
				if int(u_o["uid"]) != int(u.get("uid", -1)):
					alone = false
					break
			if alone:
				base -= 2
	# SFD 可靠攻城犬：此处有其他友方单位 → 我获得 [S]+N
	var v_oth_here = int(kw.get("might_if_other_here", 0))
	if v_oth_here > 0 and my_bf >= 0:
		for oo in sim.units_in_bf(my_side, my_bf):
			if int(oo["uid"]) != int(u["uid"]):
				base += v_oth_here
				break
	# UNL 花瓣仙子：我所在的战场每有一名拥有 [瞬息] 的单位 → [S]+N
	var mpf = int(kw.get("might_per_fleeting_here", 0))
	if mpf > 0 and my_bf >= 0:
		for uf in sim.units:
			if sim.bf_of(int(uf["col"]), int(uf["row"])) == my_bf \
					and bool(uf.get("fleeting", false)):
				base += mpf
	# 睿智长者：如果我拥有 [增益] → 额外 [S]+N
	var mig = int(kw.get("might_if_gain", 0))
	if mig > 0 and int(u.get("gain", 0)) > 0:
		base += mig
	# 瑟提（280?）：我所在战场每有一名拥有 [增益] 的友方单位（含自己）→ [S]+N
	var mpg_here = int(kw.get("might_per_gain_ally_here", 0))
	if mpg_here > 0 and my_bf >= 0:
		for ug in sim.units_in_bf(my_side, my_bf):
			if int(ug.get("gain", 0)) > 0:
				base += mpg_here
	# 李青（151）：此处的「其他拥有 [增益] 的友方单位」获得 [S]+N
	if my_bf >= 0 and int(u.get("gain", 0)) > 0:
		for sg in sim.units_in_bf(my_side, my_bf):
			if int(sg["uid"]) == int(u["uid"]):
				continue
			var aga: Variant = int(sim.eff_of(String(sg["cid"])).get("aura_gain_ally_here", 0))
			if aga > 0:
				base += aga
	# 驭水者：独自进攻/防守一处战场 → [S]+N
	var lone_n = int(kw.get("might_if_lone_combat", 0))
	if lone_n > 0 and my_bf >= 0 \
			and (bool(u.get("attacking", false)) or bool(u.get("defending", false))) \
			and sim.units_in_bf(my_side, my_bf).size() == 1:
		base += lone_n
	# 远见面具的「独自进攻/防守 +N」是触发式技能：由 _trigger_far_sight_solo()
	# 在战斗开始时上链并写入 buff_s，不在这里做持续计算（否则绕过结算链）。
	# 蕾欧娜（079）：此处被眩晕的敌方单位 [S]-N，不低于 1
	if my_bf >= 0 and bool(u.get("stunned", false)):
		for en_src in sim.units_in_bf(1 - my_side, my_bf):
			var sem: Variant = int(sim.eff_of(String(en_src["cid"])).get("aura_stunned_enemy_minus", 0))
			if sem > 0:
				base -= sem
	# UNL 猩红飞鸽：与另一名单位一起进攻 → [S]+N
	var atk_ally = int(kw.get("might_if_attacking_with_ally", 0))
	if atk_ally > 0 and bool(u.get("attacking", false)) and my_bf >= 0:
		for oa in sim.units_in_bf(my_side, my_bf):
			if int(oa["uid"]) != int(u["uid"]) and bool(oa.get("attacking", false)):
				base += atk_ally
				break
	# UNL 晋升信徒：本回合打出的法术合计消耗不低于 N → [S]+N2
	var ses: Dictionary = sim.eff_of(cid).get("might_if_spell_energy_spent", {})
	if not ses.is_empty() \
			and int(sim.spell_energy_spent_turn[my_side]) >= int(ses.get("min", 0)):
		base += int(ses.get("n", 0))
	# UNL 牧魂人：你的指示物单位获得 [S]+N
	if bool(u.get("is_token", false)):
		for ta in sim.units:
			if int(ta["side"]) == my_side:
				base += int(sim.eff_of(String(ta["cid"])).get("token_aura_might", 0))
	# SFD 德莱厄斯：此处的其他友方单位获得 [S]+N（光环取最高值，不叠加）
	if my_bf >= 0:
		var oth_aura = 0
		for src_a in sim.units_in_bf(my_side, my_bf):
			if int(src_a["uid"]) == int(u["uid"]):
				continue
			oth_aura = maxi(oth_aura, int(sim.kw_of(src_a).get("buff_other_here_s", 0)))
		base += oth_aura
	# 慎的弟子：此处受你控制的其他单位有且仅有一个 → 获得 [坚守N]
	var dsolo = int(kw.get("defender_if_solo_ally", 0))
	if dsolo > 0 and bool(u.get("defending", false)) and my_bf >= 0:
		var others_d = 0
		for od2 in sim.units_in_bf(my_side, my_bf):
			if int(od2["uid"]) != int(u["uid"]):
				others_d += 1
		if others_d == 1:
			base += dsolo
	# ---------- 传奇补充表：被动光环 ----------
	# 必须按单位所属方的传奇取被动：双方带不同传奇时，不能把玩家方的
	# 「无极剑圣」防守 +2 也套到对手单位上（或反之漏掉对手的被动）。
	var lp: Dictionary = sim.legend_def_for(my_side).get("passive", {})
	if not lp.is_empty():
		# 无极剑圣：只有一名友方单位防守该战场时，该单位 [S]+N
		var sd = int(lp.get("solo_defend_might", 0))
		if sd > 0 and bool(u.get("defending", false)) and my_bf >= 0:
			var own_def = 0
			for od in sim.units:
				if int(od["side"]) == my_side \
						and sim.bf_of(int(od["col"]), int(od["row"])) == my_bf:
					own_def += 1
			if own_def == 1:
				base += sd
		# 机械公敌：你的「机械」属性单位获得 [坚守]（防守方 [S]+1）
		var btag = String(lp.get("bulwark_tag", ""))
		if btag != "" and bool(u.get("defending", false)) \
				and ((u.get("card", {}) as Dictionary).get("tags", []) as Array).has(btag):
			base += 1
		# 圣枪游侠：你的每件武装提供 [强攻]（进攻方每件已装配武装 [S]+1）
		var ga = int(lp.get("gear_assault", 0))
		if ga > 0 and bool(u.get("attacking", false)):
			var geq = 0
			for og2 in (sim.gear[my_side] as Array):
				if int((og2 as Dictionary).get("host_uid", -1)) == int(u["uid"]):
					geq += 1
			base += ga * geq
		# 无极宗师：[等级6][>] 你的单位获得 [S]+1
		if bool(lp.get("level_aura", false)) and int(sim.xp[my_side]) >= 6:
			base += 1
	# 奥洛克将军：你的 [已强化] 单位获得 [S]+N（含自身）
	# 光环源自身也必须 [已强化] 且在战场上；多个来源按最高值生效（同名不叠加）。
	if sim.is_empowered(u):
		var aem = 0
		for au3 in sim.units:
			if int(au3["side"]) == my_side and sim.is_empowered(au3) \
					and sim.bf_of(int(au3["col"]), int(au3["row"])) >= 0:
				aem = maxi(aem, int(sim.kw_of(au3).get("aura_empowered_ally_might", 0)))
		base += aem
	var aura_list: Array = []
	for au0 in sim.units:
		if int(au0["side"]) == my_side:
			aura_list.append(sim.eff_of(String(au0["cid"])).get("aura", {}))
	for pc0 in (sim.rad_persistent[my_side] as Array):
		aura_list.append(sim.RAD_EXT.ALL.get(String(pc0), {}).get("aura", {}))
	for av0 in aura_list:
		var ae: Dictionary = av0 as Dictionary
		var v_two = int(ae.get("might_if_two_allies_here", 0))
		if v_two > 0 and my_bf >= 0:
			var cnt2 = 0
			for ou0 in sim.units:
				if int(ou0["uid"]) != int(u["uid"]) and int(ou0["side"]) == my_side \
						and sim.bf_of(int(ou0["col"]), int(ou0["row"])) == my_bf:
					cnt2 += 1
			for og0 in (sim.gear[my_side] as Array):
				if int((og0 as Dictionary).get("bf", -1)) == my_bf:
					cnt2 += 1
			if cnt2 >= 2:
				base += v_two
		var v_ex = int(ae.get("might_per_exhausted_ally", 0))
		if v_ex > 0:
			var ecnt = 0
			for ou1 in sim.units:
				if int(ou1["uid"]) != int(u["uid"]) and int(ou1["side"]) == my_side \
						and bool(ou1.get("exhausted", false)):
					ecnt += 1
			base += v_ex * ecnt
		var v_gain = int(ae.get("might_per_gain_ally_here", 0))
		if v_gain > 0 and my_bf >= 0:
			var gcnt = 0
			for ou2 in sim.units:
				if int(ou2["side"]) == my_side and int(ou2.get("gain", 0)) > 0 \
						and sim.bf_of(int(ou2["col"]), int(ou2["row"])) == my_bf:
					gcnt += 1
			base += v_gain * gcnt
		var v_dep = int(ae.get("might_if_deploy_gear_here", 0))
		if v_dep > 0 and my_bf >= 0:
			for og1 in (sim.gear[my_side] as Array):
				if bool((og1 as Dictionary).get("deployed", false)) \
						and int((og1 as Dictionary).get("bf", -1)) == my_bf:
					base += v_dep
					break
	return base




static func gear_aura_might(sim: Variant, s: int) -> int:
	var total = 0
	for g in (sim.gear[s] as Array):
		var kw: Variant = sim.gear_kw(g)
		total += int(kw.get("aura_might_plus", 0))
	return total




static func gear_eff_sum(sim: Variant, s: int, key: String) -> int:
	var total = 0
	for g in (sim.gear[s] as Array):
		var v: Variant = sim.gear_eff_of(g).get(key, 0)
		if v is bool:
			total += 1 if bool(v) else 0
		elif v is int or v is float:
			total += int(v)
	return total




static func deployed_gear_sum(sim: Variant, s: int, bf: int, key: String) -> int:
	if bf < 0 or bf >= sim.deployed.size():
		return 0
	var total = 0
	for g in (sim.deployed[bf] as Array):
		if int((g as Dictionary).get("side", -1)) != s:
			continue
		var v: Variant = (g as Dictionary).get("cid", "")
		var eff: Dictionary = sim.eff_of(String(v))
		var val: Variant = eff.get(key, 0)
		if val is bool:
			total += 1 if bool(val) else 0
		elif val is int or val is float:
			total += int(val)
	return total




static func eff_might_display(sim: Variant, u: Dictionary) -> int:
	return sim._eff_might(u)




static func apply_on_play(sim: Variant, s: int, c: Dictionary, uid: int = -1, ops_only: bool = false,
		earlier_snap: bool = false, paid_snap: bool = false,
		src_gear_uid: int = -1) -> void:
	sim.EFFECT_RUNTIME.apply_on_play(sim, s, c, uid, ops_only, earlier_snap, paid_snap, src_gear_uid)




static func _spell_name_banned_for(sim: Variant, s: int, cid: String) -> bool:
	var nm: Variant = String(sim.spell_ban_name[s])
	if nm == "" or sim.card_name(cid) != nm:
		return false
	for u in sim.units:
		if int(u["side"]) == 1 - s and sim.bf_of(int(u["col"]), int(u["row"])) >= 0 \
				and bool(sim.eff_of(String(u["cid"])).get("declare_spell_ban", false)):
			return true
	return false




static func _queue_discard(sim: Variant, s: int, cid: String, count: int, then_draw: int = 0,
		src_label: String = "") -> void:
	var hand: Array = sim.ps[s]["hand"]
	var need: int = mini(count, hand.size())
	var src_txt = src_label if src_label != "" else "打出「%s」" % sim.card_name(cid)
	if need <= 0:
		sim.log_line("%s %s：需弃 %d 张但手牌为空，跳过" % [sim.side_name(s), src_txt, count], "sys")
		return
	sim.pending_discard = {"side": s, "count": need, "cid": cid, "then_draw": then_draw}
	sim.log_line("%s %s触发：需弃置 %d 张手牌%s" % [
		sim.side_name(s), src_txt, need,
		"（弃完抽 %d 张）" % then_draw if then_draw > 0 else ""], "sys")




static func _auto_discard(sim: Variant, s: int, n: int) -> void:
	if n <= 0:
		return
	var hand: Array = sim.ps[s]["hand"]
	var k = mini(n, hand.size())
	for i in range(k):
		var cid = String(hand.pop_front())
		if sim.eff_of(cid).get("discard_to_play", false):
			sim.offer_alt_play(s, cid)
		else:
			sim._trash_add(s, cid)
			sim._on_card_discarded(s, cid)
	sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + k
	if k > 0:
		sim.cue_fired.emit("card_discard", {"count": k, "side": s})
		sim.log_line("%s 自动弃置 %d 张" % [sim.side_name(s), k], "sys")
		sim._trigger_discard_ready_buff(s)




static func resolve_discard(sim: Variant, s: int, indices: Array) -> void:
	if sim.pending_discard.is_empty() or int(sim.pending_discard.get("side", -1)) != s:
		return
	var p: Dictionary = sim.ps[s]
	var hand: Array = p["hand"]
	var need: int = int(sim.pending_discard.get("count", 0))
	var picked: Array = []
	for i in indices:
		var k = int(i)
		if k >= 0 and k < hand.size() and not picked.has(k):
			picked.append(k)
	picked.sort()
	picked.reverse()
	var removed: Array = []
	for k in picked:
		removed.append(String(hand[k]))
		hand.remove_at(k)
	# 选的不够（取消/选少）：把剩余差额从手牌头部补齐，保证弃够数量
	var extra = need - removed.size()
	while extra > 0 and not hand.is_empty():
		removed.append(String(hand[0]))
		hand.remove_at(0)
		extra -= 1
	for cid in removed:
		# 嚼火者手雷：被弃置时可支付 [C] 改为打出到场上（人类挂起选择 / AI 自动）
		if sim.eff_of(cid).get("discard_to_play", false):
			sim.offer_alt_play(s, cid)
		else:
			sim._trash_add(s, cid)
			sim._on_card_discarded(s, cid)
	# 逐张路径可能已经弃过一部分（保留在 pending_discard.removed）：
	# 收尾要带上，否则彗的类型分支 / 战报会漏掉前面弃的牌。
	var all_removed: Array = (sim.pending_discard.get("removed", []) as Array).duplicate()
	all_removed.append_array(removed)
	sim._finish_pending_discard(s, all_removed)




static func _finish_pending_discard(sim: Variant, s: int, removed: Array) -> void:
	sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + removed.size()
	if not removed.is_empty():
		sim.cue_fired.emit("card_discard", {"count": removed.size(), "side": s})
	# UNL 第 17 批 彗：移动触发的弃牌 → 按被弃卡牌类型分支结算
	if not sim.pending_discard.is_empty() and int(sim.pending_discard.get("comet_uid", -1)) >= 0:
		var comet_uid17: Variant = int(sim.pending_discard["comet_uid"])
		sim.pending_discard = {}
		sim._comet_resolve_discard(s, removed, comet_uid17)
	if not removed.is_empty():
		sim._trigger_discard_ready_buff(s)
	var td: Variant = int(sim.pending_discard.get("then_draw", 0))
	var tc: Variant = int(sim.pending_discard.get("then_channel", 0))
	sim.pending_discard = {}
	if removed.is_empty():
		sim.log_line("%s 弃牌：无牌可弃", "sys")
	else:
		var names = ""
		for x in removed:
			if names != "":
				names += "、"
			names += sim.card_name(x)
		sim.log_line("%s 弃置 %d 张：%s" % [sim.side_name(s), removed.size(), names], "good")
	if td > 0:
		sim.draw_cards(s, td)
		sim.log_line("%s 弃牌后抽 %d 张" % [sim.side_name(s), td], "good")
	# 破败修道院：弃牌是发动费用，弃完才召出休眠符文。
	if tc > 0:
		sim.channel_exhausted_rune(s, tc)
		sim.log_line("  「破败修道院」：弃牌完成 → 召出 %d 枚休眠符文" % tc, "good")
	# 妖姬：弃牌（费用）完成 → 这时才把「变复制体」压入结算链。
	if not sim._pending_mirror.is_empty():
		sim._finish_mirror_copy(int(sim._pending_mirror.get("side", 0)))
	# 弃牌若来自结算链上项目的效果，弃完才能继续 340 收尾（158.3）。
	sim._chain_tick()
	sim.changed.emit()




static func discard_one_pending(sim: Variant, s: int, hi: int) -> bool:
	if sim.pending_discard.is_empty() or int(sim.pending_discard.get("side", -1)) != s:
		return false
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var need: Variant = int(sim.pending_discard.get("count", 0))
	if need <= 0:
		return false
	var cid = String(hand[hi])
	hand.remove_at(hi)
	if sim.eff_of(cid).get("discard_to_play", false):
		sim.offer_alt_play(s, cid)
	else:
		sim._trash_add(s, cid)
	var removed: Array = sim.pending_discard.get("removed", []) as Array
	removed.append(cid)
	sim.pending_discard["removed"] = removed
	sim.pending_discard["count"] = need - 1
	if need - 1 > 0:
		sim.changed.emit()
		return true
	sim._finish_pending_discard(s, removed)
	return true




static func ai_discard_value(sim: Variant, s: int, cid: String) -> float:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return 0.0
	var v: Variant = sim.DeckAI.effect_bias(sim, s, cid) * 3.0
	match sim.primary_type(c):
		sim.CT_UNIT:
			v += float(int(c.get("might", 0))) / float(maxi(1, sim.unit_energy_cost(s, cid)))
		sim.CT_GEAR:
			v += 0.8
		_:
			v += 0.5
	if sim.play_block_reason(s, cid) == "":
		v += 0.6
	# 卡组档案 / 主牌构成（DeckAI）：核心牌与这套牌的赢法类型先留。
	v += sim.DeckAI.discard_bias(sim, s, cid)
	if bool(sim.eff_of(cid).get("discard_to_play", false)):
		v += 10.0
	return v




static func auto_resolve_discard(sim: Variant, s: int) -> void:
	if sim.pending_discard.is_empty() or int(sim.pending_discard.get("side", -1)) != s:
		return
	var p: Dictionary = sim.ps[s]
	var hand: Array = p["hand"]
	var need: int = int(sim.pending_discard.get("count", 0))
	# 彗移动触发的弃牌：彗已在战场上、手里有单位 → 优先弃单位换 +3[S]
	# （2026-12-04 维护者：彗可以靠驭风而行/控潮者多次移动叠战力）。
	var comet_uid: Variant = int(sim.pending_discard.get("comet_uid", -1))
	if need == 1 and comet_uid >= 0:
		var cu: Variant = sim.unit_by_id(comet_uid)
		if not cu.is_empty() \
				and sim.bf_of(int(cu["col"]), int(cu["row"])) >= 0:
			var pick_u = -1
			var pick_uv = 1e9
			for i in range(hand.size()):
				if not sim._is_unit_card(String(hand[i])):
					continue
				var uv: Variant = sim.ai_discard_value(s, String(hand[i]))
				if uv < pick_uv:
					pick_uv = uv
					pick_u = i
			if pick_u >= 0:
				sim.resolve_discard(s, [pick_u])
				return
	var order: Array = []
	for i in range(hand.size()):
		order.append({"i": i, "v": sim.ai_discard_value(s, String(hand[i]))})
	order.sort_custom(func(a, b): return float(a["v"]) < float(b["v"]))
	var idx: Array = []
	for x in order.slice(0, need):
		idx.append(int(x["i"]))
	sim.resolve_discard(s, idx)


