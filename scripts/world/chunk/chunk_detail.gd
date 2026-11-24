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

	var xforms := _scatter(open, data, cell, S, target, busy, table, rng)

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

# =====================================================================================
# 散落物的位置与姿态
# =====================================================================================
#
# 均匀撒点是最不像"有人住过"的做法：真实的空房间里，垃圾是被人扫到墙脚、
# 被风推到角落、被踢到一边的，中间的人流线是干净的。所以这里按三条规则来：
#   1. 成堆——七八成的东西集中在几处墙脚/角落，一堆十来件挤在一起；
#   2. 留路——走廊格中间留一条不撒东西的带子，走进去就是一条干净小径；
#   3. 姿态随机——每件独立转，但按旋转后的包围盒贴回地面，不浮空也不陷地。

## 撒点主入口。返回 {物品 id: [Transform3D...]}，和 MultiMesh 里写的是同一份。
static func _scatter(open: PackedByteArray, data, cell: float, S: float, target: int,
		busy: Dictionary, table: Array, rng: RandomNumberGenerator) -> Dictionary:
	var xforms := {}
	if target <= 0 or table.is_empty():
		return xforms
	var left := target
	# 七成进堆，剩下的当零星散件（被踢到一边的、从堆里滚出来的）。
	var pile_total := int(round(float(target) * 0.70))
	var n_piles := int(clampf(round(float(target) * 0.075), 2.0, 7.0))
	var per_pile := maxi(3, int(round(float(pile_total) / float(n_piles))))
	for _pi in range(n_piles):
		if left <= 0:
			break
		var a := _wall_anchor(open, data, cell, S, busy, rng)
		if a.is_empty():
			continue
		var n := mini(per_pile, left)
		# 堆的大小跟着件数走：十来件挤在半个平方米里会互相穿插，摊到一米左右才像一堆垃圾
		var spread := clampf(0.34 * sqrt(float(n)), 0.50, 1.05)
		for _ii in range(n):
			var p = _near_anchor(a, open, data, cell, S, rng, spread)
			if p == null:
				continue
			_push(xforms, _pick_id(table, rng), p, rng)
			left -= 1
	# 零星散件：同样贴墙，落在堆外一米以内，像被谁一脚踢开的
	var guard := 0
	while left > 0 and guard < target * 8:
		guard += 1
		var a2 := _wall_anchor(open, data, cell, S, busy, rng)
		if a2.is_empty():
			continue
		var q = _near_anchor(a2, open, data, cell, S, rng)
		if q == null:
			continue
		left -= 1
		_push(xforms, _pick_id(table, rng), q, rng)
	return xforms

static func _pick_id(table: Array, rng: RandomNumberGenerator) -> String:
	return str(table[rng.randi_range(0, table.size() - 1)])

static func _push(xforms: Dictionary, id: String, pos: Vector3,
		rng: RandomNumberGenerator) -> void:
	if not xforms.has(id):
		xforms[id] = []
	(xforms[id] as Array).append(_pose(id, pos, rng))

## 这一格是不是开着的（有地板）。墙要看 _wall_at，两者不是一回事：
## L0 的 64 格全都有地板，墙是立在格与格之间的，光看 cell_open 会以为整块空场。
static func _is_open(open: PackedByteArray, gx: int, gz: int) -> bool:
	if gx < 0 or gx > 7 or gz < 0 or gz > 7:
		return false
	return open[gz * 8 + gx] == 1

## 这一格的某个方向有没有墙。越界按有墙算，分块边界的门洞已经在生成器里拆掉了，
## 所以墙表本身就是最终答案，不用再单独查 boundary_gates。
static func _wall_at(data, gx: int, gz: int, dx: int, dz: int) -> bool:
	return data.wall_between(Vector2i(gx, gz), Vector2i(gx + dx, gz + dz))

## 找一个墙脚落点。优先级：两面墙相交的角落 > 单面墙的墙脚 > 块边界的墙脚 > 空地。
##
## 真实房间里的垃圾几乎全在角落——两面围合，风推过来就出不去；墙脚次之；
## 房间中间只有被人踢过去的零星几件。角落必须单独一轮去找：单面墙的格子
## 数量碾压角落，混在同一个随机池里抽，结果会是满屋墙脚、一个角落都没有。
##
## 返回 {pos, in: 指向房间内的水平法线}；四面全开（大厅正中）就返回空。
static func _wall_anchor(open: PackedByteArray, data, cell: float, S: float,
		busy: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	# 块边界也是真墙，但一块只有 28 个边界格：七堆全挤上去会沿着块缝连成一条
	# 几十米长的垃圾带。内部有墙就优先用内部，边界只当备选。
	var edge_hit := {}
	var corner_hit := {}
	# 第一轮：只认两面墙相交的角落
	for _t in range(20):
		var idx := rng.randi_range(0, 63)
		if open[idx] != 1 or busy.has(idx):
			continue
		var gx := idx % 8
		var gz := int(idx / 8)
		var rec := _edge_point(data, gx, gz, cell, S, rng, true)
		if rec.is_empty():
			continue
		if gx > 0 and gx < 7 and gz > 0 and gz < 7:
			return rec
		if corner_hit.is_empty():
			corner_hit = rec
	if not corner_hit.is_empty():
		return corner_hit
	# 第二轮：单面墙的墙脚
	for _t in range(16):
		var idx := rng.randi_range(0, 63)
		if open[idx] != 1 or busy.has(idx):
			continue
		var gx := idx % 8
		var gz := int(idx / 8)
		var rec := _edge_point(data, gx, gz, cell, S, rng, false)
		if rec.is_empty():
			continue
		if gx > 0 and gx < 7 and gz > 0 and gz < 7:
			return rec
		if edge_hit.is_empty():
			edge_hit = rec
	if not edge_hit.is_empty() and rng.randf() < 0.90:
		return edge_hit
	return _open_anchor(open, cell, S, busy, rng)

## 在一格里贴着墙取一点。corner 为真时要求至少两面墙，落点压在两条墙的交角上；
## 为假时只要求有一面墙，落点在那面墙的墙脚，另一维随机偏向格子的一侧
## （垃圾不会正好躺在格子正中）。
static func _edge_point(data, gx: int, gz: int, cell: float, S: float,
		rng: RandomNumberGenerator, corner: bool) -> Dictionary:
	var w := _wall_at(data, gx, gz, -1, 0)
	var e := _wall_at(data, gx, gz, 1, 0)
	var n := _wall_at(data, gx, gz, 0, -1)
	var s := _wall_at(data, gx, gz, 0, 1)
	var n_sides := int(w) + int(e) + int(n) + int(s)
	if n_sides == 0 or (corner and n_sides < 2):
		return {}
	# 离墙 0.14~0.40 米：贴太死会插进踢脚线，太远就不像墙脚的堆积
	var off_x := rng.randf_range(0.14, 0.40) / cell
	var off_z := rng.randf_range(0.14, 0.40) / cell
	var fx := 0.5
	var fz := 0.5
	var ix := 0.0
	var iz := 0.0
	if w:
		fx = off_x
		ix += 1.0
	elif e:
		fx = 1.0 - off_x
		ix -= 1.0
	else:
		fx = rng.randf_range(0.20, 0.42) if rng.randf() < 0.5 else rng.randf_range(0.58, 0.80)
	if n:
		fz = off_z
		iz += 1.0
	elif s:
		fz = 1.0 - off_z
		iz -= 1.0
	else:
		fz = rng.randf_range(0.20, 0.42) if rng.randf() < 0.5 else rng.randf_range(0.58, 0.80)
	if _in_lane(data, gx, gz, fx, fz, cell):
		return {}
	var dir := Vector2(ix, iz)
	if dir.length_squared() < 0.0001:
		var a := rng.randf() * TAU
		dir = Vector2(cos(a), sin(a))
	return {
		"pos": Vector3((float(gx) + fx) * cell, 0.0,
			(float(gz) + fz) * cell),
		"in": dir.normalized(),
	}

## 没有墙可依的堆：贴着一格的角落放。空地正中央是最不像有人待过的地方——
## 真实的垃圾会被扫到边上，哪怕周围没有墙。
static func _open_anchor(open: PackedByteArray, cell: float, S: float,
		busy: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	for _t in range(10):
		var idx := rng.randi_range(0, 63)
		if open[idx] != 1 or busy.has(idx):
			continue
		var gx := idx % 8
		var gz := int(idx / 8)
		# 四个格角随机挑一个，离两条格边各 0.10~0.34 格
		var fx := rng.randf_range(0.10, 0.34) if rng.randf() < 0.5 else rng.randf_range(0.66, 0.90)
		var fz := rng.randf_range(0.10, 0.34) if rng.randf() < 0.5 else rng.randf_range(0.66, 0.90)
		var ang := rng.randf() * TAU
		return {
			"pos": Vector3((float(gx) + fx) * cell, 0.0,
				(float(gz) + fz) * cell),
			"in": Vector2(cos(ang), sin(ang)),
		}
	return {}

## 在锚点周围撒一件：主要沿墙面铺开，往房间里的偏移小得多。
## 墙角的一堆是"塌下去"的扁椭圆，不是均匀的圆盘。
static func _near_anchor(a: Dictionary, open: PackedByteArray, data, cell: float, S: float,
		rng: RandomNumberGenerator, spread := 0.55) -> Variant:
	var base: Vector3 = a["pos"]
	var inward: Vector2 = a["in"]
	var along := Vector2(-inward.y, inward.x)
	# 沿墙铺开 ±spread 米，离墙 0~1.1×spread 米；开平方让靠近墙面的概率更高
	var u := rng.randf_range(-spread, spread)
	var v := sqrt(rng.randf()) * spread * 1.1
	var off := along * u + inward * v
	var p := base + Vector3(off.x, 0.0, off.y)
	# 落点必须还在开着的格子里，否则会穿进隔壁的墙
	var gx := int(floor(p.x / cell))
	var gz := int(floor(p.z / cell))
	if not _is_open(open, gx, gz):
		return null
	var fx := p.x / cell - float(gx)
	var fz := p.z / cell - float(gz)
	if _in_lane(data, gx, gz, fx, fz, cell):
		return null
	return p

## 人流道。走廊格（前后通、左右是墙）的中间留一条不撒东西的带子，
## 于是走廊中间自然空出一条干净的小径，杂物全在两边墙脚。
## 房间和路口不判这条，靠"只堆墙脚"把中间空出来。
static func _in_lane(data, gx: int, gz: int, fx: float, fz: float, cell: float) -> bool:
	var n := not _wall_at(data, gx, gz, 0, -1)
	var s := not _wall_at(data, gx, gz, 0, 1)
	var w := not _wall_at(data, gx, gz, -1, 0)
	var e := not _wall_at(data, gx, gz, 1, 0)
	if n and s and not w and not e:
		return absf(fx - 0.5) * cell < 0.95
	if w and e and not n and not s:
		return absf(fz - 0.5) * cell < 0.95
	return false

## 随机姿态。稳定朝向和倾斜由 ItemVisual.settle_basis 算（碎屑层和掉落物共用），
## 这里只负责把包围盒最低点贴回地面，所以任何姿态都不会浮空或者陷进地板。
static func _pose(id: String, pos: Vector3, rng: RandomNumberGenerator) -> Transform3D:
	var basis: Basis = ItemVisual.settle_basis(id, rng) * ItemVisual.basis_for(id)
	return Transform3D(basis, Vector3(pos.x, ItemVisual.ground_offset(id, basis), pos.z))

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
		var lx := (float(gx) + rng.randf_range(0.15, 0.85)) * cell
		var lz := (float(gz) + rng.randf_range(0.15, 0.85)) * cell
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
			var w := rng.randf_range(1.3, 2.4)
			q.size = Vector2(w, w * rng.randf_range(0.8, 1.1))
			lx = clampf(lx, float(gx) * cell + w * 0.6 + 0.1, float(gx + 1) * cell - w * 0.6 - 0.1)
			lz = clampf(lz, float(gz) * cell + w * 0.6 + 0.1, float(gz + 1) * cell - w * 0.6 - 0.1)
			mi.position = Vector3(lx, float(data.ceil_y_at(gx, gz)) - 0.03, lz)
			mi.rotation = Vector3(PI * 0.5, rng.randf() * TAU, 0)
		else:
			# 墙脚污渍：贴片贴在某一面墙上，法线朝房间内
			var w2 := rng.randf_range(1.0, 1.6)
			q.size = Vector2(w2, w2 * rng.randf_range(0.7, 1.0))
			# 只能贴在有墙的那一边。早先按随机方向摆，结果污渍挂在半空——
			# 格中心到格边的距离是 cell/2，但那一侧未必有墙，贴片就悬在空气里发光。
			var sides: Array = []
			if data.has_wall_h(gx, gz) and data.door_h(gx, gz) == 0:
				sides.append(0)   # 北
			if gz + 1 < 8 and data.has_wall_h(gx, gz + 1) and data.door_h(gx, gz + 1) == 0:
				sides.append(1)   # 南
			if data.has_wall_v(gx, gz) and data.door_v(gx, gz) == 0:
				sides.append(2)   # 西
			if gx + 1 < 8 and data.has_wall_v(gx + 1, gz) and data.door_v(gx + 1, gz) == 0:
				sides.append(3)   # 东
			if sides.is_empty():
				continue
			var side: int = sides[rng.randi_range(0, sides.size() - 1)]
			q.size = Vector2(w2, rng.randf_range(0.5, 0.78))
			var hy := 0.13 + q.size.y * 0.5
			var x0c := float(gx) * cell
			var z0c := float(gz) * cell
			lx = clampf(lx, x0c + w2 * 0.5 + 0.25, x0c + cell - w2 * 0.5 - 0.25)
			lz = clampf(lz, z0c + w2 * 0.5 + 0.25, z0c + cell - w2 * 0.5 - 0.25)
			var x0 := float(gx) * cell
			var z0 := float(gz) * cell
			match side:
				0:
					mi.position = Vector3(lx, hy, z0 + 0.154)
					mi.rotation = Vector3(0, 0, 0)
				1:
					mi.position = Vector3(lx, hy, z0 + cell - 0.154)
					mi.rotation = Vector3(0, PI, 0)
				2:
					mi.position = Vector3(x0 + 0.154, hy, lz)
					mi.rotation = Vector3(0, PI * 0.5, 0)
				_:
					mi.position = Vector3(x0 + cell - 0.154, hy, lz)
					mi.rotation = Vector3(0, -PI * 0.5, 0)
		holder.add_child(mi)
		made += 1
	return made

## 地面油渍 / 沥青渍。
##
## 贴图直接用水渍那一套，把 albedo 压到近黑——水痕的软边和油迹的软边是一回事，
## 区别只在颜色和光泽。车库、仓库这类地方多，纯办公室偶尔一摊，露天层不撒。
const OIL_IDS := ["Leaking001", "Leaking007", "Leaking009", "Leaking014A"]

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
		var lx := (float(gx) + rng.randf_range(0.2, 0.8)) * cell
		var lz := (float(gz) + rng.randf_range(0.2, 0.8)) * cell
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
		var lx := (float(gx) + rng.randf_range(0.15, 0.85)) * cell
		var lz := (float(gz) + rng.randf_range(0.15, 0.85)) * cell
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
		var lx := (float(gx) + fx) * cell
		var lz := (float(gz) + fz) * cell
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
