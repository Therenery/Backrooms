extends RefCounted
## Level 974「Kitty's House / 凯蒂的家」独立生成器。
##
## 原页（backrooms-wiki.wikidot.com/level-974）要点：
##   · 约 970 平方英尺的粉色住宅，室内没有任何通往室外的实体门；
##   · 窗户里显示的是画出来的户外风景，柔和的粉彩色调；
##   · 房间只有普通卧室、主卧、两间浴室、客厅、餐厅/厨房；
##   · 只有餐厅与普通卧室真正配了家具；主卧空着，后墙留一张粉白猫窝；
##   · 墙面主色是 Baker-Miller pink，配白色踢脚线与顶角线；
##   · 餐厅紧挨厨房，粉色木质卡座包住餐桌两面；
##   · 普通卧室：床嵌在两侧凸出的墙体之间，门左侧是开放式衣柜壁龛，
##     床对面平行摆一张木书桌，桌上是一台 Windows 95 时代的米白 CRT。
##
## 平面（10.2 × 9.0 m，层高 2.68 m）：
##   北排  主卧(0.22..4.00) | 浴室一(4.12..6.18) | 普通卧室(6.30..9.98)
##   中间  走廊 1.3 m 宽（z 4.22..5.52），串起南北两排
##   南排  客厅(0.22..4.30) | 浴室二(4.42..6.18) | 餐厅+厨房(6.30..9.98)
##   出生点在普通卧室门槛内侧，正对床、海报、衣柜与书桌 CRT；
##   合成台随后被挪到走廊东端的死角，不挡卧室视线。
##
## 几何全部是本文件的多体块家具与线脚：粉墙、白踢脚、圆吸顶灯、
## 嵌入式衣柜、木书桌 + CRT、L 形卡座、冰箱与料理台、浴缸/淋浴间。
## 本层没有可用的现成模型能对上这套粉白配色，所以家具按真实尺寸手工搭。
## 灯光：8 盏吸顶灯 + 书桌台灯，全部暖白偏粉。

# ---------------------------------------------------------------- 尺寸
const CEIL := 2.68
const IX0 := 0.22
const IX1 := 9.98
const IZ0 := 0.22
const IZ1 := 8.78
const NZ1 := 4.10          # 北排南墙内表面
const HZ0 := 4.22          # 走廊北表面
const HZ1 := 5.52          # 走廊南表面
const SZ0 := 5.64          # 南排北表面
const MX1 := 4.00          # 主卧东墙
const BX0 := 4.12          # 浴室一西墙
const BX1 := 6.18          # 浴室一东墙
const BDX0 := 6.30         # 普通卧室西墙
const LVX1 := 4.30         # 客厅东墙
const B2X0 := 4.42         # 浴室二西墙
const KX0 := 6.30          # 厨房西墙

## 普通卧室入口的中央空地：z=3.78 是卧室门内侧 0.32 m 处，
## 玩家胶囊（半径 0.32）刚好不顶到 z=4.10 的南墙，不会被门框往北推。
## 前方到床尾（z=2.40）还有 1.38 m 空地，粉地毯与踢脚线完整露出。
const SPAWN := Vector3(8.10, 0.0, 3.78)
## 正对卧室纵深：床与玩偶在正中，衣柜在左，书桌 CRT 在右，北墙海报在床头正上方。
const SPAWN_YAW := 0.0

## 家具占位（[x0, z0, x1, z1]），寻路点要绕开
const BLOCK := [
	[7.30, 0.26, 9.02, 2.40],   # 床
	[9.30, 2.48, 9.98, 4.02],   # 书桌
	[6.30, 2.48, 7.00, 4.10],   # 衣柜壁龛
	[6.30, 0.22, 7.02, 0.96],   # 床头左侧凸墙
	[9.28, 0.22, 9.98, 0.96],   # 床头右侧凸墙
	[7.28, 5.58, 9.98, 6.40],   # 料理台 + 冰箱
	[6.30, 6.42, 6.98, 7.36],   # 食品柜
	[7.48, 7.28, 9.98, 8.78],   # 卡座 + 餐桌
	[4.20, 0.22, 6.02, 1.10],   # 浴缸
	[4.20, 1.48, 4.92, 2.26],   # 马桶
	[5.52, 1.40, 6.18, 2.78],   # 洗手台
	[4.42, 7.72, 5.52, 8.78],   # 淋浴间
	[4.42, 6.26, 5.12, 7.04],   # 马桶
	[5.56, 6.12, 6.18, 7.22],   # 洗手台
	[1.48, 0.22, 2.74, 1.08],   # 猫窝
]

# =====================================================================================
# 入口
# =====================================================================================

static func build(lv) -> void:
	lv._init_grid_open()
	# 通用细节系统靠 cell_walls 找墙。本层是一整片开阔的室内，网格里没有墙，
	# 不全部置 false 的话它会在每 3.2 m 的格边上贴一圈深色踢脚线和出口牌。
	_clear_cell_walls(lv)
	lv.builder = "house974"
	lv.def["no_ceil"] = true
	# 原页明确说没有通往室外的门；本层的切出方式是找一面粉墙 noclip。
	# 出口门留着会在出生点脚下生成一扇，直接把卧室门口堵死。
	lv.def["exits"] = []
	lv.walk_bounds = Rect2(-0.4, -0.4, 11.0, 9.8)
	_tune_env(lv)

	var M: Dictionary = _mats(lv)
	_build_shell(lv, M)
	_build_trim(lv, M)
	_build_windows(lv, M)
	_build_bedroom(lv, M)
	_build_master(lv, M)
	_build_living(lv, M)
	_build_kitchen(lv, M)
	_build_baths(lv, M)
	_build_stains(lv, M)
	var light_n: int = _build_lights(lv, M)

	# walk_pts 必须等 level._ready() 跑完再填：通用细节系统会在 setup 末尾
	# 往 walk_pts 上撒垃圾桶、纸箱、灭火器。空数组让它们全部跳过，
	# 下一帧再把寻路点补上，客厅里就不会再长出一个巨型垃圾桶。
	var pts: Array = _walk_points()
	_seed_walk_later(lv, pts)
	lv.add_child(DbgProbe.new())
	# 截图助手把玩家抬到地面上方 1 m 再放开，截图却在下落途中就拍了：
	# 相机停在 2.55 m，几乎贴住 2.68 m 的天花，床、玩偶和地毯全被挤出画面，
	# 天花灯罩也正好落在视平线上。这里把还没落地的玩家直接放回地面。
	lv.add_child(SpawnSettle.new(SPAWN))

	lv.spawn_cell = SPAWN
	lv.player_spawn = SPAWN + Vector3(0.0, 0.2, 0.0)
	lv.spawn_yaw = SPAWN_YAW
	_sync_spawn_yaw(lv)

	print("[L974] walk=", pts.size(), " lights=", light_n,
		" spawn=", lv.player_spawn, " ceil=", CEIL)
	_report(lv)

## shot_helper 的 _place_player 会把玩家身体旋转设成随机值（seed 7 时是 2.71 rad，
## 正好扭头对着南墙），而截图取的是注入鼠标位移之前渲染的那一帧。
## 每帧把身体朝向同步回 yaw（引擎里本来就是不变式，只有开发工具会打破它），
## spawn_yaw 才会真正决定进层第一眼看哪里。
static func _sync_spawn_yaw(lv) -> void:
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

## 统计本层自己提交的网格数/三角面数（不含随后由通用细节系统补的道具）
static func _report(lv) -> void:
	var meshes: int = 0
	var tris: int = 0
	for c in lv.get_children():
		if c is MeshInstance3D:
			meshes += 1
			var m: Mesh = (c as MeshInstance3D).mesh
			if m != null:
				for s in range(m.get_surface_count()):
					tris += int(m.surface_get_array_len(s) / 3)
	print("[L974] meshes=", meshes, " tris=", tris)

static func _clear_cell_walls(lv) -> void:
	var w: int = int(lv.W)
	var h: int = int(lv.H)
	for i in range(w):
		for j in range(h):
			if i + 1 < w:
				lv._set_wall(i, j, i + 1, j, false)
			if j + 1 < h:
				lv._set_wall(i, j, i, j + 1, false)

## 环境：参考图是"只开一盏吸顶灯"的昏暗粉房间，环境光只做铺底，
## 亮度交给吸顶灯与书桌台灯。粉墙吸光，环境光要比冷白房间高一点。
static func _tune_env(lv) -> void:
	var e: Environment = lv.env
	if e == null:
		return
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_sky_contribution = 0.0
	e.ambient_light_color = Color(0.72, 0.62, 0.64)
	e.ambient_light_energy = 0.55
	e.tonemap_exposure = 0.96
	e.background_color = Color(0.045, 0.032, 0.036)
	e.fog_enabled = true
	e.fog_light_color = Color(0.48, 0.38, 0.40)
	e.fog_density = 0.0045
	e.volumetric_fog_enabled = false
	e.ssao_enabled = true
	e.ssao_radius = 1.05
	e.ssao_intensity = 1.20
	e.ssao_power = 1.5
	e.ssil_enabled = true
	e.ssil_radius = 1.2
	e.ssil_intensity = 0.55
	e.ssr_enabled = false
	e.glow_enabled = true
	e.glow_intensity = 0.42
	e.glow_hdr_threshold = 1.05
	e.adjustment_saturation = 1.00
	e.adjustment_contrast = 1.14

# =====================================================================================
# 材质
# =====================================================================================

static func _mats(lv) -> Dictionary:
	var M := {}
	# 墙：保留 beige_wall_001 的石膏颗粒，只把反照率染成贝克-米勒粉。
	# 之前用纯色漆面，墙面像一张没有厚度的粉纸；颗粒与细微凹凸全靠这张贴图。
	M["wall"] = lv._pbr("beige_wall_001", 1.75, Color(1.0, 0.84, 0.88),
		{"normal_scale": 0.95, "roughness": 0.95})
	# 浴室/厨房墙裙：浅粉白瓷砖
	M["tile"] = lv._pbr("porcelain_001", 1.05, Color(0.97, 0.85, 0.87),
		{"normal_scale": 0.55, "roughness": 0.38})
	M["floor_tile"] = lv._pbr("porcelain_001", 0.95, Color(0.97, 0.91, 0.91),
		{"normal_scale": 0.6, "roughness": 0.32})
	# 天花：奶白乳胶漆，带旧石膏的细颗粒和淡黄污渍
	M["ceil"] = lv._pbr("beige_wall_001", 2.6, Color(1.0, 0.97, 0.94),
		{"normal_scale": 0.35, "roughness": 0.98})
	# 地毯：dirty_carpet 的反照率本身是接近黑色的深褐（0.2 左右），乘上粉色也只剩黑，
	# 截图里整个下半屏就是一块黑地板。改成"纯色 + 织物法线"的奶粉色短绒，
	# 才有参考图里被吸顶灯照亮的旧粉地毯。
	M["carpet"] = _paint(lv, "poly_wool_herringbone", Color(0.93, 0.75, 0.78), 0.98, 1.10)
	M["carpet_old"] = _paint(lv, "poly_wool_herringbone", Color(0.72, 0.52, 0.55), 0.98, 1.10)
	M["carpet_clean"] = _paint(lv, "poly_wool_herringbone", Color(0.97, 0.83, 0.85), 0.98, 1.10)
	# 白漆木线脚：留一点石膏颗粒，不要做成发光白条
	M["trim"] = lv._pbr("beige_wall_001", 0.95, Color(0.97, 0.95, 0.90),
		{"normal_scale": 0.45, "roughness": 0.55})
	M["wood"] = lv._pbr("oak_wood_planks", 0.85, Color(0.70, 0.50, 0.36),
		{"normal_scale": 0.9, "roughness": 0.72})
	M["pinkwood"] = _paint(lv, "oak_wood_planks", Color(0.94, 0.68, 0.72), 0.68, 0.55)
	M["wood_dark"] = lv._pbr("oak_wood_planks", 0.8, Color(0.42, 0.30, 0.22),
		{"normal_scale": 0.8, "roughness": 0.8})
	# 布艺：照片反照率太暗，一律换成纯色 + 织物法线，才有参考图那种奶粉色
	M["fabric_pink"] = _paint(lv, "poly_wool_herringbone", Color(0.95, 0.70, 0.74), 0.98, 0.80)
	# 被子单独一张更深的粉：主灯就在床顶正上方，fabric_pink 的亮度会被顶到发白，
	# 整张床看起来像一块白板。参考图里被子是明确的脏粉色。
	M["duvet"] = _paint(lv, "poly_wool_herringbone", Color(0.80, 0.55, 0.60), 1.0, 1.0)
	M["fabric_cream"] = _paint(lv, "poly_wool_herringbone", Color(0.97, 0.93, 0.89), 0.98, 0.80)
	M["curtain"] = _paint(lv, "poly_wool_herringbone", Color(0.99, 0.90, 0.91), 1.0, 0.60)
	# 毛绒玩具
	M["pl_pink"] = _paint(lv, "fabric_leather_01", Color(0.97, 0.66, 0.73), 0.95, 0.45)
	M["pl_cream"] = _paint(lv, "fabric_leather_01", Color(0.97, 0.92, 0.84), 0.95, 0.45)
	M["pl_brown"] = _paint(lv, "fabric_leather_01", Color(0.70, 0.48, 0.34), 0.95, 0.45)
	M["pl_mint"] = _paint(lv, "fabric_leather_01", Color(0.68, 0.87, 0.80), 0.95, 0.45)
	M["pl_yellow"] = _paint(lv, "fabric_leather_01", Color(0.98, 0.86, 0.54), 0.95, 0.45)
	M["pl_dark"] = _flat(Color(0.14, 0.11, 0.12), 0.6)
	# 硬质
	M["beige"] = _paint(lv, "beige_wall_001", Color(0.90, 0.87, 0.76), 0.55, 0.30)
	M["white"] = lv._pbr("porcelain_001", 0.7, Color(0.95, 0.94, 0.92),
		{"roughness": 0.42, "normal_scale": 0.35})
	M["metal"] = lv._pbr("metal_plate", 0.5, Color(0.78, 0.76, 0.73),
		{"roughness": 0.32, "metallic": 0.85})
	M["porcelain"] = lv._pbr("porcelain_001", 0.6, Color(0.96, 0.95, 0.94),
		{"roughness": 0.18, "normal_scale": 0.3})
	M["black"] = lv._pbr("metal_plate", 0.35, Color(0.12, 0.12, 0.13),
		{"roughness": 0.5, "metallic": 0.2})
	M["stone"] = lv._pbr("porcelain_001", 0.8, Color(0.94, 0.88, 0.86),
		{"roughness": 0.28, "normal_scale": 0.3})
	M["mirror"] = Geom.plain_material("l974_mirror", Color(0.82, 0.86, 0.88), 0.08, 0.10)
	M["glass"] = _glass_material()
	M["paper"] = _paint(lv, "hessian_380", Color(0.98, 0.96, 0.92), 0.92, 0.12)
	# 印刷油墨（海报）——纯色，不能套照片贴图，否则粉色会变成土褐
	M["ink_pink"] = _flat(Color(0.94, 0.50, 0.64), 0.9)
	M["ink_blue"] = _flat(Color(0.42, 0.60, 0.80), 0.9)
	M["ink_yellow"] = _flat(Color(0.97, 0.82, 0.44), 0.9)
	M["ink_dark"] = _flat(Color(0.22, 0.17, 0.18), 0.9)
	# 挂衣颜色
	M["cl_pink"] = _paint(lv, "denim_fabric", Color(0.95, 0.64, 0.72), 0.95, 0.25)
	M["cl_yellow"] = _paint(lv, "denim_fabric", Color(0.97, 0.86, 0.52), 0.95, 0.25)
	M["cl_mint"] = _paint(lv, "denim_fabric", Color(0.68, 0.88, 0.80), 0.95, 0.25)
	M["cl_lav"] = _paint(lv, "denim_fabric", Color(0.80, 0.72, 0.90), 0.95, 0.25)
	M["cl_white"] = _paint(lv, "denim_fabric", Color(0.97, 0.95, 0.92), 0.95, 0.25)
	# 自发光
	M["glow"] = Geom.plain_material("l974_lamp_glow", Color(1.0, 0.84, 0.66), 0.35, 1.60)
	M["glow_cool"] = Geom.plain_material("l974_closet_glow", Color(0.98, 0.94, 0.90), 0.4, 0.75)
	M["screen"] = Geom.plain_material("l974_crt_screen", Color(0.52, 0.72, 0.88), 0.35, 0.55)
	# 污渍：半透明叠在墙面上，才像渗出来的霉斑而不是贴纸
	M["stain_wall"] = _flat_a(Color(0.34, 0.22, 0.22, 0.26), 1.0)
	M["stain_ceil"] = _flat_a(Color(0.50, 0.42, 0.34, 0.22), 1.0)
	# 窗外粉彩画：一块平面上的手绘色块，必须是不受光的纯色。
	# 原页的窗外是"coquette 主题的画"，天空本身也是粉的。
	M["p_sky"] = _flat(Color(0.97, 0.83, 0.87), 1.0)
	M["p_hill"] = _flat(Color(0.87, 0.73, 0.78), 1.0)
	M["p_meadow"] = _flat(Color(0.90, 0.82, 0.76), 1.0)
	M["p_sun"] = _flat(Color(1.0, 0.96, 0.80), 1.0)
	M["p_cloud"] = _flat(Color(1.0, 0.97, 0.97), 1.0)
	M["p_tree"] = _flat(Color(0.62, 0.74, 0.62), 1.0)
	M["p_trunk"] = _flat(Color(0.60, 0.48, 0.40), 1.0)
	return M

## 纯色漆面：借一张 PBR 的法线/粗糙度贴图，反照率换成纯色。
## 墙面要的是"刷了粉漆的石膏"，不是"粉色滤镜下的旧墙纸"。
static func _paint(lv, id: String, col: Color, rough: float, nscale: float) -> StandardMaterial3D:
	var base: Material = lv._pbr(id, 1.4, Color.WHITE,
		{"roughness": rough, "normal_scale": nscale})
	var m: StandardMaterial3D = (base as StandardMaterial3D).duplicate() as StandardMaterial3D
	m.albedo_texture = null
	m.albedo_color = col
	m.vertex_color_use_as_albedo = false
	return m

## 纯色不受光材质：海报油墨、窗外画、污渍。
static func _flat(col: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## 半透明纯色：墙面霉斑、天花水渍这类需要叠加的痕迹
static func _flat_a(col: Color, rough := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func _new(m: Material) -> Geom.Builder:
	var b := Geom.Builder.new()
	b.mat = m
	return b

## 淋浴间玻璃：淡青、低不透明度，双面可见
static func _glass_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.72, 0.82, 0.82, 0.22)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.06
	m.metallic = 0.35
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _commit(lv, b: Geom.Builder, solid: bool, cast_shadow := true) -> void:
	if b == null or b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	lv.add_child(mi)
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if solid:
		mi.add_child(Geom.add_collision(mi))

# =====================================================================================
# 基础几何工具
# =====================================================================================

## 四边形，正面朝 n 一侧（Godot 以从正面看顺时针为正面）
static func _quad(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length_squared() < 0.0000000001:
		return
	if g.dot(n) > 0.0:
		b.quad(p3, p2, p1, p0, n)
	else:
		b.quad(p0, p1, p2, p3, n)

static func _tri(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length_squared() < 0.0000000001:
		return
	if g.dot(n) > 0.0:
		b.triangle(p0, p2, p1, n)
	else:
		b.triangle(p0, p1, p2, n)

static func _tri_n(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3, out: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length_squared() < 0.0000000001:
		return
	if g.dot(out) > 0.0:
		b.tri_n(p0, p2, p1, n0, n2, n1)
	else:
		b.tri_n(p0, p1, p2, n0, n1, n2)

## 椭球（毛绒玩具、猫窝、鼠标）
static func _ellip(b: Geom.Builder, c: Vector3, rx: float, ry: float, rz: float,
		seg: int, rings: int) -> void:
	var rows: Array = []
	for i in range(rings + 1):
		var th := PI * float(i) / float(rings)
		var sy := cos(th)
		var sr := sin(th)
		var row: Array = []
		for j in range(seg):
			var ph := TAU * float(j) / float(seg)
			row.append(c + Vector3(cos(ph) * sr * rx, sy * ry, sin(ph) * sr * rz))
		rows.append(row)
	for i in range(rings):
		for j in range(seg):
			var p0: Vector3 = rows[i][j]
			var p1: Vector3 = rows[i][(j + 1) % seg]
			var p2: Vector3 = rows[i + 1][(j + 1) % seg]
			var p3: Vector3 = rows[i + 1][j]
			var n0 := (p0 - c).normalized()
			var n1 := (p1 - c).normalized()
			var n2 := (p2 - c).normalized()
			var n3 := (p3 - c).normalized()
			var out := ((p0 + p2) * 0.5 - c).normalized()
			_tri_n(b, p0, p1, p2, n0, n1, n2, out)
			_tri_n(b, p0, p2, p3, n0, n2, n3, out)

## 竖直圆柱（罐子、灯座、桌腿）
static func _cyl(b: Geom.Builder, c: Vector3, r: float, y0: float, y1: float, seg: int) -> void:
	for j in range(seg):
		var a0 := TAU * float(j) / float(seg)
		var a1 := TAU * float(j + 1) / float(seg)
		var p0 := Vector3(c.x + cos(a0) * r, y0, c.z + sin(a0) * r)
		var p1 := Vector3(c.x + cos(a1) * r, y0, c.z + sin(a1) * r)
		var p2 := Vector3(c.x + cos(a1) * r, y1, c.z + sin(a1) * r)
		var p3 := Vector3(c.x + cos(a0) * r, y1, c.z + sin(a0) * r)
		var am := (a0 + a1) * 0.5
		_quad(b, p0, p1, p2, p3, Vector3(cos(am), 0.0, sin(am)))
	# 顶/底盖
	for j in range(seg):
		var a0 := TAU * float(j) / float(seg)
		var a1 := TAU * float(j + 1) / float(seg)
		var t0 := Vector3(c.x + cos(a0) * r, y1, c.z + sin(a0) * r)
		var t1 := Vector3(c.x + cos(a1) * r, y1, c.z + sin(a1) * r)
		_tri(b, Vector3(c.x, y1, c.z), t0, t1, Vector3.UP)
		var b0 := Vector3(c.x + cos(a0) * r, y0, c.z + sin(a0) * r)
		var b1 := Vector3(c.x + cos(a1) * r, y0, c.z + sin(a1) * r)
		_tri(b, Vector3(c.x, y0, c.z), b0, b1, Vector3.DOWN)

## 平面上的圆盘，正面朝 n
static func _disc(b: Geom.Builder, c: Vector3, r: float, seg: int,
		right: Vector3, up: Vector3, n: Vector3) -> void:
	for j in range(seg):
		var a0 := TAU * float(j) / float(seg)
		var a1 := TAU * float(j + 1) / float(seg)
		var p0 := c + right * (cos(a0) * r) + up * (sin(a0) * r)
		var p1 := c + right * (cos(a1) * r) + up * (sin(a1) * r)
		_tri(b, c, p0, p1, n)

## 不规则色斑（墙面污渍、天花板水渍、地毯磨损）
static func _blob(b: Geom.Builder, c: Vector3, right: Vector3, up: Vector3,
		rx: float, ry: float, n: Vector3, seg: int, rng: RandomNumberGenerator) -> void:
	var pts: Array = []
	for i in range(seg):
		var a := TAU * float(i) / float(seg)
		var k := rng.randf_range(0.62, 1.18)
		pts.append(c + right * (cos(a) * rx * k) + up * (sin(a) * ry * k))
	for i in range(seg):
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[(i + 1) % seg]
		_tri(b, c, p0, p1, n)

## 贴在墙面上的矩形（右手轴 right、竖直轴 up）
static func _rect(b: Geom.Builder, c: Vector3, right: Vector3, up: Vector3,
		w: float, h: float, n: Vector3) -> void:
	var hw := w * 0.5
	var hh := h * 0.5
	_quad(b, c - right * hw - up * hh, c + right * hw - up * hh,
		c + right * hw + up * hh, c - right * hw + up * hh, n)

## 从墙面上的两点沿法线方向挤出一块板
static func _slab(b: Geom.Builder, a: Vector3, d: Vector3, n: Vector3,
		depth: float, y0: float, y1: float) -> void:
	var e := n * depth
	var x0 := minf(minf(a.x, d.x), minf(a.x + e.x, d.x + e.x))
	var x1 := maxf(maxf(a.x, d.x), maxf(a.x + e.x, d.x + e.x))
	var z0 := minf(minf(a.z, d.z), minf(a.z + e.z, d.z + e.z))
	var z1 := maxf(maxf(a.z, d.z), maxf(a.z + e.z, d.z + e.z))
	b.box(Vector3(x0, y0, z0), Vector3(x1, y1, z1))

## 沿 X 走向的墙，z 是墙中线；holes = [[x0, x1, 洞高], ...]
static func _wall_x(b: Geom.Builder, x0: float, x1: float, zc: float, t: float,
		h: float, holes: Array) -> void:
	var za := zc - t * 0.5
	var zb := zc + t * 0.5
	var list: Array = holes.duplicate()
	list.sort_custom(func(a, c): return float(a[0]) < float(c[0]))
	var cur := x0
	for hole in list:
		var ha: float = float(hole[0])
		var hb: float = float(hole[1])
		var hh: float = float(hole[2])
		if ha > cur + 0.001:
			b.box(Vector3(cur, 0.0, za), Vector3(ha, h, zb))
		if hh < h:
			b.box(Vector3(ha, hh, za), Vector3(hb, h, zb))
		cur = hb
	if cur < x1 - 0.001:
		b.box(Vector3(cur, 0.0, za), Vector3(x1, h, zb))

## 沿 Z 走向的墙，x 是墙中线
static func _wall_z(b: Geom.Builder, z0: float, z1: float, xc: float, t: float,
		h: float, holes: Array) -> void:
	var xa := xc - t * 0.5
	var xb := xc + t * 0.5
	var list: Array = holes.duplicate()
	list.sort_custom(func(a, c): return float(a[0]) < float(c[0]))
	var cur := z0
	for hole in list:
		var ha: float = float(hole[0])
		var hb: float = float(hole[1])
		var hh: float = float(hole[2])
		if ha > cur + 0.001:
			b.box(Vector3(xa, 0.0, cur), Vector3(xb, h, ha))
		if hh < h:
			b.box(Vector3(xa, hh, ha), Vector3(xb, h, hb))
		cur = hb
	if cur < z1 - 0.001:
		b.box(Vector3(xa, 0.0, cur), Vector3(xb, h, z1))

## 踢脚线：沿 X，z 是墙面，side=+1 表示房间在 +Z
static func _skirt_x(b: Geom.Builder, x0: float, x1: float, z: float, side: float,
		gaps: Array) -> void:
	var list: Array = []
	for g in gaps:
		list.append([maxf(x0, float(g[0])), minf(x1, float(g[1]))])
	list.sort_custom(func(a, c): return float(a[0]) < float(c[0]))
	var cur := x0
	for g in list:
		var ga: float = float(g[0])
		var gb: float = float(g[1])
		if ga > cur + 0.002:
			_skirt_seg_x(b, cur, ga, z, side)
		cur = maxf(cur, gb)
	if cur < x1 - 0.002:
		_skirt_seg_x(b, cur, x1, z, side)

static func _skirt_seg_x(b: Geom.Builder, x0: float, x1: float, z: float, side: float) -> void:
	var za := minf(z, z + side * 0.026) - 0.002
	var zb := maxf(z, z + side * 0.026) + 0.002
	b.box(Vector3(x0 - 0.004, 0.0, za), Vector3(x1 + 0.004, 0.12, zb))

static func _skirt_z(b: Geom.Builder, z0: float, z1: float, x: float, side: float,
		gaps: Array) -> void:
	var list: Array = []
	for g in gaps:
		list.append([maxf(z0, float(g[0])), minf(z1, float(g[1]))])
	list.sort_custom(func(a, c): return float(a[0]) < float(c[0]))
	var cur := z0
	for g in list:
		var ga: float = float(g[0])
		var gb: float = float(g[1])
		if ga > cur + 0.002:
			_skirt_seg_z(b, cur, ga, x, side)
		cur = maxf(cur, gb)
	if cur < z1 - 0.002:
		_skirt_seg_z(b, cur, z1, x, side)

static func _skirt_seg_z(b: Geom.Builder, z0: float, z1: float, x: float, side: float) -> void:
	var xa := minf(x, x + side * 0.026) - 0.002
	var xb := maxf(x, x + side * 0.026) + 0.002
	b.box(Vector3(xa, 0.0, z0 - 0.004), Vector3(xb, 0.12, z1 + 0.004))

## 顶角线
static func _crown_x(b: Geom.Builder, x0: float, x1: float, z: float, side: float) -> void:
	var za := minf(z, z + side * 0.028) - 0.002
	var zb := maxf(z, z + side * 0.028) + 0.002
	b.box(Vector3(x0, CEIL - 0.085, za), Vector3(x1, CEIL + 0.02, zb))

static func _crown_z(b: Geom.Builder, z0: float, z1: float, x: float, side: float) -> void:
	var xa := minf(x, x + side * 0.028) - 0.002
	var xb := maxf(x, x + side * 0.028) + 0.002
	b.box(Vector3(xa, CEIL - 0.085, z0), Vector3(xb, CEIL + 0.02, z1))

## 房间一圈的踢脚线 + 顶角线；gaps 用绝对坐标
static func _room_trim(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float,
		gn: Array, gs: Array, gw: Array, ge: Array) -> void:
	_skirt_x(b, x0, x1, z0, 1.0, gn)
	_skirt_x(b, x0, x1, z1, -1.0, gs)
	_skirt_z(b, z0, z1, x0, 1.0, gw)
	_skirt_z(b, z0, z1, x1, -1.0, ge)
	_crown_x(b, x0, x1, z0, 1.0)
	_crown_x(b, x0, x1, z1, -1.0)
	_crown_z(b, z0, z1, x0, 1.0)
	_crown_z(b, z0, z1, x1, -1.0)

## 门套（沿 X 的墙）
static func _casing_x(b: Geom.Builder, xa: float, xb: float, zc: float, t: float, h: float) -> void:
	var za := zc - t * 0.5 - 0.022
	var zb := zc + t * 0.5 + 0.022
	b.box(Vector3(xa - 0.065, 0.0, za), Vector3(xa, h + 0.065, zb))
	b.box(Vector3(xb, 0.0, za), Vector3(xb + 0.065, h + 0.065, zb))
	b.box(Vector3(xa, h, za), Vector3(xb, h + 0.065, zb))
	b.box(Vector3(xa, 0.0, za), Vector3(xb, 0.018, zb))

## 门套（沿 Z 的墙）
static func _casing_z(b: Geom.Builder, za: float, zb: float, xc: float, t: float, h: float) -> void:
	var xa := xc - t * 0.5 - 0.022
	var xb := xc + t * 0.5 + 0.022
	b.box(Vector3(xa, 0.0, za - 0.065), Vector3(xb, h + 0.065, za))
	b.box(Vector3(xa, 0.0, zb), Vector3(xb, h + 0.065, zb + 0.065))
	b.box(Vector3(xa, h, za), Vector3(xb, h + 0.065, zb))
	b.box(Vector3(xa, 0.0, za), Vector3(xb, 0.018, zb))

## 墙面插座/开关面板
static func _plate(b: Geom.Builder, c: Vector3, n: Vector3, w: float, h: float) -> void:
	var right := Vector3(-n.z, 0.0, n.x)
	var p := c + n * 0.012
	b.box(Vector3(minf(p.x - right.x * w, p.x + right.x * w) - 0.008, p.y - h * 0.5, minf(p.z - right.z * w, p.z + right.z * w) - 0.008),
		Vector3(maxf(p.x - right.x * w, p.x + right.x * w) + 0.008, p.y + h * 0.5, maxf(p.z - right.z * w, p.z + right.z * w) + 0.008))

# =====================================================================================
# 外壳：地板 / 天花 / 内外墙
# =====================================================================================

static func _build_shell(lv, M: Dictionary) -> void:
	var fb: Geom.Builder = _new(M["carpet"])
	fb.box(Vector3(-0.25, -0.25, -0.25), Vector3(10.45, 0.005, 9.25))
	# 厨房与两间浴室铺浅粉白瓷砖，比地毯高 7 mm 当门槛落差
	var tb: Geom.Builder = _new(M["floor_tile"])
	tb.box(Vector3(KX0, 0.0, SZ0), Vector3(IX1, 0.013, IZ1))
	tb.box(Vector3(B2X0, 0.0, SZ0), Vector3(BX1, 0.013, IZ1))
	tb.box(Vector3(BX0, 0.0, IZ0), Vector3(BX1, 0.013, NZ1))
	var cb: Geom.Builder = _new(M["ceil"])
	cb.box(Vector3(-0.25, CEIL - 0.012, -0.25), Vector3(10.45, CEIL + 0.30, 9.25))
	_commit(lv, fb, true)
	_commit(lv, tb, true)
	_commit(lv, cb, true)

	var wb: Geom.Builder = _new(M["wall"])
	# 外墙（0.22 厚），室内没有通往室外的门
	wb.box(Vector3(0.0, 0.0, 0.0), Vector3(10.20, CEIL, 0.22))
	wb.box(Vector3(0.0, 0.0, 8.78), Vector3(10.20, CEIL, 9.00))
	wb.box(Vector3(0.0, 0.0, 0.22), Vector3(0.22, CEIL, 8.78))
	wb.box(Vector3(9.98, 0.0, 0.22), Vector3(10.20, CEIL, 8.78))
	# 北排南墙：主卧门 / 浴室一门 / 卧室门
	_wall_x(wb, IX0, IX1, 4.16, 0.12, CEIL,
		[[1.45, 2.35, 2.06], [4.72, 5.62, 2.06], [7.10, 8.40, 2.10]])
	# 走廊南墙：客厅开口 / 浴室二门 / 厨房门
	_wall_x(wb, IX0, IX1, 5.58, 0.12, CEIL,
		[[1.05, 3.55, 2.30], [4.72, 5.52, 2.04], [6.45, 7.35, 2.06]])
	# 南北向隔墙
	_wall_z(wb, IZ0, NZ1, 4.06, 0.12, CEIL, [])
	_wall_z(wb, IZ0, NZ1, 6.24, 0.12, CEIL, [])
	_wall_z(wb, SZ0, IZ1, 4.36, 0.12, CEIL, [])
	_wall_z(wb, SZ0, IZ1, 6.24, 0.12, CEIL, [])
	# 卧室床头两侧凸出的墙体，床嵌在中间
	wb.box(Vector3(6.30, 0.0, 0.22), Vector3(7.00, CEIL, 0.90))
	wb.box(Vector3(9.30, 0.0, 0.22), Vector3(9.98, CEIL, 0.90))
	# 开放式衣柜壁龛：0.62 m 深，开口朝东
	wb.box(Vector3(6.30, 0.0, 2.55), Vector3(6.92, CEIL, 2.68))
	wb.box(Vector3(6.30, 0.0, 3.98), Vector3(6.92, CEIL, 4.10))
	wb.box(Vector3(6.30, 2.06, 2.68), Vector3(6.92, CEIL, 3.98))
	_commit(lv, wb, true)

	# 浴室墙裙：粉色瓷砖贴到 1.9 m，浴缸一圈到 2.0 m
	var tb2: Geom.Builder = _new(M["tile"])
	# 浴室一
	tb2.box(Vector3(4.12, 0.0, 0.22), Vector3(6.18, 2.00, 0.235))
	tb2.box(Vector3(4.12, 0.0, 0.22), Vector3(4.135, 1.90, 4.10))
	tb2.box(Vector3(6.165, 0.0, 0.22), Vector3(6.18, 1.90, 4.10))
	tb2.box(Vector3(4.12, 0.0, 4.085), Vector3(6.18, 1.90, 4.10))
	# 浴室二
	tb2.box(Vector3(4.42, 0.0, 8.765), Vector3(6.18, 2.00, 8.78))
	tb2.box(Vector3(4.42, 0.0, 5.64), Vector3(4.435, 1.90, 8.78))
	tb2.box(Vector3(6.165, 0.0, 5.64), Vector3(6.18, 1.90, 8.78))
	tb2.box(Vector3(4.42, 0.0, 5.64), Vector3(6.18, 1.90, 5.655))
	# 厨房灶台后挡板
	tb2.box(Vector3(7.30, 0.90, 5.64), Vector3(9.30, 1.52, 5.665))
	_commit(lv, tb2, false)

# =====================================================================================
# 线脚 / 门套 / 窗
# =====================================================================================

static func _build_trim(lv, M: Dictionary) -> void:
	var b: Geom.Builder = _new(M["trim"])
	# 主卧
	_room_trim(b, IX0, IZ0, MX1, NZ1, [], [[1.45, 2.35]], [], [])
	# 浴室一
	_room_trim(b, BX0, IZ0, BX1, NZ1, [], [[4.72, 5.62]], [], [])
	# 普通卧室（西墙留出衣柜开口）
	_room_trim(b, BDX0, IZ0, IX1, NZ1, [], [[7.10, 8.40]], [[2.55, 4.10]], [])
	# 走廊
	_room_trim(b, IX0, HZ0, IX1, HZ1,
		[[1.45, 2.35], [4.72, 5.62], [7.10, 8.40]],
		[[1.05, 3.55], [4.72, 5.52], [6.45, 7.35]], [], [])
	# 客厅
	_room_trim(b, IX0, SZ0, LVX1, IZ1, [[1.05, 3.55]], [], [], [])
	# 浴室二
	_room_trim(b, B2X0, SZ0, BX1, IZ1, [[4.72, 5.52]], [], [], [])
	# 厨房
	_room_trim(b, KX0, SZ0, IX1, IZ1, [[6.45, 7.35]], [], [], [])
	# 凸墙与衣柜壁龛的内侧
	_skirt_z(b, 0.22, 0.90, 7.00, 1.0, [])
	_skirt_z(b, 0.22, 0.90, 9.30, -1.0, [])
	_skirt_x(b, 6.30, 7.00, 0.90, 1.0, [])
	_skirt_x(b, 9.30, 9.98, 0.90, 1.0, [])
	_skirt_x(b, 6.30, 6.92, 2.68, 1.0, [])
	_skirt_x(b, 6.30, 6.92, 3.98, -1.0, [])
	_skirt_z(b, 2.68, 3.98, 6.30, 1.0, [])
	# 门套
	_casing_x(b, 1.45, 2.35, 4.16, 0.12, 2.06)
	_casing_x(b, 4.72, 5.62, 4.16, 0.12, 2.06)
	_casing_x(b, 7.10, 8.40, 4.16, 0.12, 2.10)
	_casing_x(b, 1.05, 3.55, 5.58, 0.12, 2.30)
	_casing_x(b, 4.72, 5.52, 5.58, 0.12, 2.04)
	_casing_x(b, 6.45, 7.35, 5.58, 0.12, 2.06)
	# 衣柜开口的白色边
	b.box(Vector3(6.90, 0.0, 2.62), Vector3(6.96, 2.12, 2.68))
	b.box(Vector3(6.90, 0.0, 3.98), Vector3(6.96, 2.12, 4.04))
	b.box(Vector3(6.90, 2.06, 2.62), Vector3(6.96, 2.12, 4.04))
	# 插座与开关
	_plate(b, Vector3(6.312, 0.28, 1.30), Vector3(1, 0, 0), 0.038, 0.075)
	_plate(b, Vector3(9.968, 0.28, 3.30), Vector3(-1, 0, 0), 0.038, 0.075)
	_plate(b, Vector3(2.90, 0.28, 0.232), Vector3(0, 0, 1), 0.038, 0.075)
	_plate(b, Vector3(7.00, 1.15, 4.232), Vector3(0, 0, 1), 0.040, 0.080)
	_plate(b, Vector3(6.45, 1.15, 5.508), Vector3(0, 0, -1), 0.040, 0.080)
	_plate(b, Vector3(2.55, 1.15, 5.508), Vector3(0, 0, -1), 0.040, 0.080)
	# 门洞地面压条（木色），盖住地毯与瓷砖的接缝
	var tb: Geom.Builder = _new(M["wood"])
	tb.box(Vector3(6.45, 0.0, 5.52), Vector3(7.35, 0.020, 5.64))
	tb.box(Vector3(4.72, 0.0, 5.52), Vector3(5.52, 0.020, 5.64))
	tb.box(Vector3(1.05, 0.0, 5.52), Vector3(3.55, 0.020, 5.64))
	_commit(lv, b, false)
	_commit(lv, tb, false)

## 窗户：内嵌在墙面上的一幅粉彩风景画 + 白窗框 + 窗帘
static func _window(bw: Geom.Builder, bp: Dictionary, bc: Geom.Builder,
		bcur: Geom.Builder, c: Vector3, n: Vector3, w: float, h: float, y0: float) -> void:
	var b_sky: Geom.Builder = bp["sky"]
	var b_hill: Geom.Builder = bp["hill"]
	var b_meadow: Geom.Builder = bp["meadow"]
	var b_sun: Geom.Builder = bp["sun"]
	var b_cloud: Geom.Builder = bp["cloud"]
	var b_tree: Geom.Builder = bp["tree"]
	var b_trunk: Geom.Builder = bp["trunk"]
	var right := Vector3(-n.z, 0.0, n.x)
	var up := Vector3.UP
	var a := c - right * (w * 0.5)
	var d := c + right * (w * 0.5)
	var fw := 0.075
	# 窗台
	_slab(bw, c - right * (w * 0.5 + 0.09), c + right * (w * 0.5 + 0.09), n, 0.11, y0 - 0.055, y0)
	# 边框
	_slab(bw, a, a + right * fw, n, 0.055, y0, y0 + h)
	_slab(bw, d - right * fw, d, n, 0.055, y0, y0 + h)
	_slab(bw, a, d, n, 0.055, y0 + h - fw, y0 + h)
	_slab(bw, a, d, n, 0.055, y0, y0 + fw)
	# 窗芯：粉彩风景
	var ix := w * 0.5 - fw - 0.012
	var iy := h * 0.5 - fw - 0.012
	var ic := Vector3(c.x, y0 + h * 0.5, c.z) + n * 0.012
	# 天空
	_rect(b_sky, ic + n * 0.002 + up * (iy * 0.42), right, up, ix * 2.0, iy * 1.16, n)
	# 远山：一条浅色山带 + 两个尖峰
	_rect(b_hill, ic + n * 0.004 - up * (iy * 0.10), right, up, ix * 2.0, iy * 0.62, n)
	_tri(b_hill, ic + n * 0.004 - right * (ix * 0.55) - up * (iy * 0.34),
		ic + n * 0.004 + right * (ix * 0.10) - up * (iy * 0.34),
		ic + n * 0.004 - right * (ix * 0.22) + up * (iy * 0.20), n)
	_tri(b_hill, ic + n * 0.004 + right * (ix * 0.05) - up * (iy * 0.34),
		ic + n * 0.004 + right * (ix * 0.80) - up * (iy * 0.34),
		ic + n * 0.004 + right * (ix * 0.46) + up * (iy * 0.12), n)
	# 近处草地
	_rect(b_meadow, ic + n * 0.006 - up * (iy * 0.55), right, up, ix * 2.0, iy * 0.90, n)
	# 太阳与云
	var sun_c := ic + n * 0.008 + right * (ix * 0.52) + up * (iy * 0.56)
	_disc(b_sun, sun_c, minf(ix, iy) * 0.20, 14, right, up, n)
	var cl := ic + n * 0.008 - right * (ix * 0.42) + up * (iy * 0.50)
	for k in range(3):
		var cc := cl + right * (float(k) * ix * 0.16) + up * (float(k % 2) * 0.012)
		_disc(b_cloud, cc, minf(ix, iy) * (0.10 + 0.02 * float(k)), 12, right, up, n)
	# 小树
	var tr := ic + n * 0.010 - right * (ix * 0.55) - up * (iy * 0.34)
	b_trunk.box(Vector3(tr.x - 0.012, tr.y - 0.06, tr.z - 0.012),
		Vector3(tr.x + 0.012, tr.y + 0.10, tr.z + 0.012))
	_disc(b_tree, tr + up * 0.16, 0.085, 12, right, up, n)
	# 窗棂
	_slab(bw, ic - right * 0.011, ic + right * 0.011, n, 0.030, y0 + fw, y0 + h - fw)
	_slab(bw, ic - right * ix, ic + right * ix, n, 0.030, ic.y + iy * 0.16 - 0.011,
		ic.y + iy * 0.16 + 0.011)
	# 窗帘：收在窗洞外侧的窄褶，不能盖住玻璃和窗框
	for si in range(2):
		var s: float = -1.0 if si == 0 else 1.0
		var base: Vector3 = c + right * (s * (w * 0.5 + 0.085)) + n * 0.075
		for k in range(2):
			var off: Vector3 = right * (s * float(k) * 0.030)
			var hw := 0.032 - float(k) * 0.005
			_slab(bcur, base + off - right * hw, base + off + right * hw, n, 0.022,
				y0 - 0.32, y0 + h + 0.06)
	# 深色内圈，做出窗洞的厚度
	var e0 := ic - right * ix - up * iy
	var e1 := ic + right * ix - up * iy
	var e2 := ic + right * ix + up * iy
	var e3 := ic - right * ix + up * iy
	var thin := 0.012
	for pair in [[e0, e1], [e1, e2], [e2, e3], [e3, e0]]:
		var p0: Vector3 = pair[0]
		var p1: Vector3 = pair[1]
		var dir := (p1 - p0).normalized()
		var side := dir.cross(n).normalized() * thin
		_quad(bc, p0 - side, p1 - side, p1 + side, p0 + side, n)

## 贴在墙面上的一块板：center 是板中心在墙面上的点，right/up 为面内轴
static func _box_face(b: Geom.Builder, c: Vector3, right: Vector3, n: Vector3,
		w: float, h: float, y0: float, depth: float) -> void:
	var cy := c.y if y0 <= 0.0 else y0 + h * 0.5
	var p := Vector3(c.x, cy, c.z)
	var e := n * depth * 0.5
	var a := p - right * (w * 0.5)
	var d := p + right * (w * 0.5)
	var y0b := cy - h * 0.5
	var y1b := cy + h * 0.5
	b.box(Vector3(minf(a.x, d.x) - absf(e.x), y0b, minf(a.z, d.z) - absf(e.z)),
		Vector3(maxf(a.x, d.x) + absf(e.x), y1b, maxf(a.z, d.z) + absf(e.z)))

static func _build_windows(lv, M: Dictionary) -> void:
	var bw: Geom.Builder = _new(M["trim"])
	var bc: Geom.Builder = _new(M["stain_wall"])
	var bcur: Geom.Builder = _new(M["curtain"])
	var bp := {}
	bp["sky"] = _new(M["p_sky"])
	bp["hill"] = _new(M["p_hill"])
	bp["meadow"] = _new(M["p_meadow"])
	bp["sun"] = _new(M["p_sun"])
	bp["cloud"] = _new(M["p_cloud"])
	bp["tree"] = _new(M["p_tree"])
	bp["trunk"] = _new(M["p_trunk"])
	# 客厅南墙两扇
	_window(bw, bp, bc, bcur, Vector3(1.50, 0.0, 8.78), Vector3(0, 0, -1), 0.90, 1.00, 1.05)
	_window(bw, bp, bc, bcur, Vector3(3.20, 0.0, 8.78), Vector3(0, 0, -1), 0.90, 1.00, 1.05)
	# 主卧西墙一扇
	_window(bw, bp, bc, bcur, Vector3(0.22, 0.0, 1.85), Vector3(1, 0, 0), 0.95, 0.92, 1.20)
	# 厨房东墙、卡座上方一扇
	_window(bw, bp, bc, bcur, Vector3(9.98, 0.0, 7.90), Vector3(-1, 0, 0), 0.95, 0.82, 1.34)
	_commit(lv, bw, false)
	_commit(lv, bc, false)
	_commit(lv, bcur, false)
	for k in bp.keys():
		_commit(lv, bp[k], false)

# =====================================================================================
# 普通卧室（核心视觉）
# =====================================================================================

static func _build_bedroom(lv, M: Dictionary) -> void:
	# --- 床 ---
	var wb: Geom.Builder = _new(M["wood"])
	# 床架四边（单人床，1.10m 宽，卡在两侧凸墙之间）
	wb.box(Vector3(7.50, 0.18, 0.34), Vector3(7.56, 0.44, 2.30))
	wb.box(Vector3(8.54, 0.18, 0.34), Vector3(8.60, 0.44, 2.30))
	wb.box(Vector3(7.50, 0.18, 2.24), Vector3(8.60, 0.50, 2.30))
	wb.box(Vector3(7.50, 0.18, 0.34), Vector3(8.60, 0.44, 0.42))
	# 床腿
	for lx in [7.52, 8.55]:
		for lz in [0.36, 2.24]:
			wb.box(Vector3(lx, 0.0, lz), Vector3(lx + 0.05, 0.18, lz + 0.05))
	# 床头板：木框 + 粉色软包
	wb.box(Vector3(7.53, 0.42, 0.30), Vector3(8.57, 1.18, 0.36))
	wb.box(Vector3(7.47, 0.42, 0.28), Vector3(7.53, 1.22, 0.38))
	wb.box(Vector3(8.57, 0.42, 0.28), Vector3(8.63, 1.22, 0.38))
	wb.box(Vector3(7.47, 1.16, 0.28), Vector3(8.63, 1.24, 0.38))
	# 书桌
	wb.box(Vector3(9.36, 0.72, 2.55), Vector3(9.98, 0.76, 3.95))
	for lx in [9.40, 9.90]:
		for lz in [2.60, 3.86]:
			wb.box(Vector3(lx, 0.0, lz), Vector3(lx + 0.05, 0.72, lz + 0.05))
	wb.box(Vector3(9.93, 0.20, 2.60), Vector3(9.97, 0.72, 3.86))
	# 抽屉柜（靠门一侧）
	wb.box(Vector3(9.44, 0.06, 3.46), Vector3(9.96, 0.72, 3.92))
	for k in range(3):
		var y0 := 0.10 + float(k) * 0.205
		wb.box(Vector3(9.41, y0, 3.50), Vector3(9.44, y0 + 0.185, 3.88))
	# 衣柜内的抽屉柜
	wb.box(Vector3(6.36, 0.0, 2.88), Vector3(6.80, 0.96, 3.82))
	wb.box(Vector3(6.34, 0.96, 2.86), Vector3(6.84, 1.00, 3.84))
	for k in range(4):
		var y0 := 0.06 + float(k) * 0.225
		wb.box(Vector3(6.80, y0, 2.92), Vector3(6.825, y0 + 0.205, 3.78))
	# 最下面一层抽屉拉开
	wb.box(Vector3(6.80, 0.05, 2.95), Vector3(7.04, 0.26, 3.75))
	wb.box(Vector3(6.82, 0.26, 2.96), Vector3(7.03, 0.30, 3.74))
	# 衣柜挂杆
	_rod(wb, Vector3(6.58, 1.84, 2.74), Vector3(6.58, 1.84, 3.94), 0.014)
	# 窗帘盒？卧室没有窗，省掉
	_commit(lv, wb, true)

	# --- 床品 ---
	var fb: Geom.Builder = _new(M["fabric_cream"])
	fb.box(Vector3(7.56, 0.38, 0.42), Vector3(8.54, 0.50, 2.24))
	fb.box(Vector3(7.54, 0.50, 0.40), Vector3(8.56, 0.64, 2.26))
	# 枕头（单人床一只大枕 + 一只粉枕）
	_box_rot(fb, Vector3(8.05, 0.72, 0.66), Vector3(0.62, 0.16, 0.30), 0.06)
	var pb: Geom.Builder = _new(M["duvet"])
	# 粉色被子：盖住床尾 2/3，两侧垂下来
	pb.box(Vector3(7.48, 0.62, 0.92), Vector3(8.62, 0.74, 2.32))
	pb.box(Vector3(7.42, 0.28, 0.94), Vector3(7.49, 0.72, 2.34))
	pb.box(Vector3(8.61, 0.28, 0.94), Vector3(8.68, 0.72, 2.34))
	pb.box(Vector3(7.42, 0.30, 2.31), Vector3(8.68, 0.72, 2.39))
	# 被子上的褶皱：只留薄薄一道，太厚会变成深色横杠
	_box_rot(pb, Vector3(8.05, 0.746, 1.18), Vector3(1.00, 0.012, 0.10), 0.05)
	_box_rot(pb, Vector3(8.03, 0.746, 1.62), Vector3(0.96, 0.010, 0.08), -0.04)
	_box_rot(pb, Vector3(8.08, 0.746, 2.06), Vector3(0.94, 0.010, 0.09), 0.07)
	# 枕头套（粉白各一）
	_box_rot(pb, Vector3(8.03, 0.735, 0.66), Vector3(0.50, 0.10, 0.28), 0.06)
	# 床头软包
	pb.box(Vector3(7.56, 0.46, 0.36), Vector3(8.54, 1.14, 0.40))
	# 床尾搭一条同色系的粉毯：原来用奶油白，从门口看整张床近端是一块惨白平板，
	# 和参考图"整床粉色被褥"的印象相反。
	var th: Geom.Builder = _new(M["duvet"])
	th.box(Vector3(7.44, 0.745, 1.98), Vector3(8.66, 0.788, 2.36))
	th.box(Vector3(7.42, 0.55, 2.30), Vector3(8.68, 0.78, 2.38))
	_commit(lv, th, false)
	_commit(lv, fb, false)
	_commit(lv, pb, false)

	# --- 毛绒玩具 ---
	_plushies(lv, M)

	# --- 海报 ---
	var paper: Geom.Builder = _new(M["paper"])
	var ip: Geom.Builder = _new(M["ink_pink"])
	var ib: Geom.Builder = _new(M["ink_blue"])
	var iy: Geom.Builder = _new(M["ink_yellow"])
	var idk: Geom.Builder = _new(M["ink_dark"])
	# 北墙三张（床头上方）
	_poster(paper, ip, iy, idk, Vector3(7.45, 1.78, 0.224), Vector3(0, 0, 1), 0.54, 0.66, 0)
	_poster(paper, ip, ib, idk, Vector3(8.15, 1.76, 0.224), Vector3(0, 0, 1), 0.58, 0.72, 1)
	_poster(paper, iy, ip, idk, Vector3(8.76, 1.63, 0.224), Vector3(0, 0, 1), 0.40, 0.60, 2)
	# 东墙一张（书桌北侧）
	_poster(paper, ib, ip, idk, Vector3(9.976, 1.72, 1.42), Vector3(-1, 0, 0), 0.42, 0.66, 1)
	# 西墙衣柜上方一张
	_poster(paper, ip, iy, idk, Vector3(6.304, 1.80, 1.05), Vector3(1, 0, 0), 0.40, 0.56, 0)
	_commit(lv, paper, false)
	_commit(lv, ip, false)
	_commit(lv, ib, false)
	_commit(lv, iy, false)
	_commit(lv, idk, false)

	# --- 衣柜里的挂衣 ---
	var cloths := ["cl_pink", "cl_yellow", "cl_mint", "cl_lav", "cl_white"]
	for k in range(7):
		var cb: Geom.Builder = _new(M[cloths[k % cloths.size()]])
		var z := 2.80 + float(k) * 0.165
		var yaw := 0.05 * sin(float(k) * 2.1)
		# 衣架：两根细杆 + 横梁
		_box_rot(cb, Vector3(6.58, 1.72, z), Vector3(0.30, 0.018, 0.018), yaw)
		_box_rot(cb, Vector3(6.58, 1.60, z - 0.09), Vector3(0.018, 0.22, 0.018), 0.0)
		_box_rot(cb, Vector3(6.58, 1.60, z + 0.09), Vector3(0.018, 0.22, 0.018), 0.0)
		# 衣身
		_box_rot(cb, Vector3(6.58, 1.36, z), Vector3(0.11, 0.50, 0.17), yaw)
		# 袖子
		_box_rot(cb, Vector3(6.58, 1.44, z - 0.11), Vector3(0.09, 0.28, 0.08), yaw + 0.18)
		_box_rot(cb, Vector3(6.58, 1.44, z + 0.11), Vector3(0.09, 0.28, 0.08), yaw - 0.18)
		_commit(lv, cb, false)
	# 抽屉里露出的衣服
	var fold: Geom.Builder = _new(M["cl_pink"])
	fold.box(Vector3(6.84, 0.08, 3.00), Vector3(7.02, 0.16, 3.40))
	fold.box(Vector3(6.86, 0.16, 3.02), Vector3(7.02, 0.22, 3.36))
	_commit(lv, fold, false)
	# 衣柜顶部的灯带
	var gl: Geom.Builder = _new(M["glow_cool"])
	gl.box(Vector3(6.34, 2.035, 2.72), Vector3(6.90, 2.055, 2.78))
	_commit(lv, gl, false)

	# --- 书桌上的 CRT 电脑 ---
	_desk_pc(lv, M)
	# --- 桌面小物 ---
	_desk_props(lv, M)

## 一根金属杆（衣柜挂杆、毛巾杆）
static func _rod(b: Geom.Builder, a: Vector3, d: Vector3, r: float) -> void:
	var dir := (d - a)
	var L := dir.length()
	if L < 0.01:
		return
	var u := dir / L
	var side := u.cross(Vector3.UP)
	if side.length() < 0.01:
		side = u.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(u).normalized()
	var seg := 8
	for j in range(seg):
		var a0 := TAU * float(j) / float(seg)
		var a1 := TAU * float(j + 1) / float(seg)
		var o0 := side * (cos(a0) * r) + up * (sin(a0) * r)
		var o1 := side * (cos(a1) * r) + up * (sin(a1) * r)
		var am := (a0 + a1) * 0.5
		var nrm := (side * cos(am) + up * sin(am)).normalized()
		_quad(b, a + o0, a + o1, d + o1, d + o0, nrm)

static func _box_rot(b: Geom.Builder, c: Vector3, size: Vector3, yaw: float) -> void:
	b.box_rot(c, size, yaw)

## 带朝向的局部点
static func _lp(pivot: Vector3, yaw: float, local: Vector3) -> Vector3:
	return pivot + Basis(Vector3.UP, yaw) * local

## 毛绒玩具：全部用椭球组合，粉白棕薄荷黄五色
static func _plushies(lv, M: Dictionary) -> void:
	var bp: Geom.Builder = _new(M["pl_pink"])
	var bc: Geom.Builder = _new(M["pl_cream"])
	var bb: Geom.Builder = _new(M["pl_brown"])
	var bm: Geom.Builder = _new(M["pl_mint"])
	var by: Geom.Builder = _new(M["pl_yellow"])
	var bd: Geom.Builder = _new(M["pl_dark"])
	# 1) 大粉熊
	_bear(bp, bc, bd, Vector3(7.78, 0.74, 1.02), 0.25, 0.14)
	# 2) 奶油兔
	_bunny(bc, bp, bd, Vector3(7.94, 0.74, 1.00), 0.20, -0.18)
	# 3) 棕熊
	_bear(bb, bc, bd, Vector3(8.08, 0.74, 1.04), 0.18, 0.10)
	# 4) 薄荷青蛙
	_frog(bm, bc, bd, Vector3(8.22, 0.74, 1.00), 0.16, 0.0)
	# 5) 小黄鸭
	_duck(by, bc, bd, Vector3(8.34, 0.74, 1.03), 0.13, -0.2)
	# 6) 小白猫
	_bear(bc, bp, bd, Vector3(8.45, 0.74, 0.99), 0.13, 0.24)
	# 7) 粉色小猪
	_pig(bp, bc, bd, Vector3(7.64, 0.74, 0.99), 0.13, 0.3)
	_commit(lv, bp, false)
	_commit(lv, bc, false)
	_commit(lv, bb, false)
	_commit(lv, bm, false)
	_commit(lv, by, false)
	_commit(lv, bd, false)

static func _bear(b: Geom.Builder, acc: Geom.Builder, dark: Geom.Builder,
		c: Vector3, s: float, yaw: float) -> void:
	_ellip(b, _lp(c, yaw, Vector3(0, 0.16 * s / 0.30, 0)), 0.14 * s / 0.30, 0.17 * s / 0.30,
		0.12 * s / 0.30, 14, 10)
	_ellip(b, _lp(c, yaw, Vector3(0, 0.40 * s / 0.30, -0.01)), 0.115 * s / 0.30,
		0.105 * s / 0.30, 0.105 * s / 0.30, 14, 10)
	for sx in [-1.0, 1.0]:
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.078 * s / 0.30, 0.49 * s / 0.30, 0.0)),
			0.045 * s / 0.30, 0.045 * s / 0.30, 0.035 * s / 0.30, 10, 8)
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.145 * s / 0.30, 0.22 * s / 0.30, -0.02)),
			0.045 * s / 0.30, 0.085 * s / 0.30, 0.045 * s / 0.30, 10, 8)
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.075 * s / 0.30, 0.06 * s / 0.30, -0.06)),
			0.05 * s / 0.30, 0.055 * s / 0.30, 0.06 * s / 0.30, 10, 8)
	_ellip(acc, _lp(c, yaw, Vector3(0, 0.375 * s / 0.30, -0.10)), 0.055 * s / 0.30,
		0.045 * s / 0.30, 0.035 * s / 0.30, 10, 8)
	_ellip(acc, _lp(c, yaw, Vector3(0, 0.20 * s / 0.30, -0.105)), 0.075 * s / 0.30,
		0.085 * s / 0.30, 0.025 * s / 0.30, 10, 8)
	_ellip(dark, _lp(c, yaw, Vector3(0, 0.392 * s / 0.30, -0.128)), 0.016 * s / 0.30,
		0.013 * s / 0.30, 0.012 * s / 0.30, 8, 6)
	for sx in [-1.0, 1.0]:
		_ellip(dark, _lp(c, yaw, Vector3(sx * 0.045 * s / 0.30, 0.425 * s / 0.30, -0.098)),
			0.014 * s / 0.30, 0.016 * s / 0.30, 0.010 * s / 0.30, 8, 6)

static func _bunny(b: Geom.Builder, acc: Geom.Builder, dark: Geom.Builder,
		c: Vector3, s: float, yaw: float) -> void:
	var k := s / 0.24
	_ellip(b, _lp(c, yaw, Vector3(0, 0.14 * k, 0)), 0.11 * k, 0.14 * k, 0.10 * k, 14, 10)
	_ellip(b, _lp(c, yaw, Vector3(0, 0.34 * k, 0)), 0.10 * k, 0.095 * k, 0.095 * k, 14, 10)
	for sx in [-1.0, 1.0]:
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.048 * k, 0.51 * k, 0.005)), 0.032 * k, 0.11 * k,
			0.025 * k, 10, 8)
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.11 * k, 0.19 * k, -0.02)), 0.035 * k, 0.07 * k,
			0.035 * k, 10, 8)
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.06 * k, 0.05 * k, -0.05)), 0.04 * k, 0.045 * k,
			0.05 * k, 10, 8)
	_ellip(acc, _lp(c, yaw, Vector3(0, 0.315 * k, -0.085)), 0.045 * k, 0.035 * k, 0.03 * k, 10, 8)
	_ellip(dark, _lp(c, yaw, Vector3(0, 0.325 * k, -0.108)), 0.012 * k, 0.010 * k, 0.010 * k, 8, 6)
	for sx in [-1.0, 1.0]:
		_ellip(dark, _lp(c, yaw, Vector3(sx * 0.038 * k, 0.355 * k, -0.082)),
			0.011 * k, 0.013 * k, 0.009 * k, 8, 6)

static func _frog(b: Geom.Builder, acc: Geom.Builder, dark: Geom.Builder,
		c: Vector3, s: float, yaw: float) -> void:
	var k := s / 0.20
	_ellip(b, _lp(c, yaw, Vector3(0, 0.10 * k, 0)), 0.15 * k, 0.10 * k, 0.12 * k, 14, 10)
	_ellip(b, _lp(c, yaw, Vector3(0, 0.235 * k, 0)), 0.135 * k, 0.085 * k, 0.115 * k, 14, 10)
	for sx in [-1.0, 1.0]:
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.085 * k, 0.30 * k, -0.02)), 0.045 * k, 0.045 * k,
			0.04 * k, 10, 8)
		_ellip(acc, _lp(c, yaw, Vector3(sx * 0.085 * k, 0.305 * k, -0.055)), 0.030 * k, 0.030 * k,
			0.020 * k, 8, 6)
		_ellip(dark, _lp(c, yaw, Vector3(sx * 0.085 * k, 0.312 * k, -0.070)), 0.016 * k, 0.016 * k,
			0.010 * k, 8, 6)
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.15 * k, 0.05 * k, -0.04)), 0.045 * k, 0.04 * k,
			0.055 * k, 10, 8)

static func _duck(b: Geom.Builder, acc: Geom.Builder, dark: Geom.Builder,
		c: Vector3, s: float, yaw: float) -> void:
	var k := s / 0.16
	_ellip(b, _lp(c, yaw, Vector3(0, 0.09 * k, 0)), 0.10 * k, 0.075 * k, 0.085 * k, 12, 8)
	_ellip(b, _lp(c, yaw, Vector3(0, 0.185 * k, -0.02)), 0.065 * k, 0.060 * k, 0.060 * k, 12, 8)
	_box_rot(acc, _lp(c, yaw, Vector3(0, 0.175 * k, -0.085)), Vector3(0.06 * k, 0.028 * k, 0.05 * k), yaw)
	for sx in [-1.0, 1.0]:
		_ellip(dark, _lp(c, yaw, Vector3(sx * 0.030 * k, 0.205 * k, -0.072)),
			0.010 * k, 0.011 * k, 0.008 * k, 8, 6)

static func _pig(b: Geom.Builder, acc: Geom.Builder, dark: Geom.Builder,
		c: Vector3, s: float, yaw: float) -> void:
	var k := s / 0.15
	_ellip(b, _lp(c, yaw, Vector3(0, 0.085 * k, 0)), 0.105 * k, 0.075 * k, 0.09 * k, 12, 8)
	_ellip(b, _lp(c, yaw, Vector3(0, 0.175 * k, -0.03)), 0.07 * k, 0.062 * k, 0.062 * k, 12, 8)
	_ellip(acc, _lp(c, yaw, Vector3(0, 0.165 * k, -0.088)), 0.030 * k, 0.026 * k, 0.018 * k, 8, 6)
	for sx in [-1.0, 1.0]:
		_ellip(b, _lp(c, yaw, Vector3(sx * 0.048 * k, 0.215 * k, -0.03)), 0.022 * k, 0.025 * k,
			0.018 * k, 8, 6)
		_ellip(dark, _lp(c, yaw, Vector3(sx * 0.028 * k, 0.195 * k, -0.075)),
			0.009 * k, 0.010 * k, 0.007 * k, 8, 6)

## 海报：米白纸 + 印刷图案 + 微翘的角
static func _poster(paper: Geom.Builder, ink_a: Geom.Builder, ink_b: Geom.Builder,
		dark: Geom.Builder, c: Vector3, n: Vector3, w: float, h: float, kind: int) -> void:
	var right := Vector3(-n.z, 0.0, n.x)
	var up := Vector3.UP
	var p := c + n * 0.006
	var a := p - right * (w * 0.5) - up * (h * 0.5)
	var d := p + right * (w * 0.5) - up * (h * 0.5)
	var e := p + right * (w * 0.5) + up * (h * 0.5)
	var f := p - right * (w * 0.5) + up * (h * 0.5)
	_quad(paper, a, d, e, f, n)
	# 微翘的右下角：一小片斜折出来的纸
	var cr := p + right * (w * 0.5) + up * (-h * 0.5)
	var q0 := cr - right * (w * 0.16)
	var q1 := cr + up * (h * 0.14)
	var q2 := cr + n * 0.035
	_tri(paper, q0, q1, q2, n)
	_tri(paper, cr, q1, q2, n * 0.6 + right * 0.4)
	# 内边框
	var m := 0.035
	var bw := 0.012
	_rect_ring(ink_a, p, right, up, w - m * 2.0, h - m * 2.0, bw, n * 1.0 + right * 0.0)
	# 图案：一只猫脸
	var fc := p + up * (h * 0.08) + n * 0.002
	var rr := minf(w, h) * 0.27
	if kind == 2:
		# 小风景：一条山脊 + 一个太阳
		_disc(ink_b, fc + right * (w * 0.12) + up * (h * 0.16), rr * 0.42, 12, right, up, n)
		var g0 := fc - right * (w * 0.34) - up * (h * 0.16)
		var g1 := fc + right * (w * 0.34) - up * (h * 0.16)
		var g2 := fc + up * (-h * 0.02)
		_tri(ink_a, g0, g1, g2, n)
	else:
		# 头
		_disc(ink_a, fc, rr, 16, right, up, n)
		# 两只耳朵
		for sxi in range(2):
			var sx: float = -1.0 if sxi == 0 else 1.0
			var ear: Vector3 = fc + right * (sx * rr * 0.62) + up * (rr * 0.80)
			_tri(ink_a, ear - right * (rr * 0.30), ear + right * (rr * 0.30), ear + up * (rr * 0.55), n)
		# 眼睛与鼻子
		for sx in [-1.0, 1.0]:
			_disc(dark, fc + right * (sx * rr * 0.34) + up * (rr * 0.12), rr * 0.075, 8, right, up, n)
		_tri(ink_b, fc - right * (rr * 0.10) + up * (rr * 0.30),
			fc + right * (rr * 0.10) + up * (rr * 0.30), fc + up * (rr * 0.20), n)
		# 胡须
		for sx in [-1.0, 1.0]:
			for k in range(2):
				var y0 := rr * (0.16 + float(k) * 0.16)
				_quad(dark, fc + right * (sx * rr * 0.42) + up * y0,
					fc + right * (sx * rr * 1.05) + up * (y0 + rr * 0.10),
					fc + right * (sx * rr * 1.05) + up * (y0 + rr * 0.13),
					fc + right * (sx * rr * 0.42) + up * (y0 + rr * 0.03), n)
		# 蝴蝶结
		if kind == 1:
			var bc := fc + right * (rr * 0.72) + up * (rr * 0.62)
			_tri(ink_b, bc, bc - right * (rr * 0.34) - up * (rr * 0.18),
				bc - right * (rr * 0.34) + up * (rr * 0.20), n)
			_tri(ink_b, bc, bc + right * (rr * 0.10) - up * (rr * 0.30),
				bc + right * (rr * 0.34) - up * (rr * 0.02), n)
			_disc(ink_b, bc, rr * 0.12, 8, right, up, n)
	# 底部小字块
	for k in range(3):
		var lw := w * (0.34 - float(k) * 0.07)
		var ly := -h * 0.5 + m + 0.055 + float(k) * 0.035
		_quad(dark, p + right * (-lw * 0.5) + up * ly,
			p + right * (lw * 0.5) + up * ly,
			p + right * (lw * 0.5) + up * (ly + 0.012),
			p + right * (-lw * 0.5) + up * (ly + 0.012), n)

static func _rect_ring(b: Geom.Builder, c: Vector3, right: Vector3, up: Vector3,
		w: float, h: float, t: float, n: Vector3) -> void:
	var p := c + n * 0.001
	var hw := w * 0.5
	var hh := h * 0.5
	_quad(b, p - right * hw - up * hh, p + right * hw - up * hh,
		p + right * hw - up * (hh - t), p - right * hw - up * (hh - t), n)
	_quad(b, p - right * hw + up * (hh - t), p + right * hw + up * (hh - t),
		p + right * hw + up * hh, p - right * hw + up * hh, n)
	_quad(b, p - right * hw - up * hh, p - right * (hw - t) - up * hh,
		p - right * (hw - t) + up * hh, p - right * hw + up * hh, n)
	_quad(b, p + right * (hw - t) - up * hh, p + right * hw - up * hh,
		p + right * hw + up * hh, p + right * (hw - t) + up * hh, n)

# ------------------------------------------------------------------ 书桌电脑

static func _desk_pc(lv, M: Dictionary) -> void:
	var yaw := 1.15
	var pivot := Vector3(9.58, 0.76, 2.80)
	var bm: Geom.Builder = _new(M["beige"])
	var bk: Geom.Builder = _new(M["black"])
	var bs: Geom.Builder = _new(M["screen"])
	# 底座、颈、机身
	_box_rot(bm, _lp(pivot, yaw, Vector3(0.0, 0.022, 0.0)), Vector3(0.30, 0.045, 0.26), yaw)
	_box_rot(bm, _lp(pivot, yaw, Vector3(0.03, 0.09, 0.0)), Vector3(0.16, 0.10, 0.15), yaw)
	_box_rot(bm, _lp(pivot, yaw, Vector3(0.03, 0.27, 0.0)), Vector3(0.40, 0.36, 0.38), yaw)
	# 屏幕内凹的黑色边
	_box_rot(bk, _lp(pivot, yaw, Vector3(-0.172, 0.27, 0.0)), Vector3(0.012, 0.30, 0.32), yaw)
	# 屏幕发光面
	var sc := _lp(pivot, yaw, Vector3(-0.180, 0.27, 0.0))
	var right := Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, 1.0)
	var up := Vector3.UP
	_quad(bs, sc - right * 0.145 - up * 0.115, sc + right * 0.145 - up * 0.115,
		sc + right * 0.145 + up * 0.115, sc - right * 0.145 + up * 0.115, -(Basis(Vector3.UP, yaw) * Vector3.RIGHT))
	# 登录框：蓝标题条 + 白框 + 两条灰线
	var dn: Vector3 = -(Basis(Vector3.UP, yaw) * Vector3.RIGHT)
	var dc := sc + dn * 0.002 + up * 0.01
	var dw := 0.105
	var dh := 0.075
	var wb: Geom.Builder = _new(M["white"])
	_quad(wb, dc - right * dw - up * dh, dc + right * dw - up * dh,
		dc + right * dw + up * dh, dc - right * dw + up * dh, dn)
	var tb: Geom.Builder = _new(M["ink_blue"])
	_quad(tb, dc - right * dw + up * (dh - 0.018), dc + right * dw + up * (dh - 0.018),
		dc + right * dw + up * dh, dc - right * dw + up * dh, dn)
	var gb: Geom.Builder = _new(M["metal"])
	for k in range(2):
		var yy := dh - 0.040 - float(k) * 0.022
		_quad(gb, dc - right * (dw - 0.018) + up * yy, dc + right * (dw - 0.018) + up * yy,
			dc + right * (dw - 0.018) + up * (yy + 0.010), dc - right * (dw - 0.018) + up * (yy + 0.010), dn)
	# 电源键与贴纸
	_box_rot(bk, _lp(pivot, yaw, Vector3(-0.185, 0.115, 0.135)), Vector3(0.012, 0.014, 0.030), yaw)
	var st: Geom.Builder = _new(M["ink_pink"])
	_box_rot(st, _lp(pivot, yaw, Vector3(0.03, 0.20, 0.192)), Vector3(0.06, 0.05, 0.004), yaw)
	var st2: Geom.Builder = _new(M["ink_yellow"])
	_box_rot(st2, _lp(pivot, yaw, Vector3(0.12, 0.13, 0.192)), Vector3(0.04, 0.04, 0.004), yaw)
	_commit(lv, bm, false)
	_commit(lv, bk, false)
	_commit(lv, bs, false)
	_commit(lv, wb, false)
	_commit(lv, tb, false)
	_commit(lv, gb, false)
	_commit(lv, st, false)
	_commit(lv, st2, false)

	# 键盘
	var kb: Geom.Builder = _new(M["beige"])
	var kk: Geom.Builder = _new(M["black"])
	var kc := Vector3(9.52, 0.775, 3.10)
	var kyaw := yaw - 0.12
	_box_rot(kb, kc, Vector3(0.42, 0.025, 0.155), kyaw)
	for row in range(5):
		for col in range(14):
			var lx := -0.175 + float(col) * 0.027
			var lz := -0.052 + float(row) * 0.026
			_box_rot(kk, _lp(kc, kyaw, Vector3(lx, 0.016, lz)), Vector3(0.020, 0.008, 0.018), kyaw)
	# 鼠标与垫子
	var pad: Geom.Builder = _new(M["fabric_pink"])
	_box_rot(pad, Vector3(9.62, 0.765, 3.40), Vector3(0.22, 0.005, 0.17), 0.2)
	var ms: Geom.Builder = _new(M["beige"])
	_ellip(ms, Vector3(9.62, 0.785, 3.40), 0.034, 0.020, 0.055, 12, 8)
	# 桌面小物：软盘盒、CD 盒、贴纸
	var box: Geom.Builder = _new(M["white"])
	box.box(Vector3(9.78, 0.76, 3.52), Vector3(9.92, 0.88, 3.68))
	var st3: Geom.Builder = _new(M["ink_pink"])
	st3.box(Vector3(9.39, 0.60, 3.60), Vector3(9.41, 0.66, 3.66))
	_commit(lv, kb, false)
	_commit(lv, kk, false)
	_commit(lv, pad, false)
	_commit(lv, ms, false)
	_commit(lv, box, false)
	_commit(lv, st3, false)

static func _desk_props(lv, M: Dictionary) -> void:
	# 抽屉拉手
	var mt: Geom.Builder = _new(M["metal"])
	for k in range(3):
		var y0 := 0.16 + float(k) * 0.205
		mt.box(Vector3(9.395, y0, 3.62), Vector3(9.41, y0 + 0.022, 3.76))
	# 抽屉面板贴纸
	var s1: Geom.Builder = _new(M["ink_yellow"])
	s1.box(Vector3(9.402, 0.44, 3.54), Vector3(9.412, 0.50, 3.60))
	var s2: Geom.Builder = _new(M["ink_blue"])
	s2.box(Vector3(9.402, 0.24, 3.74), Vector3(9.412, 0.30, 3.80))
	var s3: Geom.Builder = _new(M["ink_pink"])
	s3.box(Vector3(9.30, 0.55, 3.93), Vector3(9.36, 0.61, 3.945))
	_commit(lv, mt, false)
	_commit(lv, s1, false)
	_commit(lv, s2, false)
	_commit(lv, s3, false)

# =====================================================================================
# 主卧：空房 + 粉白猫窝 + 窗户
# =====================================================================================

static func _build_master(lv, M: Dictionary) -> void:
	var c := Vector3(2.10, 0.0, 0.68)
	# 猫窝底盘
	var bp: Geom.Builder = _new(M["pl_pink"])
	var bw: Geom.Builder = _new(M["pl_cream"])
	_ellip(bp, c + Vector3(0.0, 0.10, 0.0), 0.46, 0.10, 0.40, 18, 8)
	# 围边：一圈粉白交替的短块
	for k in range(18):
		var a := TAU * float(k) / 18.0
		var p := c + Vector3(cos(a) * 0.42, 0.20, sin(a) * 0.36)
		var yaw := -a
		var bb: Geom.Builder = bp if k % 2 == 0 else bw
		_box_rot(bb, p, Vector3(0.10, 0.20, 0.17), yaw)
	# 内垫
	_ellip(bw, c + Vector3(0.0, 0.14, 0.0), 0.34, 0.075, 0.28, 16, 8)
	# 猫窝前的小球
	_ellip(bp, c + Vector3(0.55, 0.05, 0.12), 0.05, 0.05, 0.05, 10, 8)
	_commit(lv, bp, true)
	_commit(lv, bw, false)
	# 空相框
	var fr: Geom.Builder = _new(M["trim"])
	_empty_frame(fr, Vector3(3.30, 1.60, 0.226), Vector3(0, 0, 1), 0.34, 0.44)
	_commit(lv, fr, false)
	# 地板上一块比周围干净的长方形，原来摆过床
	var clean: Geom.Builder = _new(M["carpet_clean"])
	clean.box(Vector3(1.20, 0.006, 1.35), Vector3(3.30, 0.010, 3.35))
	_commit(lv, clean, false)

static func _empty_frame(b: Geom.Builder, c: Vector3, n: Vector3, w: float, h: float) -> void:
	var right := Vector3(-n.z, 0.0, n.x)
	var up := Vector3.UP
	var p := c + n * 0.010
	# 四条边框
	var t := 0.028
	_box_face(b, p + up * (h * 0.5 - t * 0.5), right, n, w, t, 0.0, 0.028)
	_box_face(b, p - up * (h * 0.5 - t * 0.5), right, n, w, t, 0.0, 0.028)
	_box_face(b, p - right * (w * 0.5 - t * 0.5), right, n, t, h - t * 2.0, 0.0, 0.028)
	_box_face(b, p + right * (w * 0.5 - t * 0.5), right, n, t, h - t * 2.0, 0.0, 0.028)
	# 框内不封板：空相框应该透出后面的粉墙，封白板会变成一块挂牌。

# =====================================================================================
# 客厅：只有空相框、窗户和地毯上的旧家具印子
# =====================================================================================

static func _build_living(lv, M: Dictionary) -> void:
	var fr: Geom.Builder = _new(M["trim"])
	_empty_frame(fr, Vector3(2.30, 1.62, 8.774), Vector3(0, 0, -1), 0.46, 0.56)
	_empty_frame(fr, Vector3(0.226, 1.66, 6.30), Vector3(1, 0, 0), 0.36, 0.46)
	_empty_frame(fr, Vector3(0.226, 1.58, 7.45), Vector3(1, 0, 0), 0.28, 0.36)
	_empty_frame(fr, Vector3(4.294, 1.70, 6.55), Vector3(-1, 0, 0), 0.34, 0.44)
	_empty_frame(fr, Vector3(3.10, 1.66, 5.646), Vector3(0, 0, 1), 0.30, 0.38)
	# 沙发曾经压过的干净地毯
	var clean: Geom.Builder = _new(M["carpet_clean"])
	clean.box(Vector3(0.95, 0.006, 6.45), Vector3(3.30, 0.010, 7.55))
	# 电视柜的旧印子
	clean.box(Vector3(0.95, 0.006, 7.75), Vector3(2.10, 0.009, 8.30))
	_commit(lv, fr, false)
	_commit(lv, clean, false)

# =====================================================================================
# 餐厅 + 厨房
# =====================================================================================

static func _build_kitchen(lv, M: Dictionary) -> void:
	# ---------- 料理台 ----------
	var cab: Geom.Builder = _new(M["pinkwood"])
	var top: Geom.Builder = _new(M["stone"])
	var mt: Geom.Builder = _new(M["metal"])
	# 地柜
	cab.box(Vector3(7.35, 0.10, 5.68), Vector3(9.30, 0.86, 6.26))
	cab.box(Vector3(7.42, 0.0, 5.74), Vector3(9.24, 0.10, 6.26))
	# 柜门 + 拉手
	for k in range(3):
		var x0 := 7.40 + float(k) * 0.63
		cab.box(Vector3(x0, 0.14, 6.255), Vector3(x0 + 0.58, 0.82, 6.275))
		mt.box(Vector3(x0 + 0.24, 0.74, 6.275), Vector3(x0 + 0.34, 0.755, 6.295))
	# 台面
	top.box(Vector3(7.33, 0.86, 5.66), Vector3(9.32, 0.90, 6.30))
	# 水槽 + 龙头
	var sink: Geom.Builder = _new(M["metal"])
	sink.box(Vector3(7.86, 0.895, 5.82), Vector3(8.36, 0.905, 6.14))
	sink.box(Vector3(7.90, 0.870, 5.86), Vector3(8.32, 0.900, 6.10))
	_cyl(mt, Vector3(8.11, 0.0, 5.76), 0.018, 0.90, 1.13, 10)
	mt.box(Vector3(8.09, 1.10, 5.76), Vector3(8.13, 1.14, 5.98))
	mt.box(Vector3(8.09, 1.03, 5.94), Vector3(8.13, 1.10, 5.98))
	# 灶台
	var stove: Geom.Builder = _new(M["black"])
	stove.box(Vector3(8.55, 0.90, 5.74), Vector3(9.10, 0.916, 6.18))
	for bx in [8.68, 8.97]:
		for bz in [5.86, 6.06]:
			_cyl(mt, Vector3(bx, 0.0, bz), 0.072, 0.916, 0.922, 12)
	for k in range(4):
		mt.box(Vector3(8.60 + float(k) * 0.13, 0.80, 6.255), Vector3(8.66 + float(k) * 0.13, 0.83, 6.275))
	# 抽油烟机：粉色柜体，和整套橱柜同色
	cab.box(Vector3(8.50, 1.62, 5.66), Vector3(9.16, 1.86, 6.06))
	cab.box(Vector3(8.66, 1.86, 5.70), Vector3(9.00, 2.10, 5.94))
	# 吊柜
	cab.box(Vector3(7.35, 1.52, 5.66), Vector3(8.45, 2.26, 5.99))
	for k in range(2):
		var x0 := 7.39 + float(k) * 0.52
		cab.box(Vector3(x0, 1.56, 5.985), Vector3(x0 + 0.47, 2.22, 6.005))
		mt.box(Vector3(x0 + 0.19, 1.60, 6.005), Vector3(x0 + 0.28, 1.615, 6.025))
	_commit(lv, cab, true)
	_commit(lv, top, true)
	_commit(lv, mt, false)
	_commit(lv, sink, false)
	_commit(lv, stove, false)

	# ---------- 冰箱 ----------
	var fr: Geom.Builder = _new(M["white"])
	fr.box(Vector3(9.30, 0.02, 5.68), Vector3(9.96, 1.78, 6.40))
	# 门缝
	var gap: Geom.Builder = _new(M["metal"])
	gap.box(Vector3(9.29, 1.16, 5.70), Vector3(9.30, 1.19, 6.38))
	# 两个门把手
	mt.box(Vector3(9.27, 1.24, 6.32), Vector3(9.30, 1.56, 6.36))
	mt.box(Vector3(9.27, 0.58, 6.32), Vector3(9.30, 1.06, 6.36))
	# 冰箱贴与便签
	var mag1: Geom.Builder = _new(M["ink_pink"])
	mag1.box(Vector3(9.285, 1.30, 5.92), Vector3(9.30, 1.36, 5.98))
	var mag2: Geom.Builder = _new(M["ink_yellow"])
	mag2.box(Vector3(9.285, 0.92, 6.06), Vector3(9.30, 0.97, 6.12))
	var note: Geom.Builder = _new(M["paper"])
	note.box(Vector3(9.284, 1.02, 5.78), Vector3(9.30, 1.24, 5.94))
	_commit(lv, fr, true)
	_commit(lv, gap, false)
	_commit(lv, mag1, false)
	_commit(lv, mag2, false)
	_commit(lv, note, false)

	# ---------- 食品柜 ----------
	var pant: Geom.Builder = _new(M["wood"])
	pant.box(Vector3(6.30, 0.0, 6.42), Vector3(6.92, 1.96, 7.36))
	pant.box(Vector3(6.90, 0.06, 6.46), Vector3(6.94, 1.90, 7.32))
	for k in range(3):
		var y0 := 0.10 + float(k) * 0.60
		pant.box(Vector3(6.94, y0, 6.46), Vector3(6.955, y0 + 0.56, 7.32))
	_commit(lv, pant, true)
	# 柜门拉手
	var hd: Geom.Builder = _new(M["metal"])
	hd.box(Vector3(6.955, 1.20, 7.18), Vector3(6.975, 1.26, 7.22))
	_commit(lv, hd, false)

	# ---------- 台面食品 ----------
	_food(lv, M)

	# ---------- 卡座 + 餐桌 ----------
	var ban: Geom.Builder = _new(M["pinkwood"])
	# 南侧长椅
	ban.box(Vector3(7.60, 0.0, 8.14), Vector3(9.36, 0.42, 8.76))
	ban.box(Vector3(7.56, 0.42, 8.10), Vector3(9.40, 0.46, 8.78))
	# 东侧长椅
	ban.box(Vector3(9.36, 0.0, 7.34), Vector3(9.98, 0.42, 8.78))
	ban.box(Vector3(9.34, 0.42, 7.30), Vector3(9.98, 0.46, 8.78))
	# 靠背：南墙与东墙各一排竖条
	for k in range(11):
		var x0 := 7.68 + float(k) * 0.155
		ban.box(Vector3(x0, 0.46, 8.70), Vector3(x0 + 0.10, 1.08, 8.76))
	for k in range(8):
		var z0 := 7.42 + float(k) * 0.165
		ban.box(Vector3(9.90, 0.46, z0), Vector3(9.96, 1.08, z0 + 0.10))
	# 桌腿与桌面
	for lx in [8.26, 9.24]:
		for lz in [7.44, 8.06]:
			ban.box(Vector3(lx, 0.0, lz), Vector3(lx + 0.06, 0.72, lz + 0.06))
	ban.box(Vector3(8.22, 0.72, 7.38), Vector3(9.30, 0.76, 8.12))
	_commit(lv, ban, true)
	# 坐垫
	var cush: Geom.Builder = _new(M["fabric_pink"])
	cush.box(Vector3(7.62, 0.46, 8.12), Vector3(9.36, 0.56, 8.72))
	cush.box(Vector3(9.34, 0.46, 7.36), Vector3(9.96, 0.56, 8.72))
	_commit(lv, cush, false)

	# 餐桌上的餐具
	var plate: Geom.Builder = _new(M["porcelain"])
	_cyl(plate, Vector3(8.55, 0.0, 7.66), 0.105, 0.762, 0.775, 16)
	_cyl(plate, Vector3(9.00, 0.0, 7.94), 0.095, 0.762, 0.775, 16)
	var cup: Geom.Builder = _new(M["cl_pink"])
	_cyl(cup, Vector3(8.92, 0.0, 7.55), 0.038, 0.762, 0.855, 10)
	_cyl(cup, Vector3(8.40, 0.0, 7.96), 0.038, 0.762, 0.855, 10)
	# 小花瓶
	var vase: Geom.Builder = _new(M["cl_mint"])
	_cyl(vase, Vector3(8.72, 0.0, 7.76), 0.045, 0.762, 0.90, 10)
	var stem: Geom.Builder = _new(M["p_tree"])
	stem.box(Vector3(8.71, 0.90, 7.755), Vector3(8.73, 1.06, 7.775))
	stem.box(Vector3(8.70, 0.90, 7.79), Vector3(8.72, 1.02, 7.81))
	var bloom: Geom.Builder = _new(M["ink_pink"])
	_ellip(bloom, Vector3(8.72, 1.08, 7.765), 0.030, 0.026, 0.030, 8, 6)
	var bloom2: Geom.Builder = _new(M["ink_yellow"])
	_ellip(bloom2, Vector3(8.71, 1.03, 7.80), 0.024, 0.022, 0.024, 8, 6)
	_commit(lv, plate, false)
	_commit(lv, cup, false)
	_commit(lv, vase, false)
	_commit(lv, stem, false)
	_commit(lv, bloom, false)
	_commit(lv, bloom2, false)

	# 挂钟
	_clock(lv, M, Vector3(8.30, 1.95, 8.774), Vector3(0, 0, -1), 0.13)

static func _food(lv, M: Dictionary) -> void:
	var jars: Geom.Builder = _new(M["cl_white"])
	var lids: Geom.Builder = _new(M["metal"])
	var jars2: Geom.Builder = _new(M["cl_yellow"])
	var jars3: Geom.Builder = _new(M["cl_mint"])
	for k in range(5):
		var x := 7.46 + float(k) * 0.085
		var h := 0.14 + 0.03 * float(k % 3)
		var jb: Geom.Builder = jars
		if k == 1:
			jb = jars2
		elif k == 3:
			jb = jars3
		_cyl(jb, Vector3(x, 0.0, 5.94), 0.042, 0.90, 0.90 + h, 12)
		_cyl(lids, Vector3(x, 0.0, 5.94), 0.044, 0.90 + h, 0.90 + h + 0.018, 12)
	# 麦片盒
	var box: Geom.Builder = _new(M["cl_yellow"])
	box.box(Vector3(8.86, 0.90, 5.78), Vector3(8.98, 1.20, 6.00))
	var box2: Geom.Builder = _new(M["cl_pink"])
	box2.box(Vector3(9.02, 0.90, 5.80), Vector3(9.14, 1.17, 6.02))
	# 面包盒
	var bread: Geom.Builder = _new(M["metal"])
	bread.box(Vector3(8.52, 0.90, 5.86), Vector3(8.78, 1.06, 6.08))
	# 水壶
	var kettle: Geom.Builder = _new(M["cl_mint"])
	_cyl(kettle, Vector3(8.42, 0.0, 6.02), 0.065, 0.90, 1.03, 12)
	kettle.box(Vector3(8.36, 1.02, 6.00), Vector3(8.48, 1.06, 6.04))
	var handle: Geom.Builder = _new(M["black"])
	handle.box(Vector3(8.48, 0.98, 6.00), Vector3(8.53, 1.06, 6.04))
	# 水果碗
	var bowl: Geom.Builder = _new(M["porcelain"])
	_cyl(bowl, Vector3(7.55, 0.0, 6.10), 0.11, 0.90, 0.98, 14)
	var fruit: Geom.Builder = _new(M["ink_yellow"])
	_ellip(fruit, Vector3(7.52, 0.99, 6.08), 0.038, 0.036, 0.038, 8, 6)
	_ellip(fruit, Vector3(7.60, 0.99, 6.13), 0.034, 0.032, 0.034, 8, 6)
	var fruit2: Geom.Builder = _new(M["cl_pink"])
	_ellip(fruit2, Vector3(7.56, 1.01, 6.04), 0.032, 0.030, 0.032, 8, 6)
	_commit(lv, jars, false)
	_commit(lv, jars2, false)
	_commit(lv, jars3, false)
	_commit(lv, lids, false)
	_commit(lv, box, false)
	_commit(lv, box2, false)
	_commit(lv, bread, false)
	_commit(lv, kettle, false)
	_commit(lv, handle, false)
	_commit(lv, bowl, false)
	_commit(lv, fruit, false)
	_commit(lv, fruit2, false)

static func _clock(lv, M: Dictionary, c: Vector3, n: Vector3, r: float) -> void:
	var right := Vector3(-n.z, 0.0, n.x)
	var up := Vector3.UP
	var face: Geom.Builder = _new(M["white"])
	_disc(face, c, r, 20, right, up, n)
	var rim: Geom.Builder = _new(M["ink_pink"])
	for k in range(20):
		var a0 := TAU * float(k) / 20.0
		var a1 := TAU * float(k + 1) / 20.0
		_quad(rim, c + right * (cos(a0) * r) + up * (sin(a0) * r),
			c + right * (cos(a1) * r) + up * (sin(a1) * r),
			c + right * (cos(a1) * (r + 0.022)) + up * (sin(a1) * (r + 0.022)),
			c + right * (cos(a0) * (r + 0.022)) + up * (sin(a0) * (r + 0.022)), n)
	var hand: Geom.Builder = _new(M["ink_dark"])
	hand.box(Vector3(c.x - 0.006, c.y + 0.0, c.z - 0.006), Vector3(c.x + 0.006, c.y + r * 0.62, c.z + 0.006))
	hand.box(Vector3(c.x - 0.004, c.y - 0.004, c.z - 0.004), Vector3(c.x + r * 0.42, c.y + 0.004, c.z + 0.004))
	_commit(lv, face, false)
	_commit(lv, rim, false)
	_commit(lv, hand, false)

# =====================================================================================
# 两间浴室
# =====================================================================================

static func _build_baths(lv, M: Dictionary) -> void:
	var por: Geom.Builder = _new(M["porcelain"])
	var mt: Geom.Builder = _new(M["metal"])
	var wood: Geom.Builder = _new(M["white"])
	var mir: Geom.Builder = _new(M["mirror"])
	var glass: Geom.Builder = _new(M["glass"])
	# ---------- 浴室一：浴缸 + 马桶 + 洗手台 ----------
	_tub(por, mt, Vector3(4.25, 0.0, 0.30), Vector3(5.95, 0.0, 1.02))
	_toilet(por, mt, Vector3(4.32, 0.0, 1.86), 0.0)
	_vanity(wood, por, mt, mir, Vector3(5.60, 0.0, 1.46), Vector3(6.17, 0.0, 2.72), Vector3(-1, 0, 0))
	# 毛巾杆 + 毛巾
	_rod(mt, Vector3(4.14, 1.12, 2.90), Vector3(4.14, 1.12, 3.62), 0.012)
	var towel: Geom.Builder = _new(M["fabric_cream"])
	towel.box(Vector3(4.16, 0.55, 2.96), Vector3(4.20, 1.12, 3.56))
	towel.box(Vector3(4.16, 0.55, 2.96), Vector3(4.26, 0.58, 3.56))
	# 地垫
	var mat: Geom.Builder = _new(M["fabric_pink"])
	mat.box(Vector3(4.95, 0.013, 2.20), Vector3(5.55, 0.020, 2.66))
	# 洗手台上的瓶瓶罐罐
	var bot: Geom.Builder = _new(M["cl_mint"])
	_cyl(bot, Vector3(5.86, 0.0, 2.50), 0.030, 0.88, 1.04, 10)
	var bot2: Geom.Builder = _new(M["cl_yellow"])
	_cyl(bot2, Vector3(5.96, 0.0, 2.40), 0.024, 0.88, 0.99, 10)

	# ---------- 浴室二：淋浴间 + 马桶 + 洗手台 ----------
	_shower(por, mt, glass, Vector3(4.46, 0.0, 7.78), Vector3(5.42, 0.0, 8.72))
	_toilet(por, mt, Vector3(4.50, 0.0, 6.52), 0.0)
	_vanity(wood, por, mt, mir, Vector3(5.62, 0.0, 6.20), Vector3(6.17, 0.0, 7.14), Vector3(-1, 0, 0))
	_rod(mt, Vector3(4.44, 1.10, 7.30), Vector3(4.44, 1.10, 7.66), 0.012)
	var towel2: Geom.Builder = _new(M["fabric_cream"])
	towel2.box(Vector3(4.46, 0.62, 7.34), Vector3(4.50, 1.10, 7.62))
	var mat2: Geom.Builder = _new(M["fabric_pink"])
	mat2.box(Vector3(4.70, 0.013, 7.22), Vector3(5.30, 0.020, 7.60))
	_commit(lv, por, true)
	_commit(lv, mt, false)
	_commit(lv, wood, true)
	_commit(lv, mir, false)
	_commit(lv, glass, false)
	_commit(lv, towel, false)
	_commit(lv, towel2, false)
	_commit(lv, mat, false)
	_commit(lv, mat2, false)
	_commit(lv, bot, false)
	_commit(lv, bot2, false)

## 浴缸：四壁 + 内底 + 台沿，两端加龙头
static func _tub(b: Geom.Builder, mt: Geom.Builder, a: Vector3, d: Vector3) -> void:
	var x0 := minf(a.x, d.x)
	var x1 := maxf(a.x, d.x)
	var z0 := minf(a.z, d.z)
	var z1 := maxf(a.z, d.z)
	var h := 0.54
	var t := 0.09
	# 外壳
	b.box(Vector3(x0, 0.0, z0), Vector3(x1, h, z0 + t))
	b.box(Vector3(x0, 0.0, z1 - t), Vector3(x1, h, z1))
	b.box(Vector3(x0, 0.0, z0 + t), Vector3(x0 + t, h, z1 - t))
	b.box(Vector3(x1 - t, 0.0, z0 + t), Vector3(x1, h, z1 - t))
	# 内底
	b.box(Vector3(x0 + t, 0.0, z0 + t), Vector3(x1 - t, 0.10, z1 - t))
	# 台沿
	b.box(Vector3(x0 - 0.02, h, z0 - 0.02), Vector3(x1 + 0.02, h + 0.035, z0 + 0.10))
	b.box(Vector3(x0 - 0.02, h, z1 - 0.10), Vector3(x1 + 0.02, h + 0.035, z1 + 0.02))
	b.box(Vector3(x0 - 0.02, h, z0 + 0.10), Vector3(x0 + 0.10, h + 0.035, z1 - 0.10))
	b.box(Vector3(x1 - 0.10, h, z0 + 0.10), Vector3(x1 + 0.02, h + 0.035, z1 - 0.10))
	# 龙头
	_cyl(mt, Vector3((x0 + x1) * 0.5, 0.0, z0 + 0.14), 0.016, h + 0.02, h + 0.22, 10)
	mt.box(Vector3((x0 + x1) * 0.5 - 0.015, h + 0.20, z0 + 0.14),
		Vector3((x0 + x1) * 0.5 + 0.015, h + 0.235, z0 + 0.30))
	# 排水口
	_cyl(mt, Vector3(x1 - 0.35, 0.0, (z0 + z1) * 0.5), 0.035, 0.10, 0.108, 10)

## 马桶：底座 + 坐圈 + 水箱
static func _toilet(b: Geom.Builder, mt: Geom.Builder, c: Vector3, yaw: float) -> void:
	_box_rot(b, _lp(c, yaw, Vector3(0.0, 0.19, 0.0)), Vector3(0.30, 0.38, 0.24), yaw)
	_ellip(b, _lp(c, yaw, Vector3(0.06, 0.34, 0.0)), 0.24, 0.10, 0.19, 14, 8)
	_box_rot(b, _lp(c, yaw, Vector3(0.06, 0.40, 0.0)), Vector3(0.46, 0.035, 0.36), yaw)
	_box_rot(b, _lp(c, yaw, Vector3(-0.20, 0.55, 0.0)), Vector3(0.20, 0.40, 0.40), yaw)
	_box_rot(b, _lp(c, yaw, Vector3(-0.20, 0.76, 0.0)), Vector3(0.22, 0.03, 0.42), yaw)
	_box_rot(mt, _lp(c, yaw, Vector3(-0.20, 0.73, 0.0)), Vector3(0.04, 0.02, 0.08), yaw)

## 洗手台：柜体 + 台面 + 盆 + 龙头 + 镜子
static func _vanity(bw: Geom.Builder, bp: Geom.Builder, mt: Geom.Builder,
		bm: Geom.Builder, a: Vector3, d: Vector3, n: Vector3) -> void:
	var x0 := minf(a.x, d.x)
	var x1 := maxf(a.x, d.x)
	var z0 := minf(a.z, d.z)
	var z1 := maxf(a.z, d.z)
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var depth := absf(n.x) * (x1 - x0) + absf(n.z) * (z1 - z0)
	var right := Vector3(-n.z, 0.0, n.x)
	var mid := Vector3(cx, 0.0, cz)
	# 柜体 + 台面
	bw.box(Vector3(x0, 0.0, z0), Vector3(x1, 0.80, z1))
	bp.box(Vector3(x0 - 0.015, 0.80, z0 - 0.015), Vector3(x1 + 0.015, 0.86, z1 + 0.015))
	# 盆
	bp.box(Vector3(cx - 0.19, 0.855, cz - 0.15), Vector3(cx + 0.19, 0.865, cz + 0.15))
	# 龙头：靠近墙的一侧
	var f := mid - n * (depth * 0.5 - 0.12)
	_cyl(mt, f, 0.014, 0.86, 1.02, 10)
	mt.box(Vector3(f.x - 0.012, 1.00, f.z - 0.012),
		Vector3(f.x + n.x * 0.10 + 0.012, 1.025, f.z + n.z * 0.10 + 0.012))
	# 镜面：贴在墙上，朝房间里；白框让它在粉瓷砖上读得出是"镜柜"
	var mp := mid - n * (depth * 0.5 - 0.010)
	_slab(bm, mp - right * 0.26, mp + right * 0.26, n, 0.016, 1.10, 1.90)
	_slab(bw, mp - right * 0.30, mp - right * 0.24, n, 0.030, 1.06, 1.94)
	_slab(bw, mp + right * 0.24, mp + right * 0.30, n, 0.030, 1.06, 1.94)
	_slab(bw, mp - right * 0.30, mp + right * 0.30, n, 0.030, 1.90, 1.96)
	_slab(bw, mp - right * 0.30, mp + right * 0.30, n, 0.030, 1.04, 1.10)
	# 柜门
	var fp := mid + n * (depth * 0.5 + 0.012)
	_slab(bp, fp - right * 0.26, fp + right * 0.26, n, 0.020, 0.08, 0.72)
## 淋浴间：底盘 + 玻璃隔断 + 花洒
static func _shower(bp: Geom.Builder, mt: Geom.Builder, bg: Geom.Builder,
		a: Vector3, d: Vector3) -> void:
	var x0 := minf(a.x, d.x)
	var x1 := maxf(a.x, d.x)
	var z0 := minf(a.z, d.z)
	var z1 := maxf(a.z, d.z)
	bp.box(Vector3(x0, 0.0, z0), Vector3(x1, 0.10, z1))
	bp.box(Vector3(x0 + 0.06, 0.10, z0 + 0.06), Vector3(x1 - 0.06, 0.115, z1 - 0.06))
	# 玻璃：西侧与北侧，留一个门口
	bg.box(Vector3(x0, 0.10, z0 + 0.10), Vector3(x0 + 0.012, 1.98, z1))
	bg.box(Vector3(x0 + 0.10, 0.10, z0), Vector3(x1, 1.98, z0 + 0.012))
	# 玻璃框
	mt.box(Vector3(x0 - 0.01, 0.10, z0 + 0.10), Vector3(x0 + 0.022, 0.14, z1))
	mt.box(Vector3(x0 + 0.10, 0.10, z0 - 0.01), Vector3(x1, 0.14, z0 + 0.022))
	mt.box(Vector3(x0 - 0.01, 1.94, z0 + 0.10), Vector3(x0 + 0.022, 1.98, z1))
	mt.box(Vector3(x0 + 0.10, 1.94, z0 - 0.01), Vector3(x1, 1.98, z0 + 0.022))
	# 花洒
	_cyl(mt, Vector3(x1 - 0.08, 0.0, (z0 + z1) * 0.5), 0.014, 1.10, 2.06, 10)
	mt.box(Vector3(x1 - 0.20, 2.04, (z0 + z1) * 0.5 - 0.012),
		Vector3(x1 - 0.06, 2.07, (z0 + z1) * 0.5 + 0.012))
	_cyl(mt, Vector3(x1 - 0.20, 0.0, (z0 + z1) * 0.5), 0.055, 2.00, 2.03, 12)

# =====================================================================================
# 污渍
# =====================================================================================

static func _build_stains(lv, M: Dictionary) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var w: Geom.Builder = _new(M["stain_wall"])
	var c: Geom.Builder = _new(M["stain_ceil"])
	# 墙脚与墙角的水渍（卧室、走廊、主卧）
	_blob(w, Vector3(9.96, 0.22, 3.30), Vector3(0, 0, 1), Vector3.UP, 0.18, 0.16, Vector3(-1, 0, 0), 7, rng)
	_blob(w, Vector3(7.02, 0.18, 4.08), Vector3(1, 0, 0), Vector3.UP, 0.14, 0.14, Vector3(0, 0, -1), 6, rng)
	_blob(w, Vector3(6.32, 0.26, 3.70), Vector3(0, 0, 1), Vector3.UP, 0.10, 0.22, Vector3(1, 0, 0), 6, rng)
	_blob(w, Vector3(2.20, 0.24, 4.08), Vector3(1, 0, 0), Vector3.UP, 0.24, 0.15, Vector3(0, 0, -1), 7, rng)
	_blob(w, Vector3(1.10, 0.20, 5.54), Vector3(1, 0, 0), Vector3.UP, 0.16, 0.12, Vector3(0, 0, -1), 6, rng)
	_blob(w, Vector3(4.14, 0.30, 2.10), Vector3(0, 0, 1), Vector3.UP, 0.08, 0.26, Vector3(1, 0, 0), 6, rng)
	# 竖着往下淌的水痕：床头上方与墙角各一组，越靠顶角越深
	for k in range(4):
		var x := 8.90 + float(k) * 0.18
		w.box(Vector3(x, 1.60, 0.224), Vector3(x + 0.025, 2.36, 0.230))
	for k in range(3):
		var x := 6.44 + float(k) * 0.16
		w.box(Vector3(x, 1.34, 0.224), Vector3(x + 0.020, 2.42, 0.230))
	for k in range(3):
		var z := 0.62 + float(k) * 0.20
		w.box(Vector3(6.302, 1.20, z), Vector3(6.308, 2.30, z + 0.022))
	# 天花板水渍：吸顶灯周围一圈深色渗水，门边和床尾各补两块
	_blob(c, Vector3(8.05, CEIL - 0.006, 2.05), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.92, 0.74, Vector3(0, -1, 0), 11, rng)
	_blob(c, Vector3(6.88, CEIL - 0.0055, 2.38), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.48, 0.36, Vector3(0, -1, 0), 9, rng)
	_blob(c, Vector3(8.62, CEIL - 0.006, 1.36), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.44, 0.32, Vector3(0, -1, 0), 8, rng)
	_blob(c, Vector3(7.15, CEIL - 0.006, 3.46), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.38, 0.26, Vector3(0, -1, 0), 8, rng)
	_blob(c, Vector3(8.90, CEIL - 0.006, 0.80), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.40, 0.30, Vector3(0, -1, 0), 8, rng)
	_blob(c, Vector3(5.20, CEIL - 0.006, 3.20), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.32, 0.24, Vector3(0, -1, 0), 7, rng)
	_blob(c, Vector3(2.60, CEIL - 0.006, 5.10), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.26, 0.20, Vector3(0, -1, 0), 6, rng)
	# 卧室地毯上的深色磨痕：门口到床边踩出来的一条路
	var fl: Geom.Builder = _new(M["carpet_old"])
	_blob(fl, Vector3(8.05, 0.008, 3.55), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.48, 0.34, Vector3(0, 1, 0), 8, rng)
	_blob(fl, Vector3(8.02, 0.008, 2.95), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.44, 0.30, Vector3(0, 1, 0), 7, rng)
	_blob(fl, Vector3(8.10, 0.008, 2.38), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.52, 0.30, Vector3(0, 1, 0), 7, rng)
	_blob(fl, Vector3(8.10, 0.008, 3.30), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.55, 0.35, Vector3(0, 1, 0), 7, rng)
	_blob(fl, Vector3(8.30, 0.008, 1.20), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.40, 0.28, Vector3(0, 1, 0), 6, rng)
	_blob(fl, Vector3(7.60, 0.008, 4.80), Vector3(1, 0, 0), Vector3(0, 0, 1),
		0.50, 0.30, Vector3(0, 1, 0), 6, rng)
	# 卧室北/西/东墙脚的成片霉斑：越靠墙脚越密，模拟常年渗水
	var walls := [
		[Vector3(0, 0, 1), 6.34, 9.94, 0.224, true, 18],     # 北墙（沿 x 铺）
		[Vector3(1, 0, 0), 0.34, 3.96, 6.302, false, 14],    # 西墙（沿 z 铺）
		[Vector3(-1, 0, 0), 0.34, 3.96, 9.978, false, 14],   # 东墙（沿 z 铺）
	]
	for wi in range(walls.size()):
		var wd: Array = walls[wi]
		var wn: Vector3 = wd[0]
		var wa0: float = float(wd[1])
		var wa1: float = float(wd[2])
		var wfix: float = float(wd[3])
		var along_x: bool = bool(wd[4])
		var n_blob: int = int(wd[5])
		for k in range(n_blob):
			var along := lerpf(wa0, wa1, rng.randf())
			var yy := 0.13 + pow(rng.randf(), 2.2) * 1.22
			var rx := rng.randf_range(0.035, 0.105)
			var ry := rng.randf_range(0.030, 0.085)
			var off := 0.0010 + 0.0004 * float(k)
			var p: Vector3
			var rt: Vector3
			if along_x:
				p = Vector3(along, yy, wfix + wn.z * off)
				rt = Vector3(1, 0, 0)
			else:
				p = Vector3(wfix + wn.x * off, yy, along)
				rt = Vector3(0, 0, 1)
			_blob(w, p, rt, Vector3.UP, rx, ry, wn, 10, rng)
	# 墙脚一条发黑的积灰带
	w.box(Vector3(6.34, 0.122, 0.2235), Vector3(9.94, 0.196, 0.2245))
	w.box(Vector3(9.9675, 0.122, 0.34), Vector3(9.9685, 0.188, 3.90))
	w.box(Vector3(6.3115, 0.122, 0.34), Vector3(6.3125, 0.192, 3.90))
	w.box(Vector3(6.34, 0.122, 4.0985), Vector3(7.02, 0.186, 4.0995))
	w.box(Vector3(8.48, 0.122, 4.0985), Vector3(9.94, 0.186, 4.0995))
	_commit(lv, w, false)
	_commit(lv, c, false)
	_commit(lv, fl, false)

# =====================================================================================
# 灯光
# =====================================================================================

static func _build_lights(lv, M: Dictionary) -> int:
	var shade: Geom.Builder = _new(M["trim"])
	var glow: Geom.Builder = _new(M["glow"])
	var mt: Geom.Builder = _new(M["metal"])
	# [x, z, 能量, 范围]
	var specs := [
		[8.05, 2.05, 1.75, 7.0],    # 普通卧室：主光，暖白偏橙（挪到床顶中央）
		[2.75, 2.10, 0.90, 5.4],    # 主卧
		[5.15, 2.55, 0.72, 4.2],    # 浴室一
		[2.20, 6.55, 0.95, 5.6],    # 客厅
		[5.30, 7.20, 0.68, 4.0],    # 浴室二
		[8.05, 7.05, 0.95, 5.2],    # 厨房
		[2.40, 4.87, 0.68, 4.2],    # 走廊西
		[6.30, 4.87, 0.68, 4.2],    # 走廊东
	]
	for i in range(specs.size()):
		var s: Array = specs[i]
		var x: float = float(s[0])
		var z: float = float(s[1])
		var pos := Vector3(x, CEIL - 0.11, z)
		_lamp_geo(shade, glow, mt, pos)
		var l: OmniLight3D = lv._make_light(pos, false)
		l.light_color = Color(1.0, 0.92, 0.86)
		l.light_energy = float(s[2])
		l.omni_range = float(s[3])
		l.omni_attenuation = 1.05
		# 卧室那盏必须投影：床、衣柜和墙角的阴影全靠它拉出层次。
		l.shadow_enabled = i == 0
	# 衣柜里的一条低功率暖光：让挂衣和抽屉从阴影里浮出来，
	# 能量压到只够照亮柜内，不参与房间主光。
	var cl := OmniLight3D.new()
	cl.light_color = Color(1.0, 0.89, 0.78)
	cl.light_energy = 0.30
	cl.omni_range = 1.55
	cl.omni_attenuation = 1.3
	cl.position = Vector3(6.60, 1.92, 3.32)
	lv.add_child(cl)
	lv.light_pts.append(cl.position)
	lv.lights_all.append(cl)
	# 门口一盏无灯罩的弱补光：只把脚下地毯和门槛附近的暗部抬起来，
	# 不参与卧室主光的明暗关系（能量低、范围短）。
	# 必须手动建灯、不要走 lv._make_light：那条路径会把灯位登记进 lights_all，
	# 通用细节系统随后就在出生点正上方 0.25 m 处补一个 0.36 m 的深色灯壳，
	# 相机一进层就是一块纯黑挡板（r2 截图下半部分那块黑矩形就是它）。
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.90, 0.84)
	fill.light_energy = 0.85
	fill.omni_range = 4.0
	fill.omni_attenuation = 1.15
	fill.shadow_enabled = false
	fill.position = Vector3(7.95, CEIL - 0.28, 3.45)
	lv.add_child(fill)
	# 书桌上的台灯：原页说"主灯 + 台灯"，卧室的暖光主要来自这一盏。
	var lp := Vector3(9.86, 0.0, 3.80)
	_cyl(shade, lp, 0.075, 0.76, 0.795, 14)
	_cyl(mt, lp, 0.012, 0.795, 1.06, 8)
	var r0 := 0.135
	var r1 := 0.082
	var y0 := 1.06
	var y1 := 1.20
	for j in range(16):
		var a0 := TAU * float(j) / 16.0
		var a1 := TAU * float(j + 1) / 16.0
		var p0 := Vector3(lp.x + cos(a0) * r0, y0, lp.z + sin(a0) * r0)
		var p1 := Vector3(lp.x + cos(a1) * r0, y0, lp.z + sin(a1) * r0)
		var p2 := Vector3(lp.x + cos(a1) * r1, y1, lp.z + sin(a1) * r1)
		var p3 := Vector3(lp.x + cos(a0) * r1, y1, lp.z + sin(a0) * r1)
		var am := (a0 + a1) * 0.5
		_quad(shade, p0, p1, p2, p3, Vector3(cos(am), 0.25, sin(am)))
	_disc(shade, Vector3(lp.x, y1, lp.z), r1, 16, Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3.UP)
	_disc(glow, Vector3(lp.x, y0 + 0.004, lp.z), 0.10, 14,
		Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3.DOWN)
	var dl: OmniLight3D = lv._make_light(Vector3(lp.x, 1.12, lp.z), false)
	dl.light_color = Color(1.0, 0.85, 0.74)
	dl.light_energy = 0.55
	dl.omni_range = 2.6
	dl.omni_attenuation = 1.2
	dl.shadow_enabled = false
	# 灯罩本身不投影：光源就在罩子里，投影会在墙上切出一圈假阴影
	_commit(lv, shade, false, false)
	_commit(lv, glow, false, false)
	_commit(lv, mt, false, false)
	return specs.size() + 1

## 圆形吸顶灯：乳白玻璃圆顶 + 金属压边 + 天花底座
## 圆顶是主光源本体，法线朝外下方，从室内任何角度看都是发光的罩面。
static func _lamp_geo(shade: Geom.Builder, glow: Geom.Builder, mt: Geom.Builder, c: Vector3) -> void:
	var seg := 24
	var rings := 3
	var rb := 0.255
	var rt := 0.105
	var yb := c.y - 0.075
	var yt := c.y + 0.085
	for j in range(rings):
		var t0 := float(j) / float(rings)
		var t1 := float(j + 1) / float(rings)
		var r0 := lerpf(rb, rt, t0)
		var r1 := lerpf(rb, rt, t1)
		var y0 := lerpf(yb, yt, t0 * t0)
		var y1 := lerpf(yb, yt, t1 * t1)
		for i in range(seg):
			var a0 := TAU * float(i) / float(seg)
			var a1 := TAU * float(i + 1) / float(seg)
			var p0 := Vector3(c.x + cos(a0) * r0, y0, c.z + sin(a0) * r0)
			var p1 := Vector3(c.x + cos(a1) * r0, y0, c.z + sin(a1) * r0)
			var p2 := Vector3(c.x + cos(a1) * r1, y1, c.z + sin(a1) * r1)
			var p3 := Vector3(c.x + cos(a0) * r1, y1, c.z + sin(a0) * r1)
			var am := (a0 + a1) * 0.5
			_quad(glow, p0, p1, p2, p3, Vector3(cos(am), -0.75, sin(am)))
	# 罩口白圈：盖住玻璃罩与天花之间的接缝
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := Vector3(c.x + cos(a0) * rb, yb - 0.010, c.z + sin(a0) * rb)
		var p1 := Vector3(c.x + cos(a1) * rb, yb - 0.010, c.z + sin(a1) * rb)
		var p2 := Vector3(c.x + cos(a1) * (rb + 0.016), yb + 0.030, c.z + sin(a1) * (rb + 0.016))
		var p3 := Vector3(c.x + cos(a0) * (rb + 0.016), yb + 0.030, c.z + sin(a0) * (rb + 0.016))
		var am := (a0 + a1) * 0.5
		_quad(shade, p0, p1, p2, p3, Vector3(cos(am), -0.1, sin(am)))
	# 顶部与天花相接的短颈
	_cyl(shade, Vector3(c.x, 0.0, c.z), rt + 0.012, yt - 0.004, CEIL + 0.02, 18)

# =====================================================================================
# 寻路点
# =====================================================================================

static func _blocked(x: float, z: float) -> bool:
	for r in BLOCK:
		if x > float(r[0]) - 0.18 and x < float(r[2]) + 0.18 \
				and z > float(r[1]) - 0.18 and z < float(r[3]) + 0.18:
			return true
	return false

static func _walk_points() -> Array:
	var pts: Array = []
	var rooms := [
		[6.30, 0.22, 9.98, 4.10],   # 普通卧室
		[0.22, 0.22, 4.00, 4.10],   # 主卧
		[4.12, 0.22, 6.18, 4.10],   # 浴室一
		[0.22, 4.22, 9.98, 5.52],   # 走廊
		[0.22, 5.64, 4.30, 8.78],   # 客厅
		[4.42, 5.64, 6.18, 8.78],   # 浴室二
		[6.30, 5.64, 9.98, 8.78],   # 厨房
	]
	for r in rooms:
		var x0: float = float(r[0]) + 0.35
		var z0: float = float(r[1]) + 0.35
		var x1: float = float(r[2]) - 0.35
		var z1: float = float(r[3]) - 0.35
		var x := x0
		while x <= x1 + 0.001:
			var z := z0
			while z <= z1 + 0.001:
				if not _blocked(x, z):
					pts.append(Vector3(x, 0.0, z))
				z += 0.44
			x += 0.44
	# 门口补点，保证跨房间的路径是通的
	pts.append(Vector3(7.75, 0.0, 4.30))
	pts.append(Vector3(7.75, 0.0, 4.95))
	pts.append(Vector3(1.90, 0.0, 4.30))
	pts.append(Vector3(1.90, 0.0, 5.00))
	pts.append(Vector3(5.17, 0.0, 4.30))
	pts.append(Vector3(5.12, 0.0, 5.00))
	pts.append(Vector3(2.30, 0.0, 5.90))
	pts.append(Vector3(6.90, 0.0, 5.90))
	# 出生点 2.2m 内不放寻路点：卧室门槛周围留空，实体不会一开局就贴脸；
	# 客厅远角补一个点，保证南排仍有可去的落点。
	var out: Array = []
	for p in pts:
		var dx: float = p.x - SPAWN.x
		var dz: float = p.z - SPAWN.z
		if dx * dx + dz * dz < 4.84:
			continue
		out.append(p)
	out.append(Vector3(0.62, 0.0, 8.18))
	return out

static func _seed_walk_later(lv, pts: Array) -> void:
	var w := WalkSeed.new()
	w.target = lv
	w.pts = pts
	lv.add_child(w)

## 出生点落地：进层 1 秒后如果玩家还在空中（截图助手把他抬到了地面上方 1 m），
## 就直接放回地面。正常游玩时玩家早就落地了，这里什么都不做，跳跃不受影响。
class SpawnSettle extends Node3D:
	var home := Vector3.ZERO
	var t := 0.0
	var done := false

	func _init(p: Vector3) -> void:
		home = p

	func _process(delta: float) -> void:
		if done:
			return
		t += delta
		if t < 1.0:
			return
		if t > 4.0:
			done = true
			return
		var p = get_tree().get_first_node_in_group("player")
		if p == null:
			return
		if p.is_on_floor():
			done = true
			return
		var flat := Vector2(p.global_position.x - home.x, p.global_position.z - home.z).length()
		if flat > 0.9:
			done = true
			return
		if p.global_position.y > home.y + 0.06 and p.global_position.y < home.y + 1.6:
			p.global_position.y = home.y + 0.02
			p.velocity.y = 0.0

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
			# 合成台是在 level._ready() 里按 player_spawn+1.4m 摆的，正好落在
			# 卧室书桌边。挪到走廊东端的死角：仍在身后，不挡卧室和走廊的动线。
			var ct := target.get_node_or_null("CraftingTable")
			if ct is Node3D:
				(ct as Node3D).position = Vector3(9.45, 0.0, 4.52)
		queue_free()

class DbgProbe extends Node3D:
	var t := 0.0
	var done := false
	func _process(delta: float) -> void:
		t += delta
		if t < 2.0 or done:
			return
		done = true
		var p = get_tree().get_first_node_in_group("player")
		if p == null or p.cam == null:
			return
		var cam: Camera3D = p.cam
		var old: Vector3 = cam.rotation
		cam.rotation = Vector3(0, -0.9077, 0)
		var vp: Vector2 = get_viewport().get_visible_rect().size
		var o: Vector3 = cam.global_position
		var dir: Vector3 = cam.project_ray_normal(vp * Vector2(0.5, 0.86))
		cam.rotation = old
		print("[DBG] o=", o, " dir=", dir, " vp=", vp, " fov=", cam.fov)
		var hits: Array = []
		_scan(get_tree().current_scene, o, dir, hits)
		hits.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		for i in range(mini(16, hits.size())):
			print("[DBG] hit d=%.2f " % float(hits[i][0]), hits[i][1])
	func _scan(n: Node, o: Vector3, dir: Vector3, hits: Array) -> void:
		for c in n.get_children():
			if c is MeshInstance3D and c.mesh != null:
				var mi: MeshInstance3D = c
				var ab: AABB = mi.global_transform * mi.get_aabb()
				var hp = ab.intersects_ray(o, dir)
				if hp != null:
					var mat: Material = null
					if mi.mesh.get_surface_count() > 0:
						mat = mi.mesh.surface_get_material(0)
					var alb := Color(1, 1, 1)
					var ro := -1.0
					var me := -1.0
					if mat is BaseMaterial3D:
						alb = (mat as BaseMaterial3D).albedo_color
						ro = (mat as BaseMaterial3D).roughness
						me = (mat as BaseMaterial3D).metallic
					var info := "mi=" + str(mi.name) + " path=" + str(mi.get_path()) + \
						" hit=" + str(hp) + " ctr=" + str(ab.get_center()) + \
						" sz=" + str(ab.size) + " alb=" + str(alb) + \
						" r=" + str(ro) + " m=" + str(me)
					hits.append([o.distance_to(hp), info])
			_scan(c, o, dir, hits)

