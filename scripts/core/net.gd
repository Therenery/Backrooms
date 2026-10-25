extends Node
## 联机：ENet 直连，参考 Minecraft Java 的直连方式。
## 主机即服务器；客户端直连 IP:端口（默认 25565）。人数上限 1024。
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
const TF_FIRST_STEP := 4.0        # 第一次上报或刚换层时允许的自由位移
const LOOT_REACH := 5.0           # 捡东西时，服务端认可的最大距离（米）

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
var _next_hb_ms := 0
var _next_sweep_ms := 0
var _last_hello := {}    # peer id -> 上次 hello 的毫秒时间
var _level_ids := {}     # 关卡白名单缓存
var _lan = null
var lan_servers := []   # [{name, addr, port, age}] 局域网里发现的主机

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_lan = LanBeacon.new()
	_lan.name = "LanBeacon"
	add_child(_lan)
	_lan.found.connect(_on_lan_found)

## bind_ip 默认 "::"（双栈）。要只开 IPv4 就传 "0.0.0.0"，只开 IPv6 传 "::1" 之外的全局地址。
func host_game(port: int, my_nm: String, bind_ip := "::") -> bool:
	var p := ENetMultiplayerPeer.new()
	p.set_bind_ip(bind_ip)
	var err := p.create_server(port, 1024)
	if err != OK and bind_ip == "::":
		# 少数环境不支持 IPv6，退回只监听 IPv4，避免开不了房
		p = ENetMultiplayerPeer.new()
		p.set_bind_ip("0.0.0.0")
		err = p.create_server(port, 1024)
	if err != OK:
		return false
	multiplayer.multiplayer_peer = p
	is_server = true
	connected = true
	my_name = my_nm
	last_port = port
	Game.is_multi = true
	_next_hb_ms = Time.get_ticks_msec() + HB_INTERVAL_MS
	_next_sweep_ms = Time.get_ticks_msec() + SWEEP_INTERVAL_MS
	if _lan != null:
		_lan.announce(port, my_nm)
	return true

## addr 里可以自带端口（[::1]:25565 / 1.2.3.4:25565），带了就以它为准
func join_game(addr: String, port: int, my_nm: String) -> bool:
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
	peers.clear()
	remote_avatars.clear()
	entity_net.clear()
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
			peers.erase(id)
			if multiplayer.multiplayer_peer != null:
				multiplayer.multiplayer_peer.disconnect_peer(id)
			peer_list_changed.emit()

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
	_reconnect_tries = 0
	_reconnecting = false
	_next_hb_ms = Time.get_ticks_msec() + HB_INTERVAL_MS
	_next_sweep_ms = Time.get_ticks_msec() + SWEEP_INTERVAL_MS
	_apply_enet_timeout(1)
	rpc_id(1, "_hello", my_name, Settings.language)

func _on_connect_failed() -> void:
	connected = false
	connect_fail.emit()

func _on_server_disconnected() -> void:
	connected = false
	close_game()
	# 客户端掉线先尝试自动重连，避免长连接被 ENet 误判超时后直接踢回菜单
	if not is_server and last_addr != "" and _reconnect_tries < 3:
		_reconnect_tries += 1
		_reconnecting = true
		Game.msg(L.tf("mp_reconnecting", [_reconnect_tries, 3]), Color(1, 0.8, 0.4))
		get_tree().create_timer(1.0).timeout.connect(_do_reconnect)
		return
	_reconnecting = false
	Game.msg(L.t("mp_host_left"), Color(1, 0.6, 0.6))

## 自动重连：复用上次的地址与端口
func _do_reconnect() -> void:
	if last_addr == "":
		_reconnecting = false
		return
	if not join_game(last_addr, last_port, my_name):
		_reconnecting = false
		Game.msg(L.t("mp_reconnect_failed"), Color(1, 0.6, 0.6))

func _on_peer_connected(id: int) -> void:
	print("[net] peer_connected ", id, " (server=", is_server, ")")
	if is_server:
		# 新 peer 的超时窗口必须和客户端一致，否则宽的一边会先判死
		_apply_enet_timeout(id)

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
	peers.erase(id)
	_last_hello.erase(id)
	var av = remote_avatars.get(id)
	if av and is_instance_valid(av):
		av.queue_free()
	remote_avatars.erase(id)
	peer_list_changed.emit()

# ---- RPC ----

@rpc("any_peer", "reliable")
func _hello(pname: String, lang: String) -> void:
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
	_last_hello[id] = now
	var nm := _clean_name(pname)
	# 语言只认中文和英文，其他一律按英文处理
	var lg := "zh" if lang.begins_with("zh") else "en"
	peers[id] = {"name": nm, "level": "", "pos": Vector3.ZERO, "yaw": 0.0,
		"lang": lg, "hb_t": now, "ping": 0, "tf_seen": false, "tf_t": now}
	peer_list_changed.emit()
	# 回发世界信息
	rpc_id(id, "_world_info", Game.world_seed, Game.level_id, Game.difficulty, Game.world_mode, Game.world_name)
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

@rpc("authority", "reliable")
func _world_info(seed: int, lvl: String, diff: String, mode: String, wname: String) -> void:
	Game.world_seed = seed
	Game.difficulty = diff
	Game.game_mode = mode
	Game.world_name = wname
	Game.new_world(seed, diff, mode, wname)
	connect_ok.emit()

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

@rpc("authority", "reliable")
func _tear_spawn(uid: int, pos: Vector3, normal: Vector3, target: String, life: float) -> void:
	# 客户端按服务器快照创建切出点
	get_tree().call_group("level", "client_tear_spawn", uid, pos, normal, target, life, "wall")

@rpc("authority", "reliable")
func _tear_despawn(uid: int) -> void:
	pass

# ---- 物品同步 ----

@rpc("any_peer", "reliable")
func _pickup_req(net_id: int) -> void:
	pass

@rpc("authority", "reliable")
func _loot_spawn(uid: int, id2: String, n: int, pos: Vector3, meta: Dictionary) -> void:
	get_tree().call_group("level", "client_spawn_loot", uid, id2, n, pos, meta)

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
	for c in lv.get_children():
		if not c.has_meta("loot_uid") or int(c.get_meta("loot_uid")) != uid:
			continue
		if c is Node3D:
			return (c as Node3D).global_position.distance_to(me) <= LOOT_REACH
		return true
	return false
