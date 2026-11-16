extends SceneTree
## 贴地视角巡检：把相机压到人眼高度朝下看，专门检查地面细节
## （散落物、污渍、升格出来的掉落物和名字标签）。
##   godot --path . -s res://tools/shot_floor.gd -- --level L1 --out F:/__AI__/tmp/shots
## 与 shot_levels 的区别：那个是"站在屋里看全景"，这个是"低头看脚下"。

var _started := false

func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var lv_id := "L1"
	var out_dir := "F:/__AI__/tmp/shots"
	var i := 0
	while i < args.size():
		if str(args[i]) == "--level" and i + 1 < args.size():
			i += 1
			lv_id = str(args[i])
		elif str(args[i]) == "--out" and i + 1 < args.size():
			i += 1
			out_dir = str(args[i])
		i += 1
	DirAccess.make_dir_recursive_absolute(out_dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	root.size = Vector2i(1600, 900)

	var lv_db = root.get_node("Levels")
	var def: Dictionary = lv_db.get_def(lv_id)
	var level: Node3D = load("res://scripts/world/level.gd").new()
	level.setup(def, 20240928)
	root.add_child(level)
	if level.chunk_mgr != null:
		level.chunk_mgr.prewarm(Vector2i.ZERO, 3)

	# 假玩家：升格靠它算距离，没有它散落物永远不会变成可捡的节点。
	var player := Node3D.new()
	player.name = "ShotPlayer"
	var ps := GDScript.new()
	ps.source_code = """extends Node3D
var dead := false
func give(_id: String, _n: int, _meta := {}) -> int:
	return 0
func get_camera_pos() -> Vector3:
	return global_position + Vector3(0, 1.6, 0)
func get_camera_forward() -> Vector3:
	return Vector3(0, 0, -1)
func get_speed2d() -> float:
	return 0.0
func is_looking_at(p: Vector3, dot := 0.0) -> bool:
	var d := (p - get_camera_pos()).normalized()
	return d.dot(-global_transform.basis.z) >= dot
"""
	ps.reload()
	player.set_script(ps)
	player.add_to_group("player")
	root.add_child(player)

	var cam := Camera3D.new()
	cam.current = true
	cam.fov = 72.0
	root.add_child(cam)

	var spawn: Vector3 = level.get_spawn()
	var shots := [
		{"name": "floor_a", "off": Vector3(0, 0, 0), "yaw": 0.0, "pitch": -38.0},
		{"name": "floor_b", "off": Vector3(6, 0, 3), "yaw": 140.0, "pitch": -30.0},
		{"name": "floor_c", "off": Vector3(-5, 0, 7), "yaw": 250.0, "pitch": -22.0},
	]
	for sh in shots:
		player.global_position = spawn + sh["off"]
		cam.global_position = player.global_position + Vector3(0, 1.6, 0)
		cam.rotation = Vector3(deg_to_rad(float(sh["pitch"])), deg_to_rad(float(sh["yaw"])), 0)
		player.rotation = Vector3(0, deg_to_rad(float(sh["yaw"])), 0)
		# 等升格（0.6s 武装 + 0.25s 一次的场 tick）跑完再拍
		await create_timer(1.6).timeout
		await process_frame
		await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		var path: String = out_dir + "/" + lv_id + "_" + str(sh["name"]) + ".png"
		img.save_png(path)
		print("SHOT ", path, " ", img.get_size())
	level.queue_free()
	quit()
