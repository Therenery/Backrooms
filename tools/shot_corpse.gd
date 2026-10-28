extends SceneTree
## 验收图：把防护服尸体摆两个（不同朝向）渲一张，
## 看 Death 末帧到底是躺着还是浮着，以及尺寸对不对。
## 注意：--script 模式下 class_name 的静态方法调不到，所以这里不调 Props.hazmat_corpse，
## 直接照它的做法现场拼一个（内容与 props.gd 的 HazmatCorpse.build 一致）。
##   godot --path . --script res://tools/shot_corpse.gd

const ModelsDB := preload("res://scripts/world/models.gd")
const OUT := "F:/__AI__/tmp/corpse_sheet.png"

var _frame := 0

func _corpse(rot_y: float) -> Node3D:
	var holder := Node3D.new()
	var info: Dictionary = ModelsDB.spawn_grounded("user_hazmat")
	var body: Node3D = info.get("node")
	if body == null:
		print("MODEL MISSING")
		return holder
	body.rotation.y = rot_y
	holder.add_child(body)
	for c in body.find_children("*", "AnimationPlayer", true, false):
		var ap: AnimationPlayer = c
		for a in ap.get_animation_list():
			if str(a).contains("Death"):
				var nm := str(a)
				ap.play(nm)
				ap.seek(ap.get_animation(nm).length - 0.02, true)
				break
	return holder

func _initialize() -> void:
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

	# 1.8 米的参考杆，用来判断尸体是不是躺平了
	var pole := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 1.8, 0.06)
	pole.mesh = bm
	pole.position = Vector3(-2.4, 0.9, 0)
	root.add_child(pole)

	var a := _corpse(0.0)
	a.position = Vector3(0.0, 0.0, 0.0)
	root.add_child(a)
	var b := _corpse(PI * 0.5)
	b.position = Vector3(1.8, 0.0, 0.6)
	root.add_child(b)

	var cam := Camera3D.new()
	cam.fov = 42.0
	root.add_child(cam)
	var center := Vector3(0.0, 0.35, 0.2)
	cam.look_at_from_position(center + Vector3(1.6, 2.0, 3.6), center, Vector3.UP)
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
