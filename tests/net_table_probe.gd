extends SceneTree
## 多桌落座探针：连上专用服务器，打印服务器分配的桌号 / side，然后退出。
## 用 4 个实例同时跑，配合 SERVER_TABLES=2 可验证两张桌各坐两人。
##
## 用法：
##   SERVER_TABLES=2 Godot --headless --script res://tools/dedicated_server.gd
##   NET_PORT=28770 Godot --headless --script res://tests/net_table_probe.gd   （跑 4 次）

const NetScript := preload("res://scripts/NetMatch.gd")

var net: Node
var t0 := 0
var printed := false


func _initialize() -> void:
	t0 = Time.get_ticks_msec()
	net = root.get_node_or_null("NetMatch")
	if net == null:
		net = NetScript.new()
		net.name = "NetMatch"
		root.add_child(net)
	net.server_full_received.connect(_on_full)
	var prt := int(OS.get_environment("NET_PORT"))
	if prt <= 0 or OS.get_environment("NET_PORT") == "":
		prt = 28770
	net.start_client("127.0.0.1", prt, "ws")


func _on_full(msg: String) -> void:
	printed = true
	print("TABLE_PROBE full=%s" % msg)


func _process(_d: float) -> bool:
	var el := Time.get_ticks_msec() - t0
	if not printed and String(net.my_table) != "":
		printed = true
		print("TABLE_PROBE table=%s side=%d" % [String(net.my_table), int(net.my_side)])
	if printed and el > 6500:
		return true
	if el > 10000:
		print("TABLE_PROBE timeout connected=%s table=%s" %
			[str(net.connected), String(net.my_table)])
		return true
	return false