extends Node3D
## 联机时其他玩家的形象：写实玩家模型 + 头顶名字；网络插值平滑与动画同步。

## 外部模型库。工程约定：不用 class_name，一律 preload。
const ModelsDB := preload("res://scripts/world/models.gd")

var target_pos := Vector3.ZERO
var target_yaw := 0.0
var target_pitch := 0.0
var level := ""
var sneak := false
var name_label: Label3D

var anim_player: AnimationPlayer = null
var current_anim := ""
var _anim_idle := ""
var _anim_walk := ""
var _anim_run := ""

static func create(pname: String) -> Node3D:
	var a = (load("res://scripts/player/remote_avatar.gd") as GDScript).new()
	a.level = ""
	# 身体：优先使用用户提供的写实玩家模型（防化服后室探索者）
	var body_ok := false
	if ModelsDB.has("user_player"):
		var rp: Dictionary = ModelsDB.spawn("user_player")
		var np = rp.get("node")
		if np != null:
			var body_node := np as Node3D
			a.add_child(body_node)
			body_ok = true
			a._init_animation(body_node)
	if not body_ok:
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
	a.name_label.position = Vector3(0, 1.95, 0)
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

func _find_anim_player(n: Node) -> AnimationPlayer:
	if n == null:
		return null
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for ch in n.get_children():
		var r := _find_anim_player(ch)
		if r != null:
			return r
	return null

@warning_ignore("shadowed_variable")
func _pick_anim(kind: String) -> String:
	if anim_player == null or not is_instance_valid(anim_player):
		return ""
	var anims := anim_player.get_animation_list()
	if anims.is_empty():
		return ""
	var k := kind.to_lower()
	var picked := ""
	if k in ["idle", "stand"]:
		for a in anims:
			var l := a.to_lower()
			if l.ends_with("idle"):
				if not ("crouch" in l or "sitting" in l or "talking" in l or "hitreact" in l):
					picked = a
					break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "idle" in l:
					picked = a
					break
	elif k in ["walk", "crouch_walk"]:
		for a in anims:
			var l := a.to_lower()
			if "walk" in l or "jog" in l:
				picked = a
				break
	elif k in ["run", "sprint"]:
		for a in anims:
			var l := a.to_lower()
			if "run" in l or "sprint" in l:
				picked = a
				break

	if picked != "":
		var anim: Animation = anim_player.get_animation(picked)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR
	return picked

func _init_animation(root_node: Node) -> void:
	anim_player = _find_anim_player(root_node)
	if anim_player != null:
		_anim_idle = _pick_anim("idle")
		_anim_walk = _pick_anim("walk")
		_anim_run = _pick_anim("run")
		if _anim_idle != "":
			current_anim = _anim_idle
			anim_player.play(_anim_idle)

func _update_anim(speed: float) -> void:
	if anim_player == null or not is_instance_valid(anim_player):
		return
	var target_anim := ""
	if speed > 4.0:
		target_anim = _anim_run if _anim_run != "" else (_anim_walk if _anim_walk != "" else _anim_idle)
	elif speed > 0.2:
		target_anim = _anim_walk if _anim_walk != "" else _anim_idle
	else:
		target_anim = _anim_idle

	if target_anim != "" and target_anim != current_anim:
		current_anim = target_anim
		anim_player.play(target_anim)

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
	var move_dist := Vector2(target_pos.x - global_position.x, target_pos.z - global_position.z).length()
	var speed := move_dist / maxf(delta, 0.001)
	global_position = global_position.lerp(target_pos, minf(1.0, delta * 12.0))
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 12.0))
	_update_anim(speed)
