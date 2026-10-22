extends SceneTree
## 实测 L0 的理智/生命掉速，验证"三秒就死"的说法。
##   godot --headless --path . --script res://tools/diag_stats.gd
##
## 启动方式**照抄 smoke_play.gd**（game.new_world + 手工建 level + 实例化 player），
## 因为 main._load_level 在无主场景时会因为 player 为 nil 而失败。

var frame := 0
var stage := 0
var lv: Node3D
var pl: CharacterBody3D
var _t0 := 0
var _samples: Array = []

func _process(delta: float) -> bool:
	frame += 1
	var game = root.get_node_or_null("Game")
	var lv_db = root.get_node_or_null("Levels")
	if game == null or lv_db == null:
		quit(1); return true

	if stage == 0:
		game.new_world(12345, "normal", "survival", "diag")
		var def: Dictionary = lv_db.get_def("L0")
		lv = Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(def, 12345)
		pl = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(pl)
		pl.global_position = lv.get_spawn()
		game.in_game = true
		game.enter_level("L0")
		print("== L0 数值实测 ==")
		print("  起始 sanity=", game.sanity, " hp=", game.hp,
			" 难度=", game.difficulty, " 模式=", game.game_mode)
		print("  L0 def: sanity_drain=", def.get("sanity_drain"),
			" tear_max=", def.get("tear_max"), " infinite=", def.get("infinite", false))
		stage = 1
		return false

	# 每 60 帧采一次，共 10 秒
	if stage == 1:
		if frame % 60 == 0:
			var sec := float(frame) / 60.0
			_samples.append([sec, game.sanity, game.hp])
			print("  t=%5.1fs  sanity=%7.3f  hp=%7.3f" % [sec, game.sanity, game.hp])
		if frame >= 60 * 10:
			stage = 2
		return false

	if stage == 2:
		var a: Array = _samples[0]
		var b: Array = _samples[-1]
		var dt: float = float(b[0]) - float(a[0])
		var ds: float = float(b[1]) - float(a[1])
		print("  ---- %.1f 秒 ----" % dt)
		print("  理智 %+0.3f  =  %+0.4f/秒" % [ds, ds / dt])
		if ds < 0.0:
			print("  按此速度，100 点理智可撑 %.0f 秒" % (100.0 / (-ds / dt)))
		else:
			print("  理智没有下降")
		print("  ==== 结束 ====")
		quit(0)
		return true
	return false
