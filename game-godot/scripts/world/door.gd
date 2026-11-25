extends Node3D
## 迷宫墙上的一扇门。
##
## 为什么单独一个脚本：门板要能绕合页转，不能烘进墙的合批网格里。
## 墙本身由 level_indoor._gen_maze 的循环负责切成「左垛 + 右垛 + 门楣」
## （见 level.gd 的 _wall_with_door），这里只负责门框、门板、开关和碰撞。
##
## 本地坐标约定：**门洞沿 X 展开**（-w/2 .. +w/2），门朝 ±Z。
## 墙若沿 Z 走，setup() 里把整扇门绕 Y 转 90 度即可。

const DOOR_W := 0.95
const DOOR_H := 2.02
const PANEL_T := 0.05
const SWING := 1.62        # 开启角度（弧度，约 93 度）

var opened := false

var _hinge: Node3D
var _tween: Tween
var _busy := false

static var _mat_panel: StandardMaterial3D
static var _mat_frame: StandardMaterial3D
static var _mat_metal: StandardMaterial3D

static func _panel_mat() -> StandardMaterial3D:
	if _mat_panel == null:
		_mat_panel = StandardMaterial3D.new()
		_mat_panel.albedo_color = Color(0.52, 0.42, 0.28)
		_mat_panel.roughness = 0.78
	return _mat_panel

static func _frame_mat() -> StandardMaterial3D:
	if _mat_frame == null:
		_mat_frame = StandardMaterial3D.new()
		_mat_frame.albedo_color = Color(0.66, 0.62, 0.52)
		_mat_frame.roughness = 0.7
	return _mat_frame

static func _metal_mat() -> StandardMaterial3D:
	if _mat_metal == null:
		_mat_metal = StandardMaterial3D.new()
		_mat_metal.albedo_color = Color(0.62, 0.6, 0.55)
		_mat_metal.metallic = 0.85
		_mat_metal.roughness = 0.3
	return _mat_metal

## center：门洞中心（地面高度）；along_z：墙是否沿 Z 走向；start_open：初始是否开着
func setup(center: Vector3, along_z: bool, start_open := false) -> void:
	position = center
	if along_z:
		rotation.y = PI * 0.5
	_build_frame()
	_build_panel()
	_build_use_area()
	if start_open:
		opened = true
		_hinge.rotation.y = -SWING

func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _build_frame() -> void:
	var fm := _frame_mat()
	var jw := 0.055
	_box(Vector3(jw, DOOR_H + 0.06, 0.34), Vector3(-DOOR_W * 0.5 - jw * 0.5, (DOOR_H + 0.06) * 0.5, 0), fm, self)
	_box(Vector3(jw, DOOR_H + 0.06, 0.34), Vector3(DOOR_W * 0.5 + jw * 0.5, (DOOR_H + 0.06) * 0.5, 0), fm, self)
	_box(Vector3(DOOR_W + jw * 2.0, 0.06, 0.34), Vector3(0, DOOR_H + 0.03, 0), fm, self)

func _build_panel() -> void:
	_hinge = Node3D.new()
	_hinge.name = "Hinge"
	_hinge.position = Vector3(-DOOR_W * 0.5, 0, 0)
	add_child(_hinge)
	# 门板本体（挂在合页上，向 +X 展开）
	var pm := _panel_mat()
	_box(Vector3(DOOR_W - 0.02, DOOR_H - 0.02, PANEL_T), Vector3(DOOR_W * 0.5, (DOOR_H - 0.02) * 0.5, 0), pm, _hinge)
	# 门把手两侧各一个
	var mm := _metal_mat()
	_box(Vector3(0.1, 0.028, 0.028), Vector3(DOOR_W - 0.14, 1.02, 0.05), mm, _hinge)
	_box(Vector3(0.1, 0.028, 0.028), Vector3(DOOR_W - 0.14, 1.02, -0.05), mm, _hinge)
	# 门板碰撞：跟着合页一起转
	var body := StaticBody3D.new()
	body.name = "PanelBody"
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(DOOR_W, DOOR_H, PANEL_T)
	cs.shape = shape
	cs.position = Vector3(DOOR_W * 0.5, DOOR_H * 0.5, 0)
	body.add_child(cs)
	_hinge.add_child(body)

## 交互射线用的触发区：门开着也能瞄到门框里的位置。
func _build_use_area() -> void:
	var area := Area3D.new()
	area.name = "UseArea"
	area.collision_layer = Geom.LAYER_INTERACT
	area.collision_mask = 0
	area.monitoring = false
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(DOOR_W + 0.1, DOOR_H, 0.6)
	cs.shape = shape
	cs.position = Vector3(0, DOOR_H * 0.5, 0)
	area.add_child(cs)
	add_child(area)

func ilabel(_p = null) -> String:
	return L.t("door_close") if opened else L.t("door_open")

func interact(_p = null) -> void:
	toggle()

func toggle() -> void:
	if _busy or _hinge == null:
		return
	_busy = true
	opened = not opened
	var target := -SWING if opened else 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_hinge, "rotation:y", target, 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.finished.connect(func(): _busy = false)
	var snd := ""
	if opened:
		snd = "door/open_" + str(randi_range(1, 4))
	else:
		snd = "door/close_" + str(randi_range(1, 4))
	# 同一扇门每次开合的音高略有差别，避免连续开关像按了复读
	Audio.play_world(snd, global_position, -9.0, randf_range(0.94, 1.06))
