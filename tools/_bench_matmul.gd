extends SceneTree
## GDScript 稠密层速度基准：判断 BC 模型能否在引擎内直接推理。
## 实测 ~15.7M MAC/s；单决策（board/state/hand/hist + 每个合法选项的 act/score）
## 约 50–60 ms，见 docs/AI.md §6 / §8.6。

func _linear(x: PackedFloat32Array, w: PackedFloat32Array, b: PackedFloat32Array,
		out_n: int, in_n: int) -> PackedFloat32Array:
	var y := PackedFloat32Array()
	y.resize(out_n)
	for o in range(out_n):
		var s := b[o]
		var base := o * in_n
		for i in range(in_n):
			s += w[base + i] * x[i]
		y[o] = s
	return y


func _init() -> void:
	var shapes := [[2037, 256], [576, 256], [320, 128], [42, 64], [300, 128], [336, 128]]
	for sh in shapes:
		var in_n: int = sh[0]
		var out_n: int = sh[1]
		var w := PackedFloat32Array()
		w.resize(out_n * in_n)
		w.fill(0.001)
		var b := PackedFloat32Array()
		b.resize(out_n)
		b.fill(0.01)
		var x := PackedFloat32Array()
		x.resize(in_n)
		x.fill(0.5)
		var rep := 20
		var t := Time.get_ticks_usec()
		for _r in range(rep):
			_linear(x, w, b, out_n, in_n)
		var us := float(Time.get_ticks_usec() - t) / float(rep)
		print("%5dx%-4d  %8.3f ms/次  %6.2f M MAC/s" % [in_n, out_n, us / 1000.0,
			float(in_n * out_n) / us])
	quit(0)