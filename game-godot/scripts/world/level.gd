extends Node3D
## 关卡：生成几何 / 灯光 / 出口与通道 / 基地 / 实体 / 切出点 / 战利品 / 行进式出口。
## 按 levels_db 的定义忠实于 Wiki：Wiki 说有的才出现。

const EntityScene := preload("res://scripts/entities/entity.gd")
const NoclipScript := preload("res://scripts/world/noclip.gd")

var def := {}
var rng := RandomNumberGenerator.new()
var grid := []            # [i][j] 是否可走
var W := 0
var H := 0
var cell := 4.0
var wall_h := 2.8
var builder := "maze"

var walk_pts: Array = []
var light_pts: Array = []
var flickers: Array = []
var safe_pts: Array = []     # Level ! 灯下安全点
var water_cells: Array = []  # 浅水洄区
var spawn_cell := Vector3.ZERO
var player_spawn := Vector3.ZERO
var main_axis := Vector3.RIGHT

var entities: Array = []
var entity_timer := 4.0
var loot_timer := 6.0
var tear_timer := 8.0
var loot_uid := 1
var net_timer := 0.0
var tear_uid := 1

var base_rooms: Array = []
var noclip_mgr
var travel_done := false
var travel_progress := 0.0
var travel_last_pos := Vector3.INF

var day_timer := 0.0
var is_night := false
var horde_cd := 0.0
var hole_cd := 20.0
var hub_hole: Node3D = null

var env_node: WorldEnvironment
var env: Environment

var cell_walls := {}  # "i,j,dir" -> true 有墙

signal tear_spawned(pos, normal, target, life, surface)

func setup(def_in: Dictionary, seed_in: int) -> void:
	def = def_in
	add_to_group("level")
	rng.seed = seed_in + hash(str(def.get("id", "")))
	W = int(def.get("size", [20, 20])[0])
	H = int(def.get("size", [20, 20])[1])
	cell = float(def.get("cell", 4.0))
	wall_h = float(def.get("wall_h", 2.8))
	builder = str(def.get("builder", "maze"))

	_make_env()
	match builder:
		"maze", "garage", "dark", "water":
			_gen_maze()
		"city", "suburb", "toon":
			_gen_city()
		"field":
			_gen_field()
		"corridor":
			_gen_corridor()
		"hub":
			_gen_hub()
		"fun":
			_gen_maze()
			_decorate_fun()
		_:
			_gen_maze()

	set_meta("walk_points", walk_pts)
	set_meta("light_points", light_pts)
	set_meta("is_night", false)

	# 水
	if float(def.get("water_h", 0.0)) > 0.0:
		_make_water(float(def.get("water_h", 0.0)))

	# 出入口与基地
	_place_exits()
	if base_rooms.is_empty() and not def.get("bases", []).is_empty():
		for b in def.get("bases", []):
			base_rooms.append({"base": b, "cell": _random_walk_far(10.0)})
	_place_bases()
	_place_props_special()

	# 切出点系统
	noclip_mgr = Node3D.new()
	noclip_mgr.set_script(NoclipScript)
	noclip_mgr.setup(self, def, rng)
	add_child(noclip_mgr)
	if Net.connected:
		tear_spawned.connect(_on_tear_spawned)

	player_spawn = spawn_cell + Vector3(0, 0.1, 0)
	Game.entry_pos = player_spawn

# ------------------------------------------------------------------ 环境

func _make_env() -> void:
	env_node = WorldEnvironment.new()
	env = Environment.new()
	env_node.environment = env
	add_child(env_node)
	var fogc: Color = def.get("fog", Color(0.2, 0.2, 0.2))
	var outdoor: bool = def.get("outdoor", false)
	if outdoor:
		var sky := Sky.new()
		var sm := ProceduralSkyMaterial.new()
		match builder:
			"field":
				sm.sky_top_color = Color(0.62, 0.66, 0.70)
				sm.sky_horizon_color = Color(0.80, 0.80, 0.78)
				sm.ground_bottom_color = Color(0.55, 0.50, 0.40)
				sm.ground_horizon_color = Color(0.75, 0.72, 0.65)
			"city":
				sm.sky_top_color = Color(0.05, 0.07, 0.12)
				sm.sky_horizon_color = Color(0.16, 0.20, 0.30)
			"suburb":
				sm.sky_top_color = Color(0.015, 0.02, 0.035)
				sm.sky_horizon_color = Color(0.06, 0.07, 0.11)
			"toon":
				sm.sky_top_color = Color(0.55, 0.5, 0.38)
				sm.sky_horizon_color = Color(0.78, 0.72, 0.55)
		sky.sky_material = sm
		env.background_mode = Environment.BG_SKY
		env.sky = sky
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = fogc
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = fogc.lightened(0.25)
	env.ambient_light_energy = float(def.get("ambient", 0.3))
	env.fog_enabled = true
	env.fog_light_color = fogc
	env.fog_light_energy = 0.8
	env.fog_density = clampf(float(def.get("fog_d", 0.03)), 0.0, 0.35)
	env.fog_sky_affect = 0.0 if outdoor else 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.05
	env.tonemap_mode = Environment.TONE_MAP_FILMIC
	env.adjustment_enabled = true
	env.adjustment_brightness = Settings.gamma_to_brightness()
	env.adjustment_saturation = 1.0
	if def.get("toon", false):
		env.adjustment_saturation = 0.62
		env.adjustment_contrast = 1.18
	Settings.changed.connect(func(k):
		if k == "gamma":
			env.adjustment_brightness = Settings.gamma_to_brightness())

	if outdoor:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-55, 30, 0)
		match builder:
			"field":
				sun.light_energy = 0.8
				sun.light_color = Color(0.95, 0.94, 0.88)
				sun.shadow_enabled = Settings.shadows
			"city":
				sun.light_energy = 0.25
				sun.light_color = Color(0.5, 0.6, 0.8)
			"suburb":
				sun.light_energy = 0.06
				sun.light_color = Color(0.4, 0.5, 0.75)
			"toon":
				sun.light_energy = 0.9
				sun.light_color = Color(1.0, 0.9, 0.7)
		sun.name = "SunLight"
		add_child(sun)

# ------------------------------------------------------------------ 迷宫类

func _cell(i: int, j: int) -> Vector3:
	return Vector3((i + 0.5) * cell, 0, (j + 0.5) * cell)

func _gen_maze() -> void:
	# Prim 生成 + 按密度拆墙成环
	grid.clear()
	for i in range(W):
		grid.append([])
		for j in range(H):
			grid[i].append(false)
	var start_i := W / 2
	var start_j := H / 2
	grid[start_i][start_j] = true
	var frontier := []
	_add_frontier(start_i, start_j, frontier)
	while not frontier.is_empty():
		var f = frontier[rng.randi() % frontier.size()]
		frontier.erase(f)
		var fi: int = f[0]; var fj: int = f[1]
		if grid[fi][fj]:
			continue
		grid[fi][fj] = true
		# 打通到已访问邻居
		var nb := _visited_neighbors(fi, fj)
		if not nb.is_empty():
			var pick = nb[rng.randi() % nb.size()]
			_set_wall(fi, fj, pick[0], pick[1], false)
		_add_frontier(fi, fj, frontier)
	# 额外拆墙（环）
	var density := float(def.get("density", 0.4))
	for i in range(W):
		for j in range(H):
			for d in [[1, 0], [0, 1]]:
				var ni := i + d[0]; var nj := j + d[1]
				if ni >= W or nj >= H:
					continue
				if rng.randf() < density * 0.55:
					_set_wall(i, j, ni, nj, false)
	# 补出可走集合与墙
	_rebuild_walls()

	# 基地要在几何前先开孔（Gen_maze 里先记录，主流程 _place_bases 再装饰）
	_carve_base_rooms()

	# 网格 → 几何与点位
	var wall_builder := _b("wall")
	var floor_builder := _b("floor")
	var ceil_builder := _b("ceil")
	for i in range(W):
		for j in range(H):
			var c := _cell(i, j)
			if grid[i][j]:
				walk_pts.append(c + Vector3(0, 1.0, 0))
			# 四面墙（只生成一侧避免重复）
			if _wall_between(i, j, i - 1, j):
				if j == 0 or not _wall_between(i, j - 1, i - 1, j - 1):
					pass
				wall_builder.box(Vector3(c.x - cell/2 - 0.15, 0, c.z - cell/2 - 0.15),
					Vector3(c.x - cell/2 + 0.15, wall_h, c.z + cell/2 + 0.15))
			if _wall_between(i, j, i, j - 1):
				wall_builder.box(Vector3(c.x - cell/2 - 0.15, 0, c.z - cell/2 - 0.15),
					Vector3(c.x + cell/2 + 0.15, wall_h, c.z - cell/2 + 0.15))
			if i == W - 1 and _wall_between(i, j, i + 1, j):
				wall_builder.box(Vector3(c.x + cell/2 - 0.15, 0, c.z - cell/2 - 0.15),
					Vector3(c.x + cell/2 + 0.15, wall_h, c.z + cell/2 + 0.15))
			if j == H - 1 and _wall_between(i, j, i, j + 1):
				wall_builder.box(Vector3(c.x - cell/2 - 0.15, 0, c.z + cell/2 - 0.15),
					Vector3(c.x + cell/2 + 0.15, wall_h, c.z + cell/2 + 0.15))
			# 灯光
			var lc := float(def.get("light_chance", 0.3))
			if grid[i][j] and rng.randf() < lc:
				_make_light(c + Vector3(0, wall_h - 0.35, 0), false)
	# 地板/天花整面
	var tw := W * cell; var th := H * cell
	floor_builder.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	if not def.get("no_ceil", false):
		ceil_builder.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.6, th + 1), 8 | 4)
	_commit(wall_builder, floor_builder, ceil_builder)

	# 仓库柱（garage）
	if builder == "garage":
		_columns()
	# 管道（L1/L2 头顶）
	if str(def.get("id", "")) in ["L1", "L2"]:
		_pipes()
	# 装饰
	match str(def.get("id", "")):
		"L0":
			_wallpaper_trim(Color(0.72, 0.62, 0.40))
		"L3":
			_server_racks()
		"L4":
			_office_deco()
		"L5":
			_hotel_deco()
		"L10":
			pass
	# 出生点：中心格
	spawn_cell = _cell(start_i, start_j)
	main_axis = Vector3.RIGHT

func _b(role: String) -> Geom.Builder:
	var b := Geom.Builder.new()
	b.use_col = true
	b.vert_hash = 0.12
	b.uv_scale = 0.4
	var id := str(def.get("id", "?"))
	match role:
		"wall":
			b.mat = Geom.make_material(id + ":wall", def.get("col_wall", Color(0.7, 0.7, 0.6)),
				_wall_pattern(), rng.randi(), 0.95, 2.6)
		"floor":
			b.mat = Geom.make_material(id + ":floor", def.get("col_floor", Color(0.5, 0.5, 0.45)),
				_floor_pattern(), rng.randi(), 0.98, 2.2)
		"ceil":
			b.mat = Geom.make_material(id + ":ceil", def.get("col_ceil", Color(0.8, 0.8, 0.7)),
				"noise", rng.randi(), 0.96, 2.6)
		_:
			b.mat = Geom.plain_material("x", Color(0.5, 0.5, 0.5))
	return b

func _wall_pattern() -> String:
	match str(def.get("id", "")):
		"L0": return "stripes"
		"L2", "L3": return "brick"
		"L4", "L5": return "stripes"
		"L37": return "tile"
		_: return "noise"

func _floor_pattern() -> String:
	match str(def.get("id", "")):
		"L0", "L5", "LFUN": return "carpet"
		"L37": return "tile"
		"L4": return "carpet"
		_: return "noise"

func _commit(wb: Geom.Builder, fb: Geom.Builder, cb: Geom.Builder) -> void:
	for b in [fb, cb, wb]:
		if b.is_empty():
			continue
		var mi := b.build(b.mat)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
		var body := Geom.add_collision(mi)
		mi.add_child(body)

func _wall_between(i1: int, j1: int, i2: int, j2: int) -> bool:
	if i2 < 0 or j2 < 0 or i2 >= W or j2 >= H:
		return true
	if not grid[i1][j1] or not grid[i2][j2]:
		return true
	return cell_walls.get(_wk(i1, j1, i2, j2), true)

func _wk(i1, j1, i2, j2) -> String:
	if i1 * 1000 + j1 < i2 * 1000 + j2:
		return str(i1) + "," + str(j1) + "-" + str(i2) + "," + str(j2)
	return str(i2) + "," + str(j2) + "-" + str(i1) + "," + str(j1)

func _set_wall(i1, j1, i2, j2, v: bool) -> void:
	cell_walls[_wk(i1, j1, i2, j2)] = v

func _add_frontier(i: int, j: int, frontier: Array) -> void:
	for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
		var ni := i + d[0]; var nj := j + d[1]
		if ni >= 0 and nj >= 0 and ni < W and nj < H and not grid[ni][nj]:
			frontier.append([ni, nj])

func _visited_neighbors(i: int, j: int) -> Array:
	var out := []
	for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
		var ni := i + d[0]; var nj := j + d[1]
		if ni >= 0 and nj >= 0 and ni < W and nj < H and grid[ni][nj]:
			out.append([ni, nj])
	return out

func _rebuild_walls() -> void:
	for i in range(W):
		for j in range(H):
			if not grid[i][j]:
				continue
			for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
				var ni := i + d[0]; var nj := j + d[1]
				if ni < 0 or nj < 0 or ni >= W or nj >= H or not grid[ni][nj]:
					_set_wall(i, j, ni, nj, true)
				elif not cell_walls.has(_wk(i, j, ni, nj)):
					_set_wall(i, j, ni, nj, true)

func _carve_base_rooms() -> void:
	# 给每个基地开 3x3 的房间
	base_rooms.clear()
	for b in def.get("bases", []):
		var ci := 2 + rng.randi() % max(1, W - 5)
		var cj := 2 + rng.randi() % max(1, H - 5)
		for di in range(-1, 2):
			for dj in range(-1, 2):
				grid[ci + di][cj + dj] = true
		for di in range(-1, 2):
			for dj in range(-1, 2):
				for d in [[1, 0], [0, 1]]:
					var ni2 := ci + di + d[0]; var nj2 := cj + dj + d[1]
					if absf(float(di + d[0])) <= 1 and absf(float(dj + d[1])) <= 1:
						_set_wall(ci + di, cj + dj, ni2, nj2, false)
		# 连通到外界：朝随机边开一门
		var dirs := [[2, 0], [-2, 0], [0, 2], [0, -2]]
		var pick = dirs[rng.randi() % dirs.size()]
		if ci + pick[0] >= 0 and cj + pick[1] >= 0 and ci + pick[0] < W and cj + pick[1] < H:
			grid[ci + pick[0]][cj + pick[1]] = true
			_set_wall(ci + sign(pick[0]), cj + sign(pick[1]), ci + pick[0], cj + pick[1], false)
		# 存下基地房间中心（本局记录，不污染数据库）
		base_rooms.append({"base": b, "cell": _cell(ci, cj)})
	_rebuild_walls()

func _make_light(pos: Vector3, strong_safe := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = def.get("light_col", Color(1, 0.95, 0.8))
	l.light_energy = float(def.get("light_e", 2.0)) * (1.6 if strong_safe else 1.0)
	l.omni_range = cell * (2.2 if not strong_safe else 2.6)
	l.omni_attenuation = 0.9
	l.position = pos
	add_child(l)
	light_pts.append(pos)
	lights_all.append(l)
	if strong_safe:
		safe_pts.append(pos)
	# 天花板灯片
	var pan := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(minf(cell * 0.5, 1.6), 0.06, minf(cell * 0.28, 0.8))
	pan.mesh = bm
	var em := StandardMaterial3D.new()
	em.albedo_color = def.get("light_col", Color(1, 0.95, 0.8))
	em.emission_enabled = true
	em.emission = def.get("light_col", Color(1, 0.95, 0.8))
	em.emission_energy_multiplier = 2.2
	pan.material_override = em
	pan.position = pos + Vector3(0, 0.18, 0)
	add_child(pan)
	if float(def.get("flicker", 0.0)) > 0.0:
		flickers.append({"l": l, "base": l.light_energy, "seed": rng.randf() * 100.0})
	return l

func _columns() -> void:
	var b := _b("wall")
	for i in range(1, W, 4):
		for j in range(1, H, 4):
			var c := _cell(i, j)
			if not grid[i][j]:
				continue
			b.box(Vector3(c.x - 0.5, 0, c.z - 0.5), Vector3(c.x + 0.5, wall_h, c.z + 0.5))
			# 停车线
	for k in range(0, W, 2):
		pass
	if not b.is_empty():
		var mi := b.build(b.mat)
		add_child(mi)
		mi.add_child(Geom.add_collision(mi))
		# 车辆
		for n2 in range(W * H / 30):
			var c2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
			var car := Props.container("car", ["cloth", "alcohol", "glowstick", "ration", "lighter"])
			car.position = c2 + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
			car.rotation.y = rng.randf() * PI
			add_child(car)

func _pipes() -> void:
	var b := Geom.Builder.new()
	b.use_col = false
	b.mat = Geom.plain_material("pipes", Color(0.35, 0.3, 0.28), 0.6)
	var step := max(2, int(cell))
	var x := 2.0
	while x < W * cell - 2:
		var z := 2.0
		while z < H * cell - 2:
			if rng.randf() < 0.3:
				var len := cell * rng.randf_range(1.5, 3.5)
				b.box(Vector3(x - 0.09, wall_h - 0.35, z), Vector3(x + 0.09, wall_h - 0.17, z + len))
			z += step * rng.randf_range(1.0, 2.0)
		x += step * rng.randf_range(1.0, 2.3)
	if not b.is_empty():
		add_child(b.build(b.mat))

func _wallpaper_trim(col: Color) -> void:
	# Level 0 的踢脚线
	var b := Geom.Builder.new()
	b.mat = Geom.plain_material("trim0", col, 0.9)
	b.use_col = false
	for i in range(W):
		for j in range(0, H, 3):
			if not grid[i][j]:
				continue
			var c := _cell(i, j)
			b.box(Vector3(c.x - cell/2, 0, c.z - cell/2), Vector3(c.x + cell/2, 0.12, c.z - cell/2 + 0.06))
	if not b.is_empty():
		add_child(b.build(b.mat))

func _server_racks() -> void:
	var bm2 := Geom.plain_material("rack", Color(0.12, 0.13, 0.16), 0.5)
	for n2 in range(26):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var rack := Props.box_mesh(Vector3(0.8, 2.0, 0.6), bm2, Vector3(0, 1.0, 0))
		rack.position = c + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		rack.rotation.y = rng.randi() % 4 * PI / 2.0
		add_child(rack)
		var body := Geom.box_body(Vector3(0.85, 2.0, 0.65))
		body.position = Vector3(0, 1.0, 0)
		rack.add_child(body)
		if rng.randf() < 0.4:
			var led := OmniLight3D.new()
			led.light_color = Color(0.3, 0.8, 1.0)
			led.light_energy = 0.25
			led.omni_range = 1.5
			led.position = Vector3(0, 1.5, 0.4)
			rack.add_child(led)

func _office_deco() -> void:
	# 工位 + 售货机 + 饮水机
	for n2 in range(30):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var desk := Props.box_mesh(Vector3(1.3, 0.75, 0.7), Geom.plain_material("desk4", Color(0.6, 0.55, 0.45), 0.9), Vector3(0, 0.375, 0))
		desk.position = c + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		desk.rotation.y = rng.randi() % 4 * PI / 2.0
		add_child(desk)
	for n2 in range(10):
		var c2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var v := Props.vending(Color(0.55 + rng.randf() * 0.2, 0.6, 0.75))
		v.position = c2 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		add_child(v)
	for n2 in range(6):
		var c3: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var f := Props.container("fountain", ["almond", "almond"])
		f.position = c3 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		add_child(f)
	# 办公电脑：有的图形界面，有的只有命令行（Wiki: Object 13 办公终端）
	for n2 in range(8):
		var c4: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var os := "freedos" if rng.randf() < 0.4 else ["reactos", "free95", "classic"][rng.randi() % 3]
		var pc := Props.computer(os)
		pc.position = c4 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		pc.rotation.y = rng.randf() * PI * 2
		add_child(pc)

func _hotel_deco() -> void:
	# 挂画 + 地毯边
	for n2 in range(20):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var pic := Props.box_mesh(Vector3(0.7, 0.5, 0.04), Geom.plain_material("paint5:" + str(n2), Color(0.35, 0.25, 0.2) * (0.7 + rng.randf() * 0.6), 0.9), Vector3(0, 0, 0))
		pic.position = c + Vector3(0, 1.6, rng.randf_range(-cell/2 + 0.2, cell/2 - 0.2))
		add_child(pic)
	# 深色木门已经在 exits 里做

func _decorate_fun() -> void:
	# 气球与彩带
	var cols := [Color(0.9, 0.2, 0.3), Color(0.2, 0.5, 0.9), Color(0.9, 0.8, 0.2), Color(0.3, 0.9, 0.4)]
	for n2 in range(40):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var bal := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.16
		bal.mesh = sph
		bal.material_override = Geom.plain_material("fbal" + str(n2), cols[rng.randi() % cols.size()], 0.4)
		bal.position = c + Vector3(rng.randf_range(-1.5, 1.5), 2.2 + rng.randf(), rng.randf_range(-1.5, 1.5))
		add_child(bal)
	# 派对桌 & 蛋糕（别吃）
	for n2 in range(8):
		var c2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var tab := Props.box_mesh(Vector3(1.6, 0.75, 0.9), Geom.plain_material("ftab", Color(0.8, 0.75, 0.7), 0.9), Vector3(0, 0.375, 0))
		tab.position = c2
		add_child(tab)
		var body := Geom.box_body(Vector3(1.6, 0.8, 0.9))
		body.position = Vector3(0, 0.4, 0)
		tab.add_child(body)
		var cake := Props.box_mesh(Vector3(0.4, 0.25, 0.4), Geom.plain_material("cake", Color(0.95, 0.85, 0.9), 0.9), Vector3(0, 0.9, 0))
		tab.add_child(cake)

# ------------------------------------------------------------------ 城市类

func _gen_city() -> void:
	var tw := W * cell; var th := H * cell
	# 地面
	var fb := _b("floor")
	fb.box(Vector3(-2, -0.6, -2), Vector3(tw + 2, 0, th + 2), 4 | 8)
	if builder == "suburb":
		fb.mat = Geom.make_material("road9", Color(0.13, 0.14, 0.15), "noise", 3, 1.0, 3.0)
	var fmi := fb.build(fb.mat)
	add_child(fmi)
	fmi.add_child(Geom.add_collision(fmi))

	var road_every := 4
	var wall_mat_key := str(def.get("id", "")) + ":wall"
	# 建筑
	var b := Geom.Builder.new()
	b.use_col = true
	b.vert_hash = 0.15
	b.uv_scale = 0.15
	var em_win: Array = []  # 窗
	for bi in range(int(ceil(W / float(road_every)))):
		for bj in range(int(ceil(H / float(road_every)))):
			var bx := bi * road_every
			var bz := bj * road_every
			# 块内有 road_every-1 x road_every-1 格盖楼（道路格在 road_every 的倍数上）
			for ci in range(road_every - 1):
				for cj in range(road_every - 1):
					var gx := bx + ci + 1
					var gz := bz + cj + 1
					if gx >= W or gz >= H:
						continue
					if rng.randf() > float(def.get("density", 0.6)):
						continue
					var c := _cell(gx, gz)
					if builder == "city":
						var bh := rng.randf_range(9.0, float(def.get("wall_h", 11)) * rng.randf_range(1.2, 2.6))
						b.base_col = def.get("col_wall", Color(0.3, 0.3, 0.33)) * rng.randf_range(0.8, 1.3)
						b.box(c + Vector3(-cell/2, 0, -cell/2), c + Vector3(cell/2, bh, cell/2))
					elif builder == "toon":
						b.base_col = Color(0.65, 0.5 + rng.randf() * 0.3, 0.35) * rng.randf_range(0.8, 1.2)
						b.box(c + Vector3(-cell*0.42, 0, -cell*0.42), c + Vector3(cell*0.42, wall_h + rng.randf() * 0.5, cell*0.42))
						# 尖顶
						b.triangle(c + Vector3(-cell*0.42, wall_h + 0.5, -cell*0.42), c + Vector3(cell*0.42, wall_h + 0.5, -cell*0.42), c + Vector3(0, wall_h + 1.1, -cell*0.42), Vector3(0, 0, -1))
						b.triangle(c + Vector3(-cell*0.42, wall_h + 0.5, cell*0.42), c + Vector3(0, wall_h + 1.1, cell*0.42), c + Vector3(cell*0.42, wall_h + 0.5, cell*0.42), Vector3(0, 0, 1))
					else:  # suburb 小房
						b.base_col = Color(0.4, 0.36, 0.3) * rng.randf_range(0.7, 1.3)
						b.box(c + Vector3(-cell*0.4, 0, -cell*0.4), c + Vector3(cell*0.4, wall_h + rng.randf() * 0.8, cell*0.4))
	var mi := b.build(_city_wall_material())
	add_child(mi)
	mi.add_child(Geom.add_collision(mi))

	# 路灯 + 点位
	for i in range(0, W, road_every):
		for j in range(H):
			var c := _cell(i, j)
			walk_pts.append(c + Vector3(0, 1, 0))
			if builder == "city" and j % 2 == 0 and rng.randf() < float(def.get("light_chance", 0.4)):
				_street_light(c)
	for j2 in range(0, H, road_every):
		for i2 in range(1, W):
			walk_pts.append(_cell(i2, j2) + Vector3(0, 1, 0))
	spawn_cell = _cell(0, 0)
	main_axis = Vector3.FORWARD

	# 合成 Level 9 街牌
	if builder == "suburb":
		for k in range(1, 10):
			var c3 := _cell(0, min(H - 1, k * (H / 10)))
			var s := Props.sign("→ 城区 " + str(200 - k * 18) + " mi", "→ City " + str(200 - k * 18) + " mi", 2.3)
			s.position = c3 + Vector3(0, 0, 0)
			add_child(s)
		# 窗户实体
		for n2 in range(6):
			var w2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
			var we := Props.window_entity()
			we.position = w2 + Vector3(rng.randf_range(-2, 2), 1.4, rng.randf_range(-2, 2))
			add_child(we)
	if builder == "city":
		# 商店货架
		for n2 in range(10):
			var c4: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
			var sh := Props.shelf()
			sh.position = c4 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
			add_child(sh)
	if builder == "toon":
		# 水塔
		var wt := Props.passage("tower", "", {"w": 2.0, "h": 2.6})
		wt.position = _cell(W / 2, H / 2) + Vector3(2, 0, 2)
		wt.set_meta("almond_tower", true)
		add_child(wt)

func _city_wall_material() -> Material:
	var id := str(def.get("id", ""))
	if builder == "city":
		return Geom.make_material(id + ":bld", def.get("col_wall", Color(0.3, 0.3, 0.33)), "noise", 7, 0.8, 0.5)
	if builder == "toon":
		return Geom.plain_material("citytoon", Color(1, 1, 1), 1.0)
	return Geom.make_material(id + ":house", Color(0.5, 0.45, 0.4), "noise", 8, 0.9, 1.2)

func _street_light(c: Vector3) -> void:
	var off := Vector3(2.2, 0, 0)
	var pole := Props.box_mesh(Vector3(0.12, 5.0, 0.12), Geom.plain_material("pole", Color(0.2, 0.2, 0.22), 0.7), Vector3(0, 2.5, 0))
	pole.position = c + off
	add_child(pole)
	var l := OmniLight3D.new()
	l.light_color = def.get("light_col", Color(0.75, 0.82, 0.91))
	l.light_energy = float(def.get("light_e", 2.5))
	l.omni_range = 9.0
	l.position = c + off + Vector3(0, 4.8, 0)
	add_child(l)
	light_pts.append(l.position)

# ------------------------------------------------------------------ 麦田

func _gen_field() -> void:
	var tw := W * cell
	var fb := Geom.Builder.new()
	fb.use_col = true
	# 土路在 x 中线，南向 Level 11
	var road_x := tw * 0.5
	fb.base_col = Color(0.42, 0.33, 0.22)
	fb.mat = Geom.make_material("road10", Color(0.42, 0.33, 0.22), "noise", 5, 1.0, 1.6)
	fb.box(Vector3(road_x - 1.4, -0.02, -2), Vector3(road_x + 1.4, 0.01, H * cell + 2))
	# 大地
	var gb := Geom.Builder.new()
	gb.use_col = true
	gb.vert_hash = 0.1
	gb.base_col = Color(0.5, 0.45, 0.28)
	gb.mat = Geom.make_material("field10", Color(0.5, 0.45, 0.28), "noise", 6, 1.0, 3.0)
	gb.box(Vector3(-tw * 0.5, -0.6, -tw * 0.5), Vector3(tw * 1.5, 0, H * cell + tw * 0.5), 4 | 8)
	add_child(gb.build(gb.mat))
	add_child(fb.build(fb.mat))
	var fmi := MeshInstance3D.new()
	# 边界墙（远）
	fmi.mesh = null
	var body := Geom.Builder.new()
	body.box(Vector3(-20, -2, -20), Vector3(tw * 1.5 + 20, 0, -19))
	body.box(Vector3(-20, -2, H * cell + 19), Vector3(tw * 1.5 + 20, 0, H * cell + 20))
	# 麦田 MultiMesh
	_wheat(tw, road_x)
	# 可走点位沿路与田间
	for i in range(W):
		for j in range(H):
			var c := _cell(i, j)
			if absf(c.x - road_x) < 3.0:
				walk_pts.append(c + Vector3(0, 1, 0))
	for n2 in range(80):
		walk_pts.append(Vector3(rng.randf() * tw, 1, rng.randf() * H * cell))
	spawn_cell = Vector3(road_x, 0, 4)
	main_axis = Vector3.FORWARD
	# 草门（L9 方向）
	# 风车与谷仓由 _place_bases 放；简易谷仓屋
	var shed := Geom.Builder.new()
	shed.mat = Geom.plain_material("shed10", Color(0.5, 0.35, 0.25), 0.95)
	var sc := Vector3(road_x + 12, 0, H * cell * 0.4)
	shed.box(sc + Vector3(-3, 0, -2.5), sc + Vector3(3, 3, 2.5))
	add_child(shed.build(shed.mat))
	# 路牌
	var s := Props.sign("土路 → 城区", "Dirt road → City", 2.3)
	s.position = Vector3(road_x + 2, 0, 12)
	add_child(s)

func _wheat(tw: float, road_x: float) -> void:
	# 三片交叉面小麦
	var q := QuadMesh.new()
	q.size = Vector2(0.5, 1.1)
	q.centered = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	var count := 9000
	mm.instance_count = count
	var wmat := ShaderMaterial.new()
	wmat.shader = load("res://assets/shaders/wheat.gdshader")
	mm.mesh.material = wmat
	for i in range(count):
		var x := rng.randf_range(-8, tw + 8)
		var z := rng.randf_range(-8, H * cell + 8)
		if absf(x - road_x) < 2.2:
			x = road_x + (2.2 if x > road_x else -2.2)
		var t := Transform3D()
		t.origin = Vector3(x, 0.55, z)
		t = t.rotated(Vector3.UP, rng.randf() * PI)
		var s := rng.randf_range(0.85, 1.25)
		t = t.scaled(Vector3(s, s * rng.randf_range(0.9, 1.15), s))
		mm.set_instance_transform(i, t)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	# 假"水位"判定：走到麦子里视为半掩
	pass

func _gen_corridor() -> void:
	# Level !：长走廊，多转弯，安全灯
	var segs := 8
	var seg_len := cell * (W / segs)
	var width := cell * 2.0
	var b := _b("wall")
	var fb := _b("floor")
	var cb := _b("ceil")
	var pos := Vector3(cell * 2, 0, cell * 2)
	var dir := Vector3.RIGHT
	for s in range(segs):
		var len := seg_len
		# 画走廊两侧墙
		var right := dir.rotated(Vector3.UP, -PI / 2)
		var p0 := pos
		var p1 := pos + dir * len
		fb.box(Vector3(minf(p0.x, p1.x) - width, -0.6, minf(p0.z, p1.z) - width),
			Vector3(maxf(p0.x, p1.x) + width, 0, maxf(p0.z, p1.z) + width), 4 | 8)
		cb.box(Vector3(minf(p0.x, p1.x) - width, wall_h, minf(p0.z, p1.z) - width),
			Vector3(maxf(p0.x, p1.x) + width, wall_h + 0.6, maxf(p0.z, p1.z) + width), 8 | 4)
		# 侧墙段
		var steps := int(len / cell)
		for k in range(steps + 1):
			var cp := p0 + dir * cell * k
			var w1 := cp + right * width
			var w2 := cp - right * width
			b.box(w1 + Vector3(-0.3, 0, -0.3) if dir == Vector3.RIGHT else w1 + Vector3(-0.3, 0, -0.3),
				w1 + Vector3(0.3, wall_h, 0.3), 63)
			b.box(w2 + Vector3(-0.3, 0, -0.3),
				w2 + Vector3(0.3, wall_h, 0.3), 63)
			walk_pts.append(Vector3(cp.x, 1, cp.z))
			if k % 3 == 0:
				_make_light(Vector3(cp.x, wall_h - 0.3, cp.z), false)
		# 安全灯：走廊中段的一盏强白灯，灯下是安全区
		if s % 2 == 1:
			var sp := p0 + dir * len * 0.5
			safe_pts.append(sp)
			_make_light(Vector3(sp.x, wall_h - 0.4, sp.z), true)
		pos = p1
		# 转向
		dir = dir.rotated(Vector3.UP, PI / 2.0 * (1 if s % 2 == 0 else -1))
	_commit(b, fb, cb)
	spawn_cell = Vector3(cell * 2, 0, cell * 2)
	main_axis = Vector3.RIGHT
	# 红色警报灯
	for i in range(0, walk_pts.size(), 24):
		var l := OmniLight3D.new()
		l.light_color = Color(1, 0.15, 0.1)
		l.light_energy = 1.4
		l.omni_range = 8.0
		l.position = walk_pts[i] + Vector3(0, wall_h - 0.5, 0)
		add_child(l)
		flickers.append({"l": l, "base": 1.4, "seed": rng.randf() * 50, "f": 0.0})

func _gen_hub() -> void:
	# 一条长隧道，两侧是门
	var len := W * cell
	var wd := H * cell
	var fb := _b("floor")
	var cb := _b("ceil")
	var wb := _b("wall")
	fb.box(Vector3(-4, -0.6, -2), Vector3(len + 4, 0, wd + 2), 4 | 8)
	cb.box(Vector3(-4, wall_h, -2), Vector3(len + 4, wall_h + 0.6, wd + 2), 8 | 4)
	wb.box(Vector3(-4, 0, -2.3), Vector3(len + 4, wall_h, -0.5), 63)
	wb.box(Vector3(-4, 0, wd + 0.5), Vector3(len + 4, wall_h, wd + 2.3), 63)
	_commit(wb, fb, cb)
	for x in range(4, int(len / cell)):
		var c := Vector3(x * cell + cell/2, 0, wd / 2)
		walk_pts.append(c + Vector3(0, 1, 0))
		if x % 3 == 0:
			_make_light(c + Vector3(0, wall_h - 0.4, 0), false)
	spawn_cell = Vector3(6 * cell, 0, wd / 2)
	# 两侧门：按层排列，多数锁住
	var levels_pool := ["L0", "L1", "L2", "L3", "L4", "L5", "L6", "L7", "L8", "L9", "L10", "L11", "L37", "LFUN", "LEX", "L94"]
	var side := 0
	for x in range(3, int(len / cell) - 3):
		if x % 2 == 0:
			continue
		var lvl: String = levels_pool[(side / 2) % levels_pool.size()]
		var d := Props.exit_door("glyph", lvl, rng, lvl)
		if side % 2 == 0:
			d.position = Vector3(x * cell, 0, -0.4)
			d.rotation.y = PI
		else:
			d.position = Vector3(x * cell, 0, wd + 0.4)
			d.rotation.y = 0
		add_child(d)
		side += 1
	# 每局随机一扇门没锁
	var kids := []
	for c2 in get_children():
		if c2 is Area3D and c2.get("locked_key") != null and str(c2.get("locked_key")) != "":
			kids.append(c2)
	if not kids.is_empty():
		var lucky = kids[rng.randi() % kids.size()]
		lucky.locked_key = ""

# ------------------------------------------------------------------ 水

func _make_water(wh: float) -> void:
	var wmat := StandardMaterial3D.new()
	var calm: bool = def.get("calm", false)
	wmat.albedo_color = Color(0.15, 0.3, 0.35, 0.55) if not calm else Color(0.55, 0.8, 0.85, 0.35)
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.roughness = 0.15
	wmat.metallic = 0.2
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(W * cell + 8, H * cell + 8)
	plane.mesh = pm
	plane.position = Vector3(W * cell / 2.0, wh, H * cell / 2.0)
	plane.material_override = wmat
	add_child(plane)
	set_meta("water_y", wh)

# ------------------------------------------------------------------ 出口 / 基地 / 特殊道具

func _place_exits() -> void:
	for e in def.get("exits", []):
		var kind := str(e.get("kind", ""))
		match kind:
			"door":
				var ok_door := not (str(e.get("to", "")) in ["DOORS", "ANY", "RANDOM"])
				if ok_door:
					for _i in range(int(e.get("count", 1))):
						var p := _random_walk_far(8.0)
						var d := Props.exit_door(str(e.get("style", "metal")), Game.resolve_exit_target(str(def.get("id", "")), e), rng)
						d.position = p
						d.rotation.y = rng.randi() % 4 * PI / 2.0
						add_child(d)
			"stairs":
				var p2 := _random_walk_far(10.0)
				var st := Props.passage("stairs", Game.resolve_exit_target(str(def.get("id", "")), e), {"down": e.get("style", "") == "dark"})
				st.position = p2
				add_child(st)
			"elevator":
				var p3 := _random_walk_far(10.0)
				var ev := Props.passage("elevator", Game.resolve_exit_target(str(def.get("id", "")), e))
				ev.position = p3
				add_child(ev)
			"boiler":
				var p4 := _random_walk_far(12.0)
				var bo := Props.passage("boiler", Game.resolve_exit_target(str(def.get("id", "")), e))
				bo.position = p4
				add_child(bo)
			"water":
				var p5 := _random_walk_far(10.0)
				var we := Props.passage("water", Game.resolve_exit_target(str(def.get("id", "")), e))
				if str(e.get("style", "")) == "door":
					we.position = p5 + Vector3(0, -float(def.get("water_h", 1.0)) + 0.2, 0)
				else:
					we.position = p5 + Vector3(0, float(def.get("water_h", 1.0)) * 0.2, 0)
				add_child(we)
			"gate":
				var p6 := _random_walk_far(14.0)
				var ga := Props.passage("gate", Game.resolve_exit_target(str(def.get("id", "")), e), {"w": 2.6, "h": 2.4})
				ga.position = p6
				add_child(ga)
			"hole", "noclip", "travel", "road":
				pass  # hole 由 hub 动态生成；noclip/travel 由系统管

func _place_bases() -> void:
	for rec in base_rooms:
		var b: Dictionary = rec["base"]
		var c: Vector3 = rec["cell"]
		var banner := Props.base_banner(L.t(str(b.get("name_key", ""))))
		banner.position = c + Vector3(0, 2.6, 0)
		add_child(banner)
		# 家具
		for i in range(2):
			var bed := Props.bed()
			bed.position = c + Vector3(-2 + i * 2.2, 0, 1.8)
			add_child(bed)
		var ct := Props.crafting_table()
		ct.position = c + Vector3(1.5, 0, -1.5)
		add_child(ct)
		var os_list := {"meg": "reactos", "bntg": "free95", "tom": "classic", "city": "kolibri"}
		var pc := Props.computer(os_list.get(str(b.get("group", "meg")), "reactos"))
		pc.position = c + Vector3(-1.5, 0, -1.5)
		pc.rotation.y = PI
		add_child(pc)
		if str(b.get("group", "")) == "meg":
			var v := Props.vending()
			v.position = c + Vector3(2.6, 0, 0)
			add_child(v)
		# NPC
		var npc := EntityScene.new()
		npc.setup("npc_trader", def)
		npc.trade_key = str(b.get("trades", "meg"))
		npc.position = c + Vector3(0.5, 0, 0.8)
		add_child(npc)
		entities.append(npc)

func _place_props_special() -> void:
	var id := str(def.get("id", ""))
	_place_furniture(id)
	_place_extinguishers(id)
	_place_manholes_and_sewers(id)
	_place_level_special(str(def.get("special", "")), id)
	if id == "L94":
		is_night = false
		day_timer = 0.0

## ---- 各层特殊装饰 ----

var glitch_cubes: Array = []

func _place_level_special(sp: String, id: String) -> void:
	match sp:
		"l404":
			for _i in range(26):
				var c := Props.glitch_cube(rng)
				c.position = _random_walk_far(6.0) + Vector3(0, rng.randf_range(0.4, 4.5), 0)
				add_child(c)
				glitch_cubes.append(c)
		"l283":
			var c := Props.carousel()
			c.position = _random_walk_far(10.0)
			add_child(c)
			var candy := Props.furniture("table", rng)
			candy.position = _random_walk_far(6.0)
			add_child(candy)
			spawn_pickup("ration", 2, candy.position + Vector3(0, 0.9, 0), {})
		"lend":
			for i in range(3):
				var row := Props.shelf_row(5)
				row.position = _random_walk_far(8.0)
				row.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(row)
			var term := Props.computer("terminal")
			term.position = _random_walk_far(10.0)
			add_child(term)
			var note := Props.sign("输入 truth 即可离开", "type truth to leave", 2.4)
			note.position = _random_walk_far(10.0)
			add_child(note)
		"l33":
			var pool := Props.small_pool(Vector2(4.0, 3.0))
			pool.position = _random_walk_far(8.0)
			add_child(pool)
			for _i in range(2):
				var esc := Props.escalator_step(1.6, 7)
				esc.position = _random_walk_far(6.0)
				esc.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(esc)
		"l906":
			for _i in range(2):
				var th := Props.treehouse(rng)
				th.position = _random_walk_far(12.0)
				add_child(th)
		"l3999":
			# 霓虹步阶与长桌咖啡
			var t2 := Props.furniture("table", rng)
			t2.position = _random_walk_far(6.0)
			add_child(t2)
			spawn_pickup("almond", 1, t2.position + Vector3(0, 0.85, 0), {})
		"l21":
			# 编号之门：八扇带编号的门，随机的目标——有些会通向完全意想不到的地方
			var id_pool := Levels.all_ids(false)
			id_pool.erase("L21")
			for _i in range(8):
				var id2: String = id_pool[rng.randi() % id_pool.size()]
				var d := Props.exit_door("metal", Game.resolve_exit_target("L21", {"to": id2}), rng)
				d.position = _random_walk_far(8.0)
				d.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(d)
				var num_lbl := Props.make_label3d(str(100 + rng.randi() % 900), 40, Color(1, 1, 1))
				num_lbl.position = Vector3(0, 2.55, 0.12)
				d.add_child(num_lbl)

## ---- 家具散件：桌 / 椅 / 凳 / 长凳 / 床头柜 / 床 ----

const FURN_PLAN := {
	"L1": [["table", 3], ["bench", 4], ["stool", 2], ["chair", 2]],
	"L2": [["bench", 2]],
	"L3": [["bench", 2], ["stool", 1]],
	"L4": [["desk", 10], ["chair", 10], ["nightstand", 3], ["table", 2]],
	"L5": [{"kind": "table", "n": 3}, {"kind": "chair", "n": 6}, {"kind": "stool", "n": 2}, {"kind": "bed", "n": 4}, {"kind": "desk", "n": 2}, {"kind": "nightstand", "n": 3}],
	"L9": [["bench", 4], ["chair", 2]],
	"L11": [["bench", 12], ["table", 3], ["chair", 4], ["stool", 2]],
	"HUB": [["bench", 4], ["table", 2], ["chair", 3]],
	"LFUN": [["table", 3], ["chair", 6]],
}

func _place_furniture(id: String) -> void:
	var plan: Array = FURN_PLAN.get(id, [])
	for row in plan:
		var kind2: String
		var n: int
		if row is Dictionary:
			kind2 = str(row.get("kind", "table"))
			n = int(row.get("n", 1))
		else:
			kind2 = str(row[0])
			n = int(row[1])
		for _i in range(n):
			var p := _random_walk_far(6.0)
			if kind2 == "bed":
				var b := Props.bed()
				b.position = p
				b.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(b)
			else:
				var f := Props.furniture(kind2, rng)
				f.position = p
				f.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(f)

## ---- 墙上挂的灭火器：L1/L2/L3/L4/L11 ----

func _place_extinguishers(id: String) -> void:
	if not (id in ["L1", "L2", "L3", "L4", "L11"]):
		return
	for _i in range(3):
		var p := _random_walk_far(6.0)
		var e := Props.ext_mount()
		e.position = p + Vector3(0, 1.1, 0)
		e.rotation.y = float(rng.randi() % 4) * PI / 2.0
		add_child(e)

## ---- 井盖（L9/L11 街道装饰）与可下的下水道 ----

var sewers: Array = []

func _place_manholes_and_sewers(id: String) -> void:
	if not (id in ["L9", "L11"]):
		return
	for _i in range(5):
		var m := Props.manhole(rng)
		m.position = _random_walk_far(6.0)
		add_child(m)
	for i in range(2):
		var gp := _random_walk_far(9.0)
		var grate := Props.sewer_grate(i)
		grate.position = gp
		add_child(grate)
		var room := _build_sewer_room(Vector3(float(i) * 80.0, -70.0, 0.0))
		sewers.append({"grate": grate, "room": room})

func _build_sewer_room(center: Vector3) -> Dictionary:
	# 小小的管道间：地 / 顶 / 四壁 + 管道 + 昏黄的灯 + 梯子 + 一点补给
	var size := Vector3(6, 3, 10)
	var mat := Geom.make_material("sewerwall", Color(0.3, 0.32, 0.3), "noise", 33)
	_sewer_box(Vector3(size.x, 0.2, size.z), center + Vector3(0, -0.1, 0), mat)
	_sewer_box(Vector3(size.x, 0.2, size.z), center + Vector3(0, size.y, 0), mat)
	_sewer_box(Vector3(0.2, size.y, size.z), center + Vector3(-size.x / 2, size.y / 2, 0), mat)
	_sewer_box(Vector3(0.2, size.y, size.z), center + Vector3(size.x / 2, size.y / 2, 0), mat)
	_sewer_box(Vector3(size.x, size.y, 0.2), center + Vector3(0, size.y / 2, -size.z / 2), mat)
	_sewer_box(Vector3(size.x, size.y, 0.2), center + Vector3(0, size.y / 2, size.z / 2), mat)
	# 沿墙的管道
	var pipe_mat := Geom.plain_material("sewerpipe", Color(0.45, 0.35, 0.25), 0.5)
	for dz in range(-4, 5, 2):
		var c := CylinderMesh.new()
		c.top_radius = 0.14
		c.bottom_radius = 0.14
		c.height = size.x - 0.4
		var mi := MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = pipe_mat
		mi.rotation_degrees = Vector3(0, 0, 90)
		mi.position = center + Vector3(0, size.y - 0.5, float(dz))
		add_child(mi)
	# 尽头一盏小灯
	var l := OmniLight3D.new()
	l.light_color = Color(1, 0.8, 0.55)
	l.light_energy = 1.2
	l.omni_range = 9.0
	l.position = center + Vector3(0, size.y - 0.5, size.z / 2 - 1.2)
	add_child(l)
	# 梯子（靠墙）
	var lad := Props.sewer_ladder()
	lad.position = center + Vector3(0, 0, -size.z / 2 + 0.5)
	add_child(lad)
	# 补给
	spawn_pickup("almond", 1, center + Vector3(1.2, 0.3, 2.0), {})
	if rng.randf() < 0.6:
		spawn_pickup("ration", 1, center + Vector3(-1.0, 0.3, -1.0), {})
	if rng.randf() < 0.4:
		spawn_pickup("plastic", 2, center + Vector3(0.5, 0.3, -2.5), {})
	# 偶尔有东西在下面陪你
	if rng.randf() < 0.5 and Game.difficulty != "peaceful":
		var e2 := EntityScene.new()
		e2.setup("deathmoth", def)
		e2.position = center + Vector3(0, 0.6, 1.5)
		add_child(e2)
		entities.append(e2)
	return {"spawn": center + Vector3(0, 0.4, -size.z / 2 + 1.6)}

func _sewer_box(size: Vector3, center: Vector3, mat: Material) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = Geom.LAYER_WORLD
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	b.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	b.position = center
	add_child(b)

func sewer_enter(idx: int) -> void:
	if idx < 0 or idx >= sewers.size():
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	p.global_position = sewers[idx]["room"]["spawn"]
	p.velocity = Vector3.ZERO
	Game.msg(L.t("sewer_down"), Color(0.75, 0.9, 0.6))

func sewer_exit() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	for s in sewers:
		if p.global_position.distance_to(s["room"]["spawn"]) < 14.0:
			var g: Node3D = s["grate"]
			p.global_position = g.global_position + Vector3(0.8, 0.2, 0)
			p.velocity = Vector3.ZERO
			Game.msg(L.t("sewer_up"), Color(0.75, 0.9, 0.6))
			return

## ---- 墙上的记号与便签 ----

func add_wall_mark(pos: Vector3, normal: Vector3, symbol: String, col: Color, kind2: String) -> void:
	var m := Props.wall_mark(symbol, col, kind2)
	_orient_wall_prop(m, pos, normal, 0.012)
	add_child(m)

func add_sticky_note(text: String, pos: Vector3, normal: Vector3) -> void:
	var m := Props.sticky_note_prop(text)
	_orient_wall_prop(m, pos, normal, 0.02)
	add_child(m)

func _orient_wall_prop(m: Node3D, pos: Vector3, normal: Vector3, off: float) -> void:
	m.position = pos + normal * off
	if absf(normal.y) > 0.9:
		m.rotation.x = -PI / 2.0 if normal.y > 0 else PI / 2.0
		m.rotation.z = rng.randf() * 0.24 - 0.12
	else:
		m.rotation.y = atan2(normal.x, normal.z)

## ---- 火焰 / 灭火器 ----

## 道具效果：扭曲莓 / 收音机
func teleport_player_random() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null or walk_pts.is_empty():
		return
	var target: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
	p.global_position = target + Vector3(0, 0.2, 0)
	p.velocity = Vector3.ZERO
	get_tree().call_group("hud", "fade_out", func():
		get_tree().call_group("hud", "fade_in"))

func squirt_water(from: Vector3, fwd: Vector3) -> void:
	# 水枪：无害水花，能把面前的火浇掉
	for i in range(6):
		var puff := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.15, 0.15)
		puff.mesh = q
		puff.position = from + fwd * (0.4 + i * 0.4) + Vector3(randf_range(-0.1, 0.1), randf_range(-0.2, 0.1), randf_range(-0.1, 0.1))
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.4, 0.65, 1.0, 0.7)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff.material_override = m
		puff.look_at(from + fwd * 30.0, Vector3.UP)
		add_child(puff)
		var tw := create_tween()
		tw.tween_property(puff, "transparency", 1.0, 0.5)
		tw.tween_callback(puff.queue_free)
	extinguish_fires_in_front(from, fwd, 4.0)

func fire_at(pos: Vector3) -> void:
	var f := Props.fire_patch(rng)
	f.position = Vector3(pos.x, 0.02, pos.z)
	add_child(f)

func extinguish_fires_in_front(from: Vector3, fwd: Vector3, range_d := 3.5) -> bool:
	var put := false
	for node in get_tree().get_nodes_in_group("fires"):
		var to: Vector3 = node.global_position - from
		if to.length() < range_d and fwd.dot(to.normalized()) > 0.45:
			node.extinguish()
			put = true
	return put

func extinguish_stagger(from: Vector3, fwd: Vector3, range_d := 3.5) -> void:
	for e_raw in get_tree().get_nodes_in_group("damageable"):
		var e = e_raw
		var to: Vector3 = e.global_position - from
		if to.length() < range_d and fwd.dot(to.normalized()) > 0.5:
			e._repel(4.0)

func ext_puff(pos: Vector3, fwd: Vector3) -> void:
	for i in range(3):
		var puff := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.5, 0.5)
		puff.mesh = q
		puff.position = pos + fwd * (0.5 + i * 0.5) + Vector3(randf_range(-0.1, 0.1), randf_range(-0.15, 0.15), 0)
		puff.look_at(pos + fwd * 10.0, Vector3.UP)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.95, 0.95, 0.95, 0.55)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff.material_override = m
		add_child(puff)
		var tw := create_tween()
		tw.tween_property(puff, "scale", Vector3(3.2, 3.2, 3.2), 0.7)
		tw.parallel().tween_property(puff, "transparency", 1.0, 0.7)
		tw.tween_callback(puff.queue_free)

func _random_walk_far(min_d := 6.0) -> Vector3:
	if walk_pts.is_empty():
		return spawn_cell
	for i in range(30):
		var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if p.distance_to(spawn_cell) > min_d:
			return p
	return walk_pts[rng.randi() % walk_pts.size()]

# ------------------------------------------------------------------ 运行

func _process(delta: float) -> void:
	_tick_flicker(delta)
	_tick_sanity(delta)
	_tick_water_state()
	_tick_travel(delta)
	_tick_dnight(delta)
	_tick_horde(delta)
	_tick_hub_hole(delta)
	_tick_projectiles(delta)
	_tick_blackout(delta)
	_tick_ambient_bark(delta)
	var authoritative := (not Net.connected) or Net.is_server
	if authoritative:
		entity_timer -= delta
		loot_timer -= delta
		tear_timer -= delta
		if entity_timer <= 0.0:
			entity_timer = 7.0
			_tick_entities()
		if loot_timer <= 0.0:
			loot_timer = 9.0
			_tick_loot()
		if tear_timer <= 0.0:
			tear_timer = rng.randf_range(6.0, 14.0)
			if noclip_mgr:
				noclip_mgr.tick_spawn()
	if Net.connected and Net.is_server:
		net_timer -= delta
		if net_timer <= 0.0:
			net_timer = 0.12
			_net_broadcast()

## ---- Level 0 停电事件（维基：荧光灯会忽然全灭）----
var blackout := false
var blackout_t := 35.0
var lights_all: Array = []

func _tick_blackout(delta: float) -> void:
	if str(def.get("id", "")) != "L0":
		return
	if Game.difficulty == "peaceful":
		return
	blackout_t -= delta
	if blackout_t > 0.0:
		return
	if not blackout:
		blackout = true
		blackout_t = rng.randf_range(9.0, 16.0)
		for l in lights_all:
			if is_instance_valid(l):
				l.visible = false
		Game.msg(L.t("blackout_start"), Color(0.6, 0.6, 0.75))
		# 黑暗中会有东西趁乱出来
		var p = get_tree().get_first_node_in_group("player")
		if p:
			for _i in range(2):
				var pos := _random_spawn_out_of_sight(p)
				if pos != Vector3.INF:
					var e := EntityScene.new()
					e.setup("smiler", def)
					e.position = pos
					add_child(e)
					entities.append(e)
	else:
		blackout = false
		blackout_t = rng.randf_range(45.0, 90.0)
		for l in lights_all:
			if is_instance_valid(l):
				l.visible = true
		Game.msg(L.t("blackout_end"), Color(0.8, 0.8, 0.75))

## ---- 环境的远处声响（氛围；Wiki 各层都有这种描写）----
var amb_bark_t := 12.0
const BARKS := {
	"L2": ["amb_drag", "amb_scream", "amb_thump"],
	"L3": ["amb_thump", "amb_drag"],
	"L5": ["amb_drag", "amb_cry"],
	"L6": ["amb_scream", "amb_cry"],
	"L7": ["amb_cry"],
	"L8": ["amb_thump", "amb_drag"],
	"L9": ["amb_phone"],
	"L11": ["amb_phone", "amb_thump"],
	"L93": ["amb_cry", "amb_drag"],
	"L666": ["amb_scream", "amb_thump"],
	"L404": ["amb_cry", "amb_thump"],
	"LEND": ["amb_drag"],
}

func _tick_ambient_bark(delta: float) -> void:
	var lines: Array = BARKS.get(str(def.get("id", "")), [])
	if lines.is_empty():
		return
	amb_bark_t -= delta
	if amb_bark_t > 0.0:
		return
	amb_bark_t = rng.randf_range(22.0, 55.0)
	Game.msg(L.t(lines[rng.randi() % lines.size()]), Color(0.55, 0.55, 0.6))

func _tick_flicker(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var fk := float(def.get("flicker", 0.0))
	var id := str(def.get("id", ""))
	for f in flickers:
		var l: OmniLight3D = f["l"]
		var n := sin(t * 13.0 + f["seed"]) * 0.5 + sin(t * 61.0 + f["seed"] * 2.0) * 0.5
		var dip := 1.0
		if fk > 0.0 and randf() < fk * 0.012:
			dip = 0.25
		l.light_energy = f["base"] * (0.82 + 0.28 * n * (0.4 + fk)) * dip
	# Level 3 紫化
	if def.get("purple", false):
		var ph := sin(t * 0.2) * 0.5 + 0.5
		env.ambient_light_color = def.get("fog", Color(0.15, 0.15, 0.2)).lerp(Color(0.45, 0.3, 0.6), ph * 0.55)

var _sanity_cd := 0.0
func _tick_sanity(delta: float) -> void:
	_sanity_cd -= delta
	if _sanity_cd > 0.0:
		return
	_sanity_cd = 0.5
	var p = get_tree().get_first_node_in_group("player")
	if p == null or Game.is_creative():
		return
	var drain := float(def.get("sanity_drain", 1.0))
	# 黑暗加成：离最近的灯距离
	var mind := 99.0
	for lp in light_pts:
		mind = minf(mind, p.global_position.distance_to(lp))
	var dark_factor := 1.35 if mind > 6.0 else 0.85
	if def.get("no_flash", false):
		dark_factor = 1.5
	# 基地/Hub 恢复
	if drain < 0.0:
		Game.add_stat("sanity", -drain * 0.75)
		return
	Game.add_stat("sanity", -drain * dark_factor * 0.5 * 0.55 * Game.diff_scale_sanity())

func _tick_water_state() -> void:
	if not has_meta("water_y"):
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var wy: float = get_meta("water_y")
	var in_water := p.global_position.y < wy + 0.4
	p.set_meta("in_water", in_water)
	if in_water:
		if def.get("calm", false):
			Game.add_stat("sanity", 1.6 * get_process_delta_time())
		elif str(def.get("id", "")) == "L7":
			Game.add_stat("sanity", -0.5 * get_process_delta_time())

func _tick_travel(delta: float) -> void:
	if travel_done or not def.has("travel"):
		return
	var tv: Dictionary = def["travel"]
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if travel_last_pos == Vector3.INF:
		travel_last_pos = p.global_position
	var moved := p.global_position - travel_last_pos
	travel_last_pos = p.global_position
	# 朝主轴方向行进才计数（Level 9 沿牌/Level 10 沿路/Level 6 听浪；有人反着走也算走了）
	var toward: float = absf(moved.dot(main_axis))
	if toward > 0.0001 and not p.crouched:
		travel_progress += toward
	var need := float(tv.get("meters", 200))
	if travel_progress >= need:
		travel_done = true
		get_tree().call_group("game", "request_travel", str(tv.get("to", "")), "travel")
	elif fmod(travel_progress, 40.0) < 0.2:
		get_tree().call_group("ui", "travel_hint", travel_progress / need, str(tv.get("cue", "")))

func _tick_dnight(delta: float) -> void:
	if not def.get("dnight", false):
		return
	day_timer += delta
	var day_len := 240.0
	var night_len := 120.0
	var cycle := day_len + night_len
	var t2 := fmod(day_timer, cycle)
	var night_now := t2 > day_len
	if night_now != is_night:
		is_night = night_now
		set_meta("is_night", is_night)
		# 环境渐变
		var sun := get_node_or_null("SunLight")
		if sun:
			var tw := create_tween()
			tw.tween_property(sun, "light_energy", 0.02 if is_night else 0.9, 6.0)
		var tw2 := create_tween()
		tw2.tween_property(env, "ambient_light_energy", 0.05 if is_night else 0.85, 6.0)
		if is_night:
			Game.msg("🎞 " + ("天黑了。放映开始。" if Settings.language == "zh" else "Night falls. The screening begins."), Color(0.9, 0.7, 0.5))
		else:
			Game.msg("☀ " + ("天亮了。" if Settings.language == "zh" else "Day breaks."), Color(1, 0.95, 0.7))

func _tick_horde(delta: float) -> void:
	if str(def.get("id", "")) != "LEX":
		return
	if Net.connected and not Net.is_server:
		return
	horde_cd -= delta
	if horde_cd > 0.0:
		return
	horde_cd = 5.0
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	# 保持 2 只潮怪在身后
	var hordes := 0
	for e in entities:
		if is_instance_valid(e) and e.kind == "horde":
			hordes += 1
	if hordes >= 2:
		return
	var behind := p.global_position - main_axis * rng.randf_range(14.0, 22.0)
	var e := EntityScene.new()
	e.setup("horde", def)
	e.position = behind
	add_child(e)
	e.set_meta("net_id", Net.entity_net_id(e) if Net.connected else -1)
	entities.append(e)
	_net_spawn_rpc(e, "horde")

func _tick_hub_hole(delta: float) -> void:
	if str(def.get("id", "")) != "HUB":
		return
	hole_cd -= delta
	if hole_cd > 0.0:
		return
	# 地洞存在 25s，之后合拢
	if hub_hole and is_instance_valid(hub_hole):
		Game.msg(L.t("hole_closing"), Color(0.9, 0.8, 0.6))
		hub_hole.queue_free()
		hub_hole = null
		hole_cd = rng.randf_range(40.0, 90.0)
	else:
		var p := _random_walk_far(6.0)
		hub_hole = Props.passage("hole", "L94", {"w": 1.5, "h": 0.4})
		hub_hole.position = Vector3(p.x, 0.02, p.z)
		add_child(hub_hole)
		hole_cd = 25.0
		Game.msg(L.t("interact_hole") + "…", Color(0.8, 0.85, 1.0))

var _projectiles: Array = []
func _tick_projectiles(delta: float) -> void:
	var done := []
	for pr in _projectiles:
		pr["vel"].y -= 9.8 * delta
		pr["node"].position += pr["vel"] * delta
		pr["t"] += delta
		var hit := false
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(pr["node"].position, pr["node"].position + pr["vel"] * delta * 2.0,
			Geom.LAYER_WORLD, [])
		if not space.intersect_ray(q).is_empty():
			hit = true
		if pr["node"].position.y < 0.05 or pr["t"] > 4.0:
			hit = true
		if hit:
			_explode(pr)
			done.append(pr)
	for pr in done:
		if is_instance_valid(pr["node"]):
			pr["node"].queue_free()
		_projectiles.erase(pr)

func throw_projectile(_player_threw: Node3D, id2: String, th: Dictionary, from: Vector3, dir: Vector3) -> void:
	var node := MeshInstance3D.new()
	var q := SphereMesh.new()
	q.radius = 0.09
	node.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = Items.get_def(id2).get("color", Color(0.8, 0.8, 0.7))
	node.material_override = m
	node.position = from + dir * 0.5
	add_child(node)
	_projectiles.append({"node": node, "vel": dir * 12.0 + Vector3(0, 2.5, 0), "t": 0.0,
		"th": th, "id": id2})

func _explode(pr: Dictionary) -> void:
	var pos: Vector3 = pr["node"].global_position
	var th: Dictionary = pr["th"]
	var splash := float(th.get("splash", 2.0))
	# 光闪
	var fl := OmniLight3D.new()
	fl.light_color = Color(1, 0.7, 0.3)
	fl.light_energy = 5.0
	fl.omni_range = splash * 2.5
	fl.position = pos
	add_child(fl)
	var tw := create_tween()
	tw.tween_property(fl, "light_energy", 0.0, 0.5)
	tw.tween_callback(fl.queue_free)
	# 效果
	for e_raw in get_tree().get_nodes_in_group("damageable"):
		var e = e_raw
		if e.global_position.distance_to(pos) < splash + 1.5:
			if th.get("bomb", false):
				e.splash_almond()
				if randf() < float(th.get("kill_chance", 0.45)) and e.def.get("almond_kill", false):
					e.die()
			else:
				e.hurt(float(th.get("entity_damage", 15)))
				e._repel(6.0)
	# 燃烧物落地留下一团火（灭火器可扑）
	if float(th.get("burn", 0.0)) > 0.0:
		fire_at(pos)

func lure_entities(pos: Vector3, r: float) -> void:
	for e in entities:
		if is_instance_valid(e) and e.global_position.distance_to(pos) < r and e.has_method("_wander"):
			e.wander_to = pos
			e.wander_wait = 6.0

# ---------------- 实体 / 战利品 ----------------

func _tick_entities() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if Game.difficulty == "peaceful":
		return
	var cap := 7
	var alive := 0
	var clean := []
	for e in entities:
		if is_instance_valid(e) and not e.dead:
			# 离玩家太远就回收
			if e.global_position.distance_to(p.global_position) > 90.0 and not e.def.get("trader", false):
				e.queue_free()
			else:
				alive += 1
				clean.append(e)
	entities = clean
	if alive >= cap:
		return
	for ed in def.get("entities", []):
		var ch := float(ed.get("chance", 0.0)) * Game.diff_scale_spawn()
		if rng.randf() > ch:
			continue
		# 检查玩家视线：必须在玩家看不到的地方生成
		var pos := _random_spawn_out_of_sight(p)
		if pos == Vector3.INF:
			continue
		var e2 := EntityScene.new()
		e2.setup(str(ed.get("kind", "")), def)
		e2.position = pos
		add_child(e2)
		if str(ed.get("kind", "")) == "thing7":
			e2.position.y = -0.8
		if Net.connected:
			e2.set_meta("net_id", Net.entity_net_id(e2))
		entities.append(e2)
		_net_spawn_rpc(e2, str(ed.get("kind", "")))
		break

func _random_spawn_out_of_sight(p: Node3D) -> Vector3:
	for i in range(20):
		var pos: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var d := pos.distance_to(p.global_position)
		if d < 14.0 or d > 48.0:
			continue
		var to := (pos - p.get_camera_pos()).normalized()
		if p.get_camera_forward().dot(to) < 0.6:
			return pos
	return Vector3.INF

func _tick_loot() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null or walk_pts.is_empty():
		return
	var cap := 14
	var count := 0
	for c in get_children():
		if c.get_class() == "Area3D" and c.has_meta("loot_uid"):
			count += 1
	if count >= cap:
		return
	var loot: Dictionary = def.get("loot", {})
	if loot.is_empty():
		return
	# 权重抽取
	var total := 0.0
	for k in loot.keys():
		total += float(loot[k])
	var roll := rng.randf() * total * 3.0
	if roll > total:
		return
	var pick := ""
	for k in loot.keys():
		roll -= float(loot[k])
		if roll <= 0.0:
			pick = k
			break
	if pick == "":
		return
	var pos: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
	if pos.distance_to(p.global_position) * 1.0 < 6.0:
		return
	var meta := {}
	if pick == "level_key":
		var pool := Levels.all_ids(false)
		meta = {"level": pool[rng.randi() % pool.size()]}
	spawn_pickup(pick, 1, pos, meta)

func spawn_pickup(id2: String, n: int, pos: Vector3, meta := {}) -> void:
	var uid := loot_uid
	loot_uid += 1
	Pickups.spawn(self, id2, n, pos, meta)
	# 标记 uid
	for c in get_children():
		if c.get_class() == "Area3D" and c is Pickups.Pickup and not c.has_meta("loot_uid"):
			c.set_meta("loot_uid", uid)
	if Net.connected and Net.is_server:
		Net.rpc("_loot_spawn", uid, id2, n, pos, meta)

# ---------------- 联机 ----------------

func _net_spawn_rpc(e, kind2: String) -> void:
	if Net.connected and Net.is_server:
		Net.rpc("_ent_spawn", e.get_meta("net_id", -1), kind2, e.global_position)

func _net_broadcast() -> void:
	var batch := []
	for e in entities:
		if is_instance_valid(e) and not e.dead:
			var nid: int = e.get_meta("net_id", -1)
			if nid >= 0:
				batch.append([nid, e.global_position, e.rotation.y, 0])
	if not batch.is_empty():
		Net.rpc("_ents", batch)

func client_spawn_entity(net_id: int, kind2: String, pos: Vector3) -> void:
	var e := EntityScene.new()
	e.setup(kind2, def)
	e.position = pos
	e.set_meta("net_id", net_id)
	e.set_physics_process(false)  # 客户端镜像不动
	add_child(e)
	Net.entity_net[net_id] = e
	entities.append(e)

func client_spawn_loot(uid: int, id2: String, n: int, pos: Vector3, meta: Dictionary) -> void:
	Pickups.spawn(self, id2, n, pos, meta)
	for c in get_children():
		if c is Pickups.Pickup and not c.has_meta("loot_uid"):
			c.set_meta("loot_uid", uid)

## 最近的切出点位置（笑魇找暗点、粉笔箭头指引用）
func nearest_tear(pos: Vector3, max_d := 40.0):
	if noclip_mgr and noclip_mgr.has_method("_nearest"):
		return noclip_mgr._nearest(pos, max_d)
	if noclip_mgr and noclip_mgr.get("_tears") != null:
		var best = null
		var bd := max_d
		for t in noclip_mgr._tears:
			var d: float = t.node.global_position.distance_to(pos)
			if d < bd:
				bd = d
				best = t.node
		return best
	return null

func _on_tear_spawned(pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	if Net.is_server:
		var uid := tear_uid
		tear_uid += 1
		Net.rpc("_tear_spawn", uid, pos, normal, target, life)

func client_tear_spawn(uid: int, pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	if noclip_mgr == null:
		return
	noclip_mgr.spawn_tear(pos, normal, target, surface)

func get_spawn() -> Vector3:
	if Game.spawn_point != Vector3.INF:
		return Game.spawn_point
	return player_spawn

func is_safe_here(pos: Vector3) -> bool:
	for sp in safe_pts:
		if pos.distance_to(sp) < 6.0:
			return true
	return false

## 是否在亮处（灯光 7m 内，且本层不是熄灯类层级）
func is_lit(pos: Vector3) -> bool:
	if float(def.get("ambient_light", 0.5)) < 0.05:
		return false
	for lp in light_pts:
		if pos.distance_to(lp) < 7.0:
			return true
	return false

func _time_set(what: String) -> void:
	if not def.get("dnight", false):
		return
	match what:
		"day": day_timer = 0.0
		"night": day_timer = 240.0
