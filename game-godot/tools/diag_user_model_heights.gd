extends SceneTree
## 一次性脚本：量新下载的 4 个用户模型的 AABB 高度，用来反推缩放系数。
## 用法：godot --headless --path . --script res://tools/diag_user_model_heights.gd
##
## 目标高度：faceling 1.9、wretch 1.8、dog 0.9、bone_thief 2.6。
## 系数 = 目标高度 / 实测高度。

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var ModelsDB := preload("res://scripts/world/models.gd")
	var targets := {
		"user_faceling": 1.9,
		"user_wretch": 1.8,
		"user_dog": 0.9,
		"user_bone_thief": 2.6,
	}
	print("== 用户模型高度测量 ==")
	print("  逻辑名              实测高度(m)  目标高度(m)  建议系数")
	for un in targets.keys():
		if not ModelsDB.has(un):
			print("  %-22s 【文件缺失】" % un)
			continue
		var r: Dictionary = ModelsDB.spawn(un)
		var n = r.get("node")
		if n == null:
			print("  %-22s 【加载失败】" % un)
			continue
		var h := _measure_height(n as Node3D)
		var tgt: float = targets[un]
		var sc: float = tgt / h if h > 0.001 else 1.0
		print("  %-22s %.3f        %.1f          %.3f" % [un, h, tgt, sc])
		(n as Node3D).free()
	print("== 完成 ==")
	quit(0)
	return true

## 沿节点链手动累加局部变换量 AABB 的 y 高度（和 diag_entities.gd 一样的方法）
func _measure_height(root: Node3D) -> float:
	var lo := INF
	var hi := -INF
	var stk: Array = [[root, Transform3D.IDENTITY]]
	while not stk.is_empty():
		var pair: Array = stk.pop_back()
		var cur: Node = pair[0]
		var xf: Transform3D = pair[1]
		if cur is Node3D:
			xf = xf * (cur as Node3D).transform
		if cur is VisualInstance3D and (cur as VisualInstance3D).visible:
			var vi := cur as VisualInstance3D
			var b := vi.get_aabb()
			for corner in [b.position, b.position + b.size,
					b.position + Vector3(b.size.x, 0, 0), b.position + Vector3(0, b.size.y, 0),
					b.position + Vector3(0, 0, b.size.z)]:
				var w: Vector3 = xf * corner
				lo = minf(lo, w.y)
				hi = maxf(hi, w.y)
		for c in cur.get_children():
			stk.append([c, xf])
	if hi > -INF:
		return hi - lo
	return 0.0
