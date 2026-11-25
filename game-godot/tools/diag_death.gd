extends SceneTree
## 用**真实主场景流程**（main.tscn + start_singleplayer + _load_level）
## 跑 15 秒，每秒报 hp/sanity/hunger/infection，找出"8 秒就死"的真因。
##   godot --headless --path . --script res://tools/diag_death.gd

var _t := 0.0
var _stage := 0
var _main: Node = null
var _samples: Array = []

func _process(delta: float) -> bool:
	_t += delta
	var game = root.get_node_or_null("Game")
	if game == null:
		quit(1); return true

	if _stage == 0:
		var ps = load("res://scenes/main.tscn")
		_main = ps.instantiate()
		_main.name = "Main"
		root.add_child(_main)
		_stage = 1
		return false

	if _stage == 1:
		if _t > 1.0:
			print("== 真实流程死亡诊断 ==")
			print("  启动前: hp=", game.hp, " sanity=", game.sanity,
				" hunger=", game.hunger, " infection=", game.infection,
				" 难度=", game.difficulty, " 模式=", game.game_mode)
			_main.start_singleplayer("normal", "survival", 20240928, "diag")
			_stage = 2
			_t = 0.0
		return false

	if _stage == 2:
		if _t > 0.5:
			_main._load_level("L0")
			print("  已进 L0: hp=", game.hp, " sanity=", game.sanity,
				" hunger=", game.hunger, " infection=", game.infection)
			_stage = 3
			_t = 0.0
		return false

	if _stage == 3:
		# **二分定位**：把层级自己的 _tick_sanity 停掉，看掉速是否还在。
		# 停掉后如果还在掉 -> 源头在别处（实体光环 / 道具等）。
		var lv = root.get_node_or_null("Main/Level")
		if lv == null:
			var st0: Array = [root]
			while not st0.is_empty():
				var c0: Node = st0.pop_back()
				if c0.has_method("_tick_sanity"):
					lv = c0; break
				for cc0 in c0.get_children():
					st0.append(cc0)
		if lv != null:
			print("  （诊断项）层级节点已定位；本次**不禁用**，测真实掉速")
		else:
			print("  【找不到层级节点】")
		_stage = 31
		_t = 0.0
		return false

	if _stage == 31:
		var pl = root.get_node_or_null("Main/Player")
		if pl == null:
			var st: Array = [root]
			while not st.is_empty():
				var c: Node = st.pop_back()
				if c.is_in_group("player"):
					pl = c; break
				for cc in c.get_children():
					st.append(cc)
		# 每秒采样
		if _t >= 1.0:
			_t -= 1.0
			var dead: bool = pl != null and bool(pl.get("dead"))
			var ents := get_nodes_in_group("entities").size()
			_samples.append(game.hp)
			print("  t=%4.1fs  hp=%7.3f  sanity=%7.3f  hunger=%7.3f  dead=%s  实体数=%d" % [
				float(_samples.size()), game.hp, game.sanity, game.hunger, str(dead), ents])
			if dead or _samples.size() >= 12:
				_stage = 4
		return false

	if _stage == 4:
		print("  ==== 结束 ====")
		quit(0)
		return true
	return false
