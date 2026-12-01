# 室内层级生成器：迷宫/办公/酒店/浴室/管道/图书馆/车站/商场/仓库/机库/走廊/枢纽/住宅。
# 由 level.gd 抽出；不持有状态，所有关卡状态通过第一个参数 lv（Level 节点）访问。
# 入口由 level.gd 里同名的转发函数调用。
extends RefCounted

# ---- 与 level.gd 同源的常量 ----
const ModelsDB := preload("res://scripts/world/models.gd")

const DetailBuilder := preload("res://scripts/world/detail_builder.gd")
# 模型批处理：同一模型摆几十次时合并成 MultiMesh，省 draw call

const PropBatch := preload("res://scripts/world/prop_batch.gd")

const HOTEL_CORRIDOR := 5.0     # 走廊净宽

const HOTEL_ROOM_D := 5.0       # 客房进深

const HOTEL_ROOM_W := 4.0       # 客房开间

const HOTEL_DOOR_W := 1.0       # 门洞宽

const HOTEL_DOOR_H := 2.2

## 摆一个模块化套件部件。没有该模型就什么都不做（调用方负责回退）。
## rot_y / scl 可选。返回节点或 null。

static func _gen_maze(lv) -> void:
	if str(lv.def.get("id", "")) == "L7":
		lv._gen_ocean()
		return
	# Prim 生成 + 按密度拆墙成环
	lv.grid.clear()
	for i in range(lv.W):
		lv.grid.append([])
		for j in range(lv.H):
			lv.grid[i].append(false)
	var start_i = lv.W / 2
	var start_j = lv.H / 2
	lv.grid[start_i][start_j] = true
	var frontier = []
	lv._add_frontier(start_i, start_j, frontier)
	while not frontier.is_empty():
		var f = frontier[lv.rng.randi() % frontier.size()]
		frontier.erase(f)
		var fi: int = f[0]; var fj: int = f[1]
		if lv.grid[fi][fj]:
			continue
		lv.grid[fi][fj] = true
		# 打通到已访问邻居
		var nb = lv._visited_neighbors(fi, fj)
		if not nb.is_empty():
			var pick = nb[lv.rng.randi() % nb.size()]
			lv._set_wall(fi, fj, pick[0], pick[1], false)
		lv._add_frontier(fi, fj, frontier)
	# 额外拆墙（环）
	var density = float(lv.def.get("density", 0.4))
	for i in range(lv.W):
		for j in range(lv.H):
			for d in [[1, 0], [0, 1]]:
				var ni: int = i + int(d[0]); var nj: int = j + int(d[1])
				if ni >= lv.W or nj >= lv.H:
					continue
				if lv.rng.randf() < density * 0.55:
					lv._set_wall(i, j, ni, nj, false)
	# 补出可走集合与墙
	lv._rebuild_walls()

	# 基地要在几何前先开孔（Gen_maze 里先记录，主流程 _place_bases 再装饰）
	lv._carve_base_rooms()

	# 网格 → 几何与点位
	# 无限延伸的层：**跳过所有贴着块边界的墙**。
	# 因为每块都会在自己边界上围一圈墙，拼贴之后块与块之间就出现一堵
	# 贯穿整个场景的墙 —— 路被堵死，一眼就看出边界。
	# 去掉边界墙后，相邻块的内部通道自然接得上，看起来是连续的。
	var inf = bool(lv.def.get("infinite", false))
	# 挑几面隔墙开成门。必须在建墙之前——_wall_with_door() 会把这些墙切成
	# 「左垛 + 右垛 + 门楣」，中间留门洞；放在后面就来不及了。
	lv._pick_door_walls(int(lv.def.get("doors", 8)))
	var wall_builder = lv._b("wall")
	var floor_builder = lv._b("floor")
	var ceil_builder = lv._b("ceil")
	# LOOK3：L0 用确定性间距布灯（每 4~6 个可走格点一盏），随机掷点会造成
	# 有的走廊三步一灯、有的整段黑透。light_every=0 时保持旧的 light_chance 行为。
	var light_every := int(lv.def.get("light_every", 0))
	var light_run := 0
	var light_next := 5
	for i in range(lv.W):
		for j in range(lv.H):
			var c = lv._cell(i, j)
			if lv.grid[i][j]:
				lv.walk_pts.append(c)
			# 四面墙（只生成一侧避免重复）
			if (not inf or i > 0) and lv._wall_between(i, j, i - 1, j):
				if not lv._wall_with_door(wall_builder, i, j, i - 1, j):
					wall_builder.box(Vector3(c.x - lv.cell/2 - 0.15, 0, c.z - lv.cell/2 - 0.15),
						Vector3(c.x - lv.cell/2 + 0.15, lv.wall_h, c.z + lv.cell/2 + 0.15))
			if (not inf or j > 0) and lv._wall_between(i, j, i, j - 1):
				if not lv._wall_with_door(wall_builder, i, j, i, j - 1):
					wall_builder.box(Vector3(c.x - lv.cell/2 - 0.15, 0, c.z - lv.cell/2 - 0.15),
						Vector3(c.x + lv.cell/2 + 0.15, lv.wall_h, c.z - lv.cell/2 + 0.15))
			if i == lv.W - 1 and (not inf) and lv._wall_between(i, j, i + 1, j):
				wall_builder.box(Vector3(c.x + lv.cell/2 - 0.15, 0, c.z - lv.cell/2 - 0.15),
					Vector3(c.x + lv.cell/2 + 0.15, lv.wall_h, c.z + lv.cell/2 + 0.15))
			if j == lv.H - 1 and (not inf) and lv._wall_between(i, j, i, j + 1):
				wall_builder.box(Vector3(c.x - lv.cell/2 - 0.15, 0, c.z + lv.cell/2 - 0.15),
					Vector3(c.x + lv.cell/2 + 0.15, lv.wall_h, c.z + lv.cell/2 + 0.15))
			# 灯光
			if light_every > 0:
				if lv.grid[i][j]:
					light_run += 1
					if light_run >= light_next:
						# 贴顶安装：灯盘壳体上沿顶到天花板，中间不留缝
						lv._make_light(c + Vector3(0, lv.wall_h - 0.12, 0), false)
						light_run = 0
						light_next = light_every - 1 + int(lv.rng.randi() % 3)
			else:
				var lc = float(lv.def.get("light_chance", 0.3))
				if lv.grid[i][j] and lv.rng.randf() < lc:
					lv._make_light(c + Vector3(0, lv.wall_h - 0.35, 0), false)
	# 地板/天花整面
	var tw = lv.W * lv.cell; var th = lv.H * lv.cell
	floor_builder.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	if not lv.def.get("no_ceil", false):
		ceil_builder.box(Vector3(-1, lv.wall_h, -1), Vector3(tw + 1, lv.wall_h + 0.6, th + 1), 8 | 4)
	lv._commit(wall_builder, floor_builder, ceil_builder)
	# 门板是独立节点（要绕合页转），只能放在合批之后
	lv._place_doors()

	# 仓库柱（garage）
	if lv.builder == "garage":
		lv._columns()
	# 管道（L1/L2 头顶）
	if str(lv.def.get("id", "")) in ["L1", "L2"]:
		lv._pipes()
	# 装饰
	if bool(lv.def.get("remodel", false)) or str(lv.def.get("id", "")) == "L0B":
		lv._remodel_deco()
	match str(lv.def.get("id", "")):
		"L0":
			lv._wallpaper_trim(Color(0.35, 0.32, 0.28))
		"L3":
			lv._server_racks()
		"L4":
			_office_deco(lv)
		"L5":
			_hotel_deco(lv)
		"L10":
			pass
	# 出生点：中心格
	lv.spawn_cell = lv._cell(start_i, start_j)
	lv.main_axis = Vector3.RIGHT

## 取全局缓存的真实 PBR 材质。
## 旧代码每取一次材质都会消耗一个 rng 值，这里照旧消耗一次：
## 否则随机序列会整体漂移，层级布局、出口位置、实体分布全都跟着变。

static func _office_deco(lv) -> void:
	if lv.walk_pts.is_empty():
		return
	# 工位：真桌子 + 真转椅。桌子随机朝四个方向，椅子摆在桌子正面、面朝桌子。
	var pb = PropBatch.new()
	for n2 in range(30):
		var c: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		if c.distance_to(lv.player_spawn) < 2.0:
			continue
		var yaw = float(lv.rng.randi() % 4) * PI * 0.5
		var dir = Vector3(sin(yaw), 0, cos(yaw))
		pb.add("prop_desk_metal", c, yaw, true)
		pb.add("prop_office_chair", c + dir * 0.95, yaw + PI, false)
	# 打印机：每台都是几十个网格，只放几台，靠批处理压成几个 draw call
	for n2 in range(3):
		var cp: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		if cp.distance_to(lv.player_spawn) < 2.0:
			continue
		pb.add("prop_printer", cp, float(lv.rng.randi() % 4) * PI * 0.5, false)
	# 垃圾桶：金属圆桶，靠墙随意放
	for n2 in range(8):
		var ct: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		if ct.distance_to(lv.player_spawn) < 2.0:
			continue
		pb.add("prop_trash_can_metal", ct, lv.rng.randf() * TAU, false)
	if not "--noprops" in OS.get_cmdline_user_args():
		pb.flush(lv)
	# 售货机（没有对应模型，保留程序化）
	for n2 in range(10):
		var c2: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		var v = Props.vending(Color(0.55 + lv.rng.randf() * 0.2, 0.6, 0.75))
		v.position = c2 + Vector3(lv.rng.randf_range(-1.5, 1.5), 0, lv.rng.randf_range(-1.5, 1.5))
		lv.add_child(v)
	# 饮水机：桶装水机，外观走 prop_water_cooler 模型，交互（接杏仁水）在 ContainerProp 里
	for n2 in range(6):
		var c3: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		var f = Props.container("fountain", ["almond", "almond"])
		f.position = c3 + Vector3(lv.rng.randf_range(-1.5, 1.5), 0, lv.rng.randf_range(-1.5, 1.5))
		lv.add_child(f)
	# 办公电脑：有的图形界面，有的只有命令行（Wiki: Object 13 办公终端）
	for n2 in range(8):
		var c4: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		var os: String = "freedos" if lv.rng.randf() < 0.4 else str(["reactos", "free95", "classic"][lv.rng.randi() % 3])
		var pc = Props.computer(os)
		pc.position = c4 + Vector3(lv.rng.randf_range(-1.5, 1.5), 0, lv.rng.randf_range(-1.5, 1.5))
		pc.rotation.y = lv.rng.randf() * PI * 2
		lv.add_child(pc)

## 走廊挂画：原著里 1930 年代的走廊墙上挂着一幅幅肖像画。
## 只挂在**主廊两侧客房前墙**的走廊面上，位置避开隔墙与门洞，保证不穿模。
## corr_z 是主廊中心线；没有传参数（旧迷宫路径）时直接跳过。

static func _hotel_deco(lv, corr_z: Array = [], tw := 0.0, th := 0.0) -> void:
	if corr_z.is_empty() or tw <= 0.0 or th <= 0.0:
		return
	var half = HOTEL_CORRIDOR * 0.5
	var wall_half = 0.11                 # _hotel_wall 墙厚 0.22 的一半
	var frame_mat = Geom.plain_material("hotel_frame", Color(0.24, 0.16, 0.10), 0.7)
	var canvases: Array = []
	for k in range(4):
		# 画芯用暗调（深褐）：走廊本身很亮，浅色画芯会被曝光拉成一片白板
		canvases.append(Geom.plain_material("paint5_%d" % k,
			Color(0.20, 0.15, 0.12) * (0.55 + float(k) * 0.30), 0.95))

	# 确保长廊两侧墙每隔约 6m 有一幅挂画（y=1.6，0.7×0.5）
	var count = 0
	for cz: float in corr_z:
		for side: float in [-1.0, 1.0]:
			var z_near: float = cz + side * half
			var z_far: float = z_near + side * HOTEL_ROOM_D
			if z_far < 1.0 or z_far > th - 1.0 or z_near < 1.0 or z_near > th - 1.0:
				continue
			var inward = Vector3(0, 0, -side)          # 由墙面指向走廊内侧
			var face = cz + side * half - side * wall_half
			var px = 4.0
			while px < tw - 4.0:
				# 锅炉房占了东北角，避开那里
				if not (px > tw - 10.0 and cz > th - 10.0):
					var at = Vector3(px, 1.60, face)
					lv.add_child(Props.box_mesh(Vector3(0.70, 0.50, 0.05), frame_mat, at + inward * 0.025))
					lv.add_child(Props.box_mesh(Vector3(0.58, 0.38, 0.03),
						canvases[count % canvases.size()], at + inward * 0.062))
					count += 1
				px += 6.0

static func _decorate_garage(lv) -> void:
	pass

## =====================================================================================
## 空办公室（Level 4）
##
## 和迷宫完全不同的空间逻辑：**正规吊顶网格 + 工位隔间阵列 + 成排日光灯**。
## 迷宫是"窄通道 + 到处是墙"，办公室是"开阔大平层 + 成组的矮隔断"。
## =====================================================================================

static func _gen_office(lv) -> void:
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	lv._init_grid_open()

	# 地板 + 正规吊顶（比走廊高一档，办公室层高更大）
	var fb = lv._b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	var cb = lv._b("ceil")
	cb.box(Vector3(-1, lv.wall_h, -1), Vector3(tw + 1, lv.wall_h + 0.5, th + 1), 8 | 4)
	lv._commit(Geom.Builder.new(), fb, cb)

	# 外墙：L4 是无限拼贴层，每块都围一圈墙会在块与块之间露出边界，所以跳过。
	var wb = lv._b("wall")
	if not lv.def.get("infinite", false):
		wb.box(Vector3(-1, 0, -1), Vector3(tw + 1, lv.wall_h, 0), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, th), Vector3(tw + 1, lv.wall_h, th + 1), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, 0), Vector3(0, lv.wall_h, th), 4 | 16 | 32)
		wb.box(Vector3(tw, 0, 0), Vector3(tw + 1, lv.wall_h, th), 4 | 16 | 32)
	# 几道把大平层切开的整墙（但要留出宽通道，不是迷宫）
	var part = Geom.Builder.new()
	part.mat = wb.mat
	for k in range(1, 4):
		var z = th * float(k) / 4.0
		# 每道墙留一个宽口
		var gap = lv.rng.randf_range(0.25, 0.6)
		part.box(Vector3(0, 0, z), Vector3(tw * gap, lv.wall_h, z + 0.2))
		part.box(Vector3(tw * (gap + 0.18), 0, z), Vector3(tw, lv.wall_h, z + 0.2))
	if not part.is_empty():
		var pmi: MeshInstance3D = part.build(part.mat)
		lv.add_child(pmi)
		pmi.add_child(Geom.add_collision(pmi))
	lv._commit_boxes(wb)

	# 踢脚线：办公层墙脚 10cm 高的深色条
	var baseboard = Geom.Builder.new()
	baseboard.mat = Geom.plain_material("baseboard_office", Color(0.18, 0.18, 0.20), 0.6)
	baseboard.box(Vector3(-1, 0, 0.0), Vector3(tw + 1, 0.10, 0.02))
	baseboard.box(Vector3(-1, 0, th - 0.02), Vector3(tw + 1, 0.10, th))
	baseboard.box(Vector3(0.0, 0, 0), Vector3(0.02, 0.10, th))
	baseboard.box(Vector3(tw - 0.02, 0, 0), Vector3(tw, 0.10, th))
	for k in range(1, 4):
		var z = th * float(k) / 4.0
		var gap = lv.rng.randf_range(0.25, 0.6)
		baseboard.box(Vector3(0, 0, z - 0.02), Vector3(tw * gap, 0.10, z + 0.22))
		baseboard.box(Vector3(tw * (gap + 0.18), 0, z - 0.02), Vector3(tw, 0.10, z + 0.22))
	if not baseboard.is_empty():
		var bmi: MeshInstance3D = baseboard.build(baseboard.mat)
		lv.add_child(bmi)

	# 工位隔间：隔断本身是建筑构件，继续用程序化网格合并；
	# 桌面和转椅换成下载来的真模型，靠 PropBatch 合并成 MultiMesh。
	var cub = Geom.Builder.new()
	cub.mat = wb.mat
	var cubicle_slots: Array = []
	var desk_pb = PropBatch.new()

	for i in range(2, lv.W - 3, 4):
		for j in range(2, lv.H - 3, 4):
			var c = lv._cell(i, j)
			var h = 1.45    # 矮隔断：能看到对面，和迷宫的实心墙完全不同
			# 一个工位的三面隔断（留一个口进出）
			cub.box(Vector3(c.x - 1.6, 0, c.z - 1.6), Vector3(c.x + 1.6, h, c.z - 1.5))
			cub.box(Vector3(c.x - 1.6, 0, c.z + 1.5), Vector3(c.x + 1.6, h, c.z + 1.6))
			cub.box(Vector3(c.x - 1.6, 0, c.z - 1.6), Vector3(c.x - 1.5, h, c.z + 1.6))
			cubicle_slots.append(c)

			# 办公桌（桌面朝 +Z）+ 转椅（在桌子正面，面朝桌子）
			var d_center = c + Vector3(0, 0, -0.4)
			desk_pb.add("prop_desk_metal", d_center, 0.0, true)
			desk_pb.add("prop_office_chair", d_center + Vector3(0, 0, 0.95), PI, false)

	if not cub.is_empty():
		var cmi: MeshInstance3D = cub.build(cub.mat)
		lv.add_child(cmi)
		cmi.add_child(Geom.add_collision(cmi))
	desk_pb.flush(lv)

	# 沿墙每 6 米一个文件柜 (外墙四周与隔墙两侧)：真模型，整批合并
	var cab_pb = PropBatch.new()
	var cab_d = 0.49        # 模型进深，柜背贴墙
	for x in range(4, int(tw - 4.0), 6):
		# 南外墙 (z = 0)：正面朝 +Z
		cab_pb.add("prop_cabinet", Vector3(float(x), 0, 0.05 + cab_d * 0.5), 0.0, true)
		# 北外墙 (z = th)：正面朝 -Z
		cab_pb.add("prop_cabinet", Vector3(float(x), 0, th - 0.05 - cab_d * 0.5), PI, true)
	for z in range(4, int(th - 4.0), 6):
		# 西外墙 (x = 0)：正面朝 +X
		cab_pb.add("prop_cabinet", Vector3(0.05 + cab_d * 0.5, 0, float(z)), PI * 0.5, true)
		# 东外墙 (x = tw)：正面朝 -X
		cab_pb.add("prop_cabinet", Vector3(tw - 0.05 - cab_d * 0.5, 0, float(z)), -PI * 0.5, true)
	# 内隔墙沿线
	for k in range(1, 4):
		var pz = th * float(k) / 4.0
		for x in range(6, int(tw - 6.0), 6):
			cab_pb.add("prop_cabinet", Vector3(float(x), 0, pz + 0.22 + cab_d * 0.5), 0.0, true)
	cab_pb.flush(lv)

	# 会议室：在开阔区域布置一间带长会议桌 + 一圈会议椅 + 墙面白板的独立会议室
	var conf_center = lv._cell(5, 5)
	var conf_table_b = Geom.Builder.new()
	conf_table_b.mat = Geom.plain_material("conf_table_wood", Color(0.38, 0.24, 0.16), 0.65)
	# 长桌 4.2m x 1.4m x 0.74m
	conf_table_b.box(conf_center + Vector3(-2.1, 0.70, -0.7), conf_center + Vector3(2.1, 0.74, 0.7))
	conf_table_b.box(conf_center + Vector3(-1.8, 0, -0.3), conf_center + Vector3(-1.5, 0.70, 0.3))
	conf_table_b.box(conf_center + Vector3(1.5, 0, -0.3), conf_center + Vector3(1.8, 0.70, 0.3))
	conf_table_b.box(conf_center + Vector3(-1.5, 0.32, -0.05), conf_center + Vector3(1.5, 0.38, 0.05))
	var c_tmi: MeshInstance3D = conf_table_b.build(conf_table_b.mat)
	lv.add_child(c_tmi)
	c_tmi.add_child(Geom.add_collision(c_tmi))

	# 会议室一圈椅子 (10 把)：真椅子，朝会议桌
	var conf_pb = PropBatch.new()
	for side_k in range(4):
		var x_off = -1.5 + float(side_k) * 1.0
		conf_pb.add("prop_chair_school", conf_center + Vector3(x_off, 0, -1.05), 0.0, false)
		conf_pb.add("prop_chair_school", conf_center + Vector3(x_off, 0, 1.05), PI, false)
	conf_pb.add("prop_chair_school", conf_center + Vector3(-2.4, 0, 0), PI * 0.5, false)
	conf_pb.add("prop_chair_school", conf_center + Vector3(2.4, 0, 0), -PI * 0.5, false)
	conf_pb.flush(lv)

	# 会议室墙面白板：真模型，挂在 0.95 米高（不是落地家具，所以不落地）
	lv._spawn_model("prop_whiteboard", conf_center + Vector3(0, 0.95, -3.2), false, 0.0)

	# 每个区域两台饮水机 (共4个分区，总计8台)：真模型
	var cooler_pb = PropBatch.new()
	for zone_idx in range(4):
		var z_min = th * float(zone_idx) / 4.0
		var z_max = th * float(zone_idx + 1) / 4.0
		for m in range(2):
			var wx = tw * (0.30 if m == 0 else 0.70)
			var wz = (z_min + z_max) * 0.5 + float(m - 0.5) * 4.0
			cooler_pb.add("prop_water_cooler", Vector3(wx, 0, wz), lv.rng.randf() * TAU, true)
	cooler_pb.flush(lv)

	# 挑选重点工位摆放精细 CRT 终端
	cubicle_slots.shuffle()
	for k in range(mini(6, cubicle_slots.size())):
		var hc: Vector3 = cubicle_slots[k]
		if ModelsDB.has("user_crt"):
			var pc_node = lv._spawn_model("user_crt", hc + Vector3(0, 0.74, -0.4), false)
			if pc_node:
				pc_node.rotation.y = 0.0

	# 日光灯：成排规则分布，适度照明避免过曝
	for i in range(3, lv.W - 1, 4):
		for j in range(3, lv.H - 1, 4):
			var lamp = lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.35, 0), false)
			lamp.light_energy = float(lv.def.get("light_e", 2.0))
			lamp.omni_range = lv.cell * 2.0

	# 可走点：整个平层（避开隔断中心）
	for i in range(lv.W):
		for j in range(lv.H):
			lv.walk_pts.append(lv._cell(i, j))

	# 补齐办公室陈设（售货机、战利品喷泉、电脑终端）
	_office_deco(lv)

	# 天花通风口 + 管道
	lv._pipes()
	lv.spawn_cell = lv._cell(2, 2)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 管道层（Level 2）
##
## 空间逻辑：**窄通道网格 + 头顶密集管网 + 蒸汽阀**。
## 比迷宫更规整（走廊都是直的、等宽），但天花板极低、管道压到头顶。
## =====================================================================================

static func _gen_pipes(lv) -> void:
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	lv._init_grid_open()

	var fb = lv._b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	# 管道层天花板是**金属格栅**感，颜色偏暗
	var cb = lv._b("ceil")
	cb.box(Vector3(-1, lv.wall_h, -1), Vector3(tw + 1, lv.wall_h + 0.4, th + 1), 8 | 4)
	lv._commit(Geom.Builder.new(), fb, cb)

	# ---- 规整的走廊网格 ----
	# 横竖每 3 格一条通道，通道交叉成网格；通道以外的格子是实心墙。
	# 上一版这里是错的：写了个空的双层循环（内层只 pass），
	# 然后横向隔墙一刀切满整宽、没留门洞 —— 结果整层被切成互不相通的死巷，
	# 出生点正好落在墙里，画面全黑。这一版用 grid 先算好通道，再按格建墙。
	var is_corridor = func(i: int, j: int) -> bool:
		return (i % 3 == 1) or (j % 3 == 1)

	# 先把通道标出来，非通道格子从 walk_pts 里排除
	for i in range(lv.W):
		for j in range(lv.H):
			lv.grid[i][j] = is_corridor.call(i, j)

	var wb = lv._b("wall")
	# 实心墙块
	for i in range(lv.W):
		for j in range(lv.H):
			if lv.grid[i][j]:
				continue
			var c = lv._cell(i, j)
			wb.box(Vector3(c.x - lv.cell * 0.5, 0, c.z - lv.cell * 0.5),
				Vector3(c.x + lv.cell * 0.5, lv.wall_h, c.z + lv.cell * 0.5))
	# 外墙：无限延伸的层**不能**有外墙 —— 每块拼贴都围一圈的话，
	# 玩家走一段就撞墙，"无限"是假的。边界由拼贴本身衔接。
	if not lv.def.get("infinite", false):
		wb.box(Vector3(-1, 0, -1), Vector3(tw + 1, lv.wall_h, 0), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, th), Vector3(tw + 1, lv.wall_h, th + 1), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, 0), Vector3(0, lv.wall_h, th), 4 | 16 | 32)
		wb.box(Vector3(tw, 0, 0), Vector3(tw + 1, lv.wall_h, th), 4 | 16 | 32)
	lv._commit_boxes(wb)

	# 头顶密集管网：横竖都有，压得很低
	lv._pipes()
	# 阀门与压力表（用配电箱顶替）
	for k in range(int(lv.W * lv.H * 0.02)):
		var ci = lv.rng.randi_range(1, lv.W - 2)
		var cj = lv.rng.randi_range(1, lv.H - 2)
		if not lv.grid[ci][cj]:
			continue
		if ModelsDB.has("utility_box"):
			lv._spawn_model("utility_box", lv._cell(ci, cj))
	# 灯：铺在通道上（通道格 = i%3==1 或 j%3==1）
	for i in range(lv.W):
		for j in range(lv.H):
			if not lv.grid[i][j]:
				continue
			if (i % 3 == 1) and (j % 3 == 1):
				var lamp = lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.35, 0), true)
				lamp.light_color = lv.def.get("light_col", Color(1.0, 0.85, 0.63))
				lamp.light_energy *= 1.5
				lamp.omni_range *= 1.5

	# 可走点 = 通道格
	for i in range(lv.W):
		for j in range(lv.H):
			if lv.grid[i][j]:
				lv.walk_pts.append(lv._cell(i, j))
	# 出生点必须落在通道里
	lv._set_spawn_on_walkable(2, 2)
	# 出生点给一盏亮灯，保证睁眼看得见
	lv._make_light(lv.player_spawn + Vector3(0, lv.wall_h - 0.4, 0), true)

## 把出生点放到离 (i0,j0) 最近的可走格上（避免出生在墙里）

static func _kit(lv, part: String, pos: Vector3, rot_y := 0.0, scl := 1.0) -> Node3D:
	if not ModelsDB.has(part):
		return null
	var r: Dictionary = ModelsDB.spawn(part)
	var nd = r.get("node")
	if nd == null:
		return null
	var n = nd as Node3D
	n.position = pos
	if rot_y != 0.0:
		n.rotate_y(rot_y)
	if not is_equal_approx(scl, 1.0):
		n.scale = Vector3(scl, scl, scl)
	lv.add_child(n)
	return n

## 把一段墙拼出来：优先用套件模块，没有就回退成一个 box。
## a..b 是这段墙的世界坐标（同一水平线），h 是墙高。
## dir 是墙的"厚度方向"（'x' 或 'z'），已废弃（自动从 a→b 推断），保留是为了兼容旧调用。

static func _hotel_wall(lv, a: Vector3, b: Vector3, h: float, _dir := "", thick := 0.22,
		holes: Array = [], builder_in: Geom.Builder = null) -> void:
	var total = a.distance_to(b)
	if total < 0.01:
		return
	var fwd = (b - a).normalized()
	var axis_x = absf(fwd.x) > absf(fwd.z)

	# 先算出所有"实体段"（挖掉门洞后的区间）
	var segs: Array = []
	if holes.is_empty():
		segs.append([0.0, total])
	else:
		var cuts: Array = [[0.0, total]]
		for hl in holes:
			var t0 = float(hl.get("t0", 0.0))
			var t1 = float(hl.get("t1", 0.0))
			var nxt: Array = []
			for c in cuts:
				var c0 = float(c[0])
				var c1 = float(c[1])
				if t1 <= c0 or t0 >= c1:
					nxt.append(c)
					continue
				if t0 > c0:
					nxt.append([c0, t0])
				if t1 < c1:
					nxt.append([t1, c1])
			cuts = nxt
		segs = cuts

	# 逐段落地加入 Builder（避免为每道墙 new 一个 MeshInstance3D）
	var fb: Geom.Builder = builder_in if builder_in != null else Geom.Builder.new()
	if builder_in == null:
		fb.mat = _wall_mat(lv)
	for sg in segs:
		var t0 = float(sg[0])
		var t1 = float(sg[1])
		var L = t1 - t0
		if L < 0.05:
			continue
		var mid = a + fwd * ((t0 + t1) * 0.5)
		var half = thick * 0.5
		if axis_x:
			fb.box(Vector3(mid.x - L * 0.5, 0, mid.z - half),
				Vector3(mid.x + L * 0.5, h, mid.z + half))
		else:
			fb.box(Vector3(mid.x - half, 0, mid.z - L * 0.5),
				Vector3(mid.x + half, h, mid.z + L * 0.5))

	if builder_in == null and not fb.is_empty():
		lv._commit_boxes(fb)

## 宾馆用的墙面材质（走 L5 的 plaster 灰泥）

static func _wall_mat(lv) -> Material:
	return lv._b("wall").mat

## 一间客房的家具：床 + 床头柜 + 壁灯 + 挂画。
## side 是房间相对走廊的方位（+1 在走廊 z+ 侧，-1 在 z- 侧）。

static func _hotel_room_furniture(lv, center: Vector3, side: float, num: int, pb = null) -> void:
	var bed_pos = center + Vector3(0, 0, side * (HOTEL_ROOM_D * 0.5 - 1.2))
	var ns_pos = bed_pos + Vector3(1.35, 0, side * 0.55)
	var is_hero = (num % 36 == 1)
	# 床：长边沿 Z、床头贴房间外侧墙。GothicBed 的床头板在模型 -Z 端，
	# 所以房间在走廊 +Z 侧时要把床转 180 度，床头才朝着外侧墙。
	var bed_yaw = PI if side > 0.0 else 0.0
	if pb != null:
		pb.add("prop_bed", bed_pos, bed_yaw, true)
		pb.add("prop_nightstand", ns_pos, bed_yaw, false)
	else:
		# 没给批处理器时退回单体生成（一般用不到，留着防调用方漏参数）
		lv._spawn_model("prop_bed", bed_pos, true, bed_yaw)
		lv._spawn_model("prop_nightstand", ns_pos, false, bed_yaw)

	if is_hero:
		# 套房：床尾散着行李箱，墙角一盏落地灯
		if pb != null:
			pb.add("prop_suitcase", bed_pos + Vector3(0, 0, -side * 1.35), 0.0, false)
			pb.add("prop_floor_lamp", center + Vector3(-1.55, 0, side * 1.4), 0.0, false)
		var l = OmniLight3D.new()
		l.position = center + Vector3(0, 1.9, side * (HOTEL_ROOM_D * 0.5 - 0.25))
		l.light_color = Color(1.0, 0.82, 0.58)
		l.light_energy = 0.55
		l.omni_range = 4.2
		l.shadow_enabled = false
		lv.add_child(l)

		var art = center + Vector3(-HOTEL_ROOM_W * 0.5 + 0.16, 1.6, side * (HOTEL_ROOM_D * 0.5 - 2.4))
		for an in ["blend_frame", "blend_frame2"]:
			if ModelsDB.has(an):
				var ad = lv._spawn_model(an, art, false)
				if ad != null:
					ad.rotate_y(PI * 0.5)
				break

## 客房门：门框 + 门板 + 房号牌

static func _hotel_room_door(lv, pos: Vector3, side: float, num: int, frame_b: Geom.Builder = null, door_b: Geom.Builder = null) -> void:
	var h = HOTEL_DOOR_H
	var w = HOTEL_DOOR_W
	var z = pos.z
	var fb: Geom.Builder = frame_b if frame_b != null else Geom.Builder.new()
	if frame_b == null:
		fb.mat = Geom.plain_material("hoteldoorframe", Color(0.30, 0.22, 0.15), 0.85)
	fb.box(Vector3(pos.x - w * 0.5 - 0.09, 0, z - 0.13), Vector3(pos.x - w * 0.5, h, z + 0.13))
	fb.box(Vector3(pos.x + w * 0.5, 0, z - 0.13), Vector3(pos.x + w * 0.5 + 0.09, h, z + 0.13))
	fb.box(Vector3(pos.x - w * 0.5 - 0.09, h, z - 0.13), Vector3(pos.x + w * 0.5 + 0.09, h + 0.18, z + 0.13))
	if frame_b == null:
		lv._commit_boxes(fb)

	var floor_no = 1 + (num / 40)
	var room_no = 100 * floor_no + (num % 40) + 1
	var is_hero_room = (num % 36 == 1)
	if is_hero_room:
		var d = Props.exit_door("wood", "", lv.rng)
		if d != null:
			d.position = Vector3(pos.x, 0, z + float(side) * 0.02)
			lv.add_child(d)
		var lab = Props.make_label3d(str(room_no), 30, Color(0.92, 0.86, 0.66))
		lab.position = Vector3(pos.x, h + 0.34, z)
		lv.add_child(lab)
	else:
		var db: Geom.Builder = door_b if door_b != null else Geom.Builder.new()
		if door_b == null:
			db.mat = Geom.plain_material("hoteldoor_leaf", Color(0.38, 0.26, 0.18), 0.75)
		db.box(Vector3(pos.x - w * 0.48, 0.02, z - 0.04), Vector3(pos.x + w * 0.48, h - 0.02, z + 0.04))
		if door_b == null:
			lv._commit_boxes(db)
		var lab = Props.make_label3d(str(room_no), 22, Color(0.72, 0.62, 0.42))
		lab.position = Vector3(pos.x, h + 0.28, z)
		lv.add_child(lab)

## 大堂：出生点附近的开阔区，前台 + 沙发 + 挂牌 + 6m 挑高水晶吊灯 + 6×8 钥匙格架

static func _hotel_lobby(lv, origin: Vector3) -> void:
	var desk = origin + Vector3(0, 0, HOTEL_CORRIDOR * 0.5 + 1.2)
	var db = Geom.Builder.new()
	db.mat = Geom.plain_material("hoteldesk", Color(0.35, 0.24, 0.15), 0.8)
	db.box(desk - Vector3(2.2, 0, 0.45), desk + Vector3(2.2, 1.1, 0.45))
	lv._commit_boxes(db)
	var sign_lab = Props.make_label3d("RECEPTION", 40, Color(0.95, 0.82, 0.45))
	sign_lab.position = desk + Vector3(0, 2.4, 0.0)
	lv.add_child(sign_lab)
	# 休息区：真沙发 + 茶几 + 落地灯 + 散在地上的行李箱（原来这里是一堆盒子）
	var sofa = origin + Vector3(0, 0, -1.6)
	if ModelsDB.has("prop_sofa"):
		lv._spawn_model("prop_sofa", sofa, true, 0.0)
	else:
		var sb = Geom.Builder.new()
		sb.mat = Geom.plain_material("hotelsofa", Color(0.32, 0.16, 0.14), 0.95)
		sb.box(sofa - Vector3(1.1, 0, 0.45), Vector3(sofa.x + 1.1, 0.45, sofa.z + 0.45))
		sb.box(sofa - Vector3(1.1, 0, 0.45), Vector3(sofa.x + 1.1, 0.85, sofa.z - 0.25))
		lv._commit_boxes(sb)
	lv._spawn_model("prop_coffee_table", origin + Vector3(0, 0, -0.4), true, 0.0)
	lv._spawn_model("prop_floor_lamp", origin + Vector3(1.9, 0, -1.9), false, 0.0)
	lv._spawn_model("prop_suitcase", origin + Vector3(-1.6, 0, -1.5), 0.0, false)
	_hotel_light(lv, origin + Vector3(0, lv.wall_h - 0.5, 1.5), 1.2)
	var rug = Geom.Builder.new()
	rug.mat = lv._pbr("caban", 2.0, Color(0.42, 0.16, 0.14))
	rug.box(origin + Vector3(-4.0, 0.016, -2.0), origin + Vector3(4.0, 0.03, 4.0))
	lv._commit_boxes(rug)

	# 大堂天花板挑高到 6m + 中央水晶吊灯
	var lobby_ceil_h = 6.0
	var high_ceil_mat = StandardMaterial3D.new()
	high_ceil_mat.albedo_color = Color(0.58, 0.52, 0.44)
	high_ceil_mat.roughness = 0.85
	var high_ceil = Props.box_mesh(Vector3(10.0, 0.25, 10.0), high_ceil_mat,
		Vector3(origin.x + 1.0, lobby_ceil_h + 0.125, origin.z + 1.0))
	lv.add_child(high_ceil)
	var upper_wall_b = Geom.Builder.new()
	upper_wall_b.mat = _wall_mat(lv)
	upper_wall_b.box(Vector3(origin.x - 4.0, lv.wall_h, origin.z - 4.0), Vector3(origin.x + 6.0, lobby_ceil_h, origin.z - 3.78))
	upper_wall_b.box(Vector3(origin.x - 4.0, lv.wall_h, origin.z + 5.78), Vector3(origin.x + 6.0, lobby_ceil_h, origin.z + 6.0))
	upper_wall_b.box(Vector3(origin.x - 4.0, lv.wall_h, origin.z - 4.0), Vector3(origin.x - 3.78, lobby_ceil_h, origin.z + 6.0))
	upper_wall_b.box(Vector3(origin.x + 5.78, lv.wall_h, origin.z - 4.0), Vector3(origin.x + 6.0, lobby_ceil_h, origin.z + 6.0))
	lv._commit_boxes(upper_wall_b)

	var chand_pos = origin + Vector3(0.0, 0.0, 1.0)
	var rod_mat = StandardMaterial3D.new()
	rod_mat.albedo_color = Color(0.78, 0.64, 0.28)
	rod_mat.metallic = 0.85
	rod_mat.roughness = 0.25
	var rod_mi = MeshInstance3D.new()
	var rod_cyl = CylinderMesh.new()
	rod_cyl.top_radius = 0.03
	rod_cyl.bottom_radius = 0.03
	rod_cyl.height = 1.8
	rod_mi.mesh = rod_cyl
	rod_mi.material_override = rod_mat
	rod_mi.position = chand_pos + Vector3(0.0, lobby_ceil_h - 0.9, 0.0)
	lv.add_child(rod_mi)

	var crystal_mat = StandardMaterial3D.new()
	crystal_mat.albedo_color = Color(1.0, 0.95, 0.82)
	crystal_mat.roughness = 0.12
	crystal_mat.metallic = 0.35
	crystal_mat.emission_enabled = true
	crystal_mat.emission = Color(1.0, 0.88, 0.62)
	crystal_mat.emission_energy_multiplier = 0.75
	var crystal_sphere = SphereMesh.new()
	crystal_sphere.radius = 0.12
	crystal_sphere.height = 0.24
	var crystal_count = 8
	for ci in range(crystal_count):
		var ang = float(ci) * TAU / float(crystal_count)
		var c_mi = MeshInstance3D.new()
		c_mi.mesh = crystal_sphere
		c_mi.material_override = crystal_mat
		c_mi.position = chand_pos + Vector3(cos(ang) * 0.65, lobby_ceil_h - 1.8, sin(ang) * 0.65)
		lv.add_child(c_mi)

	var chand_light = OmniLight3D.new()
	chand_light.position = chand_pos + Vector3(0.0, lobby_ceil_h - 2.0, 0.0)
	chand_light.light_color = Color(1.0, 0.86, 0.64)
	chand_light.light_energy = 1.5
	chand_light.omni_range = 12.0
	lv.add_child(chand_light)

	# 钥匙格架：前台背后一整面墙的木格架，6×8 的格子（横向 6 列、纵向 8 行）。
	# 整架合并成一块网格：17 个独立 BoxMesh 会白白吃掉节点预算。
	var rack_mat = StandardMaterial3D.new()
	rack_mat.albedo_color = Color(0.28, 0.18, 0.11)
	rack_mat.roughness = 0.78
	var rack_center = desk + Vector3(0.0, 0.0, 1.15)
	var rack_w = 2.7
	var rack_h = 1.92
	var rack_y0 = 0.75
	var cols_n = 6
	var rows_n = 8
	var rb := Geom.Builder.new()
	rb.mat = rack_mat
	var back_size = Vector3(rack_w + 0.16, rack_h + 0.16, 0.06)
	var back_c = rack_center + Vector3(0.0, rack_y0 + rack_h * 0.5, 0.08)
	rb.box(back_c - back_size * 0.5, back_c + back_size * 0.5)
	for col_i in range(cols_n + 1):
		var gx = -rack_w * 0.5 + float(col_i) * (rack_w / float(cols_n))
		var v_c = rack_center + Vector3(gx, rack_y0 + rack_h * 0.5, 0.0)
		rb.box(v_c - Vector3(0.015, rack_h * 0.5, 0.08), v_c + Vector3(0.015, rack_h * 0.5, 0.08))
	for row_i in range(rows_n + 1):
		var gy = rack_y0 + float(row_i) * (rack_h / float(rows_n))
		var h_c = rack_center + Vector3(0.0, gy, 0.0)
		rb.box(h_c - Vector3(rack_w * 0.5, 0.015, 0.08), h_c + Vector3(rack_w * 0.5, 0.015, 0.08))
	lv._commit_boxes(rb)

## Beverly Room 宴会厅：大堂旁 20m × 12m 开敞空间，3 张长条宴会桌 + 烛台 + 舞台 + 三角钢琴

static func _hotel_ballroom(lv, origin: Vector3) -> void:
	var bw = 20.0
	var bd = 12.0
	var floor_mat = StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.32, 0.12, 0.12)
	floor_mat.roughness = 0.88
	var floor_mi = Props.box_mesh(Vector3(bw, 0.02, bd), floor_mat, origin + Vector3(0.0, 0.045, 0.0))
	lv.add_child(floor_mi)

	var sign_lab = Props.make_label3d("THE BEVERLY ROOM", 32, Color(0.90, 0.78, 0.46))
	sign_lab.position = origin + Vector3(-bw * 0.5 + 0.4, 2.55, 0.0)
	lv.add_child(sign_lab)

	# 3 张长条宴会桌：浅色（米白）扁 BoxMesh 桌布 + 深色桌腿 + 每桌 3 个烛台
	var cloth_mat = StandardMaterial3D.new()
	cloth_mat.albedo_color = Color(0.94, 0.91, 0.84)
	cloth_mat.roughness = 0.86
	var leg_mat = StandardMaterial3D.new()
	leg_mat.albedo_color = Color(0.20, 0.13, 0.08)
	leg_mat.roughness = 0.78
	var candle_mat = StandardMaterial3D.new()
	candle_mat.albedo_color = Color(0.85, 0.74, 0.42)
	candle_mat.metallic = 0.65
	candle_mat.roughness = 0.35
	var candle_cyl = CylinderMesh.new()
	candle_cyl.top_radius = 0.025
	candle_cyl.bottom_radius = 0.04
	candle_cyl.height = 0.22

	for ti in range(3):
		var tz = (float(ti) - 1.0) * 3.4
		var tpos = origin + Vector3(-2.2, 0.0, tz)
		# 米白扁 BoxMesh 桌布（带下垂裙边感）
		var cloth_top = Props.box_mesh(Vector3(5.6, 0.16, 1.25), cloth_mat, tpos + Vector3(0.0, 0.72, 0.0))
		lv.add_child(cloth_top)
		# 4 根深色桌腿
		for lx in [-2.45, 2.45]:
			for lz in [-0.48, 0.48]:
				var leg = Props.box_mesh(Vector3(0.10, 0.68, 0.10), leg_mat, tpos + Vector3(lx, 0.34, lz))
				lv.add_child(leg)
		var tbody = Geom.box_body(Vector3(5.6, 0.80, 1.25))
		tbody.position = tpos + Vector3(0.0, 0.40, 0.0)
		lv.add_child(tbody)

		# 每张桌上 3 个烛台：细圆柱 + 顶端橙色小 OmniLight3D（light_energy < 0.5，omni_range ≈ 3m）
		for ci in range(3):
			var cx = (float(ci) - 1.0) * 1.8
			var cpos = tpos + Vector3(cx, 0.80, 0.0)
			var c_mi = MeshInstance3D.new()
			c_mi.mesh = candle_cyl
			c_mi.material_override = candle_mat
			c_mi.position = cpos + Vector3(0.0, 0.11, 0.0)
			lv.add_child(c_mi)

			var cl = OmniLight3D.new()
			cl.position = cpos + Vector3(0.0, 0.26, 0.0)
			cl.light_color = Color(1.0, 0.58, 0.22)
			cl.light_energy = 0.5
			cl.omni_range = 3.0
			lv.add_child(cl)

	# 一端舞台：抬高 0.4m 的平台，深色木纹色
	var stage_mat = StandardMaterial3D.new()
	stage_mat.albedo_color = Color(0.24, 0.15, 0.09)
	stage_mat.roughness = 0.65
	var stage_pos = origin + Vector3(bw * 0.5 - 2.8, 0.0, 0.0)
	var stage_mi = Props.box_mesh(Vector3(4.6, 0.4, 8.4), stage_mat, stage_pos + Vector3(0.0, 0.2, 0.0))
	lv.add_child(stage_mi)
	var stage_body = Geom.box_body(Vector3(4.6, 0.4, 8.4))
	stage_body.position = stage_pos + Vector3(0.0, 0.2, 0.0)
	lv.add_child(stage_body)

	# 舞台上一架三角钢琴：用 BoxMesh 拼出轮廓（琴身 + 掀起的琴盖 + 三个琴腿），深黑
	var piano_mat = StandardMaterial3D.new()
	piano_mat.albedo_color = Color(0.05, 0.05, 0.06)
	piano_mat.roughness = 0.22
	piano_mat.metallic = 0.15
	var keys_mat = StandardMaterial3D.new()
	keys_mat.albedo_color = Color(0.92, 0.90, 0.84)
	keys_mat.roughness = 0.35
	var ppos = stage_pos + Vector3(-0.2, 0.4, 0.0)
	# 三个琴腿
	var leg_offsets = [
		Vector3(-0.72, 0.34, -0.58),
		Vector3(-0.72, 0.34, 0.58),
		Vector3(0.82, 0.34, 0.0),
	]
	for lo in leg_offsets:
		lv.add_child(Props.box_mesh(Vector3(0.09, 0.68, 0.09), piano_mat, ppos + lo))
	# 琴身（前宽体 + 后收窄琴尾 + 琴键条）
	lv.add_child(Props.box_mesh(Vector3(1.10, 0.36, 1.44), piano_mat, ppos + Vector3(-0.32, 0.86, 0.0)))
	lv.add_child(Props.box_mesh(Vector3(0.95, 0.34, 0.96), piano_mat, ppos + Vector3(0.55, 0.85, -0.16)))
	lv.add_child(Props.box_mesh(Vector3(0.24, 0.07, 1.28), keys_mat, ppos + Vector3(-0.96, 0.78, 0.0)))
	# 掀起的琴盖 + 撑杆
	var lid = Props.box_mesh(Vector3(1.85, 0.04, 1.38), piano_mat, ppos + Vector3(0.06, 1.36, 0.0))
	lid.rotation.x = 0.50
	lv.add_child(lid)
	var prop_stick = Props.box_mesh(Vector3(0.03, 0.50, 0.03), piano_mat, ppos + Vector3(-0.28, 1.24, 0.46))
	prop_stick.rotation.x = -0.22
	lv.add_child(prop_stick)
	var p_body = Geom.box_body(Vector3(2.1, 1.5, 1.5))
	p_body.position = ppos + Vector3(0.0, 0.75, 0.0)
	lv.add_child(p_body)

	# 宴会厅灯光整体比走廊暗一档（走廊为 1.1~1.35，这里给 0.45）
	_hotel_light(lv, origin + Vector3(-4.0, lv.wall_h - 0.4, 0.0), 0.45)
	_hotel_light(lv, origin + Vector3(4.5, lv.wall_h - 0.4, 0.0), 0.45)

## 电梯：黄铜双开滑动门板（中间留 2cm 缝）+ 门楣微弱自发光楼层指示牌 + 通往 L3 出口

static func _hotel_elevator(lv, pos: Vector3, rot_y := 0.0) -> void:
	var target = "L3"
	for e in lv.def.get("exits", []):
		if str(e.get("kind", "")) == "elevator":
			target = Game.resolve_exit_target(str(lv.def.get("id", "L5")), e)
			break
	var ev = Props.passage("elevator", target)
	ev.position = pos
	ev.rotation.y = rot_y
	lv.add_child(ev)

	var brass_mat = StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.76, 0.60, 0.26)
	brass_mat.metallic = 0.85
	brass_mat.roughness = 0.30
	var frame_mat = StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.48, 0.36, 0.16)
	frame_mat.metallic = 0.75
	frame_mat.roughness = 0.40

	var door_h = 2.20
	var leaf_w = 0.74
	var gap = 0.02
	var off_x = leaf_w * 0.5 + gap * 0.5
	# 双开滑动门板（两块 BoxMesh，中间留 2cm = 0.02m 缝）
	ev.add_child(Props.box_mesh(Vector3(leaf_w, door_h, 0.08), brass_mat, Vector3(-off_x, door_h * 0.5, 0.04)))
	ev.add_child(Props.box_mesh(Vector3(leaf_w, door_h, 0.08), brass_mat, Vector3(off_x, door_h * 0.5, 0.04)))
	# 黄铜门框
	ev.add_child(Props.box_mesh(Vector3(0.10, door_h + 0.16, 0.16), frame_mat, Vector3(-(leaf_w + gap * 0.5 + 0.05), (door_h + 0.16) * 0.5, 0.04)))
	ev.add_child(Props.box_mesh(Vector3(0.10, door_h + 0.16, 0.16), frame_mat, Vector3(leaf_w + gap * 0.5 + 0.05, (door_h + 0.16) * 0.5, 0.04)))
	ev.add_child(Props.box_mesh(Vector3(leaf_w * 2.0 + gap + 0.20, 0.16, 0.16), frame_mat, Vector3(0.0, door_h + 0.08, 0.04)))

	# 门楣：发光楼层指示牌（小 BoxMesh + 微弱自发光材质，不开 OmniLight3D）
	var ind_mat = StandardMaterial3D.new()
	ind_mat.albedo_color = Color(0.95, 0.78, 0.38)
	ind_mat.emission_enabled = true
	ind_mat.emission = Color(1.0, 0.76, 0.32)
	ind_mat.emission_energy_multiplier = 0.55
	ev.add_child(Props.box_mesh(Vector3(0.46, 0.18, 0.08), ind_mat, Vector3(0.0, door_h + 0.25, 0.08)))

## 锅炉房：角落一个小间，里面有通往下一层的门（原著线索）+ 铸铁管道 + 立式圆筒锅炉 + 红光闪烁

static func _hotel_boiler_room(lv, origin: Vector3) -> void:
	var room = Vector3(6.0, 0, 6.0)
	_hotel_wall(lv, origin, origin + Vector3(room.x, 0, 0), lv.wall_h)
	_hotel_wall(lv, origin + Vector3(0, 0, room.z), origin + Vector3(room.x, 0, room.z), lv.wall_h)
	_hotel_wall(lv, origin, origin + Vector3(0, 0, room.z), lv.wall_h)
	_hotel_wall(lv, origin + Vector3(room.x, 0, 0), origin + Vector3(room.x, 0, room.z), lv.wall_h,
		"z", 0.22, [{"t0": 2.4, "t1": 3.6}])
	var c = origin + Vector3(2.0, 0, 3.0)

	# 锅炉：CylinderMesh 立式圆筒（直径 1.6m -> 半径 0.8m，高 2.6m），锈红棕色 + 顶部排气管
	var boiler_mat = StandardMaterial3D.new()
	boiler_mat.albedo_color = Color(0.46, 0.20, 0.13)
	boiler_mat.roughness = 0.78
	boiler_mat.metallic = 0.45
	var boiler_mi = MeshInstance3D.new()
	var boiler_cyl = CylinderMesh.new()
	boiler_cyl.top_radius = 0.8
	boiler_cyl.bottom_radius = 0.8
	boiler_cyl.height = 2.6
	boiler_mi.mesh = boiler_cyl
	boiler_mi.material_override = boiler_mat
	boiler_mi.position = c + Vector3(0.0, 1.3, 0.0)
	lv.add_child(boiler_mi)
	var boiler_body = Geom.box_body(Vector3(1.6, 2.6, 1.6))
	boiler_body.position = c + Vector3(0.0, 1.3, 0.0)
	lv.add_child(boiler_body)

	var exhaust_mi = MeshInstance3D.new()
	var exhaust_cyl = CylinderMesh.new()
	exhaust_cyl.top_radius = 0.18
	exhaust_cyl.bottom_radius = 0.18
	exhaust_cyl.height = 0.6
	exhaust_mi.mesh = exhaust_cyl
	exhaust_mi.material_override = boiler_mat
	exhaust_mi.position = c + Vector3(0.0, 2.9, 0.0)
	lv.add_child(exhaust_mi)

	# 铸铁管道：沿三面墙各走一根 CylinderMesh 横管（直径 0.25m，高 2.4m 处），深灰近黑 + 3 根竖向支管连到地面
	var pipe_mat = StandardMaterial3D.new()
	pipe_mat.albedo_color = Color(0.12, 0.12, 0.13)
	pipe_mat.roughness = 0.55
	pipe_mat.metallic = 0.75
	var h_pipe_mesh = CylinderMesh.new()
	h_pipe_mesh.top_radius = 0.125
	h_pipe_mesh.bottom_radius = 0.125
	h_pipe_mesh.height = room.x - 0.4
	var wall_pipes = [
		{"pos": origin + Vector3(room.x * 0.5, 2.4, 0.25), "rot": Vector3(0.0, 0.0, PI * 0.5)},
		{"pos": origin + Vector3(room.x * 0.5, 2.4, room.z - 0.25), "rot": Vector3(0.0, 0.0, PI * 0.5)},
		{"pos": origin + Vector3(0.25, 2.4, room.z * 0.5), "rot": Vector3(PI * 0.5, 0.0, 0.0)},
	]
	for wp in wall_pipes:
		var p_mi = MeshInstance3D.new()
		p_mi.mesh = h_pipe_mesh
		p_mi.material_override = pipe_mat
		p_mi.position = wp["pos"]
		p_mi.rotation = wp["rot"]
		lv.add_child(p_mi)

	var v_pipe_mesh = CylinderMesh.new()
	v_pipe_mesh.top_radius = 0.08
	v_pipe_mesh.bottom_radius = 0.08
	v_pipe_mesh.height = 2.4
	var branch_positions = [
		origin + Vector3(1.5, 1.2, 0.25),
		origin + Vector3(4.2, 1.2, room.z - 0.25),
		origin + Vector3(0.25, 1.2, 4.5),
	]
	for bp in branch_positions:
		var vp_mi = MeshInstance3D.new()
		vp_mi.mesh = v_pipe_mesh
		vp_mi.material_override = pipe_mat
		vp_mi.position = bp
		lv.add_child(vp_mi)

	var d = Props.exit_door("iron", "L6", lv.rng)
	if d != null:
		d.position = origin + Vector3(room.x, 0, 3.0)
		d.rotate_y(PI * 0.5)
		lv.add_child(d)
	var l = OmniLight3D.new()
	l.position = c + Vector3(0, 2.9, 0)
	l.light_color = Color(1.0, 0.35, 0.2)
	l.light_energy = 1.2
	l.omni_range = 6.0
	lv.add_child(l)
	if float(lv.def.get("flicker", 0.22)) > 0.0:
		lv.flickers.append({"l": l, "base": l.light_energy, "seed": lv.rng.randf() * 100.0})

## 走廊吊灯：创建实际光源，实体灯具由 DetailBuilder 批处理统一构建

static func _hotel_light(lv, pos: Vector3, energy := 1.0) -> void:
	var l = lv._make_light(pos, false)
	if l != null:
		l.light_color = Color(1.0, 0.85, 0.65)
		l.light_energy = float(lv.def.get("light_e", 1.8)) * energy
		l.omni_range = lv.cell * 2.2

## z 是否落在某条主廊的走廊带里

static func _near_corridor_z(lv, z: float, corr_z: Array, half: float) -> bool:
	for cz in corr_z:
		if absf(z - float(cz)) < half:
			return true
	return false

static func _gen_hotel(lv) -> void:
	lv._init_grid_open()
	var sh = lv._shell("__none__")
	var tw: float = sh["tw"]
	var th: float = sh["th"]
	var wb: Geom.Builder = sh["wall"]

	# 墙纸用灰泥（原著：破损但洁净的 1930 年代墙纸）
	var wall_mat = _wall_mat(lv)

	# ---------- 网格：主廊（横） × 支廊（纵） ----------
	# 房间条带：主廊之间留出客房进深
	var pitch = HOTEL_CORRIDOR + HOTEL_ROOM_D * 2.0     # 一条"走廊+两侧客房"的周期
	var rows = maxi(2, int((th - HOTEL_CORRIDOR) / pitch))
	var cols = maxi(2, int((tw - HOTEL_CORRIDOR) / (HOTEL_ROOM_W * 3.0 + HOTEL_CORRIDOR)))

	var corr_z: Array = []    # 主廊中心线 z
	var corr_x: Array = []    # 支廊中心线 x
	for r in range(rows):
		corr_z.append(HOTEL_CORRIDOR * 0.5 + float(r) * pitch)
	for c in range(cols):
		corr_x.append(HOTEL_CORRIDOR * 0.5 + float(c) * (HOTEL_ROOM_W * 3.0 + HOTEL_CORRIDOR))

	# ---------- 地板 / 天花板 / 地毯 ----------
	var carpet = Geom.Builder.new()
	carpet.mat = lv._pbr("caban", 2.0, Color(0.36, 0.13, 0.13))
	var ceil_b = Geom.Builder.new()
	ceil_b.mat = lv._pbr("beige_wall_001", 2.0, Color(0.62, 0.58, 0.50))
	# 除大堂 6m 挑高区（x < 8.5, z < 8.5）外，其余区域铺设标准层高天花板
	ceil_b.box(Vector3(8.5, lv.wall_h, -1.0), Vector3(tw + 1.0, lv.wall_h + 0.2, 8.5))
	ceil_b.box(Vector3(-1.0, lv.wall_h, 8.5), Vector3(tw + 1.0, lv.wall_h + 0.2, th + 1.0))
	for cz in corr_z:
		carpet.box(Vector3(0, 0.012, cz - HOTEL_CORRIDOR * 0.5), Vector3(tw, 0.03, cz + HOTEL_CORRIDOR * 0.5))
	for cx in corr_x:
		carpet.box(Vector3(cx - HOTEL_CORRIDOR * 0.5, 0.012, 0), Vector3(cx + HOTEL_CORRIDOR * 0.5, 0.03, th))
	lv._commit_boxes(carpet)
	lv._commit_boxes(ceil_b)
	lv._commit_boxes(wb)

	# ---------- 客房：主廊两侧成排 ----------
	# 批量合并客房的墙体、门框、门板、床与床头柜，严格满足性能红线
	var hotel_wall_b = Geom.Builder.new()
	hotel_wall_b.mat = _wall_mat(lv)

	var frame_b = Geom.Builder.new()
	frame_b.mat = Geom.plain_material("hoteldoorframe", Color(0.30, 0.22, 0.15), 0.85)

	var door_b = Geom.Builder.new()
	door_b.mat = Geom.plain_material("hoteldoor_leaf", Color(0.38, 0.26, 0.18), 0.75)

	# 客房家具：床、床头柜（以及套房的行李箱、落地灯）全部用真模型，整批合并
	var furn_pb = PropBatch.new()

	var room_carpet_b = Geom.Builder.new()
	room_carpet_b.mat = lv._pbr("caban", 2.0, Color(0.30, 0.11, 0.11))

	var room_count = 0
	for ri in range(corr_z.size()):
		var cz: float = corr_z[ri]
		for side in [-1.0, 1.0]:
			# 房间带的近边（贴走廊）与远边
			var z_near: float = cz + float(side) * (HOTEL_CORRIDOR * 0.5)
			var z_far: float = z_near + float(side) * HOTEL_ROOM_D
			if z_far < 1.0 or z_far > th - 1.0:
				continue
			if z_near < 1.0 or z_near > th - 1.0:
				continue
			# 第一条房间带的前段留空给大堂与 20m × 12m 的 Beverly Room 宴会厅
			var x_start = 28.5 if z_near < 16.0 else 0.5
			# 客房地板（比走廊浅一点，视觉上分区）
			room_carpet_b.box(Vector3(x_start, 0.008, minf(z_near, z_far)), Vector3(tw - 0.5, 0.02, maxf(z_near, z_far)))
			# 沿 x 方向切分房间
			var x = x_start
			while x + HOTEL_ROOM_W <= tw - 0.5:
				room_count += 1
				var x0 = x
				var x1 = x + HOTEL_ROOM_W
				# 隔墙：房间之间（垂直于走廊）
				var za = Vector3(x0, 0, minf(z_near, z_far))
				var zb = Vector3(x0, 0, maxf(z_near, z_far))
				_hotel_wall(lv, za, zb, lv.wall_h, "", 0.22, [], hotel_wall_b)
				# 朝向走廊的那面墙（带门洞）
				var wx0 = Vector3(x0, 0, z_near)
				var wx1 = Vector3(x1, 0, z_near)
				var dw = HOTEL_DOOR_W
				var dm = (HOTEL_ROOM_W - dw) * 0.5
				_hotel_wall(lv, wx0, wx1, lv.wall_h, "x", 0.22,
					[{"t0": dm, "t1": dm + dw}], hotel_wall_b)
				# 门框 + 房号
				var dcenter = Vector3((x0 + x1) * 0.5, 0, z_near)
				_hotel_room_door(lv, dcenter, float(side), room_count, frame_b, door_b)
				# 房内家具
				_hotel_room_furniture(lv, Vector3((x0 + x1) * 0.5, 0, (z_near + z_far) * 0.5),
					float(side), room_count, furn_pb)
				x += HOTEL_ROOM_W
			# 房间带的外墙（远离走廊那侧）
			_hotel_wall(lv, Vector3(x_start, 0, z_far), Vector3(tw, 0, z_far), lv.wall_h, "", 0.22, [], hotel_wall_b)

	lv._commit_boxes(hotel_wall_b)
	lv._commit_boxes(frame_b)
	lv._commit_boxes(door_b)
	lv._commit_boxes(room_carpet_b)
	furn_pb.flush(lv)

	# ---------- 大堂：出生点附近的开阔区 ----------
	# 把第一条主廊的一端留空当大堂
	var lobby_pos = Vector3(corr_x[0], 0, corr_z[0])
	_hotel_lobby(lv, lobby_pos)

	# ---------- 大堂两侧各一部电梯（通往 L3） ----------
	_hotel_elevator(lv, lobby_pos + Vector3(-2.1, 0, 1.2), PI * 0.5)
	_hotel_elevator(lv, lobby_pos + Vector3(3.8, 0, 1.2), -PI * 0.5)

	# ---------- Beverly Room 宴会厅：大堂旁 20m × 12m 开敞区 ----------
	_hotel_ballroom(lv, lobby_pos + Vector3(16.0, 0, 7.5))

	# ---------- 吊灯 ----------
	# 原著：昏暗暖色。走廊每隔一段一盏，客房自己有一盏壁灯。
	for cz2 in corr_z:
		var xx = 2.0
		while xx < tw - 2.0:
			_hotel_light(lv, Vector3(xx, lv.wall_h - 0.35, cz2), 1.35)
			xx += 8.0
	for cx2 in corr_x:
		var zz = 2.0
		while zz < th - 2.0:
			if not _near_corridor_z(lv, zz, corr_z, HOTEL_CORRIDOR * 0.6):
				_hotel_light(lv, Vector3(cx2, lv.wall_h - 0.35, zz), 1.1)
			zz += 8.0

	# ---------- 锅炉房：角落，通往下一层 ----------
	_hotel_boiler_room(lv, Vector3(tw - 9.0, 0, th - 9.0))

	# ---------- 走廊挂画 ----------
	# 之前只在 _gen_maze 的 L5 分支里调过 _hotel_deco，但 L5 的 builder 是 hotel，
	# 那条分支永远走不到 —— 结果整层一幅挂画都没有。
	_hotel_deco(lv, corr_z, tw, th)

	# 可走点：整张网格都算（玩家在走廊和房间里都能走）
	for i in range(lv.W):
		for j in range(lv.H):
			lv.walk_pts.append(lv._cell(i, j))
	# 出生点放在大堂
	lv.spawn_cell = lv._cell(2, 2)
	lv.player_spawn = Vector3(corr_x[0], 0.2, corr_z[0]) if not corr_x.is_empty() and not corr_z.is_empty() else lv.spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 浴室（Level 189）
##
## 空间逻辑：**明亮瓷砖 + 成排隔间 + 洗手台长排**。层高矮、灯白、反光强。
## =====================================================================================

static func _gen_bathroom(lv) -> void:
	lv._init_grid_open()
	var sh = lv._shell("tile", 0.2)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	# 隔断（每 2 格一组，中间留过道）
	var stalls = Geom.Builder.new()
	stalls.mat = lv._pbr("dirty_tiles", 1.5, Color(0.72, 0.76, 0.74))
	var stall_h = 2.0
	# 隔间里的马桶、墙上的洗手台和镜子：全用真模型，整批合并
	var bath_pb = PropBatch.new()
	# 真镜子（SubViewport 平面反射）成本高，一间浴室只放一面，其余走批量模型。
	var mirror_spots: Array = []
	for i in range(1, lv.W - 2, 3):
		for j in range(1, lv.H - 2, 3):
			var c = lv._cell(i, j)
			# 一个隔间的三面墙
			stalls.box(Vector3(c.x - 0.9, 0, c.z - 0.9), Vector3(c.x + 0.9, stall_h, c.z - 0.8))
			stalls.box(Vector3(c.x - 0.9, 0, c.z + 0.8), Vector3(c.x + 0.9, stall_h, c.z + 0.9))
			stalls.box(Vector3(c.x + 0.8, 0, c.z - 0.9), Vector3(c.x + 0.9, stall_h, c.z + 0.9))
			# 马桶：后背贴隔间后墙（+X），面朝隔间口（-X）
			bath_pb.add("prop_toilet", c + Vector3(0.5, 0, 0), -PI * 0.5, true)
	# 洗手台长排：贴南北两面墙，离地 0.55 米挂装（挂墙洁具本来就悬空，不是落地家具）
	var sink_step = 1.6
	var sx = 1.2
	var sink_n = 0
	while sx < tw - 1.2:
		bath_pb.add("prop_sink", Vector3(sx, 0.55, 0.3), 0.0, false)
		bath_pb.add("prop_sink", Vector3(sx, 0.55, th - 0.3), PI, false)
		# 每三个洗手台配一面镜子（镜子模型面数高，不铺满）
		if sink_n % 3 == 0:
			for mz in [[0.06, 0.0], [th - 0.06, PI]]:
				if mirror_spots.size() < 1:
					mirror_spots.append([Vector3(sx, 1.15, mz[0]), mz[1]])
				else:
					bath_pb.add("prop_mirror", Vector3(sx, 1.15, mz[0]), mz[1], false)
		sink_n += 1
		sx += sink_step
	bath_pb.flush(lv)
	for ms in mirror_spots:
		lv._spawn_model("prop_mirror", ms[0], false, ms[1])
	lv._commit_boxes(stalls)
	lv._commit_boxes(wb)

	# 白光、密集（浴室都是这种通亮）
	for i in range(2, lv.W - 1, 3):
		for j in range(2, lv.H - 1, 4):
			var l = lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.15, 0), true)
			l.light_color = Color(0.92, 0.95, 1.0)
			l.light_energy *= 1.4

	for i in range(lv.W):
		for j in range(lv.H):
			lv.walk_pts.append(lv._cell(i, j))
	lv.spawn_cell = lv._cell(lv.W / 2, 2)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 熄灯（Level 6「Lights Out」）
##
## 空间逻辑：**狭窄无尽的黑暗混凝土走廊迷宫**（tight hallways）。
## 彻底废除开阔大空间，使用 Prim 算法配合高密度（0.85）生成错综复杂的狭窄走廊网络。
## 绝对纯黑（无任何光源），消音室死寂（'soundproof room'，无环境底噪）。
## 机制：
## 1. 听觉幻觉（Auditory Hallucinations）：每 60~120s 在 8~15m 处播放虚假声响 + 心理惊悚提示。
## 2. 下行楼梯间（Stairwell Down）：4×4m、深 4m、12 阶台阶，底部 Area3D 前往 Level 7，靠近有海浪声引导。
## 3. 极难察觉的绊线（Wire）：碰触有绊倒效果，30% 几率跌穿进入 Level 6.1（The Snackrooms）。
## 4. 全图无实体（Wiki 明确记载尚未发现实体）。
## =====================================================================================

static func _build_l6_stairwell(lv, pos: Vector3) -> void:
	var sw_root = Node3D.new()
	sw_root.name = "StairwellToL7"
	sw_root.position = pos
	lv.add_child(sw_root)

	var st_b = Geom.Builder.new()
	st_b.mat = lv._pbr("concrete", 1.0, Color(0.16, 0.17, 0.18))

	# 12 级下沉台阶（从 y = 0 下沉至 y = -4.0）
	var num_steps = 12
	var step_w = 2.2
	var step_h = 4.0 / float(num_steps)      # 约 0.333m
	var step_d = 3.4 / float(num_steps)      # 约 0.283m
	for s_idx in range(num_steps):
		var sy = -step_h * (s_idx + 1)
		var sz = -1.7 + step_d * s_idx
		st_b.box(Vector3(-step_w * 0.5, sy, sz), Vector3(step_w * 0.5, sy + step_h, sz + step_d))

	# 井底平台（y = -4.0，尺寸 4x4m）
	st_b.box(Vector3(-2.0, -4.2, -2.0), Vector3(2.0, -4.0, 2.0))
	# 井壁下沉挡墙（从 y = 0 延伸至 y = -4.0）
	st_b.box(Vector3(-2.1, -4.0, -2.1), Vector3(-1.9, 0.0, 2.1))
	st_b.box(Vector3(1.9, -4.0, -2.1), Vector3(2.1, 0.0, 2.1))
	st_b.box(Vector3(-2.1, -4.0, 1.9), Vector3(2.1, 0.0, 2.1))
	sw_root.add_child(st_b.build(st_b.mat))

	# 底部触发前往 L7 的 Area3D
	var area = Area3D.new()
	area.name = "L7ExitTrigger"
	area.position = Vector3(0, -3.2, 0)
	var col = CollisionShape3D.new()
	var box_shape = BoxShape3D.new()
	box_shape.size = Vector3(3.6, 2.0, 3.6)
	col.shape = box_shape
	area.add_child(col)
	sw_root.add_child(area)
	area.body_entered.connect(Callable(lv, "_on_l7_stairs_entered"))

	# 微弱海浪声引导（3D 空间音效，越走近声音越清晰）
	var wave_player = AudioStreamPlayer3D.new()
	wave_player.name = "WaveAudioGuide"
	var wave_stream = load("res://assets/audio/amb/drone_2.ogg")
	if wave_stream:
		wave_player.stream = wave_stream
	wave_player.position = Vector3(0, -2.0, 0)
	wave_player.max_distance = 45.0
	wave_player.unit_size = 6.0
	wave_player.volume_db = 2.0
	wave_player.bus = &"SFX"
	wave_player.autoplay = true
	sw_root.add_child(wave_player)
	wave_player.play()

static func _on_l7_stairs_entered(lv, body: Node3D) -> void:
	if body.is_in_group("player"):
		Game.msg(L.t("travel_l7_stairs"), Color(0.6, 0.8, 1.0))
		lv.get_tree().call_group("game", "request_travel", "L7", "stairs")

static func _build_l6_tripwires(lv) -> void:
	if lv.walk_pts.is_empty():
		return
	var trip_count = clampi(int(lv.walk_pts.size() * 0.035), 4, 8)
	var wire_mat = StandardMaterial3D.new()
	wire_mat.albedo_color = Color(0.08, 0.08, 0.08)
	wire_mat.roughness = 0.95

	for k in range(trip_count):
		var p: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		if p.distance_to(lv.spawn_cell) < 8.0:
			continue
		var wire_root = Node3D.new()
		wire_root.name = "TripWire_%d" % k
		wire_root.position = p
		lv.add_child(wire_root)

		# 细电线网格（高度 0.025m，符合 0.02~0.03m 极难察觉要求）
		var wm = MeshInstance3D.new()
		var bm = BoxMesh.new()
		bm.size = Vector3(2.2, 0.025, 0.03)
		wm.mesh = bm
		wm.position = Vector3(0, 0.0125, 0)
		wm.material_override = wire_mat
		wire_root.add_child(wm)

		# 绊倒感应区
		var area = Area3D.new()
		var col = CollisionShape3D.new()
		var shape = BoxShape3D.new()
		shape.size = Vector3(2.2, 0.35, 0.25)
		col.shape = shape
		area.position = Vector3(0, 0.15, 0)
		area.add_child(col)
		wire_root.add_child(area)
		area.body_entered.connect(Callable(lv, "_on_l6_tripwire_entered"))

static func _on_l6_tripwire_entered(lv, body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if lv.rng.randf() < 0.30:
		# 30% 概率绊倒跌穿进入 L6.1
		Game.msg(L.t("trip_wire"), Color(1.0, 0.85, 0.5))
		lv.get_tree().call_group("game", "request_travel", "L61", "noclip")
	else:
		# 70% 仅踉跄提示
		Game.msg(L.t("trip_wire"), Color(0.8, 0.75, 0.7))
		if body is CharacterBody3D:
			body.velocity *= 0.3
		var a: Node = lv.get_node_or_null("/root/Audio")
		if a != null and a.has_method("play_sfx"):
			a.call("play_sfx", "impact/soft_1")

## =====================================================================================
## 洞穴系统（Level 8「Cave Systems」）
##
## 空间逻辑：压抑封闭的地下溶洞系统。彻底封顶（无天空外泄），岩壁告别正方体柱子，
## 形成蜿蜒起伏的不规则天然洞道。包含狭窄低矮爬道、开阔穹顶大厅、石笋与石钟乳、
## 浅水洼与 95°C 致命焦油坑（Hands of Tar），以及 M.E.G. 第九路哨站（9th Road）。
## =====================================================================================

static func _gen_library(lv) -> void:
	lv._init_grid_open()
	var is_archive = str(lv.def.get("id", "")) == "L906"
	var is_antique = bool(lv.def.get("antique", false)) or str(lv.def.get("id", "")) == "L232"
	var sh = lv._shell("ceiling" if is_archive else "wood", 0.7)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	var lib_pb = PropBatch.new()
	# 书架用真书架（Poly Haven 的木质旧书架，实测 1.374x2.063x0.581，缩放 0.97 后 1.33x2.00 米）。
	# 档案库和古董店那种"馆藏感"更重的用 display_shelf（木质陈列架）。
	# 间距跟着模型宽度走：钢架 1.03 米宽、木书架 1.33 米宽，摆错了会互相插进去。
	var shelf_model = "display_shelf" if ((is_archive or is_antique) and ModelsDB.has("display_shelf")) else "prop_bookshelf"
	var shelf_w = 1.05
	if shelf_model == "prop_bookshelf" and ModelsDB.has("prop_bookshelf"):
		shelf_w = ModelsDB.get_aabb("prop_bookshelf").size.x + 0.02

	var center_i = lv.W / 2
	var center_j = lv.H / 2
	var reading_r = 3 if is_archive else 0
	var center_x = float(center_i) * lv.cell + lv.cell * 0.5
	var center_z = float(center_j) * lv.cell + lv.cell * 0.5

	for j in range(2, lv.H - 2, 2):
		var z = float(j) * lv.cell
		var x = 1.0
		while x < tw - 1.0:
			var seg = lv.rng.randf_range(lv.cell * 2.5, lv.cell * 5.0)
			if x + seg > tw - 1.0:
				seg = tw - 1.0 - x
			if seg > 0.4:
				var n = maxi(1, int(seg / shelf_w))
				for k in range(n):
					var sx = x + 0.5 + float(k) * shelf_w
					if is_archive:
						if absf(sx - float(center_i) * lv.cell) < float(reading_r) * lv.cell * 0.9 and absf(z - float(center_j) * lv.cell) < float(reading_r) * lv.cell * 0.9:
							continue
					else:
						# L601 终点：排除中央区（金属字与终端）及三处假现实区域
						if absf(sx - center_x) < 9.5 and absf(z - center_z) < 7.0:
							continue
						if sx >= 10.0 and sx <= 18.0 and z >= 10.0 and z <= 18.0:
							continue
						if sx >= 70.0 and sx <= 78.0 and z >= 10.0 and z <= 18.0:
							continue
						if sx >= 18.0 and sx <= 28.0 and z >= 46.0 and z <= 54.0:
							continue
					lib_pb.add(shelf_model, Vector3(sx, 0, z), 0.0, true)
			x += seg + lv.rng.randf_range(1.2, 2.5)
	lib_pb.flush(lv)
	lv._commit_boxes(wb)

	var read_pb = PropBatch.new()
	if is_antique:
		# 古董店陈设：老旧维多利亚家具、花瓶、黑胶唱片、油画与偶发低语
		var ant_pb = PropBatch.new()
		for k in range(12):
			var ap = lv._cell(lv.rng.randi_range(2, lv.W - 3), lv.rng.randi_range(2, lv.H - 3))
			var yaw = float(lv.rng.randi() % 4) * PI * 0.5
			if k % 4 == 0 and ModelsDB.has("prop_arm_chair"):
				ant_pb.add("prop_arm_chair", ap, yaw, true)
			elif k % 4 == 1 and ModelsDB.has("prop_coffee_table"):
				ant_pb.add("prop_coffee_table", ap, yaw, true)
				if ModelsDB.has("pot"):
					lv._spawn_model("pot", ap + Vector3(0, 0.46, 0), false, 0.0)
			elif k % 4 == 2 and ModelsDB.has("prop_sofa"):
				ant_pb.add("prop_sofa", ap, yaw, true)
			elif ModelsDB.has("filing_cabinet"):
				ant_pb.add("filing_cabinet", ap, yaw, true)
		ant_pb.flush(lv)

		# 墙面老油画与挂钟
		for k in range(10):
			var fp = lv._cell(lv.rng.randi_range(1, lv.W - 2), lv.rng.randi_range(1, lv.H - 2))
			fp.y = 1.9
			var frame_m = "frame" if (k % 2 == 0 and ModelsDB.has("frame")) else ("frame2" if ModelsDB.has("frame2") else "")
			if frame_m != "":
				lv._spawn_model(frame_m, fp, false, float(lv.rng.randi() % 4) * PI * 0.5)

		# 偶发低语与理智微颤节点
		var whisper_node = Node.new()
		whisper_node.name = "AntiqueWhisperTracker"
		var w_script = GDScript.new()
		w_script.source_code = """extends Node
var _timer = 0.0
func _process(delta: float) -> void:
	_timer += delta
	if _timer > 14.0:
		_timer = randf_range(0.0, 4.0)
		var a: Node = get_node_or_null("/root/Audio")
		if a != null and a.has_method("play_world"):
			a.call("play_world", "world/whisper_1", (get_parent() as Node3D).global_position, -15.0)
"""
		w_script.reload()
		whisper_node.set_script(w_script)
		lv.add_child(whisper_node)

		# 灯光与行走点
		for i in range(1, lv.W, 2):
			for j in range(1, lv.H, 2):
				if lv.rng.randf() < 0.35:
					var l = lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.4, 0), true)
					l.light_color = Color(1.0, 0.82, 0.55)
					l.light_energy = 2.2
					l.omni_range = 7.0

		for i in range(lv.W):
			for j in range(lv.H):
				lv.walk_pts.append(lv._cell(i, j))
		lv.spawn_cell = lv._cell(center_i, center_j)
		lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)
	elif is_archive:
		var cp = lv._cell(center_i, center_j)
		var offsets: Array[Vector3] = [
			Vector3(0, 0, 0),
			Vector3(-3.2, 0, 0),
			Vector3(3.2, 0, 0),
			Vector3(0, 0, -2.8),
			Vector3(0, 0, 2.8),
			Vector3(-3.2, 0, -2.8),
			Vector3(3.2, 0, 2.8),
		]
		for idx in range(offsets.size()):
			var p = cp + offsets[idx]
			var yaw = 0.0
			var dir = Vector3.FORWARD
			read_pb.add("prop_table_wood", p, yaw, true)
			read_pb.add("prop_chair_school", p + dir * 0.85, yaw + PI, false)
			read_pb.add("prop_chair_school", p - dir * 0.85, yaw, false)
			if idx == 0:
				lv._spawn_globe(p + Vector3(0, 0.75, 0))
			else:
				if ModelsDB.has("desk_lamp") and idx % 2 == 1:
					lv._spawn_model("desk_lamp", p + Vector3(0.4, 0.75, 0.2), false, lv.rng.randf_range(0, TAU))
				elif ModelsDB.has("blend_notebook"):
					lv._spawn_model("blend_notebook", p + Vector3(-0.3, 0.75, 0.1), false, lv.rng.randf_range(0, TAU))
		read_pb.flush(lv)

		var frame_m = "frame" if ModelsDB.has("frame") else ("blend_frame" if ModelsDB.has("blend_frame") else "")
		if frame_m != "":
			for k in range(8):
				var fp = lv._cell(lv.rng.randi_range(2, lv.W - 3), lv.rng.randi_range(2, lv.H - 3))
				fp.y = 1.8
				lv._spawn_model(frame_m, fp, false, float(lv.rng.randi() % 4) * PI * 0.5)

		for i in range(1, lv.W, 3):
			for j in range(1, lv.H, 3):
				var l = lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.4, 0), true)
				l.light_color = lv.def.get("light_col", Color(1.0, 0.93, 0.80))
				l.light_energy = float(lv.def.get("light_e", 2.8))
				l.omni_range = float(lv.def.get("light_range", 10.0))

		for i in range(lv.W):
			for j in range(lv.H):
				lv.walk_pts.append(lv._cell(i, j))
		lv.spawn_cell = lv._cell(center_i, center_j)
		lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 1.8)
	else:
		# -------------------------------------------------------------
		# Level 601「The End」标志物
		# 1. 中央区域立体金属字「THE END IS NEAR」（高 1.2m，金属材质）
		# 2. 中央区 4 台亮着且冷蓝光微颤的老式 CRT 电脑终端
		# 3. 图书馆深处的 3 处「假现实」房间（客厅、办公室、街道）
		# -------------------------------------------------------------
		var b_metal = Geom.Builder.new()
		var metal_mat = StandardMaterial3D.new()
		metal_mat.albedo_color = Color(0.72, 0.74, 0.76)
		metal_mat.metallic = 0.95
		metal_mat.roughness = 0.20
		b_metal.mat = metal_mat

		# 1. 中央立体金属字 "THE END IS NEAR"
		var letters_text = "THE END IS NEAR"
		var letters_z = center_z - 3.2
		var letters_start_x = center_x - 6.0
		# 金属基座底座
		b_metal.box(Vector3(letters_start_x - 0.5, 0.0, letters_z - 0.2), Vector3(letters_start_x + 13.0, 0.2, letters_z + 0.45))
		# 拼出金属字母（高度 1.2m，Y: 0.2 -> 1.4）
		lv._build_metal_letters(b_metal, letters_text, Vector3(letters_start_x, 0.2, letters_z), 1.2, 0.22, 0.18)

		# 2. 中央区 4 台亮着的 CRT 终端机（环绕布置，冷蓝色光晕与静止低语感）
		var term_positions: Array[Vector3] = [
			Vector3(center_x - 2.5, 0.0, center_z + 0.5),
			Vector3(center_x + 2.5, 0.0, center_z + 0.5),
			Vector3(center_x - 2.5, 0.0, center_z + 3.5),
			Vector3(center_x + 2.5, 0.0, center_z + 3.5),
		]
		var term_rots: Array[float] = [0.0, 0.0, PI, PI]
		for tidx in range(term_positions.size()):
			var tp: Vector3 = term_positions[tidx]
			var yaw: float = term_rots[tidx]
			if ModelsDB.has("prop_table_wood"):
				lv._spawn_model("prop_table_wood", tp, true, yaw)
			if ModelsDB.has("prop_chair_school"):
				var cdir = Vector3(sin(yaw), 0, cos(yaw))
				lv._spawn_model("prop_chair_school", tp - cdir * 0.85, false, yaw)
			# 终端机
			if ModelsDB.has("tv"):
				lv._spawn_model("tv", tp + Vector3(0, 0.78, 0), false, yaw)
			elif ModelsDB.has("user_crt"):
				lv._spawn_model("user_crt", tp + Vector3(0, 0.78, 0), false, yaw)
			else:
				var comp = Props.computer("freedos")
				comp.position = tp + Vector3(0, 0.78, 0)
				comp.rotation.y = yaw
				lv.add_child(comp)
			# 冷蓝色屏幕发光
			var blue_light = OmniLight3D.new()
			blue_light.light_color = Color(0.25, 0.65, 1.0)
			blue_light.light_energy = 2.6
			blue_light.omni_range = 5.2
			blue_light.position = tp + Vector3(0, 1.1, 0)
			lv.add_child(blue_light)

		# 3. 假现实（Fake Realities: 突兀嵌在书架间的熟悉环境）
		# 假现实 1：熟悉的客厅（暖色地毯、沙发、茶几、落地灯暖光）
		var b_lounge_floor = Geom.Builder.new()
		b_lounge_floor.mat = lv._pbr("dirty_carpet", 1.5, Color(0.70, 0.35, 0.30))
		b_lounge_floor.box(Vector3(11.0, 0.0, 11.0), Vector3(17.0, 0.03, 17.0))
		lv._commit_boxes(b_lounge_floor)

		var b_lounge_wall = Geom.Builder.new()
		b_lounge_wall.mat = lv._pbr("decrepit_wallpaper", 1.8, Color(0.85, 0.78, 0.65))
		b_lounge_wall.box(Vector3(11.0, 0.0, 10.9), Vector3(17.0, 3.4, 11.1))
		b_lounge_wall.box(Vector3(10.9, 0.0, 11.0), Vector3(11.1, 3.4, 17.0))
		b_lounge_wall.box(Vector3(16.9, 0.0, 11.0), Vector3(17.1, 3.4, 17.0))
		lv._commit_boxes(b_lounge_wall)

		if ModelsDB.has("prop_sofa"):
			lv._spawn_model("prop_sofa", Vector3(14.0, 0, 12.5), true, 0.0)
		elif ModelsDB.has("prop_arm_chair"):
			lv._spawn_model("prop_arm_chair", Vector3(14.0, 0, 12.5), true, 0.0)
		if ModelsDB.has("prop_coffee_table"):
			lv._spawn_model("prop_coffee_table", Vector3(14.0, 0, 14.2), true, 0.0)
		if ModelsDB.has("prop_floor_lamp"):
			lv._spawn_model("prop_floor_lamp", Vector3(12.0, 0, 12.2), false, 0.0)
		var lamp_light = OmniLight3D.new()
		lamp_light.light_color = Color(1.0, 0.90, 0.72)
		lamp_light.light_energy = 2.4
		lamp_light.omni_range = 6.0
		lamp_light.position = Vector3(12.0, 1.8, 12.2)
		lv.add_child(lamp_light)

		# 假现实 2：办公室隔间（深灰地毯砖、办公桌、电脑椅、饮水机、白板）
		var b_off_floor = Geom.Builder.new()
		b_off_floor.mat = lv._pbr("poly_wool_herringbone", 1.0, Color(0.40, 0.44, 0.48))
		b_off_floor.box(Vector3(71.0, 0.0, 11.0), Vector3(77.0, 0.03, 17.0))
		lv._commit_boxes(b_off_floor)

		var b_off_wall = Geom.Builder.new()
		b_off_wall.mat = lv._pbr("beige_wall_001", 1.8, Color(0.82, 0.82, 0.78))
		b_off_wall.box(Vector3(71.0, 0.0, 10.9), Vector3(77.0, 3.4, 11.1))
		b_off_wall.box(Vector3(70.9, 0.0, 11.0), Vector3(71.1, 3.4, 17.0))
		b_off_wall.box(Vector3(76.9, 0.0, 11.0), Vector3(77.1, 3.4, 17.0))
		lv._commit_boxes(b_off_wall)

		if ModelsDB.has("prop_desk_metal"):
			lv._spawn_model("prop_desk_metal", Vector3(74.0, 0, 12.8), true, 0.0)
		if ModelsDB.has("prop_office_chair"):
			lv._spawn_model("prop_office_chair", Vector3(74.0, 0, 14.0), false, PI)
		if ModelsDB.has("prop_water_cooler"):
			lv._spawn_model("prop_water_cooler", Vector3(72.0, 0, 12.2), true, 0.0)
		if ModelsDB.has("prop_whiteboard"):
			lv._spawn_model("prop_whiteboard", Vector3(76.0, 0, 13.5), true, -PI * 0.5)
		if ModelsDB.has("prop_printer"):
			lv._spawn_model("prop_printer", Vector3(72.0, 0, 15.0), true, 0.0)
		var office_light = OmniLight3D.new()
		office_light.light_color = Color(0.88, 0.94, 1.0)
		office_light.light_energy = 2.6
		office_light.omni_range = 6.5
		office_light.position = Vector3(74.0, 3.1, 14.0)
		lv.add_child(office_light)

		# 假现实 3：带路灯的街道（沥青路面、路缘石、路灯钠黄光、消防栓、垃圾桶）
		var b_street_floor = Geom.Builder.new()
		b_street_floor.mat = lv._pbr("asphalt_04", 1.5, Color(0.24, 0.24, 0.25))
		b_street_floor.box(Vector3(19.0, 0.0, 48.0), Vector3(27.0, 0.03, 53.0))
		lv._commit_boxes(b_street_floor)

		var b_curb = Geom.Builder.new()
		b_curb.mat = lv._pbr("concrete_slab_wall_02", 1.5, Color(0.55, 0.55, 0.54))
		b_curb.box(Vector3(19.0, 0.0, 47.0), Vector3(27.0, 0.15, 48.0))
		lv._commit_boxes(b_curb)

		# 路灯金属杆与臂
		b_metal.box(Vector3(21.4, 0.0, 47.4), Vector3(21.6, 3.2, 47.6))
		b_metal.box(Vector3(21.4, 3.0, 47.6), Vector3(21.6, 3.2, 48.8))
		var street_light = OmniLight3D.new()
		street_light.light_color = Color(1.0, 0.72, 0.25)
		street_light.light_energy = 3.6
		street_light.omni_range = 9.0
		street_light.position = Vector3(21.5, 2.9, 48.8)
		lv.add_child(street_light)

		if ModelsDB.has("prop_hydrant"):
			lv._spawn_model("prop_hydrant", Vector3(24.5, 0.15, 47.5), true, 0.0)
		if ModelsDB.has("prop_trash_can_metal"):
			lv._spawn_model("prop_trash_can_metal", Vector3(20.0, 0.15, 47.5), false, 0.0)
		if ModelsDB.has("prop_traffic_cone"):
			lv._spawn_model("prop_traffic_cone", Vector3(25.5, 0, 50.5), false, 0.4)
		if ModelsDB.has("prop_tyre_old"):
			lv._spawn_model("prop_tyre_old", Vector3(23.0, 0, 51.5), false, -0.6)

		# 提交金属部件（包含立体金属字、路灯杆）
		lv._commit_boxes(b_metal)

		# 普通阅读长桌与纸箱散落
		var extra_tables = [
			Vector3(34.0, 0, 20.0), Vector3(60.0, 0, 20.0),
			Vector3(34.0, 0, 48.0), Vector3(60.0, 0, 48.0),
		]
		for et in extra_tables:
			read_pb.add("prop_table_wood", et, 0.0, true)
			read_pb.add("prop_chair_school", et + Vector3(0, 0, 0.85), PI, false)
			read_pb.add("prop_chair_school", et - Vector3(0, 0, 0.85), 0.0, false)
		read_pb.flush(lv)

		for k in range(int(lv.W * lv.H * 0.02)):
			var p2 = lv._cell(lv.rng.randi_range(1, lv.W - 2), lv.rng.randi_range(1, lv.H - 2))
			if ModelsDB.has("box"):
				lv._spawn_model("box", p2)

		# 顶灯分布
		for i in range(2, lv.W - 1, 3):
			for j in range(2, lv.H - 1, 3):
				var l = lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.35, 0), true)
				l.light_color = Color(1.0, 0.88, 0.65)
				l.light_energy *= 1.25

		# 漫步点与出生点
		for i in range(lv.W):
			for j in range(lv.H):
				lv.walk_pts.append(lv._cell(i, j))
		lv.walk_pts.append(Vector3(14.0, 0.2, 14.0))
		lv.walk_pts.append(Vector3(74.0, 0.2, 14.0))
		lv.walk_pts.append(Vector3(23.0, 0.2, 50.0))
		lv.walk_pts.append(Vector3(center_x, 0.2, center_z))

		# 出生点设置在中央区，正对终端机与「THE END IS NEAR」金属立体字
		lv.spawn_cell = Vector3(center_x, 0.0, center_z + 4.5)
		lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 腐坏之地（Level 283）
##
## 空间逻辑：**开阔的游乐场**：中央旋转木马、四周摊位与充气城堡意象，
## 地面用鲜艳但褪色的配色。
## =====================================================================================

static func _gen_playland(lv) -> void:
	lv._init_grid_open()
	var sh = lv._shell("concrete", 1.0)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	# 中央旋转木马
	var center = Vector3(tw * 0.5, 0, th * 0.5)
	var carousel = Props.carousel()
	carousel.position = center
	lv.add_child(carousel)
	# 旋转木马周围的彩灯
	for k in range(10):
		var a = float(k) / 10.0 * TAU
		var lp = center + Vector3(cos(a) * 3.2, lv.wall_h - 0.5, sin(a) * 3.2)
		var l = lv._make_light(lp, false)
		l.light_color = Color(1.0, 0.7, 0.4) if k % 2 == 0 else Color(0.6, 0.8, 1.0)

	# 摊位：一圈小房子
	var booths = Geom.Builder.new()
	booths.mat = Geom.pbr("wood", Color(0.55, 0.40, 0.30), lv.rng.randi())
	for k in range(8):
		var a2 = float(k) / 8.0 * TAU
		var p = center + Vector3(cos(a2), 0, sin(a2)) * (minf(tw, th) * 0.32)
		var s = 1.6
		booths.box(Vector3(p.x - s, 0, p.z - s), Vector3(p.x + s, 2.4, p.z + s))
		if ModelsDB.has("box"):
			lv._spawn_model("box", p + Vector3(s + 0.6, 0, 0))
	lv._commit_boxes(booths)

	# 糖果货架意象（用现成货架）
	for k in range(10):
		var p2 = lv._cell(lv.rng.randi_range(2, lv.W - 3), lv.rng.randi_range(2, lv.H - 3))
		if p2.distance_to(center) < minf(tw, th) * 0.25:
			continue
		if ModelsDB.has("shelf"):
			lv._spawn_model("shelf", p2)
	# 散落的球
	for k in range(int(lv.W * lv.H * 0.01)):
		var p3 = lv._cell(lv.rng.randi_range(1, lv.W - 2), lv.rng.randi_range(1, lv.H - 2))
		if ModelsDB.has("football"):
			lv._spawn_model("football", p3)

	# 照明：稀疏的暖光（游乐园晚上只开一部分灯），但密度要够看清场地
	for i in range(3, lv.W - 1, 4):
		for j in range(3, lv.H - 1, 4):
			var l2 = lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.4, 0), true)
			l2.light_color = Color(1.0, 0.82, 0.55)
			l2.light_energy *= 1.3

	for i in range(lv.W):
		for j in range(lv.H):
			lv.walk_pts.append(lv._cell(i, j))
	lv.spawn_cell = lv._cell(lv.W / 2, lv.H - 3)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)


## =====================================================================================
## 电站（Level 3）
##
## 空间逻辑：**机房大空间 + 成排配电柜/服务器机架**，中间是检修通道。
## =====================================================================================

static func _gen_station(lv) -> void:
	if str(lv.def.get("id", "")) == "L3":
		_gen_electric(lv)
		return
	lv._init_grid_open()
	var sh = lv._shell("concrete", 0.6)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	# 成排机柜：每两格一排、排间留通道
	var racks = Geom.Builder.new()
	racks.mat = Geom.plain_material("rackcab", Color(0.16, 0.18, 0.20), 0.5)
	var rack_h = 2.1
	for j in range(2, lv.H - 2, 3):
		for i in range(1, lv.W - 1):
			var c = lv._cell(i, j)
			racks.box(Vector3(c.x - 0.42, 0, c.z - 1.2), Vector3(c.x + 0.42, rack_h, c.z + 1.2))
			# 机柜上的指示灯（绿/红小方块，发光）
	lv._commit_boxes(racks)
	lv._commit_boxes(wb)

	# 机柜指示灯
	var leds = Geom.Builder.new()
	var ledm = StandardMaterial3D.new()
	ledm.emission_enabled = true
	ledm.emission = Color(0.2, 1.0, 0.35)
	ledm.emission_energy_multiplier = 3.0
	ledm.albedo_color = Color(0.1, 0.5, 0.15)
	leds.mat = ledm
	for j in range(2, lv.H - 2, 3):
		for i in range(1, lv.W - 1):
			var c2 = lv._cell(i, j)
			if lv.rng.randf() < 0.5:
				continue
			leds.box(Vector3(c2.x + 0.43, 1.2, c2.z - 0.9), Vector3(c2.x + 0.46, 1.25, c2.z - 0.8))
	lv._commit_boxes(leds)

	# 站台候车区：长椅（真模型，实测 1.165x0.889x0.497 米）+ 真金属垃圾桶
	# 长椅塞在机柜排之间的过道里，靠 x 方向的空档摆，不挡机柜也不挡出生点
	var bench_b = Geom.Builder.new()
	bench_b.mat = Geom.plain_material("bench_wood", Color(0.36, 0.26, 0.18), 0.75)
	var bench_model := "prop_bench_wood" if ModelsDB.has("prop_bench_wood") else ""
	var trash_pb = PropBatch.new()
	for k in range(4):
		var bx = float(5 + k * 6) * lv.cell
		var bz = float(3) * lv.cell + 1.8
		if Vector3(bx, 0, bz).distance_to(lv.player_spawn) < 2.0:
			continue
		if bench_model != "":
			# 模型朝 +Z 靠背朝 -Z，和原来方块长椅的朝向一致
			trash_pb.add(bench_model, Vector3(bx, 0, bz), 0.0, true)
		else:
			# 没有模型才走方块：座板 + 靠背 + 两条腿
			bench_b.box(Vector3(bx - 0.9, 0.42, bz - 0.22), Vector3(bx + 0.9, 0.48, bz + 0.22))
			bench_b.box(Vector3(bx - 0.9, 0.48, bz - 0.28), Vector3(bx + 0.9, 0.92, bz - 0.22))
			bench_b.box(Vector3(bx - 0.8, 0, bz - 0.18), Vector3(bx - 0.72, 0.42, bz + 0.18))
			bench_b.box(Vector3(bx + 0.72, 0, bz - 0.18), Vector3(bx + 0.8, 0.42, bz + 0.18))
		trash_pb.add("prop_trash_can_metal", Vector3(bx + 1.35, 0, bz), 0.0, false)
	trash_pb.flush(lv)
	lv._commit_boxes(bench_b)

	# 天花线缆桥架（长条，架在机柜上方）
	var tray = Geom.Builder.new()
	tray.mat = Geom.plain_material("cabletray", Color(0.3, 0.3, 0.32), 0.6)
	for j in range(2, lv.H - 2, 3):
		tray.box(Vector3(0, lv.wall_h - 0.5, float(j) * lv.cell - 0.5),
			Vector3(tw, lv.wall_h - 0.4, float(j) * lv.cell + 0.5))
	lv._commit_boxes(tray)

	# 灯：少而亮（机房靠机柜指示灯 + 少量顶灯）
	for i in range(3, lv.W - 1, 5):
		for j in range(3, lv.H - 1, 6):
			lv._make_light(lv._cell(i, j) + Vector3(0, lv.wall_h - 0.25, 0), false)

	# 一些配电箱、工具
	for k in range(int(lv.W * lv.H * 0.02)):
		var p = lv._cell(lv.rng.randi_range(1, lv.W - 2), lv.rng.randi_range(1, lv.H - 2))
		var pick: String = str(["utility_box", "power_box", "toolbox", "wrench", "hammer"][lv.rng.randi() % 5])
		if ModelsDB.has(pick):
			lv._spawn_model(pick, p)

	for i in range(lv.W):
		for j in range(lv.H):
			lv.walk_pts.append(lv._cell(i, j))
	lv.spawn_cell = lv._cell(lv.W / 2, lv.H / 2)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

static func _gen_parking(lv) -> void:
	if str(lv.def.get("id", "")) == "L1":
		_gen_warehouse(lv)
		return
	if str(lv.def.get("id", "")) == "L33":
		_gen_mall(lv)
		return
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	# grid 是在 _gen_maze 里分配的；这个生成器不走迷宫，得自己初始化，
	# 否则 grid[i][j] 直接越界（Index '0' on base 'Array'）。
	lv.grid.clear()
	lv.grid.resize(lv.W)
	for i in range(lv.W):
		var col: Array = []
		col.resize(lv.H)
		col.fill(false)
		lv.grid[i] = col
	lv.walk_pts.clear()

	# 全部格子可走（开放空间），只有外边一圈不放东西
	for i in range(lv.W):
		for j in range(lv.H):
			lv.grid[i][j] = true

	# 地面 + 天花：低矮（2.4 米），停车场天花板本来就压得低
	var fb = lv._b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	var cb = lv._b("ceil")
	cb.box(Vector3(-1, lv.wall_h, -1), Vector3(tw + 1, lv.wall_h + 0.5, th + 1), 8 | 4)
	lv._commit(Geom.Builder.new(), fb, cb)

	# 外墙：只围一圈，不参与迷宫逻辑
	var wb = lv._b("wall")
	wb.box(Vector3(-1, 0, -1), Vector3(tw + 1, lv.wall_h, 0), 4 | 16 | 32)
	wb.box(Vector3(-1, 0, th), Vector3(tw + 1, lv.wall_h, th + 1), 4 | 16 | 32)
	wb.box(Vector3(-1, 0, 0), Vector3(0, lv.wall_h, th), 4 | 16 | 32)
	wb.box(Vector3(tw, 0, 0), Vector3(tw + 1, lv.wall_h, th), 4 | 16 | 32)
	var wmi: MeshInstance3D = wb.build(wb.mat)
	lv.add_child(wmi)
	wmi.add_child(Geom.add_collision(wmi))

	# 柱网间距由 def.get("gar_col_step", 3) 控制（3 / 4 / 5）
	var col_step = int(lv.def.get("gar_col_step", 3))
	var pb = Geom.Builder.new()
	pb.mat = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.56, 0.56, 0.55))
	var col_size = 0.45
	for i in range(col_step, lv.W - 2, col_step):
		for j in range(col_step, lv.H - 2, col_step):
			var c = lv._cell(i, j)
			# 柱子放在格子中心偏一点，让车道保持通畅
			var cx = c.x + lv.cell * 0.5
			var cz = c.z + lv.cell * 0.5
			pb.box(Vector3(cx - col_size, 0, cz - col_size),
				Vector3(cx + col_size, lv.wall_h, cz + col_size))

	# 结构梁与吊顶井字格：主梁横竖连接所有柱列，形成下沉 35cm 的结构梁格
	for i in range(col_step, lv.W - 2, col_step):
		var cx = lv._cell(i, 0).x + lv.cell * 0.5
		pb.box(Vector3(cx - 0.35, lv.wall_h - 0.38, 0), Vector3(cx + 0.35, lv.wall_h, th))
	for j in range(col_step, lv.H - 2, col_step):
		var cz = lv._cell(0, j).z + lv.cell * 0.5
		pb.box(Vector3(0, lv.wall_h - 0.38, cz - 0.35), Vector3(tw, lv.wall_h, cz + 0.35))

	# 次梁：中间间隔 4 米的井字肋梁，使整个车库天花板呈现清晰的结构梁格子
	for i in range(0, lv.W, 2):
		var cx = lv._cell(i, 0).x
		pb.box(Vector3(cx - 0.10, lv.wall_h - 0.22, 0), Vector3(cx + 0.10, lv.wall_h, th))
	for j in range(0, lv.H, 2):
		var cz = lv._cell(0, j).z
		pb.box(Vector3(0, lv.wall_h - 0.22, cz - 0.10), Vector3(tw, lv.wall_h, cz + 0.10))

	if not pb.is_empty():
		var pmi: MeshInstance3D = pb.build(pb.mat)
		lv.add_child(pmi)
		pmi.add_child(Geom.add_collision(pmi))

	# 车位白线 + 车道黄线（薄片，不参与行走）
	var line_b = Geom.Builder.new()
	var white = StandardMaterial3D.new()
	white.albedo_color = Color(0.82, 0.82, 0.78)
	white.roughness = 0.9
	line_b.mat = white
	for i in range(2, lv.W - 2, col_step):
		for j in range(2, lv.H - 2, col_step):
			var c = lv._cell(i, j)
			# 每个"车位组"画四条分隔短线
			for k in range(3):
				var z = c.z + float(k) * (lv.cell * 0.8)
				line_b.box(Vector3(c.x, 0.01, z), Vector3(c.x + lv.cell * 1.6, 0.02, z + 0.08))
			line_b.box(Vector3(c.x, 0.01, c.z), Vector3(c.x + 0.08, 0.02, c.z + lv.cell * 1.6))
	var lmi: MeshInstance3D = line_b.build(line_b.mat)
	lv.add_child(lmi)

	# 地面刷色分区（例如 "blue" / "green" / "yellow"）
	var gar_zone = str(lv.def.get("gar_zone", ""))
	if gar_zone != "":
		var zone_col = Color(0.30, 0.38, 0.50)
		if gar_zone == "green":
			zone_col = Color(0.26, 0.44, 0.32)
		elif gar_zone == "yellow":
			zone_col = Color(0.58, 0.52, 0.28)
		elif gar_zone == "blue":
			zone_col = Color(0.30, 0.38, 0.50)
		else:
			zone_col = Color.from_string(gar_zone, Color(0.30, 0.38, 0.50))

		var zone_b = Geom.Builder.new()
		var zone_mat = StandardMaterial3D.new()
		zone_mat.albedo_color = zone_col
		zone_mat.roughness = 0.92
		zone_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		zone_mat.metallic = 0.0
		zone_b.mat = zone_mat
		var zone_k = 0
		for i in range(2, lv.W - 2, col_step):
			for j in range(2, lv.H - 2, col_step):
				if zone_k % 2 == 0:
					var c = lv._cell(i, j)
					zone_b.box(Vector3(c.x + 0.1, 0.005, c.z + 0.1),
						Vector3(c.x + lv.cell * 1.5, 0.015, c.z + lv.cell * 1.5))
				zone_k += 1
		if not zone_b.is_empty():
			var zmi: MeshInstance3D = zone_b.build(zone_mat)
			lv.add_child(zmi)

	# 车位填充：彻底移除玩具低模车，改用写实 user_car 与防尘罩车，数量控制在4~5辆内保证 Draw Call
	var gar_cars = float(lv.def.get("gar_cars", 0.35))
	var car_slots: Array = []
	for i in range(2, lv.W - 2, col_step):
		for j in range(2, lv.H - 2, col_step):
			car_slots.append(lv._cell(i, j) + Vector3(lv.cell * 0.8, 0, lv.cell * 0.8))
	car_slots.shuffle()
	var n_cars = mini(int(car_slots.size() * gar_cars), 3)
	for k in range(mini(n_cars, car_slots.size())):
		var pos: Vector3 = car_slots[k]
		if k == 0 and ModelsDB.has("user_car"):
			var node = lv._spawn_model("user_car", pos)
			if node:
				node.rotation.y = (PI * 0.5 if lv.rng.randf() < 0.5 else 0.0)
				continue
		elif k == 1 and ModelsDB.has("covered_car"):
			var cnode = lv._spawn_model("covered_car", pos)
			if cnode:
				cnode.rotation.y = (PI * 0.5 if lv.rng.randf() < 0.5 else 0.0)
				continue
		# 兜底：写实防尘罩车
		var car = Props.container("car", ["cloth", "alcohol", "glowstick", "ration", "lighter"])
		car.position = pos
		car.rotation.y = PI * 0.5 if lv.rng.randf() < 0.5 else 0.0
		lv.add_child(car)

	# 灯管：密切成排、均匀覆盖，布置于结构梁下方，确保全场无死黑盲区。
	# 换成真实 PBR 贴图后混凝土反照率只剩 0.2 左右，原来 16 米一格的灯
	# 只够照亮灯下那一圈，柱子背后和车位深处全是黑的，所以中间再补一排灯，
	# 把照明网格压到 8 米一格（灯具几何仍是合批的，只多几个 OmniLight）。
	var light_step = 2
	for i in range(1, lv.W - 1, light_step):
		for j in range(1, lv.H - 1, light_step):
			var c = lv._cell(i, j)
			var lamp = lv._make_light(c + Vector3(0, lv.wall_h - 0.35, 0), false)
			lamp.light_energy = float(lv.def.get("light_e", 3.4))
			lamp.omni_range = lv.cell * 2.2
			if i + 1 < lv.W - 1 and j + 1 < lv.H - 1:
				var c2 = lv._cell(i + 1, j + 1)
				var lamp2 = lv._make_light(c2 + Vector3(0, lv.wall_h - 0.35, 0), false)
				lamp2.light_energy = float(lv.def.get("light_e", 3.4))
				lamp2.omni_range = lv.cell * 2.2

	# 可走点：车道中心线（避开柱子）
	for i in range(lv.W):
		for j in range(lv.H):
			if i % col_step == 1 and j % col_step == 1:
				continue
			lv.walk_pts.append(lv._cell(i, j))

	# 坡道装饰与附加结构
	_garage_extras(lv)

	# 出生点
	lv.spawn_cell = lv._cell(lv.W / 2, lv.H / 2)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

## 停车场的附加结构：坡道口、下层平台、缴费亭、指示牌

static func _garage_extras(lv) -> void:
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	# ---- 车库杂物：货架、铁桶、工具箱、轮胎、锥桶、托盘（真模型，整批合并）----
	var g_pb = PropBatch.new()
	# 靠后墙一排钢制货架
	var back_z = th - 1.1
	var gx = 3.0
	while gx < tw - 3.0:
		g_pb.add("prop_shelf_steel", Vector3(gx, 0, back_z), PI, true)
		gx += 3.2
	# 托盘：贴着货架下沿横放
	for k in range(8):
		var px = lv.rng.randf_range(2.5, tw - 2.5)
		g_pb.add("prop_pallet", Vector3(px, 0, th - 2.0), lv.rng.randf_range(-0.15, 0.15), false)
	# 铁桶：货架前面随意堆，桶身立着
	for k in range(12):
		var bx = lv.rng.randf_range(2.0, tw - 2.0)
		var bz = th - lv.rng.randf_range(2.6, 5.2)
		if Vector3(bx, 0, bz).distance_to(lv.player_spawn) < 2.0:
			continue
		g_pb.add("prop_barrel", Vector3(bx, 0, bz), lv.rng.randf() * TAU, true)
	# 工具箱：随手扔在地上的
	for k in range(8):
		var tx = lv.rng.randf_range(2.0, tw - 2.0)
		var tz = th - lv.rng.randf_range(2.2, 6.0)
		g_pb.add("prop_toolbox_metal", Vector3(tx, 0, tz), lv.rng.randf() * TAU, false)
	# 轮胎：靠侧墙码成两摞
	for k in range(5):
		var tz2 = 4.0 + float(k) * 3.0
		g_pb.add("prop_tyre_old", Vector3(1.6, 0.0, tz2), 0.0, false)
		g_pb.add("prop_tyre_old", Vector3(1.6, 0.17, tz2), 0.4, false)
		g_pb.add("prop_tyre_old", Vector3(tw - 1.6, 0.0, tz2), 0.0, false)
		g_pb.add("prop_tyre_old", Vector3(tw - 1.6, 0.17, tz2), 0.4, false)
	# 锥桶：绕着柱网散放，提示"这里在施工"
	for k in range(12):
		var cx2 = lv.rng.randf_range(3.0, tw - 3.0)
		var cz2 = lv.rng.randf_range(3.0, th - 3.0)
		if Vector3(cx2, 0, cz2).distance_to(lv.player_spawn) < 2.0:
			continue
		g_pb.add("prop_traffic_cone", Vector3(cx2, 0, cz2), 0.0, false)
	g_pb.flush(lv)

	var has_ramp = bool(lv.def.get("gar_ramp", false))
	if has_ramp:
		# 通向低半层的坡道（第二层车位）：缓坡 + 下层平台
		var ramp_b = Geom.Builder.new()
		ramp_b.mat = lv._pbr("brushed_concrete_04", 2.0, Color(0.45, 0.45, 0.44))
		var rx = tw * 0.5
		var rz = lv.cell * 2.0
		var ramp_len = 12.0
		var ramp_drop = -1.8
		var steps = 12
		for k in range(steps):
			var t0 = float(k) / float(steps)
			var t1 = float(k + 1) / float(steps)
			var y0 = ramp_drop * t0
			var y1 = ramp_drop * t1
			ramp_b.box(Vector3(rx - 3.2, y1, rz + t0 * ramp_len),
				Vector3(rx + 3.2, y0 + 0.1, rz + t1 * ramp_len))
		# 坡道两侧护栏矮墙
		ramp_b.box(Vector3(rx - 3.5, ramp_drop, rz), Vector3(rx - 3.2, 0.9, rz + ramp_len))
		ramp_b.box(Vector3(rx + 3.2, ramp_drop, rz), Vector3(rx + 3.5, 0.9, rz + ramp_len))

		# 下层平台（第二层车位）
		var plat_z0 = rz + ramp_len
		var plat_z1 = plat_z0 + 16.0
		ramp_b.box(Vector3(rx - 10.0, ramp_drop - 0.5, plat_z0), Vector3(rx + 10.0, ramp_drop, plat_z1))
		# 下层四周挡土墙
		ramp_b.box(Vector3(rx - 10.5, ramp_drop, plat_z0), Vector3(rx - 10.0, 0, plat_z1))
		ramp_b.box(Vector3(rx + 10.0, ramp_drop, plat_z0), Vector3(rx + 10.5, 0, plat_z1))
		ramp_b.box(Vector3(rx - 10.5, ramp_drop, plat_z1), Vector3(rx + 10.5, 0, plat_z1 + 0.5))
		# 北侧围墙（留出坡道口宽 6.4m）
		ramp_b.box(Vector3(rx - 10.5, ramp_drop, plat_z0 - 0.5), Vector3(rx - 3.2, 0, plat_z0))
		ramp_b.box(Vector3(rx + 3.2, ramp_drop, plat_z0 - 0.5), Vector3(rx + 10.5, 0, plat_z0))

		var rmi: MeshInstance3D = ramp_b.build(ramp_b.mat)
		lv.add_child(rmi)
		rmi.add_child(Geom.add_collision(rmi))

		# 坡道与下层可走点
		for k in range(steps):
			var t = float(k) / float(steps)
			lv.walk_pts.append(Vector3(rx, ramp_drop * t + 0.5, rz + t * ramp_len))
		for px in [-6.0, 0.0, 6.0]:
			for pz in [4.0, 8.0, 12.0]:
				lv.walk_pts.append(Vector3(rx + px, ramp_drop + 0.5, plat_z0 + pz))

		# 下层车位放车与照明
		var low_car_pos = Vector3(rx - 5.0, ramp_drop, plat_z0 + 8.0)
		var low_car = Props.container("car", ["cloth", "plastic", "alcohol", "ration"])
		low_car.position = low_car_pos
		lv.add_child(low_car)
		var low_lamp = lv._make_light(Vector3(rx, ramp_drop + lv.wall_h - 0.4, plat_z0 + 8.0), true)
		low_lamp.light_energy *= 1.4

	# 车库配电立柱与配电箱（彻底移除原先纯浅蓝色的售货机占位方块）
	var col_pos = Vector3(tw * 0.5 + 4.0, 0, th * 0.5)
	var pbox_holder = Node3D.new()
	pbox_holder.position = col_pos
	var col_mi = Props.box_mesh(Vector3(0.7, lv.wall_h, 0.7), Geom.plain_material("gar_pbox_col", Color(0.48, 0.48, 0.47), 0.9), Vector3(0, lv.wall_h * 0.5, 0))
	pbox_holder.add_child(col_mi)
	var col_body = Geom.box_body(Vector3(0.7, lv.wall_h, 0.7))
	# col_mi 自己已经在 y = wall_h*0.5 上了，碰撞体作为它的子节点不能再抬一次，
	# 否则碰撞盒会跑到立柱头顶上方半根柱子的高度，那里什么都没有，却挡人。
	col_body.position = Vector3.ZERO
	col_mi.add_child(col_body)
	if ModelsDB.has("utility_box"):
		var ub = lv._spawn_model("utility_box", col_pos + Vector3(0, 1.4, 0.38), false)
		if ub:
			ub.rotation.y = 0.0
	elif ModelsDB.has("power_box"):
		var pb = lv._spawn_model("power_box", col_pos + Vector3(0, 1.4, 0.38), false)
		if pb:
			pb.rotation.y = 0.0
	lv.add_child(pbox_holder)

	# 顶上的管道（停车场都有）
	lv._pipes()

static func _decorate_fun(lv) -> void:
	# 气球与彩带（调低纯色塑料饱和度，采用哑光旧化质感）
	var cols = [Color(0.62, 0.28, 0.30), Color(0.30, 0.40, 0.55), Color(0.65, 0.56, 0.28), Color(0.32, 0.50, 0.38)]
	for n2 in range(40):
		var c: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		var bal = MeshInstance3D.new()
		var sph = SphereMesh.new()
		sph.radius = 0.16
		bal.mesh = sph
		bal.material_override = Geom.plain_material("fbal" + str(n2), cols[lv.rng.randi() % cols.size()], 0.85)
		bal.position = c + Vector3(lv.rng.randf_range(-1.5, 1.5), 2.2 + lv.rng.randf(), lv.rng.randf_range(-1.5, 1.5))
		lv.add_child(bal)
	# 派对桌 & 蛋糕（别吃）
	for n2 in range(8):
		var c2: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		var tab = Props.box_mesh(Vector3(1.6, 0.75, 0.9), Geom.plain_material("ftab", Color(0.52, 0.48, 0.44), 0.95), Vector3(0, 0.375, 0))
		tab.position = c2
		lv.add_child(tab)
		var body = Geom.box_body(Vector3(1.6, 0.8, 0.9))
		# 桌面板已经抬到 y=0.375，碰撞体挂在桌面板下面会再抬 0.375，
		# 结果碰撞盒浮在桌面上方 —— 所以直接挂到层级下，按桌面高度摆。
		body.position = c2 + Vector3(0, 0.4, 0)
		lv.add_child(body)
		var cake = Props.box_mesh(Vector3(0.4, 0.25, 0.4), Geom.plain_material("cake", Color(0.78, 0.74, 0.68), 0.95), Vector3(0, 0.9, 0))
		tab.add_child(cake)

## =====================================================================================
## Level 7「Thalassophobia」深海恐惧 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-7）：
##   · 两层空间：第 1 层是淹水大厅/入口房间（水深及踝至及胸），天花板高约 3m，
##     有门或缺口通向外部无垠的未知大洋。
##   · 第 2 层是无边无际、深不见底的寒冷黑暗大洋，深处重力异常，下潜极深。
##   · 水面稀疏散布几处露出水面的礁石/浮岛，大小 2~4m，露出水面 0.3~1.2m。
##   · 出口：水下洞穴通往 Level 8，水下石台上的木门通往 Level 9。
## =====================================================================================

static func _gen_mall(lv) -> void:
	lv.W = 16
	lv.H = 40
	lv.cell = 4.0
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	lv._init_grid_open()

	var mat_mall_tile = lv._pbr("dirty_tiles", 1.5, Color(0.68, 0.66, 0.62))
	var mat_mall_wall = lv._pbr("beige_wall_001", 2.0, Color(0.70, 0.68, 0.64))
	var mat_store_front = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.45, 0.45, 0.46))
	var mat_glass = StandardMaterial3D.new()
	mat_glass.albedo_color = Color(0.7, 0.85, 0.95, 0.35)
	mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_glass.roughness = 0.1
	mat_glass.metallic = 0.4
	var mat_brass_trim = Geom.plain_material("mall_brass", Color(0.78, 0.65, 0.32), 0.3, 0.8)
	var mat_atrium_skylight = StandardMaterial3D.new()
	mat_atrium_skylight.albedo_color = Color(0.35, 0.40, 0.45)
	mat_atrium_skylight.emission_enabled = false
	mat_atrium_skylight.roughness = 0.3

	# 全局地面 (z: 0..160, x: 0..64)
	var b_floor = Geom.Builder.new(); b_floor.mat = mat_mall_tile
	b_floor.box(Vector3(-1.0, -0.5, -1.0), Vector3(tw + 1.0, 0.0, th + 1.0))
	lv._commit_boxes(b_floor)

	# 外围闭合墙 (高 5.0m)
	var b_outer = Geom.Builder.new(); b_outer.mat = mat_mall_wall
	b_outer.box(Vector3(-0.5, 0, -0.5), Vector3(tw + 0.5, 5.0, 0))
	b_outer.box(Vector3(-0.5, 0, th), Vector3(tw + 0.5, 5.0, th + 0.5))
	b_outer.box(Vector3(-0.5, 0, -0.5), Vector3(0, 5.0, th + 0.5))
	b_outer.box(Vector3(tw, 0, -0.5), Vector3(tw + 0.5, 5.0, th + 0.5))
	lv._commit_boxes(b_outer)

	# 天花板
	var b_ceil_shop = Geom.Builder.new(); b_ceil_shop.mat = lv._pbr("ceiling_interior", 2.0, Color(0.65, 0.65, 0.62))
	var b_ceil_corr = Geom.Builder.new(); b_ceil_corr.mat = lv._pbr("ceiling_interior", 2.0, Color(0.65, 0.65, 0.62))
	var b_ceil_atrium = Geom.Builder.new(); b_ceil_atrium.mat = mat_atrium_skylight
	var b_walls = Geom.Builder.new(); b_walls.mat = mat_mall_wall
	var b_fronts = Geom.Builder.new(); b_fronts.mat = mat_store_front
	var b_glass = Geom.Builder.new(); b_glass.mat = mat_glass
	var b_metal = Geom.Builder.new(); b_metal.mat = mat_brass_trim

	# 中庭挑高 9.0m
	b_ceil_atrium.box(Vector3(0, 9.0, 50.0), Vector3(tw, 9.4, 76.0))
	b_ceil_atrium.box(Vector3(0, 9.0, 110.0), Vector3(tw, 9.4, 136.0))

	# 主走廊天花 (高 5.0m)
	b_ceil_corr.box(Vector3(28.0, 5.0, 0.0), Vector3(36.0, 5.3, 50.0))
	b_ceil_corr.box(Vector3(28.0, 5.0, 76.0), Vector3(36.0, 5.3, 110.0))
	b_ceil_corr.box(Vector3(28.0, 5.0, 136.0), Vector3(36.0, 5.3, 160.0))

	# 商铺区天花 (高 4.2m)
	b_ceil_shop.box(Vector3(0.0, 4.2, 0.0), Vector3(28.0, 4.4, 50.0))
	b_ceil_shop.box(Vector3(36.0, 4.2, 0.0), Vector3(tw, 4.4, 50.0))
	b_ceil_shop.box(Vector3(0.0, 4.2, 76.0), Vector3(28.0, 4.4, 110.0))
	b_ceil_shop.box(Vector3(36.0, 4.2, 76.0), Vector3(tw, 4.4, 110.0))
	b_ceil_shop.box(Vector3(0.0, 4.2, 136.0), Vector3(28.0, 4.4, 160.0))
	b_ceil_shop.box(Vector3(36.0, 4.2, 136.0), Vector3(tw, 4.4, 160.0))

	# 商铺隔断墙与店铺门面 (面宽 10~14m)
	var store_z_ranges = [[4.0, 48.0], [78.0, 108.0], [138.0, 156.0]]
	for r in store_z_ranges:
		var z_start: float = r[0]
		var z_end: float = r[1]
		var cur_z = z_start
		while cur_z < z_end - 6.0:
			var w_store = lv.rng.randf_range(10.0, 14.0)
			if cur_z + w_store > z_end:
				w_store = z_end - cur_z
			var next_z = cur_z + w_store

			b_walls.box(Vector3(0, 0, cur_z - 0.15), Vector3(28.0, 4.2, cur_z + 0.15))
			b_walls.box(Vector3(36.0, 0, cur_z - 0.15), Vector3(tw, 4.2, cur_z + 0.15))

			b_fronts.box(Vector3(27.8, 0, cur_z), Vector3(28.2, 4.2, cur_z + 2.0))
			b_fronts.box(Vector3(27.8, 0, next_z - 2.0), Vector3(28.2, 4.2, next_z))
			b_fronts.box(Vector3(27.8, 3.2, cur_z + 2.0), Vector3(28.2, 4.2, next_z - 2.0))
			b_glass.box(Vector3(27.95, 0.4, cur_z + 2.0), Vector3(28.05, 3.2, cur_z + 4.5))

			b_fronts.box(Vector3(35.8, 0, cur_z), Vector3(36.2, 4.2, cur_z + 2.0))
			b_fronts.box(Vector3(35.8, 0, next_z - 2.0), Vector3(36.2, 4.2, next_z))
			b_fronts.box(Vector3(35.8, 3.2, cur_z + 2.0), Vector3(36.2, 4.2, next_z - 2.0))
			b_glass.box(Vector3(35.95, 0.4, cur_z + 2.0), Vector3(36.05, 3.2, cur_z + 4.5))

			lv._mark_walk(Vector3(14.0, 0.0, (cur_z + next_z) * 0.5))
			lv._mark_walk(Vector3(50.0, 0.0, (cur_z + next_z) * 0.5))
			cur_z = next_z

	# 悬空自动扶梯 (停在半空的自动扶梯)
	var esc_x = 32.0
	var esc_z0 = 54.0
	var esc_len = 16.0
	for step in range(20):
		var t_esc = float(step) / 20.0
		var sy = t_esc * 4.5
		var sz = esc_z0 + t_esc * esc_len
		b_metal.box(Vector3(esc_x - 1.0, sy, sz), Vector3(esc_x + 1.0, sy + 0.22, sz + 0.8))
	b_metal.box(Vector3(esc_x - 1.15, 0, esc_z0), Vector3(esc_x - 0.95, 5.0, esc_z0 + esc_len))
	b_metal.box(Vector3(esc_x + 0.95, 0, esc_z0), Vector3(esc_x + 1.15, 5.0, esc_z0 + esc_len))

	# 中庭二层回廊与玻璃护栏
	b_metal.box(Vector3(12.0, 4.4, 50.0), Vector3(20.0, 4.6, 76.0))
	b_glass.box(Vector3(19.9, 4.6, 50.0), Vector3(20.1, 5.6, 76.0))
	b_metal.box(Vector3(44.0, 4.4, 50.0), Vector3(52.0, 4.6, 76.0))
	b_glass.box(Vector3(43.9, 4.6, 50.0), Vector3(44.1, 5.6, 76.0))

	# 水池
	var b_pool = Geom.Builder.new(); b_pool.mat = lv._pbr("dirty_tiles", 1.0, Color(0.2, 0.45, 0.55))
	b_pool.box(Vector3(27.0, -0.4, 65.0), Vector3(37.0, 0.05, 73.0))
	b_pool.box(Vector3(28.0, -0.4, 66.0), Vector3(36.0, -0.05, 72.0))
	lv._commit_boxes(b_pool)

	var pool_water = MeshInstance3D.new()
	var pm_pool = PlaneMesh.new()
	pm_pool.size = Vector2(8.0, 6.0)
	pool_water.mesh = pm_pool
	pool_water.position = Vector3(32.0, -0.1, 69.0)
	var mat_pwater = StandardMaterial3D.new()
	mat_pwater.albedo_color = Color(0.15, 0.55, 0.65, 0.7)
	mat_pwater.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_pwater.roughness = 0.1
	pool_water.material_override = mat_pwater
	lv.add_child(pool_water)

	if lv.rng.randf() < 0.5:
		var jf_light = OmniLight3D.new()
		jf_light.light_color = Color(0.25, 0.95, 0.90)
		jf_light.light_energy = 2.4
		jf_light.omni_range = 7.0
		jf_light.position = Vector3(32.0, 0.5, 69.0)
		lv.add_child(jf_light)

		var b_jf = Geom.Builder.new()
		var mat_jf = StandardMaterial3D.new()
		mat_jf.albedo_color = Color(0.3, 0.95, 0.9, 0.8)
		mat_jf.emission_enabled = true
		mat_jf.emission = Color(0.35, 1.0, 0.95)
		mat_jf.emission_energy_multiplier = 2.5
		b_jf.mat = mat_jf
		for j in range(4):
			var jx = 32.0 + lv.rng.randf_range(-2.5, 2.5)
			var jz = 69.0 + lv.rng.randf_range(-1.8, 1.8)
			b_jf.box(Vector3(jx - 0.2, 0.1, jz - 0.2), Vector3(jx + 0.2, 0.45, jz + 0.2))
		if not b_jf.is_empty():
			var jmi: MeshInstance3D = b_jf.build(b_jf.mat)
			lv.add_child(jmi)

	# 美食广场
	var food_pb = PropBatch.new()
	for row in range(4):
		for col in range(3):
			var tx = 24.0 + float(col) * 8.0
			var tz = 114.0 + float(row) * 5.0
			food_pb.add("prop_table_wood", Vector3(tx, 0, tz), 0.0, true)
			food_pb.add("prop_chair_school", Vector3(tx - 0.8, 0, tz), PI * 0.5, true)
			food_pb.add("prop_chair_school", Vector3(tx + 0.8, 0, tz), -PI * 0.5, true)
			lv._mark_walk(Vector3(tx, 0, tz + 1.8))
	food_pb.flush(lv)

	# 商铺陈设杂物
	var mall_pb = PropBatch.new()
	for sz in [12.0, 26.0, 40.0, 86.0, 100.0, 144.0]:
		mall_pb.add("prop_shelf_steel", Vector3(10.0, 0, sz), PI * 0.5, true)
		mall_pb.add("prop_shelf_steel", Vector3(54.0, 0, sz), -PI * 0.5, true)
		mall_pb.add("prop_box_cardboard", Vector3(14.0, 0, sz + 1.0), 0.4, false)
		mall_pb.add("prop_box_cardboard", Vector3(50.0, 0, sz - 1.0), -0.6, false)
		mall_pb.add("prop_trash_can_metal", Vector3(27.0, 0, sz), 0.0, true)
		mall_pb.add("prop_trash_can_metal", Vector3(37.0, 0, sz), 0.0, true)
	mall_pb.flush(lv)

	lv._commit_boxes(b_ceil_shop)
	lv._commit_boxes(b_ceil_corr)
	lv._commit_boxes(b_ceil_atrium)
	lv._commit_boxes(b_walls)
	lv._commit_boxes(b_fronts)
	lv._commit_boxes(b_glass)
	lv._commit_boxes(b_metal)

	# 预设 M.E.G. 前哨基地位置
	var bases: Array = lv.def.get("bases", [])
	if not bases.is_empty():
		lv.base_rooms.append({"base": bases[0], "cell": Vector3(20.0, 0.0, 120.0)})

	# 走廊主照明与商铺下照灯
	for lz in range(4, int(th) - 4, 8):
		var is_atrium = ((lz >= 50 and lz <= 76) or (lz >= 110 and lz <= 136))
		var lh = 8.2 if is_atrium else 4.6
		var l = lv._make_light(Vector3(32.0, lh, float(lz)), false)
		if is_atrium:
			l.omni_range = 16.0
			l.light_energy *= 1.1
		else:
			l.omni_range = 12.0
			if (lz % 24 == 4):
				var sl_l = lv._make_light(Vector3(14.0, 3.8, float(lz)), false)
				sl_l.omni_range = 9.0
				var sl_r = lv._make_light(Vector3(50.0, 3.8, float(lz)), false)
				sl_r.omni_range = 9.0

	# 行走点
	for pz in range(2, int(th) - 2, 3):
		lv._mark_walk(Vector3(32.0, 0.0, float(pz)))
		lv._mark_walk(Vector3(30.0, 0.0, float(pz)))
		lv._mark_walk(Vector3(34.0, 0.0, float(pz)))

	lv._mark_walk(Vector3(24.0, 0.0, 60.0))
	lv._mark_walk(Vector3(40.0, 0.0, 60.0))
	lv._mark_walk(Vector3(32.0, 0.0, 63.0))

	lv.spawn_cell = Vector3(32.0, 0.0, 16.0)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## Level 1「The Habitable Zone」可居区 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-1）：
##   · 巨大空旷的工业仓库大厅，挑高 4.5~6.0m，立柱跨度大（8m+）。
##   · 天花板下 0.5m 处横贯 2~3 根工业管道，偶传敲击声；地面常有积水滩（15~25处，y=0.005）。
##   · 货物堆放：木托盘、瓦楞纸箱与木箱堆叠成排，货架林立。
##   · 工业荧光灯管：每隔 40~90 秒有 0.6~1.5 秒的接触不良频闪与断电。
##   · 三大前哨基地：
##       1. M.E.G. Base Alpha (30x30m 防护隔离区、指挥台、军用床铺、工作台)
##       2. Tom's Diner (汤姆餐馆，木吧台、餐桌椅、招牌)
##       3. B.N.T.G. Trader's Keep (商人之堡，货箱城堡、贸易柜台)
## =====================================================================================

static func _gen_warehouse(lv) -> void:
	lv.W = 20
	lv.H = 20
	lv.cell = 8.0
	lv.wall_h = 5.4
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	lv._init_grid_open()

	var mat_wh_floor = lv._pbr("brushed_concrete_04", 2.0, Color(0.42, 0.44, 0.45))
	var mat_wh_wall = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.58, 0.58, 0.56))
	var mat_wh_col = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.52, 0.52, 0.50))
	var mat_pipe = lv._pbr("green_metal_rust", 1.5, Color(0.35, 0.42, 0.38))
	var mat_puddle = StandardMaterial3D.new()
	mat_puddle.albedo_color = Color(0.18, 0.22, 0.24, 0.85)
	mat_puddle.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_puddle.roughness = 0.04
	mat_puddle.metallic = 0.2

	# 1. 仓库整体地面、天花板与外围墙体
	var b_floor = Geom.Builder.new(); b_floor.mat = mat_wh_floor
	b_floor.box(Vector3(-1.0, -0.6, -1.0), Vector3(tw + 1.0, 0.0, th + 1.0))
	lv._commit_boxes(b_floor)

	var b_ceil = Geom.Builder.new(); b_ceil.mat = mat_wh_wall
	b_ceil.box(Vector3(-1.0, lv.wall_h, -1.0), Vector3(tw + 1.0, lv.wall_h + 0.5, th + 1.0))
	lv._commit_boxes(b_ceil)

	var b_wall = Geom.Builder.new(); b_wall.mat = mat_wh_wall
	b_wall.box(Vector3(-1.0, 0, -1.0), Vector3(tw + 1.0, lv.wall_h, 0))
	b_wall.box(Vector3(-1.0, 0, th), Vector3(tw + 1.0, lv.wall_h, th + 1.0))
	b_wall.box(Vector3(-1.0, 0, 0), Vector3(0, lv.wall_h, th))
	b_wall.box(Vector3(tw, 0, 0), Vector3(tw + 1.0, lv.wall_h, th))
	lv._commit_boxes(b_wall)

	# 2. 8m 跨度立柱网格 (0.9m x 0.9m 方柱) 与吊顶梁
	var b_cols = Geom.Builder.new(); b_cols.mat = mat_wh_col
	var col_size = 0.45
	for i in range(1, lv.W):
		for j in range(1, lv.H):
			var cx = float(i) * lv.cell
			var cz = float(j) * lv.cell
			if cx > 20.0 and cx < 44.0 and cz > 20.0 and cz < 44.0:
				continue
			b_cols.box(Vector3(cx - col_size, 0, cz - col_size), Vector3(cx + col_size, lv.wall_h, cz + col_size))

	for i in range(1, lv.W):
		var cx = float(i) * lv.cell
		b_cols.box(Vector3(cx - 0.25, lv.wall_h - 0.45, 0), Vector3(cx + 0.25, lv.wall_h, th))
	for j in range(1, lv.H):
		var cz = float(j) * lv.cell
		b_cols.box(Vector3(0, lv.wall_h - 0.45, cz - 0.25), Vector3(tw, lv.wall_h, cz + 0.25))
	lv._commit_boxes(b_cols)

	# 3. 天花板下 0.5m 处横贯全场的 3 根工业管道
	var b_pipes = Geom.Builder.new(); b_pipes.mat = mat_pipe
	var py = lv.wall_h - 0.5
	var pr = 0.14
	for px in [32.0, 80.0, 128.0]:
		b_pipes.box(Vector3(px - pr, py - pr, 0.0), Vector3(px + pr, py + pr, th))
		for pz in range(8, int(th), 16):
			b_pipes.box(Vector3(px - 0.04, py, float(pz) - 0.04), Vector3(px + 0.04, lv.wall_h, float(pz) + 0.04))
	for pz in [48.0, 112.0]:
		b_pipes.box(Vector3(0.0, py - pr * 0.8, pz - pr * 0.8), Vector3(tw, py + pr * 0.8, pz + pr * 0.8))
	lv._commit_boxes(b_pipes)

	# 4. 15~25 处贴地积水潭 (y = 0.005, 不加碰撞避免绊脚)
	var b_puddle = Geom.Builder.new(); b_puddle.mat = mat_puddle
	var puddle_count = lv.rng.randi_range(18, 24)
	for k in range(puddle_count):
		var pdx = lv.rng.randf_range(12.0, tw - 12.0)
		var pdz = lv.rng.randf_range(12.0, th - 12.0)
		var pdw = lv.rng.randf_range(1.5, 3.8)
		var pdh = lv.rng.randf_range(1.5, 4.2)
		b_puddle.box(Vector3(pdx - pdw * 0.5, 0.004, pdz - pdh * 0.5), Vector3(pdx + pdw * 0.5, 0.007, pdz + pdh * 0.5))
	if not b_puddle.is_empty():
		var pmi: MeshInstance3D = b_puddle.build(b_puddle.mat)
		lv.add_child(pmi)

	# 5. 三大前哨基地
	# A. M.E.G. Base Alpha (30m x 30m, X: 16..46, Z: 16..46)
	var b_alpha = Geom.Builder.new(); b_alpha.mat = mat_wh_col
	b_alpha.box(Vector3(16.0, 0, 16.0), Vector3(16.4, 1.2, 46.0))
	b_alpha.box(Vector3(16.0, 0, 16.0), Vector3(46.0, 1.2, 16.4))
	b_alpha.box(Vector3(45.6, 0, 16.0), Vector3(46.0, 1.2, 46.0))
	b_alpha.box(Vector3(16.0, 0, 45.6), Vector3(28.0, 1.2, 46.0))
	b_alpha.box(Vector3(34.0, 0, 45.6), Vector3(46.0, 1.2, 46.0))
	lv._commit_boxes(b_alpha)

	var banner_alpha = Props.base_banner("M.E.G. BASE ALPHA")
	banner_alpha.position = Vector3(31.0, 3.2, 45.8)
	lv.add_child(banner_alpha)

	var pb_alpha = PropBatch.new()
	pb_alpha.add("prop_bed", Vector3(20.0, 0, 22.0), 0.0, true)
	pb_alpha.add("prop_bed", Vector3(24.0, 0, 22.0), 0.0, true)
	pb_alpha.add("prop_desk_metal", Vector3(36.0, 0, 24.0), PI, true)
	pb_alpha.add("prop_office_chair", Vector3(36.0, 0, 22.8), 0.0, true)
	pb_alpha.add("prop_cabinet", Vector3(42.0, 0, 20.0), -PI * 0.5, true)
	pb_alpha.add("prop_whiteboard", Vector3(36.0, 0, 18.0), 0.0, true)
	pb_alpha.flush(lv)

	# B. Tom's Diner (汤姆餐馆，X: 64..88, Z: 20..40)
	var b_tom = Geom.Builder.new(); b_tom.mat = Geom.plain_material("tom_wood", Color(0.42, 0.28, 0.16), 0.7)
	b_tom.box(Vector3(68.0, 0, 24.0), Vector3(78.0, 1.1, 25.0))
	b_tom.box(Vector3(77.0, 0, 25.0), Vector3(78.0, 1.1, 30.0))
	lv._commit_boxes(b_tom)

	var banner_tom = Props.base_banner("TOM'S DINER")
	banner_tom.position = Vector3(73.0, 2.8, 24.5)
	lv.add_child(banner_tom)

	var pb_tom = PropBatch.new()
	# 餐馆用真餐桌餐椅（Poly Haven，实测桌 2.256x0.877x1.390 缩到 1.93x0.75，
	# 椅 0.434x0.973x0.576 缩到 0.40x0.90）。原来摆的是课桌配学生椅。
	# 桌子的长边沿 X，椅子摆在两条长边外侧，椅面朝向桌子（模型默认朝 +Z）。
	var tom_table := "prop_dining_table" if ModelsDB.has("prop_dining_table") else "prop_table_wood"
	var tom_chair := "prop_dining_chair" if ModelsDB.has("prop_dining_chair") else "prop_chair_school"
	var tom_half := ModelsDB.get_aabb(tom_table).size.z * 0.5 + 0.38
	for tom_x in [68.0, 76.0]:
		pb_tom.add(tom_table, Vector3(tom_x, 0, 34.0), 0.0, true)
		pb_tom.add(tom_chair, Vector3(tom_x - 0.45, 0, 34.0 - tom_half), 0.0, true)
		pb_tom.add(tom_chair, Vector3(tom_x + 0.45, 0, 34.0 - tom_half), 0.0, true)
		pb_tom.add(tom_chair, Vector3(tom_x - 0.45, 0, 34.0 + tom_half), PI, true)
		pb_tom.add(tom_chair, Vector3(tom_x + 0.45, 0, 34.0 + tom_half), PI, true)
	pb_tom.flush(lv)

	# C. B.N.T.G. Trader's Keep (商人之堡，X: 20..50, Z: 88..118)
	var b_keep = Geom.Builder.new(); b_keep.mat = mat_wh_col
	b_keep.box(Vector3(30.0, 0, 98.0), Vector3(40.0, 1.2, 100.0))
	lv._commit_boxes(b_keep)

	var banner_keep = Props.base_banner("B.N.T.G. TRADER'S KEEP")
	banner_keep.position = Vector3(35.0, 3.2, 99.0)
	lv.add_child(banner_keep)

	var pb_keep = PropBatch.new()
	for ci in range(3):
		pb_keep.add("prop_crate_wood", Vector3(28.0 + float(ci) * 4.0, 0, 94.0), 0.2, true)
		pb_keep.add("prop_crate_wood", Vector3(28.0 + float(ci) * 4.0, 1.0, 94.0), -0.1, true)
		pb_keep.add("prop_pallet", Vector3(28.0 + float(ci) * 4.0, 0, 104.0), 0.0, true)
	pb_keep.flush(lv)

	# 精确定位 3 大基地，由 _place_bases() 自动生成基地生活设施与 NPC
	var wh_bases: Array = lv.def.get("bases", [])
	if wh_bases.size() >= 3:
		lv.base_rooms.append({"base": wh_bases[0], "cell": Vector3(31.0, 0.0, 31.0)})
		lv.base_rooms.append({"base": wh_bases[1], "cell": Vector3(35.0, 0.0, 103.0)})
		lv.base_rooms.append({"base": wh_bases[2], "cell": Vector3(73.0, 0.0, 31.0)})

	# 6. 仓库常规货物堆垛
	var cargo_pb = PropBatch.new()
	for qx in range(60, int(tw) - 16, 16):
		for qz in range(60, int(th) - 16, 16):
			cargo_pb.add("prop_shelf_steel", Vector3(float(qx), 0, float(qz)), 0.0, true)
			cargo_pb.add("prop_pallet", Vector3(float(qx) + 3.0, 0, float(qz)), 0.0, true)
			cargo_pb.add("prop_crate_wood", Vector3(float(qx) + 3.0, 0.2, float(qz)), 0.1, true)
			cargo_pb.add("prop_box_cardboard", Vector3(float(qx) - 3.0, 0, float(qz)), 0.4, false)
			cargo_pb.add("prop_box_cardboard", Vector3(float(qx) - 3.0, 0.5, float(qz)), -0.2, false)
	cargo_pb.flush(lv)

	# 7. 仓库高棚吊灯布设：密度提升至 12 米一盏，扩大照射范围，确保大仓空间结构清晰可辨
	for lx in range(12, int(tw) - 4, 12):
		for lz in range(12, int(th) - 4, 12):
			var lamp = lv._make_light(Vector3(float(lx), lv.wall_h - 0.4, float(lz)), false)
			lamp.omni_range = 22.0

	# 8. 行走点记录
	for wx in range(8, int(tw) - 8, 8):
		for wz in range(8, int(th) - 8, 8):
			lv._mark_walk(Vector3(float(wx), 0.0, float(wz)))
			lv._mark_walk(Vector3(float(wx) + 4.0, 0.0, float(wz) + 4.0))

	lv._mark_walk(Vector3(26.0, 0.0, 28.0))
	lv._mark_walk(Vector3(34.0, 0.0, 28.0))
	lv._mark_walk(Vector3(31.0, 0.0, 42.0))

	lv.spawn_cell = Vector3(31.0, 0.0, 48.0)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## Level 3「Electrical Station」电气站 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-3）：
##   · 极度闷热、机器轰鸣的电缆隧道与变电走廊，高度 1.2~6.0m，平均 1.6m 狭窄逼仄走廊。
##   · 墙壁布满电线桥架、3~5 根挂墙电缆（直径 0.06m）、配电箱（0.6x0.9x0.25m）与变压器。
##   · 25%~35% 地面积水/油污/电缆积叠（厚度 0.15m），但不阻挡 walk_pts。
##   · 走廊贯穿约 120m，深处有 20x25m、高 8m 的中央变电大厅。
##   · 紫化（Purpification）：全后室仅记录到 17 例！
##     一具半截嵌进墙里的尸体，与周围墙体整体异变成紫色结晶，带有紫色 OmniLight3D 微光
##     和神秘字迹 "My beautiful creation..."！
## =====================================================================================

static func _gen_electric(lv) -> void:
	lv.W = 28
	lv.H = 28
	lv.cell = 4.0
	lv.wall_h = 3.2
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	lv._init_grid_open()

	var mat_elec_floor = lv._pbr("brushed_concrete_04", 2.0, Color(0.24, 0.25, 0.28))
	var mat_elec_wall = lv._pbr("dirty_tiles", 1.5, Color(0.32, 0.33, 0.36))
	var mat_tunnel_ceil = lv._pbr("concrete_slab_wall_02", 2.0, Color(0.28, 0.28, 0.30))
	var mat_cable = Geom.plain_material("cable_black", Color(0.12, 0.12, 0.13), 0.7, 0.0)
	var mat_box = Geom.plain_material("power_panel", Color(0.38, 0.40, 0.42), 0.4, 0.6)
	var mat_oil_puddle = StandardMaterial3D.new()
	mat_oil_puddle.albedo_color = Color(0.08, 0.08, 0.09, 0.9)
	mat_oil_puddle.roughness = 0.06
	mat_oil_puddle.metallic = 0.5
	mat_oil_puddle.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# 1. 基础地面与封闭外围
	var b_floor = Geom.Builder.new(); b_floor.mat = mat_elec_floor
	b_floor.box(Vector3(-1.0, -0.6, -1.0), Vector3(tw + 1.0, 0.0, th + 1.0))
	lv._commit_boxes(b_floor)

	var b_outer = Geom.Builder.new(); b_outer.mat = mat_elec_wall
	b_outer.box(Vector3(-1.0, 0, -1.0), Vector3(tw + 1.0, 8.5, 0))
	b_outer.box(Vector3(-1.0, 0, th), Vector3(tw + 1.0, 8.5, th + 1.0))
	b_outer.box(Vector3(-1.0, 0, 0), Vector3(0, 8.5, th))
	b_outer.box(Vector3(tw, 0, 0), Vector3(tw + 1.0, 8.5, th))
	lv._commit_boxes(b_outer)

	# 2. 狭窄逼仄走廊系统 (走廊宽 1.6m，高 1.6m~2.4m)
	var b_t_wall = Geom.Builder.new(); b_t_wall.mat = mat_elec_wall
	var b_t_ceil = Geom.Builder.new(); b_t_ceil.mat = mat_tunnel_ceil
	var b_cables = Geom.Builder.new(); b_cables.mat = mat_cable
	var b_boxes = Geom.Builder.new(); b_boxes.mat = mat_box
	var b_oil = Geom.Builder.new(); b_oil.mat = mat_oil_puddle

	var tunnel_coords = [12.0, 24.0, 36.0, 48.0, 60.0, 72.0]
	var corr_half_w = 0.8

	for i in range(tunnel_coords.size() - 1):
		for j in range(tunnel_coords.size() - 1):
			var x0: float = tunnel_coords[i] + corr_half_w
			var x1: float = tunnel_coords[i + 1] - corr_half_w
			var z0: float = tunnel_coords[j] + corr_half_w
			var z1: float = tunnel_coords[j + 1] - corr_half_w
			b_t_wall.box(Vector3(x0, 0, z0), Vector3(x1, 2.4, z1))

	for i in range(tunnel_coords.size()):
		var tx: float = tunnel_coords[i]
		var ch: float = 2.4 if (i % 2 == 0) else 2.8
		b_t_ceil.box(Vector3(tx - corr_half_w, ch, 8.0), Vector3(tx + corr_half_w, ch + 0.3, 76.0))

		for cable_idx in range(4):
			var cy = 0.6 + float(cable_idx) * 0.22
			b_cables.box(Vector3(tx - corr_half_w, cy - 0.03, 8.0), Vector3(tx - corr_half_w + 0.06, cy + 0.03, 76.0))
			b_cables.box(Vector3(tx + corr_half_w - 0.06, cy - 0.03, 8.0), Vector3(tx + corr_half_w, cy + 0.03, 76.0))

		for pz in range(14, 70, 16):
			b_boxes.box(Vector3(tx - corr_half_w, 0.8, float(pz) - 0.3), Vector3(tx - corr_half_w + 0.25, 1.7, float(pz) + 0.3))

	for j in range(tunnel_coords.size()):
		var tz: float = tunnel_coords[j]
		var ch2: float = 2.4 if (j % 2 == 1) else 2.8
		b_t_ceil.box(Vector3(8.0, ch2, tz - corr_half_w), Vector3(76.0, ch2 + 0.3, tz + corr_half_w))

		for cable_idx in range(3):
			var cy2 = 0.7 + float(cable_idx) * 0.25
			b_cables.box(Vector3(8.0, cy2 - 0.03, tz - corr_half_w), Vector3(76.0, cy2 + 0.03, tz - corr_half_w + 0.06))

	for i in range(tunnel_coords.size()):
		var tx: float = tunnel_coords[i]
		for pz in range(12, 70, 8):
			if lv.rng.randf() < 0.30:
				b_oil.box(Vector3(tx - corr_half_w + 0.05, 0.005, float(pz) - 1.5), Vector3(tx + corr_half_w - 0.05, 0.015, float(pz) + 1.5))

	lv._commit_boxes(b_t_wall)
	lv._commit_boxes(b_t_ceil)
	lv._commit_boxes(b_cables)
	lv._commit_boxes(b_boxes)
	if not b_oil.is_empty():
		var omi: MeshInstance3D = b_oil.build(b_oil.mat)
		lv.add_child(omi)

	# 3. 中央变电大厅 (20m x 25m, 高 8.0m！X: 84..104, Z: 50..75)
	var gx0 = 84.0; var gx1 = 104.0
	var gz0 = 50.0; var gz1 = 75.0
	var gh = 8.0

	var b_gen_hall = Geom.Builder.new(); b_gen_hall.mat = mat_elec_wall
	var b_gen_ceil = Geom.Builder.new(); b_gen_ceil.mat = mat_tunnel_ceil
	var b_gen_mach = Geom.Builder.new(); b_gen_mach.mat = Geom.plain_material("machinery_dark", Color(0.2, 0.22, 0.25), 0.4, 0.7)

	b_gen_hall.box(Vector3(gx0, 0, gz0 - 0.4), Vector3(gx1, gh, gz0))
	b_gen_hall.box(Vector3(gx0, 0, gz1), Vector3(gx1, gh, gz1 + 0.4))
	b_gen_hall.box(Vector3(gx0 - 0.4, 0, gz0), Vector3(gx0, gh, gz1))
	b_gen_hall.box(Vector3(gx1, 0, gz0), Vector3(gx1 + 0.4, gh, gz1))
	b_gen_ceil.box(Vector3(gx0, gh, gz0), Vector3(gx1, gh + 0.5, gz1))

	b_gen_mach.box(Vector3(88.0, 0, 56.0), Vector3(100.0, 3.5, 60.0))
	b_gen_mach.box(Vector3(88.0, 0, 65.0), Vector3(100.0, 3.5, 69.0))
	for ins_x in [90.0, 94.0, 98.0]:
		b_gen_mach.box(Vector3(ins_x - 0.3, 3.5, 57.7), Vector3(ins_x + 0.3, 5.2, 58.3))
		b_gen_mach.box(Vector3(ins_x - 0.3, 3.5, 66.7), Vector3(ins_x + 0.3, 5.2, 67.3))

	b_gen_mach.box(Vector3(gx0, 4.2, gz0), Vector3(gx0 + 2.0, 4.4, gz1))
	b_gen_mach.box(Vector3(gx1 - 2.0, 4.2, gz0), Vector3(gx1, 4.4, gz1))

	var mat_panel_screen = StandardMaterial3D.new()
	mat_panel_screen.albedo_color = Color(0.9, 0.95, 1.0)
	mat_panel_screen.emission_enabled = true
	mat_panel_screen.emission = Color(0.9, 0.95, 1.0)
	mat_panel_screen.emission_energy_multiplier = 3.2
	var b_mach_screen = Geom.Builder.new(); b_mach_screen.mat = mat_panel_screen
	for mx in [89.0, 93.0, 97.0]:
		b_mach_screen.box(Vector3(mx, 1.4, 55.9), Vector3(mx + 1.2, 2.1, 56.0))
		b_mach_screen.box(Vector3(mx, 1.4, 69.0), Vector3(mx + 1.2, 2.1, 69.1))
	lv._commit_boxes(b_mach_screen)

	lv._commit_boxes(b_gen_hall)
	lv._commit_boxes(b_gen_ceil)
	lv._commit_boxes(b_gen_mach)

	# 4. 紫化（Purpification）绝妙核心场景 —— 全后室仅记录到 17 例！
	var px0 = 84.0; var px1 = 92.0
	var pz0 = 18.0; var pz1 = 26.0

	var mat_purple = StandardMaterial3D.new()
	mat_purple.albedo_color = Color(0.65, 0.05, 0.85)
	mat_purple.emission_enabled = true
	mat_purple.emission = Color(0.85, 0.1, 0.95)
	mat_purple.emission_energy_multiplier = 2.2
	mat_purple.roughness = 0.2
	mat_purple.metallic = 0.1

	var b_purp = Geom.Builder.new(); b_purp.mat = mat_purple
	var b_purp_room = Geom.Builder.new(); b_purp_room.mat = mat_elec_wall
	var b_purp_ceil = Geom.Builder.new(); b_purp_ceil.mat = mat_tunnel_ceil

	b_purp_ceil.box(Vector3(px0, 3.0, pz0), Vector3(px1, 3.3, pz1))
	b_purp_room.box(Vector3(px0, 0, pz0 - 0.3), Vector3(px1 + 0.3, 3.0, pz0))
	b_purp_room.box(Vector3(px0, 0, pz1), Vector3(px1 + 0.3, 3.0, pz1 + 0.3))
	b_purp_room.box(Vector3(px1, 0, pz0), Vector3(px1 + 0.3, 3.0, pz1))

	var wall_center_z = (pz0 + pz1) * 0.5
	b_purp.box(Vector3(px1 - 0.45, 0.9, wall_center_z - 0.25), Vector3(px1 + 0.1, 1.45, wall_center_z + 0.25))
	b_purp.box(Vector3(px1 - 0.38, 1.45, wall_center_z - 0.16), Vector3(px1 + 0.05, 1.78, wall_center_z + 0.16))
	b_purp.box(Vector3(px1 - 0.75, 1.05, wall_center_z + 0.2), Vector3(px1 - 0.35, 1.18, wall_center_z + 0.32))

	for vi in range(7):
		var v_off = (float(vi) - 3.0) * 0.75
		b_purp.box(Vector3(px1 - 0.08, 0.2 + float(vi) * 0.35, wall_center_z + v_off - 0.2),
			Vector3(px1 + 0.02, 0.5 + float(vi) * 0.35, wall_center_z + v_off + 0.2))
		b_purp.box(Vector3(px1 - 1.8 + float(vi) * 0.22, 0.005, wall_center_z + v_off * 0.6),
			Vector3(px1 - 0.1, 0.04, wall_center_z + v_off * 0.6 + 0.35))

	lv._commit_boxes(b_purp_room)
	lv._commit_boxes(b_purp_ceil)
	lv._commit_boxes(b_purp)

	var label_purp = Props.make_label3d("My beautiful creation...", 28, Color(0.9, 0.3, 1.0))
	label_purp.position = Vector3(px1 - 0.06, 2.1, wall_center_z)
	label_purp.rotation.y = -PI * 0.5
	lv.add_child(label_purp)

	var purp_light = OmniLight3D.new()
	purp_light.light_color = Color(0.78, 0.12, 0.98)
	purp_light.light_energy = 2.6
	purp_light.omni_range = 6.5
	purp_light.position = Vector3((px0 + px1) * 0.5, 2.2, wall_center_z)
	lv.add_child(purp_light)

	# 5. 灯光布设
	for tx in tunnel_coords:
		for tz in tunnel_coords:
			var lamp = lv._make_light(Vector3(tx, 2.2, tz), false)
			lamp.light_color = lv.def.get("light_col", Color(0.88, 0.90, 0.95))
			lamp.light_energy = float(lv.def.get("light_e", 3.2))
			lamp.omni_range = 10.0
	for i in range(tunnel_coords.size() - 1):
		for tz in tunnel_coords:
			var mid_x: float = (tunnel_coords[i] + tunnel_coords[i+1]) * 0.5
			var lamp = lv._make_light(Vector3(mid_x, 2.2, tz), false)
			lamp.light_energy = float(lv.def.get("light_e", 3.0)) * 0.9
			lamp.omni_range = 9.0
	for j in range(tunnel_coords.size() - 1):
		for tx in tunnel_coords:
			var mid_z: float = (tunnel_coords[j] + tunnel_coords[j+1]) * 0.5
			var lamp = lv._make_light(Vector3(tx, 2.2, mid_z), false)
			lamp.light_energy = float(lv.def.get("light_e", 3.0)) * 0.9
			lamp.omni_range = 9.0

	var l_h1 = lv._make_light(Vector3(94.0, 4.5, 58.0), false)
	l_h1.omni_range = 18.0
	l_h1.light_energy = float(lv.def.get("light_e", 4.0)) * 1.3
	var l_h2 = lv._make_light(Vector3(94.0, 4.5, 67.0), false)
	l_h2.omni_range = 18.0
	l_h2.light_energy = float(lv.def.get("light_e", 4.0)) * 1.3
	for hx in [86.0, 94.0, 102.0]:
		for hz in [52.0, 73.0]:
			var wl = lv._make_light(Vector3(hx, 3.2, hz), false)
			wl.omni_range = 14.0
			wl.light_energy = float(lv.def.get("light_e", 4.0))

	# 6. 行走点生成
	for i in range(tunnel_coords.size()):
		var tx: float = tunnel_coords[i]
		for pz in range(8, 76, 4):
			lv._mark_walk(Vector3(tx, 0.0, float(pz)))
	for j in range(tunnel_coords.size()):
		var tz: float = tunnel_coords[j]
		for px in range(8, 76, 4):
			lv._mark_walk(Vector3(float(px), 0.0, tz))

	for gx in range(int(gx0) + 2, int(gx1) - 2, 4):
		for gz in range(int(gz0) + 2, int(gz1) - 2, 4):
			lv._mark_walk(Vector3(float(gx), 0.0, float(gz)))

	lv._mark_walk(Vector3((px0 + px1) * 0.5, 0.0, wall_center_z))
	lv._mark_walk(Vector3(px1 - 1.2, 0.0, wall_center_z))

	lv.spawn_cell = Vector3(12.0, 0.0, 12.0)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)


## =====================================================================================
## 欢乐号游轮（Level 26「The SS Fun =)」）—— 忠于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-26）：
##   · 一艘近 500 英尺（约 150 米）、宽约 60 英尺（18 米）的远洋游轮
##   · 原名 Adventure，船名被涂改成 SS Fun =)
##   · 靠绿雾切入切出移动，电力永不中断
##   · 上甲板：被派对客糟蹋成垃圾场，满地血污；血红色的泳池（漂浮遇害者遗物）；
##     露天餐厅/酒吧残骸（翻倒桌椅、破碎吊灯）；甲板栏杆、舷窗、救生艇架
##   · 主轴走廊贯穿船体（>60米），两侧成排对称客舱（现在是垃圾堆）
##   · 下甲板：无限延伸的派对房间与走廊，派对客总部
## =====================================================================================

static func _gen_cruise(lv) -> void:
	lv._init_grid_open()
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell

	# 标记船体网格范围（保证寻路/切出只在船体内部）
	# W=36, H=18, cell=4.0
	for i in range(lv.W):
		for j in range(lv.H):
			lv.grid[i][j] = (i >= 2 and i <= 33 and j >= 6 and j <= 11)

	# 材质定义
	var mat_hull = Geom.plain_material("cruise_hull", Color(0.18, 0.20, 0.22), 0.7, 0.4)
	var mat_deck = Geom.plain_material("cruise_deck", Color(0.48, 0.38, 0.26), 0.75, 0.05)
	var mat_cabin_floor = Geom.plain_material("cruise_cabin_floor", Color(0.40, 0.32, 0.26), 0.85, 0.0)
	var mat_party_floor = Geom.plain_material("cruise_party_floor", Color(0.56, 0.35, 0.42), 0.7, 0.0)
	var mat_cabin_wall = Geom.plain_material("cruise_cabin_wall", Color(0.78, 0.74, 0.62), 0.8, 0.0)
	var mat_party_wall = Geom.plain_material("cruise_party_wall", Color(0.82, 0.75, 0.45), 0.7, 0.0)
	var mat_super = Geom.plain_material("cruise_super", Color(0.84, 0.82, 0.80), 0.6, 0.1)
	var mat_rail = Geom.plain_material("cruise_rail", Color(0.92, 0.92, 0.94), 0.3, 0.5)
	var mat_davit = Geom.plain_material("cruise_davit", Color(0.25, 0.27, 0.30), 0.4, 0.7)
	var mat_blood = Geom.plain_material("cruise_blood", Color(0.35, 0.02, 0.03), 0.2, 0.0)
	var mat_brass = Geom.plain_material("cruise_brass", Color(0.72, 0.60, 0.28), 0.3, 0.8)

	var b_hull = Geom.Builder.new(); b_hull.mat = mat_hull
	var b_deck = Geom.Builder.new(); b_deck.mat = mat_deck
	var b_cfloor = Geom.Builder.new(); b_cfloor.mat = mat_cabin_floor
	var b_pfloor = Geom.Builder.new(); b_pfloor.mat = mat_party_floor
	var b_cwall = Geom.Builder.new(); b_cwall.mat = mat_cabin_wall
	var b_pwall = Geom.Builder.new(); b_pwall.mat = mat_party_wall
	var b_super = Geom.Builder.new(); b_super.mat = mat_super
	var b_rail = Geom.Builder.new(); b_rail.mat = mat_rail
	var b_davit = Geom.Builder.new(); b_davit.mat = mat_davit
	var b_blood = Geom.Builder.new(); b_blood.mat = mat_blood
	var b_metal = Geom.Builder.new(); b_metal.mat = mat_brass

	var cz = 36.0 # 船体中心线 Z
	var port_z = 25.0
	var star_z = 47.0

	# -------------------------------------------------------------
	# 1. 船体外壳 (Hull) & 船底
	# -------------------------------------------------------------
	# 主船体（X: 20 -> 134, Z: 25 -> 47, Y: -2.5 -> 3.6）
	b_hull.box(Vector3(20.0, -2.5, port_z), Vector3(134.0, 0.0, star_z)) # 船底主基座
	b_hull.box(Vector3(20.0, -2.5, port_z - 0.4), Vector3(134.0, 3.6, port_z)) # 左舷外壳
	b_hull.box(Vector3(20.0, -2.5, star_z), Vector3(134.0, 3.6, star_z + 0.4)) # 右舷外壳
	b_hull.box(Vector3(134.0, -2.5, port_z - 0.4), Vector3(134.4, 3.6, star_z + 0.4)) # 艉部外壁

	# 船艏尖楔形外壳 (X: 8 -> 20)
	var bow_segs = [
		{"x0": 8.0, "x1": 12.0, "z0": cz - 3.5, "z1": cz + 3.5},
		{"x0": 12.0, "x1": 16.0, "z0": cz - 6.5, "z1": cz + 6.5},
		{"x0": 16.0, "x1": 20.0, "z0": cz - 9.5, "z1": cz + 9.5},
	]
	for seg in bow_segs:
		b_hull.box(Vector3(seg["x0"], -2.5, seg["z0"]), Vector3(seg["x1"], 3.6, seg["z1"]))
		b_deck.box(Vector3(seg["x0"], 3.5, seg["z0"]), Vector3(seg["x1"], 3.6, seg["z1"]))

	# -------------------------------------------------------------
	# 2. 地板与天花板分层
	# -------------------------------------------------------------
	# 主甲板地板 (Y = 0.0): X 16 -> 96 为客舱区，X 96 -> 134 为派对区
	b_cfloor.box(Vector3(16.0, -0.3, port_z), Vector3(96.0, 0.0, star_z))
	b_pfloor.box(Vector3(96.0, -0.3, port_z), Vector3(134.0, 0.0, star_z))

	# 上甲板地板 / 主甲板吊顶 (Y = 3.6)
	b_deck.box(Vector3(20.0, 3.5, port_z), Vector3(27.0, 3.6, star_z))
	b_deck.box(Vector3(27.0, 3.5, port_z), Vector3(33.0, 3.6, 34.6))
	b_deck.box(Vector3(27.0, 3.5, 37.4), Vector3(33.0, 3.6, star_z))
	b_deck.box(Vector3(33.0, 3.5, port_z), Vector3(42.0, 3.6, star_z))
	# 泳池两侧与两头甲板
	b_deck.box(Vector3(42.0, 3.5, port_z), Vector3(54.0, 3.6, 32.5))
	b_deck.box(Vector3(42.0, 3.5, 39.5), Vector3(54.0, 3.6, star_z))
	b_deck.box(Vector3(54.0, 3.5, port_z), Vector3(64.0, 3.6, star_z))
	# 餐厅内部地板 (X: 64 -> 92)
	b_deck.box(Vector3(64.0, 3.5, port_z), Vector3(91.0, 3.6, star_z))
	b_deck.box(Vector3(91.0, 3.5, port_z), Vector3(97.0, 3.6, 34.6))
	b_deck.box(Vector3(91.0, 3.5, 37.4), Vector3(97.0, 3.6, star_z))
	b_deck.box(Vector3(97.0, 3.5, port_z), Vector3(134.0, 3.6, star_z))

	# -------------------------------------------------------------
	# 3. 主甲板主轴走廊（>60m）与成排客舱
	# -------------------------------------------------------------
	# 走廊净宽 2.8m (Z: 34.6 -> 37.4), 长度 X: 18 -> 94 (共 76 米，远超 60 米要求！)
	var x_cabins = [18.0, 28.0, 38.0, 48.0, 58.0, 68.0, 78.0, 88.0]
	for k in range(x_cabins.size() - 1):
		var x0: float = x_cabins[k]
		var x1: float = x_cabins[k + 1]
		var mid_x: float = (x0 + x1) * 0.5

		# 走廊左舷隔墙 (Z = 34.6)，留 1.2m 门洞
		b_cwall.box(Vector3(x0, 0.0, 34.4), Vector3(mid_x - 0.6, 3.6, 34.6))
		b_cwall.box(Vector3(mid_x + 0.6, 0.0, 34.4), Vector3(x1, 3.6, 34.6))
		b_cwall.box(Vector3(mid_x - 0.6, 2.4, 34.4), Vector3(mid_x + 0.6, 3.6, 34.6))

		# 走廊右舷隔墙 (Z = 37.4)，留 1.2m 门洞
		b_cwall.box(Vector3(x0, 0.0, 37.4), Vector3(mid_x - 0.6, 3.6, 37.6))
		b_cwall.box(Vector3(mid_x + 0.6, 0.0, 37.4), Vector3(x1, 3.6, 37.6))
		b_cwall.box(Vector3(mid_x - 0.6, 2.4, 37.4), Vector3(mid_x + 0.6, 3.6, 37.6))

		# 客舱间横向隔墙
		b_cwall.box(Vector3(x0, 0.0, port_z), Vector3(x0 + 0.2, 3.6, 34.6))
		b_cwall.box(Vector3(x0, 0.0, 37.4), Vector3(x0 + 0.2, 3.6, star_z))

		# 舷窗 (Portholes): 外墙上的黄铜圆环与暗色反光玻璃
		b_metal.box(Vector3(mid_x - 0.5, 1.4, port_z - 0.05), Vector3(mid_x + 0.5, 2.4, port_z + 0.05))
		b_metal.box(Vector3(mid_x - 0.5, 1.4, star_z - 0.05), Vector3(mid_x + 0.5, 2.4, star_z + 0.05))

		# 客舱内布置（曾经的客舱，现在被派对客糟蹋成垃圾堆）
		var c_port = Vector3(mid_x, 0.0, 29.5)
		if ModelsDB.has("prop_bed"):
			lv._spawn_model("prop_bed", c_port + Vector3(-1.2, 0, -2.5), true, 0.0)
		if ModelsDB.has("prop_suitcase") and k % 2 == 0:
			lv._spawn_model("prop_suitcase", c_port + Vector3(0.8, 0, 1.0), false, lv.rng.randf_range(0, TAU))
		if ModelsDB.has("prop_box_cardboard"):
			lv._spawn_model("prop_box_cardboard", c_port + Vector3(-0.5, 0, 1.5), true, lv.rng.randf_range(0, TAU))

		var c_star = Vector3(mid_x, 0.0, 42.5)
		if ModelsDB.has("prop_bed"):
			lv._spawn_model("prop_bed", c_star + Vector3(-1.2, 0, 2.5), true, PI)
		if ModelsDB.has("prop_nightstand"):
			lv._spawn_model("prop_nightstand", c_star + Vector3(1.0, 0, -1.0), true, lv.rng.randf_range(0, TAU))
		if ModelsDB.has("prop_trash_can_metal") and k % 3 == 0:
			lv._spawn_model("prop_trash_can_metal", c_star + Vector3(-1.0, 0, -2.0), false, 0.0)

		# 客舱内地面积血
		b_blood.box(Vector3(mid_x - 1.0, 0.01, 28.5), Vector3(mid_x + 0.8, 0.02, 31.0))
		b_blood.box(Vector3(mid_x - 0.6, 0.01, 41.0), Vector3(mid_x + 1.2, 0.02, 43.5))

		# 记录客舱与走廊漫步点
		lv.walk_pts.append(c_port)
		lv.walk_pts.append(c_star)
		lv.walk_pts.append(Vector3(mid_x, 0.2, cz))

	# 封死走廊前后端隔墙
	b_cwall.box(Vector3(17.8, 0.0, port_z), Vector3(18.0, 3.6, star_z))
	b_cwall.box(Vector3(88.0, 0.0, port_z), Vector3(88.2, 3.6, 34.6))
	b_cwall.box(Vector3(88.0, 0.0, 37.4), Vector3(88.2, 3.6, star_z))

	# 走廊吊灯
	for lx in range(20, 92, 8):
		var cl = lv._make_light(Vector3(float(lx), 3.2, cz), true)
		cl.light_color = Color(1.0, 0.88, 0.60)
		cl.light_energy = 2.2
		cl.omni_range = 8.0

	# -------------------------------------------------------------
	# 4. 双向连通楼梯（甲板层与下层连通）
	# -------------------------------------------------------------
	# 前部阶梯: X 27 -> 33, 从上甲板 Y=3.6 下到主甲板 Y=0.0
	var stair_steps = 16
	for s in range(stair_steps):
		var t0 = float(s) / float(stair_steps)
		var t1 = float(s + 1) / float(stair_steps)
		var sx0 = lerpf(27.0, 33.0, t0)
		var sx1 = lerpf(27.0, 33.0, t1)
		var sy0 = lerpf(3.6, 0.0, t0)
		b_deck.box(Vector3(sx0, 0.0, 34.6), Vector3(sx1, sy0, 37.4))
		lv.walk_pts.append(Vector3((sx0 + sx1) * 0.5, sy0 + 0.3, cz))

	# 后部阶梯: X 91 -> 97, 从上甲板餐厅 Y=3.6 下到下甲板派对区 Y=0.0
	for s in range(stair_steps):
		var t0 = float(s) / float(stair_steps)
		var t1 = float(s + 1) / float(stair_steps)
		var sx0 = lerpf(91.0, 97.0, t0)
		var sx1 = lerpf(91.0, 97.0, t1)
		var sy0 = lerpf(3.6, 0.0, t0)
		b_deck.box(Vector3(sx0, 0.0, 34.6), Vector3(sx1, sy0, 37.4))
		lv.walk_pts.append(Vector3((sx0 + sx1) * 0.5, sy0 + 0.3, cz))

	# -------------------------------------------------------------
	# 5. 上甲板露天平台（栏杆、救生艇架、涂鸦、血池与躺椅）
	# -------------------------------------------------------------
	# 船舷栏杆 (Railings): 三横两立柱制式
	for rx in range(12, 134, 3):
		var fx = float(rx)
		b_rail.box(Vector3(fx - 0.04, 3.6, port_z - 0.04), Vector3(fx + 0.04, 4.75, port_z + 0.04))
		b_rail.box(Vector3(fx - 0.04, 3.6, star_z - 0.04), Vector3(fx + 0.04, 4.75, star_z + 0.04))
	b_rail.box(Vector3(12.0, 4.70, port_z - 0.03), Vector3(134.0, 4.76, port_z + 0.03))
	b_rail.box(Vector3(12.0, 4.25, port_z - 0.02), Vector3(134.0, 4.29, port_z + 0.02))
	b_rail.box(Vector3(12.0, 3.85, port_z - 0.02), Vector3(134.0, 3.89, port_z + 0.02))
	b_rail.box(Vector3(12.0, 4.70, star_z - 0.03), Vector3(134.0, 4.76, star_z + 0.03))
	b_rail.box(Vector3(12.0, 4.25, star_z - 0.02), Vector3(134.0, 4.29, star_z + 0.02))
	b_rail.box(Vector3(12.0, 3.85, star_z - 0.02), Vector3(134.0, 3.89, star_z + 0.02))

	# 救生艇架 (Lifeboat Davits): 坚固的吊艇钢架
	var davit_pos = [22.0, 38.0, 56.0, 102.0, 118.0]
	for dx in davit_pos:
		# 左舷吊架
		b_davit.box(Vector3(dx - 0.15, 3.6, port_z - 0.15), Vector3(dx + 0.15, 6.2, port_z + 0.15))
		b_davit.box(Vector3(dx - 0.12, 6.0, port_z - 1.5), Vector3(dx + 0.12, 6.2, port_z + 0.15))
		b_davit.box(Vector3(dx - 0.02, 4.2, port_z - 1.4), Vector3(dx + 0.02, 6.0, port_z - 1.36))
		# 右舷吊架
		b_davit.box(Vector3(dx - 0.15, 3.6, star_z - 0.15), Vector3(dx + 0.15, 6.2, star_z + 0.15))
		b_davit.box(Vector3(dx - 0.12, 6.0, star_z - 0.15), Vector3(dx + 0.12, 6.2, star_z + 1.5))
		b_davit.box(Vector3(dx - 0.02, 4.2, star_z + 1.36), Vector3(dx + 0.02, 6.0, star_z + 1.4))

	# 船艏立面 (X = 26.0) 与涂改船名涂鸦
	b_super.box(Vector3(25.8, 3.6, port_z), Vector3(26.0, 6.8, star_z))
	var graffiti = Label3D.new()
	graffiti.text = "~~Adventure~~\nSS Fun =)"
	graffiti.font_size = 56
	graffiti.modulate = Color(0.85, 0.12, 0.15)
	graffiti.pixel_size = 0.008
	graffiti.position = Vector3(25.7, 5.2, cz)
	graffiti.rotation.y = -PI * 0.5
	lv.add_child(graffiti)

	# 艏部露天甲板垃圾堆
	if ModelsDB.has("prop_box_cardboard"):
		lv._spawn_model("prop_box_cardboard", Vector3(18.0, 3.6, cz + 2.0), true, 0.4)
		lv._spawn_model("prop_box_cardboard", Vector3(17.5, 3.6, cz - 1.8), true, -0.6)
	if ModelsDB.has("prop_barrel"):
		lv._spawn_model("prop_barrel", Vector3(21.0, 3.6, cz + 3.2), true, 0.0)

	# -------------------------------------------------------------
	# 6. 上甲板血色泳池 (The Crimson Pool) & 池边躺椅
	# -------------------------------------------------------------
	# 泳池池底与侧壁
	b_hull.box(Vector3(42.0, 2.2, 32.5), Vector3(54.0, 2.3, 39.5))
	b_hull.box(Vector3(41.8, 2.2, 32.3), Vector3(42.0, 3.6, 39.7))
	b_hull.box(Vector3(54.0, 2.2, 32.3), Vector3(54.2, 3.6, 39.7))
	b_hull.box(Vector3(41.8, 2.2, 32.3), Vector3(54.2, 3.6, 32.5))
	b_hull.box(Vector3(41.8, 2.2, 39.5), Vector3(54.2, 3.6, 39.7))
	# 泳池外凸起边框 (Pool Rim)
	b_super.box(Vector3(41.6, 3.6, 32.1), Vector3(54.4, 3.95, 32.6))
	b_super.box(Vector3(41.6, 3.6, 39.4), Vector3(54.4, 3.95, 39.9))
	b_super.box(Vector3(41.6, 3.6, 32.1), Vector3(42.1, 3.95, 39.9))
	b_super.box(Vector3(53.9, 3.6, 32.1), Vector3(54.4, 3.95, 39.9))

	# 血红色半透明水体 (Crimson Pool Water)
	var pool_water = MeshInstance3D.new()
	var qm = QuadMesh.new()
	qm.size = Vector2(12.0, 7.0)
	pool_water.mesh = qm
	pool_water.rotation.x = -PI * 0.5
	pool_water.position = Vector3(48.0, 3.5, cz)
	var water_mat = StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.68, 0.05, 0.05, 0.82)
	water_mat.roughness = 0.05
	water_mat.metallic = 0.1
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.emission_enabled = true
	water_mat.emission = Color(0.35, 0.02, 0.02)
	water_mat.emission_energy_multiplier = 0.8
	pool_water.material_override = water_mat
	lv.add_child(pool_water)

	# 泳池内漂浮遇害者残骸 / 遗物
	if ModelsDB.has("prop_suitcase"):
		lv._spawn_model("prop_suitcase", Vector3(45.0, 3.48, cz - 1.2), false, 0.8)
		lv._spawn_model("prop_suitcase", Vector3(50.0, 3.48, cz + 1.5), false, -1.2)
	if ModelsDB.has("blend_boots"):
		lv._spawn_model("blend_boots", Vector3(47.5, 3.48, cz - 0.5), false, 2.1)
	elif ModelsDB.has("prop_box_cardboard"):
		lv._spawn_model("prop_box_cardboard", Vector3(47.5, 3.48, cz - 0.5), false, 2.1)

	# 池边躺椅 (Sun Loungers): 泳池两侧成排布置
	for px in range(43, 54, 3):
		var flx = float(px)
		var chair_l = Props.box_mesh(Vector3(1.8, 0.35, 0.75), Geom.plain_material("deck_lounger", Color(0.72, 0.70, 0.65), 0.6), Vector3(0, 0.175, 0))
		chair_l.position = Vector3(flx, 3.6, 30.2)
		chair_l.rotation.y = PI * 0.5
		lv.add_child(chair_l)
		var chair_r = Props.box_mesh(Vector3(1.8, 0.35, 0.75), Geom.plain_material("deck_lounger", Color(0.72, 0.70, 0.65), 0.6), Vector3(0, 0.175, 0))
		chair_r.position = Vector3(flx, 3.6, 41.8)
		chair_r.rotation.y = -PI * 0.5
		lv.add_child(chair_r)

	# 泳池周边大片血渍贴花与垃圾
	b_blood.box(Vector3(39.0, 3.61, 29.0), Vector3(43.0, 3.62, 33.0))
	b_blood.box(Vector3(53.0, 3.61, 38.0), Vector3(57.0, 3.62, 43.0))
	b_blood.box(Vector3(45.0, 3.61, 28.0), Vector3(51.0, 3.62, 31.5))
	for wx in range(36, 62, 4):
		lv.walk_pts.append(Vector3(float(wx), 3.8, 28.5))
		lv.walk_pts.append(Vector3(float(wx), 3.8, 43.5))

	# -------------------------------------------------------------
	# 7. 餐厅与酒吧区域残骸 (Restaurant / Bar / Lounge)
	# -------------------------------------------------------------
	# 上层建筑外立面 (X: 64 -> 92, Z: 25 -> 47, Y: 3.6 -> 6.8)
	b_super.box(Vector3(64.0, 3.6, port_z), Vector3(64.2, 6.8, star_z))
	b_super.box(Vector3(92.0, 3.6, port_z), Vector3(92.2, 6.8, star_z))
	b_super.box(Vector3(64.0, 3.6, port_z), Vector3(92.0, 6.8, port_z + 0.3))
	b_super.box(Vector3(64.0, 3.6, star_z - 0.3), Vector3(92.0, 6.8, star_z))
	b_super.box(Vector3(64.0, 6.8, port_z), Vector3(92.0, 7.0, star_z))

	# 吧台 (Bar Counter: L形木质长台)
	b_cwall.box(Vector3(68.0, 3.6, 28.0), Vector3(78.0, 4.65, 29.0))
	b_cwall.box(Vector3(77.0, 3.6, 29.0), Vector3(78.0, 4.65, 33.0))
	# 吧台后酒架
	b_cwall.box(Vector3(68.0, 4.2, port_z + 0.35), Vector3(78.0, 6.2, port_z + 0.75))

	# 餐厅内翻倒的桌椅
	var dining_spots = [
		Vector3(70.0, 3.6, 38.0), Vector3(75.0, 3.6, 42.0),
		Vector3(82.0, 3.6, 32.0), Vector3(84.0, 3.6, 40.0),
		Vector3(88.0, 3.6, 36.0),
	]
	for idx in range(dining_spots.size()):
		var pt: Vector3 = dining_spots[idx]
		if ModelsDB.has("prop_table_wood"):
			var t = lv._spawn_model("prop_table_wood", pt, true, lv.rng.randf_range(0, TAU))
			if t != null and idx % 2 == 1:
				t.rotation.z = 1.4
		if ModelsDB.has("prop_chair_school"):
			var c1 = lv._spawn_model("prop_chair_school", pt + Vector3(0.9, 0, 0.4), false, lv.rng.randf_range(0, TAU))
			if c1 != null and idx % 3 == 0:
				c1.rotation.x = 1.3

	# 破碎的吊灯 (Broken Hanging Chandelier)
	var chandelier = Node3D.new()
	var ch_mesh = Props.box_mesh(Vector3(1.2, 0.25, 1.2), mat_brass, Vector3(0, 0, 0))
	chandelier.add_child(ch_mesh)
	chandelier.position = Vector3(77.0, 5.4, cz)
	chandelier.rotation.z = 0.35
	chandelier.rotation.x = -0.2
	var ch_light = OmniLight3D.new()
	ch_light.light_color = Color(1.0, 0.82, 0.45)
	ch_light.light_energy = 3.5
	ch_light.omni_range = 10.0
	chandelier.add_child(ch_light)
	lv.add_child(chandelier)

	# 餐厅内部血迹与漫步点
	b_blood.box(Vector3(74.0, 3.61, 35.0), Vector3(79.0, 3.62, 40.0))
	for rx in range(68, 90, 4):
		lv.walk_pts.append(Vector3(float(rx), 3.8, cz))
		lv.walk_pts.append(Vector3(float(rx), 3.8, 38.0))

	# -------------------------------------------------------------
	# 8. 下甲板派对总部 (Lower Deck Party Headquarters, X: 96 -> 134)
	# -------------------------------------------------------------
	b_pwall.box(Vector3(108.0, 0.0, port_z), Vector3(108.2, 3.6, 32.0))
	b_pwall.box(Vector3(108.0, 0.0, 38.0), Vector3(108.2, 3.6, star_z))
	b_pwall.box(Vector3(120.0, 0.0, port_z), Vector3(120.2, 3.6, cz - 1.5))
	b_pwall.box(Vector3(120.0, 0.0, cz + 1.5), Vector3(120.2, 3.6, star_z))
	b_pwall.box(Vector3(96.0, 0.0, cz - 0.1), Vector3(120.0, 3.6, cz + 0.1))

	for px in range(100, 132, 6):
		lv.walk_pts.append(Vector3(float(px), 0.2, 30.0))
		lv.walk_pts.append(Vector3(float(px), 0.2, 42.0))

	# 派对气球
	var party_cols = [Color(0.72, 0.22, 0.24), Color(0.24, 0.38, 0.65), Color(0.75, 0.62, 0.25), Color(0.28, 0.58, 0.35), Color(0.68, 0.32, 0.58)]
	for nb in range(45):
		var b_pos = Vector3(lv.rng.randf_range(98.0, 132.0), 2.2 + lv.rng.randf() * 0.9, lv.rng.randf_range(port_z + 1.5, star_z - 1.5))
		var bal = MeshInstance3D.new()
		var sph = SphereMesh.new()
		sph.radius = 0.18
		bal.mesh = sph
		bal.material_override = Geom.plain_material("partybal" + str(nb), party_cols[lv.rng.randi() % party_cols.size()], 0.85)
		bal.position = b_pos
		lv.add_child(bal)

	# 派对长桌与蛋糕（千万别吃）
	var cake_spots = [
		Vector3(104.0, 0.0, 30.0), Vector3(114.0, 0.0, 42.0),
		Vector3(126.0, 0.0, 32.0), Vector3(128.0, 0.0, 41.0),
	]
	for cs in cake_spots:
		var tab = Props.box_mesh(Vector3(1.8, 0.75, 1.0), Geom.plain_material("partytab", Color(0.55, 0.50, 0.44), 0.9), Vector3(0, 0.375, 0))
		tab.position = cs
		lv.add_child(tab)
		var body = Geom.box_body(Vector3(1.8, 0.8, 1.0))
		# 同上：挂到层级下，别再叠加桌面板那 0.375 的抬升
		body.position = cs + Vector3(0, 0.4, 0)
		lv.add_child(body)
		var cake = Props.box_mesh(Vector3(0.45, 0.28, 0.45), Geom.plain_material("cake", Color(0.85, 0.78, 0.68), 0.9), Vector3(0, 0.9, 0))
		tab.add_child(cake)

	# 墙壁笑脸 =) 涂鸦
	var smiley_spots = [
		{"pos": Vector3(107.9, 2.0, 30.0), "rot": PI * 0.5},
		{"pos": Vector3(120.3, 2.0, 42.0), "rot": -PI * 0.5},
		{"pos": Vector3(133.8, 2.0, cz), "rot": PI},
	]
	for sp in smiley_spots:
		var sl = Label3D.new()
		sl.text = "=)"
		sl.font_size = 64
		sl.modulate = Color(0.92, 0.15, 0.15)
		sl.pixel_size = 0.009
		sl.position = sp["pos"]
		sl.rotation.y = sp["rot"]
		lv.add_child(sl)

	# 派对房间温暖明亮灯光
	for lx in [104, 114, 126]:
		var pl1 = lv._make_light(Vector3(float(lx), 3.1, 30.0), true)
		pl1.light_color = Color(1.0, 0.88, 0.52)
		pl1.light_energy = 2.6
		var pl2 = lv._make_light(Vector3(float(lx), 3.1, 42.0), true)
		pl2.light_color = Color(1.0, 0.88, 0.52)
		pl2.light_energy = 2.6

	# -------------------------------------------------------------
	# 9. 绿色浓雾区域 (Green Fog Volumes)
	# -------------------------------------------------------------
	var fog_boxes = [
		{"pos": Vector3(tw * 0.5, 2.0, port_z - 6.0), "size": Vector3(tw, 10.0, 14.0)},
		{"pos": Vector3(tw * 0.5, 2.0, star_z + 6.0), "size": Vector3(tw, 10.0, 14.0)},
		{"pos": Vector3(8.0, 2.0, cz), "size": Vector3(18.0, 10.0, 30.0)},
		{"pos": Vector3(136.0, 2.0, cz), "size": Vector3(18.0, 10.0, 30.0)},
	]
	for fb in fog_boxes:
		var fv = FogVolume.new()
		var fm = FogMaterial.new()
		fm.density = 0.85
		fm.albedo = Color(0.12, 0.46, 0.18)
		fm.emission = Color(0.04, 0.18, 0.06)
		fv.material = fm
		fv.size = fb["size"]
		fv.position = fb["pos"]
		lv.add_child(fv)

	# -------------------------------------------------------------
	# 10. 几何体合并提交 (Commit)
	# -------------------------------------------------------------
	lv._commit_boxes(b_hull)
	lv._commit_boxes(b_deck)
	lv._commit_boxes(b_cfloor)
	lv._commit_boxes(b_pfloor)
	lv._commit_boxes(b_cwall)
	lv._commit_boxes(b_pwall)
	lv._commit_boxes(b_super)
	lv._commit_boxes(b_rail)
	lv._commit_boxes(b_davit)
	lv._commit_boxes(b_metal)

	# 血迹贴花几何（不参与物理碰撞）
	if not b_blood.is_empty():
		var blood_mi = b_blood.build(b_blood.mat)
		lv.add_child(blood_mi)

	# 出生点设置在艏甲板
	lv.spawn_cell = Vector3(18.0, 3.6, cz)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

# ------------------------------------------------------------------ 城市类

static func _gen_corridor(lv) -> void:
	# 走廊生成器：支持段数、宽度、转向策略、侧房与大厅段配置
	var segs = int(lv.def.get("corr_segs", 8))
	var corr_width_factor = float(lv.def.get("corr_width", 2.0))
	var base_width = lv.cell * corr_width_factor
	var turn_mode = str(lv.def.get("corr_turn", "alt"))
	var corr_rooms = int(lv.def.get("corr_rooms", 0))
	var corr_hall = int(lv.def.get("corr_hall", 0))
	var seg_len = lv.cell * (float(lv.W) / float(segs))

	var b = lv._b("wall")
	var fb = lv._b("floor")
	var cb = lv._b("ceil")
	var pos = Vector3(lv.cell * 2, 0, lv.cell * 2)
	var dir = Vector3.RIGHT

	if str(lv.def.get("id", "")) == "L52":
		var p_remains = pos + dir * 3.0 + Vector3(0.6, 0.0, 0.6)
		var pb_l52 = PropBatch.new()
		if ModelsDB.has("prop_suitcase"):
			pb_l52.add("prop_suitcase", p_remains, lv.rng.randf_range(0, TAU), true)
		if ModelsDB.has("blend_notebook"):
			lv._spawn_model("blend_notebook", p_remains + Vector3(0.3, 0.05, 0.2), false, lv.rng.randf_range(0, TAU))
		if ModelsDB.has("blend_stationery"):
			lv._spawn_model("blend_stationery", p_remains + Vector3(-0.3, 0.05, 0.1), false, lv.rng.randf_range(0, TAU))
		pb_l52.flush(lv)

	# 规划大厅段位置（避开首段，均匀分布）
	var hall_segs = {}
	if corr_hall > 0 and segs > 1:
		for h in range(corr_hall):
			var idx = int(roundf(float(h + 1) * float(segs) / float(corr_hall + 1)))
			idx = clampi(idx, 1, segs - 1)
			hall_segs[idx] = true

	# 规划侧房位置（避开首段与大厅段）
	var room_segs = {}
	if corr_rooms > 0 and segs > 1:
		for r in range(corr_rooms):
			var idx = int(roundf(float(r + 1) * float(segs) / float(corr_rooms + 1)))
			idx = clampi(idx, 1, segs - 1)
			if hall_segs.has(idx):
				if idx + 1 < segs and not hall_segs.has(idx + 1):
					idx += 1
				elif idx - 1 > 0 and not hall_segs.has(idx - 1):
					idx -= 1
			room_segs[idx] = true

	var rand_last_turn = 0
	var rand_consec_turn = 0

	for s in range(segs):
		var is_hall = hall_segs.has(s)
		var width = base_width * (2.5 if is_hall else 1.0)
		var len = seg_len
		if turn_mode == "spiral":
			len = seg_len + floori(s / 2.0) * (base_width * 2.5)

		var right = dir.rotated(Vector3.UP, -PI / 2)
		var p0 = pos
		var p1 = pos + dir * len

		# 走廊地面与天花板
		fb.box(Vector3(minf(p0.x, p1.x) - width, -0.6, minf(p0.z, p1.z) - width),
			Vector3(maxf(p0.x, p1.x) + width, 0, maxf(p0.z, p1.z) + width), 4 | 8)
		cb.box(Vector3(minf(p0.x, p1.x) - width, lv.wall_h, minf(p0.z, p1.z) - width),
			Vector3(maxf(p0.x, p1.x) + width, lv.wall_h + 0.6, maxf(p0.z, p1.z) + width), 8 | 4)

		# 大厅段：中间两根柱子
		if is_hall:
			var col1 = p0 + dir * (len * 0.33)
			var col2 = p0 + dir * (len * 0.67)
			b.box(col1 + Vector3(-0.4, 0, -0.4), col1 + Vector3(0.4, lv.wall_h, 0.4), 63)
			b.box(col2 + Vector3(-0.4, 0, -0.4), col2 + Vector3(0.4, lv.wall_h, 0.4), 63)

		var steps = int(len / lv.cell)
		var k_mid = int(steps / 2)
		var has_room = room_segs.has(s)
		var room_side = 1.0 if s % 2 == 0 else -1.0
		var side_v = right * room_side

		# 侧房生成（3x3 格小房间，带门洞、一盏灯）
		if has_room:
			var room_door_center = p0 + dir * lv.cell * k_mid
			var room_w = lv.cell * 3.0
			var room_d = lv.cell * 3.0
			var room_center = room_door_center + side_v * (width + room_d * 0.5)

			var c_a = room_door_center - dir * (room_w * 0.5) + side_v * width
			var c_b = room_door_center + dir * (room_w * 0.5) + side_v * (width + room_d)
			var r_min_x = minf(c_a.x, c_b.x)
			var r_max_x = maxf(c_a.x, c_b.x)
			var r_min_z = minf(c_a.z, c_b.z)
			var r_max_z = maxf(c_a.z, c_b.z)

			# 侧房地面与天花板
			fb.box(Vector3(r_min_x, -0.6, r_min_z), Vector3(r_max_x, 0, r_max_z), 4 | 8)
			cb.box(Vector3(r_min_x, lv.wall_h, r_min_z), Vector3(r_max_x, lv.wall_h + 0.6, r_max_z), 8 | 4)

			# 侧房后墙（远离走廊侧）
			var far_c = room_center + side_v * (room_d * 0.5)
			var f_p1 = far_c - dir * (room_w * 0.5)
			var f_p2 = far_c + dir * (room_w * 0.5)
			b.box(Vector3(minf(f_p1.x, f_p2.x) - 0.3, 0, minf(f_p1.z, f_p2.z) - 0.3),
				Vector3(maxf(f_p1.x, f_p2.x) + 0.3, lv.wall_h, maxf(f_p1.z, f_p2.z) + 0.3), 63)

			# 侧房左侧墙
			var s1_a = room_door_center - dir * (room_w * 0.5) + side_v * width
			var s1_b = s1_a + side_v * room_d
			b.box(Vector3(minf(s1_a.x, s1_b.x) - 0.3, 0, minf(s1_a.z, s1_b.z) - 0.3),
				Vector3(maxf(s1_a.x, s1_b.x) + 0.3, lv.wall_h, maxf(s1_a.z, s1_b.z) + 0.3), 63)

			# 侧房右侧墙
			var s2_a = room_door_center + dir * (room_w * 0.5) + side_v * width
			var s2_b = s2_a + side_v * room_d
			b.box(Vector3(minf(s2_a.x, s2_b.x) - 0.3, 0, minf(s2_a.z, s2_b.z) - 0.3),
				Vector3(maxf(s2_a.x, s2_b.x) + 0.3, lv.wall_h, maxf(s2_a.z, s2_b.z) + 0.3), 63)

			# 侧房前墙（门洞两侧的墙面）
			var fw1_a = room_door_center - dir * (room_w * 0.5) + side_v * width
			var fw1_b = room_door_center - dir * (lv.cell * 0.6) + side_v * width
			b.box(Vector3(minf(fw1_a.x, fw1_b.x) - 0.3, 0, minf(fw1_a.z, fw1_b.z) - 0.3),
				Vector3(maxf(fw1_a.x, fw1_b.x) + 0.3, lv.wall_h, maxf(fw1_a.z, fw1_b.z) + 0.3), 63)
			var fw2_a = room_door_center + dir * (lv.cell * 0.6) + side_v * width
			var fw2_b = room_door_center + dir * (room_w * 0.5) + side_v * width
			b.box(Vector3(minf(fw2_a.x, fw2_b.x) - 0.3, 0, minf(fw2_a.z, fw2_b.z) - 0.3),
				Vector3(maxf(fw2_a.x, fw2_b.x) + 0.3, lv.wall_h, maxf(fw2_a.z, fw2_b.z) + 0.3), 63)

			# 侧房可走点
			for ix in [-1, 0, 1]:
				for iz in [-1, 0, 1]:
					var rpt = room_center + dir * (float(ix) * lv.cell * 0.7) + side_v * (float(iz) * lv.cell * 0.7)
					lv.walk_pts.append(Vector3(rpt.x, 1, rpt.z))

			# 侧房灯光
			lv._make_light(room_center + Vector3(0, lv.wall_h - 0.3, 0), false)

		# 侧墙段与可走点
		for k in range(steps + 1):
			var cp = p0 + dir * lv.cell * k
			var w1 = cp + right * width
			var w2 = cp - right * width
			# 若本处是侧房门洞，跳过对应侧的墙柱
			var skip_w1 = has_room and room_side > 0 and absi(k - k_mid) <= 0
			var skip_w2 = has_room and room_side < 0 and absi(k - k_mid) <= 0
			if not skip_w1:
				b.box(w1 + Vector3(-0.3, 0, -0.3), w1 + Vector3(0.3, lv.wall_h, 0.3), 63)
			if not skip_w2:
				b.box(w2 + Vector3(-0.3, 0, -0.3), w2 + Vector3(0.3, lv.wall_h, 0.3), 63)
			lv.walk_pts.append(Vector3(cp.x, 1, cp.z))
			if is_hall:
				lv.walk_pts.append(Vector3(cp.x, 1, cp.z) + right * (width * 0.45))
				lv.walk_pts.append(Vector3(cp.x, 1, cp.z) - right * (width * 0.45))
			if k % 3 == 0:
				lv._make_light(Vector3(cp.x, lv.wall_h - 0.3, cp.z), false)

		# 安全灯：走廊中段的一盏强白灯，灯下是安全区
		if s % 2 == 1:
			var sp = p0 + dir * len * 0.5
			lv.safe_pts.append(sp)
			lv._make_light(Vector3(sp.x, lv.wall_h - 0.4, sp.z), true)

		pos = p1

		# 转向策略
		if turn_mode == "rand":
			var options: Array[int] = [-1, 0, 1]
			if rand_consec_turn >= 2:
				if rand_last_turn == 1:
					options.erase(1)
				elif rand_last_turn == -1:
					options.erase(-1)
			var turn_choice: int = options[lv.rng.randi() % options.size()]
			if turn_choice == rand_last_turn and turn_choice != 0:
				rand_consec_turn += 1
			else:
				rand_last_turn = turn_choice
				rand_consec_turn = 1 if turn_choice != 0 else 0
			dir = dir.rotated(Vector3.UP, PI / 2.0 * float(turn_choice))
		elif turn_mode == "spiral":
			dir = dir.rotated(Vector3.UP, PI / 2.0)
		else:  # "alt"（默认，保持原有交替转向）
			dir = dir.rotated(Vector3.UP, PI / 2.0 * (1.0 if s % 2 == 0 else -1.0))

	lv._commit(b, fb, cb)
	lv.spawn_cell = Vector3(lv.cell * 2, 0, lv.cell * 2)
	lv.main_axis = Vector3.RIGHT
	# 红色警报灯
	for i in range(0, lv.walk_pts.size(), 24):
		var l = OmniLight3D.new()
		l.light_color = Color(1, 0.15, 0.1)
		l.light_energy = 1.4
		l.omni_range = 8.0
		l.position = lv.walk_pts[i] + Vector3(0, lv.wall_h - 0.5, 0)
		lv.add_child(l)
		lv.flickers.append({"l": l, "base": 1.4, "seed": lv.rng.randf() * 50, "f": 0.0})

static func _gen_hub(lv) -> void:
	# 一条长隧道，两侧是门
	var len = lv.W * lv.cell
	var wd = lv.H * lv.cell
	var fb = lv._b("floor")
	var cb = lv._b("ceil")
	var wb = lv._b("wall")
	fb.box(Vector3(-4, -0.6, -2), Vector3(len + 4, 0, wd + 2), 4 | 8)
	cb.box(Vector3(-4, lv.wall_h, -2), Vector3(len + 4, lv.wall_h + 0.6, wd + 2), 8 | 4)
	wb.box(Vector3(-4, 0, -2.3), Vector3(len + 4, lv.wall_h, -0.5), 63)
	wb.box(Vector3(-4, 0, wd + 0.5), Vector3(len + 4, lv.wall_h, wd + 2.3), 63)
	lv._commit(wb, fb, cb)
	for x in range(4, int(len / lv.cell)):
		var c = Vector3(x * lv.cell + lv.cell/2, 0, wd / 2)
		lv.walk_pts.append(c + Vector3(0, 1, 0))
		if x % 2 == 0:
			var l1 = lv._make_light(Vector3(c.x, lv.wall_h - 0.4, wd * 0.25), false)
			l1.omni_range = lv.cell * 3.2
			l1.light_energy = float(lv.def.get("light_e", 3.4))
			var l2 = lv._make_light(Vector3(c.x, lv.wall_h - 0.4, wd * 0.75), false)
			l2.omni_range = lv.cell * 3.2
			l2.light_energy = float(lv.def.get("light_e", 3.4))
	lv.spawn_cell = Vector3(6 * lv.cell, 0, wd / 2)
	# 两侧门：按层排列，多数锁住
	var levels_pool = ["L0", "L1", "L2", "L3", "L4", "L5", "L6", "L7", "L8", "L9", "L10", "L11", "L37", "L26", "LEX", "L94"]
	var side = 0
	for x in range(3, int(len / lv.cell) - 3):
		if x % 2 == 0:
			continue
		var lvl: String = levels_pool[(side / 2) % levels_pool.size()]
		var d = Props.exit_door("glyph", lvl, lv.rng, lvl)
		if side % 2 == 0:
			d.position = Vector3(x * lv.cell, 0, -0.4)
			d.rotation.y = PI
		else:
			d.position = Vector3(x * lv.cell, 0, wd + 0.4)
			d.rotation.y = 0
		lv.add_child(d)
		side += 1
	# 每局随机一扇门没锁
	var kids = []
	for c2 in lv.get_children():
		if c2 is Area3D and c2.get("locked_key") != null and str(c2.get("locked_key")) != "":
			kids.append(c2)
	if not kids.is_empty():
		var lucky = kids[lv.rng.randi() % kids.size()]
		lucky.locked_key = ""

## 干净的纯色漆面：粉房子的墙不能套后室那批脏贴图，否则粉色会被压成土褐色。
static func _house_flat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func _gen_house(lv) -> void:
	lv._init_grid_open()
	# 约 970 平方英尺的粉色住宅：12.8 x 11.2 米，3.4 米层高，给 Kitty 留出空间。
	var wh := 3.4
	var x0 := 1.6
	var z0 := 1.6
	var x1 := 14.4
	var z1 := 12.8
	var mid_x := 8.0
	# 材质：Wiki 里这是一间"全粉"的住宅，墙面是刷干净的粉漆，不是后室那种脏贴图。
	# 所以墙面/天花走纯色 StandardMaterial3D，只有地毯用带织纹的贴图。
	var mat_wall: Material = _house_flat(Color(0.10, 0.80, 0.20), 0.92)
	var mat_ceil: Material = _house_flat(Color(0.90, 0.10, 0.90), 1.0)
	var mat_floor: Material = lv._pbr("carpet_office", 1.4, Color(0.92, 0.72, 0.78))
	var mat_trim := _house_flat(Color(1.0, 0.99, 0.99), 0.45)
	var mat_pink := _house_flat(Color(0.90, 0.62, 0.68), 0.55)
	var fb := Geom.Builder.new(); fb.mat = mat_floor
	var cb := Geom.Builder.new(); cb.mat = mat_ceil
	var wb := Geom.Builder.new(); wb.mat = mat_wall
	var trim := Geom.Builder.new(); trim.mat = mat_trim

	# 地板与天花
	fb.box(Vector3(x0 - 0.5, -0.5, z0 - 0.5), Vector3(x1 + 0.5, 0, z1 + 0.5))
	cb.box(Vector3(x0 - 0.5, wh, z0 - 0.5), Vector3(x1 + 0.5, wh + 0.3, z1 + 0.5))

	# 外墙：完全封闭，没有通向外面的实体门
	wb.box(Vector3(x0 - 0.25, 0, z0 - 0.25), Vector3(x1 + 0.25, wh, z0))
	wb.box(Vector3(x0 - 0.25, 0, z1), Vector3(x1 + 0.25, wh, z1 + 0.25))
	wb.box(Vector3(x0 - 0.25, 0, z0), Vector3(x0, wh, z1))
	wb.box(Vector3(x1, 0, z0), Vector3(x1 + 0.25, wh, z1))

	# 纵向主隔墙：客厅 | 右侧房间。两处门洞 4.2–5.6、9.4–10.8。
	wb.box(Vector3(mid_x - 0.1, 0, z0), Vector3(mid_x + 0.1, wh, 4.2))
	wb.box(Vector3(mid_x - 0.1, 0, 5.6), Vector3(mid_x + 0.1, wh, 9.4))
	wb.box(Vector3(mid_x - 0.1, 0, 10.8), Vector3(mid_x + 0.1, wh, z1))
	wb.box(Vector3(mid_x - 0.1, 2.15, 4.2), Vector3(mid_x + 0.1, wh, 5.6))
	wb.box(Vector3(mid_x - 0.1, 2.15, 9.4), Vector3(mid_x + 0.1, wh, 10.8))

	# 右侧横隔墙：主卧（空） | 卧室 | 厨房+卫生间。门洞 9.2–10.6 与 10.0–11.4。
	wb.box(Vector3(mid_x, 0, 4.9), Vector3(9.2, wh, 5.1))
	wb.box(Vector3(10.6, 0, 4.9), Vector3(x1, wh, 5.1))
	wb.box(Vector3(9.2, 2.15, 4.9), Vector3(10.6, wh, 5.1))
	wb.box(Vector3(mid_x, 0, 8.7), Vector3(10.0, wh, 8.9))
	wb.box(Vector3(11.4, 0, 8.7), Vector3(x1, wh, 8.9))
	wb.box(Vector3(10.0, 2.15, 8.7), Vector3(11.4, wh, 8.9))

	# 卫生间：厨房右侧，门洞 10.0–11.4 在横墙上
	wb.box(Vector3(11.6, 0, 8.9), Vector3(11.8, wh, z1))

	# 踢脚线与顶角线
	for seg in [
		[Vector3(x0, 0, z0), Vector3(x1, 0.13, z0 + 0.06)],
		[Vector3(x0, 0, z1 - 0.06), Vector3(x1, 0.13, z1)],
		[Vector3(x0, 0, z0), Vector3(x0 + 0.06, 0.13, z1)],
		[Vector3(x1 - 0.06, 0, z0), Vector3(x1, 0.13, z1)],
	]:
		trim.box(seg[0], seg[1])
	var crown := Geom.Builder.new(); crown.mat = mat_trim
	if not "--nocrown" in OS.get_cmdline_user_args():
		for seg in [
			[Vector3(x0, wh - 0.12, z0), Vector3(x1, wh, z0 + 0.06)],
			[Vector3(x0, wh - 0.12, z1 - 0.06), Vector3(x1, wh, z1)],
			[Vector3(x0, wh - 0.12, z0), Vector3(x0 + 0.06, wh, z1)],
			[Vector3(x1 - 0.06, wh - 0.12, z0), Vector3(x1, wh, z1)],
		]:
			crown.box(seg[0], seg[1])
		lv._commit_boxes(crown)

	if not "--noshell" in OS.get_cmdline_user_args():
		lv._commit(wb, fb, cb)
	if not "--nodeco" in OS.get_cmdline_user_args():
		lv._commit_boxes(trim)

	# 假窗：Wiki 原文说窗里是"画出来的户外"，所以这里做成一幅画：
	# 白窗框 + 渐变画布（上蓝天下草地）+ 两侧垂到地面的窗帘。
	var win_specs := [
		{"p": Vector3(3.6, 1.55, z0 + 0.03), "rot": 0.0, "n": Vector3(0, 0, 1)},
		{"p": Vector3(6.6, 1.55, z0 + 0.03), "rot": 0.0, "n": Vector3(0, 0, 1)},
		{"p": Vector3(x0 + 0.03, 1.55, 4.2), "rot": PI * 0.5, "n": Vector3(1, 0, 0)},
		{"p": Vector3(x1 - 0.03, 1.55, 3.2), "rot": -PI * 0.5, "n": Vector3(-1, 0, 0)},
		{"p": Vector3(x1 - 0.03, 1.55, 7.0), "rot": -PI * 0.5, "n": Vector3(-1, 0, 0)},
	]
	# 画布：一张线性渐变贴图，下端草地、上端天空。
	var grad := Gradient.new()
	grad.set_color(0, Color(0.72, 0.85, 0.96))
	grad.set_color(1, Color(0.55, 0.72, 0.46))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_LINEAR
	gt.fill_from = Vector2(0.0, 0.0)
	gt.fill_to = Vector2(0.0, 1.0)
	gt.width = 96
	gt.height = 96
	var c_mat := StandardMaterial3D.new()
	c_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	c_mat.albedo_texture = gt
	c_mat.emission_enabled = true
	c_mat.emission_texture = gt
	c_mat.emission_energy_multiplier = 0.35
	var frame := Geom.Builder.new(); frame.mat = mat_trim
	var curtain := Geom.Builder.new()
	curtain.mat = _house_flat(Color(1.0, 0.93, 0.95), 0.95)
	for ws in win_specs:
		var wp: Vector3 = ws["p"]
		var nn: Vector3 = ws["n"]
		var rot: float = ws["rot"]
		# 窗框：内圈 1.9 x 1.5，框条只留 0.06 宽、凸出 0.03，避免糊成一堆横杆。
		var sx := Vector3(1, 0, 0).rotated(Vector3.UP, rot)   # 沿墙面的单位向量
		var t := 0.06
		var out := nn * 0.03
		var hw := 0.95
		var hh := 0.75
		var inner := nn * 0.012
		# 上下框
		frame.box(wp - sx * hw + Vector3(0, hh, 0) + out, wp + sx * hw + Vector3(0, hh + t, 0) + inner)
		frame.box(wp - sx * hw + Vector3(0, -hh - t, 0) + out, wp + sx * hw + Vector3(0, -hh, 0) + inner)
		# 左右框
		frame.box(wp - sx * hw + Vector3(0, -hh, 0) + out, wp - sx * (hw - t) + Vector3(0, hh, 0) + inner)
		frame.box(wp + sx * (hw - t) + Vector3(0, -hh, 0) + out, wp + sx * hw + Vector3(0, hh, 0) + inner)
		# 一根竖中梃就够，横中梃会把画面切成网格
		frame.box(wp - sx * t * 0.5 + Vector3(0, -hh, 0) + out, wp + sx * t * 0.5 + Vector3(0, hh, 0) + inner)
		# 窗台
		frame.box(wp - sx * (hw + 0.05) + Vector3(0, -hh - t - 0.02, 0) + out,
			wp + sx * (hw + 0.05) + Vector3(0, -hh - t, 0) + nn * 0.10)
		# 画布
		var canvas_mi := MeshInstance3D.new()
		var pm := QuadMesh.new()
		pm.size = Vector2(1.9, 1.5)
		canvas_mi.mesh = pm
		canvas_mi.material_override = c_mat
		canvas_mi.position = wp + nn * 0.012
		canvas_mi.rotation.y = rot
		lv.add_child(canvas_mi)
		# 窗帘：两侧各一片，从 2.62 米垂到地面（相对窗心 -1.55 到 +1.07）
		var base := wp + nn * 0.05
		curtain.box(base - sx * 1.05 + Vector3(0, -1.55, 0), base - sx * 0.65 + Vector3(0, 1.07, 0) + nn * 0.04)
		curtain.box(base + sx * 0.65 + Vector3(0, -1.55, 0) + nn * 0.04, base + sx * 1.05 + Vector3(0, 1.07, 0))
		# 窗口柔光
		var wl: OmniLight3D = lv._make_light(wp + nn * 0.8 + Vector3(0, 0.1, 0), false)
		wl.light_color = Color(1.0, 0.94, 0.96)
		wl.light_energy = 1.0
		wl.omni_range = 4.2
	if not "--nodeco" in OS.get_cmdline_user_args():
		lv._commit_boxes(frame)
		lv._commit_boxes(curtain)

	# 家具
	var pb := PropBatch.new()
	# 客厅（左）
	if ModelsDB.has("prop_sofa"):
		pb.add("prop_sofa", Vector3(4.4, 0, 8.6), PI, true)
	if ModelsDB.has("prop_coffee_table"):
		pb.add("prop_coffee_table", Vector3(4.4, 0, 7.2), 0.0, true)
	if ModelsDB.has("tv") and not "--noprops" in OS.get_cmdline_user_args():
		lv._spawn_model("tv", Vector3(4.4, 0, 5.6), true, PI)
	elif ModelsDB.has("user_crt"):
		lv._spawn_model("user_crt", Vector3(4.4, 0, 5.6), true, PI)
	if ModelsDB.has("prop_floor_lamp"):
		pb.add("prop_floor_lamp", Vector3(2.3, 0, 9.9), 0.0, false)
	if ModelsDB.has("prop_arm_chair"):
		pb.add("prop_arm_chair", Vector3(2.4, 0, 6.8), PI * 0.5, true)
	# 卧室（右中）
	if ModelsDB.has("prop_bed"):
		pb.add("prop_bed", Vector3(12.2, 0, 6.6), -PI * 0.5, true)
	if ModelsDB.has("prop_nightstand"):
		pb.add("prop_nightstand", Vector3(12.6, 0, 8.0), 0.0, true)
	if ModelsDB.has("prop_table_wood"):
		pb.add("prop_table_wood", Vector3(9.4, 0, 6.2), 0.0, true)
	if ModelsDB.has("prop_chair_school"):
		pb.add("prop_chair_school", Vector3(9.4, 0, 7.0), PI, false)
	# 主卧（右前，空房）：只留粉白猫床
	var cat_bed := Geom.Builder.new(); cat_bed.mat = mat_pink
	cat_bed.box(Vector3(11.2, 0, 2.2), Vector3(12.4, 0.22, 3.2))
	cat_bed.box(Vector3(11.35, 0.22, 2.35), Vector3(12.25, 0.34, 3.05))
	lv._commit_boxes(cat_bed)
	# 厨房与餐厅（右后）
	if ModelsDB.has("prop_dining_table"):
		pb.add("prop_dining_table", Vector3(9.8, 0, 11.2), 0.0, true)
	if ModelsDB.has("prop_dining_chair"):
		pb.add("prop_dining_chair", Vector3(8.8, 0, 11.2), PI * 0.5, false)
		pb.add("prop_dining_chair", Vector3(10.8, 0, 11.2), -PI * 0.5, false)
	# 厨房台面与冰箱（用盒子补，模型不一定有）
	var kit := Geom.Builder.new(); kit.mat = mat_trim
	kit.box(Vector3(8.2, 0, 12.0), Vector3(11.2, 0.9, 12.55))
	kit.box(Vector3(8.2, 0.9, 12.0), Vector3(11.2, 0.96, 12.6))
	kit.box(Vector3(8.2, 0, 12.0), Vector3(8.9, 1.85, 12.55))
	if not "--nodeco" in OS.get_cmdline_user_args():
		lv._commit_boxes(kit)
	if ModelsDB.has("prop_sink"):
		pb.add("prop_sink", Vector3(9.6, 0.96, 12.3), 0.0, false)
	# 卫生间
	if ModelsDB.has("prop_toilet"):
		pb.add("prop_toilet", Vector3(13.4, 0, 11.8), PI, true)
	if ModelsDB.has("prop_sink"):
		pb.add("prop_sink", Vector3(12.4, 0, 9.6), 0.0, true)
	if not "--noprops" in OS.get_cmdline_user_args():
		pb.flush(lv)

	# 客厅地毯
	var rug := Geom.Builder.new(); rug.mat = Geom.plain_material("rug_pink", Color(0.96, 0.80, 0.84), 0.95)
	rug.box(Vector3(2.8, 0.01, 6.4), Vector3(6.0, 0.03, 9.4))
	lv._commit_boxes(rug)

	# 灯光：每个房间一盏暖粉顶灯，客厅两盏
	for lp in [
		Vector3(4.4, wh - 0.25, 4.4), Vector3(4.4, wh - 0.25, 9.6),
		Vector3(11.0, wh - 0.25, 2.6), Vector3(11.0, wh - 0.25, 6.8),
		Vector3(9.8, wh - 0.25, 10.8), Vector3(13.0, wh - 0.25, 10.8),
	]:
		var l: OmniLight3D = lv._make_light(lp, false)
		l.light_color = Color(1.0, 0.91, 0.93)
		l.light_energy = 2.2
		l.omni_range = 6.5

	# 行走点：每个房间铺网格，门口单独补点
	for xx in range(0, 9):
		for zz in range(0, 8):
			var p := Vector3(x0 + 0.8 + xx * 1.4, 1.0, z0 + 0.8 + zz * 1.4)
			if p.x < x1 - 0.4 and p.z < z1 - 0.4:
				lv.walk_pts.append(p)
	lv.walk_pts.append(Vector3(mid_x, 1.0, 4.9))
	lv.walk_pts.append(Vector3(mid_x, 1.0, 10.1))
	lv.walk_pts.append(Vector3(9.9, 1.0, 5.0))
	lv.walk_pts.append(Vector3(10.7, 1.0, 8.8))
	lv.spawn_cell = Vector3(4.6, 0, 4.4)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)
	var _nm := 0
	var _nb := 0
	var _names := ""
	for _c in lv.get_children():
		if _c is MeshInstance3D:
			_nm += 1
			var _mi := _c as MeshInstance3D
			var _ab: AABB = _mi.mesh.get_aabb() if _mi.mesh else AABB()
			_names += "
  %s pos=%s size=%s" % [_mi.name, str(_ab.position.snapped(Vector3(0.1, 0.1, 0.1))), str(_ab.size.snapped(Vector3(0.1, 0.1, 0.1)))]
		elif _c is Node3D:
			_nb += 1
	print("[HOUSE] id=", lv.def.get("id", "?"), " builder=", lv.builder,
		" meshes=", _nm, " nodes=", _nb, " W=", lv.W, " H=", lv.H, " cell=", lv.cell,
		" wall_h=", lv.wall_h, " spawn=", lv.player_spawn)
	print("[HOUSE] meshes: ", _names)
	for _c3 in lv.find_children("*", "GeometryInstance3D", true, false):
		var _g := _c3 as GeometryInstance3D
		var _aabb: AABB = _g.get_aabb()
		var _gp: Vector3 = _g.global_position + _aabb.position
		if _gp.y + _aabb.size.y > 2.0:
			print("[HOUSE] highgeo ", _g.get_class(), " ", _g.name, " parent=", _g.get_parent().name, " y=", _gp.y, "..", _gp.y + _aabb.size.y, " size=", _aabb.size)

# ------------------------------------------------------------------ 水
