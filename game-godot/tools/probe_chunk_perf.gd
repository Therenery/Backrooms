extends SceneTree
## 性能探针：把 L0 真正建起来，模拟玩家沿 x 轴走 5 km，
## 记录每帧脚本耗时、分块构建耗时分布、峰值节点数。
##
## 用法：godot --headless --path . --script res://tools/probe_chunk_perf.gd
## 注意：headless 无渲染，这里量的是脚本/场景构建侧的开销，不含 GPU。

var _stage := 0
var _lv: Node3D = null
var _player: Node3D = null
var _def := {}
var _frame_times: Array = []
var _peak_nodes := 0
var _frames := 0
var _dist := 0.0
var _max_active := 0
var _t_prev := 0

const STEP := 2.0          # 每个模拟帧前进 2 米（约 120 m/s，远快于正常行走，用来压流式调度）
const TARGET := 5000.0     # 5 km

func _process(_delta: float) -> bool:
	if _stage == 0:
		_stage = 1
		var lv_db = root.get_node_or_null("Levels")
		# 支持指定层（默认 L0，保持原有行为）。
		var uargs := OS.get_cmdline_user_args()
		var level_id := "L0"
		var ui := uargs.find("--level")
		if ui >= 0 and ui + 1 < uargs.size():
			level_id = str(uargs[ui + 1])
		_def = lv_db.get_def(level_id)
		print("[perf] level=%s" % level_id)
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(_def, 20261026)
		root.add_child(_lv)
		# --slow 打开逐块日志，建块超过 25ms 时打印坐标与耗时。
		if uargs.has("--slow"):
			_lv.chunk_mgr.debug_builds = true
		_lv.chunk_mgr.debug_builds = true
		_player = Node3D.new()
		_player.name = "PerfPlayer"
		var ps := GDScript.new()
		ps.source_code = """extends Node3D
var dead := false
var crouched := false
func get_camera_pos() -> Vector3:
	return global_position + Vector3(0, 1.6, 0)
func get_camera_forward() -> Vector3:
	return Vector3(0, 0, -1)
func get_speed2d() -> float:
	return 3.0
func is_looking_at(_p: Vector3, _dot := 0.0) -> bool:
	return true
"""
		ps.reload()
		_player.set_script(ps)
		_player.add_to_group("player")
		root.add_child(_player)
		_player.global_position = _lv.get_spawn()
		# 先把 5×5 窗口建满，再开始计时（进场那一下本来就是同步的）
		for _i in range(40):
			_lv.chunk_mgr.tick(0.016)
		_lv.chunk_mgr.build_times.clear()
		_lv.chunk_mgr.prof.clear()
		_t_prev = Time.get_ticks_usec()
		return false

	if _stage == 1:
		var t0 := Time.get_ticks_usec()
		_player.global_position += Vector3(STEP, 0.0, 0.0)
		_dist += STEP
		_lv.chunk_mgr.tick(0.016)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		_frame_times.append(ms)
		_frames += 1
		_peak_nodes = maxi(_peak_nodes, _lv.chunk_mgr.node_count())
		_max_active = maxi(_max_active, _lv.chunk_mgr.active_count())
		if _dist < TARGET:
			return false
		_stage = 2
		_report()
		_lv.free()
		return true
	return true

func _report() -> void:
	var ft := _frame_times.duplicate()
	ft.sort()
	var total := 0.0
	for v in ft:
		total += float(v)
	var n := ft.size()
	var avg := total / float(n)
	var p50 := float(ft[int(n * 0.50)])
	var p99 := float(ft[mini(int(ceil(float(n) * 0.99)) - 1, n - 1)])
	var mx := float(ft[n - 1])
	var over25 := 0
	for v in ft:
		if float(v) > 25.0:
			over25 += 1
	var cm = _lv.chunk_mgr
	var st: Dictionary = cm.build_stats()
	print("[perf] level=%s walk=%.0fm frames=%d avg=%.3fms p50=%.3fms p99=%.3fms max=%.3fms over25ms=%d" %
		[str(_def.get("id", "?")), _dist, n, avg, p50, p99, mx, over25])
	print("[perf] chunk_build n=%d avg=%.2fms p99=%.2fms max=%.2fms" %
		[int(st["n"]), float(st["avg"]), float(st["p99"]), float(st["max"])])
	print("[perf] peak_nodes=%d max_active=%d final_active=%d" %
		[_peak_nodes, _max_active, cm.active_count()])
	print("[perf] prof: ", cm.prof_report())
	# 硬指标：块构建 p99 <= 8ms、单帧脚本 <= 25ms。均值给 4ms 上限防回退。
	# L0 的空房间基线约 1.8ms；L0B/L2/L21/L6 内容更密，实测均值 2.4~3.4ms，仍在硬指标内。
	var ok := float(st["avg"]) <= 4.0 and float(st["p99"]) <= 8.0 and mx <= 25.0 \
		and _max_active <= 25
	print("PROBE perf %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
