extends SceneTree
## 临时探针：找出场景里那团"孤立黑雾"是哪个节点。

var t := 0.0
var step := 0
var _main: Node
var _p

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		print("FOG shot null ", n)
		return
	img.save_png("F:/__AI__/tmp/fog_%s.png" % n)
	print("FOG shot ", n)

func _scan(n: Node, depth := 0) -> void:
	var pad := ""
	for i in range(depth):
		pad += "  "
	if n is CPUParticles3D or n is GPUParticles3D or n is FogVolume or n is MeshInstance3D:
		var extra := ""
		if n is CPUParticles3D:
			extra = " amount=%d lifetime=%.1f pos=%s" % [(n as CPUParticles3D).amount, (n as CPUParticles3D).lifetime, str((n as CPUParticles3D).global_position)]
		elif n is MeshInstance3D:
			extra = " mesh=%s pos=%s" % [str((n as MeshInstance3D).mesh), str((n as MeshInstance3D).global_position)]
		print("NODE %s%s (%s)%s" % [pad, n.name, n.get_class(), extra])
	for c in n.get_children():
		_scan(c, depth + 1)

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.0:
				step = 1
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		1:
			if t > 16.0:
				step = 2
				_main = root.get_node_or_null("Main")
				_p = _main.get("player")
				_p.pitch = -0.42
				_p.head.rotation.x = _p.pitch
				_shot("normal")
		2:
			if t > 17.0:
				step = 3
				print("=== SCAN ===")
				_scan(root)
		3:
			if t > 17.4:
				step = 4
				# 关掉所有粒子再截一张
				var stack: Array = [root]
				while not stack.is_empty():
					var n: Node = stack.pop_back()
					if n is CPUParticles3D or n is GPUParticles3D:
						(n as Node3D).visible = false
					for c in n.get_children():
						stack.append(c)
				_shot("nodust")
		4:
			if t > 18.0:
				return true
	return false
