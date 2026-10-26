extends SceneTree
## M.E.G. 前哨电脑探针：
##   1) 原型被藏起来/停用后，duplicate() 出来的实例必须重新可见、可处理
##   2) 外观用 ModelsDB 的 user_crt，缩放系数 17.454，屏幕宽度约 38cm
##   3) duplicate 不会重复挂载模型（_ready 只装配一次）
## 用法：godot --headless --path . --script res://tools/probe_outpost_computer.gd

const Placer := preload("res://scripts/world/chunk/structure_placer.gd")

var _lv: Node3D = null
var _cm = null
var _def := {}
var _fails := 0
var _stage := 0
var _coord := Vector2i(1 << 30, 0)

func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		_fails += 1

func _find_by_visual(node: Node) -> Node:
	for c in node.get_children():
		if c.has_meta("visual_source"):
			return c
		var found := _find_by_visual(c)
		if found != null:
			return found
	return null

## 可见网格的世界包围盒。隐藏的程序化方块（visible=false）不计入，
## 量到的就是玩家真正看到的尺寸。
func _visible_aabb(root: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi in _meshes(root):
		if not mi.is_visible_in_tree():
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	return out

func _meshes(node: Node) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c is MeshInstance3D:
			out.append(c)
		out.append_array(_meshes(c))
	return out

func _process(_delta: float) -> bool:
	if _stage == 0:
		_stage = 1
		var lv_db = root.get_node_or_null("Levels")
		_def = lv_db.get_def("L0")
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(_def, 20261026)
		root.add_child(_lv)
		_cm = _lv.chunk_mgr
		_ok(_cm != null and _cm.has_method("tick"), "chunk_mgr ready")
		if _cm == null:
			quit(1)
			return true
		# 原型本体必须还是藏着的；探针只检查副本被还原。
		_ok(_cm._computer_proto != null, "computer prototype kept")
		if _cm._computer_proto != null:
			_ok(not _cm._computer_proto.visible
				and _cm._computer_proto.process_mode == Node.PROCESS_MODE_DISABLED,
				"prototype stays hidden/disabled")
		return false

	if _stage == 1:
		_stage = 2
		var seed := int(_lv.get("rng").seed)
		for rz in range(-20, 21):
			for rx in range(-20, 21):
				if _coord.x != (1 << 30):
					break
				for lm in Placer.landmarks_in_chunk(_def, seed, rx, rz):
					if str(lm.get("type", "")) == "meg_outpost":
						_coord = Vector2i(rx, rz)
						break
			if _coord.x != (1 << 30):
				break
		_ok(_coord.x != (1 << 30), "meg_outpost chunk found at %s" % str(_coord))
		if _coord.x == (1 << 30):
			print("PROBE outpost_computer FAIL")
			_lv.free()
			quit(1)
			return true
		if not _cm.active.has(_coord):
			_cm._build_chunk(_coord)
		var holder: Node3D = _cm.active[_coord]["node"]
		var pc := _find_by_visual(holder)
		_ok(pc != null, "outpost computer exists")
		if pc == null:
			print("PROBE outpost_computer FAIL")
			_lv.free()
			quit(1)
			return true
		var pc3 := pc as Node3D
		_ok(pc3.visible, "computer visible")
		_ok(pc3.process_mode == Node.PROCESS_MODE_INHERIT, "computer processing")
		_ok(str(pc.get_meta("visual_source", "")) == "user:user_crt",
			"visual source = %s" % str(pc.get_meta("visual_source", "")))
		var holders := 0
		for c in pc.get_children():
			if c is Node3D and not (c is MeshInstance3D) and not (c is CollisionShape3D):
				holders += 1
		_ok(holders == 1, "model holder count = %d" % holders)
		var box := _visible_aabb(pc)
		var w := box.size.x
		var h := box.size.y
		_ok(w > 0.25 and w < 0.55, "screen width = %.3fm" % w)
		_ok(h > 0.25 and h < 0.60, "screen height = %.3fm" % h)
		print("  aabb size = %.3f x %.3f x %.3f" % [box.size.x, box.size.y, box.size.z])
		print("PROBE outpost_computer %s" % ("PASS" if _fails == 0 else "FAIL"))
		_lv.free()
		quit(0 if _fails == 0 else 1)
		return true
	return true
