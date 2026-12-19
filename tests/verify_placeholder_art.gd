extends "res://tests/EffectTestBase.gd"
## 占位卡面兜底：开源仓库不带官方卡图时，构筑/对局仍必须拿到非空纹理。
## godot --headless --path . --script res://tests/verify_placeholder_art.gd


func run() -> void:
	var p: Texture2D = ET_CARDDB.placeholder("ogn-001-298")
	check(p != null, "placeholder 应返回纹理")
	if p != null:
		check(p.get_size() == Vector2(150, 210), "placeholder 默认应为 150×210（实际 %s）" % str(p.get_size()))
	var p2: Texture2D = ET_CARDDB.placeholder("ogn-001-298")
	check(p2 == p, "同一卡 id 的 placeholder 应命中缓存")
	var p_unit: Texture2D = ET_CARDDB.placeholder("ogn-001-298")
	var p_spell: Texture2D = ET_CARDDB.placeholder("ogn-043-298")
	check(p_unit != null and p_spell != null, "单位/法术占位卡面都应可生成")
	var p_big: Texture2D = ET_CARDDB.placeholder("ogn-001-298", 300, 420)
	check(p_big != null and p_big.get_size() == Vector2(300, 420), "自定义尺寸 placeholder 应生效")

	# 不存在的卡 id：thumb() 不应返回 null（旧行为返回 null，UI 会空白甚至崩）
	var t: Texture2D = ET_CARDDB.thumb("__no_such_card__")
	check(t != null, "thumb(未知 id) 应回退占位卡面而不是 null")

	# 符文缩略图：没有 proto/thumbs 时也应回退占位卡面
	var bundle: Dictionary = ET_CARDDB.bundle()
	var rt: Texture2D = ET_DECK_STORE.rune_thumb_for(bundle, "fury")
	check(rt != null, "符文缩略图缺失时应回退占位卡面")

	finish("verify_placeholder_art")