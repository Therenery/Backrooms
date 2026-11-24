extends SceneTree
## 临时探针：把四个用户实体模型并排渲染，看现在到底长什么样。
##   godot --path . --script res://tools/_u6_humans.gd

const ModelsDB := preload("res://scripts/world/models.gd")
const OUT := "F:/__AI__/tmp/humans.png"

var _frame := 0

func _initialize() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.12, 0.12, 0.13)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.65, 0.68)
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45, 32, 0)
	key.light_energy = 2.6
	key.shadow_enabled = true
	root.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-10, -145, 0)
	fill.light_energy = 0.8
	root.add_child(fill)
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	plane.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.26, 0.26, 0.27)
	mat.roughness = 0.75
	plane.material_override = mat
	root.add_child(plane)

	var ids := ["user_faceling"]
	var scales := {"user_faceling": 1.039}
	var x := 0.0
	for id in ids:
		var r: Dictionary = ModelsDB.spawn_grounded(id)
		if r.get("node") != null:
			var n: Node3D = r["node"]
			n.scale = Vector3.ONE * float(scales.get(id, 1.0))
			var mm := _first_mesh(n)
			if mm != null:
				var CL = load("res://scripts/world/character_look.gd")
				CL.dress(mm)
				print("已上色：表面数=", mm.mesh.get_surface_count())
			n.position = Vector3(x, 0.0, 0.0)
			root.add_child(n)
			print("%s size=%s" % [id, r.get("size")])
			_lbl(id, Vector3(x, 2.5, 0))
		else:
			print("%s 加载失败" % id)
		x += 2.2

	var cam := Camera3D.new()
	cam.fov = 42.0
	root.add_child(cam)
	var center := Vector3(0.0, 1.0, 0.0)
	cam.look_at_from_position(Vector3(0.9, 1.35, 3.0), Vector3(0.0, 0.95, 0.0), Vector3.UP)
	cam.current = true

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var r := _first_mesh(c)
		if r != null:
			return r
	return null

func _lbl(t: String, p: Vector3) -> void:
	var lb := Label3D.new()
	lb.text = t
	lb.font_size = 34
	lb.pixel_size = 0.0022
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
	print("HUMANS_SAVED ", img.get_size())
	quit()
	return true
