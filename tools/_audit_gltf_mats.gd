extends SceneTree
## 一次性审计：抽查 CATALOG 里常用 glTF 模型的材质导入
## （roughness / metallic / normal / 是否有贴图）。用完即删。
##   godot --headless --path . --script res://tools/_audit_gltf_mats.gd

const NAMES := ["prop_bed", "prop_cabinet", "user_car", "user_crt", "display_shelf",
	"prop_chair_school", "trashcan", "extinguisher", "sofa", "plant"]

func _init() -> void:
	var db = load("res://scripts/world/models.gd")
	for n in NAMES:
		if not db.has(n):
			print("%-20s MISS" % n)
			continue
		var r: Dictionary = db.spawn(n)
		var node = r.get("node")
		if node == null:
			print("%-20s SPAWN-FAIL" % n)
			continue
		var mis: Array = []
		_collect(node, mis)
		var rough := []
		var normal_cnt := 0
		var tex_cnt := 0
		var mat_cnt := 0
		for mi in mis:
			var mesh: Mesh = mi.mesh
			for s in range(mesh.get_surface_count()):
				var m = mesh.surface_get_material(s)
				if m == null:
					continue
				mat_cnt += 1
				if m is StandardMaterial3D:
					var sm: StandardMaterial3D = m
					rough.append(sm.roughness)
					if sm.normal_enabled and sm.normal_texture != null:
						normal_cnt += 1
					if sm.albedo_texture != null or sm.roughness_texture != null:
						tex_cnt += 1
		var rmin := -1.0
		var rmax := -1.0
		if not rough.is_empty():
			rmin = rough.min()
			rmax = rough.max()
		print("%-20s mats=%d tex=%d normal=%d rough=%.2f..%.2f" % [n, mat_cnt, tex_cnt, normal_cnt, rmin, rmax])
		node.free()
	quit(0)

func _collect(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect(c, out)
