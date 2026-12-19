extends Node
## 联机对局：房主权威（Host-Authoritative）+ 意图转发 + 快照回推。
##
## 为什么不用「两端各跑一遍逻辑 + 确定性同步」：
##   BattleSim 里有 RNG、_far_sight_bf、几十个 pending_* 隐式状态，
##   两端重放极易分叉，一旦分叉就是死局。全量快照回推是唯一真理源，永远不会分叉。
##
## 角色：
##   HOST   —— 跑唯一一份真实 BattleSim（'hotseat' 模式，双方都可被操作）；
##             收到客机意图后在本地执行，然后把整局快照推回客机。
##   CLIENT —— BattleSim 只是个「显示壳」，本地不结算任何东西；
##             每次点击都作为意图发给房主，等房主推快照回来再渲染。
##   SERVER —— 专用服务器（无头）：唯一权威 BattleSim，两个玩家都当 CLIENT；
##             按 peer 分配 side 0/1，收意图、校验、执行、按侧推快照。

signal peer_joined
signal peer_left
signal match_start_received(payload: Dictionary)
signal state_received(payload: Dictionary)
signal intent_received(method: String, args: Array)
## 专用服务器：peer → side 分配；客户端收到分配（side_assigned）。
signal peer_side_assigned(pid: int, side: int)
signal side_assigned(side: int)
## 专用服务器：客户端被分配到的桌号（assign_side 之后；局域网房主模式恒为空）。
signal table_assigned(table_id: String)
## 客户端：服务器控制台清空了本桌，客户端应退出对局回开始页。
signal table_reset_received
## 客户端：服务器所有桌位都满了 / 已开局，连接被拒绝。
signal server_full_received(msg: String)
## 专用服务器：某个客户端场景就绪 / 某个客户端发来意图（带发送方 peer id）。
signal client_ready(pid: int)
signal intent_from_received(pid: int, method: String, args: Array)
## 专用服务器：客户端提交自己的卡组 / 请求战报（带发送方）。
signal join_config_received(pid: int, payload: Dictionary)
signal report_requested_from(pid: int)
signal peer_left_from(pid: int)
## 专用服务器大厅：服务器 → 客户端推送房间状态（谁已连接 / 已准备 / 对局进度）。
signal room_state_received(payload: Dictionary)
## 专用服务器：客户端请求重赛；服务器确认后广播 rematch_starting。
signal rematch_requested_from(pid: int)
signal rematch_starting(payload: Dictionary)
signal net_error(msg: String)
signal net_log(msg: String)
## 房间号寻找结果：找到房主的 IP / 超时没找到。局域网 UDP 广播（不用填 IP）。
signal room_found(ip: String, port: int)
signal room_search_failed(code: String)
## 战报导出：客机请求 → 房主生成并回传；payload 是压缩后的 JSON/Markdown。
signal report_requested
signal report_received(payload: Dictionary)

const DEFAULT_PORT := 28765
const MAX_PEERS := 1
## 一桌仍是最多 2 人；SERVER_TABLES 决定一个服务器进程同时开几桌。
const SERVER_SEATS_PER_TABLE := 2
const SERVER_DEFAULT_TABLES := 4
const SERVER_MAX_TABLES := 16
const ROLE_NONE := ""
const ROLE_HOST := "host"
const ROLE_CLIENT := "client"
const ROLE_SERVER := "server"

## 房间号发现：房主在 UDP 28766 上听探测包并回自己的 IP；客机按房号广播找房主。
## 只走同一个局域网，跨网仍需 WebSocket / 中继（见 docs/netplay.md）。
const ROOM_DISCOVERY_PORT := 28766
## 开局数据里带着整份卡池 bundle，WebSocket 默认 64KB 缓冲会直接 ERR_OUT_OF_MEMORY。
## 只放大缓冲上限，不预分配这么多内存。
const WS_BUFFER_BYTES := 16 * 1024 * 1024
const ROOM_PROBE := "AFROOM?"
const ROOM_REPLY := "AFROOM!"
const ROOM_SEARCH_TIMEOUT_MS := 6000

## 传输模式：enet = 局域网 UDP（默认，现有面对面/同 WiFi 用法）；
## ws = WebSocket（跨公网 / 专用服务器用，RPC 与同步逻辑完全不变）。
var transport := "enet"
var role := ROLE_NONE
## 本端控制的 side：房主 0，客机 1。
var my_side := 0
var port := DEFAULT_PORT
var peer_ip := ""
var connected := false
## 房主的 6 位房间号；客机搜索时也存一份，方便 UI 显示。
var room_code := ""
## 专用服务器：peer id → side（0/1）；客户端侧为空。
var peer_sides := {}
## 专用服务器：peer id → 桌号（"1".."N"）；客户端侧为空。
var peer_tables := {}
## 专用服务器：桌号 → 是否还接受新玩家（已开局的桌会关闭，只允许原座位重连）。
var table_open := {}
## 专用服务器：一个进程同时开几桌（start_server 前设置）。
var server_table_count := SERVER_DEFAULT_TABLES
## 客户端：自己所在桌号 / 重连时希望回到的桌号。
var my_table := ""
var preferred_table := ""
## 客户端是否连的是专用服务器（收到 assign_side 后为 true）。
## 局域网房主模式永远为 false——那条路不提交卡组、战报由房主本地生成。
var dedicated := false

var _disc: PacketPeerUDP = null
var _disc_is_host := false
var _disc_code := ""
var _disc_deadline_ms := 0
var _disc_next_send_ms := 0


## 统一取 MultiplayerAPI：Godot 4 里 Node.multiplayer 在节点不在树内时是 null，
## 用 get_tree().get_multiplayer() 更稳（测试脚本里手动 new 出来也不会炸）。
func _mp() -> MultiplayerAPI:
	if is_inside_tree():
		return get_tree().get_multiplayer()
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).get_multiplayer()
	return null


func _ready() -> void:
	set_process(false)   # 只有开房/搜索房间时才需要轮询 UDP
	_bind_mp_signals()


func _bind_mp_signals() -> void:
	var mp := _mp()
	if mp == null:
		return
	if not mp.peer_connected.is_connected(_on_peer_connected):
		mp.peer_connected.connect(_on_peer_connected)
	if not mp.peer_disconnected.is_connected(_on_peer_disconnected):
		mp.peer_disconnected.connect(_on_peer_disconnected)
	if not mp.connected_to_server.is_connected(_on_connected_to_server):
		mp.connected_to_server.connect(_on_connected_to_server)
	if not mp.connection_failed.is_connected(_on_connection_failed):
		mp.connection_failed.connect(_on_connection_failed)
	if not mp.server_disconnected.is_connected(_on_server_disconnected):
		mp.server_disconnected.connect(_on_server_disconnected)


# ---------------------------------------------------------------- 生命周期

func is_host() -> bool:
	return role == ROLE_HOST


func is_client() -> bool:
	return role == ROLE_CLIENT


func is_server() -> bool:
	return role == ROLE_SERVER


## 本端是否处于联机对局中（没连上也算，比如还在等待）。
func is_active() -> bool:
	return role != ROLE_NONE


## t = "enet"（默认，局域网）或 "ws"（公网 / 专用服务器）。RPC 与同步逻辑不区分。
func start_host(p: int = DEFAULT_PORT, code: String = "", t: String = "enet") -> bool:
	_shutdown_peer()
	transport = _norm_transport(t)
	var peer: MultiplayerPeer
	if transport == "ws":
		var wsp := WebSocketMultiplayerPeer.new()
		_ws_tune(wsp)
		var werr := wsp.create_server(p)
		if werr != OK:
			net_error.emit("开房失败：WebSocket 端口 %d 不可用（%s）。" % [p, error_string(werr)])
			return false
		peer = wsp
	else:
		var enet := ENetMultiplayerPeer.new()
		var err := enet.create_server(p, MAX_PEERS)
		if err != OK:
			net_error.emit("开房失败：端口 %d 不可用（%s）。换个端口或检查防火墙。" % [p, error_string(err)])
			return false
		peer = enet
	var mp := _mp()
	if mp == null:
		net_error.emit("网络上下文未就绪（节点不在场景树内）")
		return false
	_bind_mp_signals()
	mp.multiplayer_peer = peer
	role = ROLE_HOST
	my_side = 0
	my_table = ""
	preferred_table = ""
	dedicated = false
	port = p
	connected = false
	var c := String(code).strip_edges()
	room_code = c if c != "" else _make_room_code()
	# 房间号广播只在同一局域网有意义；跨公网由大厅/直填地址替代。
	if transport == "enet":
		_start_room_listener()
	net_log.emit("房间已开启 · 传输 %s · 房号 %s · 端口 %d · 本机 IP %s" %
		[transport, room_code, p, local_ip()])
	return true


## 专用服务器：无本地玩家，只跑权威模拟。两个客户端都走 CLIENT 路径。
## 默认 ws（跨公网）；同机/同网调试也可传 "enet"。
func start_server(p: int = DEFAULT_PORT, t: String = "ws") -> bool:
	_stop_discovery()
	_shutdown_peer()
	transport = _norm_transport(t)
	var peer: MultiplayerPeer
	if transport == "ws":
		var wsp := WebSocketMultiplayerPeer.new()
		_ws_tune(wsp)
		var werr := wsp.create_server(p)
		if werr != OK:
			net_error.emit("服务器启动失败：WebSocket 端口 %d 不可用（%s）。" % [p, error_string(werr)])
			return false
		peer = wsp
	else:
		var enet := ENetMultiplayerPeer.new()
		var max_peers := maxi(SERVER_SEATS_PER_TABLE, server_table_count * SERVER_SEATS_PER_TABLE)
		var err := enet.create_server(p, max_peers)
		if err != OK:
			net_error.emit("服务器启动失败：端口 %d 不可用（%s）。" % [p, error_string(err)])
			return false
		peer = enet
	var mp := _mp()
	if mp == null:
		net_error.emit("网络上下文未就绪（节点不在场景树内）")
		return false
	_bind_mp_signals()
	mp.multiplayer_peer = peer
	role = ROLE_SERVER
	my_side = -1
	my_table = ""
	preferred_table = ""
	dedicated = true
	port = p
	connected = false
	peer_sides.clear()
	peer_tables.clear()
	table_open.clear()
	server_table_count = clampi(server_table_count, 1, SERVER_MAX_TABLES)
	for i in range(server_table_count):
		table_open[str(i + 1)] = true
	net_log.emit("专用服务器已开启 · 传输 %s · 端口 %d · %d 桌" %
		[transport, p, server_table_count])
	return true


## ip 可以是 IP / 主机名，也可以直接传 "ws://host:port"（ws 模式）。
## preferred 为空 = 新玩家；重连时传上次的桌号，服务器优先把原座位还给你。
func start_client(ip: String, p: int = DEFAULT_PORT, t: String = "enet",
		preferred: String = "") -> bool:
	_stop_discovery()
	_shutdown_peer()
	transport = _norm_transport(t)
	var peer: MultiplayerPeer
	if transport == "ws":
		var url := String(ip).strip_edges()
		if url == "":
			net_error.emit("连接失败：服务器地址为空")
			return false
		if not url.begins_with("ws://") and not url.begins_with("wss://"):
			url = "ws://%s:%d" % [url, p]
		var wsp := WebSocketMultiplayerPeer.new()
		_ws_tune(wsp)
		var werr := wsp.create_client(url)
		if werr != OK:
			net_error.emit("连接失败：%s（%s）" % [url, error_string(werr)])
			return false
		peer = wsp
	else:
		var enet := ENetMultiplayerPeer.new()
		var err := enet.create_client(ip, p)
		if err != OK:
			net_error.emit("连接失败：%s（%s）" % [ip, error_string(err)])
			return false
		peer = enet
	var mp := _mp()
	if mp == null:
		net_error.emit("网络上下文未就绪（节点不在场景树内）")
		return false
	_bind_mp_signals()
	mp.multiplayer_peer = peer
	role = ROLE_CLIENT
	my_side = 1
	my_table = ""
	preferred_table = String(preferred)
	dedicated = false
	port = p
	peer_ip = ip
	connected = false
	if transport == "ws":
		net_log.emit("正在连接 %s（WebSocket）…" % ip)
	else:
		net_log.emit("正在连接 %s:%d …" % [ip, p])
	return true


static func _norm_transport(t: String) -> String:
	var s := String(t).strip_edges().to_lower()
	return "ws" if (s == "ws" or s == "wss") else "enet"


## WebSocket 单包上限：开局 bundle 是 MB 级，默认 64KB 会拒发。
static func _ws_tune(wsp: WebSocketMultiplayerPeer) -> void:
	wsp.inbound_buffer_size = WS_BUFFER_BYTES
	wsp.outbound_buffer_size = WS_BUFFER_BYTES


func shutdown() -> void:
	_stop_discovery()
	_shutdown_peer()
	role = ROLE_NONE
	my_side = 0
	my_table = ""
	preferred_table = ""
	dedicated = false
	connected = false
	room_code = ""
	peer_sides.clear()
	peer_tables.clear()
	table_open.clear()


func _shutdown_peer() -> void:
	var mp := _mp()
	if mp != null:
		if mp.multiplayer_peer != null and not (mp.multiplayer_peer is OfflineMultiplayerPeer):
			mp.multiplayer_peer.close()
		mp.multiplayer_peer = OfflineMultiplayerPeer.new()
	connected = false


# ---------------------------------------------------------------- 发送

## 房主 → 客机：开局数据（卡池/构造/种子），客机据此重建自己的显示壳。
func send_match_start(bundle: Dictionary, setup: Dictionary, seed_value: int) -> void:
	if not is_host() or not connected:
		return
	var payload := {
		"bundle": bundle.duplicate(true),
		"setup": setup.duplicate(true),
		"seed": seed_value,
	}
	# 房主 → 所有客机：必须逐个 rpc_id(对端 id)。rpc_id(1) 在房主视角是「发给自己」，
	# Godot 会直接报 "RPC on yourself is not allowed"（server 的 unique_id 恒为 1）。
	for pid in _peer_ids():
		_rpc_match_start.rpc_id(int(pid), payload)


## 房主 → 客机：整局状态快照。
func send_state(snapshot: Dictionary, meta: Dictionary) -> void:
	if not is_host() or not connected:
		return
	var payload := {"snapshot": snapshot, "meta": meta}
	for pid in _peer_ids():
		_rpc_state.rpc_id(int(pid), payload)


## 客机 → 房主：一次操作意图。
func send_intent(method: String, args: Array) -> void:
	if not is_client() or not connected:
		return
	_rpc_intent.rpc_id(1, method, args)


## 当前连接的对端 id 列表（房主侧用来逐个推送）。
func _peer_ids() -> Array:
	var mp := _mp()
	if mp == null:
		return []
	return mp.get_peers()


## 客机 → 房主：客机已就绪（场景已建好，可以收开局数据了）。
func send_ready() -> void:
	if not is_client() or not connected:
		return
	_rpc_client_ready.rpc_id(1)


## 专用服务器客户端：提交自己这侧的卡组 / 符文 / 传奇 / 战场。
## 局域网客机不调用（卡组由房主决定）。
func send_join_config(payload: Dictionary) -> void:
	if not is_client() or not connected:
		return
	_rpc_join_config.rpc_id(1, payload.duplicate(true))


## 客机 → 房主：请求完整战报（房主权威 sim 才有完整 battle_log）。
func request_report() -> void:
	if not is_client() or not connected:
		return
	_rpc_report_request.rpc_id(1)


## 房主 → 客机：把压缩后的战报数据发回去。
func send_report(payload: Dictionary) -> void:
	if not is_host() or not connected:
		return
	for pid in _peer_ids():
		_rpc_report.rpc_id(int(pid), payload)


# ---------------------------------------------------------------- 专用服务器

## 服务器 → 指定客户端：开局数据（重连时也靠它补发）。
func send_match_start_to(pid: int, bundle: Dictionary, setup: Dictionary, seed_value: int) -> void:
	if not is_server() or int(pid) <= 1:
		return
	_rpc_match_start.rpc_id(int(pid), {
		"bundle": bundle.duplicate(true),
		"setup": setup.duplicate(true),
		"seed": seed_value,
	})


## 服务器 → 指定客户端：整局快照。
func send_state_to(pid: int, snapshot: Dictionary, meta: Dictionary) -> void:
	if not is_server() or int(pid) <= 1:
		return
	_rpc_state.rpc_id(int(pid), {"snapshot": snapshot, "meta": meta})


## 服务器 → 指定客户端：压缩后的完整战报。
func send_report_to(pid: int, payload: Dictionary) -> void:
	if not is_server() or int(pid) <= 1:
		return
	_rpc_report.rpc_id(int(pid), payload)


## 服务器 → 指定客户端：大厅 / 对局状态（准备、座位、进度）。不含快照，体量很小。
func send_room_state_to(pid: int, payload: Dictionary) -> void:
	if not is_server() or int(pid) <= 1:
		return
	_rpc_room_state.rpc_id(int(pid), payload)


## 客户端 → 服务器：请求重赛（双方都请求，或服务器控制台强制后生效）。
func request_rematch() -> void:
	if not is_client() or not connected:
		return
	_rpc_rematch_request.rpc_id(1)


## 服务器 → 指定客户端：重赛已获准，客户端可以重开对局场景。
func send_rematch_to(pid: int, payload: Dictionary) -> void:
	if not is_server() or int(pid) <= 1:
		return
	_rpc_rematch_start.rpc_id(int(pid), payload.duplicate(true))


## 服务器：当前已分配 side 的 peer 列表（含正在重连的 pending peer）。
func server_peer_ids() -> Array:
	return peer_sides.keys()


## 服务器：当前真正还连着的 peer。断线回调里 peer_sides 还没清，
## 直接按 server_peer_ids 推包会打到「刚断开的 peer」上报错。
func connected_peer_ids() -> Array:
	return _peer_ids() if is_server() else []


func side_of_peer(pid: int) -> int:
	return int(peer_sides.get(int(pid), -1))


## 兼容旧调用：全局唯一 side（单桌模式）。多桌请用 table_peer_of_side。
func peer_of_side(side: int) -> int:
	for pid in peer_sides.keys():
		if int(peer_sides[pid]) == side:
			return int(pid)
	return 0


# ---------------------------------------------------------------- 桌号路由（专用服务器）

func table_ids() -> Array:
	var out: Array = []
	for i in range(server_table_count):
		out.append(str(i + 1))
	return out


func table_of_peer(pid: int) -> String:
	return String(peer_tables.get(int(pid), ""))


## 某桌当前真正在线的 peer（不含刚断开的）。
func table_peer_ids(table_id: String) -> Array:
	var out: Array = []
	var alive := _peer_ids() if is_server() else []
	for pid in peer_tables.keys():
		if String(peer_tables[pid]) != String(table_id):
			continue
		if is_server() and not alive.has(int(pid)):
			continue
		if int(peer_sides.get(pid, -1)) < 0:
			continue
		out.append(int(pid))
	return out


func table_peer_of_side(table_id: String, side: int) -> int:
	for pid in table_peer_ids(table_id):
		if int(peer_sides.get(pid, -1)) == int(side):
			return int(pid)
	return 0


func set_table_open(table_id: String, open: bool) -> void:
	table_open[String(table_id)] = open


func is_table_open(table_id: String) -> bool:
	return bool(table_open.get(String(table_id), true))


## 落座策略：
##   1) 重连带 preferred，且原桌还有空位 → 回原桌（即使该桌已开局）；
##   2) 否则优先填「还开放」的桌（未开局的 waiting/lobby），先到先坐；
##   3) 都满 → 拒绝。
func _pick_table_seat(preferred: String) -> Array:
	var pref := String(preferred).strip_edges()
	if pref != "" and table_ids().has(pref):
		var side := _free_side(pref)
		if side >= 0:
			return [pref, side]
	for tid in table_ids():
		if not is_table_open(tid):
			continue
		var side2 := _free_side(tid)
		if side2 >= 0:
			return [tid, side2]
	return []


func _kick_pending_peer(pid: int) -> void:
	# 0.3s 内如果它已经重新 hello 落座，就不要误踢。
	if int(peer_sides.get(int(pid), -1)) >= 0:
		return
	var mp := _mp()
	if mp != null and mp.multiplayer_peer != null \
			and not (mp.multiplayer_peer is OfflineMultiplayerPeer):
		mp.multiplayer_peer.disconnect_peer(int(pid))
	peer_sides.erase(int(pid))
	peer_tables.erase(int(pid))


func _free_side(table_id: String) -> int:
	var used := {}
	for pid in peer_tables.keys():
		if String(peer_tables[pid]) == String(table_id):
			used[int(peer_sides.get(pid, -1))] = true
	if not used.has(0):
		return 0
	if not used.has(1):
		return 1
	return -1


## 控制台「清空这张桌」：通知桌上的客户端回开始页，并立刻断开连接。
## 服务器随后可以把这个桌位重新放回开放池。
func evict_table(table_id: String) -> void:
	if not is_server():
		return
	var pids := table_peer_ids(table_id)
	for pid in pids:
		_rpc_table_closed.rpc_id(int(pid))
	# 等可靠 RPC 到达客户端再断，否则客户端可能只看到「连接断开」。
	for pid in pids:
		get_tree().create_timer(0.3).timeout.connect(_evict_peer.bind(int(pid)))
	net_log.emit("桌 %s 已清空" % table_id)


func _evict_peer(pid: int) -> void:
	var mp := _mp()
	if mp != null and mp.multiplayer_peer != null \
			and not (mp.multiplayer_peer is OfflineMultiplayerPeer):
		mp.multiplayer_peer.disconnect_peer(int(pid))
	peer_sides.erase(int(pid))
	peer_tables.erase(int(pid))
	connected = peer_sides.size() > 0


# ---------------------------------------------------------------- RPC

@rpc("any_peer", "call_remote", "reliable")
func _rpc_match_start(payload: Dictionary) -> void:
	if not is_client():
		return
	match_start_received.emit(payload)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_state(payload: Dictionary) -> void:
	if not is_client():
		return
	state_received.emit(payload)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_intent(method: String, args: Array) -> void:
	if is_server():
		intent_from_received.emit(_sender(), method, args)
		return
	if not is_host():
		return
	intent_received.emit(method, args)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_ready() -> void:
	if is_server():
		client_ready.emit(_sender())
		return
	if not is_host():
		return
	peer_joined.emit()


## 客户端 → 服务器：请求落座。preferred = 重连时想回到的原桌号，空 = 新玩家。
@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(preferred: String) -> void:
	if not is_server():
		return
	var pid := _sender()
	# 已落座（>=0）或已被拒绝（-2）都不再处理；-1 / 不存在才是待落座。
	if peer_sides.has(pid) and int(peer_sides[pid]) != -1:
		return
	var pick := _pick_table_seat(preferred)
	if pick.is_empty():
		net_log.emit("拒绝连接（peer %d）：所有桌位都已满或已开局" % pid)
		_rpc_server_full.rpc_id(pid, "服务器已满：所有桌位都在对局中或已坐满，请稍后再试。")
		# 给可靠 RPC 一点发送时间，再断开；否则客户端可能只看到「连接断开」。
		get_tree().create_timer(0.3).timeout.connect(_kick_pending_peer.bind(pid))
		return
	var table_id := String(pick[0])
	var side := int(pick[1])
	peer_tables[pid] = table_id
	peer_sides[pid] = side
	net_log.emit("玩家 %d 落座：桌 %s · side %d（peer %d）" % [side + 1, table_id, side, pid])
	_rpc_assign_side.rpc_id(pid, side, table_id)
	peer_side_assigned.emit(pid, side)


## 服务器 → 客户端：你坐哪一桌、哪一侧（0/1）。只允许权威端下发。
@rpc("authority", "call_remote", "reliable")
func _rpc_assign_side(side: int, table_id: String) -> void:
	if not is_client():
		return
	my_side = side
	my_table = String(table_id)
	dedicated = true
	net_log.emit("服务器分配：桌 %s · 玩家 %d（side %d）" % [table_id, side + 1, side])
	table_assigned.emit(my_table)
	side_assigned.emit(side)


## 服务器 → 客户端：这张桌已被控制台清空，请回开始页。
@rpc("authority", "call_remote", "reliable")
func _rpc_table_closed() -> void:
	if not is_client():
		return
	net_log.emit("服务器已关闭本桌")
	table_reset_received.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_server_full(msg: String) -> void:
	if not is_client():
		return
	net_log.emit(msg)
	server_full_received.emit(msg)


## 客户端 → 服务器：自己这侧的卡组配置（服务器按 peer 的 side 落座）。
@rpc("any_peer", "call_remote", "reliable")
func _rpc_join_config(payload: Dictionary) -> void:
	if not is_server():
		return
	join_config_received.emit(_sender(), payload)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_report_request() -> void:
	if is_server():
		report_requested_from.emit(_sender())
		return
	if not is_host():
		return
	report_requested.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_report(payload: Dictionary) -> void:
	if not is_client():
		return
	report_received.emit(payload)


## 服务器 → 客户端：大厅 / 对局状态。
@rpc("any_peer", "call_remote", "reliable")
func _rpc_room_state(payload: Dictionary) -> void:
	if not is_client():
		return
	room_state_received.emit(payload)


## 客户端 → 服务器：请求重赛。
@rpc("any_peer", "call_remote", "reliable")
func _rpc_rematch_request() -> void:
	if not is_server():
		return
	rematch_requested_from.emit(_sender())


## 服务器 → 客户端：重赛获准，准备重开。
@rpc("any_peer", "call_remote", "reliable")
func _rpc_rematch_start(payload: Dictionary) -> void:
	if not is_client():
		return
	rematch_starting.emit(payload)


# ---------------------------------------------------------------- 回调

func _sender() -> int:
	var mp := _mp()
	return int(mp.get_remote_sender_id()) if mp != null else 0


func _side_taken(side: int) -> bool:
	for pid in peer_sides.keys():
		if int(peer_sides[pid]) == side:
			return true
	return false


func _on_peer_connected(id: int) -> void:
	if is_server():
		if peer_sides.size() >= server_table_count * SERVER_SEATS_PER_TABLE:
			net_log.emit("拒绝多余连接（peer %d）：%d 桌已满" % [id, server_table_count])
			# -2 = 已拒绝的 pending peer；避免它随后发的 hello 再走一遍拒绝流程。
			peer_sides[id] = -2
			_rpc_server_full.rpc_id(id, "服务器已满：所有桌位都在对局中或已坐满，请稍后再试。")
			get_tree().create_timer(0.3).timeout.connect(_kick_pending_peer.bind(id))
			return
		# 先挂上车，等客户端发 hello（可带重连桌号）再分配桌与座位。
		peer_sides[id] = -1
		connected = true
		net_log.emit("客户端已连接（peer %d），等待落座…" % id)
		return
	if not is_host():
		return
	connected = true
	net_log.emit("对方已连接（peer %d）" % id)
	peer_joined.emit()


func _on_peer_disconnected(id: int) -> void:
	if is_server():
		# 断开回调里仍让 MatchServer 读到该 peer 的桌号；之后再释放座位。
		peer_left_from.emit(id)
		peer_sides.erase(id)
		peer_tables.erase(id)
		connected = peer_sides.size() > 0
		net_log.emit("玩家已断开（peer %d）" % id)
		peer_left.emit()
		return
	if not is_host():
		return
	connected = false
	net_log.emit("对方已断开（peer %d）" % id)
	peer_left.emit()


func _on_connected_to_server() -> void:
	connected = true
	net_log.emit("已连上服务器")
	# 先发 hello：重连时带原桌号，服务器优先把原座位还回来。
	_rpc_hello.rpc_id(1, preferred_table)
	peer_joined.emit()


func _on_connection_failed() -> void:
	connected = false
	net_error.emit("连不上服务器/房主：确认地址、端口与防火墙（%s:%d）。" % [peer_ip, port])


func _on_server_disconnected() -> void:
	connected = false
	net_log.emit("与服务器/房主断开")
	peer_left.emit()


# ---------------------------------------------------------------- 房间号发现（局域网 UDP 广播）

## 客机：按 6 位房号在局域网里广播找房主。
## 找到后发 room_found(房主 IP, 端口)，再由调用方 start_client()；
## 找不到会发 room_search_failed(code)。返回 false = UDP 起不来。
func search_room(code: String, timeout_ms: int = ROOM_SEARCH_TIMEOUT_MS) -> bool:
	_stop_discovery()
	var c := String(code).strip_edges()
	if c == "":
		return false
	var udp := PacketPeerUDP.new()
	var err := udp.bind(0)
	if err != OK:
		net_error.emit("搜索房间失败：无法打开 UDP 端口（%s）" % error_string(err))
		return false
	udp.set_broadcast_enabled(true)
	_disc = udp
	_disc_is_host = false
	_disc_code = c
	room_code = c
	_disc_deadline_ms = Time.get_ticks_msec() + maxi(1500, timeout_ms)
	_send_room_probe()
	set_process(true)
	net_log.emit("正在搜索房间 %s …" % c)
	return true


func cancel_room_search() -> void:
	_stop_discovery()


## 房主：在发现端口上听探测包；房号匹配就回自己的 IP + 对局端口。
## 端口被占用（例如同机开了第二个房）时安静降级，IP 直连仍然可用。
func _start_room_listener() -> void:
	_stop_discovery()
	var udp := PacketPeerUDP.new()
	var err := udp.bind(ROOM_DISCOVERY_PORT)
	if err != OK:
		net_log.emit("房间号广播不可用（UDP %d 被占用），可改用 IP 直连" % ROOM_DISCOVERY_PORT)
		return
	_disc = udp
	_disc_is_host = true
	_disc_code = room_code
	set_process(true)


func _stop_discovery() -> void:
	if _disc != null:
		_disc.close()
		_disc = null
	_disc_is_host = false
	_disc_code = ""
	_disc_deadline_ms = 0
	set_process(false)


func _process(_delta: float) -> void:
	if _disc == null:
		set_process(false)
		return
	var now := Time.get_ticks_msec()
	while _disc.get_available_packet_count() > 0:
		var from_ip := _disc.get_packet_ip()
		var from_port := _disc.get_packet_port()
		var txt := _disc.get_packet().get_string_from_utf8()
		if _disc_is_host:
			if txt.begins_with(ROOM_PROBE) \
					and txt.substr(ROOM_PROBE.length()).strip_edges() == _disc_code:
				# 回包只发给探测方（单播），不要广播。
				_disc.set_dest_address(from_ip, from_port)
				_disc.put_packet(("%s%s|%d" % [ROOM_REPLY, _disc_code, port]).to_utf8_buffer())
		elif txt.begins_with(ROOM_REPLY):
			var body := txt.substr(ROOM_REPLY.length()).strip_edges()
			var parts := body.split("|")
			if parts.size() >= 2 and String(parts[0]) == _disc_code:
				var host_port := int(parts[1])
				if host_port <= 0:
					host_port = DEFAULT_PORT
				var host_ip := from_ip
				_stop_discovery()
				room_found.emit(host_ip, host_port)
				return
	if not _disc_is_host and _disc != null:
		if now >= _disc_deadline_ms:
			var c := _disc_code
			_stop_discovery()
			room_search_failed.emit(c)
		elif now >= _disc_next_send_ms:
			_send_room_probe()


func _send_room_probe() -> void:
	if _disc == null:
		return
	_disc_next_send_ms = Time.get_ticks_msec() + 450
	var data := (ROOM_PROBE + _disc_code).to_utf8_buffer()
	# 255.255.255.255 + 各网卡的 /24 广播 + 本机回环（同机双开自测用）。
	var targets: Array = ["255.255.255.255", "127.0.0.1"]
	for a in IP.get_local_addresses():
		var s := String(a)
		if s.count(".") != 3:
			continue
		if s.begins_with("192.168.") or s.begins_with("10.") \
				or (s.begins_with("172.") and not s.begins_with("172.17.")):
			var bits := s.split(".")
			targets.append("%s.%s.%s.255" % [bits[0], bits[1], bits[2]])
	for t in targets:
		_disc.set_dest_address(String(t), ROOM_DISCOVERY_PORT)
		_disc.put_packet(data)


static func _make_room_code() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return str(rng.randi_range(100000, 999999))


# ---------------------------------------------------------------- 工具

## 找一个可用的局域网 IPv4 地址，显示给对面输入。
func local_ip() -> String:
	for a in IP.get_local_addresses():
		var s := String(a)
		if s.begins_with("192.168.") or s.begins_with("10."):
			return s
	for a in IP.get_local_addresses():
		var s2 := String(a)
		if s2.begins_with("172.") and not s2.begins_with("172.17."):
			return s2
	return "127.0.0.1"
