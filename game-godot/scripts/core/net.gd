extends Node
## 联机：ENet 直连，参考 Minecraft Java 的直连方式。
## 主机即服务器；客户端直连 IP:端口（默认 25565）。人数上限默认 64，可用项目设置 net/max_players 改。
## 地址支持 IPv4、IPv6、域名：1.2.3.4:25565 / [2001:db8::1]:25565 / 裸 2001:db8::1 / example.com:25565
## 主机默认绑 "::"，在 Windows/Linux 上都是双栈，同一个端口同时接受 IPv4 与 IPv6 客户端。
## 模型：世界几何按同一种子在各端确定性生成；实体/掉落/切出点由主机模拟并广播；
## 玩家各自模拟自身状态，变换与聊天经 RPC 同步。

signal connect_ok
signal connect_fail
signal peer_list_changed
signal chat_line(from_name, text)
signal kicked
signal lan_found(list)   # 局域网发现列表变化

const LanBeacon := preload("res://scripts/core/lan_beacon.gd")
const PickupScript := preload("res://scripts/world/pickup.gd")

## ENet 超时三件套：重传上限 64 次、最小等待 5 秒、最大等待 60 秒。
##
## 为什么两端必须用同一组值：ENet 判定一个 peer 掉线，看的是「发出去的可靠命令
## 多久没等到确认」。两端窗口不一样时，窄的那一端会先判死并断开，宽的那一端还
## 认为连接正常。旧代码只给客户端设了 64/5000/60000，服务端一直吃默认的
## 32/5000/30000，结果就是客户端固定几分钟后掉线，服务端 peers 仍是 1。
##
## 为什么要在 peer 连上之后设：set_timeout 作用于单个 ENetPacketPeer，peer 对象
## 在连接建立时才存在。服务端在 _on_peer_connected 里拿到新 peer，客户端在
## _on_connected_to_server 里拿到 id=1 的 host peer。
const ENET_TIMEOUT_LIMIT := 64
const ENET_TIMEOUT_MIN := 5000
const ENET_TIMEOUT_MAX := 60000

## 心跳与清扫的周期。两者都用 Time.get_ticks_msec() 的绝对截止点排队，
## 和帧率解耦：旧写法把 _sweep_t 嵌在 _hb_t 的 1 秒门里，每 1 秒只累加
## 一帧的 delta，实际清扫周期变成 2.0/delta（60fps 下约 120 秒），帧率一变
## 周期就跟着变。服务端最长要等 8 秒收不到心跳才踢人，清扫周期必须稳定在 2 秒。
const HB_INTERVAL_MS := 1000
const SWEEP_INTERVAL_MS := 2000
const PEER_DEAD_MS := 8000

## 客户端能上报的东西都要设上限，否则一个改过的客户端就能把别人的画面搞乱。
const MAX_NAME_LEN := 24          # 名字最多 24 个字，聊天框和头顶标签都放得下
const HELLO_MIN_GAP_MS := 5000    # 同一个 peer 两次 hello 至少隔 5 秒
const TF_MAX_SPEED := 48.0        # 位置更新允许的最大速度，米/秒（冲刺约 7，留足余量）
const LOOT_REACH := 5.0           # 捡东西时，服务端认可的最大距离（米）
const SAVE_TTL_MS := 600000       # 断线存档保留 10 分钟，超时不再认

## 人数上限。默认 64，可在项目设置里加 net/max_players 覆盖。
## 原来写死 1024，ENet 会照单全收，满员后既没有提示也没有拒绝。
const DEFAULT_MAX_PLAYERS := 64
const MAX_RECONNECT := 3          # 连不上时最多重试 3 次，间隔 1/2/4 秒
## 分块补给的 uid 从 1<<44 起（见 chunk_streamer.gd 的 CHUNK_UID_BASE）。
## 比它小的是动态掉落：手工层里随机刷的、玩家丢的那些。
const DYNAMIC_UID_MAX := 1 << 44
## 同一个 peer 两次索要场上掉落至少隔 5 秒（跟 HELLO_MIN_GAP_MS 一样的道理）。
const LOOT_REQ_MIN_GAP_MS := 5000

var is_server := false
var connected := false
var peers := {}   # id -> {"name":..., "level":..., "pos":Vector3, "yaw":float}
var my_name := ""
var remote_avatars := {}  # id -> Node3D
var entity_net := {}      # net_id -> entity Node（客户端镜像）
var next_entity_id := 1
var hb_sent := 0
var hb_recv := 0
var ping_ms := 0        # 客户端到主机的往返延迟；服务端每个 peer 各存一份
var last_addr := ""
var last_port := 25565
var _reconnect_tries := 0
var _reconnecting := false
var _retry_pending := false
var _no_reconnect := false
var _session := 0          # 每次 close_game 自增，用来作废还没落地的重试定时器
var _next_hb_ms := 0
var _next_sweep_ms := 0
var _boot_ms := 0
var _stats_log := false    # 设了环境变量 BACKROOMS_NET_STATS 就每秒打一行状态
var _next_stats_ms := 0
var _last_hello := {}    # peer id -> 上次 hello 的毫秒时间
var _last_loot_req := {} # peer id -> 上次索要场上掉落的毫秒时间
var _level_ids := {}     # 关卡白名单缓存
var _saved := {}         # 服务端：名字 -> 掉线时的位置与层号
var _lan = null
var lan_servers := []   # [{name, addr, port, age}] 局域网里发现的主机
## 切出点的全局编号。主机每层都从 1 开始编号的话，换层之后新层的 1 号
## 会跟旧层的 1 号撞上，客户端按号收点就会收错。
var _tear_uid_seq := 1

func _ready() -> void:
	_boot_ms = Time.get_ticks_msec()
	_stats_log = OS.has_environment("BACKROOMS_NET_STATS")
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_lan = LanBeacon.new()
	_lan.name = "LanBeacon"
	add_child(_lan)
	_lan.found.connect(_on_lan_found)

## 当前允许的最大人数
func max_players() -> int:
	var v := int(ProjectSettings.get_setting("net/max_players", DEFAULT_MAX_PLAYERS))
	return clampi(v, 1, 4096)

## bind_ip 默认 "::"（双栈）。要只开 IPv4 就传 "0.0.0.0"，只开 IPv6 传 "::1" 之外的全局地址。
func host_game(port: int, my_nm: String, bind_ip := "::") -> bool:
	var cap := max_players()
	var p := ENetMultiplayerPeer.new()
	p.set_bind_ip(bind_ip)
	var err := p.create_server(port, cap)
	if err != OK and bind_ip == "::":
		# 少数环境不支持 IPv6，退回只监听 IPv4，避免开不了房
		p = ENetMultiplayerPeer.new()
		p.set_bind_ip("0.0.0.0")
		err = p.create_server(port, cap)
	if err != OK:
		return false
	multiplayer.multiplayer_peer = p
	is_server = true
	connected = true
	my_name = my_nm
	last_port = port
	_no_reconnect = false
	_reconnect_tries = 0
	Game.is_multi = true
	_next_hb_ms = Time.get_ticks_msec() + HB_INTERVAL_MS
	_next_sweep_ms = Time.get_ticks_msec() + SWEEP_INTERVAL_MS
	if _lan != null:
		_lan.announce(port, my_nm)
	return true

## addr 里可以自带端口（[::1]:25565 / 1.2.3.4:25565），带了就以它为准
## is_retry 为 true 表示这次是自动重连，别把重试计数清零。
func join_game(addr: String, port: int, my_nm: String, is_retry := false) -> bool:
	if not is_retry:
		_reconnect_tries = 0
		_reconnecting = false
		_no_reconnect = false
	var pa := split_addr(addr, port)
	var host := str(pa["host"])
	var prt := int(pa["port"])
	if host == "":
		host = "127.0.0.1"
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(host, prt)
	last_addr = host
	last_port = prt
	if err != OK:
		return false
	multiplayer.multiplayer_peer = p
	is_server = false
	my_name = my_nm
	Game.is_multi = true
	if _lan != null:
		_lan.stop_announce()
	return true

func close_game() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	is_server = false
	connected = false
	_reconnecting = false
	_retry_pending = false
	_session += 1
	peers.clear()
	# 先 queue_free 再清字典，否则镜像节点留在场景里没人回收
	_clear_remote_nodes()
	_last_hello.clear()
	_saved.clear()
	Game.is_multi = false
	if _lan != null:
		_lan.stop_announce()

# ---- 地址工具 ----
## "1.2.3.4:25565" / "[2001:db8::1]:25565" / "2001:db8::1" / "example.com" -> {host, port}
static func split_addr(text: String, def_port: int) -> Dictionary:
	var s := text.strip_edges()
	if s == "":
		return {"host": "", "port": def_port}
	if s.begins_with("["):
		var e := s.find("]")
		if e > 0:
			var h := s.substr(1, e - 1)
			var rest := s.substr(e + 1).strip_edges()
			if rest.begins_with(":"):
				var ps := rest.substr(1).strip_edges()
				return {"host": h, "port": int(ps) if ps != "" else def_port}
			return {"host": h, "port": def_port}
	var colons := s.count(":")
	if colons == 0:
		return {"host": s, "port": def_port}
	if colons == 1:
		var i := s.find(":")
		var p2 := s.substr(i + 1).strip_edges()
		return {"host": s.substr(0, i), "port": int(p2) if p2 != "" else def_port}
	# 冒号 >= 2 视为裸 IPv6，端口用默认值
	return {"host": s, "port": def_port}

static func is_ipv6(h: String) -> bool:
	return h.count(":") >= 2

static func fmt_addr(h: String, port: int) -> String:
	if is_ipv6(h):
		return "[" + h + "]:" + str(port)
	return h + ":" + str(port)

## 本机所有可能被外部连到的地址，供开房时显示给对方
static func local_addresses() -> Array:
	var out := []
	var seen := {}
	for a in IP.get_local_addresses():
		if a.begins_with("127.") or a == "::1" or a == "0:0:0:0:0:0:0:1" or a.begins_with("0."):
			continue
		if a.begins_with("169.254."):
			continue
		if a.begins_with("fe80"):
			continue   # 链路本地需要 scope id，填进去对方也用不了
		if seen.has(a):
			continue
		seen[a] = true
		var kind := "ipv6" if is_ipv6(a) else "ipv4"
		if a.begins_with("100.") or a.begins_with("fd7a:115c:a1e0"):
			kind = "tailscale"
		out.append({"addr": a, "kind": kind})
	out.sort_custom(func(x, y): return x["kind"] < y["kind"])
	return out

## 打开联机界面时开始扫局域网，离开时关掉
func start_lan_scan() -> void:
	if _lan != null:
		_lan.start_listen()

func stop_lan_scan() -> void:
	if _lan != null:
		_lan.stop_listen()

func _on_lan_found(list: Array) -> void:
	lan_servers = list
	lan_found.emit(list)

## 应用层心跳：ENet 长时间没有可靠命令时，用空 RPC 确认链路还通。
## 心跳本身走 unreliable，不参与 ENet 的超时判定，它的用途是让服务端知道
## 客户端还活着（服务端据此踢掉真掉线的人）以及量延迟。
func _process(_delta: float) -> void:
	if not connected or multiplayer.multiplayer_peer == null:
		return
	var now := Time.get_ticks_msec()
	# 绝对截止点：下一拍从「现在」重新算，卡顿后不会补发一串，也不会把周期拉长
	if now >= _next_hb_ms:
		_next_hb_ms = now + HB_INTERVAL_MS
		_send_hb(now)
	if is_server and now >= _next_sweep_ms:
		_next_sweep_ms = now + SWEEP_INTERVAL_MS
		_sweep_peers()
	if _stats_log and now >= _next_stats_ms:
		_next_stats_ms = now + 1000
		_log_stats()

## 诊断日志：长跑测试用，设了环境变量 BACKROOMS_NET_STATS 才输出。
func _log_stats() -> void:
	var up := int((Time.get_ticks_msec() - _boot_ms) / 1000)
	if is_server:
		var ps := []
		for id in peers.keys():
			ps.append("%d:%s@%s/%dms" % [int(id), str(peers[id].get("name", "")),
				str(peers[id].get("level", "")), int(peers[id].get("ping", 0))])
		print("[net] stats t=%d peers=%d [%s] hb_sent=%d hb_recv=%d" % [
			up, peers.size(), ", ".join(ps), hb_sent, hb_recv])
	else:
		print("[net] stats t=%d connected=%s peers=%d ping=%dms hb_sent=%d hb_recv=%d" % [
			up, str(connected), peers.size(), ping_ms, hb_sent, hb_recv])

func _send_hb(now: int) -> void:
	hb_sent += 1
	if is_server:
		if multiplayer.get_peers().size() > 0:
			rpc("_hb", now)
	else:
		rpc_id(1, "_hb", now)

@rpc("any_peer", "unreliable")
func _hb(t: int) -> void:
	hb_recv += 1
	var sid := multiplayer.get_remote_sender_id()
	if is_server:
		if peers.has(sid):
			peers[sid]["hb_t"] = Time.get_ticks_msec()
		if sid != 0:
			rpc_id(sid, "_hb_ack", t)
	elif sid == 1:
		# 主机每秒也会 ping 客户端，收到就原样回一条，服务端据此算延迟
		rpc_id(1, "_hb_ack", t)

## 心跳回执。两个方向都用它：客户端发的心跳由主机回，主机发的心跳由客户端回，
## 所以这里必须是 any_peer，再按发送者判断来源。
@rpc("any_peer", "unreliable")
func _hb_ack(t: int) -> void:
	hb_recv += 1
	var sid := multiplayer.get_remote_sender_id()
	if t <= 0:
		return
	if is_server:
		if sid != 0 and peers.has(sid):
			peers[sid]["ping"] = Time.get_ticks_msec() - t
	elif sid == 1:
		ping_ms = Time.get_ticks_msec() - t

## 服务端清扫：超过 8 秒没收到心跳的 peer 主动断开，避免服务端一直挂着已掉线的客户端
func _sweep_peers() -> void:
	var now := Time.get_ticks_msec()
	for id in peers.keys():
		var t0 := int(peers[id].get("hb_t", now))
		if now - t0 > PEER_DEAD_MS:
			print("[net] 心跳超时，断开 peer ", id, "，最后心跳在 ", now - t0, "ms 前")
			_save_peer_state(id)
			peers.erase(id)
			_last_hello.erase(id)
			if multiplayer.multiplayer_peer != null:
				multiplayer.multiplayer_peer.disconnect_peer(id)
			peer_list_changed.emit()
			_broadcast_roster()

func my_id() -> int:
	return multiplayer.get_unique_id() if connected else 1

func peer_names() -> Array:
	var out := []
	for id in peers.keys():
		out.append(peers[id]["name"])
	return out

# ---- 生命周期 ----

func _on_connected_to_server() -> void:
	connected = true
	var resuming := _reconnecting
	_reconnect_tries = 0
	_reconnecting = false
	_next_hb_ms = Time.get_ticks_msec() + HB_INTERVAL_MS
	_next_sweep_ms = Time.get_ticks_msec() + SWEEP_INTERVAL_MS
	_apply_enet_timeout(1)
	if resuming:
		# 重连先把上一次的镜像节点清干净，否则旧头像会和主机重新下发的撞在一起
		_clear_remote_nodes()
	rpc_id(1, "_hello", my_name, Settings.language, resuming)

## 清掉所有远端镜像节点。只清字典不 queue_free 会留下孤儿节点，
## 旧代码在 close_game 和重连时都只清了字典。
func _clear_remote_nodes() -> void:
	for id in remote_avatars.keys():
		var av = remote_avatars[id]
		if is_instance_valid(av):
			av.queue_free()
	remote_avatars.clear()
	for k in entity_net.keys():
		var n = entity_net[k]
		if is_instance_valid(n):
			n.queue_free()
	entity_net.clear()

func _on_connect_failed() -> void:
	connected = false
	# 第一次连不上也重试，别把玩家直接丢回菜单
	_schedule_retry()

func _on_server_disconnected() -> void:
	connected = false
	var was_server := is_server
	close_game()
	if was_server:
		_reconnecting = false
		Game.msg(L.t("mp_host_left"), Color(1, 0.6, 0.6))
		return
	if _no_reconnect:
		# 被踢或被服务器拒绝时已经给过提示，这里不再重连
		_reconnecting = false
		return
	_schedule_retry()

## 连接失败或掉线后的重试：1 秒、2 秒、4 秒各一次，三次都失败才报错。
func _schedule_retry() -> void:
	if _retry_pending or _no_reconnect:
		return
	if last_addr == "" or _reconnect_tries >= MAX_RECONNECT:
		_reconnecting = false
		connect_fail.emit()
		return
	_reconnect_tries += 1
	_retry_pending = true
	_reconnecting = true
	var delay := pow(2.0, float(_reconnect_tries - 1))
	var gen := _session
	Game.msg(L.tf("mp_reconnecting", [_reconnect_tries, MAX_RECONNECT]), Color(1, 0.8, 0.4))
	await get_tree().create_timer(delay).timeout
	_retry_pending = false
	if gen != _session:
		# 等待期间玩家已经退出联机，这次重试作废
		_reconnecting = false
		return
	_do_reconnect()

## 自动重连：复用上次的地址与端口
func _do_reconnect() -> void:
	if _no_reconnect or last_addr == "":
		_reconnecting = false
		return
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	if not join_game(last_addr, last_port, my_name, true):
		_reconnecting = false
		Game.msg(L.t("mp_reconnect_failed"), Color(1, 0.6, 0.6))
		connect_fail.emit()

## 服务器满员时给客户端一条明确原因，然后关掉连接，不让它反复重试。
@rpc("authority", "reliable")
func _reject(reason: String) -> void:
	if is_server:
		return
	if multiplayer.get_remote_sender_id() != 1:
		return
	_no_reconnect = true
	var txt := reason
	if reason == "server_full":
		txt = "服务器已满" if L.current == "zh" else "Server full"
	Game.msg(txt, Color(1, 0.6, 0.6))
	connect_fail.emit()
	close_game()

func _on_peer_connected(id: int) -> void:
	print("[net] peer_connected ", id, " (server=", is_server, ")")
	if not is_server:
		return
	# 新 peer 的超时窗口必须和客户端一致，否则宽的一边会先判死
	_apply_enet_timeout(id)
	var cap := max_players()
	if multiplayer.get_peers().size() > cap:
		print("[net] 人数已满（上限 ", cap, "），拒绝 peer ", id)
		rpc_id(id, "_reject", "server_full")
		# 等一小会儿让拒绝消息发出去，再断开
		await get_tree().create_timer(0.5).timeout
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(id)

## 给指定 peer 设 ENet 超时；连接还没建立或 peer 已消失时直接跳过。
func _apply_enet_timeout(id: int) -> void:
	if multiplayer.multiplayer_peer == null:
		return
	var ep = multiplayer.multiplayer_peer.get_peer(id)
	if ep == null:
		return
	ep.set_timeout(ENET_TIMEOUT_LIMIT, ENET_TIMEOUT_MIN, ENET_TIMEOUT_MAX)

func _on_peer_disconnected(id: int) -> void:
	print("[net] peer_disconnected ", id)
	if is_server:
		_save_peer_state(id)
	peers.erase(id)
	_last_hello.erase(id)
	var av = remote_avatars.get(id)
	if av and is_instance_valid(av):
		av.queue_free()
	remote_avatars.erase(id)
	peer_list_changed.emit()
	if is_server:
		_broadcast_roster()

# ---- RPC ----

@rpc("any_peer", "reliable")
func _hello(pname: String, lang: String, resuming: bool) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		return
	var now := Time.get_ticks_msec()
	# 同一个 peer 重复 hello 至少隔 5 秒。否则改过的客户端可以一直 hello，
	# 把 hb_t 刷成当前时间，服务端的心跳清扫就永远踢不掉它。
	if peers.has(id) and now - int(_last_hello.get(id, 0)) < HELLO_MIN_GAP_MS:
		return
	# 满员校验放在这里再挡一次：peer_connected 到 hello 之间可能挤进来好几个
	if not peers.has(id) and peers.size() >= max_players():
		print("[net] 人数已满（上限 ", max_players(), "），拒绝 peer ", id, " 的 hello")
		rpc_id(id, "_reject", "server_full")
		return
	_last_hello[id] = now
	var nm := _clean_name(pname)
	# 语言只认中文和英文，其他一律按英文处理
	var lg := "zh" if lang.begins_with("zh") else "en"
	# 断线重连：按名字把上次的坐标和层号还给对方。名字重名时会拿到别人的存档，
	# 这是直连模式的固有限制（没有账号系统），这里只保证不越权、不报错。
	var prev := _take_saved(nm) if resuming else {}
	# 存档里的层号不合法（例如玩家还没发过位置就掉线）就整条丢掉，
	# 否则会把客户端送回原点
	if not prev.is_empty() and not _valid_level(str(prev.get("level", ""))):
		prev = {}
	var has_pos := not prev.is_empty()
	var lv := str(prev.get("level", Game.level_id))
	if not _valid_level(lv):
		lv = Game.level_id
	var p0: Vector3 = prev.get("pos", Vector3.ZERO)
	if not _vec_ok(p0):
		p0 = Vector3.ZERO
		has_pos = false
	var y0 := float(prev.get("yaw", 0.0))
	peers[id] = {"name": nm, "level": lv, "pos": p0, "yaw": y0,
		"lang": lg, "hb_t": now, "ping": 0, "tf_seen": has_pos, "tf_t": now}
	peer_list_changed.emit()
	# 回发世界信息。层号用这个玩家自己的层（新玩家就是主机当前层），
	# 客户端收到后按它重建世界，不再用本地残留的层号。
	# 顺带把"已经捡过 / 已经搜过"的清单一起发过去：不给的话，新人进来
	# 会看到别人早就拿走的补给还在地上，捡了就是凭空多出来。
	rpc_id(id, "_world_info", Game.world_seed, lv, Game.difficulty, Game.world_mode,
		Game.world_name, {"pos": p0, "yaw": y0, "has_pos": has_pos,
			"loot_state": _taken_state_payload()})
	_send_roster(id)
	_broadcast_roster()
	_broadcast_chat("[server]", nm + " " + ("加入了游戏" if lg == "zh" else "joined"))

## 名字清理：去掉首尾空白和控制字符，截到 24 字，空名字给个兜底。
func _clean_name(raw: String) -> String:
	var s := raw.strip_edges()
	for bad in ["\n", "\r", "\t"]:
		s = s.replace(bad, " ")
	s = s.substr(0, MAX_NAME_LEN)
	if s == "":
		s = "Player"
	return s

## 关卡白名单。位置上报里的 lvl 直接决定别人能不能看见你，
## 收下任意字符串等于允许谎报层号来隐身或偷看。
func _valid_level(lvl: String) -> bool:
	if lvl == "":
		return false
	if _level_ids.is_empty():
		for lid in Levels.all_ids(true, true):
			_level_ids[str(lid)] = true
		_level_ids["HUB"] = true
		# 旧存档里的别名也算合法
		for k in Levels.ALIAS.keys():
			_level_ids[str(k)] = true
	return _level_ids.has(lvl)

func _vec_ok(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)

# ---- "已经捡过 / 已经搜过"的清单 ----
# 分块层的补给 uid 里带着块坐标，是 44 位整数。走 RPC 时用字符串表示：
# 当成数字传会被当成浮点，超过 2^53 就丢精度，同一个 uid 在两端对不上。

## 主机把当前这份清单打包。新加入的客户端要靠它才知道地上哪些东西已经被拿走了。
func _taken_state_payload() -> Dictionary:
	return {
		"loot": _uid_table_to_wire(Game.chunk_loot_taken),
		"fixtures": _uid_table_to_wire(Game.chunk_fixtures_used),
	}

## 层 id -> {uid: 值} 变成 层 id -> [条目]，uid 全部转成字符串。
## 值是字典的（柜子里存了东西）连内容一起带走。
func _uid_table_to_wire(table: Dictionary) -> Dictionary:
	var out := {}
	for lid in table.keys():
		var raw_inner = table[lid]
		if typeof(raw_inner) != TYPE_DICTIONARY:
			continue
		var inner: Dictionary = raw_inner
		var arr: Array = []
		for uid in inner.keys():
			var v = inner[uid]
			if v is Dictionary:
				var items = v.get("items", [])
				arr.append({
					"uid": str(uid),
					"used": bool(v.get("used", true)),
					"items": items if typeof(items) == TYPE_ARRAY else [],
				})
			else:
				arr.append(str(uid))
		out[str(lid)] = arr
	return out

## 客户端把主机发来的清单并进本地状态。两边都有的取并集：谁捡过就是捡过。
func _merge_taken_state(payload) -> void:
	if typeof(payload) != TYPE_DICTIONARY:
		return
	_merge_uid_table(Game.chunk_loot_taken, payload.get("loot", {}), false)
	_merge_uid_table(Game.chunk_fixtures_used, payload.get("fixtures", {}), true)

func _merge_uid_table(dst: Dictionary, src, keep_items: bool) -> void:
	if typeof(src) != TYPE_DICTIONARY:
		return
	for lid in src.keys():
		var arr = src[lid]
		if typeof(arr) != TYPE_ARRAY:
			continue
		var inner: Dictionary = {}
		var cur = dst.get(str(lid))
		if typeof(cur) == TYPE_DICTIONARY:
			inner = cur
		dst[str(lid)] = inner
		for entry in arr:
			if entry is Dictionary:
				var uid := int(str(entry.get("uid", "0")))
				if uid <= 0:
					continue
				if keep_items:
					var items = entry.get("items", [])
					inner[uid] = {
						"used": bool(entry.get("used", true)),
						"items": items if typeof(items) == TYPE_ARRAY else [],
					}
				else:
					inner[uid] = true
			else:
				var uid2 := int(str(entry))
				if uid2 > 0:
					inner[uid2] = true

@rpc("authority", "reliable")
func _world_info(seed: int, lvl: String, diff: String, mode: String, wname: String, extra: Dictionary) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	# 同一个世界重连时不再调 new_world：它会把 hp、饥饿、理智和 VFS 全刷回初始值，
	# 玩家只是掉了个线，回来发现自己被洗档了。
	var same_world := Game.in_game and Game.world_seed == seed
	if same_world:
		Game.difficulty = diff
		Game.game_mode = mode
		Game.world_mode = mode
		Game.world_name = wname
	else:
		Game.new_world(seed, diff, mode, wname)
	# 层号以主机为准。旧代码收下 lvl 就丢了，客户端总用本地层号重开，
	# 重连后位置、层号、数值全对不上。
	Game.level_id = lvl if _valid_level(lvl) else "L0"
	# 先把主机给的"已捡 / 已搜"清单并进本地状态，再建层：
	# 生成器建块时会查这张表决定哪些补给不再出现。
	_merge_taken_state(extra.get("loot_state", {}))
	connect_ok.emit()
	if bool(extra.get("has_pos", false)):
		var p = extra.get("pos", Vector3.ZERO)
		if p is Vector3 and _vec_ok(p):
			_restore_player_pos(p, float(extra.get("yaw", 0.0)))
	if same_world:
		# 重连后向主机要一次权威状态，位置和层号以主机记录为准
		rpc_id(1, "_resync")

## 重连后把玩家放回断线前的坐标。main._load_level 是协程，会先画两帧加载界面
## 再生成关卡，生成完才把玩家挪到出生点。所以这里盯着 level 节点：
## 节点一换（新层生成好了）就重新开始计时，稳定 0.4 秒后收手，
## 保证最后一次写入发生在出生点赋值之后。
func _restore_player_pos(pos: Vector3, yaw: float) -> void:
	var main := get_tree().current_scene
	if main == null or not main.has_method("_enter_game"):
		return
	var want := Game.level_id
	var last_lv = null
	var settle_until := Time.get_ticks_msec() + 400
	for _i in range(3600):
		await get_tree().process_frame
		if main == null or not is_instance_valid(main):
			return
		var lv = main.get("level")
		var pl = main.get("player")
		if lv != last_lv:
			last_lv = lv
			settle_until = Time.get_ticks_msec() + 400
		if lv == null or not is_instance_valid(lv):
			continue
		if pl == null or not is_instance_valid(pl):
			continue
		if Game.level_id != want:
			continue
		pl.global_position = pos
		pl.velocity = Vector3.ZERO
		if "yaw" in pl:
			pl.yaw = yaw
		if Time.get_ticks_msec() >= settle_until:
			print("[net] 已恢复位置 ", pos, " @ ", want)
			return

## 客户端向主机要一份自己的权威状态。重连后调一次，位置和层号以主机记录为准。
@rpc("any_peer", "reliable")
func _resync() -> void:
	if not is_server:
		return
	var sid := multiplayer.get_remote_sender_id()
	if sid == 0 or not peers.has(sid):
		return
	var p: Dictionary = peers[sid]
	rpc_id(sid, "_resync_state", str(p.get("level", Game.level_id)), p.get("pos", Vector3.ZERO),
		float(p.get("yaw", 0.0)), bool(p.get("tf_seen", false)))

@rpc("authority", "reliable")
func _resync_state(lvl: String, pos: Vector3, yaw: float, has_pos: bool) -> void:
	if is_server:
		return
	if multiplayer.get_remote_sender_id() != 1:
		return
	if not _vec_ok(pos) or not _valid_level(lvl):
		return
	if Game.level_id != lvl:
		# 主机认为我在另一层，整层重新载入
		Game.level_id = lvl
		var main := get_tree().current_scene
		if main != null and main.has_method("_enter_game"):
			main.call("_enter_game", lvl)
	if has_pos:
		_restore_player_pos(pos, yaw)

# ---- 玩家名单 ----

## 主机维护名单，客户端据此知道有谁、叫什么。旧版本客户端从来没收到过名单，
## peers 一直是空的，头像名字只能显示成「玩家3」。
func _send_roster(to_id: int) -> void:
	var info := {}
	for id in peers.keys():
		if int(id) == to_id:
			continue
		info[int(id)] = {"name": peers[id].get("name", ""), "level": peers[id].get("level", ""),
			"pos": peers[id].get("pos", Vector3.ZERO), "yaw": float(peers[id].get("yaw", 0.0))}
	rpc_id(to_id, "_roster", info)

func _broadcast_roster() -> void:
	for id in peers.keys():
		_send_roster(int(id))

@rpc("authority", "reliable")
func _roster(info: Dictionary) -> void:
	if is_server:
		return
	if multiplayer.get_remote_sender_id() != 1:
		return
	# 主机发来的是「除我之外的人」，客户端不保留自己的条目，
	# 否则 main._refresh_avatars 会给自己也造一个替身。
	peers = info.duplicate(true)
	peer_list_changed.emit()

# ---- 断线存档 ----

## 记下这个 peer 掉线时的位置和层号，等它重连时还回去。
func _save_peer_state(id: int) -> void:
	var p = peers.get(id)
	if p == null:
		return
	var nm := str(p.get("name", ""))
	if nm == "":
		return
	_saved[nm] = {"pos": p.get("pos", Vector3.ZERO), "yaw": float(p.get("yaw", 0.0)),
		"level": str(p.get("level", Game.level_id)), "t": Time.get_ticks_msec()}
	# 只留最近 64 条，长跑服不至于越攒越多
	if _saved.size() > 64:
		var oldest := ""
		var oldest_t := 0x7FFFFFFF
		for k in _saved.keys():
			if int(_saved[k]["t"]) < oldest_t:
				oldest_t = int(_saved[k]["t"])
				oldest = str(k)
		if oldest != "":
			_saved.erase(oldest)

func _take_saved(nm: String) -> Dictionary:
	var v = _saved.get(nm)
	if v == null:
		return {}
	if Time.get_ticks_msec() - int(v["t"]) > SAVE_TTL_MS:
		_saved.erase(nm)
		return {}
	_saved.erase(nm)
	return v

@rpc("any_peer", "unreliable")
func _tf(pos: Vector3, yaw: float, pitch: float, lvl: String, sneak: bool) -> void:
	if not is_server:
		# 客户端只接受主机转发来的 _tf_client，别人直接发来的 _tf 一律不落地
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0 or not peers.has(id):
		return
	if not _vec_ok(pos) or not is_finite(yaw) or not is_finite(pitch):
		return
	if not _valid_level(lvl):
		return
	var p: Dictionary = peers[id]
	var now := Time.get_ticks_msec()
	if str(p.get("level", "")) != lvl:
		p["tf_seen"] = false   # 刚换层，位置会跳，允许这一次自由落点
	if bool(p.get("tf_seen", false)):
		var last: Vector3 = p["pos"]
		var dt := maxf(0.02, float(now - int(p.get("tf_t", now))) / 1000.0)
		var max_step := TF_MAX_SPEED * dt + 1.0
		var moved := pos.distance_to(last)
		if moved > max_step:
			# 超速不丢包，按上限把人往回拉。丢包会让服务端永远停在旧坐标，
			# 拉回来最多滑一小段，命令传送这类大跳也能在几秒内追上。
			pos = last + (pos - last).limit_length(max_step)
	else:
		p["tf_seen"] = true
	p["pos"] = pos
	p["yaw"] = yaw
	p["level"] = lvl
	p["tf_t"] = now
	# 服务器端也显示对方
	_apply_avatar(id, pos, yaw, pitch, lvl, sneak)
	# 转发给其他人（含发送者的同层过滤由接收端处理）
	for pid in peers.keys():
		if pid != id:
			rpc_id(pid, "_tf_client", id, pos, yaw, pitch, lvl, sneak)

func _apply_avatar(id: int, pos: Vector3, yaw: float, pitch: float, lvl: String, sneak: bool) -> void:
	var av = remote_avatars.get(id)
	if av == null or not is_instance_valid(av):
		var m = get_tree().get_first_node_in_group("game")
		if m == null:
			return
		av = m.ensure_avatar(id)
	if av == null:
		return
	av.set_target(pos, yaw, pitch, lvl, sneak)

@rpc("any_peer", "unreliable")
func _tf_client(id: int, pos: Vector3, yaw: float, pitch: float, lvl: String, sneak: bool) -> void:
	if is_server:
		return
	# 只有主机（id=1）有权转发别人的位置。id 参数和真实发送者分开校验：
	# 只比对 id 会让攻击者填自己的 id 冒充别人，只比对发送者则挡不住伪造 id。
	if multiplayer.get_remote_sender_id() != 1:
		print("[net] 拒绝伪造的 _tf_client：发送者 ", multiplayer.get_remote_sender_id(), " 谎称 id=", id)
		return
	if id <= 0 or not _vec_ok(pos) or not is_finite(yaw) or not is_finite(pitch):
		return
	if not _valid_level(lvl):
		return
	_apply_avatar(id, pos, yaw, pitch, lvl, sneak)

@rpc("any_peer", "reliable")
func _chat(text: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	var sender := "?"
	if is_server:
		sender = peers.get(id, {}).get("name", "?")
		_broadcast_chat(sender, text)
	else:
		sender = str(id)
		chat_line.emit(sender, text)

func _broadcast_chat(sender: String, text: String) -> void:
	chat_line.emit(sender, text)
	rpc("_chat_client", sender, text)

@rpc("authority", "reliable")
func _chat_client(sender: String, text: String) -> void:
	chat_line.emit(sender, text)

@rpc("authority", "reliable")
func _kick_client() -> void:
	# 被踢的人不该自动重连回来
	_no_reconnect = true
	kicked.emit()
	close_game()

func kick(id: int) -> void:
	if is_server and peers.has(id):
		rpc_id(id, "_kick_client")
		multiplayer.multiplayer_peer.disconnect_peer(id)

# ---- 实体同步（主机 -> 客户端）----

func entity_net_id(ent: Node) -> int:
	if not is_server:
		return -1
	if ent.has_meta("net_id"):
		return ent.get_meta("net_id")
	var id := next_entity_id
	next_entity_id += 1
	ent.set_meta("net_id", id)
	return id

@rpc("authority", "unreliable")
func _ents(batch: Array) -> void:
	# batch: [[net_id, kind, pos, yaw, state]...]
	for e in batch:
		var net_id: int = e[0]
		var node = entity_net.get(net_id)
		if node and is_instance_valid(node):
			node.net_apply(e[1], e[2], e[3])

@rpc("authority", "reliable")
func _ent_spawn(net_id: int, kind: String, pos: Vector3) -> void:
	get_tree().call_group("level", "client_spawn_entity", net_id, kind, pos)

@rpc("authority", "reliable")
func _ent_despawn(net_id: int) -> void:
	var node = entity_net.get(net_id)
	if node and is_instance_valid(node):
		node.queue_free()
	entity_net.erase(net_id)

# ---- 切出点同步 ----

## 主机给切出点发号。整个主机一份，不按层重置：层一换，新层的 1 号就会
## 跟旧层的 1 号撞上，客户端按号收点会收错。
func next_tear_uid() -> int:
	var u := _tear_uid_seq
	_tear_uid_seq += 1
	return u

@rpc("authority", "reliable")
func _tear_spawn(uid: int, pos: Vector3, normal: Vector3, target: String, life: float) -> void:
	# 客户端按服务器快照创建切出点
	get_tree().call_group("level", "client_tear_spawn", uid, pos, normal, target, life, "wall")

## 主机那边这个切出点没了（自然消失或被玩家走掉）。客户端要跟着收掉：
## 不然客户端会一直留着这个点，玩家能走进一个主机那边已经不存在的出口，
## 本地切了层，跟其他玩家就此分家。
@rpc("authority", "reliable")
func _tear_despawn(uid: int) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	get_tree().call_group("level", "client_tear_despawn", uid)

# ---- 物品同步 ----

@rpc("authority", "reliable")
func _loot_spawn(uid: int, id2: String, n: int, pos: Vector3, meta: Dictionary) -> void:
	get_tree().call_group("level", "client_spawn_loot", uid, id2, n, pos, meta)

## 客户端在层建好之后，问主机要一份场上的掉落。
##
## 分块补给靠"已捡 uid 表"就能补齐；手工层里随机刷的那些（以及玩家丢的）
## 只有主机知道，不主动要一份，新人进来就看不到这些东西。
func request_live_loot(lvl: String) -> void:
	if not connected or is_server:
		return
	rpc_id(1, "_want_live_loot", lvl)

@rpc("any_peer", "reliable")
func _want_live_loot(lvl: String) -> void:
	if not is_server:
		return
	var sid := multiplayer.get_remote_sender_id()
	if sid == 0 or not peers.has(sid):
		return
	# 同一个 peer 两次要掉落至少隔 5 秒。不然改过的客户端可以一直要，
	# 每次都要一份场上掉落，白白把整层的东西重发一遍。
	var now := Time.get_ticks_msec()
	if now - int(_last_loot_req.get(sid, 0)) < LOOT_REQ_MIN_GAP_MS:
		return
	_last_loot_req[sid] = now
	# 只发主机自己这一层的：别人在哪一层，主机根本没在模拟
	if lvl != Game.level_id:
		return
	var lv = get_tree().get_first_node_in_group("level")
	if lv == null:
		return
	var nodes: Array = []
	_collect_live_loot(lv, nodes)
	for c in nodes:
		rpc_id(sid, "_loot_spawn", int(c.get_meta("loot_uid")), str(c.get("item_id")),
			int(c.get("count")), c.global_position, c.get("meta"))

## 层里所有还活着的**动态**掉落。
## 分块补给（uid >= 1<<44）由各端自己按种子生成、补给表只管"捡过没有"，
## 这里再发一遍会重影，所以只收 uid 小的那些。
func _collect_live_loot(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is PickupScript and c.has_meta("loot_uid"):
			var uid := int(c.get_meta("loot_uid"))
			if uid > 0 and uid < DYNAMIC_UID_MAX:
				out.append(c)
		_collect_live_loot(c, out)

## 掉落被拿走。main.gd 里拾取时直接 Net.rpc("_loot_gone", uid)，所以这里不能
## 简单改成 authority（客户端就发不出去了），只能在服务端补校验：
## 物品要真的存在，发起人要站在拾取范围内。校验通过才转发给其他人。
@rpc("any_peer", "reliable")
func _loot_gone(uid: int) -> void:
	if is_server:
		var sid := multiplayer.get_remote_sender_id()
		if sid == 0:
			return
		if not _loot_in_reach(sid, uid):
			print("[net] 拒绝 _loot_gone uid=", uid, " 来自 ", sid, "：物品不存在或不在拾取范围内")
			return
		get_tree().call_group("game", "remove_loot", uid)
		rpc("_loot_gone", uid)
		return
	# 客户端只认主机转发的那一份
	if multiplayer.get_remote_sender_id() != 1:
		print("[net] 拒绝客户端发来的 _loot_gone：发送者 ", multiplayer.get_remote_sender_id())
		return
	get_tree().call_group("game", "remove_loot", uid)

## 服务端判断 uid 这个掉落是否存在、离发起人有多远。位置用已校验过的 _tf 坐标。
func _loot_in_reach(sid: int, uid: int) -> bool:
	var lv = get_tree().get_first_node_in_group("level")
	if lv == null:
		return false
	var me: Vector3 = peers.get(sid, {}).get("pos", Vector3.ZERO)
	var hit := _find_loot_uid(lv, uid)
	if hit == null:
		return false
	if hit is Node3D:
		return (hit as Node3D).global_position.distance_to(me) <= LOOT_REACH
	return true

## 分块层的掉落是 ChunkStreamer -> 块节点 -> Pickup，必须递归找。
func _find_loot_uid(node: Node, uid: int) -> Node:
	for c in node.get_children():
		if c.has_meta("loot_uid") and int(c.get_meta("loot_uid")) == uid:
			return c
		var found := _find_loot_uid(c, uid)
		if found != null:
			return found
	return null
