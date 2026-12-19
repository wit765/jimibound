extends Node
## 远程更新检查（可选）。
##
## Android 侧载 APK 不允许静默自更新：本脚本只负责「发现新版本 → 打开下载页」，
## 用户在浏览器下载 APK 后由系统安装器覆盖安装。必须满足：
##   · 新旧 APK 用同一把 release keystore 签名；
##   · 新 APK 的 versionCode 严格大于旧版；
##   · manifest 里的 apk_url 是 HTTPS 直链（GitHub Release / 对象存储 / 自建）。
##
## 配置（project.godot）：application/config/update_manifest_url
## 留空 = 不检查。测试时也可用：--update-url=http://127.0.0.1:28999/update.json
## 或 user://update_manifest_url.txt。

const DisplayFit := preload("res://scripts/DisplayFit.gd")
const AppVersion := preload("res://scripts/AppVersion.gd")

var _http: HTTPRequest
var _manifest_url := ""
var _local_code := int(AppVersion.CODE)
var _local_name := String(AppVersion.NAME)
var _shown := false
var _layer: CanvasLayer
var _status: Label
var _apk_url := ""
var _force := false


func _ready() -> void:
	if DisplayFit.is_headless():
		return
	_manifest_url = _resolve_url()
	if _manifest_url == "":
		return
	_http = HTTPRequest.new()
	_http.timeout = 12.0
	add_child(_http)
	_http.request_completed.connect(_on_request_done)
	_check_later()


func _check_later() -> void:
	# 等开始页先起来，避免更新弹窗和首屏背景/字体加载抢一帧。
	await get_tree().create_timer(2.5).timeout
	if not is_inside_tree():
		return
	var sep := "&" if _manifest_url.contains("?") else "?"
	var url := _manifest_url + sep + "t=%d" % int(Time.get_unix_time_from_system())
	var err := _http.request(url, PackedStringArray([
		"User-Agent: JimiBattlefield-UpdateChecker",
		"Cache-Control: no-cache",
	]))
	if err != OK:
		push_warning("[update] 检查更新请求失败：%s" % error_string(err))


func _on_request_done(result: int, code: int, _headers: PackedStringArray,
		body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		push_warning("[update] 更新清单不可用（result=%d http=%d）" % [result, code])
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("[update] 更新清单不是 JSON 对象")
		return
	var info := evaluate(parsed as Dictionary, _local_code)
	if info.is_empty():
		return
	_apk_url = String(info.get("apk_url", ""))
	_force = bool(info.get("force", false))
	_show_dialog(info)


## 纯逻辑：判断清单是否比本机新、是否强制。返回空字典 = 不需要更新。
static func evaluate(man: Dictionary, local_code: int) -> Dictionary:
	var remote_code := int(man.get("version_code", 0))
	if remote_code <= local_code:
		return {}
	var url := String(man.get("apk_url", "")).strip_edges()
	if not (url.begins_with("https://") or url.begins_with("http://")):
		return {}
	var min_code := int(man.get("min_version_code", 0))
	var name := String(man.get("version_name", str(remote_code))).strip_edges()
	if name == "":
		name = str(remote_code)
	return {
		"version_code": remote_code,
		"version_name": name,
		"apk_url": url,
		"notes": String(man.get("notes", "")),
		"force": bool(man.get("force", false)) or local_code < min_code,
	}


func _resolve_url() -> String:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--update-url="):
			return String(arg.substr("--update-url=".length())).strip_edges()
	var u := String(ProjectSettings.get_setting("application/config/update_manifest_url", "")).strip_edges()
	if u != "":
		return u
	const USER_FILE := "user://update_manifest_url.txt"
	if FileAccess.file_exists(USER_FILE):
		var t := FileAccess.get_file_as_string(USER_FILE).strip_edges()
		if t != "":
			return t
	return ""


# ---------------------------------------------------------------- 更新弹窗

func _show_dialog(info: Dictionary) -> void:
	if _shown or not is_inside_tree():
		return
	_shown = true
	_layer = CanvasLayer.new()
	_layer.layer = 1200
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(root)
	var fonts: Array = UISkin.load_ui_fonts()
	UISkin.apply_control_theme(root, (fonts[0] as Font) if fonts.size() > 0 else null)

	var bg := ColorRect.new()
	bg.color = Color(0.012, 0.022, 0.040, 0.84)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(780, 0)
	panel.add_theme_stylebox_override("panel", UISkin.sb_modal())
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)

	var remote_name := String(info.get("version_name", ""))
	v.add_child(_label("发现新版本  v%s" % remote_name, 30, Color(1.0, 0.95, 0.80)))
	var ver := _label("当前 v%s (%d)   →   新版本 v%s (%d)" % [
		_local_name, _local_code, remote_name, int(info.get("version_code", 0))],
		15, Color(0.68, 0.77, 0.90))
	v.add_child(ver)

	var notes := String(info.get("notes", "")).strip_edges()
	if notes != "":
		var nt := _label(notes, 15, Color(0.93, 0.95, 0.98))
		nt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nt.custom_minimum_size = Vector2(720, 0)
		v.add_child(nt)

	var hint := _label(
		"Android 不允许应用静默安装：点「立即下载」会在浏览器打开 APK，下载完成后点安装包覆盖安装。",
		13, Color(0.52, 0.61, 0.74))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(720, 0)
	v.add_child(hint)

	if _force:
		var warn := _label("此版本为强制更新：更新前无法继续联机。", 14, Color(1.0, 0.62, 0.48))
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(warn)

	_status = _label("", 13, Color(0.52, 0.86, 0.66))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_status)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	btns.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(btns)
	btns.add_child(_btn("复制下载链接", Callable(self, "_copy_link"), 150, 46))
	if _force:
		btns.add_child(_btn("退出游戏", Callable(self, "_quit_game"), 120, 46))
	else:
		btns.add_child(_btn("稍后", Callable(self, "_dismiss"), 110, 46))
	btns.add_child(_btn("立即下载", Callable(self, "_open_download"), 170, 46, true))

	if not _force:
		# 点遮罩空白处 = 稍后，避免强迫玩家找按钮。
		bg.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed:
				_dismiss())


func _open_download() -> void:
	if _apk_url == "":
		return
	var err := OS.shell_open(_apk_url)
	if err == OK:
		if _status != null:
			_status.text = "已打开浏览器 · 下载完成后点安装包覆盖安装。"
	else:
		if _status != null:
			_status.text = "打开浏览器失败（%s）· 请用「复制下载链接」手动下载。" % error_string(err)


func _copy_link() -> void:
	DisplayServer.clipboard_set(_apk_url)
	if _status != null:
		_status.text = "下载链接已复制。"


func _dismiss() -> void:
	if _force:
		return
	if _layer != null:
		_layer.queue_free()
		_layer = null


func _quit_game() -> void:
	get_tree().quit()


# ---------------------------------------------------------------- 小工具

func _label(txt: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", DisplayFit.ui_font(size))
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _btn(txt: String, cb: Callable, w: float, h: float, gold: bool = false) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(w, DisplayFit.touch_target(h, 52.0))
	b.add_theme_font_size_override("font_size", DisplayFit.ui_font(15))
	UISkin.style_button(b, gold, Color(0.93, 0.95, 0.98))
	b.pressed.connect(cb)
	return b