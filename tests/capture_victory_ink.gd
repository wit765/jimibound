extends SceneTree
## 胜利特效「水墨圣光·墨蚀」专项截图：关掉奥义演出，让弹窗与水墨特效同时起手，
## 按时间轴抓帧（约 60fps 折算）。
##   Godot --path . --script res://tests/capture_victory_ink.gd
const AppState := preload("res://scripts/AppState.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")

var _f := 0


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame
	_f += n


func _snap(name: String) -> void:
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://proto/_ink_%s.png" % name)
	print("SNAP %s  t=%.2fs" % [name, float(_f) / 60.0])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await process_frame

	AppState.pool_id = "UNL"
	AppState.mode = "AI"

	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	var timer: Variant = battle.get("ai_timer")
	if timer != null:
		timer.stop()
	battle._skip_mulligan()
	await process_frame
	# 必须在 BattleScreen._ready 之后设：它会 load_settings() 覆盖静态默认值。
	AppState.victory_cine = false
	AppState.victory_fx = true
	AppState.victory_fx_style = AppState.VICTORY_FX_INK

	battle.sim.ps[0]["score"] = 8
	battle.sim.ps[1]["score"] = 1
	battle.sim.stat_side[0] = {"showdowns": 2, "holds": 3, "conquers": 5, "legend_draws": 0}
	battle.sim.stat_side[1] = {"showdowns": 2, "holds": 1, "conquers": 0, "legend_draws": 0}
	battle._on_finished(0)
	await process_frame
	var fx: Node2D = battle.victory_fx_layer
	if fx == null:
		print("NO FX LAYER")
		quit(1)
		return
	# 时间轴直接拨到目标时刻再抓帧：不依赖真实帧率，采样点稳定。
	var marks := [
		["a_spread1", 0.10], ["b_spread2", 0.25], ["c_spread3", 0.40],
		["d_full", 0.60], ["e_gild", 1.35], ["f_erode", 1.95], ["g_fade", 2.55],
	]
	for m in marks:
		fx.debug_seek(float(m[1]))
		for ch in fx.get_children():
			if ch.has_method("debug_seek"):
				ch.debug_seek(float(m[1]))
		await process_frame
		await _snap(String(m[0]))
	print("DONE")
	quit()