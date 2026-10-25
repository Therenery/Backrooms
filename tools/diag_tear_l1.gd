extends SceneTree
## 一次性诊断：L1 为什么 90 秒刷不出切出点。

var started := false
var done := false
var main: Node

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return done

func _run() -> void:
	var Game = root.get_node("Game")
	var ps: PackedScene = load("res://scenes/main.tscn")
	main = ps.instantiate()
	root.add_child(main)
	for i in range(300):
		await process_frame
		if main.get("menus") != null:
			break
	main.start_singleplayer("normal", "survival", 20240928, "tear_diag")
	for i in range(600):
		await process_frame
		if main.get("level") != null and main.get("player") != null:
			break
	await create_timer(0.5).timeout
	await main._load_level("L1")
	await create_timer(0.5).timeout
	var lv = main.level
	var pl = main.player
	print("walk_pts=", lv.walk_pts.size(), " light_pts=", lv.light_pts.size())
	for s in range(12):
		await create_timer(5.0).timeout
		var mgr = lv.noclip_mgr
		var tears = mgr.get("_tears")
		var n := 0
		var dists: Array = []
		if tears != null:
			for t in tears:
				if is_instance_valid(t.node):
					n += 1
					dists.append(int(t.node.global_position.distance_to(pl.global_position)))
		print("t=%2ds tears=%d %s active_count=%d max_tears=%d tear_timer=%.1f" % [
			(s + 1) * 5, n, str(dists), mgr.call("active_count"), mgr.call("max_tears"),
			lv.tear_timer])
		if n == 0:
			var s1: Dictionary = mgr.call("_find_spot_with_bias", pl.global_position, true)
			var s2: Dictionary = mgr.call("_find_spot_with_bias", pl.global_position, false)
			print("   bias=%s nobias=%s" % [str(s1.get("pos", Vector3.INF)), str(s2.get("pos", Vector3.INF))])
			# 手动走一遍完整生成路径，定位哪一步断掉
			var before: int = mgr.get("_tears").size()
			mgr.call("tick_spawn")
			var after: int = mgr.get("_tears").size()
			var spot: Dictionary = mgr.call("_find_dark_spot", pl.global_position)
			var tgt: String = mgr.call("_pick_target", str(spot.get("surface", "wall")))
			print("   manual tick_spawn: %d -> %d; spot=%s target='%s'" % [
				before, after, str(spot.get("pos", Vector3.INF)), tgt])
	quit(0)
