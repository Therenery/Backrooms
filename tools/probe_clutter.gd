extends SceneTree
## 散落物探针：确认地上的零碎真的能被捡起来。
##   1) 活动块里都有 ClutterField，且登记了上百件
##   2) 玩家走到某一件旁边，它会升格成 Pickup 节点，物品 id 与登记的一致
##   3) interact() 能把它交到玩家手里，之后那一条不再参与
## 用法：godot --headless --path . --script res://tools/probe_clutter.gd -- --level L1

var _stage := 0
var _frames := 0
var _lv: Node3D = null
var _player: Node3D = null
var _def := {}
var _fails := 0
var _got: Array = []
var _field: Node3D = null
var _rec: Dictionary = {}
var _want := ""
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
func give(id: String, n: int, _meta := {}) -> int:
	got.append([id, n])
	return 0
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
		root.add_child(_player)
		_player.global_position = _lv.get_spawn()
		return false

	if _stage == 1:
		_frames += 1
		if Time.get_ticks_msec() < _deadline:
			return false
		_stage = 2
		var fs := _fields()
		_ok(fs.size() >= 9, "clutter fields = %d" % fs.size())
		var total := 0
		for f in fs:
			total += int(f.count())
		_ok(total > 200, "registered items = %d" % total)
		# 挑一件离玩家最近的，站到它 2 米外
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
		_deadline = Time.get_ticks_msec() + 1500
		var t: Vector3 = _field.to_global(_rec["xf"].origin)
		_player.global_position = t + Vector3(2.0, 0.0, 0.0)
		print("  target = %s @ %s" % [_want, str(t)])
		return false

	if _stage == 2:
		_frames += 1
		if Time.get_ticks_msec() < _deadline:
			return false
		_stage = 3
		_frames = 0
		_deadline = Time.get_ticks_msec() + 900
		var live := 0
		for r in _field._recs:
			if r.get("node") != null:
				live += 1
		var td: float = _field.to_global(_rec["xf"].origin).distance_to(_player.global_position)
		print("  promoted=%d target_dist=%.2f rec_node=%s" % [live, td, str(_rec.get("node"))])
		var n = _rec.get("node")
		_ok(n != null and is_instance_valid(n), "item promoted to a Pickup node")
		if n != null and is_instance_valid(n):
			_ok(str(n.item_id) == _want, "promoted id = %s (want %s)" % [str(n.item_id), _want])
			var d: float = n.global_position.distance_to(_field.to_global(_rec["xf"].origin))
			_ok(d < 1.2, "promoted node sits on the item (%.2fm)" % d)
			_node = n
			n.interact(_player)
		return false

	if _stage == 3:
		_frames += 1
		if _frames < 30:
			return false
		_stage = 4
		_frames = 0
		_deadline = Time.get_ticks_msec() + 1200
		print("  after interact: valid=%s queued=%s count=%s" % [
			str(is_instance_valid(_node)),
			str(_node.is_queued_for_deletion()) if is_instance_valid(_node) else "n/a",
			str(_node.count) if is_instance_valid(_node) else "n/a"])
		_ok(_got.size() == 0, "probe player received nothing yet")
		_ok(_player.got.size() == 1, "player.give called %d time(s)" % _player.got.size())
		if _player.got.size() == 1:
			_ok(str(_player.got[0][0]) == _want, "received %s" % str(_player.got[0][0]))
		_ok(int(_rec["state"]) == 2, "record retired after pickup")
		_ok(_rec.get("node") == null, "record released its node")
		print("PROBE clutter %s" % ("PASS" if _fails == 0 else "FAIL"))
		_lv.free()
		quit(0 if _fails == 0 else 1)
		return true
	return true
