extends Node
## 联机：ENet 直连，参考 Minecraft Java 的直连方式。
## 主机即服务器；客户端直连 IP:端口（默认 25565）。人数上限 1024。
## 模型：世界几何按同一种子在各端确定性生成；实体/掉落/切出点由主机模拟并广播；
## 玩家各自模拟自身状态，变换与聊天经 RPC 同步。

signal connect_ok
signal connect_fail
signal peer_list_changed
signal chat_line(from_name, text)
signal kicked

var is_server := false
var connected := false
var peers := {}   # id -> {"name":..., "level":..., "pos":Vector3, "yaw":float}
var my_name := ""
var remote_avatars := {}  # id -> Node3D
var entity_net := {}      # net_id -> entity Node（客户端镜像）
var next_entity_id := 1
var _hb_t := 0.0
var hb_sent := 0
var hb_recv := 0
var last_addr := ""
var last_port := 25565
var _reconnect_tries := 0
var _reconnecting := false
var _sweep_t := 0.0

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func host_game(port: int, my_nm: String) -> bool:
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(port, 1024)
	if err != OK:
		return false
	multiplayer.multiplayer_peer = p
	is_server = true
	connected = true
	my_name = my_nm
	Game.is_multi = true
	return true

func join_game(addr: String, port: int, my_nm: String) -> bool:
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(addr, port)
	last_addr = addr
	last_port = port
	if err != OK:
		return false
	multiplayer.multiplayer_peer = p
	is_server = false
	my_name = my_nm
	Game.is_multi = true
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

## 应用层心跳：ENet 长时间无数据包时可能被误判超时，用空 RPC 保活
func _process(delta: float) -> void:
	if not connected or multiplayer.multiplayer_peer == null:
		return
	_hb_t += delta
	if _hb_t < 1.0:
		return
	_hb_t = 0.0
	hb_sent += 1
	if is_server:
		_sweep_t += delta
		if _sweep_t >= 2.0:
			_sweep_t = 0.0
			_sweep_peers()
		if multiplayer.get_peers().size() > 0:
			rpc("_hb")
	else:
		rpc_id(1, "_hb")

@rpc("any_peer", "unreliable")
func _hb() -> void:
	hb_recv += 1
	if is_server:
		var sid := multiplayer.get_remote_sender_id()
		if peers.has(sid):
			peers[sid]["hb_t"] = Time.get_ticks_msec()
		rpc_id(sid, "_hb_ack")

@rpc("authority", "unreliable")
func _hb_ack() -> void:
	hb_recv += 1

## 服务端清扫：超过 8 秒没收到心跳的 peer 主动断开，避免服务端一直挂着已掉线的客户端
func _sweep_peers() -> void:
	var now := Time.get_ticks_msec()
	for id in peers.keys():
		var t0 := int(peers[id].get("hb_t", now))
		if now - t0 > 8000:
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
	var _hp = multiplayer.multiplayer_peer.get_peer(1)
	if _hp != null:
		_hp.set_timeout(64, 5000, 60000)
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
	pass  # 等客户端 _hello

func _on_peer_disconnected(id: int) -> void:
	peers.erase(id)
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
	peers[id] = {"name": pname, "level": "", "pos": Vector3.ZERO, "yaw": 0.0, "lang": lang, "hb_t": Time.get_ticks_msec()}
	peer_list_changed.emit()
	# 回发世界信息
	rpc_id(id, "_world_info", Game.world_seed, Game.level_id, Game.difficulty, Game.game_mode, Game.world_name)
	_broadcast_chat("[server]", pname + " " + ("加入了游戏" if lang == "zh" else "joined"))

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
	var id := multiplayer.get_remote_sender_id()
	if is_server:
		if peers.has(id):
			peers[id]["pos"] = pos
			peers[id]["yaw"] = yaw
			peers[id]["level"] = lvl
		# 服务器端也显示对方
		_apply_avatar(id, pos, yaw, pitch, lvl, sneak)
		# 转发给其他人（含发送者的同层过滤由接收端处理）
		for pid in peers.keys():
			if pid != id:
				rpc_id(pid, "_tf_client", id, pos, yaw, pitch, lvl, sneak)
	else:
		_tf_client(id, pos, yaw, pitch, lvl, sneak)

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

@rpc("any_peer", "reliable")
func _loot_gone(uid: int) -> void:
	get_tree().call_group("game", "remove_loot", uid)
