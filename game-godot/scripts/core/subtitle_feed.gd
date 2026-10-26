extends CanvasLayer
## 可选音频字幕（无障碍）。Minecraft 式：默认关，开启后右下角显示方向 + 事件名。
##
## 关闭时 say() 直接返回，不创建任何字幕节点。渲染在 subtitle_hud.gd，
## 这里只做开关、文案与八方向计算。

const HudScript := preload("res://scripts/ui/subtitle_hud.gd")
## 相对玩家朝向：0=正前，顺时针每 45° 一档。
const ARROWS := ["▲", "↗", "▶", "↘", "▼", "↙", "◀", "↖"]

var hud: Control = null

func _ready() -> void:
	layer = 13
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.changed.connect(_on_setting_changed)
	L.language_changed.connect(_on_language_changed)
	_sync_hud()

func _on_setting_changed(key) -> void:
	if str(key) == "subtitles":
		_sync_hud()

func _on_language_changed() -> void:
	if hud != null:
		hud.refresh_language()

func _sync_hud() -> void:
	if Settings.subtitles:
		if hud == null:
			hud = HudScript.new()
			add_child(hud)
	else:
		if hud != null:
			remove_child(hud)
			hud.queue_free()
			hud = null

## 对外唯一入口：事件键 + 声源世界坐标。world_pos 只用来算方向。
func say(key: String, world_pos: Vector3) -> void:
	if not Settings.subtitles:
		return
	if hud == null:
		_sync_hud()
	if hud == null:
		return
	var text := L.t(key)
	if text == "":
		return
	hud.push(key, text, arrow_to(world_pos))

## 当前玩家为准的八方向。没有玩家（菜单 / 探针）时按正前处理。
func arrow_to(world_pos: Vector3) -> String:
	var p = get_tree().get_first_node_in_group("player")
	if p == null or not (p is Node3D):
		return ARROWS[0]
	var origin: Vector3 = (p as Node3D).global_position
	var fwd: Vector3
	if p.has_method("get_camera_forward"):
		fwd = p.get_camera_forward()
	else:
		fwd = -(p as Node3D).global_transform.basis.z
	return arrow_for(origin, fwd, world_pos)

## 纯函数，探针可直接用固定朝向与声源坐标验证。
static func arrow_for(origin: Vector3, forward: Vector3, source: Vector3) -> String:
	var d := Vector3(source.x - origin.x, 0.0, source.z - origin.z)
	if d.length_squared() < 0.0001:
		return ARROWS[0]
	var f := Vector3(forward.x, 0.0, forward.z)
	if f.length_squared() < 0.0001:
		f = Vector3(0.0, 0.0, -1.0)
	f = f.normalized()
	var right := f.cross(Vector3.UP).normalized()
	var ang := atan2(d.dot(right), d.dot(f))
	var idx := int(round(ang / (PI / 4.0)))
	if idx < 0:
		idx += 8
	return ARROWS[idx % 8]
