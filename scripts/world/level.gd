extends Node3D
## 关卡：生成几何 / 灯光 / 出口与通道 / 基地 / 实体 / 切出点 / 战利品 / 行进式出口。
## 按 levels_db 的定义忠实于 Wiki：Wiki 说有的才出现。

const EntityScene := preload("res://scripts/entities/entity.gd")
const NoclipScript := preload("res://scripts/world/noclip.gd")
const BathRoomScript := preload("res://scripts/world/bath_room.gd")
# 掉落物：用 preload 常量而不是全局类名 Pickups。
# 原因：class_name 只在编辑器/正常启动时注册，在某些运行方式（比如 --script 工具）
# 下解析不到，Pickups.spawn(...) 这种静态调用会直接报"函数不存在"，
# 结果就是掉落物一个都刷不出来。preload 不依赖类名注册，任何情况下都能用。
const PickupsScript := preload("res://scripts/world/pickups.gd")
# 内部类的类型引用也要走常量（局部变量不能当类型用）
const PickupClass := preload("res://scripts/world/pickup.gd")
# 外部 CC0 模型库（preload，不依赖全局类名注册）
const ModelsDB := preload("res://scripts/world/models.gd")
const DetailBuilder := preload("res://scripts/world/detail_builder.gd")
# 模型批处理：同一模型摆几十次时合并成 MultiMesh，省 draw call
const PropBatch := preload("res://scripts/world/prop_batch.gd")

var def := {}
var rng := RandomNumberGenerator.new()
var grid := []            # [i][j] 是否可走
var W := 0
var H := 0
var cell := 4.0
var wall_h := 2.8
var builder := "maze"

var walk_pts: Array = []
var light_pts: Array = []
var flickers: Array = []
var safe_pts: Array = []     # Level ! 灯下安全点
var water_cells: Array = []  # 浅水洄区
var _tar_pits: Array = []     # L8 焦油坑（Hands of Tar）
var _in_tar_notified := false
var _l6_halluc_timer := 0.0   # L6 听觉幻觉计时
var _l6_halluc_interval := 75.0
var _l5_halluc_timer := 0.0   # L5 酒店幻觉计时
var _l5_halluc_interval := 35.0
var spawn_cell := Vector3.ZERO
var player_spawn := Vector3.ZERO
var main_axis := Vector3.RIGHT

var entities: Array = []
var entity_timer := 4.0
var loot_timer := 6.0
var tear_timer := 8.0
var loot_uid := 1
var net_timer := 0.0
var tear_uid := 1
var _scatter_pending := false
var _catch_floor_added := false

var base_rooms: Array = []
var noclip_mgr
var travel_done := false
var travel_progress := 0.0
var travel_last_pos := Vector3.INF

var day_timer := 0.0
var is_night := false
var horde_cd := 0.0
var hole_cd := 20.0
var hub_hole: Node3D = null

var env_node: WorldEnvironment
var env: Environment

var cell_walls := {}  # "i,j,dir" -> true 有墙

signal tear_spawned(pos, normal, target, life, surface)

func setup(def_in: Dictionary, seed_in: int) -> void:
	def = def_in
	add_to_group("level")
	rng.seed = seed_in + hash(str(def.get("id", "")))
	W = int(def.get("size", [20, 20])[0])
	H = int(def.get("size", [20, 20])[1])
	cell = float(def.get("cell", 4.0))
	wall_h = float(def.get("wall_h", 2.8))
	builder = str(def.get("builder", "maze"))
	# 拼贴副本：只造几何。环境、灯光、道具、出口都由"本体"那份负责，
	# 否则 25 块各来一套灯和道具，性能和内存都受不了，光也会叠到过曝。
	# 用 meta 传标记（不能用 get("_is_tile")：没有这个属性时 get 会直接报错）。
	var tiled := bool(get_meta("is_tile", false))

	# 副本不建环境（25 份 WorldEnvironment 会互相打架、也浪费）
	if not tiled:
		_make_env()
	match builder:
		"maze", "dark":
			_gen_maze()
		"water":
			if str(def.get("id", "")) == "L7":
				_gen_ocean()
			else:
				_gen_maze()
		"zenith":
			_gen_zenith()
		"snack":
			_gen_snack()
		"ballpit":
			_gen_ballpit()
		"house":
			_gen_house()
		"garage":
			_gen_parking()
		"office":
			_gen_office()
		"pipes":
			_gen_pipes()
		"hotel":
			_gen_hotel()
		"bathroom":
			_gen_bathroom()
		"station":
			_gen_station()
		"lightsout":
			_gen_lightsout()
		"cave":
			_gen_cave()
		"library":
			_gen_library()
		"playland":
			_gen_playland()
		"city", "suburb", "toon":
			_gen_city()
		"field":
			_gen_field()
		"mountain":
			_gen_mountain()
		"abstract":
			_gen_abstract()
		"fourdoors", "fourdors":
			_gen_fourdors()
		"corridor":
			_gen_corridor()
		"hub":
			_gen_hub()
		"fun":
			_gen_maze()
			_decorate_fun()
		"cruise":
			_gen_cruise()
		_:
			_gen_maze()

	set_meta("walk_points", walk_pts)
	set_meta("light_points", light_pts)
	set_meta("is_night", false)

	# 水
	if float(def.get("water_h", 0.0)) > 0.0:
		_make_water(float(def.get("water_h", 0.0)))

	# 拼贴副本到此为止：只要几何。后面这些都是"每层一份"的东西。
	if tiled:
		# 副本不参与游戏逻辑，也不该被当成当前层
		remove_from_group("level")
		set_meta("walk_points", [])
		# 副本里的灯够多了会过曝，砍掉一半
		player_spawn = spawn_cell + Vector3(0, 0.2, 0)
		return

	# 出入口与基地
	_place_exits()
	if base_rooms.is_empty() and not def.get("bases", []).is_empty():
		for b in def.get("bases", []):
			base_rooms.append({"base": b, "cell": _random_walk_far(10.0)})
	_place_bases()
	_place_props_special()
	_place_real_props()
	Geom.build_all_details(self, def, rng)

	# 切出点系统
	noclip_mgr = Node3D.new()
	noclip_mgr.set_script(NoclipScript)
	noclip_mgr.setup(self, def, rng)
	add_child(noclip_mgr)

	# Level 268「The Bath Room」：跨层现象——几乎任何层级都可能突然冒出那扇永远够不到的门
	var bath_mgr := Node3D.new()
	bath_mgr.set_script(BathRoomScript)
	bath_mgr.setup(self, def, rng)
	add_child(bath_mgr)
	if Net.connected:
		tear_spawned.connect(_on_tear_spawned)

	player_spawn = spawn_cell + Vector3(0, 0.2, 0)
	Game.entry_pos = player_spawn

	# 露天层级（L9 郊区 / L11 不夜城 / 麦田 / 卡通镇）**没有外墙**：
	# 生成器只管摆建筑，地图边缘是敞开的。补一层兜底地板接住下坠，
	# 再围一圈隐形碰撞墙，把玩家关在地图里。
	if builder in ["city", "suburb", "field", "toon"]:
		_add_catch_floor()
		_add_boundary_walls()

	# 开局补给不能在这里撒：setup() 时层级**还没进场景树**，
	# 而 pickups.gd 的 build() 要用 get_tree().create_timer()，会拿到 null。
	# 所以标记一下，等 _ready()（已进树）再撒。
	_scatter_pending = true

func _ready() -> void:
	# 无限延伸的层：先把本层几何隐藏掉、改为用"拼贴块"呈现
	if bool(def.get("infinite", false)):
		# _setup_infinite() 内部已经做了合成台和兜底地板
		_setup_infinite()
	else:
		# 出生点旁边一定要有合成台。之前合成台只在基地房间里才有，
		# 而 Level 0 没有基地 —— 结果新手层按 E 永远打不开合成表。
		_place_spawn_crafting_table()
		# 兜底地板：防止掉进虚空
		_add_catch_floor()
	# ↓ 下面这两件**所有层都要做**。
	#
	# 原来无限层在上面的分支里直接 `return` 掉了，于是 L0 永远收不到
	# 「挂墙道具」和「开局补给」—— 玩家一进 L0 一件物品都没有，
	# 没水没食物，加上理智/饥饿一起掉，体感就是"进去几秒就死"。
	# 挂墙道具要等进树后（get_world_3d 才有值）
	_place_wall_mounted()
	if _scatter_pending:
		_scatter_pending = false
		_scatter_initial_loot()

# ---------------- 无限延伸（区块拼贴）----------------
#
# 用户反馈：后室该像沙盒游戏那样**无限延伸**，走不到边界。
# 做法：本层只负责"造一块"几何，然后在玩家周围拼贴 (2R+1)^2 块副本，
# 每块都摆在它"应该在"的绝对格坐标上 —— 于是场景看起来无限连续。
#
# 关键实现细节：**本层自己当作第 (0,0) 块，固定在原点不动**，
# 其它块（含一块"本层的副本"用来顶替玩家所在格）作为子节点按相对偏移摆放。
# 这样不用去动父节点的 transform（那会连带影响所有子节点）。
const TILE_R := 2          # 2 => 5x5 = 25 块

var _tiles: Array = []
var _tile_w := 0.0
var _tile_h := 0.0
var _tile_last := Vector2i(1 << 30, 1 << 30)
var _tile_names := []

## 建立拼贴：本层保留为 (0,0)，其余 24 块是"只有几何"的副本
func _setup_infinite() -> void:
	_tile_w = W * cell
	_tile_h = H * cell
	# 本层自己的几何照常保留（它就是一块）
	for dx in range(-TILE_R, TILE_R + 1):
		for dz in range(-TILE_R, TILE_R + 1):
			if dx == 0 and dz == 0:
				continue
			var t := _make_tile(Vector2i(dx, dz))
			if t != null:
				_tiles.append(t)
	# 出生点仍在原点那块里
	_place_spawn_crafting_table()
	_realign_tiles(true)
	# 无限层不需要兜底地板（永远有地面），但保留一层以防万一
	_add_catch_floor()

## 造一块只有几何的副本
func _make_tile(off: Vector2i) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Tile_%d_%d" % [off.x, off.y]
	holder.set_meta("tile_off", off)
	add_child(holder)
	var tile := Node3D.new()
	tile.set_script(get_script())
	tile.set_meta("is_tile", true)      # 副本标记：跳过环境/灯光/道具/出口
	holder.add_child(tile)
	tile.setup(def, rng.seed)
	# 注意：副本块的灯在 _make_light() 里就不会创建（见那里的 is_tile 判断），
	# 不能事后 queue_free —— 灯还被 lights_all 引用着，闪烁循环会访问已释放对象。
	return holder

## 按玩家位置增量平移拼贴网格，让玩家始终待在原点那一块。
##
## 关键：不能"让玩家一直往前走"，否则他会走出 5×5 的拼贴范围。
## 所以当玩家越过半块时，把**所有块**反向平移一整块、同时把玩家也平移回来 ——
## 因为每块内容相同，这个操作在视觉上完全看不出来（沙盒游戏就是这么做的）。
var _pending_shift := Vector3.ZERO

func _realign_tiles(force := false) -> void:
	if _tiles.is_empty():
		return
	if force:
		for holder in _tiles:
			if is_instance_valid(holder):
				var off: Vector2i = holder.get_meta("tile_off", Vector2i.ZERO)
				(holder as Node3D).position = Vector3(
					float(off.x) * _tile_w, 0.0, float(off.y) * _tile_h)
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var pos: Vector3 = p.global_position
	var sx := 0.0
	var sz := 0.0
	if pos.x > _tile_w * 0.5:
		sx = -_tile_w
	elif pos.x < -_tile_w * 0.5:
		sx = _tile_w
	if pos.z > _tile_h * 0.5:
		sz = -_tile_h
	elif pos.z < -_tile_h * 0.5:
		sz = _tile_h
	if sx == 0.0 and sz == 0.0:
		return
	var shift := Vector3(sx, 0.0, sz)
	for holder in _tiles:
		if is_instance_valid(holder):
			(holder as Node3D).position += shift
	p.global_position = pos + shift

## 每帧检查要不要重新对位
func _process_infinite() -> void:
	_realign_tiles(false)

## 隐形兜底地板：铺满整个关卡的横向范围，放在正常地板下方一点。
## 外墙能挡走路，但 /tp、切出、飞行都可能把人送出边界；有了它，
## 即使出去了也只是站在看不见的地板上，不会无止境下坠。
func _add_catch_floor() -> void:
	if _catch_floor_added:
		return
	_catch_floor_added = true
	var tw := W * cell
	var th := H * cell
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	# 无限层要铺得更大（覆盖整个拼贴范围）
	var pad := 40.0 + (float(TILE_R) * 2.0 * maxf(tw, th) if not _tiles.is_empty() else 0.0)
	shape.size = Vector3(tw + pad, 0.5, th + pad)
	cs.shape = shape
	cs.position = Vector3(tw * 0.5, -2.5, th * 0.5)
	body.add_child(cs)
	add_child(body)

## 地图边缘一圈隐形碰撞墙：只有碰撞体，没有网格、贴图、阴影。
## 露天层级（郊区/不夜城/麦田/卡通镇）本来就没有外墙，玩家跑出地图边缘
## 会一路坠进虚空；兜底地板只保证"不会无限下落"，这一圈墙保证"根本出不去"。
func _add_boundary_walls() -> void:
	var tw := W * cell
	var th := H * cell
	var margin := 8.0       # 墙离地图边缘的距离（兜底地板够宽，接得住）
	var wall_hh := 40.0     # 足够高：走不上去，也翻不出去
	var thick := 0.6
	var specs := [
		[Vector3(-margin, wall_hh * 0.5, th * 0.5), Vector3(thick, wall_hh, th + margin * 2.0)],
		[Vector3(tw + margin, wall_hh * 0.5, th * 0.5), Vector3(thick, wall_hh, th + margin * 2.0)],
		[Vector3(tw * 0.5, wall_hh * 0.5, -margin), Vector3(tw + margin * 2.0, wall_hh, thick)],
		[Vector3(tw * 0.5, wall_hh * 0.5, th + margin), Vector3(tw + margin * 2.0, wall_hh, thick)],
	]
	for s in specs:
		var body := Geom.box_body(s[1])
		body.position = s[0]
		add_child(body)

## 在指定位置生成一个实体（/summon 用）
func summon_entity(kind: String, pos: Vector3) -> void:
	if EntityScene.get_def(kind).is_empty():
		return
	var e := EntityScene.new()
	e.setup(kind, def)
	e.position = pos
	add_child(e)

## 在出生点附近放一个合成台（找个离出生点 1.6 米以外的最近可走点）
func _place_spawn_crafting_table() -> void:
	var pos := player_spawn + Vector3(1.4, 0, 0)
	if not walk_pts.is_empty():
		var best: Vector3 = walk_pts[0]
		var bd := 1e9
		for wp: Vector3 in walk_pts:
			var d := wp.distance_to(player_spawn)
			if d > 1.4 and d < bd:
				bd = d
				best = wp
		if bd < 1e9:
			pos = best
	var ct := Props.crafting_table()
	ct.position = pos
	add_child(ct)

## 在可走点位上撒一批真实 CC0 模型（垃圾桶、纸箱、警示牌、灭火器……）。
## 没有下载模型时这个函数什么都不做，游戏照常跑。
func _place_real_props() -> void:
	if walk_pts.is_empty():
		return
	# 每种层型的道具配方：相对权重越大越多
	var recipe: Dictionary = {}
	var id := str(def.get("id", ""))
	var indoor := not (builder == "city" or builder == "suburb" or builder == "field")
	if indoor:
		recipe = {
			"trashcan": 2.0, "trashbag": 2.0, "box": 2.4,
			"prop_crate_wood": 0.7,
			"wet_floor_sign": 1.2, "extinguisher": 1.0,
		}
		if id in ["L4", "L11", "L1", "L33"]:
			recipe["desk"] = 2.0
			recipe["chair"] = 2.4
			recipe["shelf"] = 1.2
			recipe["cabinet"] = 1.0
			recipe["plant"] = 1.2
			recipe["plant2"] = 0.8
		if id in ["L1", "L4", "L11"]:
			recipe["payphone"] = 0.4
			recipe["desk_lamp"] = 0.8
		if id in ["L0", "L5"]:
			recipe["plant"] = 0.5
		if id in ["L2", "L3", "L8"]:
			recipe["pipes"] = 1.2
			recipe["utility_box"] = 0.8
			recipe["airduct"] = 0.8
		if id in ["L2", "L3", "L6", "L9"]:
			recipe["barrier"] = 0.6
		# 手工器具：随手丢在桌上地上的工具，"有人来过"的痕迹
		recipe["wrench"] = 0.5
		recipe["hammer"] = 0.4
		recipe["screwdriver"] = 0.5
		recipe["toolbox"] = 0.4
		recipe["ladder"] = 0.35
		recipe["tyre"] = 0.4
		recipe["wheel_rim"] = 0.3
		# 随身杂物（第二批素材）：文具、笔记本、胶带、打火机、胶靴、罐头、容器
		recipe["blend_stationery"] = 0.5
		recipe["blend_notebook"] = 0.4
		recipe["blend_tape"] = 0.4
		recipe["blend_lighter"] = 0.35
		recipe["blend_food"] = 0.45
		recipe["blend_container"] = 0.35
		recipe["blend_boots"] = 0.25
		recipe["blend_gasmask"] = 0.15
		# 线缆与电杆（工业层/室外）
		if id in ["L2", "L3", "L9", "L11"]:
			recipe["blend_poles"] = 0.5
			recipe["blend_cables"] = 0.6
			recipe["blend_pipes"] = 0.6
		# 植被与石头：给室外和洞穴层"自然感"
		if builder == "field" or builder == "cave" or builder == "suburb":
			recipe["blend_grass"] = 1.6
			recipe["blend_periwinkle"] = 0.8
			recipe["blend_boulder"] = 0.7
		if id in ["L1", "L4", "L5", "L11", "L268"]:
			recipe["notepads"] = 0.6
			recipe["torch"] = 0.4
			recipe["office_desk"] = 0.8
			recipe["bed_frame"] = 0.4
			recipe["pillows"] = 0.4
			recipe["football"] = 0.3
		# 用户提供的整套场景模型（比程序化房间/方块好得多的"大件"）
		if id in ["L1", "L4", "L11"]:
			recipe["user_office"] = 0.5        # 一整间办公室
		if id in ["L2", "L3", "L6", "garage"]:
			recipe["user_parking"] = 0.35      # 地下停车场
		if id in ["L5"]:
			recipe["user_hotelhall"] = 0.4     # 酒店大厅
		if id in ["L94"]:
			recipe["user_house94"] = 0.6       # Level 94 的房子
		# Neon 招牌：给有霓虹的层当点缀
		if id in ["L11", "L9", "L37", "LEX"]:
			recipe["user_neon"] = 0.5
	else:
		recipe = {"barrier": 2.0, "box": 1.0, "trashbag": 1.2, "traffic_cone": 1.6}
		# 室外层加车。注意 Kenney 是低模卡通风，只当远景点缀。
		if builder == "city" or builder == "suburb":
			recipe["car_sedan"] = 1.0
			recipe["car_van"] = 0.6
			recipe["car_taxi"] = 0.4
			recipe["car_truck"] = 0.4
			recipe["car_delivery"] = 0.3
			recipe["car_debris"] = 0.3
		if id in ["L9"]:
			recipe["car_police"] = 0.3
			recipe["car_ambulance"] = 0.2
		# 用户提供的真车模型（比 Kenney 的卡通车好得多），室外层用它当主车
		if builder == "city" or builder == "suburb" or builder == "field":
			recipe["user_car"] = 0.8

	# 只保留真的有模型的条目
	var usable := {}
	for k in recipe.keys():
		if float(recipe[k]) <= 0.0:
			continue
		if ModelsDB.has(str(k)):
			usable[k] = float(recipe[k])
	if usable.is_empty():
		return
	var total := 0.0
	for k in usable.keys():
		total += float(usable[k])
	# 数量控制在合理范围，小物件已由 MultiMesh 批处理托管
	var n := clampi(int(walk_pts.size() * 0.02), 4, 12)
	# 小杂物不配碰撞（会挡脚），只有大件才给盒碰撞
	var big := {
		"desk": true, "office_desk": true, "shelf": true, "cabinet": true,
		"ladder": true, "barrel": true,
		"user_office": true, "user_parking": true, "user_hotelhall": true,
		"user_house94": true, "user_car": true,
	}
	var pb = PropBatch.new()
	for _i in range(n):
		var pos: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if pos.distance_to(player_spawn) < 4.0:
			continue
		var roll := rng.randf() * total
		var pick := ""
		for k in usable.keys():
			roll -= float(usable[k])
			if roll <= 0.0:
				pick = str(k)
				break
		if pick == "":
			continue
		pb.add(pick, pos, rng.randf() * TAU, big.has(pick))
	pb.flush(self)
	_place_wall_mounted()

## 挂墙的东西：挂钟、挂画、壁灯、插座、监控、灭火器。
## 这些不能随便丢在地上——必须贴到一面墙上，朝向背离墙面。
## 注意：必须在层级**已进场景树**之后调用，否则 get_world_3d() 是 null，射线会炸。
func _place_wall_mounted() -> void:
	if walk_pts.is_empty():
		return
	if not is_inside_tree() or get_world_3d() == null:
		return
	var wall_kit := ["wall_clock", "wall_clock2", "frame", "frame2", "sconce", "camera", "extinguisher"]
	var usable: Array = []
	for k in wall_kit:
		if ModelsDB.has(k):
			usable.append(k)
	if usable.is_empty():
		return
	var n := clampi(int(walk_pts.size() * 0.03), 3, 24)
	var space := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, Geom.LAYER_WORLD)
	for _i in range(n):
		var base: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if base.distance_to(player_spawn) < 3.0:
			continue
		# 从格子中心向四个方向找最近的墙
		var dirs := [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
		dirs.shuffle()
		for d: Vector3 in dirs:
			var from := base + Vector3(0, 1.55, 0)
			space.from = from
			space.to = from + d * (cell * 0.75)
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(space)
			if hit.is_empty():
				continue
			var nrm: Vector3 = hit.get("normal", Vector3.ZERO)
			# 贴墙挂着的东西要装在**竖直**墙面上
			if absf(nrm.y) > 0.3:
				continue
			var name: String = str(usable[rng.randi() % usable.size()])
			var info: Dictionary = ModelsDB.spawn(name)
			if info["node"] == null:
				continue
			var holder: Node3D = info["node"]
			var p: Vector3 = (hit["position"] as Vector3) + nrm * 0.04
			holder.position = Vector3(p.x, 1.55, p.z)
			# 让模型的 +Z 朝向房间内（-nrm）
			holder.rotation.y = atan2(-nrm.x, -nrm.z)
			add_child(holder)
			break

## 放一个真实模型（带碰撞），贴地、随机朝向
##
## 用 ModelsDB.spawn_grounded()：模型脚底一定在 y=0，水平中心一定在 pos 上。
## 下载来的 poly.pizza 模型原点很乱（pp_printer 偏了 240 米），
## 交给它归位比在这里手算 AABB 靠谱。
## yaw 传 NAN 表示随机朝向；传具体角度就按那个角度摆。
func _spawn_model(name: String, pos: Vector3, collide := true, yaw := NAN) -> Node3D:
	var info: Dictionary = ModelsDB.spawn_grounded(name, collide)
	if info["node"] == null:
		return null
	var holder: Node3D = info["node"]
	holder.position = pos
	holder.rotation.y = rng.randf() * TAU if is_nan(yaw) else yaw
	add_child(holder)
	return holder


## 数量由 def 的 "initial_loot" 指定（int 或 {id: 数量} 都行），默认 0。
## 之所以要这个：_tick_loot 是**慢速随机刷**，还有总量上限，
## 玩家在 Level 0 转半天可能一瓶杏仁水都遇不到。
func _scatter_initial_loot() -> void:
	var spec = def.get("initial_loot", 0)
	if spec is int or spec is float:
		var n := int(spec)
		if n <= 0:
			return
		_scatter_random(n, 0.0)
	elif spec is Dictionary:
		for id in spec.keys():
			_scatter_random(int(spec[id]), 0.0, str(id))

## 在离出生点足够远的可走点上撒 n 份补给。
## min_dist 用来避免一出生脚边就堆一堆（默认 8 米外）。
func _scatter_random(n: int, min_dist := 8.0, force_id := "") -> void:
	if walk_pts.is_empty():
		return
	var loot: Dictionary = def.get("loot", {})
	for _i in range(n):
		var tries := 0
		var pos: Vector3 = Vector3.INF
		while tries < 24:
			tries += 1
			var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
			if c.distance_to(player_spawn) < min_dist:
				continue
			pos = c
			break
		if pos == Vector3.INF:
			continue
		var id := force_id
		if id == "":
			id = _roll_loot_id(loot)
		if id == "":
			continue
		var meta := {}
		if id == "level_key":
			var pool := Levels.all_ids(false)
			meta = {"level": pool[rng.randi() % pool.size()]}
		spawn_pickup(id, 1, pos, meta)

## 按 def 的 loot 权重表抽一个物品 id
func _roll_loot_id(loot: Dictionary) -> String:
	if loot.is_empty():
		return ""
	var total := 0.0
	for k in loot.keys():
		total += float(loot[k])
	if total <= 0.0:
		return ""
	var roll := rng.randf() * total
	for k in loot.keys():
		roll -= float(loot[k])
		if roll <= 0.0:
			return str(k)
	return str(loot.keys()[0])

# ------------------------------------------------------------------ 环境

func _make_env() -> void:
	env_node = WorldEnvironment.new()
	env = Environment.new()
	env_node.environment = env
	add_child(env_node)
	var fogc: Color = def.get("fog", Color(0.2, 0.2, 0.2))
	var outdoor: bool = def.get("outdoor", false)
	if outdoor:
		var sky := Sky.new()
		var sm := ProceduralSkyMaterial.new()
		match builder:
			"field":
				sm.sky_top_color = def.get("sky_top", Color(0.62, 0.66, 0.70))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.80, 0.80, 0.78))
				sm.ground_bottom_color = Color(0.55, 0.50, 0.40)
				sm.ground_horizon_color = Color(0.75, 0.72, 0.65)
			"city":
				sm.sky_top_color = def.get("sky_top", Color(0.05, 0.07, 0.12))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.16, 0.20, 0.30))
			"suburb":
				sm.sky_top_color = def.get("sky_top", Color(0.015, 0.02, 0.035))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.06, 0.07, 0.11))
			"toon":
				sm.sky_top_color = def.get("sky_top", Color(0.55, 0.5, 0.38))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.78, 0.72, 0.55))
			"mountain":
				sm.sky_top_color = def.get("sky_top", Color(0.35, 0.42, 0.52))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.55, 0.62, 0.72))
				sm.ground_bottom_color = Color(0.40, 0.45, 0.50)
				sm.ground_horizon_color = Color(0.55, 0.60, 0.68)
			"cruise":
				sm.sky_top_color = def.get("sky_top", Color(0.15, 0.28, 0.45))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.45, 0.55, 0.65))
		sky.sky_material = sm
		env.background_mode = Environment.BG_SKY
		env.sky = sky
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = fogc
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# 环境光颜色跟着雾色走，但太空站、洞穴这类雾色接近纯黑的层，
	# 环境光颜色也会被压成黑——那样 ambient 能量调多高都照不亮墙面。
	# 这里给每个通道一个下限，只影响原本就极暗的层，亮层的配色不变。
	var amb_col: Color = def.get("amb_col", fogc.lightened(0.30))
	env.ambient_light_color = Color(maxf(amb_col.r, 0.35), maxf(amb_col.g, 0.35), maxf(amb_col.b, 0.35))
	# 室内环境光：这是"铺底光"，最可靠的可见度来源。
	# 实测教训：只靠点光源没用 —— L2 管道层有 82 盏灯、能量 3.84、范围 7.5 米，
	# 6 米内就有 2 盏，但因为层里材质**反照率太低**（0.3~0.5），
	# 暗光乘暗色 = 黑，画面 95% 像素接近全黑。
	# 所以这里必须有下限，靠环境光把基础可见度撑起来。
	var amb_base := float(def.get("ambient", 0.3))
	var amb_floor := float(def.get("ambient_floor", 0.48))
	var amb_mult := float(def.get("amb_mult", 1.0 if outdoor else (0.75 if builder == "garage" else (0.70 if builder == "office" else 0.55))))
	env.ambient_light_energy = maxf(amb_base, amb_floor) * amb_mult
	# 逼近 UE5 真实感的画面强化配置
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	# 注意：SSAO 是**变暗**的效果，在本来就不亮的层里会把画面压死。
	# 所以暗层调低（可用来层定义里的 ssao_i 覆盖）。
	env.ssao_intensity = float(def.get("ssao_i", 2.4))
	env.ssao_power = 1.8
	
	# 屏幕空间间接光照 (光线反弹着色)
	env.ssil_enabled = true
	env.ssil_radius = 2.0
	env.ssil_intensity = 1.0
	
	# 屏幕空间反射 (水洼/潮湿地毯反光)
	env.ssr_enabled = true
	env.ssr_max_steps = 32

	# 雾气系统：启用基于物理的体积雾 (丁达尔光晕)
	# 体积雾会**吸收光**。暗层本来光就少，再叠体积雾等于雪上加霜，
	# 所以给一个开关：暗层可以在定义里写 "no_volfog": true。
	var fd := clampf(float(def.get("fog_d", 0.03)), 0.0, 0.35)
	if bool(def.get("no_volfog", false)):
		fd = 0.0
	if fd > 0.005:
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = fd * 0.4 # 体积雾浓度换算
		env.volumetric_fog_albedo = fogc
		env.volumetric_fog_emission = fogc * 0.1
	else:
		env.fog_enabled = true
		env.fog_light_color = fogc
		env.fog_density = fd

	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_bloom = 0.08
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	# 只有特别亮的东西才起辉光，否则整个白墙都发光 -> 一片白
	env.glow_hdr_threshold = 1.1

	env.tonemap_mode = Environment.TONE_MAPPER_ACES # 电影级 ACES 曲线，比 FILMIC 色彩更真实
	# ACES 本身偏亮，曝光给 1.0 会把室内吊顶/白墙冲成一片白（细节全丢），
	# 这里默认压到 0.8；想更亮可以在层的定义里加 "exposure"。
	env.tonemap_exposure = float(def.get("exposure", 0.8))
	env.tonemap_white = 1.4
	env.adjustment_enabled = true
	# gamma_to_brightness() 已经把 0.6..1.7 映射到 0.72..1.55，
	# 之前这里写死 clampf(..., 0.6, 1.15)，导致玩家把亮度拉满也只能到 1.15
	# ——滑条拉到 1.7 却看不出变化，就是这个原因。
	env.adjustment_brightness = Settings.gamma_to_brightness()
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.0
	if def.get("toon", false):
		env.adjustment_saturation = 0.62
		env.adjustment_contrast = 1.18
	Settings.changed.connect(func(k):
		if k == "gamma":
			env.adjustment_brightness = Settings.gamma_to_brightness())

	if outdoor:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-55, 30, 0)
		match builder:
			"field":
				sun.light_energy = float(def.get("sun_e", 0.8))
				sun.light_color = Color(0.95, 0.94, 0.88)
				sun.shadow_enabled = Settings.shadows
			"city":
				sun.light_energy = float(def.get("sun_e", 0.25))
				sun.light_color = Color(0.5, 0.6, 0.8)
			"suburb":
				sun.light_energy = float(def.get("sun_e", 0.06))
				sun.light_color = Color(0.4, 0.5, 0.75)
			"toon":
				sun.light_energy = float(def.get("sun_e", 0.9))
				sun.light_color = Color(1.0, 0.9, 0.7)
			"mountain":
				sun.light_energy = float(def.get("sun_e", 0.35))
				sun.light_color = Color(0.85, 0.90, 1.0)
				sun.shadow_enabled = Settings.shadows
			"cruise":
				sun.light_energy = float(def.get("sun_e", 0.55))
				sun.light_color = Color(1.0, 0.95, 0.85)
				sun.shadow_enabled = Settings.shadows
		sun.name = "SunLight"
		add_child(sun)

# ------------------------------------------------------------------ 迷宫类

func _mark_walk(p: Vector3) -> void:
	walk_pts.append(p)

func _cell(i: int, j: int) -> Vector3:
	return Vector3((i + 0.5) * cell, 0, (j + 0.5) * cell)

func _gen_maze() -> void:
	if str(def.get("id", "")) == "L7":
		_gen_ocean()
		return
	# Prim 生成 + 按密度拆墙成环
	grid.clear()
	for i in range(W):
		grid.append([])
		for j in range(H):
			grid[i].append(false)
	var start_i := W / 2
	var start_j := H / 2
	grid[start_i][start_j] = true
	var frontier := []
	_add_frontier(start_i, start_j, frontier)
	while not frontier.is_empty():
		var f = frontier[rng.randi() % frontier.size()]
		frontier.erase(f)
		var fi: int = f[0]; var fj: int = f[1]
		if grid[fi][fj]:
			continue
		grid[fi][fj] = true
		# 打通到已访问邻居
		var nb := _visited_neighbors(fi, fj)
		if not nb.is_empty():
			var pick = nb[rng.randi() % nb.size()]
			_set_wall(fi, fj, pick[0], pick[1], false)
		_add_frontier(fi, fj, frontier)
	# 额外拆墙（环）
	var density := float(def.get("density", 0.4))
	for i in range(W):
		for j in range(H):
			for d in [[1, 0], [0, 1]]:
				var ni: int = i + int(d[0]); var nj: int = j + int(d[1])
				if ni >= W or nj >= H:
					continue
				if rng.randf() < density * 0.55:
					_set_wall(i, j, ni, nj, false)
	# 补出可走集合与墙
	_rebuild_walls()

	# 基地要在几何前先开孔（Gen_maze 里先记录，主流程 _place_bases 再装饰）
	_carve_base_rooms()

	# 网格 → 几何与点位
	# 无限延伸的层：**跳过所有贴着块边界的墙**。
	# 因为每块都会在自己边界上围一圈墙，拼贴之后块与块之间就出现一堵
	# 贯穿整个场景的墙 —— 路被堵死，一眼就看出边界。
	# 去掉边界墙后，相邻块的内部通道自然接得上，看起来是连续的。
	var inf := bool(def.get("infinite", false))
	var wall_builder := _b("wall")
	var floor_builder := _b("floor")
	var ceil_builder := _b("ceil")
	for i in range(W):
		for j in range(H):
			var c := _cell(i, j)
			if grid[i][j]:
				walk_pts.append(c + Vector3(0, 1.0, 0))
			# 四面墙（只生成一侧避免重复）
			if (not inf or i > 0) and _wall_between(i, j, i - 1, j):
				wall_builder.box(Vector3(c.x - cell/2 - 0.15, 0, c.z - cell/2 - 0.15),
					Vector3(c.x - cell/2 + 0.15, wall_h, c.z + cell/2 + 0.15))
			if (not inf or j > 0) and _wall_between(i, j, i, j - 1):
				wall_builder.box(Vector3(c.x - cell/2 - 0.15, 0, c.z - cell/2 - 0.15),
					Vector3(c.x + cell/2 + 0.15, wall_h, c.z - cell/2 + 0.15))
			if i == W - 1 and (not inf) and _wall_between(i, j, i + 1, j):
				wall_builder.box(Vector3(c.x + cell/2 - 0.15, 0, c.z - cell/2 - 0.15),
					Vector3(c.x + cell/2 + 0.15, wall_h, c.z + cell/2 + 0.15))
			if j == H - 1 and (not inf) and _wall_between(i, j, i, j + 1):
				wall_builder.box(Vector3(c.x - cell/2 - 0.15, 0, c.z + cell/2 - 0.15),
					Vector3(c.x + cell/2 + 0.15, wall_h, c.z + cell/2 + 0.15))
			# 灯光
			var lc := float(def.get("light_chance", 0.3))
			if grid[i][j] and rng.randf() < lc:
				_make_light(c + Vector3(0, wall_h - 0.35, 0), false)
	# 地板/天花整面
	var tw := W * cell; var th := H * cell
	floor_builder.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	if not def.get("no_ceil", false):
		ceil_builder.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.6, th + 1), 8 | 4)
	_commit(wall_builder, floor_builder, ceil_builder)

	# 仓库柱（garage）
	if builder == "garage":
		_columns()
	# 管道（L1/L2 头顶）
	if str(def.get("id", "")) in ["L1", "L2"]:
		_pipes()
	# 装饰
	if bool(def.get("remodel", false)) or str(def.get("id", "")) == "L0B":
		_remodel_deco()
	match str(def.get("id", "")):
		"L0":
			_wallpaper_trim(Color(0.35, 0.32, 0.28))
		"L3":
			_server_racks()
		"L4":
			_office_deco()
		"L5":
			_hotel_deco()
		"L10":
			pass
	# 出生点：中心格
	spawn_cell = _cell(start_i, start_j)
	main_axis = Vector3.RIGHT

## 取全局缓存的真实 PBR 材质。
## 旧代码每取一次材质都会消耗一个 rng 值，这里照旧消耗一次：
## 否则随机序列会整体漂移，层级布局、出口位置、实体分布全都跟着变。
func _pbr(id: String, tile_meters: float, tint: Color) -> Material:
	rng.randi()
	return Geom.pbr_texture(id, tile_meters, tint)

func _b(role: String) -> Geom.Builder:
	var b := Geom.Builder.new()
	b.use_col = false
	b.vert_hash = 0.0
	b.uv_scale = 1.0
	var id := str(def.get("id", "?"))
	match role:
		"wall":
			var winfo := _wall_material_info()
			b.mat = _pbr(winfo["id"], winfo["tile_meters"], winfo["tint"])
		"floor":
			var finfo := _floor_material_info()
			b.mat = _pbr(finfo["id"], finfo["tile_meters"], finfo["tint"])
		"ceil":
			var cinfo := _ceil_material_info()
			b.mat = _pbr(cinfo["id"], cinfo["tile_meters"], cinfo["tint"])
		_:
			b.mat = Geom.plain_material("x", Color(0.5, 0.5, 0.5))
	return b

## 墙体真实 PBR 材质信息配置
func _wall_material_info() -> Dictionary:
	var id := str(def.get("id", ""))
	var col: Color = def.get("col_wall", Color(0.7, 0.7, 0.6))
	match id:
		"L0A":
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
		"L0B":
			return {"id": "beige_wall_001", "tile_meters": 2.0, "tint": col}
		"L61":
			return {"id": "beige_wall_001", "tile_meters": 2.0, "tint": col}
		"L52":
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
		"L421":
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
		"L974":
			return {"id": "beige_wall_001", "tile_meters": 2.0, "tint": col}
		"L0", "LEX":
			# L0 黄墙纸 / 废弃层墙纸
			return {"id": "decrepit_wallpaper", "tile_meters": 2.0, "tint": col}
		"L4":
			# L4 办公米白墙
			return {"id": "beige_wall_001", "tile_meters": 2.0, "tint": col}
		"L5":
			# L5 旅馆暗红复古壁纸
			return {"id": "decrepit_wallpaper", "tile_meters": 2.0, "tint": col}
		"L1", "L33", "L810":
			# 车库混凝土墙
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
		"L2", "L6", "L21":
			# 工业/管道层混凝土墙
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
		"L3":
			# 车站墙砖
			return {"id": "dirty_tiles", "tile_meters": 1.5, "tint": col}
		"L11":
			# 城市建筑外立面混凝土大板
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
		"L37", "L268":
			# 泳池与卫生间墙砖
			return {"id": "dirty_tiles", "tile_meters": 1.5, "tint": col}
		"L601", "L906", "L232":
			return {"id": "wood", "tile_meters": 1.6, "tint": col}
		"L8":
			return {"id": "sand", "tile_meters": 3.0, "tint": col}
		"L93":
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.5, "tint": col}
		"L404":
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
		_:
			if builder in ["city", "garage", "pipes"]:
				return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
			return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}

## 地面真实 PBR 材质信息配置
## kind 是语义种类（carpet/wood/...），给脚步声等系统用；id 是贴图 id
func _floor_material_info() -> Dictionary:
	var id := str(def.get("id", ""))
	var col: Color = def.get("col_floor", Color(0.5, 0.5, 0.45))
	match id:
		"L0A":
			return {"id": "brushed_concrete_04", "tile_meters": 2.0, "tint": col, "kind": "metal_floor"}
		"L0B":
			return {"id": "caban", "tile_meters": 2.0, "tint": col, "kind": "carpet_l0b"}
		"L61":
			return {"id": "dirty_tiles", "tile_meters": 1.5, "tint": col, "kind": "tile_mall"}
		"L52":
			return {"id": "brushed_concrete_04", "tile_meters": 2.0, "tint": col, "kind": "concrete_desolate"}
		"L421":
			return {"id": "brushed_concrete_04", "tile_meters": 2.0, "tint": col, "kind": "plastic_pit"}
		"L974":
			return {"id": "caban", "tile_meters": 2.0, "tint": col, "kind": "carpet_pink"}
		"L0", "L26":
			# L0 潮湿地毯、废弃层地毯
			return {"id": "dirty_carpet", "tile_meters": 2.0, "tint": col, "kind": "carpet_l0"}
		"L4":
			# L4 办公地毯（灰蓝调，靠 tint 压成冷灰）
			return {"id": "poly_wool_herringbone", "tile_meters": 2.0, "tint": col, "kind": "carpet_office"}
		"L3":
			# L3 车站办公区/站台人字纹地毯
			return {"id": "poly_wool_herringbone", "tile_meters": 2.0, "tint": col, "kind": "carpet_office"}
		"L5":
			# L5 旅馆地毯（暗红调）
			return {"id": "caban", "tile_meters": 2.0, "tint": col, "kind": "carpet_hotel"}
		"L1", "L33", "L810":
			# 车库拉毛水泥地面
			return {"id": "brushed_concrete_04", "tile_meters": 2.0, "tint": col, "kind": "concrete_garage"}
		"L11":
			# L11 街道路面、停车场车道沥青
			return {"id": "asphalt_04", "tile_meters": 4.0, "tint": Color(1, 1, 1), "kind": "asphalt_street"}
		"L9":
			# L9 街道路面
			return {"id": "asphalt_04", "tile_meters": 4.0, "tint": col, "kind": "asphalt_street"}
		"L37", "L268":
			# 泳池与浴室地砖
			return {"id": "dirty_tiles", "tile_meters": 1.5, "tint": col, "kind": "tile"}
		"L10", "L388":
			return {"id": "grass", "tile_meters": 2.6, "tint": col, "kind": "grass"}
		"L404":
			return {"id": "brushed_concrete_04", "tile_meters": 2.0, "tint": col, "kind": "concrete_glitch"}
		"L906":
			return {"id": "poly_wool_herringbone", "tile_meters": 2.0, "tint": col, "kind": "carpet_archive"}
		"L232":
			return {"id": "caban", "tile_meters": 2.0, "tint": col, "kind": "carpet_antique"}
		"L8":
			return {"id": "sand", "tile_meters": 3.0, "tint": col, "kind": "sand"}
		"L93":
			return {"id": "sand", "tile_meters": 2.5, "tint": col, "kind": "snow"}
		"L601":
			return {"id": "wood", "tile_meters": 1.6, "tint": col, "kind": "wood"}
		_:
			if builder == "garage":
				return {"id": "brushed_concrete_04", "tile_meters": 2.0, "tint": col, "kind": "concrete_garage"}
			if builder in ["city", "suburb"]:
				return {"id": "asphalt_04", "tile_meters": 4.0, "tint": col, "kind": "asphalt_street"}
			return {"id": "brushed_concrete_04", "tile_meters": 2.0, "tint": col, "kind": "concrete_floor"}

## 吊顶真实 PBR 材质信息配置
func _ceil_material_info() -> Dictionary:
	var id := str(def.get("id", ""))
	var col: Color = def.get("col_ceil", Color(0.8, 0.8, 0.7))
	if builder in ["city", "suburb", "field"]:
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	if id == "L0A":
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	if id == "L0B":
		return {"id": "ceiling_interior", "tile_meters": 2.0, "tint": col}
	if id == "L61":
		return {"id": "ceiling_interior", "tile_meters": 2.0, "tint": col}
	if id == "L52":
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	if id == "L421":
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	if id == "L974":
		return {"id": "ceiling_interior", "tile_meters": 2.0, "tint": col}
	if id == "L232":
		return {"id": "wood", "tile_meters": 2.0, "tint": col}
	if id == "L5":
		return {"id": "beige_wall_001", "tile_meters": 2.0, "tint": col}
	if id in ["L1", "L33", "L810"]:
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	# 室内矿棉板吊顶替换为 ceiling_interior，保留曝光校准
	return {"id": "ceiling_interior", "tile_meters": 2.4, "tint": Color(col.r * 0.75, col.g * 0.75, col.b * 0.75)}

## 墙、地、天花各用哪种表面（保留函数兼容旧模块查询）
func _wall_surface_kind() -> String:
	return _wall_material_info().get("id", "concrete_slab_wall_02")

## 吊顶：室内层用程序化矿棉板，室外层/工业层用混凝土
func _ceiling_surface_kind() -> String:
	return _ceil_material_info().get("id", "ceiling_interior")

func _floor_surface_kind() -> String:
	# 返回语义种类（carpet_office / asphalt_street / wood ...），不是贴图 id
	return str(_floor_material_info().get("kind", "concrete_floor"))

func _wall_pattern() -> String:
	match str(def.get("id", "")):
		"L0": return "stripes"
		"L2", "L3": return "brick"
		"L4", "L5": return "plaster"
		"L37": return "tile"
		_: return "noise"

func _floor_pattern() -> String:
	match str(def.get("id", "")):
		"L0", "L5", "L26": return "carpet"
		"L37": return "tile"
		"L4": return "carpet"
		_: return "noise"

func _commit(wb: Geom.Builder, fb: Geom.Builder, cb: Geom.Builder) -> void:
	for b in [fb, cb, wb]:
		if b.is_empty():
			continue
		var mi: MeshInstance3D = b.build(b.mat)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
		var body := Geom.add_collision(mi)
		mi.add_child(body)

func _wall_between(i1: int, j1: int, i2: int, j2: int) -> bool:
	if i2 < 0 or j2 < 0 or i2 >= W or j2 >= H:
		return true
	if not grid[i1][j1] or not grid[i2][j2]:
		return true
	return cell_walls.get(_wk(i1, j1, i2, j2), true)

func _wk(i1, j1, i2, j2) -> String:
	if i1 * 1000 + j1 < i2 * 1000 + j2:
		return str(i1) + "," + str(j1) + "-" + str(i2) + "," + str(j2)
	return str(i2) + "," + str(j2) + "-" + str(i1) + "," + str(j1)

func _set_wall(i1, j1, i2, j2, v: bool) -> void:
	cell_walls[_wk(i1, j1, i2, j2)] = v

func _add_frontier(i: int, j: int, frontier: Array) -> void:
	for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
		var ni: int = i + int(d[0]); var nj: int = j + int(d[1])
		if ni >= 0 and nj >= 0 and ni < W and nj < H and not grid[ni][nj]:
			frontier.append([ni, nj])

func _visited_neighbors(i: int, j: int) -> Array:
	var out := []
	for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
		var ni: int = i + int(d[0]); var nj: int = j + int(d[1])
		if ni >= 0 and nj >= 0 and ni < W and nj < H and grid[ni][nj]:
			out.append([ni, nj])
	return out

func _rebuild_walls() -> void:
	for i in range(W):
		for j in range(H):
			if not grid[i][j]:
				continue
			for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
				var ni: int = i + int(d[0]); var nj: int = j + int(d[1])
				if ni < 0 or nj < 0 or ni >= W or nj >= H or not grid[ni][nj]:
					_set_wall(i, j, ni, nj, true)
				elif not cell_walls.has(_wk(i, j, ni, nj)):
					_set_wall(i, j, ni, nj, true)

func _carve_base_rooms() -> void:
	# 给每个基地开 3x3 的房间
	base_rooms.clear()
	for b in def.get("bases", []):
		var ci: int = 2 + rng.randi() % max(1, W - 5)
		var cj: int = 2 + rng.randi() % max(1, H - 5)
		for di in range(-1, 2):
			for dj in range(-1, 2):
				grid[ci + di][cj + dj] = true
		for di in range(-1, 2):
			for dj in range(-1, 2):
				for d in [[1, 0], [0, 1]]:
					var ni2: int = ci + int(di) + int(d[0]); var nj2: int = cj + int(dj) + int(d[1])
					if absf(float(di + d[0])) <= 1 and absf(float(dj + d[1])) <= 1:
						_set_wall(ci + di, cj + dj, ni2, nj2, false)
		# 连通到外界：朝随机边开一门
		var dirs := [[2, 0], [-2, 0], [0, 2], [0, -2]]
		var pick = dirs[rng.randi() % dirs.size()]
		if ci + pick[0] >= 0 and cj + pick[1] >= 0 and ci + pick[0] < W and cj + pick[1] < H:
			grid[ci + pick[0]][cj + pick[1]] = true
			_set_wall(ci + sign(pick[0]), cj + sign(pick[1]), ci + pick[0], cj + pick[1], false)
		# 存下基地房间中心（本局记录，不污染数据库）
		base_rooms.append({"base": b, "cell": _cell(ci, cj)})
	_rebuild_walls()

func _make_light(pos: Vector3, strong_safe := false) -> OmniLight3D:
	# 拼贴副本不造灯：25 块各带一套灯会叠到过曝，几千盏灯也很拖性能。
	# 这里**直接不创建真实灯**，但返回一个"不入树的空灯"作为占位，
	# 这样各生成器里的 `lamp.light_energy *= x` 之类写法不用逐个加 null 判断
	# （返回 null 的话那些地方全会报错，很容易漏改）。
	# 也不能建好再 queue_free：那样 lights_all 会留下已释放引用，
	# 闪烁循环会报 "invalid previously freed instance"。
	if bool(get_meta("is_tile", false)):
		return OmniLight3D.new()
	var l := OmniLight3D.new()
	l.light_color = def.get("light_col", Color(1, 0.95, 0.8))
	l.light_energy = float(def.get("light_e", 2.0)) * (1.6 if strong_safe else 1.0) \
		* float(def.get("light_mult", 1.0))
	l.omni_range = cell * (2.2 if not strong_safe else 2.6) * float(def.get("light_range_mult", 1.0))
	l.omni_attenuation = 0.9
	l.position = pos
	add_child(l)
	light_pts.append(pos)
	lights_all.append(l)
	if strong_safe:
		safe_pts.append(pos)
	# 实体灯具由 DetailBuilder._build_light_fixtures 统一几何批处理合并生成（消除重复 draw call 与节点）
	if float(def.get("flicker", 0.0)) > 0.0:
		flickers.append({"l": l, "base": l.light_energy, "seed": rng.randf() * 100.0})
	return l

func _columns() -> void:
	var b := _b("wall")
	for i in range(1, W, 4):
		for j in range(1, H, 4):
			var c := _cell(i, j)
			if not grid[i][j]:
				continue
			b.box(Vector3(c.x - 0.5, 0, c.z - 0.5), Vector3(c.x + 0.5, wall_h, c.z + 0.5))
			# 停车线
	for k in range(0, W, 2):
		pass
	if not b.is_empty():
		var mi: MeshInstance3D = b.build(b.mat)
		add_child(mi)
		mi.add_child(Geom.add_collision(mi))
		# 车辆
		for n2 in range(W * H / 30):
			var c2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
			var car := Props.container("car", ["cloth", "alcohol", "glowstick", "ration", "lighter"])
			car.position = c2 + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
			car.rotation.y = rng.randf() * PI
			add_child(car)

func _pipes() -> void:
	var b := Geom.Builder.new()
	b.use_col = false
	b.mat = Geom.plain_material("pipes", Color(0.35, 0.3, 0.28), 0.6)
	var step := max(2, int(cell))
	var x := 2.0
	while x < W * cell - 2:
		var z := 2.0
		while z < H * cell - 2:
			if rng.randf() < 0.3:
				var len := cell * rng.randf_range(1.5, 3.5)
				b.box(Vector3(x - 0.09, wall_h - 0.35, z), Vector3(x + 0.09, wall_h - 0.17, z + len))
			z += step * rng.randf_range(1.0, 2.0)
		x += step * rng.randf_range(1.0, 2.3)
	if not b.is_empty():
		add_child(b.build(b.mat))


func _remodel_deco() -> void:
	var b_trim := Geom.Builder.new()
	# 踢脚线是哑光深色木/橡胶，不能带自发光，也不能接近纯白——
	# 之前 0.92 白 + emission 让墙脚变成一条霓虹灯带，画面里最扎眼的就是它。
	b_trim.mat = Geom.plain_material("trim_remodel", Color(0.35, 0.32, 0.28), 0.85, 0.0)
	var outlet_b := Geom.Builder.new()
	var outlet_mat := StandardMaterial3D.new()
	outlet_mat.albedo_color = Color(0.55, 0.55, 0.53)
	outlet_mat.roughness = 0.6
	outlet_mat.emission_enabled = true
	outlet_mat.emission = Color(0.2, 0.8, 0.3)
	outlet_mat.emission_energy_multiplier = 0.6
	outlet_b.mat = outlet_mat

	var b_decay := Geom.Builder.new()
	b_decay.mat = _pbr("decrepit_wallpaper", 1.5, Color(0.85, 0.80, 0.54))

	var th := 0.14
	var td := 0.04
	var ch := 0.06
	var wh := float(def.get("wall_h", 3.1))
	var inf := bool(def.get("infinite", false))

	for i in range(W):
		for j in range(H):
			if not grid[i][j]: continue
			var c := _cell(i, j)
			if (not inf or i > 0) and _wall_between(i, j, i - 1, j):
				b_trim.box(Vector3(c.x - cell/2, 0, c.z - cell/2), Vector3(c.x - cell/2 + td, th, c.z + cell/2))
				b_trim.box(Vector3(c.x - cell/2, wh - ch, c.z - cell/2), Vector3(c.x - cell/2 + td, wh, c.z + cell/2))
				if j % 3 == 0:
					outlet_b.box(Vector3(c.x - cell/2, 0.35, c.z - 0.12), Vector3(c.x - cell/2 + 0.03, 0.50, c.z + 0.12))
				if (i + j) % 5 == 0:
					b_decay.box(Vector3(c.x - cell/2 + 0.01, 1.2, c.z - 0.4), Vector3(c.x - cell/2 + 0.03, 2.0, c.z + 0.5))

			if (not inf or j > 0) and _wall_between(i, j, i, j - 1):
				b_trim.box(Vector3(c.x - cell/2, 0, c.z - cell/2), Vector3(c.x + cell/2, th, c.z - cell/2 + td))
				b_trim.box(Vector3(c.x - cell/2, wh - ch, c.z - cell/2), Vector3(c.x + cell/2, wh, c.z - cell/2 + td))
				if i % 3 == 0:
					outlet_b.box(Vector3(c.x - 0.12, 0.35, c.z - cell/2), Vector3(c.x + 0.12, 0.50, c.z - cell/2 + 0.03))
				if (i * 2 + j) % 7 == 0:
					b_decay.box(Vector3(c.x - 0.5, 0.9, c.z - cell/2 + 0.01), Vector3(c.x + 0.4, 1.8, c.z - cell/2 + 0.03))

	_commit_boxes(b_trim)
	_commit_boxes(outlet_b)
	_commit_boxes(b_decay)

	var bath_pb := PropBatch.new()
	var bath_count := 0
	for i in range(2, W - 2):
		for j in range(2, H - 2):
			if grid[i][j] and bath_count < 2 and (i + j * 3) % 19 == 0:
				var bp := _cell(i, j)
				if ModelsDB.has("prop_toilet"):
					bath_pb.add("prop_toilet", bp + Vector3(-0.8, 0, -0.8), 0.0, true)
				if ModelsDB.has("prop_sink"):
					bath_pb.add("prop_sink", bp + Vector3(0.8, 0, -0.8), 0.0, true)
				bath_count += 1
	bath_pb.flush(self)

	var tracker := Node.new()
	tracker.name = "RemodelMessTracker"
	var tracker_script := GDScript.new()
	tracker_script.source_code = """extends Node
var _last_pos := Vector3.INF
var _parent: Node3D
var _step_dist := 0.0
var _mat_dirt: StandardMaterial3D

func _ready() -> void:
	_parent = get_parent() as Node3D
	_mat_dirt = StandardMaterial3D.new()
	_mat_dirt.albedo_color = Color(0.28, 0.22, 0.18, 0.85)
	_mat_dirt.roughness = 0.9

func _process(_delta: float) -> void:
	var p := _parent.get_node_or_null("/root/Player")
	if p == null:
		var p_group := get_tree().get_nodes_in_group("player")
		if not p_group.is_empty():
			p = p_group[0]
	if p == null or not (p is Node3D):
		return
	var cur: Vector3 = p.global_position
	if _last_pos == Vector3.INF:
		_last_pos = cur
		return
	var d := cur.distance_to(_last_pos)
	if d > 0.1:
		_step_dist += d
		_last_pos = cur
		if _step_dist > 2.2:
			_step_dist = 0.0
			_spawn_dirt_spot(cur)

func _spawn_dirt_spot(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.55, 0.45)
	mi.mesh = pm
	mi.material_override = _mat_dirt
	mi.position = Vector3(pos.x, 0.02, pos.z)
	mi.rotation.y = randf() * TAU
	_parent.add_child(mi)
"""
	tracker_script.reload()
	tracker.set_script(tracker_script)
	add_child(tracker)

func _wallpaper_trim(col: Color) -> void:
	# Level 0 的踢脚线、顶角线和插座（哑光深色无发光，避免无限块外墙空绕）
	var b := Geom.Builder.new()
	b.mat = Geom.plain_material("trim0", col, 0.85, 0.0)
	b.use_col = false
	var outlet_b := Geom.Builder.new()
	outlet_b.mat = Geom.plain_material("outlet", Color(0.62, 0.62, 0.58), 0.6)
	outlet_b.use_col = false
	
	var th := 0.12 # 踢脚线高度
	var td := 0.04 # 踢脚线厚度
	var ch := 0.08 # 顶角线高度
	var wh := float(def.get("wall_h", 2.8))
	var inf := bool(def.get("infinite", false))
	
	for i in range(W):
		for j in range(H):
			if not grid[i][j]: continue
			var c := _cell(i, j)
			
			if (not inf or i > 0) and _wall_between(i, j, i - 1, j):
				b.box(Vector3(c.x - cell/2, 0, c.z - cell/2), Vector3(c.x - cell/2 + td, th, c.z + cell/2))
				b.box(Vector3(c.x - cell/2, wh - ch, c.z - cell/2), Vector3(c.x - cell/2 + td, wh, c.z + cell/2))
				if j % 4 == 0: outlet_b.box(Vector3(c.x - cell/2, 0.3, c.z - 0.1), Vector3(c.x - cell/2 + 0.02, 0.45, c.z + 0.1))
			
			if (not inf or i < W - 1) and _wall_between(i, j, i + 1, j):
				b.box(Vector3(c.x + cell/2 - td, 0, c.z - cell/2), Vector3(c.x + cell/2, th, c.z + cell/2))
				b.box(Vector3(c.x + cell/2 - td, wh - ch, c.z - cell/2), Vector3(c.x + cell/2, wh, c.z + cell/2))
				if j % 5 == 0: outlet_b.box(Vector3(c.x + cell/2 - 0.02, 0.3, c.z - 0.1), Vector3(c.x + cell/2, 0.45, c.z + 0.1))
			
			if (not inf or j > 0) and _wall_between(i, j, i, j - 1):
				b.box(Vector3(c.x - cell/2, 0, c.z - cell/2), Vector3(c.x + cell/2, th, c.z - cell/2 + td))
				b.box(Vector3(c.x - cell/2, wh - ch, c.z - cell/2), Vector3(c.x + cell/2, wh, c.z - cell/2 + td))
				if i % 4 == 0: outlet_b.box(Vector3(c.x - 0.1, 0.3, c.z - cell/2), Vector3(c.x + 0.1, 0.45, c.z - cell/2 + 0.02))
			
			if (not inf or j < H - 1) and _wall_between(i, j, i, j + 1):
				b.box(Vector3(c.x - cell/2, 0, c.z + cell/2 - td), Vector3(c.x + cell/2, th, c.z + cell/2))
				b.box(Vector3(c.x - cell/2, wh - ch, c.z + cell/2 - td), Vector3(c.x + cell/2, wh, c.z + cell/2))
				if i % 5 == 0: outlet_b.box(Vector3(c.x - 0.1, 0.3, c.z + cell/2 - 0.02), Vector3(c.x + 0.1, 0.45, c.z + cell/2))
				
	if not b.is_empty():
		add_child(b.build(b.mat))
	if not outlet_b.is_empty():
		add_child(outlet_b.build(outlet_b.mat))

func _server_racks() -> void:
	var bm2 := Geom.plain_material("rack", Color(0.12, 0.13, 0.16), 0.5)
	for n2 in range(26):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var rack := Props.box_mesh(Vector3(0.8, 2.0, 0.6), bm2, Vector3(0, 1.0, 0))
		rack.position = c + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		rack.rotation.y = rng.randi() % 4 * PI / 2.0
		add_child(rack)
		var body := Geom.box_body(Vector3(0.85, 2.0, 0.65))
		body.position = Vector3(0, 1.0, 0)
		rack.add_child(body)
		if rng.randf() < 0.4:
			var led := OmniLight3D.new()
			led.light_color = Color(0.3, 0.8, 1.0)
			led.light_energy = 0.25
			led.omni_range = 1.5
			led.position = Vector3(0, 1.5, 0.4)
			rack.add_child(led)

func _office_deco() -> void:
	if walk_pts.is_empty():
		return
	# 工位：真桌子 + 真转椅。桌子随机朝四个方向，椅子摆在桌子正面、面朝桌子。
	var pb = PropBatch.new()
	for n2 in range(30):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if c.distance_to(player_spawn) < 2.0:
			continue
		var yaw := float(rng.randi() % 4) * PI * 0.5
		var dir := Vector3(sin(yaw), 0, cos(yaw))
		pb.add("prop_desk_metal", c, yaw, true)
		pb.add("prop_office_chair", c + dir * 0.95, yaw + PI, false)
	# 打印机：每台都是几十个网格，只放几台，靠批处理压成几个 draw call
	for n2 in range(3):
		var cp: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if cp.distance_to(player_spawn) < 2.0:
			continue
		pb.add("prop_printer", cp, float(rng.randi() % 4) * PI * 0.5, false)
	# 垃圾桶：金属圆桶，靠墙随意放
	for n2 in range(8):
		var ct: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if ct.distance_to(player_spawn) < 2.0:
			continue
		pb.add("prop_trash_can_metal", ct, rng.randf() * TAU, false)
	pb.flush(self)
	# 售货机（没有对应模型，保留程序化）
	for n2 in range(10):
		var c2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var v := Props.vending(Color(0.55 + rng.randf() * 0.2, 0.6, 0.75))
		v.position = c2 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		add_child(v)
	# 饮水机（没有对应模型，保留程序化）
	for n2 in range(6):
		var c3: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var f := Props.container("fountain", ["almond", "almond"])
		f.position = c3 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		add_child(f)
	# 办公电脑：有的图形界面，有的只有命令行（Wiki: Object 13 办公终端）
	for n2 in range(8):
		var c4: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var os: String = "freedos" if rng.randf() < 0.4 else str(["reactos", "free95", "classic"][rng.randi() % 3])
		var pc := Props.computer(os)
		pc.position = c4 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		pc.rotation.y = rng.randf() * PI * 2
		add_child(pc)

## 走廊挂画：原著里 1930 年代的走廊墙上挂着一幅幅肖像画。
## 只挂在**主廊两侧客房前墙**的走廊面上，位置避开隔墙与门洞，保证不穿模。
## corr_z 是主廊中心线；没有传参数（旧迷宫路径）时直接跳过。
func _hotel_deco(corr_z: Array = [], tw := 0.0, th := 0.0) -> void:
	if corr_z.is_empty() or tw <= 0.0 or th <= 0.0:
		return
	var half := HOTEL_CORRIDOR * 0.5
	var wall_half := 0.11                 # _hotel_wall 墙厚 0.22 的一半
	var frame_mat := Geom.plain_material("hotel_frame", Color(0.24, 0.16, 0.10), 0.7)
	var canvases: Array = []
	for k in range(4):
		# 画芯用暗调（深褐）：走廊本身很亮，浅色画芯会被曝光拉成一片白板
		canvases.append(Geom.plain_material("paint5_%d" % k,
			Color(0.20, 0.15, 0.12) * (0.55 + float(k) * 0.30), 0.95))

	# 确保长廊两侧墙每隔约 6m 有一幅挂画（y=1.6，0.7×0.5）
	var count := 0
	for cz: float in corr_z:
		for side: float in [-1.0, 1.0]:
			var z_near: float = cz + side * half
			var z_far: float = z_near + side * HOTEL_ROOM_D
			if z_far < 1.0 or z_far > th - 1.0 or z_near < 1.0 or z_near > th - 1.0:
				continue
			var inward := Vector3(0, 0, -side)          # 由墙面指向走廊内侧
			var face := cz + side * half - side * wall_half
			var px := 4.0
			while px < tw - 4.0:
				# 锅炉房占了东北角，避开那里
				if not (px > tw - 10.0 and cz > th - 10.0):
					var at := Vector3(px, 1.60, face)
					add_child(Props.box_mesh(Vector3(0.70, 0.50, 0.05), frame_mat, at + inward * 0.025))
					add_child(Props.box_mesh(Vector3(0.58, 0.38, 0.03),
						canvases[count % canvases.size()], at + inward * 0.062))
					count += 1
				px += 6.0

func _decorate_garage() -> void:
	pass

## =====================================================================================
## 空办公室（Level 4）
##
## 和迷宫完全不同的空间逻辑：**正规吊顶网格 + 工位隔间阵列 + 成排日光灯**。
## 迷宫是"窄通道 + 到处是墙"，办公室是"开阔大平层 + 成组的矮隔断"。
## =====================================================================================
func _gen_office() -> void:
	var tw := W * cell
	var th := H * cell
	_init_grid_open()

	# 地板 + 正规吊顶（比走廊高一档，办公室层高更大）
	var fb := _b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	var cb := _b("ceil")
	cb.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.5, th + 1), 8 | 4)
	_commit(Geom.Builder.new(), fb, cb)

	# 外墙：L4 是无限拼贴层，每块都围一圈墙会在块与块之间露出边界，所以跳过。
	var wb := _b("wall")
	if not def.get("infinite", false):
		wb.box(Vector3(-1, 0, -1), Vector3(tw + 1, wall_h, 0), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, th), Vector3(tw + 1, wall_h, th + 1), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, 0), Vector3(0, wall_h, th), 4 | 16 | 32)
		wb.box(Vector3(tw, 0, 0), Vector3(tw + 1, wall_h, th), 4 | 16 | 32)
	# 几道把大平层切开的整墙（但要留出宽通道，不是迷宫）
	var part := Geom.Builder.new()
	part.mat = wb.mat
	for k in range(1, 4):
		var z := th * float(k) / 4.0
		# 每道墙留一个宽口
		var gap := rng.randf_range(0.25, 0.6)
		part.box(Vector3(0, 0, z), Vector3(tw * gap, wall_h, z + 0.2))
		part.box(Vector3(tw * (gap + 0.18), 0, z), Vector3(tw, wall_h, z + 0.2))
	if not part.is_empty():
		var pmi: MeshInstance3D = part.build(part.mat)
		add_child(pmi)
		pmi.add_child(Geom.add_collision(pmi))
	_commit_boxes(wb)

	# 踢脚线：办公层墙脚 10cm 高的深色条
	var baseboard := Geom.Builder.new()
	baseboard.mat = Geom.plain_material("baseboard_office", Color(0.18, 0.18, 0.20), 0.6)
	baseboard.box(Vector3(-1, 0, 0.0), Vector3(tw + 1, 0.10, 0.02))
	baseboard.box(Vector3(-1, 0, th - 0.02), Vector3(tw + 1, 0.10, th))
	baseboard.box(Vector3(0.0, 0, 0), Vector3(0.02, 0.10, th))
	baseboard.box(Vector3(tw - 0.02, 0, 0), Vector3(tw, 0.10, th))
	for k in range(1, 4):
		var z := th * float(k) / 4.0
		var gap := rng.randf_range(0.25, 0.6)
		baseboard.box(Vector3(0, 0, z - 0.02), Vector3(tw * gap, 0.10, z + 0.22))
		baseboard.box(Vector3(tw * (gap + 0.18), 0, z - 0.02), Vector3(tw, 0.10, z + 0.22))
	if not baseboard.is_empty():
		var bmi: MeshInstance3D = baseboard.build(baseboard.mat)
		add_child(bmi)

	# 工位隔间：隔断本身是建筑构件，继续用程序化网格合并；
	# 桌面和转椅换成下载来的真模型，靠 PropBatch 合并成 MultiMesh。
	var cub := Geom.Builder.new()
	cub.mat = wb.mat
	var cubicle_slots: Array = []
	var desk_pb = PropBatch.new()

	for i in range(2, W - 3, 4):
		for j in range(2, H - 3, 4):
			var c := _cell(i, j)
			var h := 1.45    # 矮隔断：能看到对面，和迷宫的实心墙完全不同
			# 一个工位的三面隔断（留一个口进出）
			cub.box(Vector3(c.x - 1.6, 0, c.z - 1.6), Vector3(c.x + 1.6, h, c.z - 1.5))
			cub.box(Vector3(c.x - 1.6, 0, c.z + 1.5), Vector3(c.x + 1.6, h, c.z + 1.6))
			cub.box(Vector3(c.x - 1.6, 0, c.z - 1.6), Vector3(c.x - 1.5, h, c.z + 1.6))
			cubicle_slots.append(c)

			# 办公桌（桌面朝 +Z）+ 转椅（在桌子正面，面朝桌子）
			var d_center := c + Vector3(0, 0, -0.4)
			desk_pb.add("prop_desk_metal", d_center, 0.0, true)
			desk_pb.add("prop_office_chair", d_center + Vector3(0, 0, 0.95), PI, false)

	if not cub.is_empty():
		var cmi: MeshInstance3D = cub.build(cub.mat)
		add_child(cmi)
		cmi.add_child(Geom.add_collision(cmi))
	desk_pb.flush(self)

	# 沿墙每 6 米一个文件柜 (外墙四周与隔墙两侧)：真模型，整批合并
	var cab_pb = PropBatch.new()
	var cab_d := 0.49        # 模型进深，柜背贴墙
	for x in range(4, int(tw - 4.0), 6):
		# 南外墙 (z = 0)：正面朝 +Z
		cab_pb.add("prop_cabinet", Vector3(float(x), 0, 0.05 + cab_d * 0.5), 0.0, true)
		# 北外墙 (z = th)：正面朝 -Z
		cab_pb.add("prop_cabinet", Vector3(float(x), 0, th - 0.05 - cab_d * 0.5), PI, true)
	for z in range(4, int(th - 4.0), 6):
		# 西外墙 (x = 0)：正面朝 +X
		cab_pb.add("prop_cabinet", Vector3(0.05 + cab_d * 0.5, 0, float(z)), PI * 0.5, true)
		# 东外墙 (x = tw)：正面朝 -X
		cab_pb.add("prop_cabinet", Vector3(tw - 0.05 - cab_d * 0.5, 0, float(z)), -PI * 0.5, true)
	# 内隔墙沿线
	for k in range(1, 4):
		var pz := th * float(k) / 4.0
		for x in range(6, int(tw - 6.0), 6):
			cab_pb.add("prop_cabinet", Vector3(float(x), 0, pz + 0.22 + cab_d * 0.5), 0.0, true)
	cab_pb.flush(self)

	# 会议室：在开阔区域布置一间带长会议桌 + 一圈会议椅 + 墙面白板的独立会议室
	var conf_center := _cell(5, 5)
	var conf_table_b := Geom.Builder.new()
	conf_table_b.mat = Geom.plain_material("conf_table_wood", Color(0.38, 0.24, 0.16), 0.65)
	# 长桌 4.2m x 1.4m x 0.74m
	conf_table_b.box(conf_center + Vector3(-2.1, 0.70, -0.7), conf_center + Vector3(2.1, 0.74, 0.7))
	conf_table_b.box(conf_center + Vector3(-1.8, 0, -0.3), conf_center + Vector3(-1.5, 0.70, 0.3))
	conf_table_b.box(conf_center + Vector3(1.5, 0, -0.3), conf_center + Vector3(1.8, 0.70, 0.3))
	conf_table_b.box(conf_center + Vector3(-1.5, 0.32, -0.05), conf_center + Vector3(1.5, 0.38, 0.05))
	var c_tmi: MeshInstance3D = conf_table_b.build(conf_table_b.mat)
	add_child(c_tmi)
	c_tmi.add_child(Geom.add_collision(c_tmi))

	# 会议室一圈椅子 (10 把)：真椅子，朝会议桌
	var conf_pb = PropBatch.new()
	for side_k in range(4):
		var x_off := -1.5 + float(side_k) * 1.0
		conf_pb.add("prop_chair_school", conf_center + Vector3(x_off, 0, -1.05), 0.0, false)
		conf_pb.add("prop_chair_school", conf_center + Vector3(x_off, 0, 1.05), PI, false)
	conf_pb.add("prop_chair_school", conf_center + Vector3(-2.4, 0, 0), PI * 0.5, false)
	conf_pb.add("prop_chair_school", conf_center + Vector3(2.4, 0, 0), -PI * 0.5, false)
	conf_pb.flush(self)

	# 会议室墙面白板：真模型，挂在 0.95 米高（不是落地家具，所以不落地）
	_spawn_model("prop_whiteboard", conf_center + Vector3(0, 0.95, -3.2), false, 0.0)

	# 每个区域两台饮水机 (共4个分区，总计8台)：真模型
	var cooler_pb = PropBatch.new()
	for zone_idx in range(4):
		var z_min := th * float(zone_idx) / 4.0
		var z_max := th * float(zone_idx + 1) / 4.0
		for m in range(2):
			var wx := tw * (0.30 if m == 0 else 0.70)
			var wz := (z_min + z_max) * 0.5 + float(m - 0.5) * 4.0
			cooler_pb.add("prop_water_cooler", Vector3(wx, 0, wz), rng.randf() * TAU, true)
	cooler_pb.flush(self)

	# 挑选重点工位摆放精细 CRT 终端
	cubicle_slots.shuffle()
	for k in range(mini(6, cubicle_slots.size())):
		var hc: Vector3 = cubicle_slots[k]
		if ModelsDB.has("user_crt"):
			var pc_node := _spawn_model("user_crt", hc + Vector3(0, 0.74, -0.4), false)
			if pc_node:
				pc_node.rotation.y = 0.0

	# 日光灯：成排规则分布，适度照明避免过曝
	for i in range(3, W - 1, 4):
		for j in range(3, H - 1, 4):
			var lamp := _make_light(_cell(i, j) + Vector3(0, wall_h - 0.35, 0), false)
			lamp.light_energy = float(def.get("light_e", 2.0))
			lamp.omni_range = cell * 2.0

	# 可走点：整个平层（避开隔断中心）
	for i in range(W):
		for j in range(H):
			walk_pts.append(_cell(i, j))

	# 补齐办公室陈设（售货机、战利品喷泉、电脑终端）
	_office_deco()

	# 天花通风口 + 管道
	_pipes()
	spawn_cell = _cell(2, 2)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 管道层（Level 2）
##
## 空间逻辑：**窄通道网格 + 头顶密集管网 + 蒸汽阀**。
## 比迷宫更规整（走廊都是直的、等宽），但天花板极低、管道压到头顶。
## =====================================================================================
func _gen_pipes() -> void:
	var tw := W * cell
	var th := H * cell
	_init_grid_open()

	var fb := _b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	# 管道层天花板是**金属格栅**感，颜色偏暗
	var cb := _b("ceil")
	cb.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.4, th + 1), 8 | 4)
	_commit(Geom.Builder.new(), fb, cb)

	# ---- 规整的走廊网格 ----
	# 横竖每 3 格一条通道，通道交叉成网格；通道以外的格子是实心墙。
	# 上一版这里是错的：写了个空的双层循环（内层只 pass），
	# 然后横向隔墙一刀切满整宽、没留门洞 —— 结果整层被切成互不相通的死巷，
	# 出生点正好落在墙里，画面全黑。这一版用 grid 先算好通道，再按格建墙。
	var is_corridor := func(i: int, j: int) -> bool:
		return (i % 3 == 1) or (j % 3 == 1)

	# 先把通道标出来，非通道格子从 walk_pts 里排除
	for i in range(W):
		for j in range(H):
			grid[i][j] = is_corridor.call(i, j)

	var wb := _b("wall")
	# 实心墙块
	for i in range(W):
		for j in range(H):
			if grid[i][j]:
				continue
			var c := _cell(i, j)
			wb.box(Vector3(c.x - cell * 0.5, 0, c.z - cell * 0.5),
				Vector3(c.x + cell * 0.5, wall_h, c.z + cell * 0.5))
	# 外墙：无限延伸的层**不能**有外墙 —— 每块拼贴都围一圈的话，
	# 玩家走一段就撞墙，"无限"是假的。边界由拼贴本身衔接。
	if not def.get("infinite", false):
		wb.box(Vector3(-1, 0, -1), Vector3(tw + 1, wall_h, 0), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, th), Vector3(tw + 1, wall_h, th + 1), 4 | 16 | 32)
		wb.box(Vector3(-1, 0, 0), Vector3(0, wall_h, th), 4 | 16 | 32)
		wb.box(Vector3(tw, 0, 0), Vector3(tw + 1, wall_h, th), 4 | 16 | 32)
	_commit_boxes(wb)

	# 头顶密集管网：横竖都有，压得很低
	_pipes()
	# 阀门与压力表（用配电箱顶替）
	for k in range(int(W * H * 0.02)):
		var ci := rng.randi_range(1, W - 2)
		var cj := rng.randi_range(1, H - 2)
		if not grid[ci][cj]:
			continue
		if ModelsDB.has("utility_box"):
			_spawn_model("utility_box", _cell(ci, cj))
	# 灯：铺在通道上（通道格 = i%3==1 或 j%3==1）
	for i in range(W):
		for j in range(H):
			if not grid[i][j]:
				continue
			if (i % 3 == 1) and (j % 3 == 1):
				var lamp := _make_light(_cell(i, j) + Vector3(0, wall_h - 0.35, 0), true)
				lamp.light_color = def.get("light_col", Color(1.0, 0.85, 0.63))
				lamp.light_energy *= 1.5
				lamp.omni_range *= 1.5

	# 可走点 = 通道格
	for i in range(W):
		for j in range(H):
			if grid[i][j]:
				walk_pts.append(_cell(i, j))
	# 出生点必须落在通道里
	_set_spawn_on_walkable(2, 2)
	# 出生点给一盏亮灯，保证睁眼看得见
	_make_light(player_spawn + Vector3(0, wall_h - 0.4, 0), true)

## 把出生点放到离 (i0,j0) 最近的可走格上（避免出生在墙里）
func _set_spawn_on_walkable(i0: int, j0: int) -> void:
	var best := Vector3.INF
	var bd := 1e9
	for wp: Vector3 in walk_pts:
		var d := wp.distance_to(_cell(i0, j0))
		if d < bd:
			bd = d
			best = wp
	if best == Vector3.INF:
		best = _cell(clampi(i0, 0, W - 1), clampi(j0, 0, H - 1))
	spawn_cell = best
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## 把 grid 初始化成全开放的 W x H（自定义生成器的公共前置）
func _init_grid_open() -> void:
	grid.clear()
	grid.resize(W)
	for i in range(W):
		var col: Array = []
		col.resize(H)
		col.fill(true)
		grid[i] = col
	walk_pts.clear()

## 所有自定义生成器共用的"地板 + 天花 + 四面外墙"
func _shell(ceil_kind := "", ceil_h_add := 0.5) -> Dictionary:
	var tw := W * cell
	var th := H * cell
	var fb := _b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	var cb: Geom.Builder = null
	if ceil_kind != "__none__":
		cb = _b("ceil")
		if ceil_kind != "":
			# 吊顶覆盖：车站/工业走真实贴图；木质吊顶没有对应素材，仍走程序化
			var cc: Color = def.get("col_ceil", Color(0.8, 0.8, 0.7))
			match ceil_kind:
				"tile":
					cb.mat = _pbr("dirty_tiles", 1.5, cc)
				"concrete":
					cb.mat = _pbr("concrete_slab_wall_02", 2.0, cc)
				_:
					cb.mat = Geom.pbr(ceil_kind, cc, rng.randi())
		cb.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + ceil_h_add, th + 1), 8 | 4)
	_commit(Geom.Builder.new(), fb, cb if cb else Geom.Builder.new())
	# 无限延伸的层**不建外墙**：每块都围一圈墙的话，块与块之间会出现一道
	# 贯穿整个场景的墙，一眼就看出边界了。
	if bool(def.get("infinite", false)) or bool(get_meta("is_tile", false)):
		return {"wall": _b("wall"), "tw": tw, "th": th}
	var wb := _b("wall")
	wb.box(Vector3(-1, 0, -1), Vector3(tw + 1, wall_h, 0), 4 | 16 | 32)
	wb.box(Vector3(-1, 0, th), Vector3(tw + 1, wall_h, th + 1), 4 | 16 | 32)
	wb.box(Vector3(-1, 0, 0), Vector3(0, wall_h, th), 4 | 16 | 32)
	wb.box(Vector3(tw, 0, 0), Vector3(tw + 1, wall_h, th), 4 | 16 | 32)
	return {"wall": wb, "tw": tw, "th": th}

## 把坐标夹回关卡范围内。
##
## 为什么需要：外墙能挡住走路，但 /tp、切出、飞行模式、被实体击退都可能把玩家
## 送到边界外 —— 那里没有地板，玩家就一直往下掉，看起来像"掉进虚空"。
## 所以除了外墙，还需要一个硬夹取。
func clamp_to_bounds(p: Vector3, margin := 0.6) -> Vector3:
	var tw := W * cell
	var th := H * cell
	return Vector3(
		clampf(p.x, margin, tw - margin),
		p.y,
		clampf(p.z, margin, th - margin))

## 关卡的世界包围盒（用于判断"是否掉出去了"）
func world_bounds() -> AABB:
	return AABB(Vector3(0, -2.0, 0), Vector3(W * cell, 40.0, H * cell))

## 这一层的"地板高度"，掉到它下面一段就说明掉出世界了
func fall_limit_y() -> float:
	return -12.0

## 把一批 box 请求合成一个带碰撞的 MeshInstance
func _commit_boxes(b: Geom.Builder) -> void:
	if b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	add_child(mi)
	mi.add_child(Geom.add_collision(mi))

## 出生点旁放合成台之前，先保证玩家不会掉出世界 —— 无限层由拼贴保证。
func is_infinite() -> bool:
	return bool(def.get("infinite", false))

## =====================================================================================
## 恐怖酒店（Level 5）—— 忠于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-5「Terror Hotel」）：
##   · 1930 年代风格的无尽酒店，**洁净得不自然**（无灰尘、无指纹、无生命迹象）
##   · 长直走廊，两侧是成排的客房，房门上有房号
##   · 昏暗、暖色、旧地毯；肩拍/低语/画像注视等超自然现象
##   · 锅炉房通往下一层
##
## 空间逻辑（重写要点）：
##   原实现只画了"长墙 + 门洞"，**根本没有房间** —— 走廊两侧是通的，
##   家具又放在走廊中心，所以看着不像宾馆。现在按 4 米模数做真正的：
##     走廊(4m) ─ 客房(4m×5m) ─ 隔墙 ─ 客房 … 两侧对称，每人一个独立房间
##   并接上 CC0 模块化建筑套件（OpenGameArt「backrooms builder kit」），
##   墙/地/顶/踢脚线/吊灯都是真模型；找不到就回退程序化方块。
##
## 结构：
##   横向主廊 × rows（贯通）
##   纵向支廊 × cols（把主廊连起来，形成网格）
##   客房：主廊两侧，每 5 米一间，带 0.8 米窗洞和门框、房号牌
##   大堂：出生点附近一片开阔区（前台 + 沙发 + 吊灯）
##   锅炉房：角落一个小间，里面有通往下一层的门
## =====================================================================================

## 宾馆模数（米）。走廊/客房的进深都用它，和模块套件的 2/4 米制式对齐。
const HOTEL_U := 4.0
const HOTEL_CORRIDOR := 5.0     # 走廊净宽
const HOTEL_ROOM_D := 5.0       # 客房进深
const HOTEL_ROOM_W := 4.0       # 客房开间
const HOTEL_DOOR_W := 1.0       # 门洞宽
const HOTEL_DOOR_H := 2.2

## 摆一个模块化套件部件。没有该模型就什么都不做（调用方负责回退）。
## rot_y / scl 可选。返回节点或 null。
func _kit(part: String, pos: Vector3, rot_y := 0.0, scl := 1.0) -> Node3D:
	if not ModelsDB.has(part):
		return null
	var r: Dictionary = ModelsDB.spawn(part)
	var nd = r.get("node")
	if nd == null:
		return null
	var n := nd as Node3D
	n.position = pos
	if rot_y != 0.0:
		n.rotate_y(rot_y)
	if not is_equal_approx(scl, 1.0):
		n.scale = Vector3(scl, scl, scl)
	add_child(n)
	return n

## 把一段墙拼出来：优先用套件模块，没有就回退成一个 box。
## a..b 是这段墙的世界坐标（同一水平线），h 是墙高。
## dir 是墙的"厚度方向"（'x' 或 'z'），已废弃（自动从 a→b 推断），保留是为了兼容旧调用。
func _hotel_wall(a: Vector3, b: Vector3, h: float, _dir := "", thick := 0.22,
		holes: Array = [], builder_in: Geom.Builder = null) -> void:
	var total := a.distance_to(b)
	if total < 0.01:
		return
	var fwd := (b - a).normalized()
	var axis_x := absf(fwd.x) > absf(fwd.z)

	# 先算出所有"实体段"（挖掉门洞后的区间）
	var segs: Array = []
	if holes.is_empty():
		segs.append([0.0, total])
	else:
		var cuts: Array = [[0.0, total]]
		for hl in holes:
			var t0 := float(hl.get("t0", 0.0))
			var t1 := float(hl.get("t1", 0.0))
			var nxt: Array = []
			for c in cuts:
				var c0 := float(c[0])
				var c1 := float(c[1])
				if t1 <= c0 or t0 >= c1:
					nxt.append(c)
					continue
				if t0 > c0:
					nxt.append([c0, t0])
				if t1 < c1:
					nxt.append([t1, c1])
			cuts = nxt
		segs = cuts

	# 逐段落地加入 Builder（避免为每道墙 new 一个 MeshInstance3D）
	var fb: Geom.Builder = builder_in if builder_in != null else Geom.Builder.new()
	if builder_in == null:
		fb.mat = _wall_mat()
	for sg in segs:
		var t0 := float(sg[0])
		var t1 := float(sg[1])
		var L := t1 - t0
		if L < 0.05:
			continue
		var mid := a + fwd * ((t0 + t1) * 0.5)
		var half := thick * 0.5
		if axis_x:
			fb.box(Vector3(mid.x - L * 0.5, 0, mid.z - half),
				Vector3(mid.x + L * 0.5, h, mid.z + half))
		else:
			fb.box(Vector3(mid.x - half, 0, mid.z - L * 0.5),
				Vector3(mid.x + half, h, mid.z + L * 0.5))

	if builder_in == null and not fb.is_empty():
		_commit_boxes(fb)

## 宾馆用的墙面材质（走 L5 的 plaster 灰泥）
func _wall_mat() -> Material:
	return _b("wall").mat

## 一间客房的家具：床 + 床头柜 + 壁灯 + 挂画。
## side 是房间相对走廊的方位（+1 在走廊 z+ 侧，-1 在 z- 侧）。
func _hotel_room_furniture(center: Vector3, side: float, num: int, pb = null) -> void:
	var bed_pos := center + Vector3(0, 0, side * (HOTEL_ROOM_D * 0.5 - 1.2))
	var ns_pos := bed_pos + Vector3(1.35, 0, side * 0.55)
	var is_hero := (num % 36 == 1)
	# 床：长边沿 Z、床头贴房间外侧墙。GothicBed 的床头板在模型 -Z 端，
	# 所以房间在走廊 +Z 侧时要把床转 180 度，床头才朝着外侧墙。
	var bed_yaw := PI if side > 0.0 else 0.0
	if pb != null:
		pb.add("prop_bed", bed_pos, bed_yaw, true)
		pb.add("prop_nightstand", ns_pos, bed_yaw, false)
	else:
		# 没给批处理器时退回单体生成（一般用不到，留着防调用方漏参数）
		_spawn_model("prop_bed", bed_pos, true, bed_yaw)
		_spawn_model("prop_nightstand", ns_pos, false, bed_yaw)

	if is_hero:
		# 套房：床尾散着行李箱，墙角一盏落地灯
		if pb != null:
			pb.add("prop_suitcase", bed_pos + Vector3(0, 0, -side * 1.35), 0.0, false)
			pb.add("prop_floor_lamp", center + Vector3(-1.55, 0, side * 1.4), 0.0, false)
		var l := OmniLight3D.new()
		l.position = center + Vector3(0, 1.9, side * (HOTEL_ROOM_D * 0.5 - 0.25))
		l.light_color = Color(1.0, 0.82, 0.58)
		l.light_energy = 0.55
		l.omni_range = 4.2
		l.shadow_enabled = false
		add_child(l)

		var art := center + Vector3(-HOTEL_ROOM_W * 0.5 + 0.16, 1.6, side * (HOTEL_ROOM_D * 0.5 - 2.4))
		for an in ["blend_frame", "blend_frame2"]:
			if ModelsDB.has(an):
				var ad := _spawn_model(an, art, false)
				if ad != null:
					ad.rotate_y(PI * 0.5)
				break

## 客房门：门框 + 门板 + 房号牌
func _hotel_room_door(pos: Vector3, side: float, num: int, frame_b: Geom.Builder = null, door_b: Geom.Builder = null) -> void:
	var h := HOTEL_DOOR_H
	var w := HOTEL_DOOR_W
	var z := pos.z
	var fb: Geom.Builder = frame_b if frame_b != null else Geom.Builder.new()
	if frame_b == null:
		fb.mat = Geom.plain_material("hoteldoorframe", Color(0.30, 0.22, 0.15), 0.85)
	fb.box(Vector3(pos.x - w * 0.5 - 0.09, 0, z - 0.13), Vector3(pos.x - w * 0.5, h, z + 0.13))
	fb.box(Vector3(pos.x + w * 0.5, 0, z - 0.13), Vector3(pos.x + w * 0.5 + 0.09, h, z + 0.13))
	fb.box(Vector3(pos.x - w * 0.5 - 0.09, h, z - 0.13), Vector3(pos.x + w * 0.5 + 0.09, h + 0.18, z + 0.13))
	if frame_b == null:
		_commit_boxes(fb)

	var floor_no := 1 + (num / 40)
	var room_no := 100 * floor_no + (num % 40) + 1
	var is_hero_room := (num % 36 == 1)
	if is_hero_room:
		var d = Props.exit_door("wood", "", rng)
		if d != null:
			d.position = Vector3(pos.x, 0, z + float(side) * 0.02)
			add_child(d)
		var lab := Props.make_label3d(str(room_no), 30, Color(0.92, 0.86, 0.66))
		lab.position = Vector3(pos.x, h + 0.34, z)
		add_child(lab)
	else:
		var db: Geom.Builder = door_b if door_b != null else Geom.Builder.new()
		if door_b == null:
			db.mat = Geom.plain_material("hoteldoor_leaf", Color(0.38, 0.26, 0.18), 0.75)
		db.box(Vector3(pos.x - w * 0.48, 0.02, z - 0.04), Vector3(pos.x + w * 0.48, h - 0.02, z + 0.04))
		if door_b == null:
			_commit_boxes(db)
		var lab := Props.make_label3d(str(room_no), 22, Color(0.72, 0.62, 0.42))
		lab.position = Vector3(pos.x, h + 0.28, z)
		add_child(lab)

## 大堂：出生点附近的开阔区，前台 + 沙发 + 挂牌 + 6m 挑高水晶吊灯 + 6×8 钥匙格架
func _hotel_lobby(origin: Vector3) -> void:
	var desk := origin + Vector3(0, 0, HOTEL_CORRIDOR * 0.5 + 1.2)
	var db := Geom.Builder.new()
	db.mat = Geom.plain_material("hoteldesk", Color(0.35, 0.24, 0.15), 0.8)
	db.box(desk - Vector3(2.2, 0, 0.45), desk + Vector3(2.2, 1.1, 0.45))
	_commit_boxes(db)
	var sign_lab := Props.make_label3d("RECEPTION", 40, Color(0.95, 0.82, 0.45))
	sign_lab.position = desk + Vector3(0, 2.4, 0.0)
	add_child(sign_lab)
	# 休息区：真沙发 + 茶几 + 落地灯 + 散在地上的行李箱（原来这里是一堆盒子）
	var sofa := origin + Vector3(0, 0, -1.6)
	if ModelsDB.has("prop_sofa"):
		_spawn_model("prop_sofa", sofa, true, 0.0)
	else:
		var sb := Geom.Builder.new()
		sb.mat = Geom.plain_material("hotelsofa", Color(0.32, 0.16, 0.14), 0.95)
		sb.box(sofa - Vector3(1.1, 0, 0.45), Vector3(sofa.x + 1.1, 0.45, sofa.z + 0.45))
		sb.box(sofa - Vector3(1.1, 0, 0.45), Vector3(sofa.x + 1.1, 0.85, sofa.z - 0.25))
		_commit_boxes(sb)
	_spawn_model("prop_coffee_table", origin + Vector3(0, 0, -0.4), true, 0.0)
	_spawn_model("prop_floor_lamp", origin + Vector3(1.9, 0, -1.9), false, 0.0)
	_spawn_model("prop_suitcase", origin + Vector3(-1.6, 0, -1.5), 0.0, false)
	_hotel_light(origin + Vector3(0, wall_h - 0.5, 1.5), 1.2)
	var rug := Geom.Builder.new()
	rug.mat = _pbr("caban", 2.0, Color(0.42, 0.16, 0.14))
	rug.box(origin + Vector3(-4.0, 0.016, -2.0), origin + Vector3(4.0, 0.03, 4.0))
	_commit_boxes(rug)

	# 大堂天花板挑高到 6m + 中央水晶吊灯
	var lobby_ceil_h := 6.0
	var high_ceil_mat := StandardMaterial3D.new()
	high_ceil_mat.albedo_color = Color(0.58, 0.52, 0.44)
	high_ceil_mat.roughness = 0.85
	var high_ceil := Props.box_mesh(Vector3(10.0, 0.25, 10.0), high_ceil_mat,
		Vector3(origin.x + 1.0, lobby_ceil_h + 0.125, origin.z + 1.0))
	add_child(high_ceil)
	var upper_wall_b := Geom.Builder.new()
	upper_wall_b.mat = _wall_mat()
	upper_wall_b.box(Vector3(origin.x - 4.0, wall_h, origin.z - 4.0), Vector3(origin.x + 6.0, lobby_ceil_h, origin.z - 3.78))
	upper_wall_b.box(Vector3(origin.x - 4.0, wall_h, origin.z + 5.78), Vector3(origin.x + 6.0, lobby_ceil_h, origin.z + 6.0))
	upper_wall_b.box(Vector3(origin.x - 4.0, wall_h, origin.z - 4.0), Vector3(origin.x - 3.78, lobby_ceil_h, origin.z + 6.0))
	upper_wall_b.box(Vector3(origin.x + 5.78, wall_h, origin.z - 4.0), Vector3(origin.x + 6.0, lobby_ceil_h, origin.z + 6.0))
	_commit_boxes(upper_wall_b)

	var chand_pos := origin + Vector3(0.0, 0.0, 1.0)
	var rod_mat := StandardMaterial3D.new()
	rod_mat.albedo_color = Color(0.78, 0.64, 0.28)
	rod_mat.metallic = 0.85
	rod_mat.roughness = 0.25
	var rod_mi := MeshInstance3D.new()
	var rod_cyl := CylinderMesh.new()
	rod_cyl.top_radius = 0.03
	rod_cyl.bottom_radius = 0.03
	rod_cyl.height = 1.8
	rod_mi.mesh = rod_cyl
	rod_mi.material_override = rod_mat
	rod_mi.position = chand_pos + Vector3(0.0, lobby_ceil_h - 0.9, 0.0)
	add_child(rod_mi)

	var crystal_mat := StandardMaterial3D.new()
	crystal_mat.albedo_color = Color(1.0, 0.95, 0.82)
	crystal_mat.roughness = 0.12
	crystal_mat.metallic = 0.35
	crystal_mat.emission_enabled = true
	crystal_mat.emission = Color(1.0, 0.88, 0.62)
	crystal_mat.emission_energy_multiplier = 0.75
	var crystal_sphere := SphereMesh.new()
	crystal_sphere.radius = 0.12
	crystal_sphere.height = 0.24
	var crystal_count := 8
	for ci in range(crystal_count):
		var ang := float(ci) * TAU / float(crystal_count)
		var c_mi := MeshInstance3D.new()
		c_mi.mesh = crystal_sphere
		c_mi.material_override = crystal_mat
		c_mi.position = chand_pos + Vector3(cos(ang) * 0.65, lobby_ceil_h - 1.8, sin(ang) * 0.65)
		add_child(c_mi)

	var chand_light := OmniLight3D.new()
	chand_light.position = chand_pos + Vector3(0.0, lobby_ceil_h - 2.0, 0.0)
	chand_light.light_color = Color(1.0, 0.86, 0.64)
	chand_light.light_energy = 1.5
	chand_light.omni_range = 12.0
	add_child(chand_light)

	# 钥匙格架：前台背后一整面墙的木格架，BoxMesh 排成 6×8 的格子（横向 6 列、纵向 8 行）
	var rack_mat := StandardMaterial3D.new()
	rack_mat.albedo_color = Color(0.28, 0.18, 0.11)
	rack_mat.roughness = 0.78
	var rack_center := desk + Vector3(0.0, 0.0, 1.15)
	var rack_w := 2.7
	var rack_h := 1.92
	var rack_y0 := 0.75
	var cols_n := 6
	var rows_n := 8
	var back_wall := Props.box_mesh(Vector3(rack_w + 0.16, rack_h + 0.16, 0.06), rack_mat,
		rack_center + Vector3(0.0, rack_y0 + rack_h * 0.5, 0.08))
	add_child(back_wall)
	for col_i in range(cols_n + 1):
		var gx := -rack_w * 0.5 + float(col_i) * (rack_w / float(cols_n))
		var v_bar := Props.box_mesh(Vector3(0.03, rack_h, 0.16), rack_mat,
			rack_center + Vector3(gx, rack_y0 + rack_h * 0.5, 0.0))
		add_child(v_bar)
	for row_i in range(rows_n + 1):
		var gy := rack_y0 + float(row_i) * (rack_h / float(rows_n))
		var h_bar := Props.box_mesh(Vector3(rack_w, 0.03, 0.16), rack_mat,
			rack_center + Vector3(0.0, gy, 0.0))
		add_child(h_bar)

## Beverly Room 宴会厅：大堂旁 20m × 12m 开敞空间，3 张长条宴会桌 + 烛台 + 舞台 + 三角钢琴
func _hotel_ballroom(origin: Vector3) -> void:
	var bw := 20.0
	var bd := 12.0
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.32, 0.12, 0.12)
	floor_mat.roughness = 0.88
	var floor_mi := Props.box_mesh(Vector3(bw, 0.02, bd), floor_mat, origin + Vector3(0.0, 0.045, 0.0))
	add_child(floor_mi)

	var sign_lab := Props.make_label3d("THE BEVERLY ROOM", 32, Color(0.90, 0.78, 0.46))
	sign_lab.position = origin + Vector3(-bw * 0.5 + 0.4, 2.55, 0.0)
	add_child(sign_lab)

	# 3 张长条宴会桌：浅色（米白）扁 BoxMesh 桌布 + 深色桌腿 + 每桌 3 个烛台
	var cloth_mat := StandardMaterial3D.new()
	cloth_mat.albedo_color = Color(0.94, 0.91, 0.84)
	cloth_mat.roughness = 0.86
	var leg_mat := StandardMaterial3D.new()
	leg_mat.albedo_color = Color(0.20, 0.13, 0.08)
	leg_mat.roughness = 0.78
	var candle_mat := StandardMaterial3D.new()
	candle_mat.albedo_color = Color(0.85, 0.74, 0.42)
	candle_mat.metallic = 0.65
	candle_mat.roughness = 0.35
	var candle_cyl := CylinderMesh.new()
	candle_cyl.top_radius = 0.025
	candle_cyl.bottom_radius = 0.04
	candle_cyl.height = 0.22

	for ti in range(3):
		var tz := (float(ti) - 1.0) * 3.4
		var tpos := origin + Vector3(-2.2, 0.0, tz)
		# 米白扁 BoxMesh 桌布（带下垂裙边感）
		var cloth_top := Props.box_mesh(Vector3(5.6, 0.16, 1.25), cloth_mat, tpos + Vector3(0.0, 0.72, 0.0))
		add_child(cloth_top)
		# 4 根深色桌腿
		for lx in [-2.45, 2.45]:
			for lz in [-0.48, 0.48]:
				var leg := Props.box_mesh(Vector3(0.10, 0.68, 0.10), leg_mat, tpos + Vector3(lx, 0.34, lz))
				add_child(leg)
		var tbody := Geom.box_body(Vector3(5.6, 0.80, 1.25))
		tbody.position = tpos + Vector3(0.0, 0.40, 0.0)
		add_child(tbody)

		# 每张桌上 3 个烛台：细圆柱 + 顶端橙色小 OmniLight3D（light_energy < 0.5，omni_range ≈ 3m）
		for ci in range(3):
			var cx := (float(ci) - 1.0) * 1.8
			var cpos := tpos + Vector3(cx, 0.80, 0.0)
			var c_mi := MeshInstance3D.new()
			c_mi.mesh = candle_cyl
			c_mi.material_override = candle_mat
			c_mi.position = cpos + Vector3(0.0, 0.11, 0.0)
			add_child(c_mi)

			var cl := OmniLight3D.new()
			cl.position = cpos + Vector3(0.0, 0.26, 0.0)
			cl.light_color = Color(1.0, 0.58, 0.22)
			cl.light_energy = 0.38
			cl.omni_range = 3.0
			add_child(cl)

	# 一端舞台：抬高 0.4m 的平台，深色木纹色
	var stage_mat := StandardMaterial3D.new()
	stage_mat.albedo_color = Color(0.24, 0.15, 0.09)
	stage_mat.roughness = 0.65
	var stage_pos := origin + Vector3(bw * 0.5 - 2.8, 0.0, 0.0)
	var stage_mi := Props.box_mesh(Vector3(4.6, 0.4, 8.4), stage_mat, stage_pos + Vector3(0.0, 0.2, 0.0))
	add_child(stage_mi)
	var stage_body := Geom.box_body(Vector3(4.6, 0.4, 8.4))
	stage_body.position = stage_pos + Vector3(0.0, 0.2, 0.0)
	add_child(stage_body)

	# 舞台上一架三角钢琴：用 BoxMesh 拼出轮廓（琴身 + 掀起的琴盖 + 三个琴腿），深黑
	var piano_mat := StandardMaterial3D.new()
	piano_mat.albedo_color = Color(0.05, 0.05, 0.06)
	piano_mat.roughness = 0.22
	piano_mat.metallic = 0.15
	var keys_mat := StandardMaterial3D.new()
	keys_mat.albedo_color = Color(0.92, 0.90, 0.84)
	keys_mat.roughness = 0.35
	var ppos := stage_pos + Vector3(-0.2, 0.4, 0.0)
	# 三个琴腿
	var leg_offsets := [
		Vector3(-0.72, 0.34, -0.58),
		Vector3(-0.72, 0.34, 0.58),
		Vector3(0.82, 0.34, 0.0),
	]
	for lo in leg_offsets:
		add_child(Props.box_mesh(Vector3(0.09, 0.68, 0.09), piano_mat, ppos + lo))
	# 琴身（前宽体 + 后收窄琴尾 + 琴键条）
	add_child(Props.box_mesh(Vector3(1.10, 0.36, 1.44), piano_mat, ppos + Vector3(-0.32, 0.86, 0.0)))
	add_child(Props.box_mesh(Vector3(0.95, 0.34, 0.96), piano_mat, ppos + Vector3(0.55, 0.85, -0.16)))
	add_child(Props.box_mesh(Vector3(0.24, 0.07, 1.28), keys_mat, ppos + Vector3(-0.96, 0.78, 0.0)))
	# 掀起的琴盖 + 撑杆
	var lid := Props.box_mesh(Vector3(1.85, 0.04, 1.38), piano_mat, ppos + Vector3(0.06, 1.36, 0.0))
	lid.rotation.x = 0.50
	add_child(lid)
	var prop_stick := Props.box_mesh(Vector3(0.03, 0.50, 0.03), piano_mat, ppos + Vector3(-0.28, 1.24, 0.46))
	prop_stick.rotation.x = -0.22
	add_child(prop_stick)
	var p_body := Geom.box_body(Vector3(2.1, 1.5, 1.5))
	p_body.position = ppos + Vector3(0.0, 0.75, 0.0)
	add_child(p_body)

	# 宴会厅灯光整体比走廊暗一档（走廊为 1.1~1.35，这里给 0.45）
	_hotel_light(origin + Vector3(-4.0, wall_h - 0.4, 0.0), 0.45)
	_hotel_light(origin + Vector3(4.5, wall_h - 0.4, 0.0), 0.45)

## 电梯：黄铜双开滑动门板（中间留 2cm 缝）+ 门楣微弱自发光楼层指示牌 + 通往 L3 出口
func _hotel_elevator(pos: Vector3, rot_y := 0.0) -> void:
	var target := "L3"
	for e in def.get("exits", []):
		if str(e.get("kind", "")) == "elevator":
			target = Game.resolve_exit_target(str(def.get("id", "L5")), e)
			break
	var ev := Props.passage("elevator", target)
	ev.position = pos
	ev.rotation.y = rot_y
	add_child(ev)

	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.76, 0.60, 0.26)
	brass_mat.metallic = 0.85
	brass_mat.roughness = 0.30
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.48, 0.36, 0.16)
	frame_mat.metallic = 0.75
	frame_mat.roughness = 0.40

	var door_h := 2.20
	var leaf_w := 0.74
	var gap := 0.02
	var off_x := leaf_w * 0.5 + gap * 0.5
	# 双开滑动门板（两块 BoxMesh，中间留 2cm = 0.02m 缝）
	ev.add_child(Props.box_mesh(Vector3(leaf_w, door_h, 0.08), brass_mat, Vector3(-off_x, door_h * 0.5, 0.04)))
	ev.add_child(Props.box_mesh(Vector3(leaf_w, door_h, 0.08), brass_mat, Vector3(off_x, door_h * 0.5, 0.04)))
	# 黄铜门框
	ev.add_child(Props.box_mesh(Vector3(0.10, door_h + 0.16, 0.16), frame_mat, Vector3(-(leaf_w + gap * 0.5 + 0.05), (door_h + 0.16) * 0.5, 0.04)))
	ev.add_child(Props.box_mesh(Vector3(0.10, door_h + 0.16, 0.16), frame_mat, Vector3(leaf_w + gap * 0.5 + 0.05, (door_h + 0.16) * 0.5, 0.04)))
	ev.add_child(Props.box_mesh(Vector3(leaf_w * 2.0 + gap + 0.20, 0.16, 0.16), frame_mat, Vector3(0.0, door_h + 0.08, 0.04)))

	# 门楣：发光楼层指示牌（小 BoxMesh + 微弱自发光材质，不开 OmniLight3D）
	var ind_mat := StandardMaterial3D.new()
	ind_mat.albedo_color = Color(0.95, 0.78, 0.38)
	ind_mat.emission_enabled = true
	ind_mat.emission = Color(1.0, 0.76, 0.32)
	ind_mat.emission_energy_multiplier = 0.55
	ev.add_child(Props.box_mesh(Vector3(0.46, 0.18, 0.08), ind_mat, Vector3(0.0, door_h + 0.25, 0.08)))

## 锅炉房：角落一个小间，里面有通往下一层的门（原著线索）+ 铸铁管道 + 立式圆筒锅炉 + 红光闪烁
func _hotel_boiler_room(origin: Vector3) -> void:
	var room := Vector3(6.0, 0, 6.0)
	_hotel_wall(origin, origin + Vector3(room.x, 0, 0), wall_h)
	_hotel_wall(origin + Vector3(0, 0, room.z), origin + Vector3(room.x, 0, room.z), wall_h)
	_hotel_wall(origin, origin + Vector3(0, 0, room.z), wall_h)
	_hotel_wall(origin + Vector3(room.x, 0, 0), origin + Vector3(room.x, 0, room.z), wall_h,
		"z", 0.22, [{"t0": 2.4, "t1": 3.6}])
	var c := origin + Vector3(2.0, 0, 3.0)

	# 锅炉：CylinderMesh 立式圆筒（直径 1.6m -> 半径 0.8m，高 2.6m），锈红棕色 + 顶部排气管
	var boiler_mat := StandardMaterial3D.new()
	boiler_mat.albedo_color = Color(0.46, 0.20, 0.13)
	boiler_mat.roughness = 0.78
	boiler_mat.metallic = 0.45
	var boiler_mi := MeshInstance3D.new()
	var boiler_cyl := CylinderMesh.new()
	boiler_cyl.top_radius = 0.8
	boiler_cyl.bottom_radius = 0.8
	boiler_cyl.height = 2.6
	boiler_mi.mesh = boiler_cyl
	boiler_mi.material_override = boiler_mat
	boiler_mi.position = c + Vector3(0.0, 1.3, 0.0)
	add_child(boiler_mi)
	var boiler_body := Geom.box_body(Vector3(1.6, 2.6, 1.6))
	boiler_body.position = c + Vector3(0.0, 1.3, 0.0)
	add_child(boiler_body)

	var exhaust_mi := MeshInstance3D.new()
	var exhaust_cyl := CylinderMesh.new()
	exhaust_cyl.top_radius = 0.18
	exhaust_cyl.bottom_radius = 0.18
	exhaust_cyl.height = 0.6
	exhaust_mi.mesh = exhaust_cyl
	exhaust_mi.material_override = boiler_mat
	exhaust_mi.position = c + Vector3(0.0, 2.9, 0.0)
	add_child(exhaust_mi)

	# 铸铁管道：沿三面墙各走一根 CylinderMesh 横管（直径 0.25m，高 2.4m 处），深灰近黑 + 3 根竖向支管连到地面
	var pipe_mat := StandardMaterial3D.new()
	pipe_mat.albedo_color = Color(0.12, 0.12, 0.13)
	pipe_mat.roughness = 0.55
	pipe_mat.metallic = 0.75
	var h_pipe_mesh := CylinderMesh.new()
	h_pipe_mesh.top_radius = 0.125
	h_pipe_mesh.bottom_radius = 0.125
	h_pipe_mesh.height = room.x - 0.4
	var wall_pipes := [
		{"pos": origin + Vector3(room.x * 0.5, 2.4, 0.25), "rot": Vector3(0.0, 0.0, PI * 0.5)},
		{"pos": origin + Vector3(room.x * 0.5, 2.4, room.z - 0.25), "rot": Vector3(0.0, 0.0, PI * 0.5)},
		{"pos": origin + Vector3(0.25, 2.4, room.z * 0.5), "rot": Vector3(PI * 0.5, 0.0, 0.0)},
	]
	for wp in wall_pipes:
		var p_mi := MeshInstance3D.new()
		p_mi.mesh = h_pipe_mesh
		p_mi.material_override = pipe_mat
		p_mi.position = wp["pos"]
		p_mi.rotation = wp["rot"]
		add_child(p_mi)

	var v_pipe_mesh := CylinderMesh.new()
	v_pipe_mesh.top_radius = 0.08
	v_pipe_mesh.bottom_radius = 0.08
	v_pipe_mesh.height = 2.4
	var branch_positions := [
		origin + Vector3(1.5, 1.2, 0.25),
		origin + Vector3(4.2, 1.2, room.z - 0.25),
		origin + Vector3(0.25, 1.2, 4.5),
	]
	for bp in branch_positions:
		var vp_mi := MeshInstance3D.new()
		vp_mi.mesh = v_pipe_mesh
		vp_mi.material_override = pipe_mat
		vp_mi.position = bp
		add_child(vp_mi)

	var d = Props.exit_door("iron", "L6", rng)
	if d != null:
		d.position = origin + Vector3(room.x, 0, 3.0)
		d.rotate_y(PI * 0.5)
		add_child(d)
	var l := OmniLight3D.new()
	l.position = c + Vector3(0, 2.9, 0)
	l.light_color = Color(1.0, 0.35, 0.2)
	l.light_energy = 1.2
	l.omni_range = 6.0
	add_child(l)
	if float(def.get("flicker", 0.22)) > 0.0:
		flickers.append({"l": l, "base": l.light_energy, "seed": rng.randf() * 100.0})

## 走廊吊灯：创建实际光源，实体灯具由 DetailBuilder 批处理统一构建
func _hotel_light(pos: Vector3, energy := 1.0) -> void:
	var l := _make_light(pos, false)
	if l != null:
		l.light_color = Color(1.0, 0.85, 0.65)
		l.light_energy = float(def.get("light_e", 1.8)) * energy
		l.omni_range = cell * 2.2

## z 是否落在某条主廊的走廊带里
func _near_corridor_z(z: float, corr_z: Array, half: float) -> bool:
	for cz in corr_z:
		if absf(z - float(cz)) < half:
			return true
	return false

func _gen_hotel() -> void:
	_init_grid_open()
	var sh := _shell("__none__")
	var tw: float = sh["tw"]
	var th: float = sh["th"]
	var wb: Geom.Builder = sh["wall"]

	# 墙纸用灰泥（原著：破损但洁净的 1930 年代墙纸）
	var wall_mat := _wall_mat()

	# ---------- 网格：主廊（横） × 支廊（纵） ----------
	# 房间条带：主廊之间留出客房进深
	var pitch := HOTEL_CORRIDOR + HOTEL_ROOM_D * 2.0     # 一条"走廊+两侧客房"的周期
	var rows := maxi(2, int((th - HOTEL_CORRIDOR) / pitch))
	var cols := maxi(2, int((tw - HOTEL_CORRIDOR) / (HOTEL_ROOM_W * 3.0 + HOTEL_CORRIDOR)))

	var corr_z: Array = []    # 主廊中心线 z
	var corr_x: Array = []    # 支廊中心线 x
	for r in range(rows):
		corr_z.append(HOTEL_CORRIDOR * 0.5 + float(r) * pitch)
	for c in range(cols):
		corr_x.append(HOTEL_CORRIDOR * 0.5 + float(c) * (HOTEL_ROOM_W * 3.0 + HOTEL_CORRIDOR))

	# ---------- 地板 / 天花板 / 地毯 ----------
	var carpet := Geom.Builder.new()
	carpet.mat = _pbr("caban", 2.0, Color(0.36, 0.13, 0.13))
	var ceil_b := Geom.Builder.new()
	ceil_b.mat = _pbr("beige_wall_001", 2.0, Color(0.62, 0.58, 0.50))
	# 除大堂 6m 挑高区（x < 8.5, z < 8.5）外，其余区域铺设标准层高天花板
	ceil_b.box(Vector3(8.5, wall_h, -1.0), Vector3(tw + 1.0, wall_h + 0.2, 8.5))
	ceil_b.box(Vector3(-1.0, wall_h, 8.5), Vector3(tw + 1.0, wall_h + 0.2, th + 1.0))
	for cz in corr_z:
		carpet.box(Vector3(0, 0.012, cz - HOTEL_CORRIDOR * 0.5), Vector3(tw, 0.03, cz + HOTEL_CORRIDOR * 0.5))
	for cx in corr_x:
		carpet.box(Vector3(cx - HOTEL_CORRIDOR * 0.5, 0.012, 0), Vector3(cx + HOTEL_CORRIDOR * 0.5, 0.03, th))
	_commit_boxes(carpet)
	_commit_boxes(ceil_b)
	_commit_boxes(wb)

	# ---------- 客房：主廊两侧成排 ----------
	# 批量合并客房的墙体、门框、门板、床与床头柜，严格满足性能红线
	var hotel_wall_b := Geom.Builder.new()
	hotel_wall_b.mat = _wall_mat()

	var frame_b := Geom.Builder.new()
	frame_b.mat = Geom.plain_material("hoteldoorframe", Color(0.30, 0.22, 0.15), 0.85)

	var door_b := Geom.Builder.new()
	door_b.mat = Geom.plain_material("hoteldoor_leaf", Color(0.38, 0.26, 0.18), 0.75)

	# 客房家具：床、床头柜（以及套房的行李箱、落地灯）全部用真模型，整批合并
	var furn_pb = PropBatch.new()

	var room_carpet_b := Geom.Builder.new()
	room_carpet_b.mat = _pbr("caban", 2.0, Color(0.30, 0.11, 0.11))

	var room_count := 0
	for ri in range(corr_z.size()):
		var cz: float = corr_z[ri]
		for side in [-1.0, 1.0]:
			# 房间带的近边（贴走廊）与远边
			var z_near: float = cz + float(side) * (HOTEL_CORRIDOR * 0.5)
			var z_far: float = z_near + float(side) * HOTEL_ROOM_D
			if z_far < 1.0 or z_far > th - 1.0:
				continue
			if z_near < 1.0 or z_near > th - 1.0:
				continue
			# 第一条房间带的前段留空给大堂与 20m × 12m 的 Beverly Room 宴会厅
			var x_start := 28.5 if z_near < 16.0 else 0.5
			# 客房地板（比走廊浅一点，视觉上分区）
			room_carpet_b.box(Vector3(x_start, 0.008, minf(z_near, z_far)), Vector3(tw - 0.5, 0.02, maxf(z_near, z_far)))
			# 沿 x 方向切分房间
			var x := x_start
			while x + HOTEL_ROOM_W <= tw - 0.5:
				room_count += 1
				var x0 := x
				var x1 := x + HOTEL_ROOM_W
				# 隔墙：房间之间（垂直于走廊）
				var za := Vector3(x0, 0, minf(z_near, z_far))
				var zb := Vector3(x0, 0, maxf(z_near, z_far))
				_hotel_wall(za, zb, wall_h, "", 0.22, [], hotel_wall_b)
				# 朝向走廊的那面墙（带门洞）
				var wx0 := Vector3(x0, 0, z_near)
				var wx1 := Vector3(x1, 0, z_near)
				var dw := HOTEL_DOOR_W
				var dm := (HOTEL_ROOM_W - dw) * 0.5
				_hotel_wall(wx0, wx1, wall_h, "x", 0.22,
					[{"t0": dm, "t1": dm + dw}], hotel_wall_b)
				# 门框 + 房号
				var dcenter := Vector3((x0 + x1) * 0.5, 0, z_near)
				_hotel_room_door(dcenter, float(side), room_count, frame_b, door_b)
				# 房内家具
				_hotel_room_furniture(Vector3((x0 + x1) * 0.5, 0, (z_near + z_far) * 0.5),
					float(side), room_count, furn_pb)
				x += HOTEL_ROOM_W
			# 房间带的外墙（远离走廊那侧）
			_hotel_wall(Vector3(x_start, 0, z_far), Vector3(tw, 0, z_far), wall_h, "", 0.22, [], hotel_wall_b)

	_commit_boxes(hotel_wall_b)
	_commit_boxes(frame_b)
	_commit_boxes(door_b)
	_commit_boxes(room_carpet_b)
	furn_pb.flush(self)

	# ---------- 大堂：出生点附近的开阔区 ----------
	# 把第一条主廊的一端留空当大堂
	var lobby_pos := Vector3(corr_x[0], 0, corr_z[0])
	_hotel_lobby(lobby_pos)

	# ---------- 大堂两侧各一部电梯（通往 L3） ----------
	_hotel_elevator(lobby_pos + Vector3(-2.1, 0, 1.2), PI * 0.5)
	_hotel_elevator(lobby_pos + Vector3(3.8, 0, 1.2), -PI * 0.5)

	# ---------- Beverly Room 宴会厅：大堂旁 20m × 12m 开敞区 ----------
	_hotel_ballroom(lobby_pos + Vector3(16.0, 0, 7.5))

	# ---------- 吊灯 ----------
	# 原著：昏暗暖色。走廊每隔一段一盏，客房自己有一盏壁灯。
	for cz2 in corr_z:
		var xx := 2.0
		while xx < tw - 2.0:
			_hotel_light(Vector3(xx, wall_h - 0.35, cz2), 1.35)
			xx += 8.0
	for cx2 in corr_x:
		var zz := 2.0
		while zz < th - 2.0:
			if not _near_corridor_z(zz, corr_z, HOTEL_CORRIDOR * 0.6):
				_hotel_light(Vector3(cx2, wall_h - 0.35, zz), 1.1)
			zz += 8.0

	# ---------- 锅炉房：角落，通往下一层 ----------
	_hotel_boiler_room(Vector3(tw - 9.0, 0, th - 9.0))

	# ---------- 走廊挂画 ----------
	# 之前只在 _gen_maze 的 L5 分支里调过 _hotel_deco，但 L5 的 builder 是 hotel，
	# 那条分支永远走不到 —— 结果整层一幅挂画都没有。
	_hotel_deco(corr_z, tw, th)

	# 可走点：整张网格都算（玩家在走廊和房间里都能走）
	for i in range(W):
		for j in range(H):
			walk_pts.append(_cell(i, j))
	# 出生点放在大堂
	spawn_cell = _cell(2, 2)
	player_spawn = Vector3(corr_x[0], 0.2, corr_z[0]) if not corr_x.is_empty() and not corr_z.is_empty() else spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 浴室（Level 189）
##
## 空间逻辑：**明亮瓷砖 + 成排隔间 + 洗手台长排**。层高矮、灯白、反光强。
## =====================================================================================
func _gen_bathroom() -> void:
	_init_grid_open()
	var sh := _shell("tile", 0.2)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	# 隔断（每 2 格一组，中间留过道）
	var stalls := Geom.Builder.new()
	stalls.mat = _pbr("dirty_tiles", 1.5, Color(0.72, 0.76, 0.74))
	var stall_h := 2.0
	# 隔间里的马桶、墙上的洗手台和镜子：全用真模型，整批合并
	var bath_pb = PropBatch.new()
	for i in range(1, W - 2, 3):
		for j in range(1, H - 2, 3):
			var c := _cell(i, j)
			# 一个隔间的三面墙
			stalls.box(Vector3(c.x - 0.9, 0, c.z - 0.9), Vector3(c.x + 0.9, stall_h, c.z - 0.8))
			stalls.box(Vector3(c.x - 0.9, 0, c.z + 0.8), Vector3(c.x + 0.9, stall_h, c.z + 0.9))
			stalls.box(Vector3(c.x + 0.8, 0, c.z - 0.9), Vector3(c.x + 0.9, stall_h, c.z + 0.9))
			# 马桶：后背贴隔间后墙（+X），面朝隔间口（-X）
			bath_pb.add("prop_toilet", c + Vector3(0.5, 0, 0), -PI * 0.5, true)
	# 洗手台长排：贴南北两面墙，离地 0.55 米挂装（挂墙洁具本来就悬空，不是落地家具）
	var sink_step := 1.6
	var sx := 1.2
	var sink_n := 0
	while sx < tw - 1.2:
		bath_pb.add("prop_sink", Vector3(sx, 0.55, 0.3), 0.0, false)
		bath_pb.add("prop_sink", Vector3(sx, 0.55, th - 0.3), PI, false)
		# 每三个洗手台配一面镜子（镜子模型面数高，不铺满）
		if sink_n % 3 == 0:
			bath_pb.add("prop_mirror", Vector3(sx, 1.15, 0.06), 0.0, false)
			bath_pb.add("prop_mirror", Vector3(sx, 1.15, th - 0.06), PI, false)
		sink_n += 1
		sx += sink_step
	bath_pb.flush(self)
	_commit_boxes(stalls)
	_commit_boxes(wb)

	# 白光、密集（浴室都是这种通亮）
	for i in range(2, W - 1, 3):
		for j in range(2, H - 1, 4):
			var l := _make_light(_cell(i, j) + Vector3(0, wall_h - 0.15, 0), true)
			l.light_color = Color(0.92, 0.95, 1.0)
			l.light_energy *= 1.4

	for i in range(W):
		for j in range(H):
			walk_pts.append(_cell(i, j))
	spawn_cell = _cell(W / 2, 2)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 熄灯（Level 6「Lights Out」）
##
## 空间逻辑：**狭窄无尽的黑暗混凝土走廊迷宫**（tight hallways）。
## 彻底废除开阔大空间，使用 Prim 算法配合高密度（0.85）生成错综复杂的狭窄走廊网络。
## 绝对纯黑（无任何光源），消音室死寂（'soundproof room'，无环境底噪）。
## 机制：
## 1. 听觉幻觉（Auditory Hallucinations）：每 60~120s 在 8~15m 处播放虚假声响 + 心理惊悚提示。
## 2. 下行楼梯间（Stairwell Down）：4×4m、深 4m、12 阶台阶，底部 Area3D 前往 Level 7，靠近有海浪声引导。
## 3. 极难察觉的绊线（Wire）：碰触有绊倒效果，30% 几率跌穿进入 Level 6.1（The Snackrooms）。
## 4. 全图无实体（Wiki 明确记载尚未发现实体）。
## =====================================================================================
func _gen_lightsout() -> void:
	# 1. 迷宫生成（Prim 算法 + 0.85 密度成环，生成错综狭窄走廊）
	grid.clear()
	for i in range(W):
		grid.append([])
		for j in range(H):
			grid[i].append(false)
	var start_i := W / 2
	var start_j := H / 2
	grid[start_i][start_j] = true
	var frontier := []
	_add_frontier(start_i, start_j, frontier)
	while not frontier.is_empty():
		var f = frontier[rng.randi() % frontier.size()]
		frontier.erase(f)
		var fi: int = f[0]
		var fj: int = f[1]
		if grid[fi][fj]:
			continue
		grid[fi][fj] = true
		var nb := _visited_neighbors(fi, fj)
		if not nb.is_empty():
			var pick = nb[rng.randi() % nb.size()]
			_set_wall(fi, fj, pick[0], pick[1], false)
		_add_frontier(fi, fj, frontier)

	# 额外拆墙（成环互通）：density 设为 0.85
	var density := float(def.get("density", 0.85))
	for i in range(W):
		for j in range(H):
			for d in [[1, 0], [0, 1]]:
				var ni: int = i + int(d[0])
				var nj: int = j + int(d[1])
				if ni >= W or nj >= H:
					continue
				if rng.randf() < density * 0.55:
					_set_wall(i, j, ni, nj, false)

	_rebuild_walls()

	# 2. 几何网格构建：冰冷平整混凝土材质（smooth, cold material）
	var inf := bool(def.get("infinite", false))
	var wall_builder := _b("wall")
	var floor_builder := _b("floor")
	var ceil_builder := _b("ceil")

	for i in range(W):
		for j in range(H):
			var c := _cell(i, j)
			if grid[i][j]:
				walk_pts.append(c)
			# 狭窄走廊墙体生成
			if (not inf or i > 0) and _wall_between(i, j, i - 1, j):
				wall_builder.box(Vector3(c.x - cell/2 - 0.12, 0, c.z - cell/2 - 0.12),
					Vector3(c.x - cell/2 + 0.12, wall_h, c.z + cell/2 + 0.12))
			if (not inf or j > 0) and _wall_between(i, j, i, j - 1):
				wall_builder.box(Vector3(c.x - cell/2 - 0.12, 0, c.z - cell/2 - 0.12),
					Vector3(c.x + cell/2 + 0.12, wall_h, c.z - cell/2 + 0.12))
			if i == W - 1 and (not inf) and _wall_between(i, j, i + 1, j):
				wall_builder.box(Vector3(c.x + cell/2 - 0.12, 0, c.z - cell/2 - 0.12),
					Vector3(c.x + cell/2 + 0.12, wall_h, c.z + cell/2 + 0.12))
			if j == H - 1 and (not inf) and _wall_between(i, j, i, j + 1):
				wall_builder.box(Vector3(c.x - cell/2 - 0.12, 0, c.z + cell/2 - 0.12),
					Vector3(c.x + cell/2 + 0.12, wall_h, c.z + cell/2 + 0.12))

	var tw := W * cell
	var th := H * cell
	floor_builder.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	ceil_builder.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.6, th + 1), 8 | 4)
	_commit(wall_builder, floor_builder, ceil_builder)

	# 出生点设置在中心走廊
	spawn_cell = _cell(start_i, start_j)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

	var is_tile := bool(get_meta("is_tile", false))
	if not is_tile:
		# 3. 在走廊远端生成通往 Level 7 的下行楼梯间（4x4m, 下沉 4m, 12 阶台阶）
		var far_cell := _find_far_walk_pt(spawn_cell)
		_build_l6_stairwell(far_cell)

		# 4. 生成隐蔽绊线（Wire，高度 0.025m，踩中 30% 跌入 L6.1）
		_build_l6_tripwires()

func _find_far_walk_pt(from_pos: Vector3) -> Vector3:
	var best := from_pos
	var max_d := 0.0
	for wp: Vector3 in walk_pts:
		var d := wp.distance_to(from_pos)
		if d > max_d:
			max_d = d
			best = wp
	return best

func _build_l6_stairwell(pos: Vector3) -> void:
	var sw_root := Node3D.new()
	sw_root.name = "StairwellToL7"
	sw_root.position = pos
	add_child(sw_root)

	var st_b := Geom.Builder.new()
	st_b.mat = _pbr("concrete", 1.0, Color(0.16, 0.17, 0.18))

	# 12 级下沉台阶（从 y = 0 下沉至 y = -4.0）
	var num_steps := 12
	var step_w := 2.2
	var step_h := 4.0 / float(num_steps)      # 约 0.333m
	var step_d := 3.4 / float(num_steps)      # 约 0.283m
	for s_idx in range(num_steps):
		var sy := -step_h * (s_idx + 1)
		var sz := -1.7 + step_d * s_idx
		st_b.box(Vector3(-step_w * 0.5, sy, sz), Vector3(step_w * 0.5, sy + step_h, sz + step_d))

	# 井底平台（y = -4.0，尺寸 4x4m）
	st_b.box(Vector3(-2.0, -4.2, -2.0), Vector3(2.0, -4.0, 2.0))
	# 井壁下沉挡墙（从 y = 0 延伸至 y = -4.0）
	st_b.box(Vector3(-2.1, -4.0, -2.1), Vector3(-1.9, 0.0, 2.1))
	st_b.box(Vector3(1.9, -4.0, -2.1), Vector3(2.1, 0.0, 2.1))
	st_b.box(Vector3(-2.1, -4.0, 1.9), Vector3(2.1, 0.0, 2.1))
	sw_root.add_child(st_b.build(st_b.mat))

	# 底部触发前往 L7 的 Area3D
	var area := Area3D.new()
	area.name = "L7ExitTrigger"
	area.position = Vector3(0, -3.2, 0)
	var col := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(3.6, 2.0, 3.6)
	col.shape = box_shape
	area.add_child(col)
	sw_root.add_child(area)
	area.body_entered.connect(_on_l7_stairs_entered)

	# 微弱海浪声引导（3D 空间音效，越走近声音越清晰）
	var wave_player := AudioStreamPlayer3D.new()
	wave_player.name = "WaveAudioGuide"
	var wave_stream = load("res://assets/audio/amb/drone_2.ogg")
	if wave_stream:
		wave_player.stream = wave_stream
	wave_player.position = Vector3(0, -2.0, 0)
	wave_player.max_distance = 45.0
	wave_player.unit_size = 6.0
	wave_player.volume_db = 2.0
	wave_player.bus = &"SFX"
	wave_player.autoplay = true
	sw_root.add_child(wave_player)
	wave_player.play()

func _on_l7_stairs_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		Game.msg("🌊 顺着楼梯深入黑暗……海浪声淹没了一切。", Color(0.6, 0.8, 1.0))
		get_tree().call_group("game", "request_travel", "L7", "stairs")

func _build_l6_tripwires() -> void:
	if walk_pts.is_empty():
		return
	var trip_count := clampi(int(walk_pts.size() * 0.035), 4, 8)
	var wire_mat := StandardMaterial3D.new()
	wire_mat.albedo_color = Color(0.08, 0.08, 0.08)
	wire_mat.roughness = 0.95

	for k in range(trip_count):
		var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if p.distance_to(spawn_cell) < 8.0:
			continue
		var wire_root := Node3D.new()
		wire_root.name = "TripWire_%d" % k
		wire_root.position = p
		add_child(wire_root)

		# 细电线网格（高度 0.025m，符合 0.02~0.03m 极难察觉要求）
		var wm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2.2, 0.025, 0.03)
		wm.mesh = bm
		wm.position = Vector3(0, 0.0125, 0)
		wm.material_override = wire_mat
		wire_root.add_child(wm)

		# 绊倒感应区
		var area := Area3D.new()
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(2.2, 0.35, 0.25)
		col.shape = shape
		area.position = Vector3(0, 0.15, 0)
		area.add_child(col)
		wire_root.add_child(area)
		area.body_entered.connect(_on_l6_tripwire_entered)

func _on_l6_tripwire_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if rng.randf() < 0.30:
		# 30% 概率绊倒跌穿进入 L6.1
		Game.msg("你被一根电线绊倒了……坠入了某个充满食物香气的地方！", Color(1.0, 0.85, 0.5))
		get_tree().call_group("game", "request_travel", "L61", "noclip")
	else:
		# 70% 仅踉跄提示
		Game.msg("……你在黑暗中被脚下的细电线绊了一下。", Color(0.8, 0.75, 0.7))
		if body is CharacterBody3D:
			body.velocity *= 0.3
		var a: Node = get_node_or_null("/root/Audio")
		if a != null and a.has_method("play_sfx"):
			a.call("play_sfx", "impact/soft_1")

## =====================================================================================
## 洞穴系统（Level 8「Cave Systems」）
##
## 空间逻辑：压抑封闭的地下溶洞系统。彻底封顶（无天空外泄），岩壁告别正方体柱子，
## 形成蜿蜒起伏的不规则天然洞道。包含狭窄低矮爬道、开阔穹顶大厅、石笋与石钟乳、
## 浅水洼与 95°C 致命焦油坑（Hands of Tar），以及 M.E.G. 第九路哨站（9th Road）。
## =====================================================================================
func _gen_cave() -> void:
	_init_grid_open()
	_tar_pits.clear()
	_in_tar_notified = false

	# 1. 初始网格与高度图
	for i in range(W):
		for j in range(H):
			grid[i][j] = false

	var ceil_h_map: Array = []
	for i in range(W):
		var row: Array = []
		for j in range(H):
			row.append(0.0)
		ceil_h_map.append(row)

	# 2. 生成开阔洞穴大厅（Chambers）：跨度 8~14m（约 3~4.5 格），穹顶高 6~9m
	var chambers: Array[Dictionary] = [
		{"center": Vector2i(int(W * 0.28), int(H * 0.28)), "rad": 2.2, "type": "water", "peak": 7.2},
		{"center": Vector2i(int(W * 0.74), int(H * 0.72)), "rad": 2.4, "type": "dome", "peak": 8.6},
		{"center": Vector2i(int(W * 0.74), int(H * 0.28)), "rad": 2.0, "type": "tar", "peak": 6.8},
	]
	for ch_info in chambers:
		var c_pt: Vector2i = ch_info["center"]
		var c_rad: float = float(ch_info["rad"])
		var peak: float = float(ch_info["peak"])
		var r_int := int(ceil(c_rad)) + 1
		for di in range(-r_int, r_int + 1):
			for dj in range(-r_int, r_int + 1):
				var ni: int = c_pt.x + di
				var nj: int = c_pt.y + dj
				if ni >= 1 and ni < W - 1 and nj >= 1 and nj < H - 1:
					var dist := Vector2(di, dj).length()
					if dist <= c_rad + rng.randf_range(-0.35, 0.35):
						grid[ni][nj] = true
						var ratio: float = clampf(dist / c_rad, 0.0, 1.0)
						var dome_h := lerpf(peak, wall_h + 1.2, ratio * ratio)
						ceil_h_map[ni][nj] = maxf(ceil_h_map[ni][nj], dome_h)

	# 3. 生成 9th Road（第九路哨站）：约 50 米长的平整直道（16 格 * 3.1m ≈ 49.6m）
	var road_i := int(W * 0.48)
	var road_start_j := 6
	var road_end_j := 21
	for rj in range(road_start_j, road_end_j + 1):
		for ri in [road_i, road_i + 1]:
			if ri >= 1 and ri < W - 1 and rj >= 1 and rj < H - 1:
				grid[ri][rj] = true
				ceil_h_map[ri][rj] = wall_h + 1.0  # 约 3.6m 规则洞顶高

	# 4. 随机游走凿出狭窄蜿蜒的连接洞道（拓扑连通全部大厅与道路）
	var crawler_starts: Array[Vector2i] = [Vector2i(road_i, road_start_j), Vector2i(road_i, road_end_j)]
	for ch_info in chambers:
		crawler_starts.append(ch_info["center"])

	var carved := 0
	for i in range(W):
		for j in range(H):
			if grid[i][j]:
				carved += 1

	var target_carved := int(W * H * 0.46)
	var guard := 0
	var cur_p: Vector2i = crawler_starts[0]
	while carved < target_carved and guard < 30000:
		guard += 1
		var dirs := [[1, 0], [-1, 0], [0, 1], [0, -1]]
		dirs.shuffle()
		var d: Array = dirs[0]
		var ni: int = cur_p.x + int(d[0])
		var nj: int = cur_p.y + int(d[1])
		if ni < 1 or nj < 1 or ni >= W - 1 or nj >= H - 1:
			cur_p = crawler_starts[rng.randi() % crawler_starts.size()]
			continue
		if not grid[ni][nj]:
			grid[ni][nj] = true
			carved += 1
			# 狭窄通道：高度 1.2~2.2m；部分主洞道 2.8~3.8m
			if rng.randf() < 0.35:
				ceil_h_map[ni][nj] = rng.randf_range(1.6, 2.2)  # 狭窄爬道
			else:
				ceil_h_map[ni][nj] = wall_h + rng.randf_range(0.6, 1.4)
		if rng.randf() < 0.3:
			# 偶尔加宽一个邻格
			var ox: int = rng.randi_range(-1, 1)
			var oz: int = rng.randi_range(-1, 1)
			var wi: int = ni + ox
			var wj: int = nj + oz
			if wi >= 1 and wi < W - 1 and wj >= 1 and wj < H - 1 and not grid[wi][wj]:
				grid[wi][wj] = true
				carved += 1
				ceil_h_map[wi][wj] = wall_h + rng.randf_range(0.6, 1.4)
		cur_p = Vector2i(ni, nj)

	# 兜底确保每个可走格子的顶棚高度都有值
	for i in range(W):
		for j in range(H):
			if grid[i][j] and ceil_h_map[i][j] <= 0.0:
				ceil_h_map[i][j] = wall_h + rng.randf_range(0.6, 1.4)

	# 5. 构建几何体：岩壁去方块感 + 完整封闭洞顶 + 石笋与钟乳石
	var tw := W * cell
	var th := H * cell
	var rock := Geom.Builder.new()
	rock.mat = _pbr("concrete_wall", 2.0, Color(0.36, 0.33, 0.29))
	var ceil_b := Geom.Builder.new()
	ceil_b.mat = rock.mat

	for i in range(W):
		for j in range(H):
			var c := _cell(i, j)
			if grid[i][j]:
				var ch: float = ceil_h_map[i][j]
				# 完整封闭天花板：覆盖整个格子并略微外扩避免接缝露光
				ceil_b.box(Vector3(c.x - cell * 0.52, ch, c.z - cell * 0.52),
					Vector3(c.x + cell * 0.52, ch + 0.8, c.z + cell * 0.52))

				var is_9th: bool = (i == road_i or i == road_i + 1) and (j >= road_start_j and j <= road_end_j)
				# 洞顶钟乳石（0.3~1.8m）
				if not is_9th and rng.randf() < 0.22:
					var slen := rng.randf_range(0.4, minf(1.8, ch - 1.2))
					var sx := rng.randf_range(-cell * 0.25, cell * 0.25)
					var sz := rng.randf_range(-cell * 0.25, cell * 0.25)
					ceil_b.box(Vector3(c.x + sx - 0.25, ch - slen * 0.5, c.z + sz - 0.25),
						Vector3(c.x + sx + 0.25, ch, c.z + sz + 0.25))
					ceil_b.box(Vector3(c.x + sx - 0.12, ch - slen, c.z + sz - 0.12),
						Vector3(c.x + sx + 0.12, ch - slen * 0.5, c.z + sz + 0.12))

				# 地面石笋（0.3~1.8m）
				if not is_9th and rng.randf() < 0.15:
					var mlen := rng.randf_range(0.3, minf(1.6, ch - 1.0))
					var mx := rng.randf_range(-cell * 0.3, cell * 0.3)
					var mz := rng.randf_range(-cell * 0.3, cell * 0.3)
					rock.box(Vector3(c.x + mx - 0.25, 0.0, c.z + mz - 0.25),
						Vector3(c.x + mx + 0.25, mlen * 0.5, c.z + mz + 0.25))
					rock.box(Vector3(c.x + mx - 0.12, mlen * 0.5, c.z + mz - 0.12),
						Vector3(c.x + mx + 0.12, mlen, c.z + mz + 0.12))
			else:
				# 岩壁去方块感：计算相邻 8 邻域最大天花高度，确保岩柱封死洞顶
				var max_adj_h: float = wall_h + 1.0
				var has_adj_walk := false
				for di in range(-1, 2):
					for dj in range(-1, 2):
						var ni: int = i + di
						var nj: int = j + dj
						if ni >= 0 and ni < W and nj >= 0 and nj < H:
							if grid[ni][nj]:
								has_adj_walk = true
								if ceil_h_map[ni][nj] > max_adj_h:
									max_adj_h = ceil_h_map[ni][nj]

				var h := max_adj_h + rng.randf_range(0.4, 0.9)
				# 实体核心碰撞块
				rock.box(Vector3(c.x - cell * 0.52, -0.6, c.z - cell * 0.52),
					Vector3(c.x + cell * 0.52, h, c.z + cell * 0.52))

				# 仅在面向通道的边缘生成 2~3 个扰动重叠副块，打破 Minecraft 方块平直感
				if has_adj_walk:
					var sub_boxes := rng.randi_range(2, 3)
					for _s in range(sub_boxes):
						var ox := rng.randf_range(-0.35, 0.35) * cell
						var oz := rng.randf_range(-0.35, 0.35) * cell
						var sw := cell * rng.randf_range(0.5, 0.85)
						var sd := cell * rng.randf_range(0.5, 0.85)
						var sh := h * rng.randf_range(0.55, 1.0)
						rock.box(Vector3(c.x + ox - sw * 0.5, -0.6, c.z + oz - sd * 0.5),
							Vector3(c.x + ox + sw * 0.5, sh, c.z + oz + sd * 0.5))

	_commit_boxes(rock)
	_commit_boxes(ceil_b)

	# 6. 地面与自然散落碎石（清理足球与轮胎，只刷自然碎石/岩石）
	var fb := _b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	_commit(Geom.Builder.new(), fb, Geom.Builder.new())

	for i in range(W):
		for j in range(H):
			if grid[i][j]:
				walk_pts.append(_cell(i, j))

	var is_tile := bool(get_meta("is_tile", false))
	if not is_tile:
		var natural_rock_models := ["namaqualand_boulder_02", "blend_boulder", "prop_rock-a", "prop_rock-b", "prop_rock-c", "prop_rock-flat"]
		for k in range(int(W * H * 0.05)):
			var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
			var pick: String = str(natural_rock_models[rng.randi() % natural_rock_models.size()])
			if ModelsDB.has(pick):
				_spawn_model(pick, p)

		# 7. 水与焦油坑（Hands of Tar）
		# 水洼（Chamber 1 区域，水深 0.18m）
		var w_center := _cell(chambers[0]["center"].x, chambers[0]["center"].y)
		var water_plane := MeshInstance3D.new()
		var w_pm := PlaneMesh.new()
		w_pm.size = Vector2(chambers[0]["rad"] * cell * 2.2, chambers[0]["rad"] * cell * 2.2)
		water_plane.mesh = w_pm
		water_plane.position = Vector3(w_center.x, 0.18, w_center.z)
		var w_mat := StandardMaterial3D.new()
		w_mat.albedo_color = Color(0.20, 0.35, 0.40, 0.65)
		w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		w_mat.roughness = 0.15
		water_plane.material_override = w_mat
		add_child(water_plane)
		set_meta("water_y", 0.18)

		# 焦油坑 1（Chamber 3 区域，Hands of Tar 95°C）
		var tar_center1 := _cell(chambers[2]["center"].x, chambers[2]["center"].y)
		_create_tar_pit(tar_center1, 3.2)
		# 焦油坑 2（在随机可走偏远区域）
		var tar_cand: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if tar_cand.distance_to(w_center) > 15.0 and tar_cand.distance_to(_cell(road_i, road_start_j)) > 15.0:
			_create_tar_pit(tar_cand, 2.4)

		# 8. 9th Road 哨站设置与路标
		var outpost_pos := _cell(road_i, road_start_j + 1)
		var meg_sign := Props.sign("【M.E.G. 第九路哨站 (9th Road)】\n前路约 50 米为测绘安全通道。\n警惕深处焦油坑 (Hands of Tar, 95°C) 与潜伏之物。",
			"【M.E.G. 9th Road Outpost】\n50m mapped passage ahead. Beware hot tar pits.", 2.2)
		meg_sign.position = outpost_pos + Vector3(0.5, 0, 0)
		add_child(meg_sign)

		# 哨站营地遗物与暖光营灯
		var camp_props := ["prop_barrel", "prop_box-large", "prop_tent-canvas-half", "prop_box"]
		for cp in camp_props:
			if ModelsDB.has(cp):
				_spawn_model(cp, outpost_pos + Vector3(rng.randf_range(-1.2, 1.2), 0, rng.randf_range(-1.2, 1.2)), true)

		var camp_light := OmniLight3D.new()
		camp_light.light_color = Color(1.0, 0.82, 0.52)
		camp_light.light_energy = 2.8
		camp_light.omni_range = 14.0
		camp_light.position = outpost_pos + Vector3(0, 2.2, 0)
		add_child(camp_light)

		# 9. 洞穴微弱照明：冷色岩缝反光与冷光苔藓
		var light_density := float(def.get("light_chance", 0.08))
		for i in range(1, W - 1):
			for j in range(1, H - 1):
				if grid[i][j] and rng.randf() < light_density:
					var lp := _cell(i, j)
					var l := _make_light(lp + Vector3(0, ceil_h_map[i][j] - 0.4, 0), false)
					l.light_color = def.get("light_col", Color(0.65, 0.78, 0.95))
					l.light_energy = float(def.get("light_e", 3.2))
					l.omni_range = cell * 2.8

		# 10. 出生点设置在 9th Road 哨站前方
		spawn_cell = outpost_pos + Vector3(0, 0, 2.0)
		player_spawn = spawn_cell + Vector3(0, 0.2, 0)
		_make_light(spawn_cell + Vector3(0, wall_h - 0.5, 0), true)
	else:
		spawn_cell = _cell(road_i, road_start_j + 1)
		player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 山巅（Level 93「The Summit」）
##
## 空间逻辑：**无基孤峰**（珠穆朗玛峰意象）：
## 蜿蜒向上的山脊道路、陡峭积雪斜坡与险峻黑岩壁。强风暴雪呼啸、低能见度，
## 所有实体在此死亡。
## =====================================================================================
func _gen_mountain() -> void:
	_init_grid_open()
	var tw := W * cell
	var th := H * cell

	var heights: Array = []
	heights.resize(W + 1)
	for i in range(W + 1):
		var row: Array = []
		row.resize(H + 1)
		row.fill(0.0)
		heights[i] = row

	var ridge_center_x := tw * 0.5
	for i in range(W + 1):
		var x := float(i) * cell
		for j in range(H + 1):
			var z := float(j) * cell
			var ridge_x := ridge_center_x + sin(z * 0.06 + float(rng.seed) * 0.1) * (cell * 2.2)
			var dist_to_ridge := absf(x - ridge_x)
			var base_h := (float(j) / float(H)) * 8.0
			var ridge_h := maxf(0.0, 10.0 - dist_to_ridge * 0.45)
			var rough := sin(x * 0.15) * cos(z * 0.18) * 1.5 + sin((x + z) * 0.08) * 2.0
			heights[i][j] = base_h + ridge_h + rough

	var snow_b := _b("floor")
	var rock_b := _b("wall")

	for i in range(W):
		for j in range(H):
			var x0 := float(i) * cell
			var x1 := float(i + 1) * cell
			var z0 := float(j) * cell
			var z1 := float(j + 1) * cell

			var p00 := Vector3(x0, heights[i][j], z0)
			var p10 := Vector3(x1, heights[i + 1][j], z0)
			var p11 := Vector3(x1, heights[i + 1][j + 1], z1)
			var p01 := Vector3(x0, heights[i][j + 1], z1)

			var n1 := (p10 - p00).cross(p01 - p00).normalized()
			var n2 := (p01 - p11).cross(p10 - p11).normalized()
			var avg_ny := (n1.y + n2.y) * 0.5

			var target_b: Geom.Builder = snow_b if avg_ny > 0.55 else rock_b
			target_b.triangle(p00, p10, p01, n1)
			target_b.triangle(p10, p11, p01, n2)

			var is_walkable: bool = avg_ny > 0.60 and float(heights[i][j]) >= 1.0
			grid[i][j] = is_walkable
			if is_walkable:
				var center_pt := (p00 + p10 + p11 + p01) * 0.25
				walk_pts.append(center_pt + Vector3(0, 0.2, 0))

	var bed_b := _b("floor")
	bed_b.box(Vector3(-10, -3.0, -10), Vector3(tw + 10, 0.0, th + 10), 4 | 8)
	_commit(rock_b, snow_b, bed_b)

	for k in range(int(W * H * 0.04)):
		var ri := rng.randi_range(2, W - 3)
		var rj := rng.randi_range(2, H - 3)
		if grid[ri][rj]:
			var bp := _cell(ri, rj)
			bp.y = heights[ri][rj]
			if ModelsDB.has("blend_boulder"):
				_spawn_model("blend_boulder", bp, true, rng.randf_range(0, TAU))

	var snow := CPUParticles3D.new()
	snow.amount = 450
	snow.lifetime = 3.5
	snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	snow.emission_box_extents = Vector3(tw * 0.55, 12.0, th * 0.55)
	snow.position = Vector3(tw * 0.5, 14.0, th * 0.5)
	snow.direction = Vector3(-1.2, -0.7, 0.3).normalized()
	snow.spread = 18.0
	snow.gravity = Vector3(0, -9.8, 0)
	snow.initial_velocity_min = 14.0
	snow.initial_velocity_max = 24.0
	var snow_mesh := QuadMesh.new()
	snow_mesh.size = Vector2(0.1, 0.1)
	var snow_mat := StandardMaterial3D.new()
	snow_mat.albedo_color = Color(0.92, 0.96, 1.0, 0.85)
	snow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	snow_mesh.material = snow_mat
	snow.mesh = snow_mesh
	add_child(snow)

	var light_step := 3
	for j in range(2, H - 2, light_step):
		var best_i := W / 2
		var max_h := -999.0
		for i in range(1, W - 1):
			if grid[i][j] and heights[i][j] > max_h:
				max_h = heights[i][j]
				best_i = i
		var lp := _cell(best_i, j) + Vector3(0, max_h + 1.2, 0)
		var l := _make_light(lp, true)
		l.light_color = Color(0.85, 0.93, 1.0)
		l.light_energy = 2.4
		l.omni_range = 14.0

	if walk_pts.is_empty():
		walk_pts.append(Vector3(tw * 0.5, heights[W / 2][2], 2 * cell))

	var spawn_pos := Vector3(tw * 0.5, heights[W / 2][2] + 0.3, 2.5 * cell)
	for wp: Vector3 in walk_pts:
		if wp.z < cell * 4.0:
			spawn_pos = wp + Vector3(0, 0.2, 0)
			break
	spawn_cell = spawn_pos
	player_spawn = spawn_pos

	var sl := _make_light(spawn_pos + Vector3(0, 2.0, 0), true)
	sl.light_color = Color(1.0, 0.85, 0.6)
	sl.light_energy = 3.0

## =====================================================================================
## 我亲爱的碎片（Level 404「my dearly fragmented」）
##
## 空间逻辑：**抽象折叠与坏硬盘故障空间**：
## - 平面相交、对折、弯折，空间几何在重压下撕裂
## - 悬浮走廊突然断在半空，断面暴露
## - 房间折叠：地板沿垂直轴折叠变为墙面
## - 过度重复的同一物件（整排密集的椅子、连排老式电视显示器）
## - 几何体穿插二分，未加载的红色方块悬浮
## =====================================================================================
func _gen_abstract() -> void:
	_init_grid_open()
	var tw := W * cell
	var th := H * cell

	var fb := _b("floor")
	var wb := _b("wall")
	var cb := _b("ceil")

	# 1. 基础托底层（防掉落保护，保证永远有实底）
	fb.box(Vector3(-10, -0.6, -10), Vector3(tw + 10, 0, th + 10), 4 | 8)

	# 2. 核心走廊片段 A（地面层）：横向主走廊，但在中途突然截断
	var h1_y := 0.0
	var h1_z := th * 0.45
	var h1_len := tw * 0.65
	var h1_w := cell * 1.5
	fb.box(Vector3(0, h1_y - 0.4, h1_z - h1_w * 0.5), Vector3(h1_len, h1_y, h1_z + h1_w * 0.5), 4 | 8)
	cb.box(Vector3(0, h1_y + wall_h, h1_z - h1_w * 0.5), Vector3(h1_len, h1_y + wall_h + 0.4, h1_z + h1_w * 0.5), 8 | 4)
	wb.box(Vector3(0, h1_y, h1_z - h1_w * 0.5 - 0.3), Vector3(h1_len, h1_y + wall_h, h1_z - h1_w * 0.5), 63)
	wb.box(Vector3(0, h1_y, h1_z + h1_w * 0.5), Vector3(h1_len * 0.8, h1_y + wall_h, h1_z + h1_w * 0.5 + 0.3), 63)

	var step_a := int(h1_len / cell)
	for s in range(step_a):
		var p := Vector3(float(s) * cell + cell * 0.5, h1_y + 0.2, h1_z)
		walk_pts.append(p)
		if s % 2 == 0:
			var l := _make_light(p + Vector3(0, wall_h - 0.5, 0), true)
			l.light_color = Color(1.0, 0.28, 0.35)
			l.light_energy = 2.4

	# 3. 悬浮走廊片段 B（半空断桥，y = 2.8）：突然在空中断裂
	var h2_y := 2.8
	var h2_x := tw * 0.55
	var h2_z0 := th * 0.2
	var h2_z1 := th * 0.85
	var h2_w := cell * 1.4
	fb.box(Vector3(h2_x - h2_w * 0.5, h2_y - 0.4, h2_z0), Vector3(h2_x + h2_w * 0.5, h2_y, h2_z1), 4 | 8)
	cb.box(Vector3(h2_x - h2_w * 0.5, h2_y + wall_h, h2_z0), Vector3(h2_x + h2_w * 0.5, h2_y + wall_h + 0.4, h2_z1), 8 | 4)
	wb.box(Vector3(h2_x + h2_w * 0.5, h2_y, h2_z0), Vector3(h2_x + h2_w * 0.5 + 0.3, h2_y + wall_h, h2_z1), 63)

	var step_b := int((h2_z1 - h2_z0) / cell)
	for s in range(step_b):
		var p := Vector3(h2_x, h2_y + 0.2, h2_z0 + float(s) * cell + cell * 0.5)
		walk_pts.append(p)
		if s % 3 == 0:
			var l := _make_light(p + Vector3(0, wall_h - 0.4, 0), false)
			l.light_color = Color(0.25, 0.85, 0.95)
			l.light_energy = 2.2

	# 阶梯式错位平台连接地面与悬浮走廊
	for st in range(5):
		var sp_y := float(st) * (h2_y / 5.0)
		var sp_pos := Vector3(h1_len - cell * 1.2 + float(st) * 0.8, sp_y, h1_z + float(st - 2) * 1.0)
		fb.box(sp_pos + Vector3(-0.6, -0.3, -0.6), sp_pos + Vector3(0.6, 0.0, 0.6), 63)
		walk_pts.append(sp_pos + Vector3(0, 0.2, 0))

	# 4. 对折房间（Folded Room）：地板直角弯折变为墙面
	var fold_x := tw * 0.15
	var fold_z := th * 0.15
	var fold_size := cell * 3.5
	fb.box(Vector3(fold_x, -0.2, fold_z), Vector3(fold_x + fold_size, 0, fold_z + fold_size), 4 | 8)
	fb.box(Vector3(fold_x + fold_size, 0, fold_z), Vector3(fold_x + fold_size + 0.3, wall_h * 1.6, fold_z + fold_size), 63)
	if ModelsDB.has("prop_chair_school"):
		var chair_p := Vector3(fold_x + fold_size - 0.1, wall_h * 0.8, fold_z + fold_size * 0.5)
		_spawn_model("prop_chair_school", chair_p, false, 0.0)

	for ix in range(3):
		for iz in range(3):
			walk_pts.append(Vector3(fold_x + float(ix + 1) * (fold_size / 4.0), 0.2, fold_z + float(iz + 1) * (fold_size / 4.0)))

	# 5. 斜向相交二分平面（Bisecting Slanted Planes）
	var slant_center := Vector3(tw * 0.5, 2.0, th * 0.5)
	var sx_len := cell * 4.0
	var sz_len := cell * 4.0
	var p_a := slant_center + Vector3(-sx_len, -2.5, -sz_len)
	var p_b := slant_center + Vector3(sx_len, 2.5, -sz_len)
	var p_c := slant_center + Vector3(sx_len, 2.5, sz_len)
	var p_d := slant_center + Vector3(-sx_len, -2.5, sz_len)
	var n_slant := (p_b - p_a).cross(p_d - p_a).normalized()
	wb.quad(p_a, p_b, p_c, p_d, n_slant)
	wb.quad(p_a, p_d, p_c, p_b, -n_slant)

	# 6. 过度重复的同一物件（Excessive Repetition / Glitch Buffer Overflow）
	if ModelsDB.has("prop_chair_school"):
		var chair_pb = PropBatch.new()
		for c_idx in range(20):
			var cp := Vector3(h2_x + h2_w * 0.5 - 0.4, h2_y, h2_z0 + 1.0 + float(c_idx) * 0.45)
			chair_pb.add("prop_chair_school", cp, PI * 0.5, false)
		chair_pb.flush(self)

	if ModelsDB.has("tv"):
		for t_idx in range(8):
			var tp := Vector3(fold_x + 0.8 + float(t_idx) * 1.1, 0, fold_z + 0.5)
			_spawn_model("tv", tp, false, 0.0)

	_commit(wb, fb, cb)

	for k in range(int(W * H * 0.03)):
		var ri := rng.randi_range(2, W - 3)
		var rj := rng.randi_range(2, H - 3)
		var gpos := _cell(ri, rj) + Vector3(0, 0.2, 0)
		walk_pts.append(gpos)

	spawn_cell = Vector3(cell * 2.0, h1_y, h1_z)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)
	var sl_spawn := _make_light(spawn_cell + Vector3(0, wall_h - 0.5, 0), true)
	sl_spawn.light_color = Color(1.0, 0.4, 0.4)
	sl_spawn.light_energy = 2.8

## =====================================================================================
## 编号之门（Level 21「Numbered Doors」）
##
## 空间逻辑：**十字拓扑**（四条长廊 + 中央广场）：
## - 四条极长走廊在中心交汇成一个小广场
## - 走廊两侧等距排布带编号的门（随机三位/四位数字）
## - 中央广场摆放成圈椅子、中央主灯、四方走廊指路牌
## - 走廊尽头无限延伸（infinite），走廊内设均匀荧光灯
## =====================================================================================
func _gen_fourdors() -> void:
	_init_grid_open()
	var tw := W * cell
	var th := H * cell

	var fb := _b("floor")
	var wb := _b("wall")
	var cb := _b("ceil")

	# 防掉落托底层
	fb.box(Vector3(-10, -0.6, -10), Vector3(tw + 10, 0, th + 10), 4 | 8)

	var cx := tw * 0.5
	var cz := th * 0.5
	var center := Vector3(cx, 0, cz)
	var sq_half := 7.0
	var hall_half_w := 2.0

	# 1. 中央广场地面与天花板
	fb.box(Vector3(cx - sq_half, -0.4, cz - sq_half), Vector3(cx + sq_half, 0, cz + sq_half), 4 | 8)
	cb.box(Vector3(cx - sq_half, wall_h, cz - sq_half), Vector3(cx + sq_half, wall_h + 0.4, cz + sq_half), 8 | 4)

	# 中央广场四个角落外墙
	wb.box(Vector3(cx - sq_half, 0, cz - sq_half), Vector3(cx - hall_half_w, wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(cx + hall_half_w, 0, cz - sq_half), Vector3(cx + sq_half, wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(cx - sq_half, 0, cz + hall_half_w), Vector3(cx - hall_half_w, wall_h, cz + sq_half), 63)
	wb.box(Vector3(cx + hall_half_w, 0, cz + hall_half_w), Vector3(cx + sq_half, wall_h, cz + sq_half), 63)

	# 2. 四条向外延伸的长廊
	# 北廊
	fb.box(Vector3(cx - hall_half_w, -0.4, cz + sq_half), Vector3(cx + hall_half_w, 0, th), 4 | 8)
	cb.box(Vector3(cx - hall_half_w, wall_h, cz + sq_half), Vector3(cx + hall_half_w, wall_h + 0.4, th), 8 | 4)
	wb.box(Vector3(cx - hall_half_w - 0.3, 0, cz + sq_half), Vector3(cx - hall_half_w, wall_h, th), 63)
	wb.box(Vector3(cx + hall_half_w, 0, cz + sq_half), Vector3(cx + hall_half_w + 0.3, wall_h, th), 63)

	# 南廊
	fb.box(Vector3(cx - hall_half_w, -0.4, 0), Vector3(cx + hall_half_w, 0, cz - sq_half), 4 | 8)
	cb.box(Vector3(cx - hall_half_w, wall_h, 0), Vector3(cx + hall_half_w, wall_h + 0.4, cz - sq_half), 8 | 4)
	wb.box(Vector3(cx - hall_half_w - 0.3, 0, 0), Vector3(cx - hall_half_w, wall_h, cz - sq_half), 63)
	wb.box(Vector3(cx + hall_half_w, 0, 0), Vector3(cx + hall_half_w + 0.3, wall_h, cz - sq_half), 63)

	# 东廊
	fb.box(Vector3(cx + sq_half, -0.4, cz - hall_half_w), Vector3(tw, 0, cz + hall_half_w), 4 | 8)
	cb.box(Vector3(cx + sq_half, wall_h, cz - hall_half_w), Vector3(tw, wall_h + 0.4, cz + hall_half_w), 8 | 4)
	wb.box(Vector3(cx + sq_half, 0, cz - hall_half_w - 0.3), Vector3(tw, wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(cx + sq_half, 0, cz + hall_half_w), Vector3(tw, wall_h, cz + hall_half_w + 0.3), 63)

	# 西廊
	fb.box(Vector3(0, -0.4, cz - hall_half_w), Vector3(cx - sq_half, 0, cz + hall_half_w), 4 | 8)
	cb.box(Vector3(0, wall_h, cz - hall_half_w), Vector3(cx - sq_half, wall_h + 0.4, cz + hall_half_w), 8 | 4)
	wb.box(Vector3(0, 0, cz - hall_half_w - 0.3), Vector3(cx - sq_half, wall_h, cz - hall_half_w), 63)
	wb.box(Vector3(0, 0, cz + hall_half_w), Vector3(cx - sq_half, wall_h, cz + hall_half_w + 0.3), 63)

	_commit(wb, fb, cb)

	# 3. 中央广场设施
	var chair_model := "prop_chair_school" if ModelsDB.has("prop_chair_school") else "chair"
	var chair_pb = PropBatch.new()
	for angle_i in range(8):
		var ang := float(angle_i) * TAU / 8.0
		var cp := center + Vector3(cos(ang) * 4.0, 0, sin(ang) * 4.0)
		chair_pb.add(chair_model, cp, ang + PI, false)
	chair_pb.flush(self)

	if ModelsDB.has("prop_table_wood"):
		_spawn_model("prop_table_wood", center, true, 0.0)

	var center_l := _make_light(center + Vector3(0, wall_h - 0.4, 0), true)
	center_l.light_color = Color(1.0, 0.95, 0.88)
	center_l.light_energy = 3.2
	center_l.omni_range = 16.0

	var sign_infos := [
		{"pos": Vector3(cx, 1.8, cz + sq_half - 0.5), "text": "▲ HALLWAY NORTH [100-399]"},
		{"pos": Vector3(cx, 1.8, cz - sq_half + 0.5), "text": "▼ HALLWAY SOUTH [400-699]"},
		{"pos": Vector3(cx + sq_half - 0.5, 1.8, cz), "text": "► HALLWAY EAST [700-999]"},
		{"pos": Vector3(cx - sq_half + 0.5, 1.8, cz), "text": "◄ HALLWAY WEST [001-099]"},
	]
	for si in sign_infos:
		var lbl := Props.make_label3d(si["text"], 36, Color(0.95, 0.95, 0.85))
		lbl.position = si["pos"]
		add_child(lbl)

	for ix in range(-3, 4):
		for iz in range(-3, 4):
			walk_pts.append(center + Vector3(float(ix) * (sq_half / 3.5), 0.2, float(iz) * (sq_half / 3.5)))

	# 4. 走廊两侧等距排门，门上有随机编号
	var door_step := 4.2
	var dirs := [
		{"is_z": true, "start": cz + sq_half + 2.0, "end": th - 2.0},
		{"is_z": true, "start": cz - sq_half - 2.0, "end": 2.0},
		{"is_z": false, "start": cx + sq_half + 2.0, "end": tw - 2.0},
		{"is_z": false, "start": cx - sq_half - 2.0, "end": 2.0},
	]

	var tiled := bool(get_meta("is_tile", false))
	var door_b := Geom.Builder.new()
	door_b.mat = Geom.plain_material("fourdoor_leaf", Color(0.34, 0.26, 0.18), 0.82)
	var id_pool := Levels.all_ids(false)
	id_pool.erase("L21")

	for dinfo in dirs:
		var cur_coord: float = dinfo["start"]
		var end_coord: float = dinfo["end"]
		var forward_step := door_step if cur_coord < end_coord else -door_step
		var count := int(absf(end_coord - cur_coord) / door_step)

		for k in range(count):
			var pos_val := cur_coord + float(k) * forward_step
			var p_mid := Vector3.ZERO
			var left_door_pos := Vector3.ZERO
			var right_door_pos := Vector3.ZERO
			var left_yaw := 0.0
			var right_yaw := 0.0

			if dinfo["is_z"]:
				p_mid = Vector3(cx, 0, pos_val)
				left_door_pos = Vector3(cx - hall_half_w, 0, pos_val)
				right_door_pos = Vector3(cx + hall_half_w, 0, pos_val)
				left_yaw = PI * 0.5
				right_yaw = -PI * 0.5
			else:
				p_mid = Vector3(pos_val, 0, cz)
				left_door_pos = Vector3(pos_val, 0, cz + hall_half_w)
				right_door_pos = Vector3(pos_val, 0, cz - hall_half_w)
				left_yaw = 0.0
				right_yaw = PI

			walk_pts.append(p_mid + Vector3(0, 0.2, 0))

			if k % 2 == 0:
				var l := _make_light(p_mid + Vector3(0, wall_h - 0.4, 0), false)
				l.light_color = Color(0.92, 0.95, 1.0)
				l.light_energy = 2.2
				l.omni_range = 9.0

			for is_right in [false, true]:
				var dpos := right_door_pos if is_right else left_door_pos
				var dyaw := right_yaw if is_right else left_yaw
				var door_num := 10 + rng.randi() % 990
				if tiled:
					if absf(sin(dyaw)) > 0.5:
						door_b.box(dpos + Vector3(-0.06, 0, -0.45), dpos + Vector3(0.06, 2.2, 0.45))
					else:
						door_b.box(dpos + Vector3(-0.45, 0, -0.06), dpos + Vector3(0.45, 2.2, 0.06))
					continue
				if rng.randf() < 0.12 and not id_pool.is_empty():
					var target_id: String = id_pool[rng.randi() % id_pool.size()]
					var ex_door := Props.exit_door("metal", Game.resolve_exit_target("L21", {"to": target_id}), rng)
					ex_door.position = dpos
					ex_door.rotation.y = dyaw
					add_child(ex_door)
					var ex_num_lbl := Props.make_label3d(str(door_num), 36, Color(1, 0.9, 0.4))
					ex_num_lbl.position = Vector3(0, 2.35, 0.1)
					ex_door.add_child(ex_num_lbl)
				elif ModelsDB.has("prop_door_pp"):
					var dnode := _spawn_model("prop_door_pp", dpos, false, dyaw)
					var num_lbl := Props.make_label3d(str(door_num), 32, Color(0.9, 0.9, 0.9))
					num_lbl.position = Vector3(0, 2.35, 0.1)
					dnode.add_child(num_lbl)
				else:
					var d_stub := Props.exit_door("metal", "", rng)
					d_stub.position = dpos
					d_stub.rotation.y = dyaw
					add_child(d_stub)
					var num_lbl := Props.make_label3d(str(door_num), 32, Color(0.9, 0.9, 0.9))
					num_lbl.position = Vector3(0, 2.35, 0.1)
					d_stub.add_child(num_lbl)

	if not door_b.is_empty():
		_commit_boxes(door_b)
	# 出生点设在中央小广场中心
	spawn_cell = center
	player_spawn = center + Vector3(0, 0.2, 0)

## =====================================================================================
## 图书馆生成器：Level 601（终点）与 Level 906（天鹅座档案）
##
## L601: 阴暗旧书架网 + 散落小箱子 + 独台 CRT 终端机
## L906: 优雅考究的宏伟图书馆：暖木书架 + 黄铜顶灯 + 深绿地毯 + 典雅阅览区 + 地球仪/挂画
## =====================================================================================
func _spawn_globe(pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.12
	base_mesh.bottom_radius = 0.15
	base_mesh.height = 0.05
	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.85, 0.68, 0.28)
	brass_mat.metallic = 0.85
	brass_mat.roughness = 0.3
	var mi_base := MeshInstance3D.new()
	mi_base.mesh = base_mesh
	mi_base.material_override = brass_mat
	mi_base.position = Vector3(0, 0.025, 0)
	root.add_child(mi_base)

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.02
	pole_mesh.bottom_radius = 0.02
	pole_mesh.height = 0.22
	var mi_pole := MeshInstance3D.new()
	mi_pole.mesh = pole_mesh
	mi_pole.material_override = brass_mat
	mi_pole.position = Vector3(0, 0.16, 0)
	root.add_child(mi_pole)

	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.18
	sphere_mesh.height = 0.36
	var globe_mat := StandardMaterial3D.new()
	globe_mat.albedo_color = Color(0.22, 0.35, 0.48)
	globe_mat.roughness = 0.5
	var mi_sphere := MeshInstance3D.new()
	mi_sphere.mesh = sphere_mesh
	mi_sphere.material_override = globe_mat
	mi_sphere.position = Vector3(0, 0.36, 0)
	mi_sphere.rotation = Vector3(0.4, 0.2, 0)
	root.add_child(mi_sphere)

	add_child(root)
	return root

func _build_metal_letters(b: Geom.Builder, text: String, start_pos: Vector3, h := 1.2, depth := 0.22, stroke := 0.18) -> float:
	var cur_x := start_pos.x
	var oy := start_pos.y
	var oz := start_pos.z
	var w := 0.75
	var d := depth
	var t := stroke
	var letter_spacing := 0.22
	var space_w := 0.60

	for ch in text.to_upper():
		if ch == " ":
			cur_x += space_w
			continue
		var ox := cur_x
		match ch:
			"T":
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + (w - t) * 0.5, oy, oz), Vector3(ox + (w + t) * 0.5, oy + h - t, oz + d))
				cur_x += w + letter_spacing
			"H":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + w - t, oy, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.5, oz), Vector3(ox + w - t, oy + (h + t) * 0.5, oz + d))
				cur_x += w + letter_spacing
			"E":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.5, oz), Vector3(ox + w * 0.8, oy + (h + t) * 0.5, oz + d))
				b.box(Vector3(ox + t, oy, oz), Vector3(ox + w, oy + t, oz + d))
				cur_x += w + letter_spacing
			"N":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + w - t, oy, oz), Vector3(ox + w, oy + h, oz + d))
				for st in range(5):
					var t0 := float(st) / 5.0
					var t1 := float(st + 1) / 5.0
					var bx0 := lerpf(ox + t, ox + w - t, t0)
					var bx1 := lerpf(ox + t, ox + w - t, t1)
					var by0 := lerpf(oy + h - t, oy, t1)
					var by1 := lerpf(oy + h - t, oy, t0) + 0.05
					b.box(Vector3(bx0, by0, oz), Vector3(bx1, by1, oz + d))
				cur_x += w + letter_spacing
			"D":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + h - t, oz), Vector3(ox + w - t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy, oz), Vector3(ox + w - t, oy + t, oz + d))
				b.box(Vector3(ox + w - t, oy + t, oz), Vector3(ox + w, oy + h - t, oz + d))
				cur_x += w + letter_spacing
			"I":
				var iw := w * 0.6
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + iw, oy + h, oz + d))
				b.box(Vector3(ox, oy, oz), Vector3(ox + iw, oy + t, oz + d))
				b.box(Vector3(ox + (iw - t) * 0.5, oy + t, oz), Vector3(ox + (iw + t) * 0.5, oy + h - t, oz + d))
				cur_x += iw + letter_spacing
			"S":
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox, oy + (h - t) * 0.5, oz), Vector3(ox + t, oy + h - t, oz + d))
				b.box(Vector3(ox, oy + (h - t) * 0.5, oz), Vector3(ox + w, oy + (h + t) * 0.5, oz + d))
				b.box(Vector3(ox + w - t, oy + t, oz), Vector3(ox + w, oy + (h - t) * 0.5, oz + d))
				b.box(Vector3(ox, oy, oz), Vector3(ox + w, oy + t, oz + d))
				cur_x += w + letter_spacing
			"A":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h - t, oz + d))
				b.box(Vector3(ox + w - t, oy, oz), Vector3(ox + w, oy + h - t, oz + d))
				b.box(Vector3(ox, oy + h - t, oz), Vector3(ox + w, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.45, oz), Vector3(ox + w - t, oy + (h + t) * 0.45, oz + d))
				cur_x += w + letter_spacing
			"R":
				b.box(Vector3(ox, oy, oz), Vector3(ox + t, oy + h, oz + d))
				b.box(Vector3(ox + t, oy + h - t, oz), Vector3(ox + w - t, oy + h, oz + d))
				b.box(Vector3(ox + w - t, oy + (h - t) * 0.5, oz), Vector3(ox + w, oy + h - t, oz + d))
				b.box(Vector3(ox + t, oy + (h - t) * 0.5, oz), Vector3(ox + w - t, oy + (h + t) * 0.5, oz + d))
				b.box(Vector3(ox + w * 0.48, oy, oz), Vector3(ox + w, oy + (h - t) * 0.5, oz + d))
				cur_x += w + letter_spacing
			_:
				cur_x += w + letter_spacing
	return cur_x - start_pos.x

func _gen_library() -> void:
	_init_grid_open()
	var is_archive := str(def.get("id", "")) == "L906"
	var is_antique := bool(def.get("antique", false)) or str(def.get("id", "")) == "L232"
	var sh := _shell("ceiling" if is_archive else "wood", 0.7)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	var lib_pb = PropBatch.new()
	var shelf_w := 1.05
	var shelf_model := "display_shelf" if ((is_archive or is_antique) and ModelsDB.has("display_shelf")) else "prop_shelf_steel"

	var center_i := W / 2
	var center_j := H / 2
	var reading_r := 3 if is_archive else 0
	var center_x := float(center_i) * cell + cell * 0.5
	var center_z := float(center_j) * cell + cell * 0.5

	for j in range(2, H - 2, 2):
		var z := float(j) * cell
		var x := 1.0
		while x < tw - 1.0:
			var seg := rng.randf_range(cell * 2.5, cell * 5.0)
			if x + seg > tw - 1.0:
				seg = tw - 1.0 - x
			if seg > 0.4:
				var n := maxi(1, int(seg / shelf_w))
				for k in range(n):
					var sx := x + 0.5 + float(k) * shelf_w
					if is_archive:
						if absf(sx - float(center_i) * cell) < float(reading_r) * cell * 0.9 and absf(z - float(center_j) * cell) < float(reading_r) * cell * 0.9:
							continue
					else:
						# L601 终点：排除中央区（金属字与终端）及三处假现实区域
						if absf(sx - center_x) < 9.5 and absf(z - center_z) < 7.0:
							continue
						if sx >= 10.0 and sx <= 18.0 and z >= 10.0 and z <= 18.0:
							continue
						if sx >= 70.0 and sx <= 78.0 and z >= 10.0 and z <= 18.0:
							continue
						if sx >= 18.0 and sx <= 28.0 and z >= 46.0 and z <= 54.0:
							continue
					lib_pb.add(shelf_model, Vector3(sx, 0, z), 0.0, true)
			x += seg + rng.randf_range(1.2, 2.5)
	lib_pb.flush(self)
	_commit_boxes(wb)

	var read_pb = PropBatch.new()
	if is_antique:
		# 古董店陈设：老旧维多利亚家具、花瓶、黑胶唱片、油画与偶发低语
		var ant_pb = PropBatch.new()
		for k in range(12):
			var ap := _cell(rng.randi_range(2, W - 3), rng.randi_range(2, H - 3))
			var yaw := float(rng.randi() % 4) * PI * 0.5
			if k % 4 == 0 and ModelsDB.has("prop_arm_chair"):
				ant_pb.add("prop_arm_chair", ap, yaw, true)
			elif k % 4 == 1 and ModelsDB.has("prop_coffee_table"):
				ant_pb.add("prop_coffee_table", ap, yaw, true)
				if ModelsDB.has("pot"):
					_spawn_model("pot", ap + Vector3(0, 0.46, 0), false, 0.0)
			elif k % 4 == 2 and ModelsDB.has("prop_sofa"):
				ant_pb.add("prop_sofa", ap, yaw, true)
			elif ModelsDB.has("filing_cabinet"):
				ant_pb.add("filing_cabinet", ap, yaw, true)
		ant_pb.flush(self)

		# 墙面老油画与挂钟
		for k in range(10):
			var fp := _cell(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
			fp.y = 1.9
			var frame_m := "frame" if (k % 2 == 0 and ModelsDB.has("frame")) else ("frame2" if ModelsDB.has("frame2") else "")
			if frame_m != "":
				_spawn_model(frame_m, fp, false, float(rng.randi() % 4) * PI * 0.5)

		# 偶发低语与理智微颤节点
		var whisper_node := Node.new()
		whisper_node.name = "AntiqueWhisperTracker"
		var w_script := GDScript.new()
		w_script.source_code = """extends Node
var _timer := 0.0
func _process(delta: float) -> void:
	_timer += delta
	if _timer > 14.0:
		_timer = randf_range(0.0, 4.0)
		var a: Node = get_node_or_null("/root/Audio")
		if a != null and a.has_method("play_world"):
			a.call("play_world", "ui/whisper", (get_parent() as Node3D).global_position)
"""
		w_script.reload()
		whisper_node.set_script(w_script)
		add_child(whisper_node)

		# 灯光与行走点
		for i in range(1, W, 2):
			for j in range(1, H, 2):
				if rng.randf() < 0.35:
					var l := _make_light(_cell(i, j) + Vector3(0, wall_h - 0.4, 0), true)
					l.light_color = Color(1.0, 0.82, 0.55)
					l.light_energy = 2.2
					l.omni_range = 7.0

		for i in range(W):
			for j in range(H):
				walk_pts.append(_cell(i, j))
		spawn_cell = _cell(center_i, center_j)
		player_spawn = spawn_cell + Vector3(0, 0.2, 0)
	elif is_archive:
		var cp := _cell(center_i, center_j)
		var offsets: Array[Vector3] = [
			Vector3(0, 0, 0),
			Vector3(-3.2, 0, 0),
			Vector3(3.2, 0, 0),
			Vector3(0, 0, -2.8),
			Vector3(0, 0, 2.8),
			Vector3(-3.2, 0, -2.8),
			Vector3(3.2, 0, 2.8),
		]
		for idx in range(offsets.size()):
			var p := cp + offsets[idx]
			var yaw := 0.0
			var dir := Vector3.FORWARD
			read_pb.add("prop_table_wood", p, yaw, true)
			read_pb.add("prop_chair_school", p + dir * 0.85, yaw + PI, false)
			read_pb.add("prop_chair_school", p - dir * 0.85, yaw, false)
			if idx == 0:
				_spawn_globe(p + Vector3(0, 0.75, 0))
			else:
				if ModelsDB.has("desk_lamp") and idx % 2 == 1:
					_spawn_model("desk_lamp", p + Vector3(0.4, 0.75, 0.2), false, rng.randf_range(0, TAU))
				elif ModelsDB.has("blend_notebook"):
					_spawn_model("blend_notebook", p + Vector3(-0.3, 0.75, 0.1), false, rng.randf_range(0, TAU))
		read_pb.flush(self)

		var frame_m := "frame" if ModelsDB.has("frame") else ("blend_frame" if ModelsDB.has("blend_frame") else "")
		if frame_m != "":
			for k in range(8):
				var fp := _cell(rng.randi_range(2, W - 3), rng.randi_range(2, H - 3))
				fp.y = 1.8
				_spawn_model(frame_m, fp, false, float(rng.randi() % 4) * PI * 0.5)

		for i in range(1, W, 3):
			for j in range(1, H, 3):
				var l := _make_light(_cell(i, j) + Vector3(0, wall_h - 0.4, 0), true)
				l.light_color = def.get("light_col", Color(1.0, 0.93, 0.80))
				l.light_energy = float(def.get("light_e", 2.8))
				l.omni_range = float(def.get("light_range", 10.0))

		for i in range(W):
			for j in range(H):
				walk_pts.append(_cell(i, j))
		spawn_cell = _cell(center_i, center_j)
		player_spawn = spawn_cell + Vector3(0, 0.2, 1.8)
	else:
		# -------------------------------------------------------------
		# Level 601「The End」标志物
		# 1. 中央区域立体金属字「THE END IS NEAR」（高 1.2m，金属材质）
		# 2. 中央区 4 台亮着且冷蓝光微颤的老式 CRT 电脑终端
		# 3. 图书馆深处的 3 处「假现实」房间（客厅、办公室、街道）
		# -------------------------------------------------------------
		var b_metal := Geom.Builder.new()
		var metal_mat := StandardMaterial3D.new()
		metal_mat.albedo_color = Color(0.72, 0.74, 0.76)
		metal_mat.metallic = 0.95
		metal_mat.roughness = 0.20
		b_metal.mat = metal_mat

		# 1. 中央立体金属字 "THE END IS NEAR"
		var letters_text := "THE END IS NEAR"
		var letters_z := center_z - 3.2
		var letters_start_x := center_x - 6.0
		# 金属基座底座
		b_metal.box(Vector3(letters_start_x - 0.5, 0.0, letters_z - 0.2), Vector3(letters_start_x + 13.0, 0.2, letters_z + 0.45))
		# 拼出金属字母（高度 1.2m，Y: 0.2 -> 1.4）
		_build_metal_letters(b_metal, letters_text, Vector3(letters_start_x, 0.2, letters_z), 1.2, 0.22, 0.18)

		# 2. 中央区 4 台亮着的 CRT 终端机（环绕布置，冷蓝色光晕与静止低语感）
		var term_positions: Array[Vector3] = [
			Vector3(center_x - 2.5, 0.0, center_z + 0.5),
			Vector3(center_x + 2.5, 0.0, center_z + 0.5),
			Vector3(center_x - 2.5, 0.0, center_z + 3.5),
			Vector3(center_x + 2.5, 0.0, center_z + 3.5),
		]
		var term_rots: Array[float] = [0.0, 0.0, PI, PI]
		for tidx in range(term_positions.size()):
			var tp: Vector3 = term_positions[tidx]
			var yaw: float = term_rots[tidx]
			if ModelsDB.has("prop_table_wood"):
				_spawn_model("prop_table_wood", tp, true, yaw)
			if ModelsDB.has("prop_chair_school"):
				var cdir := Vector3(sin(yaw), 0, cos(yaw))
				_spawn_model("prop_chair_school", tp - cdir * 0.85, false, yaw)
			# 终端机
			if ModelsDB.has("tv"):
				_spawn_model("tv", tp + Vector3(0, 0.78, 0), false, yaw)
			elif ModelsDB.has("user_crt"):
				_spawn_model("user_crt", tp + Vector3(0, 0.78, 0), false, yaw)
			else:
				var comp := Props.computer("terminal")
				comp.position = tp + Vector3(0, 0.78, 0)
				comp.rotation.y = yaw
				add_child(comp)
			# 冷蓝色屏幕发光
			var blue_light := OmniLight3D.new()
			blue_light.light_color = Color(0.25, 0.65, 1.0)
			blue_light.light_energy = 2.6
			blue_light.omni_range = 5.2
			blue_light.position = tp + Vector3(0, 1.1, 0)
			add_child(blue_light)

		# 3. 假现实（Fake Realities: 突兀嵌在书架间的熟悉环境）
		# 假现实 1：熟悉的客厅（暖色地毯、沙发、茶几、落地灯暖光）
		var b_lounge_floor := Geom.Builder.new()
		b_lounge_floor.mat = _pbr("dirty_carpet", 1.5, Color(0.70, 0.35, 0.30))
		b_lounge_floor.box(Vector3(11.0, 0.0, 11.0), Vector3(17.0, 0.03, 17.0))
		_commit_boxes(b_lounge_floor)

		var b_lounge_wall := Geom.Builder.new()
		b_lounge_wall.mat = _pbr("decrepit_wallpaper", 1.8, Color(0.85, 0.78, 0.65))
		b_lounge_wall.box(Vector3(11.0, 0.0, 10.9), Vector3(17.0, 3.4, 11.1))
		b_lounge_wall.box(Vector3(10.9, 0.0, 11.0), Vector3(11.1, 3.4, 17.0))
		b_lounge_wall.box(Vector3(16.9, 0.0, 11.0), Vector3(17.1, 3.4, 17.0))
		_commit_boxes(b_lounge_wall)

		if ModelsDB.has("prop_sofa"):
			_spawn_model("prop_sofa", Vector3(14.0, 0, 12.5), true, 0.0)
		elif ModelsDB.has("prop_arm_chair"):
			_spawn_model("prop_arm_chair", Vector3(14.0, 0, 12.5), true, 0.0)
		if ModelsDB.has("prop_coffee_table"):
			_spawn_model("prop_coffee_table", Vector3(14.0, 0, 14.2), true, 0.0)
		if ModelsDB.has("prop_floor_lamp"):
			_spawn_model("prop_floor_lamp", Vector3(12.0, 0, 12.2), false, 0.0)
		var lamp_light := OmniLight3D.new()
		lamp_light.light_color = Color(1.0, 0.90, 0.72)
		lamp_light.light_energy = 2.4
		lamp_light.omni_range = 6.0
		lamp_light.position = Vector3(12.0, 1.8, 12.2)
		add_child(lamp_light)

		# 假现实 2：办公室隔间（深灰地毯砖、办公桌、电脑椅、饮水机、白板）
		var b_off_floor := Geom.Builder.new()
		b_off_floor.mat = _pbr("poly_wool_herringbone", 1.0, Color(0.40, 0.44, 0.48))
		b_off_floor.box(Vector3(71.0, 0.0, 11.0), Vector3(77.0, 0.03, 17.0))
		_commit_boxes(b_off_floor)

		var b_off_wall := Geom.Builder.new()
		b_off_wall.mat = _pbr("beige_wall_001", 1.8, Color(0.82, 0.82, 0.78))
		b_off_wall.box(Vector3(71.0, 0.0, 10.9), Vector3(77.0, 3.4, 11.1))
		b_off_wall.box(Vector3(70.9, 0.0, 11.0), Vector3(71.1, 3.4, 17.0))
		b_off_wall.box(Vector3(76.9, 0.0, 11.0), Vector3(77.1, 3.4, 17.0))
		_commit_boxes(b_off_wall)

		if ModelsDB.has("prop_desk_metal"):
			_spawn_model("prop_desk_metal", Vector3(74.0, 0, 12.8), true, 0.0)
		if ModelsDB.has("prop_office_chair"):
			_spawn_model("prop_office_chair", Vector3(74.0, 0, 14.0), false, PI)
		if ModelsDB.has("prop_water_cooler"):
			_spawn_model("prop_water_cooler", Vector3(72.0, 0, 12.2), true, 0.0)
		if ModelsDB.has("prop_whiteboard"):
			_spawn_model("prop_whiteboard", Vector3(76.0, 0, 13.5), true, -PI * 0.5)
		if ModelsDB.has("prop_printer"):
			_spawn_model("prop_printer", Vector3(72.0, 0, 15.0), true, 0.0)
		var office_light := OmniLight3D.new()
		office_light.light_color = Color(0.88, 0.94, 1.0)
		office_light.light_energy = 2.6
		office_light.omni_range = 6.5
		office_light.position = Vector3(74.0, 3.1, 14.0)
		add_child(office_light)

		# 假现实 3：带路灯的街道（沥青路面、路缘石、路灯钠黄光、消防栓、垃圾桶）
		var b_street_floor := Geom.Builder.new()
		b_street_floor.mat = _pbr("asphalt_04", 1.5, Color(0.24, 0.24, 0.25))
		b_street_floor.box(Vector3(19.0, 0.0, 48.0), Vector3(27.0, 0.03, 53.0))
		_commit_boxes(b_street_floor)

		var b_curb := Geom.Builder.new()
		b_curb.mat = _pbr("concrete_slab_wall_02", 1.5, Color(0.55, 0.55, 0.54))
		b_curb.box(Vector3(19.0, 0.0, 47.0), Vector3(27.0, 0.15, 48.0))
		_commit_boxes(b_curb)

		# 路灯金属杆与臂
		b_metal.box(Vector3(21.4, 0.0, 47.4), Vector3(21.6, 3.2, 47.6))
		b_metal.box(Vector3(21.4, 3.0, 47.6), Vector3(21.6, 3.2, 48.8))
		var street_light := OmniLight3D.new()
		street_light.light_color = Color(1.0, 0.72, 0.25)
		street_light.light_energy = 3.6
		street_light.omni_range = 9.0
		street_light.position = Vector3(21.5, 2.9, 48.8)
		add_child(street_light)

		if ModelsDB.has("prop_hydrant"):
			_spawn_model("prop_hydrant", Vector3(24.5, 0.15, 47.5), true, 0.0)
		if ModelsDB.has("prop_trash_can_metal"):
			_spawn_model("prop_trash_can_metal", Vector3(20.0, 0.15, 47.5), false, 0.0)
		if ModelsDB.has("prop_traffic_cone"):
			_spawn_model("prop_traffic_cone", Vector3(25.5, 0, 50.5), false, 0.4)
		if ModelsDB.has("prop_tyre_old"):
			_spawn_model("prop_tyre_old", Vector3(23.0, 0, 51.5), false, -0.6)

		# 提交金属部件（包含立体金属字、路灯杆）
		_commit_boxes(b_metal)

		# 普通阅读长桌与纸箱散落
		var extra_tables := [
			Vector3(34.0, 0, 20.0), Vector3(60.0, 0, 20.0),
			Vector3(34.0, 0, 48.0), Vector3(60.0, 0, 48.0),
		]
		for et in extra_tables:
			read_pb.add("prop_table_wood", et, 0.0, true)
			read_pb.add("prop_chair_school", et + Vector3(0, 0, 0.85), PI, false)
			read_pb.add("prop_chair_school", et - Vector3(0, 0, 0.85), 0.0, false)
		read_pb.flush(self)

		for k in range(int(W * H * 0.02)):
			var p2 := _cell(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
			if ModelsDB.has("box"):
				_spawn_model("box", p2)

		# 顶灯分布
		for i in range(2, W - 1, 3):
			for j in range(2, H - 1, 3):
				var l := _make_light(_cell(i, j) + Vector3(0, wall_h - 0.35, 0), true)
				l.light_color = Color(1.0, 0.88, 0.65)
				l.light_energy *= 1.25

		# 漫步点与出生点
		for i in range(W):
			for j in range(H):
				walk_pts.append(_cell(i, j))
		walk_pts.append(Vector3(14.0, 0.2, 14.0))
		walk_pts.append(Vector3(74.0, 0.2, 14.0))
		walk_pts.append(Vector3(23.0, 0.2, 50.0))
		walk_pts.append(Vector3(center_x, 0.2, center_z))

		# 出生点设置在中央区，正对终端机与「THE END IS NEAR」金属立体字
		spawn_cell = Vector3(center_x, 0.0, center_z + 4.5)
		player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## 腐坏之地（Level 283）
##
## 空间逻辑：**开阔的游乐场**：中央旋转木马、四周摊位与充气城堡意象，
## 地面用鲜艳但褪色的配色。
## =====================================================================================
func _gen_playland() -> void:
	_init_grid_open()
	var sh := _shell("concrete", 1.0)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	# 中央旋转木马
	var center := Vector3(tw * 0.5, 0, th * 0.5)
	var carousel := Props.carousel()
	carousel.position = center
	add_child(carousel)
	# 旋转木马周围的彩灯
	for k in range(10):
		var a := float(k) / 10.0 * TAU
		var lp := center + Vector3(cos(a) * 3.2, wall_h - 0.5, sin(a) * 3.2)
		var l := _make_light(lp, false)
		l.light_color = Color(1.0, 0.7, 0.4) if k % 2 == 0 else Color(0.6, 0.8, 1.0)

	# 摊位：一圈小房子
	var booths := Geom.Builder.new()
	booths.mat = Geom.pbr("wood", Color(0.55, 0.40, 0.30), rng.randi())
	for k in range(8):
		var a2 := float(k) / 8.0 * TAU
		var p := center + Vector3(cos(a2), 0, sin(a2)) * (minf(tw, th) * 0.32)
		var s := 1.6
		booths.box(Vector3(p.x - s, 0, p.z - s), Vector3(p.x + s, 2.4, p.z + s))
		if ModelsDB.has("box"):
			_spawn_model("box", p + Vector3(s + 0.6, 0, 0))
	_commit_boxes(booths)

	# 糖果货架意象（用现成货架）
	for k in range(10):
		var p2 := _cell(rng.randi_range(2, W - 3), rng.randi_range(2, H - 3))
		if p2.distance_to(center) < minf(tw, th) * 0.25:
			continue
		if ModelsDB.has("shelf"):
			_spawn_model("shelf", p2)
	# 散落的球
	for k in range(int(W * H * 0.01)):
		var p3 := _cell(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
		if ModelsDB.has("football"):
			_spawn_model("football", p3)

	# 照明：稀疏的暖光（游乐园晚上只开一部分灯），但密度要够看清场地
	for i in range(3, W - 1, 4):
		for j in range(3, H - 1, 4):
			var l2 := _make_light(_cell(i, j) + Vector3(0, wall_h - 0.4, 0), true)
			l2.light_color = Color(1.0, 0.82, 0.55)
			l2.light_energy *= 1.3

	for i in range(W):
		for j in range(H):
			walk_pts.append(_cell(i, j))
	spawn_cell = _cell(W / 2, H - 3)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)


## =====================================================================================
## 电站（Level 3）
##
## 空间逻辑：**机房大空间 + 成排配电柜/服务器机架**，中间是检修通道。
## =====================================================================================
func _gen_station() -> void:
	if str(def.get("id", "")) == "L3":
		_gen_electric()
		return
	_init_grid_open()
	var sh := _shell("concrete", 0.6)
	var wb: Geom.Builder = sh["wall"]
	var tw: float = sh["tw"]
	var th: float = sh["th"]

	# 成排机柜：每两格一排、排间留通道
	var racks := Geom.Builder.new()
	racks.mat = Geom.plain_material("rackcab", Color(0.16, 0.18, 0.20), 0.5)
	var rack_h := 2.1
	for j in range(2, H - 2, 3):
		for i in range(1, W - 1):
			var c := _cell(i, j)
			racks.box(Vector3(c.x - 0.42, 0, c.z - 1.2), Vector3(c.x + 0.42, rack_h, c.z + 1.2))
			# 机柜上的指示灯（绿/红小方块，发光）
	_commit_boxes(racks)
	_commit_boxes(wb)

	# 机柜指示灯
	var leds := Geom.Builder.new()
	var ledm := StandardMaterial3D.new()
	ledm.emission_enabled = true
	ledm.emission = Color(0.2, 1.0, 0.35)
	ledm.emission_energy_multiplier = 3.0
	ledm.albedo_color = Color(0.1, 0.5, 0.15)
	leds.mat = ledm
	for j in range(2, H - 2, 3):
		for i in range(1, W - 1):
			var c2 := _cell(i, j)
			if rng.randf() < 0.5:
				continue
			leds.box(Vector3(c2.x + 0.43, 1.2, c2.z - 0.9), Vector3(c2.x + 0.46, 1.25, c2.z - 0.8))
	_commit_boxes(leds)

	# 站台候车区：长椅（没有长椅模型，保留程序化几何）+ 真金属垃圾桶
	# 长椅塞在机柜排之间的过道里，靠 x 方向的空档摆，不挡机柜也不挡出生点
	var bench_b := Geom.Builder.new()
	bench_b.mat = Geom.plain_material("bench_wood", Color(0.36, 0.26, 0.18), 0.75)
	var trash_pb = PropBatch.new()
	for k in range(4):
		var bx := float(5 + k * 6) * cell
		var bz := float(3) * cell + 1.8
		if Vector3(bx, 0, bz).distance_to(player_spawn) < 2.0:
			continue
		# 座板 + 靠背 + 两条腿
		bench_b.box(Vector3(bx - 0.9, 0.42, bz - 0.22), Vector3(bx + 0.9, 0.48, bz + 0.22))
		bench_b.box(Vector3(bx - 0.9, 0.48, bz - 0.28), Vector3(bx + 0.9, 0.92, bz - 0.22))
		bench_b.box(Vector3(bx - 0.8, 0, bz - 0.18), Vector3(bx - 0.72, 0.42, bz + 0.18))
		bench_b.box(Vector3(bx + 0.72, 0, bz - 0.18), Vector3(bx + 0.8, 0.42, bz + 0.18))
		trash_pb.add("prop_trash_can_metal", Vector3(bx + 1.35, 0, bz), 0.0, false)
	trash_pb.flush(self)
	_commit_boxes(bench_b)

	# 天花线缆桥架（长条，架在机柜上方）
	var tray := Geom.Builder.new()
	tray.mat = Geom.plain_material("cabletray", Color(0.3, 0.3, 0.32), 0.6)
	for j in range(2, H - 2, 3):
		tray.box(Vector3(0, wall_h - 0.5, float(j) * cell - 0.5),
			Vector3(tw, wall_h - 0.4, float(j) * cell + 0.5))
	_commit_boxes(tray)

	# 灯：少而亮（机房靠机柜指示灯 + 少量顶灯）
	for i in range(3, W - 1, 5):
		for j in range(3, H - 1, 6):
			_make_light(_cell(i, j) + Vector3(0, wall_h - 0.25, 0), false)

	# 一些配电箱、工具
	for k in range(int(W * H * 0.02)):
		var p := _cell(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
		var pick: String = str(["utility_box", "power_box", "toolbox", "wrench", "hammer"][rng.randi() % 5])
		if ModelsDB.has(pick):
			_spawn_model(pick, p)

	for i in range(W):
		for j in range(H):
			walk_pts.append(_cell(i, j))
	spawn_cell = _cell(W / 2, H / 2)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)


func _gen_parking() -> void:
	if str(def.get("id", "")) == "L1":
		_gen_warehouse()
		return
	if str(def.get("id", "")) == "L33":
		_gen_mall()
		return
	var tw := W * cell
	var th := H * cell
	# grid 是在 _gen_maze 里分配的；这个生成器不走迷宫，得自己初始化，
	# 否则 grid[i][j] 直接越界（Index '0' on base 'Array'）。
	grid.clear()
	grid.resize(W)
	for i in range(W):
		var col: Array = []
		col.resize(H)
		col.fill(false)
		grid[i] = col
	walk_pts.clear()

	# 全部格子可走（开放空间），只有外边一圈不放东西
	for i in range(W):
		for j in range(H):
			grid[i][j] = true

	# 地面 + 天花：低矮（2.4 米），停车场天花板本来就压得低
	var fb := _b("floor")
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	var cb := _b("ceil")
	cb.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.5, th + 1), 8 | 4)
	_commit(Geom.Builder.new(), fb, cb)

	# 外墙：只围一圈，不参与迷宫逻辑
	var wb := _b("wall")
	wb.box(Vector3(-1, 0, -1), Vector3(tw + 1, wall_h, 0), 4 | 16 | 32)
	wb.box(Vector3(-1, 0, th), Vector3(tw + 1, wall_h, th + 1), 4 | 16 | 32)
	wb.box(Vector3(-1, 0, 0), Vector3(0, wall_h, th), 4 | 16 | 32)
	wb.box(Vector3(tw, 0, 0), Vector3(tw + 1, wall_h, th), 4 | 16 | 32)
	var wmi: MeshInstance3D = wb.build(wb.mat)
	add_child(wmi)
	wmi.add_child(Geom.add_collision(wmi))

	# 柱网间距由 def.get("gar_col_step", 3) 控制（3 / 4 / 5）
	var col_step := int(def.get("gar_col_step", 3))
	var pb := Geom.Builder.new()
	pb.mat = _pbr("concrete_slab_wall_02", 2.0, Color(0.56, 0.56, 0.55))
	var col_size := 0.45
	for i in range(col_step, W - 2, col_step):
		for j in range(col_step, H - 2, col_step):
			var c := _cell(i, j)
			# 柱子放在格子中心偏一点，让车道保持通畅
			var cx := c.x + cell * 0.5
			var cz := c.z + cell * 0.5
			pb.box(Vector3(cx - col_size, 0, cz - col_size),
				Vector3(cx + col_size, wall_h, cz + col_size))

	# 结构梁与吊顶井字格：主梁横竖连接所有柱列，形成下沉 35cm 的结构梁格
	for i in range(col_step, W - 2, col_step):
		var cx := _cell(i, 0).x + cell * 0.5
		pb.box(Vector3(cx - 0.35, wall_h - 0.38, 0), Vector3(cx + 0.35, wall_h, th))
	for j in range(col_step, H - 2, col_step):
		var cz := _cell(0, j).z + cell * 0.5
		pb.box(Vector3(0, wall_h - 0.38, cz - 0.35), Vector3(tw, wall_h, cz + 0.35))

	# 次梁：中间间隔 4 米的井字肋梁，使整个车库天花板呈现清晰的结构梁格子
	for i in range(0, W, 2):
		var cx := _cell(i, 0).x
		pb.box(Vector3(cx - 0.10, wall_h - 0.22, 0), Vector3(cx + 0.10, wall_h, th))
	for j in range(0, H, 2):
		var cz := _cell(0, j).z
		pb.box(Vector3(0, wall_h - 0.22, cz - 0.10), Vector3(tw, wall_h, cz + 0.10))

	if not pb.is_empty():
		var pmi: MeshInstance3D = pb.build(pb.mat)
		add_child(pmi)
		pmi.add_child(Geom.add_collision(pmi))

	# 车位白线 + 车道黄线（薄片，不参与行走）
	var line_b := Geom.Builder.new()
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.82, 0.82, 0.78)
	white.roughness = 0.9
	line_b.mat = white
	for i in range(2, W - 2, col_step):
		for j in range(2, H - 2, col_step):
			var c := _cell(i, j)
			# 每个"车位组"画四条分隔短线
			for k in range(3):
				var z := c.z + float(k) * (cell * 0.8)
				line_b.box(Vector3(c.x, 0.01, z), Vector3(c.x + cell * 1.6, 0.02, z + 0.08))
			line_b.box(Vector3(c.x, 0.01, c.z), Vector3(c.x + 0.08, 0.02, c.z + cell * 1.6))
	var lmi: MeshInstance3D = line_b.build(line_b.mat)
	add_child(lmi)

	# 地面刷色分区（例如 "blue" / "green" / "yellow"）
	var gar_zone := str(def.get("gar_zone", ""))
	if gar_zone != "":
		var zone_col := Color(0.30, 0.38, 0.50)
		if gar_zone == "green":
			zone_col = Color(0.26, 0.44, 0.32)
		elif gar_zone == "yellow":
			zone_col = Color(0.58, 0.52, 0.28)
		elif gar_zone == "blue":
			zone_col = Color(0.30, 0.38, 0.50)
		else:
			zone_col = Color.from_string(gar_zone, Color(0.30, 0.38, 0.50))

		var zone_b := Geom.Builder.new()
		var zone_mat := StandardMaterial3D.new()
		zone_mat.albedo_color = zone_col
		zone_mat.roughness = 0.92
		zone_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		zone_mat.metallic = 0.0
		zone_b.mat = zone_mat
		var zone_k := 0
		for i in range(2, W - 2, col_step):
			for j in range(2, H - 2, col_step):
				if zone_k % 2 == 0:
					var c := _cell(i, j)
					zone_b.box(Vector3(c.x + 0.1, 0.005, c.z + 0.1),
						Vector3(c.x + cell * 1.5, 0.015, c.z + cell * 1.5))
				zone_k += 1
		if not zone_b.is_empty():
			var zmi: MeshInstance3D = zone_b.build(zone_mat)
			add_child(zmi)

	# 车位填充：彻底移除玩具低模车，改用写实 user_car 与防尘罩车，数量控制在4~5辆内保证 Draw Call
	var gar_cars := float(def.get("gar_cars", 0.35))
	var car_slots: Array = []
	for i in range(2, W - 2, col_step):
		for j in range(2, H - 2, col_step):
			car_slots.append(_cell(i, j) + Vector3(cell * 0.8, 0, cell * 0.8))
	car_slots.shuffle()
	var n_cars := mini(int(car_slots.size() * gar_cars), 3)
	for k in range(mini(n_cars, car_slots.size())):
		var pos: Vector3 = car_slots[k]
		if k == 0 and ModelsDB.has("user_car"):
			var node := _spawn_model("user_car", pos)
			if node:
				node.rotation.y = (PI * 0.5 if rng.randf() < 0.5 else 0.0)
				continue
		elif k == 1 and ModelsDB.has("covered_car"):
			var cnode := _spawn_model("covered_car", pos)
			if cnode:
				cnode.rotation.y = (PI * 0.5 if rng.randf() < 0.5 else 0.0)
				continue
		# 兜底：写实防尘罩车
		var car := Props.container("car", ["cloth", "alcohol", "glowstick", "ration", "lighter"])
		car.position = pos
		car.rotation.y = PI * 0.5 if rng.randf() < 0.5 else 0.0
		add_child(car)

	# 灯管：密切成排、均匀覆盖，布置于结构梁下方，确保全场无死黑盲区。
	# 换成真实 PBR 贴图后混凝土反照率只剩 0.2 左右，原来 16 米一格的灯
	# 只够照亮灯下那一圈，柱子背后和车位深处全是黑的，所以中间再补一排灯，
	# 把照明网格压到 8 米一格（灯具几何仍是合批的，只多几个 OmniLight）。
	var light_step := 2
	for i in range(1, W - 1, light_step):
		for j in range(1, H - 1, light_step):
			var c := _cell(i, j)
			var lamp := _make_light(c + Vector3(0, wall_h - 0.35, 0), false)
			lamp.light_energy = float(def.get("light_e", 3.4))
			lamp.omni_range = cell * 2.2
			if i + 1 < W - 1 and j + 1 < H - 1:
				var c2 := _cell(i + 1, j + 1)
				var lamp2 := _make_light(c2 + Vector3(0, wall_h - 0.35, 0), false)
				lamp2.light_energy = float(def.get("light_e", 3.4))
				lamp2.omni_range = cell * 2.2

	# 可走点：车道中心线（避开柱子）
	for i in range(W):
		for j in range(H):
			if i % col_step == 1 and j % col_step == 1:
				continue
			walk_pts.append(_cell(i, j))

	# 坡道装饰与附加结构
	_garage_extras()

	# 出生点
	spawn_cell = _cell(W / 2, H / 2)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## 停车场的附加结构：坡道口、下层平台、缴费亭、指示牌
func _garage_extras() -> void:
	var tw := W * cell
	var th := H * cell
	# ---- 车库杂物：货架、铁桶、工具箱、轮胎、锥桶、托盘（真模型，整批合并）----
	var g_pb = PropBatch.new()
	# 靠后墙一排钢制货架
	var back_z := th - 1.1
	var gx := 3.0
	while gx < tw - 3.0:
		g_pb.add("prop_shelf_steel", Vector3(gx, 0, back_z), PI, true)
		gx += 3.2
	# 托盘：贴着货架下沿横放
	for k in range(8):
		var px := rng.randf_range(2.5, tw - 2.5)
		g_pb.add("prop_pallet", Vector3(px, 0, th - 2.0), rng.randf_range(-0.15, 0.15), false)
	# 铁桶：货架前面随意堆，桶身立着
	for k in range(12):
		var bx := rng.randf_range(2.0, tw - 2.0)
		var bz := th - rng.randf_range(2.6, 5.2)
		if Vector3(bx, 0, bz).distance_to(player_spawn) < 2.0:
			continue
		g_pb.add("prop_barrel", Vector3(bx, 0, bz), rng.randf() * TAU, true)
	# 工具箱：随手扔在地上的
	for k in range(8):
		var tx := rng.randf_range(2.0, tw - 2.0)
		var tz := th - rng.randf_range(2.2, 6.0)
		g_pb.add("prop_toolbox_metal", Vector3(tx, 0, tz), rng.randf() * TAU, false)
	# 轮胎：靠侧墙码成两摞
	for k in range(5):
		var tz2 := 4.0 + float(k) * 3.0
		g_pb.add("prop_tyre_old", Vector3(1.6, 0.0, tz2), 0.0, false)
		g_pb.add("prop_tyre_old", Vector3(1.6, 0.17, tz2), 0.4, false)
		g_pb.add("prop_tyre_old", Vector3(tw - 1.6, 0.0, tz2), 0.0, false)
		g_pb.add("prop_tyre_old", Vector3(tw - 1.6, 0.17, tz2), 0.4, false)
	# 锥桶：绕着柱网散放，提示"这里在施工"
	for k in range(12):
		var cx2 := rng.randf_range(3.0, tw - 3.0)
		var cz2 := rng.randf_range(3.0, th - 3.0)
		if Vector3(cx2, 0, cz2).distance_to(player_spawn) < 2.0:
			continue
		g_pb.add("prop_traffic_cone", Vector3(cx2, 0, cz2), 0.0, false)
	g_pb.flush(self)

	var has_ramp := bool(def.get("gar_ramp", false))
	if has_ramp:
		# 通向低半层的坡道（第二层车位）：缓坡 + 下层平台
		var ramp_b := Geom.Builder.new()
		ramp_b.mat = _pbr("brushed_concrete_04", 2.0, Color(0.45, 0.45, 0.44))
		var rx := tw * 0.5
		var rz := cell * 2.0
		var ramp_len := 12.0
		var ramp_drop := -1.8
		var steps := 12
		for k in range(steps):
			var t0 := float(k) / float(steps)
			var t1 := float(k + 1) / float(steps)
			var y0 := ramp_drop * t0
			var y1 := ramp_drop * t1
			ramp_b.box(Vector3(rx - 3.2, y1, rz + t0 * ramp_len),
				Vector3(rx + 3.2, y0 + 0.1, rz + t1 * ramp_len))
		# 坡道两侧护栏矮墙
		ramp_b.box(Vector3(rx - 3.5, ramp_drop, rz), Vector3(rx - 3.2, 0.9, rz + ramp_len))
		ramp_b.box(Vector3(rx + 3.2, ramp_drop, rz), Vector3(rx + 3.5, 0.9, rz + ramp_len))

		# 下层平台（第二层车位）
		var plat_z0 := rz + ramp_len
		var plat_z1 := plat_z0 + 16.0
		ramp_b.box(Vector3(rx - 10.0, ramp_drop - 0.5, plat_z0), Vector3(rx + 10.0, ramp_drop, plat_z1))
		# 下层四周挡土墙
		ramp_b.box(Vector3(rx - 10.5, ramp_drop, plat_z0), Vector3(rx - 10.0, 0, plat_z1))
		ramp_b.box(Vector3(rx + 10.0, ramp_drop, plat_z0), Vector3(rx + 10.5, 0, plat_z1))
		ramp_b.box(Vector3(rx - 10.5, ramp_drop, plat_z1), Vector3(rx + 10.5, 0, plat_z1 + 0.5))
		# 北侧围墙（留出坡道口宽 6.4m）
		ramp_b.box(Vector3(rx - 10.5, ramp_drop, plat_z0 - 0.5), Vector3(rx - 3.2, 0, plat_z0))
		ramp_b.box(Vector3(rx + 3.2, ramp_drop, plat_z0 - 0.5), Vector3(rx + 10.5, 0, plat_z0))

		var rmi: MeshInstance3D = ramp_b.build(ramp_b.mat)
		add_child(rmi)
		rmi.add_child(Geom.add_collision(rmi))

		# 坡道与下层可走点
		for k in range(steps):
			var t := float(k) / float(steps)
			walk_pts.append(Vector3(rx, ramp_drop * t + 0.5, rz + t * ramp_len))
		for px in [-6.0, 0.0, 6.0]:
			for pz in [4.0, 8.0, 12.0]:
				walk_pts.append(Vector3(rx + px, ramp_drop + 0.5, plat_z0 + pz))

		# 下层车位放车与照明
		var low_car_pos := Vector3(rx - 5.0, ramp_drop, plat_z0 + 8.0)
		var low_car := Props.container("car", ["cloth", "plastic", "alcohol", "ration"])
		low_car.position = low_car_pos
		add_child(low_car)
		var low_lamp := _make_light(Vector3(rx, ramp_drop + wall_h - 0.4, plat_z0 + 8.0), true)
		low_lamp.light_energy *= 1.4

	# 车库配电立柱与配电箱（彻底移除原先纯浅蓝色的售货机占位方块）
	var col_pos := Vector3(tw * 0.5 + 4.0, 0, th * 0.5)
	var pbox_holder := Node3D.new()
	pbox_holder.position = col_pos
	var col_mi := Props.box_mesh(Vector3(0.7, wall_h, 0.7), Geom.plain_material("gar_pbox_col", Color(0.48, 0.48, 0.47), 0.9), Vector3(0, wall_h * 0.5, 0))
	pbox_holder.add_child(col_mi)
	var col_body := Geom.box_body(Vector3(0.7, wall_h, 0.7))
	col_body.position = Vector3(0, wall_h * 0.5, 0)
	col_mi.add_child(col_body)
	if ModelsDB.has("utility_box"):
		var ub := _spawn_model("utility_box", col_pos + Vector3(0, 1.4, 0.38), false)
		if ub:
			ub.rotation.y = 0.0
	elif ModelsDB.has("power_box"):
		var pb := _spawn_model("power_box", col_pos + Vector3(0, 1.4, 0.38), false)
		if pb:
			pb.rotation.y = 0.0
	add_child(pbox_holder)

	# 顶上的管道（停车场都有）
	_pipes()

func _decorate_fun() -> void:
	# 气球与彩带（调低纯色塑料饱和度，采用哑光旧化质感）
	var cols := [Color(0.62, 0.28, 0.30), Color(0.30, 0.40, 0.55), Color(0.65, 0.56, 0.28), Color(0.32, 0.50, 0.38)]
	for n2 in range(40):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var bal := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.16
		bal.mesh = sph
		bal.material_override = Geom.plain_material("fbal" + str(n2), cols[rng.randi() % cols.size()], 0.85)
		bal.position = c + Vector3(rng.randf_range(-1.5, 1.5), 2.2 + rng.randf(), rng.randf_range(-1.5, 1.5))
		add_child(bal)
	# 派对桌 & 蛋糕（别吃）
	for n2 in range(8):
		var c2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var tab := Props.box_mesh(Vector3(1.6, 0.75, 0.9), Geom.plain_material("ftab", Color(0.52, 0.48, 0.44), 0.95), Vector3(0, 0.375, 0))
		tab.position = c2
		add_child(tab)
		var body := Geom.box_body(Vector3(1.6, 0.8, 0.9))
		body.position = Vector3(0, 0.4, 0)
		tab.add_child(body)
		var cake := Props.box_mesh(Vector3(0.4, 0.25, 0.4), Geom.plain_material("cake", Color(0.78, 0.74, 0.68), 0.95), Vector3(0, 0.9, 0))
		tab.add_child(cake)

## =====================================================================================
## Level 7「Thalassophobia」深海恐惧 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-7）：
##   · 两层空间：第 1 层是淹水大厅/入口房间（水深及踝至及胸），天花板高约 3m，
##     有门或缺口通向外部无垠的未知大洋。
##   · 第 2 层是无边无际、深不见底的寒冷黑暗大洋，深处重力异常，下潜极深。
##   · 水面稀疏散布几处露出水面的礁石/浮岛，大小 2~4m，露出水面 0.3~1.2m。
##   · 出口：水下洞穴通往 Level 8，水下石台上的木门通往 Level 9。
## =====================================================================================
func _gen_ocean() -> void:
	W = 32
	H = 32
	cell = 4.5
	wall_h = 3.0
	_init_grid_open()

	var tw := W * cell
	var th := H * cell
	var wh := 0.15
	set_meta("water_y", wh)

	# 1. 入口淹水房间 (12m x 12m, y: 0.0 -> 3.0, 内部水深 0.15m)
	var rx0 := 8.0
	var rx1 := 20.0
	var rz0 := 8.0
	var rz1 := 20.0

	var b_room := Geom.Builder.new()
	b_room.mat = _pbr("concrete_slab_wall_02", 2.0, Color(0.32, 0.38, 0.40))
	var b_room_floor := Geom.Builder.new()
	b_room_floor.mat = _pbr("brushed_concrete_04", 2.0, Color(0.22, 0.26, 0.28))
	var b_room_ceil := Geom.Builder.new()
	b_room_ceil.mat = _pbr("concrete_slab_wall_02", 2.0, Color(0.28, 0.32, 0.34))

	# 房间地面 (y = -0.3 .. 0.0) 与天花板 (y = 3.0 .. 3.4)
	b_room_floor.box(Vector3(rx0, -0.3, rz0), Vector3(rx1, 0.0, rz1))
	b_room_ceil.box(Vector3(rx0, 3.0, rz0), Vector3(rx1, 3.4, rz1))

	# 房间三面墙（西、南、东）
	b_room.box(Vector3(rx0 - 0.4, 0.0, rz0 - 0.4), Vector3(rx0, 3.0, rz1 + 0.4))
	b_room.box(Vector3(rx0, 0.0, rz0 - 0.4), Vector3(rx1, 3.0, rz0))
	b_room.box(Vector3(rx1, 0.0, rz0 - 0.4), Vector3(rx1 + 0.4, 3.0, rz1 + 0.4))

	# 北墙：左右两段，中间留下 4 米宽的敞口通往开阔海洋 (x: 12..16 为门洞)
	b_room.box(Vector3(rx0, 0.0, rz1), Vector3(rx0 + 4.0, 3.0, rz1 + 0.4))
	b_room.box(Vector3(rx1 - 4.0, 0.0, rz1), Vector3(rx1, 3.0, rz1 + 0.4))
	b_room.box(Vector3(rx0 + 4.0, 2.5, rz1), Vector3(rx1 - 4.0, 3.0, rz1 + 0.4))

	_commit_boxes(b_room)
	_commit_boxes(b_room_floor)
	_commit_boxes(b_room_ceil)

	# 入口房间内照明与陈设
	_make_light(Vector3((rx0 + rx1) * 0.5, 2.7, (rz0 + rz1) * 0.5), false)
	var box_pb = PropBatch.new()
	box_pb.add("prop_crate_wood", Vector3(rx0 + 2.0, 0.0, rz0 + 2.0), 0.3, true)
	box_pb.add("prop_barrel", Vector3(rx0 + 2.2, 0.0, rz0 + 3.2), 0.0, true)
	box_pb.flush(self)

	# 入口房间内行走点与出生点
	spawn_cell = Vector3((rx0 + rx1) * 0.5, 0.0, (rz0 + rz1) * 0.5)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)
	for ix in range(int(rx0) + 2, int(rx1) - 1, 2):
		for iz in range(int(rz0) + 2, int(rz1) - 1, 2):
			_mark_walk(Vector3(float(ix), 0.15, float(iz)))
	_mark_walk(Vector3((rx0 + rx1) * 0.5, 0.15, rz1 + 2.0))

	# 2. 开阔大洋海底与深渊 (y = -14.0)
	var b_seabed := Geom.Builder.new()
	b_seabed.mat = Geom.plain_material("ocean_abyss", Color(0.04, 0.06, 0.08), 0.95, 0.0)
	b_seabed.box(Vector3(-10.0, -16.0, -10.0), Vector3(tw + 10.0, -14.0, th + 10.0))
	_commit_boxes(b_seabed)

	# 3. 巨型水面生成 (长宽 144m >= 120m)
	_make_water(wh)
	def["water_h"] = 0.0

	# 4. 散布 6~10 个露出水面的礁石 / 浮岛 (大小 2~4m, 露出水面 0.3~1.2m)
	var reef_count := rng.randi_range(7, 10)
	var b_reefs := Geom.Builder.new()
	b_reefs.mat = _pbr("dirty_tiles", 2.0, Color(0.20, 0.24, 0.26))
	var reef_pb = PropBatch.new()

	for k in range(reef_count):
		var rx := rng.randf_range(25.0, tw - 20.0)
		var rz := rng.randf_range(25.0, th - 20.0)
		var rw := rng.randf_range(2.0, 4.0)
		var rd := rng.randf_range(2.0, 4.0)
		var rh_above := rng.randf_range(0.3, 1.2)
		var top_y := wh + rh_above

		b_reefs.box(Vector3(rx - rw * 0.5, -14.0, rz - rd * 0.5), Vector3(rx + rw * 0.5, top_y, rz + rd * 0.5))
		b_reefs.box(Vector3(rx - rw * 0.7, -14.0, rz - rd * 0.7), Vector3(rx + rw * 0.7, wh - 0.2, rz + rd * 0.7))

		var reef_center := Vector3(rx, top_y, rz)
		_mark_walk(reef_center)
		_mark_walk(reef_center + Vector3(0.6, 0, 0))
		_mark_walk(reef_center + Vector3(-0.6, 0, 0))

		if rng.randf() < 0.4:
			reef_pb.add("prop_crate_wood", reef_center, rng.randf() * TAU, true)

	reef_pb.flush(self)
	_commit_boxes(b_reefs)

	# 5. 水下台阶与出口平台 (为 L8 洞穴与 L9 水下木门提供合理水下承载)
	var b_shelf := Geom.Builder.new()
	b_shelf.mat = _pbr("dirty_tiles", 1.5, Color(0.16, 0.20, 0.22))
	var l8_pos := Vector3(tw * 0.75, wh - 3.5, th * 0.7)
	b_shelf.box(l8_pos - Vector3(4.0, 1.0, 4.0), l8_pos + Vector3(4.0, 0.0, 4.0))
	_mark_walk(l8_pos + Vector3(0, 0.2, 0))

	var l9_pos := Vector3(tw * 0.35, wh - 0.8, th * 0.8)
	b_shelf.box(l9_pos - Vector3(3.5, 1.0, 3.5), l9_pos + Vector3(3.5, 0.0, 3.5))
	_mark_walk(l9_pos + Vector3(0, 0.2, 0))
	_commit_boxes(b_shelf)

	# 开阔水域中布撒若干深水巡逻点
	for m in range(20):
		var wx := rng.randf_range(20.0, tw - 20.0)
		var wz := rng.randf_range(20.0, th - 20.0)
		_mark_walk(Vector3(wx, wh, wz))

	# 6. 环境天空盒与海洋大雾 (能见度 60~90m)
	if env != null:
		var sky := Sky.new()
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.45, 0.47, 0.50)
		sm.sky_horizon_color = Color(0.28, 0.31, 0.34)
		sm.ground_bottom_color = Color(0.04, 0.07, 0.09)
		sm.ground_horizon_color = Color(0.18, 0.21, 0.24)
		sky.sky_material = sm
		env.background_mode = Environment.BG_SKY
		env.sky = sky
		env.fog_enabled = true
		env.fog_light_color = Color(0.30, 0.34, 0.36)
		env.fog_density = 0.014
		env.fog_depth_begin = 20.0
		env.fog_depth_end = 85.0

## =====================================================================================
## Level 33「The Infinite Mall」无尽商场 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-33）：
##   · 空荡巨大的室内购物中心，店铺林立但货架近乎全空，卷帘门与玻璃门关闭。
##   · 挑高中庭（高达 9m），停在半空的自动扶梯（悬空不动），玻璃护栏与休息椅。
##   · 美食广场桌椅陈列；地下一层/中庭水池偶有发光水母（50%概率微光）。
##   · 层高：普通店铺 4.2m，主走廊 5.0m，挑高中庭 9.0m。
## =====================================================================================
func _gen_mall() -> void:
	W = 16
	H = 40
	cell = 4.0
	var tw := W * cell
	var th := H * cell
	_init_grid_open()

	var mat_mall_tile := _pbr("dirty_tiles", 1.5, Color(0.68, 0.66, 0.62))
	var mat_mall_wall := _pbr("beige_wall_001", 2.0, Color(0.70, 0.68, 0.64))
	var mat_store_front := _pbr("concrete_slab_wall_02", 2.0, Color(0.45, 0.45, 0.46))
	var mat_glass := StandardMaterial3D.new()
	mat_glass.albedo_color = Color(0.7, 0.85, 0.95, 0.35)
	mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_glass.roughness = 0.1
	mat_glass.metallic = 0.4
	var mat_brass_trim := Geom.plain_material("mall_brass", Color(0.78, 0.65, 0.32), 0.3, 0.8)
	var mat_atrium_skylight := StandardMaterial3D.new()
	mat_atrium_skylight.albedo_color = Color(0.35, 0.40, 0.45)
	mat_atrium_skylight.emission_enabled = false
	mat_atrium_skylight.roughness = 0.3

	# 全局地面 (z: 0..160, x: 0..64)
	var b_floor := Geom.Builder.new(); b_floor.mat = mat_mall_tile
	b_floor.box(Vector3(-1.0, -0.5, -1.0), Vector3(tw + 1.0, 0.0, th + 1.0))
	_commit_boxes(b_floor)

	# 外围闭合墙 (高 5.0m)
	var b_outer := Geom.Builder.new(); b_outer.mat = mat_mall_wall
	b_outer.box(Vector3(-0.5, 0, -0.5), Vector3(tw + 0.5, 5.0, 0))
	b_outer.box(Vector3(-0.5, 0, th), Vector3(tw + 0.5, 5.0, th + 0.5))
	b_outer.box(Vector3(-0.5, 0, -0.5), Vector3(0, 5.0, th + 0.5))
	b_outer.box(Vector3(tw, 0, -0.5), Vector3(tw + 0.5, 5.0, th + 0.5))
	_commit_boxes(b_outer)

	# 天花板
	var b_ceil_shop := Geom.Builder.new(); b_ceil_shop.mat = _pbr("ceiling_interior", 2.0, Color(0.65, 0.65, 0.62))
	var b_ceil_corr := Geom.Builder.new(); b_ceil_corr.mat = _pbr("ceiling_interior", 2.0, Color(0.65, 0.65, 0.62))
	var b_ceil_atrium := Geom.Builder.new(); b_ceil_atrium.mat = mat_atrium_skylight
	var b_walls := Geom.Builder.new(); b_walls.mat = mat_mall_wall
	var b_fronts := Geom.Builder.new(); b_fronts.mat = mat_store_front
	var b_glass := Geom.Builder.new(); b_glass.mat = mat_glass
	var b_metal := Geom.Builder.new(); b_metal.mat = mat_brass_trim

	# 中庭挑高 9.0m
	b_ceil_atrium.box(Vector3(0, 9.0, 50.0), Vector3(tw, 9.4, 76.0))
	b_ceil_atrium.box(Vector3(0, 9.0, 110.0), Vector3(tw, 9.4, 136.0))

	# 主走廊天花 (高 5.0m)
	b_ceil_corr.box(Vector3(28.0, 5.0, 0.0), Vector3(36.0, 5.3, 50.0))
	b_ceil_corr.box(Vector3(28.0, 5.0, 76.0), Vector3(36.0, 5.3, 110.0))
	b_ceil_corr.box(Vector3(28.0, 5.0, 136.0), Vector3(36.0, 5.3, 160.0))

	# 商铺区天花 (高 4.2m)
	b_ceil_shop.box(Vector3(0.0, 4.2, 0.0), Vector3(28.0, 4.4, 50.0))
	b_ceil_shop.box(Vector3(36.0, 4.2, 0.0), Vector3(tw, 4.4, 50.0))
	b_ceil_shop.box(Vector3(0.0, 4.2, 76.0), Vector3(28.0, 4.4, 110.0))
	b_ceil_shop.box(Vector3(36.0, 4.2, 76.0), Vector3(tw, 4.4, 110.0))
	b_ceil_shop.box(Vector3(0.0, 4.2, 136.0), Vector3(28.0, 4.4, 160.0))
	b_ceil_shop.box(Vector3(36.0, 4.2, 136.0), Vector3(tw, 4.4, 160.0))

	# 商铺隔断墙与店铺门面 (面宽 10~14m)
	var store_z_ranges := [[4.0, 48.0], [78.0, 108.0], [138.0, 156.0]]
	for r in store_z_ranges:
		var z_start: float = r[0]
		var z_end: float = r[1]
		var cur_z := z_start
		while cur_z < z_end - 6.0:
			var w_store := rng.randf_range(10.0, 14.0)
			if cur_z + w_store > z_end:
				w_store = z_end - cur_z
			var next_z := cur_z + w_store

			b_walls.box(Vector3(0, 0, cur_z - 0.15), Vector3(28.0, 4.2, cur_z + 0.15))
			b_walls.box(Vector3(36.0, 0, cur_z - 0.15), Vector3(tw, 4.2, cur_z + 0.15))

			b_fronts.box(Vector3(27.8, 0, cur_z), Vector3(28.2, 4.2, cur_z + 2.0))
			b_fronts.box(Vector3(27.8, 0, next_z - 2.0), Vector3(28.2, 4.2, next_z))
			b_fronts.box(Vector3(27.8, 3.2, cur_z + 2.0), Vector3(28.2, 4.2, next_z - 2.0))
			b_glass.box(Vector3(27.95, 0.4, cur_z + 2.0), Vector3(28.05, 3.2, cur_z + 4.5))

			b_fronts.box(Vector3(35.8, 0, cur_z), Vector3(36.2, 4.2, cur_z + 2.0))
			b_fronts.box(Vector3(35.8, 0, next_z - 2.0), Vector3(36.2, 4.2, next_z))
			b_fronts.box(Vector3(35.8, 3.2, cur_z + 2.0), Vector3(36.2, 4.2, next_z - 2.0))
			b_glass.box(Vector3(35.95, 0.4, cur_z + 2.0), Vector3(36.05, 3.2, cur_z + 4.5))

			_mark_walk(Vector3(14.0, 0.0, (cur_z + next_z) * 0.5))
			_mark_walk(Vector3(50.0, 0.0, (cur_z + next_z) * 0.5))
			cur_z = next_z

	# 悬空自动扶梯 (停在半空的自动扶梯)
	var esc_x := 32.0
	var esc_z0 := 54.0
	var esc_len := 16.0
	for step in range(20):
		var t_esc := float(step) / 20.0
		var sy := t_esc * 4.5
		var sz := esc_z0 + t_esc * esc_len
		b_metal.box(Vector3(esc_x - 1.0, sy, sz), Vector3(esc_x + 1.0, sy + 0.22, sz + 0.8))
	b_metal.box(Vector3(esc_x - 1.15, 0, esc_z0), Vector3(esc_x - 0.95, 5.0, esc_z0 + esc_len))
	b_metal.box(Vector3(esc_x + 0.95, 0, esc_z0), Vector3(esc_x + 1.15, 5.0, esc_z0 + esc_len))

	# 中庭二层回廊与玻璃护栏
	b_metal.box(Vector3(12.0, 4.4, 50.0), Vector3(20.0, 4.6, 76.0))
	b_glass.box(Vector3(19.9, 4.6, 50.0), Vector3(20.1, 5.6, 76.0))
	b_metal.box(Vector3(44.0, 4.4, 50.0), Vector3(52.0, 4.6, 76.0))
	b_glass.box(Vector3(43.9, 4.6, 50.0), Vector3(44.1, 5.6, 76.0))

	# 水池
	var b_pool := Geom.Builder.new(); b_pool.mat = _pbr("dirty_tiles", 1.0, Color(0.2, 0.45, 0.55))
	b_pool.box(Vector3(27.0, -0.4, 65.0), Vector3(37.0, 0.05, 73.0))
	b_pool.box(Vector3(28.0, -0.4, 66.0), Vector3(36.0, -0.05, 72.0))
	_commit_boxes(b_pool)

	var pool_water := MeshInstance3D.new()
	var pm_pool := PlaneMesh.new()
	pm_pool.size = Vector2(8.0, 6.0)
	pool_water.mesh = pm_pool
	pool_water.position = Vector3(32.0, -0.1, 69.0)
	var mat_pwater := StandardMaterial3D.new()
	mat_pwater.albedo_color = Color(0.15, 0.55, 0.65, 0.7)
	mat_pwater.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_pwater.roughness = 0.1
	pool_water.material_override = mat_pwater
	add_child(pool_water)

	if rng.randf() < 0.5:
		var jf_light := OmniLight3D.new()
		jf_light.light_color = Color(0.25, 0.95, 0.90)
		jf_light.light_energy = 2.4
		jf_light.omni_range = 7.0
		jf_light.position = Vector3(32.0, 0.5, 69.0)
		add_child(jf_light)

		var b_jf := Geom.Builder.new()
		var mat_jf := StandardMaterial3D.new()
		mat_jf.albedo_color = Color(0.3, 0.95, 0.9, 0.8)
		mat_jf.emission_enabled = true
		mat_jf.emission = Color(0.35, 1.0, 0.95)
		mat_jf.emission_energy_multiplier = 2.5
		b_jf.mat = mat_jf
		for j in range(4):
			var jx := 32.0 + rng.randf_range(-2.5, 2.5)
			var jz := 69.0 + rng.randf_range(-1.8, 1.8)
			b_jf.box(Vector3(jx - 0.2, 0.1, jz - 0.2), Vector3(jx + 0.2, 0.45, jz + 0.2))
		if not b_jf.is_empty():
			var jmi: MeshInstance3D = b_jf.build(b_jf.mat)
			add_child(jmi)

	# 美食广场
	var food_pb = PropBatch.new()
	for row in range(4):
		for col in range(3):
			var tx := 24.0 + float(col) * 8.0
			var tz := 114.0 + float(row) * 5.0
			food_pb.add("prop_table_wood", Vector3(tx, 0, tz), 0.0, true)
			food_pb.add("prop_chair_school", Vector3(tx - 0.8, 0, tz), PI * 0.5, true)
			food_pb.add("prop_chair_school", Vector3(tx + 0.8, 0, tz), -PI * 0.5, true)
			_mark_walk(Vector3(tx, 0, tz + 1.8))
	food_pb.flush(self)

	# 商铺陈设杂物
	var mall_pb = PropBatch.new()
	for sz in [12.0, 26.0, 40.0, 86.0, 100.0, 144.0]:
		mall_pb.add("prop_shelf_steel", Vector3(10.0, 0, sz), PI * 0.5, true)
		mall_pb.add("prop_shelf_steel", Vector3(54.0, 0, sz), -PI * 0.5, true)
		mall_pb.add("prop_box_cardboard", Vector3(14.0, 0, sz + 1.0), 0.4, false)
		mall_pb.add("prop_box_cardboard", Vector3(50.0, 0, sz - 1.0), -0.6, false)
		mall_pb.add("prop_trash_can_metal", Vector3(27.0, 0, sz), 0.0, true)
		mall_pb.add("prop_trash_can_metal", Vector3(37.0, 0, sz), 0.0, true)
	mall_pb.flush(self)

	_commit_boxes(b_ceil_shop)
	_commit_boxes(b_ceil_corr)
	_commit_boxes(b_ceil_atrium)
	_commit_boxes(b_walls)
	_commit_boxes(b_fronts)
	_commit_boxes(b_glass)
	_commit_boxes(b_metal)

	# 预设 M.E.G. 前哨基地位置
	var bases: Array = def.get("bases", [])
	if not bases.is_empty():
		base_rooms.append({"base": bases[0], "cell": Vector3(20.0, 0.0, 120.0)})

	# 走廊主照明与商铺下照灯
	for lz in range(4, int(th) - 4, 8):
		var is_atrium := ((lz >= 50 and lz <= 76) or (lz >= 110 and lz <= 136))
		var lh := 8.2 if is_atrium else 4.6
		var l := _make_light(Vector3(32.0, lh, float(lz)), false)
		if is_atrium:
			l.omni_range = 16.0
			l.light_energy *= 1.1
		else:
			l.omni_range = 12.0
			if (lz % 24 == 4):
				var sl_l := _make_light(Vector3(14.0, 3.8, float(lz)), false)
				sl_l.omni_range = 9.0
				var sl_r := _make_light(Vector3(50.0, 3.8, float(lz)), false)
				sl_r.omni_range = 9.0

	# 行走点
	for pz in range(2, int(th) - 2, 3):
		_mark_walk(Vector3(32.0, 0.0, float(pz)))
		_mark_walk(Vector3(30.0, 0.0, float(pz)))
		_mark_walk(Vector3(34.0, 0.0, float(pz)))

	_mark_walk(Vector3(24.0, 0.0, 60.0))
	_mark_walk(Vector3(40.0, 0.0, 60.0))
	_mark_walk(Vector3(32.0, 0.0, 63.0))

	spawn_cell = Vector3(32.0, 0.0, 16.0)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## Level 1「The Habitable Zone」可居区 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-1）：
##   · 巨大空旷的工业仓库大厅，挑高 4.5~6.0m，立柱跨度大（8m+）。
##   · 天花板下 0.5m 处横贯 2~3 根工业管道，偶传敲击声；地面常有积水滩（15~25处，y=0.005）。
##   · 货物堆放：木托盘、瓦楞纸箱与木箱堆叠成排，货架林立。
##   · 工业荧光灯管：每隔 40~90 秒有 0.6~1.5 秒的接触不良频闪与断电。
##   · 三大前哨基地：
##       1. M.E.G. Base Alpha (30x30m 防护隔离区、指挥台、军用床铺、工作台)
##       2. Tom's Diner (汤姆餐馆，木吧台、餐桌椅、招牌)
##       3. B.N.T.G. Trader's Keep (商人之堡，货箱城堡、贸易柜台)
## =====================================================================================
func _gen_warehouse() -> void:
	W = 20
	H = 20
	cell = 8.0
	wall_h = 5.4
	var tw := W * cell
	var th := H * cell
	_init_grid_open()

	var mat_wh_floor := _pbr("brushed_concrete_04", 2.0, Color(0.42, 0.44, 0.45))
	var mat_wh_wall := _pbr("concrete_slab_wall_02", 2.0, Color(0.58, 0.58, 0.56))
	var mat_wh_col := _pbr("concrete_slab_wall_02", 2.0, Color(0.52, 0.52, 0.50))
	var mat_pipe := _pbr("green_metal_rust", 1.5, Color(0.35, 0.42, 0.38))
	var mat_puddle := StandardMaterial3D.new()
	mat_puddle.albedo_color = Color(0.18, 0.22, 0.24, 0.85)
	mat_puddle.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_puddle.roughness = 0.04
	mat_puddle.metallic = 0.2

	# 1. 仓库整体地面、天花板与外围墙体
	var b_floor := Geom.Builder.new(); b_floor.mat = mat_wh_floor
	b_floor.box(Vector3(-1.0, -0.6, -1.0), Vector3(tw + 1.0, 0.0, th + 1.0))
	_commit_boxes(b_floor)

	var b_ceil := Geom.Builder.new(); b_ceil.mat = mat_wh_wall
	b_ceil.box(Vector3(-1.0, wall_h, -1.0), Vector3(tw + 1.0, wall_h + 0.5, th + 1.0))
	_commit_boxes(b_ceil)

	var b_wall := Geom.Builder.new(); b_wall.mat = mat_wh_wall
	b_wall.box(Vector3(-1.0, 0, -1.0), Vector3(tw + 1.0, wall_h, 0))
	b_wall.box(Vector3(-1.0, 0, th), Vector3(tw + 1.0, wall_h, th + 1.0))
	b_wall.box(Vector3(-1.0, 0, 0), Vector3(0, wall_h, th))
	b_wall.box(Vector3(tw, 0, 0), Vector3(tw + 1.0, wall_h, th))
	_commit_boxes(b_wall)

	# 2. 8m 跨度立柱网格 (0.9m x 0.9m 方柱) 与吊顶梁
	var b_cols := Geom.Builder.new(); b_cols.mat = mat_wh_col
	var col_size := 0.45
	for i in range(1, W):
		for j in range(1, H):
			var cx := float(i) * cell
			var cz := float(j) * cell
			if cx > 20.0 and cx < 44.0 and cz > 20.0 and cz < 44.0:
				continue
			b_cols.box(Vector3(cx - col_size, 0, cz - col_size), Vector3(cx + col_size, wall_h, cz + col_size))

	for i in range(1, W):
		var cx := float(i) * cell
		b_cols.box(Vector3(cx - 0.25, wall_h - 0.45, 0), Vector3(cx + 0.25, wall_h, th))
	for j in range(1, H):
		var cz := float(j) * cell
		b_cols.box(Vector3(0, wall_h - 0.45, cz - 0.25), Vector3(tw, wall_h, cz + 0.25))
	_commit_boxes(b_cols)

	# 3. 天花板下 0.5m 处横贯全场的 3 根工业管道
	var b_pipes := Geom.Builder.new(); b_pipes.mat = mat_pipe
	var py := wall_h - 0.5
	var pr := 0.14
	for px in [32.0, 80.0, 128.0]:
		b_pipes.box(Vector3(px - pr, py - pr, 0.0), Vector3(px + pr, py + pr, th))
		for pz in range(8, int(th), 16):
			b_pipes.box(Vector3(px - 0.04, py, float(pz) - 0.04), Vector3(px + 0.04, wall_h, float(pz) + 0.04))
	for pz in [48.0, 112.0]:
		b_pipes.box(Vector3(0.0, py - pr * 0.8, pz - pr * 0.8), Vector3(tw, py + pr * 0.8, pz + pr * 0.8))
	_commit_boxes(b_pipes)

	# 4. 15~25 处贴地积水潭 (y = 0.005, 不加碰撞避免绊脚)
	var b_puddle := Geom.Builder.new(); b_puddle.mat = mat_puddle
	var puddle_count := rng.randi_range(18, 24)
	for k in range(puddle_count):
		var pdx := rng.randf_range(12.0, tw - 12.0)
		var pdz := rng.randf_range(12.0, th - 12.0)
		var pdw := rng.randf_range(1.5, 3.8)
		var pdh := rng.randf_range(1.5, 4.2)
		b_puddle.box(Vector3(pdx - pdw * 0.5, 0.004, pdz - pdh * 0.5), Vector3(pdx + pdw * 0.5, 0.007, pdz + pdh * 0.5))
	if not b_puddle.is_empty():
		var pmi: MeshInstance3D = b_puddle.build(b_puddle.mat)
		add_child(pmi)

	# 5. 三大前哨基地
	# A. M.E.G. Base Alpha (30m x 30m, X: 16..46, Z: 16..46)
	var b_alpha := Geom.Builder.new(); b_alpha.mat = mat_wh_col
	b_alpha.box(Vector3(16.0, 0, 16.0), Vector3(16.4, 1.2, 46.0))
	b_alpha.box(Vector3(16.0, 0, 16.0), Vector3(46.0, 1.2, 16.4))
	b_alpha.box(Vector3(45.6, 0, 16.0), Vector3(46.0, 1.2, 46.0))
	b_alpha.box(Vector3(16.0, 0, 45.6), Vector3(28.0, 1.2, 46.0))
	b_alpha.box(Vector3(34.0, 0, 45.6), Vector3(46.0, 1.2, 46.0))
	_commit_boxes(b_alpha)

	var banner_alpha := Props.base_banner("M.E.G. BASE ALPHA")
	banner_alpha.position = Vector3(31.0, 3.2, 45.8)
	add_child(banner_alpha)

	var pb_alpha = PropBatch.new()
	pb_alpha.add("prop_bed", Vector3(20.0, 0, 22.0), 0.0, true)
	pb_alpha.add("prop_bed", Vector3(24.0, 0, 22.0), 0.0, true)
	pb_alpha.add("prop_desk_metal", Vector3(36.0, 0, 24.0), PI, true)
	pb_alpha.add("prop_office_chair", Vector3(36.0, 0, 22.8), 0.0, true)
	pb_alpha.add("prop_cabinet", Vector3(42.0, 0, 20.0), -PI * 0.5, true)
	pb_alpha.add("prop_whiteboard", Vector3(36.0, 0, 18.0), 0.0, true)
	pb_alpha.flush(self)

	# B. Tom's Diner (汤姆餐馆，X: 64..88, Z: 20..40)
	var b_tom := Geom.Builder.new(); b_tom.mat = Geom.plain_material("tom_wood", Color(0.42, 0.28, 0.16), 0.7)
	b_tom.box(Vector3(68.0, 0, 24.0), Vector3(78.0, 1.1, 25.0))
	b_tom.box(Vector3(77.0, 0, 25.0), Vector3(78.0, 1.1, 30.0))
	_commit_boxes(b_tom)

	var banner_tom := Props.base_banner("TOM'S DINER")
	banner_tom.position = Vector3(73.0, 2.8, 24.5)
	add_child(banner_tom)

	var pb_tom = PropBatch.new()
	pb_tom.add("prop_table_wood", Vector3(68.0, 0, 34.0), 0.0, true)
	pb_tom.add("prop_chair_school", Vector3(66.8, 0, 34.0), PI * 0.5, true)
	pb_tom.add("prop_chair_school", Vector3(69.2, 0, 34.0), -PI * 0.5, true)
	pb_tom.add("prop_table_wood", Vector3(76.0, 0, 34.0), 0.0, true)
	pb_tom.add("prop_chair_school", Vector3(74.8, 0, 34.0), PI * 0.5, true)
	pb_tom.add("prop_chair_school", Vector3(77.2, 0, 34.0), -PI * 0.5, true)
	pb_tom.flush(self)

	# C. B.N.T.G. Trader's Keep (商人之堡，X: 20..50, Z: 88..118)
	var b_keep := Geom.Builder.new(); b_keep.mat = mat_wh_col
	b_keep.box(Vector3(30.0, 0, 98.0), Vector3(40.0, 1.2, 100.0))
	_commit_boxes(b_keep)

	var banner_keep := Props.base_banner("B.N.T.G. TRADER'S KEEP")
	banner_keep.position = Vector3(35.0, 3.2, 99.0)
	add_child(banner_keep)

	var pb_keep = PropBatch.new()
	for ci in range(3):
		pb_keep.add("prop_crate_wood", Vector3(28.0 + float(ci) * 4.0, 0, 94.0), 0.2, true)
		pb_keep.add("prop_crate_wood", Vector3(28.0 + float(ci) * 4.0, 1.0, 94.0), -0.1, true)
		pb_keep.add("prop_pallet", Vector3(28.0 + float(ci) * 4.0, 0, 104.0), 0.0, true)
	pb_keep.flush(self)

	# 精确定位 3 大基地，由 _place_bases() 自动生成基地生活设施与 NPC
	var wh_bases: Array = def.get("bases", [])
	if wh_bases.size() >= 3:
		base_rooms.append({"base": wh_bases[0], "cell": Vector3(31.0, 0.0, 31.0)})
		base_rooms.append({"base": wh_bases[1], "cell": Vector3(35.0, 0.0, 103.0)})
		base_rooms.append({"base": wh_bases[2], "cell": Vector3(73.0, 0.0, 31.0)})

	# 6. 仓库常规货物堆垛
	var cargo_pb = PropBatch.new()
	for qx in range(60, int(tw) - 16, 16):
		for qz in range(60, int(th) - 16, 16):
			cargo_pb.add("prop_shelf_steel", Vector3(float(qx), 0, float(qz)), 0.0, true)
			cargo_pb.add("prop_pallet", Vector3(float(qx) + 3.0, 0, float(qz)), 0.0, true)
			cargo_pb.add("prop_crate_wood", Vector3(float(qx) + 3.0, 0.2, float(qz)), 0.1, true)
			cargo_pb.add("prop_box_cardboard", Vector3(float(qx) - 3.0, 0, float(qz)), 0.4, false)
			cargo_pb.add("prop_box_cardboard", Vector3(float(qx) - 3.0, 0.5, float(qz)), -0.2, false)
	cargo_pb.flush(self)

	# 7. 仓库高棚吊灯布设：密度提升至 12 米一盏，扩大照射范围，确保大仓空间结构清晰可辨
	for lx in range(12, int(tw) - 4, 12):
		for lz in range(12, int(th) - 4, 12):
			var lamp := _make_light(Vector3(float(lx), wall_h - 0.4, float(lz)), false)
			lamp.omni_range = 22.0

	# 8. 行走点记录
	for wx in range(8, int(tw) - 8, 8):
		for wz in range(8, int(th) - 8, 8):
			_mark_walk(Vector3(float(wx), 0.0, float(wz)))
			_mark_walk(Vector3(float(wx) + 4.0, 0.0, float(wz) + 4.0))

	_mark_walk(Vector3(26.0, 0.0, 28.0))
	_mark_walk(Vector3(34.0, 0.0, 28.0))
	_mark_walk(Vector3(31.0, 0.0, 42.0))

	spawn_cell = Vector3(31.0, 0.0, 48.0)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

## =====================================================================================
## Level 3「Electrical Station」电气站 —— 忠实于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-3）：
##   · 极度闷热、机器轰鸣的电缆隧道与变电走廊，高度 1.2~6.0m，平均 1.6m 狭窄逼仄走廊。
##   · 墙壁布满电线桥架、3~5 根挂墙电缆（直径 0.06m）、配电箱（0.6x0.9x0.25m）与变压器。
##   · 25%~35% 地面积水/油污/电缆积叠（厚度 0.15m），但不阻挡 walk_pts。
##   · 走廊贯穿约 120m，深处有 20x25m、高 8m 的中央变电大厅。
##   · 紫化（Purpification）：全后室仅记录到 17 例！
##     一具半截嵌进墙里的尸体，与周围墙体整体异变成紫色结晶，带有紫色 OmniLight3D 微光
##     和神秘字迹 "My beautiful creation..."！
## =====================================================================================
func _gen_electric() -> void:
	W = 28
	H = 28
	cell = 4.0
	wall_h = 3.2
	var tw := W * cell
	var th := H * cell
	_init_grid_open()

	var mat_elec_floor := _pbr("brushed_concrete_04", 2.0, Color(0.24, 0.25, 0.28))
	var mat_elec_wall := _pbr("dirty_tiles", 1.5, Color(0.32, 0.33, 0.36))
	var mat_tunnel_ceil := _pbr("concrete_slab_wall_02", 2.0, Color(0.28, 0.28, 0.30))
	var mat_cable := Geom.plain_material("cable_black", Color(0.12, 0.12, 0.13), 0.7, 0.0)
	var mat_box := Geom.plain_material("power_panel", Color(0.38, 0.40, 0.42), 0.4, 0.6)
	var mat_oil_puddle := StandardMaterial3D.new()
	mat_oil_puddle.albedo_color = Color(0.08, 0.08, 0.09, 0.9)
	mat_oil_puddle.roughness = 0.06
	mat_oil_puddle.metallic = 0.5
	mat_oil_puddle.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# 1. 基础地面与封闭外围
	var b_floor := Geom.Builder.new(); b_floor.mat = mat_elec_floor
	b_floor.box(Vector3(-1.0, -0.6, -1.0), Vector3(tw + 1.0, 0.0, th + 1.0))
	_commit_boxes(b_floor)

	var b_outer := Geom.Builder.new(); b_outer.mat = mat_elec_wall
	b_outer.box(Vector3(-1.0, 0, -1.0), Vector3(tw + 1.0, 8.5, 0))
	b_outer.box(Vector3(-1.0, 0, th), Vector3(tw + 1.0, 8.5, th + 1.0))
	b_outer.box(Vector3(-1.0, 0, 0), Vector3(0, 8.5, th))
	b_outer.box(Vector3(tw, 0, 0), Vector3(tw + 1.0, 8.5, th))
	_commit_boxes(b_outer)

	# 2. 狭窄逼仄走廊系统 (走廊宽 1.6m，高 1.6m~2.4m)
	var b_t_wall := Geom.Builder.new(); b_t_wall.mat = mat_elec_wall
	var b_t_ceil := Geom.Builder.new(); b_t_ceil.mat = mat_tunnel_ceil
	var b_cables := Geom.Builder.new(); b_cables.mat = mat_cable
	var b_boxes := Geom.Builder.new(); b_boxes.mat = mat_box
	var b_oil := Geom.Builder.new(); b_oil.mat = mat_oil_puddle

	var tunnel_coords := [12.0, 24.0, 36.0, 48.0, 60.0, 72.0]
	var corr_half_w := 0.8

	for i in range(tunnel_coords.size() - 1):
		for j in range(tunnel_coords.size() - 1):
			var x0: float = tunnel_coords[i] + corr_half_w
			var x1: float = tunnel_coords[i + 1] - corr_half_w
			var z0: float = tunnel_coords[j] + corr_half_w
			var z1: float = tunnel_coords[j + 1] - corr_half_w
			b_t_wall.box(Vector3(x0, 0, z0), Vector3(x1, 2.4, z1))

	for i in range(tunnel_coords.size()):
		var tx: float = tunnel_coords[i]
		var ch: float = 2.4 if (i % 2 == 0) else 2.8
		b_t_ceil.box(Vector3(tx - corr_half_w, ch, 8.0), Vector3(tx + corr_half_w, ch + 0.3, 76.0))

		for cable_idx in range(4):
			var cy := 0.6 + float(cable_idx) * 0.22
			b_cables.box(Vector3(tx - corr_half_w, cy - 0.03, 8.0), Vector3(tx - corr_half_w + 0.06, cy + 0.03, 76.0))
			b_cables.box(Vector3(tx + corr_half_w - 0.06, cy - 0.03, 8.0), Vector3(tx + corr_half_w, cy + 0.03, 76.0))

		for pz in range(14, 70, 16):
			b_boxes.box(Vector3(tx - corr_half_w, 0.8, float(pz) - 0.3), Vector3(tx - corr_half_w + 0.25, 1.7, float(pz) + 0.3))

	for j in range(tunnel_coords.size()):
		var tz: float = tunnel_coords[j]
		var ch2: float = 2.4 if (j % 2 == 1) else 2.8
		b_t_ceil.box(Vector3(8.0, ch2, tz - corr_half_w), Vector3(76.0, ch2 + 0.3, tz + corr_half_w))

		for cable_idx in range(3):
			var cy2 := 0.7 + float(cable_idx) * 0.25
			b_cables.box(Vector3(8.0, cy2 - 0.03, tz - corr_half_w), Vector3(76.0, cy2 + 0.03, tz - corr_half_w + 0.06))

	for i in range(tunnel_coords.size()):
		var tx: float = tunnel_coords[i]
		for pz in range(12, 70, 8):
			if rng.randf() < 0.30:
				b_oil.box(Vector3(tx - corr_half_w + 0.05, 0.005, float(pz) - 1.5), Vector3(tx + corr_half_w - 0.05, 0.015, float(pz) + 1.5))

	_commit_boxes(b_t_wall)
	_commit_boxes(b_t_ceil)
	_commit_boxes(b_cables)
	_commit_boxes(b_boxes)
	if not b_oil.is_empty():
		var omi: MeshInstance3D = b_oil.build(b_oil.mat)
		add_child(omi)

	# 3. 中央变电大厅 (20m x 25m, 高 8.0m！X: 84..104, Z: 50..75)
	var gx0 := 84.0; var gx1 := 104.0
	var gz0 := 50.0; var gz1 := 75.0
	var gh := 8.0

	var b_gen_hall := Geom.Builder.new(); b_gen_hall.mat = mat_elec_wall
	var b_gen_ceil := Geom.Builder.new(); b_gen_ceil.mat = mat_tunnel_ceil
	var b_gen_mach := Geom.Builder.new(); b_gen_mach.mat = Geom.plain_material("machinery_dark", Color(0.2, 0.22, 0.25), 0.4, 0.7)

	b_gen_hall.box(Vector3(gx0, 0, gz0 - 0.4), Vector3(gx1, gh, gz0))
	b_gen_hall.box(Vector3(gx0, 0, gz1), Vector3(gx1, gh, gz1 + 0.4))
	b_gen_hall.box(Vector3(gx0 - 0.4, 0, gz0), Vector3(gx0, gh, gz1))
	b_gen_hall.box(Vector3(gx1, 0, gz0), Vector3(gx1 + 0.4, gh, gz1))
	b_gen_ceil.box(Vector3(gx0, gh, gz0), Vector3(gx1, gh + 0.5, gz1))

	b_gen_mach.box(Vector3(88.0, 0, 56.0), Vector3(100.0, 3.5, 60.0))
	b_gen_mach.box(Vector3(88.0, 0, 65.0), Vector3(100.0, 3.5, 69.0))
	for ins_x in [90.0, 94.0, 98.0]:
		b_gen_mach.box(Vector3(ins_x - 0.3, 3.5, 57.7), Vector3(ins_x + 0.3, 5.2, 58.3))
		b_gen_mach.box(Vector3(ins_x - 0.3, 3.5, 66.7), Vector3(ins_x + 0.3, 5.2, 67.3))

	b_gen_mach.box(Vector3(gx0, 4.2, gz0), Vector3(gx0 + 2.0, 4.4, gz1))
	b_gen_mach.box(Vector3(gx1 - 2.0, 4.2, gz0), Vector3(gx1, 4.4, gz1))

	var mat_panel_screen := StandardMaterial3D.new()
	mat_panel_screen.albedo_color = Color(0.9, 0.95, 1.0)
	mat_panel_screen.emission_enabled = true
	mat_panel_screen.emission = Color(0.9, 0.95, 1.0)
	mat_panel_screen.emission_energy_multiplier = 3.2
	var b_mach_screen := Geom.Builder.new(); b_mach_screen.mat = mat_panel_screen
	for mx in [89.0, 93.0, 97.0]:
		b_mach_screen.box(Vector3(mx, 1.4, 55.9), Vector3(mx + 1.2, 2.1, 56.0))
		b_mach_screen.box(Vector3(mx, 1.4, 69.0), Vector3(mx + 1.2, 2.1, 69.1))
	_commit_boxes(b_mach_screen)

	_commit_boxes(b_gen_hall)
	_commit_boxes(b_gen_ceil)
	_commit_boxes(b_gen_mach)

	# 4. 紫化（Purpification）绝妙核心场景 —— 全后室仅记录到 17 例！
	var px0 := 84.0; var px1 := 92.0
	var pz0 := 18.0; var pz1 := 26.0

	var mat_purple := StandardMaterial3D.new()
	mat_purple.albedo_color = Color(0.65, 0.05, 0.85)
	mat_purple.emission_enabled = true
	mat_purple.emission = Color(0.85, 0.1, 0.95)
	mat_purple.emission_energy_multiplier = 2.2
	mat_purple.roughness = 0.2
	mat_purple.metallic = 0.1

	var b_purp := Geom.Builder.new(); b_purp.mat = mat_purple
	var b_purp_room := Geom.Builder.new(); b_purp_room.mat = mat_elec_wall
	var b_purp_ceil := Geom.Builder.new(); b_purp_ceil.mat = mat_tunnel_ceil

	b_purp_ceil.box(Vector3(px0, 3.0, pz0), Vector3(px1, 3.3, pz1))
	b_purp_room.box(Vector3(px0, 0, pz0 - 0.3), Vector3(px1 + 0.3, 3.0, pz0))
	b_purp_room.box(Vector3(px0, 0, pz1), Vector3(px1 + 0.3, 3.0, pz1 + 0.3))
	b_purp_room.box(Vector3(px1, 0, pz0), Vector3(px1 + 0.3, 3.0, pz1))

	var wall_center_z := (pz0 + pz1) * 0.5
	b_purp.box(Vector3(px1 - 0.45, 0.9, wall_center_z - 0.25), Vector3(px1 + 0.1, 1.45, wall_center_z + 0.25))
	b_purp.box(Vector3(px1 - 0.38, 1.45, wall_center_z - 0.16), Vector3(px1 + 0.05, 1.78, wall_center_z + 0.16))
	b_purp.box(Vector3(px1 - 0.75, 1.05, wall_center_z + 0.2), Vector3(px1 - 0.35, 1.18, wall_center_z + 0.32))

	for vi in range(7):
		var v_off := (float(vi) - 3.0) * 0.75
		b_purp.box(Vector3(px1 - 0.08, 0.2 + float(vi) * 0.35, wall_center_z + v_off - 0.2),
			Vector3(px1 + 0.02, 0.5 + float(vi) * 0.35, wall_center_z + v_off + 0.2))
		b_purp.box(Vector3(px1 - 1.8 + float(vi) * 0.22, 0.005, wall_center_z + v_off * 0.6),
			Vector3(px1 - 0.1, 0.04, wall_center_z + v_off * 0.6 + 0.35))

	_commit_boxes(b_purp_room)
	_commit_boxes(b_purp_ceil)
	_commit_boxes(b_purp)

	var label_purp := Props.make_label3d("My beautiful creation...", 28, Color(0.9, 0.3, 1.0))
	label_purp.position = Vector3(px1 - 0.06, 2.1, wall_center_z)
	label_purp.rotation.y = -PI * 0.5
	add_child(label_purp)

	var purp_light := OmniLight3D.new()
	purp_light.light_color = Color(0.78, 0.12, 0.98)
	purp_light.light_energy = 2.6
	purp_light.omni_range = 6.5
	purp_light.position = Vector3((px0 + px1) * 0.5, 2.2, wall_center_z)
	add_child(purp_light)

	# 5. 灯光布设
	for tx in tunnel_coords:
		for tz in tunnel_coords:
			var lamp := _make_light(Vector3(tx, 2.2, tz), false)
			lamp.light_color = def.get("light_col", Color(0.88, 0.90, 0.95))
			lamp.light_energy = float(def.get("light_e", 3.2))
			lamp.omni_range = 10.0
	for i in range(tunnel_coords.size() - 1):
		for tz in tunnel_coords:
			var mid_x: float = (tunnel_coords[i] + tunnel_coords[i+1]) * 0.5
			var lamp := _make_light(Vector3(mid_x, 2.2, tz), false)
			lamp.light_energy = float(def.get("light_e", 3.0)) * 0.9
			lamp.omni_range = 9.0
	for j in range(tunnel_coords.size() - 1):
		for tx in tunnel_coords:
			var mid_z: float = (tunnel_coords[j] + tunnel_coords[j+1]) * 0.5
			var lamp := _make_light(Vector3(tx, 2.2, mid_z), false)
			lamp.light_energy = float(def.get("light_e", 3.0)) * 0.9
			lamp.omni_range = 9.0

	var l_h1 := _make_light(Vector3(94.0, 4.5, 58.0), false)
	l_h1.omni_range = 18.0
	l_h1.light_energy = float(def.get("light_e", 4.0)) * 1.3
	var l_h2 := _make_light(Vector3(94.0, 4.5, 67.0), false)
	l_h2.omni_range = 18.0
	l_h2.light_energy = float(def.get("light_e", 4.0)) * 1.3
	for hx in [86.0, 94.0, 102.0]:
		for hz in [52.0, 73.0]:
			var wl := _make_light(Vector3(hx, 3.2, hz), false)
			wl.omni_range = 14.0
			wl.light_energy = float(def.get("light_e", 4.0))

	# 6. 行走点生成
	for i in range(tunnel_coords.size()):
		var tx: float = tunnel_coords[i]
		for pz in range(8, 76, 4):
			_mark_walk(Vector3(tx, 0.0, float(pz)))
	for j in range(tunnel_coords.size()):
		var tz: float = tunnel_coords[j]
		for px in range(8, 76, 4):
			_mark_walk(Vector3(float(px), 0.0, tz))

	for gx in range(int(gx0) + 2, int(gx1) - 2, 4):
		for gz in range(int(gz0) + 2, int(gz1) - 2, 4):
			_mark_walk(Vector3(float(gx), 0.0, float(gz)))

	_mark_walk(Vector3((px0 + px1) * 0.5, 0.0, wall_center_z))
	_mark_walk(Vector3(px1 - 1.2, 0.0, wall_center_z))

	spawn_cell = Vector3(12.0, 0.0, 12.0)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)


## =====================================================================================
## 欢乐号游轮（Level 26「The SS Fun =)」）—— 忠于 Wikidot 原著
##
## 原著描述（backrooms-wiki.wikidot.com/level-26）：
##   · 一艘近 500 英尺（约 150 米）、宽约 60 英尺（18 米）的远洋游轮
##   · 原名 Adventure，船名被涂改成 SS Fun =)
##   · 靠绿雾切入切出移动，电力永不中断
##   · 上甲板：被派对客糟蹋成垃圾场，满地血污；血红色的泳池（漂浮遇害者遗物）；
##     露天餐厅/酒吧残骸（翻倒桌椅、破碎吊灯）；甲板栏杆、舷窗、救生艇架
##   · 主轴走廊贯穿船体（>60米），两侧成排对称客舱（现在是垃圾堆）
##   · 下甲板：无限延伸的派对房间与走廊，派对客总部
## =====================================================================================
func _gen_cruise() -> void:
	_init_grid_open()
	var tw := W * cell
	var th := H * cell

	# 标记船体网格范围（保证寻路/切出只在船体内部）
	# W=36, H=18, cell=4.0
	for i in range(W):
		for j in range(H):
			grid[i][j] = (i >= 2 and i <= 33 and j >= 6 and j <= 11)

	# 材质定义
	var mat_hull := Geom.plain_material("cruise_hull", Color(0.18, 0.20, 0.22), 0.7, 0.4)
	var mat_deck := Geom.plain_material("cruise_deck", Color(0.48, 0.38, 0.26), 0.75, 0.05)
	var mat_cabin_floor := Geom.plain_material("cruise_cabin_floor", Color(0.40, 0.32, 0.26), 0.85, 0.0)
	var mat_party_floor := Geom.plain_material("cruise_party_floor", Color(0.56, 0.35, 0.42), 0.7, 0.0)
	var mat_cabin_wall := Geom.plain_material("cruise_cabin_wall", Color(0.78, 0.74, 0.62), 0.8, 0.0)
	var mat_party_wall := Geom.plain_material("cruise_party_wall", Color(0.82, 0.75, 0.45), 0.7, 0.0)
	var mat_super := Geom.plain_material("cruise_super", Color(0.84, 0.82, 0.80), 0.6, 0.1)
	var mat_rail := Geom.plain_material("cruise_rail", Color(0.92, 0.92, 0.94), 0.3, 0.5)
	var mat_davit := Geom.plain_material("cruise_davit", Color(0.25, 0.27, 0.30), 0.4, 0.7)
	var mat_blood := Geom.plain_material("cruise_blood", Color(0.35, 0.02, 0.03), 0.2, 0.0)
	var mat_brass := Geom.plain_material("cruise_brass", Color(0.72, 0.60, 0.28), 0.3, 0.8)

	var b_hull := Geom.Builder.new(); b_hull.mat = mat_hull
	var b_deck := Geom.Builder.new(); b_deck.mat = mat_deck
	var b_cfloor := Geom.Builder.new(); b_cfloor.mat = mat_cabin_floor
	var b_pfloor := Geom.Builder.new(); b_pfloor.mat = mat_party_floor
	var b_cwall := Geom.Builder.new(); b_cwall.mat = mat_cabin_wall
	var b_pwall := Geom.Builder.new(); b_pwall.mat = mat_party_wall
	var b_super := Geom.Builder.new(); b_super.mat = mat_super
	var b_rail := Geom.Builder.new(); b_rail.mat = mat_rail
	var b_davit := Geom.Builder.new(); b_davit.mat = mat_davit
	var b_blood := Geom.Builder.new(); b_blood.mat = mat_blood
	var b_metal := Geom.Builder.new(); b_metal.mat = mat_brass

	var cz := 36.0 # 船体中心线 Z
	var port_z := 25.0
	var star_z := 47.0

	# -------------------------------------------------------------
	# 1. 船体外壳 (Hull) & 船底
	# -------------------------------------------------------------
	# 主船体（X: 20 -> 134, Z: 25 -> 47, Y: -2.5 -> 3.6）
	b_hull.box(Vector3(20.0, -2.5, port_z), Vector3(134.0, 0.0, star_z)) # 船底主基座
	b_hull.box(Vector3(20.0, -2.5, port_z - 0.4), Vector3(134.0, 3.6, port_z)) # 左舷外壳
	b_hull.box(Vector3(20.0, -2.5, star_z), Vector3(134.0, 3.6, star_z + 0.4)) # 右舷外壳
	b_hull.box(Vector3(134.0, -2.5, port_z - 0.4), Vector3(134.4, 3.6, star_z + 0.4)) # 艉部外壁

	# 船艏尖楔形外壳 (X: 8 -> 20)
	var bow_segs := [
		{"x0": 8.0, "x1": 12.0, "z0": cz - 3.5, "z1": cz + 3.5},
		{"x0": 12.0, "x1": 16.0, "z0": cz - 6.5, "z1": cz + 6.5},
		{"x0": 16.0, "x1": 20.0, "z0": cz - 9.5, "z1": cz + 9.5},
	]
	for seg in bow_segs:
		b_hull.box(Vector3(seg["x0"], -2.5, seg["z0"]), Vector3(seg["x1"], 3.6, seg["z1"]))
		b_deck.box(Vector3(seg["x0"], 3.5, seg["z0"]), Vector3(seg["x1"], 3.6, seg["z1"]))

	# -------------------------------------------------------------
	# 2. 地板与天花板分层
	# -------------------------------------------------------------
	# 主甲板地板 (Y = 0.0): X 16 -> 96 为客舱区，X 96 -> 134 为派对区
	b_cfloor.box(Vector3(16.0, -0.3, port_z), Vector3(96.0, 0.0, star_z))
	b_pfloor.box(Vector3(96.0, -0.3, port_z), Vector3(134.0, 0.0, star_z))

	# 上甲板地板 / 主甲板吊顶 (Y = 3.6)
	b_deck.box(Vector3(20.0, 3.5, port_z), Vector3(27.0, 3.6, star_z))
	b_deck.box(Vector3(27.0, 3.5, port_z), Vector3(33.0, 3.6, 34.6))
	b_deck.box(Vector3(27.0, 3.5, 37.4), Vector3(33.0, 3.6, star_z))
	b_deck.box(Vector3(33.0, 3.5, port_z), Vector3(42.0, 3.6, star_z))
	# 泳池两侧与两头甲板
	b_deck.box(Vector3(42.0, 3.5, port_z), Vector3(54.0, 3.6, 32.5))
	b_deck.box(Vector3(42.0, 3.5, 39.5), Vector3(54.0, 3.6, star_z))
	b_deck.box(Vector3(54.0, 3.5, port_z), Vector3(64.0, 3.6, star_z))
	# 餐厅内部地板 (X: 64 -> 92)
	b_deck.box(Vector3(64.0, 3.5, port_z), Vector3(91.0, 3.6, star_z))
	b_deck.box(Vector3(91.0, 3.5, port_z), Vector3(97.0, 3.6, 34.6))
	b_deck.box(Vector3(91.0, 3.5, 37.4), Vector3(97.0, 3.6, star_z))
	b_deck.box(Vector3(97.0, 3.5, port_z), Vector3(134.0, 3.6, star_z))

	# -------------------------------------------------------------
	# 3. 主甲板主轴走廊（>60m）与成排客舱
	# -------------------------------------------------------------
	# 走廊净宽 2.8m (Z: 34.6 -> 37.4), 长度 X: 18 -> 94 (共 76 米，远超 60 米要求！)
	var x_cabins := [18.0, 28.0, 38.0, 48.0, 58.0, 68.0, 78.0, 88.0]
	for k in range(x_cabins.size() - 1):
		var x0: float = x_cabins[k]
		var x1: float = x_cabins[k + 1]
		var mid_x: float = (x0 + x1) * 0.5

		# 走廊左舷隔墙 (Z = 34.6)，留 1.2m 门洞
		b_cwall.box(Vector3(x0, 0.0, 34.4), Vector3(mid_x - 0.6, 3.6, 34.6))
		b_cwall.box(Vector3(mid_x + 0.6, 0.0, 34.4), Vector3(x1, 3.6, 34.6))
		b_cwall.box(Vector3(mid_x - 0.6, 2.4, 34.4), Vector3(mid_x + 0.6, 3.6, 34.6))

		# 走廊右舷隔墙 (Z = 37.4)，留 1.2m 门洞
		b_cwall.box(Vector3(x0, 0.0, 37.4), Vector3(mid_x - 0.6, 3.6, 37.6))
		b_cwall.box(Vector3(mid_x + 0.6, 0.0, 37.4), Vector3(x1, 3.6, 37.6))
		b_cwall.box(Vector3(mid_x - 0.6, 2.4, 37.4), Vector3(mid_x + 0.6, 3.6, 37.6))

		# 客舱间横向隔墙
		b_cwall.box(Vector3(x0, 0.0, port_z), Vector3(x0 + 0.2, 3.6, 34.6))
		b_cwall.box(Vector3(x0, 0.0, 37.4), Vector3(x0 + 0.2, 3.6, star_z))

		# 舷窗 (Portholes): 外墙上的黄铜圆环与暗色反光玻璃
		b_metal.box(Vector3(mid_x - 0.5, 1.4, port_z - 0.05), Vector3(mid_x + 0.5, 2.4, port_z + 0.05))
		b_metal.box(Vector3(mid_x - 0.5, 1.4, star_z - 0.05), Vector3(mid_x + 0.5, 2.4, star_z + 0.05))

		# 客舱内布置（曾经的客舱，现在被派对客糟蹋成垃圾堆）
		var c_port := Vector3(mid_x, 0.0, 29.5)
		if ModelsDB.has("prop_bed"):
			_spawn_model("prop_bed", c_port + Vector3(-1.2, 0, -2.5), true, 0.0)
		if ModelsDB.has("prop_suitcase") and k % 2 == 0:
			_spawn_model("prop_suitcase", c_port + Vector3(0.8, 0, 1.0), false, rng.randf_range(0, TAU))
		if ModelsDB.has("prop_box_cardboard"):
			_spawn_model("prop_box_cardboard", c_port + Vector3(-0.5, 0, 1.5), true, rng.randf_range(0, TAU))

		var c_star := Vector3(mid_x, 0.0, 42.5)
		if ModelsDB.has("prop_bed"):
			_spawn_model("prop_bed", c_star + Vector3(-1.2, 0, 2.5), true, PI)
		if ModelsDB.has("prop_nightstand"):
			_spawn_model("prop_nightstand", c_star + Vector3(1.0, 0, -1.0), true, rng.randf_range(0, TAU))
		if ModelsDB.has("prop_trash_can_metal") and k % 3 == 0:
			_spawn_model("prop_trash_can_metal", c_star + Vector3(-1.0, 0, -2.0), false, 0.0)

		# 客舱内地面积血
		b_blood.box(Vector3(mid_x - 1.0, 0.01, 28.5), Vector3(mid_x + 0.8, 0.02, 31.0))
		b_blood.box(Vector3(mid_x - 0.6, 0.01, 41.0), Vector3(mid_x + 1.2, 0.02, 43.5))

		# 记录客舱与走廊漫步点
		walk_pts.append(c_port)
		walk_pts.append(c_star)
		walk_pts.append(Vector3(mid_x, 0.2, cz))

	# 封死走廊前后端隔墙
	b_cwall.box(Vector3(17.8, 0.0, port_z), Vector3(18.0, 3.6, star_z))
	b_cwall.box(Vector3(88.0, 0.0, port_z), Vector3(88.2, 3.6, 34.6))
	b_cwall.box(Vector3(88.0, 0.0, 37.4), Vector3(88.2, 3.6, star_z))

	# 走廊吊灯
	for lx in range(20, 92, 8):
		var cl := _make_light(Vector3(float(lx), 3.2, cz), true)
		cl.light_color = Color(1.0, 0.88, 0.60)
		cl.light_energy = 2.2
		cl.omni_range = 8.0

	# -------------------------------------------------------------
	# 4. 双向连通楼梯（甲板层与下层连通）
	# -------------------------------------------------------------
	# 前部阶梯: X 27 -> 33, 从上甲板 Y=3.6 下到主甲板 Y=0.0
	var stair_steps := 16
	for s in range(stair_steps):
		var t0 := float(s) / float(stair_steps)
		var t1 := float(s + 1) / float(stair_steps)
		var sx0 := lerpf(27.0, 33.0, t0)
		var sx1 := lerpf(27.0, 33.0, t1)
		var sy0 := lerpf(3.6, 0.0, t0)
		b_deck.box(Vector3(sx0, 0.0, 34.6), Vector3(sx1, sy0, 37.4))
		walk_pts.append(Vector3((sx0 + sx1) * 0.5, sy0 + 0.3, cz))

	# 后部阶梯: X 91 -> 97, 从上甲板餐厅 Y=3.6 下到下甲板派对区 Y=0.0
	for s in range(stair_steps):
		var t0 := float(s) / float(stair_steps)
		var t1 := float(s + 1) / float(stair_steps)
		var sx0 := lerpf(91.0, 97.0, t0)
		var sx1 := lerpf(91.0, 97.0, t1)
		var sy0 := lerpf(3.6, 0.0, t0)
		b_deck.box(Vector3(sx0, 0.0, 34.6), Vector3(sx1, sy0, 37.4))
		walk_pts.append(Vector3((sx0 + sx1) * 0.5, sy0 + 0.3, cz))

	# -------------------------------------------------------------
	# 5. 上甲板露天平台（栏杆、救生艇架、涂鸦、血池与躺椅）
	# -------------------------------------------------------------
	# 船舷栏杆 (Railings): 三横两立柱制式
	for rx in range(12, 134, 3):
		var fx := float(rx)
		b_rail.box(Vector3(fx - 0.04, 3.6, port_z - 0.04), Vector3(fx + 0.04, 4.75, port_z + 0.04))
		b_rail.box(Vector3(fx - 0.04, 3.6, star_z - 0.04), Vector3(fx + 0.04, 4.75, star_z + 0.04))
	b_rail.box(Vector3(12.0, 4.70, port_z - 0.03), Vector3(134.0, 4.76, port_z + 0.03))
	b_rail.box(Vector3(12.0, 4.25, port_z - 0.02), Vector3(134.0, 4.29, port_z + 0.02))
	b_rail.box(Vector3(12.0, 3.85, port_z - 0.02), Vector3(134.0, 3.89, port_z + 0.02))
	b_rail.box(Vector3(12.0, 4.70, star_z - 0.03), Vector3(134.0, 4.76, star_z + 0.03))
	b_rail.box(Vector3(12.0, 4.25, star_z - 0.02), Vector3(134.0, 4.29, star_z + 0.02))
	b_rail.box(Vector3(12.0, 3.85, star_z - 0.02), Vector3(134.0, 3.89, star_z + 0.02))

	# 救生艇架 (Lifeboat Davits): 坚固的吊艇钢架
	var davit_pos := [22.0, 38.0, 56.0, 102.0, 118.0]
	for dx in davit_pos:
		# 左舷吊架
		b_davit.box(Vector3(dx - 0.15, 3.6, port_z - 0.15), Vector3(dx + 0.15, 6.2, port_z + 0.15))
		b_davit.box(Vector3(dx - 0.12, 6.0, port_z - 1.5), Vector3(dx + 0.12, 6.2, port_z + 0.15))
		b_davit.box(Vector3(dx - 0.02, 4.2, port_z - 1.4), Vector3(dx + 0.02, 6.0, port_z - 1.36))
		# 右舷吊架
		b_davit.box(Vector3(dx - 0.15, 3.6, star_z - 0.15), Vector3(dx + 0.15, 6.2, star_z + 0.15))
		b_davit.box(Vector3(dx - 0.12, 6.0, star_z - 0.15), Vector3(dx + 0.12, 6.2, star_z + 1.5))
		b_davit.box(Vector3(dx - 0.02, 4.2, star_z + 1.36), Vector3(dx + 0.02, 6.0, star_z + 1.4))

	# 船艏立面 (X = 26.0) 与涂改船名涂鸦
	b_super.box(Vector3(25.8, 3.6, port_z), Vector3(26.0, 6.8, star_z))
	var graffiti := Label3D.new()
	graffiti.text = "~~Adventure~~\nSS Fun =)"
	graffiti.font_size = 56
	graffiti.modulate = Color(0.85, 0.12, 0.15)
	graffiti.pixel_size = 0.008
	graffiti.position = Vector3(25.7, 5.2, cz)
	graffiti.rotation.y = -PI * 0.5
	add_child(graffiti)

	# 艏部露天甲板垃圾堆
	if ModelsDB.has("prop_box_cardboard"):
		_spawn_model("prop_box_cardboard", Vector3(18.0, 3.6, cz + 2.0), true, 0.4)
		_spawn_model("prop_box_cardboard", Vector3(17.5, 3.6, cz - 1.8), true, -0.6)
	if ModelsDB.has("prop_barrel"):
		_spawn_model("prop_barrel", Vector3(21.0, 3.6, cz + 3.2), true, 0.0)

	# -------------------------------------------------------------
	# 6. 上甲板血色泳池 (The Crimson Pool) & 池边躺椅
	# -------------------------------------------------------------
	# 泳池池底与侧壁
	b_hull.box(Vector3(42.0, 2.2, 32.5), Vector3(54.0, 2.3, 39.5))
	b_hull.box(Vector3(41.8, 2.2, 32.3), Vector3(42.0, 3.6, 39.7))
	b_hull.box(Vector3(54.0, 2.2, 32.3), Vector3(54.2, 3.6, 39.7))
	b_hull.box(Vector3(41.8, 2.2, 32.3), Vector3(54.2, 3.6, 32.5))
	b_hull.box(Vector3(41.8, 2.2, 39.5), Vector3(54.2, 3.6, 39.7))
	# 泳池外凸起边框 (Pool Rim)
	b_super.box(Vector3(41.6, 3.6, 32.1), Vector3(54.4, 3.95, 32.6))
	b_super.box(Vector3(41.6, 3.6, 39.4), Vector3(54.4, 3.95, 39.9))
	b_super.box(Vector3(41.6, 3.6, 32.1), Vector3(42.1, 3.95, 39.9))
	b_super.box(Vector3(53.9, 3.6, 32.1), Vector3(54.4, 3.95, 39.9))

	# 血红色半透明水体 (Crimson Pool Water)
	var pool_water := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(12.0, 7.0)
	pool_water.mesh = qm
	pool_water.rotation.x = -PI * 0.5
	pool_water.position = Vector3(48.0, 3.5, cz)
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.68, 0.05, 0.05, 0.82)
	water_mat.roughness = 0.05
	water_mat.metallic = 0.1
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.emission_enabled = true
	water_mat.emission = Color(0.35, 0.02, 0.02)
	water_mat.emission_energy_multiplier = 0.8
	pool_water.material_override = water_mat
	add_child(pool_water)

	# 泳池内漂浮遇害者残骸 / 遗物
	if ModelsDB.has("prop_suitcase"):
		_spawn_model("prop_suitcase", Vector3(45.0, 3.48, cz - 1.2), false, 0.8)
		_spawn_model("prop_suitcase", Vector3(50.0, 3.48, cz + 1.5), false, -1.2)
	if ModelsDB.has("blend_boots"):
		_spawn_model("blend_boots", Vector3(47.5, 3.48, cz - 0.5), false, 2.1)
	elif ModelsDB.has("prop_box_cardboard"):
		_spawn_model("prop_box_cardboard", Vector3(47.5, 3.48, cz - 0.5), false, 2.1)

	# 池边躺椅 (Sun Loungers): 泳池两侧成排布置
	for px in range(43, 54, 3):
		var flx := float(px)
		var chair_l := Props.box_mesh(Vector3(1.8, 0.35, 0.75), Geom.plain_material("deck_lounger", Color(0.72, 0.70, 0.65), 0.6), Vector3(0, 0.175, 0))
		chair_l.position = Vector3(flx, 3.6, 30.2)
		chair_l.rotation.y = PI * 0.5
		add_child(chair_l)
		var chair_r := Props.box_mesh(Vector3(1.8, 0.35, 0.75), Geom.plain_material("deck_lounger", Color(0.72, 0.70, 0.65), 0.6), Vector3(0, 0.175, 0))
		chair_r.position = Vector3(flx, 3.6, 41.8)
		chair_r.rotation.y = -PI * 0.5
		add_child(chair_r)

	# 泳池周边大片血渍贴花与垃圾
	b_blood.box(Vector3(39.0, 3.61, 29.0), Vector3(43.0, 3.62, 33.0))
	b_blood.box(Vector3(53.0, 3.61, 38.0), Vector3(57.0, 3.62, 43.0))
	b_blood.box(Vector3(45.0, 3.61, 28.0), Vector3(51.0, 3.62, 31.5))
	for wx in range(36, 62, 4):
		walk_pts.append(Vector3(float(wx), 3.8, 28.5))
		walk_pts.append(Vector3(float(wx), 3.8, 43.5))

	# -------------------------------------------------------------
	# 7. 餐厅与酒吧区域残骸 (Restaurant / Bar / Lounge)
	# -------------------------------------------------------------
	# 上层建筑外立面 (X: 64 -> 92, Z: 25 -> 47, Y: 3.6 -> 6.8)
	b_super.box(Vector3(64.0, 3.6, port_z), Vector3(64.2, 6.8, star_z))
	b_super.box(Vector3(92.0, 3.6, port_z), Vector3(92.2, 6.8, star_z))
	b_super.box(Vector3(64.0, 3.6, port_z), Vector3(92.0, 6.8, port_z + 0.3))
	b_super.box(Vector3(64.0, 3.6, star_z - 0.3), Vector3(92.0, 6.8, star_z))
	b_super.box(Vector3(64.0, 6.8, port_z), Vector3(92.0, 7.0, star_z))

	# 吧台 (Bar Counter: L形木质长台)
	b_cwall.box(Vector3(68.0, 3.6, 28.0), Vector3(78.0, 4.65, 29.0))
	b_cwall.box(Vector3(77.0, 3.6, 29.0), Vector3(78.0, 4.65, 33.0))
	# 吧台后酒架
	b_cwall.box(Vector3(68.0, 4.2, port_z + 0.35), Vector3(78.0, 6.2, port_z + 0.75))

	# 餐厅内翻倒的桌椅
	var dining_spots := [
		Vector3(70.0, 3.6, 38.0), Vector3(75.0, 3.6, 42.0),
		Vector3(82.0, 3.6, 32.0), Vector3(84.0, 3.6, 40.0),
		Vector3(88.0, 3.6, 36.0),
	]
	for idx in range(dining_spots.size()):
		var pt: Vector3 = dining_spots[idx]
		if ModelsDB.has("prop_table_wood"):
			var t := _spawn_model("prop_table_wood", pt, true, rng.randf_range(0, TAU))
			if t != null and idx % 2 == 1:
				t.rotation.z = 1.4
		if ModelsDB.has("prop_chair_school"):
			var c1 := _spawn_model("prop_chair_school", pt + Vector3(0.9, 0, 0.4), false, rng.randf_range(0, TAU))
			if c1 != null and idx % 3 == 0:
				c1.rotation.x = 1.3

	# 破碎的吊灯 (Broken Hanging Chandelier)
	var chandelier := Node3D.new()
	var ch_mesh := Props.box_mesh(Vector3(1.2, 0.25, 1.2), mat_brass, Vector3(0, 0, 0))
	chandelier.add_child(ch_mesh)
	chandelier.position = Vector3(77.0, 5.4, cz)
	chandelier.rotation.z = 0.35
	chandelier.rotation.x = -0.2
	var ch_light := OmniLight3D.new()
	ch_light.light_color = Color(1.0, 0.82, 0.45)
	ch_light.light_energy = 3.5
	ch_light.omni_range = 10.0
	chandelier.add_child(ch_light)
	add_child(chandelier)

	# 餐厅内部血迹与漫步点
	b_blood.box(Vector3(74.0, 3.61, 35.0), Vector3(79.0, 3.62, 40.0))
	for rx in range(68, 90, 4):
		walk_pts.append(Vector3(float(rx), 3.8, cz))
		walk_pts.append(Vector3(float(rx), 3.8, 38.0))

	# -------------------------------------------------------------
	# 8. 下甲板派对总部 (Lower Deck Party Headquarters, X: 96 -> 134)
	# -------------------------------------------------------------
	b_pwall.box(Vector3(108.0, 0.0, port_z), Vector3(108.2, 3.6, 32.0))
	b_pwall.box(Vector3(108.0, 0.0, 38.0), Vector3(108.2, 3.6, star_z))
	b_pwall.box(Vector3(120.0, 0.0, port_z), Vector3(120.2, 3.6, cz - 1.5))
	b_pwall.box(Vector3(120.0, 0.0, cz + 1.5), Vector3(120.2, 3.6, star_z))
	b_pwall.box(Vector3(96.0, 0.0, cz - 0.1), Vector3(120.0, 3.6, cz + 0.1))

	for px in range(100, 132, 6):
		walk_pts.append(Vector3(float(px), 0.2, 30.0))
		walk_pts.append(Vector3(float(px), 0.2, 42.0))

	# 派对气球
	var party_cols := [Color(0.72, 0.22, 0.24), Color(0.24, 0.38, 0.65), Color(0.75, 0.62, 0.25), Color(0.28, 0.58, 0.35), Color(0.68, 0.32, 0.58)]
	for nb in range(45):
		var b_pos := Vector3(rng.randf_range(98.0, 132.0), 2.2 + rng.randf() * 0.9, rng.randf_range(port_z + 1.5, star_z - 1.5))
		var bal := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.18
		bal.mesh = sph
		bal.material_override = Geom.plain_material("partybal" + str(nb), party_cols[rng.randi() % party_cols.size()], 0.85)
		bal.position = b_pos
		add_child(bal)

	# 派对长桌与蛋糕（千万别吃）
	var cake_spots := [
		Vector3(104.0, 0.0, 30.0), Vector3(114.0, 0.0, 42.0),
		Vector3(126.0, 0.0, 32.0), Vector3(128.0, 0.0, 41.0),
	]
	for cs in cake_spots:
		var tab := Props.box_mesh(Vector3(1.8, 0.75, 1.0), Geom.plain_material("partytab", Color(0.55, 0.50, 0.44), 0.9), Vector3(0, 0.375, 0))
		tab.position = cs
		add_child(tab)
		var body := Geom.box_body(Vector3(1.8, 0.8, 1.0))
		body.position = Vector3(0, 0.4, 0)
		tab.add_child(body)
		var cake := Props.box_mesh(Vector3(0.45, 0.28, 0.45), Geom.plain_material("cake", Color(0.85, 0.78, 0.68), 0.9), Vector3(0, 0.9, 0))
		tab.add_child(cake)

	# 墙壁笑脸 =) 涂鸦
	var smiley_spots := [
		{"pos": Vector3(107.9, 2.0, 30.0), "rot": PI * 0.5},
		{"pos": Vector3(120.3, 2.0, 42.0), "rot": -PI * 0.5},
		{"pos": Vector3(133.8, 2.0, cz), "rot": PI},
	]
	for sp in smiley_spots:
		var sl := Label3D.new()
		sl.text = "=)"
		sl.font_size = 64
		sl.modulate = Color(0.92, 0.15, 0.15)
		sl.pixel_size = 0.009
		sl.position = sp["pos"]
		sl.rotation.y = sp["rot"]
		add_child(sl)

	# 派对房间温暖明亮灯光
	for lx in [104, 114, 126]:
		var pl1 := _make_light(Vector3(float(lx), 3.1, 30.0), true)
		pl1.light_color = Color(1.0, 0.88, 0.52)
		pl1.light_energy = 2.6
		var pl2 := _make_light(Vector3(float(lx), 3.1, 42.0), true)
		pl2.light_color = Color(1.0, 0.88, 0.52)
		pl2.light_energy = 2.6

	# -------------------------------------------------------------
	# 9. 绿色浓雾区域 (Green Fog Volumes)
	# -------------------------------------------------------------
	var fog_boxes := [
		{"pos": Vector3(tw * 0.5, 2.0, port_z - 6.0), "size": Vector3(tw, 10.0, 14.0)},
		{"pos": Vector3(tw * 0.5, 2.0, star_z + 6.0), "size": Vector3(tw, 10.0, 14.0)},
		{"pos": Vector3(8.0, 2.0, cz), "size": Vector3(18.0, 10.0, 30.0)},
		{"pos": Vector3(136.0, 2.0, cz), "size": Vector3(18.0, 10.0, 30.0)},
	]
	for fb in fog_boxes:
		var fv := FogVolume.new()
		var fm := FogMaterial.new()
		fm.density = 0.85
		fm.albedo = Color(0.12, 0.46, 0.18)
		fm.emission = Color(0.04, 0.18, 0.06)
		fv.material = fm
		fv.size = fb["size"]
		fv.position = fb["pos"]
		add_child(fv)

	# -------------------------------------------------------------
	# 10. 几何体合并提交 (Commit)
	# -------------------------------------------------------------
	_commit_boxes(b_hull)
	_commit_boxes(b_deck)
	_commit_boxes(b_cfloor)
	_commit_boxes(b_pfloor)
	_commit_boxes(b_cwall)
	_commit_boxes(b_pwall)
	_commit_boxes(b_super)
	_commit_boxes(b_rail)
	_commit_boxes(b_davit)
	_commit_boxes(b_metal)

	# 血迹贴花几何（不参与物理碰撞）
	if not b_blood.is_empty():
		var blood_mi := b_blood.build(b_blood.mat)
		add_child(blood_mi)

	# 出生点设置在艏甲板
	spawn_cell = Vector3(18.0, 3.6, cz)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

# ------------------------------------------------------------------ 城市类

func _gen_city() -> void:
	var tw := W * cell; var th := H * cell
	# 地面：中央沥青车道 (y = 0.0，按真实尺寸 2m 平铺)
	var fb := _b("floor")
	fb.box(Vector3(-2, -0.6, -2), Vector3(tw + 2, 0, th + 2), 4 | 8)
	var fmi := fb.build(fb.mat)
	add_child(fmi)
	fmi.add_child(Geom.add_collision(fmi))

	var road_every := 4
	var wall_mat := _city_wall_material()

	# 建筑主体墙面（混凝土清水模版缝）
	var b_wall := Geom.Builder.new()
	b_wall.mat = wall_mat

	# 楼层挑檐线与窗台（每层 15cm 凸起挑檐色带）
	var b_cornice := Geom.Builder.new()
	b_cornice.mat = Geom.plain_material("city_cornice", Color(0.36, 0.37, 0.39), 0.75)

	# 深色反射玻璃窗格（低粗糙度、带金属度反射）
	var b_glass := Geom.Builder.new()
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.06, 0.08, 0.12)
	glass_mat.roughness = 0.08
	glass_mat.metallic = 0.25
	glass_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	glass_mat.metallic_specular = 0.85
	b_glass.mat = glass_mat

	# 底层商铺：金属门框、卷帘门、招牌
	var b_shop := Geom.Builder.new()
	b_shop.mat = Geom.plain_material("shop_metal", Color(0.24, 0.25, 0.27), 0.6, 0.3)

	var b_shutter := Geom.Builder.new()
	b_shutter.mat = Geom.pbr_texture("green_metal_rust", 2.0, Color(0.55, 0.58, 0.60))

	var b_sign := Geom.Builder.new()
	b_sign.mat = Geom.plain_material("shop_sign", Color(0.85, 0.82, 0.72), 0.4, 0.2)

	# 街道设施：人行道（比车道高 15cm）、路缘石、井盖、电线杆
	var b_sidewalk := Geom.Builder.new()
	b_sidewalk.mat = _pbr("brushed_concrete_04", 2.0, Color(0.55, 0.55, 0.53))

	var b_curb := Geom.Builder.new()
	b_curb.mat = Geom.plain_material("city_curb", Color(0.62, 0.62, 0.60), 0.85)

	var b_iron := Geom.Builder.new()
	b_iron.mat = Geom.plain_material("city_iron", Color(0.16, 0.16, 0.18), 0.85, 0.1)

	var b_pole := Geom.Builder.new()
	b_pole.mat = Geom.plain_material("utility_pole", Color(0.38, 0.39, 0.40), 0.85)

	var b_lantern := Geom.Builder.new()
	b_lantern.mat = Geom.plain_material("lantern_emissive", Color(0.88, 0.92, 0.98), 0.3, 1.2)

	# L11 城市专属批量 Builder（核心区黑曜石幕墙、中层自发光窗、巷道设施、室内货架、街道车辆）
	var b_obsidian := Geom.Builder.new()
	var b_win_lit := Geom.Builder.new()
	var b_alley_green := Geom.Builder.new()
	var b_alley_grey := Geom.Builder.new()
	var b_alley_brick := Geom.Builder.new()
	var b_shelf := Geom.Builder.new()
	var b_car_black := Geom.Builder.new()
	var b_car_blue := Geom.Builder.new()
	var b_car_grey := Geom.Builder.new()
	var b_car_wheel := Geom.Builder.new()
	var b_car_headlight := Geom.Builder.new()
	var city_built_cells := {}
	var city_shop_rooms: Array = []
	if builder == "city":
		var obs_mat := StandardMaterial3D.new()
		obs_mat.albedo_color = Color(0.04, 0.05, 0.08)
		obs_mat.roughness = 0.06
		obs_mat.metallic = 0.88
		obs_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		obs_mat.metallic_specular = 0.95
		b_obsidian.mat = obs_mat

		var win_lit_mat := StandardMaterial3D.new()
		win_lit_mat.albedo_color = Color(1.0, 0.92, 0.72)
		win_lit_mat.roughness = 0.25
		win_lit_mat.emission_enabled = true
		win_lit_mat.emission = Color(1.0, 0.88, 0.60)
		win_lit_mat.emission_energy_multiplier = 1.8
		b_win_lit.mat = win_lit_mat

		var dg_mat := StandardMaterial3D.new()
		dg_mat.albedo_color = Color(0.10, 0.25, 0.14)
		dg_mat.roughness = 0.65
		dg_mat.metallic = 0.25
		b_alley_green.mat = dg_mat

		var dgr_mat := StandardMaterial3D.new()
		dgr_mat.albedo_color = Color(0.20, 0.22, 0.24)
		dgr_mat.roughness = 0.65
		dgr_mat.metallic = 0.30
		b_alley_grey.mat = dgr_mat

		var brick_mat := StandardMaterial3D.new()
		brick_mat.albedo_color = Color(0.46, 0.23, 0.19)
		brick_mat.roughness = 0.90
		b_alley_brick.mat = brick_mat

		var shelf_mat := StandardMaterial3D.new()
		shelf_mat.albedo_color = Color(0.32, 0.34, 0.37)
		shelf_mat.roughness = 0.55
		shelf_mat.metallic = 0.35
		b_shelf.mat = shelf_mat

		var car_blk_mat := StandardMaterial3D.new()
		car_blk_mat.albedo_color = Color(0.05, 0.05, 0.06)
		car_blk_mat.roughness = 0.24
		car_blk_mat.metallic = 0.65
		b_car_black.mat = car_blk_mat

		var car_blu_mat := StandardMaterial3D.new()
		car_blu_mat.albedo_color = Color(0.06, 0.11, 0.24)
		car_blu_mat.roughness = 0.24
		car_blu_mat.metallic = 0.65
		b_car_blue.mat = car_blu_mat

		var car_gry_mat := StandardMaterial3D.new()
		car_gry_mat.albedo_color = Color(0.18, 0.20, 0.22)
		car_gry_mat.roughness = 0.28
		car_gry_mat.metallic = 0.58
		b_car_grey.mat = car_gry_mat

		var wheel_mat := StandardMaterial3D.new()
		wheel_mat.albedo_color = Color(0.08, 0.08, 0.09)
		wheel_mat.roughness = 0.90
		b_car_wheel.mat = wheel_mat

		var hl_mat := StandardMaterial3D.new()
		hl_mat.albedo_color = Color(1.0, 0.96, 0.82)
		hl_mat.roughness = 0.20
		hl_mat.emission_enabled = true
		hl_mat.emission = Color(1.0, 0.94, 0.76)
		hl_mat.emission_energy_multiplier = 2.4
		b_car_headlight.mat = hl_mat

	var suburb_state := {}
	if builder == "suburb":
		suburb_state = _suburb_init_builders(b_wall, b_pole, b_iron)

	# -------------------- 1. 建筑地块与立面生成 --------------------
	for bi in range(int(ceil(W / float(road_every)))):
		for bj in range(int(ceil(H / float(road_every)))):
			var bx := bi * road_every
			var bz := bj * road_every
			for ci in range(road_every - 1):
				for cj in range(road_every - 1):
					var gx := bx + ci + 1
					var gz := bz + cj + 1
					if gx >= W or gz >= H:
						continue
					if rng.randf() > float(def.get("density", 0.62)):
						continue
					var c := _cell(gx, gz)

					if builder == "city":
						_city_build_building_at(
							gx, gz, ci, cj, c, tw, th,
							b_wall, b_obsidian, b_cornice, b_glass, b_win_lit,
							b_shop, b_shutter, b_sign,
							city_built_cells, city_shop_rooms
						)

					elif builder == "toon":
						b_wall.base_col = Color(0.65, 0.5 + rng.randf() * 0.3, 0.35) * rng.randf_range(0.8, 1.2)
						b_wall.box(c + Vector3(-cell*0.42, 0, -cell*0.42), c + Vector3(cell*0.42, wall_h + rng.randf() * 0.5, cell*0.42))
						b_wall.triangle(c + Vector3(-cell*0.42, wall_h + 0.5, -cell*0.42), c + Vector3(cell*0.42, wall_h + 0.5, -cell*0.42), c + Vector3(0, wall_h + 1.1, -cell*0.42), Vector3(0, 0, -1))
						b_wall.triangle(c + Vector3(-cell*0.42, wall_h + 0.5, cell*0.42), c + Vector3(0, wall_h + 1.1, cell*0.42), c + Vector3(cell*0.42, wall_h + 0.5, cell*0.42), Vector3(0, 0, 1))
					else:  # suburb 小房
						_suburb_build_house_at(
							gx, gz, ci, cj, c,
							b_wall, b_cornice, b_shutter, b_sign, b_sidewalk, b_pole, b_iron,
							suburb_state
						)

	# -------------------- 2. 街道基础设施：人行道、路缘石、井盖、电线杆 --------------------
	if builder == "city":
		# 南北向道路（X 恒定）人行道与路缘石
		for i in range(0, W, road_every):
			var rx := _cell(i, 0).x
			# 西侧人行道 (高 15cm)
			b_sidewalk.box(Vector3(rx - cell*0.5, 0, 0), Vector3(rx - 1.65, 0.15, th))
			b_curb.box(Vector3(rx - 1.65, 0, 0), Vector3(rx - 1.50, 0.15, th))
			# 东侧人行道 (高 15cm)
			b_sidewalk.box(Vector3(rx + 1.65, 0, 0), Vector3(rx + cell*0.5, 0.15, th))
			b_curb.box(Vector3(rx + 1.50, 0, 0), Vector3(rx + 1.65, 0.15, th))

			# 沿人行道布置电线杆 (每 16 米一根)
			for pz in range(4, int(th - 4.0), 16):
				var px := rx - 1.85
				# 杆身 6.5m
				b_pole.box(Vector3(px - 0.10, 0, float(pz) - 0.10), Vector3(px + 0.10, 6.5, float(pz) + 0.10))
				# 横担横木
				b_pole.box(Vector3(px - 0.80, 5.8, float(pz) - 0.05), Vector3(px + 0.80, 5.92, float(pz) + 0.05))
				# 绝缘子
				for ins_x in [-0.6, 0.0, 0.6]:
					b_iron.box(Vector3(px + ins_x - 0.04, 5.92, float(pz) - 0.04), Vector3(px + ins_x + 0.04, 6.10, float(pz) + 0.04))

		# 东西向道路（Z 恒定）人行道与路缘石
		for j in range(0, H, road_every):
			var rz := _cell(0, j).z
			b_sidewalk.box(Vector3(0, 0, rz - cell*0.5), Vector3(tw, 0.15, rz - 1.65))
			b_curb.box(Vector3(0, 0, rz - 1.65), Vector3(tw, 0.15, rz - 1.50))
			b_sidewalk.box(Vector3(0, 0, rz + 1.65), Vector3(tw, 0.15, rz + cell*0.5))
			b_curb.box(Vector3(0, 0, rz + 1.50), Vector3(tw, 0.15, rz + 1.65))

			# 交通指示标牌
			for px in range(10, int(tw - 10.0), 24):
				var p_pos := Vector3(float(px), 0.15, rz + 1.85)
				b_pole.box(p_pos - Vector3(0.03, 0, 0.03), p_pos + Vector3(0.03, 2.4, 0.03))
				b_iron.box(p_pos + Vector3(-0.35, 1.8, -0.01), p_pos + Vector3(0.35, 2.3, 0.01))

		# 路口铸铁井盖
		for i in range(0, W, road_every):
			for j in range(0, H, road_every):
				var c_int := _cell(i, j)
				b_iron.box(c_int - Vector3(0.42, 0, 0.42), c_int + Vector3(0.42, 0.02, 0.42))

		# 补密核心区摩天楼、生成巷道细节、室内货架与补货、街道车辆、地铁口
		_city_fill_core_zone(
			road_every, tw, th,
			b_wall, b_obsidian, b_cornice, b_glass, b_win_lit,
			b_shop, b_shutter, b_sign,
			city_built_cells, city_shop_rooms
		)
		_city_build_alleys(
			road_every, tw, th,
			city_built_cells, b_alley_green, b_alley_grey, b_alley_brick, b_iron
		)
		_city_build_shop_interiors(
			road_every, tw, th,
			city_built_cells, city_shop_rooms, b_wall, b_shelf, b_win_lit
		)
		_city_build_cars(
			road_every, tw, th,
			b_car_black, b_car_blue, b_car_grey, b_car_wheel, b_car_headlight
		)
		_city_build_subway(tw, th, b_sidewalk, b_curb, b_iron)

	if builder == "suburb":
		_suburb_build_environment(
			road_every, tw, th,
			b_sidewalk, b_curb, b_pole, b_iron,
			suburb_state
		)

	# -------------------- 3. 路灯点位与可走点 --------------------
	for i in range(0, W, road_every):
		for j in range(H):
			var c := _cell(i, j)
			walk_pts.append(c + Vector3(0, 0.2, 0))
			if builder in ["city", "suburb"] and rng.randf() < float(def.get("light_chance", 0.85)):
				var p := c + Vector3(1.8, 0, 0)
				# 统一合并路灯立柱与悬挑横臂到 b_pole，发光罩到 b_lantern
				b_pole.box(p + Vector3(-0.06, 0, -0.06), p + Vector3(0.06, 5.0, 0.06))
				b_pole.box(p + Vector3(-0.75, 4.86, -0.04), p + Vector3(0.05, 4.94, 0.04))
				b_lantern.box(p + Vector3(-0.825, 4.73, -0.125), p + Vector3(-0.475, 4.87, 0.125))
				var l := OmniLight3D.new()
				l.position = p + Vector3(-0.65, 4.7, 0)
				l.light_color = def.get("light_col", Color(0.9, 0.85, 0.7))
				l.light_energy = float(def.get("light_e", 3.8))
				l.omni_range = cell * 3.2
				l.shadow_enabled = false
				add_child(l)
				lights_all.append(l)
	for j2 in range(0, H, road_every):
		for i2 in range(1, W):
			walk_pts.append(_cell(i2, j2) + Vector3(0, 0.2, 0))

	# 提交几何构件到场景树（合并渲染批次）
	var wmi := b_wall.build(b_wall.mat)
	add_child(wmi)
	wmi.add_child(Geom.add_collision(wmi))

	if not b_cornice.is_empty():
		add_child(b_cornice.build(b_cornice.mat))
	if not b_glass.is_empty():
		add_child(b_glass.build(b_glass.mat))
	if not b_shop.is_empty():
		add_child(b_shop.build(b_shop.mat))
	if not b_shutter.is_empty():
		add_child(b_shutter.build(b_shutter.mat))
	if not b_sign.is_empty():
		add_child(b_sign.build(b_sign.mat))
	if not b_sidewalk.is_empty():
		var swmi := b_sidewalk.build(b_sidewalk.mat)
		add_child(swmi)
		swmi.add_child(Geom.add_collision(swmi))
	if not b_curb.is_empty():
		add_child(b_curb.build(b_curb.mat))
	if not b_iron.is_empty():
		add_child(b_iron.build(b_iron.mat))
	if not b_pole.is_empty():
		add_child(b_pole.build(b_pole.mat))
	if not b_lantern.is_empty():
		add_child(b_lantern.build(b_lantern.mat))
	spawn_cell = _cell(0, 0)
	main_axis = Vector3.FORWARD

	# 合成 Level 9 街牌
	if builder == "suburb":
		for k in range(1, 10):
			var c3 := _cell(0, min(H - 1, k * (H / 10)))
			var s := Props.sign("→ 城区 " + str(200 - k * 18) + " mi", "→ City " + str(200 - k * 18) + " mi", 2.3)
			s.position = c3 + Vector3(0, 0, 0)
			add_child(s)
		for n2 in range(6):
			var w2: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
			var we := Props.window_entity()
			we.position = w2 + Vector3(rng.randf_range(-2, 2), 1.4, rng.randf_range(-2, 2))
			add_child(we)
		_suburb_commit_builders(suburb_state)
	if builder == "city":
		_commit_boxes(b_obsidian)
		if not b_win_lit.is_empty():
			add_child(b_win_lit.build(b_win_lit.mat))
		_commit_boxes(b_alley_green)
		_commit_boxes(b_alley_grey)
		_commit_boxes(b_alley_brick)
		_commit_boxes(b_shelf)
		_commit_boxes(b_car_black)
		_commit_boxes(b_car_blue)
		_commit_boxes(b_car_grey)
		_commit_boxes(b_car_wheel)
		if not b_car_headlight.is_empty():
			add_child(b_car_headlight.build(b_car_headlight.mat))
		# 商店交互货架（摆在可进入商铺室内）
		var n_shop_shelves := mini(8, city_shop_rooms.size())
		for n2 in range(n_shop_shelves):
			var rm: Dictionary = city_shop_rooms[n2]
			var rc: Vector3 = rm.get("center", Vector3.ZERO)
			var sh := Props.shelf()
			sh.position = Vector3(rc.x, 0.02, rc.z - float(rm.get("half_d", 1.8)) + 0.55)
			add_child(sh)
	if builder == "toon":
		var wt := Props.passage("tower", "", {"w": 2.0, "h": 2.6})
		wt.position = _cell(W / 2, H / 2) + Vector3(2, 0, 2)
		wt.set_meta("almond_tower", true)
		add_child(wt)

func _city_wall_material() -> Material:
	var id := str(def.get("id", ""))
	if builder == "city":
		return _pbr("concrete_slab_wall_02", 2.0, def.get("col_wall", Color(0.48, 0.49, 0.50)))
	if builder == "toon":
		return Geom.plain_material("citytoon", Color(1, 1, 1), 1.0)
	return _pbr("beige_wall_001", 2.0, Color(0.5, 0.45, 0.4))

## 按离地图中心的距离计算楼高与分区（0=核心区 40~60m，1=中层带 15~25m，2=外围带 6~10m）
func _city_calc_height(c: Vector3, tw: float, th: float) -> Array:
	var center := Vector2(tw * 0.5, th * 0.5)
	var radius := minf(tw, th) * 0.5
	var dist := Vector2(c.x, c.z).distance_to(center)
	var r := dist / maxf(radius, 1.0)
	if r < 1.0 / 3.0:
		var t := r / (1.0 / 3.0)
		var bh := clampf(lerpf(58.0, 42.0, t) + rng.randf_range(-3.5, 3.5), 40.0, 60.0)
		return [bh, 0]
	elif r <= 2.0 / 3.0:
		var t := (r - 1.0 / 3.0) / (1.0 / 3.0)
		var bh := clampf(lerpf(24.0, 16.0, t) + rng.randf_range(-2.0, 2.0), 15.0, 25.0)
		return [bh, 1]
	else:
		var t := clampf((r - 2.0 / 3.0) / (1.0 / 3.0), 0.0, 1.0)
		var bh := clampf(lerpf(9.5, 6.5, t) + rng.randf_range(-0.8, 0.8), 6.0, 10.0)
		return [bh, 2]

## 生成单栋城市建筑（占地 cell*0.72 留出 1.5m 巷道；四面墙 + 顶，底层留门洞）
func _city_build_building_at(
	gx: int, gz: int, ci: int, cj: int, c: Vector3, tw: float, th: float,
	b_wall: Geom.Builder, b_obsidian: Geom.Builder, b_cornice: Geom.Builder,
	b_glass: Geom.Builder, b_win_lit: Geom.Builder,
	b_shop: Geom.Builder, b_shutter: Geom.Builder, b_sign: Geom.Builder,
	city_built_cells: Dictionary, city_shop_rooms: Array
) -> void:
	var key := "%d,%d" % [gx, gz]
	if city_built_cells.has(key):
		return
	var bw := cell * 0.72
	var bd := cell * 0.72
	var x0 := c.x - bw * 0.5
	var x1 := c.x + bw * 0.5
	var z0 := c.z - bd * 0.5
	var z1 := c.z + bd * 0.5
	var floor_h := 3.0
	var h_info := _city_calc_height(c, tw, th)
	var bh: float = float(h_info[0])
	var zone_idx: int = int(h_info[1])
	var floors := maxi(2, int(bh / floor_h))

	# 核心区使用黑曜石镜面幕墙，其余使用混凝土墙面
	var b_main: Geom.Builder = b_obsidian if zone_idx == 0 else b_wall
	var along_street := (ci == 0 or ci == 2 or cj == 0 or cj == 2)
	var is_open_shop := along_street and (rng.randf() < 0.62)

	# 建筑结构：四面墙 + 一层顶棚 + 屋顶，底层 +Z 侧留门洞（不再用实心方块）
	var wt := 0.16
	var door_half := 0.82
	var door_h := 2.20
	# 一层三面实墙（-Z、-X、+X）
	b_main.box(Vector3(x0, 0.0, z0), Vector3(x1, floor_h, z0 + wt))
	b_main.box(Vector3(x0, 0.0, z0 + wt), Vector3(x0 + wt, floor_h, z1 - wt))
	b_main.box(Vector3(x1 - wt, 0.0, z0 + wt), Vector3(x1, floor_h, z1 - wt))
	# 一层正面墙（+Z）左右门垛与门楣，中间留出 1.64m x 2.20m 门洞
	b_main.box(Vector3(x0, 0.0, z1 - wt), Vector3(c.x - door_half, floor_h, z1))
	b_main.box(Vector3(c.x + door_half, 0.0, z1 - wt), Vector3(x1, floor_h, z1))
	b_main.box(Vector3(c.x - door_half, door_h, z1 - wt), Vector3(c.x + door_half, floor_h, z1))
	# 一层室内顶板与建筑总屋顶
	b_main.box(Vector3(x0, floor_h - 0.12, z0), Vector3(x1, floor_h, z1))
	b_main.box(Vector3(x0, bh - 0.20, z0), Vector3(x1, bh, z1))
	# 二层及以上四面外墙
	b_main.box(Vector3(x0, floor_h, z0), Vector3(x1, bh, z0 + wt))
	b_main.box(Vector3(x0, floor_h, z1 - wt), Vector3(x1, bh, z1))
	b_main.box(Vector3(x0, floor_h, z0 + wt), Vector3(x0 + wt, bh, z1 - wt))
	b_main.box(Vector3(x1 - wt, floor_h, z0 + wt), Vector3(x1, bh, z1 - wt))

	# 楼层挑檐线（每层之间 15cm 挑檐，向外挑出 10cm）
	for f in range(1, floors + 1):
		var fy := float(f) * floor_h
		b_cornice.box(Vector3(x0 - 0.10, fy - 0.15, z0 - 0.10), Vector3(x1 + 0.10, fy, z1 + 0.10))

	# 窗格切分：中层带写字楼透出零星自发光灯窗，核心区密集深色镜面幕墙窗
	var win_w := 1.08
	var win_h := 1.55
	var lit_prob := 0.24 if zone_idx == 1 else (0.07 if zone_idx == 0 else 0.04)
	for f in range(1, floors):
		var floor_base_y := float(f) * floor_h
		var win_y := floor_base_y + 0.85
		for off: float in [-1.05, 1.05]:
			var wx: float = c.x + off
			var wz: float = c.z + off
			var wb_zp: Geom.Builder = b_win_lit if rng.randf() < lit_prob else b_glass
			var wb_zn: Geom.Builder = b_win_lit if rng.randf() < lit_prob else b_glass
			var wb_xp: Geom.Builder = b_win_lit if rng.randf() < lit_prob else b_glass
			var wb_xn: Geom.Builder = b_win_lit if rng.randf() < lit_prob else b_glass
			# +Z 立面窗
			wb_zp.box(Vector3(wx - win_w * 0.5, win_y, z1 - 0.03), Vector3(wx + win_w * 0.5, win_y + win_h, z1 + 0.03))
			b_cornice.box(Vector3(wx - win_w * 0.5 - 0.06, win_y - 0.10, z1 - 0.05), Vector3(wx + win_w * 0.5 + 0.06, win_y, z1 + 0.10))
			# -Z 立面窗
			wb_zn.box(Vector3(wx - win_w * 0.5, win_y, z0 - 0.03), Vector3(wx + win_w * 0.5, win_y + win_h, z0 + 0.03))
			b_cornice.box(Vector3(wx - win_w * 0.5 - 0.06, win_y - 0.10, z0 - 0.10), Vector3(wx + win_w * 0.5 + 0.06, win_y, z0 + 0.05))
			# +X 立面窗
			wb_xp.box(Vector3(x1 - 0.03, win_y, wz - win_w * 0.5), Vector3(x1 + 0.03, win_y + win_h, wz + win_w * 0.5))
			b_cornice.box(Vector3(x1 - 0.05, win_y - 0.10, wz - win_w * 0.5 - 0.06), Vector3(x1 + 0.10, win_y, wz + win_w * 0.5 + 0.06))
			# -X 立面窗
			wb_xn.box(Vector3(x0 - 0.03, win_y, wz - win_w * 0.5), Vector3(x0 + 0.03, win_y + win_h, wz + win_w * 0.5))
			b_cornice.box(Vector3(x0 - 0.10, win_y - 0.10, wz - win_w * 0.5 - 0.06), Vector3(x0 + 0.05, win_y, wz + win_w * 0.5 + 0.06))

	# 底层商铺招牌 (y = 2.25 ~ 2.85)
	b_sign.box(Vector3(c.x - 1.72, 2.25, z1 + 0.02), Vector3(c.x + 1.72, 2.85, z1 + 0.14))
	b_shop.box(Vector3(c.x - 1.78, 2.20, z1 + 0.01), Vector3(c.x + 1.78, 2.90, z1 + 0.03))

	if not is_open_shop:
		# 卷帘门闭合商铺/仓库
		b_shutter.box(Vector3(c.x - door_half, 0.0, z1 - 0.08), Vector3(c.x + door_half, door_h, z1 + 0.04))
		b_shop.box(Vector3(c.x - door_half - 0.08, 0.0, z1), Vector3(c.x - door_half, door_h + 0.02, z1 + 0.05))
		b_shop.box(Vector3(c.x + door_half, 0.0, z1), Vector3(c.x + door_half + 0.08, door_h + 0.02, z1 + 0.05))
	else:
		# 敞开可进入的沿街底层商铺：两侧玻璃门扇敞开，中间留出通畅门洞
		b_glass.box(Vector3(c.x - 1.55, 0.10, z1 - 0.02), Vector3(c.x - door_half, 2.15, z1 + 0.03))
		b_glass.box(Vector3(c.x + door_half, 0.10, z1 - 0.02), Vector3(c.x + 1.55, 2.15, z1 + 0.03))
		b_shop.box(Vector3(c.x - door_half - 0.06, 0.0, z1 - wt), Vector3(c.x - door_half, door_h, z1 + 0.05))
		b_shop.box(Vector3(c.x + door_half, 0.0, z1 - wt), Vector3(c.x + door_half + 0.06, door_h, z1 + 0.05))
		b_win_lit.box(Vector3(c.x - 0.6, floor_h - 0.16, c.z - 0.6), Vector3(c.x + 0.6, floor_h - 0.12, c.z + 0.6))
		city_shop_rooms.append({
			"center": Vector3(c.x, 0.0, c.z),
			"half_w": bw * 0.5 - wt,
			"half_d": bd * 0.5 - wt,
			"is_6x6": false
		})

	city_built_cells[key] = {
		"gx": gx, "gz": gz, "ci": ci, "cj": cj,
		"c": c, "bh": bh, "zone": zone_idx,
		"x0": x0, "x1": x1, "z0": z0, "z1": z1,
		"open": is_open_shop
	}

## 核心区（距离中心 < 1/3 半径）补密：确保中央商务区超高层黑曜石摩天楼密集林立
func _city_fill_core_zone(
	road_every: int, tw: float, th: float,
	b_wall: Geom.Builder, b_obsidian: Geom.Builder, b_cornice: Geom.Builder,
	b_glass: Geom.Builder, b_win_lit: Geom.Builder,
	b_shop: Geom.Builder, b_shutter: Geom.Builder, b_sign: Geom.Builder,
	city_built_cells: Dictionary, city_shop_rooms: Array
) -> void:
	var center := Vector2(tw * 0.5, th * 0.5)
	var core_r := minf(tw, th) * 0.5 / 3.0
	for bi in range(int(ceil(W / float(road_every)))):
		for bj in range(int(ceil(H / float(road_every)))):
			var bx := bi * road_every
			var bz := bj * road_every
			for ci in range(road_every - 1):
				for cj in range(road_every - 1):
					var gx := bx + ci + 1
					var gz := bz + cj + 1
					if gx >= W or gz >= H:
						continue
					var key := "%d,%d" % [gx, gz]
					if city_built_cells.has(key):
						continue
					var c := _cell(gx, gz)
					if Vector2(c.x, c.z).distance_to(center) < core_r and rng.randf() < 0.88:
						_city_build_building_at(
							gx, gz, ci, cj, c, tw, th,
							b_wall, b_obsidian, b_cornice, b_glass, b_win_lit,
							b_shop, b_shutter, b_sign,
							city_built_cells, city_shop_rooms
						)

## 巷道细节：约 1.5m 巷子内的深绿/深灰垃圾箱（BoxMesh）、墙面消防梯（双竖杆+横档）、尽头砖墙死路
func _city_build_alleys(
	road_every: int, _tw: float, _th: float,
	city_built_cells: Dictionary,
	b_alley_green: Geom.Builder, b_alley_grey: Geom.Builder,
	b_alley_brick: Geom.Builder, b_iron: Geom.Builder
) -> void:
	var dump_mesh := BoxMesh.new()
	dump_mesh.size = Vector3(0.68, 0.90, 1.22)
	var dump_count := 0

	for key in city_built_cells.keys():
		var info: Dictionary = city_built_cells[key]
		var gx: int = int(info["gx"])
		var gz: int = int(info["gz"])
		var ci: int = int(info["ci"])
		var cj: int = int(info["cj"])
		var c: Vector3 = info["c"]
		var bh: float = float(info["bh"])
		var x0: float = float(info["x0"])
		var x1: float = float(info["x1"])
		var z0: float = float(info["z0"])
		var z1: float = float(info["z1"])

		# 1. 墙面消防梯（两根竖杆 + 一排横档，挂在朝向巷道的侧面墙上）
		if rng.randf() < 0.42:
			var side_sign := -1.0 if (ci > 0) else 1.0
			var wall_x := x0 if side_sign < 0.0 else x1
			var rail_x := wall_x + side_sign * 0.16
			var lad_y0 := 1.35
			var lad_y1 := minf(bh - 0.6, 18.0)
			if lad_y1 > lad_y0 + 1.5:
				var rail_z0 := c.z - 0.28
				var rail_z1 := c.z + 0.28
				# 两根竖杆
				b_iron.box(Vector3(rail_x - 0.025, lad_y0, rail_z0 - 0.025), Vector3(rail_x + 0.025, lad_y1, rail_z0 + 0.025))
				b_iron.box(Vector3(rail_x - 0.025, lad_y0, rail_z1 - 0.025), Vector3(rail_x + 0.025, lad_y1, rail_z1 + 0.025))
				# 固定在墙体上的锚固支架
				b_iron.box(Vector3(minf(wall_x, rail_x), lad_y0 + 0.2, rail_z0 - 0.02), Vector3(maxf(wall_x, rail_x), lad_y0 + 0.26, rail_z1 + 0.02))
				b_iron.box(Vector3(minf(wall_x, rail_x), lad_y1 - 0.2, rail_z0 - 0.02), Vector3(maxf(wall_x, rail_x), lad_y1 - 0.14, rail_z1 + 0.02))
				# 一排横档（每隔 0.35m 一级）
				var ry := lad_y0 + 0.20
				while ry < lad_y1 - 0.10:
					b_iron.box(Vector3(rail_x - 0.02, ry - 0.02, rail_z0), Vector3(rail_x + 0.02, ry + 0.02, rail_z1))
					ry += 0.35

		# 2. 相邻建筑之间的 ~1.5m 巷道：垃圾箱与砖墙死路
		if ci < road_every - 2:
			var right_key := "%d,%d" % [gx + 1, gz]
			var alley_cx := c.x + cell * 0.5
			walk_pts.append(Vector3(alley_cx, 0.2, c.z))
			if city_built_cells.has(right_key):
				var r_info: Dictionary = city_built_cells[right_key]
				var rx0: float = float(r_info["x0"])
				# 巷子尽头偶尔是一堵砖墙（死路）
				if (cj == 0 or cj == road_every - 2) and rng.randf() < 0.30:
					var wall_z := z0 + 0.14 if cj == 0 else z1 - 0.14
					b_alley_brick.box(Vector3(x1, 0.0, wall_z - 0.12), Vector3(rx0, 2.65, wall_z + 0.12))
				# 巷子里放垃圾箱（BoxMesh，深绿/深灰）
				elif rng.randf() < 0.45:
					var d_pos := Vector3(x1 + 0.38, 0.45, c.z + rng.randf_range(-0.6, 0.6))
					var is_green := rng.randf() < 0.5
					var d_builder: Geom.Builder = b_alley_green if is_green else b_alley_grey
					d_builder.box(d_pos - Vector3(0.34, 0.45, 0.61), d_pos + Vector3(0.34, 0.45, 0.61))
					if dump_count < 18:
						var d_mi := MeshInstance3D.new()
						d_mi.mesh = dump_mesh
						d_mi.material_override = d_builder.mat
						d_mi.position = d_pos
						add_child(d_mi)
						dump_count += 1

		if cj < road_every - 2:
			var back_key := "%d,%d" % [gx, gz + 1]
			var alley_cz := c.z + cell * 0.5
			walk_pts.append(Vector3(c.x, 0.2, alley_cz))
			if city_built_cells.has(back_key):
				var b_info: Dictionary = city_built_cells[back_key]
				var bz0: float = float(b_info["z0"])
				if (ci == 0 or ci == road_every - 2) and rng.randf() < 0.25:
					var wall_x2 := x0 + 0.14 if ci == 0 else x1 - 0.14
					b_alley_brick.box(Vector3(wall_x2 - 0.12, 0.0, z1), Vector3(wall_x2 + 0.12, 2.65, bz0))

## 可进入的商铺室内：6x6 小房间 + 沿街商铺内摆 2~3 排货架（BoxMesh + 碰撞体）与远距（>25m）补货机制
func _city_build_shop_interiors(
	road_every: int, _tw: float, _th: float,
	city_built_cells: Dictionary, city_shop_rooms: Array,
	b_wall: Geom.Builder, b_shelf: Geom.Builder, b_win_lit: Geom.Builder
) -> void:
	# 在空置的街角地块建造标准 6x6m 独立便利店小房间（只有四面墙 + 顶，底层留门洞）
	var built_6x6 := 0
	for bi in range(int(ceil(W / float(road_every)))):
		for bj in range(int(ceil(H / float(road_every)))):
			if built_6x6 >= 6:
				break
			var gx := bi * road_every + 1
			var gz := bj * road_every + 2
			if gx + 1 >= W or gz + 1 >= H:
				continue
			var k00 := "%d,%d" % [gx, gz]
			var k10 := "%d,%d" % [gx + 1, gz]
			var k01 := "%d,%d" % [gx, gz + 1]
			var k11 := "%d,%d" % [gx + 1, gz + 1]
			if not city_built_cells.has(k00) and not city_built_cells.has(k10) and not city_built_cells.has(k01) and not city_built_cells.has(k11):
				var rc := (_cell(gx, gz) + _cell(gx + 1, gz + 1)) * 0.5
				var rx0 := rc.x - 3.0
				var rx1 := rc.x + 3.0
				var rz0 := rc.z - 3.0
				var rz1 := rc.z + 3.0
				var rh := 3.2
				var wt := 0.18
				var dh := 2.25
				var dw_half := 0.90
				# 6x6 小房间：四面墙 + 顶，+Z 侧留门洞
				b_wall.box(Vector3(rx0, 0.0, rz0), Vector3(rx1, rh, rz0 + wt))
				b_wall.box(Vector3(rx0, 0.0, rz0 + wt), Vector3(rx0 + wt, rh, rz1 - wt))
				b_wall.box(Vector3(rx1 - wt, 0.0, rz0 + wt), Vector3(rx1, rh, rz1 - wt))
				b_wall.box(Vector3(rx0, 0.0, rz1 - wt), Vector3(rc.x - dw_half, rh, rz1))
				b_wall.box(Vector3(rc.x + dw_half, 0.0, rz1 - wt), Vector3(rx1, rh, rz1))
				b_wall.box(Vector3(rc.x - dw_half, dh, rz1 - wt), Vector3(rc.x + dw_half, rh, rz1))
				b_wall.box(Vector3(rx0, rh - 0.18, rz0), Vector3(rx1, rh, rz1))
				b_win_lit.box(Vector3(rc.x - 1.0, rh - 0.22, rc.z - 1.0), Vector3(rc.x + 1.0, rh - 0.18, rc.z + 1.0))
				city_shop_rooms.insert(0, {
					"center": Vector3(rc.x, 0.0, rc.z),
					"half_w": 3.0 - wt,
					"half_d": 3.0 - wt,
					"is_6x6": true
				})
				built_6x6 += 1

	var shelf_box_6x6 := BoxMesh.new()
	shelf_box_6x6.size = Vector3(2.4, 1.65, 0.42)
	var shelf_box_std := BoxMesh.new()
	shelf_box_std.size = Vector3(1.5, 1.60, 0.36)
	var shelf_slots: Array = []
	var mesh_node_budget := 36

	for idx in range(city_shop_rooms.size()):
		var rm: Dictionary = city_shop_rooms[idx]
		var rc: Vector3 = rm["center"]
		var is_6x6: bool = bool(rm.get("is_6x6", false))
		walk_pts.append(rc + Vector3(0.0, 0.2, 0.0))

		# 室内摆放 2~3 排货架（BoxMesh + b_shelf 碰撞体）
		var rows := 3 if is_6x6 else rng.randi_range(2, 3)
		var sw := 2.4 if is_6x6 else 1.5
		var sd := 0.42 if is_6x6 else 0.36
		var sh_h := 1.65 if is_6x6 else 1.60
		var z_span := 1.65 if is_6x6 else 1.05

		for r_idx in range(rows):
			var t_row := float(r_idx) / float(maxi(1, rows - 1)) - 0.5
			var sz := rc.z - 0.25 + t_row * z_span * 1.4
			var s_pos := Vector3(rc.x, 0.0, sz)
			# 分层货架层板与立柱加入 b_shelf（统一生成碰撞体）
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 0.0, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, 0.12, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 0.72, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, 0.82, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 1.42, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, sh_h, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x - sw * 0.5, 0.0, sz - sd * 0.5), Vector3(s_pos.x - sw * 0.5 + 0.08, sh_h, sz + sd * 0.5))
			b_shelf.box(Vector3(s_pos.x + sw * 0.5 - 0.08, 0.0, sz - sd * 0.5), Vector3(s_pos.x + sw * 0.5, sh_h, sz + sd * 0.5))

			if mesh_node_budget > 0:
				var smi := MeshInstance3D.new()
				smi.mesh = shelf_box_6x6 if is_6x6 else shelf_box_std
				smi.material_override = b_shelf.mat
				smi.position = Vector3(s_pos.x, sh_h * 0.5, sz)
				add_child(smi)
				mesh_node_budget -= 1

			if shelf_slots.size() < 24 and r_idx == 0:
				shelf_slots.append({
					"pos": Vector3(s_pos.x + rng.randf_range(-0.4, 0.4), 0.90, sz),
					"pickup": null,
					"initialized": false
				})

	set_meta("city_shop_slots", shelf_slots)
	if not bool(get_meta("is_tile", false)) and not shelf_slots.is_empty():
		var restock_timer := Timer.new()
		restock_timer.name = "CityShopRestockTimer"
		restock_timer.wait_time = 2.0
		restock_timer.autostart = true
		restock_timer.timeout.connect(_city_tick_shop_restock)
		add_child(restock_timer)

## 货架补货轮询：玩家离远（> 25m）时货架上的物品用现有掉落系统重新出现
func _city_tick_shop_restock() -> void:
	if bool(get_meta("is_tile", false)):
		return
	if Net.connected and not Net.is_server:
		return
	var slots: Array = get_meta("city_shop_slots", [])
	if slots.is_empty():
		return
	var p = get_tree().get_first_node_in_group("player")
	for slot in slots:
		var cur_pickup = slot.get("pickup", null)
		if cur_pickup != null and is_instance_valid(cur_pickup):
			continue
		var slot_pos: Vector3 = slot["pos"]
		var inited: bool = bool(slot.get("initialized", false))
		if inited:
			if p == null or p.global_position.distance_to(slot_pos) <= 25.0:
				continue
		slot["initialized"] = true
		slot["pickup"] = _city_spawn_shelf_item(slot_pos)

## 用现有掉落系统（spawn_pickup / PickupsScript / loot 权重表）在货架位置生成单个物品
func _city_spawn_shelf_item(pos: Vector3) -> Node:
	var loot_table: Dictionary = def.get("loot", {})
	var pick := _roll_loot_id(loot_table)
	if pick == "":
		pick = "almond"
	var meta := {}
	if pick == "level_key":
		var pool := Levels.all_ids(false)
		meta = {"level": pool[rng.randi() % pool.size()]}
	var before_uid := loot_uid
	spawn_pickup(pick, 1, pos, meta)
	for c in get_children():
		if c is PickupClass and int(c.get_meta("loot_uid", -1)) == before_uid:
			return c
	return null

## 街道车辆批量生成：BoxMesh 车身 + 4 个 CylinderMesh 车轮，深色，自发光前灯面片（不开 OmniLight3D），部分歪停 15~30 度
func _city_build_cars(
	road_every: int, tw: float, th: float,
	b_car_black: Geom.Builder, b_car_blue: Geom.Builder, b_car_grey: Geom.Builder,
	b_car_wheel: Geom.Builder, b_car_headlight: Geom.Builder
) -> void:
	var chassis_mesh := BoxMesh.new()
	chassis_mesh.size = Vector3(1.72, 0.56, 3.85)
	var cabin_mesh := BoxMesh.new()
	cabin_mesh.size = Vector3(1.48, 0.50, 1.95)
	var hl_mesh := BoxMesh.new()
	hl_mesh.size = Vector3(0.28, 0.14, 0.04)
	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = 0.30
	wheel_mesh.bottom_radius = 0.30
	wheel_mesh.height = 0.22
	wheel_mesh.radial_segments = 10
	wheel_mesh.rings = 1

	var car_builders: Array[Geom.Builder] = [b_car_black, b_car_blue, b_car_grey]
	var wheel_offs := [
		Vector3(-0.82, 0.30, 1.18),
		Vector3(0.82, 0.30, 1.18),
		Vector3(-0.82, 0.30, -1.18),
		Vector3(0.82, 0.30, -1.18),
	]
	var wheel_rot_z := Basis(Vector3.FORWARD, PI * 0.5)
	var spawn_p := _cell(0, 0)

	# 沿南北向与东西向马路布置车辆
	var car_spots: Array[Dictionary] = []
	for i in range(0, W, road_every):
		var rx := _cell(i, 0).x
		for bj in range(int(ceil(H / float(road_every)))):
			if rng.randf() < 0.65:
				var z_mid := _cell(i, bj * road_every + 2).z
				if z_mid < th - 4.0:
					car_spots.append({"pos": Vector3(rx, 0.0, z_mid), "base_yaw": 0.0 if rng.randf() < 0.5 else PI, "axis": "z"})
	for j in range(0, H, road_every):
		var rz := _cell(0, j).z
		for bi in range(int(ceil(W / float(road_every)))):
			if rng.randf() < 0.55:
				var x_mid := _cell(bi * road_every + 2, j).x
				if x_mid < tw - 4.0:
					car_spots.append({"pos": Vector3(x_mid, 0.0, rz), "base_yaw": PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5, "axis": "x"})

	for sp in car_spots:
		var base_pos: Vector3 = sp["pos"]
		if base_pos.distance_to(spawn_p) < 9.0:
			continue
		var base_yaw: float = float(sp["base_yaw"])
		var skewed := rng.randf() < 0.45
		var yaw := base_yaw
		var car_pos := base_pos
		if skewed:
			# 歪停在路中间（旋转 15~30 度）
			var skew_deg := rng.randf_range(15.0, 30.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			yaw = base_yaw + deg_to_rad(skew_deg)
		else:
			# 靠路边停放
			var lane_off := 0.58 if rng.randf() < 0.5 else -0.58
			if str(sp["axis"]) == "z":
				car_pos.x += lane_off
			else:
				car_pos.z += lane_off

		var car_basis := Basis(Vector3.UP, yaw)
		var cb: Geom.Builder = car_builders[rng.randi() % car_builders.size()]

		# 车身主体（下车体 + 车顶座舱）
		_city_append_mesh(cb, chassis_mesh, Transform3D(car_basis, car_pos + car_basis * Vector3(0.0, 0.46, 0.0)))
		_city_append_mesh(cb, cabin_mesh, Transform3D(car_basis, car_pos + car_basis * Vector3(0.0, 0.96, -0.18)))

		# 4 个 CylinderMesh 车轮
		for wo: Vector3 in wheel_offs:
			var w_xf := Transform3D(car_basis * wheel_rot_z, car_pos + car_basis * wo)
			_city_append_mesh(b_car_wheel, wheel_mesh, w_xf)

		# 前灯自发光面片（无 OmniLight3D）
		for hl_x: float in [-0.55, 0.55]:
			var hl_xf := Transform3D(car_basis, car_pos + car_basis * Vector3(hl_x, 0.50, 1.93))
			_city_append_mesh(b_car_headlight, hl_mesh, hl_xf)

## 将 PrimitiveMesh（BoxMesh / CylinderMesh）经变换烘焙进 Geom.Builder 合并批次
func _city_append_mesh(b: Geom.Builder, prim: PrimitiveMesh, xf: Transform3D) -> void:
	var arr := prim.get_mesh_arrays()
	if arr.is_empty():
		return
	var p_verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var p_norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var p_uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var p_idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var has_uv := p_uvs.size() == p_verts.size()
	if p_idx.size() >= 3:
		for k in range(0, p_idx.size(), 3):
			for ti in [p_idx[k], p_idx[k + 1], p_idx[k + 2]]:
				var v := xf * p_verts[ti]
				var n := (xf.basis * p_norms[ti]).normalized()
				b.verts.append(v)
				b.norms.append(n)
				b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))
	else:
		for ti in range(p_verts.size()):
			var v := xf * p_verts[ti]
			var n := (xf.basis * p_norms[ti]).normalized()
			b.verts.append(v)
			b.norms.append(n)
			b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))

## 地铁口：人行道上向下的楼梯口、铁艺栏杆围一圈、上方发光站名牌、作为通往 Level 9 的出口
func _city_build_subway(_tw: float, _th: float, b_sidewalk: Geom.Builder, b_curb: Geom.Builder, b_iron: Geom.Builder) -> void:
	# 按 levels_db.gd 的 exits 与 Game.resolve_exit_target 解析出口目标（通往 Level 9）
	var exit_entry := {"to": "L9", "kind": "stairs", "style": "dark", "w": 1, "chance": 1.0}
	for e in def.get("exits", []):
		if str(e.get("to", "")) == "L9" or str(e.get("kind", "")) == "stairs":
			exit_entry = e
			break
	var target := Game.resolve_exit_target(str(def.get("id", "L11")), exit_entry)
	if target == "" or target not in Levels.all_ids(true):
		target = "L9"

	var subway_spots := [
		Vector3(_cell(0, 0).x + 2.25, 0.15, 16.5),
		Vector3(_cell(12, 0).x + 2.25, 0.15, 41.25),
	]
	var sign_mat := StandardMaterial3D.new()
	sign_mat.albedo_color = Color(0.10, 0.28, 0.55)
	sign_mat.roughness = 0.25
	sign_mat.emission_enabled = true
	sign_mat.emission = Color(0.20, 0.55, 0.98)
	sign_mat.emission_energy_multiplier = 2.2
	var pit_mat := StandardMaterial3D.new()
	pit_mat.albedo_color = Color(0.02, 0.02, 0.03)
	pit_mat.roughness = 1.0

	for sp_pos: Vector3 in subway_spots:
		var hw := 0.85
		var hd := 1.55
		var x0 := sp_pos.x - hw
		var x1 := sp_pos.x + hw
		var z0 := sp_pos.z - hd
		var z1 := sp_pos.z + hd
		var y0 := sp_pos.y

		# 1. 向下的楼梯口基座挡墙与下行阶梯
		b_curb.box(Vector3(x0 - 0.12, y0, z0), Vector3(x0, y0 + 0.22, z1 + 0.12))
		b_curb.box(Vector3(x1, y0, z0), Vector3(x1 + 0.12, y0 + 0.22, z1 + 0.12))
		b_curb.box(Vector3(x0 - 0.12, y0, z1), Vector3(x1 + 0.12, y0 + 0.22, z1 + 0.12))
		var steps := 7
		for s in range(steps):
			var tz0 := lerpf(z0 + 0.15, z1 - 0.15, float(s) / float(steps))
			var tz1 := lerpf(z0 + 0.15, z1 - 0.15, float(s + 1) / float(steps))
			var sy := y0 - 0.18 * float(s)
			b_sidewalk.box(Vector3(x0 + 0.04, sy - 0.16, tz0), Vector3(x1 - 0.04, sy + 0.04, tz1))

		# 楼梯口深暗井口地面遮罩
		var pit_mi := Props.box_mesh(Vector3(hw * 1.9, 0.04, hd * 1.85), pit_mat, Vector3(sp_pos.x, y0 + 0.02, sp_pos.z + 0.1))
		add_child(pit_mi)

		# 2. 铁艺栏杆围一圈（左、右、后三面立柱 + 上下横梁 + 竖向铁艺栏杆条，前侧敞开供进入）
		var rail_h := 1.05
		b_iron.box(Vector3(x0 - 0.06, y0, z0 - 0.03), Vector3(x0, y0 + rail_h, z0 + 0.03))
		b_iron.box(Vector3(x1, y0, z0 - 0.03), Vector3(x1 + 0.06, y0 + rail_h, z0 + 0.03))
		b_iron.box(Vector3(x0 - 0.06, y0, z1), Vector3(x0, y0 + rail_h, z1 + 0.06))
		b_iron.box(Vector3(x1, y0, z1), Vector3(x1 + 0.06, y0 + rail_h, z1 + 0.06))
		# 铁艺顶栏与底栏
		b_iron.box(Vector3(x0 - 0.07, y0 + rail_h - 0.05, z0), Vector3(x0 + 0.03, y0 + rail_h, z1 + 0.06))
		b_iron.box(Vector3(x1 - 0.03, y0 + rail_h - 0.05, z0), Vector3(x1 + 0.07, y0 + rail_h, z1 + 0.06))
		b_iron.box(Vector3(x0 - 0.07, y0 + rail_h - 0.05, z1), Vector3(x1 + 0.07, y0 + rail_h, z1 + 0.07))
		b_iron.box(Vector3(x0 - 0.06, y0 + 0.22, z0), Vector3(x0 + 0.02, y0 + 0.27, z1 + 0.06))
		b_iron.box(Vector3(x1 - 0.02, y0 + 0.22, z0), Vector3(x1 + 0.06, y0 + 0.27, z1 + 0.06))
		b_iron.box(Vector3(x0 - 0.06, y0 + 0.22, z1), Vector3(x1 + 0.06, y0 + 0.27, z1 + 0.06))
		# 加密竖向铁艺花杆
		var bz := z0 + 0.22
		while bz < z1:
			b_iron.box(Vector3(x0 - 0.04, y0 + 0.22, bz - 0.02), Vector3(x0 + 0.02, y0 + rail_h - 0.05, bz + 0.02))
			b_iron.box(Vector3(x1 - 0.02, y0 + 0.22, bz - 0.02), Vector3(x1 + 0.04, y0 + rail_h - 0.05, bz + 0.02))
			bz += 0.22
		var bx := x0 + 0.20
		while bx < x1:
			b_iron.box(Vector3(bx - 0.02, y0 + 0.22, z1 - 0.02), Vector3(bx + 0.02, y0 + rail_h - 0.05, z1 + 0.04))
			bx += 0.22

		# 3. 口子上方发光的站名牌（门架立柱 + 自发光站名灯箱 + 文字标识）
		var arch_h := 2.60
		b_iron.box(Vector3(x0 - 0.06, y0, z0 - 0.05), Vector3(x0 + 0.04, y0 + arch_h, z0 + 0.05))
		b_iron.box(Vector3(x1 - 0.04, y0, z0 - 0.05), Vector3(x1 + 0.06, y0 + arch_h, z0 + 0.05))
		var sign_mi := Props.box_mesh(Vector3(hw * 2.15, 0.42, 0.14), sign_mat, Vector3(sp_pos.x, y0 + arch_h - 0.15, z0))
		add_child(sign_mi)
		var sign_lbl := Props.make_label3d("SUBWAY · 地铁站 → Level 9", 26, Color(0.94, 0.98, 1.0))
		sign_lbl.position = Vector3(sp_pos.x, y0 + arch_h - 0.15, z0 - 0.09)
		add_child(sign_lbl)

		# 4. 通往 Level 9 的下行楼梯出口（接 Props.passage 与步入触发器）
		if not bool(get_meta("is_tile", false)):
			var st := Props.passage("stairs", target, {"down": true, "w": 1.6, "h": 2.2})
			st.position = Vector3(sp_pos.x, y0, sp_pos.z)
			add_child(st)
			var trig := Area3D.new()
			trig.position = Vector3(sp_pos.x, y0 + 0.5, sp_pos.z + 0.35)
			var t_cs := CollisionShape3D.new()
			var t_box := BoxShape3D.new()
			t_box.size = Vector3(1.4, 1.6, 1.6)
			t_cs.shape = t_box
			trig.add_child(t_cs)
			add_child(trig)
			trig.body_entered.connect(_city_on_subway_entered.bind(target))

func _city_on_subway_entered(body: Node3D, target: String) -> void:
	if body != null and body.is_in_group("player"):
		get_tree().call_group("game", "request_travel", target, "stairs")

# ------------------------------------------------------------------ Level 9 郊区专属辅助函数

## 初始化 Level 9 郊区批量 Builder 与共享 PrimitiveMesh
func _suburb_init_builders(b_wall: Geom.Builder, b_pole: Geom.Builder, _b_iron: Geom.Builder) -> Dictionary:
	b_wall.use_col = true
	if b_wall.mat is StandardMaterial3D:
		var wmat := (b_wall.mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		wmat.vertex_color_use_as_albedo = true
		b_wall.mat = wmat

	b_pole.use_col = true
	if b_pole.mat is StandardMaterial3D:
		var pmat := (b_pole.mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		pmat.vertex_color_use_as_albedo = true
		b_pole.mat = pmat

	var b_roof := Geom.Builder.new()
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.18, 0.19, 0.21)
	roof_mat.roughness = 0.88
	roof_mat.vertex_color_use_as_albedo = true
	b_roof.use_col = true
	b_roof.mat = roof_mat

	var b_win_void := Geom.Builder.new()
	var void_mat := StandardMaterial3D.new()
	void_mat.albedo_color = Color(0.015, 0.015, 0.022)
	void_mat.roughness = 0.98
	void_mat.metallic = 0.0
	b_win_void.mat = void_mat

	var b_win_warm := Geom.Builder.new()
	var warm_mat := StandardMaterial3D.new()
	warm_mat.albedo_color = Color(0.42, 0.32, 0.16)
	warm_mat.roughness = 0.65
	warm_mat.emission_enabled = true
	warm_mat.emission = Color(0.85, 0.62, 0.28)
	warm_mat.emission_energy_multiplier = 0.42
	b_win_warm.mat = warm_mat

	var b_wood := Geom.Builder.new()
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.38, 0.26, 0.16)
	wood_mat.roughness = 0.85
	wood_mat.vertex_color_use_as_albedo = true
	b_wood.use_col = true
	b_wood.mat = wood_mat

	var b_door := Geom.Builder.new()
	var door_mat := StandardMaterial3D.new()
	door_mat.albedo_color = Color(0.35, 0.23, 0.14)
	door_mat.roughness = 0.82
	door_mat.vertex_color_use_as_albedo = true
	b_door.use_col = true
	b_door.mat = door_mat

	var b_floor_in := Geom.Builder.new()
	var fl_mat := StandardMaterial3D.new()
	fl_mat.albedo_color = Color(0.28, 0.21, 0.15)
	fl_mat.roughness = 0.88
	b_floor_in.mat = fl_mat

	var b_sofa := Geom.Builder.new()
	var sofa_mat := StandardMaterial3D.new()
	sofa_mat.albedo_color = Color(0.32, 0.22, 0.20)
	sofa_mat.roughness = 0.92
	b_sofa.mat = sofa_mat

	var b_tree := Geom.Builder.new()
	var tree_mat := StandardMaterial3D.new()
	tree_mat.albedo_color = Color(0.23, 0.19, 0.16)
	tree_mat.roughness = 0.95
	tree_mat.vertex_color_use_as_albedo = true
	b_tree.use_col = true
	b_tree.mat = tree_mat

	var b_leaf := Geom.Builder.new()
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(1.0, 1.0, 1.0)
	leaf_mat.roughness = 0.92
	leaf_mat.vertex_color_use_as_albedo = true
	b_leaf.use_col = true
	b_leaf.mat = leaf_mat

	return {
		"b_roof": b_roof,
		"b_win_void": b_win_void,
		"b_win_warm": b_win_warm,
		"b_wood": b_wood,
		"b_door": b_door,
		"b_floor_in": b_floor_in,
		"b_sofa": b_sofa,
		"b_tree": b_tree,
		"b_leaf": b_leaf,
		"house_count": 0,
		"house_cells": {},
		"house_centers": []
	}

## 生成单栋郊区房屋：4 种外观变体、坡屋顶、门廊、黑洞窗与弱暖光窗、半开门、1/5 可进入室内、邮箱、篱笆、车库
func _suburb_build_house_at(
	gx: int, gz: int, ci: int, cj: int, c: Vector3,
	b_wall: Geom.Builder, b_cornice: Geom.Builder, b_shutter: Geom.Builder,
	b_sign: Geom.Builder, b_sidewalk: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary
) -> void:
	var house_cells: Dictionary = suburb_state["house_cells"]
	var house_centers: Array = suburb_state["house_centers"]
	var key := "%d,%d" % [gx, gz]
	if house_cells.has(key):
		return

	var house_idx: int = int(suburb_state["house_count"]) + 1
	suburb_state["house_count"] = house_idx
	house_cells[key] = true
	house_centers.append(c)

	# 朝向最近的道路（局部 +Z 为房屋正面）
	var yaw := 0.0
	if cj == 2:
		yaw = 0.0
	elif cj == 0:
		yaw = PI
	elif ci == 2:
		yaw = PI * 0.5
	elif ci == 0:
		yaw = -PI * 0.5
	else:
		yaw = 0.0 if ((gx + gz) % 2 == 0) else PI
	var house_xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, 0.0, c.z))

	# 4 种外观变体（墙色、屋顶角度、有无门廊）
	var variant := rng.randi() % 4
	var wall_colors := [
		Color(0.86, 0.80, 0.72),
		Color(0.66, 0.73, 0.82),
		Color(0.72, 0.75, 0.67),
		Color(0.84, 0.69, 0.60),
	]
	var roof_heights := [1.05, 1.42, 0.78, 1.24]
	var wall_heights := [wall_h + 0.35, wall_h + 0.55, wall_h + 0.25, wall_h + 0.65]
	var porch_flags := [true, true, false, rng.randf() < 0.65]

	var wall_col: Color = wall_colors[variant] * rng.randf_range(0.90, 1.08)
	var roof_h: float = float(roof_heights[variant])
	var wh: float = float(wall_heights[variant])
	var has_porch: bool = bool(porch_flags[variant])

	# 大约每 5 栋房子有 1 栋门是开着的、能走进去
	var is_open := (house_idx % 5 == 1)
	var has_garage := (not is_open) and (rng.randf() < 0.42)
	var has_fence := rng.randf() < 0.52
	var has_mailbox := rng.randf() < 0.82

	var x0 := -2.05 if has_garage else -1.82
	var x1 := 0.85 if has_garage else 1.82
	var z0 := -2.00
	var z1 := 1.05
	var wt := 0.15
	var door_cx := (x0 + x1) * 0.5
	var door_half := 0.55
	var door_h := 2.05

	b_wall.base_col = wall_col

	if is_open:
		# 可进入房屋：四面空心墙 + 顶板，正面留门洞
		_suburb_local_box(b_wall, house_xf, Vector3(x0, 0.0, z0), Vector3(x1, wh, z0 + wt))
		_suburb_local_box(b_wall, house_xf, Vector3(x0, 0.0, z0 + wt), Vector3(x0 + wt, wh, z1 - wt))
		_suburb_local_box(b_wall, house_xf, Vector3(x1 - wt, 0.0, z0 + wt), Vector3(x1, wh, z1 - wt))
		_suburb_local_box(b_wall, house_xf, Vector3(x0, 0.0, z1 - wt), Vector3(door_cx - door_half, wh, z1))
		_suburb_local_box(b_wall, house_xf, Vector3(door_cx + door_half, 0.0, z1 - wt), Vector3(x1, wh, z1))
		_suburb_local_box(b_wall, house_xf, Vector3(door_cx - door_half, door_h, z1 - wt), Vector3(door_cx + door_half, wh, z1))
		_suburb_local_box(b_wall, house_xf, Vector3(x0, wh - 0.12, z0), Vector3(x1, wh, z1))
		_suburb_build_interior(house_xf, x0, x1, z0, z1, wt, wh, b_iron, suburb_state)
	else:
		# 非进入房屋：正面门洞处留出深暗玄关凹槽以配合半开门效果
		_suburb_local_box(b_wall, house_xf, Vector3(x0, 0.0, z0), Vector3(x1, wh, z1 - 0.18))
		_suburb_local_box(b_wall, house_xf, Vector3(x0, 0.0, z1 - 0.18), Vector3(door_cx - door_half, wh, z1))
		_suburb_local_box(b_wall, house_xf, Vector3(door_cx + door_half, 0.0, z1 - 0.18), Vector3(x1, wh, z1))
		_suburb_local_box(b_wall, house_xf, Vector3(door_cx - door_half, door_h, z1 - 0.18), Vector3(door_cx + door_half, wh, z1))
		var b_void_recess: Geom.Builder = suburb_state["b_win_void"]
		_suburb_local_box(b_void_recess, house_xf, Vector3(door_cx - door_half, 0.02, z1 - 0.19), Vector3(door_cx + door_half, door_h, z1 - 0.12))

	_suburb_build_roof_and_porch(
		house_xf, x0, x1, z0, z1, wh, roof_h, door_cx, variant, has_porch,
		b_wall, b_sidewalk, b_pole, suburb_state
	)
	_suburb_build_windows_and_door(
		house_xf, x0, x1, z0, z1, wh, door_cx, door_half, door_h, is_open, has_garage,
		b_cornice, b_iron, suburb_state
	)
	_suburb_build_garage_and_yard(
		house_xf, x0, x1, z0, z1, door_cx, has_garage, has_fence, has_mailbox, wall_col,
		b_wall, b_cornice, b_shutter, b_sign, b_pole, b_iron, suburb_state
	)

## 坡屋顶（两个倾斜 BoxMesh 人字顶 + b_wall.triangle 山墙，深灰瓦色，屋檐外挑 0.3m）与门前 2m 门廊
func _suburb_build_roof_and_porch(
	house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	wh: float, roof_h: float, door_cx: float, variant: int, has_porch: bool,
	b_wall: Geom.Builder, b_sidewalk: Geom.Builder, b_pole: Geom.Builder,
	suburb_state: Dictionary
) -> void:
	var b_roof: Geom.Builder = suburb_state["b_roof"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var hw := (x1 - x0) * 0.5
	var hd := (z1 - z0) * 0.5
	var eave := 0.30

	var roof_tints := [
		Color(0.95, 0.95, 1.0),
		Color(0.82, 0.85, 0.90),
		Color(1.05, 1.02, 0.98),
		Color(0.88, 0.84, 0.82),
	]
	b_roof.base_col = roof_tints[variant]

	if variant % 2 == 0:
		# 屋脊沿 X 方向，前后坡面倾斜，左右两侧山墙三角面
		var n_right := (house_xf.basis * Vector3(1, 0, 0)).normalized()
		var n_left := (house_xf.basis * Vector3(-1, 0, 0)).normalized()
		b_wall.triangle(house_xf * Vector3(x1, wh, z0), house_xf * Vector3(x1, wh, z1), house_xf * Vector3(x1, wh + roof_h, cz), n_right)
		b_wall.triangle(house_xf * Vector3(x1, wh, z1), house_xf * Vector3(x1, wh, z0), house_xf * Vector3(x1, wh + roof_h, cz), -n_right)
		b_wall.triangle(house_xf * Vector3(x0, wh, z1), house_xf * Vector3(x0, wh, z0), house_xf * Vector3(x0, wh + roof_h, cz), n_left)
		b_wall.triangle(house_xf * Vector3(x0, wh, z0), house_xf * Vector3(x0, wh, z1), house_xf * Vector3(x0, wh + roof_h, cz), -n_left)

		var run := hd + eave
		var theta := atan2(roof_h, hd)
		var drop := run * (roof_h / hd)
		var slope_len := sqrt(run * run + drop * drop) + 0.06
		var ridge_len := (hw + eave) * 2.0
		var slab_mesh := BoxMesh.new()
		slab_mesh.size = Vector3(ridge_len, 0.12, slope_len)

		var back_xf := Transform3D(Basis(Vector3.RIGHT, -theta), Vector3(cx, wh + roof_h - drop * 0.5, cz - run * 0.5))
		var front_xf := Transform3D(Basis(Vector3.RIGHT, theta), Vector3(cx, wh + roof_h - drop * 0.5, cz + run * 0.5))
		_suburb_append_mesh(b_roof, slab_mesh, house_xf * back_xf)
		_suburb_append_mesh(b_roof, slab_mesh, house_xf * front_xf)
	else:
		# 屋脊沿 Z 方向，左右坡面倾斜，前后两侧山墙三角面
		var n_front := (house_xf.basis * Vector3(0, 0, 1)).normalized()
		var n_back := (house_xf.basis * Vector3(0, 0, -1)).normalized()
		b_wall.triangle(house_xf * Vector3(x0, wh, z1), house_xf * Vector3(cx, wh + roof_h, z1), house_xf * Vector3(x1, wh, z1), n_front)
		b_wall.triangle(house_xf * Vector3(x0, wh, z1), house_xf * Vector3(x1, wh, z1), house_xf * Vector3(cx, wh + roof_h, z1), -n_front)
		b_wall.triangle(house_xf * Vector3(x0, wh, z0), house_xf * Vector3(x1, wh, z0), house_xf * Vector3(cx, wh + roof_h, z0), n_back)
		b_wall.triangle(house_xf * Vector3(x0, wh, z0), house_xf * Vector3(cx, wh + roof_h, z0), house_xf * Vector3(x1, wh, z0), -n_back)

		var run := hw + eave
		var theta := atan2(roof_h, hw)
		var drop := run * (roof_h / hw)
		var slope_len := sqrt(run * run + drop * drop) + 0.06
		var ridge_len := (hd + eave) * 2.0
		var slab_mesh := BoxMesh.new()
		slab_mesh.size = Vector3(slope_len, 0.12, ridge_len)

		var left_xf := Transform3D(Basis(Vector3(0, 0, 1), theta), Vector3(cx - run * 0.5, wh + roof_h - drop * 0.5, cz))
		var right_xf := Transform3D(Basis(Vector3(0, 0, 1), -theta), Vector3(cx + run * 0.5, wh + roof_h - drop * 0.5, cz))
		_suburb_append_mesh(b_roof, slab_mesh, house_xf * left_xf)
		_suburb_append_mesh(b_roof, slab_mesh, house_xf * right_xf)

	# 门廊：门前 2m 雨棚（扁 BoxMesh）+ 两根细柱子 + 门阶地台
	if has_porch:
		var canopy_w := 2.0
		var canopy_d := 1.25
		var canopy_y := 2.14
		var canopy_mesh := BoxMesh.new()
		canopy_mesh.size = Vector3(canopy_w, 0.12, canopy_d)
		_suburb_append_mesh(b_roof, canopy_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(door_cx, canopy_y, z1 + canopy_d * 0.5)))

		var col_mesh := BoxMesh.new()
		col_mesh.size = Vector3(0.10, canopy_y - 0.06, 0.10)
		b_pole.base_col = Color(0.82, 0.80, 0.76)
		b_wood.base_col = Color(0.78, 0.74, 0.68)
		for side_s: float in [-1.0, 1.0]:
			var col_pos := Vector3(door_cx + side_s * (canopy_w * 0.5 - 0.10), (canopy_y - 0.06) * 0.5 + 0.06, z1 + canopy_d - 0.10)
			_suburb_append_mesh(b_pole, col_mesh, house_xf * Transform3D(Basis.IDENTITY, col_pos))
		_suburb_local_box(b_sidewalk, house_xf, Vector3(door_cx - canopy_w * 0.5, 0.0, z1), Vector3(door_cx + canopy_w * 0.5, 0.06, z1 + canopy_d))

## 窗户（近黑深色黑洞面片 + 少量极弱暖光自发光窗）与木门（部分半开旋转 30 度）
func _suburb_build_windows_and_door(
	house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	_wh: float, door_cx: float, door_half: float, door_h: float,
	is_open: bool, has_garage: bool,
	b_cornice: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary
) -> void:
	var b_win_void: Geom.Builder = suburb_state["b_win_void"]
	var b_win_warm: Geom.Builder = suburb_state["b_win_warm"]
	var b_door: Geom.Builder = suburb_state["b_door"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]

	var win_front_mesh := BoxMesh.new()
	win_front_mesh.size = Vector3(0.76, 0.92, 0.04)
	var win_side_mesh := BoxMesh.new()
	win_side_mesh.size = Vector3(0.04, 0.92, 0.82)
	var warm_chance := 0.14

	# 正面窗户（门两侧）
	for wx: float in [x0 + 0.58, x1 - 0.58]:
		if absf(wx - door_cx) < door_half + 0.42:
			continue
		var wb: Geom.Builder = b_win_warm if rng.randf() < warm_chance else b_win_void
		_suburb_append_mesh(wb, win_front_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(wx, 1.32, z1 + 0.01)))
		_suburb_local_box(b_cornice, house_xf, Vector3(wx - 0.42, 0.80, z1 - 0.02), Vector3(wx + 0.42, 0.86, z1 + 0.06))

	# 背面窗户
	for wx: float in [x0 + 0.72, x1 - 0.72]:
		var wb_b: Geom.Builder = b_win_warm if rng.randf() < warm_chance else b_win_void
		_suburb_append_mesh(wb_b, win_front_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(wx, 1.32, z0 - 0.01)))
		_suburb_local_box(b_cornice, house_xf, Vector3(wx - 0.42, 0.80, z0 - 0.06), Vector3(wx + 0.42, 0.86, z0 + 0.02))

	# 左侧面窗户
	for wz: float in [-1.15, 0.15]:
		var wb_l: Geom.Builder = b_win_warm if rng.randf() < warm_chance else b_win_void
		_suburb_append_mesh(wb_l, win_side_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(x0 - 0.01, 1.32, wz)))
		_suburb_local_box(b_cornice, house_xf, Vector3(x0 - 0.06, 0.80, wz - 0.45), Vector3(x0 + 0.02, 0.86, wz + 0.45))

	# 右侧面窗户（无侧面车库时）
	if not has_garage:
		for wz: float in [-1.15, 0.15]:
			var wb_r: Geom.Builder = b_win_warm if rng.randf() < warm_chance else b_win_void
			_suburb_append_mesh(wb_r, win_side_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(x1 + 0.01, 1.32, wz)))
			_suburb_local_box(b_cornice, house_xf, Vector3(x1 - 0.02, 0.80, wz - 0.45), Vector3(x1 + 0.06, 0.86, wz + 0.45))

	# 门框
	b_wood.base_col = Color(0.85, 0.80, 0.74)
	_suburb_local_box(b_wood, house_xf, Vector3(door_cx - door_half - 0.06, 0.0, z1 - 0.16), Vector3(door_cx - door_half, door_h + 0.05, z1 + 0.04))
	_suburb_local_box(b_wood, house_xf, Vector3(door_cx + door_half, 0.0, z1 - 0.16), Vector3(door_cx + door_half + 0.06, door_h + 0.05, z1 + 0.04))
	_suburb_local_box(b_wood, house_xf, Vector3(door_cx - door_half - 0.06, door_h, z1 - 0.16), Vector3(door_cx + door_half + 0.06, door_h + 0.06, z1 + 0.04))

	# 木色门板：可进入房敞开、约 40% 房门半开（旋转 30 度）、其余闭合
	var door_w := door_half * 2.0 - 0.04
	var door_mesh := BoxMesh.new()
	door_mesh.size = Vector3(door_w, door_h - 0.04, 0.05)
	b_door.base_col = Color(1.0, 0.96, 0.90) * rng.randf_range(0.88, 1.12)

	var door_angle := 0.0
	if is_open:
		door_angle = deg_to_rad(78.0)
	elif rng.randf() < 0.42:
		door_angle = deg_to_rad(30.0)

	var hinge_pos := Vector3(door_cx - door_w * 0.5, 0.02, z1 - 0.04)
	var d_basis := Basis(Vector3.UP, door_angle)
	var d_center := hinge_pos + d_basis * Vector3(door_w * 0.5, (door_h - 0.04) * 0.5, 0.0)
	_suburb_append_mesh(b_door, door_mesh, house_xf * Transform3D(d_basis, d_center))

	# 门把手
	var knob_mesh := BoxMesh.new()
	knob_mesh.size = Vector3(0.06, 0.04, 0.10)
	var knob_pos := hinge_pos + d_basis * Vector3(door_w - 0.12, 0.95, 0.02)
	_suburb_append_mesh(b_iron, knob_mesh, house_xf * Transform3D(d_basis, knob_pos))

## 可进入的室内小房间：地板与碰撞体、沙发、电视柜、餐桌、吊灯（PrimitiveMesh 拼装）与极暗吊灯光源
func _suburb_build_interior(
	house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	wt: float, wh: float, b_iron: Geom.Builder,
	suburb_state: Dictionary
) -> void:
	var b_floor_in: Geom.Builder = suburb_state["b_floor_in"]
	var b_sofa: Geom.Builder = suburb_state["b_sofa"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]
	var b_win_warm: Geom.Builder = suburb_state["b_win_warm"]

	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5

	# 1. 室内地板（带碰撞体，合并在 b_floor_in）
	_suburb_local_box(b_floor_in, house_xf, Vector3(x0 + wt, 0.0, z0 + wt), Vector3(x1 - wt, 0.04, z1 - 0.02))
	walk_pts.append(house_xf * Vector3(cx, 0.2, cz))

	# 2. 沙发（靠左墙摆放，用 BoxMesh 拼出座垫、靠背、两侧扶手）
	var sx := x0 + wt + 0.36
	var sz := cz + 0.25
	var sofa_seat := BoxMesh.new()
	sofa_seat.size = Vector3(0.62, 0.34, 1.36)
	var sofa_back := BoxMesh.new()
	sofa_back.size = Vector3(0.16, 0.48, 1.36)
	var sofa_arm := BoxMesh.new()
	sofa_arm.size = Vector3(0.64, 0.50, 0.15)
	_suburb_append_mesh(b_sofa, sofa_seat, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.21, sz)))
	_suburb_append_mesh(b_sofa, sofa_back, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx - 0.23, 0.48, sz)))
	_suburb_append_mesh(b_sofa, sofa_arm, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.29, sz - 0.61)))
	_suburb_append_mesh(b_sofa, sofa_arm, house_xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.29, sz + 0.61)))

	# 3. 电视柜与老式显像管电视（靠右墙正对沙发，用 BoxMesh 拼装）
	var tx := x1 - wt - 0.24
	var tz := cz + 0.25
	b_wood.base_col = Color(0.75, 0.65, 0.55)
	var tv_cab := BoxMesh.new()
	tv_cab.size = Vector3(0.40, 0.46, 1.12)
	var tv_box := BoxMesh.new()
	tv_box.size = Vector3(0.32, 0.40, 0.52)
	_suburb_append_mesh(b_wood, tv_cab, house_xf * Transform3D(Basis.IDENTITY, Vector3(tx, 0.27, tz)))
	_suburb_append_mesh(b_iron, tv_box, house_xf * Transform3D(Basis.IDENTITY, Vector3(tx, 0.70, tz)))

	# 4. 餐桌与餐椅（靠房间后侧，桌面 + 四条桌腿 BoxMesh）
	var dtx := cx - 0.28
	var dtz := z0 + wt + 0.56
	b_wood.base_col = Color(0.92, 0.84, 0.74)
	var tab_top := BoxMesh.new()
	tab_top.size = Vector3(0.96, 0.06, 0.72)
	var tab_leg := BoxMesh.new()
	tab_leg.size = Vector3(0.06, 0.70, 0.06)
	_suburb_append_mesh(b_wood, tab_top, house_xf * Transform3D(Basis.IDENTITY, Vector3(dtx, 0.74, dtz)))
	for lx_off: float in [-0.42, 0.42]:
		for lz_off: float in [-0.30, 0.30]:
			_suburb_append_mesh(b_wood, tab_leg, house_xf * Transform3D(Basis.IDENTITY, Vector3(dtx + lx_off, 0.39, dtz + lz_off)))

	var chair_seat := BoxMesh.new()
	chair_seat.size = Vector3(0.38, 0.42, 0.38)
	_suburb_append_mesh(b_wood, chair_seat, house_xf * Transform3D(Basis.IDENTITY, Vector3(dtx + 0.68, 0.25, dtz)))

	# 5. 吊灯（细吊杆 CylinderMesh + 灯罩 CylinderMesh + 极暗室内点光源）
	var lamp_rod := CylinderMesh.new()
	lamp_rod.top_radius = 0.018
	lamp_rod.bottom_radius = 0.018
	lamp_rod.height = 0.40
	lamp_rod.radial_segments = 6
	var lamp_shade := CylinderMesh.new()
	lamp_shade.top_radius = 0.07
	lamp_shade.bottom_radius = 0.24
	lamp_shade.height = 0.16
	lamp_shade.radial_segments = 8
	var lamp_bulb := BoxMesh.new()
	lamp_bulb.size = Vector3(0.08, 0.08, 0.08)

	var l_pos := Vector3(cx, wh - 0.32, cz)
	_suburb_append_mesh(b_iron, lamp_rod, house_xf * Transform3D(Basis.IDENTITY, Vector3(cx, wh - 0.30, cz)))
	_suburb_append_mesh(b_iron, lamp_shade, house_xf * Transform3D(Basis.IDENTITY, Vector3(cx, wh - 0.50, cz)))
	_suburb_append_mesh(b_win_warm, lamp_bulb, house_xf * Transform3D(Basis.IDENTITY, Vector3(cx, wh - 0.56, cz)))

	if not bool(get_meta("is_tile", false)):
		var rl := OmniLight3D.new()
		rl.position = house_xf * (l_pos + Vector3(0.0, -0.28, 0.0))
		rl.light_color = Color(1.0, 0.80, 0.50)
		rl.light_energy = 0.48
		rl.omni_range = 3.6
		rl.shadow_enabled = false
		add_child(rl)

## 郊区标志物：侧面车库（带横向条纹卷帘门 BoxMesh）、前院矮木栅栏（部分歪倒）、门口邮箱（细杆+小盒子）
func _suburb_build_garage_and_yard(
	house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	door_cx: float, has_garage: bool, has_fence: bool, has_mailbox: bool, wall_col: Color,
	b_wall: Geom.Builder, b_cornice: Geom.Builder, b_shutter: Geom.Builder,
	b_sign: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary
) -> void:
	var b_wood: Geom.Builder = suburb_state["b_wood"]

	# 1. 车库：房子侧面连接的扁平方形附属建筑 + 横向条纹 BoxMesh 卷帘门
	if has_garage:
		var gx0 := x1
		var gx1 := x1 + 1.42
		var gz0 := z0 + 0.22
		var gz1 := z1 - 0.15
		var gh := 2.08
		b_wall.base_col = wall_col * 0.94
		_suburb_local_box(b_wall, house_xf, Vector3(gx0, 0.0, gz0), Vector3(gx1, gh, gz1))
		_suburb_local_box(b_cornice, house_xf, Vector3(gx0 - 0.04, gh, gz0 - 0.10), Vector3(gx1 + 0.12, gh + 0.12, gz1 + 0.12))

		var g_cx := (gx0 + gx1) * 0.5
		var g_w := 1.12
		var g_h := 1.82
		_suburb_local_box(b_shutter, house_xf, Vector3(g_cx - g_w * 0.5, 0.04, gz1 - 0.02), Vector3(g_cx + g_w * 0.5, g_h, gz1 + 0.03))
		# 卷帘门横向条纹 BoxMesh
		var stripe_mesh := BoxMesh.new()
		stripe_mesh.size = Vector3(g_w - 0.04, 0.13, 0.04)
		for s_idx in range(8):
			var sy := 0.16 + float(s_idx) * 0.21
			var sb: Geom.Builder = b_iron if (s_idx % 2 == 0) else b_cornice
			_suburb_append_mesh(sb, stripe_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(g_cx, sy, gz1 + 0.04)))

	# 2. 门口邮箱：一根细杆 + 一个小盒子
	if has_mailbox:
		var mb_x := clampf(door_cx + 1.05, -2.15, 2.15)
		var mb_z := z1 + 1.38
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.06, 1.02, 0.06)
		var box_mesh := BoxMesh.new()
		box_mesh.size = Vector3(0.24, 0.20, 0.42)
		var flag_mesh := BoxMesh.new()
		flag_mesh.size = Vector3(0.02, 0.14, 0.05)

		b_pole.base_col = Color(0.55, 0.54, 0.52)
		_suburb_append_mesh(b_pole, post_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(mb_x, 0.51, mb_z)))
		_suburb_append_mesh(b_iron, box_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(mb_x, 1.10, mb_z)))
		_suburb_append_mesh(b_sign, flag_mesh, house_xf * Transform3D(Basis.IDENTITY, Vector3(mb_x + 0.13, 1.16, mb_z + 0.08)))

	# 3. 前院矮木栅栏：细长 BoxMesh 竖条 + 横档，有的歪倒
	if has_fence:
		var fz := z1 + 1.32
		var fx0 := x0 + 0.05
		var fx1 := (x1 + 1.35) if has_garage else (x1 - 0.05)
		var gate_l := door_cx - 0.62
		var gate_r := door_cx + 0.62

		var picket_mesh := BoxMesh.new()
		picket_mesh.size = Vector3(0.07, 0.74, 0.03)
		var side_picket_mesh := BoxMesh.new()
		side_picket_mesh.size = Vector3(0.03, 0.74, 0.07)
		b_wood.base_col = Color(0.88, 0.82, 0.74) * rng.randf_range(0.82, 1.05)

		# 前侧左右两段栅栏（偶有整段歪倒）
		for seg in [[fx0, gate_l], [gate_r, fx1]]:
			var sx0: float = float(seg[0])
			var sx1: float = float(seg[1])
			if sx1 - sx0 < 0.35:
				continue
			var seg_tilted := rng.randf() < 0.32
			var seg_tilt_x := rng.randf_range(0.32, 1.05) * (1.0 if rng.randf() < 0.5 else -1.0) if seg_tilted else 0.0
			var seg_basis := Basis(Vector3.RIGHT, seg_tilt_x)
			var rail_len := sx1 - sx0
			var rail_mesh := BoxMesh.new()
			rail_mesh.size = Vector3(rail_len, 0.05, 0.04)
			var seg_pivot := Vector3((sx0 + sx1) * 0.5, 0.0, fz)

			for ry: float in [0.22, 0.56]:
				var r_pos := seg_pivot + seg_basis * Vector3(0.0, ry, 0.0)
				_suburb_append_mesh(b_wood, rail_mesh, house_xf * Transform3D(seg_basis, r_pos))

			var px := sx0 + 0.06
			while px <= sx1 - 0.04:
				var p_tilt_z := rng.randf_range(-0.34, 0.34) if (rng.randf() < 0.28) else 0.0
				var p_basis := seg_basis * Basis(Vector3(0, 0, 1), p_tilt_z)
				var p_pos := seg_pivot + seg_basis * Vector3(px - seg_pivot.x, 0.37, 0.0)
				_suburb_append_mesh(b_wood, picket_mesh, house_xf * Transform3D(p_basis, p_pos))
				px += 0.22

		# 两侧连接围栏
		var side_len := fz - z1
		if side_len > 0.3:
			var side_rail := BoxMesh.new()
			side_rail.size = Vector3(0.04, 0.05, side_len)
			for side_x: float in [fx0, fx1]:
				for ry: float in [0.22, 0.56]:
					_suburb_append_mesh(b_wood, side_rail, house_xf * Transform3D(Basis.IDENTITY, Vector3(side_x, ry, (z1 + fz) * 0.5)))
				var pz := z1 + 0.14
				while pz <= fz - 0.08:
					var sp_tilt := rng.randf_range(-0.28, 0.28) if (rng.randf() < 0.22) else 0.0
					var sp_basis := Basis(Vector3.RIGHT, sp_tilt)
					_suburb_append_mesh(b_wood, side_picket_mesh, house_xf * Transform3D(sp_basis, Vector3(side_x, 0.37, pz)))
					pz += 0.24

## 郊区街道环境生成：人行道、路缘石、电线杆、井盖、枯树、落叶与椭圆水洼
func _suburb_build_environment(
	road_every: int, tw: float, th: float,
	b_sidewalk: Geom.Builder, b_curb: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary
) -> void:
	b_pole.base_col = Color(0.75, 0.72, 0.68)
	for i in range(0, W, road_every):
		var rx := _cell(i, 0).x
		b_sidewalk.box(Vector3(rx - cell * 0.5, 0.0, 0.0), Vector3(rx - 1.65, 0.14, th))
		b_curb.box(Vector3(rx - 1.65, 0.0, 0.0), Vector3(rx - 1.50, 0.14, th))
		b_sidewalk.box(Vector3(rx + 1.65, 0.0, 0.0), Vector3(rx + cell * 0.5, 0.14, th))
		b_curb.box(Vector3(rx + 1.50, 0.0, 0.0), Vector3(rx + 1.65, 0.14, th))

		for pz in range(6, int(th - 6.0), 18):
			var px := rx - 1.85
			b_pole.box(Vector3(px - 0.09, 0.0, float(pz) - 0.09), Vector3(px + 0.09, 6.2, float(pz) + 0.09))
			b_pole.box(Vector3(px - 0.72, 5.6, float(pz) - 0.05), Vector3(px + 0.72, 5.72, float(pz) + 0.05))

	for j in range(0, H, road_every):
		var rz := _cell(0, j).z
		b_sidewalk.box(Vector3(0.0, 0.0, rz - cell * 0.5), Vector3(tw, 0.14, rz - 1.65))
		b_curb.box(Vector3(0.0, 0.0, rz - 1.65), Vector3(tw, 0.14, rz - 1.50))
		b_sidewalk.box(Vector3(0.0, 0.0, rz + 1.65), Vector3(tw, 0.14, rz + cell * 0.5))
		b_curb.box(Vector3(0.0, 0.0, rz + 1.50), Vector3(tw, 0.14, rz + 1.65))

	for i in range(0, W, road_every):
		for j in range(0, H, road_every):
			var c_int := _cell(i, j)
			b_iron.box(c_int - Vector3(0.40, 0.0, 0.40), c_int + Vector3(0.40, 0.02, 0.40))

	var tree_positions := _suburb_build_trees(road_every, tw, th, suburb_state)
	_suburb_build_leaves_and_puddles(road_every, tw, th, tree_positions, suburb_state)

## 枯树：20~30 棵，rng 非网格散落在房子之间与人行道旁，CylinderMesh 深灰褐倾斜树干 + 3~5 根无叶斜枝
func _suburb_build_trees(
	road_every: int, tw: float, th: float,
	suburb_state: Dictionary
) -> Array[Vector3]:
	var b_tree: Geom.Builder = suburb_state["b_tree"]
	var house_centers: Array = suburb_state["house_centers"]
	var tree_target := rng.randi_range(22, 28)
	var tree_positions: Array[Vector3] = []

	var candidates: Array[Vector3] = []
	# 候选点 1：空置地块与房屋之间空隙（加随机偏移打破网格）
	var house_cells: Dictionary = suburb_state["house_cells"]
	for bi in range(int(ceil(W / float(road_every)))):
		for bj in range(int(ceil(H / float(road_every)))):
			for ci in range(road_every - 1):
				for cj in range(road_every - 1):
					var gx := bi * road_every + ci + 1
					var gz := bj * road_every + cj + 1
					if gx >= W or gz >= H:
						continue
					var key := "%d,%d" % [gx, gz]
					if not house_cells.has(key):
						var c := _cell(gx, gz)
						candidates.append(c + Vector3(rng.randf_range(-1.5, 1.5), 0.0, rng.randf_range(-1.5, 1.5)))

	# 候选点 2：沿人行道旁绿化带随机散落
	for _k in range(45):
		var road_idx := (rng.randi() % maxi(1, int(ceil(W / float(road_every))))) * road_every
		var rx := _cell(mini(W - 1, road_idx), 0).x
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var tx := clampf(rx + side * rng.randf_range(2.05, 2.55), 2.0, tw - 2.0)
		var tz := rng.randf_range(3.5, th - 3.5)
		candidates.append(Vector3(tx, 0.0, tz))

	var attempts := 0
	while tree_positions.size() < tree_target and attempts < 180 and not candidates.is_empty():
		attempts += 1
		var pick_idx := rng.randi() % candidates.size()
		var pos: Vector3 = candidates[pick_idx]
		candidates.remove_at(pick_idx)

		var too_close := false
		for hc_v in house_centers:
			var hc: Vector3 = hc_v
			if pos.distance_to(hc) < 2.35:
				too_close = true
				break
		if too_close:
			continue
		for tp: Vector3 in tree_positions:
			if pos.distance_to(tp) < 3.6:
				too_close = true
				break
		if too_close:
			continue
		tree_positions.append(pos)

	for t_pos: Vector3 in tree_positions:
		var trunk_h := rng.randf_range(3.0, 6.0)
		var trunk_r0 := rng.randf_range(0.16, 0.23)
		var trunk_r1 := rng.randf_range(0.07, 0.11)
		var trunk_mesh := CylinderMesh.new()
		trunk_mesh.bottom_radius = trunk_r0
		trunk_mesh.top_radius = trunk_r1
		trunk_mesh.height = trunk_h
		trunk_mesh.radial_segments = 7
		trunk_mesh.rings = 1

		var tilt_ang := rng.randf_range(0.05, 0.14)
		var tilt_yaw := rng.randf_range(0.0, TAU)
		var trunk_basis := Basis(Vector3.UP, tilt_yaw) * Basis(Vector3.RIGHT, tilt_ang)
		var trunk_center := t_pos + trunk_basis * Vector3(0.0, trunk_h * 0.5 - 0.08, 0.0)
		b_tree.base_col = Color(1.0, 0.98, 0.95) * rng.randf_range(0.86, 1.14)
		_suburb_append_mesh(b_tree, trunk_mesh, Transform3D(trunk_basis, trunk_center))

		# 3~5 根斜枝从树干上部伸出，无树叶
		var n_branches := rng.randi_range(3, 5)
		for b_idx in range(n_branches):
			var attach_h := trunk_h * rng.randf_range(0.55, 0.90)
			var attach_pt := t_pos + trunk_basis * Vector3(0.0, attach_h, 0.0)
			var br_len := rng.randf_range(1.15, 2.25)
			var br_mesh := CylinderMesh.new()
			br_mesh.bottom_radius = rng.randf_range(0.05, 0.075)
			br_mesh.top_radius = rng.randf_range(0.015, 0.028)
			br_mesh.height = br_len
			br_mesh.radial_segments = 5
			br_mesh.rings = 1

			var br_yaw := (TAU * float(b_idx) / float(n_branches)) + rng.randf_range(-0.42, 0.42)
			var br_pitch := rng.randf_range(0.52, 1.02)
			var br_basis := trunk_basis * Basis(Vector3.UP, br_yaw) * Basis(Vector3.RIGHT, br_pitch)
			var br_center := attach_pt + br_basis * Vector3(0.0, br_len * 0.5 - 0.05, 0.0)
			_suburb_append_mesh(b_tree, br_mesh, Transform3D(br_basis, br_center))

	return tree_positions

## 地面落叶（大量枯黄/枯褐小扁 BoxMesh，树下更密集，Builder 批量合并）与 2~4 个椭圆反光水洼（CylinderMesh 缩放 Y/X/Z）
func _suburb_build_leaves_and_puddles(
	road_every: int, tw: float, th: float,
	tree_positions: Array[Vector3],
	suburb_state: Dictionary
) -> void:
	var b_leaf: Geom.Builder = suburb_state["b_leaf"]
	var house_centers: Array = suburb_state["house_centers"]

	var leaf_mesh := BoxMesh.new()
	leaf_mesh.size = Vector3(0.15, 0.012, 0.09)
	var leaf_palette := [
		Color(0.52, 0.40, 0.15),
		Color(0.45, 0.33, 0.14),
		Color(0.35, 0.23, 0.12),
		Color(0.28, 0.18, 0.10),
	]

	# 1. 树下密集落叶簇
	for tp: Vector3 in tree_positions:
		var cluster_n := rng.randi_range(16, 24)
		for _i in range(cluster_n):
			var dist := rng.randf_range(0.25, 2.35)
			var ang := rng.randf_range(0.0, TAU)
			var l_pos := Vector3(tp.x + cos(ang) * dist, 0.145, tp.z + sin(ang) * dist)
			var l_yaw := rng.randf_range(0.0, TAU)
			var l_scl := rng.randf_range(0.75, 1.35)
			var l_basis := Basis(Vector3.UP, l_yaw).scaled(Vector3(l_scl, 1.0, l_scl))
			b_leaf.base_col = leaf_palette[rng.randi() % leaf_palette.size()]
			_suburb_append_mesh(b_leaf, leaf_mesh, Transform3D(l_basis, l_pos))

	# 2. 街道与庭院零散落叶
	for _k in range(220):
		var lx := rng.randf_range(2.0, tw - 2.0)
		var lz := rng.randf_range(2.0, th - 2.0)
		var l_pos := Vector3(lx, 0.015, lz)
		var inside_house := false
		for hc_v in house_centers:
			var hc: Vector3 = hc_v
			if Vector2(lx - hc.x, lz - hc.z).length() < 2.1:
				inside_house = true
				break
		if inside_house:
			continue
		var l_yaw := rng.randf_range(0.0, TAU)
		var l_scl := rng.randf_range(0.75, 1.40)
		var l_basis := Basis(Vector3.UP, l_yaw).scaled(Vector3(l_scl, 1.0, l_scl))
		b_leaf.base_col = leaf_palette[rng.randi() % leaf_palette.size()]
		_suburb_append_mesh(b_leaf, leaf_mesh, Transform3D(l_basis, l_pos))

	# 3. 水洼：2~4 个薄薄的反光面（低粗糙度、深色、略反光），扁 CylinderMesh，缩放变成椭圆
	var puddle_count := rng.randi_range(2, 4)
	var puddle_mat := StandardMaterial3D.new()
	puddle_mat.albedo_color = Color(0.04, 0.05, 0.07)
	puddle_mat.roughness = 0.05
	puddle_mat.metallic = 0.35
	puddle_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	puddle_mat.metallic_specular = 0.90

	for p_idx in range(puddle_count):
		var road_i := (p_idx * 2 % maxi(1, int(ceil(W / float(road_every))))) * road_every
		var px := _cell(mini(W - 1, road_i), 0).x + rng.randf_range(-0.85, 0.85)
		var pz := rng.randf_range(8.0, th - 8.0)

		var cyl := CylinderMesh.new()
		cyl.top_radius = 1.15
		cyl.bottom_radius = 1.15
		cyl.height = 0.014
		cyl.radial_segments = 18
		cyl.rings = 1

		var puddle_mi := MeshInstance3D.new()
		puddle_mi.mesh = cyl
		puddle_mi.material_override = puddle_mat
		puddle_mi.position = Vector3(px, 0.008, pz)
		puddle_mi.rotation.y = rng.randf_range(0.0, TAU)
		puddle_mi.scale = Vector3(rng.randf_range(1.30, 1.85), rng.randf_range(0.40, 0.65), rng.randf_range(0.65, 0.92))
		add_child(puddle_mi)

## 提交 Level 9 郊区专属合并几何与碰撞体
func _suburb_commit_builders(suburb_state: Dictionary) -> void:
	if suburb_state.is_empty():
		return
	var b_roof: Geom.Builder = suburb_state["b_roof"]
	var b_win_void: Geom.Builder = suburb_state["b_win_void"]
	var b_win_warm: Geom.Builder = suburb_state["b_win_warm"]
	var b_wood: Geom.Builder = suburb_state["b_wood"]
	var b_door: Geom.Builder = suburb_state["b_door"]
	var b_floor_in: Geom.Builder = suburb_state["b_floor_in"]
	var b_sofa: Geom.Builder = suburb_state["b_sofa"]
	var b_tree: Geom.Builder = suburb_state["b_tree"]
	var b_leaf: Geom.Builder = suburb_state["b_leaf"]

	if not b_roof.is_empty():
		add_child(b_roof.build(b_roof.mat))
	if not b_win_void.is_empty():
		add_child(b_win_void.build(b_win_void.mat))
	if not b_win_warm.is_empty():
		add_child(b_win_warm.build(b_win_warm.mat))
	if not b_door.is_empty():
		add_child(b_door.build(b_door.mat))
	if not b_leaf.is_empty():
		add_child(b_leaf.build(b_leaf.mat))

	_commit_boxes(b_floor_in)
	_commit_boxes(b_wood)
	_commit_boxes(b_sofa)
	_commit_boxes(b_tree)

## 将房屋局部坐标系下的轴对齐盒子变换到世界坐标并写入 Geom.Builder
func _suburb_local_box(b: Geom.Builder, house_xf: Transform3D, p0: Vector3, p1: Vector3) -> void:
	var wa := house_xf * p0
	var wb := house_xf * p1
	var wmin := Vector3(minf(wa.x, wb.x), minf(wa.y, wb.y), minf(wa.z, wb.z))
	var wmax := Vector3(maxf(wa.x, wb.x), maxf(wa.y, wb.y), maxf(wa.z, wb.z))
	b.box(wmin, wmax)

## 将 PrimitiveMesh（BoxMesh / CylinderMesh）经变换烘焙进 Geom.Builder（支持顶点色）
func _suburb_append_mesh(b: Geom.Builder, prim: PrimitiveMesh, xf: Transform3D) -> void:
	var arr := prim.get_mesh_arrays()
	if arr.is_empty():
		return
	var p_verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var p_norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var p_uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var p_idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var has_uv := p_uvs.size() == p_verts.size()
	if p_idx.size() >= 3:
		for k in range(0, p_idx.size(), 3):
			for ti in [p_idx[k], p_idx[k + 1], p_idx[k + 2]]:
				var v := xf * p_verts[ti]
				var n := (xf.basis * p_norms[ti]).normalized()
				b.verts.append(v)
				b.norms.append(n)
				b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))
				if b.use_col:
					b.cols.append(b.base_col)
	else:
		for ti in range(p_verts.size()):
			var v := xf * p_verts[ti]
			var n := (xf.basis * p_norms[ti]).normalized()
			b.verts.append(v)
			b.norms.append(n)
			b.uvs.append(p_uvs[ti] if has_uv else Vector2(v.x, v.z))
			if b.use_col:
				b.cols.append(b.base_col)

func _street_light(c: Vector3) -> void:
	if bool(get_meta("is_tile", false)):
		return
	var off := Vector3(1.8, 0, 0)
	var st_b := Geom.Builder.new()
	# 立柱
	st_b.box(Vector3(-0.06, 0, -0.06), Vector3(0.06, 5.0, 0.06))
	# 悬挑横臂
	st_b.box(Vector3(-0.75, 4.86, -0.04), Vector3(0.05, 4.94, 0.04))
	var pole := st_b.build(Geom.plain_material("pole", Color(0.2, 0.2, 0.22), 0.7))
	pole.position = c + off
	add_child(pole)

	var lantern := Props.box_mesh(Vector3(0.35, 0.14, 0.25), Geom.plain_material("lantern_emissive", Color(0.88, 0.92, 0.98), 0.3, 1.2), Vector3(-0.65, 4.8, 0))
	pole.add_child(lantern)
	var l := OmniLight3D.new()
	l.light_color = def.get("light_col", Color(0.75, 0.82, 0.91))
	l.light_energy = float(def.get("light_e", 2.8))
	l.omni_range = 14.0
	l.position = c + off + Vector3(-0.65, 4.6, 0)
	add_child(l)
	light_pts.append(l.position)

# ------------------------------------------------------------------ 麦田

func _gen_field() -> void:
	var tw := W * cell
	var total_h := H * cell

	var road_off := float(def.get("field_road_off", 0.5))
	var road_bend := float(def.get("field_road_bend", 0.0))
	var crop_kind := str(def.get("field_crop", "wheat"))
	var has_fence := bool(def.get("field_fence", false))
	var hay_count := int(def.get("field_hay", 0))
	var has_silo := bool(def.get("field_silo", false))

	var road_base_x := tw * road_off
	var road_x_fn := func(z: float) -> float:
		var mid := total_h * 0.5
		var t: float
		if z <= mid:
			t = clampf((z - (-2.0)) / (mid - (-2.0)), 0.0, 1.0)
		else:
			t = clampf((total_h + 2.0 - z) / (total_h + 2.0 - mid), 0.0, 1.0)
		return road_base_x + road_bend * t

	# 土路构建（支持直线与折线）
	var fb := Geom.Builder.new()
	fb.use_col = true
	fb.base_col = Color(0.42, 0.33, 0.22)
	fb.mat = Geom.make_material("road10", Color(0.42, 0.33, 0.22), "noise", 5, 1.0, 1.6)
	if is_zero_approx(road_bend):
		fb.box(Vector3(road_base_x - 1.4, -0.02, -2), Vector3(road_base_x + 1.4, 0.01, total_h + 2))
	else:
		var road_slices := 24
		var z_step := (total_h + 4.0) / float(road_slices)
		for s in range(road_slices):
			var z0 := -2.0 + float(s) * z_step
			var z1 := -2.0 + float(s + 1) * z_step
			var rx0 := float(road_x_fn.call(z0))
			var rx1 := float(road_x_fn.call(z1))
			# 顶面（法线朝上）
			fb.quad(
				Vector3(rx0 - 1.4, 0.01, z0),
				Vector3(rx0 + 1.4, 0.01, z0),
				Vector3(rx1 + 1.4, 0.01, z1),
				Vector3(rx1 - 1.4, 0.01, z1),
				Vector3.UP
			)
			# 底面（法线朝下）
			fb.quad(
				Vector3(rx1 - 1.4, -0.02, z1),
				Vector3(rx1 + 1.4, -0.02, z1),
				Vector3(rx0 + 1.4, -0.02, z0),
				Vector3(rx0 - 1.4, -0.02, z0),
				Vector3.DOWN
			)

	# 大地
	var gb := Geom.Builder.new()
	gb.use_col = true
	gb.vert_hash = 0.1
	gb.base_col = Color(0.5, 0.45, 0.28)
	gb.mat = Geom.make_material("field10", Color(0.5, 0.45, 0.28), "noise", 6, 1.0, 3.0)
	gb.box(Vector3(-tw * 0.5, -0.6, -tw * 0.5), Vector3(tw * 1.5, 0, total_h + tw * 0.5), 4 | 8)
	var ground_mi: MeshInstance3D = gb.build(gb.mat)
	add_child(ground_mi)
	ground_mi.add_child(Geom.add_collision(ground_mi))
	var road_mi: MeshInstance3D = fb.build(fb.mat)
	add_child(road_mi)
	road_mi.add_child(Geom.add_collision(road_mi))

	# 边界墙（远）
	var boundary_builder := Geom.Builder.new()
	boundary_builder.box(Vector3(-20, -2, -20), Vector3(tw * 1.5 + 20, 0, -19))
	boundary_builder.box(Vector3(-20, -2, total_h + 19), Vector3(tw * 1.5 + 20, 0, total_h + 20))
	var boundary_mi: MeshInstance3D = boundary_builder.build(Geom.plain_material("field_boundary", Color(0.3, 0.28, 0.2)))
	add_child(boundary_mi)
	boundary_mi.add_child(Geom.add_collision(boundary_mi))

	# 简易谷仓屋位置
	var shed_z := total_h * 0.4
	var sc := Vector3(float(road_x_fn.call(shed_z)) + 12.0, 0, shed_z)

	# 筒仓位置（若配置）
	var silo_pos := Vector3.INF
	if has_silo:
		var silo_z := total_h * 0.65
		var silo_x: float = float(road_x_fn.call(silo_z)) - 22.0
		if silo_x < 12.0:
			silo_x = float(road_x_fn.call(silo_z)) + 22.0
		silo_pos = Vector3(silo_x, 0, silo_z)

		var silo := Node3D.new()
		silo.position = silo_pos
		var body_m := CylinderMesh.new()
		body_m.top_radius = 2.4
		body_m.bottom_radius = 2.4
		body_m.height = 9.0
		var body_mi := MeshInstance3D.new()
		body_mi.mesh = body_m
		body_mi.position = Vector3(0, 4.5, 0)
		body_mi.material_override = _pbr("concrete_slab_wall_02", 2.0, Color(0.72, 0.72, 0.70))
		silo.add_child(body_mi)

		var roof_m := CylinderMesh.new()
		roof_m.top_radius = 0.0
		roof_m.bottom_radius = 2.6
		roof_m.height = 3.2
		var roof_mi := MeshInstance3D.new()
		roof_mi.mesh = roof_m
		roof_mi.position = Vector3(0, 10.6, 0)
		roof_mi.material_override = Geom.plain_material("silo_roof", Color(0.38, 0.40, 0.44), 0.8)
		silo.add_child(roof_mi)

		var s_body := StaticBody3D.new()
		s_body.collision_layer = Geom.LAYER_WORLD
		var s_col := CollisionShape3D.new()
		var c_shape := CylinderShape3D.new()
		c_shape.radius = 2.5
		c_shape.height = 10.0
		s_col.shape = c_shape
		s_col.position = Vector3(0, 5.0, 0)
		s_body.add_child(s_col)
		silo.add_child(s_body)
		add_child(silo)

	# 作物生成（wheat / corn / none）
	if crop_kind != "none":
		_crops(tw, total_h, road_x_fn, crop_kind, sc, silo_pos)

	# 栅栏批处理生成（木桩 + 双层横杆）
	if has_fence:
		var fb_fence := Geom.Builder.new()
		fb_fence.mat = Geom.plain_material("wood_fence", Color(0.48, 0.35, 0.22), 0.95)
		var dz := 3.0
		var n_posts := int(total_h / dz)
		for side in [-1.0, 1.0]:
			for k in range(n_posts + 1):
				var z0 := float(k) * dz
				var rx0: float = float(road_x_fn.call(z0)) + side * 1.8
				# 立柱
				fb_fence.box(Vector3(rx0 - 0.06, 0, z0 - 0.06), Vector3(rx0 + 0.06, 1.2, z0 + 0.06))
				# 两道横杆
				if k < n_posts:
					var z1 := float(k + 1) * dz
					var rx1: float = float(road_x_fn.call(z1)) + side * 1.8
					var rx_min := minf(rx0, rx1)
					var rx_max := maxf(rx0, rx1)
					fb_fence.box(Vector3(rx_min - 0.04, 0.45, z0), Vector3(rx_max + 0.04, 0.55, z1))
					fb_fence.box(Vector3(rx_min - 0.04, 0.88, z0), Vector3(rx_max + 0.04, 0.98, z1))
		var fence_mi: MeshInstance3D = fb_fence.build(fb_fence.mat)
		add_child(fence_mi)
		fence_mi.add_child(Geom.add_collision(fence_mi))

	# 散落干草捆（MultiMesh 批处理 + 躺倒圆柱体）
	if hay_count > 0:
		var hay_mm := MultiMesh.new()
		hay_mm.transform_format = MultiMesh.TRANSFORM_3D
		var cyl_m := CylinderMesh.new()
		cyl_m.top_radius = 0.6
		cyl_m.bottom_radius = 0.6
		cyl_m.height = 1.4
		cyl_m.material = Geom.plain_material("hay_mat", Color(0.80, 0.68, 0.35), 0.95)
		hay_mm.mesh = cyl_m
		hay_mm.instance_count = hay_count
		var hay_body := StaticBody3D.new()
		hay_body.collision_layer = Geom.LAYER_WORLD
		var placed_hay := 0
		for _try in range(hay_count * 10):
			if placed_hay >= hay_count:
				break
			var hx := rng.randf_range(cell * 2.0, tw - cell * 2.0)
			var hz := rng.randf_range(cell * 2.0, total_h - cell * 2.0)
			var rx := float(road_x_fn.call(hz))
			if absf(hx - rx) < 3.2:
				continue
			if absf(hx - sc.x) < 5.0 and absf(hz - sc.z) < 5.0:
				continue
			if has_silo and absf(hx - silo_pos.x) < 5.0 and absf(hz - silo_pos.z) < 5.0:
				continue
			var t := Transform3D()
			t.origin = Vector3(hx, 0.6, hz)
			t = t.rotated(Vector3.FORWARD, PI * 0.5)
			t = t.rotated(Vector3.UP, rng.randf() * TAU)
			hay_mm.set_instance_transform(placed_hay, t)
			var col_node := CollisionShape3D.new()
			var c_shape := BoxShape3D.new()
			c_shape.size = Vector3(1.4, 1.2, 1.2)
			col_node.shape = c_shape
			col_node.transform = t
			hay_body.add_child(col_node)
			placed_hay += 1
		for k in range(placed_hay, hay_count):
			hay_mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -50, 0)))
		var hay_mmi := MultiMeshInstance3D.new()
		hay_mmi.multimesh = hay_mm
		add_child(hay_mmi)
		hay_mmi.add_child(hay_body)

	# 可走点位沿路与田间
	for i in range(W):
		for j in range(H):
			var c := _cell(i, j)
			if absf(c.x - float(road_x_fn.call(c.z))) < 3.0:
				walk_pts.append(c + Vector3(0, 1, 0))
	for n2 in range(80):
		var rx := rng.randf() * tw
		var rz := rng.randf() * total_h
		walk_pts.append(Vector3(rx, 1, rz))

	spawn_cell = Vector3(float(road_x_fn.call(4.0)), 0, 4)
	main_axis = Vector3.FORWARD

	# 简易谷仓屋（采用自然木材质感与屋檐结构，消除简化方块感）
	var shed := Geom.Builder.new()
	shed.mat = Geom.make_material("shed10", Color(0.40, 0.30, 0.22), "wood", 12, 0.95, 2.0)
	shed.box(sc + Vector3(-3, 0, -2.5), sc + Vector3(3, 3.0, 2.5))
	shed.box(sc + Vector3(-3.2, 3.0, -2.7), sc + Vector3(3.2, 3.35, 2.7))
	var shed_mi: MeshInstance3D = shed.build(shed.mat)
	add_child(shed_mi)
	shed_mi.add_child(Geom.add_collision(shed_mi))

	# 路牌
	var s := Props.sign("土路 → 城区", "Dirt road → City", 2.3)
	s.position = Vector3(float(road_x_fn.call(12.0)) + 2.0, 0, 12)
	add_child(s)

func _crops(tw: float, th: float, road_x_fn: Callable, crop_kind: String, shed_pos: Vector3, silo_pos: Vector3) -> void:
	# 三片交叉面作物：每株由 3 个互成 60° 的四边形组成，贴图裁形
	var wmat := ShaderMaterial.new()
	wmat.shader = load("res://assets/shaders/wheat.gdshader")
	wmat.set_shader_parameter("wheat_tex", Geom.wheat_albedo())
	wmat.set_shader_parameter("alpha_scissor", 0.45)

	var hw := 0.62          # 半宽
	var hh := 0.55          # 半高
	if crop_kind == "corn":
		# 玉米：更高杆状作物，调高 hh 并换青绿色
		hh = 1.10
		hw = 0.50
		wmat.set_shader_parameter("tint_color", Color(0.40, 0.56, 0.22, 1.0))
	else:
		wmat.set_shader_parameter("tint_color", Color(1.0, 1.0, 1.0, 1.0))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(3):
		var a := float(k) * PI / 3.0
		var dx := cos(a) * hw
		var dz := sin(a) * hw
		var p0 := Vector3(-dx, -hh, -dz)
		var p1 := Vector3(dx, -hh, dz)
		var p2 := Vector3(dx, hh, dz)
		var p3 := Vector3(-dx, hh, -dz)
		var n := Vector3(-sin(a), 0.0, cos(a))
		st.set_normal(n); st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
		st.set_normal(n); st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_normal(n); st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_normal(n); st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
	var mesh := st.commit()
	mesh.surface_set_material(0, wmat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	var count := 52000
	mm.instance_count = count
	var step := 1.15
	var placed := 0
	for i in range(count):
		var x := rng.randf_range(-8.0, tw + 8.0)
		var z := rng.randf_range(-8.0, th + 8.0)
		var rx := float(road_x_fn.call(z))
		if absf(x - rx) < 2.2:
			continue                       # 不种在路上
		if shed_pos.is_finite() and absf(x - shed_pos.x) < 4.0 and absf(z - shed_pos.z) < 4.0:
			continue
		if silo_pos.is_finite() and absf(x - silo_pos.x) < 4.0 and absf(z - silo_pos.z) < 4.0:
			continue
		var t: Transform3D = Transform3D()
		t.origin = Vector3(x, hh, z)
		t = t.rotated(Vector3.UP, rng.randf() * TAU)
		var s := rng.randf_range(0.85, 1.25) * (step / 1.15)
		t = t.scaled(Vector3(s, s * rng.randf_range(0.9, 1.15), s))
		mm.set_instance_transform(placed, t)
		placed += 1
	for i in range(placed, count):
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -50, 0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

func _gen_corridor() -> void:
	# 走廊生成器：支持段数、宽度、转向策略、侧房与大厅段配置
	var segs := int(def.get("corr_segs", 8))
	var corr_width_factor := float(def.get("corr_width", 2.0))
	var base_width := cell * corr_width_factor
	var turn_mode := str(def.get("corr_turn", "alt"))
	var corr_rooms := int(def.get("corr_rooms", 0))
	var corr_hall := int(def.get("corr_hall", 0))
	var seg_len := cell * (float(W) / float(segs))

	var b := _b("wall")
	var fb := _b("floor")
	var cb := _b("ceil")
	var pos := Vector3(cell * 2, 0, cell * 2)
	var dir := Vector3.RIGHT

	if str(def.get("id", "")) == "L52":
		var p_remains := pos + dir * 3.0 + Vector3(0.6, 0.0, 0.6)
		var pb_l52 := PropBatch.new()
		if ModelsDB.has("prop_suitcase"):
			pb_l52.add("prop_suitcase", p_remains, rng.randf_range(0, TAU), true)
		if ModelsDB.has("blend_notebook"):
			_spawn_model("blend_notebook", p_remains + Vector3(0.3, 0.05, 0.2), false, rng.randf_range(0, TAU))
		if ModelsDB.has("blend_stationery"):
			_spawn_model("blend_stationery", p_remains + Vector3(-0.3, 0.05, 0.1), false, rng.randf_range(0, TAU))
		pb_l52.flush(self)

	# 规划大厅段位置（避开首段，均匀分布）
	var hall_segs := {}
	if corr_hall > 0 and segs > 1:
		for h in range(corr_hall):
			var idx := int(roundf(float(h + 1) * float(segs) / float(corr_hall + 1)))
			idx = clampi(idx, 1, segs - 1)
			hall_segs[idx] = true

	# 规划侧房位置（避开首段与大厅段）
	var room_segs := {}
	if corr_rooms > 0 and segs > 1:
		for r in range(corr_rooms):
			var idx := int(roundf(float(r + 1) * float(segs) / float(corr_rooms + 1)))
			idx = clampi(idx, 1, segs - 1)
			if hall_segs.has(idx):
				if idx + 1 < segs and not hall_segs.has(idx + 1):
					idx += 1
				elif idx - 1 > 0 and not hall_segs.has(idx - 1):
					idx -= 1
			room_segs[idx] = true

	var rand_last_turn := 0
	var rand_consec_turn := 0

	for s in range(segs):
		var is_hall := hall_segs.has(s)
		var width := base_width * (2.5 if is_hall else 1.0)
		var len := seg_len
		if turn_mode == "spiral":
			len = seg_len + floori(s / 2.0) * (base_width * 2.5)

		var right := dir.rotated(Vector3.UP, -PI / 2)
		var p0 := pos
		var p1 := pos + dir * len

		# 走廊地面与天花板
		fb.box(Vector3(minf(p0.x, p1.x) - width, -0.6, minf(p0.z, p1.z) - width),
			Vector3(maxf(p0.x, p1.x) + width, 0, maxf(p0.z, p1.z) + width), 4 | 8)
		cb.box(Vector3(minf(p0.x, p1.x) - width, wall_h, minf(p0.z, p1.z) - width),
			Vector3(maxf(p0.x, p1.x) + width, wall_h + 0.6, maxf(p0.z, p1.z) + width), 8 | 4)

		# 大厅段：中间两根柱子
		if is_hall:
			var col1 := p0 + dir * (len * 0.33)
			var col2 := p0 + dir * (len * 0.67)
			b.box(col1 + Vector3(-0.4, 0, -0.4), col1 + Vector3(0.4, wall_h, 0.4), 63)
			b.box(col2 + Vector3(-0.4, 0, -0.4), col2 + Vector3(0.4, wall_h, 0.4), 63)

		var steps := int(len / cell)
		var k_mid := int(steps / 2)
		var has_room := room_segs.has(s)
		var room_side := 1.0 if s % 2 == 0 else -1.0
		var side_v := right * room_side

		# 侧房生成（3x3 格小房间，带门洞、一盏灯）
		if has_room:
			var room_door_center := p0 + dir * cell * k_mid
			var room_w := cell * 3.0
			var room_d := cell * 3.0
			var room_center := room_door_center + side_v * (width + room_d * 0.5)

			var c_a := room_door_center - dir * (room_w * 0.5) + side_v * width
			var c_b := room_door_center + dir * (room_w * 0.5) + side_v * (width + room_d)
			var r_min_x := minf(c_a.x, c_b.x)
			var r_max_x := maxf(c_a.x, c_b.x)
			var r_min_z := minf(c_a.z, c_b.z)
			var r_max_z := maxf(c_a.z, c_b.z)

			# 侧房地面与天花板
			fb.box(Vector3(r_min_x, -0.6, r_min_z), Vector3(r_max_x, 0, r_max_z), 4 | 8)
			cb.box(Vector3(r_min_x, wall_h, r_min_z), Vector3(r_max_x, wall_h + 0.6, r_max_z), 8 | 4)

			# 侧房后墙（远离走廊侧）
			var far_c := room_center + side_v * (room_d * 0.5)
			var f_p1 := far_c - dir * (room_w * 0.5)
			var f_p2 := far_c + dir * (room_w * 0.5)
			b.box(Vector3(minf(f_p1.x, f_p2.x) - 0.3, 0, minf(f_p1.z, f_p2.z) - 0.3),
				Vector3(maxf(f_p1.x, f_p2.x) + 0.3, wall_h, maxf(f_p1.z, f_p2.z) + 0.3), 63)

			# 侧房左侧墙
			var s1_a := room_door_center - dir * (room_w * 0.5) + side_v * width
			var s1_b := s1_a + side_v * room_d
			b.box(Vector3(minf(s1_a.x, s1_b.x) - 0.3, 0, minf(s1_a.z, s1_b.z) - 0.3),
				Vector3(maxf(s1_a.x, s1_b.x) + 0.3, wall_h, maxf(s1_a.z, s1_b.z) + 0.3), 63)

			# 侧房右侧墙
			var s2_a := room_door_center + dir * (room_w * 0.5) + side_v * width
			var s2_b := s2_a + side_v * room_d
			b.box(Vector3(minf(s2_a.x, s2_b.x) - 0.3, 0, minf(s2_a.z, s2_b.z) - 0.3),
				Vector3(maxf(s2_a.x, s2_b.x) + 0.3, wall_h, maxf(s2_a.z, s2_b.z) + 0.3), 63)

			# 侧房前墙（门洞两侧的墙面）
			var fw1_a := room_door_center - dir * (room_w * 0.5) + side_v * width
			var fw1_b := room_door_center - dir * (cell * 0.6) + side_v * width
			b.box(Vector3(minf(fw1_a.x, fw1_b.x) - 0.3, 0, minf(fw1_a.z, fw1_b.z) - 0.3),
				Vector3(maxf(fw1_a.x, fw1_b.x) + 0.3, wall_h, maxf(fw1_a.z, fw1_b.z) + 0.3), 63)
			var fw2_a := room_door_center + dir * (cell * 0.6) + side_v * width
			var fw2_b := room_door_center + dir * (room_w * 0.5) + side_v * width
			b.box(Vector3(minf(fw2_a.x, fw2_b.x) - 0.3, 0, minf(fw2_a.z, fw2_b.z) - 0.3),
				Vector3(maxf(fw2_a.x, fw2_b.x) + 0.3, wall_h, maxf(fw2_a.z, fw2_b.z) + 0.3), 63)

			# 侧房可走点
			for ix in [-1, 0, 1]:
				for iz in [-1, 0, 1]:
					var rpt := room_center + dir * (float(ix) * cell * 0.7) + side_v * (float(iz) * cell * 0.7)
					walk_pts.append(Vector3(rpt.x, 1, rpt.z))

			# 侧房灯光
			_make_light(room_center + Vector3(0, wall_h - 0.3, 0), false)

		# 侧墙段与可走点
		for k in range(steps + 1):
			var cp := p0 + dir * cell * k
			var w1 := cp + right * width
			var w2 := cp - right * width
			# 若本处是侧房门洞，跳过对应侧的墙柱
			var skip_w1 := has_room and room_side > 0 and absi(k - k_mid) <= 0
			var skip_w2 := has_room and room_side < 0 and absi(k - k_mid) <= 0
			if not skip_w1:
				b.box(w1 + Vector3(-0.3, 0, -0.3), w1 + Vector3(0.3, wall_h, 0.3), 63)
			if not skip_w2:
				b.box(w2 + Vector3(-0.3, 0, -0.3), w2 + Vector3(0.3, wall_h, 0.3), 63)
			walk_pts.append(Vector3(cp.x, 1, cp.z))
			if is_hall:
				walk_pts.append(Vector3(cp.x, 1, cp.z) + right * (width * 0.45))
				walk_pts.append(Vector3(cp.x, 1, cp.z) - right * (width * 0.45))
			if k % 3 == 0:
				_make_light(Vector3(cp.x, wall_h - 0.3, cp.z), false)

		# 安全灯：走廊中段的一盏强白灯，灯下是安全区
		if s % 2 == 1:
			var sp := p0 + dir * len * 0.5
			safe_pts.append(sp)
			_make_light(Vector3(sp.x, wall_h - 0.4, sp.z), true)

		pos = p1

		# 转向策略
		if turn_mode == "rand":
			var options: Array[int] = [-1, 0, 1]
			if rand_consec_turn >= 2:
				if rand_last_turn == 1:
					options.erase(1)
				elif rand_last_turn == -1:
					options.erase(-1)
			var turn_choice: int = options[rng.randi() % options.size()]
			if turn_choice == rand_last_turn and turn_choice != 0:
				rand_consec_turn += 1
			else:
				rand_last_turn = turn_choice
				rand_consec_turn = 1 if turn_choice != 0 else 0
			dir = dir.rotated(Vector3.UP, PI / 2.0 * float(turn_choice))
		elif turn_mode == "spiral":
			dir = dir.rotated(Vector3.UP, PI / 2.0)
		else:  # "alt"（默认，保持原有交替转向）
			dir = dir.rotated(Vector3.UP, PI / 2.0 * (1.0 if s % 2 == 0 else -1.0))

	_commit(b, fb, cb)
	spawn_cell = Vector3(cell * 2, 0, cell * 2)
	main_axis = Vector3.RIGHT
	# 红色警报灯
	for i in range(0, walk_pts.size(), 24):
		var l := OmniLight3D.new()
		l.light_color = Color(1, 0.15, 0.1)
		l.light_energy = 1.4
		l.omni_range = 8.0
		l.position = walk_pts[i] + Vector3(0, wall_h - 0.5, 0)
		add_child(l)
		flickers.append({"l": l, "base": 1.4, "seed": rng.randf() * 50, "f": 0.0})

func _gen_hub() -> void:
	# 一条长隧道，两侧是门
	var len := W * cell
	var wd := H * cell
	var fb := _b("floor")
	var cb := _b("ceil")
	var wb := _b("wall")
	fb.box(Vector3(-4, -0.6, -2), Vector3(len + 4, 0, wd + 2), 4 | 8)
	cb.box(Vector3(-4, wall_h, -2), Vector3(len + 4, wall_h + 0.6, wd + 2), 8 | 4)
	wb.box(Vector3(-4, 0, -2.3), Vector3(len + 4, wall_h, -0.5), 63)
	wb.box(Vector3(-4, 0, wd + 0.5), Vector3(len + 4, wall_h, wd + 2.3), 63)
	_commit(wb, fb, cb)
	for x in range(4, int(len / cell)):
		var c := Vector3(x * cell + cell/2, 0, wd / 2)
		walk_pts.append(c + Vector3(0, 1, 0))
		if x % 2 == 0:
			var l1 := _make_light(Vector3(c.x, wall_h - 0.4, wd * 0.25), false)
			l1.omni_range = cell * 3.2
			l1.light_energy = float(def.get("light_e", 3.4))
			var l2 := _make_light(Vector3(c.x, wall_h - 0.4, wd * 0.75), false)
			l2.omni_range = cell * 3.2
			l2.light_energy = float(def.get("light_e", 3.4))
	spawn_cell = Vector3(6 * cell, 0, wd / 2)
	# 两侧门：按层排列，多数锁住
	var levels_pool := ["L0", "L1", "L2", "L3", "L4", "L5", "L6", "L7", "L8", "L9", "L10", "L11", "L37", "L26", "LEX", "L94"]
	var side := 0
	for x in range(3, int(len / cell) - 3):
		if x % 2 == 0:
			continue
		var lvl: String = levels_pool[(side / 2) % levels_pool.size()]
		var d := Props.exit_door("glyph", lvl, rng, lvl)
		if side % 2 == 0:
			d.position = Vector3(x * cell, 0, -0.4)
			d.rotation.y = PI
		else:
			d.position = Vector3(x * cell, 0, wd + 0.4)
			d.rotation.y = 0
		add_child(d)
		side += 1
	# 每局随机一扇门没锁
	var kids := []
	for c2 in get_children():
		if c2 is Area3D and c2.get("locked_key") != null and str(c2.get("locked_key")) != "":
			kids.append(c2)
	if not kids.is_empty():
		var lucky = kids[rng.randi() % kids.size()]
		lucky.locked_key = ""


func _gen_zenith() -> void:
	_init_grid_open()
	var tw := W * cell
	var th := H * cell
	var center := Vector3(tw * 0.5, 0, th * 0.5)

	var fb := _b("floor")
	var cb := _b("ceil")
	var wb := _b("wall")

	var min_x := cell * 3.0
	var max_x := tw - cell * 3.0
	var min_z := cell * 3.0
	var max_z := th - cell * 3.0
	var corr_w := cell * 1.2

	# 1. 环廊与连接廊地面与天花板
	fb.box(Vector3(min_x - corr_w * 0.5, -0.4, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, 0, min_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x - corr_w * 0.5, wall_h, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, wall_h + 0.4, min_z + corr_w * 0.5), 8 | 4)

	fb.box(Vector3(min_x - corr_w * 0.5, -0.4, max_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, 0, max_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x - corr_w * 0.5, wall_h, max_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, wall_h + 0.4, max_z + corr_w * 0.5), 8 | 4)

	fb.box(Vector3(min_x - corr_w * 0.5, -0.4, min_z - corr_w * 0.5), Vector3(min_x + corr_w * 0.5, 0, max_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x - corr_w * 0.5, wall_h, min_z - corr_w * 0.5), Vector3(min_x + corr_w * 0.5, wall_h + 0.4, max_z + corr_w * 0.5), 8 | 4)

	fb.box(Vector3(max_x - corr_w * 0.5, -0.4, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, 0, max_z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(max_x - corr_w * 0.5, wall_h, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5, wall_h + 0.4, max_z + corr_w * 0.5), 8 | 4)

	# 中心控制舱与放射廊
	var hub_r := cell * 2.2
	fb.box(center - Vector3(hub_r, 0.4, hub_r), center + Vector3(hub_r, 0, hub_r), 4 | 8)
	cb.box(center + Vector3(-hub_r, wall_h, -hub_r), center + Vector3(hub_r, wall_h + 0.4, hub_r), 8 | 4)

	fb.box(Vector3(center.x - corr_w * 0.5, -0.4, min_z), Vector3(center.x + corr_w * 0.5, 0, max_z), 4 | 8)
	cb.box(Vector3(center.x - corr_w * 0.5, wall_h, min_z), Vector3(center.x + corr_w * 0.5, wall_h + 0.4, max_z), 8 | 4)
	fb.box(Vector3(min_x, -0.4, center.z - corr_w * 0.5), Vector3(max_x, 0, center.z + corr_w * 0.5), 4 | 8)
	cb.box(Vector3(min_x, wall_h, center.z - corr_w * 0.5), Vector3(max_x, wall_h + 0.4, center.z + corr_w * 0.5), 8 | 4)

	# 2. 舱壁
	wb.box(Vector3(min_x - corr_w * 0.5 - 0.3, 0, max_z + corr_w * 0.5), Vector3(max_x + corr_w * 0.5 + 0.3, wall_h, max_z + corr_w * 0.5 + 0.3), 63)
	wb.box(Vector3(min_x - corr_w * 0.5 - 0.3, 0, min_z - corr_w * 0.5), Vector3(min_x - corr_w * 0.5, wall_h, max_z + corr_w * 0.5 + 0.3), 63)
	wb.box(Vector3(max_x + corr_w * 0.5, 0, min_z - corr_w * 0.5), Vector3(max_x + corr_w * 0.5 + 0.3, wall_h, max_z + corr_w * 0.5 + 0.3), 63)

	# 北舷窗观星长廊外墙（窗台 + 窗楣）
	var win_z := min_z - corr_w * 0.5
	wb.box(Vector3(min_x - corr_w * 0.5, 0, win_z - 0.2), Vector3(max_x + corr_w * 0.5, 0.9, win_z + 0.1), 63)
	wb.box(Vector3(min_x - corr_w * 0.5, wall_h - 0.4, win_z - 0.2), Vector3(max_x + corr_w * 0.5, wall_h, win_z + 0.1), 63)

	# 舷窗立柱与半透明玻璃面
	var b_glass := Geom.Builder.new()
	var g_mat := StandardMaterial3D.new()
	g_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g_mat.albedo_color = Color(0.12, 0.22, 0.38, 0.40)
	g_mat.roughness = 0.04
	g_mat.metallic = 0.4
	b_glass.mat = g_mat

	var step := cell * 1.5
	var cur_x := min_x
	while cur_x <= max_x:
		wb.box(Vector3(cur_x - 0.25, 0.9, win_z - 0.2), Vector3(cur_x + 0.25, wall_h - 0.4, win_z + 0.1), 63)
		if cur_x + step <= max_x + 0.1:
			b_glass.box(Vector3(cur_x + 0.25, 0.9, win_z - 0.05), Vector3(cur_x + step - 0.25, wall_h - 0.4, win_z + 0.05))
		cur_x += step

	# 环廊内侧隔离舱壁
	var in_nz := min_z + corr_w * 0.5
	wb.box(Vector3(min_x + corr_w * 0.5, 0, in_nz), Vector3(center.x - corr_w * 0.5, wall_h, in_nz + 0.3), 63)
	wb.box(Vector3(center.x + corr_w * 0.5, 0, in_nz), Vector3(max_x - corr_w * 0.5, wall_h, in_nz + 0.3), 63)

	var in_sz := max_z - corr_w * 0.5
	wb.box(Vector3(min_x + corr_w * 0.5, 0, in_sz - 0.3), Vector3(center.x - corr_w * 0.5, wall_h, in_sz), 63)
	wb.box(Vector3(center.x + corr_w * 0.5, 0, in_sz - 0.3), Vector3(max_x - corr_w * 0.5, wall_h, in_sz), 63)

	var in_wx := min_x + corr_w * 0.5
	wb.box(Vector3(in_wx, 0, min_z + corr_w * 0.5), Vector3(in_wx + 0.3, wall_h, center.z - corr_w * 0.5), 63)
	wb.box(Vector3(in_wx, 0, center.z + corr_w * 0.5), Vector3(in_wx + 0.3, wall_h, max_z - corr_w * 0.5), 63)

	var in_ex := max_x - corr_w * 0.5
	wb.box(Vector3(in_ex - 0.3, 0, min_z + corr_w * 0.5), Vector3(in_ex, wall_h, center.z - corr_w * 0.5), 63)
	wb.box(Vector3(in_ex - 0.3, 0, center.z + corr_w * 0.5), Vector3(in_ex, wall_h, max_z - corr_w * 0.5), 63)

	_commit(wb, fb, cb)
	if not b_glass.is_empty():
		_commit_boxes(b_glass)

	# 3. 太空深空背景与 Sol + Earth + 星群
	var sol := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 8.0
	sm.height = 16.0
	sol.mesh = sm
	var sol_mat := StandardMaterial3D.new()
	sol_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sol_mat.albedo_color = Color(1.0, 0.96, 0.85)
	sol.material_override = sol_mat
	sol.position = Vector3(center.x - 20.0, 18.0, win_z - 150.0)
	add_child(sol)

	var sol_light := OmniLight3D.new()
	sol_light.light_color = Color(1.0, 0.95, 0.82)
	sol_light.light_energy = 5.0
	sol_light.omni_range = 220.0
	sol_light.position = sol.position
	add_child(sol_light)

	var earth := MeshInstance3D.new()
	var em := SphereMesh.new()
	em.radius = 1.4
	em.height = 2.8
	earth.mesh = em
	var earth_mat := StandardMaterial3D.new()
	earth_mat.albedo_color = Color(0.2, 0.45, 0.88)
	earth_mat.roughness = 0.5
	earth.material_override = earth_mat
	earth.position = sol.position + Vector3(26.0, -4.0, 20.0)
	add_child(earth)

	var star_mm := MultiMeshInstance3D.new()
	var star_mesh := BoxMesh.new()
	star_mesh.size = Vector3(0.5, 0.5, 0.5)
	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.albedo_color = Color(0.9, 0.95, 1.0)
	star_mesh.material = star_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = star_mesh
	mm.instance_count = 160
	for si in range(160):
		var ang := rng.randf_range(0, TAU)
		var s_dist := rng.randf_range(90.0, 180.0)
		var s_pos := center + Vector3(cos(ang) * s_dist, rng.randf_range(5.0, 70.0), -absf(sin(ang)) * s_dist - 30.0)
		mm.set_instance_transform(si, Transform3D(Basis(), s_pos))
	star_mm.multimesh = mm
	add_child(star_mm)

	# 4. 控制台与内部陈设
	var pb := PropBatch.new()
	var p_x := min_x + cell
	while p_x < max_x - cell:
		var desk_p := Vector3(p_x, 0, win_z + 1.2)
		pb.add("prop_desk_metal", desk_p, PI, true)
		pb.add("prop_office_chair", desk_p + Vector3(0, 0, 0.9), 0.0, false)
		if ModelsDB.has("user_crt"):
			_spawn_model("user_crt", desk_p + Vector3(0, 0.76, 0.1), false, PI)
		if ModelsDB.has("blend_stationery") and rng.randf() < 0.5:
			_spawn_model("blend_stationery", desk_p + Vector3(0.4, 0.76, 0.0), false, rng.randf_range(0, TAU))
		p_x += cell * 2.5

	for rot_i in range(4):
		var ang2 := float(rot_i) * PI * 0.5
		var c_off := Vector3(cos(ang2), 0, sin(ang2)) * 3.5
		pb.add("prop_desk_metal", center + c_off, ang2 + PI, true)
		if ModelsDB.has("user_crt"):
			_spawn_model("user_crt", center + c_off + Vector3(0, 0.76, 0), false, ang2 + PI)

	pb.flush(self)

	# 5. 行走点与室内灯光
	var l_step := cell * 2.0
	for px in [min_x, max_x]:
		var pz := min_z
		while pz <= max_z:
			walk_pts.append(Vector3(px, 1.0, pz))
			var l := _make_light(Vector3(px, wall_h - 0.3, pz), false)
			l.light_color = def.get("light_col", Color(0.85, 0.92, 1.0))
			l.light_energy = float(def.get("light_e", 3.2))
			l.omni_range = cell * 3.5
			pz += l_step
	for pz in [min_z, max_z]:
		var px := min_x + l_step
		while px < max_x:
			walk_pts.append(Vector3(px, 1.0, pz))
			var l := _make_light(Vector3(px, wall_h - 0.3, pz), false)
			l.light_color = def.get("light_col", Color(0.85, 0.92, 1.0))
			l.light_energy = float(def.get("light_e", 3.2))
			l.omni_range = cell * 3.5
			px += l_step
	# 交叉连廊与中心舱灯光
	for pz in [min_z + l_step, min_z + l_step * 2.0, max_z - l_step * 2.0, max_z - l_step]:
		var l_conn := _make_light(Vector3(center.x, wall_h - 0.3, pz), false)
		l_conn.light_color = def.get("light_col", Color(0.85, 0.92, 1.0))
		l_conn.light_energy = float(def.get("light_e", 3.0))
		l_conn.omni_range = cell * 3.0
	var l_ctr := _make_light(Vector3(center.x, wall_h - 0.3, center.z), false)
	l_ctr.light_color = def.get("light_col", Color(0.85, 0.92, 1.0))
	l_ctr.light_energy = float(def.get("light_e", 3.6))
	l_ctr.omni_range = hub_r * 1.5
	walk_pts.append(Vector3(center.x, 1.0, center.z))

	var step_w := cell * 2.0
	var wx := min_x
	while wx <= max_x:
		walk_pts.append(Vector3(wx, 1.0, min_z))
		wx += step_w

	spawn_cell = Vector3(center.x, 0, min_z + 1.8)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)


func _gen_snack() -> void:
	_init_grid_open()
	var tw := W * cell
	var th := H * cell
	var center := Vector3(tw * 0.5, 0, th * 0.5)

	var fb := _b("floor")
	var cb := _b("ceil")
	var wb := _b("wall")

	# 1. 地面与吊顶
	fb.box(Vector3(-1, -0.6, -1), Vector3(tw + 1, 0, th + 1), 4 | 8)
	cb.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.6, th + 1), 8 | 4)

	# 外周大墙
	wb.box(Vector3(-0.3, 0, -0.3), Vector3(tw + 0.3, wall_h, 0.0), 63)
	wb.box(Vector3(-0.3, 0, th), Vector3(tw + 0.3, wall_h, th + 0.3), 63)
	wb.box(Vector3(-0.3, 0, -0.3), Vector3(0.0, wall_h, th + 0.3), 63)
	wb.box(Vector3(tw, 0, -0.3), Vector3(tw + 0.3, wall_h, th + 0.3), 63)

	# 2. 档口结构构建：
	# 4个象限各分布 2 个小吃/酒馆档口
	# 现代档口台面材质 + 1600年代酒馆木质材质
	var b_counter := Geom.Builder.new()
	b_counter.mat = Geom.plain_material("stall_counter", Color(0.82, 0.78, 0.70), 0.3, 0.2)
	var b_wood_stall := Geom.Builder.new()
	b_wood_stall.mat = _pbr("wood", 1.5, Color(0.42, 0.28, 0.18))
	var b_navy_chair := Geom.Builder.new()
	b_navy_chair.mat = Geom.plain_material("navy_chair", Color(0.12, 0.20, 0.44), 0.5, 0.1)
	var b_table := Geom.Builder.new()
	b_table.mat = Geom.plain_material("mall_table", Color(0.90, 0.88, 0.82), 0.4, 0.0)

	# 霓虹招牌颜色池
	var neon_colors: Array[Color] = [
		Color(1.0, 0.25, 0.65), # 霓虹粉
		Color(0.20, 0.80, 1.0),  # 霓虹青
		Color(1.0, 0.65, 0.15), # 暖橙
		Color(0.35, 1.0, 0.45), # 苹果绿
	]

	# 规划中央美食广场长廊（宽度约 3 cell = 13.5m）
	var aw_min_x := center.x - cell * 1.5
	var aw_max_x := center.x + cell * 1.5
	var aw_min_z := center.z - cell * 1.5
	var aw_max_z := center.z + cell * 1.5

	# 规划 4 个档口群（左上、右上、左下、右下）
	# 每个群落包含一间快餐档口与一间1600年代酒馆风格档口
	var quad_bounds := [
		Rect2(cell * 1.0, cell * 1.0, aw_min_x - cell * 1.5, aw_min_z - cell * 1.5),
		Rect2(aw_max_x + cell * 0.5, cell * 1.0, tw - aw_max_x - cell * 1.5, aw_min_z - cell * 1.5),
		Rect2(cell * 1.0, aw_max_z + cell * 0.5, aw_min_x - cell * 1.5, th - aw_max_z - cell * 1.5),
		Rect2(aw_max_x + cell * 0.5, aw_max_z + cell * 0.5, tw - aw_max_x - cell * 1.5, th - aw_max_z - cell * 1.5),
	]

	var stall_idx := 0
	for q in quad_bounds:
		var q_min_x: float = q.position.x
		var q_min_z: float = q.position.y
		var q_w: float = q.size.x
		var q_h: float = q.size.y
		var is_tavern := (stall_idx % 2 == 1)

		# 隔墙：将象限分成两间串联餐厅（带互通后门）
		var mid_x := q_min_x + q_w * 0.5
		# 象限外周墙
		wb.box(Vector3(q_min_x, 0, q_min_z), Vector3(q_min_x + 0.3, wall_h, q_min_z + q_h), 63)
		# 象限中隔墙（中间留 1.6m 互通门：餐厅出口通向另一个餐厅）
		wb.box(Vector3(mid_x - 0.15, 0, q_min_z), Vector3(mid_x + 0.15, wall_h, q_min_z + q_h * 0.35), 63)
		wb.box(Vector3(mid_x - 0.15, 0, q_min_z + q_h * 0.65), Vector3(mid_x + 0.15, wall_h, q_min_z + q_h), 63)

		# 两个档口前台柜台与招牌
		for sub_i in range(2):
			var s_x0 := q_min_x if sub_i == 0 else mid_x
			var s_x1 := mid_x if sub_i == 0 else q_min_x + q_w
			var front_z := q_min_z + q_h # 朝向美食广场大道
			if q_min_z > center.z:
				front_z = q_min_z # 下半区朝北

			# 柜台（高 1.05m，留 1.2m 出入通道）
			var c_w := (s_x1 - s_x0) * 0.65
			b_counter.box(Vector3(s_x0 + 0.3, 0, front_z - 0.4), Vector3(s_x0 + 0.3 + c_w, 1.05, front_z + 0.2))

			# 档口上方发光霓虹招牌
			var sign_col: Color = neon_colors[stall_idx % neon_colors.size()]
			var sign_mi := MeshInstance3D.new()
			var sign_box := BoxMesh.new()
			sign_box.size = Vector3(c_w, 0.65, 0.25)
			var sign_mat := StandardMaterial3D.new()
			sign_mat.albedo_color = sign_col
			sign_mat.emission_enabled = true
			sign_mat.emission = sign_col
			sign_mat.emission_energy_multiplier = 1.6
			sign_mi.mesh = sign_box
			sign_mi.material_override = sign_mat
			sign_mi.position = Vector3(s_x0 + 0.3 + c_w * 0.5, wall_h - 0.55, front_z)
			add_child(sign_mi)

			# 霓虹招牌柔和点光源
			var sl := OmniLight3D.new()
			sl.light_color = sign_col
			sl.light_energy = 1.4
			sl.omni_range = 5.0
			sl.position = sign_mi.position + Vector3(0, -0.4, 0.4 if front_z < center.z else -0.4)
			add_child(sl)

			# 档口内部行走点
			walk_pts.append(Vector3((s_x0 + s_x1) * 0.5, 1.0, (q_min_z + q_min_z + q_h) * 0.5))

			stall_idx += 1

	# 3. 美食广场中央大道：成排摆满【藏青色餐桌椅】与就餐区
	var tbl_w := 1.8
	var tbl_d := 1.0
	var tbl_h := 0.76

	# 沿中央大道放置餐桌椅组
	for row in range(5):
		var tz := center.z - cell * 3.0 + float(row) * (cell * 1.5)
		for col in [-1, 1]:
			var tx := center.x + float(col) * (cell * 1.1)
			# 餐桌面与桌腿
			b_table.box(Vector3(tx - tbl_w*0.5, tbl_h - 0.05, tz - tbl_d*0.5), Vector3(tx + tbl_w*0.5, tbl_h, tz + tbl_d*0.5))
			b_table.box(Vector3(tx - tbl_w*0.4, 0, tz - 0.05), Vector3(tx - tbl_w*0.4 + 0.1, tbl_h - 0.05, tz + 0.05))
			b_table.box(Vector3(tx + tbl_w*0.4 - 0.1, 0, tz - 0.05), Vector3(tx + tbl_w*0.4, tbl_h - 0.05, tz + 0.05))

			# 两侧【藏青色餐椅】(4把围绕餐桌)
			for side_z in [-1.0, 1.0]:
				for off_x in [-0.55, 0.55]:
					var cx: float = tx + float(off_x)
					var cz: float = tz + float(side_z) * 0.72
					# 椅座 (高 0.45m)
					b_navy_chair.box(Vector3(cx - 0.22, 0.42, cz - 0.22), Vector3(cx + 0.22, 0.47, cz + 0.22))
					# 椅背 (高 0.82m)
					var back_z: float = cz + float(side_z) * 0.20
					b_navy_chair.box(Vector3(cx - 0.22, 0.47, back_z - 0.05), Vector3(cx + 0.22, 0.84, back_z + 0.05))
					# 细椅腿
					b_navy_chair.box(Vector3(cx - 0.20, 0, cz - 0.20), Vector3(cx - 0.16, 0.42, cz - 0.16))
					b_navy_chair.box(Vector3(cx + 0.16, 0, cz + 0.16), Vector3(cx + 0.20, 0.42, cz + 0.20))

	_commit(wb, fb, cb)
	_commit_boxes(b_counter)
	_commit_boxes(b_table)
	_commit_boxes(b_navy_chair)

	# 4. 丰富的小吃店与古代酒馆道具
	var pb := PropBatch.new()
	# 酒馆区加木桶和木箱
	if ModelsDB.has("prop_barrel"):
		pb.add("prop_barrel", Vector3(cell * 2.5, 0, cell * 2.5), 0.0, true)
		pb.add("prop_barrel", Vector3(cell * 2.9, 0, cell * 2.2), 0.5, true)
		pb.add("prop_barrel", Vector3(tw - cell * 2.5, 0, th - cell * 2.5), 0.0, true)
	if ModelsDB.has("prop_crate_wood"):
		pb.add("prop_crate_wood", Vector3(cell * 3.5, 0, cell * 2.5), 0.2, true)
		pb.add("prop_crate_wood", Vector3(tw - cell * 3.5, 0, th - cell * 2.5), 0.7, true)
	if ModelsDB.has("trashcan"):
		pb.add("trashcan", center + Vector3(cell * 2.0, 0, -cell * 2.0), 0.0, true)
		pb.add("trashcan", center + Vector3(-cell * 2.0, 0, cell * 2.0), 0.0, true)
	pb.flush(self)

	# 5. 商场漫射照明与中心通道行走点
	for ix in range(3, W - 3, 3):
		for jz in range(3, H - 3, 3):
			var cp := _cell(ix, jz)
			walk_pts.append(cp + Vector3(0, 1.0, 0))
			var l := _make_light(cp + Vector3(0, wall_h - 0.3, 0), false)
			l.light_color = Color(1.0, 0.95, 0.88)
			l.light_energy = 2.6
			l.omni_range = 8.5

	spawn_cell = center + Vector3(0, 0, cell * 1.5)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)


func _gen_ballpit() -> void:
	_init_grid_open()
	var tw := W * cell
	var th := H * cell
	var center := Vector3(tw * 0.5, 0, th * 0.5)

	var fb := _b("floor")
	var cb := _b("ceil")
	var wb := _b("wall")

	var plat_w := cell * 2.0
	var pit_min_x := plat_w
	var pit_max_x := tw - plat_w
	var pit_min_z := plat_w
	var pit_max_z := th - plat_w

	fb.box(Vector3(-1, 0, -1), Vector3(tw + 1, 1.2, plat_w), 4 | 8)
	fb.box(Vector3(-1, 0, th - plat_w), Vector3(tw + 1, 1.2, th + 1), 4 | 8)
	fb.box(Vector3(-1, 0, -1), Vector3(plat_w, 1.2, th + 1), 4 | 8)
	fb.box(Vector3(tw - plat_w, 0, -1), Vector3(tw + 1, 1.2, th + 1), 4 | 8)
	cb.box(Vector3(-1, wall_h, -1), Vector3(tw + 1, wall_h + 0.6, th + 1), 8 | 4)

	fb.box(Vector3(pit_min_x, -2.0, pit_min_z), Vector3(pit_max_x, -1.2, pit_max_z), 4 | 8)

	wb.box(Vector3(pit_min_x - 0.2, -1.2, pit_min_z - 0.2), Vector3(pit_max_x + 0.2, 1.25, pit_min_z), 63)
	wb.box(Vector3(pit_min_x - 0.2, -1.2, pit_max_z), Vector3(pit_max_x + 0.2, 1.25, pit_max_z + 0.2), 63)
	wb.box(Vector3(pit_min_x - 0.2, -1.2, pit_min_z - 0.2), Vector3(pit_min_x, 1.25, pit_max_z + 0.2), 63)
	wb.box(Vector3(pit_max_x, -1.2, pit_min_z - 0.2), Vector3(pit_max_x + 0.2, 1.25, pit_max_z + 0.2), 63)

	wb.box(Vector3(-0.3, 0, -0.3), Vector3(tw + 0.3, wall_h, 0.0), 63)
	wb.box(Vector3(-0.3, 0, th), Vector3(tw + 0.3, wall_h, th + 0.3), 63)
	wb.box(Vector3(-0.3, 0, -0.3), Vector3(0.0, wall_h, th + 0.3), 63)
	wb.box(Vector3(tw, 0, -0.3), Vector3(tw + 0.3, wall_h, th + 0.3), 63)

	_commit(wb, fb, cb)

	var ball_colors: Array[Color] = [
		Color(0.95, 0.18, 0.18),
		Color(0.20, 0.45, 0.95),
		Color(0.98, 0.85, 0.15),
		Color(0.18, 0.85, 0.35),
		Color(0.95, 0.55, 0.15),
		Color(0.85, 0.25, 0.85),
	]
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var s_mesh := SphereMesh.new()
	s_mesh.radius = 0.26
	s_mesh.height = 0.52
	s_mesh.radial_segments = 10
	s_mesh.rings = 6
	var b_mat := StandardMaterial3D.new()
	b_mat.vertex_color_use_as_albedo = true
	b_mat.roughness = 0.25
	b_mat.metallic = 0.1
	s_mesh.material = b_mat
	mm.mesh = s_mesh

	var num_balls := 960
	mm.instance_count = num_balls
	var span_x := pit_max_x - pit_min_x - 1.0

	for bi in range(num_balls):
		var rx := rng.randf_range(pit_min_x + 0.5, pit_max_x - 0.5)
		var rz := rng.randf_range(pit_min_z + 0.5, pit_max_z - 0.5)
		var dist_to_center := Vector2(rx - center.x, rz - center.z).length()
		var sink_depth := -0.2 - (1.0 - clampf(dist_to_center / (span_x * 0.5), 0.0, 1.0)) * 0.85
		var by := sink_depth + rng.randf_range(-0.15, 0.25)
		var t := Transform3D(Basis(), Vector3(rx, by, rz))
		mm.set_instance_transform(bi, t)
		mm.set_instance_color(bi, ball_colors[rng.randi() % ball_colors.size()])

	mmi.multimesh = mm
	add_child(mmi)

	var b_flesh := Geom.Builder.new()
	var f_mat := StandardMaterial3D.new()
	f_mat.albedo_color = Color(0.35, 0.12, 0.18)
	f_mat.roughness = 0.7
	f_mat.metallic = 0.15
	b_flesh.mat = f_mat

	for ti in range(7):
		var t_pos := center + Vector3(rng.randf_range(-6.0, 6.0), -1.2, rng.randf_range(-6.0, 6.0))
		var stalk_h := rng.randf_range(1.6, 2.8)
		b_flesh.box(t_pos + Vector3(-0.25, 0, -0.25), t_pos + Vector3(0.25, stalk_h, 0.25))
		for ci in range(4):
			var cy := 0.6 + float(ci) * 0.5
			var c_dir := Vector3(cos(float(ci) * 1.5), 0.2, sin(float(ci) * 1.5)) * 0.45
			b_flesh.box(t_pos + Vector3(0, cy, 0), t_pos + Vector3(0, cy, 0) + c_dir + Vector3(0.06, 0.06, 0.06))
	_commit_boxes(b_flesh)

	var pb := PropBatch.new()
	if ModelsDB.has("traffic_cone"):
		pb.add("traffic_cone", Vector3(plat_w * 0.6, 1.2, plat_w * 0.6), 0.0, true)
		pb.add("traffic_cone", Vector3(tw - plat_w * 0.6, 1.2, plat_w * 0.6), 0.0, true)
	if ModelsDB.has("box"):
		pb.add("box", Vector3(tw - plat_w * 0.5, 1.2, th - plat_w * 0.5), 0.3, true)
	pb.flush(self)

	var hazard := Node.new()
	hazard.name = "BallpitHazardTracker"
	var h_script := GDScript.new()
	h_script.source_code = """extends Node
var _timer := 0.0
var _parent: Node3D

func _ready() -> void:
	_parent = get_parent() as Node3D

func _process(delta: float) -> void:
	var p := _parent.get_node_or_null("/root/Player")
	if p == null:
		var pg := get_tree().get_nodes_in_group("player")
	if p == null or not (p is CharacterBody3D):
		return
	var pp: Vector3 = p.global_position
	if pp.y < 0.8:
		p.velocity.x *= 0.88
		p.velocity.z *= 0.88
		_timer += delta
		if _timer > 16.0:
			_timer = randf_range(0.0, 4.0)
			var a: Node = get_node_or_null("/root/Audio")
			if a != null and a.has_method("play_world"):
				a.call("play_world", "impact/soft_1", pp)
			p.velocity.y -= 1.8
"""
	h_script.reload()
	hazard.set_script(h_script)
	add_child(hazard)

	for x in range(2, W - 2, 4):
		walk_pts.append(Vector3(float(x) * cell, 1.8, plat_w * 0.5))
		walk_pts.append(Vector3(float(x) * cell, 1.8, th - plat_w * 0.5))
	for z in range(2, H - 2, 4):
		walk_pts.append(Vector3(plat_w * 0.5, 1.8, float(z) * cell))
		walk_pts.append(Vector3(tw - plat_w * 0.5, 1.8, float(z) * cell))
	walk_pts.append(center + Vector3(0, 0.4, 0))
	walk_pts.append(center + Vector3(4.0, 0.4, 4.0))
	walk_pts.append(center + Vector3(-4.0, 0.4, -4.0))

	for ix in range(2, W - 2, 4):
		for jz in range(2, H - 2, 4):
			var cp := _cell(ix, jz)
			var l := _make_light(cp + Vector3(0, wall_h - 0.4, 0), false)
			l.light_color = def.get("light_col", Color(0.90, 0.82, 1.0))
			l.light_energy = float(def.get("light_e", 3.4))
			l.omni_range = 16.0

	spawn_cell = Vector3(plat_w * 0.7, 1.2, plat_w * 0.7)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)


func _gen_house() -> void:
	_init_grid_open()
	# 约 90 平方米的小屋：9.6m x 9.6m（3x3 格子，每格 3.2m）
	var house_w := 9.6
	var house_d := 9.6
	var origin := Vector3(2.0, 0, 2.0)
	var h_max := origin + Vector3(house_w, 0, house_d)
	var mid_x := origin.x + house_w * 0.5
	var mid_z := origin.z + house_d * 0.5

	var fb := _b("floor")
	var cb := _b("ceil")
	var wb := _b("wall")

	# 地面与天花板
	fb.box(origin + Vector3(-0.5, -0.4, -0.5), h_max + Vector3(0.5, 0, 0.5), 4 | 8)
	cb.box(origin + Vector3(-0.5, wall_h, -0.5), h_max + Vector3(0.5, wall_h + 0.4, 0.5), 8 | 4)

	# 外墙：完全封闭，绝对没有通向外面的实体大门！
	wb.box(origin + Vector3(-0.25, 0, -0.25), Vector3(h_max.x + 0.25, wall_h, origin.z), 63) # 北外墙
	wb.box(Vector3(origin.x - 0.25, 0, h_max.z), Vector3(h_max.x + 0.25, wall_h, h_max.z + 0.25), 63) # 南外墙
	wb.box(origin + Vector3(-0.25, 0, -0.25), Vector3(origin.x, wall_h, h_max.z + 0.25), 63) # 西外墙
	wb.box(Vector3(h_max.x, 0, origin.z - 0.25), Vector3(h_max.x + 0.25, wall_h, h_max.z + 0.25), 63) # 东外墙

	# 室内十字隔墙（划分客厅、卧室、厨房、卫生间）
	# 留出 1.4m 宽的室内拱门通道
	# 东西中隔墙 (Z = mid_z)
	wb.box(Vector3(origin.x, 0, mid_z - 0.12), Vector3(mid_x - 0.7, wall_h, mid_z + 0.12), 63)
	wb.box(Vector3(mid_x + 0.7, 0, mid_z - 0.12), Vector3(h_max.x, wall_h, mid_z + 0.12), 63)
	# 南北中隔墙 (X = mid_x)
	wb.box(Vector3(mid_x - 0.12, 0, origin.z), Vector3(mid_x + 0.12, wall_h, mid_z - 0.7), 63)
	wb.box(Vector3(mid_x - 0.12, 0, mid_z + 0.7), Vector3(mid_x + 0.12, wall_h, h_max.z), 63)

	_commit(wb, fb, cb)

	# 2. 伪造窗户（描绘室外景色的画，发光 coquette 风格画框）
	var b_win_frame := Geom.Builder.new()
	b_win_frame.mat = Geom.plain_material("pink_frame", Color(0.96, 0.78, 0.84), 0.3, 0.1)
	var win_coords: Array[Dictionary] = [
		{"pos": Vector3(origin.x + 2.4, 1.4, origin.z + 0.04), "rot": 0.0},
		{"pos": Vector3(mid_x + 2.4, 1.4, origin.z + 0.04), "rot": 0.0},
		{"pos": Vector3(origin.x + 0.04, 1.4, origin.z + 2.4), "rot": PI * 0.5},
		{"pos": Vector3(origin.x + 0.04, 1.4, mid_z + 2.4), "rot": PI * 0.5},
		{"pos": Vector3(h_max.x - 0.04, 1.4, origin.z + 2.4), "rot": -PI * 0.5},
	]
	for w_info in win_coords:
		var wp: Vector3 = w_info["pos"]
		# 窗框
		b_win_frame.box(wp + Vector3(-0.7, -0.6, -0.04), wp + Vector3(0.7, 0.6, 0.04))
		# 画作发光画布（描绘日光白云与粉系花园的假窗景）
		var canvas_mi := MeshInstance3D.new()
		var pm := QuadMesh.new()
		pm.size = Vector2(1.2, 1.0)
		var c_mat := StandardMaterial3D.new()
		c_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		c_mat.albedo_color = Color(1.0, 0.88, 0.94)
		canvas_mi.mesh = pm
		canvas_mi.material_override = c_mat
		canvas_mi.position = wp + Vector3(0, 0, 0.02)
		canvas_mi.rotation.y = float(w_info["rot"])
		add_child(canvas_mi)

		# 假窗发散出的温馨假日光
		var w_light := OmniLight3D.new()
		w_light.light_color = Color(1.0, 0.94, 0.96)
		w_light.light_energy = 1.2
		w_light.omni_range = 4.0
		w_light.position = wp + Vector3(0, 0, 0.3)
		add_child(w_light)

	_commit_boxes(b_win_frame)

	# 3. 房间家具全套粉色软装
	# (1) 客厅 (西南区): 沙发、茶几、电视
	var pb_house := PropBatch.new()
	var lr_center := Vector3(origin.x + 2.4, 0, mid_z + 2.4)
	if ModelsDB.has("prop_sofa"):
		pb_house.add("prop_sofa", lr_center + Vector3(0, 0, 0.8), 0.0, true)
	if ModelsDB.has("prop_coffee_table"):
		pb_house.add("prop_coffee_table", lr_center, 0.0, true)
	if ModelsDB.has("tv"):
		_spawn_model("tv", lr_center + Vector3(0, 0, -1.5), true, PI)
	elif ModelsDB.has("user_crt"):
		_spawn_model("user_crt", lr_center + Vector3(0, 0, -1.5), true, PI)

	# (2) 卧室 (西北区): 双人床、床头柜、衣柜、梳妆镜
	var br_center := Vector3(origin.x + 2.4, 0, origin.z + 2.4)
	if ModelsDB.has("prop_bed"):
		pb_house.add("prop_bed", br_center + Vector3(0, 0, -0.6), 0.0, true)
	if ModelsDB.has("prop_nightstand"):
		pb_house.add("prop_nightstand", br_center + Vector3(-1.4, 0, -1.2), 0.0, true)
	if ModelsDB.has("prop_mirror"):
		_spawn_model("prop_mirror", Vector3(origin.x + 0.3, 0.9, origin.z + 3.2), false, PI * 0.5)

	# (3) 厨房 (东南区): 餐桌、椅子、餐具
	var kt_center := Vector3(mid_x + 2.4, 0, mid_z + 2.4)
	if ModelsDB.has("prop_table_wood"):
		pb_house.add("prop_table_wood", kt_center, 0.0, true)
	if ModelsDB.has("prop_chair_school"):
		pb_house.add("prop_chair_school", kt_center + Vector3(0, 0, 0.8), 0.0, false)
		pb_house.add("prop_chair_school", kt_center + Vector3(0, 0, -0.8), PI, false)

	# (4) 卫生间 (东北区): 马桶、洗手台
	var ba_center := Vector3(mid_x + 2.4, 0, origin.z + 2.4)
	if ModelsDB.has("prop_toilet"):
		pb_house.add("prop_toilet", ba_center + Vector3(1.2, 0, -1.2), PI, true)
	if ModelsDB.has("prop_sink"):
		pb_house.add("prop_sink", ba_center + Vector3(-1.0, 0, -1.2), 0.0, true)

	pb_house.flush(self)

	# 4. 行走点与室内温馨粉白吊灯
	var room_centers: Array[Vector3] = [lr_center, br_center, kt_center, ba_center]
	for rc in room_centers:
		walk_pts.append(rc + Vector3(0, 1.0, 0))
		var l := _make_light(rc + Vector3(0, wall_h - 0.25, 0), false)
		l.light_color = Color(1.0, 0.94, 0.96)
		l.light_energy = 2.4
		l.omni_range = 6.0

	# 门厅走道行走点
	walk_pts.append(Vector3(mid_x, 1.0, mid_z))
	walk_pts.append(Vector3(mid_x, 1.0, origin.z + 2.4))
	walk_pts.append(Vector3(mid_x, 1.0, mid_z + 2.4))
	walk_pts.append(Vector3(origin.x + 2.4, 1.0, mid_z))
	walk_pts.append(Vector3(mid_x + 2.4, 1.0, mid_z))

	spawn_cell = Vector3(mid_x, 0, mid_z)
	player_spawn = spawn_cell + Vector3(0, 0.2, 0)

# ------------------------------------------------------------------ 水

func _make_water(wh: float) -> void:
	var wmat := StandardMaterial3D.new()
	var calm: bool = def.get("calm", false)
	wmat.albedo_color = Color(0.15, 0.3, 0.35, 0.55) if not calm else Color(0.55, 0.8, 0.85, 0.35)
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.roughness = 0.15
	wmat.metallic = 0.2
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(W * cell + 8, H * cell + 8)
	plane.mesh = pm
	plane.position = Vector3(W * cell / 2.0, wh, H * cell / 2.0)
	plane.material_override = wmat
	add_child(plane)
	set_meta("water_y", wh)

# ------------------------------------------------------------------ 出口 / 基地 / 特殊道具

func _place_exits() -> void:
	for e in def.get("exits", []):
		var kind := str(e.get("kind", ""))
		match kind:
			"door":
				var ok_door := not (str(e.get("to", "")) in ["DOORS", "ANY", "RANDOM"])
				if ok_door:
					for _i in range(int(e.get("count", 1))):
						var p := _random_walk_far(8.0)
						var d := Props.exit_door(str(e.get("style", "metal")), Game.resolve_exit_target(str(def.get("id", "")), e), rng)
						d.position = p
						d.rotation.y = rng.randi() % 4 * PI / 2.0
						add_child(d)
			"stairs":
				var p2 := _random_walk_far(10.0)
				var st := Props.passage("stairs", Game.resolve_exit_target(str(def.get("id", "")), e), {"down": e.get("style", "") == "dark"})
				st.position = p2
				add_child(st)
			"elevator":
				var p3 := _random_walk_far(10.0)
				var ev := Props.passage("elevator", Game.resolve_exit_target(str(def.get("id", "")), e))
				ev.position = p3
				add_child(ev)
			"boiler":
				var p4 := _random_walk_far(12.0)
				var bo := Props.passage("boiler", Game.resolve_exit_target(str(def.get("id", "")), e))
				bo.position = p4
				add_child(bo)
			"water":
				var p5 := _random_walk_far(10.0)
				var we := Props.passage("water", Game.resolve_exit_target(str(def.get("id", "")), e))
				if str(e.get("style", "")) == "door":
					we.position = p5 + Vector3(0, -float(def.get("water_h", 1.0)) + 0.2, 0)
				else:
					we.position = p5 + Vector3(0, float(def.get("water_h", 1.0)) * 0.2, 0)
				add_child(we)
			"gate":
				var p6 := _random_walk_far(14.0)
				var ga := Props.passage("gate", Game.resolve_exit_target(str(def.get("id", "")), e), {"w": 2.6, "h": 2.4})
				ga.position = p6
				add_child(ga)
			"hole":
				var ok_hole := not (str(e.get("to", "")) in ["DOORS", "ANY", "RANDOM"])
				if ok_hole:
					for _i in range(int(e.get("count", 1))):
						var p7 := _random_walk_far(8.0)
						var ho := Props.passage("hole", Game.resolve_exit_target(str(def.get("id", "")), e), {"w": 1.6, "h": 0.4})
						ho.position = Vector3(p7.x, 0.02, p7.z)
						add_child(ho)
			"noclip", "travel", "road":
				pass  # noclip/travel 由系统管

func _place_bases() -> void:
	for rec in base_rooms:
		var b: Dictionary = rec["base"]
		var c: Vector3 = rec["cell"]
		var banner := Props.base_banner(L.t(str(b.get("name_key", ""))))
		banner.position = c + Vector3(0, 2.6, 0)
		add_child(banner)
		# 家具
		for i in range(2):
			var bed := Props.bed()
			bed.position = c + Vector3(-2 + i * 2.2, 0, 1.8)
			add_child(bed)
		var ct := Props.crafting_table()
		ct.position = c + Vector3(1.5, 0, -1.5)
		add_child(ct)
		var os_list := {"meg": "reactos", "bntg": "free95", "tom": "classic", "city": "kolibri"}
		var pc := Props.computer(os_list.get(str(b.get("group", "meg")), "reactos"))
		pc.position = c + Vector3(-1.5, 0, -1.5)
		pc.rotation.y = PI
		add_child(pc)
		if str(b.get("group", "")) == "meg":
			var v := Props.vending()
			v.position = c + Vector3(2.6, 0, 0)
			add_child(v)
		# NPC
		var npc: CharacterBody3D = EntityScene.new()
		# 不是单独的商人种类：普通人类里的一部分会做买卖
		npc.setup("human", def)
		npc.set_trader(str(b.get("trades", "meg")))
		npc.position = c + Vector3(0.5, 0, 0.8)
		add_child(npc)
		entities.append(npc)

func _place_props_special() -> void:
	var id := str(def.get("id", ""))
	_place_furniture(id)
	_place_extinguishers(id)
	_place_manholes_and_sewers(id)
	_place_level_special(str(def.get("special", "")), id)
	if id == "L94":
		is_night = false
		day_timer = 0.0

## ---- 各层特殊装饰 ----

var glitch_cubes: Array = []

func _place_level_special(sp: String, id: String) -> void:
	match sp:
		"l404":
			for _i in range(26):
				var c := Props.glitch_cube(rng)
				c.position = _random_walk_far(6.0) + Vector3(0, rng.randf_range(0.4, 4.5), 0)
				add_child(c)
				glitch_cubes.append(c)
		"l283":
			var c := Props.carousel()
			c.position = _random_walk_far(10.0)
			add_child(c)
			var candy := Props.furniture("table", rng)
			candy.position = _random_walk_far(6.0)
			add_child(candy)
			spawn_pickup("ration", 2, candy.position + Vector3(0, 0.9, 0), {})
		"lend":
			for i in range(3):
				var row := Props.shelf_row(5)
				row.position = _random_walk_far(8.0)
				row.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(row)
			var term := Props.computer("terminal")
			term.position = _random_walk_far(10.0)
			add_child(term)
		"l33":
			var pool := Props.small_pool(Vector2(4.0, 3.0))
			pool.position = _random_walk_far(8.0)
			add_child(pool)
			for _i in range(2):
				var esc := Props.escalator_step(1.6, 7)
				esc.position = _random_walk_far(6.0)
				esc.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(esc)
		"l906":
			# 天鹅座档案：典藏文件柜
			var center_p := _cell(W / 2, H / 2)
			if ModelsDB.has("filing_cabinet"):
				_spawn_model("filing_cabinet", center_p + Vector3(4.0, 0, 0), true, -PI * 0.5)
				_spawn_model("filing_cabinet", center_p + Vector3(-4.0, 0, 0), true, PI * 0.5)
		"l3999":
			# 霓虹步阶与长桌咖啡
			var t2 := Props.furniture("table", rng)
			t2.position = _random_walk_far(6.0)
			add_child(t2)
			spawn_pickup("almond", 1, t2.position + Vector3(0, 0.85, 0), {})
		"l21":
			# 编号之门：走廊两侧带编号门与出口门已在 _gen_fourdors() 中按拓扑完整构建
			pass

## ---- 家具散件：桌 / 椅 / 凳 / 长凳 / 床头柜 / 床 ----

const FURN_PLAN := {
	"L1": [["table", 3], ["bench", 4], ["stool", 2], ["chair", 2]],
	"L2": [["bench", 2]],
	"L3": [["bench", 2], ["stool", 1]],
	"L4": [["desk", 10], ["chair", 10], ["nightstand", 3], ["table", 2]],
	"L5": [{"kind": "table", "n": 3}, {"kind": "chair", "n": 6}, {"kind": "stool", "n": 2}, {"kind": "bed", "n": 4}, {"kind": "desk", "n": 2}, {"kind": "nightstand", "n": 3}],
	"L9": [["bench", 4], ["chair", 2]],
	"L11": [["bench", 12], ["table", 3], ["chair", 4], ["stool", 2]],
	"HUB": [["bench", 4], ["table", 2], ["chair", 3]],
	"L26": [["table", 3], ["chair", 6]],
}

func _place_furniture(id: String) -> void:
	var plan: Array = FURN_PLAN.get(id, [])
	for row in plan:
		var kind2: String
		var n: int
		if row is Dictionary:
			kind2 = str(row.get("kind", "table"))
			n = int(row.get("n", 1))
		else:
			kind2 = str(row[0])
			n = int(row[1])
		for _i in range(n):
			var p := _random_walk_far(6.0)
			p.y = 0.0
			if kind2 == "bed":
				var b := Props.bed()
				b.position = p
				b.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(b)
			else:
				var f := Props.furniture(kind2, rng)
				f.position = p
				f.rotation.y = float(rng.randi() % 4) * PI / 2.0
				add_child(f)

## ---- 墙上挂的灭火器：L1/L2/L3/L4/L11 ----

func _place_extinguishers(id: String) -> void:
	if not (id in ["L1", "L2", "L3", "L4", "L11"]):
		return
	for _i in range(3):
		var p := _random_walk_far(6.0)
		var e: Area3D = Props.ext_mount()
		e.position = Vector3(p.x, 1.4, p.z)
		e.rotation.y = float(rng.randi() % 4) * PI / 2.0
		add_child(e)

## ---- 井盖（L9/L11 街道装饰）与可下的下水道 ----

var sewers: Array = []

func _place_manholes_and_sewers(id: String) -> void:
	if not (id in ["L9", "L11"]):
		return
	for _i in range(5):
		var m := Props.manhole(rng)
		m.position = _random_walk_far(6.0)
		add_child(m)
	for i in range(2):
		var gp := _random_walk_far(9.0)
		var grate := Props.sewer_grate(i)
		grate.position = gp
		add_child(grate)
		var room := _build_sewer_room(Vector3(float(i) * 80.0, -70.0, 0.0))
		sewers.append({"grate": grate, "room": room})

func _build_sewer_room(center: Vector3) -> Dictionary:
	# 小小的管道间：地 / 顶 / 四壁 + 管道 + 昏黄的灯 + 梯子 + 一点补给
	var size := Vector3(6, 3, 10)
	var mat := Geom.make_material("sewerwall", Color(0.3, 0.32, 0.3), "noise", 33)
	_sewer_box(Vector3(size.x, 0.2, size.z), center + Vector3(0, -0.1, 0), mat)
	_sewer_box(Vector3(size.x, 0.2, size.z), center + Vector3(0, size.y, 0), mat)
	_sewer_box(Vector3(0.2, size.y, size.z), center + Vector3(-size.x / 2, size.y / 2, 0), mat)
	_sewer_box(Vector3(0.2, size.y, size.z), center + Vector3(size.x / 2, size.y / 2, 0), mat)
	_sewer_box(Vector3(size.x, size.y, 0.2), center + Vector3(0, size.y / 2, -size.z / 2), mat)
	_sewer_box(Vector3(size.x, size.y, 0.2), center + Vector3(0, size.y / 2, size.z / 2), mat)
	# 沿墙的管道
	var pipe_mat := Geom.plain_material("sewerpipe", Color(0.45, 0.35, 0.25), 0.5)
	for dz in range(-4, 5, 2):
		var c := CylinderMesh.new()
		c.top_radius = 0.14
		c.bottom_radius = 0.14
		c.height = size.x - 0.4
		var mi := MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = pipe_mat
		mi.rotation_degrees = Vector3(0, 0, 90)
		mi.position = center + Vector3(0, size.y - 0.5, float(dz))
		add_child(mi)
	# 尽头一盏小灯
	var l := OmniLight3D.new()
	l.light_color = Color(1, 0.8, 0.55)
	l.light_energy = 1.2
	l.omni_range = 9.0
	l.position = center + Vector3(0, size.y - 0.5, size.z / 2 - 1.2)
	add_child(l)
	# 梯子（靠墙）
	var lad := Props.sewer_ladder()
	lad.position = center + Vector3(0, 0, -size.z / 2 + 0.5)
	add_child(lad)
	# 补给
	spawn_pickup("almond", 1, center + Vector3(1.2, 0.3, 2.0), {})
	if rng.randf() < 0.6:
		spawn_pickup("ration", 1, center + Vector3(-1.0, 0.3, -1.0), {})
	if rng.randf() < 0.4:
		spawn_pickup("plastic", 2, center + Vector3(0.5, 0.3, -2.5), {})
	# 偶尔有东西在下面陪你
	if rng.randf() < 0.5 and Game.difficulty != "peaceful":
		var e2: CharacterBody3D = EntityScene.new()
		e2.setup("deathmoth", def)
		e2.position = center + Vector3(0, 0.6, 1.5)
		add_child(e2)
		entities.append(e2)
	return {"spawn": center + Vector3(0, 0.4, -size.z / 2 + 1.6)}

func _sewer_box(size: Vector3, center: Vector3, mat: Material) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = Geom.LAYER_WORLD
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	b.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	b.position = center
	add_child(b)

func sewer_enter(idx: int) -> void:
	if idx < 0 or idx >= sewers.size():
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	p.global_position = sewers[idx]["room"]["spawn"]
	p.velocity = Vector3.ZERO
	Game.msg(L.t("sewer_down"), Color(0.75, 0.9, 0.6))

func sewer_exit() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	for s in sewers:
		if p.global_position.distance_to(s["room"]["spawn"]) < 14.0:
			var g: Node3D = s["grate"]
			p.global_position = g.global_position + Vector3(0.8, 0.2, 0)
			p.velocity = Vector3.ZERO
			Game.msg(L.t("sewer_up"), Color(0.75, 0.9, 0.6))
			return

## ---- 墙上的记号与便签 ----

func add_wall_mark(pos: Vector3, normal: Vector3, symbol: String, col: Color, kind2: String) -> void:
	var m := Props.wall_mark(symbol, col, kind2)
	_orient_wall_prop(m, pos, normal, 0.012)
	add_child(m)

func add_sticky_note(text: String, pos: Vector3, normal: Vector3) -> void:
	var m := Props.sticky_note_prop(text)
	_orient_wall_prop(m, pos, normal, 0.02)
	add_child(m)

func _orient_wall_prop(m: Node3D, pos: Vector3, normal: Vector3, off: float) -> void:
	m.position = pos + normal * off
	if absf(normal.y) > 0.9:
		m.rotation.x = -PI / 2.0 if normal.y > 0 else PI / 2.0
		m.rotation.z = rng.randf() * 0.24 - 0.12
	else:
		m.rotation.y = atan2(normal.x, normal.z)

## ---- 火焰 / 灭火器 ----

## 道具效果：扭曲莓 / 收音机
func teleport_player_random() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null or walk_pts.is_empty():
		return
	var target: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
	p.global_position = target + Vector3(0, 0.2, 0)
	p.velocity = Vector3.ZERO
	get_tree().call_group("hud", "fade_out", func():
		get_tree().call_group("hud", "fade_in"))

func squirt_water(from: Vector3, fwd: Vector3) -> void:
	# 水枪：无害水花，能把面前的火浇掉
	for i in range(6):
		var puff := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.15, 0.15)
		puff.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.4, 0.65, 1.0, 0.7)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff.material_override = m
		add_child(puff)
		puff.look_at_from_position(from + fwd * (0.4 + i * 0.4) + Vector3(randf_range(-0.1, 0.1), randf_range(-0.2, 0.1), randf_range(-0.1, 0.1)), from + fwd * 30.0, Vector3.UP)
		# MeshInstance3D **没有 modulate 属性**（那是 CanvasItem/Node3D 的），
		# 直接补间 modulate:a 会报 "property does not exist"。改成淡出材质的 alpha。
		var tw := create_tween()
		tw.tween_property(m, "albedo_color:a", 0.0, 0.5)
		tw.tween_callback(puff.queue_free)
	extinguish_fires_in_front(from, fwd, 4.0)

func fire_at(pos: Vector3) -> void:
	var f := Props.fire_patch(rng)
	f.position = Vector3(pos.x, 0.02, pos.z)
	add_child(f)

func extinguish_fires_in_front(from: Vector3, fwd: Vector3, range_d := 3.5) -> bool:
	var put: bool = false
	for node in get_tree().get_nodes_in_group("fires"):
		var to: Vector3 = node.global_position - from
		if to.length() < range_d and fwd.dot(to.normalized()) > 0.45:
			node.extinguish()
			put = true
	return put

func extinguish_stagger(from: Vector3, fwd: Vector3, range_d := 3.5) -> void:
	for e_raw in get_tree().get_nodes_in_group("damageable"):
		var e = e_raw
		var to: Vector3 = e.global_position - from
		if to.length() < range_d and fwd.dot(to.normalized()) > 0.5:
			e._repel(4.0)

func ext_puff(pos: Vector3, fwd: Vector3) -> void:
	for i in range(3):
		var puff := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.5, 0.5)
		puff.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.95, 0.95, 0.95, 0.55)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff.material_override = m
		add_child(puff)
		puff.look_at_from_position(pos + fwd * (0.5 + i * 0.5) + Vector3(randf_range(-0.1, 0.1), randf_range(-0.15, 0.15), 0), pos + fwd * 10.0, Vector3.UP)
		var tw := create_tween()
		tw.tween_property(puff, "scale", Vector3(3.2, 3.2, 3.2), 0.7)
		tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.7)
		tw.tween_callback(puff.queue_free)

func _random_walk_far(min_d := 6.0) -> Vector3:
	if walk_pts.is_empty():
		return spawn_cell
	for i in range(30):
		var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if p.distance_to(spawn_cell) > min_d:
			return p
	return walk_pts[rng.randi() % walk_pts.size()]

# ------------------------------------------------------------------ 运行

func _process(delta: float) -> void:
	# **拼贴副本只提供几何，绝不能跑游戏逻辑。**
	#
	# _setup_infinite() 会造 24 个本层的副本（5×5 拼贴）。它们和本层是同一个脚本，
	# 所以 _process 也会被调用 —— 于是每个副本都跑一遍 _tick_sanity()，
	# 而它用 `get_first_node_in_group("player")` 找玩家，找到的是同一个真人玩家。
	# 结果玩家承受 **25 倍**的理智流失（实测 18.2/秒，5 秒归零），
	# 而单个层本该只有 0.18/秒。闪烁/实体/切出点等 tick 同样被跑了 25 遍。
	if bool(get_meta("is_tile", false)):
		return
	# 无限延伸：玩家跨过一整块时，把拼贴网格重新对位
	_process_infinite()
	_tick_flicker(delta)
	_tick_sanity(delta)
	_tick_water_state()
	_tick_tar_pits(delta)
	_tick_lightsout(delta)
	_tick_hotel_halluc(delta)
	_tick_travel(delta)
	_tick_dnight(delta)
	_tick_horde(delta)
	_tick_hub_hole(delta)
	_tick_projectiles(delta)
	_tick_blackout(delta)
	_tick_warehouse_flicker(delta)
	_tick_ambient_bark(delta)
	_tick_wood_creak(delta)
	var authoritative := (not Net.connected) or Net.is_server
	if authoritative:
		entity_timer -= delta
		loot_timer -= delta
		tear_timer -= delta
		if entity_timer <= 0.0:
			entity_timer = 7.0
			_tick_entities()
		if loot_timer <= 0.0:
			loot_timer = 9.0
			_tick_loot()
		if tear_timer <= 0.0:
			tear_timer = rng.randf_range(6.0, 14.0)
			if noclip_mgr:
				noclip_mgr.tick_spawn()
	if Net.connected and Net.is_server:
		net_timer -= delta
		if net_timer <= 0.0:
			net_timer = 0.12
			_net_broadcast()

## ---- Level 0 停电事件（维基：荧光灯会忽然全灭）----
var blackout := false
var blackout_t := 35.0
var lights_all: Array = []

func _tick_blackout(delta: float) -> void:
	if str(def.get("id", "")) != "L0":
		return
	if Game.difficulty == "peaceful":
		return
	blackout_t -= delta
	if blackout_t > 0.0:
		return
	if not blackout:
		blackout = true
		blackout_t = rng.randf_range(9.0, 16.0)
		for l in lights_all:
			if is_instance_valid(l):
				l.visible = false
		# 黑暗中会有东西趁乱出来
		var p = get_tree().get_first_node_in_group("player")
		if p:
			for _i in range(2):
				var pos := _random_spawn_out_of_sight(p)
				if pos != Vector3.INF:
					var e: CharacterBody3D = EntityScene.new()
					e.setup("smiler", def)
					e.position = pos
					add_child(e)
					entities.append(e)
	else:
		blackout = false
		blackout_t = rng.randf_range(45.0, 90.0)
		for l in lights_all:
			if is_instance_valid(l):
				l.visible = true

## ---- Level 1 仓库工业灯接触不良与频闪断电（40~90秒间隔，持续 0.6~1.5秒）----
var _wh_blackout_timer := 45.0
var _wh_flicker_dur := 0.0
var _wh_flickering := false

func _tick_warehouse_flicker(delta: float) -> void:
	if str(def.get("id", "")) != "L1":
		return
	if _wh_flickering:
		_wh_flicker_dur -= delta
		var dip: float = 0.0 if rng.randf() < 0.45 else rng.randf_range(0.1, 0.4)
		for l in lights_all:
			if is_instance_valid(l) and l is OmniLight3D:
				l.visible = (dip > 0.05)
				l.light_energy = float(def.get("light_e", 3.2)) * dip
		if _wh_flicker_dur <= 0.0:
			_wh_flickering = false
			_wh_blackout_timer = rng.randf_range(40.0, 90.0)
			for l in lights_all:
				if is_instance_valid(l) and l is OmniLight3D:
					l.visible = true
					l.light_energy = float(def.get("light_e", 3.2))
	else:
		_wh_blackout_timer -= delta
		if _wh_blackout_timer <= 0.0:
			_wh_flickering = true
			_wh_flicker_dur = rng.randf_range(0.6, 1.5)

## ---- 环境的远处声响（氛围；Wiki 各层都有这种描写）----
var amb_bark_t := 12.0
const BARKS := {
	"L2": ["amb_drag", "amb_scream", "amb_thump"],
	"L3": ["amb_thump", "amb_drag"],
	"L5": ["amb_drag", "amb_cry"],
	"L6": ["amb_scream", "amb_cry"],
	"L7": ["amb_cry"],
	"L8": ["amb_thump", "amb_drag"],
	"L9": ["amb_phone"],
	"L11": ["amb_phone", "amb_thump"],
	"L93": ["amb_cry", "amb_drag"],
	"L666": ["amb_scream", "amb_thump"],
	"L404": ["amb_cry", "amb_thump"],
	"L601": ["amb_drag"],
}

func _tick_ambient_bark(delta: float) -> void:
	var lines: Array = BARKS.get(str(def.get("id", "")), [])
	if lines.is_empty():
		return
	amb_bark_t -= delta
	if amb_bark_t > 0.0:
		return
	amb_bark_t = rng.randf_range(22.0, 55.0)
	Game.msg(L.t(lines[rng.randi() % lines.size()]), Color(0.55, 0.55, 0.6))

func _tick_flicker(_delta: float) -> void:
	var t: float = Time.get_ticks_msec() / 1000.0
	var fk := float(def.get("flicker", 0.0))
	var id := str(def.get("id", ""))
	for f in flickers:
		var l: OmniLight3D = f["l"]
		var n := sin(t * 13.0 + f["seed"]) * 0.5 + sin(t * 61.0 + f["seed"] * 2.0) * 0.5
		var dip := 1.0
		if fk > 0.0 and randf() < fk * 0.012:
			dip = 0.25
		l.light_energy = f["base"] * (0.82 + 0.28 * n * (0.4 + fk)) * dip
	# Level 3 紫化
	if def.get("purple", false):
		var ph := sin(t * 0.2) * 0.5 + 0.5
		env.ambient_light_color = def.get("fog", Color(0.15, 0.15, 0.2)).lerp(Color(0.45, 0.3, 0.6), ph * 0.55)

var _sanity_cd := 0.0
func _tick_sanity(delta: float) -> void:
	_sanity_cd -= delta
	if _sanity_cd > 0.0:
		return
	_sanity_cd = 0.5
	var p = get_tree().get_first_node_in_group("player")
	if p == null or Game.is_creative():
		return
	var drain := float(def.get("sanity_drain", 1.0))
	# 黑暗加成：离最近的灯距离
	var mind := 99.0
	for lp in light_pts:
		mind = minf(mind, p.global_position.distance_to(lp))
	var dark_factor := 1.35 if mind > 6.0 else 0.85
	if def.get("no_flash", false):
		dark_factor = 1.5
	# 基地/Hub 恢复
	if drain < 0.0:
		Game.add_stat("sanity", -drain * 0.75)
		return
	Game.add_stat("sanity", -drain * dark_factor * 0.5 * 0.55 * Game.diff_scale_sanity())

func _tick_water_state() -> void:
	if not has_meta("water_y"):
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var wy: float = get_meta("water_y")
	var in_water: bool = p.global_position.y < wy + 0.4
	p.set_meta("in_water", in_water)
	if in_water:
		if def.get("calm", false):
			Game.add_stat("sanity", 1.6 * get_process_delta_time())
		elif str(def.get("id", "")) == "L7":
			Game.add_stat("sanity", -0.5 * get_process_delta_time())

func _create_tar_pit(pos: Vector3, radius: float) -> void:
	var tar_mesh := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(radius * 2.0, radius * 2.0)
	tar_mesh.mesh = pm
	tar_mesh.position = Vector3(pos.x, 0.04, pos.z)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.02, 0.02, 0.02, 1.0)
	mat.roughness = 0.22
	mat.metallic = 0.06
	tar_mesh.material_override = mat
	add_child(tar_mesh)
	_tar_pits.append({"pos": pos, "radius": radius})

func _tick_tar_pits(delta: float) -> void:
	if _tar_pits.is_empty():
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null or not (p is CharacterBody3D):
		return
	var p_pos: Vector3 = p.global_position
	var in_any_tar := false
	for tp in _tar_pits:
		var pos: Vector3 = tp.get("pos", Vector3.ZERO)
		var rad: float = float(tp.get("radius", 2.2))
		if Vector2(p_pos.x - pos.x, p_pos.z - pos.z).length() <= rad and p_pos.y < pos.y + 0.8:
			in_any_tar = true
			break
	if in_any_tar:
		p.velocity.x *= 0.55
		p.velocity.z *= 0.55
		Game.add_stat("hp", -22.0 * delta)
		Game.add_stat("sanity", -4.0 * delta)
		if not _in_tar_notified:
			_in_tar_notified = true
			Game.msg("⚠️ 陷入致命焦油坑！(Hands of Tar) 温度高达 95°C！", Color(1.0, 0.25, 0.15))
	else:
		_in_tar_notified = false

func _tick_lightsout(delta: float) -> void:
	if str(def.get("id", "")) != "L6":
		return
	_l6_halluc_timer += delta
	if _l6_halluc_timer >= _l6_halluc_interval:
		_l6_halluc_timer = 0.0
		_l6_halluc_interval = rng.randf_range(60.0, 120.0)
		var p = get_tree().get_first_node_in_group("player")
		if p:
			var angle := rng.randf() * TAU
			var dist := rng.randf_range(8.0, 15.0)
			var snd_pos: Vector3 = p.global_position + Vector3(cos(angle) * dist, rng.randf_range(-0.3, 1.2), sin(angle) * dist)
			var sound_options := [
				"res://assets/audio/entity/growl_1.ogg",
				"res://assets/audio/entity/growl_2.ogg",
				"res://assets/audio/entity/growl_3.ogg",
				"res://assets/audio/entity/growl_4.ogg",
				"res://assets/audio/amb/low_1.ogg",
				"res://assets/audio/amb/low_2.ogg",
				"res://assets/audio/amb/low_3.ogg",
				"res://assets/audio/world/creak_1.ogg",
				"res://assets/audio/world/creak_2.ogg"
			]
			var snd_path: String = sound_options[rng.randi() % sound_options.size()]
			if ResourceLoader.exists(snd_path):
				var stream = load(snd_path)
				var p3d := AudioStreamPlayer3D.new()
				p3d.stream = stream
				p3d.position = snd_pos
				p3d.max_distance = 35.0
				p3d.bus = &"SFX"
				p3d.volume_db = -4.0
				add_child(p3d)
				p3d.play()
				p3d.finished.connect(func(): p3d.queue_free())

			if rng.randf() < 0.333:
				var msgs: Array[String] = [
					"……黑暗中传来了微弱的窸窣爬行声……",
					"……你听到了沉重而冰冷的呼吸声……",
					"……有什么东西在走廊尽头窃窃私语……",
					"……脚步声停在了你的身后……"
				]
				var msg_en: Array[String] = [
					"...Faint scuttling echoes in the dark...",
					"...You hear cold, heavy breathing nearby...",
					"...Something is whispering at the end of the hall...",
					"...Footsteps stopped right behind you..."
				]
				var m_idx: int = rng.randi() % msgs.size()
				var text: String = msgs[m_idx] if Settings.language == "zh" else msg_en[m_idx]
				Game.msg(text, Color(0.7, 0.75, 0.85, 0.8))

func _tick_hotel_halluc(delta: float) -> void:
	if str(def.get("id", "")) != "L5":
		return
	_l5_halluc_timer += delta
	if _l5_halluc_timer >= _l5_halluc_interval:
		_l5_halluc_timer = 0.0
		_l5_halluc_interval = rng.randf_range(25.0, 70.0)
		var p = get_tree().get_first_node_in_group("player")
		if p != null:
			Game.add_stat("sanity", -2.5)
			get_tree().call_group("ui", "flash", Color(0.92, 0.92, 0.95, 0.32), 0.45)
			var cam = p.get("cam")
			if cam != null:
				var tw := create_tween()
				var tilt := rng.randf_range(-0.035, 0.035)
				tw.tween_property(cam, "rotation:z", tilt, 0.12)
				tw.tween_property(cam, "rotation:z", 0.0, 0.25)
			var halluc_keys: Array[String] = [
				"halluc_whisper", "halluc_touch", "halluc_stare",
				"halluc_gramophone", "halluc_laughter", "halluc_footsteps",
				"halluc_behind", "halluc_eye", "halluc_elevator"
			]
			var hk: String = halluc_keys[rng.randi() % halluc_keys.size()]
			Game.msg(L.t(hk), Color(0.88, 0.80, 0.70, 0.92))
			var audio_cues := [
				"res://assets/audio/amb/low_1.ogg",
				"res://assets/audio/amb/low_2.ogg",
				"res://assets/audio/world/creak_1.ogg",
				"res://assets/audio/glitch/glitch_1.ogg"
			]
			var snd_path: String = audio_cues[rng.randi() % audio_cues.size()]
			if ResourceLoader.exists(snd_path):
				var stream = load(snd_path)
				var ap := AudioStreamPlayer.new()
				ap.stream = stream
				ap.volume_db = -12.0
				ap.bus = &"SFX"
				add_child(ap)
				ap.play()
				ap.finished.connect(func(): ap.queue_free())

func _tick_travel(delta: float) -> void:
	if travel_done or not def.has("travel"):
		return
	var tv: Dictionary = def["travel"]
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if travel_last_pos == Vector3.INF:
		travel_last_pos = p.global_position
	var moved: Vector3 = p.global_position - travel_last_pos
	travel_last_pos = p.global_position
	# 朝主轴方向行进才计数（Level 9 沿牌/Level 10 沿路/Level 6 听浪；有人反着走也算走了）
	var toward: float = absf(moved.dot(main_axis))
	if toward > 0.0001 and not p.crouched:
		travel_progress += toward
	var need := float(tv.get("meters", 200))
	if travel_progress >= need:
		travel_done = true
		get_tree().call_group("game", "request_travel", str(tv.get("to", "")), "travel")
	elif fmod(travel_progress, 40.0) < 0.2:
		get_tree().call_group("ui", "travel_hint", travel_progress / need, str(tv.get("cue", "")))

func _tick_dnight(delta: float) -> void:
	if not def.get("dnight", false):
		return
	day_timer += delta
	var day_len := 240.0
	var night_len := 120.0
	var cycle := day_len + night_len
	var t2 := fmod(day_timer, cycle)
	var night_now := t2 > day_len
	if night_now != is_night:
		is_night = night_now
		set_meta("is_night", is_night)
		# 环境渐变
		var sun := get_node_or_null("SunLight")
		if sun:
			var tw := create_tween()
			tw.tween_property(sun, "light_energy", 0.02 if is_night else 0.9, 6.0)
		var tw2 := create_tween()
		tw2.tween_property(env, "ambient_light_energy", 0.05 if is_night else 0.85, 6.0)
		if is_night:
			Game.msg("🎞 " + ("天黑了。放映开始。" if Settings.language == "zh" else "Night falls. The screening begins."), Color(0.9, 0.7, 0.5))
		else:
			Game.msg("☀ " + ("天亮了。" if Settings.language == "zh" else "Day breaks."), Color(1, 0.95, 0.7))

func _tick_horde(delta: float) -> void:
	if str(def.get("id", "")) != "LEX":
		return
	if Net.connected and not Net.is_server:
		return
	horde_cd -= delta
	if horde_cd > 0.0:
		return
	horde_cd = 5.0
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	# 保持 2 只潮怪在身后
	var hordes := 0
	for e in entities:
		if is_instance_valid(e) and e.kind == "horde":
			hordes += 1
	if hordes >= 2:
		return
	var behind: Vector3 = p.global_position - main_axis * rng.randf_range(14.0, 22.0)
	var e: CharacterBody3D = EntityScene.new()
	e.setup("horde", def)
	e.position = behind
	add_child(e)
	e.set_meta("net_id", Net.entity_net_id(e) if Net.connected else -1)
	entities.append(e)
	_net_spawn_rpc(e, "horde")

func _tick_hub_hole(delta: float) -> void:
	if str(def.get("id", "")) != "HUB":
		return
	hole_cd -= delta
	if hole_cd > 0.0:
		return
	# 地洞存在 25s，之后合拢
	if hub_hole and is_instance_valid(hub_hole):
		Game.msg(L.t("hole_closing"), Color(0.9, 0.8, 0.6))
		hub_hole.queue_free()
		hub_hole = null
		hole_cd = rng.randf_range(40.0, 90.0)
	else:
		var p := _random_walk_far(6.0)
		hub_hole = Props.passage("hole", "L94", {"w": 1.5, "h": 0.4})
		hub_hole.position = Vector3(p.x, 0.02, p.z)
		add_child(hub_hole)
		hole_cd = 25.0
		Game.msg(L.t("interact_hole") + "…", Color(0.8, 0.85, 1.0))

var _projectiles: Array = []
var _creak_timer := 0.0

func _tick_wood_creak(delta: float) -> void:
	var bld: String = str(def.get("builder", ""))
	var lid: String = str(def.get("id", ""))
	var floor_type := _floor_surface_kind()
	if bld != "hotel" and bld != "library" and lid != "L5" and floor_type != "wood":
		return
	_creak_timer -= delta
	if _creak_timer <= 0.0:
		_creak_timer = randf_range(18.0, 42.0)
		var p = get_tree().get_first_node_in_group("player")
		if p != null:
			var offset := Vector3(randf_range(-10.0, 10.0), randf_range(0.0, 2.5), randf_range(-10.0, 10.0))
			var cpos: Vector3 = p.global_position + offset
			var sound := "world/creak_" + str(randi_range(1, 3))
			Audio.play_world(sound, cpos, -18.0, randf_range(0.92, 1.08))

func _tick_projectiles(delta: float) -> void:
	var done := []
	for pr in _projectiles:
		pr["vel"].y -= 9.8 * delta
		pr["node"].position += pr["vel"] * delta
		pr["t"] += delta
		var hit: bool = false
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(pr["node"].position, pr["node"].position + pr["vel"] * delta * 2.0,
			Geom.LAYER_WORLD, [])
		if not space.intersect_ray(q).is_empty():
			hit = true
		if pr["node"].position.y < 0.05 or pr["t"] > 4.0:
			hit = true
		if hit:
			_explode(pr)
			done.append(pr)
	for pr in done:
		if is_instance_valid(pr["node"]):
			pr["node"].queue_free()
		_projectiles.erase(pr)

func throw_projectile(_player_threw: Node3D, id2: String, th: Dictionary, from: Vector3, dir: Vector3) -> void:
	var node := MeshInstance3D.new()
	var q := SphereMesh.new()
	q.radius = 0.09
	node.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = Items.get_def(id2).get("color", Color(0.8, 0.8, 0.7))
	node.material_override = m
	node.position = from + dir * 0.5
	add_child(node)
	_projectiles.append({"node": node, "vel": dir * 12.0 + Vector3(0, 2.5, 0), "t": 0.0,
		"th": th, "id": id2})

func _explode(pr: Dictionary) -> void:
	var pos: Vector3 = pr["node"].global_position
	var th: Dictionary = pr["th"]
	var splash := float(th.get("splash", 2.0))
	var pid: String = str(pr.get("id", ""))
	var pshape: String = str(Items.get_def(pid).get("shape", ""))
	if pshape == "bottle":
		Audio.play_world("impact/glass_1", pos)
	elif pshape == "can" or th.get("bomb", false):
		Audio.play_world("impact/metal_1", pos)
	else:
		Audio.play_world("impact/soft_1", pos)
	# 光闪
	var fl := OmniLight3D.new()
	fl.light_color = Color(1, 0.7, 0.3)
	fl.light_energy = 5.0
	fl.omni_range = splash * 2.5
	fl.position = pos
	add_child(fl)
	var tw := create_tween()
	tw.tween_property(fl, "light_energy", 0.0, 0.5)
	tw.tween_callback(fl.queue_free)
	# 效果
	for e_raw in get_tree().get_nodes_in_group("damageable"):
		var e = e_raw
		if e.global_position.distance_to(pos) < splash + 1.5:
			if th.get("bomb", false):
				e.splash_almond()
				if randf() < float(th.get("kill_chance", 0.45)) and e.def.get("almond_kill", false):
					e.die()
			else:
				e.hurt(float(th.get("entity_damage", 15)))
				e._repel(6.0)
	# 燃烧物落地留下一团火（灭火器可扑）
	if float(th.get("burn", 0.0)) > 0.0:
		fire_at(pos)

func lure_entities(pos: Vector3, r: float) -> void:
	for e in entities:
		if is_instance_valid(e) and e.global_position.distance_to(pos) < r and e.has_method("_wander"):
			e.wander_to = pos
			e.wander_wait = 6.0

# ---------------- 实体 / 战利品 ----------------

func _tick_entities() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if Game.difficulty == "peaceful":
		return
	var cap := 7
	var alive := 0
	var clean := []
	for e in entities:
		if is_instance_valid(e) and not e.dead:
			# 离玩家太远就回收
			if e.global_position.distance_to(p.global_position) > 90.0 and not e.def.get("trader", false):
				e.queue_free()
			else:
				alive += 1
				clean.append(e)
	entities = clean
	if alive >= cap:
		return
	for ed in def.get("entities", []):
		var ch := float(ed.get("chance", 0.0)) * Game.diff_scale_spawn()
		if rng.randf() > ch:
			continue
		# 检查玩家视线：必须在玩家看不到的地方生成
		var pos := _random_spawn_out_of_sight(p)
		if pos == Vector3.INF:
			continue
		var e2: CharacterBody3D = EntityScene.new()
		e2.setup(str(ed.get("kind", "")), def)
		e2.position = pos
		add_child(e2)
		if str(ed.get("kind", "")) == "thing7":
			e2.position.y = -0.8
		if Net.connected:
			e2.set_meta("net_id", Net.entity_net_id(e2))
		entities.append(e2)
		_net_spawn_rpc(e2, str(ed.get("kind", "")))
		break

func _random_spawn_out_of_sight(p: Node3D) -> Vector3:
	for i in range(20):
		var pos: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var d := pos.distance_to(p.global_position)
		if d < 14.0 or d > 48.0:
			continue
		var to: Vector3 = (pos - p.get_camera_pos()).normalized()
		if p.get_camera_forward().dot(to) < 0.6:
			return pos
	return Vector3.INF

func _tick_loot() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null or walk_pts.is_empty():
		return
	var cap := 14
	if walk_pts.size() > 60:
		cap = 26                       # 大层（比如 Level 0）允许更多掉落物同时存在
	var count := 0
	for c in get_children():
		if c.get_class() == "Area3D" and c.has_meta("loot_uid"):
			count += 1
	if count >= cap:
		return
	var loot: Dictionary = def.get("loot", {})
	if loot.is_empty():
		return
	# 权重抽取
	var total := 0.0
	for k in loot.keys():
		total += float(loot[k])
	var roll := rng.randf() * total * 3.0
	if roll > total:
		return
	var pick := ""
	for k in loot.keys():
		roll -= float(loot[k])
		if roll <= 0.0:
			pick = k
			break
	if pick == "":
		return
	var pos: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
	if pos.distance_to(p.global_position) * 1.0 < 6.0:
		return
	var meta := {}
	if pick == "level_key":
		var pool := Levels.all_ids(false)
		meta = {"level": pool[rng.randi() % pool.size()]}
	spawn_pickup(pick, 1, pos, meta)

func spawn_pickup(id2: String, n: int, pos: Vector3, meta := {}) -> void:
	var uid := loot_uid
	loot_uid += 1
	PickupsScript.spawn(self, id2, n, pos, meta)
	# 给新生成的掉落物打上 uid（用于联机同步时定位/移除）
	for c in get_children():
		if c is PickupClass and not c.has_meta("loot_uid"):
			c.set_meta("loot_uid", uid)
	if Net.connected and Net.is_server:
		Net.rpc("_loot_spawn", uid, id2, n, pos, meta)

# ---------------- 联机 ----------------

func _net_spawn_rpc(e, kind2: String) -> void:
	if Net.connected and Net.is_server:
		Net.rpc("_ent_spawn", e.get_meta("net_id", -1), kind2, e.global_position)

func _net_broadcast() -> void:
	var batch := []
	for e in entities:
		if is_instance_valid(e) and not e.dead:
			var nid: int = e.get_meta("net_id", -1)
			if nid >= 0:
				batch.append([nid, e.global_position, e.rotation.y, 0])
	if not batch.is_empty():
		Net.rpc("_ents", batch)

func client_spawn_entity(net_id: int, kind2: String, pos: Vector3) -> void:
	var e: CharacterBody3D = EntityScene.new()
	e.setup(kind2, def)
	e.position = pos
	e.set_meta("net_id", net_id)
	e.set_physics_process(false)  # 客户端镜像不动
	add_child(e)
	Net.entity_net[net_id] = e
	entities.append(e)

func client_spawn_loot(uid: int, id2: String, n: int, pos: Vector3, meta: Dictionary) -> void:
	PickupsScript.spawn(self, id2, n, pos, meta)
	for c in get_children():
		if c is PickupClass and not c.has_meta("loot_uid"):
			c.set_meta("loot_uid", uid)

## 最近的切出点位置（笑魇找暗点、粉笔箭头指引用）
func nearest_tear(pos: Vector3, max_d := 40.0):
	if noclip_mgr and noclip_mgr.has_method("_nearest"):
		return noclip_mgr._nearest(pos, max_d)
	if noclip_mgr and noclip_mgr.get("_tears") != null:
		var best = null
		var bd := max_d
		for t in noclip_mgr._tears:
			var d: float = t.node.global_position.distance_to(pos)
			if d < bd:
				bd = d
				best = t.node
		return best
	return null

func _on_tear_spawned(pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	if Net.is_server:
		var uid := tear_uid
		tear_uid += 1
		Net.rpc("_tear_spawn", uid, pos, normal, target, life)

func client_tear_spawn(uid: int, pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	if noclip_mgr == null:
		return
	noclip_mgr.spawn_tear(pos, normal, target, surface)

func get_spawn() -> Vector3:
	if Game.spawn_point != Vector3.INF:
		return Game.spawn_point
	return player_spawn

func is_safe_here(pos: Vector3) -> bool:
	for sp in safe_pts:
		if pos.distance_to(sp) < 6.0:
			return true
	return false

## 是否在亮处（灯光 7m 内，且本层不是熄灯类层级）
func is_lit(pos: Vector3) -> bool:
	if float(def.get("ambient_light", 0.5)) < 0.05:
		return false
	for lp in light_pts:
		if pos.distance_to(lp) < 7.0:
			return true
	return false

func _time_set(what: String) -> void:
	if not def.get("dnight", false):
		return
	match what:
		"day": day_timer = 0.0
		"night": day_timer = 240.0
