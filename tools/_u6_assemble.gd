extends SceneTree
## 临时探针：拼装 KayKit 身体 + 衣服部件，验证骨骼是否共用、动画能否驱动。
##   godot --path . --script res://tools/_u6_assemble.gd

const OUT := "F:/__AI__/tmp/assembled.png"
const DIR := "res://assets/models/imported/chars/"

var _frame := 0
var _root: Node3D
var _skel: Skeleton3D

func _initialize() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.13, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.65, 0.68)
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-40, 28, 0)
	key.light_energy = 2.8
	key.shadow_enabled = true
	root.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-8, -150, 0)
	fill.light_energy = 0.9
	root.add_child(fill)
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 12)
	plane.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.27, 0.27, 0.28)
	mat.roughness = 0.8
	plane.material_override = mat
	root.add_child(plane)

	_root = Node3D.new()
	root.add_child(_root)

	# 身体
	var body = (load(DIR + "body.glb") as PackedScene).instantiate()
	_root.add_child(body)
	_skel = _find_skel(body)
	print("body 骨骼数: ", _skel.get_bone_count() if _skel != null else -1)
	if _skel != null:
		var names := []
		for i in _skel.get_bone_count():
			names.append(_skel.get_bone_name(i))
		print("骨骼: ", ", ".join(names))

	# 衣服：把每个部件的蒙皮网格挂到身体骨骼上
	for part in ["top_tee", "bottom_trousers", "boots_low", "hair_short"]:
		var p = (load(DIR + part + ".glb") as PackedScene).instantiate()
		_root.add_child(p)
		var psk := _find_skel(p)
		var moved := 0
		for mi in _meshes(p):
			var m := mi as MeshInstance3D
			m.get_parent().remove_child(m)
			_skel.add_child(m)
			m.skeleton = NodePath("..")
			m.owner = null
			moved += 1
		print("%s: 骨骼=%s 网格=%d 骨骼名一致=%s" % [
			part, psk != null, moved, _same_bones(psk)])
		p.queue_free()

	# 动画
	var ap := AnimationPlayer.new()
	_root.add_child(ap)
	var lib = (load(DIR + "anim_movement.glb") as PackedScene).instantiate()
	_root.add_child(lib)
	var lap := lib.get_node_or_null("AnimationPlayer")
	if lap != null:
		var names2: PackedStringArray = lap.get_animation_list()
		print("动画库: ", ", ".join(names2))
		if names2.size() > 0:
			ap.add_animation_library("m", lap.get_animation_library(""))
			ap.play("m/Walking_A")
	else:
		print("动画库节点没找到: ", _tree_names(lib))

	# 相机
	var cam := Camera3D.new()
	cam.fov = 38.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(1.9, 1.5, 5.2), Vector3(0, 0.9, 0), Vector3.UP)
	cam.current = true

func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var r := _find_skel(c)
		if r != null:
			return r
	return null

func _meshes(n: Node) -> Array:
	var out := []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out

func _same_bones(other: Skeleton3D) -> bool:
	if other == null or _skel == null:
		return false
	if other.get_bone_count() != _skel.get_bone_count():
		return false
	for i in _skel.get_bone_count():
		if other.get_bone_name(i) != _skel.get_bone_name(i):
			return false
	return true

func _tree_names(n: Node) -> String:
	var out := []
	for c in n.get_children():
		out.append(c.name + "<" + c.get_class() + ">")
	return ", ".join(out)

func _process(_d: float) -> bool:
	_frame += 1
	if _frame < 20:
		return false
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT)
	print("ASSEMBLED_SAVED ", img.get_size())
	quit()
	return true
