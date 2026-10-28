extends SceneTree
## 横扫拾取探针：按住右键扫一圈，正前方锥形里的东西要全收进来，
## 背后的、太远的、隔着墙的一件都不能动。
##   godot --headless --path . --script res://tools/probe_sweep.gd

var _stage := 0
var _t0 := 0
var _lv: Node3D = null
var _pl: Node3D = null
var _fails := 0

func _ok(c: bool, m: String) -> void:
	if c:
		print("  ok   ", m)
	else:
		print("  FAIL ", m)
		_fails += 1

func _process(_d: float) -> bool:
	if _stage == 0:
		_stage = 1
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(root.get_node("Levels").get_def("L0"), 20240928)
		root.add_child(_lv)
		_pl = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
		root.add_child(_pl)
		_pl.global_position = _lv.get_spawn()
		_t0 = Time.get_ticks_msec() + 1200
		return false

	if _stage == 1:
		if Time.get_ticks_msec() < _t0:
			return false
		_stage = 2
		_ok(_pl.cam != null, "player camera ready")
		# 关卡自己撒的补给会干扰计数，先全清掉
		for old in get_nodes_in_group("pickups"):
			if is_instance_valid(old):
				old.free()
		var base: Vector3 = _pl.global_position + Vector3(0, 1.6, 0)
		var fwd: Vector3 = -_pl.cam.global_transform.basis.z
		# 正前方 6 件
		for i in range(6):
			var off := Vector3(float(i - 3) * 0.25, 0.4, -2.0)
			var pw: Vector3 = _pl.global_position + _pl.global_transform.basis * off
			load("res://scripts/world/pickups.gd").spawn(_lv, "paper_ball", 1, pw, {})
		# 背后 2 件
		for i in range(2):
			var pw2: Vector3 = _pl.global_position + Vector3(float(i) * 0.3, 0.6, 2.0)
			load("res://scripts/world/pickups.gd").spawn(_lv, "paper_ball", 1, pw2, {})
		# 太远 1 件（正前方 6 米）
		var pw3: Vector3 = _pl.global_position + _pl.global_transform.basis * Vector3(0, 0.4, -6.0)
		load("res://scripts/world/pickups.gd").spawn(_lv, "paper_ball", 1, pw3, {})
		print("  before = ", get_nodes_in_group("pickups").size(), " fwd=", fwd)
		return false

	if _stage == 2:
		_stage = 3
		var before := get_nodes_in_group("pickups").size()
		var n: int = _pl._sweep_pickups()
		# queue_free 是延迟的，同一帧里节点还在，按"标记了删除"来数
		var after := 0
		for pk in get_nodes_in_group("pickups"):
			if is_instance_valid(pk) and not pk.is_queued_for_deletion():
				after += 1
		_ok(before == 9, "spawned 9 items (%d)" % before)
		_ok(n == 6, "swept %d of them (want 6)" % n)
		_ok(before - after == 6, "6 removed from the world (%d left)" % after)
		print("PROBE sweep %s" % ("PASS" if _fails == 0 else "FAIL"))
		_lv.free()
		quit(0 if _fails == 0 else 1)
		return true
	return false
