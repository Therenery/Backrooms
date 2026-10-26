extends Node3D
## Level 268「The Bath Room」——跨层现象，不是可以走进去的层级。
##
## 按 Wikidot 原文：它是一扇门，会在几乎任何层级上突然出现，
## 出现在「内急的人」2~5 米外；你冲过去，它总在你够到之前关上。
## 门后有轻笑，偶尔是「等一下！」「马上就好！」——但它再没打开过。
## 上当的人会得到「浴室之耻」：一张撕不掉的厕纸。

const GeomLib := preload("res://scripts/world/geom.gd")

const MIN_DIST := 2.2
const MAX_DIST := 4.8
const COOLDOWN_MIN := 70.0
const COOLDOWN_MAX := 160.0
const CLOSE_R := 1.25

var _level: Node3D
var _def: Dictionary
var _rng := RandomNumberGenerator.new()
var _timer := 45.0
var _door: Node3D = null

func setup(level: Node3D, def: Dictionary, rng: RandomNumberGenerator) -> void:
	_level = level
	_def = def
	_rng.seed = int(rng.randi())
	_timer = _rng.randf_range(COOLDOWN_MIN, COOLDOWN_MAX)

func _process(delta: float) -> void:
	# 隐藏层不出这个现象（它本身就是那个现象，不是一个地方）
	if bool(_def.get("hidden", false)):
		return
	if _door != null and is_instance_valid(_door):
		_watch_door()
		return
	_timer -= delta
	if _timer <= 0.0:
		_try_spawn()

## 在玩家附近随机一个方向、2~5 米处，立起那扇门。
func _try_spawn() -> void:
	_timer = _rng.randf_range(COOLDOWN_MIN, COOLDOWN_MAX)
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var a := _rng.randf() * TAU
	var d := _rng.randf_range(MIN_DIST, MAX_DIST)
	var pos: Vector3 = p.global_position + Vector3(sin(a), 0.0, cos(a)) * d
	pos.y = p.global_position.y
	_door = _build_door()
	add_child(_door)
	_door.global_position = pos
	var flat := Vector3(p.global_position.x, pos.y, p.global_position.z)
	if flat.distance_to(pos) > 0.05:
		_door.look_at(flat, Vector3.UP)
	Audio.play_world("creak_2", pos, -15.0, 1.3)
	SubtitleFeed.say("sub_creak", pos)

## 白漆门 + 门框，尺寸贴近真实厕所门。
func _build_door() -> Node3D:
	var root := Node3D.new()
	var b := GeomLib.Builder.new()
	b.mat = GeomLib.plain_material("bathdoor", Color(0.87, 0.86, 0.83), 0.78)
	# 门板
	b.box(Vector3(-0.42, 0.0, -0.03), Vector3(0.42, 2.02, 0.03))
	# 门框（左右 + 上）
	b.box(Vector3(-0.50, 0.0, -0.05), Vector3(-0.42, 2.10, 0.05))
	b.box(Vector3(0.42, 0.0, -0.05), Vector3(0.50, 2.10, 0.05))
	b.box(Vector3(-0.50, 2.02, -0.05), Vector3(0.50, 2.10, 0.05))
	var mi: MeshInstance3D = b.build(b.mat)
	root.add_child(mi)
	return root

func _watch_door() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if p.global_position.distance_to(_door.global_position) > CLOSE_R:
		return
	_close_door(p)

## 门永远在你够到之前关上。
func _close_door(p) -> void:
	var pos: Vector3 = _door.global_position
	Audio.play_world("creak_1", pos, -4.0, 0.8)
	Audio.play_world("growl_1", pos, -17.0, 1.8)   # 门后的轻笑
	SubtitleFeed.say("sub_creak", pos)
	SubtitleFeed.say("sub_growl", pos)
	_door.queue_free()
	_door = null
	if p.has_method("give"):
		p.give("toilet_paper", 1)
