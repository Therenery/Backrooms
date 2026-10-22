extends SceneTree
## 诊断：统计某层实际用到的 PBR 材质（贴图路径、tint、三平面），确认没有漏网的程序化材质。
## godot --headless --path . --script res://tools/diag_pbr.gd -- L0

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var args := OS.get_cmdline_user_args()
	var lid := str(args[0]) if args.size() > 0 else "L0"
	var lv_db = root.get_node_or_null("Levels")
	var def: Dictionary = lv_db.get_def(lid)
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	root.add_child(lv)
	lv.setup(def, 20240928)
	var seen := {}
	_collect(lv, seen)
	var keys := seen.keys()
	keys.sort()
	print("== %s 材质清单（%d 种） ==" % [lid, keys.size()])
	for k: String in keys:
		print("  %-62s x%d" % [k, seen[k]])
	quit(0)
	return true

func _collect(n: Node, seen: Dictionary) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mats: Array = []
		if mi.material_override != null:
			mats.append(mi.material_override)
		elif mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var m = mi.mesh.surface_get_material(si)
				if m != null:
					mats.append(m)
		for m in mats:
			var key := _describe(m)
			seen[key] = int(seen.get(key, 0)) + 1
	for c in n.get_children():
		_collect(c, seen)

func _describe(m) -> String:
	if m is BaseMaterial3D:
		var b := m as BaseMaterial3D
		var tex := "-"
		if b.albedo_texture != null:
			tex = b.albedo_texture.resource_path.get_file()
		var col := b.albedo_color
		var tri := "tri" if b.uv1_triplanar else "uv"
		var uv := "%.3f" % b.uv1_scale.x
		return "PBR %s c=(%.2f,%.2f,%.2f) %s scale=%s" % [tex, col.r, col.g, col.b, tri, uv]
	if m is ShaderMaterial:
		return "SHADER " + str((m as ShaderMaterial).shader.resource_path.get_file() if (m as ShaderMaterial).shader else "-")
	return "OTHER " + str(m)
