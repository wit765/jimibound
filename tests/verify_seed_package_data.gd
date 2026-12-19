extends "res://tests/EffectTestBase.gd"
## 打包数据回归：APK 需要带上「用户设置 + 音乐偏好 + 14 套 AI 卡组」。
## godot --headless --path . --script res://tests/verify_seed_package_data.gd

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func run() -> void:
	# A. 内置卡组（当前种子 22 套，含导入 / 标准 / 无限龙杰斯）。
	var seed: Variant = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/seed_decks.json"))
	check(typeof(seed) == TYPE_DICTIONARY, "seed_decks.json 可解析")
	var all: Array = (seed as Dictionary).get("ALL", []) if seed is Dictionary else []
	check(all.size() >= 14, "内置卡组至少 14 套（实际 %d）" % all.size())
	var names := {}
	for rec in all:
		names[String((rec as Dictionary).get("name", ""))] = true
	check(names.has("导入 · 放逐之刃"), "包含放逐之刃")
	check(names.has("导入 · 皎月女神") or names.has("标准 · 皎月女神"), "包含皎月女神")
	check(names.has("导入 · 虚空掠夺者"), "包含虚空掠夺者")
	check(names.has("导入 · 荒漠屠夫"), "包含荒漠屠夫")
	check(names.has("标准 · 傲之追猎者"), "包含标准 · 傲之追猎者")
	check(names.has("标准 · 山隐之焰"), "包含标准 · 山隐之焰")
	check(names.has("标准 · 含羞蓓蕾"), "包含标准 · 含羞蓓蕾")
	check(names.has("标准 · 虚空之女"), "包含标准 · 虚空之女")
	check(DeckStore.SEED_MARKER.ends_with("decks_seed_20261208.done"),
		"seed 标记已升版（%s）" % DeckStore.SEED_MARKER)

	# B. 用户设置种子：主题 / AI 档位 / 音乐偏好。
	check(FileAccess.file_exists("res://data/seed_settings.cfg"), "seed_settings.cfg 存在")
	AppState.settings_path_override = "user://__seed_settings_missing_for_test.cfg"
	AppState.load_settings()
	check(AppState.bg_theme == "cat_window",
		"默认主题来自构建机（实际 %s）" % AppState.bg_theme)
	# 2026-12-07 产品默认改为专家（纯 PPO）；seed_settings.cfg 同步为 ppo。
	check(AppState.ai_strength == "ppo",
		"默认 AI 档位来自构建机（实际 %s）" % AppState.ai_strength)
	check(is_equal_approx(AppState.music_volume, 0.15),
		"默认音乐音量（实际 %.2f）" % AppState.music_volume)
	check(AppState.music_enabled and AppState.music_mode == "builtin",
		"默认音乐开关/内置模式（enabled=%s mode=%s）" % [
			str(AppState.music_enabled), AppState.music_mode])
	check(AppState.music_track_battle == "gods",
		"默认战斗曲来自构建机（实际 %s）" % AppState.music_track_battle)
	# 开源仓库不带任何商业音乐音频：只有本机放了内置曲目时才要求 gods.mp3 也在。
	if FileAccess.file_exists("res://assets/audio/music/menu.mp3") \
			or FileAccess.file_exists("res://assets/audio/music/theme.mp3"):
		check(FileAccess.file_exists("res://assets/audio/music/gods.mp3"),
			"随包内置 music/gods.mp3")
	# 恢复真实用户设置，避免影响同进程后续测试。
	AppState.settings_path_override = ""
	AppState.load_settings()

	print("===============================")
	print("verify_seed_package_data FAIL=%d" % fails.size())
	quit(1 if not fails.is_empty() else 0)