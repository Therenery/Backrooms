extends SceneTree
## 诊断：交互到底通不通。
## godot --headless --path . --script res://tools/diag_interact.gd
##
## 造一个合成台 + 玩家，从眼睛位置朝合成台打射线，检查：
##   1. 合成台有没有碰撞体（Area3D 的 shape）
##   2. 碰撞层对不对
##   3. 射线（collide_with_areas=true）能不能命中
##   4. interact_target() 能不能找到它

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
	lv.setup(def, 20240928)
	var holder := Node3D.new()
	root.add_child(holder)
	holder.add_child(lv)

	var PropsDB = load("res://scripts/world/props.gd")
	var GeomDB = load("res://scripts/world/geom.gd")

	print("== 交互诊断 ==")
	var ct = PropsDB.crafting_table()
	ct.position = lv.player_spawn + Vector3(0, 0, -1.6)
	lv.add_child(ct)

	# 1) 碰撞体
	var found_shapes := 0
	var layers := {}
	var stack: Array = [ct]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionShape3D:
			found_shapes += 1
			var cs := n as CollisionShape3D
			layers[cs.get_parent().collision_layer if cs.get_parent() is CollisionObject3D else -1] = true
		elif n is CollisionObject3D:
			layers[(n as CollisionObject3D).collision_layer] = true
		for c in n.get_children():
			stack.append(c)
	print("  合成台类型 = ", ct.get_class())
	print("  碰撞体数量 = ", found_shapes, "（0 就说明 interact_target 永远打不中）")
	print("  出现过的碰撞层 = ", layers.keys())
	print("  LAYER_WORLD=", GeomDB.LAYER_WORLD, " LAYER_INTERACT=", GeomDB.LAYER_INTERACT)

	# 2) 射线
	var space := holder.get_world_3d().direct_space_state
	var eye: Vector3 = lv.player_spawn + Vector3(0, 1.5, 0)
	var target: Vector3 = ct.global_position + Vector3(0, 0.5, 0)
	var dir: Vector3 = (target - eye).normalized()
	var q := PhysicsRayQueryParameters3D.create(eye, eye + dir * 2.8,
		GeomDB.LAYER_WORLD | GeomDB.LAYER_INTERACT | GeomDB.LAYER_ENTITY, [])
	q.collide_with_areas = true
	var hit: Dictionary = space.intersect_ray(q)
	print("  射线（含 Area）命中 = ", not hit.is_empty(), "  collider=", hit.get("collider"))
	q.collide_with_areas = false
	var hit2: Dictionary = space.intersect_ray(q)
	print("  射线（不含 Area）命中 = ", not hit2.is_empty(), "（false 就印证了：道具是 Area3D，必须开 collide_with_areas）")

	ct.free()
	lv.free()
	holder.free()
	quit(0)
	return true
