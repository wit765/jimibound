extends SceneTree
## StarFx 冒烟测试：无界面直接实例化全部 kind，逐帧推进 + debug_seek，
## 抓 GDScript 层的错误（着色器编译在 dummy 渲染器下不发生，这里验不到）。
## 目的：确认 6 种特效 + 环境循环的代码路径都能跑通，不空引用、不越界。

const StarFx := preload("res://scripts/StarFx.gd")


func _init() -> void:
	var rune_tex: Texture2D = load("res://assets/ui/runes/rune_fury.png")
	var amb_tex: Texture2D = load("res://assets/ui/anim/bf_ambient_ogn284_v1.png")
	print("rune_tex=", rune_tex, " amb_tex=", amb_tex)
	if rune_tex == null or amb_tex == null:
		print("FAIL: 贴图加载失败")
		quit(1)
		return

	var kinds := [
		[StarFx.Kind.SCORE_PULSE, null, "SCORE_PULSE"],
		[StarFx.Kind.RUNE_ACTIVATE, rune_tex, "RUNE_ACTIVATE"],
		[StarFx.Kind.HIT_SLASH, null, "HIT_SLASH"],
		[StarFx.Kind.HIT_BLUNT, null, "HIT_BLUNT"],
		[StarFx.Kind.HIT_PIERCE, null, "HIT_PIERCE"],
		[StarFx.Kind.CHAIN_LINK, null, "CHAIN_LINK"],
		[StarFx.Kind.AMBIENT, amb_tex, "AMBIENT"],
	]
	var fail := 0
	for k in kinds:
		var fx := StarFx.new()
		fx.kind = k[0]
		fx.size = Vector2(256, 256)
		fx.glyph = k[1]
		fx.glyph_ratio = 0.5 if k[0] == StarFx.Kind.RUNE_ACTIVATE else 0.72
		root.add_child(fx)
		# 必须等 _ready 跑完（建 _mat / 字形 Sprite2D），否则等于没验到 _ready 路径。
		await process_frame
		await process_frame
		if fx._mat == null:
			print("%-14s FAIL: _ready 未建立 _mat" % k[2])
			fail += 1
			fx.queue_free()
			continue
		# 逐帧推进整个时长（AMBIENT 只推一个周期多一点）
		var dur: float = fx.duration()
		var steps := 40
		for i in range(steps + 1):
			fx.debug_seek(dur * float(i) / float(steps))
		# 额外用 _process 真实推进，确认自毁逻辑不报错
		for i in range(8):
			fx._process(0.05)
		var alive := is_instance_valid(fx) and not fx.is_queued_for_deletion()
		var expect_alive: bool = (k[0] == StarFx.Kind.AMBIENT)
		var ok: bool = (alive == expect_alive)
		if not ok:
			fail += 1
		print("%-14s dur=%.2f 存活=%s 期望=%s %s" % [
			k[2], dur, alive, expect_alive, "OK" if ok else "FAIL"])
		if is_instance_valid(fx):
			fx.queue_free()

	print("RESULT: %s (fail=%d)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(0 if fail == 0 else 1)
