extends Node
## 临时探针（场景模式，autoload 正常）：每层建一次，测 draw call / 三角形 / 平均帧耗时 / 灯数。
##   Godot_console.exe --path . --resolution 1600x900 --audio-driver Dummy res://tools/_perf_scene.tscn

var _levels := ["L0", "L5", "L11"]
var _idx := 0
var _stage := 0
var _frame := 0
var _lv: Node3D = null
var _cam: Camera3D = null
var _acc := 0.0
var _n := 0
var _best_dc := 0
var _best_pr := 0
var _tag := ""

func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if str(args[i]) == "--tag" and i + 1 < args.size():
			_tag = str(args[i + 1])
	print("[PERF] tag=", _tag)

func _process(delta: float) -> void:
	if _stage == 0:
		if _idx >= _levels.size():
			get_tree().quit(0)
			return
		var id: String = _levels[_idx]
		var def: Dictionary = Levels.get_def(id)
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		add_child(_lv)
		_lv.setup(def, 20240928)
		_cam = Camera3D.new()
		_cam.fov = 75.0
		_cam.far = 400.0
		add_child(_cam)
		_cam.current = true
		var sp: Vector3 = _lv.get_spawn()
		_cam.global_position = Vector3(sp.x, sp.y + 1.65, sp.z)
		var best := Vector3.FORWARD
		var best_d := -1.0
		var best_score := -1.0
		var space: PhysicsDirectSpaceState3D = _lv.get_world_3d().direct_space_state
		for k in range(24):
			var ang := k * TAU / 24.0
			var dir := Vector3(cos(ang), 0, sin(ang))
			var q := PhysicsRayQueryParameters3D.create(_cam.global_position, _cam.global_position + dir * 30.0, Geom.LAYER_WORLD)
			var hit: Dictionary = space.intersect_ray(q)
			if hit.is_empty():
				continue
			var d := _cam.global_position.distance_to(hit["position"])
			# 走廊视角：前方 4~16 米有墙最好，太近贴脸、太远是虚空
			var score := -1.0
			if d >= 4.0 and d <= 16.0:
				score = 10.0 - absf(d - 9.0)
			if score > best_score:
				best_score = score
				best_d = d
				best = dir
		if best_score < 0.0:
			best = Vector3.FORWARD
		_cam.look_at(_cam.global_position + best, Vector3.UP)
		_frame = 0
		_stage = 1
		return
	if _stage == 1:
		_frame += 1
		if _frame >= 90:
			_acc = 0.0
			_n = 0
			_stage = 2
		return
	if _stage == 2:
		_acc += delta
		_n += 1
		_best_dc = maxi(_best_dc, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		_best_pr = maxi(_best_pr, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
		if _n >= 120:
			_report()
			var img: Image = get_viewport().get_texture().get_image()
			if img != null:
				var dir := "F:/__AI__/agents/dsh/shots"
				DirAccess.make_dir_recursive_absolute(dir)
				img.save_png("%s/%s_%s.png" % [dir, _tag, _levels[_idx]])
			_stage = 3
		return
	if _stage == 3:
		_lv.free()
		_cam.free()
		_lv = null
		_cam = null
		_idx += 1
		_best_dc = 0
		_best_pr = 0
		_stage = 0

func _report() -> void:
	var id: String = _levels[_idx]
	var avg_ms := _acc / float(maxi(_n, 1)) * 1000.0
	var lights := 0
	var shadowed := 0
	for n in _lv.find_children("*", "OmniLight3D", true, false):
		lights += 1
		if n.shadow_enabled:
			shadowed += 1
	var meshes: int = _lv.find_children("*", "MeshInstance3D", true, false).size()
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
		float(Levels.get_def(id).get("light_e", 0.0)), str(Levels.get_def(id).get("light_col", Color.WHITE))])
	for p in [Vector2(1520, 405), Vector2(320, 360), Vector2(800, 810), Vector2(800, 90)]:
		var from := _cam.project_ray_origin(p)
		var to := from + _cam.project_ray_normal(p) * 60.0
		var q := PhysicsRayQueryParameters3D.create(from, to, Geom.LAYER_WORLD)
		var hit: Dictionary = _lv.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			print("  ray %s -> none" % str(p))
			continue
		var col = hit.get("collider")
		var mi: MeshInstance3D = null
		if col is Node:
			var par = col.get_parent()
			if par is MeshInstance3D:
				mi = par
		var mat_path := "-"
		if mi != null:
			var mm = mi.material_override if mi.material_override != null else (mi.mesh.surface_get_material(0) if mi.mesh != null else null)
			if mm is StandardMaterial3D:
				mat_path = "%s tex=%s uv=%.3f tri=%s" % [mi.name, str(mm.albedo_texture.resource_path if mm.albedo_texture else "none"), mm.uv1_scale.x, str(mm.uv1_triplanar)]
			else:
				mat_path = "%s mat=%s" % [mi.name, str(mm)]
		print("  ray %s -> %s @%.1fm  %s" % [str(p), str(col.name if col is Node else col), from.distance_to(hit["position"]), mat_path])

func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c
