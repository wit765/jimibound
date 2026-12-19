extends SceneTree
## 控潮者上链链项结构诊断：确认触发式技能链项里 src_uid / target_uid 是否存在。
## godot --headless --path . --script res://tests/diag_tideturner_chain.gd

func runes_for(sim, cid) -> Array:
	var c = sim.cards[cid]
	var e = int(c.get("energy", 0))
	var pw = int(c.get("power", 0))
	var pd = String(c.get("power_domain", ""))
	var arr := []
	for i in range(maxi(e, 1)):
		arr.append({"domain": "fury", "exhausted": false})
	for i in range(pw):
		arr.append({"domain": pd if pd != "" else "chaos", "exhausted": false})
	return arr


func _init() -> void:
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.play_ban = [false, false]
	sim.pending_target = {}
	sim.pending_discard = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	# 一个已移动的战场友方（换位目标），完全照搬 verify_tideturner T1
	var ally = {"uid": sim.uid_seq, "cid": "ogn-001-298", "side": 0, "col": 2, "row": 5,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": sim.cards["ogn-001-298"]}
	sim.uid_seq += 1
	sim.units.append(ally)
	sim.place_unit(ally, "bf0")   # 移动过 → loc="bf0"
	sim.recompute_control()
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	var ok = sim.play_card(0, 2, false, 5)
	print("PLAY ok=%s ui_reactions=%s" % [str(ok), str(sim.ui_reactions)])
	print("PENDING kind=%s src_uid=%s" % [
		String(sim.pending_target.get("kind", "")), str(sim.pending_target.get("src_uid", -1))])
	if String(sim.pending_target.get("kind", "")) == "swap_preconfirm":
		sim.resolve_target(0, int(ally["uid"]))
	print("CHAIN depth=%d" % sim.spell_chain.size())
	for it in sim.spell_chain:
		var d: Dictionary = it
		print("  ITEM cid=%s trigger=%s side=%s top.src_uid=%s top.target_uid=%s payload=%s" % [
			String(d.get("cid", "")), str(d.get("trigger", false)), str(d.get("side", -1)),
			str(d.get("src_uid", "<none>")), str(d.get("target_uid", "<none>")),
			str(d.get("payload", {}))])
	root.remove_child(inst)
	inst.free()
	quit()
