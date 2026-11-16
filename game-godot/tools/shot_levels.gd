extends SceneTree
## 可重复的全层截图工具，用于美术审查。
##
## 用法（两种方式均支持）：
##   godot --path . --resolution 1600x900 --scene res://scenes/_shot_levels.tscn -- --levels L0,L1,L4 --seed 20240928 --out docs/shots
##   godot --path . --resolution 1600x900 -s res://tools/shot_levels.gd -- --all --seed 20240928 --out docs/shots
##
## 参数说明：
##   --all                 截取全部层级
##   --levels L0,L1,L4     指定层级（逗号分隔）
##   --seed 20240928       指定世界种子（默认 20240928）
##   --out docs/shots      指定输出目录（默认 docs/shots）
##   --with-hud            保留界面HUD（默认隐藏，截纯场景）

var _started := false

func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		execute(self, root, false)
	return false

## 核心执行逻辑，供 SceneTree 模式与场景模式共享
static func execute(tree: SceneTree, w_root: Window, is_scene_mode := false) -> void:
	# 收集所有命令行参数
	var all_args: Array = []
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())

	var run_all := false
	var lv_str := ""
	var world_seed := 20240928
	var out_dir_arg := "docs/shots"
	var with_hud := false

	var i := 0
	while i < all_args.size():
		var arg := str(all_args[i])
		if arg == "--all":
			run_all = true
		elif arg == "--levels" and i + 1 < all_args.size():
			i += 1
			lv_str = str(all_args[i])
		elif arg == "--seed" and i + 1 < all_args.size():
			i += 1
			world_seed = int(all_args[i])
		elif arg == "--out" and i + 1 < all_args.size():
			i += 1
			out_dir_arg = str(all_args[i])
		elif arg == "--with-hud":
			with_hud = true
		i += 1

	# 获取层级数据库
	var lv_db = w_root.get_node_or_null("/root/Levels")
	if lv_db == null:
		push_error("[SHOT] 找不到 Levels autoload！")
		tree.quit(1)
		return

	# 确定待截图层级列表
	var level_list: Array = []
	if run_all:
		level_list = lv_db.all_ids(true)
	elif lv_str != "":
		for item in lv_str.split(","):
			var trimmed := item.strip_edges()
			if trimmed != "":
				level_list.append(trimmed)
	else:
		level_list = ["L0"]

	# 确保输出目录存在
	var out_dir_global := out_dir_arg
	if not out_dir_global.is_absolute_path():
		out_dir_global = ProjectSettings.globalize_path("res://" + out_dir_arg)
	DirAccess.make_dir_recursive_absolute(out_dir_global)

	# 窗口与视口分辨率锁定 1600x900
	DisplayServer.window_set_size(Vector2i(1600, 900))
	w_root.size = Vector2i(1600, 900)
	w_root.content_scale_size = Vector2i(1600, 900)

	await tree.process_frame

	# 创建专用截图相机
	var cam := Camera3D.new()
	cam.name = "ShotCamera3D"
	cam.current = true
	cam.fov = 75.0
	w_root.add_child(cam)

	# --with-hud：把真实 HUD 场景挂进来，并塞一组演示数据。
	# 以前这个参数只是"不隐藏 HUD"，但截图工具根本不加载 UI，等于没效果；
	# 现在主动实例化 hud.tscn，才能真的核对状态条/快捷栏/交互提示的排版。
	var demo_hud: Node = null
	if with_hud:
		var hud_packed := load("res://scenes/ui/hud.tscn") as PackedScene
		if hud_packed != null:
			demo_hud = hud_packed.instantiate()
			w_root.add_child(demo_hud)
			var game_node = w_root.get_node_or_null("/root/Game")
			if game_node != null:
				game_node.hp = 78.0
				game_node.hunger = 46.0
				game_node.sanity = 63.0
				game_node.stamina = 88.0
			var demo_inv: Array = []
			for _i in range(36):
				demo_inv.append({})
			# HUD 快捷栏现在读扁平数组的前 9 格
			demo_inv[0] = {"id": "flashlight", "n": 1}
			demo_inv[1] = {"id": "almond", "n": 3}
			demo_inv[2] = {"id": "bandage", "n": 2}
			demo_inv[3] = {"id": "fire_axe", "n": 1}
			demo_inv[4] = {"id": "level_key", "n": 1}
			demo_inv[5] = {"id": "radio", "n": 1}
			demo_inv[6] = {"id": "cloth", "n": 12}
			demo_inv[7] = {"id": "battery", "n": 4}
			demo_inv[8] = {"id": "water_bottle", "n": 2}
			if demo_hud.has_method("refresh_hotbar"):
				demo_hud.refresh_hotbar({"inv": demo_inv, "hot": 0})
			if demo_hud.has_method("set_interact_info"):
				demo_hud.set_interact_info("door", "开门")
			await tree.process_frame
			print("[SHOT] --with-hud：已挂载 HUD 场景并填入演示数据")
		else:
			print("[SHOT ERROR] 加载 res://scenes/ui/hud.tscn 失败，--with-hud 无效")

	var success_levels: Array = []
	var failed_levels: Array = []
	var small_images: Array = []

	print("============================================================")
	print("[SHOT] 开始批量截图")
	print("[SHOT] 层级数量: %d" % level_list.size())
	print("[SHOT] 世界种子: %d" % world_seed)
	print("[SHOT] 输出目录: %s" % out_dir_global)
	print("[SHOT] 分辨率: 1600x900")
	print("============================================================")

	var LevelScript := load("res://scripts/world/level.gd") as GDScript

	for idx in range(level_list.size()):
		var id := str(level_list[idx])
		print("[SHOT %d/%d] 正在处理 %s ..." % [idx + 1, level_list.size(), id])

		var def: Dictionary = lv_db.get_def(id)
		if def.is_empty():
			print("[SHOT ERROR] 未知层级 %s: levels_db 中无此定义" % id)
			failed_levels.append({"id": id, "reason": "无层级定义"})
			continue

		var level: Node3D = null
		var build_ok := false
		level = LevelScript.new() as Node3D
		# 必须先 setup 再入树：level._ready() 会读 gen 决定走分块流式还是固定地图，
		# 先 add_child 的话 _ready 看到的还是空 def，分块层就永远拿不到 chunk_mgr，
		# 截出来只有雾和背景色。主游戏 _load_level() 也是这个顺序。
		level.setup(def, world_seed)
		w_root.add_child(level)
		build_ok = true

		# 分块层的流式器只在场景里有 player 时才补外圈（它按玩家坐标算窗口）。
		# 截图工具没有玩家，只 setup 的话永远停在出生 3×3，相机稍微朝外就拍到虚空。
		# 这里直接同步预建 7×7，不伪造 player 节点——noclip 等系统会把它当真玩家调方法。
		var is_chunk := str(def.get("gen", "")) == "chunk"
		if is_chunk and level.chunk_mgr != null:
			level.chunk_mgr.prewarm(Vector2i.ZERO, 3)

		if not build_ok or level == null:
			print("[SHOT ERROR] %s 生成失败" % id)
			failed_levels.append({"id": id, "reason": "生成异常"})
			if level and is_instance_valid(level):
				level.queue_free()
			continue

		# 等待物理空间更新
		await tree.physics_frame
		await tree.physics_frame

		var space := level.get_world_3d().direct_space_state
		var spawn: Vector3 = level.get_spawn()
		var cam_y: float = spawn.y + 1.65
		# 室外地形有高低差：相机眼高必须跟着每个漫步点自己的地面走，
		# 否则半山腰的采样点会被放到出生点的绝对高度上。
		var use_point_y := is_chunk and str(def.get("outdoor_kit", "")) != ""

		var rng := RandomNumberGenerator.new()
		rng.seed = world_seed + hash(id)

		# 规则 1：从 level.walk_pts 里挑点，向 8 个水平方向打 2 米射线，取最短距离最大的点
		var is_inf := bool(def.get("infinite", false))
		var w_bound: float = float(level.get("W")) * float(level.get("cell"))
		var h_bound: float = float(level.get("H")) * float(level.get("cell"))
		# 分块层的 W/H 只是旧的地图层尺寸，跟实际已建范围无关。
		# view_lo/hi 用活动块的实际包围盒，cam_lo/hi 再收一圈给相机选点。
		var view_lo := Vector2.ZERO
		var view_hi := Vector2(w_bound, h_bound)
		var cam_lo := Vector2.ZERO
		var cam_hi := Vector2(w_bound, h_bound)
		if is_chunk:
			var cs := float(level.get("cell")) * 8.0
			var keys: Array = level.chunk_mgr.active.keys()
			if not keys.is_empty():
				var k0: Vector2i = keys[0]
				var mn := k0
				var mx := k0
				for kk in keys:
					var kv: Vector2i = kk
					mn = Vector2i(mini(mn.x, kv.x), mini(mn.y, kv.y))
					mx = Vector2i(maxi(mx.x, kv.x), maxi(mx.y, kv.y))
				view_lo = Vector2(mn.x, mn.y) * cs
				view_hi = Vector2(mx.x + 1, mx.y + 1) * cs
			# 相机只在内圈 3×3（块 -1..1）里选，离外圈至少一整块，
			# 这样 16m 视线不会越出已建区域。
			cam_lo = Vector2(-cs, -cs)
			cam_hi = Vector2(cs * 2.0, cs * 2.0)
		var pts: Array = level.walk_pts
		if pts.is_empty():
			pts = [spawn]
		elif (is_inf or is_chunk) and cam_hi.x > cam_lo.x and cam_hi.y > cam_lo.y:
			# 相机位置必须离已建边界至少 2.5 个格子，避免拍到边缘虚空露馅
			var margin := float(level.get("cell")) * 2.5
			var filtered_pts: Array = []
			for p in pts:
				if p.x >= cam_lo.x + margin and p.x <= cam_hi.x - margin \
						and p.z >= cam_lo.y + margin and p.z <= cam_hi.y - margin:
					filtered_pts.append(p)
			if not filtered_pts.is_empty():
				pts = filtered_pts

		var stride: int = maxi(1, pts.size() / 160)
		var best_candidates: Array = []
		var max_min_clearance := -1.0

		for s_idx in range(0, pts.size(), stride):
			var p: Vector3 = pts[s_idx]
			var eye_y := p.y + 1.65 if use_point_y else cam_y
			var origin := Vector3(p.x, eye_y, p.z)
			var min_c := 2.0
			for k in range(8):
				var ang: float = k * TAU / 8.0
				var dir := Vector3(cos(ang), 0, sin(ang))
				var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 2.0, Geom.LAYER_WORLD)
				var hit: Dictionary = space.intersect_ray(q)
				if not hit.is_empty():
					var d: float = origin.distance_to(hit["position"])
					if d < min_c:
						min_c = d
			if min_c > max_min_clearance + 0.05:
				max_min_clearance = min_c
				best_candidates = [p]
			elif absf(min_c - max_min_clearance) <= 0.05:
				best_candidates.append(p)

		# 规则 2 & 3：选点与朝向（确保相机前方 3 米内无墙，避免贴墙截到半屏墙面）
		var chosen_pos := Vector3.ZERO
		var chosen_dir := Vector3.FORWARD
		var valid_shot := false
		var fallback_pos := Vector3(best_candidates[0].x,
			best_candidates[0].y + 1.65 if use_point_y else cam_y,
			best_candidates[0].z)
		var fallback_dir := Vector3.FORWARD

		for attempt in range(20):
			var cand_pt: Vector3 = best_candidates[rng.randi() % best_candidates.size()]
			var cand_pos := Vector3(cand_pt.x,
				cand_pt.y + 1.65 if use_point_y else cam_y, cand_pt.z)

			# 向 8 个方向各打 12 米射线，选能看到最远的方向
			var angle_jitter: float = rng.randf_range(-0.12, 0.12)
			var best_dirs: Array = []
			var max_vis := -1.0

			for k in range(8):
				var ang: float = k * TAU / 8.0 + angle_jitter
				var dir := Vector3(cos(ang), 0, sin(ang))
				var q := PhysicsRayQueryParameters3D.create(cand_pos, cand_pos + dir * 16.0, Geom.LAYER_WORLD)
				var hit: Dictionary = space.intersect_ray(q)
				var vis := 16.0
				if not hit.is_empty():
					var hit_p: Vector3 = hit["position"]
					if is_inf and _outside_xz(hit_p, view_lo, view_hi, 0.3):
						vis = -1.0
					else:
						vis = cand_pos.distance_to(hit_p)
				elif is_chunk:
					# 分块层的空射线表示走廊通到已建区域深处，按有效视线处理。
					vis = 16.0
				elif is_inf:
					vis = -1.0
				if vis > max_vis + 0.1:
					max_vis = vis
					best_dirs = [dir]
				elif absf(vis - max_vis) <= 0.1 and vis > 0.0:
					best_dirs.append(dir)

			# 全黑层（L6）里八条射线都看不到尽头，best_dirs 会是空的，
			# 直接取模会除零崩掉整个截图流程，这里给个朝前的兜底方向
			if best_dirs.is_empty():
				best_dirs = [Vector3.FORWARD]
			var dir_picked: Vector3 = best_dirs[rng.randi() % best_dirs.size()]
			fallback_pos = cand_pos
			fallback_dir = dir_picked

			# 确认相机前方 3 米内没有墙（包括正前与视锥左右侧，避免侧边贴墙挡半屏）
			var blocked := false
			for yaw_offset in [0.0, -0.42, 0.42]:
				var test_dir := dir_picked.rotated(Vector3.UP, yaw_offset)
				var q_front := PhysicsRayQueryParameters3D.create(cand_pos, cand_pos + test_dir * 3.0, Geom.LAYER_WORLD)
				var hit_front: Dictionary = space.intersect_ray(q_front)
				if not hit_front.is_empty():
					blocked = true
					break

			if not blocked and is_inf and not is_chunk:
				# 打一块一块拼贴的无限层：确认视锥正前方打到的是内部墙体，
				# 绝不能穿出 chunk 边界到虚空。分块层已由上面的选点范围保证不越界。
				for yaw_offset in [0.0, -0.42, 0.42]:
					var test_dir := dir_picked.rotated(Vector3.UP, yaw_offset)
					var q_inf := PhysicsRayQueryParameters3D.create(cand_pos, cand_pos + test_dir * 28.0, Geom.LAYER_WORLD)
					var hit_inf: Dictionary = space.intersect_ray(q_inf)
					if hit_inf.is_empty():
						blocked = true
						break
					var hp: Vector3 = hit_inf["position"]
					if _outside_xz(hp, view_lo, view_hi, 0.5):
						blocked = true
						break
			# 山巅层要求相机头顶是开阔天空。否则很容易选到一个岩檐/岩体
			# 底下的点，拍出来是一块黑顶加一条天光，完全看不出山脊。
			if not blocked and str(def.get("outdoor_kit", "")) == "mountain":
				var q_sky := PhysicsRayQueryParameters3D.create(cand_pos, cand_pos + Vector3(0, 40.0, 0), Geom.LAYER_WORLD)
				if not space.intersect_ray(q_sky).is_empty():
					blocked = true
			if not blocked:
				chosen_pos = cand_pos
				chosen_dir = dir_picked
				valid_shot = true
				break

		# 20 次尝试仍贴墙：将相机往后拉 1.5 米再截
		if not valid_shot:
			chosen_dir = fallback_dir
			var pulled := fallback_pos - chosen_dir * 1.5
			var q_back := PhysicsRayQueryParameters3D.create(fallback_pos, pulled, Geom.LAYER_WORLD)
			var hit_back: Dictionary = space.intersect_ray(q_back)
			if hit_back.is_empty():
				chosen_pos = pulled
			else:
				chosen_pos = fallback_pos

		# 眼高固定 1.65m，但低矮层（L3 电缆隧道净高只有 1.6m）会把相机顶进天花板，
		# 拍出来一片纯黑。这里向上打一条射线，把眼高压到天花板下方。
		var q_up := PhysicsRayQueryParameters3D.create(
			Vector3(chosen_pos.x, 0.2, chosen_pos.z),
			Vector3(chosen_pos.x, chosen_pos.y + 2.0, chosen_pos.z), Geom.LAYER_WORLD)
		var hit_up: Dictionary = space.intersect_ray(q_up)
		if not hit_up.is_empty():
			var ceil_y: float = hit_up["position"].y
			if ceil_y - 0.25 < chosen_pos.y:
				chosen_pos.y = maxf(ceil_y - 0.25, 0.6)

		# 室外地形有高低差：相机眼高必须落在最终选点的实际地面上。
		# 选点后可能被 1.5 米后拉，x/z 变了，原 walk_pt 的高度就不作数。
		if use_point_y and level.chunk_mgr != null and level.chunk_mgr.has_method("ground_height"):
			var gh: float = level.chunk_mgr.ground_height(chosen_pos.x, chosen_pos.z)
			if gh > -1.0e8:
				chosen_pos.y = maxf(chosen_pos.y, gh + 1.65)

		cam.global_position = chosen_pos
		cam.look_at(chosen_pos + chosen_dir, Vector3.UP)
		print("[SHOT] %s 相机 pos=(%.2f, %.2f, %.2f) dir=(%.3f, %.3f, %.3f)" % [
			id, chosen_pos.x, chosen_pos.y, chosen_pos.z,
			chosen_dir.x, chosen_dir.y, chosen_dir.z])

		# 规则 6：隐藏 HUD 和标题字幕
		if not with_hud:
			for node in tree.get_nodes_in_group("hud"):
				if node is CanvasItem or node is CanvasLayer:
					node.visible = false
			for node in tree.get_nodes_in_group("ui"):
				if node is CanvasItem or node is CanvasLayer:
					node.visible = false

		# 规则 5：等 2.5 秒让光照和雾稳定
		await tree.create_timer(2.5).timeout

		# 截取视口纹理
		var img: Image = w_root.get_texture().get_image()
		if img.get_size() != Vector2i(1600, 900):
			img.resize(1600, 900, Image.INTERPOLATE_LANCZOS)

		var out_path := out_dir_global.path_join(id + ".png")
		var save_err := img.save_png(out_path)
		if save_err != OK:
			print("[SHOT ERROR] %s 图片保存失败: %s (错误码 %d)" % [id, out_path, save_err])
			failed_levels.append({"id": id, "reason": "保存PNG失败"})
		else:
			var fa := FileAccess.open(out_path, FileAccess.READ)
			var fsize: int = fa.get_length() if fa != null else 0
			if fsize < 200 * 1024:
				print("[SHOT WARNING] %s 截图偏小: %d 字节 (< 200KB，可能为暗场或纯色)" % [id, fsize])
				small_images.append({"id": id, "size": fsize, "path": out_path})
			else:
				print("[SHOT OK] %s 成功 -> %s (%d KB)" % [
					id, out_path, fsize / 1024])
			success_levels.append(id)

		# 清理当前层，释放资源
		level.queue_free()
		await tree.process_frame
		await tree.physics_frame

	print("============================================================")
	print("[SHOT] 截图流程全部结束！")
	print("成功: %d 张" % success_levels.size())
	print("失败: %d 张" % failed_levels.size())
	print("偏小（< 200KB）: %d 张" % small_images.size())
	if not failed_levels.is_empty():
		print("---- 失败列表 ----")
		for fl in failed_levels:
			print("  - %s: %s" % [fl["id"], fl["reason"]])
	if not small_images.is_empty():
		print("---- 偏小图片列表 ----")
		for sm in small_images:
			print("  - %s: %d 字节 (< 200KB)" % [sm["id"], sm["size"]])
	print("============================================================")

	cam.queue_free()
	tree.quit(0)

## 点是否落在世界 XZ 矩形外（留 pad 的边界余量）。
static func _outside_xz(p: Vector3, lo: Vector2, hi: Vector2, pad: float) -> bool:
	return p.x <= lo.x + pad or p.x >= hi.x - pad or p.z <= lo.y + pad or p.z >= hi.y - pad
