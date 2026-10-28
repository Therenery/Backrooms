extends RefCounted
## 世界里"能捡的东西"共用的外观表。
##
## 碎屑层（chunk_detail 用 MultiMesh 批量画）和掉落物（pickup.gd 的独立节点）
## 都从这里取网格、材质和静置姿态。同一件东西在远处和近处长得完全一样，
## 玩家走近、它从批量渲染升格成实体节点时，画面不会跳。
##
## 尺寸按真实物件给：易拉罐半径 33mm、玻璃瓶 240mm 高、烟蒂 75mm 长。
## 网格一律是程序化的，没有贴图依赖，随便撒多少都不吃显存。

class_name ItemVisual

## 散落杂物：物品 id -> 形状种类。
## 这些 id 在 items_db 里同样有定义（能捡、能堆叠、能丢），外观尺寸以这里为准，
## 保证碎屑层画出来的和玩家捡到手里的是同一个东西。
const JUNK := {
	"paper_ball": "paper",
	"can_empty": "can",
	"bottle_empty": "bottle",
	"news_old": "news",
	"cig_butt": "butt",
}

static var _meshes := {}
static var _mats := {}

static func mesh_for(id: String) -> Mesh:
	if _meshes.has(id):
		return _meshes[id]
	var m := _build_mesh(id)
	_meshes[id] = m
	return m

static func mat_for(id: String) -> Material:
	if _mats.has(id):
		return _mats[id]
	var m := _build_mat(id)
	_mats[id] = m
	return m

## 静置姿态。钥匙、手机这类扁东西要躺下，其余直立。
static func basis_for(id: String) -> Basis:
	if JUNK.has(id):
		return Basis.IDENTITY
	match str(Items.get_def(id).get("shape", "box")):
		"key":
			return Basis(Vector3.BACK, PI * 0.5)
		"device":
			return Basis(Vector3.RIGHT, PI * 0.5)
	return Basis.IDENTITY

## 静置时原点该抬多高（让包围盒底面正好贴地）。标签、光源的位置都从这里算。
static func rest_y(id: String) -> float:
	var box: AABB = Transform3D(basis_for(id), Vector3.ZERO) * mesh_for(id).get_aabb()
	return box.end.y

static func _build_mesh(id: String) -> Mesh:
	var junk := str(JUNK.get(id, ""))
	if junk != "":
		return _junk_mesh(junk)
	match str(Items.get_def(id).get("shape", "box")):
		"flat":
			var f := BoxMesh.new()
			f.size = Vector3(0.22, 0.015, 0.30)
			return f
		"bottle":
			return _bottle_mesh()
		"thermos":
			return _thermos_mesh()
		"spray":
			return _spray_mesh()
		"knife":
			return _knife_mesh()
		"pen":
			return _pen_mesh()
		"clock":
			return _clock_mesh()
		"battery":
			return _battery_mesh()
		"can":
			var c := CylinderMesh.new()
			c.top_radius = 0.080
			c.bottom_radius = 0.080
			c.height = 0.12
			return c
		"key":
			var k := BoxMesh.new()
			k.size = Vector3(0.04, 0.22, 0.02)
			return k
		"device":
			var d := BoxMesh.new()
			d.size = Vector3(0.18, 0.28, 0.02)
			return d
		"coin":
			var o := CylinderMesh.new()
			o.top_radius = 0.090
			o.bottom_radius = 0.090
			o.height = 0.02
			return o
		"tool":
			var t := BoxMesh.new()
			t.size = Vector3(0.07, 0.24, 0.05)
			return t
	var box := BoxMesh.new()
	box.size = Vector3(0.20, 0.14, 0.20)
	return box

## 圆柱的一个面（多段拼接用）
static func _cyl(top_r: float, bot_r: float, h: float, seg: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bot_r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c

## 瓶子：瓶身 + 肩 + 颈 + 盖四段拼起来。
## 一整根圆柱在暗处就是一个奶油色胶囊，收个口才认得出是瓶子。
## 原点在几何中心（Godot 图元都是这样），总高 0.30m，瓶身半径 7cm。
static func _bottle_mesh() -> ArrayMesh:
	var h := 0.30
	var r := 0.070
	var body_h := h * 0.62
	var sh_h := h * 0.20
	var neck_h := h * 0.11
	var cap_h := h - body_h - sh_h - neck_h
	var y0 := -h * 0.5
	var parts := [
		[_cyl(r, r * 1.02, body_h, 12), y0 + body_h * 0.5],
		[_cyl(r * 0.42, r, sh_h, 12), y0 + body_h + sh_h * 0.5],
		[_cyl(r * 0.40, r * 0.42, neck_h, 10), y0 + body_h + sh_h + neck_h * 0.5],
		[_cyl(r * 0.46, r * 0.46, cap_h, 10), y0 + h - cap_h * 0.5],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, Transform3D(Basis.IDENTITY, Vector3(0, p[1], 0)))
	return st.commit()

## 圆珠笔：一根 14cm 的细杆，笔尖收细一点。
static func _pen_mesh() -> ArrayMesh:
	var body := CylinderMesh.new()
	body.top_radius = 0.0055
	body.bottom_radius = 0.0055
	body.height = 0.125
	body.radial_segments = 8
	body.rings = 1
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0015
	tip.bottom_radius = 0.0055
	tip.height = 0.015
	tip.radial_segments = 8
	tip.rings = 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)))
	st.append_from(tip, 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.070, 0)))
	return st.commit()

## 小刀：刀身 + 刀柄，两段盒子拼起来，总长 0.21m。
static func _knife_mesh() -> ArrayMesh:
	var blade := BoxMesh.new()
	blade.size = Vector3(0.012, 0.026, 0.130)
	var grip := BoxMesh.new()
	grip.size = Vector3(0.018, 0.030, 0.080)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(blade, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.002, -0.040)))
	st.append_from(grip, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.062)))
	return st.commit()

## 喷漆罐：细长罐身 + 顶部一小截喷头。
static func _spray_mesh() -> ArrayMesh:
	var h := 0.19
	var r := 0.032
	var body_h := h * 0.86
	var y0 := -h * 0.5
	var parts := [
		[_cyl(r, r, body_h, 12), y0 + body_h * 0.5],
		[_cyl(r * 0.55, r * 0.9, h - body_h, 10), y0 + h - (h - body_h) * 0.5],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, Transform3D(Basis.IDENTITY, Vector3(0, p[1], 0)))
	return st.commit()

## 保温瓶：直筒瓶身 + 略宽的瓶盖。比玻璃瓶矮一点、粗一点，隔着几米也认得出。
static func _thermos_mesh() -> ArrayMesh:
	var h := 0.26
	var r := 0.043
	var body_h := h * 0.78
	var cap_h := h - body_h
	var y0 := -h * 0.5
	var parts := [
		[_cyl(r, r * 1.02, body_h, 12), y0 + body_h * 0.5],
		[_cyl(r * 1.08, r * 0.96, cap_h, 12), y0 + h - cap_h * 0.5],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, Transform3D(Basis.IDENTITY, Vector3(0, p[1], 0)))
	return st.commit()

## 闹钟：竖立的圆盘表身 + 顶上两只铃 + 底下一小块底座，总高约 0.20m。
## 表盘朝 +Z——捡起来看正面就是表，放地上也是正面朝外。
static func _clock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 表身：圆柱的轴从 Y 掰到 Z，立起来当表盘
	var body := _cyl(0.072, 0.072, 0.055, 14)
	st.append_from(body, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.086, 0)))
	# 两只铃：左右各一，压在表身上沿
	for sx in [-1.0, 1.0]:
		var bell := _cyl(0.024, 0.030, 0.030, 10)
		st.append_from(bell, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(sx * 0.046, 0.170, 0)))
	# 底座：让它在平面上能站住，别悬着
	var base := BoxMesh.new()
	base.size = Vector3(0.096, 0.016, 0.070)
	st.append_from(base, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.008, 0)))
	return st.commit()

## 五号电池：直径 14.5mm、长 50.5mm 的圆柱，正极那头收一个小凸台。
## 竖着放，和易拉罐一样一眼能分出来。
static func _battery_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := _cyl(0.0072, 0.0072, 0.048, 10)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.0255, 0)))
	var nub := _cyl(0.0034, 0.0034, 0.0025, 8)
	st.append_from(nub, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.0508, 0)))
	return st.commit()

static func _junk_mesh(kind: String) -> Mesh:
	match kind:
		"paper":
			var s := SphereMesh.new()
			s.radius = 0.045
			s.height = 0.09
			s.radial_segments = 8
			s.rings = 4
			return s
		"can":
			var c := CylinderMesh.new()
			c.top_radius = 0.033
			c.bottom_radius = 0.033
			c.height = 0.12
			c.radial_segments = 10
			c.rings = 1
			return c
		"bottle":
			var b := CylinderMesh.new()
			b.top_radius = 0.030
			b.bottom_radius = 0.038
			b.height = 0.24
			b.radial_segments = 10
			b.rings = 1
			return b
		"news":
			var n := BoxMesh.new()
			n.size = Vector3(0.30, 0.008, 0.22)
			return n
		"butt":
			var t := CylinderMesh.new()
			t.top_radius = 0.004
			t.bottom_radius = 0.004
			t.height = 0.075
			t.radial_segments = 5
			t.rings = 1
			return t
	var box := BoxMesh.new()
	return box

static func _build_mat(id: String) -> StandardMaterial3D:
	var d := Items.get_def(id)
	var col: Color = d.get("color", Color(0.8, 0.8, 0.8))
	var junk := str(JUNK.get(id, ""))
	if junk != "":
		return _junk_mat(junk, col)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	match str(d.get("shape", "box")):
		"flat":
			# 纸片走纸张 PBR：自带纤维和泛黄，tint 沿用物品色。
			return Geom.paper_material(col, 0.4)
		"can":
			m.metallic = 0.55
			m.roughness = 0.45
		"bottle":
			m.roughness = 0.25
		"clock":
			# 黄铜壳子：一点金属感，暗处还能看出是金属不是塑料
			m.metallic = 0.42
			m.roughness = 0.48
		"battery":
			m.metallic = 0.55
			m.roughness = 0.42
		"tool":
			m.roughness = 0.60
		_:
			m.roughness = 0.80
	_emissive_if_backrooms(m, id, col)
	return m

## 地面杂物的材质。反照率按"落在这层地上的垃圾"调，不按新纸调：
## 第一版用了近白色，L1 那种几乎全黑的仓库里每一件都亮成一个白点，像贴上去的贴纸。
static func _junk_mat(kind: String, col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	match kind:
		"can":
			m.metallic = 0.55
			m.roughness = 0.55
		"bottle":
			m.roughness = 0.28
		"news":
			m.roughness = 0.96
		"butt":
			m.roughness = 0.92
		_:
			m.roughness = 0.95
	return m

## 后室物品（有 Wikidot 编号的）带一点点自发光，暗处也能认出轮廓。
## 原来是 0.35，暗房间里会烧成一根发白的光棒，和旁边的空罐子完全不像一类东西；
## 现在压到 0.12——够在黑影里挑出来，又还是个瓶子。
static func _emissive_if_backrooms(m: StandardMaterial3D, id: String, col: Color) -> void:
	if not Items.is_backrooms(id):
		return
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 0.12
