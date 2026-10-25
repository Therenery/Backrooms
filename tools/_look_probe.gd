extends Node
## 临时探针：跑 L0 / L5 / L11，四个固定朝向各测 40 帧，打印环境参数、draw call、三角形、帧耗时。
##   Godot_console.exe --path . --resolution 1600x900 --audio-driver Dummy res://tools/_look_probe.tscn -- --tag before
## 机位固定在出生点（眼高 1.65 米），只转朝向，四个方向取最大值，前后对比用同一套机位。
## 同时存 4 张截图，方便人眼比对。用完即删。

var _levels := ["L0", "L5", "L11"]
var _idx := 0
var _yaw_i := 0
var _stage := 0
var _frame := 0
var _lv: Node3D = null
var _cam: Camera3D = null
var _acc := 0.0
var _n := 0
var _dc := 0
var _pr := 0
var _best_dc := 0
var _best_pr := 0
var _tag := "probe"

const YAWS := [0.0, 90.0, 180.0, 270.0]

func _ready() -> void:
	Settings.gamma = 1.0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if str(args[i]) == "--tag" and i + 1 < args.size():
			_tag = str(args[i + 1])
	print("[LOOK] tag=", _tag)

func _process(delta: float) -> void:
	if _stage == 0:
		if _idx >= _levels.size():
			get_tree().quit(0)
			return
		var id: String = _levels[_idx]
		var def: Dictionary = Levels.get_def(id)
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(def, 20240928)
		add_child(_lv)
		_cam = Camera3D.new()
		_cam.fov = 75.0
		_cam.far = 400.0
		add_child(_cam)
		_cam.current = true
		if _tag.ends_with("nodetail"):
			for n in _lv.find_children("Detail*", "MeshInstance3D", true, false):
				n.visible = false
		if _tag.ends_with("noclip"):
			for n in _lv.get_children():
				if str(n.name).begins_with("Noclip") or str(n.name).begins_with("BathRoom"):
					n.visible = false
		if _tag.ends_with("hidewall"):
			for n in _lv.find_children("*", "MeshInstance3D", true, false):
				if n.mesh == null:
					continue
				var mm = n.material_override if n.material_override != null else (n.mesh.surface_get_material(0) if n.mesh.get_surface_count() > 0 else null)
				if mm is StandardMaterial3D and mm.albedo_texture != null and "yellow_wallpaper" in mm.albedo_texture.resource_path:
					n.visible = false
		if _tag.ends_with("hideall"):
			for n in _lv.find_children("*", "MeshInstance3D", true, false):
				n.visible = false
		if _tag.ends_with("nomulti"):
			for n in _lv.find_children("*", "MultiMeshInstance3D", true, false):
				print("  multi ", n.name, " count=", n.multimesh.instance_count if n.multimesh else 0)
				n.visible = false
		if _tag.ends_with("noprop"):
			for n in _lv.find_children("Mesh*", "MeshInstance3D", true, false):
				n.visible = false
		if _tag.ends_with("noenv") and _lv.env != null:
			_lv.env.ssao_enabled = false
			_lv.env.ssil_enabled = false
			_lv.env.glow_enabled = false
			_lv.env.fog_enabled = false
			_lv.env.volumetric_fog_enabled = false
			for sun in _lv.find_children("*", "DirectionalLight3D", true, false):
				sun.shadow_enabled = false
		if _tag.ends_with("nosun"):
			for sun in _lv.find_children("*", "DirectionalLight3D", true, false):
				sun.shadow_enabled = false
		var sp: Vector3 = _lv.player_spawn
		_cam.global_position = Vector3(sp.x, sp.y + 1.65, sp.z)
		_yaw_i = 0
		_best_dc = 0
		_best_pr = 0
		_aim()
		return
	if _stage == 1:
		_frame += 1
		if _frame >= 40:
			_acc = 0.0
			_n = 0
			_dc = 0
			_pr = 0
			_stage = 2
		return
	if _stage == 2:
		_acc += delta
		_n += 1
		_dc = maxi(_dc, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		_pr = maxi(_pr, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
		if _n >= 40:
			_best_dc = maxi(_best_dc, _dc)
			_best_pr = maxi(_best_pr, _pr)
			print("  yaw %3d: draw_calls=%d primitives=%d avg=%.2f ms" % [
				int(YAWS[_yaw_i]), _dc, _pr, _acc / float(maxi(_n, 1)) * 1000.0])
			_save_shot()
			_rays()
			_aabb_rays()
			_yaw_i += 1
			if _yaw_i >= YAWS.size():
				_report()
				_lv.free()
				_cam.free()
				_lv = null
				_cam = null
				_idx += 1
				_stage = 0
			else:
				_aim()
		return

func _aim() -> void:
	_cam.rotation = Vector3(deg_to_rad(-4.0), deg_to_rad(float(YAWS[_yaw_i])), 0.0)
	_frame = 0
	_stage = 1

func _save_shot() -> void:
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		return
	var dir := "F:/__AI__/agents/cbc/shots"
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png("%s/%s_%s_%d.png" % [dir, _tag, _levels[_idx], int(YAWS[_yaw_i])])

func _report() -> void:
	var id: String = _levels[_idx]
	var lights := 0
	var shadowed := 0
	for n in _lv.find_children("*", "OmniLight3D", true, false):
		lights += 1
		if n.shadow_enabled:
			shadowed += 1
	var e: Environment = _lv.env
	print("=== %s ===" % id)
	var suns := _lv.find_children("*", "DirectionalLight3D", true, false)
	for sun in suns:
		print("  sun %s shadow=%s mode=%d maxd=%.1f energy=%.2f" % [sun.name, str(sun.shadow_enabled), sun.directional_shadow_mode, sun.directional_shadow_max_distance, sun.light_energy])
	print("  settings.shadows=%s" % str(Settings.shadows))
	print("  peak: draw_calls=%d primitives=%d spawn=%s" % [_best_dc, _best_pr, str(_lv.get_spawn())])
	print("  omni_lights=%d shadowed=%d meshes=%d nodes=%d" % [lights, shadowed,
		_lv.find_children("*", "MeshInstance3D", true, false).size(), _count(_lv)])
	print("  env: tonemap=%d exposure=%.2f white=%.2f ssao=%s r=%.2f i=%.2f ssil=%s ssr=%s" % [
		e.tonemap_mode, e.tonemap_exposure, e.tonemap_white, str(e.ssao_enabled), e.ssao_radius, e.ssao_intensity,
		str(e.ssil_enabled), str(e.ssr_enabled)])
	print("  fog: vol=%s dens=%.4f | glow=%s i=%.2f thr=%.2f | adj c=%.2f s=%.2f" % [
		str(e.volumetric_fog_enabled), e.volumetric_fog_density if e.volumetric_fog_enabled else e.fog_density,
		str(e.glow_enabled), e.glow_intensity, e.glow_hdr_threshold,
		e.adjustment_contrast, e.adjustment_saturation])
func _aabb_rays() -> void:
	# 射线没打中碰撞体时，用 AABB 反查那块面到底是什么网格
	for p in [Vector2(1360, 450), Vector2(240, 450)]:
		var from := _cam.project_ray_origin(p)
		var dir := _cam.project_ray_normal(p)
		var best := ""
		var best_d := 999.0
		for mi in _lv.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null:
				continue
			var aabb: AABB = mi.global_transform * mi.mesh.get_aabb()
			if not aabb.intersects_ray(from, dir):
				continue
			var d := aabb.get_center().distance_to(from)
			if d < best_d:
				best_d = d
				var mm = mi.material_override if mi.material_override != null else (mi.mesh.surface_get_material(0) if mi.mesh.get_surface_count() > 0 else null)
				var desc := str(mm)
				if mm is StandardMaterial3D:
					desc = "tex=%s alb=%s uv=%.2f" % [str(mm.albedo_texture.resource_path.get_file() if mm.albedo_texture else "none"), str(mm.albedo_color), mm.uv1_scale.x]
				best = "%s size=%s %s" % [mi.name, str(aabb.size), desc]
		print("  aabb-ray %s -> %s" % [str(p), best])

func _rays() -> void:
	for p in [Vector2(240, 450), Vector2(1360, 450), Vector2(800, 300)]:
		var from := _cam.project_ray_origin(p)
		var to := from + _cam.project_ray_normal(p) * 40.0
		var q := PhysicsRayQueryParameters3D.create(from, to, Geom.LAYER_WORLD)
		q.hit_from_inside = true
		var hit: Dictionary = _lv.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			print("  ray %s -> none" % str(p))
			continue
		var col = hit.get("collider")
		var mi: MeshInstance3D = null
		if col is Node and col.get_parent() is MeshInstance3D:
			mi = col.get_parent()
		var info := "-"
		if mi != null:
			var mm = mi.material_override if mi.material_override != null else (mi.mesh.surface_get_material(0) if mi.mesh != null else null)
			if mm is StandardMaterial3D:
				info = "%s tex=%s alb=%s em=%s uv=%.2f" % [mi.name,
					str(mm.albedo_texture.resource_path.get_file() if mm.albedo_texture else "none"),
					str(mm.albedo_color), str(mm.emission_energy_multiplier if mm.emission_enabled else 0.0),
					mm.uv1_scale.x]
			else:
				info = "%s mat=%s" % [mi.name, str(mm)]
		print("  ray %s -> %s @%.1fm %s" % [str(p), str(col.name if col is Node else col), from.distance_to(hit["position"]), info])
	# 列出相机附近的网格，看看贴脸的那块到底是什么
	var cam_pos := _cam.global_position
	for mi in _lv.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var aabb: AABB = mi.global_transform * mi.mesh.get_aabb()
		var d := aabb.get_center().distance_to(cam_pos)
		if d > 6.0:
			continue
		var mm = mi.material_override if mi.material_override != null else (mi.mesh.surface_get_material(0) if mi.mesh.get_surface_count() > 0 else null)
		var desc := str(mm)
		if mm is StandardMaterial3D:
			desc = "tex=%s alb=%s em=%.1f" % [str(mm.albedo_texture.resource_path.get_file() if mm.albedo_texture else "none"), str(mm.albedo_color), mm.emission_energy_multiplier if mm.emission_enabled else 0.0]
		print("  near %s d=%.1f size=%s %s" % [mi.name, d, str(aabb.size), desc])

func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c
