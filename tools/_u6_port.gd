extends Node
## 临时探针：移植后在真工程里验柜子、质量、两个设置项。跑完即删。

const OUT := "F:/__AI__/tmp/l0shot/"

var t := 0.0
var stage := 0
var _main: Node
var _fix: Node3D
var _pl: Node3D
var _cam: Camera3D
var _seed := 0

func _ready() -> void:
	_main = get_node_or_null("Main")
	_seed = int(Time.get_unix_time_from_system()) % 100000

func _process(delta: float) -> void:
	t += delta
	match stage:
		0:
			if t > 1.0:
				print("PORT 种子=", _seed)
				_main.start_singleplayer("normal", "creative", _seed, "probe")
				stage = 1
		1:
			if t > 6.0:
				_find()
				stage = 2
		2:
			if t > 0.5:
				_store()
				stage = 8
				_aim_async()
		3:
			pass
		4:
			pass
		5:
			if t > 0.8:
				stage = 9
				_shots()
		9:
			if t > 0.5:
				get_tree().quit()

func _find() -> void:
	var found: Array = []
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Node3D and n.get("can_hide") == true:
			found.append(n)
	print("PORT 柜子=", found.size())
	if found.is_empty():
		return
	found.sort_custom(func(a, b): return (a as Node3D).global_position.length() < (b as Node3D).global_position.length())
	_fix = found[0]
	print("PORT 目标 pos=", _fix.global_position, " shelves=", _fix.get("shelves"),
		" cap=", _fix.call("shelf_cap"))
	_pl = get_tree().get_first_node_in_group("player")

func _store() -> void:
	if _fix == null or _pl == null:
		print("PORT 缺对象")
		return
	var puts := [["almond", 2], ["can_empty", 1], ["paper_ball", 4], ["bandage", 2], ["battery_aa", 2]]
	for p in puts:
		_pl.set_flat_item(int(_pl.hot), {"id": p[0], "n": p[1], "meta": {}})
		var ok = _fix.call("store_one", _pl)
		print("PORT 放入 ", p[0], " -> ", ok, " 柜内=", _fix.call("shelf_count"))
	# 柜体是否被藏掉、开口盒子是否补上
	var hidden := 0
	var open := 0
	var st: Array = [_fix]
	while not st.is_empty():
		var n = st.pop_back()
		for c in n.get_children():
			st.append(c)
			if c is MeshInstance3D and str(c.name).begins_with("LockerMain"):
				hidden += 0 if (c as MeshInstance3D).visible else 1
			if c.has_meta("open_body"):
				open += 1
	print("PORT 隐藏柜体=", hidden, " 开口板=", open, "（应为 1 / 5）")

## 逐件瞄准必须跨帧：直接改 yaw/pitch 之后同一帧里相机的全局变换还没刷新，
## 射线会用上一件的朝向，头尾两件经常打空。
func _aim_async() -> void:
	await _aim()
	_take_mid()
	_mass()
	_settings()
	await get_tree().process_frame
	stage = 5

func _aim() -> void:
	if _fix == null or _pl == null:
		return
	var yaw: float = _fix.rotation.y
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var p2: Vector3 = _fix.global_position + fwd * 1.3
	p2.y = 0.2
	_pl.global_position = p2
	_pl.rotation.y = _pl.yaw
	if _pl.flash != null:
		_pl.flash.visible = true
	for k in range(_fix.get("shelf_items").size()):
		var it = _fix.get("shelf_items")[k]
		if not (it is Dictionary):
			continue
		var lp: Vector3 = _fix.call("shelf_pos", k)
		var tgt: Vector3 = _fix.to_global(lp) + Vector3(0, 0.06, 0)
		var d: Vector3 = (tgt - _pl.cam.global_position).normalized()
		_pl.yaw = atan2(-d.x, -d.z)
		_pl.pitch = asin(clampf(d.y, -1.0, 1.0))
		_pl.rotation.y = _pl.yaw
		if _pl.head != null:
			_pl.head.rotation.x = _pl.pitch
		_pl.force_update_transform()
		# 等一帧，让玩家的 _process 把 head/camera 的变换真正刷出来
		await get_tree().process_frame
		var tt = _pl.interact_target(true)
		print("PORT 瞄 #", k, " ", it.get("id"), " -> ",
			str(tt.get("item_id")) if tt != null and tt.get("item_id") != null else "<null>",
			" 命中=", tt != null and tt.get_meta("in_fixture", null) == _fix)
	_pl.global_position = _fix.global_position + fwd * 1.6 + Vector3(0, 0.2, 0)
	_pl.yaw = yaw + PI
	_pl.pitch = -0.30
	_pl.rotation.y = _pl.yaw
	if _pl.head != null:
		_pl.head.rotation.x = _pl.pitch
	_pl.force_update_transform()

func _take_mid() -> void:
	if _fix == null:
		return
	var mid = null
	for c in _fix.get_children():
		if c.has_meta("in_fixture") and int(c.get_meta("shelf_idx")) == 1:
			mid = c
	if mid == null:
		return
	mid.call("_collect", _pl, true)
	print("PORT 拿走 idx=1 后 count=", _fix.call("shelf_count"),
		" 槽位=", _fix.get("shelf_items").size())
	for i in range(_fix.get("shelf_items").size()):
		var it = _fix.get("shelf_items")[i]
		print("PORT   槽 ", i, " ", (it.get("id") if it is Dictionary else "<空>"))

func _mass() -> void:
	print("PORT ---- 质量 ----")
	for id in ["paper_ball", "almond", "fire_ext", "gasoline"]:
		print("PORT   ", id, " = ", Items.mass_of(id), " kg")
	_pl.set_flat_item(0, {"id": "fire_ext", "n": 1, "meta": {}})
	_pl.set_flat_item(1, {"id": "gasoline", "n": 1, "meta": {}})
	print("PORT 负重=", _pl.carry_mass(), "kg 速度倍率=", _pl.carry_speed_mult())

func _settings() -> void:
	print("PORT 设置默认 names=", Settings.item_names, " hl=", Settings.item_highlight)
	Settings.set_val("item_names", true)
	Settings.set_val("item_highlight", false)
	print("PORT 设置改后 names=", Settings.item_names, " hl=", Settings.item_highlight)
	# 复原，别把用户的存档改了
	Settings.set_val("item_names", false)
	Settings.set_val("item_highlight", true)

func _shots() -> void:
	await _shot("port_locker_a")
	var yaw: float = _fix.rotation.y
	var f0 := Vector3(-sin(yaw), 0, -cos(yaw))
	var r0 := Vector3(cos(yaw), 0, -sin(yaw))
	await _shot_cam("port_locker_b",
		_fix.global_position + f0 * 2.4 + r0 * 1.6 + Vector3(0, 1.5, 0),
		_fix.global_position + Vector3(0, 0.95, 0), 45.0)
	_open_settings()
	await _shot("port_settings")

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + name + ".png")
	print("PORT 保存 ", name)

func _shot_cam(name: String, pos: Vector3, look: Vector3, fov := 55.0) -> void:
	if _cam == null:
		_cam = Camera3D.new()
		get_tree().root.add_child(_cam)
		var li := OmniLight3D.new()
		li.light_energy = 0.55
		li.omni_range = 4.0
		li.shadow_enabled = false
		li.position = Vector3(0, 0, -0.6)
		_cam.add_child(li)
	_cam.fov = fov
	_cam.global_position = pos
	_cam.look_at(look, Vector3.UP)
	_cam.current = true
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + name + ".png")
	print("PORT 保存 ", name)

func _open_settings() -> void:
	for c in get_tree().get_nodes_in_group("ui_settings"):
		if c.has_method("open_settings"):
			c.call("open_settings", "menu")
			return
	print("PORT 没找到设置界面")
