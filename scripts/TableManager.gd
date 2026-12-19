extends Node
## 多桌管理器：一个专用服务器进程里托管 N 个独立的 MatchServer。
##
## 每个 MatchServer 只处理自己桌号的 peer / 意图 / 快照；NetMatch 负责
## 「peer → 桌号 + side」的路由与桌位开放/关闭。控制台只跟本管理器打交道。

signal tables_changed(states: Array)
signal log_line(line: String)

const ServerScript := preload("res://scripts/MatchServer.gd")
const NetMatchScript := preload("res://scripts/NetMatch.gd")

var net: Node = null
var tables: Array = []          ## MatchServer 节点，按桌号顺序
var count := 0


func setup(n: Node, table_count: int) -> void:
	net = n
	count = clampi(table_count, 1, NetMatchScript.SERVER_MAX_TABLES)
	for i in range(count):
		var tid := str(i + 1)
		var t: Node = ServerScript.new()
		t.name = "Table%s" % tid
		t.table_id = tid
		add_child(t)
		t.log_line.connect(_on_table_log.bind(tid))
		t.room_changed.connect(_on_table_room_changed)
		tables.append(t)
		net.set_table_open(tid, true)
	if not net.net_log.is_connected(_on_net_log):
		net.net_log.connect(_on_net_log)
	for t in tables:
		t.attach(net)
	_sync_open()
	_emit()


func table(table_id: String) -> Node:
	for t in tables:
		if String(t.table_id) == String(table_id):
			return t
	return null


func states() -> Array:
	var out: Array = []
	for t in tables:
		out.append(t.room_state())
	return out


func state_of(table_id: String) -> Dictionary:
	var t := table(table_id)
	return t.room_state() if t != null else {}


func force_start(table_id: String) -> bool:
	var t := table(table_id)
	return bool(t.force_start()) if t != null else false


func force_rematch(table_id: String) -> bool:
	var t := table(table_id)
	return bool(t.force_rematch()) if t != null else false


func reset_ready(table_id: String) -> void:
	var t := table(table_id)
	if t != null:
		t.reset_ready()


## 控制台「清空此桌」：桌上客户端回开始页，状态归零并重新开放。
func reset_table(table_id: String) -> bool:
	var t := table(table_id)
	if t == null:
		return false
	net.evict_table(String(table_id))
	t.reset_table()
	_emit()
	return true


func _on_table_log(line: String, table_id: String) -> void:
	var msg := line.trim_prefix("[server] ")
	log_line.emit("[桌 %s] %s" % [table_id, msg])


func _on_net_log(msg: String) -> void:
	log_line.emit("[net] " + msg)


func _on_table_room_changed(_st: Dictionary) -> void:
	_sync_open()
	_emit()


## started / rematch 的桌不再接受新玩家；等待/大厅阶段才开放。
func _sync_open() -> void:
	for t in tables:
		var st: Dictionary = t.room_state()
		var phase := String(st.get("phase", "waiting"))
		var open := not bool(st.get("started", false)) \
			and not bool(st.get("awaiting_rematch", false)) \
			and (phase == "waiting" or phase == "lobby")
		net.set_table_open(String(t.table_id), open)


func _emit() -> void:
	tables_changed.emit(states())