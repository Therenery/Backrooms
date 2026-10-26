extends RefCounted
## Level 33「无尽商场」分块生成器。
##
## 原页（https://backrooms-wiki.wikidot.com/level-33，2026-10-27 抓取并通读）：
##   · 一座空无一人的购物中心；店铺多挂现实里的大公司招牌，但货架空置；
##   · 有些店铺被闸门封死，「目前没有任何已知的开启方式」；
##   · 美食广场多半是空的，偶尔能遇到补满货的店铺；
##   · 实体：初入很少见 Hound / Duller / Death Rats / Skin-Stealer，
##     往里走几十英里后越来越常见，更深处还有 Smiler（暗处）；
##   · 走得越深商场越破败：积水上涨、灯管闪烁直到彻底不亮、霉斑、
##     杂草从地砖缝里长出来、金属锈蚀（Corrosion State 分段）；
##   · 入口：Level 11 的购物中心 / Level 22 上楼；出口：原路返回 Level 11，
##     或从「办公区通道」去 Level 45；
##   · 原页明确写「没有已知的前哨、基地或社区」。
##
## 空间骨架：一块 = 8 格 × 4.4 m = 35.2 m。中央两列（x=3..4）是永不封死的
## 中庭走廊，向所有邻块开口（南北边界门洞固定追加 3、4 两格）；
## 东西两翼是被隔墙切成 3×2 格的商铺隔间，每间朝走廊开店面。
## 走廊中段按块哈希二选一：中庭挑空（天窗井 + 停摆扶梯）或喷泉水池。
## 所有随机量走 Grid.hash_u32 / Grid.hash01，同种子同坐标逐字节一致。
##
## 与 L21 的区别：L21 是四门迷宫，这里是「走廊 + 店面」的双加载平面；
## 与 L11 的区别：L11 是露天街区，这里是封闭室内 + 假天窗。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Placer := preload("res://scripts/world/chunk/structure_placer.gd")

const N := Grid.CHUNK_CELLS

## 走廊占中央两列；店面开口高 2.9 m，之上是楣梁。
const SPINE_X0 := 3
const SPINE_X1 := 4

## 中庭挑空：走廊中央 2×2 格（8.8×8.8 m）无顶，天窗井顶在 SKY_H。
const ATRIUM_Z0 := 3

## 店面状态分布（原页：多数店铺空置或被封闭，偶尔有补满货的）。
const P_SHUTTER := 30      # 卷帘门封死
const P_NARROW := 24       # 只开一扇门的窄口
const P_FOOD := 34         # 美食广场隔间（补满货的店铺）
const P_ATRIUM := 62       # 中庭挑空占比，其余块放喷泉/假天窗
const P_ESCALATOR := 72    # 中庭里放停摆扶梯的概率
const P_FLAT_SKY := 34     # 无中庭块的假天窗（走廊天花嵌发光板）
const P_LOOT := 34         # 补给撒点概率（与 L9/L10/L11 一致）

const SALT_SHOP := 0x3C1F5A27
const SALT_ATRIUM := 0x5B9E2D41
const SALT_DECO := 0x6E27A9C3
const SALT_LIGHT := 0x2D8E4C61
const SALT_PROP := 0x7A2F4E63
const SALT_LOOT := 0x51A3C0DE
const SALT_EXIT := 0x2FA55A11
const SALT_ENTITY := 0x77A1C3E5

## 店面状态位（structure "storefront" 的 value）。
const SF_NEON := 2          # bit2-3：霓虹色 0 无 1 品红 2 青 3 琥珀
const SF_LIT := 4           # bit4：橱窗透出店内光
const SF_SIDE := 5          # bit5：窄口店开的是哪一格（0 北格 / 1 南格）

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var d = Data.new(cx, cz, seed, cell, float(def.get("wall_h", 3.4)))
	_open_all(d, seed, cx, cz)
	var ctx := {"atrium": false, "sky_v": 0}
	var shops := _shops(d, seed, cx, cz)
	ctx["shops"] = shops
	_atrium(d, seed, cx, cz, ctx)
	_lights(d, seed, cx, cz, ctx)
	_furniture(d, seed, cx, cz)
	_shop_dressing(d, seed, cx, cz, shops)
	_landmarks(d, def, seed, cx, cz, shops)
	_exit_doors(d, def, seed, cx, cz)
	_scatter(d, def, seed, cx, cz)
	_entity_mark(d, def, seed, cx, cz)
	return d

static func warmup_ids(_def: Dictionary) -> Array:
	# 走廊/店面/扶梯/喷泉/购物车全是程序化几何；glTF 只有陈设四件。
	# 补给与 M.E.G. 电脑由流式器统一预热，这里只列陈设模型
	#（prop_barrel 是 M.E.G. 前哨的码放物，前哨落进哪块不可预知，一并预热）。
	return ["prop_shelf_steel", "prop_crate_wood", "prop_box_cardboard",
		"prop_barrel"]

## 数据层：64 格全开。墙位只负责商铺隔间的分隔；敞口/卷帘店面在数据层
## 都连通（洪泛可达），卷帘门的物理阻挡交给固定件碰撞。
static func _open_all(d, seed: int, cx: int, cz: int) -> void:
	d.cell_open.fill(1)
	d.walls_h.fill(1)
	d.walls_v.fill(1)

	# 走廊内部不设墙：中列之间、两列各自的纵向全通，
	# 洪泛与门洞可达都以此为干道。
	for z in range(N):
		d.set_wall_v(SPINE_X1, z, false)
	for x in [SPINE_X0, SPINE_X1]:
		for z in range(1, N):
			d.set_wall_h(x, z, false)

	# 边界门洞：共享边用规范坐标，两侧块算出同一组。
	# 走廊跨块连续：南北边界在门洞基础上固定追加 3、4 两格，
	# 两侧块用同一对 (axis, ex, ez) 调用，追加结果必然一致。
	d.boundary_gates[Grid.SIDE_N] = _gates_ns(seed, cx, cz - 1)
	d.boundary_gates[Grid.SIDE_S] = _gates_ns(seed, cx, cz)
	d.boundary_gates[Grid.SIDE_E] = Grid.edge_gates(seed, 0, cx, cz)
	d.boundary_gates[Grid.SIDE_W] = Grid.edge_gates(seed, 0, cx - 1, cz)
	for g in (d.boundary_gates[Grid.SIDE_N] as PackedInt32Array):
		d.set_wall_h(g, 0, false)
	for g in (d.boundary_gates[Grid.SIDE_S] as PackedInt32Array):
		d.set_wall_h(g, N, false)
	for g in (d.boundary_gates[Grid.SIDE_E] as PackedInt32Array):
		d.set_wall_v(N, g, false)
	for g in (d.boundary_gates[Grid.SIDE_W] as PackedInt32Array):
		d.set_wall_v(0, g, false)
	d.spawn_cell = Vector2i(4, 4)

static func _gates_ns(seed: int, ex: int, ez: int) -> PackedInt32Array:
	var gates := Grid.edge_gates(seed, 1, ex, ez)
	for g in [SPINE_X0, SPINE_X1]:
		if not gates.has(g):
			gates.append(g)
	gates.sort()
	return gates

# =====================================================================================
# 商铺隔间：两翼各 4 间（3 格深 × 2 格宽），朝走廊开店面
# =====================================================================================

## 店面状态。kind：0 敞口 / 1 窄口 / 2 卷帘门。
## fx 是店面隔墙所在的 v 线（西翼 x=3，东翼 x=5）。
static func _shops(d, seed: int, cx: int, cz: int) -> Array:
	var out: Array = []
	for wing in range(2):
		var fx := SPINE_X0 if wing == 0 else SPINE_X1 + 1
		for bay in range(4):
			var z0 := bay * 2
			var h := Grid.hash_u32(seed, cx * 131 + wing * 7 + 3,
				cz * 173 + bay * 11 + 5, SALT_SHOP)
			var roll := int(h % 100)
			var kind := 0
			if roll < P_SHUTTER:
				kind = 2
			elif roll < P_SHUTTER + P_NARROW:
				kind = 1
			var v := kind
			var neon := int((h >> 8) % 4)
			if kind != 2 and int((h >> 12) % 100) < 55:
				v |= (neon + 1) << SF_NEON
			if kind != 2 and int((h >> 16) % 100) < 46:
				v |= 1 << SF_LIT
			# 数据层拆墙：敞口拆两格，窄口拆一格，卷帘门两格全拆。
			if kind == 0 or kind == 2:
				d.set_wall_v(fx, z0, false)
				d.set_wall_v(fx, z0 + 1, false)
			else:
				var side := int((h >> 20) & 1)
				v |= side << SF_SIDE
				d.set_wall_v(fx, z0 + side, false)
			# 隔间内部全通：进深三列之间的隔断与两行之间的横墙都打开，
			# 商铺是一整间 3×2 的房间；分间墙只留在相邻隔间之间。
			for k in range(2):
				var vx := fx - 1 - k if wing == 0 else fx + 1 + k
				d.set_wall_v(vx, z0, false)
				d.set_wall_v(vx, z0 + 1, false)
			for k in range(3):
				var cx2 := fx - 1 - k if wing == 0 else fx + k
				d.set_wall_h(cx2, z0 + 1, false)
			d.structures.append({"type": "storefront", "x": fx, "z": z0,
				"axis": wing, "value": v})
			out.append({"wing": wing, "fx": fx, "z0": z0, "kind": kind, "h": h})
	return out

# =====================================================================================
# 走廊中段：中庭挑空（天窗 + 停摆扶梯）或喷泉水池 / 假天窗
# =====================================================================================

static func _atrium(d, seed: int, cx: int, cz: int, ctx: Dictionary) -> void:
	var has_atrium := (cx == 0 and cz == 0) \
		or int(Grid.hash_u32(seed, cx, cz, SALT_ATRIUM) % 100) < P_ATRIUM
	ctx["atrium"] = has_atrium
	if has_atrium:
		# 天窗井：2×2 格无顶，流式器据此跳过该区域的天花板并立井壁。
		var v := int(Grid.hash_u32(seed, cx * 17 + 1, cz * 19 + 3, SALT_ATRIUM + 1))
		ctx["sky_v"] = v
		d.structures.append({"type": "skylight", "x": SPINE_X0, "z": ATRIUM_Z0,
			"axis": 0, "value": v})
		if int(v % 100) < P_ESCALATOR:
			d.structures.append({"type": "escalator", "x": SPINE_X0,
				"z": ATRIUM_Z0, "axis": 0,
				"value": int(Grid.hash_u32(seed, cx, cz, SALT_ATRIUM + 2) & 0xFFFF)})
		return
	if int(Grid.hash_u32(seed, cx, cz, SALT_ATRIUM + 3) % 100) < P_FLAT_SKY:
		# 假天窗：走廊天花嵌一块发光板。商场里没有太阳，
		# 这块「天光」永远均匀地亮着——原页的灯管也有同样的品质。
		var cz2 := 1 + int(Grid.hash_u32(seed, cx, cz, SALT_ATRIUM + 4) % 2) * 4
		d.structures.append({"type": "skylight_flat", "x": SPINE_X0,
			"z": cz2, "axis": 0, "value": 0})
	else:
		# 喷泉水池：走廊正中，固定件自带碰撞。
		_prop(d, "l33_fountain",
			Vector3(float(SPINE_X0 + 1) * d.cell, 0.0,
				(float(ATRIUM_Z0) + 1.0) * d.cell), 0.0, true)

# =====================================================================================
# 灯光：走廊 4 盏长条荧光灯 + 敞口店面各 1 盏 + 中庭天光 1 盏
# =====================================================================================

static func _lights(d, seed: int, cx: int, cz: int, ctx: Dictionary) -> void:
	# 灯越走越暗（原页 Corrosion State：灯管闪烁直到彻底不亮）。
	# 死区概率随块距单调上升，封顶 55%，仍然是纯哈希。
	var dist := float(absi(cx) + absi(cz))
	var dead_p := clampf(0.10 + dist * 0.004, 0.10, 0.55)
	var dead := int(Grid.hash_u32(seed, cx, cz, SALT_LIGHT) % 1000) \
		< int(dead_p * 1000.0)

	var spots := [[SPINE_X1, 0], [SPINE_X0, 2], [SPINE_X1, 5], [SPINE_X0, 7]]
	var flip := int(Grid.hash_u32(seed, cx * 7 + 1, cz * 5 + 2, SALT_LIGHT + 1) & 1)
	for i in range(spots.size()):
		var sx: int = spots[i][0]
		if (i & 1) == flip:
			sx = SPINE_X0 + SPINE_X1 - sx
		if dead:
			# 死灯区：一半彻底熄灭，一半只剩残光且狂闪。
			if int(Grid.hash_u32(seed, cx * 31 + i, cz * 37, SALT_LIGHT + 2) & 1) == 0:
				continue
			d.lights.append({"cell": Vector2i(sx, int(spots[i][1])),
				"energy": 0.35, "range": 6.5, "color": 0, "flicker": true})
			continue
		d.lights.append({"cell": Vector2i(sx, int(spots[i][1])),
			"energy": 2.9, "range": 10.0, "color": 0,
			"flicker": int(Grid.hash_u32(seed, cx * 41 + i, cz * 43,
				SALT_LIGHT + 3) % 100) < 18})

	# 敞口店面：店内置一盏暗灯，光池只落在店内。
	var shops: Array = ctx["shops"]
	for s in shops:
		if int(s["kind"]) != 0:
			continue
		var h: int = int(s["h"])
		d.lights.append({"cell": Vector2i(int(s["fx"]) + (-1 if int(s["wing"]) == 0 else 1),
			int(s["z0"]) + int((h >> 6) & 1)),
			"energy": 1.35, "range": 6.0, "color": 0,
			"flicker": dead and int(h % 100) < 40})

	# 中庭天光：从假天窗漏下来的均匀白光。能量给大、位置抬高，
	# 让整个挑空区域像被「天光」浇下来，而不是一盏点灯。
	if bool(ctx["atrium"]):
		d.lights.append({"cell": Vector2i(SPINE_X1, ATRIUM_Z0),
			"pos": Vector3(float(SPINE_X0 + 1) * d.cell, 5.4,
				(float(ATRIUM_Z0) + 1.0) * d.cell),
			"energy": 4.6, "range": 15.0, "color": 0, "flicker": false})

# =====================================================================================
# 走廊陈设：立柱 / 花池 / 长椅 / 导览牌 / 购物车 / 垃圾桶
# =====================================================================================

static func _furniture(d, seed: int, cx: int, cz: int) -> void:
	# 结构柱：走廊两列各一根，行位 1 与 6，避开灯位行（0/2/5/7）与
	# 中庭区（3..4 行），也避开长椅行（2 或 7）。
	var flip := int(Grid.hash_u32(seed, cx * 13 + 2, cz * 11 + 4, SALT_DECO) & 1)
	for i in range(2):
		var zr := 1 if i == 0 else 6
		var sx := SPINE_X0 if (i == 0) == (flip == 0) else SPINE_X1
		d.structures.append({"type": "pillar", "x": sx, "z": zr, "axis": 0, "value": 0})

	# 花池：贴店面隔墙的墙垛（行 2 与 6 的分隔墙线），不堵门洞。
	var pseed := Grid.hash_u32(seed, cx * 23 + 3, cz * 29 + 1, SALT_DECO + 1)
	for i in range(2):
		var pz := 2 if i == 0 else 6
		var px := SPINE_X0 if ((int(pseed >> i) & 1) == 0) else SPINE_X1
		d.structures.append({"type": "planter", "x": px, "z": pz,
			"axis": 0, "value": int((pseed >> (4 + i * 4)) & 0xF)})

	# 长椅：一对背靠背摆在行 2 或 7；垃圾桶贴在其旁。
	var bseed := Grid.hash_u32(seed, cx * 31 + 5, cz * 37 + 7, SALT_DECO + 2)
	var bz := 2 if int(bseed & 1) == 0 else 7
	d.structures.append({"type": "bench", "x": SPINE_X0, "z": bz, "axis": 1,
		"value": int((bseed >> 8) & 1)})
	d.structures.append({"type": "bench", "x": SPINE_X1, "z": bz, "axis": 1,
		"value": 1 - int((bseed >> 8) & 1)})
	_prop(d, "l33_bin",
		Vector3(float(SPINE_X0 + 1) * d.cell - 0.8, 0.0,
			(float(bz) + 0.5) * d.cell + 1.65), 0.0, false)

	# 导览牌：立在中庭/喷泉北侧的走廊正中。
	_prop(d, "l33_dirsign",
		Vector3(float(SPINE_X0 + 1) * d.cell, 0.0, float(ATRIUM_Z0) * d.cell - 1.15),
		0.0, false)

	# 购物车：60% 一辆、25% 再加一辆，贴走廊两侧的墙根散放。
	var cseed := Grid.hash_u32(seed, cx * 41 + 7, cz * 43 + 9, SALT_PROP)
	var carts := 0
	if int(cseed % 100) < 60:
		carts = 1
	if int((cseed >> 8) % 100) < 25:
		carts = 2
	for i in range(carts):
		var lane := SPINE_X0 if ((int(cseed >> (12 + i)) & 1) == 0) else SPINE_X1
		var zr3: int = [0, 2, 5, 7][int((cseed >> (16 + i * 3)) % 4)]
		var ox := 0.35 if lane == SPINE_X0 else 0.65
		_prop(d, "l33_cart",
			Vector3((float(lane) + ox) * d.cell, 0.0, (float(zr3) + 0.5) * d.cell),
			0.0, false)

# =====================================================================================
# 店内陈设：敞口店放货架/纸箱，美食隔间放柜台
# =====================================================================================

static func _shop_dressing(d, seed: int, cx: int, cz: int, shops: Array) -> void:
	var fseed := Grid.hash_u32(seed, cx * 53 + 2, cz * 59 + 4, SALT_SHOP + 1)
	var food_idx := int(fseed & 1) * 4 + int(fseed >> 4) % 4
	var is_food_chunk := int(Grid.hash_u32(seed, cx, cz, SALT_SHOP + 3) % 100) < P_FOOD
	var shelves := 0
	for k in range(shops.size()):
		var s: Dictionary = shops[k]
		var kind := int(s["kind"])
		if kind == 2:
			# 卷帘门：每扇开口格一扇，挡在店面线上，带碰撞。
			var wx: float = float(int(s["fx"])) * d.cell + (0.10 if int(s["wing"]) == 0 else -0.10)
			for dz in range(2):
				_prop(d, "l33_shutter",
					Vector3(wx, 0.0, (float(int(s["z0"]) + dz) + 0.5) * d.cell),
					0.0, true)
			continue
		if kind == 1:
			# 窄口店：一只纸箱。
			_prop(d, "prop_box_cardboard", _bay_point(d, s, 1.2, seed, cx, cz, k), 0.0, false)
			continue
		# 敞口店：货架（最多两间）+ 纸箱；美食隔间换柜台加圆桌。
		if k == food_idx and is_food_chunk:
			var pc := _bay_point(d, s, 2.35, seed, cx, cz, k)
			_prop(d, "l33_counter", pc, PI if int(s["wing"]) == 0 else 0.0, true)
			var ix := int(s["fx"]) + (-1 if int(s["wing"]) == 0 else 1)
			d.structures.append({"type": "table", "x": ix,
				"z": int(s["z0"]), "axis": 0, "value": 0})
			d.structures.append({"type": "table", "x": ix,
				"z": int(s["z0"]) + 1, "axis": 0, "value": 1})
			continue
		if shelves < 2:
			_prop(d, "l33_shelf", _bay_point(d, s, 2.35, seed, cx, cz, k),
				PI if int(s["wing"]) == 0 else 0.0, true)
			shelves += 1
		if int(Grid.hash_u32(seed, cx * 71 + k, cz * 73 + 3, SALT_SHOP + 4) % 100) < 46:
			_prop(d, "prop_crate_wood", _bay_point(d, s, 1.3, seed, cx, cz, k + 7), 0.0, false)

## 隔间内的点。u 以格为单位：0 贴店面，往翼内走为正。
static func _bay_point(d, s: Dictionary, u: float, seed: int, cx: int, cz: int, k: int) -> Vector3:
	var wing := int(s["wing"])
	var fx := int(s["fx"])
	var x := float(fx) + (u if wing == 1 else -u)
	var zc := float(int(s["z0"])) + 0.35 + 1.3 * Grid.hash01(seed, cx * 7 + k,
		cz * 9 + k, SALT_SHOP + 5)
	return Vector3(x * d.cell, 0.0, zc * d.cell)

# =====================================================================================
# 地标（M.E.G. 前哨）与出口门
# =====================================================================================

static func _landmarks(d, def: Dictionary, seed: int, cx: int, cz: int, shops: Array) -> void:
	for lm in Placer.landmarks_in_chunk(def, seed, cx, cz):
		if str(lm.get("type", "")) != "meg_outpost":
			continue
		# 前哨占用一间敞口店；没有敞口店就放弃（不放悬空前哨）。
		var pick := -1
		for k in range(shops.size()):
			if int(shops[k]["kind"]) == 0:
				pick = k
				break
		if pick < 0:
			return
		var s: Dictionary = shops[pick]
		var c := Vector2i(int(s["fx"]) + (-1 if int(s["wing"]) == 0 else 1),
			int(s["z0"]))
		d.landmarks.append({"type": "meg_outpost", "cell": c,
			"region": lm.get("region", Vector2i.ZERO)})
		d.crafting = true
		d.crafting_cell = c
		var pc := _bay_point(d, s, 2.35, seed, cx, cz, 31)
		_prop(d, "prop_crate_wood", Vector3(pc.x + 0.9, 0.0, pc.z), 0.0, false)
		_prop(d, "prop_barrel", Vector3(pc.x - 0.9, 0.0, pc.z + 0.6), 0.0, false)
		return

## 原页出口：原路返回 Level 11（玻璃门）。挂在本块渲染的店面隔墙上。
static func _exit_doors(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	for e in def.get("exits", []):
		if str(e.get("kind", "")) != "door":
			continue
		if Grid.hash01(seed, cx * 3 + 1, cz * 5 + 2, SALT_EXIT) >= 0.10 * float(e.get("chance", 1.0)):
			continue
		for t in range(12):
			var z := int(Grid.hash_u32(seed, cx * 91 + t, cz * 97 + t * 3, SALT_EXIT + 1) % N)
			# 走廊西隔墙（x=3 线）仍在的格，墙面归本块渲染。
			if d.has_wall_v(SPINE_X0, z) and d.door_v(SPINE_X0, z) == 0:
				d.landmarks.append({
					"type": "exit_door:%s:%s" % [str(e.get("to", "L11")), str(e.get("style", "glass"))],
					"cell": Vector2i(SPINE_X0, z), "region": Vector2i.ZERO,
				})
				return

# =====================================================================================
# 补给与实体标记
# =====================================================================================

static func _scatter(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var h := Grid.hash_u32(seed, cx * 41 + 3, cz * 43 + 7, SALT_LOOT)
	if int(h % 100) >= P_LOOT:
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
	# 撒在走廊地砖上：空置商场里捡到东西，比翻卷帘门后面更贴原页。
	var lx: float = (float(SPINE_X0) + 0.4 + Grid.hash01(seed, cx * 17, cz * 19, SALT_LOOT + 2) * 1.2) * d.cell
	var lz := Grid.hash01(seed, cx * 23, cz * 29, SALT_LOOT + 3) * float(d.size)
	var cc := Vector2i(clampi(int(lx / d.cell), 0, N - 1), clampi(int(lz / d.cell), 0, N - 1))
	var center := Vector3((float(cc.x) + 0.5) * d.cell, 0.0, (float(cc.y) + 0.5) * d.cell)
	d.loot.append({
		"id": id, "cell": cc, "count": 1,
		"ox": int((lx - center.x) * 1000.0),
		"oz": int((lz - center.z) * 1000.0),
		"y": 0.14,
	})

static func _entity_mark(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	if cx == 0 and cz == 0:
		return
	if Grid.hash01(seed, cx * 7 + 4, cz * 9 + 6, SALT_ENTITY) >= 0.0015:
		return
	var choices: Array = []
	var weights: Array = []
	for e in def.get("entities", []):
		var kind := str(e.get("kind", ""))
		var ch := maxf(0.0, float(e.get("chance", 0.0)))
		if kind != "" and ch > 0.0:
			choices.append(kind)
			weights.append(ch)
	if choices.is_empty():
		return
	var total := 0.0
	for w in weights:
		total += float(w)
	var roll := Grid.hash01(seed, cx, cz, SALT_ENTITY + 1) * total
	var kind2 := str(choices[choices.size() - 1])
	for i in range(choices.size()):
		roll -= float(weights[i])
		if roll <= 0.0:
			kind2 = str(choices[i])
			break
	d.entity = true
	d.entity_kind = kind2
	d.entity_cell = Vector2i(SPINE_X1, (int(Grid.hash_u32(seed, cx, cz,
		SALT_ENTITY + 2) % 4)) * 2 + 1)

# =====================================================================================
# 道具落格
# =====================================================================================

static func _prop(d, id: String, p: Vector3, yaw: float, collide := false) -> void:
	var steps := int(round(yaw / (TAU / 16.0))) & 15
	var cc := Vector2i(clampi(int(p.x / d.cell), 0, N - 1),
		clampi(int(p.z / d.cell), 0, N - 1))
	d.props.append({
		"id": id, "cell": cc, "pos": p,
		"yaw": steps, "collide": collide,
	})
