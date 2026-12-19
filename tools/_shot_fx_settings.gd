extends SceneTree
## 验收脚本：动画/特效开关 + UI 材质皮肤。
##  1) 开始页设置抽屉「显示」页截图（新增的动画与特效分区 + UI 材质行）；
##  2) 星辉皮肤 / 经典皮肤各出一张对战截图；
##  3) 门禁断言：总闸关时各特效入口不得创建任何节点 / 返回 null；总闸开时必须创建。

const AppState := preload("res://scripts/AppState.gd")
const StarFx := preload("res://scripts/StarFx.gd")
const UISkin := preload("res://assets/ui/themes/ui_skin.gd")

var fail := 0


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(name: String) -> void:
	await _frames(4)
	root.get_viewport().get_texture().get_image().save_png("res://reports/%s.png" % name)
	print("SAVED ", name)


func _boot_battle() -> Control:
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await _frames(10)
	battle._skip_mulligan()
	await _frames(10)
	battle.render()
	await _frames(12)
	return battle


func _init() -> void:
	root.size = Vector2i(1920, 1080)
	await _frames(2)
	# 用独立设置文件，别碰玩家真实设置；同时避免场景 _ready 里的 load_settings()
	# 把这里临时改的开关读回磁盘默认值。
	AppState.settings_path_override = "user://_fx_test_settings.cfg"
	AppState.load_settings()

	# ---- 1) 开始页设置抽屉（星辉 / 经典各一张） ----
	for skin in [AppState.UI_SKIN_STAR, AppState.UI_SKIN_CLASSIC]:
		AppState.ui_skin = skin
		AppState.save_settings()
		UISkin.set_skin(skin)
		var start: Control = load("res://scenes/Start.tscn").instantiate()
		root.add_child(start)
		await _frames(12)
		start.call("_toggle_settings_drawer")
		start.call("_set_settings_tab", "display")
		await _frames(8)
		await _shot("fx_settings_display_" + skin)
		start.queue_free()
		await _frames(4)

	# ---- 2) 对战截图：星辉 / 经典 ----
	AppState.pool_id = "ALL"
	AppState.mode = "AI"
	AppState.use_custom = false
	for skin in [AppState.UI_SKIN_STAR, AppState.UI_SKIN_CLASSIC]:
		AppState.ui_skin = skin
		AppState.save_settings()
		UISkin.set_skin(skin)
		var b := await _boot_battle()
		await _shot("fx_battle_" + skin)
		b.queue_free()
		await _frames(4)

	# ---- 3) 门禁断言 ----
	AppState.ui_skin = AppState.UI_SKIN_STAR
	UISkin.set_skin(AppState.UI_SKIN_STAR)
	var battle := await _boot_battle()
	var before := battle.get_child_count()
	# 3a) 总闸关：所有入口都不许建节点
	AppState.fx_master = false
	var fx: Object = battle._mount_star_fx(StarFx.Kind.SCORE_PULSE, Vector2(960, 540), 96.0)
	var amb: Object = battle._mount_star_fx(StarFx.Kind.AMBIENT, Vector2(960, 540), 300.0)
	battle._play_star_fx_score(0, 3)
	battle._play_star_fx_chain(0, 1)
	battle._play_score_up_fx(0, 3)
	battle._play_discard_fx(0, 1)
	battle._play_banish_from_deck_fx(0, "")
	battle._rail_flash(0)
	battle._fx_glow_at(0)
	battle._spawn_might_float(1, 1, "")
	battle._play_chain_react_anim({"cid": "", "side": 0})
	battle._spawn_draw_fx("x", null, Vector2.ZERO)
	battle._flash_rune_pile(false)
	await _frames(6)
	var after_off := battle.get_child_count()
	print("总闸关：mount=%s/%s 子节点 %d → %d" % [fx, amb, before, after_off])
	if fx != null or amb != null or after_off != before:
		print("FAIL: 总闸关闭后仍有特效被创建")
		fail += 1
	# 3b) 总闸开、分项关：同样不建节点
	AppState.fx_master = true
	AppState.fx_battle = false
	AppState.fx_ambient = false
	AppState.fx_card_anim = false
	var fx2: Object = battle._mount_star_fx(StarFx.Kind.SCORE_PULSE, Vector2(960, 540), 96.0)
	var amb2: Object = battle._mount_star_fx(StarFx.Kind.AMBIENT, Vector2(960, 540), 300.0)
	await _frames(4)
	if fx2 != null or amb2 != null:
		print("FAIL: 分项关闭后仍有特效被创建")
		fail += 1
	# 3c) 全开：必须能建
	AppState.fx_battle = true
	AppState.fx_ambient = true
	AppState.fx_card_anim = true
	var fx3: Object = battle._mount_star_fx(StarFx.Kind.SCORE_PULSE, Vector2(960, 540), 96.0)
	if fx3 == null:
		print("FAIL: 全开时特效没有创建")
		fail += 1
	await _frames(4)
	print("门禁断言完成 fail=%d" % fail)
	quit(1 if fail > 0 else 0)
