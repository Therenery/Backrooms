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

const LookEnv := preload("res://scripts/world/look_env.gd")
# LOOK2：统一环境/后期管线。全部层级的 WorldEnvironment 配置集中在 look_env.gd。

var def := {}

var rng := RandomNumberGenerator.new()

var grid := []            # [i][j] 是否可走

var W := 0

var H := 0

var cell := 4.0

var wall_h := 2.8

var builder := "maze"

## 几何生成方式：
##   "handmade" — 各层手写生成器（默认，原有全部层级）
##   "tiled"    — 旧无限层：一张 92m 的图拼贴 3×3，走到边界悄悄传回原点
##   "chunk"    — 新无限层：坐标哈希分块，按玩家位置流式生成，真正无限
var gen := "handmade"

## 分块流式管理器（仅 gen == "chunk" 时存在）
var chunk_mgr: Node3D = null

## Level 6 听觉导航（仅 L6 挂载）：脚步混响、贴墙摩擦、海浪声指路、幻觉音。
var l6_audio: Node3D = null

var walk_pts: Array = []

var light_pts: Array = []

## 超过光源上限的灯具位置。只用来生成自发光灯罩，不建 Light3D。
var capped_pts: Array = []

var flickers: Array = []

var safe_pts: Array = []     # Level ! 灯下安全点

var water_cells: Array = []  # 浅水洄区

var _tar_pits: Array = []     # L8 焦油坑（Hands of Tar）

var _in_tar_notified := false

var _l5_halluc_timer := 0.0   # L5 酒店幻觉计时

var _l5_halluc_interval := 35.0

var spawn_cell := Vector3.ZERO

var player_spawn := Vector3.ZERO
## 出生朝向（弧度）。生成器可以指定，比如旅馆让玩家背对大楼梯。
var spawn_yaw := 0.0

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

## 玩家能走到的水平范围（Rect2 的 x/y 对应世界 x/z）。
##
## 默认就是地图矩形 [0,W*cell] x [0,H*cell]。露天层的地面常常铺得比地图大
## （L10 麦田的地面铺到地图外半张图），如果还按地图矩形去夹人、去围隐形墙，
## 玩家就会在看得见的田里撞上一堵空气墙。生成器把自己的真实地面范围写进这里，
## 夹取和边界墙都跟着它走，墙就落在"看得见的地面到此为止"的地方。
var walk_bounds := Rect2()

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

## 生成耗时探针开关。tools/time_levels.gd 会把它打开；正式运行时恒为 false。
var prof := false
var _prof_t := 0

## 拼贴副本专用的占位灯（见 _make_light）。整块只留一个，退出时释放。
var _dummy_light: OmniLight3D = null

## 后处理层读取的分级参数，look_env.make_env() 里填。
var grade := {}

## 荧光灯统一色温。4000K 在 sRGB 下大约是 (1.00, 0.87, 0.72)，
## 比暖白灯冷一点、比日光灯暖一点，不会一边惨白一边发绿。
const FLUOR_COLOR := Color(1.00, 0.87, 0.72)
## 荧光灯管出现在这些生成器里。旅馆/洞穴/城市的灯不是荧光灯，保留各自的色温。
const FLUOR_BUILDERS := ["maze", "office", "corridor", "garage", "pipes", "station",
	"mall", "warehouse", "electric", "library", "bathroom"]
## 单盏灯的能量上限。以前有的层 1.25、有的 5.6，同一种灯管亮度差四倍；
## 收进 1.2~2.2 的窄带，剩下的层次交给曝光和环境光。
const LIGHT_ENERGY_MAX := 2.2
## 真实光源上限。超出的灯只留自发光灯罩，不再当光源算。
const LIGHT_CAP_INDOOR := 64
const LIGHT_CAP_OUTDOOR := 40

func _pm(tag: String) -> void:
	if not prof:
		return
	var now := Time.get_ticks_usec()
	print("[prof] %-14s %7.1f ms" % [tag, float(now - _prof_t) / 1000.0])
	_prof_t = now

func setup(def_in: Dictionary, seed_in: int) -> void:
	_prof_t = Time.get_ticks_usec()
	def = def_in
	add_to_group("level")
	rng.seed = seed_in + hash(str(def.get("id", "")))
	W = int(def.get("size", [20, 20])[0])
	H = int(def.get("size", [20, 20])[1])
	cell = float(def.get("cell", 4.0))
	wall_h = float(def.get("wall_h", 2.8))
	builder = str(def.get("builder", "maze"))
	# 分块无限层：几何全部由 chunk_streamer 逐块生成，本类只保留环境、
	# 灯光管理、切出系统等"每层一份"的东西。
	gen = str(def.get("gen", "tiled" if bool(def.get("infinite", false)) else "handmade"))
	var chunked := gen == "chunk"
	if chunked:
		builder = "chunk"
	# 拼贴副本：只造几何。环境、灯光、道具、出口都由"本体"那份负责，
	# 否则 25 块各来一套灯和道具，性能和内存都受不了，光也会叠到过曝。
	# 用 meta 传标记（不能用 get("_is_tile")：没有这个属性时 get 会直接报错）。
	var tiled := bool(get_meta("is_tile", false))

	# 副本不建环境（25 份 WorldEnvironment 会互相打架、也浪费）
	if not tiled:
		_make_env()
	_pm("env")
	match builder:
		"chunk":
			pass  # 几何交给 chunk_streamer，_ready() 里建
		"maze", "dark":
			_gen_maze()
		"water":
			_gen_water()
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

	_pm("build:" + builder)
	if chunked:
		# 分块层没有固定地图矩形：把硬夹取范围放到极大，
		# 否则 player.gd 的 _guard_bounds() 会把玩家拽回 92m 的旧范围。
		walk_bounds = Rect2(-1.0e7, -1.0e7, 2.0e7, 2.0e7)
	elif walk_bounds.size.x <= 0.0 or walk_bounds.size.y <= 0.0:
		# 生成器没写 walk_bounds 就按地图矩形算
		walk_bounds = Rect2(0.0, 0.0, float(W) * cell, float(H) * cell)
	set_meta("walk_points", walk_pts)
	set_meta("light_points", light_pts)
	set_meta("is_night", false)

	# 水
	if float(def.get("water_h", 0.0)) > 0.0:
		_make_water(float(def.get("water_h", 0.0)))
	_pm("water")

	# 拼贴副本到此为止：只要几何。后面这些都是"每层一份"的东西。
	if tiled:
		# 副本不参与游戏逻辑，也不该被当成当前层
		remove_from_group("level")
		set_meta("walk_points", [])
		# 副本里的灯够多了会过曝，砍掉一半
		player_spawn = spawn_cell + Vector3(0, 0.2, 0)
		return

	# 出入口与基地
	if not chunked:
		_place_exits()
		_pm("exits")
		if base_rooms.is_empty() and not def.get("bases", []).is_empty():
			for b in def.get("bases", []):
				base_rooms.append({"base": b, "cell": _random_walk_far(10.0)})
		_place_bases()
		_pm("bases")
		_place_props_special()
		_pm("props_special")
		_place_real_props()
		_pm("real_props")
		Geom.build_all_details(self, def, rng)
		_pm("details")

	# 切出点系统
	noclip_mgr = Node3D.new()
	noclip_mgr.set_script(NoclipScript)
	noclip_mgr.setup(self, def, rng)
	add_child(noclip_mgr)
	_pm("noclip")

	# Level 268「The Bath Room」：跨层现象——几乎任何层级都可能突然冒出那扇永远够不到的门
	var bath_mgr := Node3D.new()
	bath_mgr.set_script(BathRoomScript)
	bath_mgr.setup(self, def, rng)
	add_child(bath_mgr)
	_pm("bath")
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

	_unify_lights()
	_tune_shadows()

	# 开局补给不能在这里撒：setup() 时层级**还没进场景树**，
	# 而 pickups.gd 的 build() 要用 get_tree().create_timer()，会拿到 null。
	# 所以标记一下，等 _ready()（已进树）再撒。
	_scatter_pending = true

func _exit_tree() -> void:
	# 拼贴副本的"占位灯"不进树、也不归任何父节点管，Node 又不是引用计数对象，
	# 只能自己释放。不释放的话退出时 Godot 会报上千条 RID 泄漏。
	if _dummy_light != null:
		_dummy_light.free()
		_dummy_light = null

func _ready() -> void:
	# L6 没有光，导航全靠声音。听觉系统与几何生成方式无关，
	# 因此放在 chunk 分支之前挂载，截图工具与正常游玩都能用上。
	if str(def.get("id", "")) == "L6" and not bool(get_meta("is_tile", false)):
		_setup_l6_audio()
	if gen == "chunk":
		# 分块无限层：先同步建好出生点周围 3×3，其余按帧预算补。
		# 开局补给、合成台、挂墙道具都在各块生成时处理，这里不再补。
		_setup_chunked()
		return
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

# ---------------- 分块无限（坐标哈希）----------------
#
# 与上面的"拼贴"完全不同：没有固定的 92m 图，也没有边界传送。
# 每一块 33.6m 的几何由 hash(world_seed, cx, cz) 现场算出来，
# 玩家往任意方向走都不会碰到重复的同一张图。
#
# 分块管理器自己挂在层级下，负责：窗口调度、卸载、对象池、
# 灯与行走点的刷新。level 只负责把 tick 转发进去。

const ChunkStreamerScript := preload("res://scripts/world/chunk/chunk_streamer.gd")
const L6AudioScript := preload("res://scripts/world/l6_audio.gd")

## Level 6 的听觉导航节点。必须在层级已入树之后调用：
## 它会在 setup() 里创建 AudioStreamPlayer3D 并立刻 play()。
func _setup_l6_audio() -> void:
	if l6_audio != null:
		return
	l6_audio = Node3D.new()
	l6_audio.name = "L6Audio"
	l6_audio.set_script(L6AudioScript)
	add_child(l6_audio)
	l6_audio.setup(self)

func _setup_chunked() -> void:
	# Game.spawn_point 的默认值是 Vector3.ZERO，get_spawn() 会优先返回它，
	# 结果玩家被丢到原点（分块层的原点在出生房间外面）。分块层的落点
	# 由生成器决定，所以这里把"没设过"的零值清成 INF。
	if Game.spawn_point == Vector3.ZERO:
		Game.spawn_point = Vector3.INF
	chunk_mgr = Node3D.new()
	chunk_mgr.name = "ChunkStreamer"
	chunk_mgr.set_script(ChunkStreamerScript)
	add_child(chunk_mgr)
	chunk_mgr.setup(self, def, int(rng.seed))
	player_spawn = chunk_mgr.spawn_point()
	spawn_yaw = chunk_mgr.spawn_yaw()
	Game.entry_pos = player_spawn
	# 灯由各块建好并登记进 lights_all / flickers。这里不能调 _unify_lights()：
	# 它会按上限 queue_free 掉"多余"的灯，而流式加载随时在增删灯，
	# 被释放的灯仍留在 lights_all 里，闪烁循环会访问已释放对象。
	# 亮度上限、阴影开关都在 chunk_streamer 建灯时一次设好。

# ---------------- 无限延伸（区块拼贴）----------------
#
# 用户反馈：后室该像沙盒游戏那样**无限延伸**，走不到边界。
# 做法：本层只负责"造一块"几何，然后在玩家周围拼贴 (2R+1)^2 块副本，
# 每块都摆在它"应该在"的绝对格坐标上 —— 于是场景看起来无限连续。
#
# 关键实现细节：**本层自己当作第 (0,0) 块，固定在原点不动**，
# 其它块（含一块"本层的副本"用来顶替玩家所在格）作为子节点按相对偏移摆放。
# 这样不用去动父节点的 transform（那会连带影响所有子节点）。

## 拼贴半径。室内用 1（3×3=9 块），露天用 2（5×5=25 块）。
##
## 为什么 3×3 就够：_realign_tiles() 会把玩家限制在原点块的 ±半块之内，
## 所以最远要看到 1.5 块外；(1,1) 那个角块的远端正好是 1.5×√2 ≈ 2.12 块，
## 对角视线刚好接得上。室内有墙有雾，再往外根本看不见。
## 露天层（L93 山、L404 抽象）没有天花板也没有侧墙，地平线上会露出拼贴边界，
## 必须保留 5×5。
##
## 实测：L601 从 25 块降到 9 块后，进场时间 7.7s -> 约 2.7s，节点数 2.3 万 -> 约 8 千。
const TILE_R := 2
const TILE_R_INDOOR := 1

var _tile_r := TILE_R_INDOOR

var _tiles: Array = []

var _tile_w := 0.0

var _tile_h := 0.0

var _tile_last := Vector2i(1 << 30, 1 << 30)

var _tile_names := []

## 建立拼贴：本层保留为 (0,0)，其余 24 块是"只有几何"的副本

func _setup_infinite() -> void:
	_tile_w = W * cell
	_tile_h = H * cell
	# 露天/无天花板层需要更大的拼贴半径，否则地平线会露出边界。
	# 个别层可以自己覆盖（比如视野特别开阔的室内层）。
	var open_sky := bool(def.get("outdoor", false)) or bool(def.get("no_ceil", false))
	_tile_r = int(def.get("tile_r", TILE_R if open_sky else TILE_R_INDOOR))
	# 本层自己的几何照常保留（它就是一块）
	for dx in range(-_tile_r, _tile_r + 1):
		for dz in range(-_tile_r, _tile_r + 1):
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
	# 原点块几何占据 [0.._tile_w, 0.._tile_h]（中心在 0.5*_tile_w, 0.5*_tile_h）。
	# 当玩家走出原点块边界 [0, _tile_w] x [0, _tile_h] 时，把玩家平移回原点块内部；
	# 各拼贴副本固定在 off * (_tile_w, _tile_h) 环绕原点块即可，绝不可跟着漂移（否则会与原点块重叠）！
	var sx := 0.0
	var sz := 0.0
	if pos.x > _tile_w:
		sx = -_tile_w
	elif pos.x < 0.0:
		sx = _tile_w
	if pos.z > _tile_h:
		sz = -_tile_h
	elif pos.z < 0.0:
		sz = _tile_h
	if sx == 0.0 and sz == 0.0:
		return
	p.global_position = pos + Vector3(sx, 0.0, sz)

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
	var r := walk_bounds
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	# 无限层要铺得更大（覆盖整个拼贴范围）
	var pad := 40.0 + (float(_tile_r) * 2.0 * maxf(r.size.x, r.size.y) if not _tiles.is_empty() else 0.0)
	shape.size = Vector3(r.size.x + pad, 0.5, r.size.y + pad)
	cs.shape = shape
	# 放在 -11 米：低于所有设计出来的地下结构（L6/L268 的楼梯下到 -4），
	# 又高于 fall_limit_y(-12)。以前放在 -2.5，楼梯井被这块隐形地板从中间截断，
	# 玩家走到一半就走不下去了。
	cs.position = Vector3(r.position.x + r.size.x * 0.5, -11.0, r.position.y + r.size.y * 0.5)
	body.add_child(cs)
	add_child(body)

## 地图边缘一圈隐形碰撞墙：只有碰撞体，没有网格、贴图、阴影。
## 露天层级（郊区/不夜城/麦田/卡通镇）本来就没有外墙，玩家跑出地图边缘
## 会一路坠进虚空；兜底地板只保证"不会无限下落"，这一圈墙保证"根本出不去"。

func _add_boundary_walls() -> void:
	# 墙放在 walk_bounds 的边上，也就是"看得见的地面到此为止"的那条线。
	# 以前固定写 8 米内缩，麦田的地面铺到地图外半张图，玩家就会在田中央
	# 撞上一堵看不见的墙 —— 这就是玩家报的空气墙。
	var r := walk_bounds
	var wall_hh := 40.0     # 足够高：走不上去，也翻不出去
	var thick := 0.6
	var cx := r.position.x + r.size.x * 0.5
	var cz := r.position.y + r.size.y * 0.5
	var specs := [
		[Vector3(r.position.x, wall_hh * 0.5, cz), Vector3(thick, wall_hh, r.size.y + thick * 2.0)],
		[Vector3(r.end.x, wall_hh * 0.5, cz), Vector3(thick, wall_hh, r.size.y + thick * 2.0)],
		[Vector3(cx, wall_hh * 0.5, r.position.y), Vector3(r.size.x + thick * 2.0, wall_hh, thick)],
		[Vector3(cx, wall_hh * 0.5, r.end.y), Vector3(r.size.x + thick * 2.0, wall_hh, thick)],
	]
	for s in specs:
		var body := Geom.box_body(s[1])
		body.position = s[0]
		add_child(body)

## 在指定位置生成一个实体（/summon 用）

## 用雾色推一个很淡的色偏：先按亮度归一，再往白里拉 85%。
## 结果只带一点冷暖，不会把整层染成单色。
## LOOK2 起真正的实现搬到了 look_env.gd（各层复用），这里保留转发兼容旧调用。
func _fog_tint(fogc: Color) -> Color:
	return LookEnv._fog_tint(fogc)

func _make_env() -> void:
	# LOOK2：环境/后期管线集中在 look_env.gd 的配置表里（各层复用，一处调参）。
	LookEnv.make_env(self)


# ------------------------------------------------------------------ 迷宫类

func _mark_walk(p: Vector3) -> void:
	walk_pts.append(p)

func _cell(i: int, j: int) -> Vector3:
	return Vector3((i + 0.5) * cell, 0, (j + 0.5) * cell)

func _pbr(id: String, tile_meters: float, tint: Color, extra := {}) -> Material:
	rng.randi()
	return Geom.pbr_texture(id, tile_meters, tint, extra)

func _b(role: String) -> Geom.Builder:
	var b := Geom.Builder.new()
	b.use_col = false
	b.vert_hash = 0.0
	b.uv_scale = 1.0
	var id := str(def.get("id", "?"))
	match role:
		"wall":
			var winfo := _wall_material_info()
			var wextra := {}
			if winfo.has("normal_scale"):
				wextra["normal_scale"] = winfo["normal_scale"]
			if bool(winfo.get("tint_raw", false)):
				wextra["tint_raw"] = true
			b.mat = _pbr(winfo["id"], winfo["tile_meters"], winfo["tint"], wextra)
		"floor":
			var finfo := _floor_material_info()
			var fextra := {}
			if finfo.has("normal_scale"):
				fextra["normal_scale"] = finfo["normal_scale"]
			if finfo.has("roughness"):
				fextra["roughness"] = finfo["roughness"]
			b.mat = _pbr(finfo["id"], finfo["tile_meters"], finfo["tint"], fextra)
		"ceil":
			var cinfo := _ceil_material_info()
			var cextra := {}
			if cinfo.has("normal_scale"):
				cextra["normal_scale"] = cinfo["normal_scale"]
			b.mat = _pbr(cinfo["id"], cinfo["tile_meters"], cinfo["tint"], cextra)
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
		"L0":
			# L0 黄墙纸。官网对 Level 0 的描写只有"病态的黄色墙纸 + 发霉地毯"，
			# 没有花纹——原图就是淡黄底 + 一层极细的竖条纹。
			# 之前用的 decrepit_wallpaper 是剥落旧壁纸扫描件，染黄之后竖纹变成
			# 一道道深沟，远看像树皮。这里换回带细竖纹的黄色墙纸，
			# 1.2 米一循环，条纹密度接近原图。
			return {"id": "yellow_wallpaper", "tile_meters": 1.2, "tint": Color(1.00, 0.99, 0.94),
				"normal_scale": 0.8}
		"LEX":
			# 废弃层才用真的破墙纸
			return {"id": "decrepit_wallpaper", "tile_meters": 2.0, "tint": col}
		"L4":
			# L4 办公米白墙
			return {"id": "beige_wall_001", "tile_meters": 2.0, "tint": col}
		"L5":
			# L5 旅馆：上墙桃花心木红壁纸，下墙深胡桃木墙裙（见 chunk_streamer 的 wainscot）。
			# Wikidot 原文：主厅墙面是"桃花心木红 + 金色纹饰"的壁纸，
			# 奶黄是客房的读法，撑不起大堂。
			return {"id": "l0_wallpaper", "tile_meters": 1.15,
				"tint": Color(0.30, 0.075, 0.062), "normal_scale": 0.22,
				"roughness": 0.92}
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
			# L0 潮湿地毯：照片裁的圈绒纹理。贴图里一颗绒圈约 8~12 像素，
			# 2 米一循环时每颗放大到 1.5~2.3 厘米，像一地粗砂砾；
			# 收到 0.8 米一循环（1280 像素/米）后绒圈回到 6~9 毫米，接近真实圈绒。
			# 贴图左右/上下边缘差 0.008，和邻列基线 0.006 差不多，密铺看不出接缝。
			return {"id": "l0_carpet", "tile_meters": 0.8, "tint": Color(1.00, 0.98, 0.90),
				"kind": "carpet_l0", "normal_scale": 1.0}
		"L4":
			# L4 办公地毯（灰蓝调，靠 tint 压成冷灰）
			return {"id": "poly_wool_herringbone", "tile_meters": 2.0, "tint": col, "kind": "carpet_office"}
		"L3":
			# L3 车站办公区/站台人字纹地毯
			return {"id": "poly_wool_herringbone", "tile_meters": 2.0, "tint": col, "kind": "carpet_office"}
		"L5":
			# L5 旅馆地毯：人字纹羊毛，1930 年代酒店的标配铺装。
			# 之前用 l0_carpet（办公短绒）染深酒红，暗处是一块均匀的红，
			# 没有织纹也没有方向感，看起来像刷了漆的水泥。
			return {"id": "poly_wool_herringbone", "tile_meters": 1.6, "tint": Color(0.46, 0.15, 0.13), "kind": "carpet_hotel"}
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
	if id == "L0":
		# 程序化矿棉吸音板（tools/gen_l0_textures.py，固定种子，带霉斑/水渍/磨损）。
		# 贴图本色接近纯白，tint 给一点点黄让它待在荧光灯的光色里；
		# 板缝由 CeilingTGrid 浅灰白细龙骨来画（0.6×0.6m 一格）。
		return {"id": "l0_ceiling", "tile_meters": 2.4, "tint": Color(1.00, 0.98, 0.90)}
	if id == "L0A":
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	if id == "L0B":
		return {"id": "ceiling_interior", "tile_meters": 2.0, "tint": col}
	if id in ["L2", "L6"]:
		# 管道层与熄灯层是混凝土顶板。共享流式器的默认矿棉板太白，
		# 会把工业层照成办公室；这里按层定义里的 col_ceil 压成深灰。
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	if id == "L21":
		# 四门房是规则的灰色矿棉板吊顶。
		return {"id": "ceiling_interior", "tile_meters": 2.4, "tint": col}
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
		# 1930 年代旅馆吊顶：奶白色石膏平顶，梁由分块层按格现搭。
		# 之前借 ceiling_interior（粗糙岩石法线）当吊顶，打出来像洞顶；
		# 换成涂漆墙贴图 + 极低法线，才是室内石膏面的手感。
		return {"id": "beige_wall_001", "tile_meters": 3.0, "tint": col,
			"normal_scale": 0.06, "roughness": 0.90}
	if id in ["L1", "L33", "L810"]:
		return {"id": "concrete_slab_wall_02", "tile_meters": 2.0, "tint": col}
	# 室内矿棉板吊顶。矿棉板本色是灰白，色偏给太黄会像旧报纸。
	return {"id": "ceiling_interior", "tile_meters": 2.4, "tint": Color(0.95, 0.94, 0.89)}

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

# ------------------------------------------------------------------ 门
#
# 用户反馈：整个 Level 0 一扇门都没有，"虽然强调非线性，但也不能没有门"。
# 做法：从"两侧都可走、且本来有墙"的隔墙里挑若干个，把墙切成
# 「左垛 + 右垛 + 门楣」，中间留一个 0.95 x 2.02 的门洞，再放一扇能开的门。
#
# 为什么不直接在墙面上贴一扇假门：那只是贴图，玩家会去推它。
# 也不把门开成 4.2 米宽（= 一整格）：那不是门，那是墙塌了。
const DOOR_W := 0.95
const DOOR_H := 2.02
const DOOR_WALL_HALF := 0.15      # 墙厚的一半（与 _gen_maze 里的 ±0.15 一致）

## _wk() -> {"c": Vector3 门洞中心(地面), "along_z": bool 墙是否沿 Z 走向}
var door_info := {}

## 从现有隔墙里挑 n 面开成门。必须在建墙之前调用，且用 lv.rng 保证
## 拼贴副本用同一个种子生成出**完全相同**的门位置（否则相邻块对不上）。
func _pick_door_walls(n: int) -> void:
	door_info.clear()
	var cands: Array = []
	for i in range(W):
		for j in range(H):
			if not grid[i][j]:
				continue
			for d in [[1, 0], [0, 1]]:
				var ni: int = i + int(d[0])
				var nj: int = j + int(d[1])
				if ni >= W or nj >= H:
					continue
				if not grid[ni][nj]:
					continue
				if not _wall_between(i, j, ni, nj):
					continue
				cands.append([i, j, ni, nj])
	if cands.is_empty():
		return
	var guard := 0
	while door_info.size() < n and guard < n * 60:
		guard += 1
		var c: Array = cands[rng.randi() % cands.size()]
		var key := _wk(c[0], c[1], c[2], c[3])
		if door_info.has(key):
			continue
		var c1 := _cell(int(c[0]), int(c[1]))
		var c2 := _cell(int(c[2]), int(c[3]))
		door_info[key] = {
			"c": Vector3((c1.x + c2.x) * 0.5, 0.0, (c1.z + c2.z) * 0.5),
			"along_z": absf(c1.x - c2.x) > 0.01,
		}

## 如果这面墙要开门，就把「左垛 / 右垛 / 门楣」三段写进 builder 并返回 true。
## 返回 false 表示这是普通墙，交给调用方按原来的整块画。
func _wall_with_door(b: Geom.Builder, i1: int, j1: int, i2: int, j2: int) -> bool:
	var key := _wk(i1, j1, i2, j2)
	if not door_info.has(key):
		return false
	var info: Dictionary = door_info[key]
	var c: Vector3 = info["c"]
	var along_z: bool = info["along_z"]
	var hh := cell * 0.5 + 0.15
	var th := DOOR_WALL_HALF
	var hw := DOOR_W * 0.5
	if along_z:
		b.box(Vector3(c.x - th, 0, c.z - hh), Vector3(c.x + th, wall_h, c.z - hw))
		b.box(Vector3(c.x - th, 0, c.z + hw), Vector3(c.x + th, wall_h, c.z + hh))
		b.box(Vector3(c.x - th, DOOR_H, c.z - hw), Vector3(c.x + th, wall_h, c.z + hw))
	else:
		b.box(Vector3(c.x - hh, 0, c.z - th), Vector3(c.x - hw, wall_h, c.z + th))
		b.box(Vector3(c.x + hw, 0, c.z - th), Vector3(c.x + hh, wall_h, c.z + th))
		b.box(Vector3(c.x - hw, DOOR_H, c.z - th), Vector3(c.x + hw, wall_h, c.z + th))
	return true

## 建门节点。必须等墙的几何 commit 之后再调（门是独立节点，不参与合批）。
func _place_doors() -> void:
	if door_info.is_empty():
		return
	var DoorScript := load("res://scripts/world/door.gd")
	for key in door_info.keys():
		var info: Dictionary = door_info[key]
		var d: Node3D = DoorScript.new()
		# 一部分门初始就是开着的，免得玩家以为全是死路
		d.setup(info["c"], bool(info["along_z"]), rng.randf() < 0.35)
		add_child(d)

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
	# 但**每次 new 一个丢掉的灯**同样有问题：Light3D 在构造函数里就向
	# RenderingServer 申请了 light RID，没人释放的话退出时会刷出
	# "1168 RID allocations ... were leaked at exit"（9 块拼贴 × 约 130 盏）。
	# 所以整块共用一个占位灯，并在 _exit_tree() 里释放。
	if bool(get_meta("is_tile", false)):
		return _placeholder_light()
	# 色温与数量统一放到 _unify_lights() 里做：那一步能看到本层所有灯，
	# 包括生成器直接 new 出来的那些（吊灯、街灯、机柜指示灯）。
	var l := OmniLight3D.new()
	l.light_color = def.get("light_col", Color(1, 0.95, 0.8))
	# 能量在创建时就按层上限收口：闪烁循环会拿创建时的能量当 base
	# 反复覆写（见 level_runtime._tick_flicker），只靠 _unify_lights 压
	# 会出现"闪烁灯比常亮灯亮一倍"的打架。
	var emax := float(def.get("light_e_max", LIGHT_ENERGY_MAX))
	l.light_energy = minf(float(def.get("light_e", 2.0)) * (1.6 if strong_safe else 1.0) \
		* float(def.get("light_mult", 1.0)), emax)
	l.omni_range = cell * (2.2 if not strong_safe else 2.6) * float(def.get("light_range_mult", 1.0))
	# 衰减指数：值越小光扔得越远。L0 用 0.6 的长衰减，让墙面和地毯真的被染黄。
	l.omni_attenuation = float(def.get("light_att", 0.9))
	l.position = pos
	add_child(l)
	light_pts.append(pos)
	lights_all.append(l)
	if strong_safe:
		safe_pts.append(pos)
	# 实体灯具由 DetailBuilder._build_light_fixtures 统一几何批处理合并生成（消除重复 draw call 与节点）
	# LOOK2：闪烁只落在少数灯管上（flicker 概率 × 0.35，L0 约 12%），
	# 幅度收敛到亮度 ±8%（见 level_runtime._tick_flicker）——荧光灯老化是偶尔抖一下，
	# 整层齐闪就成了蹦迪。选中的灯管额外带一块自发光灯罩贴片，闪烁时灯罩跟着暗下去。
	var fk := float(def.get("flicker", 0.0))
	if fk > 0.0 and not bool(get_meta("is_tile", false)) and rng.randf() < clampf(fk, 0.0, 1.0) * 0.35:
		var f := {"l": l, "base": l.light_energy, "seed": rng.randf() * 100.0}
		if not bool(def.get("outdoor", false)):
			# LOOK3：闪烁灯罩贴片。原来是黑底白边的小条，画面里像一条黑胶带；
			# 现在是灯盘漫射罩同款（1.14×0.56 亮面板，自发光 2.6），
			# 盖住两根灯管，闪烁时整个灯盘一起暗下去。
			var fx := MeshInstance3D.new()
			var pm := PlaneMesh.new()
			pm.size = Vector2(1.14, 0.56)
			var fm := StandardMaterial3D.new()
			fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			fm.cull_mode = BaseMaterial3D.CULL_DISABLED
			fm.albedo_color = l.light_color
			fm.emission_enabled = true
			fm.emission = l.light_color
			fm.emission_energy_multiplier = 2.6
			pm.material = fm
			fx.mesh = pm
			fx.material_override = fm
			fx.position = l.position + Vector3(0, -0.045, 0)
			fx.rotation_degrees = Vector3(180, 0, 0)
			fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fx.name = "FlickerDiffuser"
			add_child(fx)
			f["fx"] = fx
		flickers.append(f)
	return l

## 不建真实光源时用的占位灯。整块共用一个，退出时释放（见 _exit_tree）。
## 调用方拿到后会继续改属性（个别地方是 `*= 1.4` 这种），每次复位，免得累积。
func _placeholder_light() -> OmniLight3D:
	if _dummy_light == null:
		_dummy_light = OmniLight3D.new()
	_dummy_light.light_energy = 1.0
	_dummy_light.omni_range = 1.0
	return _dummy_light

## 只给离玩家最近的几盏灯开实时阴影。
## 接触阴影在近处最容易被看见，远处的灯开阴影只是白烧 GPU；
## 一盏全向阴影要渲染六个面，露天层这么干会多出上百万个三角形。
const SHADOW_LIGHT_MAX := 2

## 当前开着阴影的灯。换位置时先关掉上一批，不然走过的灯会一直留着阴影。
var _shadow_on: Array = []

func _tune_shadows() -> void:
	if not Settings.shadows or lights_all.is_empty():
		return
	for l in _shadow_on:
		if is_instance_valid(l):
			l.shadow_enabled = false
	_shadow_on.clear()
	# 露天层的几何量太大，一盏灯的六个阴影面就能把整座城重画一遍。
	# 室内的 2 盏只影响玩家附近，成本可控。
	if bool(def.get("outdoor", false)):
		return
	# 跟着玩家走：原来固定在出生点，走出十几米后脚下就没有接触阴影了。
	var ref := player_spawn
	# setup() 里调用时节点还没入树，get_tree() 是 null，直接跳过玩家跟随。
	var p = get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	if p != null and is_instance_valid(p):
		ref = (p as Node3D).global_position
	var near: Array = []
	for l in lights_all:
		if is_instance_valid(l) and l.visible:
			near.append(l)
	near.sort_custom(func(a, b):
		return a.global_position.distance_to(ref) < b.global_position.distance_to(ref))
	var n := 0
	for l in near:
		if n >= SHADOW_LIGHT_MAX or l.global_position.distance_to(ref) > 14.0:
			break
		l.shadow_enabled = true
		l.shadow_bias = 0.05
		l.shadow_normal_bias = 1.4
		_shadow_on.append(l)
		n += 1

## 每 0.5 秒重新挑一次最近灯。开关阴影本身很便宜，但不能每帧做。
var _shadow_tick := 0.0

func _tick_shadows(delta: float) -> void:
	_shadow_tick -= delta
	if _shadow_tick > 0.0:
		return
	_shadow_tick = 0.5
	_tune_shadows()

## 统一灯光：色温、能量、数量。
##
## 这一步放在所有生成器跑完之后，所以能管到直接 new 出来的灯
## （吊灯、街灯、机柜指示灯都绕过了 _make_light）。
## 数量超限的灯直接 visible = false：灯罩还在，自发光照旧，只是不再当光源算。
func _unify_lights() -> void:
	var all: Array = []
	for n in find_children("*", "OmniLight3D", true, false):
		all.append(n)
	if all.is_empty():
		return

	# 1) 色温：荧光灯管层统一 4000K。彩色灯的层在定义里写了 "lamp": "keep"。
	var fluor := builder in FLUOR_BUILDERS and str(def.get("lamp", "")) != "keep" \
		and not bool(def.get("outdoor", false))
	if fluor:
		for l: OmniLight3D in all:
			l.light_color = FLUOR_COLOR

	# 2) 能量：超过上限的压到上限，弱的保持原样（暗层本来就该暗）
	# LOOK3：上限可用层定义覆盖。L1 车库 8 米柱网、L5 旅馆大堂，
	# 2.2 的统一上限把灯压得太暗，允许它们给到 3.4。
	var emax := float(def.get("light_e_max", LIGHT_ENERGY_MAX))
	for l: OmniLight3D in all:
		if l.light_energy > emax:
			l.light_energy = emax

	# 3) 数量：随机留一批，空间上还是均匀的（按生成顺序砍会在某一侧砍秃）
	var cap := int(def.get("light_cap", LIGHT_CAP_OUTDOOR if bool(def.get("outdoor", false)) else LIGHT_CAP_INDOOR))
	if all.size() <= cap:
		return
	var idx: Array = []
	for i in range(all.size()):
		idx.append(i)
	# 用独立的随机源洗牌：不碰本层的 rng，否则道具/掉落物的随机结果会跟着变，
	# 同一个种子的两层会长得不一样。
	var pick_rng := RandomNumberGenerator.new()
	pick_rng.seed = rng.seed + 7717
	for i in range(idx.size() - 1, 0, -1):
		var j := pick_rng.randi() % (i + 1)
		var t = idx[i]
		idx[i] = idx[j]
		idx[j] = t
	for k in range(cap, idx.size()):
		var l: OmniLight3D = all[idx[k]]
		l.visible = false
		capped_pts.append(l.position)

## 进层后跑一次帧预算自检：等场景稳定 1.5 秒，再统计 90 帧。
## headless 下 RenderingServer 的计数是 0，帧耗时仍有参考价值（没有渲染，数值偏低）。
var _budget_warm := 0.0

var _budget_frames := 0

var _budget_ms := 0.0

var _budget_done := false

func _tick_budget(delta: float) -> void:
	if _budget_done or bool(get_meta("is_tile", false)):
		return
	_budget_warm += delta
	if _budget_warm < 1.5:
		return
	_budget_ms += delta * 1000.0
	_budget_frames += 1
	if _budget_frames < 90:
		return
	_budget_done = true
	var dc := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var tri := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	var avg := _budget_ms / float(_budget_frames)
	var shadowed := 0
	for l in lights_all:
		if is_instance_valid(l) and l.shadow_enabled:
			shadowed += 1
	print("[budget] %s draw_calls=%d tris=%d avg=%.2f ms (%.0f fps) lights=%d shadowed=%d capped=%d meshes=%d" % [
		str(def.get("id", "?")), dc, tri, avg, 1000.0 / maxf(avg, 0.001),
		lights_all.size(), shadowed, capped_pts.size(),
		find_children("*", "MeshInstance3D", true, false).size()])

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
	# LOOK3：墙脚霉斑与水渍竖痕。老壁纸吸潮先从墙脚烂起——
	# 用深暗的破壁纸贴片贴着墙脚走，每隔几面墙一条，高度带随机。
	var grime_b := Geom.Builder.new()
	grime_b.mat = _pbr("decrepit_wallpaper", 1.2, Color(0.46, 0.41, 0.30))
	grime_b.use_col = false
	var streak_b := Geom.Builder.new()
	streak_b.mat = _pbr("decrepit_wallpaper", 1.5, Color(0.62, 0.56, 0.42))
	streak_b.use_col = false
	
	var th := 0.12 # 踢脚线高度
	var ch := 0.08 # 顶角线高度
	var wh := float(def.get("wall_h", 2.8))
	var inf := bool(def.get("infinite", false))
	
	for i in range(W):
		for j in range(H):
			if not grid[i][j]: continue
			var c := _cell(i, j)
			# 墙厚 0.3m，墙面（本格可见面）在 ±cell/2 往内 0.15m 处。
			# 上一轮 trim 写在 c.x±cell/2 平面上，整条踢脚线埋在墙体里没画出来。
			var x_w := c.x - cell/2 + 0.15  # 西墙可见面
			var x_e := c.x + cell/2 - 0.15  # 东墙可见面
			var z_n := c.z - cell/2 + 0.15  # 北墙可见面
			var z_s := c.z + cell/2 - 0.15  # 南墙可见面
			var gh := 0.26 + 0.06 * float((i * 7 + j * 13) % 4)  # 霉斑高度带随机

			if (not inf or i > 0) and _wall_between(i, j, i - 1, j) and not door_info.has(_wk(i, j, i - 1, j)):
				b.box(Vector3(x_w - 0.01, 0, c.z - cell/2), Vector3(x_w + 0.03, th, c.z + cell/2))
				b.box(Vector3(x_w - 0.01, wh - ch, c.z - cell/2), Vector3(x_w + 0.03, wh, c.z + cell/2))
				if j % 4 == 0: outlet_b.box(Vector3(x_w - 0.005, 0.3, c.z - 0.1), Vector3(x_w + 0.025, 0.45, c.z + 0.1))
				if (i + j) % 3 == 0: grime_b.box(Vector3(x_w - 0.005, 0, c.z - 0.55), Vector3(x_w + 0.015, gh, c.z + 0.55))
				if (i * 3 + j) % 11 == 0: streak_b.box(Vector3(x_w - 0.005, 0, c.z - 0.22), Vector3(x_w + 0.012, 1.6, c.z + 0.22))

			if (not inf or i < W - 1) and _wall_between(i, j, i + 1, j) and not door_info.has(_wk(i, j, i + 1, j)):
				b.box(Vector3(x_e - 0.03, 0, c.z - cell/2), Vector3(x_e + 0.01, th, c.z + cell/2))
				b.box(Vector3(x_e - 0.03, wh - ch, c.z - cell/2), Vector3(x_e + 0.01, wh, c.z + cell/2))
				if j % 5 == 0: outlet_b.box(Vector3(x_e - 0.025, 0.3, c.z - 0.1), Vector3(x_e + 0.005, 0.45, c.z + 0.1))
				if (i + j) % 3 == 0: grime_b.box(Vector3(x_e - 0.015, 0, c.z - 0.55), Vector3(x_e + 0.005, gh, c.z + 0.55))
				if (i * 3 + j) % 11 == 0: streak_b.box(Vector3(x_e - 0.012, 0, c.z - 0.22), Vector3(x_e + 0.005, 1.6, c.z + 0.22))

			if (not inf or j > 0) and _wall_between(i, j, i, j - 1) and not door_info.has(_wk(i, j, i, j - 1)):
				b.box(Vector3(c.x - cell/2, 0, z_n - 0.01), Vector3(c.x + cell/2, th, z_n + 0.03))
				b.box(Vector3(c.x - cell/2, wh - ch, z_n - 0.01), Vector3(c.x + cell/2, wh, z_n + 0.03))
				if i % 4 == 0: outlet_b.box(Vector3(c.x - 0.1, 0.3, z_n - 0.005), Vector3(c.x + 0.1, 0.45, z_n + 0.025))
				if (i + j) % 3 == 0: grime_b.box(Vector3(c.x - 0.55, 0, z_n - 0.005), Vector3(c.x + 0.55, gh, z_n + 0.015))
				if (i * 2 + j * 5) % 11 == 0: streak_b.box(Vector3(c.x - 0.22, 0, z_n - 0.005), Vector3(c.x + 0.22, 1.6, z_n + 0.012))

			if (not inf or j < H - 1) and _wall_between(i, j, i, j + 1) and not door_info.has(_wk(i, j, i, j + 1)):
				b.box(Vector3(c.x - cell/2, 0, z_s - 0.03), Vector3(c.x + cell/2, th, z_s + 0.01))
				b.box(Vector3(c.x - cell/2, wh - ch, z_s - 0.03), Vector3(c.x + cell/2, wh, z_s + 0.01))
				if i % 5 == 0: outlet_b.box(Vector3(c.x - 0.1, 0.3, z_s - 0.025), Vector3(c.x + 0.1, 0.45, z_s + 0.005))
				if (i + j) % 3 == 0: grime_b.box(Vector3(c.x - 0.55, 0, z_s - 0.015), Vector3(c.x + 0.55, gh, z_s + 0.005))
				if (i * 2 + j * 5) % 11 == 0: streak_b.box(Vector3(c.x - 0.22, 0, z_s - 0.012), Vector3(c.x + 0.22, 1.6, z_s + 0.005))
				
	if not b.is_empty():
		add_child(b.build(b.mat))
	if not outlet_b.is_empty():
		add_child(outlet_b.build(outlet_b.mat))
	if not grime_b.is_empty():
		add_child(grime_b.build(grime_b.mat))
	if not streak_b.is_empty():
		add_child(streak_b.build(streak_b.mat))

func _server_racks() -> void:
	var bm2 := Geom.plain_material("rack", Color(0.12, 0.13, 0.16), 0.5)
	for n2 in range(26):
		var c: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		var rack := Props.box_mesh(Vector3(0.8, 2.0, 0.6), bm2, Vector3(0, 1.0, 0))
		rack.position = c + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		rack.rotation.y = rng.randi() % 4 * PI / 2.0
		add_child(rack)
		var body := Geom.box_body(Vector3(0.85, 2.0, 0.65))
		# 网格自己抬到了 y=1（中心），碰撞体跟着抬 1 米，正好把整只机柜包住
		body.position = Vector3(0, 1.0, 0)
		rack.add_child(body)
		if rng.randf() < 0.4:
			var led := OmniLight3D.new()
			led.light_color = Color(0.3, 0.8, 1.0)
			led.light_energy = 0.25
			led.omni_range = 1.5
			led.position = Vector3(0, 1.5, 0.4)
			rack.add_child(led)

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
	var r := walk_bounds
	return Vector3(
		clampf(p.x, r.position.x + margin, r.end.x - margin),
		p.y,
		clampf(p.z, r.position.y + margin, r.end.y - margin))

## 关卡的世界包围盒（用于判断"是否掉出去了"）

func world_bounds() -> AABB:
	return AABB(Vector3(0, -2.0, 0), Vector3(W * cell, 40.0, H * cell))

## 这一层的"地板高度"，掉到它下面一段就说明掉出世界了

func fall_limit_y() -> float:
	# L7 的海床在 -26 m，通用 -12 m 会在潜水时把人直接传送回出生点。
	if bool(def.get("swim", false)):
		return -40.0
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

func _find_far_walk_pt(from_pos: Vector3) -> Vector3:
	var best := from_pos
	var max_d := 0.0
	for wp: Vector3 in walk_pts:
		var d := wp.distance_to(from_pos)
		if d > max_d:
			max_d = d
			best = wp
	return best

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

var glitch_cubes: Array = []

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

var sewers: Array = []

func _random_walk_far(min_d := 6.0) -> Vector3:
	if walk_pts.is_empty():
		return spawn_cell
	for i in range(30):
		var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
		if p.distance_to(spawn_cell) > min_d:
			return p
	return walk_pts[rng.randi() % walk_pts.size()]

# ------------------------------------------------------------------ 运行

var blackout := false

var blackout_t := 35.0

var lights_all: Array = []

var _wh_blackout_timer := 45.0

var _wh_flicker_dur := 0.0

var _wh_flickering := false

var _sanity_cd := 0.0

var _projectiles: Array = []

var _creak_timer := 0.0

func get_spawn() -> Vector3:
	# 床位的坐标只在它所在层有效：跨层沿用旧坐标会把玩家刷进墙里/半空
	if Game.spawn_point != Vector3.INF and Game.spawn_level == str(def.get("id", "")):
		return Game.spawn_point
	return player_spawn

## 出生点清障：随机生成的层里，出生格可能正好压着桌子/汽车等带碰撞的道具，
## 玩家一进来就卡进模型里。这里用玩家胶囊做形状查询，被挡住就沿螺旋外扩
## 找一个不重叠的落点。必须在节点入树、物理空间就绪后调用一次。
func ensure_spawn_clear() -> void:
	if Game.spawn_point != Vector3.INF and Game.spawn_level == str(def.get("id", "")):
		return  # 玩家自设重生点不在本层时不适用，本层的默认出生点仍需清障
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.8
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.collision_mask = 0xFFFFFFFF
	params.transform = Transform3D(Basis(), player_spawn + Vector3(0, 0.9, 0))
	if space.intersect_shape(params, 1).is_empty():
		return
	for r in [0.6, 1.2, 1.8, 2.4, 3.0, 3.6]:
		for k in range(12):
			var ang := TAU * float(k) / 12.0
			var cand := player_spawn + Vector3(cos(ang) * r, 0.0, sin(ang) * r)
			params.transform = Transform3D(Basis(), cand + Vector3(0, 0.9, 0))
			var hits := space.intersect_shape(params, 1)
			# 还要确认新落点脚下 3m 内有地面，别把玩家挪到悬空处
			if hits.is_empty():
				var rq := PhysicsRayQueryParameters3D.create(
					cand + Vector3(0, 1.0, 0), cand + Vector3(0, -3.0, 0))
				if not space.intersect_ray(rq).is_empty():
					player_spawn = cand
					Game.entry_pos = player_spawn
					return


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

# ============ 已拆分模块（scripts/world/gen/）的转发入口 ============
# 这些函数只做一层转发，真正的实现按职责放在 gen/ 下的独立脚本里。
const Mod_place := preload("res://scripts/world/gen/level_place.gd")
const Mod_indoor := preload("res://scripts/world/gen/level_indoor.gd")
const Mod_outdoor := preload("res://scripts/world/gen/level_outdoor.gd")
const Mod_weird := preload("res://scripts/world/gen/level_weird.gd")
const LevelL0A := preload("res://scripts/world/gen/levels/l0a_zenith.gd")
const LevelL52 := preload("res://scripts/world/gen/levels/l52_plane.gd")
const LevelL283 := preload("res://scripts/world/gen/levels/l283_playland.gd")
const LevelL33 := preload("res://scripts/world/gen/levels/l33_mall.gd")
const LevelL388 := preload("res://scripts/world/gen/levels/l388_forest.gd")
const LevelL906 := preload("res://scripts/world/gen/levels/l906_archive.gd")
const LevelL37 := preload("res://scripts/world/gen/levels/l37_poolrooms.gd")
const Mod_runtime := preload("res://scripts/world/gen/level_runtime.gd")

func summon_entity(kind: String, pos: Vector3) -> void:
	Mod_place.summon_entity(self, kind, pos)

func _place_spawn_crafting_table() -> void:
	Mod_place._place_spawn_crafting_table(self)

func _place_real_props() -> void:
	Mod_place._place_real_props(self)

func _place_wall_mounted() -> void:
	Mod_place._place_wall_mounted(self)

func _spawn_model(name: String, pos: Vector3, collide := true, yaw := NAN) -> Node3D:
	return Mod_place._spawn_model(self, name, pos, collide, yaw)

func _scatter_initial_loot() -> void:
	Mod_place._scatter_initial_loot(self)

func _scatter_random(n: int, min_dist := 8.0, force_id := "") -> void:
	Mod_place._scatter_random(self, n, min_dist, force_id)

func _roll_loot_id(loot: Dictionary) -> String:
	return Mod_place._roll_loot_id(self, loot)

func _place_exits() -> void:
	Mod_place._place_exits(self)

func _place_bases() -> void:
	Mod_place._place_bases(self)

func _place_props_special() -> void:
	Mod_place._place_props_special(self)

func _place_level_special(sp: String, id: String) -> void:
	Mod_place._place_level_special(self, sp, id)

func _place_furniture(id: String) -> void:
	Mod_place._place_furniture(self, id)

func _place_extinguishers(id: String) -> void:
	Mod_place._place_extinguishers(self, id)

func _place_manholes_and_sewers(id: String) -> void:
	Mod_place._place_manholes_and_sewers(self, id)

func _build_sewer_room(center: Vector3) -> Dictionary:
	return Mod_place._build_sewer_room(self, center)

func _sewer_box(size: Vector3, center: Vector3, mat: Material) -> void:
	Mod_place._sewer_box(self, size, center, mat)

func sewer_enter(idx: int) -> void:
	Mod_place.sewer_enter(self, idx)

func sewer_exit() -> void:
	Mod_place.sewer_exit(self)

func add_wall_mark(pos: Vector3, normal: Vector3, symbol: String, col: Color, kind2: String) -> void:
	Mod_place.add_wall_mark(self, pos, normal, symbol, col, kind2)

func add_sticky_note(text: String, pos: Vector3, normal: Vector3) -> void:
	Mod_place.add_sticky_note(self, text, pos, normal)

func _orient_wall_prop(m: Node3D, pos: Vector3, normal: Vector3, off: float) -> void:
	Mod_place._orient_wall_prop(self, m, pos, normal, off)

func teleport_player_random() -> void:
	Mod_place.teleport_player_random(self)

func squirt_water(from: Vector3, fwd: Vector3) -> void:
	Mod_place.squirt_water(self, from, fwd)

func fire_at(pos: Vector3) -> void:
	Mod_place.fire_at(self, pos)

func extinguish_fires_in_front(from: Vector3, fwd: Vector3, range_d := 3.5) -> bool:
	return Mod_place.extinguish_fires_in_front(self, from, fwd, range_d)

func extinguish_stagger(from: Vector3, fwd: Vector3, range_d := 3.5) -> void:
	Mod_place.extinguish_stagger(self, from, fwd, range_d)

func ext_puff(pos: Vector3, fwd: Vector3) -> void:
	Mod_place.ext_puff(self, pos, fwd)

func throw_projectile(_player_threw: Node3D, id2: String, th: Dictionary, from: Vector3, dir: Vector3, power := 1.0) -> void:
	Mod_place.throw_projectile(self, _player_threw, id2, th, from, dir, power)

func _explode(pr: Dictionary) -> void:
	Mod_place._explode(self, pr)

func lure_entities(pos: Vector3, r: float) -> void:
	Mod_place.lure_entities(self, pos, r)

func _random_spawn_out_of_sight(p: Node3D) -> Vector3:
	return Mod_place._random_spawn_out_of_sight(self, p)

func spawn_pickup(id2: String, n: int, pos: Vector3, meta := {}) -> void:
	Mod_place.spawn_pickup(self, id2, n, pos, meta)

func _net_spawn_rpc(e, kind2: String) -> void:
	Mod_place._net_spawn_rpc(self, e, kind2)

func _net_broadcast() -> void:
	Mod_place._net_broadcast(self)

func client_spawn_entity(net_id: int, kind2: String, pos: Vector3) -> void:
	Mod_place.client_spawn_entity(self, net_id, kind2, pos)

func client_spawn_loot(uid: int, id2: String, n: int, pos: Vector3, meta: Dictionary) -> void:
	Mod_place.client_spawn_loot(self, uid, id2, n, pos, meta)

## 删除一个掉落物。分块层的掉落挂在 ChunkStreamer 的块节点下面，
## 按 level 直接子节点扫会漏掉，所以这里递归整棵子树。
## 同时把 uid 记进分块状态：这块卸载再回来时不会再生成同一份补给。
func remove_loot(uid: int) -> void:
	if chunk_mgr != null and chunk_mgr.has_method("mark_loot_taken"):
		chunk_mgr.mark_loot_taken(uid)
	_remove_loot_recursive(self, uid)

func _remove_loot_recursive(node: Node, uid: int) -> void:
	for c in node.get_children():
		if c.has_meta("loot_uid") and int(c.get_meta("loot_uid")) == uid:
			c.queue_free()
			continue
		_remove_loot_recursive(c, uid)

func nearest_tear(pos: Vector3, max_d := 40.0):
	return Mod_place.nearest_tear(self, pos, max_d)

func _on_tear_spawned(pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	Mod_place._on_tear_spawned(self, pos, normal, target, life, surface)

func client_tear_spawn(uid: int, pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	Mod_place.client_tear_spawn(self, uid, pos, normal, target, life, surface)

func _gen_maze() -> void:
	Mod_indoor._gen_maze(self)

func _office_deco() -> void:
	Mod_indoor._office_deco(self)

func _hotel_deco(corr_z: Array = [], tw := 0.0, th := 0.0) -> void:
	Mod_indoor._hotel_deco(self, corr_z, tw, th)

func _decorate_garage() -> void:
	Mod_indoor._decorate_garage(self)

func _gen_office() -> void:
	Mod_indoor._gen_office(self)

func _gen_pipes() -> void:
	Mod_indoor._gen_pipes(self)

func _kit(part: String, pos: Vector3, rot_y := 0.0, scl := 1.0) -> Node3D:
	return Mod_indoor._kit(self, part, pos, rot_y, scl)

func _hotel_wall(a: Vector3, b: Vector3, h: float, _dir := "", thick := 0.22,
		holes: Array = [], builder_in: Geom.Builder = null) -> void:
	Mod_indoor._hotel_wall(self, a, b, h, _dir, thick, holes, builder_in)

func _wall_mat() -> Material:
	return Mod_indoor._wall_mat(self)

func _hotel_room_furniture(center: Vector3, side: float, num: int, pb = null) -> void:
	Mod_indoor._hotel_room_furniture(self, center, side, num, pb)

func _hotel_room_door(pos: Vector3, side: float, num: int, frame_b: Geom.Builder = null, door_b: Geom.Builder = null) -> void:
	Mod_indoor._hotel_room_door(self, pos, side, num, frame_b, door_b)

func _hotel_lobby(origin: Vector3) -> void:
	Mod_indoor._hotel_lobby(self, origin)

func _hotel_ballroom(origin: Vector3) -> void:
	Mod_indoor._hotel_ballroom(self, origin)

func _hotel_elevator(pos: Vector3, rot_y := 0.0) -> void:
	Mod_indoor._hotel_elevator(self, pos, rot_y)

func _hotel_boiler_room(origin: Vector3) -> void:
	Mod_indoor._hotel_boiler_room(self, origin)

func _hotel_light(pos: Vector3, energy := 1.0) -> void:
	Mod_indoor._hotel_light(self, pos, energy)

func _near_corridor_z(z: float, corr_z: Array, half: float) -> bool:
	return Mod_indoor._near_corridor_z(self, z, corr_z, half)

func _gen_hotel() -> void:
	Mod_indoor._gen_hotel(self)

func _gen_bathroom() -> void:
	Mod_indoor._gen_bathroom(self)

func _build_l6_stairwell(pos: Vector3) -> void:
	Mod_indoor._build_l6_stairwell(self, pos)

func _on_l7_stairs_entered(body: Node3D) -> void:
	Mod_indoor._on_l7_stairs_entered(self, body)

func _build_l6_tripwires() -> void:
	Mod_indoor._build_l6_tripwires(self)

func _on_l6_tripwire_entered(body: Node3D) -> void:
	Mod_indoor._on_l6_tripwire_entered(self, body)

func _gen_library() -> void:
	if str(def.get("id", "")) == "L906":
		LevelL906.build(self)
		return
	Mod_indoor._gen_library(self)

func _gen_playland() -> void:
	LevelL283.build(self)

func _gen_station() -> void:
	Mod_indoor._gen_station(self)

func _gen_parking() -> void:
	if str(def.get("id", "")) == "L33":
		LevelL33.build(self)
		return
	Mod_indoor._gen_parking(self)

func _garage_extras() -> void:
	Mod_indoor._garage_extras(self)

func _decorate_fun() -> void:
	Mod_indoor._decorate_fun(self)

func _gen_mall() -> void:
	Mod_indoor._gen_mall(self)

func _gen_warehouse() -> void:
	Mod_indoor._gen_warehouse(self)

func _gen_electric() -> void:
	Mod_indoor._gen_electric(self)

func _gen_cruise() -> void:
	Mod_indoor._gen_cruise(self)

func _gen_corridor() -> void:
	if str(def.get("id", "")) == "L52":
		LevelL52.build(self)
		return
	Mod_indoor._gen_corridor(self)

func _gen_hub() -> void:
	Mod_indoor._gen_hub(self)

func _gen_house() -> void:
	Mod_indoor._gen_house(self)

func _gen_cave() -> void:
	Mod_outdoor._gen_cave(self)

func _gen_mountain() -> void:
	Mod_outdoor._gen_mountain(self)

func _gen_ocean() -> void:
	Mod_outdoor._gen_ocean(self)

## builder == "water" 的三层走三条完全不同的路：L37 泳池、L7 海洋、其余仍是迷宫。
## 这里必须用独立函数：setup() 的 match 之后还有 walk_bounds、meta、切出点、
## 灯光统一等收尾，在分支里直接 return 会把它们全部跳过。
func _gen_water() -> void:
	if str(def.get("id", "")) == "L37":
		LevelL37.build(self)
		return
	if str(def.get("id", "")) == "L7":
		_gen_ocean()
		return
	_gen_maze()

func _gen_city() -> void:
	Mod_outdoor._gen_city(self)

func _city_wall_material() -> Material:
	return Mod_outdoor._city_wall_material(self)

func _city_calc_height(c: Vector3, tw: float, th: float) -> Array:
	return Mod_outdoor._city_calc_height(self, c, tw, th)

func _city_build_building_at(gx: int, gz: int, ci: int, cj: int, c: Vector3, tw: float, th: float,
	b_wall: Geom.Builder, b_obsidian: Geom.Builder, b_cornice: Geom.Builder,
	b_glass: Geom.Builder, b_win_lit: Geom.Builder,
	b_shop: Geom.Builder, b_shutter: Geom.Builder, b_sign: Geom.Builder,
	city_built_cells: Dictionary, city_shop_rooms: Array) -> void:
	Mod_outdoor._city_build_building_at(self, gx, gz, ci, cj, c, tw, th, b_wall, b_obsidian, b_cornice, b_glass, b_win_lit, b_shop, b_shutter, b_sign, city_built_cells, city_shop_rooms)

func _city_fill_core_zone(road_every: int, tw: float, th: float,
	b_wall: Geom.Builder, b_obsidian: Geom.Builder, b_cornice: Geom.Builder,
	b_glass: Geom.Builder, b_win_lit: Geom.Builder,
	b_shop: Geom.Builder, b_shutter: Geom.Builder, b_sign: Geom.Builder,
	city_built_cells: Dictionary, city_shop_rooms: Array) -> void:
	Mod_outdoor._city_fill_core_zone(self, road_every, tw, th, b_wall, b_obsidian, b_cornice, b_glass, b_win_lit, b_shop, b_shutter, b_sign, city_built_cells, city_shop_rooms)

func _city_build_alleys(road_every: int, _tw: float, _th: float,
	city_built_cells: Dictionary,
	b_alley_green: Geom.Builder, b_alley_grey: Geom.Builder,
	b_alley_brick: Geom.Builder, b_iron: Geom.Builder) -> void:
	Mod_outdoor._city_build_alleys(self, road_every, _tw, _th, city_built_cells, b_alley_green, b_alley_grey, b_alley_brick, b_iron)

func _city_build_shop_interiors(road_every: int, _tw: float, _th: float,
	city_built_cells: Dictionary, city_shop_rooms: Array,
	b_wall: Geom.Builder, b_shelf: Geom.Builder, b_win_lit: Geom.Builder) -> void:
	Mod_outdoor._city_build_shop_interiors(self, road_every, _tw, _th, city_built_cells, city_shop_rooms, b_wall, b_shelf, b_win_lit)

func _city_tick_shop_restock() -> void:
	Mod_outdoor._city_tick_shop_restock(self)

func _city_spawn_shelf_item(pos: Vector3) -> Node:
	return Mod_outdoor._city_spawn_shelf_item(self, pos)

func _city_build_cars(road_every: int, tw: float, th: float,
	b_car_black: Geom.Builder, b_car_blue: Geom.Builder, b_car_grey: Geom.Builder,
	b_car_wheel: Geom.Builder, b_car_headlight: Geom.Builder) -> void:
	Mod_outdoor._city_build_cars(self, road_every, tw, th, b_car_black, b_car_blue, b_car_grey, b_car_wheel, b_car_headlight)

func _city_append_mesh(b: Geom.Builder, prim: PrimitiveMesh, xf: Transform3D) -> void:
	Mod_outdoor._city_append_mesh(self, b, prim, xf)

func _city_build_subway(_tw: float, _th: float, b_sidewalk: Geom.Builder, b_curb: Geom.Builder, b_iron: Geom.Builder) -> void:
	Mod_outdoor._city_build_subway(self, _tw, _th, b_sidewalk, b_curb, b_iron)

func _city_on_subway_entered(body: Node3D, target: String) -> void:
	Mod_outdoor._city_on_subway_entered(self, body, target)

func _suburb_init_builders(b_wall: Geom.Builder, b_pole: Geom.Builder, _b_iron: Geom.Builder) -> Dictionary:
	return Mod_outdoor._suburb_init_builders(self, b_wall, b_pole, _b_iron)

func _suburb_build_house_at(gx: int, gz: int, ci: int, cj: int, c: Vector3,
	b_wall: Geom.Builder, b_cornice: Geom.Builder, b_shutter: Geom.Builder,
	b_sign: Geom.Builder, b_sidewalk: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_build_house_at(self, gx, gz, ci, cj, c, b_wall, b_cornice, b_shutter, b_sign, b_sidewalk, b_pole, b_iron, suburb_state)

func _suburb_build_roof_and_porch(house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	wh: float, roof_h: float, door_cx: float, variant: int, has_porch: bool,
	b_wall: Geom.Builder, b_sidewalk: Geom.Builder, b_pole: Geom.Builder,
	suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_build_roof_and_porch(self, house_xf, x0, x1, z0, z1, wh, roof_h, door_cx, variant, has_porch, b_wall, b_sidewalk, b_pole, suburb_state)

func _suburb_build_windows_and_door(house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	_wh: float, door_cx: float, door_half: float, door_h: float,
	is_open: bool, has_garage: bool,
	b_cornice: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_build_windows_and_door(self, house_xf, x0, x1, z0, z1, _wh, door_cx, door_half, door_h, is_open, has_garage, b_cornice, b_iron, suburb_state)

func _suburb_build_interior(house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	wt: float, wh: float, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_build_interior(self, house_xf, x0, x1, z0, z1, wt, wh, b_iron, suburb_state)

func _suburb_build_garage_and_yard(house_xf: Transform3D, x0: float, x1: float, z0: float, z1: float,
	door_cx: float, has_garage: bool, has_fence: bool, has_mailbox: bool, wall_col: Color,
	b_wall: Geom.Builder, b_cornice: Geom.Builder, b_shutter: Geom.Builder,
	b_sign: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_build_garage_and_yard(self, house_xf, x0, x1, z0, z1, door_cx, has_garage, has_fence, has_mailbox, wall_col, b_wall, b_cornice, b_shutter, b_sign, b_pole, b_iron, suburb_state)

func _suburb_build_environment(road_every: int, tw: float, th: float,
	b_sidewalk: Geom.Builder, b_curb: Geom.Builder, b_pole: Geom.Builder, b_iron: Geom.Builder,
	suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_build_environment(self, road_every, tw, th, b_sidewalk, b_curb, b_pole, b_iron, suburb_state)

func _suburb_build_trees(road_every: int, tw: float, th: float,
	suburb_state: Dictionary) -> Array[Vector3]:
	return Mod_outdoor._suburb_build_trees(self, road_every, tw, th, suburb_state)

func _suburb_build_leaves_and_puddles(road_every: int, tw: float, th: float,
	tree_positions: Array[Vector3],
	suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_build_leaves_and_puddles(self, road_every, tw, th, tree_positions, suburb_state)

func _suburb_commit_builders(suburb_state: Dictionary) -> void:
	Mod_outdoor._suburb_commit_builders(self, suburb_state)

func _suburb_local_box(b: Geom.Builder, house_xf: Transform3D, p0: Vector3, p1: Vector3) -> void:
	Mod_outdoor._suburb_local_box(self, b, house_xf, p0, p1)

func _suburb_append_mesh(b: Geom.Builder, prim: PrimitiveMesh, xf: Transform3D) -> void:
	Mod_outdoor._suburb_append_mesh(self, b, prim, xf)

func _street_light(c: Vector3) -> void:
	Mod_outdoor._street_light(self, c)

func _gen_field() -> void:
	if str(def.get("id", "")) == "L388":
		LevelL388.build(self)
		return
	Mod_outdoor._gen_field(self)

func _crops(tw: float, th: float, road_x_fn: Callable, crop_kind: String, shed_pos: Vector3, silo_pos: Vector3) -> void:
	Mod_outdoor._crops(self, tw, th, road_x_fn, crop_kind, shed_pos, silo_pos)

func _gen_lightsout() -> void:
	Mod_weird._gen_lightsout(self)

func _gen_abstract() -> void:
	Mod_weird._gen_abstract(self)

func _gen_fourdors() -> void:
	Mod_weird._gen_fourdors(self)

func _spawn_globe(pos: Vector3) -> Node3D:
	return Mod_weird._spawn_globe(self, pos)

func _build_metal_letters(b: Geom.Builder, text: String, start_pos: Vector3, h := 1.2, depth := 0.22, stroke := 0.18) -> float:
	return Mod_weird._build_metal_letters(self, b, text, start_pos, h, depth, stroke)

func _gen_zenith() -> void:
	LevelL0A.build(self)

func _gen_snack() -> void:
	Mod_weird._gen_snack(self)

func _gen_ballpit() -> void:
	Mod_weird._gen_ballpit(self)

func _process(delta: float) -> void:
	_tick_budget(delta)
	Mod_runtime._process(self, delta)
	if chunk_mgr != null:
		chunk_mgr.tick(delta)

func _tick_blackout(delta: float) -> void:
	Mod_runtime._tick_blackout(self, delta)

func _tick_warehouse_flicker(delta: float) -> void:
	Mod_runtime._tick_warehouse_flicker(self, delta)

func _tick_flicker(_delta: float) -> void:
	Mod_runtime._tick_flicker(self, _delta)

func _tick_sanity(delta: float) -> void:
	Mod_runtime._tick_sanity(self, delta)

func _tick_water_state() -> void:
	Mod_runtime._tick_water_state(self)

func _create_tar_pit(pos: Vector3, radius: float) -> void:
	Mod_runtime._create_tar_pit(self, pos, radius)

func _tick_tar_pits(delta: float) -> void:
	Mod_runtime._tick_tar_pits(self, delta)

func _tick_hotel_halluc(delta: float) -> void:
	Mod_runtime._tick_hotel_halluc(self, delta)

func _tick_travel(delta: float) -> void:
	Mod_runtime._tick_travel(self, delta)

func _tick_dnight(delta: float) -> void:
	Mod_runtime._tick_dnight(self, delta)

func _tick_horde(delta: float) -> void:
	Mod_runtime._tick_horde(self, delta)

func _tick_hub_hole(delta: float) -> void:
	Mod_runtime._tick_hub_hole(self, delta)

func _tick_wood_creak(delta: float) -> void:
	Mod_runtime._tick_wood_creak(self, delta)

func _tick_projectiles(delta: float) -> void:
	Mod_runtime._tick_projectiles(self, delta)

func _tick_entities() -> void:
	Mod_runtime._tick_entities(self)

func _tick_loot() -> void:
	Mod_runtime._tick_loot(self)
