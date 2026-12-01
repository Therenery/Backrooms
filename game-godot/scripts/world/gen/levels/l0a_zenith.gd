extends RefCounted
## Level 0.1 "Zenith Station" 生成器。外观以 Wikidot 原页为准：
## 嵌在 Level 0 内部的巨型金属玻璃球壳，壳体厚达数十个城市街区；壳内有卧室、
## 厨房、健身房与无土温室，多数区域严重损坏（裸露电线、破碎电子设备），
## 温度与光照随损坏程度剧烈变化，完好区接近室温，损坏区可能全黑或冷热致命。
## 没有太空、没有舷窗星空、没有 Sol 和地球。
##
## 空间结构：
##   · 中央 48×48 米挑高大堂，上方是半径 40.6 米、冠顶 57 米的球面玻璃壳，
##     壳外是 Level 0 的黄色雾光；
##   · 北侧三间玻璃幕墙卧室，东侧厨房 + 健身房，南侧无土温室，西侧损坏区（含冷/热两端）；
##   · 四角是 16×16 米的实心金属支撑墩，把四面房间连成一个整体。

const GeomLib := preload("res://scripts/world/geom.gd")
const ModelsDB := preload("res://scripts/world/models.gd")
const PropBatchLib := preload("res://scripts/world/prop_batch.gd")

const CX := 48.0
const CZ := 48.0
const SHELL_CY := 16.38
const SHELL_R := 40.62

const AX0 := 24.0
const AX1 := 72.0
const AZ0 := 24.0
const AZ1 := 72.0

const ROOM_H := 4.2
const BED_H := 6.2
const GH_H := 6.0
const BASE_H := 9.0

## 损坏区的灯与火花：进树后逐帧改写能量与可见性，做出接触不良的闪断。
## 慢抖动像电压不稳，快抖动像镇流器打火，偶尔再给一记过亮尖峰。
class Flicker:
	extends Node3D
	var lights: Array = []
	var meshes: Array = []
	var t := 0.0
	var base := 1.7
	var hard := false

	func _process(delta: float) -> void:
		t += delta
		var slow := sin(t * 2.3 + 0.7) * sin(t * 0.41 + 0.2)
		var fast := sin(t * 11.0) * sin(t * 3.7 + 1.1)
		var n := slow * 0.5 + fast * 0.75
		var on := n > (-0.36 if hard else -0.20)
		var buzz := 0.5 + 0.5 * absf(sin(t * 23.0 + 0.3))
		var e := (1.0 if on else 0.02) * (0.45 + 0.55 * buzz)
		if absf(sin(t * 31.7)) > 0.94:
			e = 1.45
		for l in lights:
			if is_instance_valid(l):
				l.light_energy = base * e
		for m in meshes:
			if is_instance_valid(m):
				m.visible = on or e > 1.0


static func build(lv) -> void:
	lv._init_grid_open()
	# 中庭挑空到球壳；通用吊顶龙骨会在 3.6 米封顶，必须关掉。
	lv.def["no_ceil"] = true
	lv.def["light_e_max"] = 3.2
	lv.def["light_cap"] = 30
	var M := _materials(lv)
	_tint_env(lv)
	# 先地面与壳体，再中庭陈设，最后房间与损坏区。
	_build_floor(lv, M)
	_build_shell(lv, M)
	_build_dome(lv, M)
	_build_cove(lv, M)
	_build_atrium(lv, M)
	_build_atrium_dress(lv, M)
	_build_wreck(lv, M)
	_build_collapse(lv, M)
	_build_bedrooms(lv, M)
	_build_kitchen(lv, M)
	_build_gym(lv, M)
	_build_greenhouse(lv, M)
	_build_damaged(lv, M)
	_lights(lv)
	_walk(lv)
	# 北侧中央卧室，朝南（+Z）：正面隔着玻璃幕墙看中庭与球壳，
	# 和参考图的构图一致。
	lv.spawn_cell = Vector3(48.0, 0.0, 20.6)
	lv.player_spawn = lv.spawn_cell + Vector3(0.0, 0.2, 0.0)
	lv.spawn_yaw = PI
	var mc := 0
	for c in lv.get_children():
		if c is MeshInstance3D or c is MultiMeshInstance3D:
			mc += 1
	print("L0A MESHCOUNT ", mc, "  WALK ", lv.walk_pts.size())


# =====================================================================================
# 材质与环境
# =====================================================================================

static func _glass(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	m.metallic = 0.30
	m.roughness = 0.045
	m.metallic_specular = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true
	return m


static func _flat(col: Color, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _mirror() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.72, 0.78, 0.80)
	m.metallic = 1.0
	m.roughness = 0.04
	m.metallic_specular = 1.0
	return m


## 地面积水：几乎不反光的深色液体会把灯光的倒影拉成一条，空地上很显眼。
static func _puddle() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.07, 0.08)
	m.roughness = 0.07
	m.metallic = 0.55
	m.metallic_specular = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _materials(lv) -> Dictionary:
	var M := {}
	M["wall"] = lv._b("wall").mat
	M["ceil"] = lv._b("ceil").mat
	M["floor"] = lv._b("floor").mat
	M["metal"] = lv._pbr("metal_plate", 3.0, Color(0.60, 0.64, 0.68))
	M["metal_dark"] = lv._pbr("metal_plate", 3.0, Color(0.26, 0.28, 0.31))
	M["metal_warm"] = lv._pbr("metal_plate", 2.0, Color(0.74, 0.62, 0.46))
	M["rust"] = lv._pbr("metal_grate_rusty", 2.0, Color(0.52, 0.41, 0.34))
	M["rubber"] = lv._pbr("rubber_tiles", 1.4, Color(0.20, 0.22, 0.25))
	M["wood"] = lv._pbr("oak_wood_planks", 1.6, Color(0.60, 0.46, 0.32))
	M["tile"] = lv._pbr("porcelain_001", 1.0, Color(0.86, 0.87, 0.85))
	M["fabric"] = lv._pbr("fabric_leather_01", 1.2, Color(0.48, 0.44, 0.40))
	M["glass"] = _glass(Color(0.62, 0.80, 0.86, 0.14))
	M["glass_gh"] = _glass(Color(0.92, 0.74, 0.92, 0.07))
	M["glass_shell"] = _glass(Color(0.68, 0.83, 0.92, 0.22))
	M["glass_shell_low"] = _glass(Color(0.88, 0.78, 0.46, 0.20))
	M["ceil_room"] = _flat(Color(0.74, 0.76, 0.78), 0.85)
	M["line"] = _flat(Color(0.62, 0.52, 0.24), 0.8)
	M["mirror"] = _mirror()
	M["lamp_warm"] = GeomLib.plain_material("l0a_lamp_warm", Color(1.0, 0.94, 0.82), 0.4, 2.6)
	M["lamp_cool"] = GeomLib.plain_material("l0a_lamp_cool", Color(0.80, 0.90, 1.00), 0.4, 2.4)
	M["lamp_pink"] = GeomLib.plain_material("l0a_lamp_pink", Color(1.00, 0.42, 0.86), 0.4, 3.2)
	M["lamp_blue"] = GeomLib.plain_material("l0a_lamp_blue", Color(0.40, 0.76, 1.00), 0.4, 3.0)
	M["lamp_orange"] = GeomLib.plain_material("l0a_lamp_orange", Color(1.00, 0.34, 0.06), 0.4, 3.0)
	M["lamp_white"] = GeomLib.plain_material("l0a_lamp_white", Color(1.00, 0.98, 0.94), 0.4, 2.2)
	M["plant"] = _flat(Color(0.20, 0.46, 0.20), 0.85)
	M["plant2"] = _flat(Color(0.32, 0.62, 0.26), 0.85)
	M["debris"] = _flat(Color(0.34, 0.33, 0.31), 0.95)
	M["cable"] = _flat(Color(0.05, 0.05, 0.06), 0.85)
	M["frost"] = _flat(Color(0.78, 0.88, 0.95), 0.25)
	M["rug"] = _flat(Color(0.24, 0.25, 0.28), 0.96)
	M["soot"] = _flat(Color(0.10, 0.09, 0.09), 0.95)
	M["puddle"] = _puddle()
	M["barrier"] = _flat(Color(0.84, 0.64, 0.10), 0.70)
	M["panel"] = lv._pbr("metal_plate", 2.4, Color(0.50, 0.52, 0.55))
	# 房间用暖色板材压住白墙的过曝，大堂与损坏区仍用冷灰金属。
	M["wall_bed"] = lv._pbr("beige_wall_001", 2.0, Color(0.64, 0.55, 0.43))
	M["ceil_bed"] = _flat(Color(0.40, 0.37, 0.33), 0.90)
	M["wall_kitchen"] = lv._pbr("beige_wall_001", 2.0, Color(0.68, 0.62, 0.52))
	M["ceil_kitchen"] = _flat(Color(0.52, 0.50, 0.46), 0.90)
	M["wall_gym"] = _flat(Color(0.20, 0.22, 0.25), 0.92)
	M["ceil_gym"] = _flat(Color(0.30, 0.32, 0.35), 0.92)
	M["lamp_red"] = GeomLib.plain_material("l0a_lamp_red", Color(1.0, 0.16, 0.10), 0.4, 3.4)
	M["lamp_green"] = GeomLib.plain_material("l0a_lamp_green", Color(0.20, 1.0, 0.42), 0.4, 2.8)
	M["stain"] = _flat(Color(0.09, 0.085, 0.08), 0.98)
	return M


## 壳外是 Level 0 的黄色空间：背景与雾都压成暖黄，室内靠灯光维持冷白。
static func _tint_env(lv) -> void:
	if lv.env == null:
		return
	var e: Environment = lv.env
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.42, 0.34, 0.15)
	e.fog_enabled = true
	e.fog_light_color = Color(0.66, 0.55, 0.29)
	e.fog_density = 0.0022
	e.fog_aerial_perspective = 0.4
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.58, 0.57, 0.55)
	e.ambient_light_energy = 0.85
	e.ambient_light_sky_contribution = 0.0
	e.tonemap_exposure = 1.05


# =====================================================================================
# 通用几何小工具
# =====================================================================================

## 传四个点，法线自动取「与 want 同侧」的那一面，避免手写绕向写反。
static func _face(b, a: Vector3, bb: Vector3, c: Vector3, d: Vector3, want: Vector3) -> void:
	var n := -(bb - a).cross(c - bb)
	if n.length_squared() < 0.000001:
		return
	n = n.normalized()
	if n.dot(want) < 0.0:
		b.quad(a, d, c, bb, -n)
	else:
		b.quad(a, bb, c, d, n)


## 两点之间的一条扁带（线缆、斜梁）。
static func _strip(b, p0: Vector3, p1: Vector3, w: float, want: Vector3) -> void:
	var dir := (p1 - p0)
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	var side := dir.cross(want)
	if side.length_squared() < 0.001:
		side = dir.cross(Vector3.RIGHT)
	if side.length_squared() < 0.001:
		side = dir.cross(Vector3.UP)
	side = side.normalized() * (w * 0.5)
	_face(b, p0 - side, p0 + side, p1 + side, p1 - side, want)


## 线缆：十字交叉两条带，任何角度都看得见。
static func _cable(b, p0: Vector3, p1: Vector3, w: float) -> void:
	var dir := (p1 - p0)
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	var s1 := dir.cross(Vector3.UP)
	if s1.length_squared() < 0.001:
		s1 = dir.cross(Vector3.RIGHT)
	s1 = s1.normalized()
	var s2 := dir.cross(s1).normalized()
	_strip(b, p0, p1, w, s1)
	_strip(b, p0, p1, w, s2)


## 实体钢梁：沿 p0→p1 的矩形截面，w 沿切向、d 沿 out 方向。
## 穹顶肋与环梁用实体截面，平面条带从下往上看像画在玻璃上的线。
static func _beam3(b, p0: Vector3, p1: Vector3, w: float, d: float, out: Vector3) -> void:
	var dir := (p1 - p0)
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	var n := out.normalized()
	var side := dir.cross(n)
	if side.length_squared() < 0.001:
		side = dir.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var hw := side * (w * 0.5)
	var hd := n * (d * 0.5)
	var a0 := p0 - hw - hd
	var a1 := p0 + hw - hd
	var a2 := p1 + hw - hd
	var a3 := p1 - hw - hd
	var b0 := p0 - hw + hd
	var b1 := p0 + hw + hd
	var b2 := p1 + hw + hd
	var b3 := p1 - hw + hd
	_face(b, a0, a1, a2, a3, -n)
	_face(b, b0, b1, b2, b3, n)
	_face(b, a0, b0, b3, a3, -side)
	_face(b, a1, b1, b2, a2, side)
	_face(b, a0, a1, b1, b0, -dir)
	_face(b, a3, a2, b2, b3, dir)


## 球面点向球心内缩，得到肋与环梁的骨架半径。
static func _sph_in(p: Vector3, cy: float, inset: float) -> Vector3:
	var n := p - Vector3(CX, cy, CZ)
	if n.length_squared() < 0.0001:
		return p
	return p - n.normalized() * inset


## 一块矩形薄板：底边中点在 c，宽 w、高 h；先绕 Y 转 yaw，再向后倒 tilt。
## 板面朝大堂中心，倒塌的隔断从哪个角度看都有一面是亮的。
static func _slab(b, c: Vector3, w: float, h: float, yaw: float, tilt: float) -> void:
	var nrm := Vector3(sin(yaw), 0.0, -cos(yaw))
	if nrm.dot(Vector3(CX - c.x, 0.0, CZ - c.z)) < 0.0:
		nrm = -nrm
	var right := Vector3(cos(yaw), 0.0, sin(yaw)) * (w * 0.5)
	var up := (Vector3.UP * cos(tilt) + nrm * sin(tilt)).normalized() * h
	_face(b, c - right, c + right, c + right + up, c - right + up, nrm)


## 把圆周上的一点投到以 (CX,CZ) 为中心、半宽 half 的方形边上，高度改成 y。
static func _square_edge(p: Vector3, half: float, y: float) -> Vector3:
	var dx := p.x - CX
	var dz := p.z - CZ
	var m := maxf(absf(dx), absf(dz))
	if m < 0.001:
		return Vector3(CX, y, CZ)
	var k := half / m
	return Vector3(CX + dx * k, y, CZ + dz * k)


## 地上一摊水：一圈不规则多边形，深色低粗糙度，能把顶灯拉出一条倒影。
static func _puddle_at(lv, mat: Material, c: Vector3, rx: float, rz: float) -> void:
	var b := GeomLib.Builder.new()
	b.mat = mat
	var n := 12
	for i in range(n):
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var k0 := 0.74 + 0.26 * sin(float(i) * 2.7 + c.x)
		var k1 := 0.74 + 0.26 * sin(float(i + 1) * 2.7 + c.x)
		var p0 := c + Vector3(cos(a0) * rx * k0, 0.0, sin(a0) * rz * k0)
		var p1 := c + Vector3(cos(a1) * rx * k1, 0.0, sin(a1) * rz * k1)
		b.triangle(c, p1, p0, Vector3.UP)
	_commit_vis(lv, b)


## 地面烧灼/油污：比积水更大更哑光，把整片菱形花纹压出深浅。
static func _stain_at(lv, mat: Material, c: Vector3, rx: float, rz: float) -> void:
	var b := GeomLib.Builder.new()
	b.mat = mat
	var n := 16
	for i in range(n):
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var k0 := 0.68 + 0.32 * sin(float(i) * 1.9 + c.z)
		var k1 := 0.68 + 0.32 * sin(float(i + 1) * 1.9 + c.z)
		var p0 := c + Vector3(cos(a0) * rx * k0, 0.0, sin(a0) * rz * k0)
		var p1 := c + Vector3(cos(a1) * rx * k1, 0.0, sin(a1) * rz * k1)
		b.triangle(c, p1, p0, Vector3.UP)
	_commit_vis(lv, b)


static func _commit_glass(lv, b) -> void:
	if b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mi)
	mi.add_child(GeomLib.add_collision(mi))


## 只画不挡路：薄贴片、地标线。
static func _commit_vis(lv, b) -> void:
	if b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mi)


## 沿 X 走向的墙（法线朝 ±Z），holes = [[中心x, 宽, 高], ...]，需按 x 升序。
static func _wall_z(b, z: float, x0: float, x1: float, y0: float, y1: float, th: float, holes: Array) -> void:
	var cur := x0
	for hh in holes:
		var a: float = float(hh[0]) - float(hh[1]) * 0.5
		var c: float = float(hh[0]) + float(hh[1]) * 0.5
		var top: float = float(hh[2])
		if a > cur + 0.01:
			b.box(Vector3(cur, y0, z - th * 0.5), Vector3(a, y1, z + th * 0.5))
		if y0 + top < y1 - 0.01:
			b.box(Vector3(a, y0 + top, z - th * 0.5), Vector3(c, y1, z + th * 0.5))
		cur = c
	if cur < x1 - 0.01:
		b.box(Vector3(cur, y0, z - th * 0.5), Vector3(x1, y1, z + th * 0.5))


## 沿 Z 走向的墙（法线朝 ±X）。
static func _wall_x(b, x: float, z0: float, z1: float, y0: float, y1: float, th: float, holes: Array) -> void:
	var cur := z0
	for hh in holes:
		var a: float = float(hh[0]) - float(hh[1]) * 0.5
		var c: float = float(hh[0]) + float(hh[1]) * 0.5
		var top: float = float(hh[2])
		if a > cur + 0.01:
			b.box(Vector3(x - th * 0.5, y0, cur), Vector3(x + th * 0.5, y1, a))
		if y0 + top < y1 - 0.01:
			b.box(Vector3(x - th * 0.5, y0 + top, a), Vector3(x + th * 0.5, y1, c))
		cur = c
	if cur < z1 - 0.01:
		b.box(Vector3(x - th * 0.5, y0, cur), Vector3(x + th * 0.5, y1, z1))


static func _pane_z(gb, z: float, x0: float, x1: float, h: float) -> void:
	gb.box(Vector3(x0, 0.12, z - 0.025), Vector3(x1, h - 0.22, z + 0.025))


static func _pane_x(gb, x: float, z0: float, z1: float, h: float) -> void:
	gb.box(Vector3(x - 0.025, 0.12, z0), Vector3(x + 0.025, h - 0.22, z1))


static func _mull_z(mb, z: float, x0: float, x1: float, h: float) -> void:
	var x := x0
	while x <= x1 + 0.01:
		mb.box(Vector3(x - 0.06, 0.10, z - 0.09), Vector3(x + 0.06, h - 0.20, z + 0.09))
		x += 2.4
	mb.box(Vector3(x0, 2.32, z - 0.08), Vector3(x1, 2.44, z + 0.08))
	# 高幕墙再加一道横挺，把整排竖框切成上下两段，不再像一排卷帘门
	if h > 5.0:
		mb.box(Vector3(x0, h * 0.64, z - 0.07), Vector3(x1, h * 0.64 + 0.14, z + 0.07))


static func _mull_x(mb, x: float, z0: float, z1: float, h: float) -> void:
	var z := z0
	while z <= z1 + 0.01:
		mb.box(Vector3(x - 0.09, 0.10, z - 0.06), Vector3(x + 0.09, h - 0.20, z + 0.06))
		z += 2.4
	mb.box(Vector3(x - 0.08, 2.32, z0), Vector3(x + 0.08, 2.44, z1))
	if h > 5.0:
		mb.box(Vector3(x - 0.07, h * 0.64, z0), Vector3(x + 0.07, h * 0.64 + 0.14, z1))


## 玻璃幕墙（沿 X 走向）。holes = [[中心, 宽, 门高], ...]，门高缺省 2.9 米，
## 门楣以上自动补玻璃。
static func _glass_z(gb, mb, z: float, x0: float, x1: float, h: float, holes: Array) -> void:
	var cur := x0
	for hh in holes:
		var a: float = float(hh[0]) - float(hh[1]) * 0.5
		var c: float = float(hh[0]) + float(hh[1]) * 0.5
		var dh: float = 2.9 if hh.size() < 3 else float(hh[2])
		if a > cur + 0.05:
			_pane_z(gb, z, cur, a, h)
			_mull_z(mb, z, cur, a, h)
		mb.box(Vector3(a - 0.09, 0.0, z - 0.12), Vector3(a, h, z + 0.12))
		mb.box(Vector3(c, 0.0, z - 0.12), Vector3(c + 0.09, h, z + 0.12))
		mb.box(Vector3(a - 0.09, dh, z - 0.12), Vector3(c + 0.09, dh + 0.18, z + 0.12))
		if h > dh + 0.6:
			gb.box(Vector3(a, dh + 0.18, z - 0.025), Vector3(c, h - 0.22, z + 0.025))
			var mx := (a + c) * 0.5
			mb.box(Vector3(mx - 0.06, dh + 0.18, z - 0.09), Vector3(mx + 0.06, h - 0.22, z + 0.09))
		cur = c
	if x1 > cur + 0.05:
		_pane_z(gb, z, cur, x1, h)
		_mull_z(mb, z, cur, x1, h)
	mb.box(Vector3(x0, 0.0, z - 0.11), Vector3(x1, 0.12, z + 0.11))
	mb.box(Vector3(x0, h - 0.22, z - 0.11), Vector3(x1, h, z + 0.11))


static func _glass_x(gb, mb, x: float, z0: float, z1: float, h: float, holes: Array) -> void:
	var cur := z0
	for hh in holes:
		var a: float = float(hh[0]) - float(hh[1]) * 0.5
		var c: float = float(hh[0]) + float(hh[1]) * 0.5
		var dh: float = 2.9 if hh.size() < 3 else float(hh[2])
		if a > cur + 0.05:
			_pane_x(gb, x, cur, a, h)
			_mull_x(mb, x, cur, a, h)
		mb.box(Vector3(x - 0.12, 0.0, a - 0.09), Vector3(x + 0.12, h, a))
		mb.box(Vector3(x - 0.12, 0.0, c), Vector3(x + 0.12, h, c + 0.09))
		mb.box(Vector3(x - 0.12, dh, a - 0.09), Vector3(x + 0.12, dh + 0.18, c + 0.09))
		if h > dh + 0.6:
			gb.box(Vector3(x - 0.025, dh + 0.18, a), Vector3(x + 0.025, h - 0.22, c))
			var mz := (a + c) * 0.5
			mb.box(Vector3(x - 0.09, dh + 0.18, mz - 0.06), Vector3(x + 0.09, h - 0.22, mz + 0.06))
		cur = c
	if z1 > cur + 0.05:
		_pane_x(gb, x, cur, z1, h)
		_mull_x(mb, x, cur, z1, h)
	mb.box(Vector3(x - 0.11, 0.0, z0), Vector3(x + 0.11, 0.12, z1))
	mb.box(Vector3(x - 0.11, h - 0.22, z0), Vector3(x + 0.11, h, z1))


# =====================================================================================
# 地面与球壳
# =====================================================================================

static func _build_floor(lv, M: Dictionary) -> void:
	var fb := GeomLib.Builder.new()
	fb.mat = lv._pbr("brushed_concrete_04", 2.0, Color(0.56, 0.53, 0.49))
	fb.box(Vector3(0.0, -0.7, 0.0), Vector3(96.0, 0.0, 96.0), 4 | 8)
	lv._commit_boxes(fb)

	# 壳内比房间区大得多：外圈再铺一层金属甲板，越过 9 米基座墙也看不到虚空。
	var db := GeomLib.Builder.new()
	db.mat = M["metal_dark"]
	db.box(Vector3(-36.0, -1.0, -36.0), Vector3(132.0, -0.04, 132.0), 4)
	lv._commit_boxes(db)

	# 大堂地面金属板（只做视觉，不挡路）
	var pb := GeomLib.Builder.new()
	pb.mat = M["metal"]
	pb.box(Vector3(24.5, 0.0, 24.5), Vector3(71.5, 0.014, 71.5), 4)
	_commit_vis(lv, pb)

	# 黄色警戒线，标出大堂四边
	var lb := GeomLib.Builder.new()
	lb.mat = M["line"]
	var y := 0.02
	lb.box(Vector3(25.5, y, 25.5), Vector3(70.5, y + 0.008, 25.68))
	lb.box(Vector3(25.5, y, 70.32), Vector3(70.5, y + 0.008, 70.5))
	lb.box(Vector3(25.5, y, 25.68), Vector3(25.68, y + 0.008, 70.32))
	lb.box(Vector3(70.32, y, 25.68), Vector3(70.5, y + 0.008, 70.32))
	_commit_vis(lv, lb)

	# 中央地面标线：一个大圆 + 四条短放射线，把空场地分出中心区
	var cb := GeomLib.Builder.new()
	cb.mat = M["line"]
	for i in range(48):
		var a0 := TAU * float(i) / 48.0
		var a1 := TAU * float(i + 1) / 48.0
		var p0 := Vector3(CX + cos(a0) * 13.8, 0.026, CZ + sin(a0) * 13.8)
		var p1 := Vector3(CX + cos(a1) * 13.8, 0.026, CZ + sin(a1) * 13.8)
		var q0 := Vector3(CX + cos(a0) * 14.3, 0.026, CZ + sin(a0) * 14.3)
		var q1 := Vector3(CX + cos(a1) * 14.3, 0.026, CZ + sin(a1) * 14.3)
		_face(cb, p0, p1, q1, q0, Vector3.UP)
	for k in range(4):
		var a := TAU * float(k) / 4.0 + PI * 0.25
		var r0 := Vector3(CX + cos(a) * 14.6, 0.026, CZ + sin(a) * 14.6)
		var r1 := Vector3(CX + cos(a) * 18.4, 0.026, CZ + sin(a) * 18.4)
		var sd := Vector3(-sin(a), 0.0, cos(a)) * 0.22
		_face(cb, r0 - sd, r0 + sd, r1 + sd, r1 - sd, Vector3.UP)
	_commit_vis(lv, cb)


static func _build_shell(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["metal"]

	# 8 米厚的基座墙（壳体截面），9 米高
	wb.box(Vector3(0.0, 0.0, 0.0), Vector3(96.0, BASE_H, 8.0))
	wb.box(Vector3(0.0, 0.0, 88.0), Vector3(96.0, BASE_H, 96.0))
	wb.box(Vector3(0.0, 0.0, 8.0), Vector3(8.0, BASE_H, 88.0))
	wb.box(Vector3(88.0, 0.0, 8.0), Vector3(96.0, BASE_H, 88.0))

	# 墙顶走道压边
	wb.box(Vector3(0.0, BASE_H, 0.0), Vector3(9.2, BASE_H + 0.35, 9.2))
	wb.box(Vector3(86.8, BASE_H, 0.0), Vector3(96.0, BASE_H + 0.35, 9.2))
	wb.box(Vector3(0.0, BASE_H, 86.8), Vector3(9.2, BASE_H + 0.35, 96.0))
	wb.box(Vector3(86.8, BASE_H, 86.8), Vector3(96.0, BASE_H + 0.35, 96.0))
	wb.box(Vector3(0.0, BASE_H, 9.2), Vector3(9.2, BASE_H + 0.35, 86.8))
	wb.box(Vector3(86.8, BASE_H, 9.2), Vector3(96.0, BASE_H + 0.35, 86.8))
	wb.box(Vector3(9.2, BASE_H, 0.0), Vector3(86.8, BASE_H + 0.35, 9.2))
	wb.box(Vector3(9.2, BASE_H, 86.8), Vector3(86.8, BASE_H + 0.35, 96.0))

	# 墙顶护栏（走道在壳体顶上）
	var p := 8.0
	while p <= 88.0:
		wb.box(Vector3(8.0, BASE_H, p - 0.06), Vector3(8.16, BASE_H + 1.0, p + 0.06))
		wb.box(Vector3(87.84, BASE_H, p - 0.06), Vector3(88.0, BASE_H + 1.0, p + 0.06))
		p += 8.0
	p = 16.0
	while p <= 80.0:
		wb.box(Vector3(p - 0.06, BASE_H, 8.0), Vector3(p + 0.06, BASE_H + 1.0, 8.16))
		wb.box(Vector3(p - 0.06, BASE_H, 87.84), Vector3(p + 0.06, BASE_H + 1.0, 88.0))
		p += 8.0
	wb.box(Vector3(8.0, BASE_H + 0.92, 8.0), Vector3(88.0, BASE_H + 1.02, 8.16))
	wb.box(Vector3(8.0, BASE_H + 0.92, 87.84), Vector3(88.0, BASE_H + 1.02, 88.0))
	wb.box(Vector3(8.0, BASE_H + 0.92, 8.16), Vector3(8.16, BASE_H + 1.02, 87.84))
	wb.box(Vector3(87.84, BASE_H + 0.92, 8.16), Vector3(88.0, BASE_H + 1.02, 87.84))

	lv._commit_boxes(wb)

	# 四角的实心支撑墩，顶面与基座墙齐平
	var cb := GeomLib.Builder.new()
	cb.mat = M["wall"]
	cb.box(Vector3(8.0, 0.0, 8.0), Vector3(24.0, BASE_H, 24.0))
	cb.box(Vector3(72.0, 0.0, 8.0), Vector3(88.0, BASE_H, 24.0))
	cb.box(Vector3(8.0, 0.0, 72.0), Vector3(24.0, BASE_H, 88.0))
	cb.box(Vector3(72.0, 0.0, 72.0), Vector3(88.0, BASE_H, 88.0))
	lv._commit_boxes(cb)


## 球壳：32 边、10 层的球面穹顶。球心 (48, 16.38, 48)、半径 40.62 米，
## 底圈半径 40 米压在 8 米厚基座墙顶的内缘，冠顶 57 米。
## 玻璃外保留 Level 0 的黄色雾光，并加一圈圈水平楼板剪影；
## 壳内肋与环梁都做成有厚度的实体，从大堂抬头能看出球面分段。
static func _build_dome(lv, M: Dictionary) -> void:
	var seg := 32
	var cy := SHELL_CY
	var rr := SHELL_R
	var rings := 10
	var pr: Array = []
	var py: Array = []
	for k in range(rings + 1):
		var th: float = -0.1752 + (PI * 0.5 + 0.1752) * float(k) / float(rings)
		pr.append(maxf(rr * cos(th), 0.0))
		py.append(cy + rr * sin(th))

	var gb := GeomLib.Builder.new()
	gb.mat = M["glass_shell"]
	var gw := GeomLib.Builder.new()
	gw.mat = M["glass_shell_low"]
	var mb := GeomLib.Builder.new()
	mb.mat = M["metal_dark"]
	var rb := GeomLib.Builder.new()
	rb.mat = M["metal"]

	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		for t in range(pr.size() - 1):
			# 西侧底圈撕开一格，露出壳外的黄色雾光与叠层楼板
			if i == 16 and t == 0:
				continue
			var r0: float = pr[t]
			var r1: float = pr[t + 1]
			var y0: float = py[t]
			var y1: float = py[t + 1]
			var p00 := Vector3(CX + cos(a0) * r0, y0, CZ + sin(a0) * r0)
			var p10 := Vector3(CX + cos(a1) * r0, y0, CZ + sin(a1) * r0)
			var p11 := Vector3(CX + cos(a1) * r1, y1, CZ + sin(a1) * r1)
			var p01 := Vector3(CX + cos(a0) * r1, y1, CZ + sin(a0) * r1)
			var mid := (p00 + p11) * 0.5
			var want := Vector3(CX - mid.x, cy - mid.y, CZ - mid.z)
			if t < 3:
				_face(gw, p00, p10, p11, p01, want)
			else:
				_face(gb, p00, p10, p11, p01, want)

	# 径向肋：偶数边是主肋，正对四角的方向加宽；奇数边是细肋。
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		if i % 2 == 0:
			var wide: bool = (i % 8) == 0
			var w: float = 1.30 if wide else 0.52
			var d: float = 1.15 if wide else 0.82
			for t in range(pr.size() - 1):
				var q0 := Vector3(CX + cos(a0) * float(pr[t]), float(py[t]), CZ + sin(a0) * float(pr[t]))
				var q1 := Vector3(CX + cos(a0) * float(pr[t + 1]), float(py[t + 1]), CZ + sin(a0) * float(pr[t + 1]))
				var qi0 := _sph_in(q0, cy, 0.55)
				var qi1 := _sph_in(q1, cy, 0.55)
				var qm := (qi0 + qi1) * 0.5
				var out := (qm - Vector3(CX, cy, CZ)).normalized()
				_beam3(mb, qi0, qi1, w, d, out)
		else:
			for t in range(pr.size() - 1):
				var q0 := Vector3(CX + cos(a0) * float(pr[t]), float(py[t]), CZ + sin(a0) * float(pr[t]))
				var q1 := Vector3(CX + cos(a0) * float(pr[t + 1]), float(py[t + 1]), CZ + sin(a0) * float(pr[t + 1]))
				var qi0 := _sph_in(q0, cy, 0.35)
				var qi1 := _sph_in(q1, cy, 0.35)
				var qm := (qi0 + qi1) * 0.5
				var out := (qm - Vector3(CX, cy, CZ)).normalized()
				_beam3(mb, qi0, qi1, 0.20, 0.42, out)

	# 纬向环梁：底圈最厚，每三层加厚，其余细环。
	for t in range(pr.size()):
		var rw: float = pr[t]
		var yy: float = py[t]
		var bw: float = 1.55 if t == 0 else (0.92 if t % 3 == 0 else 0.34)
		var bd: float = 1.35 if t == 0 else (0.80 if t % 3 == 0 else 0.42)
		var ins: float = 0.80 if t == 0 else 0.55
		for i in range(seg):
			var a0 := TAU * float(i) / float(seg)
			var a1 := TAU * float(i + 1) / float(seg)
			var p0 := Vector3(CX + cos(a0) * rw, yy, CZ + sin(a0) * rw)
			var p1 := Vector3(CX + cos(a1) * rw, yy, CZ + sin(a1) * rw)
			var q0 := _sph_in(p0, cy, ins)
			var q1 := _sph_in(p1, cy, ins)
			var qm := (q0 + q1) * 0.5
			var out := (qm - Vector3(CX, cy, CZ)).normalized()
			_beam3(rb, q0, q1, bw, bd, out)

	# 节点板：主肋与厚环梁相交处加方形节点，远看像球面网架。
	var nb := GeomLib.Builder.new()
	nb.mat = M["metal"]
	for t in [0, 3, 6, 9]:
		var rw2: float = pr[t]
		var yy2: float = py[t]
		for i in range(0, seg, 4):
			var a := TAU * float(i) / float(seg)
			var p := Vector3(CX + cos(a) * rw2, yy2, CZ + sin(a) * rw2)
			var q := _sph_in(p, cy, 0.85)
			var out := (q - Vector3(CX, cy, CZ)).normalized()
			var tangent := Vector3(-sin(a), 0.0, cos(a))
			_beam3(nb, q - tangent * 0.45, q + tangent * 0.45, 0.90, 0.90, out)

	# 维护环廊：穹顶底圈内侧一圈窄马道，给大厅一个尺度参照。
	var gal := GeomLib.Builder.new()
	gal.mat = M["metal_dark"]
	var gyr := 38.9
	var gyy := 10.35
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := Vector3(CX + cos(a0) * gyr, gyy, CZ + sin(a0) * gyr)
		var p1 := Vector3(CX + cos(a1) * gyr, gyy, CZ + sin(a1) * gyr)
		var qm := (p0 + p1) * 0.5
		var out := (qm - Vector3(CX, cy, CZ)).normalized()
		_beam3(gal, p0, p1, 0.14, 1.50, out)
	for i in range(0, seg, 2):
		var a := TAU * float(i) / float(seg)
		var base := Vector3(CX + cos(a) * (gyr - 0.65), gyy + 0.05, CZ + sin(a) * (gyr - 0.65))
		var top := base + Vector3(0.0, 1.05, 0.0)
		var out2 := (base - Vector3(CX, cy, CZ)).normalized()
		_beam3(gal, base, top, 0.07, 0.07, out2)
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := Vector3(CX + cos(a0) * (gyr - 0.65), gyy + 1.10, CZ + sin(a0) * (gyr - 0.65))
		var p1 := Vector3(CX + cos(a1) * (gyr - 0.65), gyy + 1.10, CZ + sin(a1) * (gyr - 0.65))
		var out3 := ((p0 + p1) * 0.5 - Vector3(CX, cy, CZ)).normalized()
		_beam3(gal, p0, p1, 0.07, 0.07, out3)

	# 壳外的 Level 0：一圈圈水平楼板叠在玻璃外，黄色雾里只剩剪影。
	var ob := GeomLib.Builder.new()
	ob.mat = M["metal_dark"]
	for k in range(6):
		var yy3: float = 11.0 + float(k) * 8.0
		var rr0: float = 42.2
		var rr1: float = 57.0 - float(k) * 1.4
		for i in range(seg):
			if (i + k * 3) % 7 == 0:
				continue
			var a0 := TAU * float(i) / float(seg)
			var a1 := TAU * float(i + 1) / float(seg)
			var am := (a0 + a1) * 0.5
			var p0 := Vector3(CX + cos(a0) * ((rr0 + rr1) * 0.5), yy3, CZ + sin(a0) * ((rr0 + rr1) * 0.5))
			var p1 := Vector3(CX + cos(a1) * ((rr0 + rr1) * 0.5), yy3, CZ + sin(a1) * ((rr0 + rr1) * 0.5))
			var out := Vector3(cos(am), 0.0, sin(am))
			_beam3(ob, p0, p1, 0.55, rr1 - rr0, out)
		for i in range(0, seg, 4):
			var a := TAU * float(i) / float(seg)
			var c0 := Vector3(CX + cos(a) * 44.0, yy3, CZ + sin(a) * 44.0)
			var c1 := Vector3(CX + cos(a) * 44.0, yy3 + 8.0, CZ + sin(a) * 44.0)
			var out2 := Vector3(cos(a), 0.0, sin(a))
			_beam3(ob, c0, c1, 0.50, 0.50, out2)
	var ol := GeomLib.Builder.new()
	ol.mat = M["lamp_warm"]
	for k in range(6):
		var yy4: float = 10.65 + float(k) * 8.0
		for i in range(0, seg, 4):
			var a := TAU * float(i + 1) / float(seg)
			var p := Vector3(CX + cos(a) * 43.4, yy4, CZ + sin(a) * 43.4)
			ol.box(Vector3(p.x - 0.30, p.y - 0.05, p.z - 0.30), Vector3(p.x + 0.30, p.y + 0.05, p.z + 0.30))

	# 撕口边缘的残肋与垂缆
	var torn := GeomLib.Builder.new()
	torn.mat = M["metal_dark"]
	var t0 := Vector3(CX + cos(TAU * 16.0 / 32.0) * 39.7, 9.45, CZ + sin(TAU * 16.0 / 32.0) * 39.7)
	var t1 := Vector3(CX + cos(TAU * 17.0 / 32.0) * 39.7, 9.45, CZ + sin(TAU * 17.0 / 32.0) * 39.7)
	_beam3(torn, t0, t1, 0.22, 0.35, Vector3(-1.0, 0.0, 0.0))
	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	for k in range(6):
		var a: float = TAU * 16.0 / 32.0 + lv.rng.randf_range(-0.16, 0.16)
		var p0 := Vector3(CX + cos(a) * 39.6, lv.rng.randf_range(9.6, 15.0), CZ + sin(a) * 39.6)
		var p1 := Vector3(p0.x + lv.rng.randf_range(-0.8, 0.8), lv.rng.randf_range(2.2, 6.0), p0.z + lv.rng.randf_range(-0.8, 0.8))
		_cable(cab, p0, p1, 0.10)

	_commit_glass(lv, gb)
	_commit_glass(lv, gw)
	_commit_vis(lv, mb)
	_commit_vis(lv, rb)
	_commit_vis(lv, nb)
	_commit_vis(lv, gal)
	_commit_vis(lv, ob)
	_commit_vis(lv, ol)
	_commit_vis(lv, torn)
	_commit_vis(lv, cab)

	# 天顶冠
	var crown := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 3.6
	cm.bottom_radius = 7.2
	cm.height = 1.5
	cm.material = M["metal_dark"]
	crown.mesh = cm
	crown.position = Vector3(CX, 57.3, CZ)
	lv.add_child(crown)


## 壳内衬：从房间顶上方 7 米的方形内圈斜收到穹顶底圈（r=40，9.3 米），
## 封住房间上方的空腔，也把"壳体厚达数十个街区"的体量做出来。
static func _build_cove(lv, M: Dictionary) -> void:
	var seg := 32
	var half := 24.0
	var y_in := 7.0
	var y_out := 9.3
	var cb := GeomLib.Builder.new()
	cb.mat = M["metal_dark"]
	var sb := GeomLib.Builder.new()
	sb.mat = M["metal"]
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := Vector3(CX + cos(a0) * 40.0, y_out, CZ + sin(a0) * 40.0)
		var p1 := Vector3(CX + cos(a1) * 40.0, y_out, CZ + sin(a1) * 40.0)
		var q0 := _square_edge(p0, half, y_in)
		var q1 := _square_edge(p1, half, y_in)
		_face(cb, q0, q1, p1, p0, Vector3(0.0, -1.0, 0.0))
		# 径向加强肋：把锥面分成 32 段，壳体看起来是分块的
		var qm := (q0 + q1) * 0.5
		var out := Vector3(qm.x - CX, 0.0, qm.z - CZ).normalized()
		_beam3(sb, q0, p0, 0.30, 0.55, out)
		# 底圈檐口：一圈金属环压住锥面与玻璃的接缝
		var m0 := Vector3(CX + cos(a0) * 39.35, 8.85, CZ + sin(a0) * 39.35)
		var m1 := Vector3(CX + cos(a1) * 39.35, 8.85, CZ + sin(a1) * 39.35)
		var mm := (m0 + m1) * 0.5
		_beam3(sb, m0, m1, 0.95, 0.85, Vector3(CX - mm.x, 0.0, CZ - mm.z).normalized())
		# 第二道压边，低一圈，接缝处有两层檐口
		var n0 := Vector3(CX + cos(a0) * 38.55, 8.35, CZ + sin(a0) * 38.55)
		var n1 := Vector3(CX + cos(a1) * 38.55, 8.35, CZ + sin(a1) * 38.55)
		var nm := (n0 + n1) * 0.5
		_beam3(sb, n0, n1, 0.55, 0.65, Vector3(CX - nm.x, 0.0, CZ - nm.z).normalized())
	_commit_vis(lv, cb)
	_commit_vis(lv, sb)

	# 房间上方的过梁带：把 7 米线拉直，四面在大堂这一侧都有实体墙
	var fb := GeomLib.Builder.new()
	fb.mat = M["metal"]
	fb.box(Vector3(24.0, 6.5, 23.8), Vector3(72.0, 7.0, 24.2))
	fb.box(Vector3(71.8, 4.5, 24.0), Vector3(72.2, 7.0, 72.0))
	fb.box(Vector3(24.0, 5.95, 71.8), Vector3(72.0, 7.0, 72.2))
	fb.box(Vector3(23.8, 4.2, 24.0), Vector3(24.2, 7.0, 72.0))
	lv._commit_boxes(fb)

	# 连续檐带：再压一条通长的边，房间顶与壳体的接缝不会漏出壳外雾光
	var gb2 := GeomLib.Builder.new()
	gb2.mat = M["metal_dark"]
	gb2.box(Vector3(23.85, 6.30, 23.85), Vector3(72.15, 7.08, 24.12))
	gb2.box(Vector3(23.85, 6.30, 71.88), Vector3(72.15, 7.08, 72.15))
	gb2.box(Vector3(23.85, 6.30, 24.12), Vector3(24.12, 7.08, 71.88))
	gb2.box(Vector3(71.88, 6.30, 24.12), Vector3(72.15, 7.08, 71.88))
	# 檐带上的竖向分缝，远看是一排压型钢板
	var x2 := 24.0
	while x2 <= 72.0:
		gb2.box(Vector3(x2 - 0.04, 6.30, 23.82), Vector3(x2 + 0.04, 7.08, 23.88))
		gb2.box(Vector3(x2 - 0.04, 6.30, 72.12), Vector3(x2 + 0.04, 7.08, 72.18))
		x2 += 2.4
	var z2 := 24.0
	while z2 <= 72.0:
		gb2.box(Vector3(23.82, 6.30, z2 - 0.04), Vector3(23.88, 7.08, z2 + 0.04))
		gb2.box(Vector3(72.12, 6.30, z2 - 0.04), Vector3(72.18, 7.08, z2 + 0.04))
		z2 += 2.4
	lv._commit_boxes(gb2)

	# 西侧檐带下挂下来的整束电缆，和损坏区连成一片
	var cab2 := GeomLib.Builder.new()
	cab2.mat = M["cable"]
	for k in range(12):
		var zz := 24.6 + float(k) * 3.9
		var p0 := Vector3(23.9, 6.3, zz)
		var p1 := Vector3(23.4 + lv.rng.randf_range(-0.4, 0.4), lv.rng.randf_range(2.4, 5.2), zz + lv.rng.randf_range(-0.6, 0.6))
		_cable(cab2, p0, p1, 0.055)
	_commit_vis(lv, cab2)


static func _build_atrium(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["metal"]
	for c in [[32.0, 32.0], [64.0, 32.0], [32.0, 64.0], [64.0, 64.0]]:
		var x: float = c[0]
		var z: float = c[1]
		wb.box(Vector3(x - 0.8, 0.0, z - 0.8), Vector3(x + 0.8, 14.0, z + 0.8))
		wb.box(Vector3(x - 1.5, 13.2, z - 1.5), Vector3(x + 1.5, 14.0, z + 1.5))
		wb.box(Vector3(x - 1.1, 0.0, z - 1.1), Vector3(x + 1.1, 0.5, z + 1.1))
	lv._commit_boxes(wb)

	# 吊在大堂上方的灯环
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 8.7
	rm.outer_radius = 9.3
	rm.rings = 48
	rm.ring_segments = 8
	rm.material = M["metal"]
	ring.mesh = rm
	ring.position = Vector3(CX, 13.4, CZ)
	lv.add_child(ring)

	var lb := GeomLib.Builder.new()
	lb.mat = M["lamp_warm"]
	for i in range(8):
		var ang := TAU * float(i) / 8.0
		var lx := CX + cos(ang) * 9.0
		var lz := CZ + sin(ang) * 9.0
		lb.box(Vector3(lx - 0.55, 13.0, lz - 0.28), Vector3(lx + 0.55, 13.16, lz + 0.28))
	_commit_vis(lv, lb)

	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	for i in range(4):
		var ang := TAU * float(i) / 4.0
		var p0 := Vector3(CX + cos(ang) * 9.0, 13.4, CZ + sin(ang) * 9.0)
		var p1 := Vector3(CX + cos(ang) * 9.0, 30.0, CZ + sin(ang) * 9.0)
		_cable(cab, p0, p1, 0.07)
	_commit_vis(lv, cab)


## 大堂陈设：破损长椅、倒塌隔断、施工围挡、倒下的灯架、积水与散落碎片。
## 48×48 米的大厅需要前景、中景、远景三层，才不会像一个空机库。
static func _build_atrium_dress(lv, M: Dictionary) -> void:
	var mb := GeomLib.Builder.new()
	mb.mat = M["metal_dark"]
	var wb := GeomLib.Builder.new()
	wb.mat = M["wood"]
	var yb := GeomLib.Builder.new()
	yb.mat = M["barrier"]
	var kb := GeomLib.Builder.new()
	kb.mat = M["cable"]
	var pb := GeomLib.Builder.new()
	pb.mat = M["panel"]

	# --- 倒塌的隔断：一块斜靠、一块半倒、一块平躺 ---
	_slab(pb, Vector3(36.4, 0.0, 58.2), 3.4, 2.3, 0.38, 0.52)
	_slab(pb, Vector3(29.0, 0.0, 34.6), 2.6, 2.0, 2.4, 0.30)
	_face(pb, Vector3(45.2, 0.06, 55.0), Vector3(48.0, 0.06, 55.6),
		Vector3(47.7, 0.06, 57.2), Vector3(44.9, 0.06, 56.6), Vector3(0.0, 1.0, 0.0))
	# 隔断的边框立柱，斜板才有厚度
	for it in [[36.4, 58.2, 0.38, 1.7, 2.3], [29.0, 34.6, 2.4, 1.3, 2.0]]:
		var bx: float = it[0]
		var bz: float = it[1]
		var byaw: float = it[2]
		var bh: float = it[3]
		var rx := cos(byaw) * bh
		var rz := sin(byaw) * bh
		kb.box(Vector3(bx - rx - 0.05, 0.0, bz - rz - 0.05), Vector3(bx - rx + 0.05, float(it[4]) * 0.9, bz - rz + 0.05))
		kb.box(Vector3(bx + rx - 0.05, 0.0, bz + rz - 0.05), Vector3(bx + rx + 0.05, float(it[4]) * 0.9, bz + rz + 0.05))

	# --- 施工围挡：黄黑护栏围着西侧的塌方，再加两块整面围挡 ---
	var guards := [[39.6, 37.6, PI * 0.5], [39.6, 44.4, PI * 0.5], [33.8, 47.0, 0.0], [29.4, 47.0, 0.0]]
	for g in guards:
		var gx: float = g[0]
		var gz: float = g[1]
		var gyaw: float = g[2]
		yb.box_rot(Vector3(gx, 0.92, gz), Vector3(2.0, 1.1, 0.07), gyaw)
		for s in range(3):
			var off := (float(s) - 1.0) * 0.55
			kb.box_rot(Vector3(gx + cos(gyaw) * off, 0.92, gz + sin(gyaw) * off), Vector3(0.14, 1.06, 0.10), gyaw)
		kb.box_rot(Vector3(gx - cos(gyaw) * 0.85, 0.18, gz - sin(gyaw) * 0.85), Vector3(0.30, 0.36, 0.60), gyaw)
		kb.box_rot(Vector3(gx + cos(gyaw) * 0.85, 0.18, gz + sin(gyaw) * 0.85), Vector3(0.30, 0.36, 0.60), gyaw)
	yb.box_rot(Vector3(30.8, 1.05, 56.2), Vector3(2.6, 2.1, 0.10), PI * 0.5)
	kb.box_rot(Vector3(30.8, 2.14, 56.2), Vector3(2.6, 0.18, 0.12), PI * 0.5)
	yb.box_rot(Vector3(30.9, 0.55, 59.4), Vector3(2.6, 1.1, 0.10), PI * 0.5)

	# --- 断掉的长椅：一半还立着，一半翻在地上 ---
	wb.box_rot(Vector3(41.6, 0.44, 64.4), Vector3(2.0, 0.07, 0.18), 0.42)
	wb.box_rot(Vector3(42.2, 0.50, 64.0), Vector3(1.3, 0.07, 0.16), 0.78)
	mb.box_rot(Vector3(40.8, 0.22, 64.6), Vector3(0.14, 0.44, 0.5), 0.42)
	mb.box_rot(Vector3(43.4, 0.10, 64.2), Vector3(0.14, 0.20, 0.5), 1.9)
	wb.box_rot(Vector3(50.4, 0.06, 62.0), Vector3(1.8, 0.08, 0.16), 0.2)

	# --- 倒下的灯架：一截桁架斜躺在地上，末端还挂着破灯管 ---
	var t0 := Vector3(54.4, 0.30, 60.2)
	var t1 := Vector3(60.6, 0.16, 62.6)
	var truss_up := Vector3(0.0, 0.55, 0.0)
	for k in range(5):
		var f0 := float(k) / 5.0
		var f1 := float(k + 1) / 5.0
		var a0 := t0.lerp(t1, f0)
		var a1 := t0.lerp(t1, f1)
		_cable(kb, a0, a1, 0.10)
		_cable(kb, a0 + truss_up, a1 + truss_up, 0.10)
		if k % 2 == 0:
			_cable(kb, a0, a1 + truss_up, 0.05)
		else:
			_cable(kb, a0 + truss_up, a1, 0.05)
	var lamp := GeomLib.Builder.new()
	lamp.mat = M["lamp_white"]
	lamp.box_rot(Vector3(60.9, 0.62, 62.7), Vector3(1.4, 0.10, 0.22), -0.4)
	var lmi: MeshInstance3D = lamp.build(lamp.mat)
	lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(lmi)

	# --- 散落碎片与积水 ---
	_debris(lv, M["debris"], 36.6, 52.0, 4.2, 4.0, 90)
	_debris(lv, M["debris"], 60.0, 28.0, 3.4, 2.4, 60)
	_debris(lv, M["rust"], 28.6, 66.0, 2.6, 3.0, 45)
	_puddle_at(lv, M["puddle"], Vector3(50.6, 0.03, 44.2), 2.1, 1.5)
	_puddle_at(lv, M["puddle"], Vector3(33.4, 0.03, 58.6), 1.2, 0.9)
	_puddle_at(lv, M["puddle"], Vector3(62.4, 0.03, 52.4), 1.6, 1.1)
	_puddle_at(lv, M["puddle"], Vector3(45.6, 0.03, 30.4), 1.0, 0.7)

	# --- 现成模型：长椅、货架、周转箱、锥桶、灭火器 ---
	var props := PropBatchLib.new()
	props.add("prop_bench_wood", Vector3(29.6, 0.0, 44.4), 0.15, false)
	props.add("prop_bench_wood", Vector3(66.2, 0.0, 30.4), -1.25, false)
	props.add("prop_traffic_cone", Vector3(38.0, 0.0, 36.6), 0.0, false)
	props.add("prop_traffic_cone", Vector3(41.4, 0.0, 47.4), 0.0, false)
	props.add("prop_traffic_cone", Vector3(32.0, 0.0, 49.6), 0.0, false)
	props.add("prop_extinguisher_kr", Vector3(26.4, 0.0, 30.0), 0.0, false)
	props.add("prop_crate_wood", Vector3(69.0, 0.0, 68.4), 0.3, false)
	props.add("prop_crate_wood", Vector3(68.2, 0.0, 69.8), -0.2, false)
	props.add("prop_box_cardboard", Vector3(68.8, 0.0, 70.6), 0.6, false)
	props.add("prop_hand_truck", Vector3(66.0, 0.0, 66.4), 0.9, false)
	props.add("prop_shelf_metal", Vector3(26.8, 0.0, 40.2), PI * 0.5, false)
	props.flush(lv)

	lv._commit_boxes(mb)
	lv._commit_boxes(wb)
	lv._commit_boxes(yb)
	lv._commit_boxes(kb)
	lv._commit_boxes(pb)


# =====================================================================================
# 北侧：三间玻璃幕墙卧室
# =====================================================================================


## 大堂东侧一段断掉的天桥：玩家一出门就正对的损坏区。
static func _build_wreck(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["metal"]
	# 两段桥面，中间 4 米断口
	wb.box(Vector3(50.0, 5.5, 30.0), Vector3(58.0, 5.72, 33.2))
	wb.box(Vector3(62.0, 5.5, 30.0), Vector3(68.0, 5.72, 33.2))
	# 断口两侧的翘起残板
	wb.box(Vector3(57.55, 5.26, 30.3), Vector3(58.0, 5.50, 31.5))
	wb.box(Vector3(62.0, 5.18, 31.7), Vector3(62.5, 5.50, 32.9))
	wb.box(Vector3(57.8, 5.36, 32.2), Vector3(58.0, 5.50, 33.0))
	# 桥面下的边梁，让断口看得出厚度
	wb.box(Vector3(50.0, 5.20, 29.9), Vector3(58.0, 5.50, 30.1))
	wb.box(Vector3(50.0, 5.20, 33.1), Vector3(58.0, 5.50, 33.3))
	wb.box(Vector3(62.0, 5.20, 29.9), Vector3(68.0, 5.50, 30.1))
	wb.box(Vector3(62.0, 5.20, 33.1), Vector3(68.0, 5.50, 33.3))
	# 支撑柱
	wb.box(Vector3(51.4, 0.0, 31.2), Vector3(52.2, 5.2, 32.0))
	wb.box(Vector3(65.8, 0.0, 31.2), Vector3(66.6, 5.2, 32.0))

	# 栏杆立柱（断口处整段缺失）
	var x := 50.4
	while x <= 67.8:
		if x < 57.4 or x > 62.6:
			wb.box(Vector3(x - 0.06, 5.72, 29.94), Vector3(x + 0.06, 6.78, 30.06))
			wb.box(Vector3(x - 0.06, 5.72, 33.14), Vector3(x + 0.06, 6.78, 33.26))
		x += 1.6
	# 上扶手（断口处断开，断头下垂）
	wb.box(Vector3(50.0, 6.68, 29.93), Vector3(57.4, 6.80, 30.07))
	wb.box(Vector3(62.6, 6.68, 29.93), Vector3(68.0, 6.80, 30.07))
	wb.box(Vector3(50.0, 6.68, 33.13), Vector3(57.4, 6.80, 33.27))
	lv._commit_boxes(wb)

	# 断口垂下来的线缆与钢筋
	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	for k in range(9):
		var sx: float = 57.7 + lv.rng.randf_range(-0.25, 0.5)
		var sz: float = 30.4 + lv.rng.randf_range(0.0, 2.6)
		_cable(cab, Vector3(sx, 5.5, sz), Vector3(sx + lv.rng.randf_range(-1.1, 1.1), lv.rng.randf_range(1.3, 3.2), sz + lv.rng.randf_range(-1.1, 1.1)), 0.13)
	for k in range(6):
		var sx2: float = 62.0 + lv.rng.randf_range(-0.4, 0.4)
		var sz2: float = 30.4 + lv.rng.randf_range(0.0, 2.6)
		_cable(cab, Vector3(sx2, 5.5, sz2), Vector3(sx2 + lv.rng.randf_range(-0.9, 0.9), lv.rng.randf_range(1.5, 3.4), sz2 + lv.rng.randf_range(-0.9, 0.9)), 0.13)
	# 两条撕开的钢带
	_cable(cab, Vector3(57.8, 5.4, 31.2), Vector3(56.4, 2.2, 31.8), 0.35)
	_cable(cab, Vector3(62.2, 5.3, 32.4), Vector3(63.6, 2.6, 33.0), 0.32)
	_commit_vis(lv, cab)

	# 断口火花
	var spark := GeomLib.Builder.new()
	spark.mat = M["lamp_orange"]
	spark.box(Vector3(57.72, 5.40, 30.9), Vector3(57.98, 5.66, 31.16))
	spark.box(Vector3(62.02, 5.32, 32.3), Vector3(62.28, 5.58, 32.56))
	var smi: MeshInstance3D = spark.build(spark.mat)
	smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(smi)

	var l: OmniLight3D = lv._make_light(Vector3(60.0, 4.4, 31.6), false)
	l.light_color = Color(0.66, 0.80, 0.96)
	l.light_energy = 2.0
	l.omni_range = 16.0
	var fl := Flicker.new()
	fl.base = 2.1
	fl.lights.append(l)
	fl.meshes.append(smi)
	lv.add_child(fl)

	_debris(lv, M["debris"], 60.0, 32.0, 5.5, 4.0, 110)
	_debris(lv, M["rust"], 56.5, 33.0, 3.0, 2.0, 30)



## 大堂西侧地面塌方：断柱、塌落的天花板、从穹顶垂下的线缆与冷色闪灯。
static func _build_collapse(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["metal_dark"]
	# 两根折断的立柱
	wb.box(Vector3(33.2, 0.0, 39.4), Vector3(34.0, 2.2, 40.2))
	wb.box(Vector3(33.0, 2.2, 39.2), Vector3(34.2, 2.5, 40.4))
	wb.box(Vector3(37.4, 0.0, 43.2), Vector3(38.2, 1.1, 44.0))
	# 塌下来的顶板斜靠在地上
	wb.box(Vector3(34.6, 0.0, 40.6), Vector3(37.4, 0.35, 43.0))
	wb.box(Vector3(35.0, 0.35, 40.9), Vector3(36.8, 0.6, 42.6))
	# 一截歪掉的钢梁
	wb.box(Vector3(35.2, 0.6, 41.2), Vector3(36.6, 0.75, 42.4))
	lv._commit_boxes(wb)

	# 从穹顶垂下来的粗线缆
	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	for k in range(7):
		var px: float = 33.0 + lv.rng.randf_range(-1.0, 4.0)
		var pz: float = 39.0 + lv.rng.randf_range(-1.0, 4.0)
		_cable(cab, Vector3(px, lv.rng.randf_range(16.0, 26.0), pz), Vector3(px + lv.rng.randf_range(-0.8, 0.8), lv.rng.randf_range(1.2, 3.0), pz + lv.rng.randf_range(-0.8, 0.8)), 0.14)
	_commit_vis(lv, cab)

	# 火花
	var spark := GeomLib.Builder.new()
	spark.mat = M["lamp_blue"]
	spark.box(Vector3(34.0, 1.15, 41.0), Vector3(34.22, 1.42, 41.22))
	var smi: MeshInstance3D = spark.build(spark.mat)
	smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(smi)

	var l: OmniLight3D = lv._make_light(Vector3(35.4, 3.0, 41.6), false)
	l.light_color = Color(0.60, 0.76, 0.98)
	l.light_energy = 2.2
	l.omni_range = 14.0
	var fl := Flicker.new()
	fl.base = 2.3
	fl.lights.append(l)
	fl.meshes.append(smi)
	lv.add_child(fl)

	# 碎石：大小两种，铺开一片
	var mmi := MultiMeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.55, 0.28, 0.42)
	bm.material = M["debris"]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bm
	mm.instance_count = 70
	for i in range(70):
		var p := Vector3(34.5 + lv.rng.randf_range(-3.2, 3.2), 0.14, 41.5 + lv.rng.randf_range(-2.8, 2.8))
		var basis := Basis(Vector3.UP, lv.rng.randf() * TAU)
		basis = basis.scaled(Vector3.ONE * lv.rng.randf_range(0.5, 1.5))
		mm.set_instance_transform(i, Transform3D(basis, p))
	mmi.multimesh = mm
	lv.add_child(mmi)
	_debris(lv, M["debris"], 34.5, 41.5, 4.0, 3.5, 80)


static func _build_bedrooms(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["wall"]
	wb.box(Vector3(40.0 - 0.16, 0.0, 8.0), Vector3(40.0 + 0.16, BED_H, 24.0))
	wb.box(Vector3(56.0 - 0.16, 0.0, 8.0), Vector3(56.0 + 0.16, BED_H, 24.0))
	var cb := GeomLib.Builder.new()
	cb.mat = M["ceil_room"]
	cb.box(Vector3(24.0, BED_H, 8.0), Vector3(72.0, BED_H + 0.35, 24.0))
	lv._commit(wb, GeomLib.Builder.new(), cb)

	var gb := GeomLib.Builder.new()
	gb.mat = M["glass"]
	var mb := GeomLib.Builder.new()
	mb.mat = M["metal"]
	_glass_z(gb, mb, 24.0, 24.0, 72.0, BED_H, [[32.0, 2.6, 3.0], [48.0, 7.2, 3.6], [64.0, 2.6, 3.0]])
	_commit_glass(lv, gb)
	lv._commit_boxes(mb)

	var fb := GeomLib.Builder.new()
	fb.mat = M["wood"]
	var tb := GeomLib.Builder.new()
	tb.mat = M["fabric"]
	var ab := GeomLib.Builder.new()
	ab.mat = M["metal_dark"]

	for idx in range(3):
		var cx: float = 32.0 + float(idx) * 16.0
		# 床
		fb.box(Vector3(cx - 1.15, 0.0, 8.7), Vector3(cx + 1.15, 0.35, 11.2))
		tb.box(Vector3(cx - 1.05, 0.35, 8.8), Vector3(cx + 1.05, 0.78, 11.1))
		tb.box(Vector3(cx - 0.85, 0.78, 8.9), Vector3(cx + 0.85, 0.95, 9.6))
		ab.box(Vector3(cx - 1.25, 0.0, 8.0), Vector3(cx + 1.25, 1.45, 8.16))
		# 床头柜
		fb.box(Vector3(cx - 1.95, 0.0, 8.6), Vector3(cx - 1.4, 0.62, 9.3))
		fb.box(Vector3(cx + 1.4, 0.0, 8.6), Vector3(cx + 1.95, 0.62, 9.3))
		# 衣柜
		fb.box(Vector3(cx + 4.4, 0.0, 12.0), Vector3(cx + 6.0, 2.2, 12.7))
		ab.box(Vector3(cx + 4.35, 2.2, 11.95), Vector3(cx + 6.05, 2.28, 12.75))
		# 书桌 + 椅子
		fb.box(Vector3(cx - 6.2, 0.0, 19.4), Vector3(cx - 3.6, 0.74, 20.2))
		ab.box(Vector3(cx - 6.1, 0.0, 19.5), Vector3(cx - 5.9, 0.74, 20.1))
		ab.box(Vector3(cx - 3.9, 0.0, 19.5), Vector3(cx - 3.7, 0.74, 20.1))
		fb.box(Vector3(cx - 4.55, 0.0, 20.9), Vector3(cx - 4.15, 0.45, 21.3))
		fb.box(Vector3(cx - 4.55, 0.45, 20.9), Vector3(cx - 4.15, 0.95, 21.15))
		# 地毯
		var rug := GeomLib.Builder.new()
		rug.mat = M["rug"]
		rug.box(Vector3(cx - 3.4, 0.012, 13.2), Vector3(cx + 3.4, 0.02, 17.2), 4)
		_commit_vis(lv, rug)
		# 窗边起居角
		if idx == 1:
			var rug2 := GeomLib.Builder.new()
			rug2.mat = M["rug"]
			rug2.box(Vector3(cx - 4.2, 0.012, 20.4), Vector3(cx + 4.2, 0.02, 23.4), 4)
			_commit_vis(lv, rug2)
			ab.box(Vector3(cx - 0.6, 0.0, 21.7), Vector3(cx + 0.6, 0.34, 22.3))
			fb.box(Vector3(cx - 0.66, 0.34, 21.64), Vector3(cx + 0.66, 0.40, 22.36))

	lv._commit_boxes(fb)
	lv._commit_boxes(tb)
	lv._commit_boxes(ab)

	# 靠幕墙的高家具：从大堂看进来是一眼能认出的卧室剪影
	var hb := GeomLib.Builder.new()
	hb.mat = M["wood"]
	var hd := GeomLib.Builder.new()
	hd.mat = M["metal_dark"]
	var hm := GeomLib.Builder.new()
	hm.mat = M["mirror"]
	var cu := GeomLib.Builder.new()
	cu.mat = M["fabric"]
	for idx in range(3):
		var cx: float = 32.0 + float(idx) * 16.0
		# 高衣柜：贴着隔墙，2 米高
		hb.box(Vector3(cx + 5.0, 0.0, 15.2), Vector3(cx + 6.6, 2.05, 15.9))
		hd.box(Vector3(cx + 5.0, 2.05, 15.15), Vector3(cx + 6.6, 2.12, 15.95))
		# 穿衣镜
		hm.box(Vector3(cx + 4.88, 0.15, 16.4), Vector3(cx + 4.94, 2.0, 17.2))
		# 屏风
		hb.box(Vector3(cx - 4.4, 0.0, 13.6), Vector3(cx - 3.4, 1.75, 13.7))
		hd.box(Vector3(cx - 4.45, 1.75, 13.55), Vector3(cx - 3.35, 1.83, 13.75))
	# 幕墙两端的窗帘，软化了玻璃的硬边
	cu.box(Vector3(43.8, 0.15, 23.55), Vector3(44.6, 5.9, 23.75))
	cu.box(Vector3(51.4, 0.15, 23.55), Vector3(52.2, 5.9, 23.75))
	cu.box(Vector3(33.4, 0.15, 23.55), Vector3(34.2, 4.6, 23.75))
	cu.box(Vector3(61.8, 0.15, 23.55), Vector3(62.6, 4.6, 23.75))
	lv._commit_boxes(hb)
	lv._commit_boxes(hd)
	lv._commit_boxes(hm)
	_commit_vis(lv, cu)

	# 几件现成模型，避免全屋都是方盒
	var pb := PropBatchLib.new()
	for idx in range(3):
		var cx: float = 32.0 + float(idx) * 16.0
		pb.add("prop_nightstand", Vector3(cx - 1.7, 0.0, 8.95), 0.0, false)
		pb.add("prop_nightstand", Vector3(cx + 1.7, 0.0, 8.95), PI, false)
		if idx == 1:
			pb.add("prop_office_chair", Vector3(cx - 4.35, 0.0, 21.6), PI, false)
			pb.add("prop_floor_lamp", Vector3(cx + 6.6, 0.0, 10.4), 0.0, false)
			pb.add("prop_arm_chair", Vector3(cx - 2.1, 0.0, 22.2), PI * 0.5, false)
			pb.add("prop_arm_chair", Vector3(cx + 2.1, 0.0, 22.2), -PI * 0.5, false)
			pb.add("prop_floor_lamp", Vector3(cx + 3.4, 0.0, 21.0), 0.0, false)
		if ModelsDB.has("plant"):
			pb.add("plant", Vector3(cx + 6.4, 0.0, 21.8), lv.rng.randf() * TAU, false)
	pb.flush(lv)

	# 吊灯：从 6.2 米顶棚垂到 4 米，光落在床和起居角上
	var lb := GeomLib.Builder.new()
	lb.mat = M["lamp_warm"]
	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	for idx in range(3):
		var cx: float = 32.0 + float(idx) * 16.0
		lb.box(Vector3(cx - 0.78, 3.94, 15.52), Vector3(cx + 0.78, 4.04, 16.48))
		_cable(cab, Vector3(cx, 4.04, 16.0), Vector3(cx, BED_H, 16.0), 0.05)
	_commit_vis(lv, lb)
	_commit_vis(lv, cab)


# =====================================================================================
# 东侧：厨房
# =====================================================================================

static func _build_kitchen(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["wall"]
	wb.box(Vector3(72.0, 0.0, 47.7), Vector3(88.0, ROOM_H, 48.3))
	var cb := GeomLib.Builder.new()
	cb.mat = M["ceil_room"]
	cb.box(Vector3(72.0, ROOM_H, 24.0), Vector3(88.0, ROOM_H + 0.35, 48.3))
	lv._commit(wb, GeomLib.Builder.new(), cb)

	var gb := GeomLib.Builder.new()
	gb.mat = M["glass"]
	var mb := GeomLib.Builder.new()
	mb.mat = M["metal"]
	_glass_x(gb, mb, 72.0, 24.0, 47.7, ROOM_H, [[36.0, 3.2]])
	_commit_glass(lv, gb)
	lv._commit_boxes(mb)

	# 瓷砖地
	var tb := GeomLib.Builder.new()
	tb.mat = M["tile"]
	tb.box(Vector3(72.2, 0.0, 24.2), Vector3(87.8, 0.02, 47.6), 4)
	_commit_vis(lv, tb)

	# 后墙操作台
	var kb := GeomLib.Builder.new()
	kb.mat = M["tile"]
	kb.box(Vector3(86.0, 0.0, 26.0), Vector3(86.7, 0.86, 44.0))
	kb.box(Vector3(85.9, 0.86, 25.9), Vector3(86.75, 0.92, 44.1))
	# 吊柜
	kb.box(Vector3(86.1, 1.85, 26.0), Vector3(86.7, 2.6, 34.0))
	kb.box(Vector3(86.1, 1.85, 37.0), Vector3(86.7, 2.6, 44.0))
	# 冰箱
	kb.box(Vector3(83.6, 0.0, 44.4), Vector3(85.0, 2.0, 46.4))
	# 水槽
	kb.box(Vector3(86.05, 0.92, 30.0), Vector3(86.55, 0.94, 31.8))
	# 灶台
	kb.box(Vector3(86.05, 0.92, 38.0), Vector3(86.6, 0.95, 41.0))
	lv._commit_boxes(kb)

	var db := GeomLib.Builder.new()
	db.mat = M["metal_dark"]
	db.box(Vector3(86.06, 0.945, 38.2), Vector3(86.56, 0.96, 38.9))
	db.box(Vector3(86.06, 0.945, 39.4), Vector3(86.56, 0.96, 40.1))
	db.box(Vector3(86.06, 0.945, 40.4), Vector3(86.56, 0.96, 40.8))
	db.box(Vector3(85.0, 1.4, 45.0), Vector3(85.03, 1.6, 45.9))
	lv._commit_boxes(db)

	# 中岛：从大堂透过玻璃幕墙能看到的第一层厨房剪影
	var ib := GeomLib.Builder.new()
	ib.mat = M["metal_dark"]
	ib.box(Vector3(77.2, 0.0, 30.6), Vector3(79.4, 0.86, 36.6))
	ib.box(Vector3(77.1, 0.86, 30.5), Vector3(79.5, 0.94, 36.7))
	ib.box(Vector3(77.16, 0.30, 31.0), Vector3(77.24, 0.80, 35.0))
	# 抽油烟罩 + 到顶的排风管
	ib.box(Vector3(76.6, 2.35, 31.2), Vector3(79.8, 3.05, 35.8))
	ib.box(Vector3(77.9, 3.05, 32.4), Vector3(78.5, ROOM_H, 34.6))
	# 靠玻璃的高冰箱
	ib.box(Vector3(72.9, 0.0, 25.6), Vector3(74.7, 2.05, 27.6))
	ib.box(Vector3(72.95, 1.05, 27.55), Vector3(74.65, 1.15, 27.62))
	lv._commit_boxes(ib)

	# 岛台灯带 + 两盏吊灯
	var il := GeomLib.Builder.new()
	il.mat = M["lamp_warm"]
	var ic := GeomLib.Builder.new()
	ic.mat = M["cable"]
	il.box(Vector3(76.8, 2.30, 31.4), Vector3(79.6, 2.36, 35.6))
	for iz in [29.2, 38.2]:
		il.box(Vector3(77.9, 2.58, float(iz) - 0.26), Vector3(78.7, 2.70, float(iz) + 0.26))
		_cable(ic, Vector3(78.3, 2.70, float(iz)), Vector3(78.3, ROOM_H, float(iz)), 0.04)
	_commit_vis(lv, il)
	_commit_vis(lv, ic)

	# 餐桌与椅子
	var pb := PropBatchLib.new()
	pb.add("prop_dining_table", Vector3(78.5, 0.0, 42.6), 0.0, true)
	for i in range(4):
		var ang := TAU * float(i) / 4.0
		pb.add("prop_dining_chair", Vector3(78.5 + cos(ang) * 1.6, 0.0, 42.6 + sin(ang) * 1.4), ang + PI, false)
	pb.flush(lv)

	# 台面灯带
	var lb := GeomLib.Builder.new()
	lb.mat = M["lamp_white"]
	lb.box(Vector3(86.15, 1.72, 26.2), Vector3(86.55, 1.78, 33.8))
	lb.box(Vector3(86.15, 1.72, 37.2), Vector3(86.55, 1.78, 43.8))
	lb.box(Vector3(77.5, 3.35, 32.8), Vector3(79.5, 3.42, 34.2))
	lv._commit_boxes(lb)


# =====================================================================================
# 东侧：健身房
# =====================================================================================

static func _build_gym(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["wall"]
	var cb := GeomLib.Builder.new()
	cb.mat = M["ceil_room"]
	cb.box(Vector3(72.0, ROOM_H, 48.3), Vector3(88.0, ROOM_H + 0.35, 72.0))
	lv._commit(wb, GeomLib.Builder.new(), cb)

	var gb := GeomLib.Builder.new()
	gb.mat = M["glass"]
	var mb := GeomLib.Builder.new()
	mb.mat = M["metal"]
	_glass_x(gb, mb, 72.0, 48.3, 72.0, ROOM_H, [[58.0, 3.2]])
	_commit_glass(lv, gb)
	lv._commit_boxes(mb)

	# 橡胶地垫
	var rb := GeomLib.Builder.new()
	rb.mat = M["rubber"]
	rb.box(Vector3(72.3, 0.0, 48.4), Vector3(87.7, 0.025, 71.7), 4)
	_commit_vis(lv, rb)

	# 镜墙
	var mir := GeomLib.Builder.new()
	mir.mat = M["mirror"]
	mir.box(Vector3(86.5, 0.25, 50.0), Vector3(86.56, 3.4, 70.0))
	lv._commit_boxes(mir)

	var ab := GeomLib.Builder.new()
	ab.mat = M["metal_dark"]
	# 深蹲架
	ab.box(Vector3(74.2, 0.0, 50.5), Vector3(74.5, 2.3, 50.8))
	ab.box(Vector3(76.2, 0.0, 50.5), Vector3(76.5, 2.3, 50.8))
	ab.box(Vector3(74.2, 2.1, 50.5), Vector3(76.5, 2.3, 50.8))
	ab.box(Vector3(74.3, 1.25, 50.4), Vector3(76.4, 1.35, 50.9))
	# 卧推凳
	ab.box(Vector3(74.5, 0.0, 54.0), Vector3(76.2, 0.42, 54.6))
	ab.box(Vector3(74.6, 0.42, 53.9), Vector3(76.1, 0.55, 54.7))
	# 跑步机
	ab.box(Vector3(74.0, 0.0, 62.0), Vector3(75.2, 0.28, 66.0))
	ab.box(Vector3(74.0, 0.28, 65.2), Vector3(75.2, 1.35, 65.9))
	ab.box(Vector3(74.05, 1.35, 65.3), Vector3(75.15, 1.55, 65.8))
	# 哑铃架
	ab.box(Vector3(76.0, 0.0, 68.5), Vector3(79.0, 0.45, 69.2))
	# 龙门架：贴玻璃的 2.5 米高塔架，大堂里一眼就能认出来
	ab.box(Vector3(73.6, 0.0, 50.4), Vector3(74.0, 2.55, 50.8))
	ab.box(Vector3(73.6, 0.0, 52.6), Vector3(74.0, 2.55, 53.0))
	ab.box(Vector3(73.6, 2.45, 50.4), Vector3(74.0, 2.55, 53.0))
	ab.box(Vector3(73.6, 1.9, 51.2), Vector3(74.6, 2.0, 51.5))
	ab.box(Vector3(74.0, 0.0, 51.2), Vector3(74.4, 1.5, 52.2))
	ab.box(Vector3(74.0, 0.15, 51.35), Vector3(74.45, 0.35, 52.05))
	ab.box(Vector3(74.0, 0.40, 51.35), Vector3(74.45, 0.60, 52.05))
	# 动感单车
	ab.box(Vector3(74.6, 0.0, 60.2), Vector3(75.0, 0.30, 61.8))
	ab.box(Vector3(74.7, 0.30, 60.8), Vector3(74.9, 1.00, 61.2))
	ab.box(Vector3(74.4, 1.00, 60.6), Vector3(75.4, 1.10, 61.0))
	ab.box(Vector3(74.5, 0.75, 61.1), Vector3(75.2, 0.85, 61.5))
	lv._commit_boxes(ab)

	# 北墙整面镜子，把器械和灯带反射回来
	var gm := GeomLib.Builder.new()
	gm.mat = M["mirror"]
	gm.box(Vector3(76.0, 0.30, 48.34), Vector3(86.0, 3.30, 48.40))
	lv._commit_boxes(gm)

	# 杠铃片 + 沙袋
	for i in range(4):
		var plate := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.28
		pm.bottom_radius = 0.28
		pm.height = 0.12
		pm.material = M["rust"]
		plate.mesh = pm
		plate.position = Vector3(74.9, 0.35 + float(i) * 0.14, 52.4)
		plate.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		lv.add_child(plate)

	var bag := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.28
	bm.bottom_radius = 0.32
	bm.height = 1.5
	bm.material = M["fabric"]
	bag.mesh = bm
	bag.position = Vector3(79.5, 2.35, 58.0)
	lv.add_child(bag)

	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	_cable(cab, Vector3(79.5, 4.2, 58.0), Vector3(79.5, 3.1, 58.0), 0.05)
	_commit_vis(lv, cab)

	# 天花板灯带
	var lb := GeomLib.Builder.new()
	lb.mat = M["lamp_cool"]
	lb.box(Vector3(75.0, ROOM_H - 0.12, 52.0), Vector3(83.0, ROOM_H - 0.04, 52.6))
	lb.box(Vector3(75.0, ROOM_H - 0.12, 62.0), Vector3(83.0, ROOM_H - 0.04, 62.6))
	lv._commit_boxes(lb)


# =====================================================================================
# 南侧：无土栽培温室
# =====================================================================================

static func _build_greenhouse(lv, M: Dictionary) -> void:
	# 两侧山墙 + 后墙由壳体基座充当
	var wb := GeomLib.Builder.new()
	wb.mat = M["metal"]
	wb.box(Vector3(24.0, 0.0, 72.0), Vector3(25.0, GH_H, 88.0))
	wb.box(Vector3(71.0, 0.0, 72.0), Vector3(72.0, GH_H, 88.0))
	lv._commit_boxes(wb)

	# 玻璃幕墙与玻璃顶
	var gb := GeomLib.Builder.new()
	gb.mat = M["glass_gh"]
	var mb := GeomLib.Builder.new()
	mb.mat = M["metal"]
	_glass_z(gb, mb, 72.0, 25.0, 71.0, GH_H, [[48.0, 3.4]])
	gb.box(Vector3(25.0, GH_H - 0.06, 72.0), Vector3(71.0, GH_H + 0.02, 88.0))
	_commit_glass(lv, gb)
	lv._commit_boxes(mb)

	# 屋面檩条
	var rb := GeomLib.Builder.new()
	rb.mat = M["metal"]
	var z := 74.0
	while z <= 86.0:
		rb.box(Vector3(25.0, GH_H, z - 0.09), Vector3(71.0, GH_H + 0.14, z + 0.09))
		z += 3.0
	lv._commit_boxes(rb)

	# 种植槽：四条，沿 X 走向
	var tb := GeomLib.Builder.new()
	tb.mat = M["metal_dark"]
	var wt := GeomLib.Builder.new()
	wt.mat = M["frost"]
	for row in range(4):
		var cz: float = 75.6 + float(row) * 3.0
		tb.box(Vector3(28.0, 0.32, cz - 0.6), Vector3(68.0, 0.78, cz + 0.6))
		tb.box(Vector3(28.0, 0.78, cz - 0.62), Vector3(68.0, 0.82, cz + 0.62))
		wt.box(Vector3(28.2, 0.80, cz - 0.45), Vector3(67.8, 0.825, cz + 0.45))
		# 支腿
		var lx := 30.0
		while lx <= 66.0:
			tb.box(Vector3(lx - 0.06, 0.0, cz - 0.5), Vector3(lx + 0.06, 0.32, cz - 0.38))
			tb.box(Vector3(lx - 0.06, 0.0, cz + 0.38), Vector3(lx + 0.06, 0.32, cz + 0.5))
			lx += 6.0
	lv._commit_boxes(tb)
	lv._commit_boxes(wt)

	# 作物：两批 MultiMesh 小方块
	var mmi := MultiMeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.34, 0.30, 0.34)
	bm.material = M["plant"]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bm
	var n := 0
	var rows: Array = []
	for row in range(4):
		rows.append(75.6 + float(row) * 3.0)
	for row in rows:
		var x := 28.8
		while x <= 67.4:
			n += 1
			x += 0.62
	mm.instance_count = n
	var k := 0
	for row in rows:
		var x := 28.8
		while x <= 67.4:
			var basis := Basis(Vector3.UP, lv.rng.randf() * TAU)
			var p := Vector3(x + lv.rng.randf_range(-0.06, 0.06), 0.98, float(row) + lv.rng.randf_range(-0.18, 0.18))
			mm.set_instance_transform(k, Transform3D(basis, p))
			k += 1
			x += 0.62
	mmi.multimesh = mm
	lv.add_child(mmi)

	var mmi2 := MultiMeshInstance3D.new()
	var bm2 := BoxMesh.new()
	bm2.size = Vector3(0.10, 0.55, 0.10)
	bm2.material = M["plant2"]
	var mm2 := MultiMesh.new()
	mm2.transform_format = MultiMesh.TRANSFORM_3D
	mm2.mesh = bm2
	mm2.instance_count = 120
	for i in range(120):
		var row2: float = rows[lv.rng.randi() % 4]
		var p2 := Vector3(lv.rng.randf_range(28.8, 67.4), 1.12, row2 + lv.rng.randf_range(-0.25, 0.25))
		mm2.set_instance_transform(i, Transform3D(Basis(), p2))
	mmi2.multimesh = mm2
	lv.add_child(mmi2)

	# 高秆作物：从大堂看过去温室里是一片竖线，不再是空盒子
	var mmi3 := MultiMeshInstance3D.new()
	var bm3 := BoxMesh.new()
	bm3.size = Vector3(0.07, 1.0, 0.07)
	bm3.material = M["plant2"]
	var mm3 := MultiMesh.new()
	mm3.transform_format = MultiMesh.TRANSFORM_3D
	mm3.mesh = bm3
	mm3.instance_count = 150
	for i in range(150):
		var row3: float = rows[lv.rng.randi() % 4]
		var hh: float = lv.rng.randf_range(1.1, 2.0)
		var p3 := Vector3(lv.rng.randf_range(28.8, 67.4), 0.82 + hh * 0.5, row3 + lv.rng.randf_range(-0.28, 0.28))
		var b3 := Basis(Vector3.UP, lv.rng.randf() * TAU).scaled(Vector3(1.0, hh, 1.0))
		mm3.set_instance_transform(i, Transform3D(b3, p3))
	mmi3.multimesh = mm3
	lv.add_child(mmi3)

	# 后墙的三层立体栽培架：最远一层剪影，粉灯一照就是一片绿墙
	var rb2 := GeomLib.Builder.new()
	rb2.mat = M["metal_dark"]
	var rg := GeomLib.Builder.new()
	rg.mat = M["plant"]
	for rx0 in [30.0, 58.0]:
		var rx: float = rx0
		rb2.box(Vector3(rx, 0.0, 86.2), Vector3(rx + 0.08, 2.2, 87.4))
		rb2.box(Vector3(rx + 7.0, 0.0, 86.2), Vector3(rx + 7.08, 2.2, 87.4))
		for s in range(3):
			var sy: float = 0.55 + float(s) * 0.62
			rb2.box(Vector3(rx, sy, 86.2), Vector3(rx + 7.08, sy + 0.06, 87.4))
			var sxi := 0
			while sxi < 5:
				var bx0: float = rx + 0.2 + float(sxi) * 1.34
				rg.box(Vector3(bx0, sy + 0.06, 86.35), Vector3(bx0 + 1.0, sy + 0.5 + 0.10 * float(sxi % 3), 87.25))
				sxi += 1
	lv._commit_boxes(rb2)
	_commit_vis(lv, rg)

	# 屋顶垂下来的吊盆，给过道上方一层绿
	var hg := GeomLib.Builder.new()
	hg.mat = M["metal_dark"]
	var hv := GeomLib.Builder.new()
	hv.mat = M["plant"]
	var hc := GeomLib.Builder.new()
	hc.mat = M["cable"]
	for hk in range(8):
		var hx: float = 28.5 + float(hk) * 5.6
		hg.box(Vector3(hx, 4.50, 79.4), Vector3(hx + 0.7, 4.72, 80.1))
		hv.box(Vector3(hx + 0.08, 4.35, 79.45), Vector3(hx + 0.62, 4.52, 80.05))
		_cable(hc, Vector3(hx + 0.35, 4.72, 79.75), Vector3(hx + 0.35, GH_H - 0.08, 79.75), 0.03)
		hv.box(Vector3(hx + 0.20, 3.40, 79.60), Vector3(hx + 0.28, 4.40, 79.70))
		hv.box(Vector3(hx + 0.45, 3.70, 79.85), Vector3(hx + 0.53, 4.40, 79.95))
	_commit_vis(lv, hg)
	_commit_vis(lv, hv)
	_commit_vis(lv, hc)

	# 粉紫生长灯
	var lb := GeomLib.Builder.new()
	lb.mat = M["lamp_pink"]
	for row in range(4):
		var cz: float = 75.6 + float(row) * 3.0
		lb.box(Vector3(28.4, 2.72, cz - 0.14), Vector3(67.6, 2.84, cz + 0.14))
	lb.box(Vector3(25.2, 5.55, 71.86), Vector3(70.8, 5.75, 72.02))
	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	for row in range(4):
		var cz: float = 75.6 + float(row) * 3.0
		var x2 := 32.0
		while x2 <= 64.0:
			_cable(cab, Vector3(x2, 2.84, cz), Vector3(x2, GH_H - 0.1, cz), 0.035)
			x2 += 8.0
	_commit_vis(lv, lb)
	_commit_vis(lv, cab)

	# 角落的成品盆栽，给一点真实植物模型
	var pb := PropBatchLib.new()
	if ModelsDB.has("plant2"):
		pb.add("plant2", Vector3(27.0, 0.0, 86.0), 0.0, false)
		pb.add("plant2", Vector3(69.0, 0.0, 86.0), 0.0, false)
	if ModelsDB.has("plant3"):
		pb.add("plant3", Vector3(26.6, 0.0, 74.2), 0.4, false)
		pb.add("plant3", Vector3(70.2, 0.0, 83.6), -0.8, false)
	if ModelsDB.has("planter"):
		pb.add("planter", Vector3(26.8, 0.0, 77.4), 0.0, false)
	pb.flush(lv)


# =====================================================================================
# 西侧：损坏区（含冷/热两端）
# =====================================================================================

static func _build_damaged(lv, M: Dictionary) -> void:
	var wb := GeomLib.Builder.new()
	wb.mat = M["wall"]
	# 前墙：中间整段塌掉，两端各留一个门洞
	_wall_x(wb, 24.0, 24.0, 72.0, 0.0, ROOM_H, 0.32, [[31.5, 2.6, 2.4], [50.0, 12.0, 3.6], [64.5, 2.6, 2.4]])
	# 冷室 / 热室的隔墙
	wb.box(Vector3(8.0, 0.0, 39.85), Vector3(24.0, ROOM_H, 40.15))
	wb.box(Vector3(8.0, 0.0, 55.85), Vector3(24.0, ROOM_H, 56.15))
	lv._commit_boxes(wb)

	# 天花：2 米见方的板，塌陷区整片缺失，其余随机掉板
	var cb := GeomLib.Builder.new()
	cb.mat = M["ceil"]
	var i := 0
	while i < 8:
		var j := 0
		while j < 24:
			var x0: float = 8.0 + float(i) * 2.0
			var z0: float = 24.0 + float(j) * 2.0
			var in_collapse := z0 > 42.0 and z0 < 58.0 and x0 < 18.0
			var missing: bool = in_collapse or lv.rng.randf() < 0.16
			if not missing:
				cb.box(Vector3(x0, ROOM_H, z0), Vector3(x0 + 2.0, ROOM_H + 0.28, z0 + 2.0))
			j += 1
		i += 1
	lv._commit_boxes(cb)

	# 裸露线缆 + 断口火花
	var cab := GeomLib.Builder.new()
	cab.mat = M["cable"]
	var spark := GeomLib.Builder.new()
	spark.mat = M["lamp_orange"]
	var flick := Flicker.new()
	var flick2 := Flicker.new()
	flick.base = 1.5
	flick2.base = 1.2
	var cable_x := [11.0, 13.4, 15.8, 18.2, 20.6]
	for ci in range(cable_x.size()):
		var x: float = cable_x[ci]
		var zc := 44.0 + float(ci) * 3.0
		_cable(cab, Vector3(x, ROOM_H, zc), Vector3(x + 0.5, 1.6, zc + 0.4), 0.055)
		_cable(cab, Vector3(x + 0.2, ROOM_H, zc + 0.6), Vector3(x - 0.3, 2.4, zc + 0.9), 0.045)
		spark.box(Vector3(x + 0.42, 1.48, zc + 0.32), Vector3(x + 0.58, 1.64, zc + 0.48))
	# 掉落的天花板钢筋
	for k2 in range(9):
		var sx: float = 10.0 + lv.rng.randf_range(0.0, 12.0)
		var sz: float = 43.0 + lv.rng.randf_range(0.0, 13.0)
		_cable(cab, Vector3(sx, ROOM_H, sz), Vector3(sx + lv.rng.randf_range(-1.2, 1.2), 2.0, sz + lv.rng.randf_range(-1.2, 1.2)), 0.07)
	# 从破顶垂到人眼高度的整束电缆
	for k3 in range(5):
		var cx3: float = 10.4 + float(k3) * 2.7
		var cz3: float = 46.0 + lv.rng.randf_range(-1.0, 6.0)
		_cable(cab, Vector3(cx3, ROOM_H, cz3), Vector3(cx3 + lv.rng.randf_range(-0.5, 0.5), 0.9, cz3 + lv.rng.randf_range(-0.5, 0.5)), 0.09)
	# 歪掉的灯架：一端脱钩，整根斜吊在半空
	var lampb := GeomLib.Builder.new()
	lampb.mat = M["metal_dark"]
	lampb.box_rot(Vector3(16.6, 3.05, 47.6), Vector3(2.2, 0.12, 0.28), 0.55)
	_cable(cab, Vector3(15.6, 3.15, 47.1), Vector3(14.8, ROOM_H, 46.4), 0.045)
	_cable(cab, Vector3(17.6, 3.15, 48.1), Vector3(18.2, ROOM_H - 0.15, 48.6), 0.045)
	_commit_vis(lv, cab)
	lv._commit_boxes(lampb)
	var lampglow := GeomLib.Builder.new()
	lampglow.mat = M["lamp_blue"]
	lampglow.box_rot(Vector3(16.6, 2.98, 47.6), Vector3(1.9, 0.03, 0.16), 0.55)
	var lmi2: MeshInstance3D = lampglow.build(lampglow.mat)
	lmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(lmi2)

	var smi: MeshInstance3D = spark.build(spark.mat)
	smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(smi)
	flick.meshes.append(smi)

	# 地上的碎屑
	_debris(lv, M["debris"], 16.0, 50.0, 7.0, 7.0, 150)

	# 倒下的柜子与破碎设备
	var eb := GeomLib.Builder.new()
	eb.mat = M["rust"]
	eb.box(Vector3(9.2, 0.0, 41.0), Vector3(10.6, 0.7, 42.6))
	eb.box(Vector3(19.0, 0.0, 46.0), Vector3(20.2, 1.9, 47.0))
	eb.box(Vector3(12.0, 0.0, 57.0), Vector3(13.4, 0.9, 58.0))
	lv._commit_boxes(eb)

	# 冷室：霜白地面、蓝光灯带、冰壳
	var fb := GeomLib.Builder.new()
	fb.mat = M["frost"]
	fb.box(Vector3(8.2, 0.0, 24.2), Vector3(23.8, 0.02, 39.8), 4)
	_commit_vis(lv, fb)
	var ib := GeomLib.Builder.new()
	ib.mat = M["glass"]
	ib.box(Vector3(9.0, 0.0, 26.0), Vector3(11.0, 1.6, 28.0))
	ib.box(Vector3(20.5, 0.0, 33.0), Vector3(23.2, 2.2, 35.0))
	_commit_glass(lv, ib)
	var bl := GeomLib.Builder.new()
	bl.mat = M["lamp_blue"]
	bl.box(Vector3(8.15, 2.9, 25.0), Vector3(8.35, 3.05, 39.0))
	bl.box(Vector3(15.0, ROOM_H - 0.08, 33.0), Vector3(22.0, ROOM_H, 33.5))
	lv._commit_boxes(bl)

	# 热室：熏黑墙面、发红炉膛
	var hb := GeomLib.Builder.new()
	hb.mat = M["soot"]
	hb.box(Vector3(8.15, 0.0, 56.4), Vector3(8.25, ROOM_H, 71.8))
	hb.box(Vector3(16.0, 0.0, 56.4), Vector3(16.1, ROOM_H, 71.8))
	lv._commit_boxes(hb)
	var fur := GeomLib.Builder.new()
	fur.mat = M["metal_dark"]
	fur.box(Vector3(9.0, 0.0, 64.0), Vector3(12.0, 2.4, 68.0))
	lv._commit_boxes(fur)
	var glow := GeomLib.Builder.new()
	glow.mat = M["lamp_orange"]
	glow.box(Vector3(11.98, 0.5, 64.8), Vector3(12.05, 1.9, 67.2))
	glow.box(Vector3(8.18, 0.05, 58.0), Vector3(8.26, 0.35, 70.0))
	lv._commit_boxes(glow)
	_debris(lv, M["soot"], 15.0, 66.0, 5.0, 4.0, 40)

	# 三个闪烁灯：两个挂在塌陷区，一个跟着歪掉的灯架
	var l1: OmniLight3D = lv._make_light(Vector3(15.0, 3.6, 45.0), false)
	l1.light_color = Color(0.62, 0.78, 0.92)
	l1.light_energy = 1.5
	l1.omni_range = 11.0
	var l2: OmniLight3D = lv._make_light(Vector3(14.0, 3.6, 53.0), false)
	l2.light_color = Color(0.62, 0.78, 0.92)
	l2.light_energy = 1.3
	l2.omni_range = 11.0
	var l3: OmniLight3D = lv._make_light(Vector3(16.6, 2.9, 47.6), false)
	l3.light_color = Color(0.72, 0.86, 1.0)
	l3.light_energy = 1.2
	l3.omni_range = 7.0
	flick.lights.append(l1)
	flick2.lights.append(l2)
	flick2.lights.append(l3)
	flick2.meshes.append(lmi2)
	flick.hard = true
	lv.add_child(flick)
	lv.add_child(flick2)


static func _debris(lv, mat: Material, cx: float, cz: float, rx: float, rz: float, n: int) -> void:
	var mmi := MultiMeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.30, 0.12, 0.22)
	bm.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bm
	mm.instance_count = n
	for i in range(n):
		var p := Vector3(cx + lv.rng.randf_range(-rx, rx), 0.07, cz + lv.rng.randf_range(-rz, rz))
		var basis := Basis(Vector3.UP, lv.rng.randf() * TAU)
		basis = basis.scaled(Vector3.ONE * lv.rng.randf_range(0.5, 1.7))
		mm.set_instance_transform(i, Transform3D(basis, p))
	mmi.multimesh = mm
	lv.add_child(mmi)


# =====================================================================================
# 灯光与行走点
# =====================================================================================

static func _lights(lv) -> void:
	# 大堂：主光压低、缩小范围，让西侧损坏带留出暗区
	for c in [[36.0, 36.0], [60.0, 36.0], [36.0, 60.0], [60.0, 60.0], [48.0, 36.0], [48.0, 60.0]]:
		var l: OmniLight3D = lv._make_light(Vector3(c[0], 8.6, c[1]), false)
		l.light_color = Color(1.0, 0.93, 0.80)
		l.light_energy = 2.6
		l.omni_range = 30.0
		l.omni_attenuation = 0.7
	# 卧室
	for cx in [32.0, 48.0, 64.0]:
		var l2: OmniLight3D = lv._make_light(Vector3(cx, ROOM_H - 0.35, 16.0), false)
		l2.light_color = Color(1.0, 0.90, 0.76)
		l2.light_energy = 2.0
		l2.omni_range = 13.0
	# 厨房
	for cz in [30.0, 42.0]:
		var l3: OmniLight3D = lv._make_light(Vector3(81.0, ROOM_H - 0.4, cz), false)
		l3.light_color = Color(0.96, 0.97, 1.0)
		l3.light_energy = 2.0
		l3.omni_range = 12.0
	# 健身房
	for cz in [54.0, 65.0]:
		var l4: OmniLight3D = lv._make_light(Vector3(80.0, ROOM_H - 0.4, cz), false)
		l4.light_color = Color(0.82, 0.90, 1.0)
		l4.light_energy = 2.2
		l4.omni_range = 12.0
	# 温室粉紫
	for c in [[34.0, 78.0], [48.0, 78.0], [62.0, 78.0], [48.0, 84.5]]:
		var l5: OmniLight3D = lv._make_light(Vector3(c[0], 3.4, c[1]), false)
		l5.light_color = Color(1.0, 0.34, 0.84)
		l5.light_energy = 3.0
		l5.omni_range = 18.0
	# 冷室 / 热室
	var lc: OmniLight3D = lv._make_light(Vector3(15.0, 3.4, 31.0), false)
	lc.light_color = Color(0.42, 0.74, 1.0)
	lc.light_energy = 2.2
	lc.omni_range = 13.0
	var lh: OmniLight3D = lv._make_light(Vector3(15.0, 3.4, 66.0), false)
	lh.light_color = Color(1.0, 0.34, 0.05)
	lh.light_energy = 2.2
	lh.omni_range = 13.0
	# 大堂西侧的冷光 + 两盏施工工作灯，和东侧暖光形成色温对比
	var w1: OmniLight3D = lv._make_light(Vector3(28.6, 3.2, 50.0), false)
	w1.light_color = Color(0.50, 0.72, 1.0)
	w1.light_energy = 1.7
	w1.omni_range = 12.0
	var w2: OmniLight3D = lv._make_light(Vector3(37.0, 2.4, 41.6), false)
	w2.light_color = Color(1.0, 0.52, 0.16)
	w2.light_energy = 2.2
	w2.omni_range = 9.0
	var w3: OmniLight3D = lv._make_light(Vector3(56.0, 2.4, 61.0), false)
	w3.light_color = Color(1.0, 0.58, 0.22)
	w3.light_energy = 1.8
	w3.omni_range = 8.0
	# 厨房中岛与健身房龙门架的补光
	var lk: OmniLight3D = lv._make_light(Vector3(78.2, 2.2, 35.0), false)
	lk.light_color = Color(1.0, 0.88, 0.70)
	lk.light_energy = 2.0
	lk.omni_range = 9.0
	var lg: OmniLight3D = lv._make_light(Vector3(75.2, 3.0, 51.6), false)
	lg.light_color = Color(0.84, 0.92, 1.0)
	lg.light_energy = 2.0
	lg.omni_range = 9.0


static func _walk(lv) -> void:
	var pts: Array = lv.walk_pts
	# 大堂
	var x := 27.0
	while x <= 69.0:
		var z := 27.0
		while z <= 69.0:
			var near_col := false
			for c in [[32.0, 32.0], [64.0, 32.0], [32.0, 64.0], [64.0, 64.0]]:
				if Vector2(x - float(c[0]), z - float(c[1])).length() < 2.8:
					near_col = true
			if not near_col:
				pts.append(Vector3(x, 0.2, z))
			z += 4.0
		x += 4.0
	# 大堂贴墙一圈：把四个方向的门口串起来
	var ring := 25.6
	while ring <= 70.4:
		pts.append(Vector3(ring, 0.2, 25.6))
		pts.append(Vector3(ring, 0.2, 70.4))
		pts.append(Vector3(25.6, 0.2, ring))
		pts.append(Vector3(70.4, 0.2, ring))
		ring += 3.0
	# 卧室：三间房的走廊、靠窗一线与门口
	x = 26.0
	while x <= 70.0:
		pts.append(Vector3(x, 0.2, 12.0))
		pts.append(Vector3(x, 0.2, 19.0))
		pts.append(Vector3(x, 0.2, 22.2))
		x += 4.0
	pts.append(Vector3(32.0, 0.2, 23.4))
	pts.append(Vector3(48.0, 0.2, 23.4))
	pts.append(Vector3(64.0, 0.2, 23.4))
	# 厨房与健身房
	var z2 := 26.0
	while z2 <= 70.0:
		pts.append(Vector3(73.6, 0.2, z2))
		pts.append(Vector3(76.0, 0.2, z2))
		pts.append(Vector3(83.0, 0.2, z2))
		z2 += 4.0
	pts.append(Vector3(72.6, 0.2, 36.0))
	pts.append(Vector3(72.6, 0.2, 58.0))
	# 温室：门口、门前横向通道、四条种植槽过道、两端纵向通道
	pts.append(Vector3(48.0, 0.2, 70.6))
	pts.append(Vector3(48.0, 0.2, 73.2))
	var gx := 28.0
	while gx <= 68.0:
		pts.append(Vector3(gx, 0.2, 73.4))
		gx += 4.0
	for aisle in [77.1, 80.1, 83.1, 86.1]:
		var gx2 := 28.0
		while gx2 <= 68.0:
			pts.append(Vector3(gx2, 0.2, float(aisle)))
			gx2 += 4.0
	var gz := 74.0
	while gz <= 87.0:
		pts.append(Vector3(26.5, 0.2, gz))
		pts.append(Vector3(69.5, 0.2, gz))
		gz += 3.0
	# 损坏区：三个门口 + 内部两条纵线
	pts.append(Vector3(22.6, 0.2, 31.5))
	pts.append(Vector3(22.6, 0.2, 50.0))
	pts.append(Vector3(22.6, 0.2, 64.5))
	var z3 := 26.0
	while z3 <= 70.0:
		pts.append(Vector3(12.0, 0.2, z3))
		pts.append(Vector3(19.0, 0.2, z3))
		z3 += 4.0
