extends SceneTree
## 复现「映像」指示物渲染：legend_mirror 未复制 / 已复制 / 普通无名 token 三种形态
func _frames(n: int) -> void:
	for i in range(n): await process_frame

func add_unit(sim, cid, side, col, row, ex) -> Dictionary:
	var u = {"uid":sim.uid_seq,"cid":cid,"side":side,"col":col,"row":row,
		"exhausted":ex,"damage":0,"buff_s":0,"move_count":0,"immune":false,"card":sim.cards[cid]}
	sim.uid_seq += 1; sim.units.append(u); return u

func _init() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate(); root.add_child(inst)
	await _frames(6); inst._skip_mulligan(); await _frames(4)
	var sim = inst.sim
	sim.units.clear()
	# A1: legend_mirror 未复制（妖姬传奇直出形态）
	var m1 = add_unit(sim,"ogn-001-298",0,1,3,true)
	m1["legend_mirror"] = true
	m1["copied_from"] = ""
	(m1["card"] as Dictionary)["name"] = "映像"
	(m1["card"] as Dictionary)["might"] = 0
	# A2: legend_mirror 已复制
	var m2 = add_unit(sim,"ogn-030-298",0,3,3,true)
	m2["legend_mirror"] = true
	m2["copied_from"] = "ogn-012-298"
	# E1: 敌方普通单位
	add_unit(sim,"ogn-012-298",1,2,4,true)
	sim.recompute_control()
	inst.render(); await _frames(5)
	print("[CAP] mirror units on board: m1 uid=%d card.might=%d / m2 copied=%s" % [
		int(m1["uid"]), int((m1["card"] as Dictionary).get("might",-9)), str(m2.get("copied_from",""))])
	var img: Image = root.get_texture().get_image()
	img.save_png("res://proto/_mirror_render.png")
	print("[CAP] saved proto/_mirror_render.png")
	root.remove_child(inst); inst.free(); await process_frame; quit(0)
