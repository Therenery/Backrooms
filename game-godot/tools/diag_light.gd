extends SceneTree
## 诊断：某一层为什么黑 —— 数灯、看几何、查环境。
## godot --headless --path . --script res://tools/diag_light.gd -- L2
##
## 输出：出生点、附近灯数与最近灯距离、朝四个方向的射线遮挡、环境光/雾/曝光参数。

var _done := false
var _id := "L2"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_id = str(args[0])

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("没有 Levels 自动加载")
		quit(1)
		return true
	var def: Dictionary = lv_db.get_def(_id)
	if def.is_empty():
		print("没有这一层: ", _id)
		quit(1)
		return true

	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	root.add_child(lv)
	lv.setup(def, 20240928)
	# 需要进树才能查环境；再加到一个 World3D 容器里
	var holder := Node3D.new()
	root.add_child(holder)
	holder.add_child(lv)

	print("== 照明诊断：", _id, " (", def.get("title_zh", ""), ") ==")
	var spawn: Vector3 = lv.player_spawn
	print("  出生点 = (%.1f, %.1f, %.1f)" % [spawn.x, spawn.y, spawn.z])
	print("  可走点 = ", (lv.walk_pts as Array).size(), "  网格 = ", lv.W, "x", lv.H, "  格宽 = ", lv.cell,
		"  层高 = ", lv.wall_h)

	# 环境参数（从 level 的 env 里读）
	var env: Environment = lv.get("env") if lv.get("env") != null else null
	if env != null:
		print("  环境：ambient_energy=%.3f  fog_density=%.4f  fog_enabled=%s  volfog=%s  exposure=%.2f  brightness=%.2f" % [
			env.ambient_light_energy, env.fog_density, str(env.fog_enabled),
			str(env.volumetric_fog_enabled), env.tonemap_exposure, env.adjustment_brightness])
	else:
		print("  （拿不到 env）")

	# 数灯
	var lights: Array = lv.get("lights_all")
	if lights == null:
		lights = []
	print("  灯总数 = ", lights.size())
	var near := 0
	var nearest := 1e9
	var nearest_e := 0.0
	var nearest_r := 0.0
	for l in lights:
		if not is_instance_valid(l):
			continue
		var d: float = (l as Node3D).global_position.distance_to(spawn)
		if d < nearest:
			nearest = d
			nearest_e = (l as OmniLight3D).light_energy
			nearest_r = (l as OmniLight3D).omni_range
		if d < 6.0:
			near += 1
	print("  6 米内灯数 = ", near, "  最近灯距离 = %.2f 米 (能量 %.2f, 范围 %.2f)" % [nearest, nearest_e, nearest_r])

	# 朝四个方向打射线，看有没有被堵
	var space := lv.get_world_3d().direct_space_state
	for d2 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var q := PhysicsRayQueryParameters3D.create(spawn + Vector3(0, 1.5, 0), spawn + Vector3(0, 1.5, 0) + d2 * 12.0)
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			print("  方向 %-14s -> 12 米内无遮挡（通畅）" % str(d2))
		else:
			print("  方向 %-14s -> %.2f 米处撞墙" % [str(d2), spawn.distance_to(hit["position"])])

	# 模型数量
	var meshes := 0
	var stack: Array = [lv]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is VisualInstance3D:
			meshes += 1
		for c in n.get_children():
			stack.append(c)
	print("  视觉节点数 = ", meshes)
	lv.free()
	holder.free()
	quit(0)
	return true
