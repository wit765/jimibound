extends SceneTree
## 视觉验收：符文堆叠厚度 + 回合召出飞牌动画。
## 用法：godot --path . --script res://tests/capture_rune_channel.gd
## 产出：proto/_rune_stack_before.png / _rune_channel_mid.png / _rune_channel_after.png
##       proto/_rune_zone_before.png / _rune_zone_mid.png（符文区 3 倍放大裁切）

const BATTLE := preload("res://scenes/Battle.tscn")

var inst: Control


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _snap(p: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(p)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), p])


## 符文资源区放大裁切：一眼看清堆叠层数、卡背错位与飞牌轨迹。
func _snap_zone(p: String) -> void:
	var img: Image = root.get_texture().get_image()
	var r := Rect2i(6, 700, 220, 372)
	var crop := img.get_region(r)
	crop.resize(crop.get_width() * 3, crop.get_height() * 3, Image.INTERPOLATE_NEAREST)
	var err := crop.save_png(p)
	print("CAPTURE_ZONE err=%d size=%s path=%s" % [err, str(crop.get_size()), p])


func _init() -> void:
	inst = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	await _frames(8)
	inst._skip_mulligan()
	await _frames(6)
	# 起手已经召出过一轮符文，此时堆的厚度就是「剩余越多越厚」的真实档位。
	# 先等开局那次 channel 的飞牌跑完，否则「before」会拍到一半的动画。
	await create_timer(0.9).timeout
	var deck: Array = inst.sim.ps[0]["rune_deck"]
	var field: Array = inst.sim.ps[0]["rune_field"]
	print("INFO before field=%d deck=%d layers=%d" % [
		field.size(), deck.size(), _visible_layers()])
	_snap("res://proto/_rune_stack_before.png")
	_snap_zone("res://proto/_rune_zone_before.png")

	# 模拟「回合开始召出 2 枚符文」
	inst.sim.channel_runes(0, 2)
	inst.render()
	await create_timer(0.40).timeout
	print("INFO mid field=%d deck=%d fx_children=%d fx_count=%d" % [
		(inst.sim.ps[0]["rune_field"] as Array).size(),
		(inst.sim.ps[0]["rune_deck"] as Array).size(),
		inst.rune_fx_layer.get_child_count(), inst.rune_channel_fx_count])
	_snap("res://proto/_rune_channel_mid.png")
	_snap_zone("res://proto/_rune_zone_mid.png")

	await create_timer(1.1).timeout
	print("INFO after field=%d deck=%d fx_children=%d layers=%d" % [
		(inst.sim.ps[0]["rune_field"] as Array).size(),
		(inst.sim.ps[0]["rune_deck"] as Array).size(),
		inst.rune_fx_layer.get_child_count(), _visible_layers()])
	_snap("res://proto/_rune_channel_after.png")
	_snap_zone("res://proto/_rune_zone_after.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)


func _visible_layers() -> int:
	var n := 0
	for l in inst.rune_pile_layers:
		if (l as TextureRect).visible:
			n += 1
	return n
