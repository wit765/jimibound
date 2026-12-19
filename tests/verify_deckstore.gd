extends "res://tests/EffectTestBase.gd"
## 第 18 批：DeckStore 存档加固验证（schema 归一化 / 原子写 / 崩溃备份）。
## godot --headless --path . --script res://tests/verify_deckstore.gd

const DeckStore := preload("res://scripts/DeckStore.gd")

const TFILE := "user://test_decks_18.json"



func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails.append(msg)


func _write_raw(text: String, suffix: String = "") -> void:
	var f := FileAccess.open(TFILE + suffix, FileAccess.WRITE)
	f.store_string(text)
	f = null


func _rm_all() -> void:
	for suffix in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(TFILE + suffix)


func run() -> void:
	DeckStore._file_override = TFILE
	_rm_all()

	var rec := {
		"name": "测试卡组A", "legend": "rad-141-167",
		"deck": ["rad-001", "rad-002", "rad-003"],
		"runes": [{"id": "r1", "domain": "cunning"}, {"id": "r2", "domain": "cunning"}],
	}

	# 1) 空存档：无主文件无备份 → 空，不崩
	var all0: Dictionary = DeckStore.load_all()
	_check(all0.is_empty(), "空存档 load_all 应为空")

	# 2) save → load 往返一致（含 runes 深度）
	_check(DeckStore.save_all({"ogn": [rec]}), "save_all 应成功")
	var r1: Array = DeckStore.decks_for("ogn")
	_check(r1.size() == 1, "往返后记录数=1，实际 %d" % r1.size())
	if r1.size() == 1:
		var got: Dictionary = r1[0]
		_check(String(got.get("name", "")) == "测试卡组A", "往返 name 一致")
		_check(int(got.get("v", 0)) == 1, "往返后写入 schema 版本 v=1")
		var deck: Array = got.get("deck", [])
		_check(deck.size() == 3 and String(deck[0]) == "rad-001", "往返 deck 守恒")
		var runes: Array = got.get("runes", [])
		_check(runes.size() == 2 and String((runes[0] as Dictionary).get("domain", "")) == "cunning",
			"往返 runes 守恒")

	# 3) 第二次 save → .bak 存在
	var rec2 := {"name": "测试卡组B", "legend": "", "deck": ["x-1"], "runes": []}
	DeckStore.upsert("ogn", rec2)
	_check(FileAccess.file_exists(TFILE + ".bak"), "第二次保存后 .bak 应存在")
	var after2: Array = DeckStore.decks_for("ogn")
	_check(after2.size() == 2, "upsert 新增后共 2 条，实际 %d" % after2.size())

	# 4) upsert 同名替换（不新增）
	var rec2b := {"name": "测试卡组B", "legend": "sfd-185-221", "deck": ["y-1", "y-2"], "runes": []}
	DeckStore.upsert("ogn", rec2b)
	var after3: Array = DeckStore.decks_for("ogn")
	_check(after3.size() == 2, "upsert 同名替换后仍 2 条，实际 %d" % after3.size())
	var blegend := ""
	for r in after3:
		if String((r as Dictionary).get("name", "")) == "测试卡组B":
			blegend = String((r as Dictionary).get("legend", ""))
	_check(blegend == "sfd-185-221", "同名替换后 legend 已更新，实际「%s」" % blegend)

	# 5) remove
	DeckStore.remove("ogn", "测试卡组B")
	var after4: Array = DeckStore.decks_for("ogn")
	_check(after4.size() == 1, "remove 后剩 1 条，实际 %d" % after4.size())

	# 6) 主存档损坏 → 回退 .bak（拿到 remove 前的 2 条数据）
	_write_raw("{{{ 不是 JSON")
	var bak_load: Dictionary = DeckStore.load_all()
	var bak_arr: Array = (bak_load.get("ogn", []) as Array)
	_check(bak_arr.size() == 2, "主档损坏回退 .bak 应有 2 条，实际 %d" % bak_arr.size())

	# 7) 主存档缺失 → 回退 .bak
	DirAccess.remove_absolute(TFILE)
	var miss_load: Dictionary = DeckStore.load_all()
	var miss_arr: Array = (miss_load.get("ogn", []) as Array)
	_check(miss_arr.size() == 2, "主档缺失回退 .bak 应有 2 条，实际 %d" % miss_arr.size())

	# 8) schema 归一化：坏记录丢弃 / 坏字段过滤
	_rm_all()
	_write_raw(JSON.stringify({
		"pool_ok": [
			{"name": "好卡组", "legend": "lg1", "deck": ["a", "1", 2, "b"], "runes": [
				{"domain": "fury"}, "junk", 42,
			]},
			{"legend": "缺名字的记录"},
			"不是字典的记录",
			{"name": "", "deck": []},
			42,
		],
		"pool_bad": "这个池的值不是数组",
		"pool_num": 7,
	}))
	var norm: Dictionary = DeckStore.load_all()
	_check(not norm.has("pool_bad"), "值非数组的池应被丢弃")
	_check(not norm.has("pool_num"), "值非数组的数字池应被丢弃")
	var ok_arr: Array = (norm.get("pool_ok", []) as Array)
	_check(ok_arr.size() == 1, "缺名/坏类型记录应丢弃只剩 1 条，实际 %d" % ok_arr.size())
	if ok_arr.size() == 1:
		var good: Dictionary = ok_arr[0]
		var gd: Array = (good.get("deck", []) as Array)
		_check(gd.size() == 3 and String(gd[1]) == "1",
			"deck 非字符串元素应被过滤，实际 %s" % [gd])
		var gr: Array = (good.get("runes", []) as Array)
		_check(gr.size() == 1, "runes 非字典元素应被过滤，实际 %d" % gr.size())

	# 9) 完全非 JSON 的存档 → 空且不崩
	_rm_all()
	_write_raw("")
	var junk: Dictionary = DeckStore.load_all()
	_check(junk.is_empty(), "空文件 load_all 应为空且不崩")
	_write_raw("[1,2,3]")
	var junk2: Dictionary = DeckStore.load_all()
	_check(junk2.is_empty(), "顶层数组 load_all 应为空且不崩")

	# 10) upsert 拒绝无名称记录
	var before: Array = DeckStore.decks_for("ogn")
	DeckStore.upsert("ogn", {"legend": "x", "deck": [], "runes": []})
	var after5: Array = DeckStore.decks_for("ogn")
	_check(after5.size() == before.size(), "upsert 无名记录应被忽略")

	# 清场
	DeckStore._file_override = ""
	_rm_all()

	if fails.is_empty():
		print("PASS verify_deckstore: 20/20")
		quit(0)
	else:
		print("FAIL verify_deckstore: %d 项失败" % fails.size())
		for m in fails:
			print("  - " + m)
		quit(1)
