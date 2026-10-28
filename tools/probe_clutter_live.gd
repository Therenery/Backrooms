extends SceneTree
## 现场探针：把玩家挪到一堆碎屑中间，看升格出来的 Pickup 到底是活着还是直接没了。
##   godot --headless --path . --script res://tools/probe_clutter_live.gd

var f := 0
var stage := 0
var lv: Node3D
var pl: CharacterBody3D
var t0 := 0

func _process(_d: float) -> bool:
	f += 1
	if f > 4000:
		print("WATCHDOG stage=", stage)
		quit(2)
		return true
	var game = root.get_node_or_null("Game")
	var lv_db = root.get_node_or_null("Levels")
	if game == null or lv_db == null:
		quit(1)
		return true

	if stage == 0:
		game.new_world(12345, "normal", "survival", "clutter")
		lv = Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		# 顺序必须是先 setup 再 add_child：level 的 _ready 靠 def 里的 gen 判断走分块还是拼贴。
		lv.setup(lv_db.get_def("L0"), 12345)
		root.add_child(lv)
		pl = load("res://scenes/player/player.tscn").instantiate()
		lv.add_child(pl)
		pl.global_position = lv.get_spawn()
		game.in_game = true
		game.enter_level("L0")
		stage = 1
		t0 = Time.get_ticks_msec()
		return false

	if stage == 1:
		if Time.get_ticks_msec() - t0 < 4000:
			return false
		var fields := []
		var names := {}
		for n in lv.find_children("*", "", true, false):
			var nm := str(n.name)
			var key := nm
			if nm.begins_with("Clutter"):
				key = "Clutter*"
			elif nm.begins_with("Chunk"):
				key = "Chunk*"
			names[key] = int(names.get(key, 0)) + 1
			if nm == "Clutter":
				fields.append(n)
		print("node_histogram=", names)
		print("clutter_fields=", fields.size())
		var total := 0
		for fd in fields:
			total += int(fd.call("count"))
		print("clutter_records=", total)
		if fields.is_empty():
			quit(1)
			return true
		# 把玩家挪到第一块碎屑里第一件的位置
		var fd = fields[0]
		var recs: Array = fd.get("_recs")
		if recs.is_empty():
			quit(1)
			return true
		var xf: Transform3D = recs[0]["xf"]
		pl.global_position = fd.to_global(xf.origin) + Vector3(0, 0.1, 0)
		print("moved player to ", pl.global_position)
		stage = 2
		t0 = Time.get_ticks_msec()
		return false

	if stage == 2:
		if Time.get_ticks_msec() - t0 < 1500:
			return false
		var live := 0
		var dead := 0
		var scatter := 0
		var taken := 0
		for n in lv.find_children("*", "", true, false):
			if n.name == "Clutter":
				for r in n.get("_recs"):
					var st := int(r["state"])
					if st == 0:
						scatter += 1
					elif st == 1:
						if r["node"] != null and is_instance_valid(r["node"]):
							live += 1
						else:
							dead += 1
					else:
						taken += 1
		print("scatter=", scatter, " live=", live, " dead=", dead, " taken=", taken)
		var shown := 0
		for pk in get_nodes_in_group("pickups"):
			if not is_instance_valid(pk):
				continue
			shown += 1
			if shown <= 5:
				var vis: Node3D = pk.get("visual")
				print("  pickup ", pk.get("item_id"), " pos=", pk.global_position,
					" visible=", pk.visible,
					" visual_scale=", (vis.scale if vis != null else Vector3.ZERO),
					" visual_visible=", (vis.visible if vis != null else false))
		print("pickups_in_group=", shown)
		quit(0)
		return true
	return false

