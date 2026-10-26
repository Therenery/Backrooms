# 室外层级生成器：海洋/洞穴/山/城市/郊区/田野。
# 由 level.gd 抽出；不持有状态，所有关卡状态通过第一个参数 lv（Level 节点）访问。
# 入口由 level.gd 里同名的转发函数调用。
extends RefCounted

# ---- 与 level.gd 同源的常量 ----
const PickupsScript := preload("res://scripts/world/pickups.gd")
# 内部类的类型引用也要走常量（局部变量不能当类型用）

const PickupClass := preload("res://scripts/world/pickup.gd")
# 外部 CC0 模型库（preload，不依赖全局类名注册）

const ModelsDB := preload("res://scripts/world/models.gd")

const PropBatch := preload("res://scripts/world/prop_batch.gd")

static func _gen_cave(lv) -> void:
	lv._init_grid_open()
	lv._tar_pits.clear()
	lv._in_tar_notified = false

	# 1. 初始网格与高度图
	for i in range(lv.W):
		for j in range(lv.H):
			lv.grid[i][j] = false

	var ceil_h_map: Array = []
	for i in range(lv.W):
		var row: Array = []
		for j in range(lv.H):
			row.append(0.0)
		ceil_h_map.append(row)

	# 2. 生成开阔洞穴大厅（Chambers）：跨度 8~14m（约 3~4.5 格），穹顶高 6~9m
	var chambers: Array[Dictionary] = [
		{"center": Vector2i(int(lv.W * 0.28), int(lv.H * 0.28)), "rad": 2.2, "type": "water", "peak": 7.2},
		{"center": Vector2i(int(lv.W * 0.74), int(lv.H * 0.72)), "rad": 2.4, "type": "dome", "peak": 8.6},
		{"center": Vector2i(int(lv.W * 0.74), int(lv.H * 0.28)), "rad": 2.0, "type": "tar", "peak": 6.8},
	]
	for ch_info in chambers:
		var c_pt: Vector2i = ch_info["center"]
		var c_rad: float = float(ch_info["rad"])
		var peak: float = float(ch_info["peak"])
		var r_int = int(ceil(c_rad)) + 1
		for di in range(-r_int, r_int + 1):
			for dj in range(-r_int, r_int + 1):
				var ni: int = c_pt.x + di
				var nj: int = c_pt.y + dj
				if ni >= 1 and ni < lv.W - 1 and nj >= 1 and nj < lv.H - 1:
					var dist = Vector2(di, dj).length()
					if dist <= c_rad + lv.rng.randf_range(-0.35, 0.35):
						lv.grid[ni][nj] = true
						var ratio: float = clampf(dist / c_rad, 0.0, 1.0)
						var dome_h = lerpf(peak, lv.wall_h + 1.2, ratio * ratio)
						ceil_h_map[ni][nj] = maxf(ceil_h_map[ni][nj], dome_h)

	# 3. 生成 9th Road（第九路哨站）：约 50 米长的平整直道（16 格 * 3.1m ≈ 49.6m）
	var road_i = int(lv.W * 0.48)
	var road_start_j = 6
	var road_end_j = 21
	for rj in range(road_start_j, road_end_j + 1):
		for ri in [road_i, road_i + 1]:
			if ri >= 1 and ri < lv.W - 1 and rj >= 1 and rj < lv.H - 1:
				lv.grid[ri][rj] = true
				ceil_h_map[ri][rj] = lv.wall_h + 1.0  # 约 3.6m 规则洞顶高

	# 4. 随机游走凿出狭窄蜿蜒的连接洞道（拓扑连通全部大厅与道路）
	var crawler_starts: Array[Vector2i] = [Vector2i(road_i, road_start_j), Vector2i(road_i, road_end_j)]
	for ch_info in chambers:
		crawler_starts.append(ch_info["center"])

	var carved = 0
	for i in range(lv.W):
		for j in range(lv.H):
			if lv.grid[i][j]:
				carved += 1

	var target_carved = int(lv.W * lv.H * 0.46)
	var guard = 0
	var cur_p: Vector2i = crawler_starts[0]
	while carved < target_carved and guard < 30000:
		guard += 1
		var dirs = [[1, 0], [-1, 0], [0, 1], [0, -1]]
		dirs.shuffle()
		var d: Array = dirs[0]
		var ni: int = cur_p.x + int(d[0])
		var nj: int = cur_p.y + int(d[1])
		if ni < 1 or nj < 1 or ni >= lv.W - 1 or nj >= lv.H - 1:
			cur_p = crawler_starts[lv.rng.randi() % crawler_starts.size()]
			continue
		if not lv.grid[ni][nj]:
			lv.grid[ni][nj] = true
			carved += 1
			# 狭窄通道：高度 1.2~2.2m；部分主洞道 2.8~3.8m
			if lv.rng.randf() < 0.35:
				ceil_h_map[ni][nj] = lv.rng.randf_range(1.6, 2.2)  # 狭窄爬道
			else:
				ceil_h_map[ni][nj] = lv.wall_h + lv.rng.randf_range(0.6, 1.4)
		if lv.rng.randf() < 0.3:
			# 偶尔加宽一个邻格
			var ox: int = lv.rng.randi_range(-1, 1)
			var oz: int = lv.rng.randi_range(-1, 1)
			var wi: int = ni + ox
			var wj: int = nj + oz
			if wi >= 1 and wi < lv.W - 1 and wj >= 1 and wj < lv.H - 1 and not lv.grid[wi][wj]:
				lv.grid[wi][wj] = true
				carved += 1
				ceil_h_map[wi][wj] = lv.wall_h + lv.rng.randf_range(0.6, 1.4)
		cur_p = Vector2i(ni, nj)

	# 兜底确保每个可走格子的顶棚高度都有值
	for i in range(lv.W):
		for j in range(lv.H):
			if lv.grid[i][j] and ceil_h_map[i][j] <= 0.0:
				ceil_h_map[i][j] = lv.wall_h + lv.rng.randf_range(0.6, 1.4)

	# 5. 构建几何体：岩壁去方块感 + 完整封闭洞顶 + 石笋与钟乳石
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	var rock = Geom.Builder.new()
	rock.mat = lv._pbr("concrete_wall", 2.0, Color(0.36, 0.33, 0.29))
	var ceil_b = Geom.Builder.new()
	ceil_b.mat = rock.mat

	for i in range(lv.W):
		for j in range(lv.H):
			var c = lv._cell(i, j)
			if lv.grid[i][j]:
				var ch: float = ceil_h_map[i][j]
				# 完整封闭天花板：覆盖整个格子并略微外扩避免接缝露光
				ceil_b.box(Vector3(c.x - lv.cell * 0.52, ch, c.z - lv.cell * 0.52),
					Vector3(c.x + lv.cell * 0.52, ch + 0.8, c.z + lv.cell * 0.52))

				var is_9th: bool = (i == road_i or i == road_i + 1) and (j >= road_start_j and j <= road_end_j)
				# 洞顶钟乳石（0.3~1.8m）
				if not is_9th and lv.rng.randf() < 0.22:
					var slen = lv.rng.randf_range(0.4, minf(1.8, ch - 1.2))
					var sx = lv.rng.randf_range(-lv.cell * 0.25, lv.cell * 0.25)
					var sz = lv.rng.randf_range(-lv.cell * 0.25, lv.cell * 0.25)
					ceil_b.box(Vector3(c.x + sx - 0.25, ch - slen * 0.5, c.z + sz - 0.25),
						Vector3(c.x + sx + 0.25, ch, c.z + sz + 0.25))
					ceil_b.box(Vector3(c.x + sx - 0.12, ch - slen, c.z + sz - 0.12),
						Vector3(c.x + sx + 0.12, ch - slen * 0.5, c.z + sz + 0.12))

				# 地面石笋（0.3~1.8m）
				if not is_9th and lv.rng.randf() < 0.15:
					var mlen = lv.rng.randf_range(0.3, minf(1.6, ch - 1.0))
					var mx = lv.rng.randf_range(-lv.cell * 0.3, lv.cell * 0.3)
					var mz = lv.rng.randf_range(-lv.cell * 0.3, lv.cell * 0.3)
					rock.box(Vector3(c.x + mx - 0.25, 0.0, c.z + mz - 0.25),
						Vector3(c.x + mx + 0.25, mlen * 0.5, c.z + mz + 0.25))
					rock.box(Vector3(c.x + mx - 0.12, mlen * 0.5, c.z + mz - 0.12),
						Vector3(c.x + mx + 0.12, mlen, c.z + mz + 0.12))
			else:
				# 岩壁去方块感：计算相邻 8 邻域最大天花高度，确保岩柱封死洞顶
				var max_adj_h: float = lv.wall_h + 1.0
				var has_adj_walk = false
				for di in range(-1, 2):
					for dj in range(-1, 2):
						var ni: int = i + di
						var nj: int = j + dj
						if ni >= 0 and ni < lv.W and nj >= 0 and nj < lv.H:
							if lv.grid[ni][nj]:
								has_adj_walk = true
								if ceil_h_map[ni][nj] > max_adj_h:
									max_adj_h = ceil_h_map[ni][nj]

				var h = max_adj_h + lv.rng.randf_range(0.4, 0.9)
				# 实体核心碰撞块
				rock.box(Vector3(c.x - lv.cell * 0.52, -0.6, c.z - lv.cell * 0.52),
					Vector3(c.x + lv.cell * 0.52, h, c.z + lv.cell * 0.52))

				# 仅在面向通道的边缘生成 2~3 个扰动重叠副块，打破 Minecraft 方块平直感
				if has_adj_walk:
					var sub_boxes = lv.rng.randi_range(2, 3)
					for _s in range(sub_boxes):
						var ox = lv.rng.randf_range(-0.35, 0.35) * lv.cell
						var oz = lv.rng.randf_range(-0.35, 0.35) * lv.cell
						var sw = lv.cell * lv.rng.randf_range(0.5, 0.85)
						var sd = lv.cell * lv.rng.randf_range(0.5, 0.85)
						var sh = h * lv.rng.randf_range(0.55, 1.0)
						rock.box(Vector3(c.x + ox - sw * 0.5, -0.6, c.z + oz - sd * 0.5),
							Vector3(c.x + ox + sw * 0.5, sh, c.z + oz + sd * 0.5))

	lv._commit_boxes(rock)
	lv._commit_boxes(ceil_b)

	# 6. 地面与自然散落碎石（清理足球与轮胎，只刷自然碎石/岩石）
	var fb = lv._b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	lv._commit(Geom.Builder.new(), fb, Geom.Builder.new())

	for i in range(lv.W):
		for j in range(lv.H):
			if lv.grid[i][j]:
				lv.walk_pts.append(lv._cell(i, j))

	var is_tile = bool(lv.get_meta("is_tile", false))
	if not is_tile:
		var natural_rock_models = ["namaqualand_boulder_02", "blend_boulder", "prop_rock-a", "prop_rock-b", "prop_rock-c", "prop_rock-flat"]
		for k in range(int(lv.W * lv.H * 0.05)):
			var p: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
			var pick: String = str(natural_rock_models[lv.rng.randi() % natural_rock_models.size()])
			if ModelsDB.has(pick):
				lv._spawn_model(pick, p)

		# 7. 水与焦油坑（Hands of Tar）
		# 水洼（Chamber 1 区域，水深 0.18m）
		var w_center = lv._cell(chambers[0]["center"].x, chambers[0]["center"].y)
		var water_plane = MeshInstance3D.new()
		var w_pm = PlaneMesh.new()
		w_pm.size = Vector2(chambers[0]["rad"] * lv.cell * 2.2, chambers[0]["rad"] * lv.cell * 2.2)
		water_plane.mesh = w_pm
		water_plane.position = Vector3(w_center.x, 0.18, w_center.z)
		var w_mat = StandardMaterial3D.new()
		w_mat.albedo_color = Color(0.20, 0.35, 0.40, 0.65)
		w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		w_mat.roughness = 0.15
		water_plane.material_override = w_mat
		lv.add_child(water_plane)
		lv.set_meta("water_y", 0.18)

		# 焦油坑 1（Chamber 3 区域，Hands of Tar 95°C）
		var tar_center1 = lv._cell(chambers[2]["center"].x, chambers[2]["center"].y)
		lv._create_tar_pit(tar_center1, 3.2)
		# 焦油坑 2（在随机可走偏远区域）
		var tar_cand: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		if tar_cand.distance_to(w_center) > 15.0 and tar_cand.distance_to(lv._cell(road_i, road_start_j)) > 15.0:
			lv._create_tar_pit(tar_cand, 2.4)

		# 8. 9th Road 哨站设置与路标
		var outpost_pos = lv._cell(road_i, road_start_j + 1)
		var meg_sign = Props.sign("【M.E.G. 第九路哨站 (9th Road)】\n前路约 50 米为测绘安全通道。\n警惕深处焦油坑 (Hands of Tar, 95°C) 与潜伏之物。",
			"【M.E.G. 9th Road Outpost】\n50m mapped passage ahead. Beware hot tar pits.", 2.2)
		meg_sign.position = outpost_pos + Vector3(0.5, 0, 0)
		lv.add_child(meg_sign)

		# 哨站营地遗物与暖光营灯
		var camp_props = ["prop_barrel", "prop_box-large", "prop_tent-canvas-half", "prop_box"]
		for cp in camp_props:
			if ModelsDB.has(cp):
				lv._spawn_model(cp, outpost_pos + Vector3(lv.rng.randf_range(-1.2, 1.2), 0, lv.rng.randf_range(-1.2, 1.2)), true)

		var camp_light = OmniLight3D.new()
		camp_light.light_color = Color(1.0, 0.82, 0.52)
		camp_light.light_energy = 2.8
		camp_light.omni_range = 14.0
		camp_light.position = outpost_pos + Vector3(0, 2.2, 0)
		lv.add_child(camp_light)

		# 9. 洞穴微弱照明：冷色岩缝反光与冷光苔藓
		var light_density = float(lv.def.get("light_chance", 0.08))
		for i in range(1, lv.W - 1):
			for j in range(1, lv.H - 1):
				if lv.grid[i][j] and lv.rng.randf() < light_density:
					var lp = lv._cell(i, j)
					var l = lv._make_light(lp + Vector3(0, ceil_h_map[i][j] - 0.4, 0), false)
					l.light_color = lv.def.get("light_col", Color(0.65, 0.78, 0.95))
					l.light_energy = float(lv.def.get("light_e", 3.2))
					l.omni_range = lv.cell * 2.8

		# 10. 出生点设置在 9th Road 哨站前方
		lv.spawn_cell = outpost_pos + Vector3(0, 0, 2.0)
		lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)
		lv._make_light(lv.spawn_cell + Vector3(0, lv.wall_h - 0.5, 0), true)
	else:
		lv.spawn_cell = lv._cell(road_i, road_start_j + 1)
		lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 山巅（Level 93「The Summit」）
##
## 空间逻辑：**无基孤峰**（珠穆朗玛峰意象）：
## 蜿蜒向上的山脊道路、陡峭积雪斜坡与险峻黑岩壁。强风暴雪呼啸、低能见度，
## 所有实体在此死亡。
## =====================================================================================

static func _gen_mountain(lv) -> void:
	lv._init_grid_open()
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell

	var heights: Array = []
	heights.resize(lv.W + 1)
	for i in range(lv.W + 1):
		var row: Array = []
		row.resize(lv.H + 1)
		row.fill(0.0)
		heights[i] = row

	var ridge_center_x = tw * 0.5
	for i in range(lv.W + 1):
		var x = float(i) * lv.cell
		for j in range(lv.H + 1):
			var z = float(j) * lv.cell
			var ridge_x = ridge_center_x + sin(z * 0.06 + float(lv.rng.seed) * 0.1) * (lv.cell * 2.2)
			var dist_to_ridge = absf(x - ridge_x)
			var base_h = (float(j) / float(lv.H)) * 8.0
			var ridge_h = maxf(0.0, 10.0 - dist_to_ridge * 0.45)
			var rough = sin(x * 0.15) * cos(z * 0.18) * 1.5 + sin((x + z) * 0.08) * 2.0
			heights[i][j] = base_h + ridge_h + rough

	var snow_b = lv._b("floor")
	var rock_b = lv._b("wall")

	for i in range(lv.W):
		for j in range(lv.H):
			var x0 = float(i) * lv.cell
			var x1 = float(i + 1) * lv.cell
			var z0 = float(j) * lv.cell
			var z1 = float(j + 1) * lv.cell

			var p00 = Vector3(x0, heights[i][j], z0)
			var p10 = Vector3(x1, heights[i + 1][j], z0)
			var p11 = Vector3(x1, heights[i + 1][j + 1], z1)
			var p01 = Vector3(x0, heights[i][j + 1], z1)

			var n1 = (p10 - p00).cross(p01 - p00).normalized()
			var n2 = (p01 - p11).cross(p10 - p11).normalized()
			var avg_ny = (n1.y + n2.y) * 0.5

			var target_b: Geom.Builder = snow_b if avg_ny > 0.55 else rock_b
			target_b.triangle(p00, p10, p01, n1)
			target_b.triangle(p10, p11, p01, n2)

			var is_walkable: bool = avg_ny > 0.60 and float(heights[i][j]) >= 1.0
			lv.grid[i][j] = is_walkable
			if is_walkable:
				var center_pt = (p00 + p10 + p11 + p01) * 0.25
				lv.walk_pts.append(center_pt + Vector3(0, 0.2, 0))

	var bed_b = lv._b("floor")
	bed_b.box(Vector3(-10, -3.0, -10), Vector3(tw + 10, 0.0, th + 10), 4 | 8)
	lv._commit(rock_b, snow_b, bed_b)

	for k in range(int(lv.W * lv.H * 0.04)):
		var ri = lv.rng.randi_range(2, lv.W - 3)
		var rj = lv.rng.randi_range(2, lv.H - 3)
		if lv.grid[ri][rj]:
			var bp = lv._cell(ri, rj)
			bp.y = heights[ri][rj]
			if ModelsDB.has("blend_boulder"):
				lv._spawn_model("blend_boulder", bp, true, lv.rng.randf_range(0, TAU))

	var snow = CPUParticles3D.new()
	snow.amount = 450
	snow.lifetime = 3.5
	snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	snow.emission_box_extents = Vector3(tw * 0.55, 12.0, th * 0.55)
	snow.position = Vector3(tw * 0.5, 14.0, th * 0.5)
	snow.direction = Vector3(-1.2, -0.7, 0.3).normalized()
	snow.spread = 18.0
	snow.gravity = Vector3(0, -9.8, 0)
	snow.initial_velocity_min = 14.0
	snow.initial_velocity_max = 24.0
	var snow_mesh = QuadMesh.new()
	snow_mesh.size = Vector2(0.1, 0.1)
	var snow_mat = StandardMaterial3D.new()
	snow_mat.albedo_color = Color(0.92, 0.96, 1.0, 0.85)
	snow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	snow_mesh.material = snow_mat
	snow.mesh = snow_mesh
	lv.add_child(snow)

	var light_step = 3
	for j in range(2, lv.H - 2, light_step):
		var best_i = lv.W / 2
		var max_h = -999.0
		for i in range(1, lv.W - 1):
			if lv.grid[i][j] and heights[i][j] > max_h:
				max_h = heights[i][j]
				best_i = i
		var lp = lv._cell(best_i, j) + Vector3(0, max_h + 1.2, 0)
		var l = lv._make_light(lp, true)
		l.light_color = Color(0.85, 0.93, 1.0)
		l.light_energy = 2.4
		l.omni_range = 14.0

	if lv.walk_pts.is_empty():
		lv.walk_pts.append(Vector3(tw * 0.5, heights[lv.W / 2][2], 2 * lv.cell))

	var spawn_pos = Vector3(tw * 0.5, heights[lv.W / 2][2] + 0.3, 2.5 * lv.cell)
	for wp: Vector3 in lv.walk_pts:
		if wp.z < lv.cell * 4.0:
			spawn_pos = wp + Vector3(0, 0.2, 0)
			break
	lv.spawn_cell = spawn_pos
	lv.player_spawn = spawn_pos

	var sl = lv._make_light(spawn_pos + Vector3(0, 2.0, 0), true)
	sl.light_color = Color(1.0, 0.85, 0.6)
	sl.light_energy = 3.0

## =====================================================================================
## 我亲爱的碎片（Level 404「my dearly fragmented」）
##
## 空间逻辑：**抽象折叠与坏硬盘故障空间**：
## - 平面相交、对折、弯折，空间几何在重压下撕裂
## - 悬浮走廊突然断在半空，断面暴露
## - 房间折叠：地板沿垂直轴折叠变为墙面
## - 过度重复的同一物件（整排密集的椅子、连排老式电视显示器）
## - 几何体穿插二分，未加载的红色方块悬浮
## =====================================================================================

static func _gen_ocean(lv) -> void:
	lv.W = 32
	lv.H = 32
	lv.cell = 4.5
	lv.wall_h = 3.0
	lv._init_grid_open()

	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	var wh = 0.15
	lv.set_meta("water_y", wh)

	# 1. 入口淹水房间 (12m x 12m, y: 0.0 -> 3.0, 内部水深 0.15m)
	var rx0 = 8.0
	var rx1 = 20.0
	var rz0 = 8.0
	var rz1 = 20.0

	var b_room = Geom.Builder.new()
	b_room.mat = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.32, 0.38, 0.40))
	var b_room_floor = Geom.Builder.new()
	b_room_floor.mat = lv._pbr("brushed_concrete_04", 2.0, Color(0.22, 0.26, 0.28))
	var b_room_ceil = Geom.Builder.new()
	b_room_ceil.mat = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.28, 0.32, 0.34))

	# 房间地面 (y = -0.3 .. 0.0) 与天花板 (y = 3.0 .. 3.4)
	b_room_floor.box(Vector3(rx0, -0.3, rz0), Vector3(rx1, 0.0, rz1))
	b_room_ceil.box(Vector3(rx0, 3.0, rz0), Vector3(rx1, 3.4, rz1))

	# 房间三面墙（西、南、东）
	b_room.box(Vector3(rx0 - 0.4, 0.0, rz0 - 0.4), Vector3(rx0, 3.0, rz1 + 0.4))
	b_room.box(Vector3(rx0, 0.0, rz0 - 0.4), Vector3(rx1, 3.0, rz0))
	b_room.box(Vector3(rx1, 0.0, rz0 - 0.4), Vector3(rx1 + 0.4, 3.0, rz1 + 0.4))

	# 北墙：左右两段，中间留下 4 米宽的敞口通往开阔海洋 (x: 12..16 为门洞)
	b_room.box(Vector3(rx0, 0.0, rz1), Vector3(rx0 + 4.0, 3.0, rz1 + 0.4))
	b_room.box(Vector3(rx1 - 4.0, 0.0, rz1), Vector3(rx1, 3.0, rz1 + 0.4))
	b_room.box(Vector3(rx0 + 4.0, 2.5, rz1), Vector3(rx1 - 4.0, 3.0, rz1 + 0.4))

	lv._commit_boxes(b_room)
	lv._commit_boxes(b_room_floor)
	lv._commit_boxes(b_room_ceil)

	# 入口房间内照明与陈设
	lv._make_light(Vector3((rx0 + rx1) * 0.5, 2.7, (rz0 + rz1) * 0.5), false)
	var box_pb = PropBatch.new()
	box_pb.add("prop_crate_wood", Vector3(rx0 + 2.0, 0.0, rz0 + 2.0), 0.3, true)
	box_pb.add("prop_barrel", Vector3(rx0 + 2.2, 0.0, rz0 + 3.2), 0.0, true)
	box_pb.flush(lv)

	# 入口房间内行走点与出生点
	lv.spawn_cell = Vector3((rx0 + rx1) * 0.5, 0.0, (rz0 + rz1) * 0.5)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)
	for ix in range(int(rx0) + 2, int(rx1) - 1, 2):
		for iz in range(int(rz0) + 2, int(rz1) - 1, 2):
			lv._mark_walk(Vector3(float(ix), 0.15, float(iz)))
	lv._mark_walk(Vector3((rx0 + rx1) * 0.5, 0.15, rz1 + 2.0))

	# 2. 开阔大洋海底与深渊 (y = -14.0)
	var b_seabed = Geom.Builder.new()
	b_seabed.mat = Geom.plain_material("ocean_abyss", Color(0.04, 0.06, 0.08), 0.95, 0.0)
	b_seabed.box(Vector3(-10.0, -16.0, -10.0), Vector3(tw + 10.0, -14.0, th + 10.0))
	lv._commit_boxes(b_seabed)

	# 3. 巨型水面生成 (长宽 144m >= 120m)
	lv._make_water(wh)
	lv.def["water_h"] = 0.0

	# 4. 散布 6~10 个露出水面的礁石 / 浮岛 (大小 2~4m, 露出水面 0.3~1.2m)
	var reef_count = lv.rng.randi_range(7, 10)
	var b_reefs = Geom.Builder.new()
	b_reefs.mat = lv._pbr("dirty_tiles", 2.0, Color(0.20, 0.24, 0.26))
	var reef_pb = PropBatch.new()

	for k in range(reef_count):
		var rx = lv.rng.randf_range(25.0, tw - 20.0)
		var rz = lv.rng.randf_range(25.0, th - 20.0)
		var rw = lv.rng.randf_range(2.0, 4.0)
		var rd = lv.rng.randf_range(2.0, 4.0)
		var rh_above = lv.rng.randf_range(0.3, 1.2)
		var top_y = wh + rh_above

		b_reefs.box(Vector3(rx - rw * 0.5, -14.0, rz - rd * 0.5), Vector3(rx + rw * 0.5, top_y, rz + rd * 0.5))
		b_reefs.box(Vector3(rx - rw * 0.7, -14.0, rz - rd * 0.7), Vector3(rx + rw * 0.7, wh - 0.2, rz + rd * 0.7))

		var reef_center = Vector3(rx, top_y, rz)
		lv._mark_walk(reef_center)
		lv._mark_walk(reef_center + Vector3(0.6, 0, 0))
		lv._mark_walk(reef_center + Vector3(-0.6, 0, 0))

		if lv.rng.randf() < 0.4:
			reef_pb.add("prop_crate_wood", reef_center, lv.rng.randf() * TAU, true)

	reef_pb.flush(lv)
	lv._commit_boxes(b_reefs)

	# 5. 水下台阶与出口平台 (为 L8 洞穴与 L9 水下木门提供合理水下承载)
	var b_shelf = Geom.Builder.new()
	b_shelf.mat = lv._pbr("dirty_tiles", 1.5, Color(0.16, 0.20, 0.22))
	var l8_pos = Vector3(tw * 0.75, wh - 3.5, th * 0.7)
	b_shelf.box(l8_pos - Vector3(4.0, 1.0, 4.0), l8_pos + Vector3(4.0, 0.0, 4.0))
	lv._mark_walk(l8_pos + Vector3(0, 0.2, 0))

	var l9_pos = Vector3(tw * 0.35, wh - 0.8, th * 0.8)
	b_shelf.box(l9_pos - Vector3(3.5, 1.0, 3.5), l9_pos + Vector3(3.5, 0.0, 3.5))
	lv._mark_walk(l9_pos + Vector3(0, 0.2, 0))
	lv._commit_boxes(b_shelf)

	# 开阔水域中布撒若干深水巡逻点
	for m in range(20):
		var wx = lv.rng.randf_range(20.0, tw - 20.0)
		var wz = lv.rng.randf_range(20.0, th - 20.0)
		lv._mark_walk(Vector3(wx, wh, wz))

	# 6. 环境天空盒与海洋大雾 (能见度 60~90m)
	if lv.env != null:
		var sky = Sky.new()
		var sm = ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.45, 0.47, 0.50)
		sm.sky_horizon_color = Color(0.28, 0.31, 0.34)
		sm.ground_bottom_color = Color(0.04, 0.07, 0.09)
		sm.ground_horizon_color = Color(0.18, 0.21, 0.24)
		sky.sky_material = sm
		lv.env.background_mode = Environment.BG_SKY
		lv.env.sky = sky
		lv.env.fog_enabled = true
		lv.env.fog_light_color = Color(0.30, 0.34, 0.36)
		lv.env.fog_density = 0.014
		lv.env.fog_depth_begin = 20.0
		lv.env.fog_depth_end = 85.0

## =====================================================================================
## Level 33「The Infinite Mall」无尽商场 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-33）：
##   · 空荡巨大的室内购物中心，店铺林立但货架近乎全空，卷帘门与玻璃门关闭。
##   · 挑高中庭（高达 9m），停在半空的自动扶梯（悬空不动），玻璃护栏与休息椅。
##   · 美食广场桌椅陈列；地下一层/中庭水池偶有发光水母（50%概率微光）。
##   · 层高：普通店铺 4.2m，主走廊 5.0m，挑高中庭 9.0m。
## =====================================================================================

static func _gen_city(lv) -> void:
	var tw = lv.W * lv.cell; var th = lv.H * lv.cell
	# 地面：中央沥青车道 (y = 0.0，按真实尺寸 2m 平铺)
	var fb = lv._b("floor")
	fb.box(Vector3(-2, -0.6, -2), Vector3(tw + 2, 0, th + 2), 4 | 8)
	# 地面比地图矩形四周各多铺 2 米，可行走范围跟着地面走，
	# 免得隐形边界墙停在还看得见路面的地方
	lv.walk_bounds = Rect2(-2.0, -2.0, tw + 4.0, th + 4.0)
	var fmi = fb.build(fb.mat)
	lv.add_child(fmi)
	fmi.add_child(Geom.add_collision(fmi))

	var road_every = 4
	var wall_mat = _city_wall_material(lv)

	# 建筑主体墙面（混凝土清水模版缝）
	var b_wall = Geom.Builder.new()
	b_wall.mat = wall_mat

	# 楼层挑檐线与窗台（每层 15cm 凸起挑檐色带）
	var b_cornice = Geom.Builder.new()
	b_cornice.mat = Geom.plain_material("city_cornice", Color(0.36, 0.37, 0.39), 0.75)

	# 深色反射玻璃窗格（低粗糙度、带金属度反射）
	var b_glass = Geom.Builder.new()
	var glass_mat = StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.06, 0.08, 0.12)
	glass_mat.roughness = 0.08
	glass_mat.metallic = 0.25
	glass_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	glass_mat.metallic_specular = 0.85
	b_glass.mat = glass_mat

	# 底层商铺：金属门框、卷帘门、招牌
	var b_shop = Geom.Builder.new()
	b_shop.mat = Geom.plain_material("shop_metal", Color(0.24, 0.25, 0.27), 0.6, 0.3)

	var b_shutter = Geom.Builder.new()
	b_shutter.mat = Geom.pbr_texture("green_metal_rust", 2.0, Color(0.55, 0.58, 0.60))

	var b_sign = Geom.Builder.new()
	b_sign.mat = Geom.plain_material("shop_sign", Color(0.85, 0.82, 0.72), 0.4, 0.2)

	# 街道设施：人行道（比车道高 15cm）、路缘石、井盖、电线杆
	var b_sidewalk = Geom.Builder.new()
	b_sidewalk.mat = lv._pbr("brushed_concrete_04", 2.0, Color(0.55, 0.55, 0.53))

	var b_curb = Geom.Builder.new()
	b_curb.mat = Geom.plain_material("city_curb", Color(0.62, 0.62, 0.60), 0.85)

	var b_iron = Geom.Builder.new()
	b_iron.mat = Geom.plain_material("city_iron", Color(0.16, 0.16, 0.18), 0.85, 0.1)

	var b_pole = Geom.Builder.new()
	b_pole.mat = Geom.plain_material("utility_pole", Color(0.38, 0.39, 0.40), 0.85)

	var b_lantern = Geom.Builder.new()
	b_lantern.mat = Geom.plain_material("lantern_emissive", Color(0.88, 0.92, 0.98), 0.3, 1.2)

	# L11 城市专属批量 Builder（核心区黑曜石幕墙、中层自发光窗、巷道设施、室内货架、街道车辆）
	var b_obsidian = Geom.Builder.new()
	var b_win_lit = Geom.Builder.new()
	var b_alley_green = Geom.Builder.new()
	var b_alley_grey = Geom.Builder.new()
	var b_alley_brick = Geom.Builder.new()
	var b_shelf = Geom.Builder.new()
	var b_car_black = Geom.Builder.new()
	var b_car_blue = Geom.Builder.new()
	var b_car_grey = Geom.Builder.new()
	var b_car_wheel = Geom.Builder.new()
	var b_car_headlight = Geom.Builder.new()
	var city_built_cells = {}
	var city_shop_rooms: Array = []
	if lv.builder == "city":
		var obs_mat = StandardMaterial3D.new()
		obs_mat.albedo_color = Color(0.04, 0.05, 0.08)
		obs_mat.roughness = 0.06
		obs_mat.metallic = 0.88
		obs_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		obs_mat.metallic_specular = 0.95
		b_obsidian.mat = obs_mat

		var win_lit_mat = StandardMaterial3D.new()
		win_lit_mat.albedo_color = Color(1.0, 0.92, 0.72)
		win_lit_mat.roughness = 0.25
		win_lit_mat.emission_enabled = true
		win_lit_mat.emission = Color(1.0, 0.88, 0.60)
		win_lit_mat.emission_energy_multiplier = 1.8
		b_win_lit.mat = win_lit_mat

		var dg_mat = StandardMaterial3D.new()
		dg_mat.albedo_color = Color(0.10, 0.25, 0.14)
		dg_mat.roughness = 0.65
		dg_mat.metallic = 0.25
		b_alley_green.mat = dg_mat

		var dgr_mat = StandardMaterial3D.new()
		dgr_mat.albedo_color = Color(0.20, 0.22, 0.24)
		dgr_mat.roughness = 0.65
		dgr_mat.metallic = 0.30
		b_alley_grey.mat = dgr_mat

		var brick_mat = StandardMaterial3D.new()
		brick_mat.albedo_color = Color(0.46, 0.23, 0.19)
		brick_mat.roughness = 0.90
		b_alley_brick.mat = brick_mat

		var shelf_mat = StandardMaterial3D.new()
		shelf_mat.albedo_color = Color(0.32, 0.34, 0.37)
		shelf_mat.roughness = 0.55
		shelf_mat.metallic = 0.35
		b_shelf.mat = shelf_mat

		var car_blk_mat = StandardMaterial3D.new()
		car_blk_mat.albedo_color = Color(0.05, 0.05, 0.06)
		car_blk_mat.roughness = 0.24
		car_blk_mat.metallic = 0.65
		b_car_black.mat = car_blk_mat

		var car_blu_mat = StandardMaterial3D.new()
		car_blu_mat.albedo_color = Color(0.06, 0.11, 0.24)
		car_blu_mat.roughness = 0.24
		car_blu_mat.metallic = 0.65
		b_car_blue.mat = car_blu_mat

		var car_gry_mat = StandardMaterial3D.new()
		car_gry_mat.albedo_color = Color(0.18, 0.20, 0.22)
		car_gry_mat.roughness = 0.28
		car_gry_mat.metallic = 0.58
		b_car_grey.mat = car_gry_mat

		var wheel_mat = StandardMaterial3D.new()
		wheel_mat.albedo_color = Color(0.08, 0.08, 0.09)
		wheel_mat.roughness = 0.90
		b_car_wheel.mat = wheel_mat

		var hl_mat = StandardMaterial3D.new()
		hl_mat.albedo_color = Color(1.0, 0.96, 0.82)
		hl_mat.roughness = 0.20
		hl_mat.emission_enabled = true
		hl_mat.emission = Color(1.0, 0.94, 0.76)
		hl_mat.emission_energy_multiplier = 2.4
		b_car_headlight.mat = hl_mat

	var suburb_state = {}
	if lv.builder == "suburb":
		suburb_state = _suburb_init_builders(lv, b_wall, b_pole, b_iron)

	# -------------------- 1. 建筑地块与立面生成 --------------------
	for bi in range(int(ceil(lv.W / float(road_every)))):
		for bj in range(int(ceil(lv.H / float(road_every)))):
			var bx = bi * road_every
			var bz = bj * road_every
			for ci in range(road_every - 1):
				for cj in range(road_every - 1):
					var gx = bx + ci + 1
					var gz = bz + cj + 1
					if gx >= lv.W or gz >= lv.H:
						continue
					if lv.rng.randf() > float(lv.def.get("density", 0.62)):
						continue
					var c = lv._cell(gx, gz)

					if lv.builder == "city":
						_city_build_building_at(lv, 
							gx, gz, ci, cj, c, tw, th,
							b_wall, b_obsidian, b_cornice, b_glass, b_win_lit,
							b_shop, b_shutter, b_sign,
							city_built_cells, city_shop_rooms
						)

					elif lv.builder == "toon":
						b_wall.base_col = Color(0.65, 0.5 + lv.rng.randf() * 0.3, 0.35) * lv.rng.randf_range(0.8, 1.2)
						b_wall.box(c + Vector3(-lv.cell*0.42, 0, -lv.cell*0.42), c + Vector3(lv.cell*0.42, lv.wall_h + lv.rng.randf() * 0.5, lv.cell*0.42))
						b_wall.triangle(c + Vector3(-lv.cell*0.42, lv.wall_h + 0.5, -lv.cell*0.42), c + Vector3(lv.cell*0.42, lv.wall_h + 0.5, -lv.cell*0.42), c + Vector3(0, lv.wall_h + 1.1, -lv.cell*0.42), Vector3(0, 0, -1))
						b_wall.triangle(c + Vector3(-lv.cell*0.42, lv.wall_h + 0.5, lv.cell*0.42), c + Vector3(0, lv.wall_h + 1.1, lv.cell*0.42), c + Vector3(lv.cell*0.42, lv.wall_h + 0.5, lv.cell*0.42), Vector3(0, 0, 1))
					else:  # suburb 小房
						_suburb_build_house_at(lv, 
							gx, gz, ci, cj, c,
							b_wall, b_cornice, b_shutter, b_sign, b_sidewalk, b_pole, b_iron,
							suburb_state
						)

	# -------------------- 2. 街道基础设施：人行道、路缘石、井盖、电线杆 --------------------
	if lv.builder == "city":
		# 南北向道路（X 恒定）人行道与路缘石
		for i in range(0, lv.W, road_every):
			var rx = lv._cell(i, 0).x
			# 西侧人行道 (高 15cm)
			b_sidewalk.box(Vector3(rx - lv.cell*0.5, 0, 0), Vector3(rx - 1.65, 0.15, th))
			b_curb.box(Vector3(rx - 1.65, 0, 0), Vector3(rx - 1.50, 0.15, th))
			# 东侧人行道 (高 15cm)
			b_sidewalk.box(Vector3(rx + 1.65, 0, 0), Vector3(rx + lv.cell*0.5, 0.15, th))
			b_curb.box(Vector3(rx + 1.50, 0, 0), Vector3(rx + 1.65, 0.15, th))

			# 沿人行道布置电线杆 (每 16 米一根)
			for pz in range(4, int(th - 4.0), 16):
				var px = rx - 1.85
				# 杆身 6.5m
				b_pole.box(Vector3(px - 0.10, 0, float(pz) - 0.10), Vector3(px + 0.10, 6.5, float(pz) + 0.10))
				# 横担横木
				b_pole.box(Vector3(px - 0.80, 5.8, float(pz) - 0.05), Vector3(px + 0.80, 5.92, float(pz) + 0.05))
				# 绝缘子
				for ins_x in [-0.6, 0.0, 0.6]:
					b_iron.box(Vector3(px + ins_x - 0.04, 5.92, float(pz) - 0.04), Vector3(px + ins_x + 0.04, 6.10, float(pz) + 0.04))

		# 东西向道路（Z 恒定）人行道与路缘石
		for j in range(0, lv.H, road_every):
			var rz = lv._cell(0, j).z
			b_sidewalk.box(Vector3(0, 0, rz - lv.cell*0.5), Vector3(tw, 0.15, rz - 1.65))
			b_curb.box(Vector3(0, 0, rz - 1.65), Vector3(tw, 0.15, rz - 1.50))
			b_sidewalk.box(Vector3(0, 0, rz + 1.65), Vector3(tw, 0.15, rz + lv.cell*0.5))
			b_curb.box(Vector3(0, 0, rz + 1.50), Vector3(tw, 0.15, rz + 1.65))

			# 交通指示标牌
			for px in range(10, int(tw - 10.0), 24):
				var p_pos = Vector3(float(px), 0.15, rz + 1.85)
				b_pole.box(p_pos - Vector3(0.03, 0, 0.03), p_pos + Vector3(0.03, 2.4, 0.03))
				b_iron.box(p_pos + Vector3(-0.35, 1.8, -0.01), p_pos + Vector3(0.35, 2.3, 0.01))

		# 路口铸铁井盖
		for i in range(0, lv.W, road_every):
			for j in range(0, lv.H, road_every):
				var c_int = lv._cell(i, j)
				b_iron.box(c_int - Vector3(0.42, 0, 0.42), c_int + Vector3(0.42, 0.02, 0.42))

		# 补密核心区摩天楼、生成巷道细节、室内货架与补货、街道车辆、地铁口
		_city_fill_core_zone(lv, 
			road_every, tw, th,
			b_wall, b_obsidian, b_cornice, b_glass, b_win_lit,
			b_shop, b_shutter, b_sign,
			city_built_cells, city_shop_rooms
		)
		_city_build_alleys(lv, 
			road_every, tw, th,
			city_built_cells, b_alley_green, b_alley_grey, b_alley_brick, b_iron
		)
		_city_build_shop_interiors(lv, 
			road_every, tw, th,
			city_built_cells, city_shop_rooms, b_wall, b_shelf, b_win_lit
		)
		_city_build_cars(lv, 
			road_every, tw, th,
			b_car_black, b_car_blue, b_car_grey, b_car_wheel, b_car_headlight
		)
		_city_build_subway(lv, tw, th, b_sidewalk, b_curb, b_iron)

	if lv.builder == "suburb":
		_suburb_build_environment(lv, 
			road_every, tw, th,
			b_sidewalk, b_curb, b_pole, b_iron,
			suburb_state
		)

	# -------------------- 3. 路灯点位与可走点 --------------------
	for i in range(0, lv.W, road_every):
		for j in range(lv.H):
			var c = lv._cell(i, j)
			lv.walk_pts.append(c + Vector3(0, 0.2, 0))
			if lv.builder in ["city", "suburb"] and lv.rng.randf() < float(lv.def.get("light_chance", 0.85)):
				var p = c + Vector3(1.8, 0, 0)
				# 统一合并路灯立柱与悬挑横臂到 b_pole，发光罩到 b_lantern
				b_pole.box(p + Vector3(-0.06, 0, -0.06), p + Vector3(0.06, 5.0, 0.06))
				b_pole.box(p + Vector3(-0.75, 4.86, -0.04), p + Vector3(0.05, 4.94, 0.04))
				b_lantern.box(p + Vector3(-0.825, 4.73, -0.125), p + Vector3(-0.475, 4.87, 0.125))
				var l = OmniLight3D.new()
				l.position = p + Vector3(-0.65, 4.7, 0)
				l.light_color = lv.def.get("light_col", Color(0.9, 0.85, 0.7))
				l.light_energy = float(lv.def.get("light_e", 3.8))
				l.omni_range = lv.cell * 3.2
				l.shadow_enabled = false
				lv.add_child(l)
				lv.lights_all.append(l)
	for j2 in range(0, lv.H, road_every):
		for i2 in range(1, lv.W):
			lv.walk_pts.append(lv._cell(i2, j2) + Vector3(0, 0.2, 0))

	# 提交几何构件到场景树（合并渲染批次）
	var wmi = b_wall.build(b_wall.mat)
	lv.add_child(wmi)
	wmi.add_child(Geom.add_collision(wmi))

	if not b_cornice.is_empty():
		lv.add_child(b_cornice.build(b_cornice.mat))
	if not b_glass.is_empty():
		lv.add_child(b_glass.build(b_glass.mat))
	if not b_shop.is_empty():
		lv.add_child(b_shop.build(b_shop.mat))
	if not b_shutter.is_empty():
		lv.add_child(b_shutter.build(b_shutter.mat))
	if not b_sign.is_empty():
		lv.add_child(b_sign.build(b_sign.mat))
	if not b_sidewalk.is_empty():
		var swmi = b_sidewalk.build(b_sidewalk.mat)
		lv.add_child(swmi)
		swmi.add_child(Geom.add_collision(swmi))
	if not b_curb.is_empty():
		lv.add_child(b_curb.build(b_curb.mat))
	if not b_iron.is_empty():
		lv.add_child(b_iron.build(b_iron.mat))
	if not b_pole.is_empty():
		lv.add_child(b_pole.build(b_pole.mat))
	if not b_lantern.is_empty():
		lv.add_child(b_lantern.build(b_lantern.mat))
	lv.spawn_cell = lv._cell(0, 0)
	lv.main_axis = Vector3.FORWARD

	# 合成 Level 9 街牌
	if lv.builder == "suburb":
		for k in range(1, 10):
			var c3 = lv._cell(0, min(lv.H - 1, k * (lv.H / 10)))
			var s = Props.sign("→ 城区 " + str(200 - k * 18) + " mi", "→ City " + str(200 - k * 18) + " mi", 2.3)
			s.position = c3 + Vector3(0, 0, 0)
			lv.add_child(s)
		for n2 in range(6):
			var w2: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
			var we = Props.window_entity()
			we.position = w2 + Vector3(lv.rng.randf_range(-2, 2), 1.4, lv.rng.randf_range(-2, 2))
			lv.add_child(we)
		_suburb_commit_builders(lv, suburb_state)
	if lv.builder == "city":
		lv._commit_boxes(b_obsidian)
		if not b_win_lit.is_empty():
			lv.add_child(b_win_lit.build(b_win_lit.mat))
		lv._commit_boxes(b_alley_green)
		lv._commit_boxes(b_alley_grey)
		lv._commit_boxes(b_alley_brick)
		lv._commit_boxes(b_shelf)
		lv._commit_boxes(b_car_black)
		lv._commit_boxes(b_car_blue)
		lv._commit_boxes(b_car_grey)
		lv._commit_boxes(b_car_wheel)
		if not b_car_headlight.is_empty():
			lv.add_child(b_car_headlight.build(b_car_headlight.mat))
		# 商店交互货架（摆在可进入商铺室内）
		var n_shop_shelves = mini(8, city_shop_rooms.size())
		for n2 in range(n_shop_shelves):
			var rm: Dictionary = city_shop_rooms[n2]
			var rc: Vector3 = rm.get("center", Vector3.ZERO)
			var sh = Props.shelf()
			sh.position = Vector3(rc.x, 0.02, rc.z - float(rm.get("half_d", 1.8)) + 0.55)
			lv.add_child(sh)
	if lv.builder == "toon":
		var wt = Props.passage("tower", "", {"w": 2.0, "h": 2.6})
		wt.position = lv._cell(lv.W / 2, lv.H / 2) + Vector3(2, 0, 2)
		wt.set_meta("almond_tower", true)
		lv.add_child(wt)

static func _city_wall_material(lv) -> Material:
	var id = str(lv.def.get("id", ""))
	if lv.builder == "city":
		return lv._pbr("concrete_slab_wall_02", 2.0, lv.def.get("col_wall", Color(0.48, 0.49, 0.50)))
	if lv.builder == "toon":
		return Geom.plain_material("citytoon", Color(1, 1, 1), 1.0)
	return lv._pbr("beige_wall_001", 2.0, Color(0.5, 0.45, 0.4))

## 按离地图中心的距离计算楼高与分区（0=核心区 40~60m，1=中层带 15~25m，2=外围带 6~10m）

static func _city_calc_height(lv, c: Vector3, tw: float, th: float) -> Array:
	var center = Vector2(tw * 0.5, th * 0.5)
	var radius = minf(tw, th) * 0.5
	var dist = Vector2(c.x, c.z).distance_to(center)
	var r = dist / maxf(radius, 1.0)
	if r < 1.0 / 3.0:
		var t = r / (1.0 / 3.0)
		var bh = clampf(lerpf(58.0, 42.0, t) + lv.rng.randf_range(-3.5, 3.5), 40.0, 60.0)
		return [bh, 0]
	elif r <= 2.0 / 3.0:
		var t = (r - 1.0 / 3.0) / (1.0 / 3.0)
		var bh = clampf(lerpf(24.0, 16.0, t) + lv.rng.randf_range(-2.0, 2.0), 15.0, 25.0)
		return [bh, 1]
	else:
		var t = clampf((r - 2.0 / 3.0) / (1.0 / 3.0), 0.0, 1.0)
		var bh = clampf(lerpf(9.5, 6.5, t) + lv.rng.randf_range(-0.8, 0.8), 6.0, 10.0)
		return [bh, 2]

## 生成单栋城市建筑（占地 cell*0.72 留出 1.5m 巷道；四面墙 + 顶，底层留门洞）

static func _city_build_building_at(lv, gx: int, gz: int, ci: int, cj: int, c: Vector3, tw: float, th: float,
	b_wall: Geom.Builder, b_obsidian: Geom.Builder, b_cornice: Geom.Builder,
	b_glass: Geom.Builder, b_win_lit: Geom.Builder,
	b_shop: Geom.Builder, b_shutter: Geom.Builder, b_sign: Geom.Builder,
	city_built_cells: Dictionary, city_shop_rooms: Array) -> void:
	var key = "%d,%d" % [gx, gz]
	if city_built_cells.has(key):
		return
	var bw = lv.cell * 0.72
	var bd = lv.cell * 0.72
	var x0 = c.x - bw * 0.5
	var x1 = c.x + bw * 0.5
	var z0 = c.z - bd * 0.5
	var z1 = c.z + bd * 0.5
	var floor_h = 3.0
	var h_info = _city_calc_height(lv, c, tw, th)
	var bh: float = float(h_info[0])
	var zone_idx: int = int(h_info[1])
	var floors = maxi(2, int(bh / floor_h))

	# 核心区使用黑曜石镜面幕墙，其余使用混凝土墙面
	var b_main: Geom.Builder = b_obsidian if zone_idx == 0 else b_wall
	var along_street = (ci == 0 or ci == 2 or cj == 0 or cj == 2)
	var is_open_shop = along_street and (lv.rng.randf() < 0.62)

	# 建筑结构：四面墙 + 一层顶棚 + 屋顶，底层 +Z 侧留门洞（不再用实心方块）
	var wt = 0.16
	var door_half = 0.82
	var door_h = 2.20
	# 一层三面实墙（-Z、-X、+X）
	b_main.box(Vector3(x0, 0.0, z0), Vector3(x1, floor_h, z0 + wt))
	b_main.box(Vector3(x0, 0.0, z0 + wt), Vector3(x0 + wt, floor_h, z1 - wt))
	b_main.box(Vector3(x1 - wt, 0.0, z0 + wt), Vector3(x1, floor_h, z1 - wt))
	# 一层正面墙（+Z）左右门垛与门楣，中间留出 1.64m x 2.20m 门洞
	b_main.box(Vector3(x0, 0.0, z1 - wt), Vector3(c.x - door_half, floor_h, z1))
	b_main.box(Vector3(c.x + door_half, 0.0, z1 - wt), Vector3(x1, floor_h, z1))
	b_main.box(Vector3(c.x - door_half, door_h, z1 - wt), Vector3(c.x + door_half, floor_h, z1))
	# 一层室内顶板与建筑总屋顶
	b_main.box(Vector3(x0, floor_h - 0.12, z0), Vector3(x1, floor_h, z1))
	b_main.box(Vector3(x0, bh - 0.20, z0), Vector3(x1, bh, z1))
	# 二层及以上四面外墙
	b_main.box(Vector3(x0, floor_h, z0), Vector3(x1, bh, z0 + wt))
	b_main.box(Vector3(x0, floor_h, z1 - wt), Vector3(x1, bh, z1))
	b_main.box(Vector3(x0, floor_h, z0 + wt), Vector3(x0 + wt, bh, z1 - wt))
	b_main.box(Vector3(x1 - wt, floor_h, z0 + wt), Vector3(x1, bh, z1 - wt))

	# 楼层挑檐线（每层之间 15cm 挑檐，向外挑出 10cm）
	for f in range(1, floors + 1):
		var fy = float(f) * floor_h
		b_cornice.box(Vector3(x0 - 0.10, fy - 0.15, z0 - 0.10), Vector3(x1 + 0.10, fy, z1 + 0.10))

	# 窗格切分：中层带写字楼透出零星自发光灯窗，核心区密集深色镜面幕墙窗
	var win_w = 1.08
	var win_h = 1.55
	var lit_prob = 0.24 if zone_idx == 1 else (0.07 if zone_idx == 0 else 0.04)
	for f in range(1, floors):
		var floor_base_y = float(f) * floor_h
		var win_y = floor_base_y + 0.85
		for off: float in [-1.05, 1.05]:
			var wx: float = c.x + off
			var wz: float = c.z + off
			var wb_zp: Geom.Builder = b_win_lit if lv.rng.randf() < lit_prob else b_glass
			var wb_zn: Geom.Builder = b_win_lit if lv.rng.randf() < lit_prob else b_glass
			var wb_xp: Geom.Builder = b_win_lit if lv.rng.randf() < lit_prob else b_glass
			var wb_xn: Geom.Builder = b_win_lit if lv.rng.randf() < lit_prob else b_glass
			# +Z 立面窗
			wb_zp.box(Vector3(wx - win_w * 0.5, win_y, z1 - 0.03), Vector3(wx + win_w * 0.5, win_y + win_h, z1 + 0.03))
			b_cornice.box(Vector3(wx - win_w * 0.5 - 0.06, win_y - 0.10, z1 - 0.05), Vector3(wx + win_w * 0.5 + 0.06, win_y, z1 + 0.10))
			# -Z 立面窗
			wb_zn.box(Vector3(wx - win_w * 0.5, win_y, z0 - 0.03), Vector3(wx + win_w * 0.5, win_y + win_h, z0 + 0.03))
			b_cornice.box(Vector3(wx - win_w * 0.5 - 0.06, win_y - 0.10, z0 - 0.10), Vector3(wx + win_w * 0.5 + 0.06, win_y, z0 + 0.05))
			# +X 立面窗
			wb_xp.box(Vector3(x1 - 0.03, win_y, wz - win_w * 0.5), Vector3(x1 + 0.03, win_y + win_h, wz + win_w * 0.5))
			b_cornice.box(Vector3(x1 - 0.05, win_y - 0.10, wz - win_w * 0.5 - 0.06), Vector3(x1 + 0.10, win_y, wz + win_w * 0.5 + 0.06))
			# -X 立面窗
			wb_xn.box(Vector3(x0 - 0.03, win_y, wz - win_w * 0.5), Vector3(x0 + 0.03, win_y + win_h, wz + win_w * 0.5))
			b_cornice.box(Vector3(x0 - 0.10, win_y - 0.10, wz - win_w * 0.5 - 0.06), Vector3(x0 + 0.05, win_y, wz + win_w * 0.5 + 0.06))

	# 底层商铺招牌 (y = 2.25 ~ 2.85)
	b_sign.box(Vector3(c.x - 1.72, 2.25, z1 + 0.02), Vector3(c.x + 1.72, 2.85, z1 + 0.14))
	b_shop.box(Vector3(c.x - 1.78, 2.20, z1 + 0.01), Vector3(c.x + 1.78, 2.90, z1 + 0.03))

	if not is_open_shop:
		# 卷帘门闭合商铺/仓库
		b_shutter.box(Vector3(c.x - door_half, 0.0, z1 - 0.08), Vector3(c.x + door_half, door_h, z1 + 0.04))
		b_shop.box(Vector3(c.x - door_half - 0.08, 0.0, z1), Vector3(c.x - door_half, door_h + 0.02, z1 + 0.05))
		b_shop.box(Vector3(c.x + door_half, 0.0, z1), Vector3(c.x + door_half + 0.08, door_h + 0.02, z1 + 0.05))
	else:
		# 敞开可进入的沿街底层商铺：两侧玻璃门扇敞开，中间留出通畅门洞
		b_glass.box(Vector3(c.x - 1.55, 0.10, z1 - 0.02), Vector3(c.x - door_half, 2.15, z1 + 0.03))
		b_glass.box(Vector3(c.x + door_half, 0.10, z1 - 0.02), Vector3(c.x + 1.55, 2.15, z1 + 0.03))
		b_shop.box(Vector3(c.x - door_half - 0.06, 0.0, z1 - wt), Vector3(c.x - door_half, door_h, z1 + 0.05))
		b_shop.box(Vector3(c.x + door_half, 0.0, z1 - wt), Vector3(c.x + door_half + 0.06, door_h, z1 + 0.05))
		b_win_lit.box(Vector3(c.x - 0.6, floor_h - 0.16, c.z - 0.6), Vector3(c.x + 0.6, floor_h - 0.12, c.z + 0.6))
		city_shop_rooms.append({
			"center": Vector3(c.x, 0.0, c.z),
			"half_w": bw * 0.5 - wt,
			"half_d": bd * 0.5 - wt,
			"is_6x6": false
		})

	city_built_cells[key] = {
		"gx": gx, "gz": gz, "ci": ci, "cj": cj,
		"c": c, "bh": bh, "zone": zone_idx,
		"x0": x0, "x1": x1, "z0": z0, "z1": z1,
		"open": is_open_shop
	}

## 核心区（距离中心 < 1/3 半径）补密：确保中央商务区超高层黑曜石摩天楼密集林立

static func _city_fill_core_zone(lv, road_every: int, tw: float, th: float,
	b_wall: Geom.Builder, b_obsidian: Geom.Builder, b_cornice: Geom.Builder,
	b_glass: Geom.Builder, b_win_lit: Geom.Builder,
	b_shop: Geom.Builder, b_shutter: Geom.Builder, b_sign: Geom.Builder,
	city_built_cells: Dictionary, city_shop_rooms: Array) -> void:
	var center = Vector2(tw * 0.5, th * 0.5)
	var core_r = minf(tw, th) * 0.5 / 3.0
	for bi in range(int(ceil(lv.W / float(road_every)))):
		for bj in range(int(ceil(lv.H / float(road_every)))):
			var bx = bi * road_every
			var bz = bj * road_every
			for ci in range(road_every - 1):
				for cj in range(road_every - 1):
					var gx = bx + ci + 1
					var gz = bz + cj + 1
					if gx >= lv.W or gz >= lv.H:
						continue
					var key = "%d,%d" % [gx, gz]
					if city_built_cells.has(key):
						continue
					var c = lv._cell(gx, gz)
					if Vector2(c.x, c.z).distance_to(center) < core_r and lv.rng.randf() < 0.88:
						_city_build_building_at(lv, 
							gx, gz, ci, cj, c, tw, th,
							b_wall, b_obsidian, b_cornice, b_glass, b_win_lit,
							b_shop, b_shutter, b_sign,
							city_built_cells, city_shop_rooms
						)

## 巷道细节：约 1.5m 巷子内的深绿/深灰垃圾箱（BoxMesh）、墙面消防梯（双竖杆+横档）、尽头砖墙死路

static func _city_build_alleys(lv, road_every: int, _tw: float, _th: float,
	city_built_cells: Dictionary,
	b_alley_green: Geom.Builder, b_alley_grey: Geom.Builder,
	b_alley_brick: Geom.Builder, b_iron: Geom.Builder) -> void:
	var dump_mesh = BoxMesh.new()
	dump_mesh.size = Vector3(0.68, 0.90, 1.22)
	var dump_count = 0

	for key in city_built_cells.keys():
		var info: Dictionary = city_built_cells[key]
		var gx: int = int(info["gx"])
		var gz: int = int(info["gz"])
		var ci: int = int(info["ci"])
		var cj: int = int(info["cj"])
		var c: Vector3 = info["c"]
		var bh: float = float(info["bh"])
		var x0: float = float(info["x0"])
		var x1: float = float(info["x1"])
		var z0: float = float(info["z0"])
		var z1: float = float(info["z1"])

		# 1. 墙面消防梯（两根竖杆 + 一排横档，挂在朝向巷道的侧面墙上）
		if lv.rng.randf() < 0.42:
			var side_sign = -1.0 if (ci > 0) else 1.0
			var wall_x = x0 if side_sign < 0.0 else x1
			var rail_x = wall_x + side_sign * 0.16
			var lad_y0 = 1.35
			var lad_y1 = minf(bh - 0.6, 18.0)
			if lad_y1 > lad_y0 + 1.5:
				var rail_z0 = c.z - 0.28
				var rail_z1 = c.z + 0.28
				# 两根竖杆
				b_iron.box(Vector3(rail_x - 0.025, lad_y0, rail_z0 - 0.025), Vector3(rail_x + 0.025, lad_y1, rail_z0 + 0.025))
				b_iron.box(Vector3(rail_x - 0.025, lad_y0, rail_z1 - 0.025), Vector3(rail_x + 0.025, lad_y1, rail_z1 + 0.025))
				# 固定在墙体上的锚固支架
				b_iron.box(Vector3(minf(wall_x, rail_x), lad_y0 + 0.2, rail_z0 - 0.02), Vector3(maxf(wall_x, rail_x), lad_y0 + 0.26, rail_z1 + 0.02))
				b_iron.box(Vector3(minf(wall_x, rail_x), lad_y1 - 0.2, rail_z0 - 0.02), Vector3(maxf(wall_x, rail_x), lad_y1 - 0.14, rail_z1 + 0.02))
				# 一排横档（每隔 0.35m 一级）
				var ry = lad_y0 + 0.20
				while ry < lad_y1 - 0.10:
					b_iron.box(Vector3(rail_x - 0.02, ry - 0.02, rail_z0), Vector3(rail_x + 0.02, ry + 0.02, rail_z1))
					ry += 0.35

		# 2. 相邻建筑之间的 ~1.5m 巷道：垃圾箱与砖墙死路
		if ci < road_every - 2:
			var right_key = "%d,%d" % [gx + 1, gz]
			var alley_cx = c.x + lv.cell * 0.5
			lv.walk_pts.append(Vector3(alley_cx, 0.2, c.z))
			if city_built_cells.has(right_key):
				var r_info: Dictionary = city_built_cells[right_key]
				var rx0: float = float(r_info["x0"])
				# 巷子尽头偶尔是一堵砖墙（死路）
				if (cj == 0 or cj == road_every - 2) and lv.rng.randf() < 0.30:
					var wall_z = z0 + 0.14 if cj == 0 else z1 - 0.14
					b_alley_brick.box(Vector3(x1, 0.0, wall_z - 0.12), Vector3(rx0, 2.65, wall_z + 0.12))
				# 巷子里放垃圾箱（BoxMesh，深绿/深灰）
				elif lv.rng.randf() < 0.45:
					var d_pos = Vector3(x1 + 0.38, 0.45, c.z + lv.rng.randf_range(-0.6, 0.6))
					var is_green = lv.rng.randf() < 0.5
					var d_builder: Geom.Builder = b_alley_green if is_green else b_alley_grey
					d_builder.box(d_pos - Vector3(0.34, 0.45, 0.61), d_pos + Vector3(0.34, 0.45, 0.61))
					if dump_count < 18:
						var d_mi = MeshInstance3D.new()
						d_mi.mesh = dump_mesh
						d_mi.material_override = d_builder.mat
						d_mi.position = d_pos
						lv.add_child(d_mi)
						dump_count += 1

		if cj < road_every - 2:
			var back_key = "%d,%d" % [gx, gz + 1]
			var alley_cz = c.z + lv.cell * 0.5
			lv.walk_pts.append(Vector3(c.x, 0.2, alley_cz))
			if city_built_cells.has(back_key):
				var b_info: Dictionary = city_built_cells[back_key]
				var bz0: float = float(b_info["z0"])
				if (ci == 0 or ci == road_every - 2) and lv.rng.randf() < 0.25:
					var wall_x2 = x0 + 0.14 if ci == 0 else x1 - 0.14
					b_alley_brick.box(Vector3(wall_x2 - 0.12, 0.0, z1), Vector3(wall_x2 + 0.12, 2.65, bz0))

## 可进入的商铺室内：6x6 小房间 + 沿街商铺内摆 2~3 排货架（BoxMesh + 碰撞体）与远距（>25m）补货机制

static func _city_build_shop_interiors(lv, road_every: int, _tw: float, _th: float,
	city_built_cells: Dictionary, city_shop_rooms: Array,
	b_wall: Geom.Builder, b_shelf: Geom.Builder, b_win_lit: Geom.Builder) -> void:
	# 在空置的街角地块建造标准 6x6m 独立便利店小房间（只有四面墙 + 顶，底层留门洞）
	var built_6x6 = 0
	for bi in range(int(ceil(lv.W / float(road_every)))):
		for bj in range(int(ceil(lv.H / float(road_every)))):
			if built_6x6 >= 6:
				break
			var gx = bi * road_every + 1
			var gz = bj * road_every + 2
			if gx + 1 >= lv.W or gz + 1 >= lv.H:
				continue
			var k00 = "%d,%d" % [gx, gz]
			var k10 = "%d,%d" % [gx + 1, gz]
			var k01 = "%d,%d" % [gx, gz + 1]
			var k11 = "%d,%d" % [gx + 1, gz + 1]
			if not city_built_cells.has(k00) and not city_built_cells.has(k10) and not city_built_cells.has(k01) and not city_built_cells.has(k11):
				var rc = (lv._cell(gx, gz) + lv._cell(gx + 1, gz + 1)) * 0.5
				var rx0 = rc.x - 3.0
				var rx1 = rc.x + 3.0
				var rz0 = rc.z - 3.0
				var rz1 = rc.z + 3.0
				var rh = 3.2
				var wt = 0.18
				var dh = 2.25
				var dw_half = 0.90
				# 6x6 小房间：四面墙 + 顶，+Z 侧留门洞
				b_wall.box(Vector3(rx0, 0.0, rz0), Vector3(rx1, rh, rz0 + wt))
				b_wall.box(Vector3(rx0, 0.0, rz0 + wt), Vector3(rx0 + wt, rh, rz1 - wt))
				b_wall.box(Vector3(rx1 - wt, 0.0, rz0 + wt), Vector3(rx1, rh, rz1 - wt))
				b_wall.box(Vector3(rx0, 0.0, rz1 - wt), Vector3(rc.x - dw_half, rh, rz1))
				b_wall.box(Vector3(rc.x + dw_half, 0.0, rz1 - wt), Vector3(rx1, rh, rz1))
				b_wall.box(Vector3(rc.x - dw_half, dh, rz1 - wt), Vector3(rc.x + dw_half, rh, rz1))
				b_wall.box(Vector3(rx0, rh - 0.18, rz0), Vector3(rx1, rh, rz1))
				b_win_lit.box(Vector3(rc.x - 1.0, rh - 0.22, rc.z - 1.0), Vector3(rc.x + 1.0, rh - 0.18, rc.z + 1.0))
				city_shop_rooms.insert(0, {
					"center": Vector3(rc.x, 0.0, rc.z),
					"half_w": 3.0 - wt,
					"half_d": 3.0 - wt,
					"is_6x6": true
				})
				built_6x6 += 1

	var shelf_box_6x6 = BoxMesh.new()
	shelf_box_6x6.size = Vector3(2.4, 1.65, 0.42)
	var shelf_box_std = BoxMesh.new()
	shelf_box_std.size = Vector3(1.5, 1.60, 0.36)
	var shelf_slots: Array = []
	var mesh_node_budget = 36

	for idx in range(city_shop_rooms.size()):
		var rm: Dictionary = city_shop_rooms[idx]
		var rc: Vector3 = rm["center"]
		var is_6x6: bool = bool(rm.get("is_6x6", false))
		lv.walk_pts.append(rc + Vector3(0.0, 0.2, 0.0))

		# 室内摆放 2~3 排货架（BoxMesh + b_shelf 碰撞体）
		var rows = 3 if is_6x6 else lv.rng.randi_range(2, 3)
		var sw = 2.4 if is_6x6 else 1.5
		var sd = 0.42 if is_6x6 else 0.36
		var sh_h = 1.65 if is_6x6 else 1.60
		var z_span = 1.65 if is_6x6 else 1.05

		for r_idx in range(rows):
			var t_row = float(r_idx) / float(maxi(1, rows - 1)) - 0.5
			var sz = rc.z - 0.25 + t_row * z_span * 1.4
			var s_pos = Vector3(rc.x, 0.0, sz)
			# 分层货架层板与立柱加入 b_shelf（统一生成碰撞体）
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 0.0, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, 0.12, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 0.72, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, 0.82, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 1.42, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, sh_h, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 0.0, sz - sd * 0.5), Vector3(s_pos.x - sw * 0.5 + 0.08, sh_h, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x + sw * 0.5 - 0.08, 0.0, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, sh_h, sz + sd * 0.5))

			if mesh_node_budget > 0:
				var smi = MeshInstance3D.new()
				smi.mesh = shelf_box_6x6 if is_6x6 else shelf_box_std
				smi.material_override = b_shelf.mat
				smi.position = Vector3(s_pos.x, sh_h * 0.5, sz)
				lv.add_child(smi)
				mesh_node_budget -= 1

			if shelf_slots.size() < 24 and r_idx == 0:
				shelf_slots.append({
					"pos": Vector3(s_pos.x + lv.rng.randf_range(-0.4, 0.4), 0.90, sz),
					"pickup": null,
					"initialized": false
				})

	lv.set_meta("city_shop_slots", shelf_slots)
	if not bool(lv.get_meta("is_tile", false)) and not shelf_slots.is_empty():
		var restock_timer = Timer.new()
		restock_timer.name = "CityShopRestockTimer"
		restock_timer.wait_time = 2.0
		restock_timer.autostart = true
		restock_timer.timeout.connect(Callable(lv, "_city_tick_shop_restock"))
		lv.add_child(restock_timer)

## 货架补货轮询：玩家离远（> 25m）时货架上的物品用现有掉落系统重新出现

static func _city_tick_shop_restock(lv) -> void:
	if bool(lv.get_meta("is_tile", false)):
		return
	if Net.connected and not Net.is_server:
		return
	var slots: Array = lv.get_meta("city_shop_slots", [])
	if slots.is_empty():
		return
	var p = lv.get_tree().get_first_node_in_group("player")
	for slot in slots:
		var cur_pickup = slot.get("pickup", null)
		if cur_pickup != null and is_instance_valid(cur_pickup):
			continue
		var slot_pos: Vector3 = slot["pos"]
		var inited: bool = bool(slot.get("initialized", false))
		if inited:
			if p == null or p.global_position.distance_to(slot_pos) <= 25.0:
				continue
		slot["initialized"] = true
		slot["pickup"] = _city_spawn_shelf_item(lv, slot_pos)

## 用现有掉落系统（spawn_pickup / PickupsScript / loot 权重表）在货架位置生成单个物品

static func _city_spawn_shelf_item(lv, pos: Vector3) -> Node:
	var loot_table: Dictionary = lv.def.get("loot", {})
	var pick = lv._roll_loot_id(loot_table)
	if pick == "":
		pick = "almond"
	var meta = {}
	if pick == "level_key":
		var pool = Levels.all_ids(false)
		meta = {"level": pool[lv.rng.randi() % pool.size()]}
	var before_uid = lv.loot_uid
	lv.spawn_pickup(pick, 1, pos, meta)
	for c in lv.get_children():
		if c is PickupClass and int(c.get_meta("loot_uid", -1)) == before_uid:
			return c
	return null

## 街道车辆批量生成：BoxMesh 车身 + 4 个 CylinderMesh 车轮，深色，自发光前灯面片（不开 OmniLight3D），部分歪停 15~30 度

static func _city_build_cars(lv, road_every: int, tw: float, th: float,
	b_car_black: Geom.Builder, b_car_blue: Geom.Builder, b_car_grey: Geom.Builder,
	b_car_wheel: Geom.Builder, b_car_headlight: Geom.Builder) -> void:
	var chassis_mesh = BoxMesh.new()
	chassis_mesh.size = Vector3(1.72, 0.56, 3.85)
	var cabin_mesh = BoxMesh.new()
	cabin_mesh.size = Vector3(1.48, 0.50, 1.95)
	var hl_mesh = BoxMesh.new()
	hl_mesh.size = Vector3(0.28, 0.14, 0.04)
	var wheel_mesh = CylinderMesh.new()
	wheel_mesh.top_radius = 0.30
	wheel_mesh.bottom_radius = 0.30
	wheel_mesh.height = 0.22
	wheel_mesh.radial_segments = 10
	wheel_mesh.rings = 1

	var car_builders: Array[Geom.Builder] = [b_car_black, b_car_blue, b_car_grey]
	var wheel_offs = [
		Vector3(-0.82, 0.30, 1.18),
		Vector3(0.82, 0.30, 1.18),
		Vector3(-0.82, 0.30, -1.18),
		Vector3(0.82, 0.30, -1.18),
	]
	var wheel_rot_z = Basis(Vector3.FORWARD, PI * 0.5)
	var spawn_p = lv._cell(0, 0)

	# 沿南北向与东西向马路布置车辆
	var car_spots: Array[Dictionary] = []
	for i in range(0, lv.W, road_every):
		var rx = lv._cell(i, 0).x
		for bj in range(int(ceil(lv.H / float(road_every)))):
			if lv.rng.randf() < 0.65:
				var z_mid = lv._cell(i, bj * road_every + 2).z
				if z_mid < th - 4.0:
					car_spots.append({"pos": Vector3(rx, 0.0, z_mid), "base_yaw": 0.0 if lv.rng.randf() < 0.5 else PI, "axis": "z"})
	for j in range(0, lv.H, road_every):
		var rz = lv._cell(0, j).z
		for bi in range(int(ceil(lv.W / float(road_every)))):
			if lv.rng.randf() < 0.55:
				var x_mid = lv._cell(bi * road_every + 2, j).x
				if x_mid < tw - 4.0:
					car_spots.append({"pos": Vector3(x_mid, 0.0, rz), "base_yaw": PI * 0.5 if lv.rng.randf() < 0.5 else -PI * 0.5, "axis": "x"})

	for sp in car_spots:
		var base_pos: Vector3 = sp["pos"]
		if base_pos.distance_to(spawn_p) < 9.0:
			continue
		var base_yaw: float = float(sp["base_yaw"])
		var skewed = lv.rng.randf() < 0.45
		var yaw = base_yaw
		var car_pos = base_pos
		if skewed:
			# 歪停在路中间（旋转 15~30 度）
			var skew_deg = lv.rng.randf_range(15.0, 30.0) * (1.0 if lv.rng.randf() < 0.5 else -1.0)
			yaw = base_yaw + deg_to_rad(skew_deg)
		else:
			# 靠路边停放
			var lane_off = 0.58 if lv.rng.randf() < 0.5 else -0.58
			if str(sp["axis"]) == "z":
				car_pos.x += lane_off
			else:
				car_pos.z += lane_off

		var car_basis = Basis(Vector3.UP, yaw)
		var cb: Geom.Builder = car_builders[lv.rng.randi() % car_builders.size()]

		# 车身主体（下车体 + 车顶座舱）
		_city_append_mesh(lv, cb, chassis_mesh, Transform3D(car_basis, car_pos + car_basis * Vector3(0.0, 0.46, 0.0)))
		_city_append_mesh(lv, cb, cabin_mesh, Transform3D(car_basis, car_pos + car_basis * Vector3(0.0, 0.96, -0.18)))

		# 4 个 CylinderMesh 车轮
		for wo: Vector3 in wheel_offs:
			var w_xf = Transform3D(car_basis * wheel_rot_z, car_pos + car_basis * wo)
			_city_append_mesh(lv, b_car_wheel, wheel_mesh, w_xf)

		# 前灯自发光面片（无 OmniLight3D）
		for hl_x: float in [-0.55, 0.55]:
			var hl_xf = Transform3D(car_basis, car_pos + car_basis * Vector3(hl_x, 0.50, 1.93))
			_city_append_mesh(lv, b_car_headlight, hl_mesh, hl_xf)

## 将 PrimitiveMesh（BoxMesh / CylinderMesh）经变换烘焙进 Geom.Builder 合并批次

static func _city_append_mesh(lv, b: Geom.Builder, prim: PrimitiveMesh, xf: Transform3D) -> void:
	var arr = prim.get_mesh_arrays()
	if arr.is_empty():
		return
	var p_verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var p_norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var p_uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var p_idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var has_uv = p_uvs.size() == p_verts.size()
	if p_idx.size() >= 3:
		for k in range(0, p_idx.size(), 3):
			for ti in [p_idx[k], p_idx[k + 1], p_idx[k + 2]]:
				var v = xf * p_verts[ti]
				var n = (xf.basis * p_norms[ti]).normalized()
				b.verts.append(v)
				b.norms.append(n)
				b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))
	else:
		for ti in range(p_verts.size()):
			var v = xf * p_verts[ti]
			var n = (xf.basis * p_norms[ti]).normalized()
			b.verts.append(v)
			b.norms.append(n)
			b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))

## 地铁口：人行道上向下的楼梯口、铁艺栏杆围一圈、上方发光站名牌、作为通往 Level 9 的出口

static func _city_build_subway(lv, _tw: float, _th: float, b_sidewalk: Geom.Builder, b_curb: Geom.Builder, b_iron: Geom.Builder) -> void:
	# 按 levels_db.gd 的 exits 与 Game.resolve_exit_target 解析出口目标（通往 Level 9）
	var exit_entry = {"to": "L9", "kind": "stairs", "style": "dark", "w": 1, "chance": 1.0}
	for e in lv.def.get("exits", []):
		if str(e.get("to", "")) == "L9" or str(e.get("kind", "")) == "stairs":
			exit_entry = e
			break
	var target = Game.resolve_exit_target(str(lv.def.get("id", "L11")), exit_entry)
	if target == "" or target not in Levels.all_ids(true):
		target = "L9"

	var subway_spots = [
		Vector3(lv._cell(0, 0).x + 2.25, 0.15, 16.5),
		Vector3(lv._cell(12, 0).x + 2.25, 0.15, 41.25),
	]
	var sign_mat = StandardMaterial3D.new()
	sign_mat.albedo_color = Color(0.10, 0.28, 0.55)
	sign_mat.roughness = 0.25
	sign_mat.emission_enabled = true
	sign_mat.emission = Color(0.20, 0.55, 0.98)
	sign_mat.emission_energy_multiplier = 2.2
	var pit_mat = StandardMaterial3D.new()
	pit_mat.albedo_color = Color(0.02, 0.02, 0.03)
	pit_mat.roughness = 1.0

	for sp_pos: Vector3 in subway_spots:
		var hw = 0.85
		var hd = 1.55
		var x0 = sp_pos.x - hw
		var x1 = sp_pos.x + hw
		var z0 = sp_pos.z - hd
		var z1 = sp_pos.z + hd
		var y0 = sp_pos.y

		# 1. 向下的楼梯口基座挡墙与下行阶梯
		b_curb.box(Vector3(x0 - 0.12, y0, z0), Vector3(x0, y0 + 0.22, z1 + 0.12))
		b_curb.box(Vector3(x1, y0, z0), Vector3(x1 + 0.12, y0 + 0.22, z1 + 0.12))
		b_curb.box(Vector3(x0 - 0.12, y0, z1), Vector3(x1 + 0.12, y0 + 0.22, z1 + 0.12))
		var steps = 7
		for s in range(steps):
			var tz0 = lerpf(z0 + 0.15, z1 - 0.15, float(s) / float(steps))
			var tz1 = lerpf(z0 + 0.15, z1 - 0.15, float(s + 1) / float(steps))
			var sy = y0 - 0.18 * float(s)
			b_sidewalk.box(Vector3(x0 + 0.04, sy - 0.16, tz0), Vector3(x1 - 0.04, sy + 0.04, tz1))

		# 楼梯口深暗井口地面遮罩
		var pit_mi = Props.box_mesh(Vector3(hw * 1.9, 0.04, hd * 1.85), pit_mat, Vector3(sp_pos.x, y0 + 0.02, sp_pos.z + 0.1))
		lv.add_child(pit_mi)

		# 2. 铁艺栏杆围一圈（左、右、后三面立柱 + 上下横梁 + 竖向铁艺栏杆条，前侧敞开供进入）
		var rail_h = 1.05
		b_iron.box(Vector3(x0 - 0.06, y0, z0 - 0.03), Vector3(x0, y0 + rail_h, z0 + 0.03))
		b_iron.box(Vector3(x1, y0, z0 - 0.03), Vector3(x1 + 0.06, y0 + rail_h, z0 + 0.03))
		b_iron.box(Vector3(x0 - 0.06, y0, z1), Vector3(x0, y0 + rail_h, z1 + 0.06))
		b_iron.box(Vector3(x1, y0, z1), Vector3(x1 + 0.06, y0 + rail_h, z1 + 0.06))
		# 铁艺顶栏与底栏
		b_iron.box(Vector3(x0 - 0.07, y0 + rail_h - 0.05, z0), Vector3(x0 + 0.03, y0 + rail_h, z1 + 0.06))
		b_iron.box(Vector3(x1 - 0.03, y0 + rail_h - 0.05, z0), Vector3(x1 + 0.07, y0 + rail_h, z1 + 0.06))
		b_iron.box(Vector3(x0 - 0.07, y0 + rail_h - 0.05, z1), Vector3(x1 + 0.07, y0 + rail_h, z1 + 0.07))
		b_iron.box(Vector3(x0 - 0.06, y0 + 0.22, z0), Vector3(x0 + 0.02, y0 + 0.27, z1 + 0.06))
		b_iron.box(Vector3(x1 - 0.02, y0 + 0.22, z0), Vector3(x1 + 0.06, y0 + 0.27, z1 + 0.06))
		b_iron.box(Vector3(x0 - 0.06, y0 + 0.22, z1), Vector3(x1 + 0.06, y0 + 0.27, z1 + 0.06))
		# 加密竖向铁艺花杆
		var bz = z0 + 0.22
		while bz < z1:
			b_iron.box(Vector3(x0 - 0.04, y0 + 0.22, bz - 0.02), Vector3(x0 + 0.02, y0 + rail_h - 0.05, bz + 0.02))
			b_iron.box(Vector3(x1 - 0.02, y0 + 0.22, bz - 0.02), Vector3(x1 + 0.04, y0 + rail_h - 0.05, bz + 0.02))
			bz += 0.22
		var bx = x0 + 0.20
		while bx < x1:
			b_iron.box(Vector3(bx - 0.02, y0 + 0.22, z1 - 0.02), Vector3(bx + 0.02, y0 + rail_h - 0.05, z1 + 0.04))
			bx += 0.22

		# 3. 口子上方发光的站名牌（门架立柱 + 自发光站名灯箱 + 文字标识）
		var arch_h = 2.60
		b_iron.box(Vector3(x0 - 0.06, y0, z0 - 0.05), Vector3(x0 + 0.04, y0 + arch_h, z0 + 0.05))
		b_iron.box(Vector3(x1 - 0.04, y0, z0 - 0.05), Vector3(x1 + 0.06, y0 + arch_h, z0 + 0.05))
		var sign_mi = Props.box_mesh(Vector3(hw * 2.15, 0.42, 0.14), sign_mat, Vector3(sp_pos.x, y0 + arch_h - 0.15, z0))
		lv.add_child(sign_mi)
		var sign_lbl = Props.make_label3d("SUBWAY · 地铁站 Subway → Level 9" if Settings.language == "zh" else "SUBWAY · Station → Level 9", 26, Color(0.94, 0.98, 1.0))
		sign_lbl.position = Vector3(sp_pos.x, y0 + arch_h - 0.15, z0 - 0.09)
		lv.add_child(sign_lbl)

		# 4. 通往 Level 9 的下行楼梯出口（接 Props.passage 与步入触发器）
		if not bool(lv.get_meta("is_tile", false)):
			var st = Props.passage("stairs", target, {"down": true, "w": 1.6, "h": 2.2})
			st.position = Vector3(sp_pos.x, y0, sp_pos.z)
			lv.add_child(st)
			var trig = Area3D.new()
			trig.position = Vector3(sp_pos.x, y0 + 0.5, sp_pos.z + 0.35)
			var t_cs = CollisionShape3D.new()
			var t_box = BoxShape3D.new()
			t_box.size = Vector3(1.4, 1.6, 1.6)
			t_cs.shape = t_box
			trig.add_child(t_cs)
			lv.add_child(trig)
			trig.body_entered.connect(Callable(lv, "_city_on_subway_entered").bind(target))

static func _city_on_subway_entered(lv, body: Node3D, target: String) -> void:
	if body != null and body.is_in_group("player"):
		lv.get_tree().call_group("game", "request_travel", target, "stairs")

# ------------------------------------------------------------------ Level 9 郊区专属辅助函数

## 初始化 Level 9 郊区批量 Builder 与共享 PrimitiveMesh

static func _suburb_init_builders(lv, b_wall: Geom.Builder, b_pole: Geom.Builder, _b_iron: Geom.Builder) -> Dictionary:
	b_wall.use_col = true
	if b_wall.mat is StandardMaterial3D:
		var wmat = (b_wall.mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		wmat.vertex_color_use_as_albedo = true
		b_wall.mat = wmat

	b_pole.use_col = true
	if b_pole.mat is StandardMaterial3D:
		var pmat = (b_pole.mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		pmat.vertex_color_use_as_albedo = true
		b_pole.mat = pmat

	var b_roof = Geom.Builder.new()
	var roof_mat = StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.18, 0.19, 0.21)
	roof_mat.roughness = 0.88
	roof_mat.vertex_color_use_as_albedo = true
	b_roof.use_col = true
	b_roof.mat = roof_mat

	var b_win_void = Geom.Builder.new()
	var void_mat = StandardMaterial3D.new()
	void_mat.albedo_color = Color(0.015, 0.015, 0.022)
	void_mat.roughness = 0.98
	void_mat.metallic = 0.0
	b_win_void.mat = void_mat

	var b_win_warm = Geom.Builder.new()
	var warm_mat = StandardMaterial3D.new()
	warm_mat.albedo_color = Color(0.42, 0.32, 0.16)
	warm_mat.roughness = 0.65
	warm_mat.emission_enabled = true
	warm_mat.emission = Color(0.85, 0.62, 0.28)
	warm_mat.emission_energy_multiplier = 0.42
	b_win_warm.mat = warm_mat

	var b_wood = Geom.Builder.new()
	var wood_mat = StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.38, 0.26, 0.16)
	wood_mat.roughness = 0.85
	wood_mat.vertex_color_use_as_albedo = true
	b_wood.use_col = true
	b_wood.mat = wood_mat

	var b_door = Geom.Builder.new()
	var door_mat = StandardMaterial3D.new()
	door_mat.albedo_color = Color(0.35, 0.23, 0.14)
	door_mat.roughness = 0.82
	door_mat.vertex_color_use_as_albedo = true
	b_door.use_col = true
	b_door.mat = door_mat

	var b_floor_in = Geom.Builder.new()
	var fl_mat = StandardMaterial3D.new()
	fl_mat.albedo_color = Color(0.28, 0.21, 0.15)
	fl_mat.roughness = 0.88
	b_floor_in.mat = fl_mat

	var b_sofa = Geom.Builder.new()
	var sofa_mat = StandardMaterial3D.new()
	sofa_mat.albedo_color = Color(0.32, 0.22, 0.20)
	sofa_mat.roughness = 0.92
	b_sofa.mat = sofa_mat

	var b_tree = Geom.Builder.new()
	var tree_mat = StandardMaterial3D.new()
	tree_mat.albedo_color = Color(0.23, 0.19, 0.16)
	tree_mat.roughness = 0.95
	tree_mat.vertex_color_use_as_albedo = true
	b_tree.use_col = true
	b_tree.mat = tree_mat

	var b_leaf = Geom.Builder.new()
	var leaf_mat = StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(1.0, 1.0, 1.0)
	leaf_mat.roughness = 0.92
	leaf_mat.vertex_color_use_as_albedo = true
	b_leaf.use_col = true
	b_leaf.mat = leaf_mat

	return {
		"b_roof": b_roof,
		"b_win_void": b_win_void,
		"b_win_warm": b_win_warm,
		"b_wood": b_wood,
		"b_door": b_door,
		"b_floor_in": b_floor_in,
		"b_sofa": b_sofa,
		"b_tree": b_tree,
		"b_leaf": b_leaf,
		"house_count": 0,
		"house_cells": {},
		"house_centers": []
	}

## 生成单栋郊区房屋：4 种外观变体、坡屋顶、门廊、黑洞窗与弱暖光窗、半开门、1/5 可进入室内、邮箱、篱笆、车库

static func _suburb_build_house_at(lv, gx: int, gz: int, ci: int, cj: int, c: Vector3,
	b_wall: Geom.Builder, b_cornice: Geom.Builder, b_shutter: Geom.Builder,
	b_sign: Geom.Builder, b_sidewalk: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	var house_cells: Dictionary = suburb_state["house_cells"]
	var house_centers: Array = suburb_state["house_centers"]
	var key = "%d,%d" % [gx, gz]
	if house_cells.has(key):
		return

	var house_idx: int = int(suburb_state["house_count"]) + 1
	suburb_state["house_count"] = house_idx
	house_cells[key] = true
	house_centers.append(c)

	# 朝向最近的道路（局部 +Z 为房屋正面）
	var yaw = 0.0
	if cj == 2:
		yaw = 0.0
	elif cj == 0:
		yaw = PI
	elif ci == 2:
		yaw = PI * 0.5
	elif ci == 0:
		yaw = -PI * 0.5
	else:
		yaw = 0.0 if ((gx + gz) % 2 == 0) else PI
	var house_xf = Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, 0.0, c.z))

	# 4 种外观变体（墙色、屋顶角度、有无门廊）
	var variant = lv.rng.randi() % 4
	var wall_colors = [
		Color(0.86, 0.80, 0.72),
		Color(0.66, 0.73, 0.82),
		Color(0.72, 0.75, 0.67),
		Color(0.84, 0.69, 0.60),
	]
	var roof_heights = [1.05, 1.42, 0.78, 1.24]
	var wall_heights = [lv.wall_h + 0.35, lv.wall_h + 0.55, lv.wall_h + 0.25, lv.wall_h + 0.65]
	var porch_flags = [true, true, false, lv.rng.randf() < 0.65]

	var wall_col: Color = wall_colors[variant] * lv.rng.randf_range(0.90, 1.08)
	var roof_h: float = float(roof_heights[variant])
	var wh: float = float(wall_heights[variant])
	var has_porch: bool = bool(porch_flags[variant])

	# 大约每 5 栋房子有 1 栋门是开着的、能走进去
	var is_open = (house_idx % 5 == 1)
	var has_garage = (not is_open) and (lv.rng.randf() < 0.42)
	var has_fence = lv.rng.randf() < 0.52
	var has_mailbox = lv.rng.randf() < 0.82

	var x0 = -2.05 if has_garage else -1.82
	var x1 = 0.85 if has_garage else 1.82
	var z0 = -2.00
	var z1 = 1.05
	var wt = 0.15
	var door_cx = (x0 + x1) * 0.5
	var door_half = 0.55
	var door_h = 2.05

	b_wall.base_col = wall_col

	if is_open:
		# 可进入房屋：四面空心墙 + 顶板，正面留门洞
		_suburb_local_box(lv, b_wall, house_xf, Vector3(x0, 0.0, z0), Vector3(x1, wh, z0 + wt))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(x0, 0.0, z0 + wt), Vector3(x0 + wt, wh, z1 - wt))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(x1 - wt, 0.0, z0 + wt), Vector3(x1, wh, z1 - wt))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(x0, 0.0, z1 - wt), Vector3(door_cx - door_half, wh, z1))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(door_cx + door_half, 0.0, z1 - wt), Vector3(x1, wh, z1))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(door_cx - door_half, door_h, z1 - wt), Vector3(door_cx + door_half, wh, z1))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(x0, wh - 0.12, z0), Vector3(x1, wh, z1))
		_suburb_build_interior(lv, house_xf, x0, x1, z0, z1, wt, wh, b_iron, suburb_state)
	else:
		# 非进入房屋：正面门洞处留出深暗玄关凹槽以配合半开门效果
		_suburb_local_box(lv, b_wall, house_xf, Vector3(x0, 0.0, z0), Vector3(x1, wh, z1 - 0.18))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(x0, 0.0, z1 - 0.18), Vector3(door_cx - door_half, wh, z1))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(door_cx + door_half, 0.0, z1 - 0.18), Vector3(x1, wh, z1))
		_suburb_local_box(lv, b_wall, house_xf, Vector3(door_cx - door_half, door_h, z1 - 0.18), Vector3(door_cx + door_half, wh, z1))
		var b_void_recess: Geom.Builder = suburb_state["b_win_void"]
		_suburb_local_box(lv, b_void_recess, house_xf, Vector3(door_cx - door_half, 0.02, z1 - 0.19), Vector3(door_cx + door_half, door_h, z1 - 0.12))

	_suburb_build_roof_and_porch(lv, 
		house_xf, x0, x1, z0, z1, wh, roof_h, door_cx, variant, has_porch,
		b_wall, b_sidewalk, b_pole, suburb_state
	)
	_suburb_build_windows_and_door(lv, 
		house_xf, x0, x1, z0, z1, wh, door_cx, door_half, door_h, is_open, has_garage,
		b_cornice, b_iron, suburb_state
	)
	_suburb_build_garage_and_yard(lv, 
		house_xf, x0, x1, z0, z1, door_cx, has_garage, has_fence, has_mailbox, wall_col,
		b_wall, b_cornice, b_shutter, b_sign, b_pole, b_iron, suburb_state
	)

## 坡屋顶（两个倾斜 BoxMesh 人字顶 + b_wall.triangle 山墙，深灰瓦色，屋檐外挑 0.3m）与门前 2m 门廊

static func _suburb_build_roof_and_porch(lv, house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	wh: float, roof_h: float, door_cx: float, variant: int, has_porch: bool,
	b_wall: Geom.Builder, b_sidewalk: Geom.Builder, b_pole: Geom.Builder,
	suburb_state: Dictionary) -> void:
	var b_roof: Geom.Builder = suburb_state["b_roof"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]
	var cx = (x0 + x1) * 0.5
	var cz = (z0 + z1) * 0.5
	var hw = (x1 - x0) * 0.5
	var hd = (z1 - z0) * 0.5
	var eave = 0.30

	var roof_tints = [
		Color(0.95, 0.95, 1.0),
		Color(0.82, 0.85, 0.90),
		Color(1.05, 1.02, 0.98),
		Color(0.88, 0.84, 0.82),
	]
	b_roof.base_col = roof_tints[variant]

	if variant % 2 == 0:
		# 屋脊沿 X 方向，前后坡面倾斜，左右两侧山墙三角面
		var n_right = (house_xf.basis * Vector3(1, 0, 0)).normalized()
		var n_left = (house_xf.basis * Vector3(-1, 0, 0)).normalized()
		b_wall.triangle(house_xf * Vector3(x1, wh, z0), house_xf * Vector3(x1, wh, z1), house_xf * Vector3(x1, wh + roof_h, cz), n_right)
		b_wall.triangle(house_xf * Vector3(x1, wh, z1), house_xf * Vector3(x1, wh, z0), house_xf * Vector3(x1, wh + roof_h, cz), -n_right)
		b_wall.triangle(house_xf * Vector3(x0, wh, z1), house_xf * Vector3(x0, wh, z0), house_xf * Vector3(x0, wh + roof_h, cz), n_left)
		b_wall.triangle(house_xf * Vector3(x0, wh, z0), house_xf * Vector3(x0, wh, z1), house_xf * Vector3(x0, wh + roof_h, cz), -n_left)

		var run = hd + eave
		var theta = atan2(roof_h, hd)
		var drop = run * (roof_h / hd)
		var slope_len = sqrt(run * run + drop * drop) + 0.06
		var ridge_len = (hw + eave) * 2.0
		var slab_mesh = BoxMesh.new()
		slab_mesh.size = Vector3(ridge_len, 0.12, slope_len)

		var back_xf = Transform3D(Basis(Vector3.RIGHT, -theta), Vector3(cx, wh + roof_h - drop * 0.5, cz - run * 0.5))
		var front_xf = Transform3D(Basis(Vector3.RIGHT, theta), Vector3(cx, wh + roof_h - drop * 0.5, cz + run * 0.5))
		_suburb_append_mesh(lv, b_roof, slab_mesh, house_xf * back_xf)
		_suburb_append_mesh(lv, b_roof, slab_mesh, house_xf * front_xf)
	else:
		# 屋脊沿 Z 方向，左右坡面倾斜，前后两侧山墙三角面
		var n_front = (house_xf.basis * Vector3(0, 0, 1)).normalized()
		var n_back = (house_xf.basis * Vector3(0, 0, -1)).normalized()
		b_wall.triangle(house_xf * Vector3(x0, wh, z1), house_xf * Vector3(cx, wh + roof_h, z1), house_xf * Vector3(x1, wh, z1), n_front)
		b_wall.triangle(house_xf * Vector3(x0, wh, z1), house_xf * Vector3(x1, wh, z1), house_xf * Vector3(cx, wh + roof_h, z1), -n_front)
		b_wall.triangle(house_xf * Vector3(x0, wh, z0), house_xf * Vector3(x1, wh, z0), house_xf * Vector3(cx, wh + roof_h, z0), n_back)
		b_wall.triangle(house_xf * Vector3(x0, wh, z0), house_xf * Vector3(cx, wh + roof_h, z0), house_xf * Vector3(x1, wh, z0), -n_back)

		var run = hw + eave
		var theta = atan2(roof_h, hw)
		var drop = run * (roof_h / hw)
		var slope_len = sqrt(run * run + drop * drop) + 0.06
		var ridge_len = (hd + eave) * 2.0
		var slab_mesh = BoxMesh.new()
		slab_mesh.size = Vector3(slope_len, 0.12, ridge_len)

		var left_xf = Transform3D(Basis(Vector3(0, 0, 1), theta), Vector3(cx - run * 0.5, wh + roof_h - drop * 0.5, cz))
		var right_xf = Transform3D(Basis(Vector3(0, 0, 1), -theta), Vector3(cx + run * 0.5, wh + roof_h - drop * 0.5, cz))
		_suburb_append_mesh(lv, b_roof, slab_mesh, house_xf * left_xf)
		_suburb_append_mesh(lv, b_roof, slab_mesh, house_xf * right_xf)

	# 门廊：门前 2m 雨棚（扁 BoxMesh）+ 两根细柱子 + 门阶地台
	if has_porch:
		var canopy_w = 2.0
		var canopy_d = 1.25
		var canopy_y = 2.14
		var canopy_mesh = BoxMesh.new()
		canopy_mesh.size = Vector3(canopy_w, 0.12, canopy_d)
		_suburb_append_mesh(lv, b_roof, canopy_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(door_cx, canopy_y, z1 + canopy_d * 0.5)))

		var col_mesh = BoxMesh.new()
		col_mesh.size = Vector3(0.10, canopy_y - 0.06, 0.10)
		b_pole.base_col = Color(0.82, 0.80, 0.76)
		b_wood.base_col = Color(0.78, 0.74, 0.68)
		for side_s: float in [-1.0, 1.0]:
			var col_pos = Vector3(door_cx + side_s * (canopy_w * 0.5 - 0.10), (canopy_y - 0.06) * 0.5 + 0.06, z1 + canopy_d - 0.10)
			_suburb_append_mesh(lv, b_pole, col_mesh, house_xf * Transform3D(Basis.IDENTITY, col_pos))
		_suburb_local_box(lv, b_sidewalk, house_xf, Vector3(door_cx - canopy_w * 0.5, 0.0, z1), Vector3(door_cx + canopy_w * 0.5, 0.06, z1 + canopy_d))

## 窗户（近黑深色黑洞面片 + 少量极弱暖光自发光窗）与木门（部分半开旋转 30 度）

static func _suburb_build_windows_and_door(lv, house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	_wh: float, door_cx: float, door_half: float, door_h: float,
	is_open: bool, has_garage: bool,
	b_cornice: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	var b_win_void: Geom.Builder = suburb_state["b_win_void"]
	var b_win_warm: Geom.Builder = suburb_state["b_win_warm"]
	var b_door: Geom.Builder = suburb_state["b_door"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]

	var win_front_mesh = BoxMesh.new()
	win_front_mesh.size = Vector3(0.76, 0.92, 0.04)
	var win_side_mesh = BoxMesh.new()
	win_side_mesh.size = Vector3(0.04, 0.92, 0.82)
	var warm_chance = 0.14

	# 正面窗户（门两侧）
	for wx: float in [x0 + 0.58, x1 - 0.58]:
		if absf(wx - door_cx) < door_half + 0.42:
			continue
		var wb: Geom.Builder = b_win_warm if lv.rng.randf() < warm_chance else b_win_void
		_suburb_append_mesh(lv, wb, win_front_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(wx, 1.32, z1 + 0.01)))
		_suburb_local_box(lv, b_cornice, house_xf, Vector3(wx - 0.42, 0.80, z1 - 0.02), Vector3(wx + 0.42, 0.86, z1 + 0.06))

	# 背面窗户
	for wx: float in [x0 + 0.72, x1 - 0.72]:
		var wb_b: Geom.Builder = b_win_warm if lv.rng.randf() < warm_chance else b_win_void
		_suburb_append_mesh(lv, wb_b, win_front_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(wx, 1.32, z0 - 0.01)))
		_suburb_local_box(lv, b_cornice, house_xf, Vector3(wx - 0.42, 0.80, z0 - 0.06), Vector3(wx + 0.42, 0.86, z0 + 0.02))

	# 左侧面窗户
	for wz: float in [-1.15, 0.15]:
		var wb_l: Geom.Builder = b_win_warm if lv.rng.randf() < warm_chance else b_win_void
		_suburb_append_mesh(lv, wb_l, win_side_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(x0 - 0.01, 1.32, wz)))
		_suburb_local_box(lv, b_cornice, house_xf, Vector3(x0 - 0.06, 0.80, wz - 0.45), Vector3(x0 + 0.02, 0.86, wz + 0.45))

	# 右侧面窗户（无侧面车库时）
	if not has_garage:
		for wz: float in [-1.15, 0.15]:
			var wb_r: Geom.Builder = b_win_warm if lv.rng.randf() < warm_chance else b_win_void
			_suburb_append_mesh(lv, wb_r, win_side_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(x1 + 0.01, 1.32, wz)))
			_suburb_local_box(lv, b_cornice, house_xf, Vector3(x1 - 0.02, 0.80, wz - 0.45), Vector3(x1 + 0.06, 0.86, wz + 0.45))

	# 门框
	b_wood.base_col = Color(0.85, 0.80, 0.74)
	_suburb_local_box(lv, b_wood, house_xf, Vector3(door_cx - door_half - 0.06, 0.0, z1 - 0.16), Vector3(door_cx - door_half, door_h + 0.05, z1 + 0.04))
	_suburb_local_box(lv, b_wood, house_xf, Vector3(door_cx + door_half, 0.0, z1 - 0.16), Vector3(door_cx + door_half + 0.06, door_h + 0.05, z1 + 0.04))
	_suburb_local_box(lv, b_wood, house_xf, Vector3(door_cx - door_half - 0.06, door_h, z1 - 0.16), Vector3(door_cx + door_half + 0.06, door_h + 0.06, z1 + 0.04))

	# 木色门板：可进入房敞开、约 40% 房门半开（旋转 30 度）、其余闭合
	var door_w = door_half * 2.0 - 0.04
	var door_mesh = BoxMesh.new()
	door_mesh.size = Vector3(door_w, door_h - 0.04, 0.05)
	b_door.base_col = Color(1.0, 0.96, 0.90) * lv.rng.randf_range(0.88, 1.12)

	var door_angle = 0.0
	if is_open:
		door_angle = deg_to_rad(78.0)
	elif lv.rng.randf() < 0.42:
		door_angle = deg_to_rad(30.0)

	var hinge_pos = Vector3(door_cx - door_w * 0.5, 0.02, z1 - 0.04)
	var d_basis = Basis(Vector3.UP, door_angle)
	var d_center = hinge_pos + d_basis * Vector3(door_w * 0.5, (door_h - 0.04) * 0.5, 0.0)
	_suburb_append_mesh(lv, b_door, door_mesh, house_xf * Transform3D(d_basis, d_center))

	# 门把手
	var knob_mesh = BoxMesh.new()
	knob_mesh.size = Vector3(0.06, 0.04, 0.10)
	var knob_pos = hinge_pos + d_basis * Vector3(door_w - 0.12, 0.95, 0.02)
	_suburb_append_mesh(lv, b_iron, knob_mesh, house_xf * Transform3D(d_basis, knob_pos))

## 可进入的室内小房间：地板与碰撞体、沙发、电视柜、餐桌、吊灯（PrimitiveMesh 拼装）与极暗吊灯光源

static func _suburb_build_interior(lv, house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	wt: float, wh: float, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	var b_floor_in: Geom.Builder = suburb_state["b_floor_in"]
	var b_sofa: Geom.Builder = suburb_state["b_sofa"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]
	var b_win_warm: Geom.Builder = suburb_state["b_win_warm"]

	var cx = (x0 + x1) * 0.5
	var cz = (z0 + z1) * 0.5

	# 1. 室内地板（带碰撞体，合并在 b_floor_in）
	_suburb_local_box(lv, b_floor_in, house_xf, Vector3(x0 + wt, 0.0, z0 + wt), Vector3(x1 - wt, 0.04, z1 - 0.02))
	lv.walk_pts.append(house_xf * Vector3(cx, 0.2, cz))

	# 2. 沙发（靠左墙摆放，用 BoxMesh 拼出座垫、靠背、两侧扶手）
	var sx = x0 + wt + 0.36
	var sz = cz + 0.25
	var sofa_seat = BoxMesh.new()
	sofa_seat.size = Vector3(0.62, 0.34, 1.36)
	var sofa_back = BoxMesh.new()
	sofa_back.size = Vector3(0.16, 0.48, 1.36)
	var sofa_arm = BoxMesh.new()
	sofa_arm.size = Vector3(0.64, 0.50, 0.15)
	_suburb_append_mesh(lv, b_sofa, sofa_seat, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.21, sz)))
	_suburb_append_mesh(lv, b_sofa, sofa_back, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx - 0.23, 0.48, sz)))
	_suburb_append_mesh(lv, b_sofa, sofa_arm, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.29, sz - 0.61)))
	_suburb_append_mesh(lv, b_sofa, sofa_arm, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.29, sz + 0.61)))

	# 3. 电视柜与老式显像管电视（靠右墙正对沙发，用 BoxMesh 拼装）
	var tx = x1 - wt - 0.24
	var tz = cz + 0.25
	b_wood.base_col = Color(0.75, 0.65, 0.55)
	var tv_cab = BoxMesh.new()
	tv_cab.size = Vector3(0.40, 0.46, 1.12)
	var tv_box = BoxMesh.new()
	tv_box.size = Vector3(0.32, 0.40, 0.52)
	_suburb_append_mesh(lv, b_wood, tv_cab, house_xf * Transform3D(Basis.IDENTITY, Vector3(tx, 0.27, tz)))
	_suburb_append_mesh(lv, b_iron, tv_box, house_xf * Transform3D(Basis.IDENTITY, Vector3(tx, 0.70, tz)))

	# 4. 餐桌与餐椅（靠房间后侧，桌面 + 四条桌腿 BoxMesh）
	var dtx = cx - 0.28
	var dtz = z0 + wt + 0.56
	b_wood.base_col = Color(0.92, 0.84, 0.74)
	var tab_top = BoxMesh.new()
	tab_top.size = Vector3(0.96, 0.06, 0.72)
	var tab_leg = BoxMesh.new()
	tab_leg.size = Vector3(0.06, 0.70, 0.06)
	_suburb_append_mesh(lv, b_wood, tab_top, house_xf * Transform3D(Basis.IDENTITY, Vector3(dtx, 0.74, dtz)))
	for lx_off: float in [-0.42, 0.42]:
		for lz_off: float in [-0.30, 0.30]:
			_suburb_append_mesh(lv, b_wood, tab_leg, house_xf * Transform3D(Basis.IDENTITY, Vector3(dtx + lx_off, 0.39, dtz + lz_off)))

	var chair_seat = BoxMesh.new()
	chair_seat.size = Vector3(0.38, 0.42, 0.38)
	_suburb_append_mesh(lv, b_wood, chair_seat, house_xf * Transform3D(Basis.IDENTITY, Vector3(dtx + 0.68, 0.25, dtz)))

	# 5. 吊灯（细吊杆 CylinderMesh + 灯罩 CylinderMesh + 极暗室内点光源）
	var lamp_rod = CylinderMesh.new()
	lamp_rod.top_radius = 0.018
	lamp_rod.bottom_radius = 0.018
	lamp_rod.height = 0.40
	lamp_rod.radial_segments = 6
	var lamp_shade = CylinderMesh.new()
	lamp_shade.top_radius = 0.07
	lamp_shade.bottom_radius = 0.24
	lamp_shade.height = 0.16
	lamp_shade.radial_segments = 8
	var lamp_bulb = BoxMesh.new()
	lamp_bulb.size = Vector3(0.08, 0.08, 0.08)

	var l_pos = Vector3(cx, wh - 0.32, cz)
	_suburb_append_mesh(lv, b_iron, lamp_rod, house_xf * Transform3D(Basis.IDENTITY, Vector3(cx, wh - 0.30, cz)))
	_suburb_append_mesh(lv, b_iron, lamp_shade, house_xf * Transform3D(Basis.IDENTITY, Vector3(cx, wh - 0.50, cz)))
	_suburb_append_mesh(lv, b_win_warm, lamp_bulb, house_xf * Transform3D(Basis.IDENTITY, Vector3(cx, wh - 0.56, cz)))

	if not bool(lv.get_meta("is_tile", false)):
		var rl = OmniLight3D.new()
		rl.position = house_xf * (l_pos + Vector3(0.0, -0.28, 0.0))
		rl.light_color = Color(1.0, 0.80, 0.50)
		rl.light_energy = 0.48
		rl.omni_range = 3.6
		rl.shadow_enabled = false
		lv.add_child(rl)

## 郊区标志物：侧面车库（带横向条纹卷帘门 BoxMesh）、前院矮木栅栏（部分歪倒）、门口邮箱（细杆+小盒子）

static func _suburb_build_garage_and_yard(lv, house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	door_cx: float, has_garage: bool, has_fence: bool, has_mailbox: bool, wall_col: Color,
	b_wall: Geom.Builder, b_cornice: Geom.Builder, b_shutter: Geom.Builder,
	b_sign: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	var b_wood: Geom.Builder = suburb_state["b_wood"]

	# 1. 车库：房子侧面连接的扁平方形附属建筑 + 横向条纹 BoxMesh 卷帘门
	if has_garage:
		var gx0 = x1
		var gx1 = x1 + 1.42
		var gz0 = z0 + 0.22
		var gz1 = z1 - 0.15
		var gh = 2.08
		b_wall.base_col = wall_col * 0.94
		_suburb_local_box(lv, b_wall, house_xf, Vector3(gx0, 0.0, gz0), Vector3(gx1, gh, gz1))
		_suburb_local_box(lv, b_cornice, house_xf, Vector3(gx0 - 0.04, gh, gz0 - 0.10), Vector3(gx1 + 0.12, gh + 0.12, gz1 + 0.12))

		var g_cx = (gx0 + gx1) * 0.5
		var g_w = 1.12
		var g_h = 1.82
		_suburb_local_box(lv, b_shutter, house_xf, Vector3(g_cx - g_w * 0.5, 0.04, gz1 - 0.02), Vector3(g_cx + g_w * 0.5, g_h, gz1 + 0.03))
		# 卷帘门横向条纹 BoxMesh
		var stripe_mesh = BoxMesh.new()
		stripe_mesh.size = Vector3(g_w - 0.04, 0.13, 0.04)
		for s_idx in range(8):
			var sy = 0.16 + float(s_idx) * 0.21
			var sb: Geom.Builder = b_iron if (s_idx % 2 == 0) else b_cornice
			_suburb_append_mesh(lv, sb, stripe_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(g_cx, sy, gz1 + 0.04)))

	# 2. 门口邮箱：一根细杆 + 一个小盒子
	if has_mailbox:
		var mb_x = clampf(door_cx + 1.05, -2.15, 2.15)
		var mb_z = z1 + 1.38
		var post_mesh = BoxMesh.new()
		post_mesh.size = Vector3(0.06, 1.02, 0.06)
		var box_mesh = BoxMesh.new()
		box_mesh.size = Vector3(0.24, 0.20, 0.42)
		var flag_mesh = BoxMesh.new()
		flag_mesh.size = Vector3(0.02, 0.14, 0.05)

		b_pole.base_col = Color(0.55, 0.54, 0.52)
		_suburb_append_mesh(lv, b_pole, post_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(mb_x, 0.51, mb_z)))
		_suburb_append_mesh(lv, b_iron, box_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(mb_x, 1.10, mb_z)))
		_suburb_append_mesh(lv, b_sign, flag_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(mb_x + 0.13, 1.16, mb_z + 0.08)))

	# 3. 前院矮木栅栏：细长 BoxMesh 竖条 + 横档，有的歪倒
	if has_fence:
		var fz = z1 + 1.32
		var fx0 = x0 + 0.05
		var fx1 = (x1 + 1.35) if has_garage else (x1 - 0.05)
		var gate_l = door_cx - 0.62
		var gate_r = door_cx + 0.62

		var picket_mesh = BoxMesh.new()
		picket_mesh.size = Vector3(0.07, 0.74, 0.03)
		var side_picket_mesh = BoxMesh.new()
		side_picket_mesh.size = Vector3(0.03, 0.74, 0.07)
		b_wood.base_col = Color(0.88, 0.82, 0.74) * lv.rng.randf_range(0.82, 1.05)

		# 前侧左右两段栅栏（偶有整段歪倒）
		for seg in [[fx0, gate_l], [gate_r, fx1]]:
			var sx0: float = float(seg[0])
			var sx1: float = float(seg[1])
			if sx1 - sx0 < 0.35:
				continue
			var seg_tilted = lv.rng.randf() < 0.32
			var seg_tilt_x = lv.rng.randf_range(0.32, 1.05) * (1.0 if lv.rng.randf() < 0.5 else -1.0) if seg_tilted else 0.0
			var seg_basis = Basis(Vector3.RIGHT, seg_tilt_x)
			var rail_len = sx1 - sx0
			var rail_mesh = BoxMesh.new()
			rail_mesh.size = Vector3(rail_len, 0.05, 0.04)
			var seg_pivot = Vector3((sx0 + sx1) * 0.5, 0.0, fz)

			for ry: float in [0.22, 0.56]:
				var r_pos = seg_pivot + seg_basis * Vector3(0.0, ry, 0.0)
				_suburb_append_mesh(lv, b_wood, rail_mesh, house_xf * Transform3D(seg_basis, r_pos))

			var px = sx0 + 0.06
			while px <= sx1 - 0.04:
				var p_tilt_z = lv.rng.randf_range(-0.34, 0.34) if (lv.rng.randf() < 0.28) else 0.0
				var p_basis = seg_basis * Basis(Vector3(0, 0, 1), p_tilt_z)
				var p_pos = seg_pivot + seg_basis * Vector3(px - seg_pivot.x, 0.37, 0.0)
				_suburb_append_mesh(lv, b_wood, picket_mesh, house_xf * Transform3D(p_basis, p_pos))
				px += 0.22

		# 两侧连接围栏
		var side_len = fz - z1
		if side_len > 0.3:
			var side_rail = BoxMesh.new()
			side_rail.size = Vector3(0.04, 0.05, side_len)
			for side_x: float in [fx0, fx1]:
				for ry: float in [0.22, 0.56]:
					_suburb_append_mesh(lv, b_wood, side_rail, house_xf * Transform3D(Basis.IDENTITY, Vector3(side_x, ry, (z1 + fz) * 0.5)))
				var pz = z1 + 0.14
				while pz <= fz - 0.08:
					var sp_tilt = lv.rng.randf_range(-0.28, 0.28) if (lv.rng.randf() < 0.22) else 0.0
					var sp_basis = Basis(Vector3.RIGHT, sp_tilt)
					_suburb_append_mesh(lv, b_wood, side_picket_mesh, house_xf * Transform3D(sp_basis, Vector3(side_x, 0.37, pz)))
					pz += 0.24

## 郊区街道环境生成：人行道、路缘石、电线杆、井盖、枯树、落叶与椭圆水洼

static func _suburb_build_environment(lv, road_every: int, tw: float, th: float,
	b_sidewalk: Geom.Builder, b_curb: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	b_pole.base_col = Color(0.75, 0.72, 0.68)
	for i in range(0, lv.W, road_every):
		var rx = lv._cell(i, 0).x
		b_sidewalk.box(Vector3(rx - lv.cell * 0.5, 0.0, 0.0), Vector3(rx - 1.65, 0.14, th))
		b_curb.box(Vector3(rx - 1.65, 0.0, 0.0), Vector3(rx - 1.50, 0.14, th))
		b_sidewalk.box(Vector3(rx + 1.65, 0.0, 0.0), Vector3(rx + lv.cell * 0.5, 0.14, th))
		b_curb.box(Vector3(rx + 1.50, 0.0, 0.0), Vector3(rx + 1.65, 0.14, th))

		for pz in range(6, int(th - 6.0), 18):
			var px = rx - 1.85
			b_pole.box(Vector3(px - 0.09, 0.0, float(pz) - 0.09), Vector3(px + 0.09, 6.2, float(pz) + 0.09))
			b_pole.box(Vector3(px - 0.72, 5.6, float(pz) - 0.05), Vector3(px + 0.72, 5.72, float(pz) + 0.05))

	for j in range(0, lv.H, road_every):
		var rz = lv._cell(0, j).z
		b_sidewalk.box(Vector3(0.0, 0.0, rz - lv.cell * 0.5), Vector3(tw, 0.14, rz - 1.65))
		b_curb.box(Vector3(0.0, 0.0, rz - 1.65), Vector3(tw, 0.14, rz - 1.50))
		b_sidewalk.box(Vector3(0.0, 0.0, rz + 1.65), Vector3(tw, 0.14, rz + lv.cell * 0.5))
		b_curb.box(Vector3(0.0, 0.0, rz + 1.50), Vector3(tw, 0.14, rz + 1.65))

	for i in range(0, lv.W, road_every):
		for j in range(0, lv.H, road_every):
			var c_int = lv._cell(i, j)
			b_iron.box(c_int - Vector3(0.40, 0.0, 0.40), c_int + Vector3(0.40, 0.02, 0.40))

	var tree_positions = _suburb_build_trees(lv, road_every, tw, th, suburb_state)
	_suburb_build_leaves_and_puddles(lv, road_every, tw, th, tree_positions, suburb_state)

## 枯树：20~30 棵，rng 非网格散落在房子之间与人行道旁，CylinderMesh 深灰褐倾斜树干 + 3~5 根无叶斜枝

static func _suburb_build_trees(lv, road_every: int, tw: float, th: float,
	suburb_state: Dictionary) -> Array[Vector3]:
	var b_tree: Geom.Builder = suburb_state["b_tree"]
	var house_centers: Array = suburb_state["house_centers"]
	var tree_target = lv.rng.randi_range(22, 28)
	var tree_positions: Array[Vector3] = []

	var candidates: Array[Vector3] = []
	# 候选点 1：空置地块与房屋之间空隙（加随机偏移打破网格）
	var house_cells: Dictionary = suburb_state["house_cells"]
	for bi in range(int(ceil(lv.W / float(road_every)))):
		for bj in range(int(ceil(lv.H / float(road_every)))):
			for ci in range(road_every - 1):
				for cj in range(road_every - 1):
					var gx = bi * road_every + ci + 1
					var gz = bj * road_every + cj + 1
					if gx >= lv.W or gz >= lv.H:
						continue
					var key = "%d,%d" % [gx, gz]
					if not house_cells.has(key):
						var c = lv._cell(gx, gz)
						candidates.append(c + Vector3(lv.rng.randf_range(-1.5, 1.5), 0.0, lv.rng.randf_range(-1.5, 1.5)))

	# 候选点 2：沿人行道旁绿化带随机散落
	for _k in range(45):
		var road_idx = (lv.rng.randi() % maxi(1, int(ceil(lv.W / float(road_every))))) * road_every
		var rx = lv._cell(mini(lv.W - 1, road_idx), 0).x
		var side = -1.0 if lv.rng.randf() < 0.5 else 1.0
		var tx = clampf(rx + side * lv.rng.randf_range(2.05, 2.55), 2.0, tw - 2.0)
		var tz = lv.rng.randf_range(3.5, th - 3.5)
		candidates.append(Vector3(tx, 0.0, tz))

	var attempts = 0
	while tree_positions.size() < tree_target and attempts < 180 and not candidates.is_empty():
		attempts += 1
		var pick_idx = lv.rng.randi() % candidates.size()
		var pos: Vector3 = candidates[pick_idx]
		candidates.remove_at(pick_idx)

		var too_close = false
		for hc_v in house_centers:
			var hc: Vector3 = hc_v
			if pos.distance_to(hc) < 2.35:
				too_close = true
				break
		if too_close:
			continue
		for tp: Vector3 in tree_positions:
			if pos.distance_to(tp) < 3.6:
				too_close = true
				break
		if too_close:
			continue
		tree_positions.append(pos)

	for t_pos: Vector3 in tree_positions:
		var trunk_h = lv.rng.randf_range(3.0, 6.0)
		var trunk_r0 = lv.rng.randf_range(0.16, 0.23)
		var trunk_r1 = lv.rng.randf_range(0.07, 0.11)
		var trunk_mesh = CylinderMesh.new()
		trunk_mesh.bottom_radius = trunk_r0
		trunk_mesh.top_radius = trunk_r1
		trunk_mesh.height = trunk_h
		trunk_mesh.radial_segments = 7
		trunk_mesh.rings = 1

		var tilt_ang = lv.rng.randf_range(0.05, 0.14)
		var tilt_yaw = lv.rng.randf_range(0.0, TAU)
		var trunk_basis = Basis(Vector3.UP, tilt_yaw) * Basis(Vector3.RIGHT, tilt_ang)
		var trunk_center = t_pos + trunk_basis * Vector3(0.0, trunk_h * 0.5 - 0.08, 0.0)
		b_tree.base_col = Color(1.0, 0.98, 0.95) * lv.rng.randf_range(0.86, 1.14)
		_suburb_append_mesh(lv, b_tree, trunk_mesh, Transform3D(trunk_basis, trunk_center))

		# 3~5 根斜枝从树干上部伸出，无树叶
		var n_branches = lv.rng.randi_range(3, 5)
		for b_idx in range(n_branches):
			var attach_h = trunk_h * lv.rng.randf_range(0.55, 0.90)
			var attach_pt = t_pos + trunk_basis * Vector3(0.0, attach_h, 0.0)
			var br_len = lv.rng.randf_range(1.15, 2.25)
			var br_mesh = CylinderMesh.new()
			br_mesh.bottom_radius = lv.rng.randf_range(0.05, 0.075)
			br_mesh.top_radius = lv.rng.randf_range(0.015, 0.028)
			br_mesh.height = br_len
			br_mesh.radial_segments = 5
			br_mesh.rings = 1

			var br_yaw = (TAU * float(b_idx) / float(n_branches)) + lv.rng.randf_range(-0.42, 0.42)
			var br_pitch = lv.rng.randf_range(0.52, 1.02)
			var br_basis = trunk_basis * Basis(Vector3.UP, br_yaw) * Basis(Vector3.RIGHT, br_pitch)
			var br_center = attach_pt + br_basis * Vector3(0.0, br_len * 0.5 - 0.05, 0.0)
			_suburb_append_mesh(lv, b_tree, br_mesh, Transform3D(br_basis, br_center))

	return tree_positions

## 地面落叶（大量枯黄/枯褐小扁 BoxMesh，树下更密集，Builder 批量合并）与 2~4 个椭圆反光水洼（CylinderMesh 缩放 Y/X/Z）

static func _suburb_build_leaves_and_puddles(lv, road_every: int, tw: float, th: float,
	tree_positions: Array[Vector3],
	suburb_state: Dictionary) -> void:
	var b_leaf: Geom.Builder = suburb_state["b_leaf"]
	var house_centers: Array = suburb_state["house_centers"]

	var leaf_mesh = BoxMesh.new()
	leaf_mesh.size = Vector3(0.15, 0.012, 0.09)
	var leaf_palette = [
		Color(0.52, 0.40, 0.15),
		Color(0.45, 0.33, 0.14),
		Color(0.35, 0.23, 0.12),
		Color(0.28, 0.18, 0.10),
	]

	# 1. 树下密集落叶簇
	for tp: Vector3 in tree_positions:
		var cluster_n = lv.rng.randi_range(16, 24)
		for _i in range(cluster_n):
			var dist = lv.rng.randf_range(0.25, 2.35)
			var ang = lv.rng.randf_range(0.0, TAU)
			var l_pos = Vector3(tp.x + cos(ang) * dist, 0.145, tp.z + sin(ang) * dist)
			var l_yaw = lv.rng.randf_range(0.0, TAU)
			var l_scl = lv.rng.randf_range(0.75, 1.35)
			var l_basis = Basis(Vector3.UP, l_yaw).scaled(Vector3(l_scl, 1.0, l_scl))
			b_leaf.base_col = leaf_palette[lv.rng.randi() % leaf_palette.size()]
			_suburb_append_mesh(lv, b_leaf, leaf_mesh, Transform3D(l_basis, l_pos))

	# 2. 街道与庭院零散落叶
	for _k in range(220):
		var lx = lv.rng.randf_range(2.0, tw - 2.0)
		var lz = lv.rng.randf_range(2.0, th - 2.0)
		var l_pos = Vector3(lx, 0.015, lz)
		var inside_house = false
		for hc_v in house_centers:
			var hc: Vector3 = hc_v
			if Vector2(lx - hc.x, lz - hc.z).length() < 2.1:
				inside_house = true
				break
		if inside_house:
			continue
		var l_yaw = lv.rng.randf_range(0.0, TAU)
		var l_scl = lv.rng.randf_range(0.75, 1.40)
		var l_basis = Basis(Vector3.UP, l_yaw).scaled(Vector3(l_scl, 1.0, l_scl))
		b_leaf.base_col = leaf_palette[lv.rng.randi() % leaf_palette.size()]
		_suburb_append_mesh(lv, b_leaf, leaf_mesh, Transform3D(l_basis, l_pos))

	# 3. 水洼：2~4 个薄薄的反光面（低粗糙度、深色、略反光），扁 CylinderMesh，缩放变成椭圆
	var puddle_count = lv.rng.randi_range(2, 4)
	var puddle_mat = StandardMaterial3D.new()
	puddle_mat.albedo_color = Color(0.04, 0.05, 0.07)
	puddle_mat.roughness = 0.05
	puddle_mat.metallic = 0.35
	puddle_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	puddle_mat.metallic_specular = 0.90

	for p_idx in range(puddle_count):
		var road_i = (p_idx * 2 % maxi(1, int(ceil(lv.W / float(road_every))))) * road_every
		var px = lv._cell(mini(lv.W - 1, road_i), 0).x + lv.rng.randf_range(-0.85, 0.85)
		var pz = lv.rng.randf_range(8.0, th - 8.0)

		var cyl = CylinderMesh.new()
		cyl.top_radius = 1.15
		cyl.bottom_radius = 1.15
		cyl.height = 0.014
		cyl.radial_segments = 18
		cyl.rings = 1

		var puddle_mi = MeshInstance3D.new()
		puddle_mi.mesh = cyl
		puddle_mi.material_override = puddle_mat
		puddle_mi.position = Vector3(px, 0.008, pz)
		puddle_mi.rotation.y = lv.rng.randf_range(0.0, TAU)
		puddle_mi.scale = Vector3(lv.rng.randf_range(1.30, 1.85), lv.rng.randf_range(0.40, 0.65), lv.rng.randf_range(0.65, 0.92))
		lv.add_child(puddle_mi)

## 提交 Level 9 郊区专属合并几何与碰撞体

static func _suburb_commit_builders(lv, suburb_state: Dictionary) -> void:
	if suburb_state.is_empty():
		return
	var b_roof: Geom.Builder = suburb_state["b_roof"]
	var b_win_void: Geom.Builder = suburb_state["b_win_void"]
	var b_win_warm: Geom.Builder = suburb_state["b_win_warm"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]
	var b_door: Geom.Builder = suburb_state["b_door"]
	var b_floor_in: Geom.Builder = suburb_state["b_floor_in"]
	var b_sofa: Geom.Builder = suburb_state["b_sofa"]
	var b_tree: Geom.Builder = suburb_state["b_tree"]
	var b_leaf: Geom.Builder = suburb_state["b_leaf"]

	if not b_roof.is_empty():
		lv.add_child(b_roof.build(b_roof.mat))
	if not b_win_void.is_empty():
		lv.add_child(b_win_void.build(b_win_void.mat))
	if not b_win_warm.is_empty():
		lv.add_child(b_win_warm.build(b_win_warm.mat))
	if not b_door.is_empty():
		lv.add_child(b_door.build(b_door.mat))
	if not b_leaf.is_empty():
		lv.add_child(b_leaf.build(b_leaf.mat))

	lv._commit_boxes(b_floor_in)
	lv._commit_boxes(b_wood)
	lv._commit_boxes(b_sofa)
	lv._commit_boxes(b_tree)

## 将房屋局部坐标系下的轴对齐盒子变换到世界坐标并写入 Geom.Builder

static func _suburb_local_box(lv, b: Geom.Builder, house_xf: Transform3D, p0: Vector3, p1: Vector3) -> void:
	var wa = house_xf * p0
	var wb = house_xf * p1
	var wmin = Vector3(minf(wa.x, wb.x), minf(wa.y, wb.y), minf(wa.z, wb.z))
	var wmax = Vector3(maxf(wa.x, wb.x), maxf(wa.y, wb.y), maxf(wa.z, wb.z))
	b.box(wmin, wmax)

## 将 PrimitiveMesh（BoxMesh / CylinderMesh）经变换烘焙进 Geom.Builder（支持顶点色）

static func _suburb_append_mesh(lv, b: Geom.Builder, prim: PrimitiveMesh, xf: Transform3D) -> void:
	var arr = prim.get_mesh_arrays()
	if arr.is_empty():
		return
	var p_verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var p_norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var p_uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var p_idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var has_uv = p_uvs.size() == p_verts.size()
	if p_idx.size() >= 3:
		for k in range(0, p_idx.size(), 3):
			for ti in [p_idx[k], p_idx[k + 1], p_idx[k + 2]]:
				var v = xf * p_verts[ti]
				var n = (xf.basis * p_norms[ti]).normalized()
				b.verts.append(v)
				b.norms.append(n)
				b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))
				if b.use_col:
					b.cols.append(b.base_col)
	else:
		for ti in range(p_verts.size()):
			var v = xf * p_verts[ti]
			var n = (xf.basis * p_norms[ti]).normalized()
			b.verts.append(v)
			b.norms.append(n)
			b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))
			if b.use_col:
				b.cols.append(b.base_col)

static func _street_light(lv, c: Vector3) -> void:
	if bool(lv.get_meta("is_tile", false)):
		return
	var off = Vector3(1.8, 0, 0)
	var st_b = Geom.Builder.new()
	# 立柱
	st_b.box(Vector3(-0.06, 0, -0.06), Vector3(0.06, 5.0, 0.06))
	# 悬挑横臂
	st_b.box(Vector3(-0.75, 4.86, -0.04), Vector3(0.05, 4.94, 0.04))
	var pole = st_b.build(Geom.plain_material("pole", Color(0.2, 0.2, 0.22), 0.7))
	pole.position = c + off
	lv.add_child(pole)

	var lantern = Props.box_mesh(Vector3(0.35, 0.14, 0.25), Geom.plain_material("lantern_emissive", Color(0.88, 0.92, 0.98), 0.3, 1.2), Vector3(-0.65, 4.8, 0))
	pole.add_child(lantern)
	var l = OmniLight3D.new()
	l.light_color = lv.def.get("light_col", Color(0.75, 0.82, 0.91))
	l.light_energy = float(lv.def.get("light_e", 2.8))
	l.omni_range = 14.0
	l.position = c + off + Vector3(-0.65, 4.6, 0)
	lv.add_child(l)
	lv.light_pts.append(l.position)

# ------------------------------------------------------------------ 麦田

static func _gen_field(lv) -> void:
	var tw = lv.W * lv.cell
	var total_h = lv.H * lv.cell

	var road_off = float(lv.def.get("field_road_off", 0.5))
	var road_bend = float(lv.def.get("field_road_bend", 0.0))
	var crop_kind = str(lv.def.get("field_crop", "wheat"))
	var has_fence = bool(lv.def.get("field_fence", false))
	var hay_count = int(lv.def.get("field_hay", 0))
	var has_silo = bool(lv.def.get("field_silo", false))

	var road_base_x = tw * road_off
	var road_x_fn = func(z: float) -> float:
		var mid = total_h * 0.5
		var t: float
		if z <= mid:
			t = clampf((z - (-2.0)) / (mid - (-2.0)), 0.0, 1.0)
		else:
			t = clampf((total_h + 2.0 - z) / (total_h + 2.0 - mid), 0.0, 1.0)
		return road_base_x + road_bend * t

	# 土路构建（支持直线与折线）
	var fb = Geom.Builder.new()
	fb.use_col = true
	fb.base_col = Color(0.42, 0.33, 0.22)
	fb.mat = Geom.make_material("road10", Color(0.42, 0.33, 0.22), "noise", 5, 1.0, 1.6)
	if is_zero_approx(road_bend):
		fb.box(Vector3(road_base_x - 1.4, -0.02, -2), Vector3(road_base_x + 1.4, 0.01, total_h + 2))
	else:
		var road_slices = 24
		var z_step = (total_h + 4.0) / float(road_slices)
		for s in range(road_slices):
			var z0 = -2.0 + float(s) * z_step
			var z1 = -2.0 + float(s + 1) * z_step
			var rx0 = float(road_x_fn.call(z0))
			var rx1 = float(road_x_fn.call(z1))
			# 顶面（法线朝上）
			fb.quad(
				Vector3(rx0 - 1.4, 0.01, z0),
				Vector3(rx0 + 1.4, 0.01, z0),
				Vector3(rx1 + 1.4, 0.01, z1),
				Vector3(rx1 - 1.4, 0.01, z1),
				Vector3.UP
			)
			# 底面（法线朝下）
			fb.quad(
				Vector3(rx1 - 1.4, -0.02, z1),
				Vector3(rx1 + 1.4, -0.02, z1),
				Vector3(rx0 + 1.4, -0.02, z0),
				Vector3(rx0 - 1.4, -0.02, z0),
				Vector3.DOWN
			)

	# 大地
	var gb = Geom.Builder.new()
	gb.use_col = true
	gb.vert_hash = 0.1
	gb.base_col = Color(0.5, 0.45, 0.28)
	gb.mat = Geom.make_material("field10", Color(0.5, 0.45, 0.28), "noise", 6, 1.0, 3.0)
	gb.box(Vector3(-tw * 0.5, -0.6, -tw * 0.5), Vector3(tw * 1.5, 0, total_h + tw * 0.5), 4 | 8)
	# 地面铺到地图外半张图，可行走范围就得按地面算。
	# 否则夹取和隐形边界墙会停在 [0,tw] 的地图矩形上，玩家在还看得见麦子的地方就撞墙。
	lv.walk_bounds = Rect2(-tw * 0.5, -tw * 0.5, tw * 2.0, total_h + tw)
	var ground_mi: MeshInstance3D = gb.build(gb.mat)
	lv.add_child(ground_mi)
	ground_mi.add_child(Geom.add_collision(ground_mi))
	var road_mi: MeshInstance3D = fb.build(fb.mat)
	lv.add_child(road_mi)
	road_mi.add_child(Geom.add_collision(road_mi))

	# 边界墙（远）
	var boundary_builder = Geom.Builder.new()
	boundary_builder.box(Vector3(-20, -2, -20), Vector3(tw * 1.5 + 20, 0, -19))
	boundary_builder.box(Vector3(-20, -2, total_h + 19), Vector3(tw * 1.5 + 20, 0, total_h + 20))
	var boundary_mi: MeshInstance3D = boundary_builder.build(Geom.plain_material("field_boundary", Color(0.3, 0.28, 0.2)))
	lv.add_child(boundary_mi)
	boundary_mi.add_child(Geom.add_collision(boundary_mi))

	# 简易谷仓屋位置
	var shed_z = total_h * 0.4
	var sc = Vector3(float(road_x_fn.call(shed_z)) + 12.0, 0, shed_z)

	# 筒仓位置（若配置）
	var silo_pos = Vector3.INF
	if has_silo:
		var silo_z = total_h * 0.65
		var silo_x: float = float(road_x_fn.call(silo_z)) - 22.0
		if silo_x < 12.0:
			silo_x = float(road_x_fn.call(silo_z)) + 22.0
		silo_pos = Vector3(silo_x, 0, silo_z)

		var silo = Node3D.new()
		silo.position = silo_pos
		var body_m = CylinderMesh.new()
		body_m.top_radius = 2.4
		body_m.bottom_radius = 2.4
		body_m.height = 9.0
		var body_mi = MeshInstance3D.new()
		body_mi.mesh = body_m
		body_mi.position = Vector3(0, 4.5, 0)
		body_mi.material_override = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.72, 0.72, 0.70))
		silo.add_child(body_mi)

		var roof_m = CylinderMesh.new()
		roof_m.top_radius = 0.0
		roof_m.bottom_radius = 2.6
		roof_m.height = 3.2
		var roof_mi = MeshInstance3D.new()
		roof_mi.mesh = roof_m
		roof_mi.position = Vector3(0, 10.6, 0)
		roof_mi.material_override = Geom.plain_material("silo_roof", Color(0.38, 0.40, 0.44), 0.8)
		silo.add_child(roof_mi)

		var s_body = StaticBody3D.new()
		s_body.collision_layer = Geom.LAYER_WORLD
		var s_col = CollisionShape3D.new()
		var c_shape = CylinderShape3D.new()
		c_shape.radius = 2.5
		c_shape.height = 10.0
		s_col.shape = c_shape
		s_col.position = Vector3(0, 5.0, 0)
		s_body.add_child(s_col)
		silo.add_child(s_body)
		lv.add_child(silo)

	# 作物生成（wheat / corn / none）
	if crop_kind != "none":
		_crops(lv, tw, total_h, road_x_fn, crop_kind, sc, silo_pos)

	# 栅栏批处理生成（木桩 + 双层横杆）
	if has_fence:
		var fb_fence = Geom.Builder.new()
		fb_fence.mat = Geom.plain_material("wood_fence", Color(0.48, 0.35, 0.22), 0.95)
		var dz = 3.0
		var n_posts = int(total_h / dz)
		for side in [-1.0, 1.0]:
			for k in range(n_posts + 1):
				var z0 = float(k) * dz
				var rx0: float = float(road_x_fn.call(z0)) + side * 1.8
				# 立柱
				fb_fence.box(Vector3(rx0 - 0.06, 0, z0 - 0.06), Vector3(rx0 + 0.06, 1.2, z0 + 0.06))
				# 两道横杆
				if k < n_posts:
					var z1 = float(k + 1) * dz
					var rx1: float = float(road_x_fn.call(z1)) + side * 1.8
					var rx_min = minf(rx0, rx1)
					var rx_max = maxf(rx0, rx1)
					fb_fence.box(Vector3(rx_min - 0.04, 0.45, z0), Vector3(rx_max + 0.04, 0.55, z1))
					fb_fence.box(Vector3(rx_min - 0.04, 0.88, z0), Vector3(rx_max + 0.04, 0.98, z1))
		var fence_mi: MeshInstance3D = fb_fence.build(fb_fence.mat)
		lv.add_child(fence_mi)
		fence_mi.add_child(Geom.add_collision(fence_mi))

	# 散落干草捆（MultiMesh 批处理 + 躺倒圆柱体）
	if hay_count > 0:
		var hay_mm = MultiMesh.new()
		hay_mm.transform_format = MultiMesh.TRANSFORM_3D
		var cyl_m = CylinderMesh.new()
		cyl_m.top_radius = 0.6
		cyl_m.bottom_radius = 0.6
		cyl_m.height = 1.4
		cyl_m.material = Geom.plain_material("hay_mat", Color(0.80, 0.68, 0.35), 0.95)
		hay_mm.mesh = cyl_m
		hay_mm.instance_count = hay_count
		var hay_body = StaticBody3D.new()
		hay_body.collision_layer = Geom.LAYER_WORLD
		var placed_hay = 0
		for _try in range(hay_count * 10):
			if placed_hay >= hay_count:
				break
			var hx = lv.rng.randf_range(lv.cell * 2.0, tw - lv.cell * 2.0)
			var hz = lv.rng.randf_range(lv.cell * 2.0, total_h - lv.cell * 2.0)
			var rx = float(road_x_fn.call(hz))
			if absf(hx - rx) < 3.2:
				continue
			if absf(hx - sc.x) < 5.0 and absf(hz - sc.z) < 5.0:
				continue
			if has_silo and absf(hx - silo_pos.x) < 5.0 and absf(hz - silo_pos.z) < 5.0:
				continue
			var t = Transform3D()
			t.origin = Vector3(hx, 0.6, hz)
			t = t.rotated(Vector3.FORWARD, PI * 0.5)
			t = t.rotated(Vector3.UP, lv.rng.randf() * TAU)
			hay_mm.set_instance_transform(placed_hay, t)
			var col_node = CollisionShape3D.new()
			var c_shape = BoxShape3D.new()
			c_shape.size = Vector3(1.4, 1.2, 1.2)
			col_node.shape = c_shape
			col_node.transform = t
			hay_body.add_child(col_node)
			placed_hay += 1
		for k in range(placed_hay, hay_count):
			hay_mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -50, 0)))
		var hay_mmi = MultiMeshInstance3D.new()
		hay_mmi.multimesh = hay_mm
		lv.add_child(hay_mmi)
		hay_mmi.add_child(hay_body)

	# 可走点位沿路与田间
	for i in range(lv.W):
		for j in range(lv.H):
			var c = lv._cell(i, j)
			if absf(c.x - float(road_x_fn.call(c.z))) < 3.0:
				lv.walk_pts.append(c + Vector3(0, 1, 0))
	for n2 in range(80):
		var rx = lv.rng.randf() * tw
		var rz = lv.rng.randf() * total_h
		lv.walk_pts.append(Vector3(rx, 1, rz))

	lv.spawn_cell = Vector3(float(road_x_fn.call(4.0)), 0, 4)
	lv.main_axis = Vector3.FORWARD

	# 简易谷仓屋（采用自然木材质感与屋檐结构，消除简化方块感）
	var shed = Geom.Builder.new()
	shed.mat = Geom.make_material("shed10", Color(0.40, 0.30, 0.22), "wood", 12, 0.95, 2.0)
	shed.box(sc + Vector3(-3, 0, -2.5), sc + Vector3(3, 3.0, 2.5))
	shed.box(sc + Vector3(-3.2, 3.0, -2.7), sc + Vector3(3.2, 3.35, 2.7))
	var shed_mi: MeshInstance3D = shed.build(shed.mat)
	lv.add_child(shed_mi)
	shed_mi.add_child(Geom.add_collision(shed_mi))

	# 路牌
	var s = Props.sign("土路 → 城区", "Dirt road → City", 2.3)
	s.position = Vector3(float(road_x_fn.call(12.0)) + 2.0, 0, 12)
	lv.add_child(s)

static func _crops(lv, tw: float, th: float, road_x_fn: Callable, crop_kind: String, shed_pos: Vector3, silo_pos: Vector3) -> void:
	# 三片交叉面作物：每株由 3 个互成 60° 的四边形组成，贴图裁形
	var wmat = ShaderMaterial.new()
	wmat.shader = load("res://assets/shaders/wheat.gdshader")
	wmat.set_shader_parameter("wheat_tex", Geom.wheat_albedo())
	wmat.set_shader_parameter("alpha_scissor", 0.45)

	var hw = 0.62          # 半宽
	var hh = 0.55          # 半高
	if crop_kind == "corn":
		# 玉米：更高杆状作物，调高 hh 并换青绿色
		hh = 1.10
		hw = 0.50
		wmat.set_shader_parameter("tint_color", Color(0.40, 0.56, 0.22, 1.0))
	else:
		wmat.set_shader_parameter("tint_color", Color(1.0, 1.0, 1.0, 1.0))

	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(3):
		var a = float(k) * PI / 3.0
		var dx = cos(a) * hw
		var dz = sin(a) * hw
		var p0 = Vector3(-dx, -hh, -dz)
		var p1 = Vector3(dx, -hh, dz)
		var p2 = Vector3(dx, hh, dz)
		var p3 = Vector3(-dx, hh, -dz)
		var n = Vector3(-sin(a), 0.0, cos(a))
		st.set_normal(n); st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
		st.set_normal(n); st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_normal(n); st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_normal(n); st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
	var mesh = st.commit()
	mesh.surface_set_material(0, wmat)

	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	var count = 52000
	mm.instance_count = count
	var step = 1.15
	var placed = 0
	for i in range(count):
		var x = lv.rng.randf_range(-8.0, tw + 8.0)
		var z = lv.rng.randf_range(-8.0, th + 8.0)
		var rx = float(road_x_fn.call(z))
		if absf(x - rx) < 2.2:
			continue                       # 不种在路上
		if shed_pos.is_finite() and absf(x - shed_pos.x) < 4.0 and absf(z - shed_pos.z) < 4.0:
			continue
		if silo_pos.is_finite() and absf(x - silo_pos.x) < 4.0 and absf(z - silo_pos.z) < 4.0:
			continue
		var t: Transform3D = Transform3D()
		t.origin = Vector3(x, hh, z)
		t = t.rotated(Vector3.UP, lv.rng.randf() * TAU)
		var s = lv.rng.randf_range(0.85, 1.25) * (step / 1.15)
		t = t.scaled(Vector3(s, s * lv.rng.randf_range(0.9, 1.15), s))
		mm.set_instance_transform(placed, t)
		placed += 1
	for i in range(placed, count):
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -50, 0)))
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mmi)
