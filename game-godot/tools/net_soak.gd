extends Node
## 420 秒联机 soak 验收（长期保留，跑法见下）。
## 服务端：
##   Godot_console.exe --headless --path . res://tools/net_soak.tscn -- \
##     --role server --port 27015 --seconds 420 --log F:/__AI__/tmp/soak_server.log
## 客户端：
##   Godot_console.exe --headless --path . res://tools/net_soak.tscn -- \
##     --role client --addr 127.0.0.1 --port 27015 --seconds 420 --log F:/__AI__/tmp/soak_client.log
##
## 每秒一行状态（t / peers / ping / 断开事件数 / 静态内存），客户端每秒移动
## 1 米并发一次 _tf，每 5 秒发一条 chat（走可靠通道）。到点后服务端主动关闭，
## 客户端识别出计划内关机就干净退出。退出码：0 正常，2 有非预期断开，3 超时没等到关机。

var role := "server"
var addr := "127.0.0.1"
var port := 27015
var seconds := 420.0
var pname := "soak"
var log_path := ""

var _t0 := 0
var _next_log := 0
var _next_tf := 0
var _next_chat := 0
var _done := false
var _disc := 0
var _fails := 0
var _unexpected := 0
var _pos := Vector3(2.0, 0.5, 2.0)
var _chat_n := 0
var use_chat := true
var chat_every := 5.0
var _log: FileAccess = null

## 给 Net._apply_avatar 用的最小头像：只记下最近一次目标位置。
class StubAvatar extends Node3D:
	var last_pos := Vector3.ZERO
	func set_target(pos: Vector3, _yaw: float, _pitch: float, _lvl: String, _sneak: bool) -> void:
		last_pos = pos

func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	_parse_args()
	if log_path != "":
		_log = FileAccess.open(log_path, FileAccess.WRITE)
	add_to_group("game")   # Net._apply_avatar 会来这找 ensure_avatar
	multiplayer.peer_connected.connect(_on_pc)
	multiplayer.peer_disconnected.connect(_on_pd)
	multiplayer.server_disconnected.connect(_on_sd)
	multiplayer.connection_failed.connect(_on_cf)
	Net.connect_ok.connect(_on_ok)
	Net.connect_fail.connect(_on_fail)
	print("[soak] role=%s port=%d seconds=%.0f log=%s" % [role, port, seconds, log_path])
	_wl("[soak] role=%s port=%d seconds=%.0f" % [role, port, seconds])
	if role == "server":
		if not Net.host_game(port, pname):
			_wl("[soak] host_game 失败")
			get_tree().quit(1)
	else:
		if not Net.join_game(addr, port, pname):
			_wl("[soak] join_game 直接失败")
			get_tree().quit(1)

func _parse_args() -> void:
	var a := OS.get_cmdline_user_args()
	var i := 0
	while i < a.size():
		var k := str(a[i])
		var v := str(a[i + 1]) if i + 1 < a.size() else ""
		match k:
			"--role": role = v; i += 2
			"--addr": addr = v; i += 2
			"--port": port = int(v); i += 2
			"--seconds": seconds = float(v); i += 2
			"--name": pname = v; i += 2
			"--log": log_path = v; i += 2
			"--no-chat": use_chat = false; i += 1
			"--chat-every": chat_every = float(v); i += 2
			_: i += 1

func _wl(line: String) -> void:
	var t := float(Time.get_ticks_msec() - _t0) / 1000.0
	var full := "[soak][%s][t=%07.1f] %s" % [role, t, line]
	print(full)
	if _log != null:
		_log.store_line(full)
		_log.flush()

func _on_pc(id: int) -> void:
	_wl("事件 peer_connected id=%d" % id)

func _on_pd(id: int) -> void:
	_disc += 1
	_wl("事件 peer_disconnected id=%d" % id)

func _on_sd() -> void:
	_disc += 1
	var el := float(Time.get_ticks_msec() - _t0) / 1000.0
	if role == "client" and el >= seconds - 25.0:
		_wl("事件 server_disconnected（计划内关机，干净收尾）")
		_unexpected = 0
		Net.close_game()
		_quit(0)
		return
	_unexpected += 1
	_wl("事件 server_disconnected（非预期！）")

func _on_cf() -> void:
	_fails += 1
	_unexpected += 1
	_wl("事件 connection_failed（第 %d 次）" % _fails)

func _on_ok() -> void:
	_wl("事件 connect_ok my_id=%d" % Net.my_id())

func _on_fail() -> void:
	_unexpected += 1
	_wl("事件 connect_fail")

func _process(_delta: float) -> void:
	if _done:
		return
	var now := Time.get_ticks_msec()
	var el := float(now - _t0) / 1000.0
	if role == "client" and el >= seconds + 15.0 and Net.connected:
		_wl("超时：服务端没有按计划关闭，退出码 3")
		_done = true
		_quit(3)
		return
	if el >= seconds:
		_finish()
		return
	if now >= _next_log:
		_next_log = now + 1000
		_log_stats(el)
	if role == "client" and Net.connected:
		if now >= _next_tf:
			_next_tf = now + 1000
			_pos.x += 1.0
			Net.rpc("_tf", _pos, 0.0, 0.0, Game.level_id, false)
		if use_chat and now >= _next_chat:
			_next_chat = now + int(chat_every * 1000.0)
			_chat_n += 1
			Net.rpc_id(1, "_chat", "soak keepalive %d" % _chat_n)

func _log_stats(el: float) -> void:
	var mem := OS.get_static_memory_usage()
	if Net.is_server:
		var detail := []
		for id in Net.peers.keys():
			detail.append("%d:%s@%s/%dms" % [int(id), str(Net.peers[id].get("name", "")),
				str(Net.peers[id].get("level", "")), int(Net.peers[id].get("ping", 0))])
		_wl("peers=%d hb=%d/%d disc=%d mem=%d [%s]" % [
			Net.peers.size(), Net.hb_sent, Net.hb_recv, _disc, mem, ", ".join(detail)])
	else:
		_wl("connected=%s peers=%d online=%d ping=%dms hb=%d/%d disc=%d fail=%d mem=%d" % [
			str(Net.connected), Net.peers.size(), Net.peers.size() + (1 if Net.connected else 0),
			Net.ping_ms, Net.hb_sent, Net.hb_recv, _disc, _fails, mem])

func _finish() -> void:
	if _done:
		return
	_done = true
	if role == "server":
		_wl("到点，服务端主动关闭。最终 hb=%d/%d disc=%d" % [Net.hb_sent, Net.hb_recv, _disc])
		Net.close_game()
		_quit(0)
	else:
		# 客户端等服务端先关（它才是发起方）；多等 15 秒没等到就走退出码 3
		pass

func _quit(code: int) -> void:
	if _log != null:
		_log.flush()
		_log.close()
		_log = null
	if code != 0:
		_wl("SUMMARY 退出码=%d 非预期断开=%d 失败=%d" % [code, _unexpected, _fails])
	else:
		_wl("SUMMARY 退出码=0 全程无非预期断开")
	get_tree().quit(code)
