extends Node3D
## Level 6「熄灯」的听觉导航。
##
## Wiki 原文：
##   "No light permeates the level, and light sources brought into the level
##    have no function."
##   "Navigation of Level 6 is carried out by feeling one's way through the
##    darkness."
##   "tight hallways made of a smooth, cold material (likely concrete.)"
##   "eerily silent, akin to a soundproof room."
##   "occasional auditory hallucinations, such as scuttling sounds, breathing,
##    or whispering."
##   "Exploring deep enough into Level 6 can lead to a stairwell down to Level 7.
##    Find it by listening for the faint sound of waves."
##
## 光源全部失效后，玩家能用的只有：
##   1. 脚步在窄混凝土走廊里的短混响（SFX 总线临时加 AudioEffectReverb）
##   2. 贴近墙面时的高频摩擦声，3D 定位在最近的那面墙上
##   3. 持续、极轻的海浪/气流声，固定在 +X 方向，指向出口
##   4. 不定期的抓挠、呼吸、低语幻觉
##
## 本节点只由 level.gd 在 L6 挂载；离开层级时自己撤掉混响。

const Geom := preload("res://scripts/world/geom.gd")

## 海浪声源与玩家的水平距离。固定在 +X，玩家转向时靠 3D 声像判断方向。
const GUIDE_AHEAD := 34.0

## 墙面射线在胸高附近打，最远 1.45m（L6 一格宽 2.6m，贴墙时约 0.4~1.3m）。
const WALL_RAY_Y := 1.15
const WALL_MAX_DIST := 1.45

## 幻觉间隔。Wiki 说 "occasional"，间隔要留出安静的空档。
const HALLUC_MIN := 38.0
const HALLUC_MAX := 82.0

## 朝 +X 移动后才算"跟着海浪声走"，理智流失降到 15%。
const ROUTE_HOLD := 1.5
const ROUTE_MIN_SPEED := 0.35

var level: Node3D
var guide: AudioStreamPlayer3D
var friction: AudioStreamPlayer3D

## level_runtime._tick_sanity 读取这个标记。
var on_route := false

var _player: Node3D = null
var _halluc_t := 22.0
var _halluc_interval := 48.0
var _route_hold := 0.0
var _last_pos := Vector3.INF
var _rng := RandomNumberGenerator.new()
var _active := false
var _warned_streams := {}

func setup(lv: Node3D) -> void:
	level = lv
	name = "L6Audio"
	_rng.seed = int(lv.rng.seed) ^ 0x4C364441
	_make_guide()
	_make_friction()
	Audio.set_l6_room(true)
	_active = true
	print("[L6] audio navigation: guide=+X friction=walls halluc=%.0f..%.0fs" % [HALLUC_MIN, HALLUC_MAX])

func _exit_tree() -> void:
	if _active:
		Audio.set_l6_room(false)
		_active = false

func _process(delta: float) -> void:
	if not _active:
		return
	var p := _find_player()
	if p == null:
		return
	_player = p
	_tick_guide(p)
	_tick_friction(p, delta)
	_tick_route(p, delta)
	_tick_halluc(p, delta)

func _find_player() -> Node3D:
	if _player != null and is_instance_valid(_player):
		return _player
	var arr := get_tree().get_nodes_in_group("player")
	if arr.is_empty():
		return null
	return arr[0] as Node3D

func _make_guide() -> void:
	var stream := Audio.get_loop_sample("l6/guide_waves")
	if stream == null:
		_warn_once("l6/guide_waves")
		return
	guide = AudioStreamPlayer3D.new()
	guide.name = "GuideWaves"
	guide.stream = stream
	guide.bus = &"Ambience"
	guide.volume_db = -16.0
	guide.unit_size = 14.0
	guide.max_distance = 120.0
	guide.max_db = 0.0
	guide.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	guide.panning_strength = 1.0
	add_child(guide)
	guide.play()

func _make_friction() -> void:
	var stream := Audio.get_loop_sample("l6/wall_friction")
	if stream == null:
		_warn_once("l6/wall_friction")
		return
	friction = AudioStreamPlayer3D.new()
	friction.name = "WallFriction"
	friction.stream = stream
	friction.bus = &"SFX"
	friction.volume_db = -60.0
	friction.unit_size = 4.0
	friction.max_distance = 8.0
	friction.max_db = 0.0
	friction.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	friction.panning_strength = 1.0
	add_child(friction)
	friction.play()

func _tick_guide(p: Node3D) -> void:
	if guide == null:
		return
	# 声源跟着玩家平移，只保留方向；不产生多普勒。
	guide.global_position = p.global_position + Vector3(GUIDE_AHEAD, 1.0, 0.0)
	# 离出口越近，海浪越清楚。到 220m 时比刚进层高约 10 dB，
	# 玩家不用看 HUD 也能听出自己在靠近。
	var need := 220.0
	var prog := 0.0
	if level != null:
		var tv = level.get("def")
		if tv is Dictionary and tv.has("travel"):
			need = maxf(float(tv["travel"].get("meters", 220.0)), 1.0)
		var tp = level.get("travel_progress")
		prog = clampf((float(tp) if tp != null else 0.0) / need, 0.0, 1.0)
	guide.volume_db = lerpf(-20.0, -10.0, prog)

func _tick_friction(p: Node3D, delta: float) -> void:
	if friction == null:
		return
	var nearest := WALL_MAX_DIST + 1.0
	var nearest_dir := Vector3.ZERO
	if p is CollisionObject3D:
		var space := get_world_3d().direct_space_state
		var exclude: Array[RID] = [(p as CollisionObject3D).get_rid()]
		var from := p.global_position + Vector3(0.0, WALL_RAY_Y, 0.0)
		for k in range(8):
			var ang := TAU * float(k) / 8.0
			var dir := Vector3(cos(ang), 0.0, sin(ang))
			var q := PhysicsRayQueryParameters3D.create(
				from, from + dir * WALL_MAX_DIST, Geom.LAYER_WORLD, exclude)
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				continue
			var d: float = from.distance_to(hit["position"])
			if d < nearest:
				nearest = d
				nearest_dir = dir
	var speed := 0.0
	var sp = p.get("speed2d")
	if sp != null:
		speed = clampf(float(sp) / 3.4, 0.0, 1.0)
	var target_db := -60.0
	if nearest <= WALL_MAX_DIST:
		var prox := clampf((WALL_MAX_DIST - nearest) / (WALL_MAX_DIST - 0.35), 0.0, 1.0)
		# 站着不动只留一点布料/装备的轻响；走起来才像肩膀擦过墙。
		target_db = lerpf(-50.0, -18.0, prox * (0.35 + 0.65 * speed))
		var at := p.global_position + nearest_dir * maxf(nearest - 0.15, 0.25)
		at.y = p.global_position.y + WALL_RAY_Y
		friction.global_position = at
		friction.pitch_scale = lerpf(0.92, 1.10, prox)
	var k := 1.0 - exp(-10.0 * delta)
	friction.volume_db = lerpf(friction.volume_db, target_db, k)

func _tick_route(p: Node3D, delta: float) -> void:
	if _last_pos == Vector3.INF:
		_last_pos = p.global_position
		return
	var vel := (p.global_position - _last_pos) / maxf(delta, 0.001)
	_last_pos = p.global_position
	# 只认朝 +X 的净位移。斜着走也算，但倒退或原地转圈不算。
	var east := vel.x
	var toward := east > ROUTE_MIN_SPEED and absf(vel.z) <= absf(east) + 0.6
	if toward:
		_route_hold = ROUTE_HOLD
	else:
		_route_hold = maxf(0.0, _route_hold - delta)
	on_route = _route_hold > 0.0

func _tick_halluc(p: Node3D, delta: float) -> void:
	_halluc_t += delta
	if _halluc_t < _halluc_interval:
		return
	_halluc_t = 0.0
	_halluc_interval = _rng.randf_range(HALLUC_MIN, HALLUC_MAX)
	var roll := _rng.randi() % 5
	match roll:
		0:
			_play_at("l6/scuttle_1", p, 4.0, 11.0, 0.15, 0.9, -11.0, 0.92, 1.12)
		1:
			_play_at("breath/out_1", p, 2.5, 6.0, 1.3, 1.7, -16.0, 0.78, 0.92)
		2:
			_play_at("l6/whisper_1", p, 4.0, 10.0, 1.3, 1.7, -15.0, 0.92, 1.02)
		3:
			_play_at("l6/scratch_1", p, 3.0, 7.0, 0.7, 1.3, -13.0, 0.88, 1.05)
		_:
			var step_key := "entity/step_%d" % (1 + _rng.randi() % 3)
			_play_at(step_key, p, 9.0, 16.0, 0.15, 0.5, -21.0, 0.78, 0.96)
	# 幻觉偶尔给一点理智压力，但不足以单独把玩家耗死。
	if _rng.randf() < 0.35:
		Game.add_stat("sanity", -0.5)
	if _rng.randf() < 0.28:
		var zh := [
			"……黑暗中有什么在爬。",
			"……有人在很近的地方呼吸。",
			"……走廊尽头传来低语。",
			"……指甲刮过混凝土。",
		]
		var en := [
			"...Something scuttles in the dark.",
			"...Someone is breathing very close.",
			"...Whispering at the end of the hall.",
			"...Nails drag across concrete.",
		]
		var i := roll % zh.size()
		Game.msg(zh[i] if Settings.language == "zh" else en[i], Color(0.62, 0.66, 0.76, 0.85))

func _play_at(key: String, p: Node3D, dmin: float, dmax: float,
		ymin: float, ymax: float, vol: float, pmin: float, pmax: float) -> void:
	var ang := _rng.randf() * TAU
	var dist := _rng.randf_range(dmin, dmax)
	var pos := p.global_position + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
	pos.y = p.global_position.y + _rng.randf_range(ymin, ymax)
	Audio.play_world(key, pos, vol, _rng.randf_range(pmin, pmax))

func _warn_once(key: String) -> void:
	if _warned_streams.has(key):
		return
	_warned_streams[key] = true
	push_warning("[L6] missing audio stream: " + key)
