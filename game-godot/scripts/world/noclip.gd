extends Node3D
## 随机切出点：在较暗处随机生成、随机消失的可切出墙。
## 穿过即黑屏一下切换到目标层级（一般无音效特效；入水切出除外）。
## 生成倾向暗处；生命周期随机；玩家移开视线后可能提前消失上限。

class Tear:
	var id: int
	var node: Node3D
	var mat: ShaderMaterial
	var mats: Array = []
	var target: String
	var surface: String
	var born: float
	var life: float
	var seed: float
	var next: Node3D = null

var _tears: Array[Tear] = []
var _uid := 1
var _rng := RandomNumberGenerator.new()
var _level: Node3D
var _def: Dictionary = {}
var _player: Node3D
var _shader: Shader = preload("res://assets/shaders/zfight.gdshader")

func setup(level: Node3D, def: Dictionary, rng: RandomNumberGenerator) -> void:
	_level = level
	_def = def
	_rng = rng

func _process(_delta: float) -> void:
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
		if _player == null:
			return
	var campos := _player.get_camera_pos()
	var camdir := _player.get_camera_forward()
	var speed := _player.get_speed2d()
	for t in _tears:
		for m in t.mats:
			(m as ShaderMaterial).set_shader_parameter("cam_pos", campos)
			(m as ShaderMaterial).set_shader_parameter("cam_dir", camdir)
			(m as ShaderMaterial).set_shader_parameter("cam_speed", speed)

func active_count() -> int:
	return _tears.size()

func max_tears() -> int:
	return int(_def.get("tear_max", 0))

func tear_disabled() -> bool:
	return _def.get("tear_disabled", false) or max_tears() <= 0

## 服务器周期性尝试生成
func tick_spawn() -> void:
	if tear_disabled():
		return
	if Net.connected and not Net.is_server:
		return
	if active_count() >= max_tears():
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var spot := _find_dark_spot(p.global_position)
	if spot["pos"] == Vector3.INF:
		return
	var target := _pick_target(spot["surface"])
	spawn_tear(spot["pos"], spot["normal"], target, spot["surface"])

func _pick_target(surface: String) -> String:
	var exits: Array = _def.get("exits", [])
	var pool := []
	for e in exits:
		if e.get("kind", "") != "noclip":
			continue
		var es := str(e.get("surface", "any"))
		if es == "any" or es == surface:
			pool.append(e)
	if pool.is_empty():
		# 兜底：用主群邻接图
		var fb := Levels.fallback_targets(str(_def.get("id", "")))
		if fb.is_empty():
			return ""
		return fb[_rng.randi() % fb.size()]
	var pick := Game.pick_weighted(pool)
	return Game.resolve_exit_target(str(_def.get("id", "")), pick)

## 暗处采样：离所有灯至少一定距离、离玩家 8~38m
func _find_dark_spot(around: Vector3) -> Dictionary:
	var light_pts: Array = _level.get_meta("light_points", []) if _level.has_meta("light_points") else []
	var walkable: Array = _level.get_meta("walk_points", []) if _level.has_meta("walk_points") else []
	if walkable.is_empty():
		return {"pos": Vector3.INF}
	var bias_dark: bool = _def.get("tear_dark_bias", true)
	for i in range(24):
		var cell = walkable[_rng.randi() % walkable.size()]
		var pos: Vector3 = cell
		pos.y = 1.15
		var dp := pos.distance_to(around)
		if dp < 7.0 or dp > 40.0:
			continue
		if bias_dark:
			var mind := 999.0
			for lp in light_pts:
				mind = minf(mind, pos.distance_to(lp))
			if mind < 5.0 and _rng.randf() < 0.8:
				continue  # 亮处大概率不生成
		# 表面：墙面为主；Can 也生成在地板/天花板/空中
		var surface := _pick_surface()
		var normal := Vector3.UP
		var p2 := pos
		match surface:
			"wall":
				var dirs := [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]
				normal = dirs[_rng.randi() % 4]
				p2 = pos + normal * -0.02 + Vector3(0, 0.35, 0)
			"floor":
				normal = Vector3.UP
				p2 = Vector3(pos.x, 0.03, pos.z)
			"ceiling":
				normal = Vector3.DOWN
				p2 = Vector3(pos.x, float(_def.get("wall_h", 2.8)) - 0.03, pos.z)
			"air":
				normal = Vector3.FORWARD
				p2 = pos
		return {"pos": p2, "normal": normal, "surface": surface}
	return {"pos": Vector3.INF}

func _pick_surface() -> String:
	if _def.get("tear_wall_only", false):
		return "wall"
	if _def.get("tear_floor_bias", false):
		return "floor" if _rng.randf() < 0.7 else "wall"
	var r := _rng.randf()
	if _def.get("tear_anywhere", false):
		# Level 11：任何位置都可能有
		if r < 0.5: return "wall"
		if r < 0.72: return "floor"
		if r < 0.9: return "air"
		return "ceiling"
	if r < 0.8: return "wall"
	if r < 0.95: return "floor"
	return "ceiling"

func spawn_tear(pos: Vector3, normal: Vector3, target: String, surface: String) -> void:
	if target == "":
		return
	var t := Tear.new()
	t.id = _uid
	_uid += 1
	t.target = target
	t.surface = surface
	t.born = Time.get_ticks_msec() / 1000.0
	# 寿命：Level 4 的出口在移开视线时消失 → 更短命
	t.life = _rng.randf_range(7.0, 22.0) if _def.get("tear_ephemeral", false) else _rng.randf_range(14.0, 45.0)
	t.seed = _rng.randf() * 100.0

	var root := Node3D.new()
	root.position = pos
	# 朝向：墙面让贴片与法线正交
	if surface == "wall" or surface == "air":
		var yaw := -atan2(normal.x, normal.z)
		root.rotation.y = yaw
	else:
		root.rotation.x = -PI / 2.0 if surface == "floor" else PI / 2.0
		root.rotation.z = _rng.randf() * PI * 2.0

	# 两张错位贴片 -> 视觉上的"贴图重合"冲突
	for i in range(2):
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.5, 2.0) if (surface == "wall" or surface == "air") else Vector2(1.7, 1.7)
		mi.mesh = q
		mi.position = Vector3(0, 0, 0.0016 * float(i))
		var sm := ShaderMaterial.new()
		sm.shader = _shader
		sm.set_shader_parameter("seed", t.seed + float(i) * 0.618)
		# 让切出点继承当前层墙面的色调
		var wc: Color = _def.get("col_wall", Color(0.8, 0.75, 0.55))
		sm.set_shader_parameter("tint", wc.lightened(0.15))
		mi.material_override = sm
		root.add_child(mi)
		t.mats.append(sm)

	# 稍微扩出的触发区
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = Geom.LAYER_PLAYER
	area.monitoring = true
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(1.6, 2.0, 0.8) if (surface == "wall" or surface == "air") else Vector3(1.8, 1.2, 1.8)
	cs.shape = b
	area.add_child(cs)
	root.add_child(area)
	t.node = root
	root.set_meta("tear_id", t.id)
	root.set_meta("tear_target", target)
	area.body_entered.connect(func(body):
		if body.is_in_group("player"):
			_on_player_enter(t))
	add_child(root)
	_tears.append(t)
	_appear_anim(t)
	if Net.connected and Net.is_server and _level and _level.has_signal("tear_spawned"):
		_level.tear_spawned.emit(pos, normal, target, t.life, surface)

func _appear_anim(t: Tear) -> void:
	var tw := create_tween()
	tw.tween_method(func(v):
		for m in t.mats:
			(m as ShaderMaterial).set_shader_parameter("strength", v),
		0.0, 1.0, 0.28)

func _vanish_anim(t: Tear) -> void:
	var tw := create_tween()
	tw.tween_method(func(v):
		for m in t.mats:
			(m as ShaderMaterial).set_shader_parameter("strength", v),
		1.0, 0.0, 0.22)
	tw.tween_callback(func(): _free_tear(t))

func _free_tear(t: Tear) -> void:
	if t.node and is_instance_valid(t.node):
		t.node.queue_free()
		t.node = null
	_tears.erase(t)

func _on_player_enter(t: Tear) -> void:
	# 概率检定：门会"可能"通往别处（wiki: 有概率）
	var exits: Array = _def.get("exits", [])
	var target := t.target
	for e in exits:
		if e.get("kind", "") == "noclip" and e.has("chance"):
			if _rng.randf() > float(e.get("chance", 1.0)):
				var fb := Levels.fallback_targets(str(_def.get("id", "")))
				if not fb.is_empty():
					target = fb[_rng.randi() % fb.size()]
			break
	get_tree().call_group("game", "request_travel", target, "noclip")
	_vanish_anim(t)

func _physics_process(_delta: float) -> void:
	if _tears.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var p = get_tree().get_first_node_in_group("player")
	var camf := Vector3.FORWARD
	if p:
		camf = p.get_camera_forward()
	var dead: Array[Tear] = []
	for t in _tears:
		var age := now - t.born
		if age > t.life:
			dead.append(t)
			continue
		# 玩家背对它时加速老化（移开视线时消失——wiki 的"出口易逝"）
		if p:
			var to := (t.node.global_position - p.global_position)
			if to.length() > 6.0 and camf.dot(to.normalized()) < -0.2:
				t.life -= 0.35
	for t in dead:
		_vanish_anim(t)

func clear_all() -> void:
	for t in _tears:
		_free_tear(t)
	_tears.clear()
