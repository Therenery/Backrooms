extends RefCounted
## Level 388 - "The Harvest Project"
##
## 原页要点（backrooms-wiki.wikidot.com/level-388）：
##   · 极暗的红枫林，土壤含重铬酸钾与氯化铝，只长日本枫与红枫，没有任何绿色植被。
##   · 白天天空米黄、气温约 35°C；夜里暗红、约 -15°C。浓雾。
##   · B.N.T.G. 在林中建有原木聚落，实体 Species-388 以枫叶为食。
##   · 出口是带门的白色立方体，通向 Level 4。
##
## 画面目标（对照参考图）：
##   近景是踩实的土路和厚落叶，两侧粗壮发黑的枫树干做取景框；
##   中景是一片落叶空地，两栋原木小屋和一道塌陷的木栅栏；
##   远景的树干逐层融进米黄色雾里，树冠在头顶连成猩红色的天棚。

const W: int = 26
const H: int = 26
const CELL: float = 5.2
const TW: float = 135.2

## 聚落空地：中心与半径。空地内地表被压平，小屋不会悬空。
const VILLAGE := Vector2(67.6, 70.0)
const CLEAR_R := 13.5
## 出生点：林间小路上，朝 -Z 正对聚落。
const SPAWN := Vector2(67.6, 99.0)

## 主路折线（世界 XZ）。从地图南端蜿蜒穿过空地。
const PATH: Array = [
	Vector2(72.0, 118.0), Vector2(66.0, 107.0), Vector2(69.5, 98.0),
	Vector2(65.0, 88.0), Vector2(67.2, 80.0), Vector2(67.6, 71.0),
]

# =====================================================================================
# 入口
# =====================================================================================

static func build(lv) -> void:
	lv._init_grid_open()
	lv.def["no_ceil"] = true

	_tune_env(lv)
	var M: Dictionary = _mats(lv)
	var ctx: Dictionary = {
		"wood": _B(M["bark"]),
		"blob_a": _B(M["fol_a"]),
		"blob_b": _B(M["fol_b"]),
		"card_a": _B(M["card_a"]),
		"card_b": _B(M["card_b"]),
		"lit_a": _B(M["lit_a"]),
		"lit_b": _B(M["lit_b"]),
		"single": _B(M["single"]),
		"log": _B(M["log"]),
		"plank": _B(M["plank"]),
		"roof": _B(M["roof"]),
		"stone": _B(M["stone"]),
		"cloth": _B(M["cloth"]),
		"shaft": _B(M["shaft"]),
		"white": _B(M["white"]),
		"frame": _B(M["frame"]),
		"glow": _B(M["glow"]),
	}

	var blocked: Dictionary = {}

	_ground(lv, M, ctx)
	pass  #_path(lv, M)
	var trees: int = 0  #_forest(lv, M, ctx)
	pass  #_village(lv, ctx, blocked)
	pass  #_exit_cube(lv, ctx)
	#_shafts(lv, ctx, lv.get_node_or_null("SunLight"))
	pass  #_litter(lv, ctx, blocked)
	_flush(lv, ctx, M)

	# 可行走点：每格中心，绕开小屋占地。
	var j: int = 1
	while j <= H - 2:
		var i: int = 1
		while i <= W - 2:
			if not blocked.has(j * W + i):
				var c: Vector3 = lv._cell(i, j)
				lv.walk_pts.append(Vector3(c.x, _h(c.x, c.z) + 0.05, c.z))
			i += 1
		j += 1

	var sy: float = _h(SPAWN.x, SPAWN.y)
	lv.spawn_cell = Vector3(SPAWN.x, sy, SPAWN.y)
	lv.player_spawn = Vector3(SPAWN.x, sy + 0.2, SPAWN.y)
	lv.spawn_yaw = 0.0

	var _pi: int = 0
	for _ch in lv.get_children():
		if _ch is MeshInstance3D:
			var _ab: AABB = (_ch as MeshInstance3D).mesh.get_aabb()
			print("[PROBE] %d pos=%s size=%s" % [_pi, _ab.position, _ab.size])
			_pi += 1

	print("[L388] trees=%d walk=%d meshes=%d" % [trees, lv.walk_pts.size(), int(ctx.get("meshes", 0))])

# =====================================================================================
# 环境：米黄雾霾天光 + 低角度暖阳
# =====================================================================================

static func _tune_env(lv) -> void:
	var env: Environment = lv.env
	if env == null:
		return
	var fog := Color(0.70, 0.60, 0.43)
	env.fog_enabled = true
	env.fog_light_color = fog
	env.fog_density = 0.027
	env.fog_aerial_perspective = 0.65
	env.fog_sky_affect = 0.55
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.88, 0.76, 0.57)
	env.ambient_light_energy = 0.95
	env.tonemap_exposure = 1.02
	env.adjustment_saturation = 0.98
	env.adjustment_contrast = 1.05
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.25

	if env.sky != null:
		var sm := env.sky.sky_material as ProceduralSkyMaterial
		if sm != null:
			sm.sky_top_color = Color(0.52, 0.47, 0.37)
			sm.sky_horizon_color = Color(0.90, 0.82, 0.65)
			sm.ground_horizon_color = fog
			sm.ground_bottom_color = Color(0.24, 0.15, 0.10)
			sm.sky_energy_multiplier = 1.0
			sm.sky_cover_modulate = Color(1.0, 0.96, 0.86)

	var sun := lv.get_node_or_null("SunLight") as DirectionalLight3D
	if sun != null:
		# 光从正前方偏左压下来：逆光看树冠，叶缘透亮，树干成剪影。
		sun.rotation_degrees = Vector3(-40.0, 202.0, 0.0)
		sun.light_energy = 1.15
		sun.light_color = Color(1.0, 0.90, 0.72)
		sun.shadow_enabled = true
		sun.shadow_bias = 0.05
		sun.shadow_normal_bias = 1.6
		sun.directional_shadow_max_distance = 70.0

# =====================================================================================
# 材质
# =====================================================================================

static func _mats(lv) -> Dictionary:
	var d: Dictionary = {}
	d["soil"] = lv._pbr("asphalt_04", 3.4, Color(0.30, 0.15, 0.11), {"roughness": 1.0})
	d["path"] = lv._pbr("asphalt_04", 2.2, Color(0.40, 0.21, 0.15), {"roughness": 1.0})
	d["bark"] = _bark_mat()
	d["fol_a"] = _fol_mat(388101, Color(0.30, 0.045, 0.035), 0.85)
	d["fol_b"] = _fol_mat(388207, Color(0.42, 0.075, 0.040), 0.85)
	d["card_a"] = _card_mat(_cluster_tex(388311, Color(0.46, 0.055, 0.045), Color(0.62, 0.14, 0.05)))
	d["card_b"] = _card_mat(_cluster_tex(388419, Color(0.36, 0.040, 0.035), Color(0.70, 0.22, 0.07)))
	d["lit_a"] = _card_mat(_cluster_tex(388523, Color(0.34, 0.055, 0.040), Color(0.50, 0.13, 0.05)))
	d["lit_b"] = _card_mat(_cluster_tex(388631, Color(0.27, 0.040, 0.030), Color(0.44, 0.11, 0.045)))
	d["single"] = _card_mat(_atlas_tex())
	d["log"] = lv._pbr("oak_wood_planks", 1.15, Color(0.40, 0.29, 0.21), {"normal_scale": 1.0})
	d["plank"] = lv._pbr("oak_wood_planks", 1.5, Color(0.33, 0.24, 0.17), {"normal_scale": 1.0})
	d["roof"] = lv._pbr("metal_grate_rusty", 1.1, Color(0.26, 0.23, 0.20), {"normal_scale": 1.2})
	d["stone"] = lv._pbr("concrete_slab_wall_02", 1.1, Color(0.28, 0.25, 0.22), {"normal_scale": 1.0})
	d["cloth"] = lv._pbr("hessian_380", 0.7, Color(0.52, 0.14, 0.09))
	d["white"] = lv._pbr("beige_wall_001", 2.0, Color(0.90, 0.89, 0.85))
	d["frame"] = lv._pbr("metal_plate", 1.0, Color(0.42, 0.44, 0.46))
	d["glow"] = lv._pbr("beige_wall_001", 1.0, Color(0.98, 0.96, 0.90),
			{"emission": Color(1.0, 0.96, 0.86), "emission_energy": 1.4})

	var shaft := StandardMaterial3D.new()
	shaft.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shaft.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shaft.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	shaft.cull_mode = BaseMaterial3D.CULL_DISABLED
	shaft.disable_receive_shadows = true
	shaft.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	shaft.albedo_color = Color(0.62, 0.48, 0.27, 0.20)
	d["shaft"] = shaft
	return d

static func _B(mat: Material) -> Geom.Builder:
	var b: Geom.Builder = Geom.Builder.new()
	b.mat = mat
	b.use_col = false
	b.vert_hash = 0.0
	return b

static func _card_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(1, 1, 1)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.38
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.roughness = 0.94
	m.metallic = 0.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.backlight_enabled = true
	m.backlight = Color(0.55, 0.10, 0.04)
	m.emission_enabled = true
	m.emission = Color(0.26, 0.035, 0.02)
	m.emission_energy_multiplier = 0.35
	return m

static func _fol_mat(seed_v: int, base: Color, tile: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _foliage_tex(seed_v, base)
	m.albedo_color = Color(1, 1, 1)
	m.roughness = 0.95
	m.metallic = 0.0
	m.uv1_scale = Vector3(1.0 / tile, 1.0 / tile, 1.0 / tile)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.backlight_enabled = true
	m.backlight = Color(0.40, 0.08, 0.04)
	m.emission_enabled = true
	m.emission = Color(0.16, 0.02, 0.012)
	m.emission_energy_multiplier = 0.3
	return m

# =====================================================================================
# 程序化贴图：树皮 / 叶团 / 单叶图集
# =====================================================================================

## 树皮：竖向沟壑 + 横向裂纹。整张图沿 V 方向（世界 Y）连续，绕树一周不接缝。
static func _bark_mat() -> StandardMaterial3D:
	var S := 256
	var hgt := PackedFloat32Array()
	hgt.resize(S * S)
	var rng := RandomNumberGenerator.new()
	rng.seed = 388_900
	var cols := PackedFloat32Array()
	cols.resize(S)
	for x in range(S):
		var v := 0.0
		v += sin(float(x) * 0.17) * 0.34
		v += sin(float(x) * 0.49 + 1.7) * 0.22
		v += sin(float(x) * 1.13 + 0.4) * 0.13
		v += rng.randf_range(-0.16, 0.16)
		cols[x] = v
	for y in range(S):
		var fy := float(y)
		for x in range(S):
			var wob := sin(fy * 0.017 + float(x) * 0.006) * 2.6
			var xi: int = posmod(int(round(float(x) + wob)), S)
			var h: float = 0.5 + cols[xi] * 0.5
			# 横向的浅裂纹
			var crack := sin(fy * 0.41 + cols[xi] * 2.0)
			if crack > 0.93:
				h *= 0.55
			h += sin(fy * 0.07 + float(xi) * 0.9) * 0.05
			hgt[y * S + x] = clampf(h, 0.0, 1.0)

	var img := Image.create(S, S, true, Image.FORMAT_RGB8)
	var nrm := Image.create(S, S, true, Image.FORMAT_RGB8)
	for y in range(S):
		for x in range(S):
			var h: float = hgt[y * S + x]
			var tone: float = 0.16 + 0.62 * h
			var col := Color(0.185, 0.150, 0.118) * tone
			# 沟底偏红褐，脊部偏灰
			col = col.lerp(Color(0.26, 0.17, 0.12) * tone, 1.0 - h)
			img.set_pixel(x, y, col)
			var hl: float = hgt[y * S + posmod(x - 1, S)]
			var hr: float = hgt[y * S + posmod(x + 1, S)]
			var hu: float = hgt[posmod(y - 1, S) * S + x]
			var hd: float = hgt[posmod(y + 1, S) * S + x]
			var n := Vector3((hl - hr) * 3.4, (hu - hd) * 3.4, 1.0).normalized()
			nrm.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	img.generate_mipmaps()
	nrm.generate_mipmaps()

	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(nrm)
	m.normal_scale = 1.5
	m.roughness = 0.96
	m.metallic = 0.0
	m.uv1_scale = Vector3(1.0 / 1.35, 1.0 / 1.35, 1.0 / 1.35)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## 树冠用的不透明叶团贴图：底色极暗，上面撒满大小不一的叶片。
static func _foliage_tex(seed_v: int, base: Color) -> ImageTexture:
	var S := 256
	var img := Image.create(S, S, true, Image.FORMAT_RGB8)
	img.fill(base.darkened(0.45))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var i: int = 0
	while i < 190:
		var cx := rng.randf() * float(S)
		var cy := rng.randf() * float(S)
		var half := rng.randf_range(6.0, 15.0)
		var rot := rng.randf() * TAU
		var col: Color = base.lerp(Color(0.72, 0.20, 0.06), rng.randf() * rng.randf())
		col = col * rng.randf_range(0.55, 1.35)
		_draw_leaf(img, cx, cy, half, rot, col, false)
		i += 1
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## 树冠叶片卡：透明底 + 叶片簇。四周环绕绘制，平铺时没有接缝。
static func _cluster_tex(seed_v: int, base: Color, warm: Color) -> ImageTexture:
	var S := 256
	var img := Image.create(S, S, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var i: int = 0
	while i < 165:
		var cx := rng.randf() * float(S)
		var cy := rng.randf() * float(S)
		var half := rng.randf_range(8.0, 19.0)
		var rot := rng.randf() * TAU
		var col: Color = base.lerp(warm, rng.randf() * rng.randf())
		col = col * rng.randf_range(0.6, 1.4)
		col.a = 1.0
		_draw_leaf(img, cx, cy, half, rot, col, true)
		i += 1
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## 单叶图集：2×2 四片叶子，铺地面碎叶用。
static func _atlas_tex() -> ImageTexture:
	var S := 256
	var img := Image.create(S, S, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 388_777
	var cells := [Vector2(64, 64), Vector2(192, 64), Vector2(64, 192), Vector2(192, 192)]
	var tints := [Color(0.44, 0.09, 0.05), Color(0.58, 0.17, 0.06),
			Color(0.34, 0.06, 0.04), Color(0.50, 0.13, 0.05)]
	var k: int = 0
	while k < 4:
		var c: Vector2 = cells[k]
		var col: Color = tints[k]
		_draw_leaf(img, c.x, c.y, 56.0, rng.randf() * TAU, col, false)
		k += 1
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## 五裂枫叶轮廓。half 是半宽像素，rot 是平面内旋转。
static func _draw_leaf(img: Image, cx: float, cy: float, half: float, rot: float,
		col: Color, wrap: bool) -> void:
	var S := img.get_width()
	var ca := cos(rot)
	var sa := sin(rot)
	var passes: Array = [Vector2(0, 0)]
	if wrap:
		passes = [Vector2(0, 0), Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1),
				Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
	var p: int = 0
	while p < passes.size():
		var off: Vector2 = passes[p]
		var ox := cx + off.x * float(S)
		var oy := cy + off.y * float(S)
		var ext := half * 1.18
		var x0 := int(floor(ox - ext))
		var x1 := int(ceil(ox + ext))
		var y0 := int(floor(oy - ext))
		var y1 := int(ceil(oy + ext))
		if x1 >= 0 and y1 >= 0 and x0 < S and y0 < S:
			var py := maxi(y0, 0)
			while py < mini(y1, S):
				var px := maxi(x0, 0)
				while px < mini(x1, S):
					var dx := float(px) + 0.5 - ox
					var dy := float(py) + 0.5 - oy
					var lx := (dx * ca + dy * sa) / half
					var ly := (-dx * sa + dy * ca) / half
					var r2 := lx * lx + ly * ly
					if r2 <= 1.0:
						var th := atan2(ly, lx)
						var lobe: float = 0.54 + 0.46 * pow(absf(cos(2.5 * th)), 0.72)
						var notch := 1.0
						if ly > 0.30:
							notch = 0.55
						if sqrt(r2) <= lobe * notch:
							img.set_pixel(px, py, col)
					px += 1
				py += 1
		p += 1

# =====================================================================================
# 地形
# =====================================================================================

## 缓起伏 + 聚落空地压平。所有几何都从这里取高度，保证没有悬空和穿地。
static func _h(x: float, z: float) -> float:
	var v := sin(x * 0.038 + 0.9) * 0.62 + cos(z * 0.033 - 0.4) * 0.54
	v += sin((x - z) * 0.071 + 2.1) * 0.26
	v += sin(x * 0.19 + z * 0.13) * 0.075
	var d := Vector2(x - VILLAGE.x, z - VILLAGE.y).length()
	var t: float = smoothstep(CLEAR_R + 5.0, CLEAR_R - 3.0, d)
	return v * (1.0 - t)

static func _hn(x: float, z: float) -> Vector3:
	var e := 0.35
	var dx := (_h(x + e, z) - _h(x - e, z)) / (2.0 * e)
	var dz := (_h(x, z + e) - _h(x, z - e)) / (2.0 * e)
	return Vector3(-dx, 1.0, -dz).normalized()

static func _ground(lv, M: Dictionary, ctx: Dictionary) -> void:
	var n: int = 101
	var step: float = TW / float(n)
	var g: int = n + 1
	var hg := PackedFloat32Array()
	hg.resize(g * g)
	var ng := PackedVector3Array()
	ng.resize(g * g)
	var j: int = 0
	while j < g:
		var i: int = 0
		while i < g:
			hg[j * g + i] = _h(float(i) * step, float(j) * step)
			i += 1
		j += 1
	j = 0
	while j < g:
		var i: int = 0
		while i < g:
			var il: int = maxi(i - 1, 0)
			var ir: int = mini(i + 1, n)
			var jl: int = maxi(j - 1, 0)
			var jr: int = mini(j + 1, n)
			var dx: float = (hg[j * g + ir] - hg[j * g + il]) / (float(ir - il) * step)
			var dz: float = (hg[jr * g + i] - hg[jl * g + i]) / (float(jr - jl) * step)
			ng[j * g + i] = Vector3(-dx, 1.0, -dz).normalized()
			i += 1
		j += 1

	var bd: Geom.Builder = Geom.Builder.new()
	bd.mat = M["soil"]
	bd.use_col = false
	j = 0
	while j < n:
		var i: int = 0
		while i < n:
			var x0: float = float(i) * step
			var x1: float = float(i + 1) * step
			var z0: float = float(j) * step
			var z1: float = float(j + 1) * step
			var p00 := Vector3(x0, hg[j * g + i], z0)
			var p10 := Vector3(x1, hg[j * g + i + 1], z0)
			var p01 := Vector3(x0, hg[(j + 1) * g + i], z1)
			var p11 := Vector3(x1, hg[(j + 1) * g + i + 1], z1)
			bd.tri_n(p00, p10, p01, ng[j * g + i], ng[j * g + i + 1], ng[(j + 1) * g + i])
			bd.tri_n(p10, p11, p01, ng[j * g + i + 1], ng[(j + 1) * g + i + 1], ng[(j + 1) * g + i])
			i += 1
		j += 1
	_add(lv, bd, M["soil"], true, true, ctx)

## 踩实的土路：沿折线放样一条带子，边缘有起伏，中间被踩得更实。
static func _path(lv, M: Dictionary) -> void:
	var pts := PackedVector2Array()
	var k: int = 0
	while k < PATH.size() - 1:
		var a: Vector2 = PATH[k]
		var b: Vector2 = PATH[k + 1]
		var seg: int = maxi(int(a.distance_to(b) / 1.0), 1)
		var s: int = 0
		while s < seg:
			pts.append(a.lerp(b, float(s) / float(seg)))
			s += 1
		k += 1
	pts.append(PATH[PATH.size() - 1])

	var rng: RandomNumberGenerator = lv.rng
	var bd: Geom.Builder = Geom.Builder.new()
	bd.mat = M["path"]
	bd.use_col = false
	bd.want_tangents = true

	var left := PackedVector3Array()
	var right := PackedVector3Array()
	var k2: int = 0
	while k2 < pts.size():
		var prev: Vector2 = pts[maxi(k2 - 1, 0)]
		var next: Vector2 = pts[mini(k2 + 1, pts.size() - 1)]
		var dir: Vector2 = (next - prev).normalized()
		if dir.length_squared() < 0.5:
			dir = Vector2(0, 1)
		var perp := Vector2(-dir.y, dir.x)
		var half: float = 1.55 + rng.randf_range(-0.35, 0.45)
		var lp: Vector2 = pts[k2] + perp * half
		var rp: Vector2 = pts[k2] - perp * half
		left.append(Vector3(lp.x, _h(lp.x, lp.y) + 0.035, lp.y))
		right.append(Vector3(rp.x, _h(rp.x, rp.y) + 0.035, rp.y))
		k2 += 1

	var k3: int = 0
	while k3 < pts.size() - 1:
		var a0: Vector3 = left[k3]
		var a1: Vector3 = right[k3]
		var b0: Vector3 = left[k3 + 1]
		var b1: Vector3 = right[k3 + 1]
		var na: Vector3 = _hn(a0.x, a0.z)
		var nb: Vector3 = _hn(b0.x, b0.z)
		var nc: Vector3 = _hn(a1.x, a1.z)
		var nd: Vector3 = _hn(b1.x, b1.z)
		bd.tri_n(a0, b0, a1, na, nb, nc)
		bd.tri_n(b0, b1, a1, nb, nd, nc)
		k3 += 1
	_add(lv, bd, M["path"], false, false, null)

static func _path_dist(p: Vector2) -> float:
	var best := 1.0e9
	var k: int = 0
	while k < PATH.size() - 1:
		var a: Vector2 = PATH[k]
		var b: Vector2 = PATH[k + 1]
		var ab: Vector2 = b - a
		var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
		k += 1
	return best

# =====================================================================================
# 枫树林
# =====================================================================================

static func _forest(lv, M: Dictionary, ctx: Dictionary) -> int:
	var rng: RandomNumberGenerator = lv.rng
	var grid: Dictionary = {}
	var gc := 6.0

	# 取景框：贴着小路两侧的近景大树，从出生点看过去正好夹住画面。
	var hero := [
		Vector3(63.4, 94.5, 13.2), Vector3(72.2, 92.0, 12.4),
		Vector3(58.8, 103.0, 11.6), Vector3(77.0, 101.0, 12.8),
		Vector3(54.0, 80.0, 11.0), Vector3(81.5, 78.0, 12.0),
		Vector3(60.5, 68.5, 10.6), Vector3(75.5, 66.0, 11.2),
	]
	var h: int = 0
	while h < hero.size():
		var v: Vector3 = hero[h]
		var px: float = v.x
		var pz: float = v.y
		var th: float = v.z
		_add_tree(lv, ctx, Vector3(px, _h(px, pz) - 0.2, pz), th, 0.40, 1)
		var key: String = "%d_%d" % [int(px / gc), int(pz / gc)]
		if not grid.has(key):
			grid[key] = []
		(grid[key] as Array).append(Vector2(px, pz))
		h += 1

	var count: int = hero.size()
	var tries: int = 0
	while tries < 9000 and count < 236:
		tries += 1
		var p := Vector2(rng.randf_range(2.0, TW - 2.0), rng.randf_range(2.0, TW - 2.0))
		if p.distance_to(VILLAGE) < CLEAR_R + 1.5:
			continue
		if _path_dist(p) < 4.2:
			continue
		var key2: String = "%d_%d" % [int(p.x / gc), int(p.y / gc)]
		var ok := true
		var ox: int = -1
		while ox <= 1 and ok:
			var oz: int = -1
			while oz <= 1 and ok:
				var kk: String = "%d_%d" % [int(p.x / gc) + ox, int(p.y / gc) + oz]
				if grid.has(kk):
					var arr: Array = grid[kk]
					var t: int = 0
					while t < arr.size():
						if p.distance_to(arr[t]) < 5.1:
							ok = false
							break
						t += 1
				oz += 1
			ox += 1
		if not ok:
			continue
		# 靠近空地边缘的树更高更密，形成一圈屏障。
		var near_clear: float = clampf(1.0 - (p.distance_to(VILLAGE) - CLEAR_R) / 26.0, 0.0, 1.0)
		var th: float = rng.randf_range(6.5, 12.4) + near_clear * 1.8
		var tr: float = clampf(th * 0.032 + rng.randf_range(-0.03, 0.05), 0.14, 0.46)
		_add_tree(lv, ctx, Vector3(p.x, _h(p.x, p.y) - 0.2, p.y), th, tr, 1)
		if not grid.has(key2):
			grid[key2] = []
		(grid[key2] as Array).append(p)
		count += 1

	# 远景林墙：只在雾里露出剪影，补满地平线，防止露出生硬的空白。
	var ring: int = 0
	while ring < 150:
		var ang: float = TAU * rng.randf()
		var rad: float = rng.randf_range(96.0, 168.0)
		var q := VILLAGE + Vector2(cos(ang), sin(ang)) * rad
		if q.x < -30.0 or q.y < -30.0 or q.x > TW + 30.0 or q.y > TW + 30.0:
			ring += 1
			continue
		if q.distance_to(VILLAGE) < CLEAR_R + 6.0:
			ring += 1
			continue
		var fh: float = rng.randf_range(8.0, 14.0)
		_add_tree(lv, ctx, Vector3(q.x, _h(q.x, q.y) - 0.3, q.y), fh, fh * 0.028, 0)
		ring += 1

	return count

static func _add_tree(lv, ctx: Dictionary, base: Vector3, h: float, r0: float, detail: int) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var bw: Geom.Builder = ctx["wood"]

	# ---- 主干：向上收分，带缓慢弯曲和底部板根 ----
	var nseg: int = 9 if detail > 0 else 5
	var sides: int = 8 if detail > 0 else 6
	var pts := PackedVector3Array()
	var rads := PackedFloat32Array()
	var lean_ang: float = rng.randf() * TAU
	var lean: float = rng.randf_range(0.25, 1.0) * h * 0.055
	var sway: float = rng.randf() * TAU
	var i: int = 0
	while i <= nseg:
		var t: float = float(i) / float(nseg)
		var off := Vector3(cos(lean_ang), 0.0, sin(lean_ang)) * lean * t * t
		off += Vector3(sin(sway + t * 2.6), 0.0, cos(sway * 1.3 + t * 2.1)) * 0.17 * t
		pts.append(base + off + Vector3(0.0, h * t, 0.0))
		var taper: float = 1.0 - 0.87 * pow(t, 0.72)
		var flare: float = 1.0 + 0.52 * pow(maxf(0.0, 1.0 - t * 6.5), 2.0)
		rads.append(maxf(r0 * taper * flare, 0.032))
		i += 1
	_tube(bw, pts, rads, sides, false, false)

	# 板根
	if detail > 0:
		var rn: int = 3 + int(rng.randf() * 2.0)
		var ri: int = 0
		while ri < rn:
			var az: float = TAU * float(ri) / float(rn) + rng.randf_range(-0.4, 0.4)
			var dir := Vector3(cos(az), 0.0, sin(az))
			var rp := PackedVector3Array()
			rp.append(base + dir * r0 * 0.7 + Vector3(0.0, 1.25, 0.0))
			rp.append(base + dir * r0 * 1.9 + Vector3(0.0, 0.55, 0.0))
			rp.append(base + dir * r0 * 3.1 + Vector3(0.0, -0.15, 0.0))
			var rr := PackedFloat32Array()
			rr.append(r0 * 0.55)
			rr.append(r0 * 0.32)
			rr.append(r0 * 0.10)
			_tube(bw, rp, rr, 5, false, false)
			ri += 1

	# ---- 枝条：从主干中上部斜上分出，每根再分 2 根细枝 ----
	var clusters: Array = []
	var nb: int = 5 if detail > 0 else 2
	var bi: int = 0
	while bi < nb:
		var t2: float = rng.randf_range(0.44, 0.90)
		var idx: int = clampi(int(round(t2 * float(nseg))), 1, nseg)
		var origin: Vector3 = pts[idx]
		var rr0: float = maxf(rads[idx] * 0.62, 0.05)
		var az2: float = rng.randf() * TAU
		var rise: float = rng.randf_range(0.55, 1.30)
		var d := Vector3(cos(az2), rise, sin(az2)).normalized()
		var blen: float = h * rng.randf_range(0.15, 0.27)
		var bpts := PackedVector3Array()
		var brads := PackedFloat32Array()
		var cur: Vector3 = origin
		var s: int = 0
		while s <= 3:
			var f: float = float(s) / 3.0
			bpts.append(cur)
			brads.append(maxf(rr0 * (1.0 - 0.82 * f), 0.018))
			d = (d + Vector3(0.0, 0.30, 0.0)).normalized()
			cur += d * (blen / 3.0)
			s += 1
		_tube(bw, bpts, brads, 5, false, false)
		clusters.append(bpts[3])
		if detail > 0:
			var sub: int = 0
			while sub < 2:
				var sp: Vector3 = bpts[1 + sub]
				var d2 := (d + Vector3(rng.randf_range(-0.9, 0.9), rng.randf_range(0.2, 0.9),
						rng.randf_range(-0.9, 0.9))).normalized()
				var sp2 := PackedVector3Array()
				var sr := PackedFloat32Array()
				sp2.append(sp)
				sr.append(rr0 * 0.34)
				sp2.append(sp + d2 * blen * 0.38)
				sr.append(rr0 * 0.16)
				sp2.append(sp + d2 * blen * 0.74)
				sr.append(0.014)
				_tube(bw, sp2, sr, 4, false, false)
				clusters.append(sp2[2])
				sub += 1
		bi += 1

	# 树顶也挂一簇
	clusters.append(pts[nseg] + Vector3(0.0, 0.55, 0.0))

	# ---- 树冠：实心叶团打底，叶片卡做轮廓 ----
	var ci: int = 0
	while ci < clusters.size():
		var c: Vector3 = clusters[ci]
		var cr: float = h * rng.randf_range(0.072, 0.115)
		var bb: Geom.Builder = ctx["blob_a"]
		if rng.randf() < 0.5:
			bb = ctx["blob_b"]
		_blob(bb, rng, c, cr)
		if detail > 0:
			var cc: Geom.Builder = ctx["card_a"]
			if rng.randf() < 0.5:
				cc = ctx["card_b"]
			var nc: int = 3
			var n2: int = 0
			while n2 < nc:
				_card_burst(cc, rng, c, cr)
				n2 += 1
		ci += 1

# =====================================================================================
# 基础几何构件
# =====================================================================================

## 任意轴向的锥形圆管。pts 是中心线，rads 是每环半径。
## 绕向：从外侧看顺时针（Godot 正面），法线取径向。
static func _tube(bd: Geom.Builder, pts: PackedVector3Array, rads: PackedFloat32Array,
		sides: int, cap_a: bool, cap_b: bool) -> void:
	var n: int = pts.size()
	if n < 2 or sides < 3:
		return
	var rings: Array = []
	var rnorms: Array = []
	var i: int = 0
	while i < n:
		var prev: Vector3 = pts[maxi(i - 1, 0)]
		var nxt: Vector3 = pts[mini(i + 1, n - 1)]
		var tan: Vector3 = nxt - prev
		if tan.length_squared() < 1.0e-6:
			tan = Vector3.UP
		tan = tan.normalized()
		var ref := Vector3.UP
		if absf(tan.y) > 0.92:
			ref = Vector3.RIGHT
		var right: Vector3 = ref.cross(tan).normalized()
		var up2: Vector3 = tan.cross(right)
		var ring := PackedVector3Array()
		var rn := PackedVector3Array()
		var k: int = 0
		while k < sides:
			var th: float = TAU * float(k) / float(sides)
			var dir: Vector3 = right * cos(th) + up2 * sin(th)
			ring.append(pts[i] + dir * rads[i])
			rn.append(dir)
			k += 1
		rings.append(ring)
		rnorms.append(rn)
		i += 1

	i = 0
	while i < n - 1:
		var r0: PackedVector3Array = rings[i]
		var r1: PackedVector3Array = rings[i + 1]
		var n0: PackedVector3Array = rnorms[i]
		var n1: PackedVector3Array = rnorms[i + 1]
		var k2: int = 0
		while k2 < sides:
			var k3: int = (k2 + 1) % sides
			bd.tri_n(r0[k2], r1[k2], r0[k3], n0[k2], n1[k2], n0[k3])
			bd.tri_n(r1[k2], r1[k3], r0[k3], n1[k2], n1[k3], n0[k3])
			k2 += 1
		i += 1

	if cap_a:
		var ra: PackedVector3Array = rings[0]
		var ca: Vector3 = pts[0]
		var na: Vector3 = -(pts[1] - pts[0]).normalized()
		var k4: int = 0
		while k4 < sides:
			_tri_face(bd, ca, ra[k4], ra[(k4 + 1) % sides], na)
			k4 += 1
	if cap_b:
		var rb: PackedVector3Array = rings[n - 1]
		var cb: Vector3 = pts[n - 1]
		var nbx: Vector3 = (pts[n - 1] - pts[n - 2]).normalized()
		var k5: int = 0
		while k5 < sides:
			_tri_face(bd, cb, rb[k5], rb[(k5 + 1) % sides], nbx)
			k5 += 1

## 单面三角形，自动纠正绕向。
static func _tri_face(bd: Geom.Builder, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	var g: Vector3 = (b - a).cross(c - a)
	if g.dot(n) > 0.0:
		bd.triangle(a, c, b, n)
	else:
		bd.triangle(a, b, c, n)

## 单面四边形，自动纠正绕向。
static func _face(bd: Geom.Builder, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	var g: Vector3 = (b - a).cross(c - a)
	if g.dot(n) > 0.0:
		bd.quad(a, d, c, b, n)
	else:
		bd.quad(a, b, c, d, n)

## 有厚度的板：从 a-b-c-d 这个面向 -n 方向挤出 t。
static func _slab(bd: Geom.Builder, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		n: Vector3, t: float) -> void:
	var dn: Vector3 = -n * t
	var a2 := a + dn
	var b2 := b + dn
	var c2 := c + dn
	var d2 := d + dn
	_face(bd, a, b, c, d, n)
	_face(bd, a2, b2, c2, d2, -n)
	_face(bd, a, b, b2, a2, n.cross(b - a).normalized())
	_face(bd, b, c, c2, b2, n.cross(c - b).normalized())
	_face(bd, c, d, d2, c2, n.cross(d - c).normalized())
	_face(bd, d, a, a2, d2, n.cross(a - d).normalized())

## 带显式 UV 的四边形卡片（叶片用）。uv 是整张图或图集里的一格。
static func _card_uv(bd: Geom.Builder, ctr: Vector3, n: Vector3, right: Vector3,
		up: Vector3, hw: float, hh: float, uv: Rect2) -> void:
	var p00 := ctr - right * hw - up * hh
	var p01 := ctr - right * hw + up * hh
	var p11 := ctr + right * hw + up * hh
	var p10 := ctr + right * hw - up * hh
	var u0 := uv.position
	var u1 := Vector2(uv.position.x + uv.size.x, uv.position.y)
	var u2 := Vector2(uv.position.x + uv.size.x, uv.position.y + uv.size.y)
	var u3 := Vector2(uv.position.x, uv.position.y + uv.size.y)
	bd.verts.append(p00)
	bd.verts.append(p01)
	bd.verts.append(p11)
	bd.verts.append(p00)
	bd.verts.append(p11)
	bd.verts.append(p10)
	var k: int = 0
	while k < 6:
		bd.norms.append(n)
		k += 1
	bd.uvs.append(u0)
	bd.uvs.append(u1)
	bd.uvs.append(u2)
	bd.uvs.append(u0)
	bd.uvs.append(u2)
	bd.uvs.append(u3)

## 一簇叶片：随机朝向的一张交叉卡，贴在叶团表面。
static func _card_burst(bd: Geom.Builder, rng: RandomNumberGenerator, c: Vector3, cr: float) -> void:
	var yaw: float = rng.randf() * TAU
	var pitch: float = rng.randf_range(-0.95, 0.95)
	var nrm := Vector3(cos(pitch) * cos(yaw), sin(pitch), cos(pitch) * sin(yaw)).normalized()
	var right: Vector3 = nrm.cross(Vector3.UP)
	if right.length_squared() < 0.02:
		right = nrm.cross(Vector3.RIGHT)
	right = right.normalized()
	var up: Vector3 = nrm.cross(right)
	var spin: float = rng.randf() * TAU
	var r2: Vector3 = right * cos(spin) + up * sin(spin)
	var u2: Vector3 = -right * sin(spin) + up * cos(spin)
	var size: float = cr * rng.randf_range(1.55, 2.35)
	var ctr: Vector3 = c + Vector3(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.40, 0.40),
			rng.randf_range(-0.45, 0.45)) * cr
	_card_uv(bd, ctr, nrm, r2, u2, size * 0.5, size * 0.44, Rect2(0, 0, 1, 1))

## 低面数椭球叶团。六边四环，顶点带抖动，看起来像一团揉皱的叶堆。
static func _blob(bd: Geom.Builder, rng: RandomNumberGenerator, c: Vector3, r: float) -> void:
	var seg: int = 6
	var ring: int = 4
	var sx: float = rng.randf_range(0.85, 1.30)
	var sy: float = rng.randf_range(0.58, 0.95)
	var sz: float = rng.randf_range(0.85, 1.30)
	var rot: float = rng.randf() * TAU
	var ca := cos(rot)
	var sa := sin(rot)
	var prev: PackedVector3Array = PackedVector3Array()
	var prevn: PackedVector3Array = PackedVector3Array()
	var j: int = 0
	while j <= ring:
		var phi: float = PI * float(j) / float(ring)
		var ry: float = cos(phi)
		var rr: float = sin(phi)
		var cur := PackedVector3Array()
		var curn := PackedVector3Array()
		var i: int = 0
		while i < seg:
			var th: float = TAU * float(i) / float(seg)
			var lx: float = cos(th) * rr
			var lz: float = sin(th) * rr
			var p := Vector3(lx * sx, ry * sy, lz * sz) * r
			p += Vector3(rng.randf_range(-0.14, 0.14), rng.randf_range(-0.14, 0.14),
					rng.randf_range(-0.14, 0.14)) * r
			p = Vector3(p.x * ca - p.z * sa, p.y, p.x * sa + p.z * ca)
			cur.append(c + p)
			curn.append(Vector3(lx, ry, lz).normalized())
			i += 1
		if j > 0:
			var i2: int = 0
			while i2 < seg:
				var i3: int = (i2 + 1) % seg
				bd.tri_n(prev[i2], cur[i2], prev[i3], prevn[i2], curn[i2], prevn[i3])
				bd.tri_n(cur[i2], cur[i3], prev[i3], curn[i2], curn[i3], prevn[i3])
				i2 += 1
		prev = cur
		prevn = curn
		j += 1

# =====================================================================================
# 地面落叶
# =====================================================================================

static func _litter(lv, ctx: Dictionary, blocked: Dictionary) -> void:
	var rng: RandomNumberGenerator = lv.rng

	# 大片落叶毯：远看铺满地面，近看有明暗和朝向变化。
	var ba: Geom.Builder = ctx["lit_a"]
	var bb: Geom.Builder = ctx["lit_b"]
	var n: int = 0
	while n < 1250:
		var x: float = rng.randf_range(0.0, TW)
		var z: float = rng.randf_range(0.0, TW)
		if _path_dist(Vector2(x, z)) < 1.75:
			n += 1
			continue
		var bd: Geom.Builder = ba
		if rng.randf() < 0.5:
			bd = bb
		var size: float = rng.randf_range(2.6, 5.2)
		_flat_card(bd, rng, x, z, size, size * rng.randf_range(0.75, 1.1))
		n += 1

	# 小路两侧的碎叶：近景细节，有厚度感。
	var single: Geom.Builder = ctx["single"]
	var k: int = 0
	while k < 1500:
		var seg: int = rng.randi_range(0, PATH.size() - 2)
		var a: Vector2 = PATH[seg]
		var b: Vector2 = PATH[seg + 1]
		var t: float = rng.randf()
		var p: Vector2 = a.lerp(b, t)
		var ang: float = rng.randf() * TAU
		var rad: float = rng.randf_range(0.0, 6.5) * sqrt(rng.randf())
		var q: Vector2 = p + Vector2(cos(ang), sin(ang)) * rad
		if q.x < 0.0 or q.y < 0.0 or q.x > TW or q.y > TW:
			k += 1
			continue
		var uv := Rect2(0, 0, 0.5, 0.5)
		var pick: int = rng.randi_range(0, 3)
		uv.position = Vector2(0.5 * float(pick % 2), 0.5 * float(pick / 2))
		var sc: float = rng.randf_range(0.16, 0.40)
		_single_leaf(single, rng, q.x, q.y, sc, uv)
		k += 1

static func _flat_card(bd: Geom.Builder, rng: RandomNumberGenerator, x: float, z: float,
		w: float, d: float) -> void:
	var tilt: float = rng.randf_range(0.0, 0.20)
	var az: float = rng.randf() * TAU
	var nrm := Vector3(sin(tilt) * cos(az), cos(tilt), sin(tilt) * sin(az)).normalized()
	var right: Vector3 = nrm.cross(Vector3.UP)
	if right.length_squared() < 0.02:
		right = Vector3.RIGHT
	right = right.normalized()
	var up: Vector3 = nrm.cross(right)
	var spin: float = rng.randf() * TAU
	var r2: Vector3 = right * cos(spin) + up * sin(spin)
	var u2: Vector3 = -right * sin(spin) + up * cos(spin)
	var y: float = _h(x, z) + 0.02 + rng.randf_range(0.0, 0.05)
	_card_uv(bd, Vector3(x, y, z), nrm, r2, u2, w * 0.5, d * 0.5, Rect2(0, 0, 1, 1))

static func _single_leaf(bd: Geom.Builder, rng: RandomNumberGenerator, x: float, z: float,
		sc: float, uv: Rect2) -> void:
	var tilt: float = rng.randf_range(0.0, 0.55)
	var az: float = rng.randf() * TAU
	var nrm := Vector3(sin(tilt) * cos(az), cos(tilt), sin(tilt) * sin(az)).normalized()
	var right: Vector3 = nrm.cross(Vector3.UP)
	if right.length_squared() < 0.02:
		right = Vector3.RIGHT
	right = right.normalized()
	var up: Vector3 = nrm.cross(right)
	var spin: float = rng.randf() * TAU
	var r2: Vector3 = right * cos(spin) + up * sin(spin)
	var u2: Vector3 = -right * sin(spin) + up * cos(spin)
	var y: float = _h(x, z) + 0.012 + rng.randf_range(0.0, 0.04)
	_card_uv(bd, Vector3(x, y, z), nrm, r2, u2, sc * 0.5, sc * 0.5, uv)

# =====================================================================================
# B.N.T.G. 原木聚落
# =====================================================================================

static func _wpt(cx: float, cz: float, ca: float, sa: float, lx: float, lz: float,
		y: float) -> Vector3:
	return Vector3(cx + lx * ca - lz * sa, y, cz + lx * sa + lz * ca)

static func _village(lv, ctx: Dictionary, blocked: Dictionary) -> void:
	var rng: RandomNumberGenerator = lv.rng
	_hut(lv, ctx, rng, Vector2(58.2, 66.5), 5.6, 4.5, deg_to_rad(13.0), 2.55, blocked)
	_hut(lv, ctx, rng, Vector2(75.8, 68.2), 6.8, 5.0, deg_to_rad(-9.0), 2.85, blocked)
	_hut(lv, ctx, rng, Vector2(67.2, 58.2), 4.6, 3.9, deg_to_rad(3.0), 2.30, blocked)
	_fence(ctx, rng)
	_props(ctx, rng)

static func _hut(lv, ctx: Dictionary, rng: RandomNumberGenerator, c: Vector2,
		w: float, d: float, yaw: float, wall_h: float, blocked: Dictionary) -> void:
	var bl: Geom.Builder = ctx["log"]
	var bp: Geom.Builder = ctx["plank"]
	var br: Geom.Builder = ctx["roof"]
	var bs: Geom.Builder = ctx["stone"]
	var ca := cos(yaw)
	var sa := sin(yaw)
	var cx := c.x
	var cz := c.y
	var base: float = _h(cx, cz)
	var w2: float = w * 0.5
	var d2: float = d * 0.5
	var over: float = 0.42

	# 石砌地基：比墙略大一圈，把地形起伏吃掉。
	var fh: float = 0.26
	var fa := _wpt(cx, cz, ca, sa, -w2 - 0.18, -d2 - 0.18, base - 0.55)
	var fb := _wpt(cx, cz, ca, sa, w2 + 0.18, -d2 - 0.18, base - 0.55)
	var fc := _wpt(cx, cz, ca, sa, w2 + 0.18, d2 + 0.18, base + fh)
	var fd := _wpt(cx, cz, ca, sa, -w2 - 0.18, d2 + 0.18, base + fh)
	_slab(bs, fa, fb, fc, fd, Vector3.UP, 0.30)
	_face(bs, _wpt(cx, cz, ca, sa, -w2 - 0.18, -d2 - 0.18, base + fh),
			_wpt(cx, cz, ca, sa, w2 + 0.18, -d2 - 0.18, base + fh),
			_wpt(cx, cz, ca, sa, w2 + 0.18, d2 + 0.18, base + fh),
			_wpt(cx, cz, ca, sa, -w2 - 0.18, d2 + 0.18, base + fh), Vector3.UP)

	# 横向圆木叠墙。圆木在转角处交叉出头，是原木屋最认得出的特征。
	var log_r: float = 0.155
	var gap: float = 0.285
	var door_w: float = 0.62
	var door_h: float = 2.02
	var y: float = base + fh + log_r
	while y < base + fh + wall_h:
		# 前墙（+Z）：留门洞
		var spans: Array = []
		if y < base + fh + door_h:
			spans.append(Vector2(-w2 - over, -door_w))
			spans.append(Vector2(door_w, w2 + over))
		else:
			spans.append(Vector2(-w2 - over, w2 + over))
		var si: int = 0
		while si < spans.size():
			var sp: Vector2 = spans[si]
			_log(bl, _wpt(cx, cz, ca, sa, sp.x, d2, y), _wpt(cx, cz, ca, sa, sp.y, d2, y), log_r)
			si += 1
		# 后墙
		_log(bl, _wpt(cx, cz, ca, sa, -w2 - over, -d2, y), _wpt(cx, cz, ca, sa, w2 + over, -d2, y), log_r)
		# 侧墙：右墙开窗，窗洞高度范围内断开
		var win: bool = y > base + fh + 1.02 and y < base + fh + 1.78
		if win:
			_log(bl, _wpt(cx, cz, ca, sa, w2, -d2 - over, y), _wpt(cx, cz, ca, sa, w2, -0.85, y), log_r)
			_log(bl, _wpt(cx, cz, ca, sa, w2, 0.55, y), _wpt(cx, cz, ca, sa, w2, d2 + over, y), log_r)
		else:
			_log(bl, _wpt(cx, cz, ca, sa, w2, -d2 - over, y), _wpt(cx, cz, ca, sa, w2, d2 + over, y), log_r)
		_log(bl, _wpt(cx, cz, ca, sa, -w2, -d2 - over, y), _wpt(cx, cz, ca, sa, -w2, d2 + over, y), log_r)
		y += gap

	# 窗：暗腔 + 木框
	var wy0: float = base + fh + 1.00
	var wy1: float = base + fh + 1.82
	_face(bp, _wpt(cx, cz, ca, sa, w2 - 0.10, -0.85, wy0), _wpt(cx, cz, ca, sa, w2 - 0.10, 0.55, wy0),
			_wpt(cx, cz, ca, sa, w2 - 0.10, 0.55, wy1), _wpt(cx, cz, ca, sa, w2 - 0.10, -0.85, wy1),
			Vector3(ca, 0.0, sa))
	var fr: float = 0.055
	_box_at(bp, _wpt(cx, cz, ca, sa, w2 - 0.02, -0.88, (wy0 + wy1) * 0.5), Vector3(0.10, wy1 - wy0, fr), yaw)
	_box_at(bp, _wpt(cx, cz, ca, sa, w2 - 0.02, 0.58, (wy0 + wy1) * 0.5), Vector3(0.10, wy1 - wy0, fr), yaw)
	_box_at(bp, _wpt(cx, cz, ca, sa, w2 - 0.02, -0.15, wy0), Vector3(0.10, fr, 1.48), yaw)
	_box_at(bp, _wpt(cx, cz, ca, sa, w2 - 0.02, -0.15, wy1), Vector3(0.10, fr, 1.48), yaw)

	# 门：暗腔 + 门框 + 门楣
	var dz: float = d2 - 0.02
	_face(bp, _wpt(cx, cz, ca, sa, -door_w, dz, base + fh), _wpt(cx, cz, ca, sa, door_w, dz, base + fh),
			_wpt(cx, cz, ca, sa, door_w, dz, base + fh + door_h),
			_wpt(cx, cz, ca, sa, -door_w, dz, base + fh + door_h), Vector3(-sa, 0.0, ca))
	_box_at(bp, _wpt(cx, cz, ca, sa, -door_w - 0.05, dz - 0.02, base + fh + door_h * 0.5),
			Vector3(0.10, door_h, 0.12), yaw)
	_box_at(bp, _wpt(cx, cz, ca, sa, door_w + 0.05, dz - 0.02, base + fh + door_h * 0.5),
			Vector3(0.10, door_h, 0.12), yaw)
	_box_at(bp, _wpt(cx, cz, ca, sa, 0.0, dz - 0.02, base + fh + door_h + 0.07),
			Vector3(door_w * 2.0 + 0.24, 0.14, 0.16), yaw)

	# 坡屋顶：屋脊沿 X，两片斜板向 ±Z 落水，四周出檐。
	var ridge_y: float = base + fh + wall_h + 1.02
	var eave_y: float = base + fh + wall_h - 0.06
	var eave_z: float = d2 + 0.62
	var rx0: float = -w2 - 0.52
	var rx1: float = w2 + 0.52
	var slope: float = atan2(ridge_y - eave_y, eave_z)
	var nlen := Vector3(0.0, cos(slope), sin(slope)).normalized()
	_slab(br, _wpt(cx, cz, ca, sa, rx0, 0.0, ridge_y), _wpt(cx, cz, ca, sa, rx1, 0.0, ridge_y),
			_wpt(cx, cz, ca, sa, rx1, eave_z, eave_y), _wpt(cx, cz, ca, sa, rx0, eave_z, eave_y),
			Vector3(0.0, nlen.y, nlen.z).rotated(Vector3.UP, yaw), 0.10)
	_slab(br, _wpt(cx, cz, ca, sa, rx0, 0.0, ridge_y), _wpt(cx, cz, ca, sa, rx1, 0.0, ridge_y),
			_wpt(cx, cz, ca, sa, rx1, -eave_z, eave_y), _wpt(cx, cz, ca, sa, rx0, -eave_z, eave_y),
			Vector3(0.0, nlen.y, -nlen.z).rotated(Vector3.UP, yaw), 0.10)
	# 屋脊压条
	_log(br, _wpt(cx, cz, ca, sa, rx0, 0.0, ridge_y + 0.03), _wpt(cx, cz, ca, sa, rx1, 0.0, ridge_y + 0.03), 0.09)
	# 山墙：用竖板填三角形
	var gx: int = 0
	while gx < 2:
		var sgn: float = -1.0 if gx == 0 else 1.0
		var px: float = sgn * w2
		var nn := Vector3(ca * sgn, 0.0, sa * sgn)
		var cols: int = 7
		var ci: int = 0
		while ci < cols:
			var t: float = (float(ci) + 0.5) / float(cols)
			var lz: float = (t * 2.0 - 1.0) * d2
			var top: float = eave_y + (ridge_y - eave_y) * (1.0 - absf(lz) / eave_z)
			if top > base + fh + wall_h + 0.04:
				_box_at(bp, _wpt(cx, cz, ca, sa, px, lz, (base + fh + wall_h + top) * 0.5),
						Vector3(0.10, top - (base + fh + wall_h), 2.0 * d2 / float(cols) * 0.96), yaw)
			ci += 1
		gx += 1

	# 门口的踏石
	_box_at(bs, _wpt(cx, cz, ca, sa, 0.0, dz + 0.45, base + 0.04), Vector3(1.30, 0.16, 0.55), yaw)

	# 屋里透出的一点暖光
	var lpos := _wpt(cx, cz, ca, sa, 0.0, 0.0, base + 1.4)
	var lamp: OmniLight3D = lv._make_light(lpos, false)
	lamp.light_color = Color(1.0, 0.62, 0.30)
	lamp.light_energy = 0.9
	lamp.omni_range = 6.5

	# 标记占地，别把可行走点撒到屋里
	var ri: int = int(cx / CELL) - 1
	while ri <= int(cx / CELL) + 1:
		var rj: int = int(cz / CELL) - 1
		while rj <= int(cz / CELL) + 1:
			if ri >= 1 and rj >= 1 and ri <= W - 2 and rj <= H - 2:
				blocked[rj * W + ri] = true
			rj += 1
		ri += 1

## 一根横放的圆木，两端封口。
static func _log(bd: Geom.Builder, a: Vector3, b: Vector3, r: float) -> void:
	if a.distance_to(b) < 0.05:
		return
	var pts := PackedVector3Array()
	pts.append(a)
	pts.append(b)
	var rr := PackedFloat32Array()
	rr.append(r)
	rr.append(r)
	_tube(bd, pts, rr, 6, true, true)

## 沿 yaw 旋转的长方体，走 Builder 的 box_rot。
static func _box_at(bd: Geom.Builder, c: Vector3, size: Vector3, yaw: float) -> void:
	bd.box_rot(c, size, yaw)

static func _fence(ctx: Dictionary, rng: RandomNumberGenerator) -> void:
	var bl: Geom.Builder = ctx["log"]
	var line: Array = [
		Vector2(51.0, 79.5), Vector2(55.5, 78.2), Vector2(60.0, 78.6),
		Vector2(64.0, 79.4), Vector2(69.0, 79.0), Vector2(73.0, 78.0),
		Vector2(77.5, 78.8), Vector2(82.0, 79.6),
	]
	var posts: Array = []
	var i: int = 0
	while i < line.size():
		var p: Vector2 = line[i]
		var g: float = _h(p.x, p.y)
		var lean_x: float = rng.randf_range(-0.10, 0.10)
		var lean_z: float = rng.randf_range(-0.10, 0.10)
		var hgt: float = rng.randf_range(1.05, 1.32)
		var pp := PackedVector3Array()
		pp.append(Vector3(p.x, g - 0.25, p.y))
		pp.append(Vector3(p.x + lean_x * 0.4, g + hgt * 0.55, p.y + lean_z * 0.4))
		pp.append(Vector3(p.x + lean_x, g + hgt, p.y + lean_z))
		var pr := PackedFloat32Array()
		pr.append(0.085)
		pr.append(0.072)
		pr.append(0.052)
		_tube(bl, pp, pr, 5, false, true)
		posts.append(Vector3(p.x + lean_x, g + hgt, p.y + lean_z))
		i += 1

	# 两道横杆，中间下垂；部分段直接断掉，像被丢下很久了。
	i = 0
	while i < posts.size() - 1:
		if rng.randf() > 0.16:
			var a: Vector3 = posts[i]
			var b: Vector3 = posts[i + 1]
			var lvl: int = 0
			while lvl < 2:
				var y0: float = -0.34 - 0.40 * float(lvl)
				var pa := Vector3(a.x, a.y + y0, a.z)
				var pb := Vector3(b.x, b.y + y0, b.z)
				var pm: Vector3 = (pa + pb) * 0.5
				pm.y -= rng.randf_range(0.04, 0.11)
				var rail := PackedVector3Array()
				rail.append(pa)
				rail.append(pm)
				rail.append(pb)
				var rr := PackedFloat32Array()
				rr.append(0.055)
				rr.append(0.050)
				rr.append(0.055)
				_tube(bl, rail, rr, 4, true, true)
				lvl += 1
		i += 1

static func _props(ctx: Dictionary, rng: RandomNumberGenerator) -> void:
	var bl: Geom.Builder = ctx["log"]
	var bp: Geom.Builder = ctx["plank"]
	var bs: Geom.Builder = ctx["stone"]
	var bd: Geom.Builder = ctx["cloth"]

	# 木桶
	var barrels: Array = [Vector2(56.2, 70.8), Vector2(57.0, 71.6), Vector2(80.6, 71.2),
			Vector2(66.0, 63.4)]
	var i: int = 0
	while i < barrels.size():
		var p: Vector2 = barrels[i]
		_barrel(bl, bp, p, _h(p.x, p.y), rng)
		i += 1

	# 柴堆
	var wp: Vector2 = Vector2(60.6, 62.8)
	var wy: float = _h(wp.x, wp.y)
	var layer: int = 0
	while layer < 4:
		var cnt: int = 5 - layer
		var c: int = 0
		while c < cnt:
			var off: float = (float(c) - float(cnt - 1) * 0.5) * 0.24
			var a := Vector3(wp.x + off, wy + 0.11 + float(layer) * 0.215, wp.y - 0.9)
			var b := Vector3(wp.x + off, wy + 0.11 + float(layer) * 0.215, wp.y + 0.9)
			_log(bl, a, b, rng.randf_range(0.095, 0.125))
			c += 1
		layer += 1

	# 晾晒架：两根立柱 + 横杆 + 挂着染红的布
	var rack: Vector2 = Vector2(72.4, 63.0)
	var ry: float = _h(rack.x, rack.y)
	var s: int = 0
	while s < 2:
		var sx: float = -1.15 + 2.30 * float(s)
		var pp := PackedVector3Array()
		pp.append(Vector3(rack.x + sx, ry - 0.2, rack.y))
		pp.append(Vector3(rack.x + sx, ry + 2.05, rack.y))
		var pr := PackedFloat32Array()
		pr.append(0.085)
		pr.append(0.062)
		_tube(bl, pp, pr, 5, false, true)
		s += 1
	_log(bl, Vector3(rack.x - 1.30, ry + 1.98, rack.y), Vector3(rack.x + 1.30, ry + 1.98, rack.y), 0.05)
	var cl: int = 0
	while cl < 4:
		var cx: float = rack.x - 0.95 + 0.62 * float(cl)
		var hh: float = rng.randf_range(0.55, 0.92)
		_face(bd, Vector3(cx - 0.24, ry + 1.94, rack.y), Vector3(cx + 0.24, ry + 1.94, rack.y),
				Vector3(cx + 0.22, ry + 1.94 - hh, rack.y + 0.03),
				Vector3(cx - 0.22, ry + 1.94 - hh, rack.y + 0.03), Vector3(0, 0, 1))
		_face(bd, Vector3(cx - 0.24, ry + 1.94, rack.y), Vector3(cx + 0.24, ry + 1.94, rack.y),
				Vector3(cx + 0.22, ry + 1.94 - hh, rack.y + 0.03),
				Vector3(cx - 0.22, ry + 1.94 - hh, rack.y + 0.03), Vector3(0, 0, -1))
		cl += 1

	# 火塘
	var fp: Vector2 = Vector2(64.2, 71.6)
	var fy: float = _h(fp.x, fp.y)
	var k: int = 0
	while k < 9:
		var a: float = TAU * float(k) / 9.0
		_box_at(bs, Vector3(fp.x + cos(a) * 0.85, fy + 0.10, fp.y + sin(a) * 0.85),
				Vector3(0.34, 0.26, 0.30), a)
		k += 1
	# 灰烬与残炭
	_face(bs, Vector3(fp.x - 0.62, fy + 0.05, fp.y - 0.62), Vector3(fp.x + 0.62, fy + 0.05, fp.y - 0.62),
			Vector3(fp.x + 0.62, fy + 0.05, fp.y + 0.62), Vector3(fp.x - 0.62, fy + 0.05, fp.y + 0.62),
			Vector3.UP)

	# 几个木箱
	var crates: Array = [Vector2(77.8, 63.6), Vector2(78.7, 64.4), Vector2(53.4, 64.2)]
	var c2: int = 0
	while c2 < crates.size():
		var p2: Vector2 = crates[c2]
		var g2: float = _h(p2.x, p2.y)
		var yaw: float = rng.randf() * TAU
		_box_at(bp, Vector3(p2.x, g2 + 0.32, p2.y), Vector3(0.62, 0.64, 0.62), yaw)
		_box_at(bp, Vector3(p2.x, g2 + 0.66, p2.y), Vector3(0.54, 0.06, 0.54), yaw + 0.3)
		c2 += 1

	# 几截树桩
	var stumps: Array = [Vector2(50.6, 73.4), Vector2(83.4, 74.6), Vector2(70.4, 55.0)]
	var s2: int = 0
	while s2 < stumps.size():
		var p3: Vector2 = stumps[s2]
		var g3: float = _h(p3.x, p3.y)
		var pts := PackedVector3Array()
		pts.append(Vector3(p3.x, g3 - 0.3, p3.y))
		pts.append(Vector3(p3.x, g3 + 0.42, p3.y))
		var rr := PackedFloat32Array()
		rr.append(0.32)
		rr.append(0.28)
		_tube(bl, pts, rr, 7, false, true)
		s2 += 1

static func _barrel(bl: Geom.Builder, bp: Geom.Builder, p: Vector2, g: float,
		rng: RandomNumberGenerator) -> void:
	var yaw: float = rng.randf() * TAU
	var pts := PackedVector3Array()
	var rr := PackedFloat32Array()
	var ys := [0.0, 0.18, 0.42, 0.66, 0.86]
	var rs := [0.30, 0.35, 0.375, 0.35, 0.30]
	var i: int = 0
	while i < ys.size():
		pts.append(Vector3(p.x, g + float(ys[i]), p.y))
		rr.append(float(rs[i]))
		i += 1
	_tube(bl, pts, rr, 8, true, true)
	# 铁箍
	i = 0
	while i < 2:
		var hy: float = 0.22 + 0.42 * float(i)
		var hp := PackedVector3Array()
		hp.append(Vector3(p.x, g + hy, p.y))
		hp.append(Vector3(p.x, g + hy + 0.055, p.y))
		var hr := PackedFloat32Array()
		hr.append(0.362)
		hr.append(0.362)
		_tube(bp, hp, hr, 8, false, false)
		i += 1

# =====================================================================================
# 白色立方体出口（通往 Level 4）
# =====================================================================================

static func _exit_cube(lv, ctx: Dictionary) -> void:
	var bw: Geom.Builder = ctx["white"]
	var bf: Geom.Builder = ctx["frame"]
	var bg: Geom.Builder = ctx["glow"]
	var c := Vector2(67.6, 44.0)
	var g: float = _h(c.x, c.y)
	var hx: float = 1.45
	var hz: float = 1.45
	var hh: float = 3.1
	var t: float = 0.22
	var yaw: float = deg_to_rad(6.0)
	var ca := cos(yaw)
	var sa := sin(yaw)

	var x0: float = -hx
	var x1: float = hx
	var z0: float = -hz
	var z1: float = hz
	# 四面墙，前墙留门洞
	_box_at(bw, _wpt(c.x, c.y, ca, sa, 0.0, z0, g + hh * 0.5), Vector3(hx * 2.0, hh, t), yaw)
	_box_at(bw, _wpt(c.x, c.y, ca, sa, x0, 0.0, g + hh * 0.5), Vector3(t, hh, hz * 2.0), yaw)
	_box_at(bw, _wpt(c.x, c.y, ca, sa, x1, 0.0, g + hh * 0.5), Vector3(t, hh, hz * 2.0), yaw)
	_box_at(bw, _wpt(c.x, c.y, ca, sa, -0.95, z1, g + hh * 0.5), Vector3(hx * 2.0 - 1.90, hh, t), yaw)
	_box_at(bw, _wpt(c.x, c.y, ca, sa, 0.0, z1, g + hh - 0.42), Vector3(hx * 2.0, 0.84, t), yaw)
	# 顶
	_box_at(bw, _wpt(c.x, c.y, ca, sa, 0.0, 0.0, g + hh + 0.11), Vector3(hx * 2.0 + 0.10, 0.22, hz * 2.0 + 0.10), yaw)

	# 门框 + 门内的发光缝
	_box_at(bf, _wpt(c.x, c.y, ca, sa, -1.02, z1 + 0.03, g + 1.1), Vector3(0.14, 2.2, 0.20), yaw)
	_box_at(bf, _wpt(c.x, c.y, ca, sa, 1.02, z1 + 0.03, g + 1.1), Vector3(0.14, 2.2, 0.20), yaw)
	_box_at(bf, _wpt(c.x, c.y, ca, sa, 0.0, z1 + 0.03, g + 2.24), Vector3(2.18, 0.14, 0.20), yaw)
	_box_at(bg, _wpt(c.x, c.y, ca, sa, 0.0, z1 - 0.05, g + 1.1), Vector3(1.72, 2.16, 0.06), yaw)

	var lamp: OmniLight3D = lv._make_light(_wpt(c.x, c.y, ca, sa, 0.0, z1 + 0.9, g + 1.7), false)
	lamp.light_color = Color(1.0, 0.97, 0.90)
	lamp.light_energy = 1.6
	lamp.omni_range = 11.0

# =====================================================================================
# 从树冠漏下的光束
# =====================================================================================

static func _shafts(lv, ctx: Dictionary, sun) -> void:
	var bd: Geom.Builder = ctx["shaft"]
	var ld := Vector3(0.35, -0.72, 0.60).normalized()
	if sun != null:
		var bz: Vector3 = (sun as DirectionalLight3D).transform.basis.z
		ld = (-bz).normalized()
	var spots: Array = [
		Vector3(60.0, 0.0, 78.0), Vector3(71.5, 0.0, 74.0), Vector3(64.0, 0.0, 66.0),
		Vector3(78.0, 0.0, 62.0), Vector3(56.0, 0.0, 60.0), Vector3(69.0, 0.0, 52.0),
		Vector3(62.0, 0.0, 40.0), Vector3(74.0, 0.0, 36.0),
	]
	var i: int = 0
	while i < spots.size():
		var p: Vector3 = spots[i]
		p.y = _h(p.x, p.z)
		var top: Vector3 = p - ld * 15.5
		var pts := PackedVector3Array()
		var rr := PackedFloat32Array()
		var s: int = 0
		while s < 3:
			var f: float = float(s) / 2.0
			pts.append(top.lerp(p, f))
			rr.append(lerpf(0.55, 2.30, f * f))
			s += 1
		_tube(bd, pts, rr, 7, false, false)
		i += 1

# =====================================================================================
# 提交
# =====================================================================================

static func _add(lv, bd: Geom.Builder, mat: Material, collide: bool, shadow: bool,
		ctx = null) -> void:
	if bd == null or bd.verts.is_empty():
		return
	var mi: MeshInstance3D = bd.build(mat)
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mi)
	if collide:
		mi.add_child(Geom.add_collision(mi))
	if ctx is Dictionary:
		ctx["meshes"] = int(ctx.get("meshes", 0)) + 1

static func _flush(lv, ctx: Dictionary, M: Dictionary) -> void:
	var keys: Array = [
		["wood", "bark", true, true],
		["blob_a", "fol_a", false, true],
		["blob_b", "fol_b", false, true],
		["card_a", "card_a", false, false],
		["card_b", "card_b", false, false],
		["lit_a", "lit_a", false, false],
		["lit_b", "lit_b", false, false],
		["single", "single", false, false],
		["log", "log", true, true],
		["plank", "plank", true, true],
		["roof", "roof", true, true],
		["stone", "stone", true, true],
		["cloth", "cloth", false, true],
		["shaft", "shaft", false, false],
		["white", "white", true, true],
		["frame", "frame", true, true],
		["glow", "glow", true, true],
	]
	var i: int = 0
	while i < keys.size():
		var row: Array = keys[i]
		var bd: Geom.Builder = ctx.get(str(row[0]), null)
		if bd != null:
			_add(lv, bd, M[str(row[1])], bool(row[2]), bool(row[3]), ctx)
		i += 1
