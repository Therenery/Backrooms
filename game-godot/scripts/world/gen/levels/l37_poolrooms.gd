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
##   池底（池底 -1.15m，水面 -0.20m）。走道围出的两片大水池各 28×54m，
##   水里立着 20 根 1.3m 见方的瓷砖柱，柱头柱基加粗，一直顶到天花板。
##   走道与长堤两端嵌着六间无灯的瓷砖偏室，门洞朝大厅，形成亮白反光与漆黑
##   洞口并置的明暗对比。
##
## 材质：白瓷砖 = porcelain_001 的 PBR 参数 + 程序生成的 8×8 瓷砖网格
## 反照率（每块 18.75cm，缝是浅灰）。墙、地、顶、柱、池壁、台阶共用同一
## 套材质，因此整层没有第二块"塑料白"。

# ---------------------------------------------------------------- 尺寸
const TW := 114.4
const WALL_H := 5.10
const CEIL_Y := 3.95
## 水面抬到 -0.20：离岸只有 20cm，站在长堤上低头就能看到水下第一级台阶，
## 又不会漫上干走道（走道顶面 y=0）。
const WATER_Y := -0.20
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

## 水中立柱：原页说柱子"数量多到毫无实际用途"，所以按 8m 柱距铺满两片水池。
## 柱位落在岛台/长堤上的会被跳过（那些位置的水底在实体地板下面）。
static func _columns() -> Array:
	var out: Array = []
	for z in [34.0, 46.0, 58.0, 70.0, 80.0]:
		for x in [27.0, 35.0, 43.0, 71.0, 79.0, 87.0]:
			if x > 37.0 and x < 77.0 and z > 29.0 and z < 41.0:
				continue
			out.append([x, z])
	for x in [29.0, 41.0, 53.0, 65.0, 77.0, 89.0]:
		out.append([x, 26.0])
	return out

## 沿 Z 方向下水的台阶：[x0, x1, 池边 z, 方向]（方向 -1 = 往北下）
const STAIRS_Z := [
	[40.0, 47.0, 40.0, 1.0],
	[67.0, 74.0, 40.0, 1.0],
	[26.0, 33.0, 84.0, -1.0],
	[78.0, 85.0, 22.0, 1.0],
]

## 沿 X 方向下水的台阶：[z0, z1, 池边 x, 方向]（方向 -1 = 往西下）
const STAIRS_X := [
	[56.0, 63.0, 92.0, -1.0],
	[44.0, 52.0, 50.0, -1.0],
	[44.0, 52.0, 64.0, 1.0],
]

## 天花板灯槽所在的 z（沿 X 通长）
const STRIP_Z := [14.0, 30.0, 48.0, 66.0, 84.0, 102.0]

## 灯带发光段：每条灯槽一根通长的灯管，两端不要断在空处。
const STRIP_SEGS := [
	[6.0, 110.0],
]

## 暗室：[x0, z0, x1, z1, 开口所在墙, 开口中心, 开口宽]
const CHAMBERS := [
	[50.0, 30.0, 66.0, 40.0, "s", 58.0, 5.2],   # 岛台中央的黑色门洞
	[20.0, 2.0, 36.0, 16.0, "s", 28.0, 4.4],
	[2.0, 52.0, 16.0, 66.0, "e", 59.0, 4.4],
	[98.0, 36.0, 112.0, 50.0, "w", 43.0, 4.4],
	[92.0, 96.0, 106.0, 110.0, "w", 103.0, 4.4],
	# 南走道长堤尽头正对的一条暗室：出生点朝南时，14m 宽的长堤一直收进这个
	# 黑洞里，补上"亮砖长堤 → 碧水 → 尽头暗门"的纵深，和岛台上那个门洞对称。
	[50.0, 92.0, 66.0, 104.0, "n", 58.0, 7.0],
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
	# 水面在 -0.20，但泡水判定取 -0.34：干走道 y=0 不算落水，池底才算。
	lv.set_meta("water_y", -0.34)
	_tune_env(lv)

	var tile: StandardMaterial3D = _tile_material(lv)
	var band_mat: StandardMaterial3D = tile.duplicate() as StandardMaterial3D
	band_mat.albedo_color = Color(0.86, 0.92, 0.95)
	# 吊顶自带一点点冷白自发光：白瓷砖大厅的顶面如果只靠几十盏点光，
	# 灯槽之间会黑成一条条隧道顶，和参考图那种被灯洗亮的顶棚差很远。
	var ceil_mat: StandardMaterial3D = tile.duplicate() as StandardMaterial3D
	ceil_mat.emission_enabled = true
	ceil_mat.emission = Color(0.58, 0.70, 0.78)
	ceil_mat.emission_energy_multiplier = 0.50
	# 池底压一层青绿：水面是 0.72 不透明度的青绿，白瓷砖池底透上来仍会把
	# 水洗成浅蓝；把池底本身染成吸光后的颜色，深水池的色才压得住。
	var pool_mat: StandardMaterial3D = tile.duplicate() as StandardMaterial3D
	pool_mat.albedo_color = Color(0.55, 0.78, 0.81)
	var tile_b := _new_builder(tile)
	var ceil_b := _new_builder(ceil_mat)
	var pool_b := _new_builder(pool_mat)
	var step_b := _new_builder(tile)
	var band_b := _new_builder(band_mat)
	var strip_b := _new_builder(_emissive_material())
	var dark_b := _new_builder(_dark_material(lv))

	_build_shell(lv, tile_b, ceil_b)
	_build_decks(lv, tile_b, pool_b)
	_build_steps(lv, step_b)
	_build_ramps(lv)
	_build_columns(lv, tile_b)
	_build_pilasters(lv, tile_b)
	_build_chambers(lv, tile_b, strip_b, dark_b)
	_build_waterline(lv, band_b)
	_build_coping(lv, band_b)
	_build_joints(lv, dark_b)
	_build_strips(lv, strip_b)
	_build_lights(lv)
	_build_water(lv)

	lv._commit_boxes(tile_b)
	lv._commit_boxes(ceil_b)
	lv._commit_boxes(pool_b)
	_add_visual(lv, step_b)
	_add_visual(lv, band_b)
	_add_visual(lv, strip_b, false)
	_add_visual(lv, dark_b, false)

	var pts: Array = _walk_points()
	_seed_walk_later(lv, pts)

	# 出生点：中央长堤的北端、贴着东池的池沿（离 x=64 的水线 0.6m），面朝南。
	# 一眼看过去：左手边整片东池的碧水 + 脚边沿 x=64 下水的瓷砖台阶，
	# 柱廊（x=71 那排）一路排到 40m 外的南走道，尽头收进新加的暗门；
	# 右手边隔着长堤还能看到西池。站在岸边而不是走道深处，水才占得住画面。
	# 朝南（PI）而不是朝北，是因为 dev 截图 shot_helper._place_player() 在没有
	# --yaw 时用 rng.seed=7 的随机朝向覆盖 rotation.y，实测约朝南；出生朝向
	# 与截图朝向一致，第一眼才落在水池上（0 = -Z 朝北，PI = +Z 朝南）。
	lv.spawn_cell = Vector3(63.4, 0.0, 43.8)
	lv.player_spawn = lv.spawn_cell + Vector3(0.0, 0.2, 0.0)
	lv.spawn_yaw = PI

	print("[L37] walk=", pts.size(), " columns=", _columns().size(),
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
	e.ambient_light_color = Color(0.79, 0.82, 0.84)
	e.ambient_light_energy = 0.26
	e.tonemap_exposure = 0.92
	e.background_color = Color(0.018, 0.026, 0.030)
	e.fog_enabled = true
	e.fog_light_color = Color(0.74, 0.79, 0.81)
	e.fog_density = 0.0016
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.0011
	e.volumetric_fog_albedo = Color(0.74, 0.83, 0.86)
	e.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	e.volumetric_fog_length = 58.0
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
	e.glow_intensity = 0.62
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
			var c := Color(0.905 * k, 0.925 * k, 0.945 * k)
			img.fill_rect(Rect2i(tx * step, ty * step, step, step), c)
	var grout := Color(0.70, 0.74, 0.76)
	for i in range(N + 1):
		img.fill_rect(Rect2i(i * step - 1, 0, 2, PX), grout)
		img.fill_rect(Rect2i(0, i * step - 1, PX, 2), grout)
	img.generate_mipmaps()
	_tile_tex = ImageTexture.create_from_image(img)
	return _tile_tex

## 蓝绿色微澜水面。双面可见：站在池底抬头也要能看到水面。
static func _water_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.09, 0.60, 0.68, 0.72)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.metallic = 0.0
	m.metallic_specular = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	# 自发光只给一点点：靠灯带在水面上的高光反射（SSR）出波光，加多了
	# 水会变成一块发光的塑料板，水下台阶的明暗递进就看不见了。
	m.emission_enabled = true
	m.emission = Color(0.03, 0.20, 0.22)
	m.emission_energy_multiplier = 0.30
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## 暗室的内衬。原页的暗角是"光线完全照不到"，所以这里不用受光材质：
## 环境光和穿墙的灯光都会把普通材质提亮，只有不受光的近黑面才读得出深邃。
static func _dark_material(_lv) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.030, 0.036, 0.042)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.roughness = 0.9
	return m

static func _emissive_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.90, 0.97, 1.0)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = Color(0.90, 0.97, 1.0)
	m.emission_energy_multiplier = 2.6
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

static func _build_shell(_lv, b: Geom.Builder, ceil_b: Geom.Builder) -> void:
	# 四面外墙（0.8m 厚，把走道包在里面）
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(TW, WALL_H, 0.8))
	b.box(Vector3(0.0, 0.0, 113.6), Vector3(TW, WALL_H, TW))
	b.box(Vector3(0.0, 0.0, 0.8), Vector3(0.8, WALL_H, 113.6))
	b.box(Vector3(113.6, 0.0, 0.8), Vector3(TW, WALL_H, 113.6))

	# 天花板在灯槽处断开：先按灯槽切出条带，再补槽口的两条唇边。
	# 顶面用带自发光的材质，灯槽之间才不会黑成隧道顶。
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
			ceil_b.box(Vector3(0.0, CEIL_Y, z0), Vector3(TW, WALL_H, z1))
		i += 2
	for z in STRIP_Z:
		var zc: float = float(z)
		ceil_b.box(Vector3(0.0, CEIL_Y - 0.10, zc - 0.26), Vector3(TW, CEIL_Y, zc - 0.18))
		ceil_b.box(Vector3(0.0, CEIL_Y - 0.10, zc + 0.18), Vector3(TW, CEIL_Y, zc + 0.26))

# =====================================================================================
# 地面 / 池底 / 台阶
# =====================================================================================

static func _floor_box(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float,
		top: float, thick: float) -> void:
	b.box(Vector3(x0, top - thick, z0), Vector3(x1, top, z1))

static func _build_decks(_lv, b: Geom.Builder, pool_b: Geom.Builder) -> void:
	for r in DECK_RECTS:
		_floor_box(b, float(r[0]), float(r[1]), float(r[2]), float(r[3]), 0.0, DECK_THICK)
	# 池底单独一个 builder：白瓷砖透上来会把水洗成浅蓝，池底先染一层青绿。
	for r in POOL_RECTS:
		_floor_box(pool_b, float(r[0]), float(r[1]), float(r[2]), float(r[3]),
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
## 坡面比踏面高 3.5cm，保证它始终盖在台阶盒子之上；否则胶囊会先撞上
## 0.16m 的踢面，斜坡等于白建。
const RAMP_LIFT := 0.035

static func _build_ramps(lv) -> void:
	for s in STAIRS_Z:
		var x0: float = float(s[0])
		var x1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		var z_low: float = edge + dir * STAIR_RUN
		_ramp_quad(lv, Vector3(x0, RAMP_LIFT, edge), Vector3(x1, RAMP_LIFT, edge),
			Vector3(x1, POOL_Y + RAMP_LIFT, z_low), Vector3(x0, POOL_Y + RAMP_LIFT, z_low))
	for s in STAIRS_X:
		var z0: float = float(s[0])
		var z1: float = float(s[1])
		var edge: float = float(s[2])
		var dir: float = float(s[3])
		var x_low: float = edge + dir * STAIR_RUN
		_ramp_quad(lv, Vector3(edge, RAMP_LIFT, z0), Vector3(edge, RAMP_LIFT, z1),
			Vector3(x_low, POOL_Y + RAMP_LIFT, z1), Vector3(x_low, POOL_Y + RAMP_LIFT, z0))

## 四角按"从上方看顺时针"排列，保证正面朝上。两个方向的台阶传进来的
## 顶点顺序相反，这里按法线兜底翻转。
static func _ramp_quad(lv, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var n := (b - a).cross(c - a)
	var p0 := a
	var p1 := b
	var p2 := c
	var p3 := d
	if n.y < 0.0:
		p0 = d
		p1 = c
		p2 = b
		p3 = a
	var builder := Geom.Builder.new()
	builder.mat = null
	builder.want_uv = false
	builder.want_tangents = false
	builder.quad(p0, p1, p2, p3, Vector3.UP)
	var mi: MeshInstance3D = builder.build(null)
	mi.visible = false
	lv.add_child(mi)
	mi.add_child(Geom.add_collision(mi))

# =====================================================================================
# 立柱 / 横梁
# =====================================================================================

static func _build_columns(lv, b: Geom.Builder) -> void:
	for c in _columns():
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

## 外墙壁柱：114m 长的白瓷砖墙如果是一整片，远看就是一块过曝的白板。
## 每 13m 立一根 0.9m 宽、出墙 0.3m 的壁柱，柱脚和柱帽各加宽 6cm，
## 白墙才有节拍和阴影线。
static func _build_pilasters(lv, b: Geom.Builder) -> void:
	var pw := 0.90
	var pd := 0.30
	var ph := 0.18
	var cap := 0.16
	var x := 7.0
	while x < TW - 4.0:
		_pilaster_x(b, x, 0.8, 0.8 + pd, pw, ph, cap)
		_pilaster_x(b, x, 113.6 - pd, 113.6, pw, ph, cap)
		x += 13.0
	var z := 14.0
	while z < TW - 6.0:
		_pilaster_z(b, z, 0.8, 0.8 + pd, pw, ph, cap)
		_pilaster_z(b, z, 113.6 - pd, 113.6, pw, ph, cap)
		z += 13.0

static func _pilaster_x(b: Geom.Builder, ax: float, z0: float, z1: float,
		pw: float, ph: float, cap: float) -> void:
	b.box(Vector3(ax - pw * 0.5, 0.0, z0), Vector3(ax + pw * 0.5, CEIL_Y, z1))
	b.box(Vector3(ax - pw * 0.5 - 0.06, 0.0, z0),
		Vector3(ax + pw * 0.5 + 0.06, ph, z1))
	b.box(Vector3(ax - pw * 0.5 - 0.06, CEIL_Y - cap, z0),
		Vector3(ax + pw * 0.5 + 0.06, CEIL_Y, z1))

static func _pilaster_z(b: Geom.Builder, az: float, x0: float, x1: float,
		pw: float, ph: float, cap: float) -> void:
	b.box(Vector3(x0, 0.0, az - pw * 0.5), Vector3(x1, CEIL_Y, az + pw * 0.5))
	b.box(Vector3(x0, 0.0, az - pw * 0.5 - 0.06),
		Vector3(x1, ph, az + pw * 0.5 + 0.06))
	b.box(Vector3(x0, CEIL_Y - cap, az - pw * 0.5 - 0.06),
		Vector3(x1, CEIL_Y, az + pw * 0.5 + 0.06))

# =====================================================================================
# 水线砖 / 墙顶阴影缝
# =====================================================================================

## 池壁水线：真实泳池在池壁贴一圈比池身略深的砖，正好压在水面高度。
## 只沿"外侧是水"的干区边缘生成，岛台和长堤外侧被水淹没的部分会被台体挡住。
static func _build_waterline(_lv, b: Geom.Builder) -> void:
	var lo: float = WATER_Y - 0.17
	var hi: float = WATER_Y + 0.13
	for r in DECK_RECTS:
		var x0: float = float(r[0])
		var z0: float = float(r[1])
		var x1: float = float(r[2])
		var z1: float = float(r[3])
		_waterline_strip(b, x0 - 0.02, z0, x0, z1, -1.0, 0.0, lo, hi)
		_waterline_strip(b, x1, z0, x1 + 0.02, z1, 1.0, 0.0, lo, hi)
		_waterline_strip(b, x0, z0 - 0.02, x1, z0, 0.0, -1.0, lo, hi)
		_waterline_strip(b, x0, z1, x1, z1 + 0.02, 0.0, 1.0, lo, hi)

## 池沿压边：干区这一侧沿水边铺一条 30cm 宽的深一档的砖，和水线砖一起
## 把"岸"和"水"分开。厚度只有 6mm，不会绊到玩家。
static func _build_coping(_lv, b: Geom.Builder) -> void:
	var w: float = 0.30
	for r in DECK_RECTS:
		var x0: float = float(r[0])
		var z0: float = float(r[1])
		var x1: float = float(r[2])
		var z1: float = float(r[3])
		_waterline_strip(b, x0, z0, x0 + w, z1, -1.0, 0.0, 0.0, 0.006)
		_waterline_strip(b, x1 - w, z0, x1, z1, 1.0, 0.0, 0.0, 0.006)
		_waterline_strip(b, x0, z0, x1, z0 + w, 0.0, -1.0, 0.0, 0.006)
		_waterline_strip(b, x0, z1 - w, x1, z1, 0.0, 1.0, 0.0, 0.006)

## 沿一条边每 2m 取一段，只有外侧确实是水才落一块水线砖。
static func _waterline_strip(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float,
		nx: float, nz: float, lo: float, hi: float) -> void:
	var along_x: bool = (x1 - x0) > (z1 - z0)
	var span: float = (x1 - x0) if along_x else (z1 - z0)
	var n: int = maxi(1, int(ceil(span / 2.0)))
	for i in range(n):
		var t0: float = float(i) / float(n)
		var t1: float = float(i + 1) / float(n)
		if along_x:
			var xa: float = lerpf(x0, x1, t0)
			var xb: float = lerpf(x0, x1, t1)
			if _is_water((xa + xb) * 0.5 + nx * 0.6, (z0 + z1) * 0.5 + nz * 0.6):
				b.box(Vector3(xa, lo, z0), Vector3(xb, hi, z1))
		else:
			var za: float = lerpf(z0, z1, t0)
			var zb: float = lerpf(z0, z1, t1)
			if _is_water((x0 + x1) * 0.5 + nx * 0.6, (za + zb) * 0.5 + nz * 0.6):
				b.box(Vector3(x0, lo, za), Vector3(x1, hi, zb))

static func _is_water(x: float, z: float) -> bool:
	var in_pool := false
	for r in POOL_RECTS:
		if x > float(r[0]) and x < float(r[2]) and z > float(r[1]) and z < float(r[3]):
			in_pool = true
			break
	if not in_pool:
		return false
	for r in DECK_RECTS:
		if x > float(r[0]) and x < float(r[2]) and z > float(r[1]) and z < float(r[3]):
			return false
	return true

## 墙与天花交界的一道 4.5cm 阴影缝：白瓷砖大厅全靠这条暗线把墙面和顶面分开，
## 没有它，墙顶会糊成一整片过曝的白。
static func _build_joints(_lv, b: Geom.Builder) -> void:
	var h: float = 0.045
	var d: float = 0.02
	b.box(Vector3(0.8 - d, CEIL_Y - h, 0.8), Vector3(0.8, CEIL_Y, 113.6))
	b.box(Vector3(113.6, CEIL_Y - h, 0.8), Vector3(113.6 + d, CEIL_Y, 113.6))
	b.box(Vector3(0.8, CEIL_Y - h, 0.8 - d), Vector3(113.6, CEIL_Y, 0.8))
	b.box(Vector3(0.8, CEIL_Y - h, 113.6), Vector3(113.6, CEIL_Y, 113.6 + d))

# =====================================================================================
# 暗室
# =====================================================================================

static func _build_chambers(lv, b: Geom.Builder, strip_b: Geom.Builder, dark_b: Geom.Builder) -> void:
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
		# 室内深色内衬：地、顶、三面墙（开口那面留白，门套要反光）
		_chamber_liner(dark_b, x0, z0, x1, z1, side)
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

## 只铺在房间内侧 1cm 处，外表面埋进墙体，看不见接缝。
static func _chamber_liner(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float,
		side: String) -> void:
	var t := 0.35
	var i := 0.012
	b.box(Vector3(x0 + t + i, -0.004, z0 + t + i), Vector3(x1 - t - i, 0.004, z1 - t - i))
	b.box(Vector3(x0 + t + i, 3.138, z0 + t + i), Vector3(x1 - t - i, 3.150, z1 - t - i))
	if side != "w":
		b.box(Vector3(x0 + t, 0.0, z0 + t), Vector3(x0 + t + i, 3.15, z1 - t))
	if side != "e":
		b.box(Vector3(x1 - t - i, 0.0, z0 + t), Vector3(x1 - t, 3.15, z1 - t))
	if side != "n":
		b.box(Vector3(x0 + t, 0.0, z0 + t), Vector3(x1 - t, 3.15, z0 + t + i))
	if side != "s":
		b.box(Vector3(x0 + t, 0.0, z1 - t - i), Vector3(x1 - t, 3.15, z1 - t))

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
	var lx := [12.0, 35.0, 58.0, 81.0, 104.0]
	var idx := 0
	for z in STRIP_Z:
		for x in lx:
			idx += 1
			# 落在暗室顶板里的灯照不到大厅，只会让顶板内部白烧一盏，
			# 位置直接跳过，那几段灯带自然暗下去。
			if _in_chamber(float(x), float(z), 1.2):
				continue
			var e: float = 1.86 + 0.18 * float(idx % 3)
			_lamp(lv, Vector3(float(x), CEIL_Y - 0.12, float(z)), e, 15.5)
	# 池面补光：主灯阵列按 23m 铺，出生点这一侧的池面正好夹在两盏之间，
	# 水会读成一片发黑的深蓝。沿灯带在两片池子上方各补一盏，水面才有
	# 参考图那种被灯洗亮的青绿，柱子在水里的倒影也才亮得起来。
	for p in [Vector3(70.0, CEIL_Y - 0.12, 48.0), Vector3(70.0, CEIL_Y - 0.12, 66.0),
			Vector3(44.0, CEIL_Y - 0.12, 48.0), Vector3(44.0, CEIL_Y - 0.12, 66.0)]:
		_lamp(lv, p, 1.45, 12.0)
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
				_lamp(lv, Vector3(c, DOOR_H + 0.05, z1 + 1.0), 0.55, 5.0)
			"n":
				_lamp(lv, Vector3(c, DOOR_H + 0.05, z0 - 1.0), 0.55, 5.0)
			"e":
				_lamp(lv, Vector3(x1 + 1.0, DOOR_H + 0.05, c), 0.55, 5.0)
			"w":
				_lamp(lv, Vector3(x0 - 1.0, DOOR_H + 0.05, c), 0.55, 5.0)
	# 发光灯带已经自己画了几何，通用细节系统不用再补圆吸顶灯。
	lv.light_pts.clear()

static func _in_chamber(x: float, z: float, pad: float) -> bool:
	for ch in CHAMBERS:
		if x > float(ch[0]) - pad and x < float(ch[2]) + pad \
				and z > float(ch[1]) - pad and z < float(ch[3]) + pad:
			return true
	return false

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
	return WATER_Y + 0.030 * sin(x * 0.55 + z * 0.21) \
		+ 0.020 * sin(x * 0.23 - z * 0.47 + 1.7)

static func _water_n(x: float, z: float) -> Vector3:
	var dx: float = 0.030 * 0.55 * cos(x * 0.55 + z * 0.21) \
		+ 0.020 * 0.23 * cos(x * 0.23 - z * 0.47 + 1.7)
	var dz: float = 0.030 * 0.21 * cos(x * 0.55 + z * 0.21) \
		- 0.020 * 0.47 * cos(x * 0.23 - z * 0.47 + 1.7)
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

## 1.5m 网格，带 2~5cm 的缓慢起伏：完全平的水面在 SSR 下像一块玻璃板。
static func _water_rect(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float) -> void:
	var nx: int = maxi(1, int(ceil((x1 - x0) / 1.5)))
	var nz: int = maxi(1, int(ceil((z1 - z0) / 1.5)))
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
