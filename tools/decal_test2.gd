extends SceneTree
const OUT := "F:/__AI__/tmp/decal_test2.png"
var _f := 0

func _initialize() -> void:
	print("renderer=", ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	var cam := Camera3D.new()
	cam.look_at_from_position(Vector3(0, 3.2, 5.0), Vector3(0, 0, 0), Vector3.UP)
	cam.fov = 55.0
	root.add_child(cam)
	cam.current = true
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.45, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 1.0
	we.environment = env
	root.add_child(we)

	var pm := PlaneMesh.new()
	pm.size = Vector2(10, 10)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.6, 0.6, 0.6)
	mi.material_override = mat
	root.add_child(mi)

	# 1) 运行时生成的纯红纹理
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 0, 0, 1))
	var red := ImageTexture.create_from_image(img)
	var d1 := Decal.new()
	d1.texture_albedo = red
	d1.albedo_mix = 1.0
	d1.size = Vector3(2.5, 4.0, 2.5)
	d1.position = Vector3(-2.2, 1.5, 0)
	root.add_child(d1)

	# 2) 烘焙出来的 stain.png
	var p := "res://assets/textures/decals/Leaking011A/stain.png"
	var t = load(p) if ResourceLoader.exists(p) else null
	var d2 := Decal.new()
	d2.texture_albedo = t
	d2.albedo_mix = 1.0
	d2.size = Vector3(2.5, 4.0, 2.5)
	d2.position = Vector3(2.2, 1.5, 0)
	root.add_child(d2)
	print("d1 tex=", d1.texture_albedo, " d2 tex=", d2.texture_albedo)

func _process(_d: float) -> bool:
	_f += 1
	if _f < 8:
		return false
	root.get_texture().get_image().save_png(OUT)
	print("TEST2_SAVED")
	quit()
	return true
