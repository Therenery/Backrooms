extends Node3D
## 上弦闹钟 / 电池闹钟共用的落地体。放在地上响 RING_TIME 秒：
## 每 TICK 秒响一下，并把整层的实体往这边引。
##
## 用途是「替你出声」——实体听见了会朝它走，你趁这十几秒离开。
## 响的时候也能捡：右键拿起来就停，不响完也能收回去。
## 不捡的话响完自动变回普通掉落物。
##
## item_id 决定响完/捡起来时变回哪一件：发条闹钟还是电池闹钟。
## 声音借 impact/metal_1 拉高音调顶替铃铛：工程里没有钟声素材，
## 硬造一个 ogg 不如先把机制跑通。

const PickupsScript := preload("res://scripts/world/pickups.gd")

const RING_TIME := 16.0
const TICK := 0.85
const LURE_R := 22.0

## 响完变回哪件物品。发条闹钟和电池闹钟用的是同一套网格，只是配色和代价不同。
var item_id := "alarm_clock"

var _t := 0.0
var _next := 0.0
var _spin := 0.0
var _mesh: MeshInstance3D = null

func _ready() -> void:
	_build()
	_add_hitbox()
	# 进 pickups 组：右键的拾取分支和「键帽显示右键」都靠这个组认人
	add_to_group("pickups")
	# 放下就响，别让玩家怀疑自己没放成功
	_tick()

func _build() -> void:
	_mesh = MeshInstance3D.new()
	_mesh.mesh = ItemVisual.mesh_for("alarm_clock")
	_mesh.material_override = ItemVisual.mat_for(item_id)
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_mesh)

## 交互用的碰撞体。响着的闹钟也占一层拾取层，玩家的射线才打得到它。
func _add_hitbox() -> void:
	var a := Area3D.new()
	a.collision_layer = Geom.LAYER_PICKUP
	a.collision_mask = 0
	a.monitoring = false
	a.monitorable = true
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.22, 0.24, 0.16)
	cs.shape = b
	cs.position = Vector3(0, 0.11, 0)
	a.add_child(cs)
	add_child(a)

func ilabel(_p = null) -> String:
	return L.t("alarm_take")

## 拿起来就停。quiet 是横扫拾取用的：一次扫一堆只出一声。
func interact(p, quiet := false) -> void:
	if p == null or not p.has_method("give"):
		return
	var left: int = p.give(item_id, 1)
	if left > 0:
		Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))
		return
	if not quiet:
		Audio.play_at_player("world/pickup_" + str(randi_range(1, 2)))
	queue_free()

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
	var id := item_id
	queue_free()
	if parent == null:
		return
	PickupsScript.spawn(parent, id, 1, pos)
