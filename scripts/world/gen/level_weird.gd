# 异常层级生成器：抽象/四门/熄灯/天顶/零食/球池。
# 由 level.gd 抽出；不持有状态，所有关卡状态通过第一个参数 lv（Level 节点）访问。
# 入口由 level.gd 里同名的转发函数调用。
extends RefCounted

# ---- 与 level.gd 同源的常量 ----
const ModelsDB := preload("res://scripts/world/models.gd")

const PropBatch := preload("res://scripts/world/prop_batch.gd")

static func _gen_lightsout(lv) -> void:
	# 1. 迷宫生成（Prim 算法 + 0.85 密度成环，生成错综狭窄走廊）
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
		var fi: int = f[0]
		var fj: int = f[1]
		if lv.grid[fi][fj]:
			continue
		lv.grid[fi][fj] = true
		var nb = lv._visited_neighbors(fi, fj)
		if not nb.is_empty():
			var pick = nb[lv.rng.randi() % nb.size()]
			lv._set_wall(fi, fj, pick[0], pick[1], false)
		lv._add_frontier(fi, fj, frontier)

	# 额外拆墙（成环互通）：density 设为 0.85
	var density = float(lv.def.get("density", 0.85))
	for i in range(lv.W):
		for j in range(lv.H):
			for d in [[1, 0], [0, 1]]:
				var ni: int = i + int(d[0])
				var nj: int = j + int(d[1])
				if ni >= lv.W or nj >= lv.H:
					continue
				if lv.rng.randf() < density * 0.55:
					lv._set_wall(i, j, ni, nj, false)

	lv._rebuild_walls()

	# 2. 几何网格构建：冰冷平整混凝土材质（smooth, cold material）
	var inf = bool(lv.def.get("infinite", false))
	var wall_builder = lv._b("wall")
	var floor_builder = lv._b("floor")
	var ceil_builder = lv._b("ceil")

	for i in range(lv.W):
		for j in range(lv.H):
			var c = lv._cell(i, j)
			if lv.grid[i][j]:
				lv.walk_pts.append(c)
			# 狭窄走廊墙体生成
			if (not inf or i > 0) and lv._wall_between(i, j, i - 1, j):
				wall_builder.box(Vector3(c.x - lv.cell/2 - 0.12, 0, c.z - lv.cell/2 - 0.12),
					Vector3(c.x - lv.cell/2 + 0.12, lv.wall_h, c.z + lv.cell/2 + 0.12))
			if (not inf or j > 0) and lv._wall_between(i, j, i, j - 1):
				wall_builder.box(Vector3(c.x - lv.cell/2 - 0.12, 0, c.z - lv.cell/2 - 0.12),
					Vector3(c.x + lv.cell/2 + 0.12, lv.wall_h, c.z - lv.cell/2 + 0.12))
			if i == lv.W - 1 and (not inf) and lv._wall_between(i, j, i + 1, j):
				wall_builder.box(Vector3(c.x + lv.cell/2 - 0.12, 0, c.z - lv.cell/2 - 0.12),
					Vector3(c.x + lv.cell/2 + 0.12, lv.wall_h, c.z + lv.cell/2 + 0.12))
			if j == lv.H - 1 and (not inf) and lv._wall_between(i, j, i, j + 1):
				wall_builder.box(Vector3(c.x - lv.cell/2 - 0.12, 0, c.z + lv.cell/2 - 0.12),
					Vector3(c.x + lv.cell/2 + 0.12, lv.wall_h, c.z + lv.cell/2 + 0.12))

	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	floor_builder.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	ceil_builder.box(Vector3(-1, lv.wall_h, -1), Vector3(tw + 1, lv.wall_h + 0.6, th + 1), 8 | 4)
	lv._commit(wall_builder, floor_builder, ceil_builder)

	# 出生点设置在中心走廊
	lv.spawn_cell = lv._cell(start_i, start_j)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

	var is_tile = bool(lv.get_meta("is_tile", false))
	if not is_tile:
		# 3. 在走廊远端生成通往 Level 7 的下行楼梯间（4x4m, 下沉 4m, 12 阶台阶）
		var far_cell = lv._find_far_walk_pt(lv.spawn_cell)
		lv._build_l6_stairwell(far_cell)

		# 4. 生成隐蔽绊线（Wire，高度 0.025m，踩中 30% 跌入 L6.1）
		lv._build_l6_tripwires()

static func _gen_abstract(lv) -> void:
	lv._init_grid_open()
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell

	var fb = lv._b("floor")
	var wb = lv._b("wall")
	var cb = lv._b("ceil")

	# 1. 基础托底层（防掉落保护，保证永远有实底）
	fb.box(Vector3(-10, -0.6, -10), Vector3(tw + 10, 0, th + 10), 4 | 8)

	# 2. 核心走廊片段 A（地面层）：横向主走廊，但在中途突然截断
	var h1_y = 0.0
	var h1_z = th * 0.45
	var h1_len = tw * 0.65
	var h1_w = lv.cell * 1.5
	fb.box(Vector3(0, h1_y - 0.4, h1_z - h1_w * 0.5), Vector3(h1_len, h1_y, h1_z + h1_w * 0.5), 4 | 8)
	cb.box(Vector3(0, h1_y + lv.wall_h, h1_z - h1_w * 0.5), Vector3(h1_len, h1_y + lv.wall_h + 0.4, h1_z + h1_w * 0.5), 8 | 4)
	wb.box(Vector3(0, h1_y, h1_z - h1_w * 0.5 - 0.3), Vector3(h1_len, h1_y + lv.wall_h, h1_z - h1_w * 0.5), 63)
	wb.box(Vector3(0, h1_y, h1_z + h1_w * 0.5), Vector3(h1_len * 0.8, h1_y + lv.wall_h, h1_z + h1_w * 0.5 + 0.3), 63)

	var step_a = int(h1_len / lv.cell)
	for s in range(step_a):
		var p = Vector3(float(s) * lv.cell + lv.cell * 0.5, h1_y + 0.2, h1_z)
		lv.walk_pts.append(p)
		if s % 2 == 0:
			var l = lv._make_light(p + Vector3(0, lv.wall_h - 0.5, 0), true)
			l.light_color = Color(1.0, 0.28, 0.35)
			l.light_energy = 2.4

	# 3. 悬浮走廊片段 B（半空断桥，y = 2.8）：突然在空中断裂
	var h2_y = 2.8
	var h2_x = tw * 0.55
	var h2_z0 = th * 0.2
	var h2_z1 = th * 0.85
	var h2_w = lv.cell * 1.4
	fb.box(Vector3(h2_x - h2_w * 0.5, h2_y - 0.4, h2_z0), Vector3(h2_x + h2_w * 0.5, h2_y, h2_z1), 4 | 8)
	cb.box(Vector3(h2_x - h2_w * 0.5, h2_y + lv.wall_h, h2_z0), Vector3(h2_x + h2_w * 0.5, h2_y + lv.wall_h + 0.4, h2_z1), 8 | 4)
	wb.box(Vector3(h2_x + h2_w * 0.5, h2_y, h2_z0), Vector3(h2_x + h2_w * 0.5 + 0.3, h2_y + lv.wall_h, h2_z1), 63)

	var step_b = int((h2_z1 - h2_z0) / lv.cell)
	for s in range(step_b):
		var p = Vector3(h2_x, h2_y + 0.2, h2_z0 + float(s) * lv.cell + lv.cell * 0.5)
		lv.walk_pts.append(p)
		if s % 3 == 0:
			var l = lv._make_light(p + Vector3(0, lv.wall_h - 0.4, 0), false)
			l.light_color = Color(0.25, 0.85, 0.95)
			l.light_energy = 2.2

	# 阶梯式错位平台连接地面与悬浮走廊
	for st in range(5):
		var sp_y = float(st) * (h2_y / 5.0)
		var sp_pos = Vector3(h1_len - lv.cell * 1.2 + float(st) * 0.8, sp_y, h1_z + float(st - 2) * 1.0)
		fb.box(sp_pos + Vector3(-0.6, -0.3, -0.6), sp_pos + Vector3(0.6, 0.0, 0.6), 63)
		lv.walk_pts.append(sp_pos + Vector3(0, 0.2, 0))

	# 4. 对折房间（Folded Room）：地板直角弯折变为墙面
	var fold_x = tw * 0.15
	var fold_z = th * 0.15
	var fold_size = lv.cell * 3.5
	fb.box(Vector3(fold_x, -0.2, fold_z), Vector3(fold_x + fold_size, 0, fold_z + fold_size), 4 | 8)
	fb.box(Vector3(fold_x + fold_size, 0, fold_z), Vector3(fold_x + fold_size + 0.3, lv.wall_h * 1.6, fold_z + fold_size), 63)
	if ModelsDB.has("prop_chair_school"):
		var chair_p = Vector3(fold_x + fold_size - 0.1, lv.wall_h * 0.8, fold_z + fold_size * 0.5)
		lv._spawn_model("prop_chair_school", chair_p, false, 0.0)

	for ix in range(3):
		for iz in range(3):
			lv.walk_pts.append(Vector3(fold_x + float(ix + 1) * (fold_size / 4.0), 0.2, fold_z + float(iz + 1) * (fold_size / 4.0)))

	# 5. 斜向相交二分平面（Bisecting Slanted Planes）
	var slant_center = Vector3(tw * 0.5, 2.0, th * 0.5)
	var sx_len = lv.cell * 4.0
	var sz_len = lv.cell * 4.0
	var p_a = slant_center + Vector3(-sx_len, -2.5, -sz_len)
	var p_b = slant_center + Vector3(sx_len, 2.5, -sz_len)
	var p_c = slant_center + Vector3(sx_len, 2.5, sz_len)
	var p_d = slant_center + Vector3(-sx_len, -2.5, sz_len)
	var n_slant = (p_b - p_a).cross(p_d - p_a).normalized()
	wb.quad(p_a, p_b, p_c, p_d, n_slant)
	wb.quad(p_a, p_d, p_c, p_b, -n_slant)

	# 6. 过度重复的同一物件（Excessive Repetition / Glitch Buffer Overflow）
	if ModelsDB.has("prop_chair_school"):
		var chair_pb = PropBatch.new()
		for c_idx in range(20):
			var cp = Vector3(h2_x + h2_w * 0.5 - 0.4, h2_y, h2_z0 + 1.0 + float(c_idx) * 0.45)
			chair_pb.add("prop_chair_school", cp, PI * 0.5, false)
		chair_pb.flush(lv)

	if ModelsDB.has("tv"):
		for t_idx in range(8):
			var tp = Vector3(fold_x + 0.8 + float(t_idx) * 1.1, 0, fold_z + 0.5)
			lv._spawn_model("tv", tp, false, 0.0)

	lv._commit(wb, fb, cb)

	for k in range(int(lv.W * lv.H * 0.03)):
		var ri = lv.rng.randi_range(2, lv.W - 3)
		var rj = lv.rng.randi_range(2, lv.H - 3)
		var gpos = lv._cell(ri, rj) + Vector3(0, 0.2, 0)
		lv.walk_pts.append(gpos)

	lv.spawn_cell = Vector3(lv.cell * 2.0, h1_y, h1_z)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)
	var sl_spawn = lv._make_light(lv.spawn_cell + Vector3(0, lv.wall_h - 0.5, 0), true)
	sl_spawn.light_color = Color(1.0, 0.4, 0.4)
	sl_spawn.light_energy = 2.8

## =====================================================================================
## 编号之门（Level 21「Numbered Doors」）
##
## 空间逻辑：**十字拓扑**（四条长廊 + 中央广场）：
## - 四条极长走廊在中心交汇成一个小广场
## - 走廊两侧等距排布带编号的门（随机三位/四位数字）
## - 中央广场摆放成圈椅子、中央主灯、四方走廊指路牌
## - 走廊尽头无限延伸（infinite），走廊内设均匀荧光灯
## =====================================================================================

static func _gen_fourdors(lv) -> void:
	lv._init_grid_open()
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell

	var fb = lv._b("floor")
	var wb = lv._b("wall")
	var cb = lv._b("ceil")

	# 防掉落托底层
	fb.box(Vector3(-10, -0.6, -10), Vector3(tw + 10, 0, th + 10), 4 | 8)

	var cx = tw * 0.5
	var cz = th * 0.5
	var center = Vector3(cx, 0, cz)
	var sq_half = 7.0
	var hall_half_w = 2.0

	# 1. 中央广场地面与天花板
	fb.box(Vector3(cx - sq_half, -0.4, cz - sq_half), Vector3(cx + sq_half, 0, cz + sq_half), 4 | 8)
	cb.box(Vector3(cx - sq_half, lv.wall_h, cz - sq_half), Vector3(cx + sq_half, lv.wall_h + 0.4, cz + sq_half), 8 | 4)

	# 中央广场四个角落外墙
	wb.box(Vector3(cx - sq_half, 0, cz - sq_half), Vector3(cx - hall_half_w, lv.wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(cx + hall_half_w, 0, cz - sq_half), Vector3(cx + sq_half, lv.wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(cx - sq_half, 0, cz + hall_half_w), Vector3(cx - hall_half_w, lv.wall_h, cz + sq_half), 63)
	wb.box(Vector3(cx + hall_half_w, 0, cz + hall_half_w), Vector3(cx + sq_half, lv.wall_h, cz + sq_half), 63)

	# 2. 四条向外延伸的长廊
	# 北廊
	fb.box(Vector3(cx - hall_half_w, -0.4, cz + sq_half), Vector3(cx + hall_half_w, 0, th), 4 | 8)
	cb.box(Vector3(cx - hall_half_w, lv.wall_h, cz + sq_half), Vector3(cx + hall_half_w, lv.wall_h + 0.4, th), 8 | 4)
	wb.box(Vector3(cx - hall_half_w - 0.3, 0, cz + sq_half), Vector3(cx - hall_half_w, lv.wall_h, th), 63)
	wb.box(Vector3(cx + hall_half_w, 0, cz + sq_half), Vector3(cx + hall_half_w + 0.3, lv.wall_h, th), 63)

	# 南廊
	fb.box(Vector3(cx - hall_half_w, -0.4, 0), Vector3(cx + hall_half_w, 0, cz - sq_half), 4 | 8)
	cb.box(Vector3(cx - hall_half_w, lv.wall_h, 0), Vector3(cx + hall_half_w, lv.wall_h + 0.4, cz - sq_half), 8 | 4)
	wb.box(Vector3(cx - hall_half_w - 0.3, 0, 0), Vector3(cx - hall_half_w, lv.wall_h, cz - sq_half), 63)
	wb.box(Vector3(cx + hall_half_w, 0, 0), Vector3(cx + hall_half_w + 0.3, lv.wall_h, cz - sq_half), 63)

	# 东廊
	fb.box(Vector3(cx + sq_half, -0.4, cz - hall_half_w), Vector3(tw, 0, cz + hall_half_w), 4 | 8)
	cb.box(Vector3(cx + sq_half, lv.wall_h, cz - hall_half_w), Vector3(tw, lv.wall_h + 0.4, cz + hall_half_w), 8 | 4)
	wb.box(Vector3(cx + sq_half, 0, cz - hall_half_w - 0.3), Vector3(tw, lv.wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(cx + sq_half, 0, cz + hall_half_w), Vector3(tw, lv.wall_h, cz + hall_half_w + 0.3), 63)

	# 西廊
	fb.box(Vector3(0, -0.4, cz - hall_half_w), Vector3(cx - sq_half, 0, cz + hall_half_w), 4 | 8)
	cb.box(Vector3(0, lv.wall_h, cz - hall_half_w), Vector3(cx - sq_half, lv.wall_h + 0.4, cz + hall_half_w), 8 | 4)
	wb.box(Vector3(0, 0, cz - hall_half_w - 0.3), Vector3(cx - sq_half, lv.wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(0, 0, cz + hall_half_w), Vector3(cx - sq_half, lv.wall_h, cz + hall_half_w + 0.3), 63)

	lv._commit(wb, fb, cb)

	# 3. 中央广场设施
	var chair_model = "prop_chair_school" if ModelsDB.has("prop_chair_school") else "chair"
	var chair_pb = PropBatch.new()
	for angle_i in range(8):
		var ang = float(angle_i) * TAU / 8.0
		var cp = center + Vector3(cos(ang) * 4.0, 0, sin(ang) * 4.0)
		chair_pb.add(chair_model, cp, ang + PI, false)
	chair_pb.flush(lv)

	if ModelsDB.has("prop_table_wood"):
		lv._spawn_model("prop_table_wood", center, true, 0.0)

	var center_l = lv._make_light(center + Vector3(0, lv.wall_h - 0.4, 0), true)
	center_l.light_color = Color(1.0, 0.95, 0.88)
	center_l.light_energy = 3.2
	center_l.omni_range = 16.0

	var sign_infos = [
		{"pos": Vector3(cx, 1.8, cz + sq_half - 0.5), "text": "▲ HALLWAY NORTH [100-399]"},
		{"pos": Vector3(cx, 1.8, cz - sq_half + 0.5), "text": "▼ HALLWAY SOUTH [400-699]"},
		{"pos": Vector3(cx + sq_half - 0.5, 1.8, cz), "text": "► HALLWAY EAST [700-999]"},
		{"pos": Vector3(cx - sq_half + 0.5, 1.8, cz), "text": "◄ HALLWAY WEST [001-099]"},
	]
	for si in sign_infos:
		var lbl = Props.make_label3d(si["text"], 36, Color(0.95, 0.95, 0.85))
		lbl.position = si["pos"]
		lv.add_child(lbl)

	for ix in range(-3, 4):
		for iz in range(-3, 4):
			lv.walk_pts.append(center + Vector3(float(ix) * (sq_half / 3.5), 0.2, float(iz) * (sq_half / 3.5)))

	# 4. 走廊两侧等距排门，门上有随机编号
	var door_step = 4.2
	var dirs = [
		{"is_z": true, "start": cz + sq_half + 2.0, "end": th - 2.0},
		{"is_z": true, "start": cz - sq_half - 2.0, "end": 2.0},
		{"is_z": false, "start": cx + sq_half + 2.0, "end": tw - 2.0},
		{"is_z": false, "start": cx - sq_half - 2.0, "end": 2.0},
	]

	var tiled = bool(lv.get_meta("is_tile", false))
	var door_b = Geom.Builder.new()
	door_b.mat = Geom.plain_material("fourdoor_leaf", Color(0.34, 0.26, 0.18), 0.82)
	var id_pool = Levels.all_ids(false)
	id_pool.erase("L21")

	for dinfo in dirs:
		var cur_coord: float = dinfo["start"]
		var end_coord: float = dinfo["end"]
		var forward_step = door_step if cur_coord < end_coord else -door_step
		var count = int(absf(end_coord - cur_coord) / door_step)

		for k in range(count):
			var pos_val = cur_coord + float(k) * forward_step
			var p_mid = Vector3.ZERO
			var left_door_pos = Vector3.ZERO
			var right_door_pos = Vector3.ZERO
			var left_yaw = 0.0
			var right_yaw = 0.0

			if dinfo["is_z"]:
				p_mid = Vector3(cx, 0, pos_val)
				left_door_pos = Vector3(cx - hall_half_w, 0, pos_val)
				right_door_pos = Vector3(cx + hall_half_w, 0, pos_val)
				left_yaw = PI * 0.5
				right_yaw = -PI * 0.5
			else:
				p_mid = Vector3(pos_val, 0, cz)
				left_door_pos = Vector3(pos_val, 0, cz + hall_half_w)
				right_door_pos = Vector3(pos_val, 0, cz - hall_half_w)
				left_yaw = 0.0
				right_yaw = PI

			lv.walk_pts.append(p_mid + Vector3(0, 0.2, 0))

			if k % 2 == 0:
				var l = lv._make_light(p_mid + Vector3(0, lv.wall_h - 0.4, 0), false)
				l.light_color = Color(0.92, 0.95, 1.0)
				l.light_energy = 2.2
				l.omni_range = 9.0

			for is_right in [false, true]:
				var dpos = right_door_pos if is_right else left_door_pos
				var dyaw = right_yaw if is_right else left_yaw
				var door_num = 10 + lv.rng.randi() % 990
				if tiled:
					if absf(sin(dyaw)) > 0.5:
						door_b.box(dpos + Vector3(-0.06, 0, -0.45), dpos + Vector3(0.06, 2.2, 0.45))
					else:
						door_b.box(dpos + Vector3(-0.45, 0, -0.06), dpos + Vector3(0.45, 2.2, 0.06))
					continue
				if lv.rng.randf() < 0.12 and not id_pool.is_empty():
					var target_id: String = id_pool[lv.rng.randi() % id_pool.size()]
					var ex_door = Props.exit_door("metal", Game.resolve_exit_target("L21", {"to": target_id}), lv.rng)
					ex_door.position = dpos
					ex_door.rotation.y = dyaw
					lv.add_child(ex_door)
					var ex_num_lbl = Props.make_label3d(str(door_num), 36, Color(1, 0.9, 0.4))
					ex_num_lbl.position = Vector3(0, 2.35, 0.1)
					ex_door.add_child(ex_num_lbl)
				elif ModelsDB.has("prop_door_pp"):
					var dnode = lv._spawn_model("prop_door_pp", dpos, false, dyaw)
					var num_lbl = Props.make_label3d(str(door_num), 32, Color(0.9, 0.9, 0.9))
					num_lbl.position = Vector3(0, 2.35, 0.1)
					dnode.add_child(num_lbl)
				else:
					var d_stub = Props.exit_door("metal", "", lv.rng)
					d_stub.position = dpos
					d_stub.rotation.y = dyaw
					lv.add_child(d_stub)
					var num_lbl = Props.make_label3d(str(door_num), 32, Color(0.9, 0.9, 0.9))
					num_lbl.position = Vector3(0, 2.35, 0.1)
					d_stub.add_child(num_lbl)

	if not door_b.is_empty():
		lv._commit_boxes(door_b)
	# 出生点设在中央小广场中心
	lv.spawn_cell = center
	lv.player_spawn = center + Vector3(0, 0.2, 0)

## =====================================================================================
## 图书馆生成器：Level 601（终点）与 Level 906（天鹅座档案）
##
## L601: 阴暗旧书架网 + 散落小箱子 + 独台 CRT 终端机
## L906: 优雅考究的宏伟图书馆：暖木书架 + 黄铜顶灯 + 深绿地毯 + 典雅阅览区 + 地球仪/挂画
## =====================================================================================

static func _spawn_globe(lv, pos: Vector3) -> Node3D:
	var root = Node3D.new()
	root.position = pos
	var base_mesh = CylinderMesh.new()
	base_mesh.top_radius = 0.12
	base_mesh.bottom_radius = 0.15
	base_mesh.height = 0.05
	var brass_mat = StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.85, 0.68, 0.28)
	brass_mat.metallic = 0.85
	brass_mat.roughness = 0.3
	var mi_base = MeshInstance3D.new()
	mi_base.mesh = base_mesh
	mi_base.material_override = brass_mat
	mi_base.position = Vector3(0, 0.025, 0)
	root.add_child(mi_base)

	var pole_mesh = CylinderMesh.new()
	pole_mesh.top_radius = 0.02
	pole_mesh.bottom_radius = 0.02
	pole_mesh.height = 0.22
	var mi_pole = MeshInstance3D.new()
	mi_pole.mesh = pole_mesh
	mi_pole.material_override = brass_mat
	mi_pole.position = Vector3(0, 0.16, 0)
	root.add_child(mi_pole)

	var sphere_mesh = SphereMesh.new()
	sphere_mesh.radius = 0.18
	sphere_mesh.height = 0.36
	var globe_mat = StandardMaterial3D.new()
	globe_mat.albedo_color = Color(0.22, 0.35, 0.48)
	globe_mat.roughness = 0.5
	var mi_sphere = MeshInstance3D.new()
	mi_sphere.mesh = sphere_mesh
	mi_sphere.material_override = globe_mat
	mi_sphere.position = Vector3(0, 0.36, 0)
	mi_sphere.rotation = Vector3(0.4, 0.2, 0)
	root.add_child(mi_sphere)

	lv.add_child(root)
	return root

static func _build_metal_letters(lv, b: Geom.Builder, text: String, start_pos: Vector3, h := 1.2, depth := 0.22, stroke := 0.18) -> float:
	var cur_x = start_pos.x
	var oy = start_pos.y
	var oz = start_pos.z
	var w = 0.75
	var d = depth
	var t = stroke
	var letter_spacing = 0.22
	var space_w = 0.60

	for ch in text.to_upper():
		if ch == " ":
			cur_x += space_w
			continue
		var ox = cur_x
		match ch:
			"T":
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + (w - t) * 0.5, oy, oz), Vector3(ox + (w + t) * 0.5, oy + h - t, oz + d))
				cur_x += w + letter_spacing
			"H":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + w - t, oy, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.5, oz), Vector3(ox + w - t, oy + (h + t) * 0.5, oz + d))
				cur_x += w + letter_spacing
			"E":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.5, oz), Vector3(ox + w * 0.8, oy + (h + t) * 0.5, oz + d))
				b.box(Vector3(ox + t, oy, oz), Vector3(ox + w, oy + t, oz + d))
				cur_x += w + letter_spacing
			"N":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + w - t, oy, oz), Vector3(ox + w, oy + h, oz + d))
				for st in range(5):
					var t0 = float(st) / 5.0
					var t1 = float(st + 1) / 5.0
					var bx0 = lerpf(ox + t, ox + w - t, t0)
					var bx1 = lerpf(ox + t, ox + w - t, t1)
					var by0 = lerpf(oy + h - t, oy, t1)
					var by1 = lerpf(oy + h - t, oy, t0) + 0.05
					b.box(Vector3(bx0, by0, oz), Vector3(bx1, by1, oz + d))
				cur_x += w + letter_spacing
			"D":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + h - t, oz), Vector3(ox + w - t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy, oz), Vector3(ox + w - t, oy + t, oz + d))
				b.box(Vector3(ox + w - t, oy + t, oz), Vector3(ox + w, oy + h - t, oz + d))
				cur_x += w + letter_spacing
			"I":
				var iw = w * 0.6
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + iw, oy + h, oz + d))
				b.box(Vector3(ox, oy, oz), Vector3(ox + iw, oy + t, oz + d))
				b.box(Vector3(ox + (iw - t) * 0.5, oy + t, oz), Vector3(ox + (iw + t) * 0.5, oy + h - t, oz + d))
				cur_x += iw + letter_spacing
			"S":
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox, oy + (h - t) * 0.5, oz), Vector3(ox + t, oy + h - t, oz + d))
				b.box(Vector3(ox, oy + (h - t) * 0.5, oz), Vector3(ox + w, oy + (h + t) * 0.5, oz + d))
				b.box(Vector3(ox + w - t, oy + t, oz), Vector3(ox + w, oy + (h - t) * 0.5, oz + d))
				b.box(Vector3(ox, oy, oz), Vector3(ox + w, oy + t, oz + d))
				cur_x += w + letter_spacing
			"A":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h - t, oz + d))
				b.box(Vector3(ox + w - t, oy, oz), Vector3(ox + w, oy + h - t, oz + d))
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.45, oz), Vector3(ox + w - t, oy + (h + t) * 0.45, oz + d))
				cur_x += w + letter_spacing
			"R":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + h - t, oz), Vector3(ox + w - t, oy + h, oz + d))
				b.box(Vector3(ox + w - t, oy + (h - t) * 0.5, oz), Vector3(ox + w, oy + h - t, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.5, oz), Vector3(ox + w - t, oy + (h + t) * 0.5, oz + d))
				b.box(Vector3(ox + w * 0.48, oy, oz), Vector3(ox + w, oy + (h - t) * 0.5, oz + d))
				cur_x += w + letter_spacing
			_:
				cur_x += w + letter_spacing
	return cur_x - start_pos.x

static func _gen_zenith(lv) -> void:
	lv._init_grid_open()
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	var center = Vector3(tw * 0.5, 0, th * 0.5)

	var fb = lv._b("floor")
	var cb = lv._b("ceil")
	var wb = lv._b("wall")

	var min_x = lv.cell * 3.0
	var max_x = tw - lv.cell * 3.0
	var min_z = lv.cell * 3.0
	var max_z = th - lv.cell * 3.0
	var corr_w = lv.cell * 1.2

	# 1. 环廊与连接廊地面与天花板
	fb.box(Vector3(min_x - corr_w * 0.5, -0.4, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, 0, min_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x - corr_w * 0.5, lv.wall_h, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, lv.wall_h + 0.4, min_z + corr_w * 0.5), 8 | 4)

	fb.box(Vector3(min_x - corr_w * 0.5, -0.4, max_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, 0, max_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x - corr_w * 0.5, lv.wall_h, max_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, lv.wall_h + 0.4, max_z + corr_w * 0.5), 8 | 4)

	fb.box(Vector3(min_x - corr_w * 0.5, -0.4, min_z - corr_w * 0.5), Vector3(min_x + corr_w * 0.5, 0, max_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x - corr_w * 0.5, lv.wall_h, min_z - corr_w * 0.5), Vector3(min_x + corr_w * 0.5, lv.wall_h + 0.4, max_z + corr_w * 0.5), 8 | 4)

	fb.box(Vector3(max_x - corr_w * 0.5, -0.4, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, 0, max_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(max_x - corr_w * 0.5, lv.wall_h, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, lv.wall_h + 0.4, max_z + corr_w * 0.5), 8 | 4)

	# 中心控制舱与放射廊
	var hub_r = lv.cell * 2.2
	fb.box(center - Vector3(hub_r, 0.4, hub_r), center + Vector3(hub_r, 0, hub_r), 4 | 8)
	cb.box(center + Vector3(-hub_r, lv.wall_h, -hub_r), center + Vector3(hub_r, lv.wall_h + 0.4, hub_r), 8 | 4)

	fb.box(Vector3(center.x - corr_w * 0.5, -0.4, min_z), Vector3(center.x + corr_w * 0.5, 0, max_z), 4 | 8)
	cb.box(Vector3(center.x - corr_w * 0.5, lv.wall_h, min_z), Vector3(center.x + corr_w * 0.5, lv.wall_h + 0.4, max_z), 8 | 4)
	fb.box(Vector3(min_x, -0.4, center.z - corr_w * 0.5), Vector3(max_x, 0, center.z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x, lv.wall_h, center.z - corr_w * 0.5), Vector3(max_x, lv.wall_h + 0.4, center.z + corr_w * 0.5), 8 | 4)

	# 2. 舱壁
	wb.box(Vector3(min_x - corr_w * 0.5 - 0.3, 0, max_z + corr_w * 0.5), Vector3(max_x + corr_w * 0.5 + 0.3, lv.wall_h, max_z + corr_w * 0.5 + 0.3), 63)
	wb.box(Vector3(min_x - corr_w * 0.5 - 0.3, 0, min_z - corr_w * 0.5), Vector3(min_x - corr_w * 0.5, lv.wall_h, max_z + corr_w * 0.5 + 0.3), 63)
	wb.box(Vector3(max_x + corr_w * 0.5, 0, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5 + 0.3, lv.wall_h, max_z + corr_w * 0.5 + 0.3), 63)

	# 北舷窗观星长廊外墙（窗台 + 窗楣）
	var win_z = min_z - corr_w * 0.5
	wb.box(Vector3(min_x - corr_w * 0.5, 0, win_z - 0.2), Vector3(max_x + corr_w * 0.5, 0.9, win_z + 0.1), 63)
	wb.box(Vector3(min_x - corr_w * 0.5, lv.wall_h - 0.4, win_z - 0.2), Vector3(max_x + corr_w * 0.5, lv.wall_h, win_z + 0.1), 63)

	# 舷窗立柱与半透明玻璃面
	var b_glass = Geom.Builder.new()
	var g_mat = StandardMaterial3D.new()
	g_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g_mat.albedo_color = Color(0.12, 0.22, 0.38, 0.40)
	g_mat.roughness = 0.04
	g_mat.metallic = 0.4
	b_glass.mat = g_mat

	var step = lv.cell * 1.5
	var cur_x = min_x
	while cur_x <= max_x:
		wb.box(Vector3(cur_x - 0.25, 0.9, win_z - 0.2), Vector3(cur_x + 0.25, lv.wall_h - 0.4, win_z + 0.1), 63)
		if cur_x + step <= max_x + 0.1:
			b_glass.box(Vector3(cur_x + 0.25, 0.9, win_z - 0.05), Vector3(cur_x + step - 0.25, lv.wall_h - 0.4, win_z + 0.05))
		cur_x += step

	# 环廊内侧隔离舱壁
	var in_nz = min_z + corr_w * 0.5
	wb.box(Vector3(min_x + corr_w * 0.5, 0, in_nz), Vector3(center.x - corr_w * 0.5, lv.wall_h, in_nz + 0.3), 63)
	wb.box(Vector3(center.x + corr_w * 0.5, 0, in_nz), Vector3(max_x - corr_w * 0.5, lv.wall_h, in_nz + 0.3), 63)

	var in_sz = max_z - corr_w * 0.5
	wb.box(Vector3(min_x + corr_w * 0.5, 0, in_sz - 0.3), Vector3(center.x - corr_w * 0.5, lv.wall_h, in_sz), 63)
	wb.box(Vector3(center.x + corr_w * 0.5, 0, in_sz - 0.3), Vector3(max_x - corr_w * 0.5, lv.wall_h, in_sz), 63)

	var in_wx = min_x + corr_w * 0.5
	wb.box(Vector3(in_wx, 0, min_z + corr_w * 0.5), Vector3(in_wx + 0.3, lv.wall_h, center.z - corr_w * 0.5), 63)
	wb.box(Vector3(in_wx, 0, center.z + corr_w * 0.5), Vector3(in_wx + 0.3, lv.wall_h, max_z - corr_w * 0.5), 63)

	var in_ex = max_x - corr_w * 0.5
	wb.box(Vector3(in_ex - 0.3, 0, min_z + corr_w * 0.5), Vector3(in_ex, lv.wall_h, center.z - corr_w * 0.5), 63)
	wb.box(Vector3(in_ex - 0.3, 0, center.z + corr_w * 0.5), Vector3(in_ex, lv.wall_h, max_z - corr_w * 0.5), 63)

	lv._commit(wb, fb, cb)
	if not b_glass.is_empty():
		lv._commit_boxes(b_glass)

	# 3. 太空深空背景与 Sol + Earth + 星群
	var sol = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = 8.0
	sm.height = 16.0
	sol.mesh = sm
	var sol_mat = StandardMaterial3D.new()
	sol_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sol_mat.albedo_color = Color(1.0, 0.96, 0.85)
	sol.material_override = sol_mat
	sol.position = Vector3(center.x - 20.0, 18.0, win_z - 150.0)
	lv.add_child(sol)

	var sol_light = OmniLight3D.new()
	sol_light.light_color = Color(1.0, 0.95, 0.82)
	sol_light.light_energy = 5.0
	sol_light.omni_range = 220.0
	sol_light.position = sol.position
	lv.add_child(sol_light)

	var earth = MeshInstance3D.new()
	var em = SphereMesh.new()
	em.radius = 1.4
	em.height = 2.8
	earth.mesh = em
	var earth_mat = StandardMaterial3D.new()
	earth_mat.albedo_color = Color(0.2, 0.45, 0.88)
	earth_mat.roughness = 0.5
	earth.material_override = earth_mat
	earth.position = sol.position + Vector3(26.0, -4.0, 20.0)
	lv.add_child(earth)

	var star_mm = MultiMeshInstance3D.new()
	var star_mesh = BoxMesh.new()
	star_mesh.size = Vector3(0.5, 0.5, 0.5)
	var star_mat = StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.albedo_color = Color(0.9, 0.95, 1.0)
	star_mesh.material = star_mat
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = star_mesh
	mm.instance_count = 160
	for si in range(160):
		var ang = lv.rng.randf_range(0, TAU)
		var s_dist = lv.rng.randf_range(90.0, 180.0)
		var s_pos = center + Vector3(cos(ang) * s_dist, lv.rng.randf_range(5.0, 70.0), -absf(sin(ang)) * s_dist - 30.0)
		mm.set_instance_transform(si, Transform3D(Basis(), s_pos))
	star_mm.multimesh = mm
	lv.add_child(star_mm)

	# 4. 控制台与内部陈设
	var pb = PropBatch.new()
	var p_x = min_x + lv.cell
	while p_x < max_x - lv.cell:
		var desk_p = Vector3(p_x, 0, win_z + 1.2)
		pb.add("prop_desk_metal", desk_p, PI, true)
		pb.add("prop_office_chair", desk_p + Vector3(0, 0, 0.9), 0.0, false)
		if ModelsDB.has("user_crt"):
			lv._spawn_model("user_crt", desk_p + Vector3(0, 0.76, 0.1), false, PI)
		if ModelsDB.has("blend_stationery") and lv.rng.randf() < 0.5:
			lv._spawn_model("blend_stationery", desk_p + Vector3(0.4, 0.76, 0.0), false, lv.rng.randf_range(0, TAU))
		p_x += lv.cell * 2.5

	for rot_i in range(4):
		var ang2 = float(rot_i) * PI * 0.5
		var c_off = Vector3(cos(ang2), 0, sin(ang2)) * 3.5
		pb.add("prop_desk_metal", center + c_off, ang2 + PI, true)
		if ModelsDB.has("user_crt"):
			lv._spawn_model("user_crt", center + c_off + Vector3(0, 0.76, 0), false, ang2 + PI)

	pb.flush(lv)

	# 5. 行走点与室内灯光
	var l_step = lv.cell * 2.0
	for px in [min_x, max_x]:
		var pz = min_z
		while pz <= max_z:
			lv.walk_pts.append(Vector3(px, 1.0, pz))
			var l = lv._make_light(Vector3(px, lv.wall_h - 0.3, pz), false)
			l.light_color = lv.def.get("light_col", Color(0.85, 0.92, 1.0))
			l.light_energy = float(lv.def.get("light_e", 3.2))
			l.omni_range = lv.cell * 3.5
			pz += l_step
	for pz in [min_z, max_z]:
		var px = min_x + l_step
		while px < max_x:
			lv.walk_pts.append(Vector3(px, 1.0, pz))
			var l = lv._make_light(Vector3(px, lv.wall_h - 0.3, pz), false)
			l.light_color = lv.def.get("light_col", Color(0.85, 0.92, 1.0))
			l.light_energy = float(lv.def.get("light_e", 3.2))
			l.omni_range = lv.cell * 3.5
			px += l_step
	# 交叉连廊与中心舱灯光
	for pz in [min_z + l_step, min_z + l_step * 2.0, max_z - l_step * 2.0, max_z - l_step]:
		var l_conn = lv._make_light(Vector3(center.x, lv.wall_h - 0.3, pz), false)
		l_conn.light_color = lv.def.get("light_col", Color(0.85, 0.92, 1.0))
		l_conn.light_energy = float(lv.def.get("light_e", 3.0))
		l_conn.omni_range = lv.cell * 3.0
	var l_ctr = lv._make_light(Vector3(center.x, lv.wall_h - 0.3, center.z), false)
	l_ctr.light_color = lv.def.get("light_col", Color(0.85, 0.92, 1.0))
	l_ctr.light_energy = float(lv.def.get("light_e", 3.6))
	l_ctr.omni_range = hub_r * 1.5
	lv.walk_pts.append(Vector3(center.x, 1.0, center.z))

	var step_w = lv.cell * 2.0
	var wx = min_x
	while wx <= max_x:
		lv.walk_pts.append(Vector3(wx, 1.0, min_z))
		wx += step_w

	lv.spawn_cell = Vector3(center.x, 0, min_z + 1.8)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

static func _gen_snack(lv) -> void:
	lv._init_grid_open()
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	var center = Vector3(tw * 0.5, 0, th * 0.5)

	var fb = lv._b("floor")
	var cb = lv._b("ceil")
	var wb = lv._b("wall")

	# 1. 地面与吊顶
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	cb.box(Vector3(-1, lv.wall_h, -1), Vector3(tw + 1, lv.wall_h + 0.6, th + 1), 8 | 4)

	# 外周大墙
	wb.box(Vector3(-0.3, 0, -0.3), Vector3(tw + 0.3, lv.wall_h, 0.0), 63)
	wb.box(Vector3(-0.3, 0, th), Vector3(tw + 0.3, lv.wall_h, th + 0.3), 63)
	wb.box(Vector3(-0.3, 0, -0.3), Vector3(0.0, lv.wall_h, th + 0.3), 63)
	wb.box(Vector3(tw, 0, -0.3), Vector3(tw + 0.3, lv.wall_h, th + 0.3), 63)

	# 2. 档口结构构建：
	# 4个象限各分布 2 个小吃/酒馆档口
	# 现代档口台面材质 + 1600年代酒馆木质材质
	var b_counter = Geom.Builder.new()
	b_counter.mat = Geom.plain_material("stall_counter", Color(0.82, 0.78, 0.70), 0.3, 0.2)
	var b_wood_stall = Geom.Builder.new()
	b_wood_stall.mat = lv._pbr("wood", 1.5, Color(0.42, 0.28, 0.18))
	var b_navy_chair = Geom.Builder.new()
	b_navy_chair.mat = Geom.plain_material("navy_chair", Color(0.12, 0.20, 0.44), 0.5, 0.1)
	var b_table = Geom.Builder.new()
	b_table.mat = Geom.plain_material("mall_table", Color(0.90, 0.88, 0.82), 0.4, 0.0)

	# 霓虹招牌颜色池
	var neon_colors: Array[Color] = [
		Color(1.0, 0.25, 0.65), # 霓虹粉
		Color(0.20, 0.80, 1.0),  # 霓虹青
		Color(1.0, 0.65, 0.15), # 暖橙
		Color(0.35, 1.0, 0.45), # 苹果绿
	]

	# 规划中央美食广场长廊（宽度约 3 cell = 13.5m）
	var aw_min_x = center.x - lv.cell * 1.5
	var aw_max_x = center.x + lv.cell * 1.5
	var aw_min_z = center.z - lv.cell * 1.5
	var aw_max_z = center.z + lv.cell * 1.5

	# 规划 4 个档口群（左上、右上、左下、右下）
	# 每个群落包含一间快餐档口与一间1600年代酒馆风格档口
	var quad_bounds = [
		Rect2(lv.cell * 1.0, lv.cell * 1.0, aw_min_x - lv.cell * 1.5, aw_min_z - lv.cell * 1.5),
		Rect2(aw_max_x + lv.cell * 0.5, lv.cell * 1.0, tw - aw_max_x - lv.cell * 1.5, aw_min_z - lv.cell * 1.5),
		Rect2(lv.cell * 1.0, aw_max_z + lv.cell * 0.5, aw_min_x - lv.cell * 1.5, th - aw_max_z - lv.cell * 1.5),
		Rect2(aw_max_x + lv.cell * 0.5, aw_max_z + lv.cell * 0.5, tw - aw_max_x - lv.cell * 1.5, th - aw_max_z - lv.cell * 1.5),
	]

	var stall_idx = 0
	for q in quad_bounds:
		var q_min_x: float = q.position.x
		var q_min_z: float = q.position.y
		var q_w: float = q.size.x
		var q_h: float = q.size.y
		var is_tavern = (stall_idx % 2 == 1)

		# 隔墙：将象限分成两间串联餐厅（带互通后门）
		var mid_x = q_min_x + q_w * 0.5
		# 象限外周墙
		wb.box(Vector3(q_min_x, 0, q_min_z), Vector3(q_min_x + 0.3, lv.wall_h, q_min_z + q_h), 63)
		# 象限中隔墙（中间留 1.6m 互通门：餐厅出口通向另一个餐厅）
		wb.box(Vector3(mid_x - 0.15, 0, q_min_z), Vector3(mid_x + 0.15, lv.wall_h, q_min_z + q_h * 0.35), 63)
		wb.box(Vector3(mid_x - 0.15, 0, q_min_z + q_h * 0.65), Vector3(mid_x + 0.15, lv.wall_h, q_min_z + q_h), 63)

		# 两个档口前台柜台与招牌
		for sub_i in range(2):
			var s_x0 = q_min_x if sub_i == 0 else mid_x
			var s_x1 = mid_x if sub_i == 0 else q_min_x + q_w
			var front_z = q_min_z + q_h # 朝向美食广场大道
			if q_min_z > center.z:
				front_z = q_min_z # 下半区朝北

			# 柜台（高 1.05m，留 1.2m 出入通道）
			var c_w = (s_x1 - s_x0) * 0.65
			b_counter.box(Vector3(s_x0 + 0.3, 0, front_z - 0.4), Vector3(s_x0 + 0.3 + c_w, 1.05, front_z + 0.2))

			# 档口上方发光霓虹招牌
			var sign_col: Color = neon_colors[stall_idx % neon_colors.size()]
			var sign_mi = MeshInstance3D.new()
			var sign_box = BoxMesh.new()
			sign_box.size = Vector3(c_w, 0.65, 0.25)
			var sign_mat = StandardMaterial3D.new()
			sign_mat.albedo_color = sign_col
			sign_mat.emission_enabled = true
			sign_mat.emission = sign_col
			sign_mat.emission_energy_multiplier = 1.6
			sign_mi.mesh = sign_box
			sign_mi.material_override = sign_mat
			sign_mi.position = Vector3(s_x0 + 0.3 + c_w * 0.5, lv.wall_h - 0.55, front_z)
			lv.add_child(sign_mi)

			# 霓虹招牌柔和点光源
			var sl = OmniLight3D.new()
			sl.light_color = sign_col
			sl.light_energy = 1.4
			sl.omni_range = 5.0
			sl.position = sign_mi.position + Vector3(0, -0.4, 0.4 if front_z < center.z else -0.4)
			lv.add_child(sl)

			# 档口内部行走点
			lv.walk_pts.append(Vector3((s_x0 + s_x1) * 0.5, 1.0, (q_min_z + q_min_z + q_h) * 0.5))

			stall_idx += 1

	# 3. 美食广场中央大道：成排摆满餐桌椅与就餐区
	# 桌子用 Poly Haven 的六人餐桌（实测 2.256x0.877x1.390，缩放 0.855 后 1.93x0.75x1.19）。
	# 椅子用塑料独脚椅（实测 0.642x0.880x0.628，缩放 0.909 后 0.58x0.80x0.57）——
	# 美食广场本来就是这种椅子，而且它只有 3356 面，40 把也才 13 万面。
	# 木餐椅（prop_dining_chair）2.2 万面一把，40 把就是 88 万面，这个场合不值。
	var tbl_w = 1.8
	var tbl_d = 1.0
	var tbl_h = 0.76
	var snack_pb = PropBatch.new()
	var tbl_model := "prop_dining_table" if ModelsDB.has("prop_dining_table") else ""
	var chair_model := "plastic_chair" if ModelsDB.has("plastic_chair") else ""
	# 椅子到桌心的距离：桌深一半 + 0.38 米（刚好让椅面探到桌沿下）
	var chair_off := 0.38 + (ModelsDB.get_aabb(tbl_model).size.z * 0.5 if tbl_model != "" else 0.5)

	# 沿中央大道放置餐桌椅组
	for row in range(5):
		var tz = center.z - lv.cell * 3.0 + float(row) * (lv.cell * 1.5)
		for col in [-1, 1]:
			var tx = center.x + float(col) * (lv.cell * 1.1)
			if tbl_model != "":
				snack_pb.add(tbl_model, Vector3(tx, 0, tz), 0.0, true)
			else:
				# 没有模型才走方块：餐桌面与桌腿
				b_table.box(Vector3(tx - tbl_w*0.5, tbl_h - 0.05, tz - tbl_d*0.5), Vector3(tx + tbl_w*0.5, tbl_h, tz + tbl_d*0.5))
				b_table.box(Vector3(tx - tbl_w*0.4, 0, tz - 0.05), Vector3(tx - tbl_w*0.4 + 0.1, tbl_h - 0.05, tz + 0.05))
				b_table.box(Vector3(tx + tbl_w*0.4 - 0.1, 0, tz - 0.05), Vector3(tx + tbl_w*0.4, tbl_h - 0.05, tz + 0.05))

			# 两侧各两把椅子（模型默认朝 +Z，靠 -Z 那侧朝桌子、靠 +Z 那侧转 180°）
			for side_z in [-1.0, 1.0]:
				for off_x in [-0.55, 0.55]:
					var cx: float = tx + float(off_x)
					var cz: float = tz + float(side_z) * chair_off
					if chair_model != "":
						snack_pb.add(chair_model, Vector3(cx, 0, cz), 0.0 if side_z < 0.0 else PI, true)
						continue
					# 没有模型才走方块：椅座、椅背、椅腿
					b_navy_chair.box(Vector3(cx - 0.22, 0.42, cz - 0.22), Vector3(cx + 0.22, 0.47, cz + 0.22))
					var back_z: float = cz + float(side_z) * 0.20
					b_navy_chair.box(Vector3(cx - 0.22, 0.47, back_z - 0.05), Vector3(cx + 0.22, 0.84, back_z + 0.05))
					b_navy_chair.box(Vector3(cx - 0.20, 0, cz - 0.20), Vector3(cx - 0.16, 0.42, cz - 0.16))
					b_navy_chair.box(Vector3(cx + 0.16, 0, cz + 0.16), Vector3(cx + 0.20, 0.42, cz + 0.20))
	snack_pb.flush(lv)

	lv._commit(wb, fb, cb)
	lv._commit_boxes(b_counter)
	lv._commit_boxes(b_table)
	lv._commit_boxes(b_navy_chair)

	# 4. 丰富的小吃店与古代酒馆道具
	var pb = PropBatch.new()
	# 酒馆区加木桶和木箱
	if ModelsDB.has("prop_barrel"):
		pb.add("prop_barrel", Vector3(lv.cell * 2.5, 0, lv.cell * 2.5), 0.0, true)
		pb.add("prop_barrel", Vector3(lv.cell * 2.9, 0, lv.cell * 2.2), 0.5, true)
		pb.add("prop_barrel", Vector3(tw - lv.cell * 2.5, 0, th - lv.cell * 2.5), 0.0, true)
	if ModelsDB.has("prop_crate_wood"):
		pb.add("prop_crate_wood", Vector3(lv.cell * 3.5, 0, lv.cell * 2.5), 0.2, true)
		pb.add("prop_crate_wood", Vector3(tw - lv.cell * 3.5, 0, th - lv.cell * 2.5), 0.7, true)
	if ModelsDB.has("trashcan"):
		pb.add("trashcan", center + Vector3(lv.cell * 2.0, 0, -lv.cell * 2.0), 0.0, true)
		pb.add("trashcan", center + Vector3(-lv.cell * 2.0, 0, lv.cell * 2.0), 0.0, true)
	pb.flush(lv)

	# 5. 商场漫射照明与中心通道行走点
	for ix in range(3, lv.W - 3, 3):
		for jz in range(3, lv.H - 3, 3):
			var cp = lv._cell(ix, jz)
			lv.walk_pts.append(cp + Vector3(0, 1.0, 0))
			var l = lv._make_light(cp + Vector3(0, lv.wall_h - 0.3, 0), false)
			l.light_color = Color(1.0, 0.95, 0.88)
			l.light_energy = 2.6
			l.omni_range = 8.5

	lv.spawn_cell = center + Vector3(0, 0, lv.cell * 1.5)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)

static func _gen_ballpit(lv) -> void:
	lv._init_grid_open()
	var tw = lv.W * lv.cell
	var th = lv.H * lv.cell
	var center = Vector3(tw * 0.5, 0, th * 0.5)

	var fb = lv._b("floor")
	var cb = lv._b("ceil")
	var wb = lv._b("wall")

	var plat_w = lv.cell * 2.0
	var pit_min_x = plat_w
	var pit_max_x = tw - plat_w
	var pit_min_z = plat_w
	var pit_max_z = th - plat_w

	fb.box(Vector3(-1, 0, -1), Vector3(tw + 1, 1.2, plat_w), 4 | 8)
	fb.box(Vector3(-1, 0, th - plat_w), Vector3(tw + 1, 1.2, th + 1), 4 | 8)
	fb.box(Vector3(-1, 0, -1), Vector3(plat_w, 1.2, th + 1), 4 | 8)
	fb.box(Vector3(tw - plat_w, 0, -1), Vector3(tw + 1, 1.2, th + 1), 4 | 8)
	cb.box(Vector3(-1, lv.wall_h, -1), Vector3(tw + 1, lv.wall_h + 0.6, th + 1), 8 | 4)

	fb.box(Vector3(pit_min_x, -2.0, pit_min_z), Vector3(pit_max_x, -1.2, pit_max_z), 4 | 8)

	wb.box(Vector3(pit_min_x - 0.2, -1.2, pit_min_z - 0.2), Vector3(pit_max_x + 0.2, 1.25, pit_min_z), 63)
	wb.box(Vector3(pit_min_x - 0.2, -1.2, pit_max_z), Vector3(pit_max_x + 0.2, 1.25, pit_max_z + 0.2), 63)
	wb.box(Vector3(pit_min_x - 0.2, -1.2, pit_min_z - 0.2), Vector3(pit_min_x, 1.25, pit_max_z + 0.2), 63)
	wb.box(Vector3(pit_max_x, -1.2, pit_min_z - 0.2), Vector3(pit_max_x + 0.2, 1.25, pit_max_z + 0.2), 63)

	wb.box(Vector3(-0.3, 0, -0.3), Vector3(tw + 0.3, lv.wall_h, 0.0), 63)
	wb.box(Vector3(-0.3, 0, th), Vector3(tw + 0.3, lv.wall_h, th + 0.3), 63)
	wb.box(Vector3(-0.3, 0, -0.3), Vector3(0.0, lv.wall_h, th + 0.3), 63)
	wb.box(Vector3(tw, 0, -0.3), Vector3(tw + 0.3, lv.wall_h, th + 0.3), 63)

	lv._commit(wb, fb, cb)

	var ball_colors: Array[Color] = [
		Color(0.95, 0.18, 0.18),
		Color(0.20, 0.45, 0.95),
		Color(0.98, 0.85, 0.15),
		Color(0.18, 0.85, 0.35),
		Color(0.95, 0.55, 0.15),
		Color(0.85, 0.25, 0.85),
	]
	var mmi = MultiMeshInstance3D.new()
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var s_mesh = SphereMesh.new()
	s_mesh.radius = 0.26
	s_mesh.height = 0.52
	s_mesh.radial_segments = 10
	s_mesh.rings = 6
	var b_mat = StandardMaterial3D.new()
	b_mat.vertex_color_use_as_albedo = true
	b_mat.roughness = 0.25
	b_mat.metallic = 0.1
	s_mesh.material = b_mat
	mm.mesh = s_mesh

	var num_balls = 960
	mm.instance_count = num_balls
	var span_x = pit_max_x - pit_min_x - 1.0

	for bi in range(num_balls):
		var rx = lv.rng.randf_range(pit_min_x + 0.5, pit_max_x - 0.5)
		var rz = lv.rng.randf_range(pit_min_z + 0.5, pit_max_z - 0.5)
		var dist_to_center = Vector2(rx - center.x, rz - center.z).length()
		var sink_depth = -0.2 - (1.0 - clampf(dist_to_center / (span_x * 0.5), 0.0, 1.0)) * 0.85
		var by = sink_depth + lv.rng.randf_range(-0.15, 0.25)
		var t = Transform3D(Basis(), Vector3(rx, by, rz))
		mm.set_instance_transform(bi, t)
		mm.set_instance_color(bi, ball_colors[lv.rng.randi() % ball_colors.size()])

	mmi.multimesh = mm
	lv.add_child(mmi)

	var b_flesh = Geom.Builder.new()
	var f_mat = StandardMaterial3D.new()
	f_mat.albedo_color = Color(0.35, 0.12, 0.18)
	f_mat.roughness = 0.7
	f_mat.metallic = 0.15
	b_flesh.mat = f_mat

	for ti in range(7):
		var t_pos = center + Vector3(lv.rng.randf_range(-6.0, 6.0), -1.2, lv.rng.randf_range(-6.0, 6.0))
		var stalk_h = lv.rng.randf_range(1.6, 2.8)
		b_flesh.box(t_pos + Vector3(-0.25, 0, -0.25), t_pos + Vector3(0.25, stalk_h, 0.25))
		for ci in range(4):
			var cy = 0.6 + float(ci) * 0.5
			var c_dir = Vector3(cos(float(ci) * 1.5), 0.2, sin(float(ci) * 1.5)) * 0.45
			b_flesh.box(t_pos + Vector3(0, cy, 0), t_pos + Vector3(0, cy, 0) + c_dir + Vector3(0.06, 0.06, 0.06))
	lv._commit_boxes(b_flesh)

	var pb = PropBatch.new()
	if ModelsDB.has("traffic_cone"):
		pb.add("traffic_cone", Vector3(plat_w * 0.6, 1.2, plat_w * 0.6), 0.0, true)
		pb.add("traffic_cone", Vector3(tw - plat_w * 0.6, 1.2, plat_w * 0.6), 0.0, true)
	if ModelsDB.has("box"):
		pb.add("box", Vector3(tw - plat_w * 0.5, 1.2, th - plat_w * 0.5), 0.3, true)
	pb.flush(lv)

	var hazard = Node.new()
	hazard.name = "BallpitHazardTracker"
	var h_script = GDScript.new()
	h_script.source_code = """extends Node
var _timer = 0.0
var _parent: Node3D

func _ready() -> void:
	_parent = get_parent() as Node3D

func _process(delta: float) -> void:
	var p = _parent.get_node_or_null("/root/Player")
	if p == null:
		var pg = get_tree().get_nodes_in_group("player")
	if p == null or not (p is CharacterBody3D):
		return
	var pp: Vector3 = p.global_position
	if pp.y < 0.8:
		p.velocity.x *= 0.88
		p.velocity.z *= 0.88
		_timer += delta
		if _timer > 16.0:
			_timer = randf_range(0.0, 4.0)
			var a: Node = get_node_or_null("/root/Audio")
			if a != null and a.has_method("play_world"):
				a.call("play_world", "impact/soft_1", pp)
			p.velocity.y -= 1.8
"""
	h_script.reload()
	hazard.set_script(h_script)
	lv.add_child(hazard)

	for x in range(2, lv.W - 2, 4):
		lv.walk_pts.append(Vector3(float(x) * lv.cell, 1.8, plat_w * 0.5))
		lv.walk_pts.append(Vector3(float(x) * lv.cell, 1.8, th - plat_w * 0.5))
	for z in range(2, lv.H - 2, 4):
		lv.walk_pts.append(Vector3(plat_w * 0.5, 1.8, float(z) * lv.cell))
		lv.walk_pts.append(Vector3(tw - plat_w * 0.5, 1.8, float(z) * lv.cell))
	lv.walk_pts.append(center + Vector3(0, 0.4, 0))
	lv.walk_pts.append(center + Vector3(4.0, 0.4, 4.0))
	lv.walk_pts.append(center + Vector3(-4.0, 0.4, -4.0))

	for ix in range(2, lv.W - 2, 4):
		for jz in range(2, lv.H - 2, 4):
			var cp = lv._cell(ix, jz)
			var l = lv._make_light(cp + Vector3(0, lv.wall_h - 0.4, 0), false)
			l.light_color = lv.def.get("light_col", Color(0.90, 0.82, 1.0))
			l.light_energy = float(lv.def.get("light_e", 3.4))
			l.omni_range = 16.0

	lv.spawn_cell = Vector3(plat_w * 0.7, 1.2, plat_w * 0.7)
	lv.player_spawn = lv.spawn_cell + Vector3(0, 0.2, 0)
