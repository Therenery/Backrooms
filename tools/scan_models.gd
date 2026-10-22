extends SceneTree
## 扫描 assets/models/ 下所有模型文件，报告尺寸、网格数、三角面数。
## 用来给程序化层级的网格步长（cell）做对齐——模块尺寸对不上会出现缝隙。
##
## 用法（在 game-godot 目录）：
##   godot --headless --path . --script res://tools/scan_models.gd
##
## 支持的扩展名：.glb .gltf .fbx .obj .dae .blend（.blend 需要本机装 Blender）

const DIRS := ["res://assets/models"]
const EXTS := [".glb", ".gltf", ".fbx", ".obj", ".dae", ".blend"]

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var files: Array = []
	for d in DIRS:
		_walk(d, files)
	if files.is_empty():
		print("assets/models/ 下没有模型文件。")
		print("把下载的模型放进去（建议只留 .glb/.gltf/.fbx，不要留 .obj——")
		print("Godot 文档明确说 OBJ 不支持 PBR 材质），然后重跑本脚本。")
		quit(0)
		return true
	files.sort()
	print("== 模型扫描：", files.size(), " 个文件 ==")
	var sizes: Array = []
	for f in files:
		var ps = load(f)
		if ps == null or not (ps is PackedScene):
			print("  载入失败: ", f)
			continue
		var root_node: Node = (ps as PackedScene).instantiate()
		if root_node == null:
			print("  实例化失败: ", f)
			continue
		var aabb := _aabb_of(root_node)
		var tris := _tris_of(root_node)
		var meshes := _count_meshes(root_node)
		print(f.get_file(),
			"  尺寸=", _v(aabb.size), "  中心=", _v(aabb.get_center()),
			"  网格=", meshes, "  三角面=", tris)
		sizes.append({"name": f.get_file(), "size": aabb.size})
		root_node.free()
	_report_alignment(sizes)
	quit(0)
	return true

func _walk(path: String, out: Array) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		var full := path.path_join(n)
		if d.current_is_dir():
			if not n.begins_with("."):
				_walk(full, out)
		else:
			for e in EXTS:
				if n.to_lower().ends_with(e):
					out.append(full)
					break
		n = d.get_next()
	d.list_dir_end()

func _aabb_of(n: Node) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is VisualInstance3D:
			var vi := cur as VisualInstance3D
			var box := vi.get_aabb()
			# 转到 root 的局部空间（这里只做平移+缩放，足够对齐用）
			var xf := vi.global_transform
			var pts := [
				box.position,
				box.position + Vector3(box.size.x, 0, 0),
				box.position + Vector3(0, box.size.y, 0),
				box.position + Vector3(0, 0, box.size.z),
				box.position + box.size,
			]
			for p in pts:
				var w: Vector3 = xf * p
				if first:
					result = AABB(w, Vector3.ZERO)
					first = false
				else:
					result = result.expand(w)
		for c in cur.get_children():
			stack.append(c)
	return result

func _tris_of(n: Node) -> int:
	var total := 0
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var m: Mesh = (cur as MeshInstance3D).mesh
			if m != null:
				for s in range(m.get_surface_count()):
					var arr := m.surface_get_arrays(s)
					if arr.size() > 0 and arr[Mesh.ARRAY_INDEX] != null:
						total += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
					else:
						total += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		for c in cur.get_children():
			stack.append(c)
	return total

func _count_meshes(n: Node) -> int:
	var c := 0
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			c += 1
		for ch in cur.get_children():
			stack.append(ch)
	return c

func _v(v: Vector3) -> String:
	return "(%.3f, %.3f, %.3f)" % [v.x, v.y, v.z]

## 建议程序化生成时用哪个网格步长
func _report_alignment(sizes: Array) -> void:
	print("")
	print("== 网格对齐建议 ==")
	var xs: Array = []
	var zs: Array = []
	var ys: Array = []
	for s in sizes:
		var sz: Vector3 = s["size"]
		if sz.x > 0.05:
			xs.append(snappedf(sz.x, 0.001))
		if sz.z > 0.05:
			zs.append(snappedf(sz.z, 0.001))
		if sz.y > 0.05:
			ys.append(snappedf(sz.y, 0.001))
	print("  墙面模块的 x 尺寸样本: ", xs.slice(0, 12))
	print("  墙面模块的 z 尺寸样本: ", zs.slice(0, 12))
	print("  模块高度样本: ", ys.slice(0, 12))
	if not xs.is_empty():
		print("  → 把这几个尺寸的公约数（通常是 1/2/4/5 米）设成层级的 cell，")
		print("    现在 level.gd 里的 cell 来自 levels_db 的 \"cell\" 字段，需一并改。")
