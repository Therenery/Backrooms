extends Node
## 局域网发现：主机周期性发 UDP 公告，客户端监听并列出。
## 报文沿用 Minecraft 的格式 [MOTD]名字[/MOTD][AD]端口[/AD]，
## 同时发往 IPv4 组播 224.0.2.60、IPv4 广播 255.255.255.255、IPv6 全节点组播 ff02::1，
## 哪条路通就用哪条（校园网常见 IPv4 AP 隔离但 IPv6 可达）。

signal found(list)

const PORT := 4445
const GROUP4 := "224.0.2.60"
const GROUP6 := "ff02::1"
const TTL_MS := 6000

var _send4: PacketPeerUDP = null
var _send6: PacketPeerUDP = null
var _recv: PacketPeerUDP = null
var _t := 0.0
var _emit_t := 0.0
var _interval := 1.5
var _motd := ""
var _port := 0
var _announcing := false
var _servers := {}
var _re := RegEx.new()

func _ready() -> void:
	set_process(true)
	_re.compile("\\[MOTD\\](.*?)\\[/MOTD\\]\\[AD\\](\\d+)\\[/AD\\]")

# ---- 主机侧 ----
func announce(port: int, motd: String) -> void:
	stop_announce()
	_port = port
	_motd = motd
	# IPv4 与 IPv6 必须各用一个 socket：拿 IPv6 socket 发 IPv4 目标会被 Winsock 拒掉
	_send4 = PacketPeerUDP.new()
	if _send4.bind(0, "0.0.0.0") != OK:
		_send4 = null
	else:
		_send4.set_broadcast_enabled(true)
	_send6 = PacketPeerUDP.new()
	if _send6.bind(0, "::") != OK:
		_send6 = null
	if _send4 == null and _send6 == null:
		return
	_announcing = true
	_t = _interval

func stop_announce() -> void:
	_announcing = false
	_port = 0
	if _send4 != null:
		_send4.close()
		_send4 = null
	if _send6 != null:
		_send6.close()
		_send6 = null

func is_announcing() -> bool:
	return _announcing

# ---- 客户端侧 ----
func start_listen() -> void:
	if _recv != null:
		return
	# 优先绑 IPv6 双栈口；组播组只能加同族，IPv4 那边靠广播兜底
	var r := PacketPeerUDP.new()
	if r.bind(PORT, "::") == OK:
		r.join_multicast_group(GROUP6, "")
		_recv = r
		return
	r = PacketPeerUDP.new()
	if r.bind(PORT, "0.0.0.0") == OK:
		r.join_multicast_group(GROUP4, "")
		_recv = r

func stop_listen() -> void:
	if _recv != null:
		_recv.close()
		_recv = null
	if not _servers.is_empty():
		_servers.clear()
		_fire()

func _process(delta: float) -> void:
	if _announcing and (_send4 != null or _send6 != null):
		_t += delta
		if _t >= _interval:
			_t = 0.0
			_beacon()
	if _recv != null:
		_poll()
		_emit_t += delta
		if _emit_t >= 1.0:
			_emit_t = 0.0
			_expire()

func _beacon() -> void:
	var nm := _motd.replace("[", "(").replace("]", ")")
	var buf := ("[MOTD]%s[/MOTD][AD]%d[/AD]" % [nm, _port]).to_utf8_buffer()
	if _send4 != null:
		for dst in [GROUP4, "255.255.255.255"]:
			if _send4.set_dest_address(dst, PORT) == OK:
				_send4.put_packet(buf)
	if _send6 != null:
		if _send6.set_dest_address(GROUP6, PORT) == OK:
			_send6.put_packet(buf)

func _poll() -> void:
	var guard := 0
	while _recv != null and _recv.get_available_packet_count() > 0 and guard < 64:
		guard += 1
		var buf := _recv.get_packet()
		var from := _norm(_recv.get_packet_ip())
		_parse(buf, from)

func _parse(buf: PackedByteArray, from: String) -> void:
	if buf.size() > 512:
		return
	var s := buf.get_string_from_utf8()
	var r := _re.search(s)
	if r == null:
		return
	var nm := r.get_string(1)
	var ad := int(r.get_string(2))
	if ad <= 0 or ad > 65535:
		return
	if _is_self(from, ad):
		return
	var key := from + "|" + str(ad)
	_servers[key] = {"name": nm, "addr": from, "port": ad, "seen": Time.get_ticks_msec()}
	_fire()

## 自己发的公告会绕回自己的监听口，过滤掉，免得列表里出现自己
func _is_self(host: String, port: int) -> bool:
	if _announcing and port == _port:
		return true
	if host == "::1" or host == "0:0:0:0:0:0:0:1" or host.begins_with("127."):
		return true
	return false

func _expire() -> void:
	var now := Time.get_ticks_msec()
	var changed := false
	for k in _servers.keys():
		if now - int(_servers[k]["seen"]) > TTL_MS:
			_servers.erase(k)
			changed = true
	if changed:
		_fire()

func _fire() -> void:
	var out := []
	for k in _servers.keys():
		out.append(_servers[k])
	out.sort_custom(func(a, b): return str(a["name"]) < str(b["name"]))
	found.emit(out)

static func _norm(ip: String) -> String:
	if ip.begins_with("::ffff:"):
		return ip.substr(7)
	return ip
