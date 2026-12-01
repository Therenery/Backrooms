extends SceneTree
## 临时探针（u5 / L1）：统计单块节点数、MeshInstance 数、建块耗时，
## 并列出 AABB 异常大的 MeshInstance，帮助定位穿插/穿模的几何。
##   Godot_console.exe --path . --headless --script res://tools/_u5_l1probe.gd

var _stage := 0
var _lv: Node3D = null
var _t0 := 0

func _initialize() -> void:
	pass

func _process(_delta: float) -> bool:
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("autoload Levels missing")
		quit(1)
		return true
	if _stage == 0:
		var def: Dictionary = lv_db.get_def("L1")
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(_lv)
		_lv.setup(def, 20240928)
		if _lv.get("chunk_mgr") == null:
			_lv.call("_setup_chunked")
		_t0 = Time.get_ticks_msec()
		_stage = 1
		return false
	if _stage == 1:
		var mgr = _lv.get("chunk_mgr")
		if mgr == null:
			print("no chunk_mgr")
			quit(1)
			return true
		mgr.prewarm(Vector2i(0, 0), 1)
		print("[probe] prewarm 3x3 ms=", Time.get_ticks_msec() - _t0)
		var stats: Dictionary = mgr.build_stats()
		print("[probe] build_stats ", stats)
		var keys: Array = mgr.active.keys()
		keys.sort()
		for c in keys:
			var info: Dictionary = mgr.active[c]
			var node: Node3D = info["node"]
			var meshes := node.find_children("*", "MeshInstance3D", true, false)
			var tris := 0
			var big := 0
			for m in meshes:
				var mi := m as MeshInstance3D
				if mi.mesh == null:
					continue
				tris += mi.mesh.get_faces().size() / 3
				var ab: AABB = mi.get_aabb()
				if ab.size.length() > 12.0:
					big += 1
			print("[probe] chunk ", c, " children=", node.get_child_count(),
				" meshes=", meshes.size(), " tris=", tris, " lights=",
				(info.get("lights", []) as Array).size(),
				" props=", (info["data"].props as Array).size(),
				" structures=", (info["data"].structures as Array).size())
		# 找出 AABB 离谱的 MeshInstance（穿模/错位的几何）
		for c in keys:
			var node2: Node3D = mgr.active[c]["node"]
			for m in node2.find_children("*", "MeshInstance3D", true, false):
				var mi2 := m as MeshInstance3D
				var ab2: AABB = mi2.get_aabb()
				if ab2.size.length() > 30.0:
					print("[probe] BIG ", node2.name, " ", mi2.name, " size=", ab2.size,
						" pos=", mi2.global_position, " mat=",
						mi2.material_override.resource_name if mi2.material_override else "-")
		# 列出天花板附近、沿 z 拉得很长的网格（黑楔的嫌疑对象）
		var node3: Node3D = mgr.active[Vector2i(0, 0)]["node"]
		for m in node3.find_children("*", "MeshInstance3D", true, false):
			var mi3 := m as MeshInstance3D
			var ab3: AABB = mi3.get_aabb()
			if ab3.position.y + ab3.size.y < 2.6:
				continue
			if ab3.size.z < 6.0:
				continue
			if ab3.position.x > 22.5 or ab3.position.x + ab3.size.x < 22.5:
				continue
			print("[probe] CEIL ", mi3.name, " aabb=", ab3, " surfaces=",
				(mi3.mesh.get_surface_count() if mi3.mesh else 0))
		# 天花板平面的三角形与法线
		for m in node3.find_children("*", "MeshInstance3D", true, false):
			var mi4 := m as MeshInstance3D
			var ab4: AABB = mi4.get_aabb()
			if ab4.size.x < 30.0 or ab4.size.y > 0.01:
				continue
			var arr := mi4.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			print("[probe] PLANE verts=", verts.size(), " tris=", verts.size() / 3)
			for i in range(mini(verts.size(), 12)):
				print("   v", i, " ", verts[i], " n", norms[i])
		quit(0)
		return true
	return true
