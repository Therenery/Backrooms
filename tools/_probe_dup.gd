extends SceneTree
## 临时探针：查手持物重复渲染 + 保温杯材质参数。

var t := 0.0
var step := 0
var _main: Node
var _p
var IV

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	IV = load("res://scripts/world/item_visual.gd")
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.0:
				step = 1
				root.get_node("Settings").starter_kit = false
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		1:
			if t > 16.0:
				step = 2
				_main = root.get_node_or_null("Main")
				_p = _main.get("player")
				_p.pitch = -0.42
				_p.head.rotation.x = _p.pitch
				_p.set_flat_item(0, {"id": "suitcase", "n": 1, "meta": {}})
				_p.hot = 0
				_p.inv_updated()
		2:
			if t > 17.2:
				step = 3
				print("=== item_mount ===")
				var mount: Node3D = _p.item_mount
				print("children=%d" % mount.get_child_count())
				for c in mount.get_children():
					print("  child %s pos=%s scale=%s" % [c.name, str(c.position), str(c.scale)])
					_dump(c, "    ")
				# 场景里所有带 suitcase 字样的节点
				print("=== scene suitcase nodes ===")
				var n := 0
				for node in root.find_children("*", "", true, false):
					var nm := str(node.name)
					if nm.to_lower().contains("suitcase"):
						n += 1
						var gp := Vector3.ZERO
						if node is Node3D:
							gp = (node as Node3D).global_position
						print("  %s (%s) global=%s dist=%.2f" % [nm, node.get_class(), str(gp), gp.distance_to(_p.global_position)])
				print("  total=%d" % n)
				# 手持材质参数
				print("=== thermos mat ===")
				var mm = IV.mat_for("thermos")
				if mm is StandardMaterial3D:
					print("  albedo=%s metallic=%.2f roughness=%.2f" % [str(mm.albedo_color), mm.metallic, mm.roughness])
				var hm = IV.held_material("thermos")
				print("  shader=%s" % str(hm.shader))
				return true
	return false

func _dump(n: Node, ind: String) -> void:
	for c in n.get_children():
		var extra := ""
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			var a: AABB = mi.get_aabb()
			extra = " aabb=%s vis=%s" % [str(a.size), str(mi.visible)]
		print("%s%s (%s)%s" % [ind, c.name, c.get_class(), extra])
		_dump(c, ind + "  ")
