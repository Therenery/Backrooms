extends SceneTree
## 道具陈列图：把新接入的 12 个 Poly Haven 模型按 4x3 摆一排，正面 3/4 视角渲染一张，
## 用来肉眼验收"尺寸是否真实、材质是否写实、朝向是否合理"。
##   godot --path . --script res://tools/shot_props.gd

const ModelsDB := preload("res://scripts/world/models.gd")
const OUT := "F:/__AI__/tmp/props_sheet.png"
const IDS := [
	"prop_barrel_steel", "prop_barrel_rusty", "prop_ammo_box",
	"prop_bananas", "prop_binoculars", "prop_bleach",
	"prop_bolt_cutters", "prop_blowtorch", "prop_can_rusted",
	"prop_cement_bag", "prop_chemistry_set", "prop_drill",
]
const COLS := 4
const GAP := 1.55

var _frame := 0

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

	# 地面：给一点反射，能看出桶和钢件的金属感
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 14)
	plane.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.20, 0.20, 0.22)
	mat.roughness = 0.55
	mat.metallic = 0.0
	plane.material_override = mat
	root.add_child(plane)

	for i in range(IDS.size()):
		var id: String = str(IDS[i])
		var info: Dictionary = ModelsDB.spawn_grounded(id, false)
		var node: Node3D = info.get("node")
		if node == null:
			print("MISSING ", id)
			continue
		var cx := i % COLS
		var cz := int(i / COLS)
		node.position = Vector3((cx - (COLS - 1) * 0.5) * GAP, 0.0, cz * GAP)
		root.add_child(node)
		var lb := Label3D.new()
		lb.text = id.replace("prop_", "")
		lb.font_size = 42
		lb.pixel_size = 0.0016
		lb.modulate = Color(1, 0.95, 0.8)
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.no_depth_test = true
		lb.position = node.position + Vector3(0, 0.55, 0)
		root.add_child(lb)
		var aabb: AABB = ModelsDB.get_aabb(id)
		print("PLACED ", id, " size=", aabb.size)

	var cam := Camera3D.new()
	cam.fov = 34.0
	root.add_child(cam)
	var center := Vector3(0, 0.35, GAP)
	cam.look_at_from_position(center + Vector3(2.2, 3.4, 6.4), center, Vector3.UP)
	cam.current = true

func _process(_d: float) -> bool:
	_frame += 1
	if _frame < 8:
		return false
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT)
	print("SHEET_SAVED ", img.get_size())
	quit()
	return true
