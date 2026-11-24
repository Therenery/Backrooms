extends SceneTree
## 临时探针：关掉 SSAO / SSIL / 体积雾，逐个排除柱子旁的黑团。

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
	img.save_png("F:/__AI__/tmp/fog5_%s.png" % n)
	print("FOG5 shot ", n)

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
				var we := root.find_child("WorldEnvironment", true, false)
				print("FOG5 we=", str(we))
				if we != null:
					_env = (we as WorldEnvironment).environment
					print("FOG5 ssao=%s r=%.2f i=%.2f power=%.2f" % [_env.ssao_enabled, _env.ssao_radius, _env.ssao_intensity, _env.ssao_power])
				_shot("a")
		2:
			if t > 16.6:
				step = 3
				if _env != null:
					_env.ssao_enabled = false
				_shot("nossao")
		3:
			if t > 17.2:
				step = 4
				if _env != null:
					_env.ssao_enabled = true
					_env.ssil_enabled = false
					_env.volumetric_fog_enabled = false
				_shot("novolfog")
		4:
			if t > 17.8:
				return true
	return false
