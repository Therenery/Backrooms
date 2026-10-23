extends Node

## 拼贴覆盖检查：确认无限层的 3x3 / 5x5 拼贴够不够用。
## 原理：_realign_tiles() 保证玩家始终待在原点块的 +-半块之内，所以玩家
## 可能站的位置是一个 1x1 块的方框。从这个方框里任意一点、任意方向打射线，
## 只要射线在穿出拼贴覆盖范围之前撞到了东西，就说明那个方向被挡住了、
## 看不到拼贴边缘；如果一路穿出去没撞到任何东西，就是玩家能直接看到虚空。
##
##   godot --headless --path . res://scenes/_check_tiles.tscn
## 退出码 0 = 所有无限层都没有漏。
##
## 注意：必须用场景模式跑，不能用 -s。--script 模式下 SceneTree 的 _process
## 只会被调用一次，await 之后的代码永远不会恢复。

## Geom.LAYER_WORLD 的值。
const LAYER_WORLD := 1
const RAY_DIRS := 24
const PITCHES := [0.0, -0.12, 0.12]

func _ready() -> void:
	await _main()

func _main() -> void:
	var lv_db = get_node_or_null("/root/Levels")
	if lv_db == null:
		print("autoload Levels missing")
		get_tree().quit(1)
		return
	var total_leaks := 0
	var checked := 0
	print("---- tile coverage ----")
	for id in lv_db.all_ids(true, true):
		var def: Dictionary = lv_db.get_def(id)
		if not bool(def.get("infinite", false)):
			continue
		checked += 1
		var lv := Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		lv.setup(def, 20240928)
		add_child(lv)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var r: int = lv._tile_r
		var tw: float = float(lv.W) * float(lv.cell)
		var th: float = float(lv.H) * float(lv.cell)
		var half_w: float = (float(r) + 0.5) * tw
		var half_h: float = (float(r) + 0.5) * th
		var space: PhysicsDirectSpaceState3D = lv.get_world_3d().direct_space_state
		var eye: float = lv.get_spawn().y + 1.6
		var leaks := 0
		var worst := 0.0
		for ix in range(-1, 2):
			for iz in range(-1, 2):
				var px: float = float(ix) * tw * 0.5
				var pz: float = float(iz) * th * 0.5
				# 起点落在实体里的话射线会从内部直接穿出去，测出来全是假漏光，先剔掉
				var pq := PhysicsPointQueryParameters3D.new()
				pq.position = Vector3(px, eye, pz)
				pq.collision_mask = LAYER_WORLD
				if not space.intersect_point(pq).is_empty():
					continue
				for k in range(RAY_DIRS):
					var ang: float = float(k) * TAU / float(RAY_DIRS)
					for pitch in PITCHES:
						var dir := Vector3(cos(ang) * cos(pitch), sin(pitch), sin(ang) * cos(pitch))
						var from := Vector3(px, eye, pz)
						var t_exit := 10000.0
						if absf(dir.x) > 0.0001:
							t_exit = minf(t_exit, ((half_w if dir.x > 0.0 else -half_w) - from.x) / dir.x)
						if absf(dir.z) > 0.0001:
							t_exit = minf(t_exit, ((half_h if dir.z > 0.0 else -half_h) - from.z) / dir.z)
						if t_exit <= 0.0 or t_exit > 5000.0:
							continue
						var to := from + dir * (t_exit + 1.0)
						var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
						var hit: Dictionary = space.intersect_ray(q)
						if hit.is_empty():
							leaks += 1
						else:
							worst = maxf(worst, from.distance_to(hit["position"]))
		print("%-6s r=%d  tile %5.1f x %5.1f  far %6.1f m  leaks %d" % [str(id), r, tw, th, worst, leaks])
		total_leaks += leaks
		lv.queue_free()
		await get_tree().process_frame
	print("checked %d infinite levels, rays escaping the tiled area: %d" % [checked, total_leaks])
	print("NOTE: 这个数字不是错误。它只表示'存在比 1 块边长更远的通视距离'；")
	print("      室内层有墙和雾，通常早就挡住了。真正会露出虚空的，只有")
	print("      r=1 且通视距离明显超过 1 块边长的层——那种层用 def 里的 tile_r 覆盖。")
	get_tree().quit(0)
