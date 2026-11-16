extends SceneTree
## 音频系统探针：总线、混响档位、遮挡低通、实体发声、脚步地表。
##
##   godot --headless --path . --script res://tools/probe_audio.gd
##
## 退出码 0 = 全部通过。输出形如 checks: 18 / errors: 0 / PROBE OK。
## 注意：--script 模式下 autoload 名字不是编译期标识符，只能按节点取。

var frame := 0
var checks := 0
var errors := 0
var _stage := 0
var _audio: Node = null
var _wall: StaticBody3D
var _listener: Node3D

func _ok(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", label)
	else:
		errors += 1
		print("  FAIL ", label)

func _process(_delta: float) -> bool:
	frame += 1
	if frame == 1:
		_audio = root.get_node_or_null("Audio")
		if _audio == null:
			print("Audio autoload missing")
			quit(1)
			return true
	if frame < 3:
		return false
	if _stage == 0:
		_stage = 1
		_check_buses()
		_check_acoustics()
		_check_entity_voices()
		_check_footsteps()
		_build_occlusion_world()
		return false
	if _stage == 1:
		_stage = 2
		_check_occlusion()
		print("\nchecks: %d / errors: %d / %s" % [checks, errors, "PROBE OK" if errors == 0 else "PROBE FAILED"])
		quit(0 if errors == 0 else 1)
		return true
	return false

func _check_buses() -> void:
	print("-- buses")
	var want := ["Master", "Music", "SFX", "SFX_Muffled", "Ambience", "UI"]
	_ok(AudioServer.bus_count == want.size(), "bus count = %d" % AudioServer.bus_count)
	for n in want:
		_ok(AudioServer.get_bus_index(n) >= 0, "bus exists: " + n)
	_ok(_has_effect("SFX", "AudioEffectReverb"), "SFX has reverb")
	_ok(_has_effect("Ambience", "AudioEffectReverb"), "Ambience has reverb")
	_ok(_has_effect("SFX_Muffled", "AudioEffectLowPassFilter"), "SFX_Muffled has low-pass")
	var mi := AudioServer.get_bus_index("SFX_Muffled")
	_ok(AudioServer.get_bus_send(mi) == "SFX", "SFX_Muffled sends to SFX")

func _has_effect(bus: String, cls: String) -> bool:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return false
	for i in range(AudioServer.get_bus_effect_count(idx)):
		var e := AudioServer.get_bus_effect(idx, i)
		if e != null and e.get_class() == cls:
			return true
	return false

func _reverb(bus: String) -> AudioEffectReverb:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return null
	for i in range(AudioServer.get_bus_effect_count(idx)):
		var e := AudioServer.get_bus_effect(idx, i)
		if e is AudioEffectReverb:
			return e as AudioEffectReverb
	return null

func _check_acoustics() -> void:
	print("-- acoustics")
	var lv = root.get_node_or_null("Levels")
	if lv == null:
		_ok(false, "Levels autoload missing")
		return
	var rev := _reverb("SFX")
	_ok(rev != null, "SFX reverb bound")
	if rev == null:
		return
	_audio.call("ambience", lv.get_def("L0"))
	var room_wet := rev.wet
	_audio.call("ambience", lv.get_def("L8"))
	var cave_wet := rev.wet
	_ok(cave_wet > room_wet + 0.1, "L8 cave wet %.2f > L0 room wet %.2f" % [cave_wet, room_wet])
	_audio.call("ambience", lv.get_def("L6"))
	_ok(rev.wet < room_wet, "L6 dead wet %.2f < L0 room wet %.2f" % [rev.wet, room_wet])
	_audio.call("ambience", lv.get_def("L9"))
	_ok(rev.wet < room_wet, "outdoor wet %.2f < L0 room wet %.2f" % [rev.wet, room_wet])

func _check_entity_voices() -> void:
	print("-- entity voices")
	var E = load("res://scripts/entities/entity.gd")
	var cases := {"dog": "entity/hound_", "skinstealer": "entity/stealer_",
		"smiler": "entity/smiler_", "partygoer": "entity/party_",
		"faceling": "entity/growl_"}
	for k in cases:
		var e = E.new()
		e.kind = k
		var all_prefix := true
		var first := ""
		for i in range(6):
			var s := str(e.call("_voice_key"))
			if first == "":
				first = s
			if not s.begins_with(str(cases[k])):
				all_prefix = false
		_ok(all_prefix, "%s -> %s* (%s)" % [k, cases[k], first])
		e.free()
	for k in ["human", "jerry", "lightguide", "luckycrane", "squippy"]:
		var e = E.new()
		e.kind = k
		_ok(not bool(e.call("has_voice")), "%s stays silent" % k)
		e.free()

func _check_footsteps() -> void:
	print("-- footsteps")
	var paths: Dictionary = _audio.get("_footsteps_paths")
	for surf in ["carpet", "concrete", "metal", "water", "wood", "grass", "snow"]:
		var arr: Array = paths.get(surf, [])
		_ok(arr.size() >= 5, "footstep/%s variants = %d" % [surf, arr.size()])

func _build_occlusion_world() -> void:
	print("-- occlusion setup")
	_listener = Node3D.new()
	_listener.name = "ProbeListener"
	_listener.add_to_group("player")
	_listener.position = Vector3(0, 1.5, 0)
	root.add_child(_listener)
	_wall = StaticBody3D.new()
	_wall.name = "ProbeWall"
	_wall.position = Vector3(0, 1.5, -2.0)
	_wall.collision_layer = 1
	_wall.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 4, 0.3)
	cs.shape = box
	_wall.add_child(cs)
	root.add_child(_wall)

func _check_occlusion() -> void:
	print("-- occlusion")
	# 墙后 4m：应被挡
	var p_blocked = _audio.call("play_world", "world/pickup_1", Vector3(0, 1.5, -4.0), 0.0, 1.0)
	_ok(p_blocked != null and p_blocked.bus == &"SFX_Muffled", "blocked source -> SFX_Muffled")
	if p_blocked != null:
		_ok(absf(p_blocked.volume_db + 4.0) < 0.01, "blocked volume %.1f dB" % p_blocked.volume_db)
	# 同侧 2m：应直达
	var p_clear = _audio.call("play_world", "world/pickup_1", Vector3(0, 1.5, 2.0), 0.0, 1.0)
	_ok(p_clear != null and p_clear.bus == &"SFX", "clear source -> SFX")
	# 耳鸣接口不报错，目标值生效
	_audio.call("set_tinnitus", 1.0)
	_ok(float(_audio.get("_tinnitus_target")) == 1.0, "tinnitus target set")
	_audio.call("set_tinnitus", 0.0)
	# 身体声接口
	_audio.call("heartbeat", 12.0)
	_audio.call("breath", 6.0)
	_ok(true, "heartbeat/breath calls survive")
