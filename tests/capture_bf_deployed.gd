extends SceneTree
## 战场 [部署] 装备布局截图：两处战场各挂我方/敌方部署装备，检查相对战场的位置。
## godot --path . --script res://tests/capture_bf_deployed.gd
## 产出：build/bf_deployed.png（整屏）/ build/bf_deployed_crop.png（战场带放大）

const DEPLOY_CIDS := ["rad-106-167", "ven-054-166", "sfd-133-221"]


func _snap(name: String, n: Node) -> void:
	for i in range(6):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://build/%s.png" % name)
	print("SNAP %s size=%s" % [name, str(img.get_size())])


func _crop(name: String, r: Rect2i, scale: int) -> void:
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var sub := img.get_region(r)
	sub.resize(r.size.x * scale, r.size.y * scale, Image.INTERPOLATE_NEAREST)
	sub.save_png("res://build/%s.png" % name)
	print("CROP %s %s" % [name, str(r)])


func _deploy(sim, side: int, bf: int, cid: String, uid: int) -> void:
	var g := {"uid": uid, "cid": cid, "side": side, "host_uid": -1,
		"empowered": 0, "exhausted": false, "card": sim.cards[cid],
		"deploy": true, "deployed": true, "bf": bf, "fleeting": false}
	(sim.deployed[bf] as Array).append(g)
	(sim.gear[side] as Array).append(g)


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	battle._skip_mulligan()
	await process_frame
	var sim = battle.sim
	sim.mode = "hotseat"
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	var uid := 900
	for bf in range(2):
		_deploy(sim, 0, bf, DEPLOY_CIDS[0], uid)
		_deploy(sim, 1, bf, DEPLOY_CIDS[1], uid + 1)
		uid += 2
	# 多件同侧：检查叠放
	_deploy(sim, 0, 0, DEPLOY_CIDS[2], uid)
	_deploy(sim, 0, 0, DEPLOY_CIDS[1], uid + 1)
	# 战场单位（验证装备列不压单位行）
	for i in range(2):
		sim.units.append({"uid": 800 + i, "cid": DEPLOY_CIDS[0], "side": i,
			"col": 1 if i == 1 else 5, "row": sim.BF_ROW, "exhausted": false,
			"damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
			"card": sim.cards[DEPLOY_CIDS[0]], "empowered": 0})
	sim.recompute_control()
	battle.render()
	# 待命卡（验证与内侧装备列不打架）：render() 会重算待命区，放在其后注入再重绘战场。
	sim.ambush = [["rad-106-167"], ["ven-054-166"]]
	sim.ambush_loc = [["bf0"], ["bf1"]]
	battle._render_bf_zone(0)
	battle._render_bf_zone(1)
	print("INFO ambush=%s loc=%s" % [str(sim.ambush), str(sim.ambush_loc)])
	for bf in range(2):
		var z: Control = battle.bf_boxes[bf]
		var kinds: Array = []
		for ch in z.get_children():
			if ch.has_meta("deployed_gear"):
				kinds.append("gear%d@%.0f,%.0f" % [int(ch.get_meta("deployed_side")),
					ch.position.x, ch.position.y])
			elif ch.has_meta("ambush_viewed"):
				kinds.append("ambush@%.0f,%.0f" % [ch.position.x, ch.position.y])
		print("INFO bf%d zsize=%s children=%s" % [bf, str(z.size), str(kinds)])
	await _snap("bf_deployed", root)
	await _crop("bf_deployed_crop", Rect2i(190, 240, 1330, 400), 1)
	print("DONE")
	quit()