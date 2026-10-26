extends SceneTree
## 掉落物落面探针：验证每个拾取物底部与下方碰撞面的距离 < 0.05 米。
##   godot --headless --path . --script res://tools/probe_loot_surface.gd
## 退出码 0 = 全部通过。物品视觉的底部就在节点原点（pickup.gd 里
## visual.position.y = rest_y，rest_y 恰好等于半高），所以这里直接量
## 「原点 y - 下方命中面 y」。

const LEVELS := ["L0", "L1", "L4", "L5", "L10", "L11", "L2", "L9", "L26", "HUB"]
const TOL := 0.05
const SEEDS := [20240928, 777123]

var started := false
var done := false

func _process(_delta: float) -> bool:
	if not started:
		started = true
		_run()
	return done

func _run() -> void:
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("FATAL: autoload Levels missing")
		quit(1)
		return
	var game = root.get_node_or_null("Game")
	if game != null:
		game.spawn_point = Vector3.INF
	var total_bad := 0
	var total_n := 0
	print("PROBE_LOOT_SURFACE begin (tol=%.2fm)" % TOL)
	for id in LEVELS:
		var def: Dictionary = lv_db.get_def(id)
		if def.is_empty():
			print("  %s: no def, skip" % id)
			continue
		var lv_max := 0.0
		var lv_bad := 0
		var lv_n := 0
		var lv_nohit := 0
		for sid in SEEDS:
			var lv := Node3D.new()
			lv.set_script(load("res://scripts/world/level.gd"))
			lv.setup(def, int(sid))
			root.add_child(lv)
			await physics_frame
			await physics_frame
			lv.ensure_spawn_clear()
			# 等拾取物的 _arm_later（0.6s 定时器）触发完 _snap_to_surface
			await create_timer(1.2).timeout
			var space := lv.get_world_3d().direct_space_state
			for p in get_nodes_in_group("pickups"):
				if not is_instance_valid(p) or p.get_parent() != lv:
					continue
				lv_n += 1
				var pos: Vector3 = p.global_position
				var q := PhysicsRayQueryParameters3D.create(
					pos + Vector3(0, 0.6, 0), pos + Vector3(0, -3.0, 0), 1, [])
				var hit: Dictionary = space.intersect_ray(q)
				if hit.is_empty():
					lv_nohit += 1
					lv_bad += 1
					print("    NOHIT %s @ %.2f,%.2f,%.2f" % [p.item_id, pos.x, pos.y, pos.z])
					continue
				var d: float = pos.y - float(hit["position"].y)
				lv_max = maxf(lv_max, d)
				if d > TOL:
					lv_bad += 1
					print("    FLOAT %.3fm %s @ %.2f,%.2f,%.2f" % [d, p.item_id, pos.x, pos.y, pos.z])
			lv.queue_free()
			await process_frame
		total_n += lv_n
		total_bad += lv_bad
		print("  %s: pickups=%d max_gap=%.3fm nohit=%d bad=%d" % [id, lv_n, lv_max, lv_nohit, lv_bad])
	print("PROBE_LOOT_SURFACE done: total=%d bad=%d" % [total_n, total_bad])
	done = true
	quit(0 if total_bad == 0 else 1)
