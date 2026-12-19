extends SceneTree
## 星辉特效实机渲染验证：带窗口跑（无界面拿不到视口纹理）。
## 产出三张图：
##   reports/starfx_kinds.png  —— 7 种特效各自定格在峰值帧，验证着色器真的画出来了
##   reports/starfx_rune.png   —— 符文激活用官方符能图标（验证没被洗成单色剪影）
##   reports/starfx_battle.png —— 真实对战画面（验证背景主题 + 战场环境循环 + 接线）

const StarFx := preload("res://scripts/StarFx.gd")
const AppState := preload("res://scripts/AppState.gd")

const GOLD := Color(0.941, 0.780, 0.380)
const CYAN := Color(0.310, 0.890, 0.816)


func _init() -> void:
	root.size = Vector2i(1920, 1080)
	await process_frame
	await process_frame

	# ---------- 图 1：7 种特效定格 ----------
	var stage := Control.new()
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(stage)
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.07, 0.12)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.add_child(bg)

	var rune_tex: Texture2D = load("res://assets/ui/runes/rune_fury.png")
	var amb_tex: Texture2D = load("res://assets/ui/anim/bf_ambient_ogn284_v1.png")
	var kinds := [
		[StarFx.Kind.SCORE_PULSE, null, 0.5, "SCORE_PULSE"],
		[StarFx.Kind.RUNE_ACTIVATE, rune_tex, 0.5, "RUNE_ACTIVATE"],
		[StarFx.Kind.HIT_SLASH, null, 0.5, "HIT_SLASH"],
		[StarFx.Kind.HIT_BLUNT, null, 0.5, "HIT_BLUNT"],
		[StarFx.Kind.HIT_PIERCE, null, 0.5, "HIT_PIERCE"],
		[StarFx.Kind.CHAIN_LINK, null, 0.5, "CHAIN_LINK"],
		[StarFx.Kind.AMBIENT, amb_tex, 0.72, "AMBIENT"],
	]
	var nodes: Array = []
	var x := 150.0
	for k in kinds:
		var fx := StarFx.new()
		fx.kind = k[0]
		fx.size = Vector2(250, 250)
		fx.glyph = k[1]
		fx.glyph_ratio = k[2]
		fx.position = Vector2(x, 300.0)
		stage.add_child(fx)
		nodes.append([fx, k[0]])
		x += 265.0
	await process_frame
	await process_frame
	# 定格到各自动画峰值附近（AMBIENT 取相位 0.25）
	for it in nodes:
		var fx: StarFx = it[0]
		var d: float = fx.duration()
		fx.set_process(false)
		if it[1] == StarFx.Kind.AMBIENT:
			fx.debug_seek(d * 0.25)
		elif it[1] == StarFx.Kind.RUNE_ACTIVATE:
			fx.debug_seek(d * 0.22)
		else:
			fx.debug_seek(d * 0.32)
	for i in range(4):
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://reports/starfx_kinds.png")
	print("SAVED starfx_kinds")

	# ---------- 图 2：六领域符文激活对比 ----------
	for it in nodes:
		if is_instance_valid(it[0]):
			it[0].queue_free()
	await process_frame
	var doms := ["fury", "calm", "mind", "body", "chaos", "order"]
	var dn: Array = []
	x = 200.0
	for d in doms:
		var tex: Texture2D = load("res://assets/ui/runes/rune_%s.png" % d)
		var fx := StarFx.new()
		fx.kind = StarFx.Kind.RUNE_ACTIVATE
		fx.size = Vector2(260, 260)
		fx.glyph = tex
		fx.glyph_ratio = 0.5
		fx.color = Color(0.85, 0.28, 0.24)
		fx.position = Vector2(x, 420.0)
		stage.add_child(fx)
		dn.append(fx)
		x += 300.0
	await process_frame
	await process_frame
	for fx in dn:
		fx.set_process(false)
		fx.debug_seek(fx.duration() * 0.22)
	for i in range(4):
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://reports/starfx_rune.png")
	print("SAVED starfx_rune")

	# ---------- 图 3：真实对战 ----------
	for fx in dn:
		if is_instance_valid(fx):
			fx.queue_free()
	stage.queue_free()
	await process_frame
	await process_frame

	AppState.pool_id = "ALL"
	AppState.mode = "AI"
	AppState.use_custom = false
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	for i in range(8):
		await process_frame
	battle._skip_mulligan()
	for i in range(6):
		await process_frame
	var sim = battle.sim
	for turn in range(3):
		for side in [0, 1]:
			if sim.winner != -1:
				break
			sim.side = side
			sim.start_turn(side)
			for a in range(10):
				if sim.winner != -1:
					break
				var act: Dictionary = sim.plan_action(side)
				if String(act.get("type", "")) == "end":
					break
				sim.apply_action(act)
				battle.render()
				for i in range(3):
					await process_frame
					if side == 1 or int(sim.side) == 1:
						sim._auto_resolve_pending()
					if sim.side == 0 and not sim.pending_counter.is_empty() \
							and int(sim.pending_counter.get("actor", -1)) == 0:
						sim.decline_counter(0)
			battle._end_turn_pressed()
			for i in range(4):
				await process_frame
	for r2 in range(6):
		if not battle.fx_open and sim.fx_pending() == 0:
			break
		battle._fx_confirm()
		for i in range(2):
			await process_frame
	battle.render()
	for i in range(12):
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://reports/starfx_battle.png")
	print("SAVED starfx_battle")
	quit(0)
