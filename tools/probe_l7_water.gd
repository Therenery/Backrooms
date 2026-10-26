extends SceneTree
## L7 运行时水感探针：真建一层 L7、真放一个玩家，检查
##   1) 海平面 meta 存在且为全局常数
##   2) 入水后进入游泳，浮力把人抬向水面
##   3) 水下相机环境覆盖生效，相机离开水面后恢复
##   4) 屏息随水下时间下降，出水面后恢复
##   5) SFX/Ambience 总线在入水时挂低通，出水时摘除
##
## 用法：
##   godot --headless --path . --script res://tools/probe_l7_water.gd

var _stage := 0
var _f0 := 0
var _fails := 0
var _lv: Node3D = null
var _pl: Node3D = null
var _wy := 0.0
var _breath_underwater := 0.0
var _lp_before := 0

func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		_fails += 1

func _lp_count() -> int:
	var n := 0
	for bus in ["SFX", "Ambience"]:
		var idx := AudioServer.get_bus_index(bus)
		if idx < 0:
			continue
		for i in range(AudioServer.get_bus_effect_count(idx)):
			if AudioServer.get_bus_effect(idx, i) is AudioEffectLowPassFilter:
				n += 1
	return n

func _process(_delta: float) -> bool:
	var pf := Engine.get_physics_frames()
	if _stage == 0:
		_stage = 1
		_f0 = pf
		var lv_db = root.get_node_or_null("Levels")
		var def: Dictionary = lv_db.get_def("L7")
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(def, 20261026)
		root.add_child(_lv)
		_pl = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(_pl)
		_pl.global_position = _lv.get_spawn()
		var game = root.get_node_or_null("Game")
		if game != null:
			game.in_game = true
		_lp_before = _lp_count()
		return false

	if _stage == 1 and pf >= _f0 + 12:
		_stage = 2
		_ok(_lv.has_meta("water_y"), "water_y meta present")
		_wy = float(_lv.get_meta("water_y")) if _lv.has_meta("water_y") else 0.0
		_ok(is_equal_approx(_wy, 0.0), "sea level is global constant 0.0")
		_ok(_lv.chunk_mgr != null and _lv.chunk_mgr.active_count() >= 9, "chunk window built")
		# 平台外 40 m、海面下 6 m：远离入口平台，脚下没有地面。
		_pl.global_position = Vector3(61.6, _wy - 6.0, 21.6)
		_pl.velocity = Vector3.ZERO
		_f0 = pf
		return false

	if _stage == 2 and pf >= _f0 + 90:
		_stage = 3
		_breath_underwater = float(_pl.breath)
		_ok(bool(_pl.swimming), "swimming starts below the surface")
		_ok(bool(_pl.underwater), "camera below water marks underwater")
		_ok(_pl.cam.environment != null, "underwater camera environment active")
		_ok(_breath_underwater < 1800.0, "breath drains underwater")
		_ok(_pl.global_position.y > _wy - 6.0, "buoyancy moves player upward")
		_ok(_lp_count() > _lp_before, "underwater low-pass filters attached")
		# 回到入口平台顶面。
		_pl.global_position = Vector3(19.2, _wy + 1.0, 19.2)
		_pl.velocity = Vector3.ZERO
		_f0 = pf
		return false

	if _stage == 3 and pf >= _f0 + 90:
		_stage = 4
		_ok(not bool(_pl.underwater), "surfaced state cleared")
		_ok(not bool(_pl.swimming), "walking again on the deck")
		_ok(_pl.cam.environment == null, "underwater camera environment removed")
		_ok(_lp_count() <= _lp_before, "underwater low-pass filters removed")
		_ok(float(_pl.breath) > _breath_underwater, "breath recovers above water")
		if _fails == 0:
			print("PROBE l7_water PASS")
			quit(0)
		else:
			print("PROBE l7_water FAIL (%d)" % _fails)
			quit(1)
		return true
	return false
