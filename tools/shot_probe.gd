extends SceneTree
## LOOK4 近景探针：仰拍灯盘 + 俯拍踢脚线，用于像素级验收。
## 用法: godot --path . -s res://tools/shot_probe.gd -- --out <目录>

var _started := false

func _process(_d: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false

func _run() -> void:
	var all_args: Array = []
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())
	var out_dir := "F:/__AI__/tmp/look4_shots/probe"
	var i := 0
	while i < all_args.size():
		if str(all_args[i]) == "--out" and i + 1 < all_args.size():
			i += 1
			out_dir = str(all_args[i])
		i += 1
	DirAccess.make_dir_recursive_absolute(out_dir)

	var lv_db = root.get_node_or_null("/root/Levels")
	var def: Dictionary = lv_db.get_def("L0")
	var LevelScript := load("res://scripts/world/level.gd") as GDScript
	var level: Node3D = LevelScript.new()
	root.add_child(level)
	level.setup(def, 20240928)
	await physics_frame
	await physics_frame
	await physics_frame

	var cam := Camera3D.new()
	cam.current = true
	cam.fov = 75.0
	root.add_child(cam)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	root.size = Vector2i(1600, 900)

	var lights: Array = level.lights_all
	print("[PROBE] lights=", lights.size())
	var lp: Vector3 = (lights[0] as Light3D).position

	# 探针 A：站在灯正下方 2.2m 处，抬头 55° 仰拍灯盘（画面上半 = 灯盘）
	cam.global_position = Vector3(lp.x, lp.y - 2.2, lp.z)
	cam.look_at(Vector3(lp.x, lp.y + 0.5, lp.z + 0.01), Vector3.UP)
	await create_timer(1.5).timeout
	var img: Image = root.get_texture().get_image()
	img.save_png(out_dir.path_join("probe_light.png"))
	print("[PROBE] probe_light saved, lp=", lp)

	# 探针 B：离最近墙 1.8m，眼高 1.5m，俯角看墙脚踢脚线
	var space := level.get_world_3d().direct_space_state
	var best_n := Vector3.ZERO
	var best_pos := Vector3.ZERO
	for k in range(36):
		var ang := k * TAU / 36.0
		var dir := Vector3(cos(ang), 0, sin(ang))
		var q := PhysicsRayQueryParameters3D.create(
			Vector3(lp.x, 1.5, lp.z), Vector3(lp.x, 1.5, lp.z) + dir * 6.0, Geom.LAYER_WORLD)
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty() and best_n == Vector3.ZERO:
			best_n = -dir
			best_pos = hit["position"]
	if best_pos != Vector3.ZERO:
		var eye := best_pos + best_n * 1.8 + Vector3(0, 1.5 - best_pos.y + 0.3, 0)
		eye.y = best_pos.y + 1.5
		cam.global_position = eye
		cam.look_at(best_pos + Vector3(0, 0.35, 0), Vector3.UP)
		await create_timer(1.0).timeout
		img = root.get_texture().get_image()
		img.save_png(out_dir.path_join("probe_skirt.png"))
		print("[PROBE] probe_skirt saved, wall_pos=", best_pos)
	quit(0)
