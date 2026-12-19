extends "res://tests/EffectTestBase.gd"
## 阿兹尔传奇「沙漠皇帝」(sfd-197/247) 回归（2026-11-26）：
##   1. [T]：支付 [1] + 横置传奇 → 到基地打出一名 2[S]「黄沙士兵」；本回合未打出装备不可用。
##   2. 被动：你打出的「黄沙士兵」获得 [百炼] —— 覆盖传奇 [T] / 沙兵现身 / 点沙成兵等所有打出路径。
##   3. [百炼] 是「可以选择」：人类弹「装哪件武装 / 不装配」，可选已贴附在别的单位上的武装；
##      AI / 无头仍自动选一件收益最高的。
## godot --headless --path . --script res://tests/verify_azir_legend.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")



func mk(legend_name: String = "沙漠皇帝") -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("SFD"), 424242)
	s.legend = {"id": "sfd-197-221", "name": legend_name, "description": ""}
	s.legend_effect = ""
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.ui_reactions = true
	s.mode = "hotseat"
	return s


func add_gear(sim: Variant, side: int, cid: String, host: int = -1) -> Dictionary:
	var g: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"exhausted": false, "empowered": 0, "host_uid": host,
		"card": sim.cards.get(cid, {})}
	sim.uid_seq += 1
	(sim.gear[side] as Array).append(g)
	return g


func add_unit(sim: Variant, cid: String, side: int, col: int, row: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func tokens_named(sim: Variant, side: int, nm: String) -> Array:
	var out: Array = []
	for u in sim.units:
		if int(u["side"]) != side:
			continue
		if String((u.get("card", {}) as Dictionary).get("name", "")) == nm:
			out.append(u)
	return out


func pick_action_index(acts: Array, typ: String, gear_uid: int = -1) -> int:
	for i in range(acts.size()):
		var a: Dictionary = acts[i]
		if String(a.get("type", "")) != typ:
			continue
		if gear_uid >= 0 and int(a.get("gear_uid", -1)) != gear_uid:
			continue
		return i
	return -1


func run() -> void:
	# ---------- A 基础：传奇 [T] 打出黄沙士兵 ----------
	var s1: Variant = mk()
	s1.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "order", "exhausted": false},
	]
	s1.equipment_played_this_turn[0] = 1
	var g1 := add_gear(s1, 0, "sfd-009-221")
	var g2 := add_gear(s1, 0, "sfd-124-221")
	check(s1.activate_legend(0), "A [T] 应能发动（本回合已打出装备）")
	s1._resolve_all_chain_now()
	var toks := tokens_named(s1, 0, "黄沙士兵")
	check(toks.size() == 1, "A 应打出一名 2[S] 黄沙士兵（实际 %d）" % toks.size())
	if not toks.is_empty():
		check(bool((toks[0] as Dictionary).get("exhausted", false)),
			"A 黄沙士兵应以休眠状态进场")
		check(int((toks[0] as Dictionary).get("card", {}).get("might", 0)) == 2,
			"A 黄沙士兵应为 2[S]")
		check(int(toks[0].get("row", -1)) == int(s1.DEPLOY[0]),
			"A 黄沙士兵应打到基地")
	check(not bool(s1.legend_ready[0]), "A [T] 用后传奇应休眠")
	check(s1.legend_t_block_reason(0) != "", "A 传奇已休眠 → [T] 不可再用")

	# ---------- B 人类 [百炼]：弹选择，可选第二件，也可选「不装配」 ----------
	check(String(s1.pending_target.get("kind", "")) == "choice",
		"B 人类应被询问百炼装配")
	var opts: Array = s1.pending_target.get("options", [])
	check(opts.size() == 3, "B 应列出 2 件武装 + 不装配（实际 %d）" % opts.size())
	check(not opts.is_empty() and String(opts[opts.size() - 1]) == "不装配", "B 最后一项应是「不装配」")
	var acts: Array = s1.pending_target.get("option_actions", [])
	var pick_g2 := pick_action_index(acts, "weaponmaster_pick", int(g2["uid"]))
	check(pick_g2 >= 0, "B 第二件武装应可被选")
	if pick_g2 >= 0:
		s1.resolve_target_index(0, pick_g2)
	var tok_uid := int((toks[0] as Dictionary)["uid"]) if not toks.is_empty() else -1
	check(int(g2["host_uid"]) == tok_uid, "B 应装配玩家选择的第二件武装")
	check(int(g1["host_uid"]) == -1, "B 未被选中的第一件应保持未装配")

	# ---------- B2 AI / 无头：自动装配 ----------
	var s1b: Variant = mk()
	s1b.ui_reactions = false
	s1b.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "order", "exhausted": false},
	]
	s1b.equipment_played_this_turn[0] = 1
	var g1b := add_gear(s1b, 0, "sfd-009-221")
	s1b.activate_legend(0)
	var toksb := tokens_named(s1b, 0, "黄沙士兵")
	check(toksb.size() == 1 \
			and int(g1b["host_uid"]) == int((toksb[0] as Dictionary)["uid"]),
		"B2 AI/无头路径应自动装配")

	# ---------- B3 未打出装备时 [T] 不可用 ----------
	var s1c: Variant = mk()
	s1c.ui_reactions = false
	s1c.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "order", "exhausted": false},
	]
	check(not s1c.activate_legend(0), "B3 本回合未打出装备 → [T] 不可用")
	# 只打出普通装备（非 [武装] 标签，如暴怒之印）也不满足条件。
	var s1d: Variant = mk()
	s1d.ui_reactions = false
	s1d.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "order", "exhausted": false},
	]
	s1d.gear_played_this_turn[0] = 1
	check(not s1d.activate_legend(0), "B3 只打出普通装备 ≠ 打出武装 → [T] 不可用")

	# ---------- C 沙兵现身：2 名沙兵各触发一次百炼（依次确认） ----------
	var s2: Variant = mk()
	add_gear(s2, 0, "sfd-009-221")
	var g2b := add_gear(s2, 0, "sfd-124-221")
	s2.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "order", "exhausted": false},
	]
	s2._apply_spell(0, "sfd-198-221")
	check(tokens_named(s2, 0, "黄沙士兵").size() == 2, "C 沙兵现身应打出 2 名沙兵")
	# FAQ 93：第二段「然后进行一次」是新的内嵌触发，先推链到「唤醒几名」待决。
	var c_guard := 0
	while c_guard < 20 and s2.pending_target.is_empty() \
			and (not s2.spell_chain.is_empty() or not s2.deferred_trigger_items.is_empty()):
		c_guard += 1
		if not s2.pending_counter.is_empty():
			s2.decline_counter(int(s2.pending_counter.get("actor", -1)))
		else:
			s2._flush_deferred_triggers()
			if not s2.spell_chain.is_empty():
				s2._resolve_all_chain_now()
	# 先结算「唤醒几名」，再依次结算两次百炼。
	if String(s2.pending_target.get("kind", "")) == "choice":
		s2.resolve_target_index(0, 0)
	if s2.pending_target.is_empty():
		s2._process_weaponmaster_queue()
	var prompts := 0
	while not s2.pending_target.is_empty() and prompts < 4:
		prompts += 1
		var c_acts: Array = s2.pending_target.get("option_actions", [])
		var c_pick := pick_action_index(c_acts, "weaponmaster_pick", int(g2b["uid"]))
		if c_pick < 0:
			c_pick = c_acts.size() - 1
		s2.resolve_target_index(0, c_pick)
	check(prompts == 2, "C 沙兵现身的两名沙兵都应触发百炼（实际 %d 次）" % prompts)

	# ---------- D 点沙成兵（法术）也触发 ----------
	var s3: Variant = mk()
	add_gear(s3, 0, "sfd-009-221")
	s3.ps[0]["rune_field"] = [{"domain": "calm", "exhausted": false}]
	s3._apply_spell(0, "sfd-031-221")
	check(String(s3.pending_target.get("kind", "")) == "choice",
		"D 点沙成兵打出的沙兵应触发百炼确认")

	# ---------- E 包括已经装配的武装：可以把别的单位身上的武装吸过来 ----------
	var s4: Variant = mk()
	s4.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "order", "exhausted": false},
	]
	s4.equipment_played_this_turn[0] = 1
	var host := add_unit(s4, "sfd-002-221", 0, 1, int(s4.DEPLOY[0]))
	var g4 := add_gear(s4, 0, "sfd-009-221", int(host["uid"]))
	s4.activate_legend(0)
	s4._resolve_all_chain_now()
	var tok4 := tokens_named(s4, 0, "黄沙士兵")
	var acts4: Array = s4.pending_target.get("option_actions", [])
	var pick4 := pick_action_index(acts4, "weaponmaster_pick", int(g4["uid"]))
	check(pick4 >= 0, "E 已贴附的武装应出现在百炼候选里")
	if pick4 >= 0:
		s4.resolve_target_index(0, pick4)
		check(int(g4["host_uid"]) == int((tok4[0] as Dictionary)["uid"]),
			"E 百炼应能把别的单位身上的武装吸到沙兵身上")

	# ---------- F 普通 [百炼] 单位：人类打出同样询问 ----------
	var s5: Variant = mk("测试传奇")
	add_gear(s5, 0, "sfd-009-221")
	var wm_u := add_unit(s5, "sfd-002-221", 0, 1, int(s5.DEPLOY[0]))
	s5.apply_on_play(0, s5.cards["sfd-002-221"], int(wm_u["uid"]))
	s5._resolve_all_chain_now()
	check(String(s5.pending_target.get("kind", "")) == "choice",
		"F 普通百炼单位人类打出也应弹装配确认")

	# ---------- G 非阿兹尔传奇：沙兵没有百炼 ----------
	var s6: Variant = mk("测试传奇")
	add_gear(s6, 0, "sfd-009-221")
	s6._spawn_token(0, 2, "黄沙士兵")
	check(s6.pending_target.is_empty() \
			and int((s6.gear[0][0] as Dictionary).get("host_uid", -1)) == -1,
		"G 非阿兹尔传奇下沙兵不应有百炼")

	print("AZIR_LEGEND pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(0 if fails.is_empty() else 1)