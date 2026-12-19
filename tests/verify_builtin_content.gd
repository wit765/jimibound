extends "res://tests/EffectTestBase.gd"
## 内置内容检查：导入卡组种子 + 训练好的 AI 权重。
##   · data/seed_decks.json 存在，首次启动可复制到 user://decks.json
##   · policy_bc/model.json（标准/守卫）与 model_ppo.json（专家）存在且体积正常
## godot --headless --path . --script res://tests/verify_builtin_content.gd

const DeckStore := preload("res://scripts/DeckStore.gd")



func run() -> void:
	# ---------- 卡组种子 ----------
	check(FileAccess.file_exists("res://data/seed_decks.json"), "应内置 data/seed_decks.json")
	var txt := FileAccess.get_file_as_string("res://data/seed_decks.json")
	var parsed: Variant = JSON.parse_string(txt)
	check(typeof(parsed) == TYPE_DICTIONARY, "卡组种子应是合法 JSON")
	var names: Array = []
	if typeof(parsed) == TYPE_DICTIONARY:
		var all_decks: Array = (parsed as Dictionary).get("ALL", [])
		for rec in all_decks:
			names.append(String((rec as Dictionary).get("name", "")))
	var seed_n := all_decks_count(parsed)
	check(seed_n >= 7, "卡组种子应至少包含 7 套导入卡组（实际 %d）" % seed_n)
	var has_kaisa := false
	for nm in names:
		if String(nm).contains("虚空之女"):
			has_kaisa = true
			break
	check(has_kaisa, "卡组种子应包含「虚空之女」")

	# 首次启动复制路径（测试目标文件，不碰真实 user://decks.json）
	var test_path := "user://test_seed_decks.json"
	if FileAccess.file_exists(test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	check(DeckStore._copy_seed_decks_to(test_path), "首次启动应能复制内置卡组")
	var copied: Variant = JSON.parse_string(FileAccess.get_file_as_string(test_path))
	check(typeof(copied) == TYPE_DICTIONARY, "复制后的卡组文件应可解析")
	if typeof(copied) == TYPE_DICTIONARY:
		check(all_decks_count(copied) == seed_n, "复制后的卡组数量应与种子一致")
	# 一次性合并：空存档 → 7 套；已有同名卡组 → 保留用户版本，只补缺。
	var seed_dict: Dictionary = copied as Dictionary
	var merged_empty: Dictionary = DeckStore._merge_deck_dict({}, seed_dict)
	check(all_decks_count(merged_empty) == seed_n, "空存档合并后应有 %d 套内置卡组" % seed_n)
	var user_data := {"ALL": [{"name": "标准 · 虚空之女", "deck": []}]}
	var merged_user: Dictionary = DeckStore._merge_deck_dict(user_data, seed_dict)
	check(all_decks_count(merged_user) == seed_n, "已有同名卡组时仍应保持 %d 套（不重复）" % seed_n)
	var user_rec: Dictionary = (merged_user["ALL"] as Array)[0]
	check((user_rec.get("deck", []) as Array).is_empty(), "同名卡组应保留用户版本，不被种子覆盖")
	var names_after: Array = []
	for rec in (merged_user["ALL"] as Array):
		names_after.append(String((rec as Dictionary).get("name", "")))
	check(names_after.size() == seed_n and names_after.count("标准 · 虚空之女") == 1,
		"合并后不应出现重复卡组名")
	if FileAccess.file_exists(test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))

	# ---------- AI 权重 ----------
	for path in ["res://data/policy_bc/model.json", "res://data/policy_bc/model_ppo.json"]:
		check(FileAccess.file_exists(path), "应内置 AI 权重 %s" % path)
		var size := 0
		if FileAccess.file_exists(path):
			size = int(FileAccess.get_file_as_bytes(path).size())
		check(size > 1000000, "%s 体积应 >1MB（实际 %d）" % [path, size])

	if fails.is_empty():
		printerr("[builtin] 通过 %d / 失败 0" % passc)
		quit(0)
	else:
		for f in fails:
			printerr("  FAIL: " + String(f))
		printerr("[builtin] 通过 %d / 失败 %d" % [passc, fails.size()])
		quit(1)


func all_decks_count(d: Variant) -> int:
	if typeof(d) != TYPE_DICTIONARY:
		return 0
	var recs: Array = (d as Dictionary).get("ALL", [])
	return recs.size()