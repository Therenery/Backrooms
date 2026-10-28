extends Node3D
## 上弦闹钟。放在地上响 RING_TIME 秒：每 TICK 秒响一下，并把整层的实体往这边引。
##
## 用途是「替你出声」——实体听见了会朝它走，你趁这十几秒离开。
## 响完自动变成普通掉落物，捡回来还能再上一次弦，所以它是道具不是消耗品。
##
## 声音借 impact/metal_1 拉高音调顶替铃铛：工程里没有钟声素材，
## 硬造一个 ogg 不如先把机制跑通。

const PickupsScript := preload("res://scripts/world/pickups.gd")

const RING_TIME := 16.0
const TICK := 0.85
const LURE_R := 22.0

var _t := 0.0
var _next := 0.0
var _spin := 0.0
var _mesh: MeshInstance3D = null

func _ready() -> void:
	_build()
	# 放下就响，别让玩家怀疑自己没放成功
	_tick()

func _build() -> void:
	_mesh = MeshInstance3D.new()
	_mesh.mesh = ItemVisual.mesh_for("alarm_clock")
	_mesh.material_override = ItemVisual.mat_for("alarm_clock")
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_mesh)

func _process(delta: float) -> void:
	_t += delta
	if _t >= RING_TIME:
		_finish()
		return
	if _t >= _next:
		_tick()
	# 响的时候整个钟在轻微抖：暗处看不清形状，抖动也能让人知道它在响
	var amp := 1.0 if _t < RING_TIME - 0.6 else 0.0
	_spin += delta * 26.0
	if _mesh:
		_mesh.rotation.z = sin(_spin) * 0.06 * amp
		_mesh.rotation.y = sin(_spin * 0.5) * 0.10 * amp

func _tick() -> void:
	_next = _t + TICK
	Audio.play_world("impact/metal_1", global_position + Vector3(0, 0.10, 0), -5.0, randf_range(1.32, 1.52))
	get_tree().call_group("level", "lure_entities", global_position, LURE_R)

func _finish() -> void:
	var parent := get_parent()
	var pos := global_position
	queue_free()
	if parent == null:
		return
	PickupsScript.spawn(parent, "alarm_clock", 1, pos)
