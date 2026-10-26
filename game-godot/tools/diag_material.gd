extends SceneTree
## 诊断：查生成的层级网格到底用了什么材质、有没有贴上真实贴图。
## godot --headless --path . --script res://tools/diag_material.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	var def: Dictionary = lv_db.get_def("L0")
	print("== 诊断 L0 材质 ==")
	print("真实贴图检测:")
	for s in ["wallpaper", "carpet", "ceiling", "tile", "concrete", "asphalt", "wood", "brick"]:
		print("   ", s, " albedo=", Geom.has_real_texture(s))

	print("候选路径:")
	for ext: String in [".png", ".jpg"]:
		var p := "res://assets/textures/wallpaper/albedo" + ext
		print("   ", p, " exists=", ResourceLoader.exists(p))

	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	root.add_child(lv)
	lv.setup(def, 12345)
	var found := {}
	for c in lv.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			var m: Mesh = mi.mesh
			if m == null:
				continue
			for si in range(m.get_surface_count()):
				var mat = m.surface_get_material(si)
				if mat == null:
					mat = mi.material_override
				var key := "无材质"
				var tex := "无"
				if mat is BaseMaterial3D:
					var bm := mat as BaseMaterial3D
					if bm.albedo_texture != null:
						tex = bm.albedo_texture.resource_path
						if tex == "":
							tex = "(程序化生成)"
					key = "albedo_tex=" + tex + " normal=" + str(bm.normal_enabled) + " rough_tex=" + str(bm.roughness_texture != null)
				elif mat is ShaderMaterial:
					key = "ShaderMaterial " + str((mat as ShaderMaterial).shader.resource_path)
				if not found.has(key):
					found[key] = 0
				found[key] += 1
	print("网格材质统计（按出现次数）:")
	for k in found.keys():
		print("   [", found[k], "]", k)
	lv.free()

	# 直接把材质造出来看看
	var m2 = Geom.pbr("wallpaper", Color(0.8, 0.74, 0.46), 1)
	print("Geom.pbr(\"wallpaper\") -> shader=", (m2.shader.resource_path if m2 and m2.shader else "null"),
		"  tile_meters=", (m2.get_shader_parameter("tile_meters") if m2 else "?"),
		"  tint=", (m2.get_shader_parameter("tint") if m2 else "?"))

	# Oxygen 后室资产包：看看里面到底有哪些可用的模块
	_list_pack()
	quit(0)
	return true

func _list_pack() -> void:
	var packs := [
		"res://assets/models/oxygen_backrooms/backrooms.fbx",
		"res://assets/models/oxygen_backrooms/demo/Demo_scene.fbx",
	]
	for p in packs:
		print("")
		print("== 资产包: ", p, " ==")
		if not ResourceLoader.exists(p):
			print("   不存在")
			continue
		var ps = load(p)
		if ps == null or not (ps is PackedScene):
			print("   载入失败（可能需要先在编辑器里导入 FBX）")
			continue
		var n: Node = (ps as PackedScene).instantiate()
		if n == null:
			print("   实例化失败")
			continue
		var rows: Array = []
		var stack: Array = [n]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				var mi := cur as MeshInstance3D
				var box := mi.get_aabb()
				var tris := 0
				if mi.mesh != null:
					for si in range(mi.mesh.get_surface_count()):
						var arr := mi.mesh.surface_get_arrays(si)
						if arr.size() > 0 and arr[Mesh.ARRAY_INDEX] != null:
							tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
				rows.append("%-34s size=(%.2f, %.2f, %.2f) pos=(%.2f, %.2f, %.2f) tri=%d" % [
					mi.name, box.size.x, box.size.y, box.size.z,
					box.position.x, box.position.y, box.position.z, tris])
			for c in cur.get_children():
				stack.append(c)
		rows.sort()
		print("   网格数: ", rows.size())
		for r in rows:
			print("   ", r)
		n.free()
