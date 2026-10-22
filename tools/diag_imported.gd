extends SceneTree
## 诊断：验证 Blender 转出来的 glb 能不能被 Godot 读、尺寸对不对。
## godot --headless --path . --script res://tools/diag_imported.gd

const DIR := "res://assets/models/imported"

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var files: Array = []
	_collect(DIR, files)
	files.sort()
	print("== imported/ 下的 glb：", files.size(), " 个 ==")
	var bad := 0
	var oversize: Array = []
	for f in files:
		var ps = load(f)
		if ps == null or not (ps is PackedScene):
			print("  【载入失败】", f)
			bad += 1
			continue
		var n: Node = (ps as PackedScene).instantiate()
		if n == null:
			print("  【实例化失败】", f)
			bad += 1
			continue
		var box := _aabb(n)
		var sz := box.size
		var mx: float = maxf(sz.x, maxf(sz.y, sz.z))
		var flag := ""
		if mx > 2.6:
			flag = "  <-- 偏大"
			oversize.append(f.get_file())
		elif mx < 0.05:
			flag = "  <-- 偏小"
			oversize.append(f.get_file())
		print("  %-40s size=(%.2f, %.2f, %.2f)%s" % [f.get_file(), sz.x, sz.y, sz.z, flag])
		n.free()
	print("载入失败 ", bad, " 个；尺寸可疑 ", oversize.size(), " 个")
	quit(0)
	return true

func _collect(path: String, out: Array) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		var full := path.path_join(n)
		if d.current_is_dir():
			if not n.begins_with("."):
				_collect(full, out)
		elif n.to_lower().ends_with(".glb"):
			out.append(full)
		n = d.get_next()
	d.list_dir_end()

func _aabb(root: Node) -> AABB:
	var res := AABB()
	var first := true
	var stack: Array = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is VisualInstance3D:
			var vi := cur as VisualInstance3D
			var box := vi.get_aabb()
			var xf := vi.transform
			for p in [box.position, box.position + box.size,
					box.position + Vector3(box.size.x, 0, 0),
					box.position + Vector3(0, box.size.y, 0),
					box.position + Vector3(0, 0, box.size.z)]:
				var w: Vector3 = xf * p
				if first:
					res = AABB(w, Vector3.ZERO)
					first = false
				else:
					res = res.expand(w)
		for c in cur.get_children():
			stack.append(c)
	return res
