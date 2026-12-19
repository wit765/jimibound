extends SceneTree
## 命令行导入音乐到 user://music/（供本地试听，不进 APK）。
## godot --headless --path . --script res://tools/import_music.gd -- \
##   --src="~/Music/song.mp3"

const AppState := preload("res://scripts/AppState.gd")


func _init() -> void:
	var src := ""
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with("--src="):
			src = String(arg).substr(6)
	if src == "":
		printerr("用法：-- --src=\"路径.ogg|mp3|wav\"")
		quit(1)
		return
	AppState.load_settings()
	var md: Node = root.get_node_or_null("MusicDirector")
	if md == null:
		printerr("MusicDirector autoload 未注册")
		quit(1)
		return
	var err: int = md.import_custom(src)
	if err != OK:
		printerr("导入失败 err=", err)
		quit(1)
		return
	# 解码一次确认文件有效并打印时长。
	var stream: AudioStream = null
	var ext := AppState.music_custom_path.get_extension().to_lower()
	if ext == "mp3":
		stream = AudioStreamMP3.load_from_file(AppState.music_custom_path)
	elif ext == "ogg":
		stream = AudioStreamOggVorbis.load_from_file(AppState.music_custom_path)
	elif ext == "wav":
		stream = AudioStreamWAV.load_from_file(AppState.music_custom_path)
	print("IMPORT_OK path=", AppState.music_custom_path,
		" mode=", AppState.music_mode,
		" duration=", (stream.get_length() if stream != null else -1.0))
	quit(0)