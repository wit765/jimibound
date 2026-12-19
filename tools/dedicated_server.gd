extends SceneTree
## 专用联机服务器入口（无头）。
##
## 用法：
##   Godot --headless --path . --script res://tools/dedicated_server.gd
## 或双击 tools/start_server.bat / 桌面快捷方式。
##
## 本机就是服务器：客户端填 ws://<本机公网或局域网 IP>:28770。
## 公网联机需要在路由器把 TCP 28770 转发到本机，并放行 Windows 防火墙。

const NetScript := preload("res://scripts/NetMatch.gd")
const ManagerScript := preload("res://scripts/TableManager.gd")

const PORT := 28770

var net: Node = null
var manager: Node = null
var table_count := 4


func _initialize() -> void:
	# autoload 在 --script 模式下也会实例化；有就用 /root 里那个，避免重名孤岛。
	net = root.get_node_or_null("NetMatch")
	if net == null:
		net = NetScript.new()
		net.name = "NetMatch"
		root.add_child(net)

	var env_tables := int(OS.get_environment("SERVER_TABLES"))
	if env_tables > 0:
		table_count = clampi(env_tables, 1, int(NetScript.SERVER_MAX_TABLES))
	net.server_table_count = table_count
	net.net_error.connect(func(m: String) -> void: print("[net][错误] ", m))

	if not net.start_server(PORT, "ws"):
		print("[server] 启动失败：WebSocket 端口 %d 不可用。" % PORT)
		quit(1)
		return

	manager = ManagerScript.new()
	manager.name = "TableManager"
	root.add_child(manager)
	manager.log_line.connect(func(line: String) -> void: print(line))
	manager.setup(net, table_count)

	_print_banner()


func _print_banner() -> void:
	print("")
	print("============================================================")
	print(" 基米战场 · 专用联机服务器")
	print("============================================================")
	print(" 监听：WebSocket  TCP %d" % PORT)
	print(" 桌数：%d 桌（每桌 2 人，共 %d 个座位）" % [table_count, table_count * 2])
	print(" 本机地址：")
	print("   ws://127.0.0.1:%d          （本机客户端）" % PORT)
	var seen := {}
	for a in IP.get_local_addresses():
		var s := String(a)
		if s.count(".") != 3 or s.begins_with("127.") or s.begins_with("169.254."):
			continue
		var is_private: bool = s.begins_with("192.168.") or s.begins_with("10.") \
			or (s.begins_with("172.") and int(s.split(".")[1]) >= 16 \
				and int(s.split(".")[1]) <= 31)
		if not is_private or seen.has(s):
			continue
		seen[s] = true
		print("   ws://%s:%d" % [s, PORT])
	print("")
	print(" 公网联机：")
	print("   1) 在路由器把 TCP %d 转发到本机" % PORT)
	print("   2) Windows 防火墙放行 TCP %d" % PORT)
	print("   3) 告诉朋友：ws://<你的公网IP>:%d" % PORT)
	print("")
	print(" 客户端：开始页先选好自己的卡组 → 联机对战 → 输入上面的 ws:// 地址 → 加入房间")
	print("         → 进入对战 → 双方点「我已准备」自动开局（重赛由双方投票）")
	print(" 战报：终局自动落盘到 user://reports（控制台会打印绝对路径）；")
	print("       对局菜单「导出战报」会由服务器生成并回传给客户端。")
	print(" 关闭服务器：在这个窗口按 Ctrl+C")
	print("")
	print(" 注意：快照尚未按视角裁剪（建议朋友局使用）。")
	print("============================================================")
	print("")