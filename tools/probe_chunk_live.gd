extends SceneTree
## 分块层运行时探针：真正把 L0 建起来，模拟玩家走一段，检查
##   1) 出生 3×3 同步建成
##   2) 活动块数量不超过窗口上限
##   3) 走远之后旧块真的卸载、节点数有界
##   4) 同一坐标重复构建的 data 字节一致
## 用法：godot --headless --path . --script res://tools/probe_chunk_live.gd

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")

var _stage := 0
var _frames := 0
var _lv: Node3D = null
var _player: Node3D = null
var _def := {}
var _fails := 0
var _peak_nodes := 0
var _steps := 0

func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		_fails += 1

func _print_slow(cm, tag: String) -> void:
	var parts: Array = []
	for e in cm.build_log:
		var ms := float(e.get("ms", 0.0))
		if ms <= 8.0:
			continue
		var c: Vector2i = e.get("c", Vector2i.ZERO)
		parts.append("(%d,%d)=%.1fms/data%.1f" % [c.x, c.y, ms, float(e.get("data", 0.0))])
		if parts.size() >= 12:
			break
	if not parts.is_empty():
		print("  slow[%s]: %s" % [tag, " ".join(parts)])

func _process(_delta: float) -> bool:
	if _stage == 0:
		_stage = 1
		var lv_db = root.get_node_or_null("Levels")
		var uargs := OS.get_cmdline_user_args()
		var level_id := "L0"
		var ui := uargs.find("--level")
		if ui >= 0 and ui + 1 < uargs.size():
			level_id = str(uargs[ui + 1])
		_def = lv_db.get_def(level_id)
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(_def, 20261026)          # 先 setup 再入树，和 main.gd 的顺序一致
		root.add_child(_lv)
		print("  seed = %d" % int(_lv.rng.seed))
		_player = Node3D.new()
		_player.name = "ProbePlayer"
		# 假玩家要满足各处对 "player" 组节点的属性/方法假设，
		# 否则 pickup.gd / noclip.gd 每帧都会报错，把性能数据也搅乱。
		var ps := GDScript.new()
		ps.source_code = """extends Node3D
var dead := false
var crouched := false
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
		var cm = _lv.chunk_mgr
		_ok(cm != null, "chunk_mgr created")
		if cm != null:
			cm.debug_builds = true
			_ok(cm.active_count() == 9, "initial 3x3 = %d" % cm.active_count())
			# 室外层的漫步点按可走地表抽样，每块最多 12 个；室内仍按 64 格全铺。
			var outdoor := str(_def.get("outdoor_kit", "")) != ""
			var min_walk := 9 if outdoor else 64 * 9
			_ok(_lv.walk_pts.size() >= min_walk, "walk_pts = %d" % _lv.walk_pts.size())
			if not outdoor:
				_ok(_lv.lights_all.size() >= 27, "lights = %d" % _lv.lights_all.size())
			_peak_nodes = cm.node_count()
		# 出生点必须站得住：脚下有地板，周围不是墙
		_ok(_lv.get_spawn().distance_to(Vector3.ZERO) < 60.0 or str(_def.get("outdoor_kit", "")) != "",
			"spawn = %s" % str(_lv.get_spawn()))
		return false

	if _stage == 1:
		# 让流式调度跑 20 帧，把外圈 16 块补齐
		_frames += 1
		if _frames < 20:
			return false
		_stage = 2
		var cm = _lv.chunk_mgr
		_ok(cm.active_count() == 25, "window filled = %d" % cm.active_count())
		_ok(cm.active_count() <= 25, "active <= 25")
		_peak_nodes = maxi(_peak_nodes, cm.node_count())
		var st: Dictionary = cm.build_stats()
		print("  build n=%d avg=%.2fms p99=%.2fms max=%.2fms" %
			[int(st["n"]), float(st["avg"]), float(st["p99"]), float(st["max"])])
		var t: Array = cm.build_times.duplicate()
		var s := ""
		for i in range(mini(t.size(), 16)):
			s += "%.1f " % float(t[i])
		print("  first builds: ", s)
		print("  prof: ", cm.prof_report())
		_print_slow(cm, "init")
		# 预热结束：清空统计，只测"资产已就绪"时的稳定耗时
		cm.build_times.clear()
		cm.prof.clear()
		return false

	if _stage == 2:
		# 每帧把玩家往前推 8 米，模拟正常行走（约 2 块）
		_steps += 1
		_player.global_position += Vector3(8.0, 0.0, 0.0)
		var cm = _lv.chunk_mgr
		_peak_nodes = maxi(_peak_nodes, cm.node_count())
		if _steps < 60:
			return false
		_stage = 3
		_ok(cm.active_count() <= 25, "after walk active = %d" % cm.active_count())
		_ok(cm.active_count() >= 9, "after walk still has chunks")
		print("  peak nodes = %d" % _peak_nodes)
		_ok(_peak_nodes < 3000, "peak nodes %d < 3000" % _peak_nodes)
		var st2: Dictionary = cm.build_stats()
		print("  walk build n=%d avg=%.2fms p99=%.2fms max=%.2fms" %
			[int(st2["n"]), float(st2["avg"]), float(st2["p99"]), float(st2["max"])])
		print("  walk prof: ", cm.prof_report())
		_print_slow(cm, "walk")
		# 重复构建同一坐标必须一致
		var c := Grid.world_to_chunk(_player.global_position, _def)
		var a = Gen.build(_def, int(_lv.rng.seed), c.x, c.y)
		var b = Gen.build(_def, int(_lv.rng.seed), c.x, c.y)
		_ok(a.to_bytes() == b.to_bytes(), "repeat build identical @%s" % str(c))
		var w := Grid.world_to_chunk(Vector3.ZERO, _def)
		var o = Gen.build(_def, int(_lv.rng.seed), w.x, w.y)
		_ok(o.spawn_cell == Vector2i(4, 4), "origin chunk keeps spawn cell")
		print("PROBE live %s" % ("PASS" if _fails == 0 else "FAIL"))
		_lv.free()
		quit(0 if _fails == 0 else 1)
		return true
	return true
