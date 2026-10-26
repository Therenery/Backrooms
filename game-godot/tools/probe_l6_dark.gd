extends SceneTree
## Level 6 光源与听觉导航验收探针。
##
## 覆盖：
##   1. L6 环境光 / 曝光 / 雾 / 辉光 / SSAO 全部为 0，背景纯黑
##   2. L6 分块生成器不产生任何 Light3D
##   3. 手电、手持光源、手机灯在 L6 全部失效，且不扣电量/时长
##   4. 同一套玩家逻辑在 L0 仍然正常（手电可见、手持光源计时、手机耗电）
##   5. L6 听觉导航节点、海浪导路流、贴墙摩擦流都存在
##   6. 跟着风声走时理智流失显著低于背对声源
##
## 用法：
##   godot --headless --path . --script res://tools/probe_l6_dark.gd

var _stage := 0
var _frames := 0
var _fails := 0
var _l6: Node3D = null
var _l0: Node3D = null
var _player: Node3D = null
var _game = null
var _audio = null

func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		_fails += 1

func _process(_delta: float) -> bool:
	if _stage == 0:
		_stage = 1
		var lv_db = root.get_node_or_null("Levels")
		_game = root.get_node("Game")
		_audio = root.get_node("Audio")
		_game.game_mode = "survival"
		_game.difficulty = "normal"
		_game.level_id = "L6"
		_game.spawn_point = Vector3.INF
		_game.sanity = 100.0
		var def: Dictionary = lv_db.get_def("L6")
		print("---- L6 dark probe ----")
		_ok(bool(def.get("no_flash", false)), "L6 def.no_flash = true")
		_ok(float(def.get("ambient", 1.0)) == 0.0, "L6 def.ambient = 0")
		_ok(float(def.get("ambient_floor", 1.0)) == 0.0, "L6 def.ambient_floor = 0")
		_ok(float(def.get("light_chance", 1.0)) == 0.0, "L6 def.light_chance = 0")
		_l6 = Node3D.new()
		_l6.set_script(load("res://scripts/world/level.gd"))
		_l6.setup(def, 20261026)
		root.add_child(_l6)
		_player = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(_player)
		_player.global_position = _l6.get_spawn()
		_player.set_process(false)
		_player.set_physics_process(false)
		_l6.chunk_mgr.prewarm(Vector2i.ZERO, 3)
		return false

	if _stage == 1:
		_frames += 1
		if _frames < 4:
			return false
		_stage = 2
		_check_l6()
		_check_flash_l6()
		_check_sanity()
		_check_audio()
		_check_travel()
		# 清理 L6，换成 L0
		_player.set_process(false)
		_l6.queue_free()
		_player.queue_free()
		_frames = 0
		var def0: Dictionary = root.get_node("Levels").get_def("L0")
		_game.level_id = "L0"
		_game.spawn_point = Vector3.INF
		_l0 = Node3D.new()
		_l0.set_script(load("res://scripts/world/level.gd"))
		_l0.setup(def0, 20261026)
		root.add_child(_l0)
		_player = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(_player)
		_player.global_position = _l0.get_spawn()
		_player.set_process(false)
		_player.set_physics_process(false)
		return false

	if _stage == 2:
		_frames += 1
		if _frames < 4:
			return false
		_stage = 3
		_check_l0()
		_check_flash_l0()
		print("PROBE l6_dark %s" % ("PASS" if _fails == 0 else "FAIL"))
		_l0.queue_free()
		_player.queue_free()
		quit(0 if _fails == 0 else 1)
		return true
	return true

func _check_l6() -> void:
	print("[L6 environment]")
	var env: Environment = _l6.env
	_ok(env != null, "WorldEnvironment exists")
	_ok(env.ambient_light_energy == 0.0, "ambient_light_energy = %.4f" % env.ambient_light_energy)
	_ok(env.tonemap_exposure == 0.0, "tonemap_exposure = %.2f" % env.tonemap_exposure)
	_ok(env.background_mode == Environment.BG_COLOR, "background mode = COLOR")
	_ok(env.background_color.r == 0.0 and env.background_color.g == 0.0 and env.background_color.b == 0.0,
		"background color = black")
	_ok(not env.glow_enabled, "glow disabled")
	_ok(not env.fog_enabled, "fog disabled")
	_ok(not env.volumetric_fog_enabled, "volumetric fog disabled")
	_ok(not env.ssao_enabled, "SSAO disabled")
	_ok(not env.ssil_enabled, "SSIL disabled")
	_ok(not env.adjustment_enabled, "adjustment disabled")
	_ok(_l6.lights_all.is_empty(), "chunk lights = %d (expect 0)" % _l6.lights_all.size())
	var node_lights := _l6.find_children("*", "OmniLight3D", true, false)
	_ok(node_lights.is_empty(), "OmniLight3D nodes = %d (expect 0)" % node_lights.size())
	print("  chunks = %d nodes = %d" % [_l6.chunk_mgr.active_count(), _l6.chunk_mgr.node_count()])

func _check_flash_l6() -> void:
	print("[L6 flashlight / carried light]")
	var p = _player
	_ok(p._no_flash_here(), "_no_flash_here() = true")
	p.flash.visible = true
	p.light_charge = 5.0
	p.hand_light_node.light_energy = 1.0
	p.phone_light = true
	var battery: float = p.battery
	p._process(0.016)
	_ok(not p.flash.visible, "flashlight hidden after one frame")
	_ok(p.light_charge == 0.0, "light_charge cleared without draining")
	_ok(p.hand_light_node.light_energy == 0.0, "HandLight energy = 0")
	_ok(not p.phone_light, "phone_light forced off")
	_ok(absf(p.battery - battery) < 0.0001, "battery unchanged (%.2f)" % p.battery)
	p._use_tool({"id": "glowstick"})
	_ok(p.light_charge == 0.0, "glowstick produces no light_charge in L6")

func _check_sanity() -> void:
	print("[L6 sanity / wind route]")
	var l6 = _l6.l6_audio
	_ok(l6 != null, "L6Audio node attached")
	if l6 == null:
		return
	_game.sanity = 100.0
	_l6._sanity_cd = 0.0
	l6.on_route = false
	_l6._tick_sanity(0.5)
	var off: float = 100.0 - _game.sanity
	_game.sanity = 100.0
	_l6._sanity_cd = 0.0
	l6.on_route = true
	_l6._tick_sanity(0.5)
	var on: float = 100.0 - _game.sanity
	_ok(off > 0.0, "off-route sanity loss = %.3f / s" % (off * 2.0))
	_ok(on > 0.0, "on-route sanity loss = %.3f / s" % (on * 2.0))
	_ok(on < off * 0.30, "on-route loss is < 30%% of off-route (%.3f vs %.3f)" % [on * 2.0, off * 2.0])

func _check_audio() -> void:
	print("[L6 audio navigation]")
	var l6 = _l6.l6_audio
	if l6 == null:
		return
	_ok(l6.guide != null, "guide_waves player exists")
	_ok(l6.friction != null, "wall_friction player exists")
	if l6.guide != null:
		_ok(l6.guide.stream != null, "guide stream loaded")
		_ok(l6.guide.stream is AudioStreamOggVorbis and (l6.guide.stream as AudioStreamOggVorbis).loop,
			"guide stream loop = true")
	if l6.friction != null:
		_ok(l6.friction.stream != null, "friction stream loaded")
	_ok(_audio._l6_reverb != null, "SFX bus has L6 reverb")
	l6._last_pos = _player.global_position
	_player.global_position += Vector3(1.0, 0.0, 0.0)
	l6._tick_route(_player, 0.25)
	_ok(bool(l6.on_route), "route detector marks +X movement")
	l6.on_route = false

func _check_travel() -> void:
	print("[L6 travel direction]")
	_l6.travel_progress = 0.0
	_l6.travel_last_pos = _player.global_position
	_player.global_position += Vector3(-10.0, 0.0, 0.0)
	_l6._tick_travel(0.1)
	_ok(absf(_l6.travel_progress) < 0.001, "walking -X adds no travel progress")
	_l6.travel_last_pos = _player.global_position
	_player.global_position += Vector3(10.0, 0.0, 0.0)
	_l6._tick_travel(0.1)
	_ok(absf(_l6.travel_progress - 10.0) < 0.01,
		"walking +X adds progress (%.2f m)" % _l6.travel_progress)

func _check_l0() -> void:
	print("[L0 control environment]")
	var def: Dictionary = root.get_node("Levels").get_def("L0")
	_ok(not bool(def.get("no_flash", false)), "L0 def.no_flash = false")
	var env: Environment = _l0.env
	_ok(env != null and env.tonemap_exposure > 0.0, "L0 exposure = %.2f" % env.tonemap_exposure)
	_ok(env != null and env.glow_enabled, "L0 glow enabled")
	_ok(_l0.l6_audio == null, "L0 has no L6Audio node")
	_ok(_audio._l6_reverb == null, "L6 reverb removed after leaving the level")

func _check_flash_l0() -> void:
	print("[L0 flashlight / carried light]")
	var p = _player
	_ok(not p._no_flash_here(), "_no_flash_here() = false")
	p.flash.visible = true
	p.light_charge = 1.0
	p.hand_light_node.light_energy = 0.0
	p.phone_light = false
	var battery: float = p.battery
	p._process(0.016)
	_ok(p.flash.visible, "flashlight stays visible in L0")
	_ok(p.light_charge < 1.0, "light_charge drains in L0 (%.3f)" % p.light_charge)
	_ok(p.hand_light_node.light_energy > 0.0, "HandLight energy = %.2f" % p.hand_light_node.light_energy)
	p.phone_light = true
	p.battery = battery
	p._process(0.016)
	_ok(p.phone_light, "phone_light stays on in L0")
	_ok(p.battery < battery, "battery drains in L0 (%.3f)" % p.battery)
