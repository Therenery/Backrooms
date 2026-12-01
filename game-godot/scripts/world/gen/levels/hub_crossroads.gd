extends RefCounted
## The Hub「枢纽厅」/ The Crossroads 生成器。
##
## 原页（backrooms-wiki.wikidot.com/the-hub）要点：
##   · 巨型地下综合体，昏暗的隧道网络向各个方向扭转；
##   · 一条干燥的沥青公路从隧道中间穿过，两侧是略高的人行道与路缘石；
##   · 墙面是带接缝的大块混凝土板，板上排着黄色工业灯，把空间染成橙色；
##   · 两侧是巨大的混凝土门，门上方刻着无法辨认的符号，纹路类似麦田怪圈；
##   · 绝大多数门锁着，只有通往 Level 1 / 11 / 178 的三扇常开；
##   · 隧道里没有声音，雾距很短，主光只有墙上的黄灯。
##
## 空间结构（156 × 31.2m，净高 4.2m）：
##   一条主轴自西向东贯穿整张图，断面 12.4m 宽：中央 7.6m 沥青路面，
##   两侧 0.22m 路缘石 + 2.18m 人行道（比路面高 12cm）。
##   主轴按 12m 分格，第 5 / 7 / 10 格的北 / 南 / 北门常开（L178 / L1 / L11），
##   门后透出与目标层同色的光。南北墙上另有 5 条支隧道分出：两条 90° 折转、
##   两条 45° 斜插、一条斜口进正折，尽头用黑面收死，不留真开口。
##
## 材质：混凝土 = concrete_slab_wall_02 的 PBR + 每块 3.0×2.4m 的实体板
## （板间留 4cm 深缝，缝底是深色背墙），沥青 = asphalt_04。所有板、门、灯、
## 符号都按材质批量合并，整层只有十几个 mesh。

# ---------------------------------------------------------------- 尺寸
const MAP_W := 156.0
const MAP_H := 31.2
const X0 := 2.0
const X1 := 154.0
const Z_N := 9.4              # 北墙内表面
const Z_S := 21.8             # 南墙内表面
const WALL_H := 4.2
const WALL_T := 0.45          # 墙厚（向岩体一侧）
const PANEL_W := 3.0          # 混凝土板宽
const PANEL_D := 0.075        # 板凸出墙面的厚度
const PANEL_GAP := 0.04       # 板缝宽
const ROAD_Z0 := 11.80
const ROAD_Z1 := 19.40
const CURB_W := 0.22
const CURB_TOP := 0.15
const WALK_Y := 0.12          # 人行道面
const BAY := 12.0
const DOOR_W := 2.4
const DOOR_H := 2.75
const DOOR_D := 0.30          # 门板凹陷深度
const BR_HW := 2.6            # 支隧道半宽
const Z_MID := 15.6

## 支隧道中心线（每两个数一个点 x,z）。首点在主隧道墙上。
const BRANCHES := [
	[25.0, 9.4, 25.0, 5.0, 36.0, 5.0],                     # 北：直进后 90° 向东
	[63.0, 21.8, 63.0, 25.2, 66.4, 28.6],                  # 南：直进后 45° 斜插
	[83.5, 9.4, 88.9, 4.0, 88.9, 2.2],                     # 北：45° 斜进后转正
	[123.0, 21.8, 123.0, 24.4, 126.0, 27.4, 131.0, 27.4],  # 南：45° 斜插后 90° 向东
	[134.0, 9.4, 134.0, 4.6, 144.0, 4.6],                  # 北：直进后 90° 向东
]

## 常开的门：格号 5 / 7 / 10 各一扇，对应 L178 / L1 / L11。
const OPEN_DOORS := [
	[54.0, "L178", Color(0.66, 0.88, 0.76)],
	[81.5, "L1", Color(1.00, 0.80, 0.45)],
	[114.0, "L11", Color(0.62, 0.76, 0.94)],
]

# =====================================================================================
# 入口
# =====================================================================================

static func build(lv) -> void:
	lv._init_grid_open()
	# 这层自己搭混凝土顶，不要通用细节系统再铺矿棉板 T 型龙骨。
	lv.def["no_ceil"] = true
	lv.def["light_e_max"] = 3.4
	lv.def["light_cap"] = 64
	_clear_cell_walls(lv)
	lv.walk_bounds = Rect2(0.0, 0.0, MAP_W, MAP_H)
	_env(lv)

	var M: Dictionary = _materials(lv)
	var B: Dictionary = _builders(M)
	var solid := Geom.Builder.new()
	solid.mat = M["concrete_dark"]
	solid.use_col = false
	solid.vert_hash = 0.0
	solid.want_uv = false
	solid.want_tangents = false

	_floor(lv, B, solid)
	_ceiling(B)
	_end_walls(B, solid)
	_walls(lv, B, solid)
	_branches(B, solid)
	_lamps(lv, B)
	_marks(lv, B)
	_wear(lv, B)

	# shot_helper 的 _place_player 会把玩家身体旋转设成随机值，而截图取的
	# 又是注入鼠标位移之前渲染的那一帧，spawn_yaw 就完全传不到截图里。
	# 这里每帧把身体朝向同步回 yaw（引擎里本来就是不变式，只有开发工具会
	# 打破它），spawn_yaw 才会真正决定进层第一眼看哪里。
	var sync_rot := func() -> void:
		if not is_instance_valid(lv) or not lv.is_inside_tree():
			return
		var p = lv.get_tree().get_first_node_in_group("player")
		if p != null:
			p.rotation.y = p.yaw
	RenderingServer.frame_pre_draw.connect(sync_rot)
	lv.tree_exiting.connect(func() -> void:
		if RenderingServer.frame_pre_draw.is_connected(sync_rot):
			RenderingServer.frame_pre_draw.disconnect(sync_rot)
	)

	_commit(lv, B)
	_commit_solid(lv, solid)
	_walk(lv)
	# 灯具几何已经自己画了，清掉 light_pts，通用细节系统就不会再往墙上补吸顶灯。
	lv.light_pts.clear()

	# 出生点：主隧道中段的路面上，正对 +X 的隧道纵深。左侧 6m 一扇紧闭的大混凝土门，
	# 右侧 9.5m 是常开的 L1 门，再远处是 45° 斜插进来的支隧道。
	lv.spawn_cell = Vector3(72.0, 0.0, Z_MID)
	lv.player_spawn = lv.spawn_cell + Vector3(0.0, 0.2, 0.0)
	# 面朝 +X（主隧道纵深）。shot_helper 注入的鼠标位移只会改变 yaw，
	# 上面那帧同步会把身体朝向拉回 yaw，所以这一帧截图与正常进层都是正对隧道。
	lv.spawn_yaw = -PI * 0.5

	print("[HUB] branches=", BRANCHES.size(), " doors=", _all_doors().size(),
		" walk=", lv.walk_pts.size())
	_report(lv)

# =====================================================================================
# 环境
# =====================================================================================

static func _env(lv) -> void:
	if lv.env == null:
		return
	var e: Environment = lv.env
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.006, 0.005, 0.004)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_sky_contribution = 0.0
	e.ambient_light_color = Color(0.20, 0.17, 0.13)
	e.ambient_light_energy = 0.29
	e.tonemap_exposure = 1.12
	# 雾色压到接近黑，几十米外自然化进黑暗；雾距短，主光只剩墙上的黄灯。
	e.fog_enabled = true
	e.fog_light_color = Color(0.050, 0.040, 0.029)
	e.fog_density = 0.030
	e.fog_sky_affect = 0.0
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.016
	e.volumetric_fog_albedo = Color(0.86, 0.72, 0.52)
	e.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	e.volumetric_fog_length = 36.0
	e.volumetric_fog_ambient_inject = 0.05
	e.volumetric_fog_sky_affect = 0.0
	e.ssao_enabled = true
	e.ssao_radius = 0.95
	e.ssao_intensity = 1.35
	e.ssao_power = 1.5
	e.ssil_enabled = false
	e.glow_enabled = true
	e.glow_intensity = 0.58
	e.glow_hdr_threshold = 1.0
	e.adjustment_enabled = true
	e.adjustment_saturation = 0.94
	e.adjustment_contrast = 1.05

# =====================================================================================
# 材质
# =====================================================================================

static func _materials(lv) -> Dictionary:
	var M: Dictionary = {}
	# 墙板：贴图拉大到 7m 一铺，横条从 0.5m 一道放到 1.1m 一道，再压掉法线强度，
	# 读起来是整块大混凝土板，而不是像木板/百叶的密横纹。
	M["concrete"] = lv._pbr("concrete_slab_wall_02", 7.0, Color(0.80, 0.77, 0.71),
		{"normal_scale": 0.20, "roughness": 0.94})
	M["concrete_dark"] = lv._pbr("concrete_slab_wall_02", 2.2, Color(0.30, 0.28, 0.25),
		{"normal_scale": 1.0, "roughness": 0.97})
	M["door"] = lv._pbr("concrete_slab_wall_02", 6.0, Color(0.58, 0.56, 0.51),
		{"normal_scale": 0.25, "roughness": 0.90})
	M["curb"] = lv._pbr("concrete_slab_wall_02", 1.2, Color(0.86, 0.83, 0.76),
		{"normal_scale": 0.7, "roughness": 0.82})
	# 沥青略提亮、粗糙度降到 0.86：灯下有一层很淡的湿面反光，白线和碎石更清楚。
	M["asphalt"] = lv._pbr("asphalt_04", 2.4, Color(0.62, 0.60, 0.57),
		{"normal_scale": 1.1, "roughness": 0.86})
	M["ceil"] = lv._pbr("brushed_concrete_04", 2.6, Color(0.40, 0.37, 0.33),
		{"normal_scale": 0.7, "roughness": 0.95})
	# 顶板补一点自发光：灯都在 3.7m，平顶大面积照不到，纯受光会黑成虚空。
	var cm: StandardMaterial3D = M["ceil"] as StandardMaterial3D
	cm.emission_enabled = true
	cm.emission = Color(0.42, 0.32, 0.22)
	cm.emission_energy_multiplier = 0.11
	# 贴图接缝错开半格：相机正好站在 z=15.6 的接缝上时，那条缝会投成一条
	# 贯穿画面正中的黑线，看着像吊顶裂了。
	cm.uv1_offset = Vector3(0.5, 0.5, 0.5)
	M["patch"] = _flat(Color(0.55, 0.53, 0.50), 1.0)
	M["metal"] = _flat(Color(0.085, 0.078, 0.068), 0.45, 0.72)
	M["glyph"] = _flat(Color(0.030, 0.026, 0.022), 1.0)
	M["line"] = _flat(Color(0.74, 0.72, 0.66), 0.94)
	M["stain"] = _decal(Color(0.035, 0.030, 0.025), 0.34)
	M["dust"] = _decal(Color(0.40, 0.36, 0.30), 0.22)
	M["graf_a"] = _decal(Color(0.42, 0.16, 0.10), 0.55)
	M["graf_b"] = _decal(Color(0.20, 0.34, 0.24), 0.50)
	M["void"] = _void_material()
	M["amber"] = _glow(Color(1.0, 0.62, 0.22), 3.4)
	M["glow_l1"] = _glow(Color(1.0, 0.78, 0.42), 0.46)
	M["glow_l11"] = _glow(Color(0.62, 0.76, 0.94), 0.50)
	M["glow_l178"] = _glow(Color(0.66, 0.88, 0.76), 0.50)
	return M

static func _flat(col: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func _glow(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func _decal(col: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## 隧道尽头 / 支隧道尽头的黑面。不受光，读起来就是"深进去"。
static func _void_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.004, 0.004, 0.004)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	return m

static func _builders(M: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in M.keys():
		var b := Geom.Builder.new()
		b.mat = M[k]
		b.use_col = false
		b.vert_hash = 0.0
		b.want_uv = false
		b.want_tangents = false
		out[k] = b
	return out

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
# 网格辅助
# =====================================================================================

## 自动纠正绕向的四边形。n 是想要的可见侧法线。
static func _q(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n: Vector3) -> void:
	var c: Vector3 = (p1 - p0).cross(p2 - p0)
	if c.dot(n) > 0.0:
		b.quad(p0, p3, p2, p1, n)
	else:
		b.quad(p0, p1, p2, p3, n)

static func _tri(b: Geom.Builder, a: Vector3, b2: Vector3, c: Vector3, n: Vector3) -> void:
	if (b2 - a).cross(c - a).dot(n) > 0.0:
		b.triangle(a, c, b2, n)
	else:
		b.triangle(a, b2, c, n)

## 平面上两点之间的细长条，用于符号笔画、板缝、裂缝。
static func _seg(b: Geom.Builder, p0: Vector3, p1: Vector3, half_w: float, n: Vector3) -> void:
	var d: Vector3 = p1 - p0
	if d.length() < 0.0005:
		return
	var perp: Vector3 = d.normalized().cross(n).normalized() * half_w
	_q(b, p0 - perp, p1 - perp, p1 + perp, p0 + perp, n)

## 墙面上的点：t = 沿墙坐标，y = 高度，d = 沿法线向隧道内的深度。
static func _wp(axis: String, coord: float, n: Vector3, t: float, y: float, d: float) -> Vector3:
	if axis == "x":
		return Vector3(t, y, coord + n.z * d)
	return Vector3(coord + n.x * d, y, t)

## 墙面上的轴对齐盒子（门板、门套、板、灯座都走它）。
static func _wbox(b: Geom.Builder, axis: String, coord: float, n: Vector3,
		t0: float, t1: float, y0: float, y1: float, d0: float, d1: float) -> void:
	if t1 < t0:
		var tt: float = t0
		t0 = t1
		t1 = tt
	if y1 < y0:
		var ty: float = y0
		y0 = y1
		y1 = ty
	if axis == "x":
		var z0: float = coord + n.z * d0
		var z1: float = coord + n.z * d1
		b.box(Vector3(t0, y0, minf(z0, z1)), Vector3(t1, y1, maxf(z0, z1)))
	else:
		var x0: float = coord + n.x * d0
		var x1: float = coord + n.x * d1
		b.box(Vector3(minf(x0, x1), y0, t0), Vector3(maxf(x0, x1), y1, t1))

## 墙面上的四边形贴片（污渍、水痕、涂鸦、符号笔画）。
static func _wq(b: Geom.Builder, axis: String, coord: float, n: Vector3,
		t0: float, t1: float, y0: float, y1: float, d: float) -> void:
	_q(b, _wp(axis, coord, n, t0, y0, d), _wp(axis, coord, n, t1, y0, d),
		_wp(axis, coord, n, t1, y1, d), _wp(axis, coord, n, t0, y1, d), n)

## 水平地面四边形。
static func _fq(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float, y: float) -> void:
	_q(b, Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1),
		Vector3.UP)

## 圆形金属片（钥匙孔盘）。
static func _disc(b: Geom.Builder, axis: String, coord: float, n: Vector3,
		u: float, v: float, r: float, d: float, segs: int) -> void:
	var c: Vector3 = _wp(axis, coord, n, u, v, d)
	for i in range(segs):
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var p0: Vector3 = _wp(axis, coord, n, u + cos(a0) * r, v + sin(a0) * r, d)
		var p1: Vector3 = _wp(axis, coord, n, u + cos(a1) * r, v + sin(a1) * r, d)
		_tri(b, c, p0, p1, n)

# =====================================================================================
# 地板 / 顶板 / 端墙
# =====================================================================================

static func _floor(_lv, B: Dictionary, solid: Geom.Builder) -> void:
	# 兜底垫层：任何一条走廊都不会漏底。
	var under: Geom.Builder = B["concrete_dark"]
	under.box(Vector3(0.0, -0.60, 0.0), Vector3(MAP_W, -0.02, MAP_H))
	solid.box(Vector3(0.0, -0.60, 0.0), Vector3(MAP_W, -0.02, MAP_H))

	# 沥青路面：比人行道低 12cm，顶面正好在 y=0。
	var road: Geom.Builder = B["asphalt"]
	road.box(Vector3(X0, -0.40, ROAD_Z0), Vector3(X1, 0.0, ROAD_Z1))
	solid.box(Vector3(X0, -0.40, ROAD_Z0), Vector3(X1, 0.0, ROAD_Z1))

	# 人行道
	var walk: Geom.Builder = B["concrete"]
	walk.box(Vector3(X0, -0.40, Z_N - 0.02), Vector3(X1, WALK_Y, ROAD_Z0 - CURB_W))
	walk.box(Vector3(X0, -0.40, ROAD_Z1 + CURB_W), Vector3(X1, WALK_Y, Z_S + 0.02))
	solid.box(Vector3(X0, -0.40, Z_N - 0.02), Vector3(X1, WALK_Y, ROAD_Z0 - CURB_W))
	solid.box(Vector3(X0, -0.40, ROAD_Z1 + CURB_W), Vector3(X1, WALK_Y, Z_S + 0.02))

	# 路缘石：比人行道再高 3cm，边缘清清楚楚。
	var curb: Geom.Builder = B["curb"]
	curb.box(Vector3(X0, -0.40, ROAD_Z0 - CURB_W), Vector3(X1, CURB_TOP, ROAD_Z0))
	curb.box(Vector3(X0, -0.40, ROAD_Z1), Vector3(X1, CURB_TOP, ROAD_Z1 + CURB_W))
	solid.box(Vector3(X0, -0.40, ROAD_Z0 - CURB_W), Vector3(X1, CURB_TOP, ROAD_Z0))
	solid.box(Vector3(X0, -0.40, ROAD_Z1), Vector3(X1, CURB_TOP, ROAD_Z1 + CURB_W))

	# 人行道每 1.5m 一道伸缩缝。
	var joint: Geom.Builder = B["stain"]
	var x: float = X0 + 1.5
	while x < X1 - 0.5:
		_fq(joint, x - 0.012, Z_N, x + 0.012, ROAD_Z0 - CURB_W, WALK_Y + 0.002)
		_fq(joint, x - 0.012, ROAD_Z1 + CURB_W, x + 0.012, Z_S, WALK_Y + 0.002)
		x += 1.5

static func _ceiling(B: Dictionary) -> void:
	var c: Geom.Builder = B["ceil"]
	c.box(Vector3(0.0, WALL_H, 0.0), Vector3(MAP_W, WALL_H + 0.35, MAP_H))
	# 平顶不做横梁（灯都在 3.7m，梁底照不到光会压出黑带），只用浅缝勾出模板分格。
	var cj: Geom.Builder = B["stain"]
	var jx: float = X0 + 3.0
	while jx < X1 - 1.0:
		_q(cj, Vector3(jx - 0.015, WALL_H - 0.004, Z_N),
			Vector3(jx + 0.015, WALL_H - 0.004, Z_N),
			Vector3(jx + 0.015, WALL_H - 0.004, Z_S),
			Vector3(jx - 0.015, WALL_H - 0.004, Z_S), Vector3.DOWN)
		jx += 3.0
	# 纵向模板缝放两条在轴线两侧：正中那条会在正对隧道时变成一条贯穿画面的黑线。
	for zc in [Z_MID - 2.6, Z_MID + 2.6]:
		_q(cj, Vector3(X0, WALL_H - 0.004, float(zc) - 0.015),
			Vector3(X1, WALL_H - 0.004, float(zc) - 0.015),
			Vector3(X1, WALL_H - 0.004, float(zc) + 0.015),
			Vector3(X0, WALL_H - 0.004, float(zc) + 0.015), Vector3.DOWN)

## 主轴两端：混凝土封墙 + 一层近黑的面。黑面把"墙"读成隧道继续深进去。
static func _end_walls(B: Dictionary, solid: Geom.Builder) -> void:
	_wbox(B["concrete_dark"], "z", X0, Vector3(1, 0, 0), Z_N, Z_S, 0.0, WALL_H, -WALL_T, 0.0)
	_wbox(solid, "z", X0, Vector3(1, 0, 0), Z_N, Z_S, 0.0, WALL_H, -WALL_T, 0.02)
	_wq(B["void"], "z", X0, Vector3(1, 0, 0), Z_N + 0.02, Z_S - 0.02, 0.0, WALL_H, 0.02)

	_wbox(B["concrete_dark"], "z", X1, Vector3(-1, 0, 0), Z_N, Z_S, 0.0, WALL_H, -WALL_T, 0.0)
	_wbox(solid, "z", X1, Vector3(-1, 0, 0), Z_N, Z_S, 0.0, WALL_H, -WALL_T, 0.02)
	_wq(B["void"], "z", X1, Vector3(-1, 0, 0), Z_N + 0.02, Z_S - 0.02, 0.0, WALL_H, 0.02)

# =====================================================================================
# 主墙 / 混凝土板 / 门
# =====================================================================================

static func _doors_north() -> Array:
	var out: Array = []
	var x: float = 6.0
	while x <= X1 - 10.0:
		out.append(x)
		x += BAY
	return out

static func _doors_south() -> Array:
	var out: Array = []
	var x: float = 9.5
	while x <= X1 - 9.0:
		out.append(x)
		x += BAY
	return out

static func _all_doors() -> Array:
	var out: Array = []
	for x in _doors_north():
		out.append([float(x), Z_N, Vector3(0, 0, 1)])
	for x in _doors_south():
		out.append([float(x), Z_S, Vector3(0, 0, -1)])
	return out

static func _open_target(cx: float) -> Array:
	for o in OPEN_DOORS:
		if absf(cx - float(o[0])) < 0.15:
			return [str(o[1]), o[2] as Color]
	return []

static func _walls(lv, B: Dictionary, solid: Geom.Builder) -> void:
	var op_n: Array = []
	for x in _doors_north():
		op_n.append([float(x) - DOOR_W * 0.5, float(x) + DOOR_W * 0.5, "door", float(x)])
	var op_s: Array = []
	for x in _doors_south():
		op_s.append([float(x) - DOOR_W * 0.5, float(x) + DOOR_W * 0.5, "door", float(x)])
	for br in BRANCHES:
		var m: Array = _mouth(br)
		if float(br[1]) < Z_MID:
			op_n.append([float(m[0]), float(m[1]), "mouth", 0.0])
		else:
			op_s.append([float(m[0]), float(m[1]), "mouth", 0.0])
	_wall_run(lv, B, solid, "x", Z_N, Vector3(0, 0, 1), X0, X1, op_n)
	_wall_run(lv, B, solid, "x", Z_S, Vector3(0, 0, -1), X0, X1, op_s)

static func _wall_run(lv, B: Dictionary, solid: Geom.Builder, axis: String, coord: float,
		n: Vector3, t0: float, t1: float, openings: Array) -> void:
	openings.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var cursor: float = t0
	for op in openings:
		var a: float = float(op[0])
		var b: float = float(op[1])
		if a > cursor + 0.02:
			_panel_span(lv, B, solid, axis, coord, n, cursor, a)
		cursor = maxf(cursor, b)
	if cursor < t1 - 0.02:
		_panel_span(lv, B, solid, axis, coord, n, cursor, t1)
	for op in openings:
		if str(op[2]) == "door":
			_door(lv, B, solid, axis, coord, n, float(op[3]))

## 一段实墙：深色背墙 + 一块块 3.0×2.4m 的混凝土板 + 墙脚积尘。
static func _panel_span(_lv, B: Dictionary, solid: Geom.Builder, axis: String, coord: float,
		n: Vector3, a: float, b: float) -> void:
	if b - a < 0.10:
		return
	_wbox(B["concrete_dark"], axis, coord, n, a, b, 0.0, WALL_H, -WALL_T, 0.0)
	_wbox(solid, axis, coord, n, a, b, 0.0, WALL_H, -WALL_T, PANEL_D)
	# 沿墙的明装线管，把每盏灯的立管串起来。
	_wbox(B["metal"], axis, coord, n, a, b, 4.02, 4.07, 0.055, 0.095)

	var panels: Geom.Builder = B["concrete"]
	var t: float = a
	while t < b - 0.03:
		var t2: float = minf(t + PANEL_W, b)
		var pa: float = t + PANEL_GAP * 0.5
		var pb: float = t2 - PANEL_GAP * 0.5
		if pb - pa > 0.20:
			_wbox(panels, axis, coord, n, pa, pb, WALK_Y, 2.36, 0.0, PANEL_D)
			_wbox(panels, axis, coord, n, pa, pb, 2.40, WALL_H, 0.0, PANEL_D)
		t = t2

	# 墙脚积尘：贴着板面的一条暗带。
	_wq(B["dust"], axis, coord, n, a, b, WALK_Y, WALK_Y + 0.30, PANEL_D + 0.003)

static func _door(lv, B: Dictionary, solid: Geom.Builder, axis: String, coord: float,
		n: Vector3, cx: float) -> void:
	var d0: float = cx - DOOR_W * 0.5
	var d1: float = cx + DOOR_W * 0.5

	# 门楣：墙体 + 板面（符号就刻在这块板上）。
	_wbox(B["concrete_dark"], axis, coord, n, d0, d1, DOOR_H, WALL_H, -WALL_T, 0.0)
	_wbox(solid, axis, coord, n, d0, d1, DOOR_H, WALL_H, -WALL_T, PANEL_D)
	_wbox(B["concrete"], axis, coord, n, d0 + 0.02, d1 - 0.02, DOOR_H + 0.02, WALL_H, 0.0, PANEL_D)

	# 门套：凸出板面 13cm 的混凝土边框。
	var fw := 0.16
	var fd := 0.13
	_wbox(B["curb"], axis, coord, n, d0 - fw, d0, WALK_Y, DOOR_H + fw, 0.0, fd)
	_wbox(B["curb"], axis, coord, n, d1, d1 + fw, WALK_Y, DOOR_H + fw, 0.0, fd)
	_wbox(B["curb"], axis, coord, n, d0 - fw, d1 + fw, DOOR_H, DOOR_H + fw, 0.0, fd)
	_wbox(B["curb"], axis, coord, n, d0, d1, WALK_Y, WALK_Y + 0.02, -0.12, 0.26)

	var info: Array = _open_target(cx)
	if info.is_empty():
		_closed_leaf(B, solid, axis, coord, n, cx, d0, d1)
	else:
		_open_leaf(lv, B, solid, axis, coord, n, cx, d0, d1, str(info[0]), info[1] as Color)
	_glyph(lv, B["glyph"], axis, coord, n, cx - 0.32, 3.42, 1.25, 0.82)

static func _closed_leaf(B: Dictionary, solid: Geom.Builder, axis: String, coord: float,
		n: Vector3, cx: float, d0: float, d1: float) -> void:
	_wbox(B["door"], axis, coord, n, d0 + 0.035, d1 - 0.035, WALK_Y + 0.02,
		DOOR_H - 0.03, -DOOR_D - 0.14, -DOOR_D)
	_wbox(solid, axis, coord, n, d0 + 0.035, d1 - 0.035, WALK_Y,
		DOOR_H, -DOOR_D - 0.14, -DOOR_D)
	# 门板中缝
	_wbox(B["concrete_dark"], axis, coord, n, d0 + 0.035, d1 - 0.035, 1.72, 1.75,
		-DOOR_D - 0.145, -DOOR_D - 0.135)
	_keyhole(B, axis, coord, n, cx + 0.74, 1.30)

static func _keyhole(B: Dictionary, axis: String, coord: float, n: Vector3,
		u: float, v: float) -> void:
	_disc(B["metal"], axis, coord, n, u, v, 0.085, -DOOR_D + 0.004, 16)
	_disc(B["glyph"], axis, coord, n, u, v + 0.014, 0.022, -DOOR_D + 0.007, 10)
	_wbox(B["glyph"], axis, coord, n, u - 0.008, u + 0.008, v - 0.052, v - 0.006,
		-DOOR_D + 0.005, -DOOR_D + 0.008)

## 常开的门：门板不在，门洞变成 1.05m 深的龛，底上一块目标层色调的亮面，
## 加一盏同色灯，光顺着人行道铺出来。
static func _open_leaf(lv, B: Dictionary, solid: Geom.Builder, axis: String, coord: float,
		n: Vector3, cx: float, d0: float, d1: float, lvl: String, col: Color) -> void:
	var nd := 1.05
	_wbox(B["concrete_dark"], axis, coord, n, d0, d0 + 0.06, WALK_Y, DOOR_H, -nd, 0.0)
	_wbox(B["concrete_dark"], axis, coord, n, d1 - 0.06, d1, WALK_Y, DOOR_H, -nd, 0.0)
	_wbox(B["concrete_dark"], axis, coord, n, d0, d1, DOOR_H - 0.08, DOOR_H, -nd, 0.0)
	_wbox(B["concrete"], axis, coord, n, d0, d1, WALK_Y - 0.16, WALK_Y, -nd, 0.0)
	_wbox(solid, axis, coord, n, d0, d1, WALK_Y - 0.16, WALK_Y, -nd, 0.0)
	_wbox(solid, axis, coord, n, d0, d1, WALK_Y - 0.16, DOOR_H, -nd - 0.12, -nd)

	var gb: Geom.Builder = B["glow_" + lvl.to_lower()]
	_wq(gb, axis, coord, n, d0 + 0.05, d1 - 0.05, WALK_Y + 0.03, DOOR_H - 0.05, -nd + 0.03)

	var lp: Vector3 = _wp(axis, coord, n, cx, 1.60, -0.45)
	var l: OmniLight3D = lv._make_light(lp, false)
	l.light_color = col
	l.light_energy = 3.0
	l.omni_range = 10.0
	l.omni_attenuation = 0.72
	l.shadow_enabled = false

## 门上方刻的符号：同心环 + 放射线 + 弧 + 点，全部用细线拼，每扇按 lv.rng 不同。
static func _glyph(lv, b: Geom.Builder, axis: String, coord: float, n: Vector3,
		cx: float, cy: float, w: float, h: float) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var rmax: float = h * 0.42
	var depth: float = PANEL_D + 0.006

	var rings: int = 2 + rng.randi() % 2
	for i in range(rings):
		var r: float = rmax * (0.44 + 0.27 * float(i))
		var segs: int = 18
		for j in range(segs):
			var a0: float = TAU * float(j) / float(segs)
			var a1: float = TAU * float(j + 1) / float(segs)
			var r0: float = r * (1.0 + (rng.randf() - 0.5) * 0.10)
			var r1: float = r * (1.0 + (rng.randf() - 0.5) * 0.10)
			_seg(b, _wp(axis, coord, n, cx + cos(a0) * r0, cy + sin(a0) * r0, depth),
				_wp(axis, coord, n, cx + cos(a1) * r1, cy + sin(a1) * r1, depth), 0.010, n)

	var spokes: int = 2 + rng.randi() % 4
	for k in range(spokes):
		var a: float = rng.randf() * TAU
		var r0: float = rmax * 0.12
		var r1: float = rmax * (0.95 + rng.randf() * 0.18)
		_seg(b, _wp(axis, coord, n, cx + cos(a) * r0, cy + sin(a) * r0, depth),
			_wp(axis, coord, n, cx + cos(a) * r1, cy + sin(a) * r1, depth), 0.010, n)

	var arcs: int = 1 + rng.randi() % 2
	for k in range(arcs):
		var r: float = rmax * (0.55 + rng.randf() * 0.35)
		var a0: float = rng.randf() * TAU
		var span: float = 1.2 + rng.randf() * 2.0
		for j in range(10):
			var t0: float = a0 + span * float(j) / 10.0
			var t1: float = a0 + span * float(j + 1) / 10.0
			_seg(b, _wp(axis, coord, n, cx + cos(t0) * r, cy + sin(t0) * r, depth),
				_wp(axis, coord, n, cx + cos(t1) * r, cy + sin(t1) * r, depth), 0.010, n)

	var dots: int = 3 + rng.randi() % 4
	for k in range(dots):
		var a: float = rng.randf() * TAU
		var r: float = rmax * (0.40 + rng.randf() * 0.60)
		var du: float = cos(a) * r
		var dv: float = sin(a) * r
		_wq(b, axis, coord, n, cx + du - 0.018, cx + du + 0.018,
			cy + dv - 0.018, cy + dv + 0.018, depth + 0.001)

# =====================================================================================
# 支隧道
# =====================================================================================

## 支隧道在主墙上的开口（沿墙坐标区间）。首段若是斜的，开口会被拉宽。
static func _mouth(br: Array) -> Array:
	var p0 := Vector2(float(br[0]), float(br[1]))
	var p1 := Vector2(float(br[2]), float(br[3]))
	var d: Vector2 = (p1 - p0).normalized()
	var nrm := Vector2(-d.y, d.x)
	var a: Vector2 = p0 + nrm * BR_HW
	var b: Vector2 = p0 - nrm * BR_HW
	var ta: float = (p0.y - a.y) / d.y
	var tb: float = (p0.y - b.y) / d.y
	var xa: float = a.x + ta * d.x
	var xb: float = b.x + tb * d.x
	return [minf(xa, xb), maxf(xa, xb)]

static func _branches(B: Dictionary, solid: Geom.Builder) -> void:
	for br in BRANCHES:
		var pts: Array = []
		var i := 0
		while i + 1 < br.size():
			pts.append(Vector2(float(br[i]), float(br[i + 1])))
			i += 2
		_corridor(B, solid, pts)

## 折线走廊：两侧墙、地面、端头封墙 + 黑面。转角处用斜接点，90° 和 45° 都能走。
static func _corridor(B: Dictionary, solid: Geom.Builder, pts: Array) -> void:
	var n: int = pts.size()
	var L: Array = []
	var R: Array = []
	for i in range(n):
		var p: Vector2 = pts[i]
		var d_in := Vector2.ZERO
		var d_out := Vector2.ZERO
		if i > 0:
			d_in = (p - (pts[i - 1] as Vector2)).normalized()
		if i < n - 1:
			d_out = ((pts[i + 1] as Vector2) - p).normalized()
		var n_in := Vector2(-d_in.y, d_in.x)
		var n_out := Vector2(-d_out.y, d_out.x)
		var m := Vector2.ZERO
		var ref := n_out
		if i == 0:
			m = n_out
			ref = n_out
		elif i == n - 1:
			m = n_in
			ref = n_in
		else:
			m = (n_in + n_out).normalized()
			ref = n_in
		var s: float = BR_HW / maxf(0.35, absf(m.dot(ref)))
		L.append(p + m * s)
		R.append(p - m * s)

	var wall: Geom.Builder = B["concrete"]
	var seam: Geom.Builder = B["stain"]
	for i in range(n - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var d: Vector2 = (b - a).normalized()
		_wall_seg(wall, solid, seam, L[i] as Vector2, L[i + 1] as Vector2,
			Vector2(d.y, -d.x))
		_wall_seg(wall, solid, seam, R[i] as Vector2, R[i + 1] as Vector2,
			Vector2(-d.y, d.x))
		_floor_quad(wall, solid, L[i] as Vector2, R[i] as Vector2,
			R[i + 1] as Vector2, L[i + 1] as Vector2)

	# 端头：混凝土封墙，前面 12cm 再压一块近黑面，读起来是隧道继续深进去。
	var le: Vector2 = L[n - 1]
	var re: Vector2 = R[n - 1]
	var de: Vector2 = (pts[n - 1] - pts[n - 2]).normalized()
	var ne := Vector3(-de.x, 0.0, -de.y)
	var p0 := Vector3(le.x, WALK_Y, le.y)
	var p1 := Vector3(re.x, WALK_Y, re.y)
	var p2 := Vector3(re.x, WALL_H, re.y)
	var p3 := Vector3(le.x, WALL_H, le.y)
	_q(wall, p0, p1, p2, p3, ne)
	_q(solid, p0, p1, p2, p3, ne)
	var off: Vector3 = ne * 0.12
	_q(B["void"], p0 + off, p1 + off, p2 + off, p3 + off, ne)

static func _wall_seg(b: Geom.Builder, solid: Geom.Builder, seam: Geom.Builder,
		a: Vector2, b2: Vector2, nrm: Vector2) -> void:
	var n3 := Vector3(nrm.x, 0.0, nrm.y)
	var p0 := Vector3(a.x, WALK_Y, a.y)
	var p1 := Vector3(b2.x, WALK_Y, b2.y)
	var p2 := Vector3(b2.x, WALL_H, b2.y)
	var p3 := Vector3(a.x, WALL_H, a.y)
	_q(b, p0, p1, p2, p3, n3)
	_q(solid, p0, p1, p2, p3, n3)

	# 板缝：每 3m 一道竖缝 + 2.4m 一道横缝，往隧道内偏 1.2cm 防闪。
	var off: Vector3 = n3 * 0.012
	var span: float = a.distance_to(b2)
	var k: float = 3.0
	while k < span - 0.5:
		var t: float = k / span
		var q: Vector2 = a.lerp(b2, t)
		_seg(seam, Vector3(q.x, WALK_Y, q.y) + off,
			Vector3(q.x, WALL_H, q.y) + off, 0.02, n3)
		k += 3.0
	_seg(seam, Vector3(a.x, 2.40, a.y) + off, Vector3(b2.x, 2.40, b2.y) + off, 0.02, n3)

static func _floor_quad(b: Geom.Builder, solid: Geom.Builder, a: Vector2, b2: Vector2,
		c: Vector2, d: Vector2) -> void:
	var p0 := Vector3(a.x, WALK_Y, a.y)
	var p1 := Vector3(b2.x, WALK_Y, b2.y)
	var p2 := Vector3(c.x, WALK_Y, c.y)
	var p3 := Vector3(d.x, WALK_Y, d.y)
	_q(b, p0, p1, p2, p3, Vector3.UP)
	_q(solid, p0, p1, p2, p3, Vector3.UP)

# =====================================================================================
# 灯
# =====================================================================================

static func _lamps(lv, B: Dictionary) -> void:
	for x in _doors_north():
		var broken: bool = lv.rng.randf() < 0.15
		_lamp(lv, B, "x", Z_N, Vector3(0, 0, 1), float(x) + 0.98, broken)
	for x in _doors_south():
		var broken2: bool = lv.rng.randf() < 0.15
		_lamp(lv, B, "x", Z_S, Vector3(0, 0, -1), float(x) + 0.98, broken2)

## 工业灯：支臂 + 金属灯罩 + 灯管 + 护笼 + 明装立管。坏掉的只剩灯座。
static func _lamp(lv, B: Dictionary, axis: String, coord: float, n: Vector3,
		t: float, broken: bool) -> void:
	var metal: Geom.Builder = B["metal"]
	# 支臂
	_wbox(metal, axis, coord, n, t - 0.05, t + 0.05, 3.90, 3.96, 0.0, 0.30)
	# 灯罩上盖：往墙里多压 8cm，封住灯与板面之间那道朝上的缝。
	# 原来罩子从 d=0.14 才开始，3.76m 的灯会把光从缝里甩到 4.2m 顶板上，
	# 在吊顶上投出一块边缘生硬的方形亮斑。
	_wbox(metal, axis, coord, n, t - 0.31, t + 0.31, 3.92, 4.00, 0.06, 0.56)
	# 灯罩前檐：8cm 下折，挡住越过罩沿射向顶板的那束光；灯管仍露在下面。
	_wbox(metal, axis, coord, n, t - 0.31, t + 0.31, 3.84, 3.92, 0.52, 0.56)
	# 明装立管
	_wbox(metal, axis, coord, n, t - 0.02, t + 0.02, 3.96, WALL_H, 0.055, 0.095)
	# 灯座：顶到罩底，堵住座子与罩子之间 2cm 的横向漏光缝。
	_wbox(metal, axis, coord, n, t - 0.28, t - 0.23, 3.76, 3.92, 0.20, 0.48)
	_wbox(metal, axis, coord, n, t + 0.23, t + 0.28, 3.76, 3.92, 0.20, 0.48)
	if broken:
		# 断掉的灯管残根，只剩座子。
		_wbox(B["concrete_dark"], axis, coord, n, t - 0.22, t - 0.10, 3.78, 3.86, 0.26, 0.42)
		return

	_wbox(B["amber"], axis, coord, n, t - 0.24, t + 0.24, 3.76, 3.84, 0.22, 0.46)
	# 护笼：三根横条 + 一根纵条
	for i in range(3):
		var dt: float = -0.18 + 0.18 * float(i)
		_wbox(metal, axis, coord, n, t + dt - 0.012, t + dt + 0.012, 3.70, 3.74, 0.22, 0.48)
	_wbox(metal, axis, coord, n, t - 0.24, t + 0.24, 3.70, 3.72, 0.455, 0.475)

	var lp: Vector3 = _wp(axis, coord, n, t, 3.76, 0.42)
	var l: OmniLight3D = lv._make_light(lp, false)
	l.light_color = Color(1.0, 0.60, 0.22)
	l.light_energy = 3.2
	l.omni_range = 16.0
	l.omni_attenuation = 0.90
	l.shadow_enabled = false

# =====================================================================================
# 路面标线 / 裂缝 / 补丁
# =====================================================================================

static func _marks(lv, B: Dictionary) -> void:
	var line: Geom.Builder = B["line"]
	# 褪色中线：3m 实线 + 3~4.6m 空档，偶尔整段磨没。
	var x: float = X0 + 2.0
	while x < X1 - 2.0:
		if lv.rng.randf() > 0.10:
			line.box(Vector3(x, 0.001, 15.53), Vector3(minf(x + 3.0, X1 - 2.0), 0.006, 15.67))
		x += 3.0 + 3.2 + lv.rng.randf() * 1.4

	# 两侧边线：7m 一段，偶尔断一截。
	for z in [ROAD_Z0 + 0.24, ROAD_Z1 - 0.34]:
		var xx: float = X0 + 1.0
		while xx < X1 - 1.0:
			if lv.rng.randf() > 0.12:
				line.box(Vector3(xx, 0.001, float(z)),
					Vector3(minf(xx + 7.0, X1 - 1.0), 0.005, float(z) + 0.10))
			xx += 7.8

	# 裂缝：随机折线，贴着路面。
	var crack: Geom.Builder = B["stain"]
	for i in range(34):
		var px: float = lerpf(X0 + 3.0, X1 - 3.0, lv.rng.randf())
		var pz: float = lerpf(ROAD_Z0 + 0.4, ROAD_Z1 - 0.4, lv.rng.randf())
		var dir: float = lv.rng.randf() * TAU
		var nseg: int = 2 + lv.rng.randi() % 3
		for j in range(nseg):
			var ln: float = 0.5 + lv.rng.randf() * 1.2
			var qx: float = px + cos(dir) * ln
			var qz: float = pz + sin(dir) * ln
			_seg(crack, Vector3(px, 0.004, pz), Vector3(qx, 0.004, qz), 0.014, Vector3.UP)
			px = qx
			pz = qz
			dir += (lv.rng.randf() - 0.5) * 1.1

	# 沥青补丁：一块块颜色略深的矩形。
	var patch: Geom.Builder = B["patch"]
	for i in range(9):
		var px2: float = lerpf(X0 + 6.0, X1 - 8.0, lv.rng.randf())
		var pz2: float = lerpf(ROAD_Z0 + 0.8, ROAD_Z1 - 1.8, lv.rng.randf())
		var w: float = 1.2 + lv.rng.randf() * 1.6
		var h: float = 0.8 + lv.rng.randf() * 1.0
		patch.box(Vector3(px2, 0.0006, pz2), Vector3(px2 + w, 0.0036, pz2 + h))

# =====================================================================================
# 墙面污渍 / 水痕 / 涂鸦
# =====================================================================================

static func _wear(lv, B: Dictionary) -> void:
	var stain: Geom.Builder = B["stain"]
	# 渗水痕：从 2.4m 板缝往下淌，宽度和长度都随机。
	for i in range(26):
		var north: bool = lv.rng.randf() < 0.5
		var coord: float = Z_N if north else Z_S
		var n := Vector3(0, 0, 1) if north else Vector3(0, 0, -1)
		var t: float = lerpf(X0 + 2.0, X1 - 2.0, lv.rng.randf())
		var w: float = 0.10 + lv.rng.randf() * 0.26
		var h: float = 0.7 + lv.rng.randf() * 1.5
		_wq(stain, "x", coord, n, t - w * 0.5, t + w * 0.5, 2.36 - h, 2.36,
			PANEL_D + 0.004)

	# 涂鸦：低处板面上的几笔，颜色是褪掉的锈红 / 暗绿。
	var ga: Geom.Builder = B["graf_a"]
	var gb: Geom.Builder = B["graf_b"]
	for i in range(7):
		var north2: bool = lv.rng.randf() < 0.5
		var coord2: float = Z_N if north2 else Z_S
		var n2 := Vector3(0, 0, 1) if north2 else Vector3(0, 0, -1)
		var g: Geom.Builder = ga if lv.rng.randf() < 0.5 else gb
		var cx: float = lerpf(X0 + 4.0, X1 - 4.0, lv.rng.randf())
		var cy: float = 1.05 + lv.rng.randf() * 0.55
		var strokes: int = 3 + lv.rng.randi() % 4
		for k in range(strokes):
			var a0: float = lv.rng.randf() * TAU
			var a1: float = a0 + 0.6 + lv.rng.randf() * 1.4
			var r: float = 0.16 + lv.rng.randf() * 0.16
			_seg(g, _wp("x", coord2, n2, cx + cos(a0) * r, cy + sin(a0) * r,
					PANEL_D + 0.006),
				_wp("x", coord2, n2, cx + cos(a1) * r, cy + sin(a1) * r,
					PANEL_D + 0.006), 0.018, n2)

# =====================================================================================
# 可行走点
# =====================================================================================

static func _walk(lv) -> void:
	var pts: Array = []
	var x: float = X0 + 2.0
	while x <= X1 - 2.0:
		pts.append(Vector3(x, 0.0, Z_MID))
		x += 4.0
	var x2: float = X0 + 3.0
	while x2 <= X1 - 3.0:
		pts.append(Vector3(x2, WALK_Y, 10.4))
		pts.append(Vector3(x2, WALK_Y, 20.8))
		x2 += 8.0

	for br in BRANCHES:
		var path: Array = []
		var i := 0
		while i + 1 < br.size():
			path.append(Vector2(float(br[i]), float(br[i + 1])))
			i += 2
		for j in range(path.size() - 1):
			var a: Vector2 = path[j]
			var b: Vector2 = path[j + 1]
			var steps: int = maxi(1, int(ceil(a.distance_to(b) / 2.0)))
			for k in range(steps):
				var t: float = float(k) / float(steps)
				var p: Vector2 = a.lerp(b, t)
				pts.append(Vector3(p.x, WALK_Y, p.y))

	lv.walk_pts.append_array(pts)

# =====================================================================================
# 提交 / 诊断
# =====================================================================================

static func _commit(lv, B: Dictionary) -> void:
	for k in B.keys():
		var b: Geom.Builder = B[k]
		if b.is_empty():
			continue
		var mi: MeshInstance3D = b.build(b.mat)
		lv.add_child(mi)

static func _commit_solid(lv, b: Geom.Builder) -> void:
	if b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	mi.visible = false
	lv.add_child(mi)
	mi.add_child(Geom.add_collision(mi))

static func _report(lv) -> void:
	var meshes := 0
	var tris := 0
	var lights := 0
	for c in lv.get_children():
		if c is MeshInstance3D:
			meshes += 1
			var m: Mesh = (c as MeshInstance3D).mesh
			if m != null:
				for s in range(m.get_surface_count()):
					tris += int(m.surface_get_array_len(s) / 3)
		elif c is OmniLight3D:
			lights += 1
	print("[HUB] meshes=", meshes, " tris=", tris, " lights=", lights)
