extends RefCounted
## Level 1「可居区」分块生成器。
##
## 原页（Wikidot level-1）给出的空间骨架：
##   · 混凝土地面、密集柱网、低矮天花与暴露管线；
##   · 大跨度空仓库和仅容一两人通过的紧凑走廊交错；
##   · 木箱/货架堆放的仓储区，以及幸存者用隔板围出的生活区；
##   · 少量聚落前哨与补给站，绝大多数区域只是空荡的仓库。
##
## 2026-12 重建（视觉）：把「分区迷宫」改成「地下车库 + 废弃仓库」。
## 生成器只出数据（墙 / 结构 / 道具 / 灯），几何由 chunk_streamer 建，
## 所以这里的每一个视觉决策都落在四张表上：
##   · walls_*   —— 大厅合并成 40 米跨，站一端能看穿 3~4 跨；
##   · structures —— 10 米柱网、仓储货架、生活区隔板、门洞；
##   · props     —— 木箱成堆码放（含叠层）、托盘、油桶、纸箱、手推车；
##   · lights    —— 10 米一盏顶灯，灯下有光池，灯与灯之间留暗段。
##
## 布局本身仍然先跑一次 DFS 保证 64 格全通，再按 4 个 4×4 分区拆墙。
## 货架、隔断、柱子写进 structures，不参与墙网格，所以 flood 与连通性
## 探针仍然看到 64 格全通；它们只负责视觉与碰撞。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Placer := preload("res://scripts/world/chunk/structure_placer.gd")

const SALT_LAYOUT := 0x7F4A7C15
const SALT_ZONE := 0x2C1B3C4D
const SALT_OPEN := 0x5EEDBEEF
const SALT_DOOR := 0x51A7E5C3
const SALT_PROP := 0x6B8E23F1
const SALT_LIGHT := 0x3F1D6A2B
const SALT_LOOT := 0x1F3D5B79
const SALT_ENTITY := 0x77A1C3E5
const SALT_EXIT := 0x2FA55A11
## 大厅跨块的额外开口。只在两侧都是大厅时用，见 _open_boundary。
const SALT_OPENB := 0x6D2A11F7
## 木箱码垛的随机流。和道具流分开，改动道具池不会让整块货堆变形。
const SALT_PILE := 0x4A7C15B3

const Z_HALL := 0
const Z_STORAGE := 1
const Z_QUARTERS := 2
const Z_SERVICE := 3

## 净高。参考图里梁底到地面约 3.4~3.6 米；层定义给的 3.3 在 5 米柱网下
## 读起来像地下室——抬到 3.55 之后柱子的收分、吊管的层次才立得住。
const HEIGHT := 3.55

## 木箱实测 0.83×0.41×0.35 米（wooden_crate_01，1:1 导入）。
## 码垛按这三个数算，箱子才不会浮空或者插进下面那只。
const CRATE_H := 0.41
const CRATE_L := 0.83
const CRATE_W := 0.35

## 只列 L1 会出现的 id。有互动的进入 INTERACTIVE_PROP；
## 托盘、手推车、锥桶、旧轮胎只做「有人来过」的视觉痕迹。
const PROP_COLLIDE := {
	"l1_shelf": true,
	"l1_locker": true,
	"l1_bed": true,
	"l1_table": true,
	"l1_notice": false,
	"prop_crate_wood": true,
	"prop_box_cardboard": false,
	"prop_barrel": true,
	"prop_barrel_steel": true,
	"prop_barrel_rusty": true,
	"power_box": true,
	"prop_toolbox_metal": false,
	"prop_water_cooler": true,
	"prop_chair_school": false,
	"prop_pallet": false,
	"prop_hand_truck": false,
	"prop_traffic_cone": false,
	"prop_tyre_old": false,
	"prop_crate_plastic": false,
	"prop_cement_bag": false,
}
const INTERACTIVE_PROP := {
	"l1_shelf": true, "l1_locker": true, "l1_bed": true, "l1_table": true,
	"l1_notice": true, "prop_crate_wood": true, "prop_box_cardboard": true,
	"prop_barrel": true, "power_box": true, "prop_toolbox_metal": true,
	"prop_water_cooler": true, "prop_chair_school": true,
}
const STORAGE_PROPS := [
	"l1_shelf", "l1_shelf", "prop_crate_wood", "prop_box_cardboard", "prop_barrel",
	# 钢桶与水泥袋。仓库的货位本来就该混着这两种，
	# 只有木箱的话整排看起来像同一批货。
	"prop_barrel_steel", "prop_cement_bag",
]
const QUARTER_PROPS := [
	"l1_bed", "l1_locker", "l1_table", "prop_chair_school", "l1_notice",
	"prop_water_cooler", "prop_crate_wood", "prop_box_cardboard",
]
const SERVICE_PROPS := [
	"power_box", "prop_barrel", "prop_toolbox_metal", "prop_crate_wood", "prop_box_cardboard",
	# 设备间：保洁与维修工具，比堆木箱更像有人维护过。
	"prop_bleach", "prop_bolt_cutters", "prop_blowtorch", "prop_cement_bag",
]
## 大厅零散件。这一组全部是「非固定件」模型（不经 Fixture），
## 单件只花 1~2 个 MeshInstance；大厅要摆几十件，节点数必须压住。
const HALL_PROPS := [
	"prop_pallet", "prop_hand_truck", "prop_traffic_cone", "prop_tyre_old",
	"prop_crate_plastic", "prop_barrel",
]

## 局部随机流。状态是 [seed, cx, cz, salt, counter]。
## 每次取数都重新做一次 hash，不保存递推状态，跨机器不会有浮点累积误差。
static func _rnd(st: Array) -> int:
	st[4] = int(st[4]) + 1
	return Grid.hash_u32(int(st[0]), int(st[1]), int(st[2]),
		int(st[3]) + int(st[4]) * 0x9E3779B1)

static func _randf(st: Array) -> float:
	return float(_rnd(st) & 0xFFFFFF) / 16777216.0

static func _rangei(st: Array, a: int, b: int) -> int:
	if b <= a:
		return a
	return a + _rnd(st) % (b - a + 1)

static func _pick(st: Array, arr: Array):
	if arr.is_empty():
		return null
	return arr[_rnd(st) % arr.size()]

static func warmup_ids(_def: Dictionary) -> Array:
	# 第一次解析 glTF 要 30~90ms；进场时先全部实例化一遍再释放。
	return [
		"prop_shelf_steel", "prop_crate_wood", "prop_box_cardboard", "prop_barrel",
		"power_box", "prop_toolbox_metal", "prop_cabinet", "prop_bed",
		"prop_whiteboard", "prop_table_wood", "prop_water_cooler",
		"prop_chair_school", "prop_pallet", "prop_hand_truck",
		"prop_traffic_cone", "prop_tyre_old",
		"prop_barrel_steel", "prop_barrel_rusty", "prop_cement_bag", "prop_bleach",
		"prop_bolt_cutters", "prop_blowtorch", "prop_crate_plastic",
	]

static func _remove_wall(d, a: Vector2i, b: Vector2i) -> void:
	if a.x == b.x:
		d.set_wall_h(a.x, maxi(a.y, b.y), false)
	elif a.y == b.y:
		d.set_wall_v(maxi(a.x, b.x), a.y, false)

static func _carve_rect(d, r: Rect2i) -> void:
	for z in range(r.position.y + 1, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			d.set_wall_h(x, z, false)
	for x in range(r.position.x + 1, r.position.x + r.size.x):
		for z in range(r.position.y, r.position.y + r.size.y):
			d.set_wall_v(x, z, false)

static func _add_arch(d, axis: int, x: int, z: int) -> void:
	if axis == 0:
		if z <= 0 or z >= Grid.CHUNK_CELLS or x < 0 or x >= Grid.CHUNK_CELLS:
			return
		d.set_wall_h(x, z, false)
		d.structures.append({"type": "arch", "axis": 0, "x": x, "z": z, "value": 0})
	else:
		if x <= 0 or x >= Grid.CHUNK_CELLS or z < 0 or z >= Grid.CHUNK_CELLS:
			return
		d.set_wall_v(x, z, false)
		d.structures.append({"type": "arch", "axis": 1, "x": x, "z": z, "value": 0})

static func _add_loot(d, id: String, cell: Vector2i, count: int, ox: int, oz: int) -> void:
	if id == "":
		return
	d.loot.append({"id": id, "cell": cell, "count": count, "ox": ox, "oz": oz})

static func _add_light(d, cell: Vector2i, st: Array, color_id := 0) -> void:
	# L1 是「可居区」，灯比 L0 亮、比管道层稳定；仍然保留少量闪烁。
	# 能量按「灯下 1.8 米处照度 ≈ 1.8」配：衰减 1.15 下 3.4 的能量在
	# 地面（3.55 米）正好压出一块能看清水泥颗粒的光池，又不至于把墙打白。
	# 三档亮度：新管、旧管、快坏的管。整层 14 盏灯一个亮度会摊成一块均匀的
	# 灰板；有了档差，地面才有一片片深浅不同的光池。
	var e := 3.30 + 0.80 * _randf(st)
	if _randf(st) < 0.18:
		e *= 0.55
	d.lights.append({
		"cell": cell,
		"energy": e,
		"range": 13.0 + 3.0 * _randf(st),
		"color": color_id,
		"flicker": _randf(st) < 0.10,
	})

static func _add_prop(d, id: String, cell: Vector2i, st: Array, used: Dictionary) -> void:
	d.props.append({
		"id": id,
		"cell": cell,
		"yaw": _rangei(st, 0, 15),
		"collide": bool(PROP_COLLIDE.get(id, false)),
	})
	used[cell] = true

## 精确摆放：pos 是块内局部坐标（米），y 是脚底高度。
## 木箱码垛、托盘叠箱都靠这个——格中心只能摆一层，叠不起来。
static func _add_prop_at(d, id: String, cell: Vector2i, pos: Vector3,
		yaw: int, used: Dictionary) -> void:
	d.props.append({
		"id": id,
		"cell": cell,
		"pos": pos,
		"y": pos.y,
		"yaw": yaw,
		"collide": bool(PROP_COLLIDE.get(id, false)),
	})
	used[cell] = true

static func _sorted_loot_keys(def: Dictionary) -> Array:
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	keys.sort()
	return keys

static func _roll_loot(def: Dictionary, st: Array) -> String:
	var loot: Dictionary = def.get("loot", {})
	var keys := _sorted_loot_keys(def)
	if keys.is_empty():
		return ""
	var total := 0.0
	for k in keys:
		total += maxf(0.0, float(loot[k]))
	if total <= 0.0:
		return ""
	var roll := _randf(st) * total
	for k in keys:
		roll -= maxf(0.0, float(loot[k]))
		if roll <= 0.0:
			return str(k)
	return str(keys[keys.size() - 1])

## 实体种类按层定义的 chance 加权。只写标记不写种类的话，
## 流式器拿不到 kind，会直接跳过，等于这块的实体预算被浪费。
static func _pick_entity_kind(def: Dictionary, st: Array) -> String:
	var choices: Array = []
	var weights: Array = []
	for e in def.get("entities", []):
		var kind := str(e.get("kind", ""))
		var ch := maxf(0.0, float(e.get("chance", 0.0)))
		if kind != "" and ch > 0.0:
			choices.append(kind)
			weights.append(ch)
	if choices.is_empty():
		return ""
	var total := 0.0
	for w in weights:
		total += float(w)
	var roll := _randf(st) * total
	for i in range(choices.size()):
		roll -= float(weights[i])
		if roll <= 0.0:
			return str(choices[i])
	return str(choices[choices.size() - 1])

static func _choose_free(st: Array, used: Dictionary, avoid: Dictionary = {}) -> Vector2i:
	for _i in range(28):
		var c := Vector2i(_rangei(st, 0, 7), _rangei(st, 0, 7))
		if used.has(c) or avoid.has(c):
			continue
		return c
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			var c2 := Vector2i(x, z)
			if not used.has(c2) and not avoid.has(c2):
				return c2
	return Vector2i(-1, -1)

static func _choose_zone_cell(st: Array, r: Rect2i, used: Dictionary,
		avoid: Dictionary = {}) -> Vector2i:
	var cells: Array = []
	for z in range(r.position.y, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			var c := Vector2i(x, z)
			if used.has(c) or avoid.has(c):
				continue
			cells.append(c)
	if cells.is_empty():
		return Vector2i(-1, -1)
	return cells[_rnd(st) % cells.size()]

static func _cell_has_wall(d, c: Vector2i) -> bool:
	# 只认本块会渲染的北/西边界和内部边；东/南边界由邻块负责，
	# 门贴在那两面上会看起来像悬空。已经有门洞或拱门的边也不再挂门，
	# 否则两层门框会叠在一起。
	return (d.has_wall_h(c.x, c.y) and d.door_h(c.x, c.y) == 0) \
		or (d.has_wall_v(c.x, c.y) and d.door_v(c.x, c.y) == 0)

## 在分区内按比例拆墙。pct=1 时直接整块挖空，省掉 16 次哈希。
static func _open_zone(d, r: Rect2i, pct: float, st: Array) -> void:
	if pct >= 0.999:
		_carve_rect(d, r)
		return
	var cut := int(round(pct * 100.0))
	for x in range(r.position.x + 1, r.position.x + r.size.x):
		for z in range(r.position.y, r.position.y + r.size.y):
			if d.walls_v[x * Grid.CHUNK_CELLS + z] == 0:
				continue
			if int(_rnd(st) % 100) < cut:
				d.walls_v[x * Grid.CHUNK_CELLS + z] = 0
	for z in range(r.position.y + 1, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			if d.walls_h[z * Grid.CHUNK_CELLS + x] == 0:
				continue
			if int(_rnd(st) % 100) < cut:
				d.walls_h[z * Grid.CHUNK_CELLS + x] = 0

static func _zone_kinds(seed: int, cx: int, cz: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(4)
	var halls := 0
	for qz in range(2):
		for qx in range(2):
			var q := qz * 2 + qx
			var h := Grid.hash_u32(seed, cx * 4 + qx, cz * 4 + qz, SALT_ZONE) % 100
			# 原页的大厅是「宽而空、只有柱子」，仓储和生活区是插在里面的小团。
			# 大厅占比从 38% 提到 52%：站进一块就该看得见对面几十米的消失点。
			if h < 52:
				out[q] = Z_HALL
				halls += 1
			elif h < 76:
				out[q] = Z_STORAGE
			elif h < 90:
				out[q] = Z_QUARTERS
			else:
				out[q] = Z_SERVICE
	# 四块全是空大厅会让整块太空，也把互动密度押在回填上。
	if halls == 4:
		out[3] = Z_STORAGE
	return out

## DFS 迷宫只负责「保证连通」。L0 用它当最终布局；这里随后会按分区
## 大面积拆墙，所以它留下的墙绝大多数只出现在居住/设备区。
static func _dfs_maze(d, st: Array) -> void:
	var visited := PackedByteArray()
	visited.resize(Grid.CHUNK_CELLS * Grid.CHUNK_CELLS)
	visited.fill(0)
	var stack: Array[Vector2i] = []
	var start := Vector2i(4, 4)
	visited[start.y * Grid.CHUNK_CELLS + start.x] = 1
	stack.append(start)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var c0 := Vector2i(-1, -1)
		var c1 := c0
		var c2 := c0
		var c3 := c0
		var n := 0
		for k in range(4):
			var dv: Vector2i = dirs[k]
			var nb: Vector2i = cur + dv
			if nb.x < 0 or nb.y < 0 or nb.x >= Grid.CHUNK_CELLS or nb.y >= Grid.CHUNK_CELLS:
				continue
			if visited[nb.y * Grid.CHUNK_CELLS + nb.x] != 0:
				continue
			match n:
				0: c0 = nb
				1: c1 = nb
				2: c2 = nb
				_: c3 = nb
			n += 1
		if n == 0:
			stack.pop_back()
			continue
		var pick_i := _rnd(st) % n
		var pick := c0
		if pick_i == 1:
			pick = c1
		elif pick_i == 2:
			pick = c2
		elif pick_i == 3:
			pick = c3
		_remove_wall(d, cur, pick)
		visited[pick.y * Grid.CHUNK_CELLS + pick.x] = 1
		stack.append(pick)

## 相邻的两个大厅象限之间不砌墙：20×20 的四个小厅并成 40×20 / 40×40 的大跨。
## 参考图的消失点能拉出三四十米，靠的就是这个——分区边界留着，走进去永远
## 是一堵 20 米外的墙。
static func _merge_halls(d, kinds: PackedByteArray) -> void:
	for qz in range(2):
		if kinds[qz * 2] == Z_HALL and kinds[qz * 2 + 1] == Z_HALL:
			for z in range(qz * 4, qz * 4 + 4):
				d.set_wall_v(4, z, false)
	for qx in range(2):
		if kinds[qx] == Z_HALL and kinds[2 + qx] == Z_HALL:
			for x in range(qx * 4, qx * 4 + 4):
				d.set_wall_h(x, 4, false)

## 块边界上的大厅开口。
##
## 一块只建自己的北边界和西边界，所以这里也只拆这两条——拆掉之后是真正的
## 洞，不会和邻块重复。条件是「我这侧是大厅，邻块那一侧也是大厅」，两边
## 都算得出来（_zone_kinds 是纯函数），所以接缝两侧的观感一致。
## 边界上原本只有 2~3 个门洞，40 米跨的仓库走到边上就是一堵墙，纵深断掉。
static func _open_boundary(d, seed: int, cx: int, cz: int,
		kinds: PackedByteArray) -> void:
	var nk := _zone_kinds(seed, cx, cz - 1)
	for x in range(Grid.CHUNK_CELLS):
		var q := x >> 2
		if kinds[q] != Z_HALL or nk[2 + q] != Z_HALL:
			continue
		if int(Grid.hash_u32(seed, cx * 8 + x, cz, SALT_OPENB) % 100) < 78:
			d.set_wall_h(x, 0, false)
	var wk := _zone_kinds(seed, cx - 1, cz)
	for z in range(Grid.CHUNK_CELLS):
		var qz := z >> 2
		if kinds[qz * 2] != Z_HALL or wk[qz * 2 + 1] != Z_HALL:
			continue
		if int(Grid.hash_u32(seed, cx, cz * 8 + z, SALT_OPENB) % 100) < 78:
			d.set_wall_v(0, z, false)

static func _add_doors(d, st: Array) -> void:
	var cand_h: Array = []
	for z in range(1, Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if d.has_wall_h(x, z) and d.door_h(x, z) == 0:
				cand_h.append(Vector2i(x, z))
	var cand_v: Array = []
	for x in range(1, Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if d.has_wall_v(x, z) and d.door_v(x, z) == 0:
				cand_v.append(Vector2i(x, z))
	# 参考图的墙上隔一段就是一扇门（设备间、配电间、通往走廊的门）。
	# 原来 2~4 扇、七成做成拱门，读起来像修道院；改成 3~6 扇、六成是真门。
	var budget := _rangei(st, 3, 6)
	for _i in range(budget):
		if cand_h.is_empty() and cand_v.is_empty():
			break
		var use_h := not cand_h.is_empty() and (cand_v.is_empty() or (_rnd(st) & 1) == 0)
		var arr: Array = cand_h if use_h else cand_v
		var k := _rnd(st) % arr.size()
		var e: Vector2i = arr[k]
		arr.remove_at(k)
		if _randf(st) < 0.38:
			_add_arch(d, 0 if use_h else 1, e.x, e.y)
		elif use_h:
			d.set_door_h(e.x, e.y, 1)
		else:
			d.set_door_v(e.x, e.y, 1)

## 柱网。参考图的柱子是整层的骨架，不是随机撒的几个方盒子：
## 10 米一根、对齐块边界，柱子给出尺度，也给出「穿过一跨又一跨」的纵深。
## 柱脚的水泥收边由流式器画（pillar 自带 0.6 米见方的 trim 底座）。
static func _column_grid(d, used: Dictionary, avoid: Dictionary) -> void:
	for gz in range(0, Grid.CHUNK_CELLS, 2):
		for gx in range(0, Grid.CHUNK_CELLS, 2):
			var c := Vector2i(gx, gz)
			if used.has(c) or avoid.has(c):
				continue
			d.structures.append({"type": "pillar", "axis": 0, "x": gx, "z": gz, "value": 0})
			used[c] = true

## 货堆的落点：格心朝最近的一面墙推，推到离墙 0.95 米。
## 仓库里的货是沿墙码的，中间那条是叉车通道；均匀撒在格心会像展厅。
static func _pile_anchor(d, st: Array, c: Vector2i, cell: float) -> Vector3:
	var p := Vector3((float(c.x) + 0.5) * cell, 0.0, (float(c.y) + 0.5) * cell)
	var dirs: Array = []
	if d.wall_between(c, c + Vector2i(0, -1)):
		dirs.append(Vector3(0, 0, -1))
	if d.wall_between(c, c + Vector2i(0, 1)):
		dirs.append(Vector3(0, 0, 1))
	if d.wall_between(c, c + Vector2i(-1, 0)):
		dirs.append(Vector3(-1, 0, 0))
	if d.wall_between(c, c + Vector2i(1, 0)):
		dirs.append(Vector3(1, 0, 0))
	if dirs.is_empty():
		return p
	var dir: Vector3 = dirs[_rnd(st) % dirs.size()]
	return p + dir * (cell * 0.5 - 0.95)

## 木箱堆。
##
## 参考图里的木箱不是散落的单个盒子，而是码在一起的一堆：底层三只并排，
## 上面错缝压一两只，旁边再立一只。模型本身有板条、铁钉和角铁，
## 叠起来才有「仓库货堆」的体量；单只 0.41 米高的箱子摆在 5 米格心里
## 只是一个看不清的小方块。
static func _crate_pile(d, st: Array, c: Vector2i, n: int, cell: float,
		used: Dictionary) -> void:
	var base := _pile_anchor(d, st, c, cell)
	# 局部槽位（米）：前三只在底层沿 z 排开，第四只竖着靠边，
	# 第五、六只压在上层，第七只再叠一层。y 用 CRATE_H 的整数倍。
	var slots := [
		Vector3(0.0, 0.0, -0.37),
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.37),
		Vector3(0.63, 0.0, 0.0),
		Vector3(0.02, CRATE_H, 0.0),
		Vector3(-0.02, CRATE_H, 0.38),
		Vector3(0.0, CRATE_H * 2.0, 0.06),
	]
	# 0/4 是 0° 和 90°。上层刻意错开 90°，码垛才有咬合感。
	var yaws := [0, 0, 0, 4, 4, 0, 4]
	for i in range(mini(n, slots.size())):
		var s: Vector3 = slots[i]
		var p := base + s
		# 位置抖 2 厘米、角度抖 22.5°：码得再整齐也不会像用尺子摆的。
		p.x += _randf(st) * 0.04 - 0.02
		p.z += _randf(st) * 0.04 - 0.02
		var yaw: int = (int(yaws[i]) + _rangei(st, -1, 1) + 16) % 16
		_add_prop_at(d, "prop_crate_wood", c, p, yaw, used)

## 托盘 + 上面码两层纸箱/木箱。托盘 1.57×0.23×1.59 米，正好铺满一格。
static func _pallet_stack(d, st: Array, c: Vector2i, cell: float,
		used: Dictionary) -> void:
	var p := Vector3((float(c.x) + 0.5) * cell, 0.0, (float(c.y) + 0.5) * cell)
	var yaw := 4 * (_rnd(st) % 2)
	_add_prop_at(d, "prop_pallet", c, p, yaw, used)
	# 托盘面高 0.23 米，箱子上表面从 0.23 起算。
	var n := _rangei(st, 1, 3)
	for i in range(n):
		var off := Vector3(-0.34 + 0.34 * float(i % 3), 0.23, 0.0)
		if yaw == 4:
			off = Vector3(0.0, 0.23, -0.34 + 0.34 * float(i % 3))
		var q := p + off
		var id := "prop_crate_wood" if (i & 1) == 0 else "prop_box_cardboard"
		_add_prop_at(d, id, c, q, _rangei(st, 0, 15), used)

static func _add_rack_row(d, st: Array, q: Rect2i, horiz: bool,
		used: Dictionary, avoid: Dictionary) -> void:
	var run_len := _rangei(st, 2, 3)
	if horiz:
		var z := _rangei(st, q.position.y, q.position.y + q.size.y - 1)
		var x0 := _rangei(st, q.position.x, q.position.x + q.size.x - run_len)
		for x in range(x0, x0 + run_len):
			var c := Vector2i(x, z)
			if used.has(c) or avoid.has(c):
				continue
			d.structures.append({
				"type": "rack", "axis": 0, "x": x, "z": z, "value": _rnd(st) % 2,
			})
			used[c] = true
	else:
		var x2 := _rangei(st, q.position.x, q.position.x + q.size.x - 1)
		var z0 := _rangei(st, q.position.y, q.position.y + q.size.y - run_len)
		for z2 in range(z0, z0 + run_len):
			var c2 := Vector2i(x2, z2)
			if used.has(c2) or avoid.has(c2):
				continue
			d.structures.append({
				"type": "rack", "axis": 1, "x": x2, "z": z2, "value": _rnd(st) % 2,
			})
			used[c2] = true

static func _fill_storage(d, st: Array, q: Rect2i, used: Dictionary,
		avoid: Dictionary, cell: float) -> void:
	var rows := 1
	if _randf(st) < 0.55:
		rows = 2
	for _i in range(rows):
		_add_rack_row(d, st, q, _randf(st) < 0.62, used, avoid)
	# 货架之间留出货堆：仓储区的主角是木箱，不是空钢架。
	var piles := _rangei(st, 1, 2)
	for _i in range(piles):
		var c := _choose_zone_cell(st, q, used, avoid)
		if c.x < 0:
			break
		_crate_pile(d, st, c, _rangei(st, 3, 7), cell, used)
	var prop_n := _rangei(st, 2, 3)
	for _i in range(prop_n):
		var c2 := _choose_zone_cell(st, q, used, avoid)
		if c2.x < 0:
			break
		_add_prop(d, str(_pick(st, STORAGE_PROPS)), c2, st, used)
	# 托盘只做视觉，不带互动。
	if _randf(st) < 0.62:
		var c3 := _choose_zone_cell(st, q, used, avoid)
		if c3.x >= 0:
			_pallet_stack(d, st, c3, cell, used)

static func _fill_quarters(d, st: Array, q: Rect2i, used: Dictionary,
		avoid: Dictionary, cell: float) -> void:
	var part_n := _rangei(st, 1, 2)
	for _i in range(part_n):
		var c := _choose_zone_cell(st, q, used, avoid)
		if c.x < 0:
			break
		d.structures.append({
			"type": "partition", "axis": _rnd(st) & 1, "x": c.x, "z": c.y,
			"value": _rnd(st) % 3,
		})
		used[c] = true
	var prop_n := _rangei(st, 2, 3)
	for _i in range(prop_n):
		var c2 := _choose_zone_cell(st, q, used, avoid)
		if c2.x < 0:
			break
		_add_prop(d, str(_pick(st, QUARTER_PROPS)), c2, st, used)
	# 生活区也会囤箱子：住在这儿的人靠这些木箱过活。
	if _randf(st) < 0.55:
		var c3 := _choose_zone_cell(st, q, used, avoid)
		if c3.x >= 0:
			_crate_pile(d, st, c3, _rangei(st, 2, 4), cell, used)

static func _fill_service(d, st: Array, q: Rect2i, used: Dictionary,
		avoid: Dictionary, cell: float) -> void:
	var prop_n := _rangei(st, 2, 3)
	for _i in range(prop_n):
		var c := _choose_zone_cell(st, q, used, avoid)
		if c.x < 0:
			break
		_add_prop(d, str(_pick(st, SERVICE_PROPS)), c, st, used)
	if _randf(st) < 0.45:
		var c2 := _choose_zone_cell(st, q, used, avoid)
		if c2.x >= 0:
			d.structures.append({"type": "partition", "axis": _rnd(st) & 1,
				"x": c2.x, "z": c2.y, "value": _rnd(st) % 3})
			used[c2] = true
	if _randf(st) < 0.40:
		var c3 := _choose_zone_cell(st, q, used, avoid)
		if c3.x >= 0:
			_pallet_stack(d, st, c3, cell, used)

static func _fill_hall(d, st: Array, q: Rect2i, used: Dictionary,
		avoid: Dictionary, cell: float) -> void:
	# 大厅：柱网已经给了骨架，这里只摆货。木箱沿墙码，中间留给叉车通道。
	var piles := _rangei(st, 2, 3)
	for _i in range(piles):
		var c := _choose_zone_cell(st, q, used, avoid)
		if c.x < 0:
			break
		_crate_pile(d, st, c, _rangei(st, 3, 6), cell, used)
	# 零散件：托盘、手推车、锥桶、旧轮胎、散桶——有人在这儿干过活。
	var loose := _rangei(st, 2, 3)
	for _i in range(loose):
		var c2 := _choose_zone_cell(st, q, used, avoid)
		if c2.x < 0:
			break
		_add_prop(d, str(_pick(st, HALL_PROPS)), c2, st, used)

static func _mark_landmark_room(d, lm: Dictionary, st: Array, used: Dictionary,
		avoid: Dictionary, def: Dictionary, cell: float) -> void:
	var cell_pos: Vector2i = lm["cell"]
	var x0 := clampi(cell_pos.x - 1, 1, Grid.CHUNK_CELLS - 3)
	var z0 := clampi(cell_pos.y - 1, 1, Grid.CHUNK_CELLS - 3)
	# 出生房间和已占用的 3×3 不能被地标盖住。先在 1..5 里找一块空地。
	var blocked := false
	for z in range(z0, z0 + 3):
		for x in range(x0, x0 + 3):
			if used.has(Vector2i(x, z)):
				blocked = true
				break
		if blocked:
			break
	if blocked:
		var found := false
		for zc in range(1, Grid.CHUNK_CELLS - 2):
			for xc in range(1, Grid.CHUNK_CELLS - 2):
				var ok := true
				for z2 in range(zc, zc + 3):
					for x2 in range(xc, xc + 3):
						if used.has(Vector2i(x2, z2)):
							ok = false
							break
					if not ok:
						break
				if ok:
					x0 = xc
					z0 = zc
					found = true
					break
			if found:
				break
		if not found:
			return
	lm["cell"] = Vector2i(x0 + 1, z0 + 1)
	d.landmarks.append(lm)
	var r := Rect2i(x0, z0, 3, 3)
	_carve_rect(d, r)
	for z3 in range(z0, z0 + 3):
		for x3 in range(x0, x0 + 3):
			used[Vector2i(x3, z3)] = true
	# 房间入口：挑一条不在块边界上的边，打掉墙并加拱门框。
	var sides: Array = [0, 1, 2, 3]
	for _try in range(4):
		var side: int = _pick(st, sides)
		sides.erase(side)
		if side == 0 and z0 > 0:
			_add_arch(d, 0, x0 + _rangei(st, 0, 2), z0)
			break
		if side == 2 and z0 + 3 < Grid.CHUNK_CELLS:
			_add_arch(d, 0, x0 + _rangei(st, 0, 2), z0 + 3)
			break
		if side == 3 and x0 > 0:
			_add_arch(d, 1, x0, z0 + _rangei(st, 0, 2))
			break
		if side == 1 and x0 + 3 < Grid.CHUNK_CELLS:
			_add_arch(d, 1, x0 + 3, z0 + _rangei(st, 0, 2))
			break
	var kind := str(lm.get("type", ""))
	var center := Vector2i(x0 + 1, z0 + 1)
	_add_light(d, center, st, 1 if kind == "anomaly" else 0)
	match kind:
		"supply":
			for i in range(3):
				var lc: Vector2i = [Vector2i(x0, z0 + 1), Vector2i(x0 + 2, z0 + 1),
					Vector2i(x0 + 1, z0 + 2)][i]
				_add_loot(d, _roll_loot(def, st), lc, 1,
					_rangei(st, -330, 330), _rangei(st, -330, 330))
			_crate_pile(d, st, Vector2i(x0, z0), 3, cell, used)
			_add_prop(d, "prop_barrel", Vector2i(x0 + 2, z0), st, used)
			_add_prop(d, "prop_water_cooler", Vector2i(x0, z0 + 2), st, used)
		"meg_outpost":
			d.crafting = true
			d.crafting_cell = center
			for i in range(2):
				var lc2: Vector2i = [Vector2i(x0, z0 + 1), Vector2i(x0 + 2, z0 + 1)][i]
				_add_loot(d, _roll_loot(def, st), lc2, 1,
					_rangei(st, -300, 300), _rangei(st, -300, 300))
			_add_prop(d, "l1_locker", Vector2i(x0, z0), st, used)
			_add_prop(d, "l1_bed", Vector2i(x0 + 2, z0 + 2), st, used)
			_crate_pile(d, st, Vector2i(x0 + 2, z0), 3, cell, used)
		"anomaly":
			d.structures.append({"type": "pillar", "axis": 0, "x": x0, "z": z0, "value": 0})
			d.structures.append({"type": "pillar", "axis": 0, "x": x0 + 2, "z": z0 + 2, "value": 0})
			_add_prop(d, "l1_notice", Vector2i(x0 + 2, z0), st, used)
		"tear_nest":
			_crate_pile(d, st, Vector2i(x0, z0), 3, cell, used)
			_add_prop(d, "prop_box_cardboard", Vector2i(x0 + 2, z0 + 2), st, used)

static func _try_exit_doors(d, def: Dictionary, seed: int, cx: int, cz: int,
		st: Array, used: Dictionary, avoid: Dictionary) -> void:
	for e in def.get("exits", []):
		if bool(e.get("hidden", false)):
			continue
		if str(e.get("kind", "")) != "door":
			continue
		if _randf(st) >= 0.10 * float(e.get("chance", 1.0)):
			continue
		var cands: Array[Vector2i] = []
		for z in range(1, Grid.CHUNK_CELLS - 1):
			for x in range(1, Grid.CHUNK_CELLS - 1):
				var c := Vector2i(x, z)
				if used.has(c) or avoid.has(c):
					continue
				if _cell_has_wall(d, c):
					cands.append(c)
		# 没有靠墙的空格就放弃这一块。悬在房间中央的门比没有门更出戏。
		if cands.is_empty():
			continue
		var cell: Vector2i = cands[int(Grid.hash_u32(seed, cx, cz, SALT_EXIT) % cands.size())]
		var to := str(e.get("to", "L2"))
		var style := str(e.get("style", "metal"))
		d.landmarks.append({
			"type": "exit_door:%s:%s" % [to, style],
			"cell": cell,
			"region": Vector2i.ZERO,
		})
		used[cell] = true

static func _interactive_count(d) -> int:
	var n := 0
	for p in d.props:
		if INTERACTIVE_PROP.has(str(p.get("id", ""))):
			n += 1
	if d.crafting:
		n += 1
	for lm in d.landmarks:
		var k := str(lm.get("type", ""))
		if k == "meg_outpost" or k.begins_with("exit_door:"):
			n += 1
	return n

static func _ensure_interactions(d, st: Array, used: Dictionary, avoid: Dictionary) -> void:
	var need := 5 - _interactive_count(d)
	var guard := 0
	while need > 0 and guard < 10:
		var c := _choose_free(st, used, avoid)
		if c.x < 0:
			break
		_add_prop(d, "prop_crate_wood" if (guard & 1) == 0 else "l1_shelf", c, st, used)
		need -= 1
		guard += 1

static func _setup_spawn(d, st: Array, used: Dictionary, avoid: Dictionary,
		def: Dictionary, cell: float) -> void:
	d.spawn_cell = Vector2i(4, 4)
	for z in range(3, 6):
		for x in range(3, 6):
			if x > 3:
				d.set_wall_v(x, z, false)
			if z > 3:
				d.set_wall_h(x, z, false)
			used[Vector2i(x, z)] = true
	# 出生房间至少两个出口，不能把玩家关在 3×3 盒子里。
	d.set_wall_v(6, 4, false)
	d.set_wall_h(4, 6, false)
	used[Vector2i(6, 4)] = true
	used[Vector2i(4, 6)] = true
	avoid[Vector2i(4, 4)] = true
	var init: Dictionary = def.get("initial_loot", {})
	if init is Dictionary:
		var keys: Array = init.keys()
		keys.sort()
		var k := 0
		var spots: Array = [
			Vector2i(4, 5), Vector2i(5, 5), Vector2i(3, 4), Vector2i(4, 3),
			Vector2i(3, 5), Vector2i(5, 3), Vector2i(3, 3), Vector2i(5, 4),
		]
		for id in keys:
			var n := int(init[id])
			for _j in range(n):
				var spot: Vector2i = spots[k % spots.size()]
				k += 1
				_add_loot(d, str(id), spot, 1,
					_rangei(st, -280, 280), _rangei(st, -280, 280))
	d.crafting = true
	d.crafting_cell = Vector2i(5, 4)
	# 营地陈设。出生点是玩家对整层的第一个印象，不能是一间空屋：
	# 一堆木箱、一摞托盘、一个饮水机、一块告示板。
	_add_prop(d, "prop_water_cooler", Vector2i(3, 3), st, used)
	_add_prop(d, "l1_notice", Vector2i(6, 4), st, used)
	_crate_pile(d, st, Vector2i(4, 3), 6, cell, used)
	_pallet_stack(d, st, Vector2i(5, 5), cell, used)
	_crate_pile(d, st, Vector2i(3, 5), 3, cell, used)
	_add_prop(d, "prop_hand_truck", Vector2i(3, 4), st, used)

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var d = Data.new(cx, cz, seed, cell, HEIGHT)
	d.cell_open.fill(1)
	d.walls_h.fill(1)
	d.walls_v.fill(1)
	var st: Array = [seed, cx, cz, SALT_LAYOUT, 0]
	var used: Dictionary = {}
	var avoid := {}

	# 1) 共享边界门洞。与 L0 使用同一套规范坐标，接缝两侧必然一致。
	var gates := {}
	gates[Grid.SIDE_N] = Grid.edge_gates(seed, 1, cx, cz - 1)
	gates[Grid.SIDE_E] = Grid.edge_gates(seed, 0, cx, cz)
	gates[Grid.SIDE_S] = Grid.edge_gates(seed, 1, cx, cz)
	gates[Grid.SIDE_W] = Grid.edge_gates(seed, 0, cx - 1, cz)
	for side in range(4):
		d.boundary_gates[side] = gates[side]
		for idx in gates[side]:
			d.open_gate(side, idx)
			var gc := Grid.gate_cell(side, idx)
			used[gc] = true
			avoid[gc] = true

	# 2) 先保证 64 格全通，再拆成不同密度的分区。
	_dfs_maze(d, st)
	var kinds := _zone_kinds(seed, cx, cz)
	for qz in range(2):
		for qx in range(2):
			var q := qz * 2 + qx
			var r := Rect2i(qx * 4, qz * 4, 4, 4)
			match kinds[q]:
				Z_HALL:
					_open_zone(d, r, 1.0, st)
				Z_STORAGE:
					_open_zone(d, r, 0.78, st)
				Z_QUARTERS:
					_open_zone(d, r, 0.24, st)
				_:
					_open_zone(d, r, 0.50, st)
	# 3) 大厅并跨：20 米的小厅合成 40 米的大跨，纵深才拉得开。
	_merge_halls(d, kinds)
	_open_boundary(d, seed, cx, cz, kinds)
	_add_doors(d, st)

	# 4) 出生块先占位，地标和货架都会绕开这 3×3。
	if cx == 0 and cz == 0:
		_setup_spawn(d, st, used, avoid, def, cell)

	# 5) 稀有地标：256m 区域哈希，全图只有少量前哨/补给站。
	for lm in Placer.landmarks_in_chunk(def, seed, cx, cz):
		_mark_landmark_room(d, lm, st, used, avoid, def, cell)

	# 6) 原页里的「很多门」：极少数块在墙边挂一扇可通往其它层的门。
	_try_exit_doors(d, def, seed, cx, cz, st, used, avoid)

	# 7) 柱网。柱子先立，货架和货堆都会绕开柱位。
	#    天花不再挂 pipe 结构：那套几何用的是 green_metal_rust，
	#    金属度接近 1、场景又没有反射探针，在亮天花下渲染成一条纯黑带，
	#    看着像天花板裂了一道口子（实测截图确认）。天花改用梁格 + 污渍 + 灯盘。
	_column_grid(d, used, avoid)

	# 8) 分区陈设。
	for qz2 in range(2):
		for qx2 in range(2):
			var q2 := qz2 * 2 + qx2
			var r2 := Rect2i(qx2 * 4, qz2 * 4, 4, 4)
			match kinds[q2]:
				Z_STORAGE:
					_fill_storage(d, st, r2, used, avoid, cell)
				Z_QUARTERS:
					_fill_quarters(d, st, r2, used, avoid, cell)
				Z_SERVICE:
					_fill_service(d, st, r2, used, avoid, cell)
				_:
					_fill_hall(d, st, r2, used, avoid, cell)

	# 9) 顶灯。奇数格心 10 米一盏；风管走偶数格线，永远不会挡在灯下面。
	#    约 15% 的灯位是坏的——整层均匀发亮反而不像废弃仓库。
	var lit := 0
	for gz3 in range(1, Grid.CHUNK_CELLS, 2):
		for gx3 in range(1, Grid.CHUNK_CELLS, 2):
			var q3 := (gz3 >> 2) * 2 + (gx3 >> 2)
			var p_lit := 78
			if kinds[q3] == Z_QUARTERS:
				p_lit = 54
			elif kinds[q3] == Z_SERVICE:
				p_lit = 66
			if int(_rnd(st) % 100) >= p_lit:
				continue
			_add_light(d, Vector2i(gx3, gz3), st, 0)
			lit += 1
	# 每块至少两盏：出生块和极端分区下不能整片摸黑。
	while lit < 2:
		var lc := _choose_free(st, used, avoid)
		if lc.x < 0:
			break
		_add_light(d, lc, st, 0)
		lit += 1

	# 10) 补给。地标块已经给得更多，这里保持克制。
	var loot_n := _rangei(st, 1, 2)
	if cx == 0 and cz == 0:
		loot_n = 0
	for _i in range(loot_n):
		var tc := _choose_free(st, used, avoid)
		if tc.x < 0:
			break
		_add_loot(d, _roll_loot(def, st), tc, 1,
			_rangei(st, -350, 350), _rangei(st, -350, 350))
		used[tc] = true

	# 11) 每块至少 4 件可互动陈设（验收线），不足就补木箱/货架。
	_ensure_interactions(d, st, used, avoid)

	# 12) 稀有实体标记。
	if cx != 0 or cz != 0:
		if _randf(st) < 0.0015:
			var ec := _choose_free(st, used, avoid)
			if ec.x >= 0:
				var kind := _pick_entity_kind(def, st)
				if kind != "":
					d.entity = true
					d.entity_kind = kind
					d.entity_cell = ec

	return d
