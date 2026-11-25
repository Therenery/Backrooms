extends RefCounted
## 通用室内房间生成器：房间 + 走廊 + 门厅。
##
## 九个层共用这一套骨架，用 def["room_kit"] 选风格表：
##   station / office / snack / bathroom / hotel /
##   library_end / library_archive / library_antique / playland
##
## 空间模型：
##   8×8 格全部有地板；先按风格表定走廊行/列，再把剩下的连续格带切成房间。
##   房间内部清空，房间之间留墙；主入口用拱门或纯开口，连通性由数据层的
##   walls_* 保证（doors_* 只做视觉门框，flood 仍按墙处理，所以不作为通道）。
##
## 所有随机来自 hash(seed, cx, cz, salt + 计数)，没有全局 RNG、没有时间。
## 生成器只写 ChunkData，不建节点、不读引擎单例。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Placer := preload("res://scripts/world/chunk/structure_placer.gd")
const HotelLayout := preload("res://scripts/world/chunk/gen/hotel_layout.gd")

const SALT_PLAN := 0x5EED1001
const SALT_ROOM := 0x5EED1002
const SALT_DOOR := 0x5EED1003
const SALT_PROP := 0x5EED1004
const SALT_LIGHT := 0x5EED1005
const SALT_LOOT := 0x5EED1006
const SALT_FEATURE := 0x5EED1007

## 风格表。字段含义见 docs/ROOMS.md。
##
## rows / cols 是若干候选"走廊行/列"模式；corridor_w=2 时会把相邻的一行/列
## 也并入走廊。lobby_band 是走廊切出的格带里选哪一条做门厅（-1 = 中间）。
const KITS := {
	"station": {
		"rows": [[3], [2, 6], [3, 6]], "cols": [[3], [2, 6]],
		"corridor_w": 2, "lobby_band": 0, "lobby_w": 3, "lobby_h": 2,
		"room_w_min": 3, "room_w_max": 4, "room_h_max": 3, "split_depth": false,
		"door_kind": "plain", "arch_chance": 0.25, "secondary_door_chance": 0.16,
		"door_style": 2, "max_props": 13, "props_per_room": [1, 3],
		"light_e": 1.70, "light_range": 8.0, "light_flicker": 0.28,
		"light_every": 3, "room_light_chance": 0.42,
		"loot_chance": 0.24, "loot_count": [1, 2], "entity_chance": 0.0030,
		"craft_chance": 0.020, "ceil_hole_chance": 0.06, "pillar_chance": 0.30,
	},
	"office": {
		"rows": [[2, 5], [1, 5], [2, 6]], "cols": [[5], [2], [3]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 2, "lobby_h": 2,
		"room_w_min": 2, "room_w_max": 3, "room_h_max": 3, "split_depth": true,
		"front_depth": 1,
		"door_kind": "plain", "arch_chance": 0.35, "secondary_door_chance": 0.22,
		"door_style": 2, "max_props": 12, "props_per_room": [1, 3],
		"light_e": 2.00, "light_range": 9.0, "light_flicker": 0.10,
		"light_every": 3, "room_light_chance": 0.55,
		"loot_chance": 0.30, "loot_count": [1, 2], "entity_chance": 0.0015,
		"craft_chance": 0.015, "ceil_hole_chance": 0.04, "pillar_chance": 0.22,
	},
	"hotel": {
		"rows": [[2, 5], [1, 4], [3, 6]], "cols": [[6], [1], [5]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 3, "lobby_h": 2,
		"room_w_min": 2, "room_w_max": 3, "room_h_max": 2, "split_depth": false,
		"door_kind": "plain", "arch_chance": 0.05, "secondary_door_chance": 0.36,
		"door_style": 3, "main_doors": true, "max_props": 96, "props_per_room": [2, 5],
		"light_e": 3.0, "light_range": 10.5, "light_flicker": 0.20,
		"light_every": 3, "room_light_chance": 0.90, "max_lights": 26,
		"loot_chance": 0.18, "loot_count": [1, 2], "entity_chance": 0.0020,
		"craft_chance": 0.012, "ceil_hole_chance": 0.02, "pillar_chance": 0.35,
	},
	"bathroom": {
		"rows": [[3, 6], [2, 5]], "cols": [[4], [3], [5]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 2, "lobby_h": 2,
		"room_w_min": 2, "room_w_max": 3, "room_h_max": 2, "split_depth": false,
		"stall_row": true,
		"door_kind": "plain", "arch_chance": 0.08, "secondary_door_chance": 0.04,
		"door_style": 2, "max_props": 12, "props_per_room": [1, 3],
		"light_e": 2.00, "light_range": 9.0, "light_flicker": 0.06,
		"light_every": 2, "room_light_chance": 0.62,
		"loot_chance": 0.20, "loot_count": [1, 2], "entity_chance": 0.0025,
		"craft_chance": 0.008, "ceil_hole_chance": 0.10, "pillar_chance": 0.08,
	},
	"snack": {
		"rows": [[2, 5], [1, 5], [2, 6]], "cols": [[1, 6], [0, 7]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 4, "lobby_h": 2,
		"room_w_min": 2, "room_w_max": 3, "room_h_max": 2, "split_depth": false,
		"door_kind": "plain", "arch_chance": 0.45, "secondary_door_chance": 0.18,
		"door_style": 2, "max_props": 15, "props_per_room": [1, 3],
		"light_e": 2.20, "light_range": 10.0, "light_flicker": 0.03,
		"light_every": 3, "room_light_chance": 0.55,
		"loot_chance": 0.38, "loot_count": [1, 3], "entity_chance": 0.0015,
		"craft_chance": 0.010, "ceil_hole_chance": 0.30, "pillar_chance": 0.30,
	},
	"playland": {
		"rows": [[2, 5], [1, 5], [2, 6]], "cols": [[1, 6], [0, 7]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 4, "lobby_h": 2,
		"room_w_min": 2, "room_w_max": 3, "room_h_max": 2, "split_depth": false,
		"door_kind": "plain", "arch_chance": 0.30, "secondary_door_chance": 0.12,
		"door_style": 2, "max_props": 15, "props_per_room": [1, 4],
		"light_e": 2.00, "light_range": 9.0, "light_flicker": 0.10,
		"light_every": 3, "room_light_chance": 0.55,
		"loot_chance": 0.30, "loot_count": [1, 2], "entity_chance": 0.0025,
		"craft_chance": 0.012, "ceil_hole_chance": 0.05, "pillar_chance": 0.32,
	},
	"library_end": {
		"rows": [[1, 5], [2, 6]], "cols": [[4], [3]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 3, "lobby_h": 3,
		"room_w_min": 2, "room_w_max": 4, "room_h_max": 3, "split_depth": true,
		"front_depth": 1, "stack_row": true,
		"door_kind": "arch", "arch_chance": 0.75, "secondary_door_chance": 0.24,
		"door_style": 1, "max_props": 15, "props_per_room": [1, 4],
		"light_e": 1.45, "light_range": 7.0, "light_flicker": 0.12,
		"light_every": 3, "room_light_chance": 0.38,
		"loot_chance": 0.22, "loot_count": [1, 2], "entity_chance": 0.0010,
		"craft_chance": 0.008, "ceil_hole_chance": 0.06, "pillar_chance": 0.40,
	},
	"library_archive": {
		"rows": [[1, 5], [2, 6]], "cols": [[4], [3]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 3, "lobby_h": 3,
		"room_w_min": 2, "room_w_max": 4, "room_h_max": 3, "split_depth": true,
		"front_depth": 1, "stack_row": true,
		"door_kind": "arch", "arch_chance": 0.85, "secondary_door_chance": 0.20,
		"door_style": 1, "max_props": 16, "props_per_room": [1, 4],
		"light_e": 2.15, "light_range": 9.5, "light_flicker": 0.00,
		"light_every": 2, "room_light_chance": 0.68,
		"loot_chance": 0.24, "loot_count": [1, 2], "entity_chance": 0.0005,
		"craft_chance": 0.010, "ceil_hole_chance": 0.00, "pillar_chance": 0.38,
	},
	"library_antique": {
		"rows": [[2, 5], [1, 4], [3, 6]], "cols": [[2, 5], [1, 5], [2, 6]],
		"corridor_w": 1, "lobby_band": 1, "lobby_w": 2, "lobby_h": 2,
		"room_w_min": 2, "room_w_max": 3, "room_h_max": 2, "split_depth": false,
		"door_kind": "arch", "arch_chance": 0.55, "secondary_door_chance": 0.32,
		"door_style": 1, "max_props": 16, "props_per_room": [1, 4],
		"light_e": 1.55, "light_range": 7.5, "light_flicker": 0.16,
		"light_every": 3, "room_light_chance": 0.45,
		"loot_chance": 0.20, "loot_count": [1, 2], "entity_chance": 0.0010,
		"craft_chance": 0.008, "ceil_hole_chance": 0.08, "pillar_chance": 0.30,
	},
}

## 大件道具带碰撞；椅子、植物、小盒子不带，避免把窄房间堵死。
const COLLIDE_IDS := {
	"power_box": true, "utility_box": true, "prop_shelf_metal": true,
	"prop_crate_wood": true, "prop_crate_plastic": true, "prop_barrel": true,
	"prop_pallet": true, "prop_hand_truck": true, "prop_toolbox_metal": true,
	"prop_barrier": true, "prop_desk_metal": true, "prop_cabinet": true,
	"prop_printer": true, "prop_water_cooler": true, "prop_table_wood": true,
	"prop_dining_table": true, "prop_picnic_table": true, "prop_bench_wood": true,
	"prop_bookshelf": true, "prop_cabinet_wood": true, "prop_bed": true,
	"prop_nightstand": true, "prop_sofa": true, "prop_arm_chair": true,
	"prop_coffee_table": true, "prop_toilet": true, "prop_sink": true,
	"prop_mirror": true, "display_shelf": true, "filing_cabinet": true,
	"tv": true, "prop_floor_lamp": true,
}

const KIT_PROPS := {
	"station": ["power_box", "utility_box", "prop_barrier", "prop_toolbox_metal",
		"prop_shelf_metal", "prop_crate_wood", "prop_pallet", "prop_barrel",
		"prop_hand_truck", "blend_cables", "prop_extinguisher_kr"],
	"office": ["prop_desk_metal", "prop_office_chair", "prop_cabinet", "prop_water_cooler",
		"prop_printer", "plant", "prop_trash_can_metal", "prop_box_cardboard",
		"prop_table_wood", "prop_chair_school"],
	"hotel": ["prop_bed", "prop_nightstand", "prop_floor_lamp", "prop_suitcase",
		"prop_arm_chair", "prop_coffee_table", "prop_sofa", "prop_bookshelf",
		"prop_cabinet_wood", "prop_table_wood", "prop_dining_chair", "prop_barrel",
		"prop_crate_wood", "utility_box", "plant"],
	"bathroom": ["prop_toilet", "prop_sink", "prop_mirror", "wet_floor_sign",
		"prop_trash_can_metal", "prop_cabinet_wood"],
	"snack": ["prop_dining_table", "prop_dining_chair", "plastic_chair", "prop_bench_wood",
		"prop_shelf_metal", "prop_cabinet_wood", "prop_table_wood", "prop_barrel",
		"prop_crate_wood", "trashcan", "plant", "plant2", "planter"],
	"playland": ["prop_picnic_table", "prop_bench_wood", "prop_dining_table",
		"plastic_chair", "prop_shelf_metal", "prop_crate_plastic", "football",
		"prop_barrier", "prop_pallet", "plant", "trashcan"],
	"library_end": ["prop_bookshelf", "prop_table_wood", "prop_chair_school",
		"prop_box_cardboard", "prop_floor_lamp", "tv", "prop_cabinet_wood",
		"plant", "blend_notebook"],
	"library_archive": ["prop_bookshelf", "display_shelf", "prop_table_wood",
		"prop_chair_school", "prop_cabinet_wood", "prop_floor_lamp", "plant",
		"desk_lamp", "blend_notebook", "prop_arm_chair", "prop_sofa",
		"prop_coffee_table", "prop_bed", "prop_nightstand"],
	"library_antique": ["prop_bookshelf", "display_shelf", "prop_arm_chair",
		"prop_sofa", "prop_coffee_table", "filing_cabinet", "prop_cabinet_wood",
		"prop_table_wood", "prop_floor_lamp", "pot", "plant"],
}

## 旅馆房型的陈设变体：同一房型摆出不同样子，避免每间客房一模一样。
## 索引就是 room["variant"]，越界时回落到 0 号。
const HOTEL_VARIANTS := {
	"hotel_guest": [
		{"props": ["prop_bed", "prop_nightstand", "prop_floor_lamp"],
			"count": [3, 3], "arrange": "edge"},
		{"props": ["prop_bed", "prop_suitcase", "prop_arm_chair"],
			"count": [3, 3], "arrange": "edge"},
		{"props": ["prop_bed", "prop_bed", "prop_nightstand"],
			"count": [3, 3], "arrange": "edge"},
		{"props": ["prop_bed", "prop_suitcase", "prop_crate_wood"],
			"count": [3, 3], "arrange": "edge"},
		{"props": ["prop_bed", "prop_table_wood", "prop_chair_school"],
			"count": [3, 3], "arrange": "edge"},
		{"props": ["prop_bed", "prop_nightstand", "prop_floor_lamp", "prop_suitcase"],
			"count": [3, 4], "arrange": "edge"},
		{"props": ["prop_bed", "prop_suitcase", "prop_suitcase", "plant"],
			"count": [3, 4], "arrange": "edge"},
	],
	"hotel_suite": [
		{"props": ["prop_bed", "prop_sofa", "prop_coffee_table", "prop_floor_lamp",
			"prop_nightstand"], "count": [4, 5], "arrange": "edge"},
		{"props": ["prop_bed", "prop_arm_chair", "prop_arm_chair", "prop_coffee_table"],
			"count": [4, 4], "arrange": "edge"},
		{"props": ["prop_bed", "prop_bookshelf", "prop_table_wood", "prop_chair_school"],
			"count": [3, 4], "arrange": "edge"},
		{"props": ["prop_bed", "prop_nightstand", "prop_suitcase", "prop_suitcase",
			"plant"], "count": [4, 5], "arrange": "edge"},
	],
	"hotel_lounge": [
		{"props": ["prop_sofa", "prop_sofa", "prop_coffee_table", "prop_floor_lamp"],
			"count": [4, 4], "arrange": "center"},
		{"props": ["prop_arm_chair", "prop_arm_chair", "prop_coffee_table", "prop_bookshelf"],
			"count": [3, 4], "arrange": "center"},
		{"props": ["prop_sofa", "prop_arm_chair", "plant", "prop_floor_lamp"],
			"count": [3, 4], "arrange": "edge"},
	],
	"hotel_ballroom": [
		{"props": ["prop_dining_table", "prop_dining_table", "prop_dining_chair",
			"prop_floor_lamp"], "count": [4, 6], "arrange": "center",
			"pair": "prop_dining_chair"},
		{"props": ["prop_table_wood", "prop_dining_chair", "prop_sofa", "prop_floor_lamp"],
			"count": [4, 6], "arrange": "center", "pair": "prop_dining_chair"},
		{"props": ["prop_dining_table", "prop_dining_table", "prop_dining_chair"],
			"count": [4, 6], "arrange": "center", "pair": "prop_dining_chair"},
	],
	"hotel_service": [
		{"props": ["prop_shelf_metal", "prop_crate_wood", "prop_cabinet_wood"],
			"count": [2, 3], "arrange": "edge"},
		{"props": ["prop_shelf_metal", "prop_shelf_metal", "prop_box_cardboard"],
			"count": [2, 3], "arrange": "line"},
		{"props": ["prop_cabinet_wood", "prop_crate_wood", "utility_box"],
			"count": [2, 3], "arrange": "edge"},
	],
	"hotel_boiler": [
		{"props": ["prop_barrel", "prop_barrel", "utility_box"],
			"count": [2, 3], "arrange": "edge"},
		{"props": ["prop_barrel", "prop_crate_wood", "blend_cables"],
			"count": [2, 3], "arrange": "edge"},
	],
}

# ---------------------------------------------------------------------------
# 确定性随机
# ---------------------------------------------------------------------------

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

static func _chance(st: Array, p: float) -> bool:
	return _randf(st) < p

static func _shuffled(st: Array, arr: Array) -> Array:
	var out := arr.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := _rnd(st) % (i + 1)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out

static func _kit_name(def: Dictionary) -> String:
	return str(def.get("room_kit", "office"))

static func _kit(def: Dictionary) -> Dictionary:
	var k := _kit_name(def)
	if KITS.has(k):
		return KITS[k]
	return KITS["office"]

# ---------------------------------------------------------------------------
# 预热
# ---------------------------------------------------------------------------

static func warmup_ids(def: Dictionary) -> Array:
	var kit_name := _kit_name(def)
	var seen := {}
	var out: Array = []
	var list: Array = KIT_PROPS.get(kit_name, [])
	for id in list:
		var s := str(id)
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	keys.sort()
	for k in keys:
		var s2 := str(k)
		if not seen.has(s2):
			seen[s2] = true
			out.append(s2)
	out.sort()
	return out

# ---------------------------------------------------------------------------
# 平面规划
# ---------------------------------------------------------------------------

static func _expand_lines(pattern: Array, w: int) -> Array:
	var out: Array = []
	for v in pattern:
		for k in range(w):
			var r := int(v) + k
			if r >= 0 and r < Grid.CHUNK_CELLS and not out.has(r):
				out.append(r)
	out.sort()
	return out

## 把被走廊占掉的列切成若干 [start,end] 连续段。
static func _segments(blocked: Array) -> Array:
	var out: Array = []
	var start := 0
	for v in blocked:
		var c := int(v)
		if c > start:
			out.append(Vector2i(start, c - 1))
		start = c + 1
	if start < Grid.CHUNK_CELLS:
		out.append(Vector2i(start, Grid.CHUNK_CELLS - 1))
	return out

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

static func _plan(kit_name: String, kit: Dictionary, st: Array,
		seed := 0, cx := 0, cz := 0) -> Dictionary:
	# 旅馆走专用平面：走廊骨架整层一致、客房沿走廊成排、房型带变体。
	if kit_name == "hotel":
		return HotelLayout.plan(seed, cx, cz, st)
	var row_pat: Array = _pick(st, kit.get("rows", [[2, 5]]))
	var col_pat: Array = _pick(st, kit.get("cols", [[]]))
	var cw := int(kit.get("corridor_w", 1))
	var rows := _expand_lines(row_pat, cw)
	var cols := _expand_lines(col_pat, cw)
	var bands := _bands(rows)
	var segs := _segments(cols)
	if bands.is_empty():
		bands.append(Vector2i(0, Grid.CHUNK_CELLS - 1))
	if segs.is_empty():
		segs.append(Vector2i(0, Grid.CHUNK_CELLS - 1))

	# 门厅所在的格带：优先风格表指定的索引，其次挑高度够的中间带。
	var bi := int(kit.get("lobby_band", -1))
	if bi < 0 or bi >= bands.size():
		bi = bands.size() / 2
	var need_h := int(kit.get("lobby_h", 2))
	var fit: Array = []
	for i in range(bands.size()):
		var b: Vector2i = bands[i]
		if b.y - b.x + 1 >= need_h:
			fit.append(i)
	if not fit.is_empty() and not fit.has(bi):
		bi = int(fit[_rnd(st) % fit.size()])
	var band: Vector2i = bands[bi]
	var bh := band.y - band.x + 1

	# 门厅横向位置：在同一格带的空闲列段里挑一段。
	var lw := int(kit.get("lobby_w", 3))
	var seg_fit: Array = []
	for s in segs:
		if s.y - s.x + 1 >= lw:
			seg_fit.append(s)
	var seg: Vector2i
	if seg_fit.is_empty():
		seg = segs[0]
		for s in segs:
			if s.y - s.x > seg.y - seg.x:
				seg = s
		lw = mini(lw, seg.y - seg.x + 1)
	else:
		seg = _pick(st, seg_fit)
	lw = maxi(1, mini(lw, seg.y - seg.x + 1))
	var off_max := seg.y - seg.x + 1 - lw
	var lx := seg.x + (_rangei(st, 0, off_max) if off_max > 0 else 0)
	var lobby := Rect2i(lx, band.x, lw, bh)

	# 切房间：除门厅所在段外，其余空闲段整段进入切分。
	var rooms: Array = []
	for i in range(bands.size()):
		var b: Vector2i = bands[i]
		for s in segs:
			var parts: Array = []
			if i == bi and s.x == seg.x and s.y == seg.y:
				if lobby.position.x > s.x:
					parts.append(Vector2i(s.x, lobby.position.x - 1))
				var right := lobby.position.x + lobby.size.x
				if right <= s.y:
					parts.append(Vector2i(right, s.y))
			else:
				parts.append(s)
			for p in parts:
				var rect := Rect2i(p.x, b.x, p.y - p.x + 1, b.y - b.x + 1)
				if rect.size.x <= 0 or rect.size.y <= 0:
					continue
				_split_rect(rooms, rect, kit, rows, st)

	for room in rooms:
		room["kind"] = _kind_for(kit_name, room["rect"], st)
	return {"rows": rows, "cols": cols, "lobby": lobby, "rooms": rooms, "band": band}

static func _split_x(out: Array, rect: Rect2i, wmin: int, wmax: int, st: Array) -> void:
	var x := rect.position.x
	var end := rect.position.x + rect.size.x
	while x < end:
		var remain := end - x
		if remain <= wmax:
			out.append({"rect": Rect2i(x, rect.position.y, remain, rect.size.y)})
			break
		var w := _rangei(st, wmin, wmax)
		w = clampi(w, 1, remain)
		if remain - w == 1 and w > wmin:
			w -= 1
		out.append({"rect": Rect2i(x, rect.position.y, w, rect.size.y)})
		x += w

static func _split_rect(out: Array, rect: Rect2i, kit: Dictionary, rows: Array, st: Array) -> void:
	var h := rect.size.y
	# 浴室：贴着走廊的一整行切成 1×1 隔间，剩下的是更衣/洗手/储物间。
	if bool(kit.get("stall_row", false)):
		var stall_row := -1
		if rows.has(rect.position.y - 1):
			stall_row = rect.position.y
		elif rows.has(rect.position.y + h):
			stall_row = rect.position.y + h - 1
		if stall_row >= 0:
			for x in range(rect.position.x, rect.position.x + rect.size.x):
				out.append({"rect": Rect2i(x, stall_row, 1, 1), "kind": "bath_stall"})
			var rest_y := rect.position.y
			var rest_h := h - 1
			if stall_row == rect.position.y:
				rest_y += 1
			if rest_h > 0:
				_split_x(out, Rect2i(rect.position.x, rest_y, rect.size.x, rest_h), 2, 3, st)
			return
	# 图书馆的一格深书架带：按 3~5 格切，形成一排排书架间。
	if bool(kit.get("stack_row", false)) and h == 1:
		_split_x(out, rect, 3, 5, st)
		return
	# 太深的格带切成前后两排房间；后一排通过房间之间的门连通。
	var max_h := int(kit.get("room_h_max", 3))
	if h > max_h and bool(kit.get("split_depth", false)):
		var front := clampi(int(kit.get("front_depth", 1)), 1, h - 1)
		var front_at_top := rows.has(rect.position.y - 1) or not rows.has(rect.position.y + h)
		if front_at_top:
			_split_x(out, Rect2i(rect.position.x, rect.position.y, rect.size.x, front), 2, 3, st)
			_split_x(out, Rect2i(rect.position.x, rect.position.y + front, rect.size.x, h - front), 2, 3, st)
		else:
			_split_x(out, Rect2i(rect.position.x, rect.position.y, rect.size.x, h - front), 2, 3, st)
			_split_x(out, Rect2i(rect.position.x, rect.position.y + h - front, rect.size.x, front), 2, 3, st)
		return
	_split_x(out, rect, int(kit.get("room_w_min", 2)), int(kit.get("room_w_max", 3)), st)

static func _kind_for(kit_name: String, rect: Rect2i, st: Array) -> String:
	var area := rect.size.x * rect.size.y
	var r := _randf(st)
	match kit_name:
		"station":
			if area >= 9:
				return "station_generator" if r < 0.55 else "station_assembly"
			if r < 0.12:
				return "station_boiler"
			if r < 0.20:
				return "station_sanctum"
			if r < 0.26:
				return "station_purple"
			return "station_machine"
		"office":
			if area >= 6:
				return "office_open" if r < 0.55 else "office_meeting"
			if r < 0.12:
				return "office_storage"
			if r < 0.24:
				return "office_break"
			return "office_cubicle"
		"hotel":
			if area >= 9 and r < 0.18:
				return "hotel_ballroom"
			if r < 0.16:
				return "hotel_boiler"
			if r < 0.24:
				return "hotel_lounge"
			if r < 0.36:
				return "hotel_suite"
			if r < 0.46:
				return "hotel_service"
			return "hotel_guest"
		"bathroom":
			return "bath_stall"  # 1×1 隔间在 _split_rect 里已标好；这里给剩余房间
		"snack":
			if area >= 6 and r < 0.22:
				return "snack_dining"
			if r < 0.42:
				return "snack_stall"
			if r < 0.58:
				return "snack_tavern"
			if r < 0.72:
				return "snack_kitchen"
			return "snack_vending"
		"playland":
			if area >= 6 and r < 0.28:
				return "play_pit"
			if r < 0.50:
				return "play_lounge"
			if r < 0.72:
				return "play_labyrinth"
			if r < 0.86:
				return "play_fortress"
			return "play_arcade"
		"library_end":
			if area >= 6 and r < 0.10:
				return "lib_fake_living"
			if area >= 6 and r < 0.16:
				return "lib_fake_office"
			if area >= 4 and r < 0.22:
				return "lib_terminal"
			if rect.size.y <= 1:
				return "lib_stack_dark"
			if r < 0.55:
				return "lib_stack_dark"
			return "lib_reading_dark"
		"library_archive":
			if area >= 6 and r < 0.10:
				return "lib_tea"
			if area >= 6 and r < 0.18:
				return "lib_guest"
			if area >= 4 and r < 0.24:
				return "lib_office"
			if rect.size.y <= 1:
				return "lib_stack_archive"
			if r < 0.58:
				return "lib_stack_archive"
			return "lib_reading_archive"
		"library_antique":
			if area >= 6 and r < 0.10:
				return "lib_vault"
			if r < 0.55:
				return "lib_shop"
			if r < 0.78:
				return "lib_storage"
			return "lib_parlor"
	return "office_cubicle"

# ---------------------------------------------------------------------------
# 挖空与开门
# ---------------------------------------------------------------------------

static func _carve_rect(d, r: Rect2i) -> void:
	for z in range(r.position.y + 1, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			d.set_wall_h(x, z, false)
	for x in range(r.position.x + 1, r.position.x + r.size.x):
		for z in range(r.position.y, r.position.y + r.size.y):
			d.set_wall_v(x, z, false)

static func _carve_corridors(d, rows: Array, cols: Array) -> void:
	var rs := rows.duplicate()
	rs.sort()
	var start := -1
	var prev := -2
	for v in rs:
		var r := int(v)
		if start < 0:
			start = r
			prev = r
		elif r == prev + 1:
			prev = r
		else:
			_carve_rect(d, Rect2i(0, start, Grid.CHUNK_CELLS, prev - start + 1))
			start = r
			prev = r
	if start >= 0:
		_carve_rect(d, Rect2i(0, start, Grid.CHUNK_CELLS, prev - start + 1))
	var cs := cols.duplicate()
	cs.sort()
	start = -1
	prev = -2
	for v in cs:
		var c := int(v)
		if start < 0:
			start = c
			prev = c
		elif c == prev + 1:
			prev = c
		else:
			_carve_rect(d, Rect2i(start, 0, prev - start + 1, Grid.CHUNK_CELLS))
			start = c
			prev = c
	if start >= 0:
		_carve_rect(d, Rect2i(start, 0, prev - start + 1, Grid.CHUNK_CELLS))

static func _is_open_area(plan: Dictionary, c: Vector2i) -> bool:
	if c.x < 0 or c.y < 0 or c.x >= Grid.CHUNK_CELLS or c.y >= Grid.CHUNK_CELLS:
		return false
	var lobby: Rect2i = plan["lobby"]
	if lobby.has_point(c):
		return true
	return (plan["rows"] as Array).has(c.y) or (plan["cols"] as Array).has(c.x)

static func _open_arch(d, axis: int, x: int, z: int) -> void:
	if axis == 0:
		if z <= 0 or z >= Grid.CHUNK_CELLS:
			return
		if x < 0 or x >= Grid.CHUNK_CELLS:
			return
		d.set_wall_h(x, z, false)
		d.structures.append({"type": "arch", "axis": 0, "x": x, "z": z, "value": 0})
	else:
		if x <= 0 or x >= Grid.CHUNK_CELLS:
			return
		if z < 0 or z >= Grid.CHUNK_CELLS:
			return
		d.set_wall_v(x, z, false)
		d.structures.append({"type": "arch", "axis": 1, "x": x, "z": z, "value": 0})

## 木套门洞：整格墙挖开，只留顶部过梁，两侧加胡桃木壁柱。
## 和 L0 的拱门（砖垛 + 圆弧顶）区分开——旅馆是装修过的。
static func _open_portal(d, axis: int, x: int, z: int) -> void:
	if axis == 0:
		if z <= 0 or z >= Grid.CHUNK_CELLS:
			return
		if x < 0 or x >= Grid.CHUNK_CELLS:
			return
		d.set_wall_h(x, z, false)
	else:
		if x <= 0 or x >= Grid.CHUNK_CELLS:
			return
		if z < 0 or z >= Grid.CHUNK_CELLS:
			return
		d.set_wall_v(x, z, false)
	d.structures.append({"type": "portal", "axis": axis, "x": x, "z": z, "value": 0})

static func _open_edge(d, axis: int, x: int, z: int, use_arch: bool) -> void:
	if use_arch:
		_open_arch(d, axis, x, z)
	elif axis == 0:
		d.set_wall_h(x, z, false)
	else:
		d.set_wall_v(x, z, false)

## 房间主入口。只朝走廊/门厅开；边界门洞由 open_gate 负责。
##
## kit 带 main_doors=true 时（旅馆），主入口做成**真门**：保留墙体，
## 只把这一格标成门，几何层就会建门垛 + 门框 + 半开的门扇。
## 之前所有层的主入口都是"把整格墙挖掉"，4 米宽的豁口不像门。
static func _open_door_edge(d, axis: int, x: int, z: int, kit: Dictionary,
		st: Array) -> void:
	var use_arch := str(kit.get("door_kind", "plain")) == "arch" \
		and _chance(st, float(kit.get("arch_chance", 0.5)))
	if use_arch:
		_open_arch(d, axis, x, z)
		return
	if not bool(kit.get("main_doors", false)):
		_open_edge(d, axis, x, z, false)
		return
	var style := int(kit.get("door_style", 1))
	if axis == 0:
		if d.has_wall_h(x, z):
			d.set_door_h(x, z, style)
		else:
			d.set_wall_h(x, z, false)
	else:
		if d.has_wall_v(x, z):
			d.set_door_v(x, z, style)
		else:
			d.set_wall_v(x, z, false)

static func _open_main_doors(d, plan: Dictionary, kit: Dictionary, st: Array,
		used: Dictionary) -> void:
	var rooms: Array = plan["rooms"]
	for room in rooms:
		var r: Rect2i = room["rect"]
		# 平面生成器已经算好门在哪：旅馆客房的门必须正对走廊、等距排开。
		if room.has("door_cell"):
			var dc: Vector2i = room["door_cell"]
			var ax := int(room.get("door_axis", 0))
			var line := int(room.get("door_line", 0))
			if ax == 0:
				_open_door_edge(d, 0, dc.x, line, kit, st)
			else:
				_open_door_edge(d, 1, line, dc.y, kit, st)
			used[dc] = true
			room["connected"] = true
			continue
		var sides: Array = []
		# 北
		var cand: Array = []
		for x in range(r.position.x, r.position.x + r.size.x):
			if _is_open_area(plan, Vector2i(x, r.position.y - 1)):
				cand.append(Vector2i(x, r.position.y))
		if not cand.is_empty():
			sides.append({"side": 0, "cells": cand})
		# 南
		cand = []
		for x in range(r.position.x, r.position.x + r.size.x):
			if _is_open_area(plan, Vector2i(x, r.position.y + r.size.y)):
				cand.append(Vector2i(x, r.position.y + r.size.y - 1))
		if not cand.is_empty():
			sides.append({"side": 2, "cells": cand})
		# 西
		cand = []
		for z in range(r.position.y, r.position.y + r.size.y):
			if _is_open_area(plan, Vector2i(r.position.x - 1, z)):
				cand.append(Vector2i(r.position.x, z))
		if not cand.is_empty():
			sides.append({"side": 3, "cells": cand})
		# 东
		cand = []
		for z in range(r.position.y, r.position.y + r.size.y):
			if _is_open_area(plan, Vector2i(r.position.x + r.size.x, z)):
				cand.append(Vector2i(r.position.x + r.size.x - 1, z))
		if not cand.is_empty():
			sides.append({"side": 1, "cells": cand})
		if sides.is_empty():
			continue
		var order := _shuffled(st, sides)
		var n := 1
		if order.size() >= 2 and _chance(st, 0.55):
			n = 2
		var opened := false
		for k in range(mini(n, order.size())):
			var s: Dictionary = order[k]
			var cells: Array = s["cells"]
			var pick: Vector2i = cells[_rnd(st) % cells.size()]
			var side := int(s["side"])
			if side == 0:
				_open_door_edge(d, 0, pick.x, r.position.y, kit, st)
			elif side == 2:
				_open_door_edge(d, 0, pick.x, r.position.y + r.size.y, kit, st)
			elif side == 3:
				_open_door_edge(d, 1, r.position.x, pick.y, kit, st)
			else:
				_open_door_edge(d, 1, r.position.x + r.size.x, pick.y, kit, st)
			used[pick] = true
			opened = true
		if opened:
			room["connected"] = true

static func _open_between(d, a: Rect2i, b: Rect2i, kit: Dictionary, st: Array,
		used: Dictionary) -> bool:
	# 上下相邻
	if a.position.y + a.size.y == b.position.y or b.position.y + b.size.y == a.position.y:
		var top := a if a.position.y < b.position.y else b
		var bot := b if top == a else a
		var x0 := maxi(a.position.x, b.position.x)
		var x1 := mini(a.position.x + a.size.x, b.position.x + b.size.x) - 1
		if x1 >= x0:
			var x := _rangei(st, x0, x1)
			var use_arch := str(kit.get("door_kind", "plain")) == "arch" \
				and _chance(st, float(kit.get("arch_chance", 0.5)))
			_open_edge(d, 0, x, bot.position.y, use_arch)
			used[Vector2i(x, top.position.y + top.size.y - 1)] = true
			used[Vector2i(x, bot.position.y)] = true
			return true
	# 左右相邻
	if a.position.x + a.size.x == b.position.x or b.position.x + b.size.x == a.position.x:
		var left := a if a.position.x < b.position.x else b
		var right := b if left == a else a
		var z0 := maxi(a.position.y, b.position.y)
		var z1 := mini(a.position.y + a.size.y, b.position.y + b.size.y) - 1
		if z1 >= z0:
			var z := _rangei(st, z0, z1)
			var use_arch2 := str(kit.get("door_kind", "plain")) == "arch" \
				and _chance(st, float(kit.get("arch_chance", 0.5)))
			_open_edge(d, 1, right.position.x, z, use_arch2)
			used[Vector2i(left.position.x + left.size.x - 1, z)] = true
			used[Vector2i(right.position.x, z)] = true
			return true
	return false

## 房间连通图：先把靠走廊/门厅的房间标成已连，再逐轮把内陆房间接到已连房间。
static func _connect_rooms(d, plan: Dictionary, kit: Dictionary, st: Array,
		used: Dictionary) -> void:
	var rooms: Array = plan["rooms"]
	var n := rooms.size()
	if n == 0:
		return
	var cell_room := {}
	for i in range(n):
		var r: Rect2i = rooms[i]["rect"]
		for z in range(r.position.y, r.position.y + r.size.y):
			for x in range(r.position.x, r.position.x + r.size.x):
				cell_room[Vector2i(x, z)] = i
	var adj: Array = []
	for i in range(n):
		adj.append([])
	for i in range(n):
		var r: Rect2i = rooms[i]["rect"]
		for z in range(r.position.y, r.position.y + r.size.y):
			for x in range(r.position.x, r.position.x + r.size.x):
				var c := Vector2i(x, z)
				for dv in [Vector2i(1, 0), Vector2i(0, 1)]:
					var nb: Vector2i = c + dv
					if not cell_room.has(nb):
						continue
					var j := int(cell_room[nb])
					if j == i:
						continue
					if not adj[i].has(j):
						adj[i].append(j)
					if not adj[j].has(i):
						adj[j].append(i)
	var connected := {}
	for i in range(n):
		if bool(rooms[i].get("connected", false)):
			connected[i] = true
	# 逐轮扩展
	var changed := true
	while changed:
		changed = false
		for i in range(n):
			if connected.has(i):
				continue
			for j in adj[i]:
				if connected.has(j):
					var a: Rect2i = rooms[i]["rect"]
					var b: Rect2i = rooms[j]["rect"]
					if _open_between(d, a, b, kit, st, used):
						connected[i] = true
						changed = true
						break
	# 仍然孤立的房间：直接挖一条 L 形通道到门厅中心（保底）。
	var lobby: Rect2i = plan["lobby"]
	var center := lobby.position + lobby.size / 2
	for i in range(n):
		if connected.has(i):
			continue
		var r: Rect2i = rooms[i]["rect"]
		var from := r.position + r.size / 2
		_carve_path(d, from, center, st)
		connected[i] = true

static func _carve_path(d, from: Vector2i, to: Vector2i, st: Array) -> void:
	var cx := from.x
	var cz := from.y
	var flip := (_rnd(st) & 1) == 0
	if flip:
		while cx != to.x:
			var nx := cx + (1 if to.x > cx else -1)
			d.set_wall_v(maxi(cx, nx), cz, false)
			cx = nx
		while cz != to.y:
			var nz := cz + (1 if to.y > cz else -1)
			d.set_wall_h(cx, maxi(cz, nz), false)
			cz = nz
	else:
		while cz != to.y:
			var nz2 := cz + (1 if to.y > cz else -1)
			d.set_wall_h(cx, maxi(cz, nz2), false)
			cz = nz2
		while cx != to.x:
			var nx2 := cx + (1 if to.x > cx else -1)
			d.set_wall_v(maxi(cx, nx2), cz, false)
			cx = nx2

static func _secondary_doors(d, plan: Dictionary, kit: Dictionary, st: Array,
		used: Dictionary) -> void:
	var p := float(kit.get("secondary_door_chance", 0.0))
	if p <= 0.0:
		return
	var rooms: Array = plan["rooms"]
	var cell_room := {}
	for i in range(rooms.size()):
		var r: Rect2i = rooms[i]["rect"]
		for z in range(r.position.y, r.position.y + r.size.y):
			for x in range(r.position.x, r.position.x + r.size.x):
				cell_room[Vector2i(x, z)] = i
	for i in range(rooms.size()):
		if not _chance(st, p):
			continue
		var r: Rect2i = rooms[i]["rect"]
		var cands: Array = []
		for x in range(r.position.x, r.position.x + r.size.x):
			var nb := Vector2i(x, r.position.y + r.size.y)
			if cell_room.has(nb) and int(cell_room[nb]) != i \
					and d.has_wall_h(x, r.position.y + r.size.y):
				cands.append(Vector2i(x, r.position.y + r.size.y))
			var nb2 := Vector2i(x, r.position.y)
			if cell_room.has(Vector2i(x, r.position.y - 1)) and d.has_wall_h(x, r.position.y):
				cands.append(Vector2i(x, r.position.y))
		for z in range(r.position.y, r.position.y + r.size.y):
			if cell_room.has(Vector2i(r.position.x + r.size.x, z)) \
					and d.has_wall_v(r.position.x + r.size.x, z):
				cands.append(Vector2i(r.position.x + r.size.x, z))
			if cell_room.has(Vector2i(r.position.x - 1, z)) and d.has_wall_v(r.position.x, z):
				cands.append(Vector2i(r.position.x, z))
		if cands.is_empty():
			continue
		var e: Vector2i = cands[_rnd(st) % cands.size()]
		var style := int(kit.get("door_style", 1))
		if d.has_wall_h(e.x, e.y):
			d.set_door_h(e.x, e.y, style)
		elif d.has_wall_v(e.x, e.y):
			d.set_door_v(e.x, e.y, style)

# ---------------------------------------------------------------------------
# 道具
# ---------------------------------------------------------------------------

static func _collide(id: String) -> bool:
	return bool(COLLIDE_IDS.get(id, false))

static func _place_prop(d, id: String, cell: Vector2i, yaw: int, used: Dictionary) -> void:
	if used.has(cell):
		return
	d.props.append({
		"id": id, "cell": cell, "yaw": yaw, "collide": _collide(id),
	})
	used[cell] = true

static func _room_cells(r: Rect2i, used: Dictionary) -> Array:
	var out: Array = []
	for z in range(r.position.y, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			var c := Vector2i(x, z)
			if not used.has(c):
				out.append(c)
	return out

static func _sort_cells(cells: Array, mode: String, r: Rect2i, st: Array) -> Array:
	if cells.is_empty():
		return cells
	var center := r.position + r.size / 2
	var cx := center.x
	var cz := center.y
	var seed_key := int(_rnd(st))
	var out := cells.duplicate()
	if mode == "center":
		out.sort_custom(func(a: Vector2i, b: Vector2i):
			var da := absi(a.x - cx) + absi(a.y - cz)
			var db := absi(b.x - cx) + absi(b.y - cz)
			if da != db:
				return da < db
			return a.x < b.x or (a.x == b.x and a.y < b.y))
	elif mode == "line":
		if r.size.x >= r.size.y:
			out.sort_custom(func(a: Vector2i, b: Vector2i):
				if a.x != b.x:
					return a.x < b.x
				return a.y < b.y)
		else:
			out.sort_custom(func(a: Vector2i, b: Vector2i):
				if a.y != b.y:
					return a.y < b.y
				return a.x < b.x)
	else:
		# edge：先靠墙，再靠中心
		out.sort_custom(func(a: Vector2i, b: Vector2i):
			var ea := mini(mini(a.x - r.position.x, r.position.x + r.size.x - 1 - a.x),
				mini(a.y - r.position.y, r.position.y + r.size.y - 1 - a.y))
			var eb := mini(mini(b.x - r.position.x, r.position.x + r.size.x - 1 - b.x),
				mini(b.y - r.position.y, r.position.y + r.size.y - 1 - b.y))
			if ea != eb:
				return ea < eb
			var da := absi(a.x - cx) + absi(a.y - cz)
			var db := absi(b.x - cx) + absi(b.y - cz)
			if da != db:
				return da > db
			return a.x < b.x or (a.x == b.x and a.y < b.y))
	return out

static func _yaw_for(cell: Vector2i, r: Rect2i, st: Array) -> int:
	var dleft := cell.x - r.position.x
	var dright := r.position.x + r.size.x - 1 - cell.x
	var dtop := cell.y - r.position.y
	var dbot := r.position.y + r.size.y - 1 - cell.y
	var m := mini(mini(dleft, dright), mini(dtop, dbot))
	if m == dtop:
		return 8
	if m == dbot:
		return 0
	if m == dleft:
		return 12
	return 4

static func _place_kind_props(d, kind: String, r: Rect2i, kit: Dictionary,
		st: Array, used: Dictionary, budget: int, variant := 0) -> int:
	if budget <= 0:
		return 0
	var cfg := _kind_cfg(kind, variant)
	if cfg.is_empty():
		return 0
	var cells := _room_cells(r, used)
	if cells.is_empty():
		return 0
	var mode := str(cfg.get("arrange", "edge"))
	cells = _sort_cells(cells, mode, r, st)
	var props: Array = cfg.get("props", [])
	var counts: Array = cfg.get("count", [1, 2])
	var want := _rangei(st, int(counts[0]), int(counts[1]))
	want = mini(want, budget)
	var placed := 0
	var idx := 0
	while placed < want and idx < cells.size():
		var c: Vector2i = cells[idx]
		idx += 1
		if used.has(c):
			continue
		var id := str(props[_rnd(st) % props.size()])
		var yaw := _yaw_for(c, r, st)
		if _chance(st, 0.25):
			yaw = (_rangei(st, 0, 15) / 4) * 4
		_place_prop(d, id, c, yaw, used)
		placed += 1
		# 成对家具：桌子旁边补一把椅子/边柜。
		if str(cfg.get("pair", "")) != "" and placed < want and idx < cells.size():
			var c2: Vector2i = cells[idx]
			idx += 1
			if not used.has(c2):
				_place_prop(d, str(cfg["pair"]), c2, (yaw + 8) % 16, used)
				placed += 1
	return placed

static func _kind_cfg(kind: String, variant := 0) -> Dictionary:
	if HOTEL_VARIANTS.has(kind):
		var list: Array = HOTEL_VARIANTS[kind]
		if not list.is_empty():
			return list[variant % list.size()]
	match kind:
		"station_generator":
			return {"props": ["power_box", "utility_box", "prop_barrier", "prop_toolbox_metal"],
				"count": [2, 4], "arrange": "edge"}
		"station_assembly":
			return {"props": ["prop_shelf_metal", "prop_crate_wood", "prop_pallet", "prop_hand_truck"],
				"count": [2, 4], "arrange": "line"}
		"station_boiler":
			return {"props": ["prop_barrel", "prop_crate_wood", "utility_box", "blend_cables"],
				"count": [2, 4], "arrange": "edge"}
		"station_sanctum":
			return {"props": ["prop_bookshelf", "prop_cabinet_wood", "prop_table_wood", "plant"],
				"count": [2, 3], "arrange": "edge"}
		"station_purple":
			return {"props": ["power_box", "prop_barrel", "blend_cables"],
				"count": [1, 3], "arrange": "scatter"}
		"station_machine":
			return {"props": ["power_box", "utility_box", "prop_toolbox_metal", "prop_extinguisher_kr"],
				"count": [1, 3], "arrange": "edge"}
		"office_cubicle":
			return {"props": ["prop_desk_metal", "prop_office_chair", "prop_cabinet"],
				"count": [2, 4], "arrange": "pairs", "pair": "prop_office_chair"}
		"office_open":
			return {"props": ["prop_desk_metal", "prop_office_chair", "prop_water_cooler", "plant"],
				"count": [2, 3], "arrange": "scatter"}
		"office_meeting":
			return {"props": ["prop_table_wood", "prop_chair_school", "prop_printer"],
				"count": [2, 4], "arrange": "center", "pair": "prop_chair_school"}
		"office_storage":
			return {"props": ["prop_shelf_metal", "prop_cabinet", "prop_box_cardboard"],
				"count": [2, 3], "arrange": "edge"}
		"office_break":
			return {"props": ["prop_table_wood", "prop_water_cooler", "prop_chair_school"],
				"count": [2, 3], "arrange": "edge"}
		"hotel_guest":
			return {"props": ["prop_bed", "prop_nightstand", "prop_suitcase", "prop_floor_lamp"],
				"count": [2, 4], "arrange": "edge"}
		"hotel_suite":
			return {"props": ["prop_bed", "prop_sofa", "prop_coffee_table", "prop_floor_lamp",
				"prop_nightstand"], "count": [3, 5], "arrange": "edge"}
		"hotel_service":
			return {"props": ["prop_cabinet_wood", "prop_shelf_metal", "prop_crate_wood"],
				"count": [1, 3], "arrange": "edge"}
		"hotel_ballroom":
			return {"props": ["prop_table_wood", "prop_dining_chair", "prop_sofa", "prop_floor_lamp"],
				"count": [4, 6], "arrange": "center", "pair": "prop_dining_chair"}
		"hotel_boiler":
			return {"props": ["prop_barrel", "prop_crate_wood", "utility_box", "blend_cables"],
				"count": [2, 4], "arrange": "edge"}
		"hotel_lounge":
			return {"props": ["prop_sofa", "prop_arm_chair", "prop_coffee_table", "prop_bookshelf"],
				"count": [2, 4], "arrange": "edge"}
		"bath_stall":
			return {"props": ["prop_toilet"], "count": [1, 1], "arrange": "center"}
		"bath_sink":
			return {"props": ["prop_sink", "prop_mirror", "prop_trash_can_metal"],
				"count": [2, 4], "arrange": "edge"}
		"bath_shower":
			return {"props": ["prop_sink", "wet_floor_sign", "prop_cabinet_wood"],
				"count": [1, 3], "arrange": "edge"}
		"bath_storage":
			return {"props": ["prop_cabinet_wood", "prop_shelf_metal", "prop_box_cardboard"],
				"count": [1, 2], "arrange": "edge"}
		"snack_stall":
			return {"props": ["prop_cabinet_wood", "prop_shelf_metal", "prop_crate_wood",
				"prop_table_wood"], "count": [2, 3], "arrange": "edge"}
		"snack_dining":
			return {"props": ["prop_dining_table", "plastic_chair", "prop_dining_chair",
				"trashcan"], "count": [2, 4], "arrange": "center", "pair": "plastic_chair"}
		"snack_tavern":
			return {"props": ["prop_barrel", "prop_table_wood", "prop_bench_wood",
				"prop_crate_wood"], "count": [2, 4], "arrange": "edge"}
		"snack_kitchen":
			return {"props": ["prop_shelf_metal", "prop_cabinet_wood", "prop_crate_wood"],
				"count": [2, 3], "arrange": "edge"}
		"snack_vending":
			return {"props": ["prop_shelf_metal", "prop_cabinet_wood", "trashcan"],
				"count": [1, 3], "arrange": "edge"}
		"play_lounge":
			return {"props": ["prop_picnic_table", "prop_bench_wood", "trashcan", "plant"],
				"count": [2, 4], "arrange": "center", "pair": "prop_bench_wood"}
		"play_labyrinth":
			return {"props": ["prop_barrier", "prop_crate_plastic", "football", "prop_pallet"],
				"count": [2, 4], "arrange": "scatter"}
		"play_pit":
			return {"props": ["football", "prop_crate_plastic"], "count": [5, 8],
				"arrange": "scatter"}
		"play_fortress":
			return {"props": ["prop_barrier", "prop_pallet", "prop_crate_plastic", "prop_shelf_metal"],
				"count": [2, 4], "arrange": "edge"}
		"play_arcade":
			return {"props": ["prop_shelf_metal", "plastic_chair", "prop_cabinet_wood"],
				"count": [2, 3], "arrange": "edge"}
		"lib_stack_dark":
			return {"props": ["prop_bookshelf", "prop_bookshelf", "prop_box_cardboard"],
				"count": [2, 4], "arrange": "line"}
		"lib_reading_dark":
			return {"props": ["prop_table_wood", "prop_chair_school", "prop_floor_lamp",
				"blend_notebook"], "count": [2, 4], "arrange": "center", "pair": "prop_chair_school"}
		"lib_fake_living":
			return {"props": ["prop_sofa", "prop_coffee_table", "prop_floor_lamp"],
				"count": [3, 3], "arrange": "center"}
		"lib_fake_office":
			return {"props": ["prop_desk_metal", "prop_office_chair", "prop_water_cooler"],
				"count": [3, 3], "arrange": "center"}
		"lib_terminal":
			return {"props": ["prop_table_wood", "tv", "prop_chair_school"],
				"count": [3, 3], "arrange": "center"}
		"lib_stack_archive":
			return {"props": ["prop_bookshelf", "display_shelf", "prop_bookshelf"],
				"count": [2, 4], "arrange": "line"}
		"lib_reading_archive":
			return {"props": ["prop_table_wood", "prop_chair_school", "desk_lamp",
				"blend_notebook"], "count": [2, 4], "arrange": "center", "pair": "prop_chair_school"}
		"lib_tea":
			return {"props": ["prop_table_wood", "prop_chair_school", "prop_cabinet_wood"],
				"count": [3, 4], "arrange": "center", "pair": "prop_chair_school"}
		"lib_guest":
			return {"props": ["prop_bed", "prop_nightstand", "prop_arm_chair", "prop_floor_lamp"],
				"count": [2, 4], "arrange": "edge"}
		"lib_office":
			return {"props": ["prop_desk_metal", "prop_chair_school", "prop_bookshelf"],
				"count": [2, 3], "arrange": "center"}
		"lib_shop":
			return {"props": ["display_shelf", "prop_bookshelf", "prop_arm_chair",
				"prop_coffee_table", "filing_cabinet"], "count": [2, 4], "arrange": "edge"}
		"lib_storage":
			return {"props": ["prop_shelf_metal", "filing_cabinet", "prop_cabinet_wood",
				"prop_box_cardboard"], "count": [2, 3], "arrange": "edge"}
		"lib_parlor":
			return {"props": ["prop_sofa", "prop_coffee_table", "prop_floor_lamp",
				"prop_arm_chair", "pot"], "count": [2, 4], "arrange": "center"}
		"lib_vault":
			return {}
	return {}

static func _decorate_lobby(d, kit_name: String, lobby: Rect2i, kit: Dictionary,
		st: Array, used: Dictionary, budget: int) -> int:
	var cells := _room_cells(lobby, used)
	if cells.is_empty():
		return 0
	var center := lobby.position + lobby.size / 2
	# 门厅中间留空，家具靠边。
	cells.sort_custom(func(a: Vector2i, b: Vector2i):
		var da := absi(a.x - center.x) + absi(a.y - center.y)
		var db := absi(b.x - center.x) + absi(b.y - center.y)
		if da != db:
			return da > db
		return a.x < b.x or (a.x == b.x and a.y < b.y))
	var placed := 0
	var order: Array = []
	match kit_name:
		"hotel":
			order = ["prop_sofa", "prop_arm_chair", "prop_coffee_table", "prop_bookshelf",
				"prop_cabinet_wood", "plant"]
		"office":
			order = ["prop_water_cooler", "prop_cabinet", "prop_printer", "plant",
				"prop_desk_metal"]
		"station":
			order = ["power_box", "utility_box", "prop_barrier", "prop_crate_wood",
				"prop_shelf_metal"]
		"bathroom":
			order = ["prop_sink", "prop_mirror", "prop_trash_can_metal", "wet_floor_sign"]
		"snack":
			order = ["prop_dining_table", "plastic_chair", "plant", "trashcan",
				"prop_bench_wood"]
		"playland":
			order = ["prop_picnic_table", "prop_bench_wood", "trashcan", "football", "plant"]
		"library_end":
			order = ["prop_table_wood", "prop_chair_school", "prop_bookshelf", "tv",
				"prop_floor_lamp"]
		"library_archive":
			order = ["prop_table_wood", "prop_chair_school", "prop_bookshelf",
				"display_shelf", "plant", "desk_lamp"]
		"library_antique":
			order = ["display_shelf", "prop_arm_chair", "prop_coffee_table", "prop_bookshelf",
				"prop_floor_lamp", "pot"]
		_:
			order = ["prop_cabinet_wood", "prop_table_wood", "plant"]
	var ci := 0
	for id in order:
		if placed >= budget:
			break
		if ci >= cells.size():
			break
		var c: Vector2i = cells[ci]
		ci += 1
		if used.has(c):
			continue
		_place_prop(d, str(id), c, _yaw_for(c, lobby, st), used)
		placed += 1
	return placed

# ---------------------------------------------------------------------------
# 灯 / 破洞 / 柱子 / 地标 / 补给
# ---------------------------------------------------------------------------

static func _add_light(d, cell: Vector2i, kit: Dictionary, st: Array,
		energy_mul := 1.0, color_id := 0) -> void:
	if cell.x < 0 or cell.y < 0 or cell.x >= Grid.CHUNK_CELLS or cell.y >= Grid.CHUNK_CELLS:
		return
	d.lights.append({
		"cell": cell,
		"energy": maxf(0.6, float(kit.get("light_e", 1.8)) * energy_mul
			+ 0.20 * _randf(st)),
		"range": maxf(4.0, float(kit.get("light_range", 8.0)) + 1.2 * _randf(st)),
		"color": color_id,
		"flicker": _randf(st) < float(kit.get("light_flicker", 0.1)),
	})

static func _lights(d, plan: Dictionary, kit: Dictionary, st: Array,
		used: Dictionary) -> void:
	var count := 0
	var max_lights := int(kit.get("max_lights", 9))
	var lobby: Rect2i = plan["lobby"]
	# 旅馆的非出生块没有门厅，lobby 是空矩形，跳过门厅灯。
	if lobby.size.x > 0 and lobby.size.y > 0:
		var lc := lobby.position + lobby.size / 2
		# 大堂正中已经有吊灯（lobby_furnish 占掉了这一格），不要再叠一个灯盘。
		if not used.has(lc):
			_add_light(d, lc, kit, st, 1.15)
			count += 1
			used[lc] = true
		# 大堂不再补第二盏灯盘。1930 年代旅馆的厅里不会挂两条荧光灯管，
		# 顶上那盏吊灯 + 四壁壁灯就够了；灯盘只留在走廊。
	# 走廊每 light_every 格一盏。
	var every := maxi(2, int(kit.get("light_every", 3)))
	var rows: Array = plan["rows"]
	var cols: Array = plan["cols"]
	for r in rows:
		var x := 1 + (_rnd(st) % every)
		while x < Grid.CHUNK_CELLS and count < max_lights:
			var c := Vector2i(x, int(r))
			# 走廊穿过大堂的那几格不是走廊，灯盘交给吊灯，别再叠一盏。
			if lobby.size.x > 0 and lobby.has_point(c):
				x += every
				continue
			if not used.has(c):
				_add_light(d, c, kit, st)
				used[c] = true
				count += 1
			x += every
	for c0 in cols:
		var z := 1 + (_rnd(st) % every)
		while z < Grid.CHUNK_CELLS and count < max_lights:
			var c2 := Vector2i(int(c0), z)
			if lobby.size.x > 0 and lobby.has_point(c2):
				z += every
				continue
			if not used.has(c2):
				_add_light(d, c2, kit, st)
				used[c2] = true
				count += 1
			z += every
	# 房间灯。
	var rooms: Array = plan["rooms"]
	for room in rooms:
		if count >= max_lights:
			break
		if not _chance(st, float(kit.get("room_light_chance", 0.5))):
			continue
		var r: Rect2i = room["rect"]
		var c3 := r.position + r.size / 2
		if used.has(c3):
			continue
		var kind := str(room.get("kind", ""))
		var col := 0
		var mul := 1.0
		if kind in ["station_purple", "hotel_boiler", "station_boiler"]:
			col = 1
			mul = 0.85
		elif kind in ["hotel_ballroom", "lib_terminal"]:
			mul = 1.35
		_add_light(d, c3, kit, st, mul, col)
		used[c3] = true
		count += 1

static func _ceil_holes(d, plan: Dictionary, kit: Dictionary, st: Array,
		used: Dictionary) -> void:
	var p := float(kit.get("ceil_hole_chance", 0.0))
	if p <= 0.0:
		return
	var lobby: Rect2i = plan["lobby"]
	var n := 0
	if _chance(st, p * 1.6):
		n = 1
		if _chance(st, 0.35):
			n = 2
	for i in range(n):
		var c := Vector2i(_rangei(st, lobby.position.x, lobby.position.x + lobby.size.x - 1),
			_rangei(st, lobby.position.y, lobby.position.y + lobby.size.y - 1))
		if used.has(c):
			continue
		d.structures.append({"type": "ceil_hole", "axis": 0, "x": c.x, "z": c.y, "value": 0})
		used[c] = true
	var rooms: Array = plan["rooms"]
	for room in rooms:
		if not _chance(st, p * 0.35):
			continue
		var r: Rect2i = room["rect"]
		var c2 := Vector2i(_rangei(st, r.position.x, r.position.x + r.size.x - 1),
			_rangei(st, r.position.y, r.position.y + r.size.y - 1))
		if used.has(c2):
			continue
		d.structures.append({"type": "ceil_hole", "axis": 0, "x": c2.x, "z": c2.y, "value": 0})
		used[c2] = true

static func _pillars(d, plan: Dictionary, kit: Dictionary, st: Array,
		used: Dictionary) -> void:
	var lobby: Rect2i = plan["lobby"]
	var n := 0
	var p := float(kit.get("pillar_chance", 0.3))
	# 门厅至少一对柱子，给大空间一点纵深。
	if lobby.size.x >= 3 and lobby.size.y >= 2:
		var c1 := Vector2i(lobby.position.x + 1, lobby.position.y + 1)
		var c2 := Vector2i(lobby.position.x + lobby.size.x - 2,
			lobby.position.y + lobby.size.y - 2)
		for c in [c1, c2]:
			if not used.has(c):
				d.structures.append({"type": "pillar", "axis": 0, "x": c.x, "z": c.y, "value": 0})
				used[c] = true
				n += 1
	var rooms: Array = plan["rooms"]
	for room in rooms:
		if n >= 6:
			break
		if not _chance(st, p):
			continue
		var r: Rect2i = room["rect"]
		if r.size.x < 3 or r.size.y < 3:
			continue
		var c3 := Vector2i(_rangei(st, r.position.x + 1, r.position.x + r.size.x - 2),
			_rangei(st, r.position.y + 1, r.position.y + r.size.y - 2))
		if used.has(c3):
			continue
		d.structures.append({"type": "pillar", "axis": 0, "x": c3.x, "z": c3.y, "value": 0})
		used[c3] = true
		n += 1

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

static func _add_loot(d, id: String, cell: Vector2i, count: int, st: Array) -> void:
	if id == "":
		return
	d.loot.append({
		"id": id, "cell": cell, "count": count,
		"ox": _rangei(st, -320, 320), "oz": _rangei(st, -320, 320),
	})

static func _loot(d, plan: Dictionary, kit: Dictionary, def: Dictionary,
		st: Array, used: Dictionary, budget: int) -> int:
	if budget <= 0:
		return 0
	var rooms: Array = plan["rooms"]
	if rooms.is_empty():
		return 0
	var placed := 0
	var chance := float(kit.get("loot_chance", 0.2))
	for room in rooms:
		if placed >= budget:
			break
		if not _chance(st, chance):
			continue
		var r: Rect2i = room["rect"]
		var cells := _room_cells(r, used)
		if cells.is_empty():
			continue
		var c: Vector2i = cells[_rnd(st) % cells.size()]
		var counts: Array = kit.get("loot_count", [1, 2])
		var n := _rangei(st, int(counts[0]), int(counts[1]))
		n = mini(n, budget - placed)
		for i in range(n):
			_add_loot(d, _roll_loot(def, st), c, 1, st)
		used[c] = true
		placed += n
	return placed

static func _landmarks(d, plan: Dictionary, kit_name: String, def: Dictionary,
		seed: int, cx: int, cz: int, st: Array, used: Dictionary) -> void:
	var lms := Placer.landmarks_in_chunk(def, seed, cx, cz)
	if lms.is_empty():
		return
	var rooms: Array = plan["rooms"]
	for lm in lms:
		var lcell: Vector2i = lm["cell"]
		var best := -1
		var best_area := 0
		for i in range(rooms.size()):
			var r: Rect2i = rooms[i]["rect"]
			if r.has_point(lcell):
				var area := r.size.x * r.size.y
				if area > best_area:
					best_area = area
					best = i
		if best < 0 or best_area < 4:
			continue
		var room: Dictionary = rooms[best]
		var r2: Rect2i = room["rect"]
		var kind := str(lm.get("type", "supply"))
		var center := r2.position + r2.size / 2
		if kind == "meg_outpost":
			# 只有办公室有 M.E.G. 前哨（Wiki：Base Omega 在 L4）。
			if kit_name != "office":
				continue
			d.crafting = true
			d.crafting_cell = center
			d.landmarks.append({"type": "meg_outpost", "cell": center,
				"region": Vector2i(cx, cz), "world": lm.get("world", Vector2.ZERO)})
			_add_loot(d, _roll_loot(def, st), center, 2, st)
		elif kind == "tear_nest":
			if int(def.get("tear_max", 0)) <= 0:
				continue
			d.landmarks.append({"type": "tear_nest", "cell": center,
				"region": Vector2i(cx, cz), "world": lm.get("world", Vector2.ZERO)})
		elif kind == "supply":
			for i in range(3):
				_add_loot(d, _roll_loot(def, st), center, 1, st)
			d.props.append({"id": "prop_crate_wood", "cell": center,
				"yaw": _rangei(st, 0, 15), "collide": true})
			used[center] = true
		elif kind == "anomaly":
			_add_light(d, center, KITS.get(kit_name, KITS["office"]), st, 0.9, 1)
			d.props.append({"id": "prop_barrel", "cell": center,
				"yaw": _rangei(st, 0, 15), "collide": true})
			used[center] = true

# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------

static func _ensure_gate(gates: Dictionary, side: int, idx: int) -> void:
	var gs: PackedInt32Array = gates[side]
	if gs.has(idx):
		return
	gs.append(idx)
	gs.sort()
	gates[side] = gs

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var kit_name := _kit_name(def)
	var kit: Dictionary = _kit(def)
	var cell := Grid.cell_size(def)
	var height := float(def.get("wall_h", 3.1))
	var d = Data.new(cx, cz, seed, cell, height)
	d.cell_open.fill(1)
	d.walls_h.fill(1)
	d.walls_v.fill(1)

	var st: Array = [seed, cx, cz, SALT_PLAN, 0]
	var used: Dictionary = {}

	# 1) 共享边界门洞
	var gates := {
		Grid.SIDE_N: Grid.edge_gates(seed, 1, cx, cz - 1),
		Grid.SIDE_E: Grid.edge_gates(seed, 0, cx, cz),
		Grid.SIDE_S: Grid.edge_gates(seed, 1, cx, cz),
		Grid.SIDE_W: Grid.edge_gates(seed, 0, cx - 1, cz),
	}
	# 旅馆：主走廊贯穿整层，边界上也对齐开一格，长廊才不会被边界墙截断。
	# 骨架只看 seed，所以相邻两块算出来是同一条线，不会出现单边门洞。
	if kit_name == "hotel":
		var sk := HotelLayout.skeleton(seed)
		var main_line := int(sk["main_line"])
		if int(sk["axis"]) == 0:
			_ensure_gate(gates, Grid.SIDE_N, main_line)
			_ensure_gate(gates, Grid.SIDE_S, main_line)
		else:
			_ensure_gate(gates, Grid.SIDE_E, main_line)
			_ensure_gate(gates, Grid.SIDE_W, main_line)
	for side in range(4):
		var gs: PackedInt32Array = gates[side]
		d.boundary_gates[side] = gs
		for idx in gs:
			d.open_gate(side, idx)
			used[Grid.gate_cell(side, idx)] = true

	# 2) 平面
	var plan := _plan(kit_name, kit, st, seed, cx, cz)
	var lobby: Rect2i = plan["lobby"]
	var spawn_chunk := (cx == 0 and cz == 0)
	# 旅馆的平面生成器自己就留了门厅，不要再盖一层通用 4×4。
	if spawn_chunk:
		if kit_name != "hotel":
			# 出生块：中心 4×4 一定是门厅，保证玩家脚下开阔。
			lobby = Rect2i(2, 2, 4, 4)
			plan["lobby"] = lobby
		# 压进大堂的房间必须剔掉。旅馆的平面生成器会把客房排到贴边，
		# 和大堂相交的那一间会把床、绿植、行李箱摆进大堂正中，
		# 玩家出生就撞在一盆一人高的盆栽上。
		var keep: Array = []
		for room in plan["rooms"]:
			var rr: Rect2i = room["rect"]
			if rr.intersects(lobby):
				continue
			keep.append(room)
		plan["rooms"] = keep

	# 3) 挖空
	_carve_corridors(d, plan["rows"], plan["cols"])
	for room in plan["rooms"]:
		_carve_rect(d, room["rect"])
	_carve_rect(d, lobby)
	# 旅馆大堂周围的碎条（见 hotel_layout.plan）：碎条本身挖空，
	# 再把它与大堂之间那条墙挖开，成为大堂的凹龛。
	for hole in plan.get("holes", []):
		_carve_rect(d, hole)
	for oe in plan.get("open_edges", []):
		_open_edge(d, int(oe["axis"]), int(oe["x"]), int(oe["z"]), false)

	# 4) 门
	_open_main_doors(d, plan, kit, st, used)
	_connect_rooms(d, plan, kit, st, used)

	_secondary_doors(d, plan, kit, st, used)


	if spawn_chunk:
		# 出生门厅额外开两个宽口，避免被某一种平面困住。
		# 旅馆不用 L0 那种毛坯拱门（两边留砖垛、顶上抹圆），
		# 改成木套门洞：两侧胡桃木壁柱 + 顶部过梁，是大堂通走廊的做法。
		var portal := bool(kit.get("main_doors", false))
		for z in [3, 4]:
			if portal:
				_open_portal(d, 1, 6, z)
			else:
				_open_arch(d, 1, 6, z)
			used[Vector2i(5, z)] = true
			used[Vector2i(6, z)] = true
		for x in [3, 4]:
			if portal:
				_open_portal(d, 0, x, 6)
			else:
				_open_arch(d, 0, x, 6)
			used[Vector2i(x, 5)] = true
			used[Vector2i(x, 6)] = true

	# 5) 连通保底：洪泛不到的房间/门洞直接补通道
	var seen: PackedByteArray = d.flood_from(Vector2i(4, 4))
	var reached := 0
	for b in seen:
		if b != 0:
			reached += 1
	if reached < Grid.CHUNK_CELLS * Grid.CHUNK_CELLS:
		var lobby_center := lobby.position + lobby.size / 2
		for room in plan["rooms"]:
			var rr: Rect2i = room["rect"]
			var rc := rr.position + rr.size / 2
			if seen[rc.y * Grid.CHUNK_CELLS + rc.x] == 0:
				_carve_path(d, rc, lobby_center, st)
		for side in range(4):
			var gs2: PackedInt32Array = gates[side]
			for idx in gs2:
				var gc := Grid.gate_cell(side, idx)
				if seen[gc.y * Grid.CHUNK_CELLS + gc.x] == 0:
					_carve_path(d, gc, lobby_center, st)
		seen = d.flood_from(Vector2i(4, 4))


	# 6) 道具、灯、结构
	var budget := int(kit.get("max_props", 12))
	# 旅馆的家具按房间给，不再整块共用一个小预算：
	# 一间客房 2×3 格就是 6 个位置，预算卡死会让客房只剩两件家具。
	if kit_name == "hotel":
		budget = 96
	# 旅馆大堂走固定陈设：所有地图构图一致，只有两三处小差别。
	if kit_name == "hotel" and spawn_chunk:
		HotelLayout.lobby_furnish(d, lobby, seed, used)
	else:
		budget -= _decorate_lobby(d, kit_name, lobby, kit, st, used, 4)
	# 大房间优先，保证客厅/大厅/发电机房先有陈设。
	var order: Array = plan["rooms"].duplicate()
	order.sort_custom(func(a, b):
		var ra: Rect2i = a["rect"]
		var rb: Rect2i = b["rect"]
		var aa := ra.size.x * ra.size.y
		var ab := rb.size.x * rb.size.y
		if aa != ab:
			return aa > ab
		if ra.position.y != rb.position.y:
			return ra.position.y < rb.position.y
		return ra.position.x < rb.position.x)
	for room in order:
		if budget <= 0:
			break
		var r: Rect2i = room["rect"]
		var kind := str(room.get("kind", ""))
		var placed := _place_kind_props(d, kind, r, kit, st, used, budget,
			int(room.get("variant", 0)))
		budget -= placed

	_lights(d, plan, kit, st, used)
	_ceil_holes(d, plan, kit, st, used)
	_pillars(d, plan, kit, st, used)
	_landmarks(d, plan, kit_name, def, seed, cx, cz, st, used)

	# 7) 补给
	var loot_budget := 2
	if spawn_chunk:
		loot_budget = 1
	_loot(d, plan, kit, def, st, used, loot_budget)

	# 8) 出生块：新手补给 + 合成台
	if spawn_chunk:
		# 落点与朝向由平面生成器决定（旅馆大堂是楼梯脚下），默认 (4,4) 朝北。
		var spots: Array = [
			Vector2i(3, 4), Vector2i(4, 5), Vector2i(5, 5), Vector2i(3, 3),
			Vector2i(4, 3), Vector2i(5, 3), Vector2i(3, 5), Vector2i(5, 4),
		]
		var init: Dictionary = def.get("initial_loot", {})
		var keys: Array = init.keys()
		keys.sort()
		var k := 0
		for id in keys:
			var n := int(init[id])
			for _j in range(n):
				var spot: Vector2i = spots[k % spots.size()]
				k += 1
				_add_loot(d, str(id), spot, 1, st)
				used[spot] = true
		d.crafting = true
		d.crafting_cell = Vector2i(5, 4)
		used[Vector2i(5, 4)] = true
		used[Vector2i(4, 4)] = true
		for z in range(3, 6):
			for x in range(3, 6):
				used[Vector2i(x, z)] = true
		# 出生点上方保证一盏灯
		_add_light(d, Vector2i(4, 4), kit, st, 1.35)
		# 出生小房间的四个角不放柱子/破洞：这里清掉可能落在 3×3 里的结构。
		# 只清柱子、破洞这类会挡路的东西；地毯、柜台是贴地或贴墙的，
		# 之前一刀切按格子清，把大堂地毯也删掉了。
		var keep_st: Array = []
		for s in d.structures:
			var sk := str(s.get("type", ""))
			if sk == "pillar" or sk == "ceil_hole":
				var sx := int(s.get("x", 0))
				var sz := int(s.get("z", 0))
				if sx >= 3 and sx <= 5 and sz >= 3 and sz <= 5:
					continue
			keep_st.append(s)
		d.structures = keep_st

	# 9) 其他块的合成台
	elif _chance(st, float(kit.get("craft_chance", 0.01))):
		var rooms2: Array = plan["rooms"]
		if not rooms2.is_empty():
			var room2: Dictionary = rooms2[_rnd(st) % rooms2.size()]
			var r2: Rect2i = room2["rect"]
			var c2 := r2.position + r2.size / 2
			if not used.has(c2):
				d.crafting = true
				d.crafting_cell = c2
				used[c2] = true

	# 10) 实体标记（底盘目前不消费 entity 字段，先按块写进数据，见 docs/ROOMS.md）
	if not spawn_chunk and _chance(st, float(kit.get("entity_chance", 0.002))):
		var rooms3: Array = plan["rooms"]
		if not rooms3.is_empty():
			var room3: Dictionary = rooms3[_rnd(st) % rooms3.size()]
			var r3: Rect2i = room3["rect"]
			var c3 := r3.position + r3.size / 2
			d.entity = true
			d.entity_cell = c3

	return d
