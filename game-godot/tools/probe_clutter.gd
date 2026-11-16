extends SceneTree
## 散落物探针：确认地上的零碎真的能被捡起来，而且捡过就记住。
##   1) 活动块里都有 ClutterField，且登记了上百件
##   2) 玩家走到某一件旁边，它会升格成 Pickup 节点，物品 id 与登记的一致
##   3) interact() 能把它交到玩家手里，uid 走通"Game -> 分块管理器 -> 存档"
##   4) 重建同一块时那一件一出生就是隐藏状态，不会又长出来
## 用法：godot --headless --path . --script res://tools/probe_clutter.gd -- --level L1

var _stage := 0
var _frames := 0
var _lv: Node3D = null
var _player: Node3D = null
var _def := {}
var _fails := 0
var _field: Node3D = null
var _rec: Dictionary = {}
var _want := ""
var _uid := -1
var _deadline := 0
var _node = null

func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		_fails += 1

func _fields() -> Array:
	var out: Array = []
	var cm = _lv.chunk_mgr
	if cm == null:
		return out
	for c in cm.active.keys():
		var holder: Node3D = cm.active[c].get("node")
		if holder == null or not is_instance_valid(holder):
			continue
		var f := holder.get_node_or_null("Clutter")
		if f != null:
			out.append(f)
	return out

func _process(_delta: float) -> bool:
	if _stage == 0:
		_stage = 1
		var uargs := OS.get_cmdline_user_args()
		var level_id := "L1"
		var ui := uargs.find("--level")
		if ui >= 0 and ui + 1 < uargs.size():
			level_id = str(uargs[ui + 1])
		_def = root.get_node("Levels").get_def(level_id)
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(_def, 20261026)
		root.add_child(_lv)
		_player = Node3D.new()
		_player.name = "ProbePlayer"
		var ps := GDScript.new()
		ps.source_code = """extends Node3D
var dead := false
var got: Array = []
var loot_uid := -1
var cm = null
func give(id: String, n: int, _meta := {}) -> int:
	got.append([id, n])
	return 0
func loot_taken(uid: int) -> void:
	loot_uid = uid
	if cm != null:
		cm.mark_loot_taken(uid)
func get_camera_pos() -> Vector3:
	return global_position + Vector3(0, 1.6, 0)
func get_camera_forward() -> Vector3:
	return Vector3(0, 0, -1)
func get_speed2d() -> float:
	return 0.0
func is_looking_at(_p: Vector3, _dot := 0.0) -> bool:
	return true
"""
		ps.reload()
		_player.set_script(ps)
		_player.add_to_group("player")
		# 也进 game 组：真实的 main.gd 就干这三件事——收到 uid，转给分块管理器。
		_player.add_to_group("game")
		root.add_child(_player)
		_player.cm = _lv.chunk_mgr
		_player.global_position = _lv.get_spawn()
		return false

	if _stage == 1:
		_frames += 1
		if _frames < 30:
			return false
		_stage = 2
		var fs := _fields()
		_ok(fs.size() >= 9, "clutter fields = %d" % fs.size())
		var total := 0
		for f in fs:
			total += int(f.count())
		_ok(total > 200, "registered items = %d" % total)
		var best := 1e9
		for f in fs:
			for r in f._recs:
				var g: Vector3 = f.to_global(r["xf"].origin)
				var d: float = g.distance_to(_player.global_position)
				if d < best:
					best = d
					_field = f
					_rec = r
		_ok(_field != null, "picked a target item")
		if _field == null:
			quit(1)
			return true
		_want = str(_rec["id"])
		_uid = int(_rec.get("uid", -1))
		var t: Vector3 = _field.to_global(_rec["xf"].origin)
		_player.global_position = t + Vector3(2.0, 0.0, 0.0)
		_deadline = Time.get_ticks_msec() + 1500
		print("  target = %s uid=%d @ %s" % [_want, _uid, str(t)])
		return false

	if _stage == 2:
		if Time.get_ticks_msec() < _deadline:
			return false
		_stage = 3
		_frames = 0
		var n = _rec.get("node")
		_ok(n != null and is_instance_valid(n), "item promoted to a Pickup node")
		if n != null and is_instance_valid(n):
			_ok(str(n.item_id) == _want, "promoted id = %s (want %s)" % [str(n.item_id), _want])
			var d: float = n.global_position.distance_to(_field.to_global(_rec["xf"].origin))
			_ok(d < 1.2, "promoted node sits on the item (%.2fm)" % d)
			_node = n
			n.interact(_player)
		_deadline = Time.get_ticks_msec() + 1200
		return false

	if _stage == 3:
		if Time.get_ticks_msec() < _deadline:
			return false
		_stage = 4
		_ok(_player.got.size() == 1, "player.give called %d time(s)" % _player.got.size())
		if _player.got.size() == 1:
			_ok(str(_player.got[0][0]) == _want, "received %s" % str(_player.got[0][0]))
		_ok(int(_rec["state"]) == 2, "record retired after pickup")
		_ok(_uid >= 0, "record carries a uid (%d)" % _uid)
		_ok(int(_player.loot_uid) == _uid, "Game.loot_taken got the uid (%s)" % str(_player.loot_uid))
		var taken: Dictionary = _lv.chunk_mgr._loot_state()
		_ok(taken.has(_uid), "uid written to the save state")
		# 重建同一块：那一件必须一出生就是隐藏状态
		var holder: Node3D = _field.get_parent()
		for k in _lv.chunk_mgr.active.keys():
			if _lv.chunk_mgr.active[k].get("node") == holder:
				var data = _lv.chunk_mgr.active[k].get("data")
				var h2 := Node3D.new()
				_lv.add_child(h2)
				var cm2 = _lv.chunk_mgr
				var cx := int(data.cx)
				var cz := int(data.cz)
				# 运行时再 load：preload 会在自动加载项注册之前编译 pickup.gd，
				# 那里引用了 Items，会直接编译失败。
				var Detail := load("res://scripts/world/chunk/chunk_detail.gd")
				Detail.build(h2, data, float(_lv.cell),
					func(i: int) -> int: return cm2._clutter_uid(cx, cz, i), cm2._loot_state())
				var f2 = h2.get_node_or_null("Clutter")
				var hidden := 0
				if f2 != null:
					for r2 in f2._recs:
						if int(r2["state"]) == 2:
							hidden += 1
				_ok(hidden >= 1, "rebuild hides the taken item (%d hidden)" % hidden)
				h2.queue_free()
				break
		print("PROBE clutter %s" % ("PASS" if _fails == 0 else "FAIL"))
		_lv.free()
		quit(0 if _fails == 0 else 1)
		return true
	return true
