extends RefCounted
## 对局自动存档：复用复盘快照（BattleSim.capture_snapshot / restore_snapshot），
## 只存「当前稳定决策点」的一份状态，供切后台/被杀后继续。
##
## 文件：user://save/current.json
## 原子写：.tmp → rename；版本/格式不匹配时丢弃，不强行恢复。

const SAVE_DIR := "user://save"
const SAVE_PATH := "user://save/current.json"
const SAVE_TMP := "user://save/current.tmp"
const FORMAT := "jimi-save"
const VERSION := 1


static func has_save() -> bool:
	return not load_save().is_empty()


static func load_save() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return {}
	var data: Dictionary = parsed
	if String(data.get("format", "")) != FORMAT:
		return {}
	if int(data.get("version", 0)) != VERSION:
		return {}
	if not (data.get("snapshot", null) is Dictionary):
		return {}
	return data


static func clear() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


static func save_from_screen(screen: Variant) -> bool:
	if screen == null or not screen.has_method("build_save_data"):
		return false
	if not bool(screen.replay_mode) and screen.sim != null \
			and int(screen.sim.winner) != -1:
		clear()
		return false
	var data: Dictionary = screen.build_save_data()
	if data.is_empty():
		return false
	return write_data(data)


static func write_data(data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var f := FileAccess.open(SAVE_TMP, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	var abs_tmp := ProjectSettings.globalize_path(SAVE_TMP)
	var abs_dst := ProjectSettings.globalize_path(SAVE_PATH)
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(abs_dst)
	var err := DirAccess.rename_absolute(abs_tmp, abs_dst)
	return err == OK


## 切后台/返回键/关闭请求：只在对局页且有稳定状态时写盘。
static func save_if_battle() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var cs: Node = tree.current_scene
	if cs != null and cs.has_method("build_save_data"):
		save_from_screen(cs)