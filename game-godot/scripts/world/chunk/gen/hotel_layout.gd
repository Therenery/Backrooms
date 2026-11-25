extends RefCounted
## 恐怖旅馆（L5）平面生成器 —— 林地府邸式：规则保证"一定是旅馆"，细节每块不同。
##
## 骨架（整层一致，只看 seed）：
##   一条主走廊沿固定方向贯穿整层。因为每个块用同一条走廊线，跨块边界对齐后
##   就连成一条走不完的长廊 —— 这是旅馆和普通房间套件最大的区别。
## 逐块（看 cx / cz）：
##   一条横穿走廊把块切成四象限；每个象限贴着走廊的两侧铺 2 格深的客房，
##   门居中开在走廊墙上。离走廊最远的内陆块留给大空间（舞厅 / 餐厅 / 锅炉房）。
## 房型：
##   每种房型带 1~7 套陈设变体，按块内随机数选；同一层每块的客房排布都不同。
##
## 输出结构与 chunk_rooms.gd 的 _plan() 完全一致：
##   {rows, cols, lobby, rooms, band}
## 房间额外带 door_cell / door_axis / door_line，供 _open_main_doors 精确开门。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")

const SALT_SKEL := 0x40E7A001

# ---------------------------------------------------------------------------
# 确定性随机（与 chunk_rooms.gd 同一套算法，保证同 seed 同结果）
# ---------------------------------------------------------------------------

static func _rnd(st: Array) -> int:
	st[4] = int(st[4]) + 1
	return Grid.hash_u32(int(st[0]), int(st[1]), int(st[2]),
		int(st[3]) + int(st[4]) * 0x9E3779B1)

static func _randf(st: Array) -> float:
	return float(_rnd(st) & 0xFFFFFF) / 16777216.0

static func _chance(st: Array, p: float) -> bool:
	return _randf(st) < p

# ---------------------------------------------------------------------------
# 骨架
# ---------------------------------------------------------------------------

## 整层骨架：主走廊方向与所在行列。只看 seed，所有块共用。
static func skeleton(seed: int) -> Dictionary:
	var h := Grid.hash_u32(seed, 0, 0, SALT_SKEL)
	var axis := int(h & 1)                  # 0 = 沿 X（东西向）；1 = 沿 Z（南北向）
	var main_line := 2 + int((h >> 4) % 3)  # 2 / 3 / 4
	return {"axis": axis, "main_line": main_line}

# ---------------------------------------------------------------------------
# 平面
# ---------------------------------------------------------------------------

## 把被走廊占掉的行切成若干 [start,end] 连续带。
static func _bands(rows: Array) -> Array:
	var out: Array = []
	var start := 0
	for v in rows:
		var r := int(v)
		if r > start:
			out.append(Vector2i(start, r - 1))
		start = r + 1
	if start < Grid.CHUNK_CELLS:
		out.append(Vector2i(start, Grid.CHUNK_CELLS - 1))
	return out

## 把被走廊占掉的列切成若干 [start,end] 连续段。
static func _segments(cols: Array) -> Array:
	var out: Array = []
	var start := 0
	for v in cols:
		var c := int(v)
		if c > start:
			out.append(Vector2i(start, c - 1))
		start = c + 1
	if start < Grid.CHUNK_CELLS:
		out.append(Vector2i(start, Grid.CHUNK_CELLS - 1))
	return out

static func plan(seed: int, cx: int, cz: int, st: Array) -> Dictionary:
	var sk := skeleton(seed)
	var axis := int(sk["axis"])
	var main := int(sk["main_line"])
	# 横向连廊逐块变化：同一层每块的十字路口位置不同。
	var cross := 2 + (_rnd(st) % 4)
	while cross == main:
		cross = (cross + 1) % Grid.CHUNK_CELLS
	var rows: Array = []
	var cols: Array = []
	if axis == 0:
		rows = [main]
		cols = [cross]
	else:
		rows = [cross]
		cols = [main]

	var rooms: Array = []
	for band in _bands(rows):
		for seg in _segments(cols):
			var blk := Rect2i(seg.x, band.x, seg.y - seg.x + 1, band.y - band.x + 1)
			# 这个块的四条边里，哪几条贴着走廊（-1 上/左，+1 下/右，0 不贴）
			var hz := 0
			if rows.has(blk.position.y - 1):
				hz = -1
			elif rows.has(blk.position.y + blk.size.y):
				hz = 1
			var vz := 0
			if cols.has(blk.position.x - 1):
				vz = -1
			elif cols.has(blk.position.x + blk.size.x):
				vz = 1
			_block_rooms(blk, hz, vz, st, rooms)

	# 出生块：正中 4×4 是门厅。之前是"相交就并进来"，一路吞成 32×24 米，
	# 一间没有内墙的大平层，读起来是地下车库不是大堂。
	# 现在固定 16×16 米，被压到的房间切掉重叠部分，剩下的边角继续当客房 ——
	# 大堂四周有墙、有门，才是酒店。
	var lobby := Rect2i(-1, -1, 0, 0)
	var holes: Array = []
	var open_edges: Array = []
	if cx == 0 and cz == 0:
		lobby = Rect2i(2, 2, 4, 4)
		var keep: Array = []
		for room in rooms:
			var rr: Rect2i = room["rect"]
			if not rr.intersects(lobby):
				keep.append(room)
				continue
			for piece in _subtract(rr, lobby):
				if piece.size.x >= 2 and piece.size.y >= 2:
					var nr: Dictionary = room.duplicate()
					nr["rect"] = piece
					# 切过之后门的位置不再成立，交给通用开门逻辑重新找边。
					nr.erase("door_cell")
					nr.erase("door_axis")
					nr.erase("door_line")
					keep.append(nr)
				else:
					# 只剩一列/一行的碎条：当不了房间，并入大堂当凹龛。
					# 不处理的话它会变成四面封死的一格实心墙。
					holes.append(piece)
					open_edges.append_array(_shared_edges(piece, lobby))
		rooms = keep
	return {"rows": rows, "cols": cols, "lobby": lobby, "rooms": rooms,
		"band": Vector2i(0, Grid.CHUNK_CELLS - 1),
		"holes": holes, "open_edges": open_edges}

## 两块矩形共享的那几条墙（轴、格坐标），供 build() 直接挖开。
static func _shared_edges(a: Rect2i, b: Rect2i) -> Array:
	var out: Array = []
	var ax0 := a.position.x
	var ax1 := a.position.x + a.size.x
	var ay0 := a.position.y
	var ay1 := a.position.y + a.size.y
	var bx0 := b.position.x
	var bx1 := b.position.x + b.size.x
	var by0 := b.position.y
	var by1 := b.position.y + b.size.y
	if ay1 == by0 or ay0 == by1:
		var z := ay1 if ay1 == by0 else ay0
		for x in range(maxi(ax0, bx0), mini(ax1, bx1)):
			out.append({"axis": 0, "x": x, "z": z})
	if ax1 == bx0 or ax0 == bx1:
		var x2 := ax1 if ax1 == bx0 else ax0
		for z2 in range(maxi(ay0, by0), mini(ay1, by1)):
			out.append({"axis": 1, "x": x2, "z": z2})
	return out

## r 减去 cut 之后剩下的矩形（最多四块，互不重叠）。
static func _subtract(r: Rect2i, cut: Rect2i) -> Array:
	var out: Array = []
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.position.x + r.size.x
	var y1 := r.position.y + r.size.y
	var cx0 := cut.position.x
	var cy0 := cut.position.y
	var cx1 := cut.position.x + cut.size.x
	var cy1 := cut.position.y + cut.size.y
	if x0 < cx0:
		out.append(Rect2i(x0, y0, cx0 - x0, y1 - y0))
	if x1 > cx1:
		out.append(Rect2i(cx1, y0, x1 - cx1, y1 - y0))
	var mx0 := maxi(x0, cx0)
	var mx1 := mini(x1, cx1)
	if y0 < cy0 and mx1 > mx0:
		out.append(Rect2i(mx0, y0, mx1 - mx0, cy0 - y0))
	if y1 > cy1 and mx1 > mx0:
		out.append(Rect2i(mx0, cy1, mx1 - mx0, y1 - cy1))
	return out

## 一个象限块：贴走廊的两侧铺客房，剩下的内陆给大房间。
static func _block_rooms(blk: Rect2i, hz: int, vz: int, st: Array, out: Array) -> void:
	var h := blk.size.y
	var w := blk.size.x
	# 贴水平走廊的深度：最多 2 格；若剩 1 格用不上，就整块并进来。
	var depth := 0
	if hz != 0:
		depth = mini(2, h)
		if h - depth == 1:
			depth = h
	# 贴垂直走廊的宽度，同理。
	var vw := 0
	if vz != 0:
		vw = mini(2, w)
		if w - vw == 1:
			vw = w

	# 1) 贴水平走廊的一排客房（门朝走廊）
	if depth > 0:
		var sy := blk.position.y if hz < 0 else blk.position.y + h - depth
		_guest_strip(Rect2i(blk.position.x, sy, w, depth), true, hz, st, out)

	# 2) 贴垂直走廊的一列客房（避开已被横排占掉的行）
	if vw > 0:
		var y0 := blk.position.y
		var y1 := blk.position.y + h - 1
		if depth > 0:
			if hz < 0:
				y0 = blk.position.y + depth
			else:
				y1 = blk.position.y + h - depth - 1
		if y1 >= y0:
			var sx := blk.position.x if vz < 0 else blk.position.x + w - vw
			_guest_strip(Rect2i(sx, y0, vw, y1 - y0 + 1), false, vz, st, out)

	# 3) 内陆大房间：离走廊最远，留给舞厅/餐厅/锅炉房
	var ix := blk.position.x + (vw if vz < 0 else 0)
	var iw := w - vw
	var iy := blk.position.y + (depth if hz < 0 else 0)
	var ih := h - depth
	if iw >= 2 and ih >= 2:
		out.append(_big_room(Rect2i(ix, iy, iw, ih), st))

## 把一条客房带沿长边切成 2~3 格宽的客房。
static func _guest_strip(strip: Rect2i, horizontal: bool, facing: int,
		st: Array, out: Array) -> void:
	var length := strip.size.x if horizontal else strip.size.y
	var at := 0
	while at < length:
		# 1~2 格一间：4~8 米面宽。之前固定 2~3 格，门距 8~12 米，
		# 长廊两侧半天才一扇门，读不出"一间接一间的客房"。
		var n := 1 + (_rnd(st) % 2)
		if length - at - n == 1:
			n = length - at          # 避免最后一间只剩 1 格
		n = mini(n, length - at)
		var rect: Rect2i
		if horizontal:
			rect = Rect2i(strip.position.x + at, strip.position.y, n, strip.size.y)
		else:
			rect = Rect2i(strip.position.x, strip.position.y + at, strip.size.x, n)
		out.append(_guest_room(rect, horizontal, facing, st))
		at += n

static func _guest_room(rect: Rect2i, horizontal: bool, facing: int,
		st: Array) -> Dictionary:
	var area := rect.size.x * rect.size.y
	var kind := "hotel_guest"
	if area >= 9 and _chance(st, 0.45):
		kind = "hotel_suite"
	elif _chance(st, 0.05):
		kind = "hotel_service"
	var door_cell := Vector2i.ZERO
	var door_axis := 0
	var door_line := 0
	if horizontal:
		# 门开在房间正中那一格，正对走廊 —— 一排门等距排开才是旅馆。
		var mx := rect.position.x + rect.size.x / 2
		door_axis = 0
		if facing < 0:
			door_cell = Vector2i(mx, rect.position.y)
			door_line = rect.position.y
		else:
			door_cell = Vector2i(mx, rect.position.y + rect.size.y - 1)
			door_line = rect.position.y + rect.size.y
	else:
		var mz := rect.position.y + rect.size.y / 2
		door_axis = 1
		if facing < 0:
			door_cell = Vector2i(rect.position.x, mz)
			door_line = rect.position.x
		else:
			door_cell = Vector2i(rect.position.x + rect.size.x - 1, mz)
			door_line = rect.position.x + rect.size.x
	return {"rect": rect, "kind": kind, "variant": _rnd(st) % 7,
		"door_cell": door_cell, "door_axis": door_axis, "door_line": door_line}

## 内陆大房间：按面积和随机数挑房型。
static func _big_room(rect: Rect2i, st: Array) -> Dictionary:
	var area := rect.size.x * rect.size.y
	var r := _randf(st)
	var kind := "hotel_lounge"
	if area >= 6 and r < 0.34:
		kind = "hotel_ballroom"
	elif r < 0.54:
		kind = "hotel_suite"
	elif r < 0.72:
		kind = "hotel_service"
	elif r < 0.82:
		kind = "hotel_boiler"
	return {"rect": rect, "kind": kind, "variant": _rnd(st) % 4}

# ---------------------------------------------------------------------------
# 大堂陈设
# ---------------------------------------------------------------------------

## 大堂是所有地图的"招牌房间"：构图固定，只有两三处小差别。
## 这样玩家从客房区走回来，一眼就知道"这是同一家酒店的大堂"。
## 固定项：正中吊灯、北墙前台、南墙一组沙发、四角绿植。
## 变化项：前台在南北哪一侧、角落那件点缀是书柜/行李箱/绿植。
## 大堂是所有地图的"招牌房间"：构图固定，只有两三处小差别。
## 这样玩家从客房区走回来，一眼就知道"这是同一家酒店"。
## 固定项：正中吊灯、地毯、前台、中央沙发组、四角绿植。
## 变化项：前台在南北哪一侧、角落那件点缀是书柜/行李箱/绿植。
static func lobby_furnish(d, lobby: Rect2i, seed: int, used: Dictionary) -> void:
	if lobby.size.x < 4 or lobby.size.y < 4:
		return
	var ox := lobby.position.x
	var oz := lobby.position.y
	var w := lobby.size.x
	var h := lobby.size.y
	var rng := [seed, 0, 0, 0x40E7B002, 0]
	var flip := (_rnd(rng) & 1) == 1          # 前台在南墙还是北墙
	var accent := _rnd(rng) % 2               # 角落点缀

	# 四排相对行号：r0 前台墙，r3 对面墙。flip 时整组南北镜像，
	# 但"前台永远在一头、沙发组永远在中间"的构图不变。
	var r0 := oz + h - 1 if flip else oz
	var r1 := oz + h - 2 if flip else oz + 1
	var r2 := oz + h - 3 if flip else oz + 2
	var r3 := oz + h - 4 if flip else oz + 3
	var xa := ox
	var xb := ox + 1
	var xc := ox + 2
	var xd := ox + 3

	# 吊灯：正中一格，比走廊灯亮一倍、照得远一倍。这一格下面留空，
	# 不摆家具 —— 出生点就在大堂正中，摆张茶几玩家会卡在家具里。
	var ch := Vector2i(ox + w / 2, oz + h / 2)
	d.lights.append({
		"cell": ch, "energy": 4.4, "range": 26.0,
		"color": 0, "flicker": false, "kind": "chandelier",
	})
	# 正中一格永久留空：出生点就在这里。flip 之后家具行号整体镜像，
	# 不占住这一格的话，玩家会出生在某把扶手椅里面，镜头卡在家具内部。
	used[ch] = true

	# 四壁各一盏壁灯。16 米见方只靠正中一盏吊灯，四角是黑的，
	# 远看像一间没通电的厅。壁灯不出灯盘几何，只做光源。
	for sc in [Vector2i(ox, oz + h / 2), Vector2i(ox + w - 1, oz + h / 2),
			Vector2i(ox + w / 2, oz), Vector2i(ox + w / 2, oz + h - 1)]:
		if sc == ch:
			continue
		# 亮度压得很低：壁灯离墙只有两米，1.5 的能量会把上墙直接打到纯白。
		d.lights.append({"cell": sc, "energy": 0.95, "range": 9.5,
			"color": 0, "flicker": false, "kind": "sconce", "y": 2.35})

	# 地毯：8×8 米居中压在吊灯底下，四周各留 4 米露出满铺红毯。
	# 3×3 格（12 米）贴不到四边等距 —— 16 米见方的厅放不进居中的 12 米毯子。
	d.structures.append({"type": "rug", "x": ox + 1, "z": oz + 1,
		"axis": 2, "value": 2})

	# 前台：两格长的木柜台（结构件，带碰撞），比一张桌子加一个柜子更像接待处。
	d.structures.append({"type": "counter", "x": xb, "z": r0, "axis": 2,
		"value": 1 if flip else 0})
	used[Vector2i(xb, r0)] = true
	used[Vector2i(xc, r0)] = true
	_put(d, Vector2i(xa, r0), "prop_table_wood", 0, true, used)
	_put(d, Vector2i(xd, r0), "prop_table_wood", 0, true, used)

	# 会客角：沙发靠北、两张扶手椅对坐，茶几在中间，正中一格留空。
	_put(d, Vector2i(xb, r1), "prop_sofa", 0, true, used)
	_put(d, Vector2i(xc, r1), "prop_arm_chair", 4, true, used)
	# 茶几用胡桃木床头柜：CoffeeTable_01 是薄荷绿漆的现代款，
	# 摆进 1930 年代大堂里像塑料家具。床头柜高度正好当大茶几。
	_put(d, Vector2i(xb, r2), "prop_nightstand", 0, true, used)
	# r1 行右端不再摆盆栽：大堂 16 米见方，五盆绿植读成花房。
	# Wikidot 写的是"异常整洁、东西都摆好"，两盆对称摆在楼梯两侧就够。

	# 对面墙：一座四米宽的大楼梯，正对出生点。Wikidot 写得很清楚——
	# 进 L5 的方式是"跟着一段老式楼梯往下走"，所以大堂这一头必须是楼梯，
	# 玩家从楼梯脚下进场，回头就看见自己刚走下来的那段。
	d.structures.append({"type": "stair", "x": xc, "z": r3, "axis": 1,
		"value": 1 if not flip else 0})
	# 楼梯实际只占 xc 一格（4 米宽）。西侧留一盏落地灯做边光；
	# 东侧那格给柜子——两边都摆灯的话柜子会被 _put 静默跳过。
	used[Vector2i(xc, r3)] = true
	_put(d, Vector2i(xb, r3), "prop_floor_lamp", 0, true, used)
	# 墙边家具：Wikidot 点名主厅有书柜和柜子。只靠中间一组沙发，
	# 16 米见方的大堂四面墙全是空的，读成没装修完。
	# 书柜用 prop_bookshelf，书由 chunk_streamer._dress_bookshelf 现场摆：
	# 模型本身是空书格，暗光下读成一排白格子，像仓库货架。
	# 东墙 r1/r2 和南墙中间两格是出生块固定开的门洞（chunk_rooms 会占掉
	# 这些格子），家具放上去会被 _put 静默跳过。能用的整面墙只有西墙。
	# 书柜模型开口朝 -z（北），贴西墙必须转 270° 让开口朝 +x（房间内），
	# 否则从大堂看过去只有一块侧板，书全藏在里面。
	_put(d, Vector2i(xa, r3), "prop_bookshelf", 12, true, used)
	# 柜子放南墙东角，和西墙的书柜分列楼梯两侧。
	_put(d, Vector2i(xd, r3), "prop_cabinet_wood", 8, true, used)
	# 出生朝向：背对楼梯、面朝大堂。楼梯在南墙时朝北（yaw=0），
	# 在北墙时朝南（yaw=PI）。玩家一回头就看见自己刚走下来的那段楼梯。
	d.spawn_yaw = 0.0 if not flip else PI

	# 唯一的随机点缀
	var accents := ["prop_floor_lamp", "prop_suitcase"]
	var aid := str(accents[accent])
	_put(d, Vector2i(xa, r1), aid, 0, aid != "plant", used)

static func _put(d, cell: Vector2i, id: String, yaw: int, collide: bool,
		used: Dictionary) -> void:
	if used.has(cell):
		return
	d.props.append({"id": id, "cell": cell, "yaw": yaw, "collide": collide})
	used[cell] = true
