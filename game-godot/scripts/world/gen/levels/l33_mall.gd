extends RefCounted
## Level 33 · The Infinite Mall
##
## 空间骨架（88×88 m 地图，主街沿 Z 轴贯穿 86 m）：
##   · 主街净宽 18 m（x 35 → 53），两侧各 10 个 8.6 m 开间的店面，上下两层共 40 个门脸。
##   · 剖面是三层：首层两侧 3.7 m 矮吊顶（二层回廊的楼板底），中间 9.6 m 宽的挑空
##     升到 7.76 m，顶部是钢架天窗。这样既有原图那种压低的吊顶，又有中庭的竖向光。
##   · 二层回廊 x 35–39.2 / 48.8–53，栏杆朝中庭；z 39.2–42.8 有一座横跨中庭的天桥。
##   · 一组上下行自动扶梯（z 50.6 底部 → 42.6 顶部）落在天桥上，是从入口就能看见的地标。
##   · 东侧 z 26–43 是敞开的美食广场：柜台、菜单灯箱、塑料桌椅，椅子有的翻倒。
##
## 腐蚀梯度：沿玩家前进方向（从 z=86 的入口走向 z=0 的深处）连续递进。
##   A 0–25%  干净：米白瓷砖、乳胶漆墙面、玻璃橱窗、日光灯全亮。
##   B 25–50% 早期：墙面霉斑、少量缺砖、灯开始不稳、地面薄薄一层水。
##   C 50–75% 中期：墙纸大片剥落露灰底、霉斑成片、裂缝长草、水到脚踝、半数灯灭。
##   D 75–100% 重度：墙被炸开露管道钢筋、草到 1.5 m、水到膝盖、灯几乎全灭、天花板垂苔。
## 段与段之间用 4 m 左右的过渡带（_decay 的 smoothstep），不做硬切。
##
## 性能：所有瓷砖 / 货架 / 商品 / 龙骨 / 灯槽都塞进按材质分的 Geom.Builder，
## 每类一次 _commit_boxes；家具走 PropBatch 的 MultiMesh。整层 MeshInstance 约 120 个。

const PropBatch := preload("res://scripts/world/prop_batch.gd")
const ModelsDB := preload("res://scripts/world/models.gd")
const FONT_SIGN := preload("res://assets/fonts/BigShouldersDisplay-SemiBold.ttf")
const FONT_TEXT := preload("res://assets/fonts/NotoSansSC-Regular.otf")

# ---------------------------------------------------------------- 平面尺寸（米）
const Z_S := 86.4           # 南端（入口）
const Z_N := 0.4            # 北端（最深处）
const SPAN := 86.0
const X_W := 35.0           # 西店面线
const X_E := 53.0           # 东店面线
const X_GW := 39.2          # 西回廊内缘（栏杆）
const X_GE := 48.8          # 东回廊内缘
const X_BW := 22.4          # 西店铺后墙
const X_BE := 65.6          # 东店铺后墙
const SOFF_Y := 3.70        # 首层两侧吊顶（= 二层楼板底）
const L2_Y := 4.06          # 二层地面
const L2_CEIL := 7.50       # 二层吊顶
const ROOF_Y := 7.76        # 天窗标高
const MOD := 8.6            # 店面开间
const NBAY := 10
const SHOP_H := 3.26        # 店内净高
const ESC_ZB := 50.6        # 扶梯底部
const ESC_ZT := 42.6        # 扶梯顶部
const BR_Z0 := 39.2
const BR_Z1 := 42.8

# ---------------------------------------------------------------- 静态状态
static var _lv = null
static var _rng: RandomNumberGenerator
static var _mats: Dictionary = {}
static var _tex: Dictionary = {}
static var _sb: Dictionary = {}     # 有碰撞的合批
static var _db: Dictionary = {}     # 无碰撞的合批
static var _cb: Dictionary = {}     # 吊顶（不投影）
static var _dec: Dictionary = {}    # 贴片（带 UV 的自定义网格）
static var _pb: PropBatch = null
static var _mesh_n := 0

# =====================================================================================
# 入口
# =====================================================================================

static func build(lv) -> void:
	_lv = lv
	lv._init_grid_open()
	_rng = lv.rng
	_mats.clear()
	_tex.clear()
	_sb.clear()
	_db.clear()
	_cb.clear()
	_dec.clear()
	_mesh_n = 0
	_pb = PropBatch.new()

	# 本层灯色要自己控制（入口冷白 → 深处病态绿），关掉 level.gd 的 4000K 统一覆盖。
	lv.def["lamp"] = "keep"

	_make_materials()
	_tune_env(lv)

	_build_ground()
	_build_facades()
	_build_shops()
	_build_ceiling()
	_build_mezzanine()
	_build_escalator()
	_build_food_court()
	_build_entrance()
	_build_signage()
	_build_props()
	_build_decay()
	_build_water()
	_build_lights()

	_pb.flush(lv)
	_commit_all()
	_commit_decals()
	_fill_walk()

	lv.spawn_cell = Vector3(44.0, 0.0, 83.2)
	lv.spawn_yaw = 0.0

	var bases: Array = lv.def.get("bases", [])
	if not bases.is_empty():
		lv.base_rooms = [{"base": bases[0], "cell": Vector3(24.6, 0.0, 72.0)}]

	print("[L33] built: meshes=%d props=%d walk=%d lights=%d" % [
		_mesh_n, _pb.count() if _pb != null else 0, lv.walk_pts.size(), lv.lights_all.size()])

# =====================================================================================
# 通用小工具
# =====================================================================================

static func _rf(a := 0.0, b := 1.0) -> float:
	return a + (b - a) * _rng.randf()

static func _ri(a: int, b: int) -> int:
	if b <= a:
		return a
	return a + _rng.randi() % (b - a)

static func _ramp(v: float, a: float, b: float) -> float:
	return clampf((v - a) / maxf(b - a, 0.0001), 0.0, 1.0)

static func _sstep(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## 0 = 入口（干净），1 = 最深处（重度腐蚀）。三段 smoothstep 叠成连续梯度。
static func _decay(z: float) -> float:
	var d := clampf((Z_S - z) / SPAN, 0.0, 1.0)
	var t := 0.0
	t += _sstep(_ramp(d, 0.19, 0.29)) * 0.33
	t += _sstep(_ramp(d, 0.44, 0.55)) * 0.33
	t += _sstep(_ramp(d, 0.69, 0.80)) * 0.34
	return t

## 稳定的二维哈希，用来做"成片缺砖 / 成片霉斑"的聚簇。
static func _hash2(i: int, j: int) -> float:
	var h: int = (i * 374761393 + j * 668265263) & 0x7fffffff
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xffff) / 65535.0

static func _nb(mat: Material) -> Geom.Builder:
	var b := Geom.Builder.new()
	b.mat = mat
	b.want_uv = false
	b.want_tangents = false
	return b

static func _sb_get(key: String) -> Geom.Builder:
	if _sb.has(key):
		return _sb[key] as Geom.Builder
	var b := _nb(_mats[key])
	_sb[key] = b
	return b

static func _db_get(key: String) -> Geom.Builder:
	if _db.has(key):
		return _db[key] as Geom.Builder
	var b := _nb(_mats[key])
	_db[key] = b
	return b

static func _cb_get(key: String) -> Geom.Builder:
	if _cb.has(key):
		return _cb[key] as Geom.Builder
	var b := _nb(_mats[key])
	_cb[key] = b
	return b

static func _box(b: Geom.Builder, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float,
		faces := 63) -> void:
	b.box(Vector3(minf(x0, x1), minf(y0, y1), minf(z0, z1)),
		Vector3(maxf(x0, x1), maxf(y0, y1), maxf(z0, z1)), faces)

static func _commit_mesh(b: Geom.Builder, collide: bool, shadow: bool) -> void:
	if b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lv.add_child(mi)
	if collide:
		mi.add_child(Geom.add_collision(mi))
	_mesh_n += 1

static func _commit_all() -> void:
	for k in _sb.keys():
		_commit_mesh(_sb[k] as Geom.Builder, true, true)
	for k in _db.keys():
		_commit_mesh(_db[k] as Geom.Builder, false, true)
	for k in _cb.keys():
		_commit_mesh(_cb[k] as Geom.Builder, false, false)

## 独立碰撞盒（地面、回廊楼板这种大面积平面，不要用 trimesh 生成）
static func _collider(aabb: AABB) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = aabb.size
	cs.shape = sh
	cs.position = aabb.position + aabb.size * 0.5
	body.add_child(cs)
	_lv.add_child(body)

static func _label(text: String, pos: Vector3, yaw: float, px: int, col: Color,
		pixel := 0.006, font: Font = null) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = font if font != null else FONT_SIGN
	l.font_size = px
	l.pixel_size = pixel
	l.modulate = col
	l.outline_size = 4
	l.outline_modulate = Color(0, 0, 0, 0.45)
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.double_sided = false
	l.shaded = false
	l.position = pos
	l.rotation.y = yaw
	_lv.add_child(l)
	return l

static func _add(name: String, x: float, y: float, z: float, yaw := 0.0, collide := false,
		scl := 1.0) -> void:
	if not ModelsDB.has(name):
		return
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scl, scl, scl))
	_pb.add_xf(name, Transform3D(basis, Vector3(x, y, z)), collide)

# =====================================================================================
# 材质
# =====================================================================================

## 建一份**独立的** PBR 材质。Geom.pbr_texture 有全局缓存，直接改 albedo 会污染别的层。
static func _pbr(key: String, id: String, tile: float, albedo: Color, extra := {}) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var src: StandardMaterial3D = _lv._pbr(id, tile, Color(1, 1, 1), extra)
	var m: StandardMaterial3D = src.duplicate()
	m.albedo_color = albedo
	_mats[key] = m
	return m

static func _plain(key: String, col: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	_mats[key] = m
	return m

static func _emit(key: String, col: Color, energy: float) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r * 0.30, col.g * 0.30, col.b * 0.30)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.45
	m.metallic = 0.0
	_mats[key] = m
	return m

static func _glass(key: String, col: Color, alpha: float, rough: float) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = rough
	m.metallic = 0.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	_mats[key] = m
	return m

static func _decal_tex(id: String) -> Texture2D:
	var k := "t_" + id
	if _tex.has(k):
		return _tex[k] as Texture2D
	var t: Texture2D = null
	var p := "res://assets/textures/decals/" + id + "/stain.png"
	if ResourceLoader.exists(p):
		t = load(p)
	_tex[k] = t
	return t

static func _decal_mat(key: String, tex_id: String, col: Color) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	var t := _decal_tex(tex_id)
	if t != null:
		m.albedo_texture = t
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	_mats[key] = m
	return m

static func _make_materials() -> void:
	# ---- 地砖：porcelain_001 是纯白釉面陶瓷，正好当商场白瓷砖 ----
	_pbr("tile_a", "porcelain_001", 1.2, Color(0.86, 0.85, 0.80),
		{"roughness": 0.62, "normal_scale": 0.30, "metallic": 0.0})
	_pbr("tile_b", "porcelain_001", 1.2, Color(0.80, 0.79, 0.73),
		{"roughness": 0.70, "normal_scale": 0.35, "metallic": 0.0})
	_pbr("tile_c", "porcelain_001", 1.2, Color(0.66, 0.65, 0.59),
		{"roughness": 0.78, "normal_scale": 0.45, "metallic": 0.0})
	_pbr("tile_d", "porcelain_001", 1.2, Color(0.50, 0.49, 0.43),
		{"roughness": 0.86, "normal_scale": 0.55, "metallic": 0.0})
	_plain("grout", Color(0.17, 0.17, 0.16), 0.95)
	_plain("subfloor", Color(0.115, 0.112, 0.105), 0.96)
	_pbr("conc_floor", "brushed_concrete_04", 2.2, Color(0.34, 0.33, 0.31),
		{"roughness": 0.92, "normal_scale": 0.5})

	# ---- 墙面：米色乳胶漆 / 脏漆 / 剥落墙纸 / 裸露混凝土 ----
	_pbr("paint_a", "beige_wall_001", 2.4, Color(0.855, 0.835, 0.775),
		{"roughness": 0.80, "normal_scale": 0.25})
	_pbr("paint_b", "beige_wall_001", 2.4, Color(0.72, 0.705, 0.645),
		{"roughness": 0.86, "normal_scale": 0.35})
	_pbr("paper_c", "decrepit_wallpaper", 2.2, Color(0.62, 0.60, 0.545),
		{"roughness": 0.90, "normal_scale": 0.5})
	_pbr("conc_wall", "concrete_slab_wall_02", 2.2, Color(0.44, 0.435, 0.41),
		{"roughness": 0.93, "normal_scale": 0.6})
	_pbr("conc_dark", "concrete_slab_wall_02", 2.2, Color(0.26, 0.26, 0.245),
		{"roughness": 0.95, "normal_scale": 0.6})
	_plain("plaster_raw", Color(0.52, 0.505, 0.465), 0.95)

	# ---- 吊顶 ----
	_pbr("ceil_a", "ceiling_interior", 2.4, Color(0.905, 0.90, 0.875),
		{"roughness": 0.88, "normal_scale": 0.30})
	_pbr("ceil_b", "ceiling_interior", 2.4, Color(0.76, 0.755, 0.72),
		{"roughness": 0.90, "normal_scale": 0.45})
	_pbr("ceil_c", "ceiling_interior", 2.4, Color(0.55, 0.545, 0.51),
		{"roughness": 0.92, "normal_scale": 0.6})
	_plain("tbar", Color(0.78, 0.775, 0.75), 0.55, 0.25)
	_plain("tbar_d", Color(0.44, 0.435, 0.41), 0.7, 0.2)

	# ---- 金属 / 木作 ----
	_pbr("alu", "metal_plate", 1.0, Color(0.66, 0.665, 0.66),
		{"roughness": 0.34, "metallic": 0.85, "normal_scale": 0.4})
	_pbr("steel", "metal_plate", 1.0, Color(0.38, 0.385, 0.39),
		{"roughness": 0.48, "metallic": 0.8, "normal_scale": 0.5})
	_pbr("steel_d", "metal_plate", 1.0, Color(0.20, 0.205, 0.21),
		{"roughness": 0.55, "metallic": 0.75, "normal_scale": 0.5})
	_pbr("shutter", "painted_metal_shutter", 1.1, Color(0.60, 0.605, 0.59),
		{"roughness": 0.55, "metallic": 0.35, "normal_scale": 0.5})
	_pbr("shutter_r", "painted_metal_shutter", 1.1, Color(0.47, 0.42, 0.36),
		{"roughness": 0.80, "metallic": 0.15, "normal_scale": 0.7})
	_pbr("wood", "oak_wood_planks", 1.4, Color(0.52, 0.42, 0.31),
		{"roughness": 0.72, "normal_scale": 0.5})
	_pbr("wood_d", "oak_wood_planks", 1.4, Color(0.34, 0.28, 0.21),
		{"roughness": 0.82, "normal_scale": 0.6})
	_pbr("carpet", "poly_wool_herringbone", 1.8, Color(0.34, 0.33, 0.30),
		{"roughness": 0.98, "normal_scale": 0.5})
	_plain("rubber", Color(0.075, 0.078, 0.08), 0.72)

	# ---- 玻璃 / 水 ----
	_glass("glass", Color(0.30, 0.35, 0.36), 0.055, 0.10)
	_glass("glass_dark", Color(0.05, 0.065, 0.07), 0.80, 0.18)
	_glass("glass_rail", Color(0.62, 0.70, 0.70), 0.14, 0.06)
	_glass("water_b", Color(0.10, 0.13, 0.12), 0.42, 0.10)
	_glass("water_c", Color(0.07, 0.10, 0.095), 0.62, 0.12)
	_glass("water_d", Color(0.045, 0.065, 0.06), 0.78, 0.16)

	# ---- 自发光 ----
	_emit("lamp_cool", Color(0.92, 0.96, 1.00), 3.4)
	_emit("lamp_dim", Color(0.80, 0.86, 0.88), 1.1)
	_emit("lamp_dead", Color(0.16, 0.17, 0.17), 0.05)
	_emit("lamp_sick", Color(0.70, 0.86, 0.62), 0.9)
	_emit("sky", Color(0.72, 0.78, 0.80), 0.55)
	_emit("sky_dead", Color(0.10, 0.11, 0.11), 0.02)
	_emit("sign_glow", Color(1.00, 0.95, 0.84), 0.55)
	_emit("menu_glow", Color(1.00, 0.88, 0.62), 0.70)
	_emit("exit_green", Color(0.28, 0.95, 0.50), 1.2)

	# ---- 商品 ----
	_plain("goods0", Color(0.56, 0.20, 0.17), 0.75)
	_plain("goods1", Color(0.22, 0.30, 0.44), 0.75)
	_plain("goods2", Color(0.72, 0.66, 0.48), 0.75)
	_plain("goods3", Color(0.30, 0.38, 0.26), 0.75)
	_plain("goods4", Color(0.66, 0.60, 0.58), 0.75)
	_plain("goods5", Color(0.18, 0.18, 0.19), 0.75)

	# ---- 贴片 ----
	_decal_mat("mold", "Leaking007", Color(0.055, 0.085, 0.045, 0.86))
	_decal_mat("mold2", "Leaking012A", Color(0.075, 0.105, 0.055, 0.80))
	_decal_mat("stain", "Leaking003", Color(0.10, 0.075, 0.045, 0.62))
	_decal_mat("damp", "Leaking020A", Color(0.16, 0.155, 0.13, 0.42))

# =====================================================================================
# 环境
# =====================================================================================

static func _tune_env(lv) -> void:
	var env: Environment = lv.env
	if env == null:
		return
	# 环境光压到只够看清轮廓，明暗层次交给灯和天窗。
	env.ambient_light_energy = 0.30
	env.ambient_light_color = Color(0.60, 0.65, 0.63)
	env.tonemap_exposure = 1.00
	env.background_color = Color(0.055, 0.062, 0.060)
	env.background_mode = Environment.BG_COLOR
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.013
	env.volumetric_fog_albedo = Color(0.60, 0.64, 0.61)
	env.volumetric_fog_emission = Color(0.012, 0.014, 0.013)
	env.volumetric_fog_length = 72.0
	env.volumetric_fog_anisotropy = 0.22
	env.volumetric_fog_ambient_inject = 0.22
	env.fog_enabled = true
	env.fog_light_color = Color(0.50, 0.545, 0.525)
	env.fog_density = 0.0052
	env.fog_aerial_perspective = 0.0
	env.glow_intensity = 0.55
	env.glow_hdr_threshold = 1.02
	env.ssao_intensity = 1.65
	env.ssao_radius = 1.05
	env.ssr_enabled = true
	env.ssr_max_steps = 28
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 1.6
	if lv.grade is Dictionary:
		lv.grade["tint"] = Color(0.975, 1.00, 0.975)
		lv.grade["contrast"] = 1.06
		lv.grade["sat"] = 0.93
		lv.grade["grain"] = 0.024
		lv.grade["vig"] = 0.19

# =====================================================================================
# 地面：1.2 m 白瓷砖 + 暗缝 + 缺砖露出的水泥垫层
# =====================================================================================

static func _build_ground() -> void:
	# 垫层：整片混凝土，缺砖的地方露出来。
	var fb := _db_get("conc_floor")
	_box(fb, 18.0, 70.0, -0.14, -0.006, Z_N - 1.0, Z_S + 1.0, 4)

	# 砖缝底色：比瓷砖低 4 mm，砖块之间 1.6 cm 的缝里露出来。
	var gb := _db_get("grout")
	_box(gb, X_W - 0.42, X_E + 0.42, -0.02, -0.004, Z_N, Z_S, 4)

	var zb := Z_N + 0.2
	while zb < Z_S - 0.05:
		var zt: float = minf(zb + 1.2, Z_S)
		var xb := X_W - 0.2
		while xb < X_E + 0.35:
			var xt: float = minf(xb + 1.2, X_E + 0.4)
			var cz := (zb + zt) * 0.5
			var dc := _decay(cz)
			# 缺砖：越深越多，并且按 3×3 m 的格子聚簇，不是均匀撒点。
			var cl := _hash2(int(floor(xb / 3.0)), int(floor(cz / 3.0)))
			var miss := 0.0
			if dc > 0.28:
				miss = clampf((dc - 0.28) * 1.35, 0.0, 0.62) * (0.25 + cl * 1.15)
			if _rng.randf() < miss:
				xb = xt
				continue
			var key := "tile_a"
			var r := _rng.randf()
			if dc < 0.30:
				key = "tile_a" if r > 0.16 else "tile_b"
			elif dc < 0.62:
				key = "tile_b" if r > 0.30 else ("tile_a" if r > 0.10 else "tile_c")
			else:
				key = "tile_c" if r > 0.22 else ("tile_d" if r > 0.08 else "tile_b")
			var tb := _db_get(key)
			var ins := 0.008
			_box(tb, xb + ins, xt - ins, -0.004, 0.0, zb + ins, zt - ins, 4)
			xb = xt
		zb += 1.2

	# 地面碰撞：一整块，不用 trimesh。
	_collider(AABB(Vector3(20.0, -0.6, Z_N - 1.0), Vector3(48.0, 0.6, SPAN + 2.0)))

# =====================================================================================
# 店面：柱垛 / 玻璃橱窗 / 铝框 / 招牌带 / 卷帘门
# =====================================================================================

const SHOP_NAMES_W := [
	"HALDEN & CO.", "NORDIC HOME", "PIXEL & PINE", "SWEETCRUMB", "VOLT",
	"AURELIA", "SPORTSLINE", "SOCK DRAWER", "CASA VERDE", "LUMEN OPTICS",
]
const SHOP_NAMES_E := [
	"MERIDIAN", "KINETIC", "BATH & BLOOM", "TOYBOX", "SHOEFIT",
	"GOLDEN WOK", "CINEMA 8", "PERFUME BAR", "TELCO", "OUTFITTERS",
]
const SHOP_KINDS := ["fashion", "home", "books", "food", "electronics",
	"jewel", "sport", "apparel", "garden", "optic"]

static func _bay_z(i: int) -> Vector2:
	var z1 := Z_S - float(i) * MOD
	return Vector2(z1 - MOD, z1)

## side = -1 西侧（店面朝 +X），+1 东侧（朝 -X）
static func _build_facades() -> void:
	for side in [-1, 1]:
		var fx: float = X_W if side < 0 else X_E
		var out: float = 1.0 if side < 0 else -1.0
		for i in range(NBAY):
			var bz := _bay_z(i)
			var dc := _decay((bz.x + bz.y) * 0.5)
			_facade_bay(side, fx, out, bz.x, bz.y, dc, i)

static func _facade_bay(side: int, fx: float, out: float, z0: float, z1: float,
		dc: float, idx: int) -> void:
	var wall_key := "paint_a"
	if dc > 0.62:
		wall_key = "paper_c"
	elif dc > 0.30:
		wall_key = "paint_b"
	var wb := _sb_get(wall_key)
	var metal := _db_get("steel_d")
	var alu := _db_get("alu")

	# --- 柱垛：每个开间两端各一根，向街心凸 0.42 m，带踢脚与金属护角 ---
	for zz in [z0 + 0.27, z1 - 0.27]:
		_box(wb, fx, fx + out * 0.42, 0.0, SOFF_Y, zz - 0.27, zz + 0.27)
		_box(metal, fx, fx + out * 0.46, 0.0, 0.16, zz - 0.29, zz + 0.29)
		_box(alu, fx, fx + out * 0.44, SOFF_Y - 0.06, SOFF_Y, zz - 0.29, zz + 0.29)

	var gz0 := z0 + 0.56
	var gz1 := z1 - 0.56
	var gw := gz1 - gz0
	var door_w := 1.55
	var door_at := gz0 + (0.4 if idx % 2 == 0 else gw - door_w - 0.4)

	# --- 招牌带（fascia）：3.0 → 3.70，比玻璃面凸 0.14 ---
	var fkey := "paint_a" if dc < 0.45 else ("paint_b" if dc < 0.78 else "paper_c")
	var fb := _db_get(fkey)
	_box(fb, fx, fx + out * 0.14, 2.96, SOFF_Y - 0.02, z0 + 0.02, z1 - 0.02)
	_box(metal, fx + out * 0.10, fx + out * 0.15, 2.90, 2.97, z0 + 0.02, z1 - 0.02)   # 阴影缝
	_box(alu, fx + out * 0.12, fx + out * 0.16, SOFF_Y - 0.03, SOFF_Y, z0 + 0.02, z1 - 0.02)

	# --- 玻璃幕：0.20 → 2.96 ---
	var shut := (dc > 0.18 and _rng.randf() < 0.20 + dc * 0.42) or idx == 3
	var gb := _db_get("glass")
	if shut:
		_shutter(fx, out, z0 + 0.5, z1 - 0.5, 0.0, 2.96, dc)
	else:
		_box(gb, fx, fx + out * 0.02, 0.20, 2.96, gz0, door_at)
		_box(gb, fx, fx + out * 0.02, 0.20, 2.96, door_at + door_w, gz1)
		# 竖梃：每 2.1 m 一根
		var mz := gz0
		while mz <= gz1 + 0.01:
			_box(alu, fx - out * 0.01, fx + out * 0.09, 0.18, 2.98, mz - 0.035, mz + 0.035)
			mz += 2.1
		# 上下横梃 + 底部踢脚
		_box(alu, fx - out * 0.01, fx + out * 0.10, 2.90, 2.98, gz0, gz1)
		_box(alu, fx - out * 0.01, fx + out * 0.10, 0.18, 0.26, gz0, gz1)
		_box(metal, fx - out * 0.01, fx + out * 0.11, 0.0, 0.18, gz0, gz1)
		# 门框
		_box(alu, fx - out * 0.02, fx + out * 0.12, 0.0, 2.98, door_at - 0.06, door_at)
		_box(alu, fx - out * 0.02, fx + out * 0.12, 0.0, 2.98, door_at + door_w, door_at + door_w + 0.06)
		_box(alu, fx - out * 0.02, fx + out * 0.12, 2.92, 2.98, door_at, door_at + door_w)

	# --- 店招文字 ---
	var names: Array = SHOP_NAMES_W if side < 0 else SHOP_NAMES_E
	var nm := str(names[idx])
	var lx: float = fx + out * 0.18
	var lc := Color(0.10, 0.095, 0.085) if dc < 0.72 else Color(0.16, 0.15, 0.14)
	_label(nm, Vector3(lx, 3.34, (z0 + z1) * 0.5), PI * 0.5 * out, 88, lc, 0.0058, FONT_SIGN)
	# 副标：小一号的品类词
	_label(str(SHOP_KINDS[idx]).to_upper(), Vector3(lx, 3.06, (z0 + z1) * 0.5),
		PI * 0.5 * out, 34, lc * Color(1, 1, 1, 0.55), 0.0052, FONT_TEXT)

	# --- 二层店面：4.06 → 7.50，简化处理（玻璃 + 框 + 店招） ---
	var u0: float = L2_Y
	var ub := _db_get("paint_a" if dc < 0.5 else "paint_b")
	_box(ub, fx, fx + out * 0.10, u0 + 2.70, L2_CEIL - 0.04, z0 + 0.02, z1 - 0.02)
	_box(_db_get("glass_dark"), fx, fx + out * 0.02, u0 + 0.10, u0 + 2.70, z0 + 0.45, z1 - 0.45)
	var mz2 := z0 + 0.45
	while mz2 <= z1 - 0.44:
		_box(alu, fx - out * 0.01, fx + out * 0.08, u0 + 0.08, u0 + 2.72, mz2 - 0.03, mz2 + 0.03)
		mz2 += 2.15
	_box(alu, fx - out * 0.01, fx + out * 0.09, u0 + 0.02, u0 + 0.12, z0 + 0.4, z1 - 0.4)
	_label(nm, Vector3(fx + out * 0.13, u0 + 3.02, (z0 + z1) * 0.5), PI * 0.5 * out,
		62, Color(0.13, 0.125, 0.115), 0.0056, FONT_SIGN)

## 金属卷帘门：横向瓦楞用一叠薄板做出来，比贴图真实得多。
static func _shutter(fx: float, out: float, z0: float, z1: float, y0: float, y1: float,
		dc: float) -> void:
	var key := "shutter" if dc < 0.55 else "shutter_r"
	var b := _db_get(key)
	var n := int((y1 - y0) / 0.115)
	var y := y0
	for i in range(n):
		var yy: float = y + (y1 - y0) / float(n)
		var d := 0.045 if i % 2 == 0 else 0.022
		_box(b, fx, fx + out * d, y, yy, z0, z1)
		y = yy
	_box(_db_get("steel_d"), fx, fx + out * 0.30, y1, y1 + 0.34, z0 - 0.05, z1 + 0.05)   # 卷帘盒
	_box(_db_get("steel_d"), fx, fx + out * 0.10, y0, y0 + 0.06, z0 - 0.02, z1 + 0.02)   # 底梁

# =====================================================================================
# 店铺内部
# =====================================================================================

static func _build_shops() -> void:
	for side in [-1, 1]:
		for i in range(NBAY):
			var bz := _bay_z(i)
			var dc := _decay((bz.x + bz.y) * 0.5)
			_shop_interior(side, bz.x, bz.y, dc, i)

static func _shop_interior(side: int, z0: float, z1: float, dc: float, idx: int) -> void:
	# 美食广场那两跨是敞开的，单独建。
	if side > 0 and (idx == 4 or idx == 5):
		return
	var fx: float = X_W if side < 0 else X_E
	var bx: float = X_BW if side < 0 else X_BE
	var out: float = 1.0 if side < 0 else -1.0
	var wb := _sb_get("paint_b" if dc < 0.5 else "conc_wall")
	var fb := _db_get("carpet" if idx % 3 == 1 else "tile_c")
	var cb := _cb_get("ceil_b" if dc < 0.5 else "ceil_c")

	# 地板（比街面高 3 cm）、吊顶、后墙、两侧隔墙
	_box(fb, bx, fx, 0.0, 0.03, z0 + 0.12, z1 - 0.12, 4)
	_box(cb, bx, fx, SHOP_H, SHOP_H + 0.10, z0 + 0.12, z1 - 0.12, 8)
	_box(wb, bx - 0.12, bx, 0.0, SHOP_H, z0, z1)
	_box(wb, bx, fx, 0.0, SHOP_H, z0, z0 + 0.12)
	_box(wb, bx, fx, 0.0, SHOP_H, z1 - 0.12, z1)
	# 门槛
	_box(_db_get("alu"), fx - out * 0.02, fx + out * 0.10, 0.0, 0.035, z0 + 0.5, z1 - 0.5)

	# 后墙货架（面向店内），5 层，层板前端有价签槽
	var shelf_x: float = bx + 0.12
	_shelf_run(shelf_x, out, z0 + 0.9, z1 - 0.9, 0.45, 1.85, 0.0, dc)
	# 侧墙一排短货架
	var sz: float = z0 + 0.9 if idx % 2 == 0 else z1 - 0.9
	_shelf_run_side(bx + 0.6, fx - 1.4, sz, 0.4, 1.7, side, dc)

	# 收银台：靠门口，木体 + 石面 + 收银机
	var cz: float = (z0 + z1) * 0.5 + (1.8 if idx % 2 == 0 else -1.8)
	var cx: float = fx - out * 3.4
	_counter(cx, cz, 2.2, 0.72, 1.02, side)
	if ModelsDB.has("prop_printer"):
		_add("prop_printer", cx + out * 0.2, 1.02, cz - 0.4, PI * 0.5 * out, false)

	# 店内灯：A/B 段还亮着
	if dc < 0.55:
		var em := _db_get("lamp_dim" if dc < 0.3 else "lamp_sick")
		_box(em, bx + 1.2, fx - 1.2, SHOP_H - 0.06, SHOP_H - 0.02, cz - 0.25, cz + 0.25, 4)

	# 散落纸箱
	for k in range(_ri(0, 3)):
		var pz := _rf(z0 + 1.2, z1 - 1.2)
		var px := _rf(bx + 1.0, fx - 1.2)
		_add("prop_box_cardboard", px, 0.03, pz, _rf(0.0, TAU), false, _rf(0.85, 1.15))

static func _counter(xc: float, zc: float, w: float, d: float, h: float, side: int) -> void:
	var wb := _sb_get("wood")
	var sb := _db_get("alu")
	_box(wb, xc - w * 0.5, xc + w * 0.5, 0.0, h - 0.05, zc - d * 0.5, zc + d * 0.5)
	_box(sb, xc - w * 0.5 - 0.03, xc + w * 0.5 + 0.03, h - 0.05, h, zc - d * 0.5 - 0.03, zc + d * 0.5 + 0.03)
	_box(_db_get("steel_d"), xc - w * 0.5, xc + w * 0.5, 0.0, 0.09, zc - d * 0.5, zc + d * 0.5)

## 沿 Z 走向的一排货架，正面朝 out（±X）。
static func _shelf_run(x: float, out: float, z0: float, z1: float, depth: float,
		top: float, y_off: float, dc: float) -> void:
	var b := _db_get("steel")
	var bb := _db_get("steel_d")
	var levels := [0.16, 0.55, 0.94, 1.33, 1.72]
	var n := int((z1 - z0) / 1.28)
	for i in range(n):
		var zz: float = z0 + float(i) * 1.28
		var z2: float = zz + 1.28
		# 立柱
		_box(b, x, x + out * depth, y_off + 0.02, y_off + top, zz, zz + 0.05)
		_box(b, x, x + out * depth, y_off + 0.02, y_off + top, z2 - 0.05, z2)
		# 层板 + 前挡价签槽
		for lv in levels:
			if y_off + float(lv) > y_off + top - 0.02:
				continue
			_box(b, x, x + out * depth, y_off + float(lv), y_off + float(lv) + 0.028, zz + 0.05, z2 - 0.05)
			_box(bb, x + out * (depth - 0.02), x + out * depth, y_off + float(lv) + 0.028,
				y_off + float(lv) + 0.085, zz + 0.05, z2 - 0.05)
		# 背板
		_box(bb, x - out * 0.02, x + out * 0.02, y_off + 0.02, y_off + top, zz + 0.05, z2 - 0.05)
		# 商品：稀疏摆放，越深越空
		for lv2 in levels:
			if y_off + float(lv2) > y_off + top - 0.06:
				continue
			var density: float = lerpf(0.55, 0.10, dc)
			var k := 0
			while k < 5:
				if _rng.randf() < density:
					var pw: float = _rf(0.10, 0.26)
					var ph: float = _rf(0.12, 0.30)
					var pd: float = _rf(0.12, minf(0.34, depth - 0.06))
					var pz: float = _rf(zz + 0.10, z2 - 0.12 - pw)
					var px: float = x + out * _rf(0.10, maxf(0.12, depth - pd - 0.04))
					var gb := _db_get("goods" + str(_ri(0, 6)))
					_box(gb, px, px + pd, y_off + float(lv2) + 0.028,
						y_off + float(lv2) + 0.028 + ph, pz, pz + pw)
				k += 1

static func _shelf_run_side(x0: float, x1: float, z: float, depth: float, top: float,
		side: int, dc: float) -> void:
	var b := _db_get("steel")
	var bb := _db_get("steel_d")
	var levels := [0.16, 0.56, 0.96, 1.36]
	var x := x0
	var dir: float = 1.0 if x1 > x0 else -1.0
	while absf(x - x1) > 1.0:
		var x2: float = x + dir * 1.2
		_box(b, x, x2, 0.02, top, z, z + 0.05)
		for lv in levels:
			_box(b, x + 0.04, x2 - 0.04, float(lv), float(lv) + 0.028, z, z + depth)
			_box(bb, x + 0.04, x2 - 0.04, float(lv) + 0.028, float(lv) + 0.08, z + depth - 0.02, z + depth)
		for lv2 in levels:
			var k := 0
			while k < 4:
				if _rng.randf() < lerpf(0.45, 0.08, dc):
					var pw: float = _rf(0.10, 0.24)
					var ph: float = _rf(0.12, 0.28)
					var px: float = _rf(x + 0.10, x2 - 0.12 - pw)
					_box(_db_get("goods" + str(_ri(0, 6))), px, px + pw,
						float(lv2) + 0.028, float(lv2) + 0.028 + ph,
						z + _rf(0.06, maxf(0.08, depth - 0.3)), z + depth - 0.06)
				k += 1
		x = x2

# =====================================================================================
# 吊顶：两侧矮吊顶 + 中央挑空 + 天窗钢架
# =====================================================================================

static func _build_ceiling() -> void:
	# 两侧吊顶（= 二层楼板底）
	for side in [-1, 1]:
		var x0: float = X_W if side < 0 else X_GE
		var x1: float = X_GW if side < 0 else X_E
		var zb := Z_N
		while zb < Z_S - 0.05:
			var zt: float = minf(zb + 4.3, Z_S)
			var dc := _decay((zb + zt) * 0.5)
			var key := "ceil_a" if dc < 0.30 else ("ceil_b" if dc < 0.66 else "ceil_c")
			var cb := _cb_get(key)
			_box(cb, x0, x1, SOFF_Y, SOFF_Y + 0.06, zb, zt, 8)
			# T 型龙骨：1.2 m 见方，横竖都画
			var tb := _cb_get("tbar" if dc < 0.45 else "tbar_d")
			var zz := zb
			while zz <= zt + 0.01:
				_box(tb, x0, x1, SOFF_Y - 0.035, SOFF_Y, zz - 0.012, zz + 0.012)
				zz += 1.2
			var xx := x0
			while xx <= x1 + 0.01:
				_box(tb, xx - 0.012, xx + 0.012, SOFF_Y - 0.035, SOFF_Y, zb, zt)
				xx += 1.2
			zb = zt
		# 吊顶边梁（面向中庭）
		var bx: float = X_GW if side < 0 else X_GE
		_box(_db_get("paint_b"), bx - 0.14, bx + 0.14, SOFF_Y - 0.30, SOFF_Y + 0.40, Z_N, Z_S)

	# 中央挑空的顶（矿棉板 / 后期破成混凝土）
	var zb2 := Z_N
	while zb2 < Z_S - 0.05:
		var zt2: float = minf(zb2 + 8.6, Z_S)
		var dc2 := _decay((zb2 + zt2) * 0.5)
		var key2 := "ceil_a" if dc2 < 0.35 else ("ceil_b" if dc2 < 0.70 else "conc_dark")
		var cb2 := _cb_get(key2)
		# 顶板只做两侧 1.2 m 的边带，中间留给天窗
		_box(cb2, X_GW, X_GW + 1.2, ROOF_Y - 0.08, ROOF_Y, zb2, zt2, 8)
		_box(cb2, X_GE - 1.2, X_GE, ROOF_Y - 0.08, ROOF_Y, zb2, zt2, 8)
		zb2 = zt2

	_build_skylight()

	# 天窗两侧的钢桁架 + 纵向主梁
	var sb := _db_get("steel")
	_box(sb, X_GW, X_GW + 0.22, ROOF_Y - 0.55, ROOF_Y, Z_N, Z_S)
	_box(sb, X_GE - 0.22, X_GE, ROOF_Y - 0.55, ROOF_Y, Z_N, Z_S)
	var tz := Z_N + 2.0
	while tz < Z_S:
		_box(sb, X_GW, X_GE, ROOF_Y - 0.34, ROOF_Y - 0.10, tz - 0.09, tz + 0.09)
		# 桁架斜腹杆
		_box(sb, X_GW + 0.3, X_GE - 0.3, ROOF_Y - 0.62, ROOF_Y - 0.50, tz - 0.05, tz + 0.05)
		tz += 4.3

	# 喷淋主管 + 支管 + 喷头
	var pb2 := _db_get("steel_d")
	_box(pb2, X_GW + 0.55, X_GW + 0.67, SOFF_Y - 0.42, SOFF_Y - 0.30, Z_N, Z_S)
	_box(pb2, X_GE - 0.67, X_GE - 0.55, SOFF_Y - 0.42, SOFF_Y - 0.30, Z_N, Z_S)
	var sz := Z_N + 1.5
	while sz < Z_S:
		_box(pb2, X_GW + 0.55, X_GW + 0.67, SOFF_Y - 0.52, SOFF_Y - 0.42, sz - 0.05, sz + 0.05)
		_box(pb2, X_GE - 0.67, X_GE - 0.55, SOFF_Y - 0.52, SOFF_Y - 0.42, sz - 0.05, sz + 0.05)
		sz += 3.0

	# 通风管：沿街心两侧各一条，挂在挑空里
	for side in [-1, 1]:
		var ax: float = X_GW + 1.5 if side < 0 else X_GE - 2.3
		var dc3 := 0.4
		var ab := _db_get("alu")
		_box(ab, ax, ax + 0.8, 5.35, 5.85, Z_N + 2.0, Z_S - 4.0)
		# 吊杆
		var hz := Z_N + 3.0
		while hz < Z_S - 4.0:
			_box(pb2, ax + 0.38, ax + 0.42, 5.85, ROOF_Y - 0.1, hz - 0.02, hz + 0.02)
			hz += 3.4

static func _build_skylight() -> void:
	var zb := Z_N + 1.0
	var idx := 0
	while zb < Z_S - 1.0:
		var zt: float = minf(zb + 4.3, Z_S - 1.0)
		var dc := _decay((zb + zt) * 0.5)
		# 深处天窗破了，露出黑
		var broken := dc > 0.72 and _rng.randf() < 0.55
		var mat := _cb_get("sky_dead" if broken else "sky")
		_box(mat, X_GW + 0.9, X_GE - 0.9, ROOF_Y - 0.02, ROOF_Y + 0.02, zb, zt, 4)
		# 分格铝框
		var sb := _db_get("alu")
		_box(sb, X_GW + 0.9, X_GE - 0.9, ROOF_Y - 0.10, ROOF_Y, zb - 0.05, zb + 0.05)
		var mx := X_GW + 0.9
		while mx <= X_GE - 0.89:
			_box(sb, mx - 0.035, mx + 0.035, ROOF_Y - 0.10, ROOF_Y, zb, zt)
			mx += 1.6
		zb = zt
		idx += 1

# =====================================================================================
# 二层回廊 + 栏杆 + 天桥
# =====================================================================================

static func _build_mezzanine() -> void:
	for side in [-1, 1]:
		var x0: float = X_W if side < 0 else X_GE
		var x1: float = X_GW if side < 0 else X_E
		# 楼板
		var sb := _sb_get("tile_b")
		_box(sb, x0, x1, SOFF_Y + 0.06, L2_Y, Z_N, Z_S, 63)
		# 楼板边缘包边
		var bx: float = X_GW if side < 0 else X_GE
		_box(_db_get("paint_b"), bx - 0.06, bx + 0.06, SOFF_Y + 0.02, L2_Y + 0.02, Z_N, Z_S)

	# 天桥
	_box(_sb_get("tile_b"), X_GW, X_GE, SOFF_Y + 0.06, L2_Y, BR_Z0, BR_Z1, 63)
	_box(_db_get("paint_b"), X_GW, X_GE, SOFF_Y + 0.02, SOFF_Y + 0.06, BR_Z0, BR_Z1)

	# 栏杆：玻璃 + 立柱 + 扶手
	for side in [-1, 1]:
		var bx: float = X_GW if side < 0 else X_GE
		_railing_z(bx, Z_N, Z_S, side)
	# 天桥两侧栏杆（沿 X 走向）
	_railing_x(BR_Z0, X_GW, X_GE)
	_railing_x(BR_Z1, X_GW, X_GE)

	# 二层的小件：长凳、花盆、垃圾桶
	for i in range(0, NBAY, 2):
		var bz := _bay_z(i)
		var zz := (bz.x + bz.y) * 0.5
		if _decay(zz) < 0.5:
			_add("prop_bench_wood", X_GW - 1.4, L2_Y, zz, PI * 0.5, false)
			_add("planter", X_GE + 1.4, L2_Y, zz + 1.2, 0.0, false, 0.6)

static func _railing_z(x: float, z0: float, z1: float, side: int) -> void:
	var gb := _db_get("glass_rail")
	var sb := _db_get("steel")
	var z := z0
	while z < z1 - 0.05:
		var zt: float = minf(z + 1.6, z1)
		var dc := _decay(z)
		# 深处栏杆玻璃碎了，只留立柱
		if dc < 0.70 or _rng.randf() > 0.45:
			_box(gb, x - 0.012, x + 0.012, L2_Y + 0.12, L2_Y + 1.02, z + 0.06, zt - 0.06)
		_box(sb, x - 0.035, x + 0.035, L2_Y, L2_Y + 1.10, z, z + 0.05)
		z = zt
	_box(sb, x - 0.045, x + 0.045, L2_Y + 1.06, L2_Y + 1.14, z0, z1)
	_box(_db_get("rubber"), x - 0.05, x + 0.05, L2_Y + 1.14, L2_Y + 1.19, z0, z1)

static func _railing_x(z: float, x0: float, x1: float) -> void:
	var gb := _db_get("glass_rail")
	var sb := _db_get("steel")
	var x := x0
	while x < x1 - 0.05:
		var xt: float = minf(x + 1.6, x1)
		_box(gb, x + 0.06, xt - 0.06, L2_Y + 0.12, L2_Y + 1.02, z - 0.012, z + 0.012)
		_box(sb, x, x + 0.05, L2_Y, L2_Y + 1.10, z - 0.035, z + 0.035)
		x = xt
	_box(sb, x0, x1, L2_Y + 1.06, L2_Y + 1.14, z - 0.045, z + 0.045)
	_box(_db_get("rubber"), x0, x1, L2_Y + 1.14, L2_Y + 1.19, z - 0.05, z + 0.05)

# =====================================================================================
# 自动扶梯（一组上下行）
# =====================================================================================

static func _build_escalator() -> void:
	# 两挂：西侧上行（x 42.0–43.2），东侧下行（x 44.8–46.0）
	_esc_unit(42.0, 43.2, true, 0.0)
	_esc_unit(44.8, 46.0, false, 0.35)

static func _esc_unit(x0: float, x1: float, up: bool, dcoff: float) -> void:
	var steps := 28
	var rise: float = (L2_Y - 0.02) / float(steps)
	var run: float = (ESC_ZB - ESC_ZT) / float(steps)
	var sb := _db_get("steel_d")
	var tb := _db_get("tbar")
	var gb := _db_get("glass_rail")
	var rb := _db_get("rubber")

	# 阶梯：每级一个盒子，逐级抬升
	for i in range(steps):
		var y0: float = float(i) * rise
		var z1: float = ESC_ZB - float(i) * run
		var z0: float = z1 - run
		_box(tb, x0 + 0.06, x1 - 0.06, y0, y0 + rise + 0.02, z0, z1)
		_box(sb, x0 + 0.06, x1 - 0.06, y0, y0 + 0.06, z0, z0 + 0.05)

	# 桁架（斜的机身）
	var dz: float = ESC_ZB - ESC_ZT
	var dy: float = L2_Y
	var ang := atan2(dy, dz)
	var mid := Vector3((x0 + x1) * 0.5, L2_Y * 0.5 - 0.55, (ESC_ZB + ESC_ZT) * 0.5)
	var len := sqrt(dz * dz + dy * dy)
	var basis := Basis(Vector3.RIGHT, -ang)
	_obox(sb, mid, Vector3(x1 - x0, 0.55, len), basis)

	# 两侧栏板：玻璃 + 扶手带 + 裙板
	for sx in [x0 + 0.03, x1 - 0.03]:
		var c := Vector3(sx, L2_Y * 0.5 + 0.45, (ESC_ZB + ESC_ZT) * 0.5)
		_obox(gb, c, Vector3(0.03, 0.72, len), basis)
		var c2 := Vector3(sx, L2_Y * 0.5 + 0.86, (ESC_ZB + ESC_ZT) * 0.5)
		_obox(rb, c2, Vector3(0.09, 0.10, len), basis)
		var c3 := Vector3(sx, L2_Y * 0.5 - 0.06, (ESC_ZB + ESC_ZT) * 0.5)
		_obox(sb, c3, Vector3(0.06, 0.42, len), basis)

	# 上下机箱 + 梳齿板
	_box(sb, x0 - 0.06, x1 + 0.06, -0.02, 0.12, ESC_ZB - 0.15, ESC_ZB + 1.35)
	_box(tb, x0 + 0.05, x1 - 0.05, 0.12, 0.15, ESC_ZB - 0.1, ESC_ZB + 1.2)
	_box(sb, x0 - 0.06, x1 + 0.06, L2_Y - 0.16, L2_Y + 0.02, ESC_ZT - 1.3, ESC_ZT + 0.15)
	_box(tb, x0 + 0.05, x1 - 0.05, L2_Y + 0.02, L2_Y + 0.05, ESC_ZT - 1.2, ESC_ZT + 0.1)

	# 扶梯口的安全标识
	if up:
		_label("UP", Vector3((x0 + x1) * 0.5, 1.05, ESC_ZB + 1.55), PI, 60,
			Color(0.86, 0.87, 0.84), 0.0055, FONT_SIGN)

static func _obox(b: Geom.Builder, c: Vector3, s: Vector3, basis: Basis) -> void:
	var h := s * 0.5
	var p000 := c + basis * Vector3(-h.x, -h.y, -h.z)
	var p100 := c + basis * Vector3(h.x, -h.y, -h.z)
	var p010 := c + basis * Vector3(-h.x, h.y, -h.z)
	var p110 := c + basis * Vector3(h.x, h.y, -h.z)
	var p001 := c + basis * Vector3(-h.x, -h.y, h.z)
	var p101 := c + basis * Vector3(h.x, -h.y, h.z)
	var p011 := c + basis * Vector3(-h.x, h.y, h.z)
	var p111 := c + basis * Vector3(h.x, h.y, h.z)
	b.quad(p100, p101, p111, p110, basis * Vector3.RIGHT)
	b.quad(p001, p000, p010, p011, basis * Vector3.LEFT)
	b.quad(p010, p110, p111, p011, basis * Vector3.UP)
	b.quad(p001, p101, p100, p000, basis * Vector3.DOWN)
	b.quad(p101, p001, p011, p111, basis * Vector3.BACK)
	b.quad(p000, p100, p110, p010, basis * Vector3.FORWARD)

# =====================================================================================
# 美食广场（东侧 z 26–43，敞开）
# =====================================================================================

static func _build_food_court() -> void:
	var z0 := 26.2
	var z1 := 43.4
	var fx := X_E
	var bx := X_BE

	# 地面：黑白棋盘格，比街面高 2 cm
	var fb := _db_get("tile_c")
	var fb2 := _db_get("tile_d")
	_box(fb, fx, bx, 0.0, 0.02, z0, z1, 4)
	var z := z0
	var row := 0
	while z < z1:
		var x := fx
		var col := 0
		while x < bx:
			if (row + col) % 2 == 0:
				_box(fb2, x + 0.02, x + 1.18, 0.02, 0.026, z + 0.02, z + 1.18, 4)
			x += 1.2
			col += 1
		z += 1.2
		row += 1

	# 吊顶：比街面略高，格栅露明
	_box(_cb_get("ceil_b"), fx, bx, 4.10, 4.16, z0, z1, 8)
	var tb := _cb_get("tbar")
	var gz := z0
	while gz <= z1:
		_box(tb, fx, bx, 4.06, 4.10, gz - 0.015, gz + 0.015)
		gz += 1.2

	# 后墙 + 两侧
	_box(_sb_get("paint_b"), bx, bx + 0.3, 0.0, 4.10, z0, z1)
	_box(_sb_get("paint_b"), fx, bx, 0.0, 4.10, z0, z0 + 0.2)
	_box(_sb_get("paint_b"), fx, bx, 0.0, 4.10, z1 - 0.2, z1)

	# 四个快餐档口：柜台 + 菜单灯箱 + 保温柜
	for i in range(4):
		var cz: float = z0 + 2.4 + float(i) * 4.3
		_kiosk(bx - 0.3, cz, 3.6, i)

	# 桌椅：十几组，椅子有的翻倒
	for i in range(14):
		var tx: float = fx + 1.8 + float(i % 3) * 3.2 + _rf(-0.4, 0.4)
		var tz: float = z0 + 1.9 + float(i / 3) * 3.9 + _rf(-0.4, 0.4)
		var yaw := _rf(0.0, TAU)
		_add("prop_picnic_table", tx, 0.02, tz, yaw, true, 1.0)
		for k in range(2):
			var a: float = yaw + (0.6 if k == 0 else -0.9) + _rf(-0.3, 0.3)
			var chx: float = tx + cos(a) * 1.35
			var chz: float = tz + sin(a) * 1.35
			if _rng.randf() < 0.28:
				# 翻倒的椅子：绕 X 轴放倒
				var b2 := Basis(Vector3.RIGHT, PI * 0.5).rotated(Vector3.UP, a)
				if ModelsDB.has("plastic_chair"):
					_pb.add_xf("plastic_chair", Transform3D(b2, Vector3(chx, 0.22, chz)), false)
			else:
				_add("plastic_chair", chx, 0.02, chz, a + PI, false)

	# 垃圾桶、托盘堆、撒落餐盘
	for i in range(5):
		_add("trashcan", fx + 1.2, 0.02, z0 + 2.0 + float(i) * 3.4, _rf(0.0, TAU), true)
	for i in range(6):
		_add("prop_crate_plastic", fx + _rf(1.0, 10.0), 0.02, z0 + _rf(1.0, 16.0),
			_rf(0.0, TAU), false, 1.0)

static func _kiosk(x: float, zc: float, w: float, idx: int) -> void:
	var wood := _sb_get("wood")
	var metal := _db_get("steel")
	# 柜台
	_box(wood, x - 1.0, x, 0.0, 1.05, zc - w * 0.5, zc + w * 0.5)
	_box(metal, x - 1.06, x + 0.02, 1.05, 1.10, zc - w * 0.5 - 0.03, zc + w * 0.5 + 0.03)
	# 背柜 + 菜单灯箱
	_box(wood, x + 1.1, x + 1.5, 0.0, 2.6, zc - w * 0.5, zc + w * 0.5)
	var mg := _db_get("menu_glow")
	_box(mg, x + 1.06, x + 1.10, 1.95, 2.62, zc - w * 0.45, zc + w * 0.45)
	# 保温柜
	_box(metal, x - 0.95, x - 0.30, 1.10, 1.52, zc - 0.55, zc + 0.55)
	_box(_db_get("lamp_dim"), x - 0.92, x - 0.33, 1.50, 1.52, zc - 0.52, zc + 0.52, 4)
	# 收银机
	_box(_db_get("steel_d"), x - 0.55, x - 0.25, 1.10, 1.34, zc + w * 0.5 - 0.7, zc + w * 0.5 - 0.4)
	var nm := ["WOK", "NOODLES", "GRILL", "COFFEE"]
	_label(nm[idx], Vector3(x + 1.02, 2.28, zc), -PI * 0.5, 52, Color(0.14, 0.12, 0.09), 0.0058, FONT_SIGN)

# =====================================================================================
# 入口：南端玻璃门厅
# =====================================================================================

static func _build_entrance() -> void:
	var z := Z_S
	# 后墙（门厅外）
	_box(_sb_get("paint_a"), 33.0, 55.0, 0.0, SOFF_Y + 0.4, z - 0.3, z)
	# 玻璃幕 + 门
	var gb := _db_get("glass")
	_box(gb, 36.0, 52.0, 0.05, 3.10, z - 0.06, z - 0.04)
	var alu := _db_get("alu")
	var x := 36.0
	while x <= 52.0:
		_box(alu, x - 0.04, x + 0.04, 0.0, 3.14, z - 0.10, z - 0.02)
		x += 2.0
	_box(alu, 36.0, 52.0, 3.10, 3.18, z - 0.10, z - 0.02)
	# 门框（两樘双开门）
	for dx in [41.0, 47.0]:
		_box(alu, dx - 0.05, dx + 0.05, 0.0, 2.6, z - 0.12, z - 0.01)
	# 入口招牌
	_label("THE INFINITE MALL", Vector3(44.0, 3.46, z - 0.16), PI, 96,
		Color(0.11, 0.10, 0.09), 0.0062, FONT_SIGN)
	_label("LEVEL 33  ·  CONCOURSE", Vector3(44.0, 3.16, z - 0.16), PI, 34,
		Color(0.30, 0.29, 0.27), 0.0052, FONT_TEXT)

# =====================================================================================
# 导视牌
# =====================================================================================

static func _build_signage() -> void:
	# 中庭上方悬挂的主招牌（双面）
	_hang_sign(44.0, 3.12, 77.0, 9.0, 0.95, "THE INFINITE MALL", "LEVEL 1  ·  100 – 140")
	_hang_sign(44.0, 3.05, 58.0, 5.4, 0.62, "FOOD COURT  →", "ESCALATORS  ↑")
	_hang_sign(44.0, 3.02, 31.0, 5.0, 0.58, "←  WEST WING", "EXIT  ↓")
	# 墙面导视
	for zz in [70.0, 46.0, 18.0]:
		_wall_sign(X_W + 0.46, 1.95, zz, 1.9, 0.62, 1.0, "ESCALATORS  →")
	# 消防出口
	for zz in [64.0, 36.0, 12.0]:
		_box(_db_get("exit_green"), X_W + 0.44, X_W + 0.47, 2.35, 2.62, zz - 0.22, zz + 0.22)
		_box(_db_get("exit_green"), X_E - 0.47, X_E - 0.44, 2.35, 2.62, zz + 3.0 - 0.22, zz + 3.0 + 0.22)
	# 楼层平面图
	_floor_map(41.6, 1.55, 74.4)

static func _hang_sign(x: float, y: float, z: float, w: float, h: float,
		line1: String, line2: String) -> void:
	var metal := _db_get("steel_d")
	var panel := _db_get("sign_glow")
	_box(metal, x - w * 0.5, x + w * 0.5, y - h * 0.5, y + h * 0.5, z - 0.07, z + 0.07)
	_box(panel, x - w * 0.5 + 0.05, x + w * 0.5 - 0.05, y - h * 0.5 + 0.05,
		y + h * 0.5 - 0.05, z - 0.075, z + 0.075)
	# 吊杆
	for dx in [-w * 0.32, w * 0.32]:
		_box(metal, x + dx - 0.02, x + dx + 0.02, y + h * 0.5, SOFF_Y, z - 0.02, z + 0.02)
	# 两面文字
	var px := int(clampf(h * 92.0, 26.0, 96.0))
	_label(line1, Vector3(x, y + h * 0.12, z + 0.09), 0.0, px, Color(0.12, 0.11, 0.10), 0.0056, FONT_SIGN)
	_label(line1, Vector3(x, y + h * 0.12, z - 0.09), PI, px, Color(0.12, 0.11, 0.10), 0.0056, FONT_SIGN)
	if line2 != "":
		_label(line2, Vector3(x, y - h * 0.28, z + 0.09), 0.0, int(px * 0.42),
			Color(0.24, 0.23, 0.21), 0.0056, FONT_TEXT)
		_label(line2, Vector3(x, y - h * 0.28, z - 0.09), PI, int(px * 0.42),
			Color(0.24, 0.23, 0.21), 0.0056, FONT_TEXT)

static func _wall_sign(x: float, y: float, z: float, w: float, h: float, out: float,
		text: String) -> void:
	_box(_db_get("steel_d"), x, x + out * 0.05, y - h * 0.5, y + h * 0.5, z - w * 0.5, z + w * 0.5)
	_box(_db_get("sign_glow"), x + out * 0.05, x + out * 0.075, y - h * 0.5 + 0.04,
		y + h * 0.5 - 0.04, z - w * 0.5 + 0.04, z + w * 0.5 - 0.04)
	_label(text, Vector3(x + out * 0.09, y, z), PI * 0.5 * out, 44,
		Color(0.13, 0.12, 0.11), 0.0056, FONT_SIGN)

static func _floor_map(x: float, y: float, z: float) -> void:
	_box(_db_get("steel_d"), x, x + 0.06, y - 0.95, y + 0.95, z - 1.3, z + 1.3)
	_box(_db_get("sign_glow"), x + 0.06, x + 0.09, y - 0.90, y + 0.90, z - 1.25, z + 1.25)
	_label("YOU ARE HERE", Vector3(x + 0.11, y + 0.62, z), PI * 0.5, 30,
		Color(0.55, 0.12, 0.10), 0.0055, FONT_TEXT)
	_label("LEVEL 1", Vector3(x + 0.11, y - 0.72, z), PI * 0.5, 30,
		Color(0.18, 0.17, 0.15), 0.0055, FONT_SIGN)

# =====================================================================================
# 道具：长凳 / 花池 / 垃圾桶 / 消防 / 施工围挡
# =====================================================================================

static func _build_props() -> void:
	# 中庭花池（原图里那组枯死的棕榈）
	for i in range(6):
		var zz: float = 72.0 - float(i) * 11.0
		if zz < 8.0:
			break
		var xc: float = 44.0 + (2.6 if i % 2 == 0 else -2.6)
		if absf(zz - 46.0) < 8.0:
			continue     # 让开扶梯
		_planter(xc, zz, _decay(zz))

	# 长凳
	for i in range(7):
		var zz: float = 80.0 - float(i) * 9.5
		_add("prop_bench_wood", 37.4, 0.0, zz, PI * 0.5, true)
		if _decay(zz) < 0.55:
			_add("prop_bench_wood", 50.6, 0.0, zz + 3.0, PI * 0.5, true)

	# 垃圾桶 / 消防器材
	for i in range(8):
		var zz: float = 82.0 - float(i) * 10.0
		_add("trashcan", 36.0, 0.0, zz, _rf(0.0, TAU), true)
		if i % 2 == 0:
			_add("trashcan", 52.0, 0.0, zz - 2.0, _rf(0.0, TAU), true)
	for i in range(5):
		var zz: float = 78.0 - float(i) * 15.0
		_add("extinguisher", 35.35, 0.0, zz, PI * 0.5, false)
		_add("hydrant", 52.65, 0.0, zz + 2.0, -PI * 0.5, false)

	# 施工围挡 + 交通锥（C 段开始出现）
	for i in range(10):
		var zz: float = 44.0 - float(i) * 2.0
		if zz < 4.0:
			break
		_add("barrier", 44.0 + _rf(-3.0, 3.0), 0.0, zz, _rf(-0.4, 0.4), true)
		if i % 2 == 0:
			_add("traffic_cone", 44.0 + _rf(-4.0, 4.0), 0.0, zz + 0.8, 0.0, false)

	# 散落的购物篮（手搓：筐体 + 提手）
	for i in range(18):
		var zz := _rf(4.0, 82.0)
		var xx := _rf(36.0, 52.0)
		if _rng.randf() < 0.35 + _decay(zz) * 0.4:
			_basket(xx, zz, _rf(0.0, TAU))

	# 纸箱 / 垃圾袋 / 湿滑牌
	for i in range(26):
		var zz := _rf(2.0, 84.0)
		var xx := _rf(35.6, 52.4)
		var d := _decay(zz)
		var r := _rng.randf()
		if r < 0.45:
			_add("prop_box_cardboard", xx, 0.0, zz, _rf(0.0, TAU), false, _rf(0.7, 1.25))
		elif r < 0.72:
			_add("trashbag", xx, 0.0, zz, _rf(0.0, TAU), false, _rf(0.8, 1.2))
		elif d > 0.4 and r < 0.86:
			_add("wet_floor_sign", xx, 0.0, zz, _rf(0.0, TAU), false)

static func _planter(xc: float, zc: float, dc: float) -> void:
	var stone := _sb_get("conc_wall")
	# 方形花池：外框 + 内胆 + 土
	_box(stone, xc - 1.5, xc + 1.5, 0.0, 0.62, zc - 1.5, zc + 1.5)
	_box(_db_get("subfloor"), xc - 1.36, xc + 1.36, 0.62, 0.66, zc - 1.36, zc + 1.36, 4)
	_box(stone, xc - 1.5, xc + 1.5, 0.62, 0.70, zc - 1.5, zc + 1.5, 13)
	# 枯死的棕榈：多段收分的树干 + 下垂的叶片
	var trunk := _db_get("wood_d")
	var h := 2.6 if dc < 0.5 else 1.9
	var seg := 7
	for i in range(seg):
		var t := float(i) / float(seg)
		var y0 := 0.66 + t * h
		var r := lerpf(0.16, 0.085, t)
		var off := sin(t * 2.4) * 0.22
		_box(trunk, xc - r + off, xc + r + off, y0, y0 + h / float(seg) + 0.01, zc - r, zc + r)
	if dc < 0.72:
		# 叶冠：几片长条薄板向外下垂
		var leaf := _db_get("goods3")
		for i in range(9):
			var a := TAU * float(i) / 9.0 + 0.4
			var lx := xc + cos(a) * 0.55
			var lz := zc + sin(a) * 0.55
			var b := Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, -0.55)
			_obox(leaf, Vector3(lx, 0.66 + h - 0.1, lz), Vector3(0.10, 0.03, 1.25), b)
	# 池边的碎土
	var dirt := _db_get("subfloor")
	for i in range(6):
		var a := _rf(0.0, TAU)
		_box(dirt, xc + cos(a) * 1.7, xc + cos(a) * 1.7 + 0.2, 0.0, 0.05,
			zc + sin(a) * 1.7, zc + sin(a) * 1.7 + 0.2, 4)

static func _basket(x: float, z: float, yaw: float) -> void:
	var b := _db_get("goods1")
	var c := Vector3(x, 0.0, z)
	var s := 0.48
	var basis := Basis(Vector3.UP, yaw)
	var p := [
		c + basis * Vector3(-s, 0.0, -s * 0.7), c + basis * Vector3(s, 0.0, -s * 0.7),
		c + basis * Vector3(s, 0.0, s * 0.7), c + basis * Vector3(-s, 0.0, s * 0.7),
	]
	for i in range(4):
		var a: Vector3 = p[i]
		var b2: Vector3 = p[(i + 1) % 4]
		b.quad(Vector3(a.x, 0.02, a.z), Vector3(b2.x, 0.02, b2.z),
			Vector3(b2.x, 0.30, b2.z), Vector3(a.x, 0.30, a.z), Vector3.UP)
	# 提手
	_box(b, x - 0.02, x + 0.02, 0.30, 0.40, z - 0.02, z + 0.02)

# =====================================================================================
# 腐蚀：霉斑 / 墙纸剥落 / 裂缝 / 草 / 天花板破洞 / 苔
# =====================================================================================

static func _build_decay() -> void:
	# ---- 墙面霉斑与污渍：沿街两侧连续铺，密度随腐蚀递增 ----
	var z := Z_N + 1.0
	while z < Z_S - 1.0:
		var dc := _decay(z)
		if dc > 0.12:
			var p := clampf((dc - 0.10) * 1.25, 0.0, 0.95)
			for side in [-1, 1]:
				var fx: float = X_W if side < 0 else X_E
				var out: float = 1.0 if side < 0 else -1.0
				if _rng.randf() < p:
					_wall_blob(fx + out * 0.012, _rf(0.35, 2.6), z, _rf(0.8, 2.6), _rf(0.8, 2.2),
						out, "mold" if _rng.randf() < 0.6 else "mold2")
				if _rng.randf() < p * 0.7:
					_wall_blob(fx + out * 0.012, _rf(2.6, 3.6), z + _rf(-1.0, 1.0),
						_rf(0.6, 1.8), _rf(0.4, 1.2), out, "damp")
		z += 1.6

	# ---- 墙纸剥落：露出灰底，边缘不规则 ----
	z = Z_N + 2.0
	while z < Z_S - 2.0:
		var dc := _decay(z)
		if dc > 0.48:
			var p := clampf((dc - 0.46) * 1.5, 0.0, 0.85)
			for side in [-1, 1]:
				var fx: float = X_W if side < 0 else X_E
				var out: float = 1.0 if side < 0 else -1.0
				if _rng.randf() < p:
					_peel_patch(fx + out * 0.008, _rf(1.4, 3.2), z, _rf(0.9, 2.4), _rf(1.0, 2.4), out)
		z += 2.2

	# ---- 天花板水渍（A/B 段就有，作为"这里漏过水"的伏笔） ----
	z = 8.0
	while z < Z_S - 4.0:
		var dc := _decay(z)
		if _rng.randf() < 0.30 + dc * 0.5:
			var x := _rf(X_W + 0.8, X_E - 0.8)
			_ceil_stain(x, SOFF_Y - 0.005, z, _rf(1.2, 3.0))
		z += 5.0

	# ---- 裂缝 + 草：C 段开始从砖缝里冒出来，D 段长到 1.5 m ----
	z = Z_N + 0.8
	while z < 44.0:
		var dc := _decay(z)
		if dc > 0.44:
			var n := int(lerpf(0.0, 5.0, clampf((dc - 0.42) * 1.6, 0.0, 1.0)))
			for i in range(n):
				var x := _rf(X_W + 0.6, X_E - 0.6)
				var zz := z + _rf(-1.0, 1.0)
				var s := lerpf(0.7, 1.0, clampf((dc - 0.5) * 2.0, 0.0, 1.0))
				_grass_clump(x, zz, s)
		z += 2.0

	# ---- 天花板垂苔（D 段） ----
	z = Z_N + 1.0
	while z < 24.0:
		if _rng.randf() < 0.55:
			var x := _rf(X_GW + 0.5, X_GE - 0.5)
			_moss_hang(x, ROOF_Y - 0.1, z, _rf(0.6, 1.8))
		if _rng.randf() < 0.6:
			var x2 := _rf(X_W + 0.5, X_E - 0.5)
			_moss_hang(x2, SOFF_Y - 0.02, z, _rf(0.4, 1.1))
		z += 2.4

	# ---- 墙被炸开：D 段的大破洞，露出管道和钢筋 ----
	for zz in [7.5, 12.0, 16.5, 19.5]:
		_wall_breach(X_W, zz, 1.0, 2.0)
		_wall_breach(X_E, zz + 1.2, -1.0, 1.8)

	# ---- 地面裂缝（细长暗线） ----
	z = 6.0
	while z < 46.0:
		if _rng.randf() < 0.4:
			var x0 := _rf(X_W + 1.0, X_E - 1.0)
			var zz := z
			var b := _db_get("subfloor")
			var seg := 4
			for i in range(seg):
				var dx := _rf(-0.5, 0.5)
				var dz := _rf(0.5, 1.1)
				_box(b, x0 + dx - 0.03, x0 + dx + 0.03, -0.002, 0.004, zz, zz + dz, 4)
				zz += dz
		z += 3.0

static func _wall_blob(x: float, y: float, z: float, w: float, h: float, out: float,
		key: String) -> void:
	# 面向 ±X 的墙：用 u=z, v=y 贴图
	var n := Vector3(out, 0, 0)
	var zb := _db_get(key)
	var d: DBuf = _dec_buf(key)
	d.add_quad(
		Vector3(x, y - h * 0.5, z + w * 0.5),
		Vector3(x, y - h * 0.5, z - w * 0.5),
		Vector3(x, y + h * 0.5, z - w * 0.5),
		Vector3(x, y + h * 0.5, z + w * 0.5), n)

static func _ceil_stain(x: float, y: float, z: float, s: float) -> void:
	var d: DBuf = _dec_buf("stain")
	d.add_quad(
		Vector3(x - s * 0.5, y, z + s * 0.5),
		Vector3(x + s * 0.5, y, z + s * 0.5),
		Vector3(x + s * 0.5, y, z - s * 0.5),
		Vector3(x - s * 0.5, y, z - s * 0.5), Vector3.DOWN)

## 墙纸剥落：不规则多边形（扇形三角），露出下面的灰泥。
static func _peel_patch(x: float, y: float, z: float, w: float, h: float, out: float) -> void:
	var b := _db_get("plaster_raw")
	var n := Vector3(out, 0, 0)
	var c := Vector3(x, y, z)
	var pts: Array = []
	var k := 11
	for i in range(k):
		var a := TAU * float(i) / float(k)
		var r := 0.72 + _rng.randf() * 0.45
		pts.append(Vector3(0.0, sin(a) * h * 0.5 * r, cos(a) * w * 0.5 * r))
	for i in range(k):
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[(i + 1) % k]
		# 从 +X 侧看顺时针
		b.triangle(c + Vector3(0, p0.y, p0.z), c + Vector3(0, p0.y * 0.0, p0.z * 0.0) + Vector3(0, 0, 0),
			c + Vector3(0, p1.y, p1.z), n)
	# 上面那圈三角形有一半退化了，这里补一层薄板保证有实体
	_box(b, x - 0.004 * out, x + 0.004 * out, y - h * 0.34, y + h * 0.34,
		z - w * 0.34, z + w * 0.34)

static func _grass_clump(x: float, z: float, s: float) -> void:
	# 真模型优先
	if ModelsDB.has("blend_grass") and _rng.randf() < 0.6:
		_add("blend_grass", x, 0.0, z, _rf(0.0, TAU), false, 3.2 * s)
		return
	# 兜底：几片细长薄板，带倾斜
	var b := _db_get("goods3")
	for i in range(5):
		var a := _rf(0.0, TAU)
		var h := _rf(0.45, 1.15) * s
		var bx := x + cos(a) * _rf(0.0, 0.14)
		var bz := z + sin(a) * _rf(0.0, 0.14)
		var basis := Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, _rf(-0.22, 0.22))
		_obox(b, Vector3(bx, h * 0.5, bz), Vector3(0.035, h, 0.012), basis)

static func _moss_hang(x: float, y: float, z: float, h: float) -> void:
	var b := _db_get("mold")
	var n := 3
	for i in range(n):
		var w := _rf(0.25, 0.7)
		var zz := z + _rf(-0.5, 0.5)
		var xx := x + _rf(-0.4, 0.4)
		var hh := h * _rf(0.55, 1.0)
		_box(b, xx - w * 0.5, xx + w * 0.5, y - hh, y, zz - 0.02, zz + 0.02)

## 墙上的破洞：先打一块黑洞，再塞管道和钢筋。
static func _wall_breach(fx: float, z: float, out: float, h: float) -> void:
	var b := _db_get("conc_dark")
	var y0 := 0.4
	var y1 := y0 + h
	var w := _rf(1.6, 3.0)
	# 洞：贴在墙面上的一块近黑面
	_box(b, fx - out * 0.02, fx + out * 0.06, y0, y1, z - w * 0.5, z + w * 0.5)
	# 破损边缘：几块不规则的混凝土
	var eb := _db_get("conc_wall")
	for i in range(7):
		var a := TAU * float(i) / 7.0
		var ex := fx + out * 0.04
		var ey := (y0 + y1) * 0.5 + sin(a) * h * 0.62
		var ez := z + cos(a) * w * 0.62
		_box(eb, ex - 0.10, ex + 0.10, ey - 0.16, ey + 0.16, ez - 0.18, ez + 0.18)
	# 露出的立管
	var pb := _db_get("steel_d")
	for i in range(3):
		var px := fx + out * 0.16
		var pz := z - w * 0.3 + float(i) * w * 0.3
		_box(pb, px - 0.06, px + 0.06, 0.0, y1 + 0.3, pz - 0.06, pz + 0.06)
	# 钢筋
	var rb := _db_get("steel")
	for i in range(6):
		var ry := y0 + _rf(0.1, h)
		var rz := z - w * 0.4 + _rf(0.0, w * 0.8)
		_box(rb, fx + out * 0.05, fx + out * 0.05 + 0.03, ry, ry + 0.03, rz, rz + _rf(0.3, 0.8))

# =====================================================================================
# 水
# =====================================================================================

static func _build_water() -> void:
	# B 段：零散薄水洼
	var i := 0
	while i < 26:
		var z := _rf(43.0, 66.0)
		var x := _rf(X_W + 1.0, X_E - 1.0)
		var w := _rf(1.4, 4.2)
		var d := _rf(1.2, 3.4)
		if _decay(z) > 0.20:
			var wb := _db_get("water_b")
			_box(wb, x - w * 0.5, x + w * 0.5, 0.006, 0.022, z - d * 0.5, z + d * 0.5, 4)
		i += 1

	# C 段：连成一片，脚踝深
	_box(_db_get("water_c"), X_W + 0.1, X_E - 0.1, 0.0, 0.155, 22.0, 43.2, 4)
	# D 段：膝盖深
	_box(_db_get("water_d"), X_W + 0.1, X_E - 0.1, 0.0, 0.47, Z_N + 0.2, 22.0, 4)

	# 墙脚水线（深色污带），让"水位"读得出来
	var z2 := 22.0
	while z2 < 43.2:
		_wall_scum(z2, 0.155, 0.22)
		z2 += 3.0
	z2 = Z_N + 0.4
	while z2 < 22.0:
		_wall_scum(z2, 0.47, 0.30)
		z2 += 3.0

static func _wall_scum(z: float, lvl: float, h: float) -> void:
	var d: DBuf = _dec_buf("damp")
	d.add_quad(Vector3(X_W + 0.01, lvl, z + 1.6), Vector3(X_W + 0.01, lvl, z - 1.6),
		Vector3(X_W + 0.01, lvl + h, z - 1.6), Vector3(X_W + 0.01, lvl + h, z + 1.6),
		Vector3(1, 0, 0))
	d.add_quad(Vector3(X_E - 0.01, lvl, z - 1.6), Vector3(X_E - 0.01, lvl, z + 1.6),
		Vector3(X_E - 0.01, lvl + h, z + 1.6), Vector3(X_E - 0.01, lvl + h, z - 1.6),
		Vector3(-1, 0, 0))

# =====================================================================================
# 灯光
# =====================================================================================

static func _lamp(pos: Vector3, col: Color, energy: float, rng_m: float, flick := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng_m
	l.omni_attenuation = 1.05
	l.position = pos
	l.shadow_enabled = false
	_lv.add_child(l)
	_lv.light_pts.append(pos)
	if flick:
		_lv.flickers.append({"l": l, "base": energy, "seed": _rf(0.0, 100.0)})
	return l

static func _build_lights() -> void:
	var n := 0
	# 每个开间一对吊顶灯盘（两侧吊顶中心），能量随腐蚀衰减
	for i in range(NBAY):
		var bz := _bay_z(i)
		var zz := (bz.x + bz.y) * 0.5
		var dc := _decay(zz)
		# 灯盘自发光面（贴在天花下）
		var key := "lamp_cool"
		if dc > 0.78:
			key = "lamp_dead"
		elif dc > 0.52:
			key = "lamp_sick"
		elif dc > 0.28:
			key = "lamp_dim"
		for side in [-1, 1]:
			var x: float = 37.1 if side < 0 else 50.9
			# 灯盘外壳 + 发光面
			_box(_db_get("alu"), x - 0.62, x + 0.62, SOFF_Y - 0.10, SOFF_Y, zz - 0.31, zz + 0.31)
			_box(_db_get(key), x - 0.56, x + 0.56, SOFF_Y - 0.115, SOFF_Y - 0.095,
				zz - 0.25, zz + 0.25, 4)
			# 真实光源：A/B 段亮，C 段半数，D 段几乎全灭
			var on := 1.0
			if dc > 0.74:
				on = 0.0 if _rng.randf() < 0.72 else 0.34
			elif dc > 0.50:
				on = 0.0 if _rng.randf() < 0.42 else 0.55
			elif dc > 0.26:
				on = 0.0 if _rng.randf() < 0.14 else 0.82
			if on > 0.0:
				var col := Color(0.92, 0.96, 1.00).lerp(Color(0.72, 0.86, 0.66),
					clampf((dc - 0.35) * 1.5, 0.0, 1.0))
				var e := lerpf(2.10, 0.55, dc) * on
				var fl := dc > 0.44 and _rng.randf() < 0.55
				_lamp(Vector3(x, SOFF_Y - 0.20, zz), col, e, lerpf(17.0, 11.0, dc), fl)
				n += 1

	# 天窗下的冷光补光（只在前半段，让中庭有从上往下的亮度）
	for i in range(4):
		var zz := 78.0 - float(i) * 16.0
		if zz < 18.0:
			break
		var e := 0.55 * (1.0 - _decay(zz) * 0.7)
		_lamp(Vector3(44.0, 6.4, zz), Color(0.74, 0.82, 0.86), e, 22.0, false)
		n += 1

	# 美食广场
	for i in range(2):
		_lamp(Vector3(58.0 + float(i) * 5.0, 3.9, 34.0), Color(1.0, 0.90, 0.74), 1.35, 14.0, false)
		n += 1

	# 深处：远处偶尔闪一下的那几盏
	_lamp(Vector3(44.0, 3.2, 9.0), Color(0.66, 0.84, 0.62), 0.55, 16.0, true)
	_lamp(Vector3(44.0, 3.2, 15.5), Color(0.66, 0.84, 0.62), 0.32, 12.0, true)
	n += 2

	# 扶梯口
	_lamp(Vector3(44.0, 4.6, 47.0), Color(0.86, 0.93, 0.98), 1.1, 13.0, true)
	n += 1

	print("[L33] lights=%d" % n)

# =====================================================================================
# 贴片网格（带 0..1 UV，单独合成）
# =====================================================================================

class DBuf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()

	## a b c d 从法线侧看顺时针
	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, nn: Vector3) -> void:
		v.append(a); v.append(b); v.append(c)
		v.append(a); v.append(c); v.append(d)
		for i in range(6):
			n.append(nn)
		uv.append(Vector2(0, 1)); uv.append(Vector2(1, 1)); uv.append(Vector2(1, 0))
		uv.append(Vector2(0, 1)); uv.append(Vector2(1, 0)); uv.append(Vector2(0, 0))

static func _dec_buf(key: String) -> DBuf:
	if _dec.has(key):
		return _dec[key] as DBuf
	var d := DBuf.new()
	_dec[key] = d
	return d

static func _commit_decals() -> void:
	for key in _dec.keys():
		var d: DBuf = _dec[key]
		if d.v.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = d.v
		arr[Mesh.ARRAY_NORMAL] = d.n
		arr[Mesh.ARRAY_TEX_UV] = d.uv
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m: Material = _mats.get(key, null)
		if m == null:
			continue
		am.surface_set_material(0, m)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lv.add_child(mi)
		_mesh_n += 1

# =====================================================================================
# 可行走点
# =====================================================================================

static func _fill_walk() -> void:
	var z := Z_N + 1.2
	while z < Z_S - 1.0:
		var x := X_W + 1.2
		while x < X_E - 1.0:
			_lv.walk_pts.append(Vector3(x, 0.0, z))
			x += 2.2
		z += 2.2
	# 店铺内部（开着的店）
	for side in [-1, 1]:
		for i in range(NBAY):
			var bz := _bay_z(i)
			if side > 0 and (i == 4 or i == 5):
				continue
			var bx: float = X_BW if side < 0 else X_BE
			var fx: float = X_W if side < 0 else X_E
			for k in range(3):
				var px: float = lerpf(bx + 2.0, fx - 2.0, float(k) / 2.0)
				_lv.walk_pts.append(Vector3(px, 0.03, (bz.x + bz.y) * 0.5))
	# 美食广场
	for i in range(5):
		for j in range(3):
			_lv.walk_pts.append(Vector3(55.0 + float(j) * 3.0, 0.02, 28.0 + float(i) * 3.2))
