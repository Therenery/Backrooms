# 放置层：出口、基地、道具、家具、战利品、实体、切出点、下水道与互动、联机同步。
# 由 level.gd 抽出；不持有状态，所有关卡状态通过第一个参数 lv（Level 节点）访问。
# 入口由 level.gd 里同名的转发函数调用。
extends RefCounted

# ---- 与 level.gd 同源的常量 ----
const EntityScene := preload("res://scripts/entities/entity.gd")

const PickupsScript := preload("res://scripts/world/pickups.gd")
# 内部类的类型引用也要走常量（局部变量不能当类型用）

const PickupClass := preload("res://scripts/world/pickup.gd")
# 外部 CC0 模型库（preload，不依赖全局类名注册）

const ModelsDB := preload("res://scripts/world/models.gd")

const PropBatch := preload("res://scripts/world/prop_batch.gd")

const Mirror := preload("res://scripts/world/mirror.gd")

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

static func summon_entity(lv, kind: String, pos: Vector3) -> void:
	if EntityScene.get_def(kind).is_empty():
		return
	var e = EntityScene.new()
	e.setup(kind, lv.def)
	e.position = pos
	lv.add_child(e)

## 在出生点附近放一个合成台（找个离出生点 1.6 米以外的最近可走点）

static func _place_spawn_crafting_table(lv) -> void:
	# 拼贴副本不摆工作台：副本的 player_spawn 是原点，walk_pts 也是副本自己的，
	# 结果每块拼贴都在角落多摆一个，实测 L0 一次生成了 9 个工作台，
	# 其中 8 个卡在墙里或悬在半空。
	if bool(lv.get_meta("is_tile", false)):
		return
	var pos = lv.player_spawn + Vector3(1.4, 0, 0)
	if not lv.walk_pts.is_empty():
		var best: Vector3 = lv.walk_pts[0]
		var bd = 1e9
		for wp: Vector3 in lv.walk_pts:
			var d = wp.distance_to(lv.player_spawn)
			if d > 1.4 and d < bd:
				bd = d
				best = wp
		if bd < 1e9:
			pos = best
	# walk_pts 的 y 不一定是地面高度（有些生成器按眼高记点），工作台必须落地。
	pos.y = 0.0
	var ct = Props.crafting_table()
	ct.position = pos
	lv.add_child(ct)

## 在可走点位上撒一批真实 CC0 模型（垃圾桶、纸箱、警示牌、灭火器……）。
## 没有下载模型时这个函数什么都不做，游戏照常跑。

static func _place_real_props(lv) -> void:
	if lv.walk_pts.is_empty():
		return
	# 每种层型的道具配方：相对权重越大越多
	var recipe: Dictionary = {}
	var id = str(lv.def.get("id", ""))
	var indoor = not (lv.builder == "city" or lv.builder == "suburb" or lv.builder == "field")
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
		if lv.builder == "field" or lv.builder == "cave" or lv.builder == "suburb":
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
		if lv.builder == "city" or lv.builder == "suburb":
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
		if lv.builder == "city" or lv.builder == "suburb" or lv.builder == "field":
			recipe["user_car"] = 0.8

	# 只保留真的有模型的条目
	var usable = {}
	for k in recipe.keys():
		if float(recipe[k]) <= 0.0:
			continue
		if ModelsDB.has(str(k)):
			usable[k] = float(recipe[k])
	if usable.is_empty():
		return
	var total = 0.0
	for k in usable.keys():
		total += float(usable[k])
	# 数量控制在合理范围，小物件已由 MultiMesh 批处理托管
	var n = clampi(int(lv.walk_pts.size() * 0.02), 4, 12)
	# 小杂物不配碰撞（会挡脚），只有大件才给盒碰撞
	var big = {
		"desk": true, "office_desk": true, "shelf": true, "cabinet": true,
		"ladder": true, "barrel": true,
		"user_office": true, "user_parking": true, "user_hotelhall": true,
		"user_house94": true, "user_car": true,
	}
	var pb = PropBatch.new()
	for _i in range(n):
		var pos: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		if pos.distance_to(lv.player_spawn) < 4.0:
			continue
		var roll = lv.rng.randf() * total
		var pick = ""
		for k in usable.keys():
			roll -= float(usable[k])
			if roll <= 0.0:
				pick = str(k)
				break
		if pick == "":
			continue
		pb.add(pick, pos, lv.rng.randf() * TAU, big.has(pick))
	pb.flush(lv)
	_place_wall_mounted(lv)

## 挂墙的东西：挂钟、挂画、壁灯、插座、监控、灭火器。
## 这些不能随便丢在地上——必须贴到一面墙上，朝向背离墙面。
## 注意：必须在层级**已进场景树**之后调用，否则 get_world_3d() 是 null，射线会炸。

static func _place_wall_mounted(lv) -> void:
	if lv.walk_pts.is_empty():
		return
	if not lv.is_inside_tree() or lv.get_world_3d() == null:
		return
	var wall_kit = ["wall_clock", "wall_clock2", "frame", "frame2", "sconce", "camera", "extinguisher"]
	var usable: Array = []
	for k in wall_kit:
		if ModelsDB.has(k):
			usable.append(k)
	if usable.is_empty():
		return
	var n = clampi(int(lv.walk_pts.size() * 0.03), 3, 24)
	var space = PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, Geom.LAYER_WORLD)
	for _i in range(n):
		var base: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		if base.distance_to(lv.player_spawn) < 3.0:
			continue
		# 从格子中心向四个方向找最近的墙
		var dirs = [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
		dirs.shuffle()
		for d: Vector3 in dirs:
			var from = base + Vector3(0, 1.55, 0)
			space.from = from
			space.to = from + d * (lv.cell * 0.75)
			var hit: Dictionary = lv.get_world_3d().direct_space_state.intersect_ray(space)
			if hit.is_empty():
				continue
			var nrm: Vector3 = hit.get("normal", Vector3.ZERO)
			# 贴墙挂着的东西要装在**竖直**墙面上
			if absf(nrm.y) > 0.3:
				continue
			var name: String = str(usable[lv.rng.randi() % usable.size()])
			var info: Dictionary = ModelsDB.spawn(name)
			if info["node"] == null:
				continue
			var holder: Node3D = info["node"]
			var p: Vector3 = (hit["position"] as Vector3) + nrm * 0.04
			holder.position = Vector3(p.x, 1.55, p.z)
			# 让模型的 +Z 朝向房间内（-nrm）
			holder.rotation.y = atan2(-nrm.x, -nrm.z)
			lv.add_child(holder)
			break

## 放一个真实模型（带碰撞），贴地、随机朝向
##
## 用 ModelsDB.spawn_grounded()：模型脚底一定在 y=0，水平中心一定在 pos 上。
## 下载来的 poly.pizza 模型原点很乱（pp_printer 偏了 240 米），
## 交给它归位比在这里手算 AABB 靠谱。
## yaw 传 NAN 表示随机朝向；传具体角度就按那个角度摆。

static func _spawn_model(lv, name: String, pos: Vector3, collide := true, yaw := NAN) -> Node3D:
	# 镜子单独走平面反射节点，不能和别的模型一起批量合并。
	if name == "prop_mirror":
		var m := Mirror.create(name, pos, yaw)
		if m != null:
			lv.add_child(m)
		return m
	var info: Dictionary = ModelsDB.spawn_grounded(name, collide)
	if info["node"] == null:
		return null
	var holder: Node3D = info["node"]
	holder.position = pos
	holder.rotation.y = lv.rng.randf() * TAU if is_nan(yaw) else yaw
	lv.add_child(holder)
	return holder


## 数量由 def 的 "initial_loot" 指定（int 或 {id: 数量} 都行），默认 0。
## 之所以要这个：_tick_loot 是**慢速随机刷**，还有总量上限，
## 玩家在 Level 0 转半天可能一瓶杏仁水都遇不到。

static func _scatter_initial_loot(lv) -> void:
	var spec = lv.def.get("initial_loot", 0)
	if spec is int or spec is float:
		var n = int(spec)
		if n <= 0:
			return
		_scatter_random(lv, n, 0.0)
	elif spec is Dictionary:
		for id in spec.keys():
			_scatter_random(lv, int(spec[id]), 0.0, str(id))

## 在离出生点足够远的可走点上撒 n 份补给。
## min_dist 用来避免一出生脚边就堆一堆（默认 8 米外）。
## 同一次调用里的物资按小堆码放（每堆最多 3 件、半径 0.6 米内）——
## 现实里补给是被人码放在一起的，撒成一大片反而假。

static func _scatter_random(lv, n: int, min_dist := 8.0, force_id := "") -> void:
	if lv.walk_pts.is_empty():
		return
	var loot: Dictionary = lv.def.get("loot", {})
	var left := n
	while left > 0:
		var cnt := mini(3, left)
		left -= cnt
		var tries = 0
		var anchor: Vector3 = Vector3.INF
		while tries < 24:
			tries += 1
			var c: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
			if c.distance_to(lv.player_spawn) < min_dist:
				continue
			anchor = c
			break
		if anchor == Vector3.INF:
			continue
		var id = force_id
		if id == "":
			id = _roll_loot_id(lv, loot)
		if id == "":
			continue
		var meta = {}
		if id == "level_key":
			var pool = Levels.all_ids(false)
			meta = {"level": pool[lv.rng.randi() % pool.size()]}
		for _k in range(cnt):
			var off := Vector3(lv.rng.randf_range(-0.55, 0.55), 0.05,
				lv.rng.randf_range(-0.55, 0.55))
			spawn_pickup(lv, id, 1, anchor + off, meta.duplicate())

## 按 def 的 loot 权重表抽一个物品 id

static func _roll_loot_id(lv, loot: Dictionary) -> String:
	if loot.is_empty():
		return ""
	var total = 0.0
	for k in loot.keys():
		total += float(loot[k])
	if total <= 0.0:
		return ""
	var roll = lv.rng.randf() * total
	for k in loot.keys():
		roll -= float(loot[k])
		if roll <= 0.0:
			return str(k)
	return str(loot.keys()[0])

# ------------------------------------------------------------------ 环境

static func _place_exits(lv) -> void:
	for e in lv.def.get("exits", []):
		if bool(e.get("hidden", false)):
			continue
		var kind = str(e.get("kind", ""))
		match kind:
			"door":
				var ok_door = not (str(e.get("to", "")) in ["DOORS", "ANY", "RANDOM"])
				if ok_door:
					for _i in range(int(e.get("count", 1))):
						var p = lv._random_walk_far(8.0)
						var d = Props.exit_door(str(e.get("style", "metal")), Game.resolve_exit_target(str(lv.def.get("id", "")), e), lv.rng)
						d.position = p
						d.rotation.y = lv.rng.randi() % 4 * PI / 2.0
						lv.add_child(d)
			"stairs":
				var p2 = lv._random_walk_far(10.0)
				var st = Props.passage("stairs", Game.resolve_exit_target(str(lv.def.get("id", "")), e), {"down": e.get("style", "") == "dark"})
				st.position = p2
				lv.add_child(st)
			"elevator":
				var p3 = lv._random_walk_far(10.0)
				var ev = Props.passage("elevator", Game.resolve_exit_target(str(lv.def.get("id", "")), e))
				ev.position = p3
				lv.add_child(ev)
			"boiler":
				var p4 = lv._random_walk_far(12.0)
				var bo = Props.passage("boiler", Game.resolve_exit_target(str(lv.def.get("id", "")), e))
				bo.position = p4
				lv.add_child(bo)
			"water":
				var p5 = lv._random_walk_far(10.0)
				var we = Props.passage("water", Game.resolve_exit_target(str(lv.def.get("id", "")), e))
				if str(e.get("style", "")) == "door":
					we.position = p5 + Vector3(0, -float(lv.def.get("water_h", 1.0)) + 0.2, 0)
				else:
					we.position = p5 + Vector3(0, float(lv.def.get("water_h", 1.0)) * 0.2, 0)
				lv.add_child(we)
			"gate":
				var p6 = lv._random_walk_far(14.0)
				var ga = Props.passage("gate", Game.resolve_exit_target(str(lv.def.get("id", "")), e), {"w": 2.6, "h": 2.4})
				ga.position = p6
				lv.add_child(ga)
			"hole":
				var ok_hole = not (str(e.get("to", "")) in ["DOORS", "ANY", "RANDOM"])
				if ok_hole:
					for _i in range(int(e.get("count", 1))):
						var p7 = lv._random_walk_far(8.0)
						var ho = Props.passage("hole", Game.resolve_exit_target(str(lv.def.get("id", "")), e), {"w": 1.6, "h": 0.4})
						ho.position = Vector3(p7.x, 0.02, p7.z)
						lv.add_child(ho)
			"noclip", "travel", "road":
				pass  # noclip/travel 由系统管

static func _place_bases(lv) -> void:
	for rec in lv.base_rooms:
		var b: Dictionary = rec["base"]
		var c: Vector3 = rec["cell"]
		var banner = Props.base_banner(L.t(str(b.get("name_key", ""))))
		banner.position = c + Vector3(0, 2.6, 0)
		lv.add_child(banner)
		# 家具
		for i in range(2):
			var bed = Props.bed()
			bed.position = c + Vector3(-2 + i * 2.2, 0, 1.8)
			lv.add_child(bed)
		var ct = Props.crafting_table()
		ct.position = c + Vector3(1.5, 0, -1.5)
		lv.add_child(ct)
		var os_list = {"meg": "reactos", "bntg": "free95", "tom": "classic", "city": "kolibri"}
		var pc = Props.computer(os_list.get(str(b.get("group", "meg")), "reactos"))
		pc.position = c + Vector3(-1.5, 0, -1.5)
		pc.rotation.y = PI
		lv.add_child(pc)
		# L11 城市据点多摆一台 Haiku 机器。全项目只有这里会刷出 haiku 主题，
		# 否则 THEMES 里那套主题玩家永远看不到。
		if str(b.get("group", "")) == "city":
			var haiku_pc = Props.computer("haiku")
			haiku_pc.position = c + Vector3(1.5, 0, 1.5)
			haiku_pc.rotation.y = PI
			lv.add_child(haiku_pc)
		if str(b.get("group", "")) == "meg":
			var v = Props.vending()
			v.position = c + Vector3(2.6, 0, 0)
			lv.add_child(v)
		# 基地自带物资（def.base_loot）：散在营地家具之间，落到地面/台面上
		var bloot: Dictionary = lv.def.get("base_loot", {})
		for bid in bloot.keys():
			var bn := int(bloot[bid])
			for _k in range(bn):
				var boff := Vector3(lv.rng.randf_range(-1.8, 1.8), 0.05, lv.rng.randf_range(-1.8, 1.8))
				spawn_pickup(lv, str(bid), 1, c + boff, {})
		# NPC
		var npc: CharacterBody3D = EntityScene.new()
		# 不是单独的商人种类：普通人类里的一部分会做买卖
		npc.setup("human", lv.def)
		npc.set_trader(str(b.get("trades", "meg")))
		npc.position = c + Vector3(0.5, 0, 0.8)
		lv.add_child(npc)
		lv.entities.append(npc)

static func _place_props_special(lv) -> void:
	var id = str(lv.def.get("id", ""))
	_place_furniture(lv, id)
	lv._pm("ps/furniture")
	_place_extinguishers(lv, id)
	lv._pm("ps/ext")
	_place_corpses(lv, id)
	lv._pm("ps/corpse")
	_place_manholes_and_sewers(lv, id)
	lv._pm("ps/sewer")
	_place_level_special(lv, str(lv.def.get("special", "")), id)
	lv._pm("ps/special")
	if id == "L94":
		lv.is_night = false
		lv.day_timer = 0.0

## ---- 各层特殊装饰 ----

static func _place_level_special(lv, sp: String, id: String) -> void:
	match sp:
		"l404":
			for _i in range(26):
				var c = Props.glitch_cube(lv.rng)
				c.position = lv._random_walk_far(6.0) + Vector3(0, lv.rng.randf_range(0.4, 4.5), 0)
				lv.add_child(c)
				lv.glitch_cubes.append(c)
		"l283":
			var c = Props.carousel()
			c.position = lv._random_walk_far(10.0)
			lv.add_child(c)
			var candy = Props.furniture("table", lv.rng)
			candy.position = lv._random_walk_far(6.0)
			lv.add_child(candy)
			spawn_pickup(lv, "ration", 2, candy.position + Vector3(0, 0.9, 0), {})
		"lend":
			for i in range(3):
				var row = Props.shelf_row(5)
				row.position = lv._random_walk_far(8.0)
				row.rotation.y = float(lv.rng.randi() % 4) * PI / 2.0
				lv.add_child(row)
			var term = Props.computer("freedos")
			term.position = lv._random_walk_far(10.0)
			lv.add_child(term)
		"l33":
			var pool = Props.small_pool(Vector2(4.0, 3.0))
			pool.position = lv._random_walk_far(8.0)
			lv.add_child(pool)
			for _i in range(2):
				var esc = Props.escalator_step(1.6, 7)
				esc.position = lv._random_walk_far(6.0)
				esc.rotation.y = float(lv.rng.randi() % 4) * PI / 2.0
				lv.add_child(esc)
		"l906":
			# 天鹅座档案：典藏文件柜
			var center_p = lv._cell(lv.W / 2, lv.H / 2)
			if ModelsDB.has("filing_cabinet"):
				_spawn_model(lv, "filing_cabinet", center_p + Vector3(4.0, 0, 0), true, -PI * 0.5)
				_spawn_model(lv, "filing_cabinet", center_p + Vector3(-4.0, 0, 0), true, PI * 0.5)
		"l3999":
			# 霓虹步阶与长桌咖啡
			var t2 = Props.furniture("table", lv.rng)
			t2.position = lv._random_walk_far(6.0)
			lv.add_child(t2)
			spawn_pickup(lv, "almond", 1, t2.position + Vector3(0, 0.85, 0), {})
		"l21":
			# 编号之门：走廊两侧带编号门与出口门已在 _gen_fourdors() 中按拓扑完整构建
			pass

## ---- 家具散件：桌 / 椅 / 凳 / 长凳 / 床头柜 / 床 ----

static func _place_furniture(lv, id: String) -> void:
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
			var p = lv._random_walk_far(6.0)
			p.y = 0.0
			if kind2 == "bed":
				var b = Props.bed()
				b.position = p
				b.rotation.y = float(lv.rng.randi() % 4) * PI / 2.0
				lv.add_child(b)
			else:
				var f = Props.furniture(kind2, lv.rng)
				f.position = p
				f.rotation.y = float(lv.rng.randi() % 4) * PI / 2.0
				lv.add_child(f)

## ---- 防护服尸体 ----
## 只放在"有人工作过"的层：办公室、仓库、停车场、地下层。
## 每层数量很少——后室里不该满地都是尸体，一具就够让人心里一沉。
const CORPSE_PLAN := {"L0": 1, "L1": 2, "L3": 1, "L4": 1, "L11": 1}
## 尸体身上能搜出来的东西。按"倒在这里的人身上会带什么"配，不按战利品表配。
const CORPSE_LOOT := ["almond", "cloth", "battery_aa", "paper_pen"]

static func _place_corpses(lv, id: String) -> void:
	var n := int(CORPSE_PLAN.get(id, 0))
	for _i in range(n):
		var p: Vector3 = lv._random_walk_far(8.0)
		p.y = 0.0
		var c: Area3D = Props.corpse(CORPSE_LOOT, float(lv.rng.randi() % 4) * PI * 0.5)
		c.position = p
		lv.add_child(c)

## ---- 墙上挂的灭火器：L1/L2/L3/L4/L11 ----

static func _place_extinguishers(lv, id: String) -> void:
	if not (id in ["L1", "L2", "L3", "L4", "L11"]):
		return
	for _i in range(3):
		var p = lv._random_walk_far(6.0)
		var e: Area3D = Props.ext_mount()
		e.position = Vector3(p.x, 1.4, p.z)
		e.rotation.y = float(lv.rng.randi() % 4) * PI / 2.0
		lv.add_child(e)

## ---- 井盖（L9/L11 街道装饰）与可下的下水道 ----

static func _place_manholes_and_sewers(lv, id: String) -> void:
	if not (id in ["L9", "L11"]):
		return
	for _i in range(5):
		var m = Props.manhole(lv.rng)
		m.position = lv._random_walk_far(6.0)
		lv.add_child(m)
	for i in range(2):
		var gp = lv._random_walk_far(9.0)
		var grate = Props.sewer_grate(i)
		grate.position = gp
		lv.add_child(grate)
		var room = _build_sewer_room(lv, Vector3(float(i) * 80.0, -70.0, 0.0))
		lv.sewers.append({"grate": grate, "room": room})

static func _build_sewer_room(lv, center: Vector3) -> Dictionary:
	# 小小的管道间：地 / 顶 / 四壁 + 管道 + 昏黄的灯 + 梯子 + 一点补给
	var size = Vector3(6, 3, 10)
	var mat = Geom.make_material("sewerwall", Color(0.3, 0.32, 0.3), "noise", 33)
	_sewer_box(lv, Vector3(size.x, 0.2, size.z), center + Vector3(0, -0.1, 0), mat)
	_sewer_box(lv, Vector3(size.x, 0.2, size.z), center + Vector3(0, size.y, 0), mat)
	_sewer_box(lv, Vector3(0.2, size.y, size.z), center + Vector3(-size.x / 2, size.y / 2, 0), mat)
	_sewer_box(lv, Vector3(0.2, size.y, size.z), center + Vector3(size.x / 2, size.y / 2, 0), mat)
	_sewer_box(lv, Vector3(size.x, size.y, 0.2), center + Vector3(0, size.y / 2, -size.z / 2), mat)
	_sewer_box(lv, Vector3(size.x, size.y, 0.2), center + Vector3(0, size.y / 2, size.z / 2), mat)
	# 沿墙的管道
	var pipe_mat = Geom.plain_material("sewerpipe", Color(0.45, 0.35, 0.25), 0.5)
	for dz in range(-4, 5, 2):
		var c = CylinderMesh.new()
		c.top_radius = 0.14
		c.bottom_radius = 0.14
		c.height = size.x - 0.4
		var mi = MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = pipe_mat
		mi.rotation_degrees = Vector3(0, 0, 90)
		mi.position = center + Vector3(0, size.y - 0.5, float(dz))
		lv.add_child(mi)
	# 尽头一盏小灯
	var l = OmniLight3D.new()
	l.light_color = Color(1, 0.8, 0.55)
	l.light_energy = 1.2
	l.omni_range = 9.0
	l.position = center + Vector3(0, size.y - 0.5, size.z / 2 - 1.2)
	lv.add_child(l)
	# 梯子（靠墙）
	var lad = Props.sewer_ladder()
	lad.position = center + Vector3(0, 0, -size.z / 2 + 0.5)
	lv.add_child(lad)
	# 补给
	spawn_pickup(lv, "almond", 1, center + Vector3(1.2, 0.3, 2.0), {})
	if lv.rng.randf() < 0.6:
		spawn_pickup(lv, "ration", 1, center + Vector3(-1.0, 0.3, -1.0), {})
	if lv.rng.randf() < 0.4:
		spawn_pickup(lv, "plastic", 2, center + Vector3(0.5, 0.3, -2.5), {})
	# 偶尔有东西在下面陪你
	if lv.rng.randf() < 0.5 and Game.difficulty != "peaceful":
		var e2: CharacterBody3D = EntityScene.new()
		e2.setup("deathmoth", lv.def)
		e2.position = center + Vector3(0, 0.6, 1.5)
		lv.add_child(e2)
		lv.entities.append(e2)
	return {"spawn": center + Vector3(0, 0.4, -size.z / 2 + 1.6)}

static func _sewer_box(lv, size: Vector3, center: Vector3, mat: Material) -> void:
	var b = StaticBody3D.new()
	b.collision_layer = Geom.LAYER_WORLD
	var mi = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	b.add_child(mi)
	var cs = CollisionShape3D.new()
	var sh = BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	b.position = center
	lv.add_child(b)

static func sewer_enter(lv, idx: int) -> void:
	if idx < 0 or idx >= lv.sewers.size():
		return
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null:
		return
	p.global_position = lv.sewers[idx]["room"]["spawn"]
	p.velocity = Vector3.ZERO
	Game.msg(L.t("sewer_down"), Color(0.75, 0.9, 0.6))

static func sewer_exit(lv) -> void:
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null:
		return
	for s in lv.sewers:
		if p.global_position.distance_to(s["room"]["spawn"]) < 14.0:
			var g: Node3D = s["grate"]
			p.global_position = g.global_position + Vector3(0.8, 0.2, 0)
			p.velocity = Vector3.ZERO
			Game.msg(L.t("sewer_up"), Color(0.75, 0.9, 0.6))
			return

## ---- 墙上的记号与便签 ----

static func add_wall_mark(lv, pos: Vector3, normal: Vector3, symbol: String, col: Color, kind2: String) -> void:
	var m = Props.wall_mark(symbol, col, kind2)
	_orient_wall_prop(lv, m, pos, normal, 0.012)
	lv.add_child(m)

static func add_sticky_note(lv, text: String, pos: Vector3, normal: Vector3) -> void:
	var m = Props.sticky_note_prop(text)
	_orient_wall_prop(lv, m, pos, normal, 0.02)
	lv.add_child(m)

static func _orient_wall_prop(lv, m: Node3D, pos: Vector3, normal: Vector3, off: float) -> void:
	m.position = pos + normal * off
	if absf(normal.y) > 0.9:
		m.rotation.x = -PI / 2.0 if normal.y > 0 else PI / 2.0
		m.rotation.z = lv.rng.randf() * 0.24 - 0.12
	else:
		m.rotation.y = atan2(normal.x, normal.z)

## ---- 火焰 / 灭火器 ----

## 道具效果：扭曲莓 / 收音机

static func teleport_player_random(lv) -> void:
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null or lv.walk_pts.is_empty():
		return
	var target: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
	p.global_position = target + Vector3(0, 0.2, 0)
	p.velocity = Vector3.ZERO
	lv.get_tree().call_group("hud", "fade_out", func():
		lv.get_tree().call_group("hud", "fade_in"))

static func squirt_water(lv, from: Vector3, fwd: Vector3) -> void:
	# 水枪：无害水花，能把面前的火浇掉
	for i in range(6):
		var puff = MeshInstance3D.new()
		var q = QuadMesh.new()
		q.size = Vector2(0.15, 0.15)
		puff.mesh = q
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(0.4, 0.65, 1.0, 0.7)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff.material_override = m
		lv.add_child(puff)
		puff.look_at_from_position(from + fwd * (0.4 + i * 0.4) + Vector3(randf_range(-0.1, 0.1), randf_range(-0.2, 0.1), randf_range(-0.1, 0.1)), from + fwd * 30.0, Vector3.UP)
		# MeshInstance3D **没有 modulate 属性**（那是 CanvasItem/Node3D 的），
		# 直接补间 modulate:a 会报 "property does not exist"。改成淡出材质的 alpha。
		var tw = lv.create_tween()
		tw.tween_property(m, "albedo_color:a", 0.0, 0.5)
		tw.tween_callback(puff.queue_free)
	extinguish_fires_in_front(lv, from, fwd, 4.0)

static func fire_at(lv, pos: Vector3) -> void:
	var f = Props.fire_patch(lv.rng)
	f.position = Vector3(pos.x, 0.02, pos.z)
	lv.add_child(f)

static func extinguish_fires_in_front(lv, from: Vector3, fwd: Vector3, range_d := 3.5) -> bool:
	var put: bool = false
	for node in lv.get_tree().get_nodes_in_group("fires"):
		var to: Vector3 = node.global_position - from
		if to.length() < range_d and fwd.dot(to.normalized()) > 0.45:
			node.extinguish()
			put = true
	return put

static func extinguish_stagger(lv, from: Vector3, fwd: Vector3, range_d := 3.5) -> void:
	for e_raw in lv.get_tree().get_nodes_in_group("damageable"):
		var e = e_raw
		var to: Vector3 = e.global_position - from
		if to.length() < range_d and fwd.dot(to.normalized()) > 0.5:
			e._repel(4.0)

static func ext_puff(lv, pos: Vector3, fwd: Vector3) -> void:
	for i in range(3):
		var puff = MeshInstance3D.new()
		var q = QuadMesh.new()
		q.size = Vector2(0.5, 0.5)
		puff.mesh = q
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(0.95, 0.95, 0.95, 0.55)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff.material_override = m
		lv.add_child(puff)
		puff.look_at_from_position(pos + fwd * (0.5 + i * 0.5) + Vector3(randf_range(-0.1, 0.1), randf_range(-0.15, 0.15), 0), pos + fwd * 10.0, Vector3.UP)
		var tw = lv.create_tween()
		tw.tween_property(puff, "scale", Vector3(3.2, 3.2, 3.2), 0.7)
		tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.7)
		tw.tween_callback(puff.queue_free)

static func throw_projectile(lv, _player_threw: Node3D, id2: String, th: Dictionary, from: Vector3, dir: Vector3, power := 1.0) -> void:
	var node = MeshInstance3D.new()
	var q = SphereMesh.new()
	q.radius = 0.09
	node.mesh = q
	var m = StandardMaterial3D.new()
	m.albedo_color = Items.get_def(id2).get("color", Color(0.8, 0.8, 0.7))
	node.material_override = m
	node.position = from + dir * 0.5
	lv.add_child(node)
	# 投掷初速按物品质量算：0.5kg 的瓶子 12 m/s，是基准手感。
	# 质量指数取 0.30 而不是 0.5：纯物理会让 5kg 的灭火器只飞 1 米，
	# 手感上像扔在脚边；0.30 让重物落在 3~4 米，仍然是"砸"的距离。
	# power 是蓄力倍率，在质量速度之上再乘一道；上抛跟着水平速度微调，
	# 保证重物不会又慢又飘。
	var mass: float = maxf(Items.mass_of(id2), 0.02)
	var v: float = clampf(12.0 * pow(0.5 / mass, 0.30), 5.0, 15.0) * power
	lv._projectiles.append({"node": node, "vel": dir * v + Vector3(0, 2.5 * power + v * 0.05, 0), "t": 0.0,
		"th": th, "id": id2})

static func _explode(lv, pr: Dictionary) -> void:
	var pos: Vector3 = pr["node"].global_position
	var th: Dictionary = pr["th"]
	var splash = float(th.get("splash", 2.0))
	var pid: String = str(pr.get("id", ""))
	# 落地/砸碎的声响按材质走 ItemVisual 那张表：杏仁水是不锈钢保温杯，
	# 摔在地上是金属声；玻璃瓶才叮。按 shape 在这里另判一遍迟早会跟外观表走散。
	var snd := ItemVisual.impact_sound(pid)
	Audio.play_world(snd, pos, ItemVisual.impact_db(pid))
	# 光闪
	var fl = OmniLight3D.new()
	fl.light_color = Color(1, 0.7, 0.3)
	fl.light_energy = 5.0
	fl.omni_range = splash * 2.5
	fl.position = pos
	lv.add_child(fl)
	var tw = lv.create_tween()
	tw.tween_property(fl, "light_energy", 0.0, 0.5)
	tw.tween_callback(fl.queue_free)
	# 冲击波：附近的东西按质量被推开，1/r 衰减就是爆炸超压的经验曲线。
	# 一次性脉冲，不是持续力场——否则东西会被一路吹到墙上贴住。
	var blast := ForceField3D.new()
	blast.mode = ForceField3D.Mode.RADIAL
	blast.shape = ForceField3D.Shape.SPHERE
	blast.extents = Vector3(splash + 1.5, 0.0, 0.0)
	blast.max_distance = splash + 1.5
	blast.radial_strength = 90.0
	lv.add_child(blast)
	blast.global_position = pos
	blast.pulse(0.06)
	blast.queue_free()
	# 效果
	for e_raw in lv.get_tree().get_nodes_in_group("damageable"):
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
		fire_at(lv, pos)

static func lure_entities(lv, pos: Vector3, r: float) -> void:
	for e in lv.entities:
		if is_instance_valid(e) and e.global_position.distance_to(pos) < r and e.has_method("_wander"):
			e.wander_to = pos
			e.wander_wait = 6.0

# ---------------- 实体 / 战利品 ----------------

static func _random_spawn_out_of_sight(lv, p: Node3D) -> Vector3:
	for i in range(20):
		var pos: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		var d = pos.distance_to(p.global_position)
		if d < 14.0 or d > 48.0:
			continue
		var to: Vector3 = (pos - p.get_camera_pos()).normalized()
		if p.get_camera_forward().dot(to) < 0.6:
			return pos
	return Vector3.INF

static func spawn_pickup(lv, id2: String, n: int, pos: Vector3, meta := {}) -> void:
	var uid = lv.loot_uid
	lv.loot_uid += 1
	PickupsScript.spawn(lv, id2, n, pos, meta)
	# 给新生成的掉落物打上 uid（用于联机同步时定位/移除）
	for c in lv.get_children():
		if c is PickupClass and not c.has_meta("loot_uid"):
			c.set_meta("loot_uid", uid)
	if Net.connected and Net.is_server:
		Net.rpc("_loot_spawn", uid, id2, n, pos, meta)

# ---------------- 联机 ----------------

static func _net_spawn_rpc(lv, e, kind2: String) -> void:
	if Net.connected and Net.is_server:
		Net.rpc("_ent_spawn", e.get_meta("net_id", -1), kind2, e.global_position)

static func _net_broadcast(lv) -> void:
	var batch = []
	for e in lv.entities:
		if is_instance_valid(e) and not e.dead:
			var nid: int = e.get_meta("net_id", -1)
			if nid >= 0:
				batch.append([nid, e.global_position, e.rotation.y, 0])
	if not batch.is_empty():
		Net.rpc("_ents", batch)

static func client_spawn_entity(lv, net_id: int, kind2: String, pos: Vector3) -> void:
	var e: CharacterBody3D = EntityScene.new()
	e.setup(kind2, lv.def)
	e.position = pos
	e.set_meta("net_id", net_id)
	e.set_physics_process(false)  # 客户端镜像不动
	lv.add_child(e)
	Net.entity_net[net_id] = e
	lv.entities.append(e)

static func client_spawn_loot(lv, uid: int, id2: String, n: int, pos: Vector3, meta: Dictionary) -> void:
	PickupsScript.spawn(lv, id2, n, pos, meta)
	for c in lv.get_children():
		if c is PickupClass and not c.has_meta("loot_uid"):
			c.set_meta("loot_uid", uid)

## 最近的切出点位置（笑魇找暗点、粉笔箭头指引用）

static func nearest_tear(lv, pos: Vector3, max_d := 40.0):
	if lv.noclip_mgr and lv.noclip_mgr.has_method("_nearest"):
		return lv.noclip_mgr._nearest(pos, max_d)
	if lv.noclip_mgr and lv.noclip_mgr.get("_tears") != null:
		var best = null
		var bd = max_d
		for t in lv.noclip_mgr._tears:
			var d: float = t.node.global_position.distance_to(pos)
			if d < bd:
				bd = d
				best = t.node
		return best
	return null

static func _on_tear_spawned(lv, pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	if Net.is_server:
		var uid = lv.tear_uid
		lv.tear_uid += 1
		Net.rpc("_tear_spawn", uid, pos, normal, target, life)

static func client_tear_spawn(lv, uid: int, pos: Vector3, normal: Vector3, target: String, life: float, surface: String) -> void:
	if lv.noclip_mgr == null:
		return
	lv.noclip_mgr.spawn_tear(pos, normal, target, surface)
