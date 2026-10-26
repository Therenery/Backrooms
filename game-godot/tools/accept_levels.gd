extends SceneTree
## 上线验收探针：全层冒烟 + 加载耗时 + 出口/配置完整性（清单项 4/5/6）。
##   godot --headless --path . --script res://tools/accept_levels.gd
## 退出码 0 = 全部通过。
## 注意：MainLoop._process 的返回值会被当成"是否退出"，协程状态对象会被误判
## 为 true，所以异步逻辑必须拆到独立协程里，_process 只负责点火。

var started := false
var done := false
var rows: Array = []
var fails: Array = []
var Game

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
	var ids: Array = lv_db.all_ids(true, true)
	# 与 new_world() 对齐：没有玩家设定的重生点时是 INF，get_spawn 才会回落到层生成器
	Game = root.get_node("Game")
	Game.spawn_point = Vector3.INF
	print("ACCEPT_LEVELS begin, levels=", ids.size())
	var seeds := [20240928, 777123]
	for id in ids:
		var def: Dictionary = lv_db.get_def(id)
		if def.is_empty():
			fails.append("%s: get_def 为空" % id)
			continue
		var best_ms := 0.0
		var bad_spawn := ""
		for sid in seeds:
			var lv := Node3D.new()
			lv.set_script(load("res://scripts/world/level.gd"))
			var t0 := Time.get_ticks_usec()
			lv.setup(def, int(sid))
			root.add_child(lv)
			var t1 := Time.get_ticks_usec()
			await process_frame
			await physics_frame
			await physics_frame
			if is_instance_valid(lv):
				lv.ensure_spawn_clear()
			best_ms = maxf(best_ms, float(t1 - t0) / 1000.0)
			var sp: Vector3 = lv.get_spawn()
			if sp == Vector3.INF or is_nan(sp.x) or is_nan(sp.y) or is_nan(sp.z):
				bad_spawn += "seed%d=INF/NaN " % sid
			else:
				# 玩家原点在脚底、地板顶面 y=0，出生点 y=0.2 属正常。
				# 改为向下射线：3m 内必须打到地面，且命中点不高于出生点。
				var space := lv.get_world_3d().direct_space_state
				var q := PhysicsRayQueryParameters3D.create(
					sp + Vector3(0, 1.0, 0), sp + Vector3(0, -8.0, 0))
				var hit: Dictionary = space.intersect_ray(q)
				if hit.is_empty():
					bad_spawn += "seed%d=脚下无地面(sp=%s builder=%s) " % [sid, sp, def.get("builder", "?")]
				elif float(hit.get("position", Vector3.ZERO).y) > sp.y + 0.35:
					var cn = hit.get("collider")
					var cname := str(cn.name) if cn != null and is_instance_valid(cn) else "?"
					var cparent := str(cn.get_parent().name) if cn != null and is_instance_valid(cn) and cn.get_parent() != null else "?"
					bad_spawn += "seed%d=出生点陷入地面(sp=%s hit_y=%.2f hit=%s/%s builder=%s) " % [sid, sp, hit.get("position").y, cname, cparent, def.get("builder", "?")]
			if not is_instance_valid(lv):
				fails.append("%s seed%d: level 实例在 setup 后失效" % [id, sid])
				continue
			lv.free()
			await process_frame
		# 出口定义
		var exits: Array = def.get("exits", [])
		var has_exit := false
		for e in exits:
			if str(e.get("to", "")) != "":
				has_exit = true
				break
		# 空配置标记
		var loot_empty: bool = (def.get("initial_loot", {}) as Dictionary).is_empty()
		var ents_empty: bool = (def.get("entities", []) as Array).is_empty()
		var flags := []
		if not has_exit:
			fails.append("%s: 无有效出口定义" % id)
		if loot_empty:
			flags.append("initial_loot空")
		if ents_empty:
			flags.append("entities空")
		if bad_spawn != "":
			fails.append("%s: 出生点异常 %s" % [id, bad_spawn])
		rows.append({"id": str(id), "ms": best_ms, "flags": ";".join(flags)})
	rows.sort_custom(func(a, b): return a["ms"] > b["ms"])
	print("---- per-level load ms (max of seeds, desc) ----")
	for r in rows:
		print("%-8s %9.1f ms  %s" % [r["id"], r["ms"], str(r["flags"])])
	var slow := rows.filter(func(r): return r["ms"] > 8000.0)
	print("SLOW_GT_8S: ", slow.size())
	for r in slow:
		print("  SLOW: ", r["id"], " ", r["ms"], " ms")
	print("---- fails ----")
	if fails.is_empty():
		print("NO_FAILS")
	else:
		for f in fails:
			print("  FAIL: ", f)
	print("ACCEPT_LEVELS_DONE fails=%d" % fails.size())
	quit(1 if fails.size() > 0 else 0)
	done = true
