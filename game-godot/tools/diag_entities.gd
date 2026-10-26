extends SceneTree
## 诊断：实体的视觉原型来自**预制场景**吗？网格数对不对？
## godot --headless --path . --script res://tools/diag_entities.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var EntScript = load("res://scripts/entities/entity.gd")
	var lv_db = root.get_node_or_null("Levels")
	var ldef: Dictionary = lv_db.get_def("L0") if lv_db != null else {}
	print("== 实体视觉原型自检 ==")
	var cases := {
		"faceling": "res://scenes/entities/faceling.tscn",
		"partygoer": "res://scenes/entities/partygoer.tscn",
		"skinstealer": "res://scenes/entities/skinstealer.tscn",
		"wretch": "res://scenes/entities/wretch.tscn",
		"smiler": "",          # 幽灵：故意没有场景（每只贴图随机）
	}
	var bad := 0
	for kind in cases.keys():
		var want := str(cases[kind])
		var e: Node = EntScript.new()
		e.setup(kind, ldef)
		var br = e.get("body_root")
		var meshes := 0
		var sprites := 0
		var stack: Array = []
		if br != null:
			stack.append(br)
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				meshes += 1
			elif cur is Sprite3D:
				sprites += 1
			for c in cur.get_children():
				stack.append(c)
		var has_scene: bool = want != ""
		var ok: bool = (meshes > 0) or (sprites > 0)
		if not ok:
			bad += 1
		# 视觉来源有**四条**路（见 entity.gd 的 setup/_build_humanoid）：
		#   ① 用户专用模型  ② Kenney CC0 角色  ③ 预制场景 .tscn  ④ 代码盒子
		# 前三者都可能是"没有 scene_file_path"的，靠网格数猜不可靠
		# （剥皮者只有 1 个网格）。所以实体自己用 meta 记了来源，这里直接读。
		var src := ""
		if br is Node3D:
			src = str((br as Node3D).scene_file_path)
		var vs := str(e.get_meta("visual_source", ""))
		var from_scene: bool = has_scene and src == want
		var verdict := ""
		if vs.begins_with("user:"):
			verdict = "来自用户模型 " + vs.substr(5)
		elif vs.begins_with("kenney:"):
			verdict = "来自 Kenney 角色 " + vs.substr(7)
		elif from_scene:
			verdict = "来自场景"
		elif has_scene:
			verdict = "来自代码生成（回退）"
		else:
			verdict = "（幽灵，无场景，贴图按实例随机）"
		# 实测**视觉的真实高度** —— 比肉眼看截图可靠。
		# 注意：实体在自检里**没有加进场景树**，所以 global_transform 是单位矩阵
		# （会量到未缩放的原始尺寸）。必须沿节点链手动累加局部变换。
		var h := 0.0
		if br != null:
			var lo := INF
			var hi := -INF
			var stk2: Array = [[br, Transform3D.IDENTITY]]
			while not stk2.is_empty():
				var pair: Array = stk2.pop_back()
				var cur3: Node = pair[0]
				var xf: Transform3D = pair[1]
				if cur3 is Node3D:
					xf = xf * (cur3 as Node3D).transform
				if cur3 is VisualInstance3D and (cur3 as VisualInstance3D).visible:
					var vi := cur3 as VisualInstance3D
					var b := vi.get_aabb()
					for corner in [b.position, b.position + b.size,
							b.position + Vector3(b.size.x, 0, 0), b.position + Vector3(0, b.size.y, 0),
							b.position + Vector3(0, 0, b.size.z)]:
						var w: Vector3 = xf * corner
						lo = minf(lo, w.y)
						hi = maxf(hi, w.y)
				for c4 in cur3.get_children():
					stk2.append([c4, xf])
			if hi > -INF:
				h = hi - lo
		var h_ok: bool = h <= 0.001 or (h >= 0.8 and h <= 4.5)
		if not h_ok:
			bad += 1
		print("  %s %-13s 网格=%-3d 精灵=%-2d 高=%.2fm %s%s" % [
			("OK  " if (ok and h_ok) else "【异常】"), kind, meshes, sprites, h, verdict,
			("  " + src if from_scene else "")])
		e.free()
	print("== 结果：", "全部有视觉内容且高度合理" if bad == 0 else "%d 项有问题" % bad, "==")
	quit(0 if bad == 0 else 1)
	return true
