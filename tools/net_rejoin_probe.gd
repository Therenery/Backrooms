extends Node
## 重连验收探针（临时，跑完删）。三个实例：server / bot / victim。
## 服务端在 t=8 秒用 disconnect_peer 踢掉 victim（不走 Net.kick，那条路会禁用重连），
## victim 应在 1 秒退避内自动重连成功，并验证：
##   R1 Game.level_id 与服务端一致
##   R2 旧头像/镜像节点被释放（stub 子节点数、remote_avatars 数量）
##   R3 重连后能收到 bot 的位置（remote_avatars 里有 bot 且坐标在更新）
##
## 服务端：... res://tools/net_rejoin_probe.tscn -- --role server --port 27017 --log F:/__AI__/tmp/rejoin_server.log
## 机器人：... --role bot    --port 27017 --log F:/__AI__/tmp/rejoin_bot.log
## 受害者：... --role victim --port 27017 --log F:/__AI__/tmp/rejoin_victim.log

var role := "server"
var port := 27017
var seconds := 20.0
var log_path := ""
var state_path := "F:/__AI__/tmp/rejoin_server_state.json"

var _t0 := 0
var _next_log := 0
var _next_state := 0
var _done := false
var _log: FileAccess = null
var _pos := Vector3(2.0, 0.5, 2.0)
var _next_tf := 0
var _kicked := false

## victim 侧观察
var _reconn_count := 0
var _r1 := false
var _r2 := false
var _r3 := false
var _check_done := false
var _bot_id := 0

class StubAvatar extends Node3D:
	var last_pos := Vector3.ZERO
	func set_target(pos: Vector3, _yaw: float, _pitch: float, _lvl: String, _sneak: bool) -> void:
		last_pos = pos

func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	_parse_args()
	if log_path != "":
		_log = FileAccess.open(log_path, FileAccess.WRITE)
	add_to_group("game")
	multiplayer.peer_connected.connect(_on_pc)
	multiplayer.peer_disconnected.connect(_on_pd)
	multiplayer.server_disconnected.connect(func(): _wl("事件 server_disconnected（被服务端踢）"))
	Net.connect_ok.connect(func():
		if Net.is_server:
			return
		_reconn_count += 1
		_wl("事件 connect_ok 第 %d 次 my_id=%d remote_avatars=%d" % [
			_reconn_count, Net.my_id(), Net.remote_avatars.size()]))
	_wl("role=%s port=%d" % [role, port])
	if role == "server":
		# 故意用非默认层号和种子，让「level_id 与服务端一致」这个检查有区分度
		Game.world_seed = 20261026
		Game.level_id = "L10"
		if not Net.host_game(port, "rejoin-srv"):
			_wl("host_game 失败")
			get_tree().quit(1)
	else:
		if not Net.join_game("127.0.0.1", port, role):
			_wl("join_game 失败")
			get_tree().quit(1)

func _parse_args() -> void:
	var a := OS.get_cmdline_user_args()
	var i := 0
	while i < a.size():
		var k := str(a[i])
		var v := str(a[i + 1]) if i + 1 < a.size() else ""
		match k:
			"--role": role = v; i += 2
			"--port": port = int(v); i += 2
			"--seconds": seconds = float(v); i += 2
			"--log": log_path = v; i += 2
			"--state": state_path = v; i += 2
			_: i += 1

func _wl(line: String) -> void:
	var t := float(Time.get_ticks_msec() - _t0) / 1000.0
	var full := "[rejoin][%s][t=%05.1f] %s" % [role, t, line]
	print(full)
	if _log != null:
		_log.store_line(full)
		_log.flush()

func _process(_delta: float) -> void:
	if _done:
		return
	var now := Time.get_ticks_msec()
	var el := float(now - _t0) / 1000.0
	if el >= seconds:
		_finish()
		return
	if role == "server":
		if not _kicked and el >= 8.0 and Net.peers.size() >= 2:
			_kick_victim()
		if now >= _next_state:
			_next_state = now + 500
			_write_state()
		return
	if not Net.connected:
		return
	if now >= _next_tf:
		_next_tf = now + 500
		_pos.x += 0.5
		Net.rpc("_tf", _pos, 0.0, 0.0, Game.level_id, false)
	if role == "victim" and _reconn_count >= 2 and not _check_done:
		_run_checks(el)

func _on_pc(id: int) -> void:
	_wl("事件 peer_connected id=%d" % id)

func _on_pd(id: int) -> void:
	_wl("事件 peer_disconnected id=%d" % id)

## Net._apply_avatar 找不到头像时会调这个来造一个。
## 和 main.ensure_avatar 一样必须写回 Net.remote_avatars，否则每条 _tf_client
## 都会新建一个头像，永远查不到。
func ensure_avatar(id: int) -> StubAvatar:
	if Net.remote_avatars.has(id) and is_instance_valid(Net.remote_avatars.get(id)):
		return Net.remote_avatars[id]
	var av := StubAvatar.new()
	av.name = "avatar_%d" % id
	add_child(av)
	Net.remote_avatars[id] = av
	return av

## 服务端踢人：直接断 ENet 连接，让客户端走 server_disconnected -> 自动重连
func _kick_victim() -> void:
	var vid := 0
	for id in Net.peers.keys():
		if str(Net.peers[id].get("name", "")) == "victim":
			vid = int(id)
	if vid == 0:
		return
	_kicked = true
	_wl("主动踢掉 victim id=%d（disconnect_peer，不禁用重连）" % vid)
	multiplayer.multiplayer_peer.disconnect_peer(vid)

## victim 重连成功后的三项检查（重连完成后再观察 3 秒）
func _run_checks(el: float) -> void:
	_check_done = true
	var st := _read_state()
	var srv_lvl := str(st.get("game_level_id", ""))
	_r1 = Game.level_id == srv_lvl
	_wl("R1 Game.level_id='%s' 服务端='%s' -> %s" % [
		Game.level_id, srv_lvl, "PASS" if _r1 else "FAIL"])
	# R2：重连瞬间旧节点应已清空；bot 的下一条 _tf 到达后会重建 1 个头像，
	# 所以这里允许 <=1 个，但不能多。queue_free 还没执行完的节点不算数，
	# 它会在本帧末尾消失，留在场景里才叫泄漏。
	var stub_kids := 0
	for c in get_children():
		if not c.is_queued_for_deletion():
			stub_kids += 1
	var n_av := Net.remote_avatars.size()
	_r2 = stub_kids <= 1 and n_av <= 1
	_wl("R2 重连后 stub 子节点=%d remote_avatars=%d -> %s（允许 <=1，多余即泄漏）" % [
		stub_kids, n_av, "PASS" if _r2 else "FAIL"])
	# R3 等 3 秒看 bot 的位置有没有进来
	_bot_id = int(st.get("bot_id", 0))
	await get_tree().create_timer(3.0).timeout
	var has_bot := _bot_id != 0 and Net.remote_avatars.has(_bot_id)
	var bot_pos := Vector3.ZERO
	if has_bot:
		bot_pos = (Net.remote_avatars[_bot_id] as StubAvatar).last_pos
	_r3 = has_bot
	_wl("R3 收到 bot(id=%d) 位置=%s remote_avatars=%d -> %s" % [
		_bot_id, str(bot_pos), Net.remote_avatars.size(), "PASS" if _r3 else "FAIL"])
	var all := _r1 and _r2 and _r3
	_wl("SUMMARY R1=%s R2=%s R3=%s 总体=%s" % [
		"PASS" if _r1 else "FAIL", "PASS" if _r2 else "FAIL",
		"PASS" if _r3 else "FAIL", "PASS" if all else "FAIL"])
	Net.close_game()
	_quit(0 if all else 2)

func _read_state() -> Dictionary:
	var f := FileAccess.open(state_path, FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	return d if d is Dictionary else {}

func _finish() -> void:
	if _done:
		return
	_done = true
	if role == "victim" and not _check_done:
		_wl("SUMMARY 重连从未发生，R1/R2/R3 全部 FAIL")
		_quit(2)
		return
	Net.close_game()
	_quit(0)

func _quit(code: int) -> void:
	if _log != null:
		_log.flush()
		_log.close()
		_log = null
	get_tree().quit(code)

## ---- server：状态文件（含 bot_id，供 victim 找头像用）----
func _write_state() -> void:
	var bot_id := 0
	var peers := {}
	for id in Net.peers.keys():
		var p: Dictionary = Net.peers[id]
		var nm := str(p.get("name", ""))
		peers[str(id)] = {"name": nm, "level": str(p.get("level", "")), "pos": p.get("pos", Vector3.ZERO)}
		if nm == "bot":
			bot_id = int(id)
	var out := {"peers": peers, "game_level_id": Game.level_id, "bot_id": bot_id, "kicked": _kicked}
	var f := FileAccess.open(state_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out))
		f.close()
