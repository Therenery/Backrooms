extends Node
## RPC 权限探针（临时，跑完删）。三个实例：server / victim / attacker。
## 服务端：... res://tools/net_perm_probe.tscn -- --role server --port 27016 --log F:/__AI__/tmp/perm_server.log
## 受害者：... --role victim --port 27016 --log F:/__AI__/tmp/perm_victim.log
## 攻击者：... --role attacker --port 27016 --log F:/__AI__/tmp/perm_attacker.log
##
## 服务端每 0.5 秒把自己的 peers（name/level/pos/lang）和 loot_removed 写进
## F:/__AI__/tmp/perm_server_state.json，攻击者读它来判断服务端的真实裁定。
## 四项测试各打一行 PASS/FAIL，最终打 [perm] SUMMARY。

var role := "server"
var port := 27016
var seconds := 22.0
var log_path := ""
var state_path := "F:/__AI__/tmp/perm_server_state.json"

var _t0 := 0
var _next_log := 0
var _next_state := 0
var _done := false
var _log: FileAccess = null
var _removed: Array = []          # 服务端记录 remove_loot 被调用的 uid
var _pos := Vector3(2.0, 0.5, 2.0)
var _next_tf := 0

## 测试进度（attacker）
var _stage := 0
var _victim_id := 0
var _results := {}
var _my_name := "attackeraaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"  # 100+ 字，join 时先被截断

## 服务端夹具：一个假 level 节点，里面放一个真实 uid 但离玩家 500 米的掉落
var _level_node: Node = null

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
	if role == "server":
		_setup_fixtures()
	multiplayer.peer_disconnected.connect(func(id): _wl("事件 peer_disconnected id=%d" % id))
	multiplayer.peer_connected.connect(func(id): _wl("事件 peer_connected id=%d" % id))
	Net.connect_ok.connect(func(): _wl("事件 connect_ok my_id=%d" % Net.my_id()))
	_wl("role=%s port=%d" % [role, port])
	if role == "server":
		if not Net.host_game(port, "perm-srv"):
			_wl("host_game 失败")
			get_tree().quit(1)
	else:
		var nm := _my_name if role == "attacker" else "victim"
		if not Net.join_game("127.0.0.1", port, nm):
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

## 服务端夹具：group "game" 里挂 remove_loot 记录器；group "level" 里放
## uid=7777 的掉落节点，位置 (500,0,500)，离客户端上报位置约 700 米。
func _setup_fixtures() -> void:
	_level_node = Node.new()
	_level_node.name = "FakeLevel"
	add_child(_level_node)
	_level_node.add_to_group("level")
	var loot := Node3D.new()
	loot.set_meta("loot_uid", 7777)
	loot.position = Vector3(500, 0, 500)
	_level_node.add_child(loot)
	Game.world_seed = 20261026

func remove_loot(uid: int) -> void:
	_removed.append(uid)
	_wl("服务端 remove_loot 被调用 uid=%d" % uid)

## Net._apply_avatar 找不到头像时会调这个来造一个。
## 和 main.ensure_avatar 一样必须写回 Net.remote_avatars。
func ensure_avatar(id: int) -> StubAvatar:
	if Net.remote_avatars.has(id) and is_instance_valid(Net.remote_avatars.get(id)):
		return Net.remote_avatars[id]
	var av := StubAvatar.new()
	av.name = "avatar_%d" % id
	add_child(av)
	Net.remote_avatars[id] = av
	return av

func _wl(line: String) -> void:
	var t := float(Time.get_ticks_msec() - _t0) / 1000.0
	var full := "[perm][%s][t=%05.1f] %s" % [role, t, line]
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
		if now >= _next_state:
			_next_state = now + 500
			_write_state()
		return
	if not Net.connected:
		return
	if now >= _next_tf:
		_next_tf = now + 500
		Net.rpc("_tf", _pos, 0.0, 0.0, Game.level_id, false)
	if role == "attacker":
		_attack_steps(el)
	if role == "victim":
		_victim_watch()

## ---- attacker：按时间推进四项测试 ----
func _attack_steps(el: float) -> void:
	match _stage:
		0:
			if el >= 6.0:
				_stage = 1
				_victim_id = _find_victim()
				if _victim_id == 0:
					_wl("还没找到 victim 的 peer id，下一拍再试")
					_stage = 0
					return
				_wl("TEST1 开始：_loot_gone 不存在 uid=999999 与真实 uid=7777（距我 500 米）")
				Net.rpc_id(1, "_loot_gone", 999999)
				Net.rpc_id(1, "_loot_gone", 7777)
		1:
			if el >= 8.5:
				_stage = 2
				var st := _read_state()
				var removed: Array = st.get("loot_removed", [])
				_results["T1_loot_gone"] = removed.is_empty()
				_wl("TEST1 %s（服务端 remove_loot 调用记录=%s）" % [
					"PASS" if removed.is_empty() else "FAIL", str(removed)])
				_wl("TEST2 开始：向 victim=%d 直发伪造 _tf_client(id=424242)" % _victim_id)
				Net.rpc_id(_victim_id, "_tf_client", 424242, Vector3(1e9, 1e9, 1e9), 0.0, 0.0, "L0", false)
		2:
			if el >= 11.0:
				_stage = 3
				var st := _read_state()
				var vs: Dictionary = st.get("victim", {})
				var forged: bool = bool(vs.get("avatar_424242", true))
				_results["T2_tf_client"] = not forged
				_wl("TEST2 %s（victim 侧出现伪造头像=%s）" % [
					"PASS" if not forged else "FAIL", str(forged)])
				_wl("TEST3 开始：_tf 上报 lvl=L999 与 pos=(1e9,1e9,1e9)、pos=INF、pos=1e9+合法层号")
				Net.rpc_id(1, "_tf", Vector3(1e9, 1e9, 1e9), 0.0, 0.0, "L999", false)
				Net.rpc_id(1, "_tf", Vector3(INF, INF, INF), 0.0, 0.0, "L0", false)
				Net.rpc_id(1, "_tf", Vector3(1e9, 1e9, 1e9), 0.0, 0.0, "L0", false)
		3:
			if el >= 13.5:
				var st := _read_state()
				var me: Dictionary = st.get("attacker", {})
				var lvl_ok: bool = str(me.get("level", "")) == "L0"
				var pos := _to_v3(me.get("pos", Vector3.ZERO))
				# 服务端对 1e9 要么拒绝（pos 原地不动）要么按 48m/s 夹取（挪 ~49 米），
				# 两种都算挡住；只有真把坐标写成 1e9 才算 FAIL。
				var pos_ok: bool = is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z) \
					and pos.distance_to(Vector3(1e9, 1e9, 1e9)) > 1000.0
				_results["T3_tf"] = lvl_ok and pos_ok
				_wl("TEST3 %s（服务端记录我的 level=%s pos=%s）" % [
					"PASS" if lvl_ok and pos_ok else "FAIL", str(me.get("level", "")), str(pos)])
				_wl("TEST4 开始：手动 _hello，100 字名字 + lang=xx")
				Net.rpc_id(1, "_hello", "甲乙丙丁戊己庚辛壬癸".repeat(10) + "尾巴", "xx", false)
				_stage = 4
		4:
			if el >= 16.0:
				_stage = 5
				var st := _read_state()
				var me: Dictionary = st.get("attacker", {})
				var nm := str(me.get("name", ""))
				var nm_ok: bool = nm.length() <= 24 and nm.begins_with("甲乙丙丁")
				var lang_ok: bool = str(me.get("lang", "")) == "en"
				_results["T4_hello"] = nm_ok and lang_ok
				_wl("TEST4 %s（服务端记录 name='%s' 长度=%d lang=%s）" % [
					"PASS" if nm_ok and lang_ok else "FAIL", nm, nm.length(), str(me.get("lang", ""))])

func _find_victim() -> int:
	var st := _read_state()
	for id_s in st.get("peers", {}).keys():
		var id := int(id_s)
		if id != Net.my_id():
			return id
	return 0

func _read_state() -> Dictionary:
	var f := FileAccess.open(state_path, FileAccess.READ)
	if f == null:
		return {}
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	return d if d is Dictionary else {}

## JSON 往返会把 Vector3 变成 [x,y,z] 数组，读回来时转一下
func _to_v3(v) -> Vector3:
	if v is Vector3:
		return v
	if v is Array and v.size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO

func _finish() -> void:
	if _done:
		return
	_done = true
	if role == "attacker":
		var all_pass := true
		for k in ["T1_loot_gone", "T2_tf_client", "T3_tf", "T4_hello"]:
			var ok: bool = _results.get(k, false)
			all_pass = all_pass and ok
			_wl("SUMMARY %s %s" % [k, "PASS" if ok else "FAIL"])
		_wl("SUMMARY 总体 %s" % ("PASS" if all_pass else "FAIL"))
		Net.close_game()
		_quit(0 if all_pass else 2)
	else:
		Net.close_game()
		_quit(0)

func _quit(code: int) -> void:
	if _log != null:
		_log.flush()
		_log.close()
		_log = null
	get_tree().quit(code)

## ---- victim：每 0.5 秒把「伪造头像是否出现」写进标志文件，服务端读它汇总 ----
var _next_flag := 0
func _victim_watch() -> void:
	var now := Time.get_ticks_msec()
	if now < _next_flag:
		return
	_next_flag = now + 500
	var el := float(now - _t0) / 1000.0
	if el < 9.0:
		return
	var f := FileAccess.open(state_path.get_base_dir() + "/perm_victim_flag.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("1" if Net.remote_avatars.has(424242) else "0")
		f.close()

## ---- server：状态文件（含 bot_id，供 victim 找头像用；pos 存数组，
## 因为 JSON.stringify 会把 Vector3 变成字符串）----
func _write_state() -> void:
	var peers := {}
	var victim_id := 0
	var attacker_id := 0
	for id in Net.peers.keys():
		var p: Dictionary = Net.peers[id]
		var nm := str(p.get("name", ""))
		var posv: Vector3 = p.get("pos", Vector3.ZERO)
		peers[str(id)] = {"name": nm, "level": str(p.get("level", "")),
			"pos": [posv.x, posv.y, posv.z], "lang": str(p.get("lang", ""))}
		if nm.begins_with("victim"):
			victim_id = int(id)
		elif attacker_id == 0:
			attacker_id = int(id)   # 除 victim 之外的那个就是 attacker（伪造 hello 会改它的名字，不能按名字找）
	var out := {"peers": peers, "loot_removed": _removed, "game_level_id": Game.level_id}
	var vf := FileAccess.open(state_path.get_base_dir() + "/perm_victim_flag.txt", FileAccess.READ)
	if vf != null:
		out["victim"] = {"avatar_424242": vf.get_as_text().strip_edges() == "1"}
		vf.close()
	out["attacker"] = peers.get(str(attacker_id), {})
	var f := FileAccess.open(state_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out))
		f.close()
