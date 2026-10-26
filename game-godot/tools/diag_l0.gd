extends SceneTree
## 验证 L0 的两个玩家反馈问题：
##   ① 开局补给（原来 _ready() 提前 return 导致一件都没有）
##   ② 无限拼接（玩家走远后拼贴块是否重新对位）
##   godot --headless --path . --script res://tools/diag_l0.gd

var frame := 0
var stage := 0
var lv: Node3D
var pl: CharacterBody3D
var _start_pos := Vector3.ZERO

func _process(_delta: float) -> bool:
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
		# **顺序必须和 main.gd._load_level 一致**：先 setup(def) 再 add_child。
		# 反过来的话 _ready() 跑时 def 还是空的，无限拼接不会建立
		# （我第一次就是这么写错的，量到 _tiles=0）。
		lv.setup(def, 12345)
		root.add_child(lv)
		pl = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(pl)
		pl.global_position = lv.get_spawn()
		game.in_game = true
		game.enter_level("L0")
		_start_pos = pl.global_position
		print("== L0 实测 ==")
		print("  出生点=", _start_pos)
		stage = 1
		return false

	if stage == 1 and frame == 5:
		# ① 数掉落物（Pickups 在 level 下有同名节点？还是 group？）
		var pickups := 0
		var stack: Array = [lv]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur.get("item_id") != null and cur.get("count") != null:
				pickups += 1
			for cc in cur.get_children():
				stack.append(cc)
		print("  ① L0 掉落物数量 = ", pickups)
		# 拼贴块
		var tiles: Array = lv.get("_tiles")
		print("  ② 拼贴块数量 = ", tiles.size(), "  块尺寸=",
			lv.get("_tile_w"), "x", lv.get("_tile_h"))
		stage = 2
		return false

	if stage == 2:
		# ② 把玩家瞬移到很远的地方，看下一帧会不会被"拉回来"
		if frame == 30:
			var tw: float = float(lv.get("_tile_w"))
			if tw <= 0.0:
				print("  【_tile_w 还是 0，无限拼接没建立】")
				stage = 4
				return false
			pl.global_position = _start_pos + Vector3(tw * 1.2, 0, 0)
			print("  ③ 瞬移到 x+", tw * 1.2, " -> 新位置=", pl.global_position)
			stage = 3
			return false

	if stage == 3 and frame == 40:
		var moved: float = absf(pl.global_position.x - (_start_pos.x + float(lv.get("_tile_w")) * 1.2))
		print("  ④ 一帧后位置=", pl.global_position)
		print("     被拉回了 ", "%.1f" % moved, " 米 -> ",
			("无限拼接生效" if moved > 1.0 else "【没被拉回，玩家会走出边界】"))
		stage = 4
		return false

	if stage == 4 and frame > 45:
		print("  ==== 结束 ====")
		quit(0)
		return true
	return false
