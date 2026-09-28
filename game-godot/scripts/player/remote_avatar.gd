extends Node3D
## 联机时其他玩家的形象：简易人形 + 头顶名字；网络插值平滑。

var target_pos := Vector3.ZERO
var target_yaw := 0.0
var target_pitch := 0.0
var level := ""
var sneak := false
var name_label: Label3D

static func create(pname: String) -> Node3D:
	var a = (load("res://scripts/player/remote_avatar.gd") as GDScript).new()
	a.level = ""
	# 身体
	var torso := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.26
	cap.height = 1.15
	torso.mesh = cap
	torso.material_override = Geom.plain_material("avatarbody", Color(0.35, 0.4, 0.45), 0.95)
	torso.position = Vector3(0, 0.95, 0)
	a.add_child(torso)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.22
	head.mesh = sph
	head.material_override = Geom.plain_material("avatarhead", Color(0.75, 0.62, 0.5), 0.95)
	head.position = Vector3(0, 1.68, 0)
	a.add_child(head)
	a.name_label = Props.make_label3d(pname, 26, Color(1, 1, 1, 0.9))
	a.name_label.position = Vector3(0, 2.05, 0)
	a.add_child(a.name_label)
	var cs := CollisionShape3D.new()
	var c := CapsuleShape3D.new()
	c.radius = 0.32
	c.height = 1.8
	cs.shape = c
	cs.position = Vector3(0, 0.9, 0)
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD | Geom.LAYER_PLAYER
	body.add_child(cs)
	a.add_child(body)
	return a

func set_target(pos: Vector3, yaw: float, pitch: float, lvl: String, sn: bool) -> void:
	target_pos = pos
	target_yaw = yaw
	target_pitch = pitch
	level = lvl
	sneak = sn
	# 与我不同层则隐藏
	var p = get_tree().get_first_node_in_group("player")
	visible = (Game.level_id == lvl) and (p == null or not p.dead)

func _process(delta: float) -> void:
	global_position = global_position.lerp(target_pos, minf(1.0, delta * 12.0))
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 12.0))
