extends SceneTree
var t := 0.0
var step := 0
var _main: Node
var _p
var _env: Environment

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		return
	img.save_png("F:/__AI__/tmp/fog6_%s.png" % n)
	# 顺手打印最暗格子
	var best := 9.0
	var bp := Vector2i.ZERO
	for gy in range(0, 900, 20):
		for gx in range(0, 1600, 20):
			var c := img.get_pixel(gx, gy)
			var l := c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			if l < best:
				best = l
				bp = Vector2i(gx, gy)
	print("FOG6 shot %s  darkest=%.3f @%s" % [n, best, str(bp)])

func _find_env(n: Node) -> Environment:
	if n is WorldEnvironment:
		return (n as WorldEnvironment).environment
	for c in n.get_children():
		var e := _find_env(c)
		if e != null:
			return e
	return null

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
				_env = _find_env(root)
				print("FOG6 env=", str(_env))
				if _env != null:
					print("FOG6 ssao=%s r=%.2f i=%.2f p=%.2f ssil=%s volfog=%s" % [_env.ssao_enabled, _env.ssao_radius, _env.ssao_intensity, _env.ssao_power, _env.ssil_enabled, _env.volumetric_fog_enabled])
				_shot("a")
		2:
			if t > 16.6:
				step = 3
				if _env != null:
					_env.ssao_enabled = false
					_env.ssil_enabled = false
				_shot("noao")
		3:
			if t > 17.2:
				step = 4
				if _env != null:
					_env.ssao_enabled = true
					_env.volumetric_fog_enabled = false
					_env.glow_enabled = false
				_shot("novol")
		4:
			if t > 17.8:
				return true
	return false
