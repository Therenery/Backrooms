extends SceneTree
## 验收图：把 user_hazmat 按三种"哪根轴朝上"的猜测各摆一个，同一张图里对比，
## 顺便看 Death 动画末帧的姿态。用来定 SCALE_FIX 和放倒时的旋转。
##   godot --path . --script res://tools/shot_hazmat.gd

const SRC := "res://assets/models/imported/user/user_hazmat.glb"
const OUT := "F:/__AI__/tmp/hazmat_sheet.png"

var _frame := 0

func _mk(scale_v: float, rot_x: float, play_death: bool) -> Node3D:
	var ps = load(SRC)
	var n: Node3D = ps.instantiate()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var mm: MeshInstance3D = mi
		if mm.skin == null:
			mm.visible = false
	var holder := Node3D.new()
	holder.add_child(n)
	holder.scale = Vector3(scale_v, scale_v, scale_v)
	holder.rotation.x = rot_x
	if play_death:
		for c in n.find_children("*", "AnimationPlayer", true, false):
			var ap: AnimationPlayer = c
			for a in ap.get_animation_list():
				if str(a).contains("Death"):
					ap.play(str(a))
					ap.seek(ap.get_animation(str(a)).length - 0.02, true)
	return holder

func _initialize() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.09, 0.09, 0.10)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.60)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-52, 34, 0)
	key.light_energy = 2.2
	key.shadow_enabled = true
	root.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18, -130, 0)
	fill.light_energy = 0.7
	root.add_child(fill)
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(24, 24)
	plane.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.22, 0.24)
	mat.roughness = 0.6
	plane.material_override = mat
	root.add_child(plane)

	# 原模型在 scale=1 时约 4.65 x 3.65 x 1.21（世界单位），三根轴都试
	var cases := [
		[0.387, 0.0, false, "X-up 0.387"],
		[0.493, 0.0, false, "Y-up 0.493"],
		[1.488, 0.0, false, "Z-up 1.488"],
		[0.493, -PI * 0.5, true, "Death -90X"],
	]
	var x := -4.5
	for c in cases:
		var holder := _mk(float(c[0]), float(c[1]), bool(c[2]))
		holder.position = Vector3(x, 0.0, 0.0)
		root.add_child(holder)
		var lb := Label3D.new()
		lb.text = str(c[3])
		lb.font_size = 42
		lb.pixel_size = 0.0016
		lb.modulate = Color(1, 0.95, 0.8)
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.no_depth_test = true
		lb.position = Vector3(x, 2.3, 0)
		root.add_child(lb)
		x += 3.0

	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	var center := Vector3(-1.5, 0.9, 0)
	cam.look_at_from_position(center + Vector3(1.0, 2.2, 7.0), center, Vector3.UP)
	cam.current = true

func _process(_d: float) -> bool:
	_frame += 1
	if _frame < 10:
		return false
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT)
	print("SHEET_SAVED ", img.get_size())
	quit()
	return true
