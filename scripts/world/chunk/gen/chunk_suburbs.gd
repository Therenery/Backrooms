extends RefCounted
## Level 9「郊区」分块生成器。
##
## 世界按 8 格一块切开，每块 4 条边都是半幅街道：本块建 [0, 3.5] 与
## [S-3.5, S] 两段车行道，相邻块在边界处拼上另一半，所以路网天然连续。
## 人行道、路缘、院落、房屋、围栏全部落在这个 41.6 m 的格子里。
##
## 房屋外壳与内部隔墙由 chunk_streamer 按 feature 描述生成；这里只决定
## 房子在哪、多大、门朝哪边、室内怎么分房间。所有随机量来自
## Grid.hash_u32(seed, cx, cz, salt)，同种子同坐标逐字节一致。
##
## 原页依据（https://backrooms-wiki.wikidot.com/level-9，2026-10-26 抓取）：
## 永夜、无限郊区、房屋式样各不相同且可进入、湿沥青路无标线、石质人行道、
## 路灯通常断电只有少数闪亮、雾团、走太远会看到两栋房子互相嵌在一起。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")

const N := Data.TERRAIN_N

## 街道断面：半幅车行道 / 人行道 / 路缘石 / 院落退让。
const ROAD_HALF := 3.5
const WALK_W := 1.6
const CURB_W := 0.16
const LOT_PAD := 0.55

const HOUSE_H := 2.7
const HOUSE_T := 0.16
const GARAGE_W := 3.0

## 地标区域：6×6 块（约 250 米见方），每个区域最多一处。
const REGION_CHUNKS := 6

const SALT_LAMP := 0x51D0A3F1
const SALT_SIGN := 0x2B7E4C19
const SALT_HOUSE := 0x6B2E91C7
const SALT_YARD := 0x3C5A9E21
const SALT_PROP := 0x2A7F4E13
const SALT_PUDDLE := 0x37C1A95B
const SALT_LEAF := 0x58E0B2D3
const SALT_LANDMARK := 0x7F4C2A91
const SALT_LOOT := 0x6D2B79F5

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var d = Data.new(cx, cz, seed, cell, float(def.get("wall_h", 2.7)))
	d.outdoor_kit = "suburb"
	_open_everything(d, seed, cx, cz)
	_ground(d, seed, cx, cz)
	d.features.append({
		"type": "roads", "road": ROAD_HALF, "walk": WALK_W, "curb": CURB_W,
	})
	_street(d, seed, cx, cz)
	# 出生块留一块空草坪：chunk_streamer 把玩家放在 (0,0) 块中心格
	# （局部 23.4 m），这里保证那个位置没有房子和围栏。
	var lm := _landmark_kind(seed, cx, cz)
	if cx == 0 and cz == 0:
		lm = ""
	_lots(d, seed, cx, cz, lm)
	_scatter(d, def, seed, cx, cz)
	return d

static func warmup_ids(_def: Dictionary) -> Array:
	# 小区的道具都是 ModelsDB 里的程序化模型，但首次 spawn_grounded() 要现场拼几何
	# 并生成贴图，实测单件 230~250ms。道具是按块撒的，首次出现会把那一帧顶出去，
	# 这里列全了，让 chunk_streamer._warmup() 在读层阶段就把它们造一遍。
	return ["l9_car", "l9_mailbox", "l9_trash", "l9_gate", "l9_tap", "l9_breaker"]

## 数据层保持全开放。真正的阻挡来自房屋、围栏与固定件的碰撞。
static func _open_everything(d, seed: int, cx: int, cz: int) -> void:
	d.cell_open.fill(1)
	d.walls_h.fill(0)
	d.walls_v.fill(0)
	d.doors_h.fill(0)
	d.doors_v.fill(0)
	d.boundary_gates[Grid.SIDE_N] = Grid.edge_gates(seed, 1, cx, cz - 1)
	d.boundary_gates[Grid.SIDE_E] = Grid.edge_gates(seed, 0, cx, cz)
	d.boundary_gates[Grid.SIDE_S] = Grid.edge_gates(seed, 1, cx, cz)
	d.boundary_gates[Grid.SIDE_W] = Grid.edge_gates(seed, 0, cx - 1, cz)
	d.spawn_cell = Vector2i(4, 4)

static func _world_x(cx: int, i: int, cell: float) -> float:
	return float(cx * Grid.CHUNK_CELLS * Data.TERRAIN_SUB + (i - 1)) * (cell / float(Data.TERRAIN_SUB))

static func _world_z(cz: int, j: int, cell: float) -> float:
	return float(cz * Grid.CHUNK_CELLS * Data.TERRAIN_SUB + (j - 1)) * (cell / float(Data.TERRAIN_SUB))

## 近郊地面全平。高度场写 0，流式器用一张平面承接地板；
## surface 仍按世界坐标分类，给积水、落叶和后续系统留一份可查的地表数据。
static func _ground(d, seed: int, cx: int, cz: int) -> void:
	d.terrain.resize(N * N)
	d.terrain.fill(0.0)
	d.surface.resize(N * N)
	var cell: float = d.cell
	var span: float = float(Grid.CHUNK_CELLS) * cell
	for j in range(N):
		var wz := _world_z(cz, j, cell)
		for i in range(N):
			var wx := _world_x(cx, i, cell)
			d.surface[j * N + i] = _surface_at(wx, wz, span)

static func _surface_at(wx: float, wz: float, span: float) -> int:
	var dx := absf(wx - roundf(wx / span) * span)
	var dz := absf(wz - roundf(wz / span) * span)
	var dist := minf(dx, dz)
	if dist < ROAD_HALF:
		return Data.SURF_ASPHALT
	if dist < ROAD_HALF + WALK_W:
		return Data.SURF_SIDEWALK
	return Data.SURF_LAWN

# =====================================================================================
# 街道：路灯 / 箭头街牌 / 水洼 / 落叶 / 路边停车
# =====================================================================================

static func _street(d, seed: int, cx: int, cz: int) -> void:
	var s := float(d.size)
	var inner := ROAD_HALF + WALK_W + 0.28
	var outer := s - inner
	var corners := [
		[Vector3(inner, 0.0, inner), Vector2(-1.0, -1.0)],
		[Vector3(outer, 0.0, inner), Vector2(1.0, -1.0)],
		[Vector3(inner, 0.0, outer), Vector2(-1.0, 1.0)],
		[Vector3(outer, 0.0, outer), Vector2(1.0, 1.0)],
	]
	for k in range(4):
		var h := Grid.hash_u32(seed, cx * 4 + k, cz, SALT_LAMP)
		# 原页：路灯通常断电，少数会闪或短暂通电。18% 点亮，约四分之一闪。
		var lit := (h % 100) < 18
		var flick := lit and ((h >> 9) & 3) == 0
		var pos: Vector3 = corners[k][0]
		var dir: Vector2 = (corners[k][1] as Vector2).normalized()
		d.features.append({
			"type": "streetlamp", "pos": pos, "dir": dir,
			"lit": 1 if lit else 0, "flicker": 1 if flick else 0,
			"seed": h & 0xFFFF,
		})
		if lit:
			d.lights.append({
				"pos": pos + Vector3(dir.x * 1.12, 5.02, dir.y * 1.12),
				"energy": 2.7, "range": 8.4, "color": 0, "flicker": flick,
			})

	# 箭头街牌：每块一处，立在路口内侧的草带上，朝向来路。
	d.features.append({
		"type": "arrow_sign",
		"pos": Vector3(5.62, 0.0, 8.35),
		"yaw": -PI * 0.5,
		"seed": Grid.hash_u32(seed, cx, cz, SALT_SIGN) & 0xFFFF,
	})

	# 停在路肩的车。车头顺着街道，不挡人行道。
	if (Grid.hash_u32(seed, cx, cz * 3 + 1, SALT_PROP) % 100) < 30:
		var car_z := 9.0 + Grid.hash01(seed, cx * 9, cz * 7, SALT_PROP + 1) * (s - 18.0)
		var side_x := 1.15 if (cx + cz) % 2 == 0 else s - 1.15
		_prop(d, "l9_car", Vector3(side_x, 0.05, car_z), 0.0, true)

	# 湿沥青上的水洼与落叶。
	var ph := Grid.hash_u32(seed, cx, cz, SALT_PUDDLE)
	var pn := 4 + int(ph % 4)
	for k in range(pn):
		var side := int((ph >> (k * 3)) & 3)
		var along := Grid.hash01(seed, cx * 31 + k, cz, SALT_PUDDLE + k)
		var off := 0.35 + Grid.hash01(seed, cx, cz * 31 + k, SALT_PUDDLE + 64 + k) * (ROAD_HALF - 0.75)
		var p := _road_point(s, side, along, off)
		d.features.append({
			"type": "puddle", "pos": Vector3(p.x, 0.058, p.y),
			"r": 0.45 + Grid.hash01(seed, cx * 7 + k, cz * 13, SALT_PUDDLE + 8) * 0.95,
		})

	var lh := Grid.hash_u32(seed, cx * 5 + 1, cz * 7 + 3, SALT_LEAF)
	var ln := 8 + int(lh % 5)
	for k in range(ln):
		var side := int((lh >> (k * 3)) & 3)
		var along := Grid.hash01(seed, cx * 19 + k, cz, SALT_LEAF + k)
		var off := Grid.hash01(seed, cx, cz * 19 + k, SALT_LEAF + 64 + k) * (ROAD_HALF + WALK_W + 0.9)
		var p := _road_point(s, side, along, off)
		d.features.append({
			"type": "leaves", "pos": Vector3(p.x, 0.062, p.y),
			"seed": Grid.hash_u32(seed, cx + k, cz, SALT_LEAF + 32) & 0xFFFF,
		})

static func _road_point(s: float, side: int, along: float, off: float) -> Vector2:
	var t := along * s
	match side:
		0:
			return Vector2(off, t)
		1:
			return Vector2(s - off, t)
		2:
			return Vector2(t, off)
		_:
			return Vector2(t, s - off)

# =====================================================================================
# 两个地块：住宅 / 前后院 / 围栏 / 互动陈设
# =====================================================================================

static func _lots(d, seed: int, cx: int, cz: int, lm: String) -> void:
	var s := float(d.size)
	var lo := ROAD_HALF + WALK_W + LOT_PAD
	var hi := s - lo
	var mid := s * 0.5
	var lot_a := Rect2(lo + 0.2, lo + 0.2, mid - lo - 0.5, hi - lo - 0.4)
	var lot_b := Rect2(mid + 0.3, lo + 0.2, hi - mid - 0.5, hi - lo - 0.4)
	_make_lot(d, seed, cx, cz, lot_a, 0)
	if lm == "":
		_make_lot(d, seed, cx, cz, lot_b, 1)
	else:
		_place_landmark(d, lm, lot_b, seed, cx, cz)

static func _make_lot(d, seed: int, cx: int, cz: int, lot: Rect2, lot_i: int) -> void:
	var s := float(d.size)
	var h := Grid.hash_u32(seed, cx * 131 + lot_i, cz * 17 + 5, SALT_HOUSE)
	# 出生块第二块地强制留空，保证玩家落在草坪，客厅里不会刷出玩家。
	var origin_empty := cx == 0 and cz == 0 and lot_i == 1
	if origin_empty or (lot_i == 1 and (h % 100) < 12):
		d.features.append({
			"type": "dead_tree",
			"pos": Vector3(lot.get_center().x, 0.0, lot.get_center().y + 1.0),
			"seed": h & 0xFFFF,
			"h": 3.0 + float((h >> 8) & 7) * 0.24,
		})
		d.features.append({
			"type": "yard_deco", "kind": 1, "seed": h & 0xFFFF,
			"pos": Vector3(lot.get_center().x + 2.4, 0.0, lot.get_center().y - 2.0),
		})
		return

	var w := 7.6 + float((h >> 4) & 7) * 0.30
	var hd := 6.4 + float((h >> 8) & 3) * 0.32
	var garage := ((h >> 12) & 7) < 5
	var front := int((h >> 15) & 1)
	var style := int((h >> 16) & 3)
	var lit := ((h >> 18) % 100) < 30
	var empty := ((h >> 24) % 100) < (8 if lot_i == 0 else 16)
	if empty:
		lit = false
	var main_u := GARAGE_W if garage else 0.0
	var total := w + main_u
	var jitter := (Grid.hash01(seed, cx * 13 + lot_i, cz * 29, SALT_HOUSE + 2) - 0.5) * 0.7
	var x0 := clampf(lot.get_center().x - total * 0.5 + jitter,
		lot.position.x + 0.45, lot.position.x + lot.size.x - 0.45 - total)
	var yard := 3.2 + Grid.hash01(seed, cx * 23 + lot_i, cz * 31, SALT_HOUSE + 3) * 0.7
	var lo := ROAD_HALF + WALK_W + LOT_PAD
	var hi := s - lo
	var z0 := lo + yard
	if front == 1:
		z0 = hi - yard - hd
	if z0 + hd > hi - 1.2:
		z0 = hi - 1.2 - hd
	if z0 < lo + 1.0:
		z0 = lo + 1.0

	var door_u := main_u + w * (0.24 + Grid.hash01(seed, cx * 7 + lot_i, cz * 11, SALT_HOUSE + 4) * 0.44)
	var cut_x := main_u + w * (0.46 + Grid.hash01(seed, cx * 17 + lot_i, cz * 19, SALT_HOUSE + 5) * 0.12)
	var cut_z := -1.0
	if style % 2 == 1:
		cut_z = hd * (0.44 + Grid.hash01(seed, cx * 29 + lot_i, cz * 37, SALT_HOUSE + 6) * 0.14)
	var door_z := hd * (0.30 + Grid.hash01(seed, cx * 41 + lot_i, cz * 43, SALT_HOUSE + 7) * 0.40)
	var door_x := main_u + w * (0.26 + Grid.hash01(seed, cx * 47 + lot_i, cz * 53, SALT_HOUSE + 8) * 0.48)

	d.features.append({
		"type": "house",
		"pos": Vector3(x0, 0.0, z0),
		"w": w, "d": hd, "h": HOUSE_H,
		"front": front, "style": style,
		"garage": 1 if garage else 0,
		"lit": 1 if lit else 0,
		"empty": 1 if empty else 0,
		"door_u": door_u, "cut_x": cut_x, "cut_z": cut_z,
		"door_z": door_z, "door_x": door_x,
		"seed": h & 0xFFFF,
	})

	if lit:
		_house_lights(d, x0, z0, w, hd, front, main_u, h)

	_add_yard(d, seed, cx, cz, lot_i, x0, z0, w, hd, total, main_u,
		front, garage, yard, lo, hi, h, empty)

static func _house_lights(d, x0: float, z0: float, w: float, hd: float,
		front: int, main_u: float, h: int) -> void:
	var win_x := x0 + main_u + w * 0.60
	var z_in := z0 + 0.55 if front == 0 else z0 + hd - 0.55
	var z_out := z_in - 0.95 if front == 0 else z_in + 0.95
	# 室内一盏暖光，窗外一盏更弱的溢光。两盏都只有 4 米左右的池子，
	# 不会把整条街照亮。
	d.lights.append({
		"pos": Vector3(win_x, 1.92, z_in),
		"energy": 0.78, "range": 4.2, "color": 0,
		"flicker": ((h >> 27) & 3) == 0,
	})
	d.lights.append({
		"pos": Vector3(win_x, 1.72, z_out),
		"energy": 0.62, "range": 4.6, "color": 0, "flicker": false,
	})

static func _add_yard(d, seed: int, cx: int, cz: int, lot_i: int,
		x0: float, z0: float, w: float, hd: float, total: float, main_u: float,
		front: int, garage: bool, _yard: float, lo: float, hi: float, h: int,
		empty: bool) -> void:
	var flip := PI if front == 1 else 0.0
	var door_u := main_u + w * (0.24 + Grid.hash01(seed, cx * 7 + lot_i, cz * 11, SALT_HOUSE + 4) * 0.44)
	var front_z := lo + 0.36 if front == 0 else hi - 0.36
	var back_z := z0 + hd + 3.0 if front == 0 else z0 - 3.0
	var door_x := x0 + door_u

	# 邮箱立在院门外的草带上，收信口朝向街道。
	var mb_z := front_z - 1.15 if front == 0 else front_z + 1.15
	_prop(d, "l9_mailbox", Vector3(door_x + 0.62, 0.0, mb_z), flip + PI * 0.5, false)

	# 垃圾桶贴房屋侧墙，避开正面。
	var side := (h >> 11) & 1
	var trash_x := x0 - 0.55 if side == 0 else x0 + total + 0.55
	trash_x = clampf(trash_x, 5.8, float(d.size) - 5.8)
	var trash_z := z0 + (1.1 if front == 0 else hd - 1.1)
	_prop(d, "l9_trash", Vector3(trash_x, 0.0, trash_z), 0.0, false)

	# 院门落在围栏缺口边缘，门扇朝院内敞开 90°，不挡步道。
	_prop(d, "l9_gate", Vector3(door_x - 0.84, 0.0, front_z), PI * 0.5, false)

	# 水龙头在房屋另一侧，电箱在后墙。第二块地偶尔省略，
	# 保证交互密度够用，又不让每块都堆十件固定件。
	if lot_i == 0 or ((h >> 30) & 1) == 0:
		var tap_x := x0 - 0.34
		if tap_x < 5.8:
			tap_x = x0 + total + 0.34
		var tap_z := z0 + hd * 0.55
		_prop(d, "l9_tap", Vector3(tap_x, 0.0, tap_z), 0.0, false)
	if lot_i == 0 or ((h >> 31) & 1) == 0:
		var breaker_z := z0 + hd + 0.20 if front == 0 else z0 - 0.20
		_prop(d, "l9_breaker", Vector3(x0 + main_u + w * 0.78, 0.0, breaker_z), flip, false)

	# 车道：有车库时对准车库门。
	if garage:
		var dz0 := lo + 0.2 if front == 0 else hi - 0.2
		var dz1 := z0 if front == 0 else z0 + hd
		d.features.append({
			"type": "driveway", "x": x0 + GARAGE_W * 0.5,
			"z0": minf(dz0, dz1), "z1": maxf(dz0, dz1), "w": 2.60,
		})
		if not empty and ((h >> 13) % 100) < 45:
			var car_z := z0 - 1.9 if front == 0 else z0 + hd + 1.9
			_prop(d, "l9_car", Vector3(x0 + GARAGE_W * 0.5, 0.05, car_z), flip, true)

	# 步道从院门通到前门。
	var wz0 := front_z if front == 0 else z0 + hd
	var wz1 := z0 if front == 0 else front_z
	d.features.append({
		"type": "walk_path", "x": door_x,
		"z0": minf(wz0, wz1), "z1": maxf(wz0, wz1), "w": 1.0,
	})

	# 前院围栏，院门位置留 1.84 m 缺口；有车库时车道再留一个缺口。
	if garage:
		_fence_seg(d, seed, cx, cz, lot_i * 8, x0 - 1.6, x0 + 0.15, front_z)
		_fence_seg(d, seed, cx, cz, lot_i * 8 + 1, x0 + GARAGE_W - 0.15,
			door_x - 0.92, front_z)
	else:
		_fence_seg(d, seed, cx, cz, lot_i * 8, x0 - 1.6, door_x - 0.92, front_z)
	_fence_seg(d, seed, cx, cz, lot_i * 8 + 2, door_x + 0.92,
		x0 + total + 1.6, front_z)
	# 后院一道矮围栏，从两侧绕过去，不封死院子。
	_fence_seg(d, seed, cx, cz, lot_i * 8 + 3, x0 - 1.2, x0 + total + 1.2, back_z)

	# 后院的枯树与户外桌。
	if ((h >> 19) % 100) < 52:
		var ty := back_z - 1.5 if front == 0 else back_z + 1.5
		d.features.append({
			"type": "dead_tree",
			"pos": Vector3(x0 + total * 0.78, 0.0, ty),
			"seed": (h >> 3) & 0xFFFF,
			"h": 3.1 + float((h >> 26) & 7) * 0.24,
		})
	if ((h >> 22) % 100) < 42:
		var dy := back_z - 2.2 if front == 0 else back_z + 2.2
		d.features.append({
			"type": "yard_deco", "kind": int((h >> 5) & 1), "seed": h & 0xFFFF,
			"pos": Vector3(x0 + total * 0.32, 0.0, dy),
		})

static func _fence_seg(d, seed: int, cx: int, cz: int, idx: int,
		x0: float, x1: float, z: float) -> void:
	var a := clampf(minf(x0, x1), 5.45, float(d.size) - 5.45)
	var b := clampf(maxf(x0, x1), 5.45, float(d.size) - 5.45)
	if b - a < 0.7:
		return
	d.features.append({
		"type": "fence", "x0": a, "x1": b, "z": z,
		"seed": Grid.hash_u32(seed, cx + idx, cz, SALT_PROP) & 0xFFFF,
	})

# =====================================================================================
# 地标：嵌在一起的房子 / 游乐场 / 电线 / 机场路牌
# =====================================================================================

static func _landmark_kind(seed: int, cx: int, cz: int) -> String:
	var rx := Grid.floor_div(cx, REGION_CHUNKS)
	var rz := Grid.floor_div(cz, REGION_CHUNKS)
	var h := Grid.hash_u32(seed, rx, rz, SALT_LANDMARK)
	if (h % 100) >= 45:
		return ""
	if cx - rx * REGION_CHUNKS != int((h >> 8) % REGION_CHUNKS):
		return ""
	if cz - rz * REGION_CHUNKS != int((h >> 12) % REGION_CHUNKS):
		return ""
	var kinds := ["clipped_house", "playground", "powerline", "airport_sign"]
	return str(kinds[int((h >> 17) % 4)])

static func _place_landmark(d, kind: String, lot: Rect2, seed: int, cx: int, cz: int) -> void:
	var c := lot.get_center()
	var h := Grid.hash_u32(seed, cx, cz, SALT_LANDMARK + 7)
	match kind:
		"clipped_house":
			# 原页：走得够远会看到两栋房子诡异地互相嵌在一起。
			for k in range(2):
				var w := 7.8
				var hd := 6.4
				var off := Vector2(0.0, 0.0) if k == 0 else Vector2(1.7, 2.2)
				var x0: float = c.x - w * 0.5 + off.x
				var z0: float = c.y - hd * 0.5 + off.y
				var front := int((h >> (k * 5)) & 1)
				d.features.append({
					"type": "house", "pos": Vector3(x0, 0.0, z0),
					"w": w, "d": hd, "h": HOUSE_H,
					"front": front, "style": (int((h >> 3) & 3) + k) % 4,
					"garage": 0, "lit": 1 if k == 1 and ((h >> 9) & 1) == 1 else 0,
					"empty": 1, "door_u": w * 0.42, "cut_x": w * 0.54,
					"cut_z": hd * 0.5, "door_z": hd * 0.36, "door_x": w * 0.4,
					"seed": (h >> (k * 7)) & 0xFFFF,
				})
			_prop(d, "l9_mailbox", Vector3(c.x - 2.0, 0.0, c.y - 5.0), 0.0, false)
			_prop(d, "l9_mailbox", Vector3(c.x + 1.1, 0.0, c.y - 2.8), 0.0, false)
		"playground":
			d.features.append({
				"type": "playground", "pos": Vector3(c.x, 0.0, c.y),
				"seed": h & 0xFFFF, "yaw": 0.0,
			})
			d.features.append({
				"type": "playground_sign", "pos": Vector3(c.x + 5.0, 0.0, c.y + 4.2),
				"yaw": PI, "seed": h & 0xFFFF,
			})
			d.lights.append({
				"pos": Vector3(c.x, 1.65, c.y),
				"energy": 1.0, "range": 5.2, "color": 0, "flicker": true,
			})
		"powerline":
			d.features.append({
				"type": "powerline", "pos": Vector3(c.x, 0.0, c.y),
				"z0": lot.position.y + 1.6, "z1": lot.position.y + lot.size.y - 1.6,
				"seed": h & 0xFFFF,
			})
			d.features.append({
				"type": "powerline_sign", "pos": Vector3(c.x + 1.4, 0.0, c.y + 4.0),
				"yaw": -PI * 0.5, "seed": h & 0xFFFF,
			})
		"airport_sign":
			d.features.append({
				"type": "airport_sign", "pos": Vector3(c.x, 0.0, c.y),
				"seed": h & 0xFFFF, "yaw": 0.0,
			})
			d.features.append({
				"type": "playground_sign", "pos": Vector3(c.x - 4.6, 0.0, c.y + 3.4),
				"yaw": PI, "seed": h & 0xFFFF,
			})

# =====================================================================================
# 补给
# =====================================================================================

static func _scatter(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var h := Grid.hash_u32(seed, cx * 41 + 3, cz * 43 + 7, SALT_LOOT)
	if (h % 100) >= 38:
		return
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	if keys.is_empty():
		return
	keys.sort()
	var total := 0.0
	for k in keys:
		total += maxf(0.0, float(loot[k]))
	if total <= 0.0:
		return
	var roll := Grid.hash01(seed, cx, cz, SALT_LOOT + 1) * total
	var id := str(keys[keys.size() - 1])
	for k in keys:
		roll -= maxf(0.0, float(loot[k]))
		if roll <= 0.0:
			id = str(k)
			break
	var s := float(d.size)
	var side := int((h >> 9) & 3)
	var along := Grid.hash01(seed, cx * 17, cz * 19, SALT_LOOT + 2)
	var off := ROAD_HALF + 0.25 + Grid.hash01(seed, cx, cz, SALT_LOOT + 3) * (WALK_W - 0.5)
	var p := _road_point(s, side, along, off)
	var cell: float = d.cell
	var cc := Vector2i(clampi(int(p.x / cell), 0, Grid.CHUNK_CELLS - 1),
		clampi(int(p.y / cell), 0, Grid.CHUNK_CELLS - 1))
	var center := Vector3((float(cc.x) + 0.5) * cell, 0.0, (float(cc.y) + 0.5) * cell)
	d.loot.append({
		"id": id, "cell": cc, "count": 1,
		"ox": int((p.x - center.x) * 1000.0),
		"oz": int((p.y - center.z) * 1000.0),
		"y": 0.14,
	})

static func _cell_at(p: Vector3, cell: float) -> Vector2i:
	return Vector2i(clampi(int(p.x / cell), 0, Grid.CHUNK_CELLS - 1),
		clampi(int(p.z / cell), 0, Grid.CHUNK_CELLS - 1))

static func _prop(d, id: String, p: Vector3, yaw: float, collide: bool) -> void:
	var steps := int(round(yaw / (TAU / 16.0))) & 15
	d.props.append({
		"id": id, "cell": _cell_at(p, d.cell), "pos": p,
		"yaw": steps, "collide": collide,
	})
