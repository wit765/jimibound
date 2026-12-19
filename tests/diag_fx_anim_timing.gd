extends SceneTree
## 飞卡动画的「时机」诊断（维护者 2026-11-16 反馈）：
##   A 结算弹窗打开期间发生单位移动 → 动画必须**立即**播，不能攒到确认之后
##     （旧行为：fx_open 让 _drain_fx 直接 return，事件堆到确认后集中播放，
##      看起来就是「结算完，单位才从基地飞到战场」）。
##   B 落点实体卡的显形时机：飞卡到落点即显形，不等淡出走完（否则落点是空的，
##     观感就是「卡牌虚化一段」）。判据：恢复帧 < 动画结束帧。
##   C 打出到基地：同样有飞卡 + 落地即显形。
## 用法：godot --path . --script res://tests/diag_fx_anim_timing.gd

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _move_layer(inst) -> Control:
	for ch in inst.get_children():
		var c := ch as Control
		if c != null and c.z_index == 40 and c.get_child_count() > 0:
			return c
	return null


func _play_layer(inst) -> Control:
	for ch in inst.get_children():
		var c := ch as Control
		if c != null and c.z_index == 15 and c.get_child_count() > 0:
			return c
	return null


func _unit_cid(sim) -> String:
	var best := ""
	var best_cost := 999
	for k in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[k]
		if not ("Unit" in (c.get("types", []) as Array)):
			continue
		var ec := int(c.get("energy", 0))
		if ec < best_cost:
			best_cost = ec
			best = String(k)
	return best


func _give_runes(sim, s: int, n: int) -> void:
	for k in range(n):
		var deck: Array = sim.ps[s]["rune_deck"]
		if deck.is_empty():
			return
		var rr: Dictionary = deck.pop_back()
		rr["exhausted"] = false
		(sim.ps[s]["rune_field"] as Array).append(rr)


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "normal"
	AppState.mode = "AI"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "测试卡组"
	AppState.battlefields = DeckStore.default_battlefields(bundle, 3, "normal")
	AppState.opp_battlefields = []
	AppState.pregame_pending = false
	AppState.skip_pregame = true

	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await _wait(12)
	inst._skip_mulligan()
	await _wait(360)

	var sim = inst.sim
	sim.phase = "MAIN"
	var cid := _unit_cid(sim)
	print("INFO unit_cid=%s" % cid)

	# 造一名我方基地单位
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": 0, "col": 0, "row": 0,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": (sim.cards[cid] as Dictionary),
	}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, "base")
	var uid: int = int(u["uid"])
	inst.render()
	await process_frame
	var nb: Control = inst._find_unit_node(uid)
	print("S0 base: node=%s center=%s" % [
		nb != null, str(nb.get_global_rect().get_center()) if nb != null else "none"])
	var base_center: Vector2 = nb.get_global_rect().get_center() if nb != null else Vector2.ZERO

	# ---------- A：结算弹窗打开期间移动，动画必须立刻播 ----------
	inst.fx_open = true   # 模拟「击杀/战斗结算弹窗正在显示」
	sim.move_unit_to_loc(u, "bf0")
	inst.render()
	await process_frame
	var ml := _move_layer(inst)
	print("A: fx_open=%s move_anim=%s fx_pending=%d" % [
		str(inst.fx_open), str(ml != null), sim.fx_pending()])
	var ok_a: bool = ml != null and sim.fx_pending() == 0
	# 起飞点精度：飞卡初始位置应贴着移动前那张卡，而不是基地带中心
	var f0: Control = ml.get_child(0) if ml != null else null
	if f0 != null:
		var fly_from: Vector2 = f0.global_position + f0.size * 0.5
		print("A2: fly_from=%s card_before=%s delta=%.1f px" % [
			str(fly_from), str(base_center), fly_from.distance_to(base_center)])

	# ---------- B：落点实体卡显形时机 ----------
	var restore_frame := -1
	var end_frame := -1
	for i in range(160):
		await process_frame
		if i == 10:
			var img: Image = root.get_texture().get_image()
			print("CAPTURE proto/_move_anim_fly.png err=%d" % img.save_png("res://proto/_move_anim_fly.png"))
		var nd: Control = inst._find_unit_node(uid)
		var a: float = float(nd.modulate.a) if nd != null else -1.0
		if restore_frame < 0 and a >= 0.99:
			restore_frame = i
		if _move_layer(inst) == null:
			end_frame = i
			break
	print("B: restore_frame=%d anim_end_frame=%d gap=%d" % [
		restore_frame, end_frame, end_frame - restore_frame])
	# 恢复必须早于动画层结束（旧实现是在结束回调里才恢复，gap = 0 或负数）
	var ok_b: bool = restore_frame >= 0 and end_frame > restore_frame
	var nd_end: Control = inst._find_unit_node(uid)
	print("B2: node_alpha_end=%.2f" % (float(nd_end.modulate.a) if nd_end != null else -1.0))

	inst.fx_open = false

	# ---------- C：打出到基地（落点 = 部署行）----------
	_give_runes(sim, 0, int((sim.cards[cid] as Dictionary).get("energy", 0)) + 2)
	var hi: int = (sim.ps[0]["hand"] as Array).size()
	(sim.ps[0]["hand"] as Array).append(cid)
	sim.side = 0
	var ok_play: bool = sim.play_card(hi, 0, false)   # 不传 row → 部署行（基地带）
	var uid2 := -1
	for uu in sim.units:
		if int(uu["side"]) == 0 and String(uu["cid"]) == cid:
			uid2 = maxi(uid2, int(uu["uid"]))
	inst.render()
	await process_frame
	var pl := _play_layer(inst)
	var n2: Control = inst._find_unit_node(uid2)
	print("C: play_ok=%s play_anim=%s node_alpha=%.2f" % [
		str(ok_play), str(pl != null), (float(n2.modulate.a) if n2 != null else -1.0)])
	var ok_c: bool = ok_play and pl != null
	var restore2 := -1
	var end2 := -1
	for i in range(160):
		await process_frame
		var nn: Control = inst._find_unit_node(uid2)
		var a2: float = float(nn.modulate.a) if nn != null else -1.0
		if restore2 < 0 and a2 >= 0.99:
			restore2 = i
		if _play_layer(inst) == null:
			end2 = i
			break
	print("C2: restore_frame=%d anim_end_frame=%d" % [restore2, end2])
	var ok_c2: bool = restore2 >= 0 and end2 > restore2

	print("VERDICT A=%s B=%s C=%s C2=%s" % [
		"PASS" if ok_a else "FAIL", "PASS" if ok_b else "FAIL",
		"PASS" if ok_c else "FAIL", "PASS" if ok_c2 else "FAIL"])
	quit(0)
