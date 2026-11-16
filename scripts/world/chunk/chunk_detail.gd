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
##   · 但**每一件都能捡**：玩家走近的那几件由 ClutterField 升格成正常的 Pickup 节点，
##     和箱子上的补给走同一条拾取逻辑。地上的东西不预分成"装饰"和"掉落物"。
##   · 污渍用贴片，不用 Decal 节点（本项目的渲染路径里 Decal 不出图）。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Field := preload("res://scripts/world/chunk/clutter_field.gd")
const Geom := preload("res://scripts/world/geom.gd")

## 每 100 平米撒多少件。1129 平米的块 ≈ 100~170 件，对齐 detail_builder 的规格。
const CLUTTER_PER_100M2 := 11.0
## 一块最多撒多少件（防止超大块把预算吃穿）
const CLUTTER_MAX := 180
## 贴花：每块最多几处水渍、几处墙脚污渍
const STAIN_MAX := 10
const GRIME_MAX := 8
## 墙脚碎屑：一块固定撒多少片。全部并进一个 MultiMesh，一次 draw call。
const DEBRIS_N := 26

## 污渍材质缓存（key = "stain:<贴图 id>"）
static var _mats := {}
static var _decal_cache := {}

## 撒哪些东西、各多少权重。id 就是物品 id——碎屑和补给共用一张物品表，
## 网格和材质都从 ItemVisual 取，所以远处画出来的和捡到手里的是同一个模型。
static func _kinds() -> Array:
	return [
		{"id": "paper_ball", "w": 3.0},
		{"id": "can_empty", "w": 2.0},
		{"id": "bottle_empty", "w": 1.2},
		{"id": "news_old", "w": 1.6},
		{"id": "cig_butt", "w": 2.4},
	]

## 主入口：在分块 holder 上补细节。holder 已按块原点摆放，坐标用块内局部坐标。
## uid_of 由流式器给（块坐标 + 序号 -> 存档 uid），taken 是已经捡过的集合：
## 捡走的散落物和补给一样写进存档，回头再走进这一块不会再长出来。
static func build(holder: Node3D, data, cell: float, uid_of := Callable(), taken := {}) -> void:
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
		# 按"形状种类"分支而不是按物品 id：加一件新的杂物只要在 ItemVisual.JUNK
		# 里登记种类，这里不用跟着改（早先按 id 分支，改 id 之后整块静默失效，
		# 一百多件全堆在块原点）。
		match str(ItemVisual.JUNK.get(id, "")):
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
				if rng.randf() < 0.7:
					xf.origin = Vector3(lx, 0.038, lz)
					tilt = PI * 0.5
				else:
					xf.origin = Vector3(lx, 0.12, lz)
			"news":
				xf.origin = Vector3(lx, 0.006, lz)
			"butt":
				xf.origin = Vector3(lx, 0.005, lz)
				tilt = PI * 0.5
			_:
				xf.origin = Vector3(lx, 0.05, lz)
		var basis := Basis(Vector3.UP, yaw)
		if tilt != 0.0:
			basis = Basis(Vector3.RIGHT, tilt) * basis
		xf.basis = basis
		if not xforms.has(id):
			xforms[id] = []
		(xforms[id] as Array).append(xf)

	# 交互层：一整块的散落物共用一个 ClutterField，负责把走近的那几件
	# 升格成正常 Pickup。渲染仍然在上面那几个 MultiMesh 里，节点本身不画东西。
	var field := Field.new()
	field.name = "Clutter"
	holder.add_child(field)

	var n_items := 0
	for id in xforms.keys():
		var arr: Array = xforms[id]
		if arr.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = ItemVisual.mesh_for(str(id))
		mm.instance_count = arr.size()
		for i in range(arr.size()):
			mm.set_instance_transform(i, arr[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Clutter_" + str(id)
		mmi.multimesh = mm
		mmi.material_override = ItemVisual.mat_for(str(id))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		holder.add_child(mmi)
		field.attach(str(id), mm, uid_of, taken, arr)
		n_items += arr.size()

	var n_dec := _add_stains(holder, data, cell, rng)
	var n_oil := _add_oil(holder, data, cell, rng)
	var n_wet := _add_wet(holder, data, cell, rng)
	var n_deb := _add_debris(holder, data, cell, rng)
	if OS.has_environment("DETAIL_DEBUG"):
		print("[detail] chunk ", data.cx, ",", data.cz, " items=", n_items,
			" decals=", n_dec, " oil=", n_oil, " wet=", n_wet, " debris=", n_deb)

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
			# 天花渗水：贴片朝下，离顶板 3 厘米。
			# 顶板高度取这一格的吊顶（下沉吊顶的格低 0.42 米），
			# 否则污渍会浮在下沉板上方，看不见。
			var w := rng.randf_range(1.6, 3.2)
			q.size = Vector2(w, w * rng.randf_range(0.8, 1.2))
			mi.position = Vector3(lx, float(data.ceil_y_at(gx, gz)) - 0.03, lz)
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

## 地面油渍 / 沥青渍。
##
## 贴图直接用水渍那一套，把 albedo 压到近黑——水痕的软边和油迹的软边是一回事，
## 区别只在颜色和光泽。车库、仓库这类地方多，纯办公室偶尔一摊，露天层不撒。
const OIL_IDS := ["Leaking002", "Leaking004", "Leaking006", "Leaking008"]

static func _oil_count(rng: RandomNumberGenerator) -> int:
	var b := ""
	var lv: Dictionary = Levels.get_def(Game.level_id)
	if not lv.is_empty():
		b = str(lv.get("builder", ""))
	if b == "garage" or b == "warehouse":
		return rng.randi_range(1, 4)
	if b == "water" or b == "field" or b == "suburb":
		return 0
	return rng.randi_range(0, 1)

static func _add_oil(holder: Node3D, data, cell: float, rng: RandomNumberGenerator) -> int:
	var n := _oil_count(rng)
	if n <= 0:
		return 0
	var S: float = float(data.size)
	var open: PackedByteArray = data.cell_open
	var made := 0
	for _i in range(n):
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
		var lx := (float(gx) + rng.randf_range(0.2, 0.8)) * cell - S * 0.5
		var lz := (float(gz) + rng.randf_range(0.2, 0.8)) * cell - S * 0.5
		var tex_id: String = str(OIL_IDS[rng.randi_range(0, OIL_IDS.size() - 1)])
		var tex := _decal_tex(tex_id)
		if tex == null:
			continue
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		# 油摊比水渍大：贴着地面一大片，边缘靠贴图自己化开
		var w := rng.randf_range(1.5, 3.0)
		q.size = Vector2(w, w * rng.randf_range(0.75, 1.15))
		mi.mesh = q
		mi.material_override = _oil_mat(tex_id, tex)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(lx, 0.012, lz)
		mi.rotation = Vector3(-PI * 0.5, rng.randf() * TAU, 0)
		holder.add_child(mi)
		made += 1
	return made

## 地毯水渍。和油渍共用同一批软边贴图，区别在颜色和粗糙度：
## 水渍是暗黄褐、有一点湿亮；油渍是近黑、更亮。L0 的潮湿地毯是原页的
## 标志性细节，但整张贴图里的水渍是固定图案，平铺后每 2 米重复一次；
## 这里按块再叠几摊随机位置的水渍，近处才不像一张循环贴图。
const WET_IDS := ["Leaking003", "Leaking005", "Leaking007", "Leaking012B", "Leaking016B"]

static func _add_wet(holder: Node3D, data, cell: float, rng: RandomNumberGenerator) -> int:
	var n := rng.randi_range(1, 3)
	if n <= 0:
		return 0
	var S: float = float(data.size)
	var open: PackedByteArray = data.cell_open
	var made := 0
	for _i in range(n):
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
		var tex_id: String = str(WET_IDS[rng.randi_range(0, WET_IDS.size() - 1)])
		var tex := _decal_tex(tex_id)
		if tex == null:
			continue
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		var w := rng.randf_range(1.1, 2.4)
		q.size = Vector2(w, w * rng.randf_range(0.65, 1.05))
		mi.mesh = q
		mi.material_override = _wet_mat(tex_id, tex)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(lx, 0.011, lz)
		mi.rotation = Vector3(-PI * 0.5, rng.randf() * TAU, 0)
		holder.add_child(mi)
		made += 1
	return made

static func _wet_mat(id: String, tex: Texture2D) -> StandardMaterial3D:
	var key := "wet:" + id
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	# 潮黄褐：比油渍亮、比地毯暗，叠在黄地毯上像一块吸饱水的绒面
	m.albedo_color = Color(0.24, 0.20, 0.13, 0.62)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.42
	m.metallic = 0.0
	m.no_depth_test = false
	_mats[key] = m
	return m

## 墙脚碎屑：石膏/矿棉板掉下来的小碎块。全部躺在地上，不挂碰撞，
## 也不参与拾取——踩上去的实感靠脚下的碎屑音效，不靠一百个碰撞盒。
static var _debris_mat_cache: Material

static func _debris_material() -> Material:
	if _debris_mat_cache != null:
		return _debris_mat_cache
	_debris_mat_cache = Geom.pbr_texture("damaged_concrete_floor", 0.28,
		Color(0.68, 0.63, 0.52),
		{"normal_scale": 0.45, "roughness": 0.94, "metallic": 0.0})
	return _debris_mat_cache

static func _add_debris(holder: Node3D, data, cell: float, rng: RandomNumberGenerator) -> int:
	var open: PackedByteArray = data.cell_open
	var S: float = float(data.size)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3(0.058, 0.026, 0.044)
	mm.mesh = bm
	mm.instance_count = DEBRIS_N
	var made := 0
	for i in range(DEBRIS_N):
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
		var fx := rng.randf()
		var fz := rng.randf()
		# 七成推到墙脚：碎屑是墙皮/吊顶掉下来的，落在房间正中间不合常理
		if rng.randf() < 0.70:
			if rng.randf() < 0.5:
				fx = 0.05 if rng.randf() < 0.5 else 0.95
			else:
				fz = 0.05 if rng.randf() < 0.5 else 0.95
		var lx := (float(gx) + fx) * cell - S * 0.5
		var lz := (float(gz) + fz) * cell - S * 0.5
		var s := 0.55 + rng.randf() * 1.15
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3(s, 0.45 + rng.randf() * 0.9, s))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(lx, 0.012, lz)))
		made += 1
	if made <= 0:
		return 0
	mm.instance_count = made
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Debris"
	mmi.multimesh = mm
	mmi.material_override = _debris_material()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mmi)
	return made

## 油渍材质：同一张贴图压到近黑，粗糙度压低一点，让它在暗处有一点湿亮。
static func _oil_mat(id: String, tex: Texture2D) -> StandardMaterial3D:
	var key := "oil:" + id
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(0.055, 0.050, 0.048, 0.96)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.34
	m.metallic = 0.0
	m.no_depth_test = false
	_mats[key] = m
	return m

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
