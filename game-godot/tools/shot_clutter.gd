extends SceneTree
## 对照截图 + 诊断：同一机位，玩家在近处（升格）与远处（批量渲染）各拍一张。
##   godot --path . --script res://tools/shot_clutter.gd

var f := 0
var stage := 0
var lv: Node3D
var pl: CharacterBody3D
var cam: Camera3D
var t0 := 0
var target := Vector3.ZERO
var want_shot := ""

func _process(_d: float) -> bool:
	f += 1
	if f > 6000:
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
		var fd = null
		for n in lv.find_children("*", "", true, false):
			if n.name == "Clutter":
				fd = n
				break
		if fd == null:
			print("no clutter")
			quit(1)
			return true
		var recs: Array = fd.get("_recs")
		var xf: Transform3D = recs[0]["xf"]
		target = fd.to_global(xf.origin)
		print("target=", target, " id=", recs[0]["id"])
		cam = Camera3D.new()
		cam.fov = 70.0
		root.add_child(cam)
		cam.global_position = target + Vector3(0.9, 0.9, 0.9)
		cam.look_at(target, Vector3.UP)
		cam.current = true
		pl.global_position = target + Vector3(0.5, 0.0, 0.5)
		stage = 2
		t0 = Time.get_ticks_msec()
		return false

	if stage == 2:
		if Time.get_ticks_msec() - t0 < 2000:
			return false
		_dump("near")
		root.get_texture().get_image().save_png("F:/__AI__/tmp/clutter_near.png")
		print("saved near")
		pl.global_position = target + Vector3(40.0, 0.0, 40.0)
		stage = 3
		t0 = Time.get_ticks_msec()
		return false

	if stage == 3:
		if Time.get_ticks_msec() - t0 < 2500:
			return false
		_dump("far")
		root.get_texture().get_image().save_png("F:/__AI__/tmp/clutter_far.png")
		print("saved far")
		quit(0)
		return true
	return false

func _dump(tag: String) -> void:
	var n := 0
	for pk in get_nodes_in_group("pickups"):
		if not is_instance_valid(pk):
			continue
		if pk.global_position.distance_to(target) > 10.0:
			continue
		n += 1
		if n > 3:
			continue
		var vis: Node3D = pk.get("visual")
		var mi: MeshInstance3D = null
		if vis != null:
			for c in vis.get_children():
				if c is MeshInstance3D:
					mi = c
		print("  [", tag, "] pickup ", pk.get("item_id"), " pos=", pk.global_position,
			" use_fixed=", pk.get("use_fixed_xform"))
		if mi != null:
			var g: AABB = mi.get_aabb()
			print("     mesh=", mi.mesh, " layers=", mi.layers, " visible=", mi.is_visible_in_tree(),
				" aabb=", g, " gpos=", mi.global_position,
				" basis_det=", mi.global_transform.basis.determinant())
		print("     dist_to_target=", pk.global_position.distance_to(target))
	print("  [", tag, "] pickups within 10m = ", n)

