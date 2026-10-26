extends SceneTree
## 临时探针：每层建一次，测 draw call / 三角形 / 平均帧耗时 / 灯数，并打印环境参数。
##   Godot_console.exe --path . --resolution 1600x900 --audio-driver Dummy --script res://tools/_perf_probe.gd

var _levels := ["L0", "L5", "L11"]
var _idx := 0
var _stage := 0
var _frame := 0
var _lv: Node3D = null
var _cam: Camera3D = null
var _t0 := 0
var _acc := 0.0
var _n := 0
var _best_dc := 0
var _best_pr := 0

func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

func _process(delta: float) -> bool:
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("autoload Levels missing")
		quit(1)
		return true
	if _stage == 0:
		if _idx >= _levels.size():
			quit(0)
			return true
		var id: String = _levels[_idx]
		var def: Dictionary = lv_db.get_def(id)
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(_lv)
		_lv.setup(def, 20240928)
		_cam = Camera3D.new()
		_cam.fov = 75.0
		_cam.far = 400.0
		root.add_child(_cam)
		_cam.current = true
		var sp: Vector3 = _lv.get_spawn()
		_cam.global_position = Vector3(sp.x, sp.y + 1.65, sp.z)
		var best := Vector3.FORWARD
		var best_d := -1.0
		var space: PhysicsDirectSpaceState3D = _lv.get_world_3d().direct_space_state
		for k in range(16):
			var ang := k * TAU / 16.0
			var dir := Vector3(cos(ang), 0, sin(ang))
			var q := PhysicsRayQueryParameters3D.create(_cam.global_position, _cam.global_position + dir * 40.0, Geom.LAYER_WORLD)
			var hit: Dictionary = space.intersect_ray(q)
			var d := 40.0 if hit.is_empty() else _cam.global_position.distance_to(hit["position"])
			if d > best_d:
				best_d = d
				best = dir
		_cam.look_at(_cam.global_position + best, Vector3.UP)
		_frame = 0
		_stage = 1
		return false
	if _stage == 1:
		_frame += 1
		if _frame >= 90:
			_t0 = Time.get_ticks_usec()
			_acc = 0.0
			_n = 0
			_stage = 2
		return false
	if _stage == 2:
		_acc += delta
		_n += 1
		var dc := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		var pr := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		_best_dc = maxi(_best_dc, dc)
		_best_pr = maxi(_best_pr, pr)
		if _n >= 120:
			_report(lv_db)
			_stage = 3
		return false
	if _stage == 3:
		_lv.free()
		_cam.free()
		_lv = null
		_cam = null
		_idx += 1
		_best_dc = 0
		_best_pr = 0
		_stage = 0
		return false
	return false

func _report(lv_db) -> void:
	var id: String = _levels[_idx]
	var avg_ms := _acc / float(maxi(_n, 1)) * 1000.0
	var lights := 0
	var shadowed := 0
	var meshes := 0
	for n in _lv.find_children("*", "OmniLight3D", true, false):
		lights += 1
		if n.shadow_enabled:
			shadowed += 1
	meshes = _lv.find_children("*", "MeshInstance3D", true, false).size()
	var e: Environment = _lv.env
	print("=== %s ===" % id)
	print("  frame: avg %.2f ms (%.1f fps)  draw_calls=%d  primitives=%d" % [avg_ms, 1000.0 / maxf(avg_ms, 0.001), _best_dc, _best_pr])
	print("  omni_lights=%d shadowed=%d meshes=%d nodes=%d" % [lights, shadowed, meshes, _count(_lv)])
	print("  env: tonemap=%d exposure=%.2f white=%.2f ssao=%s r=%.2f i=%.2f ssil=%s ssr=%s" % [
		e.tonemap_mode, e.tonemap_exposure, e.tonemap_white, str(e.ssao_enabled), e.ssao_radius, e.ssao_intensity,
		str(e.ssil_enabled), str(e.ssr_enabled)])
	print("  fog: vol=%s dens=%.4f albedo=%s | glow=%s i=%.2f thr=%.2f | adj c=%.2f s=%.2f b=%.2f" % [
		str(e.volumetric_fog_enabled), e.volumetric_fog_density if e.volumetric_fog_enabled else e.fog_density,
		str(e.volumetric_fog_albedo), str(e.glow_enabled), e.glow_intensity, e.glow_hdr_threshold,
		e.adjustment_contrast, e.adjustment_saturation, e.adjustment_brightness])
	print("  ambient: color=%s energy=%.2f | def light_e=%.2f col=%s" % [
		str(e.ambient_light_color), e.ambient_light_energy,
		float(lv_db.get_def(id).get("light_e", 0.0)), str(lv_db.get_def(id).get("light_col", Color.WHITE))])

func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c
