extends SceneTree
## 验收图：三具防护服尸体摆不同朝向，看躺姿、尺寸、有没有陷进地面。
## --script 模式下 class_name 的静态方法调不到，所以从 props.gd 的常量表里
## 直接取内部类 Corpse 来 new（内部类在 GDScript 里就是脚本常量）。
##   godot --path . --script res://tools/shot_corpse.gd

const OUT := "F:/__AI__/tmp/corpse_sheet.png"

var _frame := 0
var _corpse_cls = null

func _initialize() -> void:
	# 必须用 load() 拿脚本对象：preload 成常量后会被当成类本身，静态/常量都取不到
	var ps = load("res://scripts/world/props.gd")
	_corpse_cls = ps.get_script_constant_map().get("Corpse")
	if _corpse_cls == null:
		print("CORPSE CLASS NOT FOUND")
		quit(1)
		return
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.09, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.58, 0.55)
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-55, 40, 0)
	key.light_energy = 2.4
	key.shadow_enabled = true
	root.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -140, 0)
	fill.light_energy = 0.6
	root.add_child(fill)
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	plane.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.26, 0.25, 0.24)
	mat.roughness = 0.75
	plane.material_override = mat
	root.add_child(plane)

	var pole := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 1.8, 0.05)
	pole.mesh = bm
	pole.position = Vector3(-3.0, 0.9, 0)
	root.add_child(pole)

	var spots := [[Vector3(-1.2, 0, 0), 0.0], [Vector3(1.4, 0, 0.4), PI * 0.5], [Vector3(0.2, 0, 2.0), PI]]
	for s in spots:
		var c = _corpse_cls.new()
		c.loot_table = ["almond"]
		c.build(float(s[1]))
		c.position = s[0]
		root.add_child(c)

	var cam := Camera3D.new()
	cam.fov = 44.0
	root.add_child(cam)
	var center := Vector3(0.0, 0.3, 0.9)
	cam.look_at_from_position(center + Vector3(2.4, 3.2, 4.6), center, Vector3.UP)
	cam.current = true

func _process(_d: float) -> bool:
	_frame += 1
	if _frame < 12:
		return false
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT)
	print("CORPSE_SAVED ", img.get_size())
	quit()
	return true
