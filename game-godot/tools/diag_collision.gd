extends SceneTree
## 诊断：地面碰撞到底有没有生效。
## godot --headless --path . --script res://tools/diag_collision.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	var def: Dictionary = lv_db.get_def("L0")
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	root.add_child(lv)
	lv.setup(def, 12345)

	print("== 世界里有哪些碰撞体 ==")
	var static_bodies := 0
	var with_shape := 0
	var area3d := 0
	var stack: Array = [lv]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is StaticBody3D:
			static_bodies += 1
			var sb := n as StaticBody3D
			if sb.get_child_count() > 0 and sb.get_child(0) is CollisionShape3D:
				with_shape += 1
			if static_bodies <= 4:
				var cs := sb.get_child(0) as CollisionShape3D
				print("   StaticBody layer=", sb.collision_layer, " mask=", sb.collision_mask,
					" shape=", (cs.shape.get_class() if cs and cs.shape else "无"),
					" 全局位置=", sb.global_position)
		elif n is Area3D:
			area3d += 1
		for c in n.get_children():
			stack.append(c)
	print("   StaticBody3D 总数=", static_bodies, " 其中有形状=", with_shape, "  Area3D=", area3d)

	var spawn: Vector3 = lv.get_spawn()
	print("== 射线测试 spawn=", spawn, " ==")
	var space := lv.get_world_3d().direct_space_state
	for mask in [1, 0xFFFFFFFF]:
		var from := spawn + Vector3(0, 6, 0)
		var to := spawn + Vector3(0, -20, 0)
		var q := PhysicsRayQueryParameters3D.create(from, to, mask)
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			print("   mask=", mask, " -> 没打到任何东西")
		else:
			print("   mask=", mask, " -> 命中 layer=", hit.get("collider").collision_layer,
				" 位置=", hit.get("position"), " 法线=", hit.get("normal"))
	lv.free()
	quit(0)
	return true
