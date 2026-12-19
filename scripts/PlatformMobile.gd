extends Node
## 安卓/移动端生命周期入口（AutoLoad: PlatformMobile）。
## 处理返回键、切后台暂停、自动存档、音频焦点与关闭请求。
## 桌面端同样挂载，但通知不会触发（或由场景自行忽略）。

const BattleSave := preload("res://scripts/BattleSave.gd")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# 只在手机限 60fps；桌面/无头训练不能限帧（会拖慢 AI 基准与采样）。
	if OS.has_feature("mobile"):
		Engine.max_fps = 60


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_handle_back()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_set_audio_suspended(true)
			BattleSave.save_if_battle()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_set_audio_suspended(false)
		NOTIFICATION_WM_CLOSE_REQUEST:
			BattleSave.save_if_battle()
			get_tree().quit()


func _handle_back() -> void:
	# 桌面不接管返回键；只有 Android/iOS 才把返回变成「确认离开」。
	if not OS.has_feature("mobile"):
		return
	var tree := get_tree()
	if tree == null:
		return
	var cs: Node = tree.current_scene
	if cs != null and cs.has_method("request_back"):
		cs.request_back()
	else:
		tree.quit()


func _set_audio_suspended(v: bool) -> void:
	var ad := get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method("set_suspended"):
		ad.set_suspended(v)
	var md := get_node_or_null("/root/MusicDirector")
	if md != null and md.has_method("set_suspended"):
		md.set_suspended(v)