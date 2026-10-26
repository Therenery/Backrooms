extends Node
## 开发用：在玩家正前方生成几个切出点，截图看"黑不黑、贴不贴墙"。
## 挂在 scenes/_shot.tscn 上，用 -- --tears 触发。

var _stage := 0
var _t := 0.0
var _mgr

func run() -> void:
	_stage = 1

func _process(delta: float) -> void:
	if _stage == 0:
		return
	_t += delta
	if _stage == 1 and _t > 0.5:
		_stage = 2
		var lvl = get_tree().get_first_node_in_group("level")
		var pl = get_tree().get_first_node_in_group("player")
		if lvl == null or pl == null:
			print("TEARTEST 找不到 level/player")
			return
		var mgr = null
		for c in lvl.get_children():
			if c.has_method("spawn_tear") and c.has_method("_find_attachment"):
				mgr = c
				break
		if mgr == null:
			print("TEARTEST 找不到 noclip 管理器")
			return
		print("TEARTEST 管理器找到，开始在玩家**正前方**找附着点")
		var base: Vector3 = pl.global_position
		var fwd: Vector3 = -pl.global_transform.basis.z
		var found := 0
		var surfaces := ["wall", "wall", "wall", "floor", "ceiling"]
		for i in range(surfaces.size()):
			var s: String = surfaces[i]
			# 沿着视线前方、横向岔开一点，保证落在相机视野里
			var side: Vector3 = pl.global_transform.basis.x * (float(i) - 2.0) * 1.1
			var pos: Vector3 = base + fwd * 4.0 + side
			var att: Dictionary = mgr._find_attachment(pos, s)
			if att.is_empty():
				print("   ", s, " -> 【没找到附着点】")
				continue
			found += 1
			var p: Vector3 = att["pos"]
			var n: Vector3 = att["normal"]
			print("   %-8s 附着点=(%.2f, %.2f, %.2f) 法线=(%.2f, %.2f, %.2f)" % [
				s, p.x, p.y, p.z, n.x, n.y, n.z])
			mgr.spawn_tear(p, n, "L1", s)
		print("TEARTEST 成功附着 ", found, " / ", surfaces.size())
		_stage = 3
		_mgr = mgr
	elif _stage == 3 and _t > 1.4:
		_stage = 4
		var n := 0
		print("TEARTEST 管理器子节点数 = ", _mgr.get_child_count())
		for c in _mgr.get_children():
			n += 1
			var vis := 0
			var verts := 0
			var strength := -1.0
			var alpha_ok := false
			var mp := Vector3.ZERO
			for cc in c.get_children():
				if cc is MeshInstance3D:
					vis += 1
					var mm: Mesh = (cc as MeshInstance3D).mesh
					if mm != null and mm.get_surface_count() > 0:
						verts += (mm.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
					var mat := (cc as MeshInstance3D).material_override
					if mat is ShaderMaterial:
						strength = float((mat as ShaderMaterial).get_shader_parameter("strength"))
						var cp = (mat as ShaderMaterial).get_shader_parameter("cam_pos")
						alpha_ok = cp != null and (cp as Vector3).length() > 0.01
						mp = cp if cp != null else Vector3.ZERO
			if vis > 0:
				print("   #%d 位置=%s 网格=%d 顶点=%d strength=%.2f 相机位置有效=%s %s" % [
					n, str((c as Node3D).global_position.round()), vis, verts, strength, alpha_ok, str(mp.round())])
			if n >= 3:
				break
