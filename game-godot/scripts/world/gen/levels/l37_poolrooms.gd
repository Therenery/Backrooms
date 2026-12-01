extends RefCounted
## Level 37「Sublimity」/ Poolrooms 生成器。
## 外观以 Wikidot 原页为准（backrooms-wiki.wikidot.com/level-37）：
##   · 整层是相互连通的房间与走廊，全部泡在不凉不热的浅水里；
##   · 绝大多数表面是洁白的陶瓷瓷砖，除了水本身的蓝绿色，没有第二种颜色；
##   · 瓷砖"干净得诡异"，彼此完全一样，找不到一丝磕碰；
##   · 水里有大量粗大的立柱，数量多到毫无实际用途；
##   · 灯从奇怪的角度打过来，有些区域整个泡在黑暗里；
##   · 部分台阶直接下到深水池底。
##
## 空间结构（114.4m 见方，层高 4.72m）：
##   南 / 北 / 东 / 西四条干爽瓷砖走道围成一圈，中央是一条 14m 宽的长堤
##   从南岸伸进水池，尽头接一块 38×10m 的岛台；岛台与两岸各有台阶下到
##   池底（池底 -1.15m，水面 -0.08m）。走道围出的两片大水池各 28×54m，
##   水里立着 20 根 1.3m 见方的瓷砖柱，柱头柱基加粗，一直顶到天花板。
##   四条走道上嵌着五间无灯的瓷砖偏室，门洞朝大厅，形成亮白反光与漆黑
##   洞口并置的明暗对比。
##
## 材质：白瓷砖 = porcelain_001 的 PBR 参数 + 程序生成的 8×8 瓷砖网格
## 反照率（每块 18.75cm，缝是浅灰）。墙、地、顶、柱、池壁、台阶共用同一
## 套材质，因此整层没有第二块"塑料白"。

# ---------------------------------------------------------------- 尺寸
const TW := 114.4
const WALL_H := 5.10
const CEIL_Y := 4.72
const WATER_Y := -0.08
const POOL_Y := -1.15
const POOL_BASE := -1.55
const DECK_THICK := 1.20
const TILE_M := 1.50

## 干区（顶面 y = 0）：[x0, z0, x1, z1]
const DECK_RECTS := [
	[0.8, 0.8, 113.6, 22.0],      # 北走道
	[0.8, 84.0, 113.6, 113.6],    # 南走道（出生点在这一侧的长堤上）
	[0.8, 22.0, 22.0, 84.0],      # 西走道
	[92.0, 22.0, 113.6, 84.0],    # 东走道
	[50.0, 40.0, 64.0, 84.0],     # 中央长堤
	[38.0, 30.0, 76.0, 40.0],     # 岛台
]

## 池底（顶面 y = POOL_Y）：[x0, z0, x1, z1]
const POOL_RECTS := [
	[22.0, 30.0, 50.0, 84.0],     # 西池
	[64.0, 30.0, 92.0, 84.0],     # 东池
	[22.0, 22.0, 92.0, 30.0],     # 北侧连通道
]

## 水中立柱：[x, z]
const COLUMNS := [
	[29.0, 26.0], [41.0, 26.0], [29.0, 46.0], [41.0, 46.0],
	[29.0, 62.0], [41.0, 62.0], [29.0, 78.0], [41.0, 78.0],
	[73.0, 26.0], [85.0, 26.0], [73.0, 46.0], [85.0, 46.0],
	[73.0, 62.0], [85.0, 62.0], [73.0, 78.0], [85.0, 78.0],
	[48.6, 52.0], [48.6, 70.0], [65.4, 52.0], [65.4, 70.0],
]

## 沿 Z 方向下水的台阶：[x0, x1, 池边 z, 方向]（方向 -1 = 往北下）
const STAIRS_Z := [
	[40.0, 47.0, 30.0, -1.0],
	[67.0, 74.0, 30.0, -1.0],
	[26.0, 33.0, 84.0, -1.0],
	[78.0, 85.0, 22.0, 1.0],
]

## 沿 X 方向下水的台阶：[z0, z1, 池边 x, 方向]（方向 -1 = 往西下）
const STAIRS_X := [
	[56.0, 63.0, 92.0, -1.0],
]

## 天花板灯槽所在的 z（沿 X 通长）
const STRIP_Z := [14.0, 30.0, 48.0, 66.0, 84.0, 102.0]

## 灯带发光段：[x0, x1]
const STRIP_SEGS := [
	[6.0, 30.0], [36.0, 60.0], [66.0, 90.0], [96.0, 110.0],
]

## 天花板横梁所在的 z
const BEAMS_Z := [22.0, 40.0, 58.0, 76.0, 94.0]

## 暗室：[x0, z0, x1, z1, 开口所在墙, 开口中心, 开口宽]
const CHAMBERS := [
	[30.0, 2.0, 46.0, 16.0, "s", 38.0, 4.4],
	[2.0, 52.0, 16.0, 66.0, "e", 59.0, 4.4],
	[98.0, 36.0, 112.0, 50.0, "w", 43.0, 4.4],
	[92.0, 96.0, 106.0, 110.0, "w", 103.0, 4.4],
]

const STAIR_STEPS := 7
const STAIR_RISE := 1.15 / 7.0
const STAIR_TREAD := 0.46
const STAIR_RUN := 7.0 * 0.46

const DOOR_H := 3.0

static var _tile_tex: ImageTexture = null

# =====================================================================================
# 入口
# =====================================================================================

static func build(lv) -> void:
	lv._init_grid_open()
	# 本层自己按池子铺水：全局水面会漫过干走道，而且水面高度只有一个。
	lv.def["water_h"] = 0.0
	# 白瓷砖天花，不要矿棉板吊顶和轻钢龙骨。
	lv.def["no_ceil"] = true
	# 通用细节系统靠 cell_walls 找"墙"。这层是几间大开阔厅，所有格间都
	# 没有墙；不置 false 的话它会在每 5.2m 的格边上贴一圈深色踢脚线和
	# 安全出口牌，白瓷砖大厅会立刻变成办公室。
	_clear_cell_walls(lv)
	lv.walk_bounds = Rect2(0.0, 0.0, TW, TW)
	# 水面在 -0.08，但泡水判定取 -0.42：干走道 y=0 不算落水，池底才算。
	lv.set_meta("water_y", -0.42)
	_tune_env(lv)

	var tile: StandardMaterial3D = _tile_material(lv)
	var tile_b := _new_builder(tile)
	var step_b := _new_builder(tile)
	var strip_b := _new_builder(_emissive_material())

	_build_shell(lv, tile_b)
	_build_decks(lv, tile_b)
	_build_steps(lv, step_b)
	_build_ramps(lv)
	_build_columns(lv, tile_b)
	_build_beams(lv, tile_b)
	_build_chambers(lv, tile_b, strip_b)
	_build_strips(lv, strip_b)
	_build_lights(lv)
	_build_water(lv)

	lv._commit_boxes(tile_b)
	_add_visual(lv, step_b)
	_add_visual(lv, strip_b, false)

	var pts: Array = _walk_points()
	_seed_walk_later(lv, pts)

	# 出生点：长堤南段，面朝北面的岛台、台阶和柱群。
	lv.spawn_cell = Vector3(57.2, 0.0, 74.0)
	lv.player_spawn = lv.spawn_cell + Vector3(0.0, 0.2, 0.0)
	lv.spawn_yaw = 0.0

	print("[L37] walk=", pts.size(), " columns=", COLUMNS.size(),
		" chambers=", CHAMBERS.size(), " strips=", STRIP_Z.size())
	_report(lv)

# =====================================================================================
# 环境
# =====================================================================================

static func _tune_env(lv) -> void:
	if lv.env == null:
		return
	var e: Environment = lv.env
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_sky_contribution = 0.0
	e.ambient_light_color = Color(0.64, 0.73, 0.79)
	e.ambient_light_energy = 0.34
	e.tonemap_exposure = 1.06
	e.background_color = Color(0.018, 0.026, 0.030)
	e.fog_enabled = true
	e.fog_light_color = Color(0.58, 0.70, 0.73)
	e.fog_density = 0.0065
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.0055
	e.volumetric_fog_albedo = Color(0.74, 0.83, 0.86)
	e.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	e.volumetric_fog_length = 46.0
	e.volumetric_fog_ambient_inject = 0.05
	e.volumetric_fog_sky_affect = 0.0
	e.ssao_enabled = true
	e.ssao_radius = 1.05
	e.ssao_intensity = 1.25
	e.ssao_power = 1.4
	e.ssil_enabled = false
	e.ssr_enabled = true
	e.ssr_max_steps = 24
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_hdr_threshold = 1.0
	e.adjustment_saturation = 1.03

# =====================================================================================
# 材质
# =====================================================================================

## 白瓷砖：porcelain_001 的 PBR 参数打底，反照率换成程序生成的 8×8 瓷砖网格。
## 单靠 porcelain_001 是一整块无接缝的白，近看像刷了漆的板；真正的泳池砖
## 每 18~20cm 就有一道浅灰缝，这道缝是整层最容易辨认的特征。
static func _tile_material(lv) -> StandardMaterial3D:
	var base: Material = lv._pbr("porcelain_001", TILE_M, Color(0.94, 0.97, 0.99),
		{"roughness": 0.42})
	var src: StandardMaterial3D = base as StandardMaterial3D
	var m: StandardMaterial3D = src.duplicate() as StandardMaterial3D
	m.albedo_texture = _tile_albedo()
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.uv1_scale = Vector3(1.0 / TILE_M, 1.0 / TILE_M, 1.0 / TILE_M)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 8.0
	m.normal_scale = 0.45
	m.roughness = 0.40
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## 512×512、8×8 块砖。缝占 2px（约 6mm），砖面亮度只差 ±0.4%——
## 原页说瓷砖"彼此完全一样"，差异再大就不像这一层了。
static func _tile_albedo() -> ImageTexture:
	if _tile_tex != null:
		return _tile_tex
	const PX := 512
	const N := 8
	var step: int = PX / N
	var img := Image.create(PX, PX, false, Image.FORMAT_RGB8)
	for ty in range(N):
		for tx in range(N):
			var k: float = 1.0 + (float((tx * 7 + ty * 13) % 5) - 2.0) * 0.004
			var c := Color(0.955 * k, 0.972 * k, 0.988 * k)
			img.fill_rect(Rect2i(tx * step, ty * step, step, step), c)
	var grout := Color(0.78, 0.81, 0.83)
	for i in range(N + 1):
		img.fill_rect(Rect2i(i * step - 1, 0, 2, PX), grout)
		img.fill_rect(Rect2i(0, i * step - 1, PX, 2), grout)
	img.generate_mipmaps()
	_tile_tex = ImageTexture.create_from_image(img)
	return _tile_tex

## 蓝绿色微澜水面。双面可见：站在池底抬头也要能看到水面。
static func _water_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.10, 0.56, 0.64, 0.65)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.metallic = 0.0
	m.metallic_specular = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission = Color(0.02, 0.12, 0.14)
	m.emission_energy_multiplier = 0.22
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func _emissive_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.90, 0.97, 1.0)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = Color(0.90, 0.97, 1.0)
	m.emission_energy_multiplier = 2.2
	return m

static func _new_builder(mat: Material) -> Geom.Builder:
	var b := Geom.Builder.new()
	b.mat = mat
	b.use_col = false
	b.vert_hash = 0.0
	b.want_uv = false
	b.want_tangents = false
	return b

static func _add_visual(lv, b: Geom.Builder, shadow := true) -> MeshInstance3D:
	if b.is_empty():
		return null
	var mi: MeshInstance3D = b.build(b.mat)
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mi)
	return mi

## 把所有格间标成"没有墙"，让 DetailBuilder 不去找墙面。
static func _clear_cell_walls(lv) -> void:
	var w: int = int(lv.W)
	var h: int = int(lv.H)
	for i in range(w):
		for j in range(h):
			if i + 1 < w:
				lv._set_wall(i, j, i + 1, j, false)
			if j + 1 < h:
				lv._set_wall(i, j, i, j + 1, false)

# =====================================================================================
# 外壳：外墙 + 白瓷砖天花 + 灯槽
# =====================================================================================

static func _build_shell(lv, b: Geom.Builder) -> void:
	# 四面外墙（0.8m 厚，把走道包在里面）
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(TW, WALL_H, 0.8))
	b.box(Vector3(0.0, 0.0, 113.6), Vector3(TW, WALL_H, TW))
	b.box(Vector3(0.0, 0.0, 0.8), Vector3(0.8, WALL_H, 113.6))
	b.box(Vector3(113.6, 0.0, 0.8), Vector3(TW, WALL_H, 113.6))

	# 天花板在灯槽处断开：先按灯槽切出条带，再补槽口的两条唇边。
	var edges: Array = [0.0]
	for z in STRIP_Z:
		edges.append(float(z) - 0.26)
		edges.append(float(z) + 0.26)
	edges.append(TW)
	var i := 0
	while i + 1 < edges.size():
		var z0: float = float(edges[i])
		var z1: float = float(edges[i + 1])
		if z1 - z0 > 0.02:
			b.box(Vector3(0.0, CEIL_Y, z0), Vector3(TW, WALL_H, z1))
		i += 2
	for z in STRIP_Z:
		var zc: float = float(z)
		b.box(Vector3(0.0, CEIL_Y - 0.10, zc - 0.26), Vector3(TW, CEIL_Y, zc - 0.18))
		b.box(Vector3(0.0, CEIL_Y - 0.10, zc + 0.18), Vector3(TW, CEIL_Y, zc + 0.26))

# =====================================================================================
# 地面 / 池底 / 台阶
# =====================================================================================

static func _floor_box(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float,
		top: float, thick: float) -> void:
	b.box(Vector3(x0, top - thick, z0), Vector3(x1, top, z1))

static func _build_decks(lv, b: Geom.Builder) -> void:
	for r in DECK_RECTS:
		_floor_box(b, float(r[0]), float(r[1]), float(r[2]), float(r[3]), 0.0, DECK_THICK)
	for r in POOL_RECTS:
		_floor_box(b, float(r[0]), float(r[1]), float(r[2]), float(r[3]),
			POOL_Y, POOL_Y - POOL_BASE)

## 台阶只做视觉：踏面 0.46m、踢面 0.164m，玩家的碰撞交给下面那条隐形坡道。
static func _build_steps(lv, b: Geom.Builder) -> void:
	for s in STAIRS_Z:
		var x0: float = float(s[0])
		var x1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		for k in range(STAIR_STEPS):
			var top: float = -float(k) * STAIR_RISE
			var za: float = edge + dir * float(k) * STAIR_TREAD
			var zb: float = edge + dir * float(k + 1) * STAIR_TREAD
			b.box(Vector3(x0, POOL_BASE, minf(za, zb)), Vector3(x1, top, maxf(za, zb)))
	for s in STAIRS_X:
		var z0: float = float(s[0])
		var z1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		for k in range(STAIR_STEPS):
			var top: float = -float(k) * STAIR_RISE
			var xa: float = edge + dir * float(k) * STAIR_TREAD
			var xb: float = edge + dir * float(k + 1) * STAIR_TREAD
			b.box(Vector3(minf(xa, xb), POOL_BASE, z0), Vector3(maxf(xa, xb), top, z1))

## 台阶碰撞：一块贴着踏面鼻线的斜面，玩家按住 W 就能走下去、也能走回来。
static func _build_ramps(lv) -> void:
	for s in STAIRS_Z:
		var x0: float = float(s[0])
		var x1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		var z_low: float = edge + dir * STAIR_RUN
		_ramp_quad(lv, Vector3(x0, 0.0, edge), Vector3(x1, 0.0, edge),
			Vector3(x1, POOL_Y, z_low), Vector3(x0, POOL_Y, z_low))
	for s in STAIRS_X:
		var z0: float = float(s[0])
		var z1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		var x_low: float = edge + dir * STAIR_RUN
		_ramp_quad(lv, Vector3(edge, 0.0, z0), Vector3(edge, 0.0, z1),
			Vector3(x_low, POOL_Y, z1), Vector3(x_low, POOL_Y, z0))

## 四角按"从上方看顺时针"排列，保证正面朝上。
static func _ramp_quad(lv, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var builder := Geom.Builder.new()
	builder.mat = null
	builder.want_uv = false
	builder.want_tangents = false
	builder.quad(a, b, c, d, Vector3.UP)
	var mi: MeshInstance3D = builder.build(null)
	mi.visible = false
	lv.add_child(mi)
	mi.add_child(Geom.add_collision(mi))

# =====================================================================================
# 立柱 / 横梁
# =====================================================================================

static func _build_columns(lv, b: Geom.Builder) -> void:
	for c in COLUMNS:
		var cx: float = float(c[0])
		var cz: float = float(c[1])
		# 柱基：比柱身宽 0.3m，出水 0.4m，像真的泳池柱脚。
		b.box(Vector3(cx - 0.95, POOL_Y, cz - 0.95),
			Vector3(cx + 0.95, POOL_Y + 0.45, cz + 0.95))
		# 柱身 1.32m 见方，一路顶到柱帽。
		b.box(Vector3(cx - 0.66, POOL_Y + 0.45, cz - 0.66),
			Vector3(cx + 0.66, CEIL_Y - 0.38, cz + 0.66))
		# 柱帽
		b.box(Vector3(cx - 0.84, CEIL_Y - 0.38, cz - 0.84),
			Vector3(cx + 0.84, CEIL_Y, cz + 0.84))

static func _build_beams(lv, b: Geom.Builder) -> void:
	for z in BEAMS_Z:
		var zc: float = float(z)
		b.box(Vector3(0.8, CEIL_Y - 0.66, zc - 0.30),
			Vector3(113.6, CEIL_Y, zc + 0.30))

# =====================================================================================
# 暗室
# =====================================================================================

static func _build_chambers(lv, b: Geom.Builder, strip_b: Geom.Builder) -> void:
	for ch in CHAMBERS:
		var x0: float = float(ch[0])
		var z0: float = float(ch[1])
		var x1: float = float(ch[2])
		var z1: float = float(ch[3])
		var side: String = str(ch[4])
		var c: float = float(ch[5])
		var w: float = float(ch[6])
		var t := 0.35
		# 与开口无关的三面墙
		if side != "n":
			b.box(Vector3(x0, 0.0, z0), Vector3(x1, WALL_H, z0 + t))
		if side != "s":
			b.box(Vector3(x0, 0.0, z1 - t), Vector3(x1, WALL_H, z1))
		if side != "w":
			b.box(Vector3(x0, 0.0, z0 + t), Vector3(x0 + t, WALL_H, z1 - t))
		if side != "e":
			b.box(Vector3(x1 - t, 0.0, z0 + t), Vector3(x1, WALL_H, z1 - t))
		# 开口所在的那面墙：左垛 + 右垛 + 门楣
		match side:
			"s":
				b.box(Vector3(x0, 0.0, z1 - t), Vector3(c - w * 0.5, WALL_H, z1))
				b.box(Vector3(c + w * 0.5, 0.0, z1 - t), Vector3(x1, WALL_H, z1))
				b.box(Vector3(c - w * 0.5, DOOR_H, z1 - t),
					Vector3(c + w * 0.5, WALL_H, z1))
			"n":
				b.box(Vector3(x0, 0.0, z0), Vector3(c - w * 0.5, WALL_H, z0 + t))
				b.box(Vector3(c + w * 0.5, 0.0, z0), Vector3(x1, WALL_H, z0 + t))
				b.box(Vector3(c - w * 0.5, DOOR_H, z0),
					Vector3(c + w * 0.5, WALL_H, z0 + t))
			"e":
				b.box(Vector3(x1 - t, 0.0, z0), Vector3(x1, WALL_H, c - w * 0.5))
				b.box(Vector3(x1 - t, 0.0, c + w * 0.5), Vector3(x1, WALL_H, z1))
				b.box(Vector3(x1 - t, DOOR_H, c - w * 0.5),
					Vector3(x1, WALL_H, c + w * 0.5))
			"w":
				b.box(Vector3(x0, 0.0, z0), Vector3(x0 + t, WALL_H, c - w * 0.5))
				b.box(Vector3(x0, 0.0, c + w * 0.5), Vector3(x0 + t, WALL_H, z1))
				b.box(Vector3(x0, DOOR_H, c - w * 0.5),
					Vector3(x0 + t, WALL_H, c + w * 0.5))
		# 室内低吊顶：3.15m，和 4.72m 的大厅拉开层次
		b.box(Vector3(x0 + t, 3.15, z0 + t), Vector3(x1 - t, WALL_H, z1 - t))
		# 门套（凸出墙面 6cm）+ 门楣灯带
		var hw: float = w * 0.5
		var jt := 0.14
		var pf := 0.06
		match side:
			"s":
				b.box(Vector3(c - hw - jt, 0.0, z1), Vector3(c - hw, DOOR_H + jt, z1 + pf))
				b.box(Vector3(c + hw, 0.0, z1), Vector3(c + hw + jt, DOOR_H + jt, z1 + pf))
				b.box(Vector3(c - hw - jt, DOOR_H, z1),
					Vector3(c + hw + jt, DOOR_H + jt, z1 + pf))
				strip_b.box(Vector3(c - hw - 0.15, DOOR_H + 0.20, z1 + 0.02),
					Vector3(c + hw + 0.15, DOOR_H + 0.30, z1 + 0.09))
			"n":
				b.box(Vector3(c - hw - jt, 0.0, z0 - pf),
					Vector3(c - hw, DOOR_H + jt, z0))
				b.box(Vector3(c + hw, 0.0, z0 - pf),
					Vector3(c + hw + jt, DOOR_H + jt, z0))
				b.box(Vector3(c - hw - jt, DOOR_H, z0 - pf),
					Vector3(c + hw + jt, DOOR_H + jt, z0))
				strip_b.box(Vector3(c - hw - 0.15, DOOR_H + 0.20, z0 - 0.09),
					Vector3(c + hw + 0.15, DOOR_H + 0.30, z0 - 0.02))
			"e":
				b.box(Vector3(x1, 0.0, c - hw - jt), Vector3(x1 + pf, DOOR_H + jt, c - hw))
				b.box(Vector3(x1, 0.0, c + hw), Vector3(x1 + pf, DOOR_H + jt, c + hw + jt))
				b.box(Vector3(x1, DOOR_H, c - hw - jt),
					Vector3(x1 + pf, DOOR_H + jt, c + hw + jt))
				strip_b.box(Vector3(x1 + 0.02, DOOR_H + 0.20, c - hw - 0.15),
					Vector3(x1 + 0.09, DOOR_H + 0.30, c + hw + 0.15))
			"w":
				b.box(Vector3(x0 - pf, 0.0, c - hw - jt), Vector3(x0, DOOR_H + jt, c - hw))
				b.box(Vector3(x0 - pf, 0.0, c + hw), Vector3(x0, DOOR_H + jt, c + hw + jt))
				b.box(Vector3(x0 - pf, DOOR_H, c - hw - jt),
					Vector3(x0, DOOR_H + jt, c + hw + jt))
				strip_b.box(Vector3(x0 - 0.09, DOOR_H + 0.20, c - hw - 0.15),
					Vector3(x0 - 0.02, DOOR_H + 0.30, c + hw + 0.15))

# =====================================================================================
# 灯带与光源
# =====================================================================================

static func _build_strips(lv, b: Geom.Builder) -> void:
	for z in STRIP_Z:
		var zc: float = float(z)
		for seg in STRIP_SEGS:
			var x0: float = float(seg[0])
			var x1: float = float(seg[1])
			b.box(Vector3(x0, CEIL_Y - 0.06, zc - 0.17),
				Vector3(x1, CEIL_Y - 0.005, zc + 0.17))

static func _build_lights(lv) -> void:
	var lx := [24.0, 57.0, 90.0]
	for z in STRIP_Z:
		for x in lx:
			_lamp(lv, Vector3(float(x), CEIL_Y - 0.40, float(z)), 2.2, 20.0)
	# 门洞外各一盏小灯：亮处渗进暗室，洞口才显得深。
	for ch in CHAMBERS:
		var x0: float = float(ch[0])
		var z0: float = float(ch[1])
		var x1: float = float(ch[2])
		var z1: float = float(ch[3])
		var side: String = str(ch[4])
		var c: float = float(ch[5])
		match side:
			"s":
				_lamp(lv, Vector3(c, DOOR_H + 0.05, z1 + 1.0), 0.95, 7.0)
			"n":
				_lamp(lv, Vector3(c, DOOR_H + 0.05, z0 - 1.0), 0.95, 7.0)
			"e":
				_lamp(lv, Vector3(x1 + 1.0, DOOR_H + 0.05, c), 0.95, 7.0)
			"w":
				_lamp(lv, Vector3(x0 - 1.0, DOOR_H + 0.05, c), 0.95, 7.0)
	# 发光灯带已经自己画了几何，通用细节系统不用再补圆吸顶灯。
	lv.light_pts.clear()

static func _lamp(lv, pos: Vector3, energy: float, rng: float) -> void:
	var l: OmniLight3D = lv._make_light(pos, false)
	l.light_color = Color(0.90, 0.97, 1.0)
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 0.80
	l.shadow_enabled = false

# =====================================================================================
# 水面
# =====================================================================================

static func _water_h(x: float, z: float) -> float:
	return WATER_Y + 0.014 * sin(x * 0.55 + z * 0.21) \
		+ 0.010 * sin(x * 0.23 - z * 0.47 + 1.7)

static func _water_n(x: float, z: float) -> Vector3:
	var dx: float = 0.014 * 0.55 * cos(x * 0.55 + z * 0.21) \
		+ 0.010 * 0.23 * cos(x * 0.23 - z * 0.47 + 1.7)
	var dz: float = 0.014 * 0.21 * cos(x * 0.55 + z * 0.21) \
		- 0.010 * 0.47 * cos(x * 0.23 - z * 0.47 + 1.7)
	return Vector3(-dx, 1.0, -dz).normalized()

static func _build_water(lv) -> void:
	var mat := _water_material()
	var b := _new_builder(mat)
	for r in POOL_RECTS:
		_water_rect(b, float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	var mi: MeshInstance3D = b.build(mat)
	mi.name = "L37Water"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mi)

## 2m 网格，带 1~1.5cm 的缓慢起伏：完全平的水面在 SSR 下像一块玻璃板。
static func _water_rect(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float) -> void:
	var nx: int = maxi(1, int(ceil((x1 - x0) / 2.0)))
	var nz: int = maxi(1, int(ceil((z1 - z0) / 2.0)))
	for i in range(nx):
		for j in range(nz):
			var xa: float = lerpf(x0, x1, float(i) / float(nx))
			var xb: float = lerpf(x0, x1, float(i + 1) / float(nx))
			var za: float = lerpf(z0, z1, float(j) / float(nz))
			var zb: float = lerpf(z0, z1, float(j + 1) / float(nz))
			var p00 := Vector3(xa, _water_h(xa, za), za)
			var p10 := Vector3(xb, _water_h(xb, za), za)
			var p11 := Vector3(xb, _water_h(xb, zb), zb)
			var p01 := Vector3(xa, _water_h(xa, zb), zb)
			b.tri_n(p00, p10, p11, _water_n(xa, za), _water_n(xb, za), _water_n(xb, zb))
			b.tri_n(p00, p11, p01, _water_n(xa, za), _water_n(xb, zb), _water_n(xa, zb))

# =====================================================================================
# 可行走点（延迟一帧写入，避开通用细节系统撒纸箱/垃圾桶）
# =====================================================================================

static func _walk_points() -> Array:
	var pts: Array = []
	for r in DECK_RECTS:
		_grid_points(pts, float(r[0]), float(r[1]), float(r[2]), float(r[3]), 4.0, 0.0, 1.2)
	for r in POOL_RECTS:
		_grid_points(pts, float(r[0]), float(r[1]), float(r[2]), float(r[3]),
			5.0, POOL_Y, 1.6)
	for s in STAIRS_Z:
		var x0: float = float(s[0])
		var x1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		for k in range(1, STAIR_STEPS):
			var t: float = float(k) / float(STAIR_STEPS)
			pts.append(Vector3((x0 + x1) * 0.5, -t * 1.15, edge + dir * t * STAIR_RUN))
	for s in STAIRS_X:
		var z0: float = float(s[0])
		var z1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		for k in range(1, STAIR_STEPS):
			var t: float = float(k) / float(STAIR_STEPS)
			pts.append(Vector3(edge + dir * t * STAIR_RUN, -t * 1.15, (z0 + z1) * 0.5))
	for ch in CHAMBERS:
		var x0: float = float(ch[0]) + 0.9
		var z0: float = float(ch[1]) + 0.9
		var x1: float = float(ch[2]) - 0.9
		var z1: float = float(ch[3]) - 0.9
		_grid_points(pts, x0, z0, x1, z1, 3.0, 0.0, 0.5)
	return pts

static func _grid_points(pts: Array, x0: float, z0: float, x1: float, z1: float,
		step: float, y: float, margin: float) -> void:
	var x: float = x0 + margin
	while x <= x1 - margin + 0.001:
		var z: float = z0 + margin
		while z <= z1 - margin + 0.001:
			if y < 0.0 and _on_dry(x, z):
				z += step
				continue
			pts.append(Vector3(x, y, z))
			z += step
		x += step

## 池底网格点要跳过岛台/长堤：那些 xz 位置的水底在实体地板下面。
static func _on_dry(x: float, z: float) -> bool:
	for r in DECK_RECTS:
		if x > float(r[0]) - 0.2 and x < float(r[2]) + 0.2 \
				and z > float(r[1]) - 0.2 and z < float(r[3]) + 0.2:
			return true
	return false

static func _seed_walk_later(lv, pts: Array) -> void:
	var w := WalkSeed.new()
	w.target = lv
	w.pts = pts
	lv.add_child(w)

class WalkSeed extends Node3D:
	var target: Node
	var pts: Array = []
	var _done := false

	func _process(_delta: float) -> void:
		if _done:
			return
		_done = true
		if is_instance_valid(target):
			target.walk_pts.clear()
			target.walk_pts.append_array(pts)
			target.set_meta("walk_points", target.walk_pts)
		queue_free()

# =====================================================================================
# 诊断
# =====================================================================================

static func _report(lv) -> void:
	var meshes := 0
	var lights := 0
	for c in lv.get_children():
		if c is MeshInstance3D:
			meshes += 1
		elif c is OmniLight3D:
			lights += 1
	print("[L37] meshes=", meshes, " lights=", lights)
