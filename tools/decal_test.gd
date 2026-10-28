extends SceneTree
## 最小复现：一块地板 + 一个 Decal，看贴花到底能不能投上去
const OUT := "F:/__AI__/tmp/decal_test.png"
var _f := 0

func _initialize() -> void:
	var cam := Camera3D.new()
	cam.look_at_from_position(Vector3(0, 3.0, 4.5), Vector3(0, 0, 0), Vector3.UP)
	cam.fov = 50.0
	root.add_child(cam)
	cam.current = true

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.5, 0.5, 0.55)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.8, 0.8)
	env.ambient_light_energy = 1.0
	we.environment = env
	root.add_child(we)

	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.52, 0.45)
	mat.roughness = 0.9
	mi.material_override = mat
	root.add_child(mi)

	var p := "res://assets/textures/decals/Leaking011A/stain.png"
	print("exists=", ResourceLoader.exists(p))
	var t = load(p) if ResourceLoader.exists(p) else null
	print("tex=", t)
	var d := Decal.new()
	d.texture_albedo = t
	d.albedo_mix = 1.0
	d.size = Vector3(4, 2, 4)
	d.position = Vector3(0, 1.0, 0)
	d.cull_mask = 0xFFFFF
	root.add_child(d)
	print("decal added size=", d.size)

func _process(_d: float) -> bool:
	_f += 1
	if _f < 8:
		return false
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT)
	print("TEST_SAVED")
	quit()
	return true
