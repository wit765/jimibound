extends Node
## 全局音乐调度器（AutoLoad: MusicDirector）。
## - 内置 BGM：res://assets/audio/music/ 下的 menu / battle（theme 兜底）；
##   大厅与战斗各自记住一首（settings.cfg [audio] music_track_menu / music_track_battle），
##   空 = 用该场景默认曲。
## - 玩家导入：复制到 user://music/custom.<ext>，优先于内置曲（两场景共用）
## - 双播放器交叉淡入淡出；音量/开关走 Music 总线并持久化到 settings.cfg
## - 无头/无 Music 总线时静默，不影响测试

const AppState := preload("res://scripts/AppState.gd")
const BUILTIN_DIR := "res://assets/audio/music/"
const CUSTOM_DIR := "user://music"
const FADE_SEC := 0.8
## BGM 总线额外压低：玩家音量 100% 时也不至于盖过音效。
const MUSIC_TRIM_DB := -2.0
const AUDIO_EXTS := ["ogg", "mp3", "wav"]
## 导出包里 DirAccess 可能列不到音频源文件（只打包导入产物），兜底探测这几首。
const TRACK_NAME_FALLBACK := ["menu", "battle", "theme", "gods"]
## 曲目友好名（设置页按钮文案）；不在表里就用文件名大写。
## menu/battle 直接显示实际曲名，避免设置页只剩「开始页/对局」看不出是哪首歌。
const TRACK_LABELS := {
	"menu": "大厅曲目",
	"battle": "战斗曲目",
	"theme": "Theme（兜底）",
	"gods": "附加曲目",
}

var _players: Array[AudioStreamPlayer] = []
var _active: int = 0
var _current_key: String = ""
var _current_path: String = ""
var _suspended: bool = false
var _enabled: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bus := AudioServer.get_bus_index("Music")
	_enabled = DisplayServer.get_name() != "headless" and bus >= 0
	if not _enabled:
		return
	for i in range(2):
		var p := AudioStreamPlayer.new()
		p.bus = &"Music"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_players.append(p)
	apply_settings()


## 把 AppState 的音乐开关/音量应用到 Music 总线。
func apply_settings() -> void:
	var bus := AudioServer.get_bus_index("Music")
	if bus < 0:
		return
	AudioServer.set_bus_volume_db(bus,
		linear_to_db(clampf(AppState.music_volume, 0.001, 1.0)) + MUSIC_TRIM_DB)
	AudioServer.set_bus_mute(bus, not AppState.music_enabled)


func set_enabled(v: bool) -> void:
	AppState.music_enabled = v
	apply_settings()
	if v and _current_key != "" and not _players.is_empty() \
			and not _players[_active].playing:
		play_key(_current_key)


func set_volume(v: float) -> void:
	AppState.music_volume = clampf(v, 0.0, 1.0)
	apply_settings()


func play_menu() -> void:
	play_key("menu")


func play_battle() -> void:
	play_key("battle")


func play_key(key: String) -> void:
	_current_key = key
	if not _enabled or _players.is_empty() or not AppState.music_enabled:
		return
	var path := ""
	if AppState.music_mode == "custom" and AppState.music_custom_path != "" \
			and FileAccess.file_exists(AppState.music_custom_path):
		path = AppState.music_custom_path
	else:
		path = _builtin_path(key)
	if path == "":
		_stop_players()
		return
	if path == _current_path and _players[_active].playing:
		return
	var stream := _load_stream(path)
	if stream == null:
		_stop_players()
		return
	_set_loop(stream)
	_crossfade(stream, path)


## 内置曲名 → 实际文件路径（按 ogg/mp3/wav 优先级）；不存在返回空。
func _builtin_named(name: String) -> String:
	if name == "":
		return ""
	for ext in AUDIO_EXTS:
		var p: String = BUILTIN_DIR + name + "." + String(ext)
		if FileAccess.file_exists(p) or ResourceLoader.exists(p):
			return p
	return ""


## 设置页「内置曲目」列表：[{name, path}]，扫目录；导出包里列不到时用兜底名单探测。
func builtin_tracks() -> Array:
	var out: Array = []
	var seen := {}
	var da := DirAccess.open(BUILTIN_DIR)
	if da != null:
		da.list_dir_begin()
		var fn := da.get_next()
		while fn != "":
			if not da.current_is_dir() and AUDIO_EXTS.has(fn.get_extension().to_lower()):
				var base := fn.get_basename()
				if not seen.has(base):
					seen[base] = true
					out.append({"name": base, "path": BUILTIN_DIR + fn})
			fn = da.get_next()
		da.list_dir_end()
	if out.is_empty():
		for nm in TRACK_NAME_FALLBACK:
			var p := _builtin_named(String(nm))
			if p != "":
				out.append({"name": String(nm), "path": p})
	# 菜单/对局/兜底排前面，其余（新加的曲子）按文件名跟在后面。
	var pref := {"menu": 0, "battle": 1, "theme": 2}
	out.sort_custom(func(a, b):
		var ka := int(pref.get(String(a["name"]), 9))
		var kb := int(pref.get(String(b["name"]), 9))
		if ka != kb:
			return ka < kb
		return String(a["name"]) < String(b["name"]))
	return out


func track_label(name: String) -> String:
	if name == "":
		return "默认"
	if TRACK_LABELS.has(name):
		return String(TRACK_LABELS[name])
	return name.to_upper()


## 某个场景当前选中的内置曲目名；空 = 用该场景默认曲（menu / battle）。
func track_for(key: String) -> String:
	return String(AppState.music_track_battle if key == "battle" \
		else AppState.music_track_menu)


## 设置页切换某个场景的内置曲目：key = "menu"/"battle"，name 为空 = 默认。
## 选内置曲目会顺带退出玩家导入曲（导入曲优先，否则切了也听不到变化）。
func set_track(key: String, name: String) -> void:
	if key == "battle":
		AppState.music_track_battle = name
	else:
		AppState.music_track_menu = name
	AppState.music_mode = "builtin"
	AppState.save_settings()
	# 正播着该场景时立即换；另一场景等进入时自然生效。
	if _current_key == key or (_current_key == "" and key == "menu"):
		_current_path = ""
		play_key(key)


## 设置页「试听」：不存档，立即播该场景当前选中的内置曲。
## 关闭设置页时 play_menu() 会恢复大厅曲。
func preview_track(key: String) -> void:
	if not _enabled or _players.is_empty() or not AppState.music_enabled:
		return
	var name := track_for(key)
	if name == "":
		name = key
	var path := _builtin_named(name)
	if path == "":
		path = _builtin_named("theme")
	if path == "":
		return
	var stream := _load_stream(path)
	if stream == null:
		return
	_set_loop(stream)
	_crossfade(stream, "preview:" + path)


func _builtin_path(key: String) -> String:
	var pick := track_for(key)
	if pick != "":
		var picked := _builtin_named(pick)
		if picked != "":
			return picked
	for ext in AUDIO_EXTS:
		var p: String = BUILTIN_DIR + key + "." + String(ext)
		if FileAccess.file_exists(p) or ResourceLoader.exists(p):
			return p
	# 单曲兜底：没有 menu/battle 分类时可用 theme.* 同时作菜单与战斗。
	return _builtin_named("theme")


func _load_stream(path: String) -> AudioStream:
	if path.begins_with("res://"):
		var res: Variant = load(path)
		if res is AudioStream:
			return res as AudioStream
		# 刚丢进 res:// 还没跑编辑器导入的新曲：直接按文件读，免得「切了没声音」。
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs_path):
			return _stream_from_file(abs_path, path.get_extension().to_lower())
		return null
	return _stream_from_file(path, path.get_extension().to_lower())


func _stream_from_file(path: String, ext: String) -> AudioStream:
	match ext:
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	return null


func _set_loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamWAV:
		var w := stream as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = int(w.get_length() * float(w.mix_rate))


func _crossfade(stream: AudioStream, path: String) -> void:
	var old: AudioStreamPlayer = _players[_active]
	var next: AudioStreamPlayer = _players[1 - _active]
	next.stream = stream
	next.volume_db = -40.0
	next.play()
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(next, "volume_db", 0.0, FADE_SEC)
	if old.playing:
		tw.tween_property(old, "volume_db", -40.0, FADE_SEC)
	tw.chain().tween_callback(_finish_crossfade.bind(old))
	_active = 1 - _active
	_current_path = path


func _finish_crossfade(old: AudioStreamPlayer) -> void:
	if old != _players[_active]:
		old.stop()
		old.stream = null


func _stop_players() -> void:
	_current_path = ""
	for p in _players:
		p.stop()
		p.stream = null


## 设置页「导入音乐」：把玩家选中的文件复制到 user://music/custom.<ext>。
## 返回 OK / ERR_*；导入成功后立即切换为自定义音乐。
func import_custom(src: String) -> int:
	var ext := src.get_extension().to_lower()
	if not (ext in ["ogg", "mp3", "wav"]):
		return ERR_INVALID_PARAMETER
	var data := FileAccess.get_file_as_bytes(src)
	if data.is_empty():
		return ERR_FILE_CANT_READ
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CUSTOM_DIR))
	for e in ["ogg", "mp3", "wav"]:
		var old: String = CUSTOM_DIR + "/custom." + String(e)
		if FileAccess.file_exists(old):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(old))
	var dst := CUSTOM_DIR + "/custom." + ext
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		return ERR_CANT_CREATE
	f.store_buffer(data)
	f = null
	AppState.music_mode = "custom"
	AppState.music_custom_path = dst
	AppState.save_settings()
	apply_settings()
	play_key(_current_key if _current_key != "" else "menu")
	return OK


func use_builtin() -> void:
	AppState.music_mode = "builtin"
	AppState.save_settings()
	play_key(_current_key if _current_key != "" else "menu")


func set_suspended(v: bool) -> void:
	_suspended = v
	for p in _players:
		p.stream_paused = v


func is_custom() -> bool:
	return AppState.music_mode == "custom" and AppState.music_custom_path != "" \
		and FileAccess.file_exists(AppState.music_custom_path)