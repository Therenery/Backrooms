extends SceneTree
## 玩家模型（user_player，改过比例）与卡通防护服（user_hazmat）并排，
## 右边立一根 1.80 米参考杆。用来确认身高和风格差异。
##   godot --path . --script res://tools/shot_player_model.gd

const ModelsDB := preload("res://scripts/world/models.gd")
const OUT := "F:/__AI__/tmp/player_model.png"

var _frame := 0

func _initialize() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.10, 0.11)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.60, 0.62)
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, 36, 0)
	key.light_energy = 2.4
	key.shadow_enabled = true
	root.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-12, -140, 0)
	fill.light_energy = 0.7
	root.add_child(fill)
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(16, 16)
	plane.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.24, 0.25)
	mat.roughness = 0.7
	plane.material_override = mat
	root.add_child(plane)

	var cur: Dictionary = ModelsDB.spawn_grounded("user_player")
	if cur.get("node") != null:
		var a: Node3D = cur["node"]
		a.position = Vector3(-1.1, 0.0, 0.0)
		root.add_child(a)
		print("user_player size=", cur.get("size"))
		_lbl("user_player", Vector3(-1.1, 2.15, 0))
	var hz: Dictionary = ModelsDB.spawn_grounded("user_hazmat")
	if hz.get("node") != null:
		var b: Node3D = hz["node"]
		b.position = Vector3(0.55, 0.0, 0.0)
		b.rotation.y = -0.3
		root.add_child(b)
		print("user_hazmat size=", hz.get("size"))
		_lbl("user_hazmat", Vector3(0.55, 2.15, 0))

	# 1.80 米参考杆
	var pole := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 1.8, 0.05)
	pole.mesh = bm
	pole.position = Vector3(1.9, 0.9, 0)
	root.add_child(pole)
	_lbl("1.80m", Vector3(1.9, 1.95, 0))

	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	var center := Vector3(0.3, 0.95, 0.0)
	cam.look_at_from_position(center + Vector3(1.0, 0.55, 4.2), center, Vector3.UP)
	cam.current = true

func _lbl(t: String, p: Vector3) -> void:
	var lb := Label3D.new()
	lb.text = t
	lb.font_size = 40
	lb.pixel_size = 0.0016
	lb.modulate = Color(1, 0.95, 0.8)
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.position = p
	root.add_child(lb)

func _process(_d: float) -> bool:
	_frame += 1
	if _frame < 12:
		return false
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT)
	print("PLAYER_SAVED ", img.get_size())
	quit()
	return true
