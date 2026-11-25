extends Node
## 专门截**恐怖旅馆(L5)**的截图工具（独立实现，不继承 shot_helper）。
##
## 为什么另写一个：godot-bridge 的启动工具不能透传命令行参数（`--levels L5`），
## 而 headless 的 dummy 渲染器取不到视口纹理（报 `Parameter "t" is null`），
## 所以必须用**真实渲染器**跑一个**写死 L5** 的场景。
## 试过用 `extends "res://.../shot_helper.gd"` + `super()` 注入关卡列表，
## 实测没生效（生成的还是 shot_L0.png），所以这里直接自己走最小流程。

const LEVEL := "L5"
const SEED := 20240928
const HotelLayout := preload("res://scripts/world/chunk/gen/hotel_layout.gd")

var _main: Node
var _stage := 0
var _t := 0.0
var _shot_done := false
var _lobby_flipped := false

## 换阶段**并重置计时器**。
##
## 之前用的是累计时间 `_t`，导致新阶段的条件 `_t > 0.4` 立刻就成立 ——
## 上一阶段的异步收尾还没跑完，程序就进到"打印 DONE 并 quit"那一步，
## 截图被半途掐断（文件根本没生成）。现在每个阶段有独立的计时。
func _goto(s: int) -> void:
	_stage = s
	_t = 0.0

func _ready() -> void:
	_main = get_node_or_null("Main")
	if _main == null:
		push_warning("shot_l5: 找不到 Main 节点")

func _process(delta: float) -> void:
	_t += delta
	match _stage:
		0:
			# 先截**主菜单**（参考图一的设计）
			if _t > 1.5:
				_capture_tagged("shot_menu.png", "主菜单")
				_goto(1)
		1:
			if _t > 0.4:
				_main.start_singleplayer("normal", "creative", SEED, "shot")
				_main._load_level(LEVEL)
				_goto(2)
		2:
			# 等层建好（宾馆比普通层大，给足时间）
			if _t > 6.0:
				_place_player()
				_goto(3)
		3:
			if _t > 1.0:
				get_tree().call_group("hud", "fade_in")
				_goto(4)
		4:
			if _t > 1.2:
				_capture_tagged("shot_L5.png", "L5")
				_goto(41)
		41:
			# 转身再看一眼大堂：前台和沙发组在大堂两端，一张图看不全。
			if _t > 0.15 and not _lobby_flipped:
				_lobby_flipped = true
				var pl0 = get_tree().get_first_node_in_group("player")
				if pl0 != null:
					pl0.rotation.y += PI
					pl0.force_update_transform()
			elif _t > 0.7:
				_capture_tagged("shot_L5_lobby.png", "L5 大堂")
				_goto(42)
		42:
			# 先在相机前排好实体（**不截图**），下一阶段再截。
			if _t > 0.6:
				_spawn_entity_row()
				_goto(43)
		43:
			if _t > 0.25:
				_capture_tagged("shot_entities.png", "实体外观")
				_goto(44)
		44:
			# 再补一张走廊：旅馆的灵魂是那条两侧全是客房门的长廊。
			if _t > 0.3:
				_place_in_corridor()
				_goto(45)
		45:
			if _t > 0.8:
				_capture_tagged("shot_L5_corridor.png", "L5 走廊")
				_goto(46)
		46:
			# 正对一扇客房门，确认门垛/门框/门扇真的建出来了。
			if _t > 0.3:
				_place_facing_door()
				_goto(47)
		47:
			if _t > 0.8:
				_capture_tagged("shot_L5_door.png", "L5 客房门")
				_goto(48)
		48:
			# 退到墙角看整个大堂：站在正中只能看到吊灯和一片过曝的墙。
			if _t > 0.3:
				_place_lobby_corner()
				_goto(49)
		49:
			if _t > 0.9:
				_capture_tagged("shot_L5_hall.png", "L5 大堂全景")
				_goto(50)
		50:
			# 近距离正对北墙：确认墙裙/壁纸的分界和高度是不是对的。
			if _t > 0.3:
				_place_wall_closeup()
				_goto(51)
		51:
			if _t > 0.8:
				_capture_tagged("shot_L5_wall.png", "L5 墙面特写")
				_goto(5)
		5:
			# **实体图之后**才开暂停菜单（否则暗色遮罩会盖在实体图上）
			if _t > 0.8:
				_show_pause_and_capture()
				_goto(6)
		6:
			if _t > 0.6:
				_close_pause()
				_report_move()
				_goto(70)
		# ---- 设置页 ----
		70:
			_open_settings()
			_goto(71)
		71:
			if _t > 0.4:
				_capture_tagged("shot_settings.png", "设置页")
				_goto(72)
		72:
			_close_settings()
			_goto(80)
		# ---- 背包 ----
		80:
			_open_inventory()
			_goto(81)
		81:
			if _t > 0.4:
				_capture_tagged("shot_inventory.png", "背包")
				_goto(9)
		9:
			print("SHOT L5 DONE -> ", ProjectSettings.globalize_path("user://"))
			get_tree().quit(0)

func _close_pause() -> void:
	for c in get_tree().get_nodes_in_group("ui"):
		if c.has_method("show_pause"):
			c.show_pause(false)
			break

func _open_settings() -> void:
	for c in get_tree().get_nodes_in_group("ui_settings"):
		if c.has_method("open_settings"):
			c.open_settings("menu")
			return
	print("SHOT 【没找到设置界面】")

func _close_settings() -> void:
	for c in get_tree().get_nodes_in_group("ui_settings"):
		if c.has_method("close_settings"):
			c.close_settings()
			return

func _open_inventory() -> void:
	for c in get_tree().get_nodes_in_group("ui"):
		if c.has_method("open") and c.get("inv_box") != null:
			c.open(false)
			return
	print("SHOT 【没找到背包界面】")

func _capture_tagged(fname: String, tag: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := "user://" + fname
	img.save_png(path)
	print("SHOT ", tag, " -> ", path, " ", img.get_width(), "x", img.get_height())

## 在玩家正前方排一排实体（**只摆位，不截图**）。
## 上一版把实体摆在 5.5 米外，中间隔了好几道墙，只拍到一个。
## 现在改成：先把玩家挪到走廊正中、面朝走廊方向，再把实体沿走廊排开 —— 视野是通的。
func _spawn_entity_row() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	var lv = get_tree().get_first_node_in_group("level")
	if pl == null or lv == null:
		print("SHOT 实体图 【找不到 player/level】")
		return
	# 走廊中心：L5 的第一条主廊在 z = 2.5，宽 5 米；沿 +x 方向是通的
	pl.global_position = Vector3(6.0, pl.global_position.y, 2.5)
	pl.velocity = Vector3.ZERO
	pl.rotation.y = -PI * 0.5          # 面朝 +x
	var head := pl.get_node_or_null("Head")
	if head != null:
		(head as Node3D).rotation.x = -0.05
	var fwd := Vector3(1, 0, 0)         # 沿走廊往前
	var right := Vector3(0, 0, 1)       # 横向
	var base: Vector3 = pl.global_position + fwd * 4.0
	var kinds := ["faceling", "partygoer", "skinstealer", "wretch"]
	var i := 0
	for k in kinds:
		# 沿走廊纵深错开排，而不是横排 —— 走廊只有 5 米宽，横排会贴墙
		var off := right * ((float(i) - 1.5) * 0.95)
		var back := fwd * (float(i) * 0.7)
		var p := base + off + back
		p.y = pl.global_position.y - 0.9
		lv.summon_entity(str(k), p)
		i += 1
	print("SHOT 实体图 已在走廊里排开 ", kinds.size(), " 个实体")

## 把玩家放到 L5 的地面上（从出生点往下打射线找地板）
func _place_player() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	var lv = get_tree().get_first_node_in_group("level")
	if pl == null or lv == null:
		print("SHOT L5 【找不到 player/level】")
		return
	var base: Vector3 = lv.get_spawn()
	var q := PhysicsRayQueryParameters3D.create(base + Vector3(0, 3.0, 0), base + Vector3(0, -8.0, 0), 1)
	var hit: Dictionary = pl.get_world_3d().direct_space_state.intersect_ray(q)
	var floor_y: float = hit["position"].y if not hit.is_empty() else base.y
	pl.global_position = Vector3(base.x, floor_y + 0.02, base.z)
	pl.velocity = Vector3.ZERO
	# 用游戏内的真实出生朝向，而不是截图工具自己编一个角度：
	# 验收要看的就是"玩家睁眼第一帧看到什么"。
	pl.yaw = float(lv.spawn_yaw)
	pl.rotation.y = pl.yaw
	pl.force_update_transform()
	# 打印玩家节点树 + 每个节点的 rotation，搞清楚"俯仰角到底存在哪"。
	# 上一版设了 Head.rotation.x = 0 但画面没变，说明俯仰不在 Head 上。
	print("SHOT L5 出生点=", base, " 地板y=", floor_y, " 玩家=", pl.global_position)
	_dump_tree(pl, 0, 3)
	var cam := pl.get_viewport().get_camera_3d()
	if cam != null:
		print("SHOT L5 活动相机=", cam.get_path(), " global_rot=", cam.global_rotation_degrees)

func _dump_tree(n: Node, depth: int, max_depth: int) -> void:
	if depth > max_depth:
		return
	var r := ""
	if n is Node3D:
		r = "  rot=" + str((n as Node3D).rotation_degrees.snappedf(0.1))
	print("  ".repeat(depth), "- ", n.name, " (", n.get_class(), ")", r)
	for c in n.get_children():
		_dump_tree(c, depth + 1, max_depth)

## 把玩家放到旅馆主走廊里，面朝走廊方向。
## 走廊位置由 hotel_layout.skeleton(seed) 决定，整层固定，所以能算出来。
func _place_in_corridor() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	var lv = get_tree().get_first_node_in_group("level")
	if pl == null or lv == null:
		return
	# 用分块流式器真正的 seed：关卡 seed 会再叠一层层号哈希，
	# 跟这里写死的 SEED 不是一个值，算出来的走廊位置会错开。
	var sseed := SEED
	var lv_node := get_tree().get_first_node_in_group("level")
	if lv_node != null:
		var st_node := lv_node.get_node_or_null("ChunkStreamer")
		if st_node != null:
			sseed = int(st_node.get("seed"))
	var sk: Dictionary = HotelLayout.skeleton(sseed)
	var line := int(sk["main_line"])
	var cell := 4.0
	var base: Vector3
	if int(sk["axis"]) == 0:
		# 离开出生块：出生块被大堂并吞了，看不到标准走廊。
		base = Vector3(40.0, 0.0, (float(line) + 0.5) * cell)
		pl.rotation.y = -PI * 0.5      # 面朝 +x，顺着走廊
	else:
		base = Vector3((float(line) + 0.5) * cell, 0.0, 40.0)
		pl.rotation.y = PI             # 面朝 +z
	var q := PhysicsRayQueryParameters3D.create(base + Vector3(0, 3.0, 0),
		base + Vector3(0, -8.0, 0), 1)
	var hit: Dictionary = pl.get_world_3d().direct_space_state.intersect_ray(q)
	var fy: float = hit["position"].y if not hit.is_empty() else 0.0
	pl.global_position = Vector3(base.x, fy + 0.02, base.z)
	pl.velocity = Vector3.ZERO
	var head := pl.get_node_or_null("Head")
	if head != null:
		(head as Node3D).rotation.x = 0.0
	pl.force_update_transform()
	print("SHOT 走廊 位置=", pl.global_position, " axis=", int(sk["axis"]), " line=", line)

## 站在大堂里正对北墙 3 米，看墙裙、壁纸、挂画的真实比例。
func _place_wall_closeup() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		return
	# 站到书柜正面两米半：拍墙裙、腰线、挂画，顺带检查书柜里的书。
	# 书柜贴哪面墙就站到它对面——西墙站东侧往西看，东墙反之。
	var base := Vector3(21.6, 0.0, 22.2)
	var face := -PI * 0.5   # 面朝 +x
	var shelf := get_tree().get_first_node_in_group("hotel_bookshelf")
	if shelf != null:
		var sp: Vector3 = (shelf as Node3D).global_position
		var side := 1.0 if sp.x < 16.0 else -1.0
		base = Vector3(sp.x + side * 2.6, 0.0, sp.z)
		face = PI * 0.5 * side
	var q := PhysicsRayQueryParameters3D.create(base + Vector3(0, 3.0, 0),
		base + Vector3(0, -8.0, 0), 1)
	var hit: Dictionary = pl.get_world_3d().direct_space_state.intersect_ray(q)
	var fy: float = hit["position"].y if not hit.is_empty() else 0.0
	pl.global_position = Vector3(base.x, fy + 0.02, base.z)
	pl.velocity = Vector3.ZERO
	# 玩家脚本每帧把 rotation.y 往 yaw 上贴，只改 rotation.y 会被拉回去。
	pl.yaw = face
	pl.rotation.y = face
	var head := pl.get_node_or_null("Head")
	if head != null:
		(head as Node3D).rotation.x = 0.0
	pl.force_update_transform()
	print("SHOT 墙面 位置=", pl.global_position)

## 大堂西北角往东南看：把吊灯、地毯、沙发组、前台一次框进来。
func _place_lobby_corner() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		return
	# 原来站 (9.5, 9.5)，正好踩在北墙那张边桌的碰撞盒里，玩家被弹开，
	# 拍到的是一扇客房门。退到角落 (8.8, 8.8) 才是真正的大堂全景。
	var base := Vector3(8.8, 0.0, 8.8)
	var q := PhysicsRayQueryParameters3D.create(base + Vector3(0, 3.0, 0),
		base + Vector3(0, -8.0, 0), 1)
	var hit: Dictionary = pl.get_world_3d().direct_space_state.intersect_ray(q)
	var fy: float = hit["position"].y if not hit.is_empty() else 0.0
	pl.global_position = Vector3(base.x, fy + 0.02, base.z)
	pl.velocity = Vector3.ZERO
	pl.rotation.y = -2.356        # 面朝 +x+z（大堂中心）
	var head := pl.get_node_or_null("Head")
	if head != null:
		(head as Node3D).rotation.x = -0.06
	pl.force_update_transform()
	print("SHOT 大堂角 位置=", pl.global_position)

## 正对 chunk(1,0) 北侧的一扇客房门：门洞在世界 (46, 16)，站在 z=18 往 -Z 看。
func _place_facing_door() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		return
	var base := Vector3(46.0, 0.0, 18.0)
	var q := PhysicsRayQueryParameters3D.create(base + Vector3(0, 3.0, 0),
		base + Vector3(0, -8.0, 0), 1)
	var hit: Dictionary = pl.get_world_3d().direct_space_state.intersect_ray(q)
	var fy: float = hit["position"].y if not hit.is_empty() else 0.0
	pl.global_position = Vector3(base.x, fy + 0.02, base.z)
	pl.velocity = Vector3.ZERO
	pl.rotation.y = 0.0               # Godot 里 yaw=0 朝 -Z
	var head := pl.get_node_or_null("Head")
	if head != null:
		(head as Node3D).rotation.x = 0.0
	pl.force_update_transform()
	print("SHOT 客房门 位置=", pl.global_position)

func _capture() -> void:
	var img := get_viewport().get_texture().get_image()
	var path := "user://shot_L5.png"
	img.save_png(path)
	_shot_done = true
	print("SHOT L5 -> ", path, " ", img.get_width(), "x", img.get_height())

## 打开暂停菜单并截图（验证参考图里的三栏按键表 + 细描边按钮）
## 开暂停菜单（只开，不截图）。截图由下一阶段做 —— 这样布局有时机生效。
func _show_pause_and_capture() -> void:
	for c in get_tree().get_nodes_in_group("ui"):
		if c.has_method("show_pause"):
			c.show_pause(true)
			break

## 验证玩家能不能动（按住 W 一小段，量位移）
func _report_move() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		return
	print("SHOT L5 玩家状态 pos=", pl.global_position, " on_floor=", pl.is_on_floor(),
		" vel=", pl.velocity, " ui_locked=", pl.ui_locked, " flying=", pl.flying)

