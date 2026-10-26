extends Node
## 联机探针（临时验收用，跑完删）。
## 用法：
##   godot --headless --path . --scene res://tools/net_probe2.tscn -- \
##     --addr 127.0.0.1 --port 25565 --seconds 410 --name probe
## 攻击模式（测 RPC 权限）：
##   ... --seconds 20 --name attacker --attack <受害者 peer id>
##
## 每秒打印一行状态，结束时打印 SUMMARY。

var addr := "127.0.0.1"
var port := 25565
var seconds := 60.0
var pname := "probe"
var attack_id := 0
var idfile := ""

var _t0 := 0
var _next_log := 0
var _next_tf := 0
var _done := false
var _events: Array = []
var _disconnects := 0
var _fail := 0
var _attack_at := -1
var _attacked := false
var _pos := Vector3(2, 0, 2)

func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	_parse_args()
	multiplayer.peer_disconnected.connect(func(id): _disconnects += 1; _ev("peer_disconnected " + str(id)))
	multiplayer.server_disconnected.connect(func(): _ev("server_disconnected"))
	multiplayer.connection_failed.connect(func(): _fail += 1; _ev("connection_failed"))
	Net.connect_ok.connect(func(): _ev("connect_ok"); _on_ok())
	Net.connect_fail.connect(func(): _ev("connect_fail"))
	Net.kicked.connect(func(): _ev("kicked"))
	print("[probe] 启动 name=%s addr=%s:%d seconds=%.0f attack=%d" % [pname, addr, port, seconds, attack_id])
	if not Net.join_game(addr, port, pname):
		print("[probe] join_game 直接失败")
		_finish()

func _parse_args() -> void:
	var a := OS.get_cmdline_user_args()
	var i := 0
	while i < a.size():
		var k := str(a[i])
		var v := ""
		if i + 1 < a.size():
			v = str(a[i + 1])
		match k:
			"--addr": addr = v; i += 2
			"--port": port = int(v); i += 2
			"--seconds": seconds = float(v); i += 2
			"--name": pname = v; i += 2
			"--attack": attack_id = int(v); i += 2
			"--idfile": idfile = v; i += 2
			_: i += 1

## 连上后把自己的 peer id 写文件，方便外面的脚本发起攻击
func _on_ok() -> void:
	print("[probe] my_id=", Net.my_id())
	if idfile == "":
		return
	var f := FileAccess.open(idfile, FileAccess.WRITE)
	if f != null:
		f.store_string(str(Net.my_id()))
		f.close()

func _ev(s: String) -> void:
	var t := float(Time.get_ticks_msec() - _t0) / 1000.0
	_events.append("t=%.1f %s" % [t, s])
	print("[probe] 事件 t=%.1f %s" % [t, s])

func _process(_delta: float) -> void:
	if _done:
		return
	var now := Time.get_ticks_msec()
	var el := float(now - _t0) / 1000.0
	if el >= seconds:
		_finish()
		return
	if now >= _next_log:
		_next_log = now + 1000
		print("[probe] t=%.0f connected=%s peers=%d online=%d ping=%dms hb_sent=%d hb_recv=%d disc=%d fail=%d" % [
			el, str(Net.connected), Net.peers.size(), _online(), Net.ping_ms,
			Net.hb_sent, Net.hb_recv, _disconnects, _fail])
	if Net.connected and now >= _next_tf:
		_next_tf = now + 66
		# 模拟真实客户端 15Hz 的位置上报，让链路一直有业务流量
		_pos.x = 2.0 + sin(el * 0.1) * 1.5
		Net.rpc("_tf", _pos, el * 0.1, 0.0, Game.level_id, false)
	if attack_id > 0 and not _attacked and Net.connected and el >= 3.0:
		_attacked = true
		_do_attack()

func _online() -> int:
	return Net.peers.size() + (1 if Net.connected and not Net.is_server else 0)

## 伪造两个最危险的调用，看服务端和受害者客户端会不会照单全收
func _do_attack() -> void:
	print("[probe] 开始伪造 RPC：_loot_gone(999999999) 与 _tf_client(id=424242) 发给 ", attack_id)
	Net.rpc_id(1, "_loot_gone", 999999999)
	Net.rpc_id(attack_id, "_tf_client", 424242, Vector3(9999, 9999, 9999), 0.0, 0.0, "L0", false)
	Net.rpc_id(attack_id, "_tf", Vector3(9999, 9999, 9999), 0.0, 0.0, "L0", false)
	Net.rpc_id(attack_id, "_world_info", 1, "L0", "normal", "survival", "hack", {})

func _finish() -> void:
	if _done:
		return
	_done = true
	print("[probe] SUMMARY connected=%s peers=%d online=%d ping=%dms hb_sent=%d hb_recv=%d disc=%d fail=%d forged_avatar=%s" % [
		str(Net.connected), Net.peers.size(), _online(), Net.ping_ms,
		Net.hb_sent, Net.hb_recv, _disconnects, _fail, str(Net.remote_avatars.has(424242))])
	for e in _events:
		print("[probe] EVENT ", e)
	Net.close_game()
	get_tree().quit()
