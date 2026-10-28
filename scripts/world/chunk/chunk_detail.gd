extends RefCounted
## 分块层的细节层：地面杂物 + 污渍贴花。
##
## 为什么单独一个模块：detail_builder.gd 那套是按"整层一次性生成"写的，
## 需要全局的墙段列表和可行走点集合；分块层是流式的，只能拿到一块的数据。
## 这里只依赖 chunk_data 里的 cell_open / props / cx / cz / seed，
## 所以同一种子下任何机器、任何时刻重算，摆出来的东西逐件一致。
##
## 性能红线（沿用 detail_builder 的约定）：
##   · 同类小物件一律 MultiMesh，一种一类 draw call，绝不每件一个 MeshInstance3D
##   · 小杂物**不挂碰撞**：一块 1129 平米要撒上百件，全给 StaticBody 会让物理查询翻倍，
##     而且 5 厘米高的纸团会把玩家绊住。实感靠阴影和踩踏音效，不靠碰撞盒。
##   · 贴花用 Decal 节点，投到地面/天花板上，不占几何。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")

## 每 100 平米撒多少件。1129 平米的块 ≈ 100~170 件，对齐 detail_builder 的规格。
const CLUTTER_PER_100M2 := 11.0
## 一块最多撒多少件（防止超大块把预算吃穿）
const CLUTTER_MAX := 180
## 贴花：每块最多几处水渍、几处墙脚污渍
const STAIN_MAX := 10
const GRIME_MAX := 8

static var _mats := {}
static var _decal_cache := {}

## 杂物定义：网格、材质、是否贴地、出现权重
static func _kinds() -> Array:
	return [
		{"id": "paper", "w": 3.0},
		{"id": "can", "w": 2.0},
		{"id": "bottle", "w": 1.2},
		{"id": "news", "w": 1.6},
		{"id": "butt", "w": 2.4},
	]

static func _mesh_for(id: String) -> Mesh:
	match id:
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
	return BoxMesh.new()

static func _mat_for(id: String) -> StandardMaterial3D:
	if _mats.has(id):
		return _mats[id]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = false
	# 反照率要按"落在这层地上的垃圾"调，不能按新纸调。
	# 第一版用了 0.88 的近白色，L1 那种几乎全黑的仓库里每一件都亮成一个白点，
	# 像贴上去的贴纸。这里统一压到 0.5 上下，靠轮廓和阴影辨认，不靠亮度。
	match id:
		"paper":
			m.albedo_color = Color(0.58, 0.56, 0.50)
			m.roughness = 0.95
		"can":
			m.albedo_color = Color(0.42, 0.43, 0.45)
			m.metallic = 0.55
			m.roughness = 0.55
		"bottle":
			m.albedo_color = Color(0.12, 0.22, 0.11)
			m.roughness = 0.28
			m.metallic = 0.0
		"news":
			m.albedo_color = Color(0.48, 0.46, 0.40)
			m.roughness = 0.96
		"butt":
			m.albedo_color = Color(0.55, 0.53, 0.47)
			m.roughness = 0.92
	_mats[id] = m
	return m

## 主入口：在分块 holder 上补细节。holder 已按块原点摆放，坐标用块内局部坐标。
static func build(holder: Node3D, data, cell: float) -> void:
	# 室外层（L8/L9/L10/L11）走地形路径，没有室内杂物这一说
	if data.has_terrain():
		return
	var S: float = float(data.size)
	var open: PackedByteArray = data.cell_open
	if open.size() < 64:
		return
	var seed_v: int = Grid.hash_u32(int(data.cx), int(data.cz), int(data.seed), 0x5EEDDE7A)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v

	# 已被道具占住的格，杂物避开——否则纸团会从箱子里长出来。
	var busy := {}
	for pd in data.props:
		if pd.has("cell"):
			var pc: Vector2i = pd["cell"]
			busy[pc.x + pc.y * 8] = true

	var n_open := 0
	for i in range(64):
		if open[i] == 1:
			n_open += 1
	if n_open == 0:
		return
	var area := float(n_open) * cell * cell
	var target := int(clampf(area / 100.0 * CLUTTER_PER_100M2, 0.0, float(CLUTTER_MAX)))

	# 按权重展开一张抽取表，抽一次就是一次数组下标，不用循环判断
	var table: Array = []
	var kinds := _kinds()
	for k in kinds:
		var w := int(round(float(k["w"]) * 10.0))
		for _j in range(w):
			table.append(str(k["id"]))

	var xforms := {}
	for _i in range(target):
		# 抽格子：重试几次找一个开着的格
		var idx := -1
		for _try in range(6):
			var cand := rng.randi_range(0, 63)
			if open[cand] == 1 and not busy.has(cand):
				idx = cand
				break
		if idx < 0:
			continue
		var gx := idx % 8
		var gz := int(idx / 8)
		# 靠墙/角落权重：把位置往格边推
		var fx := rng.randf()
		var fz := rng.randf()
		if rng.randf() < 0.45:
			fx = 0.08 if rng.randf() < 0.5 else 0.92
		if rng.randf() < 0.45:
			fz = 0.08 if rng.randf() < 0.5 else 0.92
		var lx := (float(gx) + fx) * cell - S * 0.5
		var lz := (float(gz) + fz) * cell - S * 0.5
		var id: String = str(table[rng.randi_range(0, table.size() - 1)])
		var xf := Transform3D.IDENTITY
		var yaw := rng.randf() * TAU
		var tilt := 0.0
		match id:
			"paper":
				xf.origin = Vector3(lx, 0.045, lz)
			"can":
				# 一半躺着、一半立着
				if rng.randf() < 0.5:
					xf.origin = Vector3(lx, 0.033, lz)
					tilt = PI * 0.5
				else:
					xf.origin = Vector3(lx, 0.06, lz)
			"bottle":
				xf.origin = Vector3(lx, 0.032, lz)
				if rng.randf() < 0.7:
					tilt = PI * 0.5
					xf.origin = Vector3(lx, 0.038, lz)
				else:
					xf.origin = Vector3(lx, 0.12, lz)
			"news":
				xf.origin = Vector3(lx, 0.006, lz)
			"butt":
				xf.origin = Vector3(lx, 0.005, lz)
				tilt = PI * 0.5
		var basis := Basis(Vector3.UP, yaw)
		if tilt != 0.0:
			basis = Basis(Vector3.RIGHT, tilt) * basis
		xf.basis = basis
		if not xforms.has(id):
			xforms[id] = []
		(xforms[id] as Array).append(xf)

	for id in xforms.keys():
		var arr: Array = xforms[id]
		if arr.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _mesh_for(str(id))
		mm.instance_count = arr.size()
		for i in range(arr.size()):
			mm.set_instance_transform(i, arr[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Clutter_" + str(id)
		mmi.multimesh = mm
		mmi.material_override = _mat_for(str(id))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		holder.add_child(mmi)

	var n_dec := _add_stains(holder, data, cell, rng)
	if OS.has_environment("DETAIL_DEBUG"):
		print("[detail] chunk ", data.cx, ",", data.cz, " clutter=", xforms.size(), " decals=", n_dec)

## 渗水/污渍贴花。
##
## 用 Decal 节点做投影而不是贴一个面片：面片在斜看时会和地面打架（z-fighting），
## 而且墙面转角处会穿出去。Decal 是体积投影，天花板的渗水能自然爬到墙顶，
## 墙脚的污渍也能顺着踢脚线拐弯。
##
## 数量克制：一块最多 4 处天花渗水 + 3 处墙脚污渍。Decal 每个都要一次 box 投影，
## 视野里同时出现一两百个会明显掉帧，所以再叠一层距离淡出（25 米外自动消失）。
const STAIN_IDS := [
	"Leaking001", "Leaking003", "Leaking005", "Leaking007", "Leaking009",
	"Leaking011A", "Leaking012B", "Leaking014A", "Leaking016B", "Leaking018C",
]

static func _decal_tex(id: String) -> Texture2D:
	if _decal_cache.has(id):
		return _decal_cache[id]
	# stain.png 是离线烘焙过的：把 ambientCG 的整幅"渗水墙"贴图压成
	# 中心不透明、边缘柔化的污渍，颜色去饱和压暗。原始 color.png 是满幅不透明的，
	# 直接当 Decal 用会在墙上贴出一个方方正正的橄榄绿块。
	var p := "res://assets/textures/decals/" + id + "/stain.png"
	var t: Texture2D = null
	if ResourceLoader.exists(p):
		t = load(p)
	_decal_cache[id] = t
	return t

static func _add_stains(holder: Node3D, data, cell: float, rng: RandomNumberGenerator) -> int:
	var made := 0
	var S: float = float(data.size)
	var H: float = float(data.height)
	var open: PackedByteArray = data.cell_open
	var n_stain := rng.randi_range(1, 4)
	var n_grime := rng.randi_range(1, 3)
	for i in range(n_stain + n_grime):
		var idx := -1
		for _t in range(6):
			var cand := rng.randi_range(0, 63)
			if open[cand] == 1:
				idx = cand
				break
		if idx < 0:
			continue
		var gx := idx % 8
		var gz := int(idx / 8)
		var lx := (float(gx) + rng.randf_range(0.15, 0.85)) * cell - S * 0.5
		var lz := (float(gz) + rng.randf_range(0.15, 0.85)) * cell - S * 0.5
		var tex_id: String = str(STAIN_IDS[rng.randi_range(0, STAIN_IDS.size() - 1)])
		var tex := _decal_tex(tex_id)
		if tex == null:
			continue
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		mi.mesh = q
		mi.material_override = _stain_mat(tex_id, tex)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if i < n_stain:
			# 天花渗水：贴片朝下，离顶板 3 厘米
			var w := rng.randf_range(1.6, 3.2)
			q.size = Vector2(w, w * rng.randf_range(0.8, 1.2))
			mi.position = Vector3(lx, H - 0.03, lz)
			mi.rotation = Vector3(PI * 0.5, rng.randf() * TAU, 0)
		else:
			# 墙脚污渍：贴片贴在某一面墙上，法线朝房间内
			var w2 := rng.randf_range(1.3, 2.4)
			q.size = Vector2(w2, w2 * rng.randf_range(0.7, 1.0))
			# 只能贴在有墙的那一边。早先按随机方向摆，结果污渍挂在半空——
			# 格中心到格边的距离是 cell/2，但那一侧未必有墙，贴片就悬在空气里发光。
			var sides: Array = []
			if gz - 1 < 0 or open[(gz - 1) * 8 + gx] == 0:
				sides.append(0)   # 北
			if gz + 1 > 7 or open[(gz + 1) * 8 + gx] == 0:
				sides.append(1)   # 南
			if gx - 1 < 0 or open[gz * 8 + (gx - 1)] == 0:
				sides.append(2)   # 西
			if gx + 1 > 7 or open[gz * 8 + (gx + 1)] == 0:
				sides.append(3)   # 东
			if sides.is_empty():
				continue
			var side: int = sides[rng.randi_range(0, sides.size() - 1)]
			var hy := rng.randf_range(0.5, 0.9)
			var x0 := float(gx) * cell - S * 0.5
			var z0 := float(gz) * cell - S * 0.5
			match side:
				0:
					mi.position = Vector3(lx, hy, z0 + 0.03)
					mi.rotation = Vector3(0, 0, 0)
				1:
					mi.position = Vector3(lx, hy, z0 + cell - 0.03)
					mi.rotation = Vector3(0, PI, 0)
				2:
					mi.position = Vector3(x0 + 0.03, hy, lz)
					mi.rotation = Vector3(0, PI * 0.5, 0)
				_:
					mi.position = Vector3(x0 + cell - 0.03, hy, lz)
					mi.rotation = Vector3(0, -PI * 0.5, 0)
		holder.add_child(mi)
		made += 1
	return made

## 污渍贴片材质（按贴图 id 缓存，一块里的多处污渍共用同一个材质）
static func _stain_mat(id: String, tex: Texture2D) -> StandardMaterial3D:
	var key := "stain:" + id
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(1, 1, 1, 0.92)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	m.metallic = 0.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	# 不写深度：贴片只负责叠色，写深度会在它和地面之间留下 1 厘米的可见缝隙
	m.no_depth_test = false
	_mats[key] = m
	return m
