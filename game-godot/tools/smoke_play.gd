extends SceneTree
## 开发用冒烟测试（第二阶段）：真的建一个世界、生成玩家、把每件物品都用一遍、
## 让层级与实体跑若干帧，捕捉运行期报错。用法（在 game-godot 目录）：
##   godot --headless --path . --script res://tools/smoke_play.gd
## 退出码 0 = 没报错。

var frame := 0
var stage := 0
var lv: Node3D
var pl: CharacterBody3D
var ids: Array = []

func _process(_delta: float) -> bool:
	frame += 1
	var game = root.get_node_or_null("Game")
	var lv_db = root.get_node_or_null("Levels")
	var items = root.get_node_or_null("Items")
	if game == null or lv_db == null or items == null:
		print("autoload 缺失")
		quit(1)
		return true

	if stage == 0:
		game.new_world(12345, "normal", "survival", "smoke")
		ids = items.all_ids()
		var def: Dictionary = lv_db.get_def("L0")
		lv = Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(def, 12345)
		# 玩家必须用**预制场景**实例化（不再从脚本 new）：
		# 它的碰撞体/相机/手电都在 player.tscn 里，直接 new 脚本会缺子节点。
		pl = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(pl)
		pl.global_position = lv.get_spawn()
		print("---- play smoke ---- items: ", ids.size())
		game.in_game = true
		game.enter_level("L0")
		stage = 1
		return false

	# 每 10 帧用一件物品 + 走一段路
	if stage == 1 and frame % 10 == 0:
		var k: int = (frame / 10 - 1)
		if k < ids.size():
			var id: String = str(ids[k])
			pl.give(id, 3)
			# 新背包按扁平下标访问：把待测物品放进快捷栏第一格再选中。
			pl.set_flat_item(0, {"id": id, "n": 3, "meta": {}})
			pl.hot = 0
			pl.inv_updated()
			pl.use_held(false)
			pl.use_held(true)
			pl.drop_held()
			pl.try_interact()
			pl.interact_label()
		elif k == ids.size():
			# 世界互动
			lv.add_wall_mark(pl.global_position + Vector3(1, 0, 0), Vector3.LEFT, "X", Color.RED, "chalk")
			lv.add_sticky_note("测试便签", pl.global_position + Vector3(1, 0, 0), Vector3.LEFT)
			lv.spawn_pickup("almond", 2, pl.global_position + Vector3(0.5, 0, 0), {})
			lv.throw_projectile(pl, "almond_bomb", {"entity_damage": 40, "splash": 3.0}, pl.global_position, Vector3.FORWARD)
			lv.sewer_enter(0)
			lv.sewer_exit()
			lv.teleport_player_random()
			pl.hurt(5.0, "smoke")
			pl.flash.visible = true
			pl.hot = 0
			pl.set_flat_item(0, {"id": "flashlight", "n": 1, "meta": {}})
			pl.inv_updated()
			pl.use_held(false)
		if k > ids.size() + 2:
			stage = 2
		return false

	if stage == 2 and frame > 400:
		print("frames: ", frame, "  player hp: ", game.hp, " sanity: ", game.sanity)
		print("PLAY SMOKE OK")
		quit(0)
		return true
	return false
