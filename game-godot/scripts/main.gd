extends Node3D
## 主编排：菜单/游戏切换、层级切换（黑屏切出）、输入路由、
## 合成格状态、联机托管、远处玩家形象、环境低鸣。
##
## 关于节点来源（重构后）：
##   - **玩家**：实例化 scenes/player/player.tscn（可视化编辑）
##   - **UI**：实例化 scenes/ui/*.tscn
##   - **层级**：仍由 level.gd 程序化生成（地图用代码算才合理，保留）

var player = null
var level = null
var air = null
# 玩家场景按需加载：主菜单用不到它，预加载会把 player.tscn 及其依赖
# 全部拖进冷启动路径（实测约 1 秒级）。
var _player_scene: PackedScene
# 层级生成脚本同样按需加载：level.gd 静态依赖整条世界生成链
# （geom/gen/props/entities），编译要 1 秒级，主菜单用不到。
var _level_scene: GDScript
var hud
var post_fx
var menus
var settings_ui
var inventory_ui
var chat_ui
var computer_ui
var trade_ui
var writer_ui
var sanity_fx
var level_picker = null

var craft_grids := {"small": [{}, {}, {}, {}], "table": [{}, {}, {}, {}, {}, {}, {}, {}, {}]}
var paused := false
var autosave_t := 0.0
var travel_lock := false
var pending_restore_pos := Vector3.INF   # 读档后要恢复的玩家坐标（_load_level 尾部消费）
var remote_root: Node3D

# ---- 死亡代价（可配置开关，默认开）----
# 重生时从背包随机掉落一件到死亡地点。想关掉（比如做 peaceful 测试）
# 把这个值改成 false 即可；不进设置页是因为它属于"设计取舍"，
# 普通玩家不该随手关。
var respawn_drop_item := true

## 死亡时预选的掉落物（重生时才真正从背包扣掉、落在死亡地点）。
## 预选是为了在死亡画面上直接告诉玩家"你掉了什么"。
var pending_drop: Dictionary = {}

# ---- 本次运行的统计（死亡画面用）----
var run_time := 0.0          # 本次存活秒数
var run_levels := {}         # 到过的层 id -> true
var run_collected := 0       # 收集物品件数
var death_count := 0         # 累计死亡次数（跨会话，存 user://run_stats.cfg）

# 低鸣
var hum_player: AudioStreamPlayer
var hum_gen: AudioStreamGenerator
var hum_pb
var hum_phase := 0.0
var hum_cfg := {"freq": 108.0, "wave": 1, "gain": 0.03, "noise": 0.012}

func _ready() -> void:
	add_to_group("game")
	randomize()
	# 命令行 --ui-theme=xxx 优先：截图探针要在不碰玩家配置的前提下试四套配色
	var __theme := ""
	for __a in OS.get_cmdline_user_args():
		if __a.begins_with("--ui-theme="):
			__theme = __a.substr(11)
	__theme = __theme if __theme != "" else Settings.ui_theme
	W95Kit.apply_theme(__theme)
	# 主菜单/HUD/电脑终端那套 VHS 皮肤用同一份 key，一起换
	W95Kit.MenuStyle.apply_theme(__theme)
	# main 自己必须 ALWAYS：ESC 恢复游戏、暂停管理都在这里，
	# 树停了也得能收到输入。
	process_mode = Node.PROCESS_MODE_ALWAYS
	var __t := Time.get_ticks_usec()
	var __prof := OS.get_environment("SLIM_BOOT_PROFILE") == "1"
	_load_death_stats()
	if __prof: print("[BOOT] death_stats %.0fms" % ((Time.get_ticks_usec() - __t) / 1000.0))
	__t = Time.get_ticks_usec()
	_make_ui()
	if __prof: print("[BOOT] make_ui %.0fms" % ((Time.get_ticks_usec() - __t) / 1000.0))
	__t = Time.get_ticks_usec()
	_make_audio()
	if __prof: print("[BOOT] make_audio %.0fms" % ((Time.get_ticks_usec() - __t) / 1000.0))
	remote_root = Node3D.new()
	add_child(remote_root)
	# 菜单
	menus.show_main_menu()
	Game.died.connect(_on_died)
	Game.level_entered.connect(_on_level_entered)
	Game.mode_changed.connect(mode_applied)
	Settings.changed.connect(_on_setting_changed)
	Net.connect_ok.connect(_on_net_ok)
	Net.connect_fail.connect(func(): menus.mp_status(L.t("mp_failed")))
	Net.kicked.connect(_on_kicked)
	Net.peer_list_changed.connect(_refresh_avatars)
	_on_setting_changed("volume")
	_handle_cmdline()

## 命令行直连：--join <地址> [端口]。给专用服务器联调与自动化测试用，
## 普通玩家照旧从主菜单的联机页加入。
func _handle_cmdline() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--join")
	if i < 0 or i + 1 >= args.size():
		return
	var addr: String = args[i + 1]
	var port := 25565
	if i + 2 < args.size() and args[i + 2].is_valid_int():
		port = int(args[i + 2])
	print("[main] 命令行直连 ", addr, ":", port)
	await get_tree().process_frame
	join_multiplayer(addr, port)

# ---- 累计死亡次数：独立小文件，跟存档解耦（换存档也记得死过几回）----
const RUN_STATS_PATH := "user://run_stats.cfg"

# 界面配色：必须在建任何 UI 之前套上，控件颜色是构建时逐节点写死的。
const W95Kit := preload("res://scripts/ui/w95_kit.gd")

func _load_death_stats() -> void:
	var c := ConfigFile.new()
	if c.load(RUN_STATS_PATH) == OK:
		death_count = int(c.get_value("stats", "deaths", 0))

func _save_death_stats() -> void:
	var c := ConfigFile.new()
	c.set_value("stats", "deaths", death_count)
	c.save(RUN_STATS_PATH)

## 玩家每捡到一件东西，player.give 会回调这里记账。
func on_item_gave(n: int, item_id := "") -> void:
	run_collected += n
	if item_id != "":
		_maybe_hint_recipes(item_id)

## 可发现性：捡齐了某个配方的全部材料时提示一次（每次运行每种配方只提一次，
## 只检查与刚捡到的物品相关的配方，避免开局把所有配方一口气倒给玩家）。
var _hinted_recipes := {}

func _maybe_hint_recipes(just_got: String) -> void:
	if player == null:
		return
	var counts := {}
	for s in player.get_inventory():
		if not s.is_empty() and str(s.get("id", "")) != "":
			var sid: String = s["id"]
			counts[sid] = int(counts.get(sid, 0)) + int(s.get("n", 0))
	for r in Recipes.all():
		var out_id: String = str(r.get("out", ""))
		if out_id == "" or _hinted_recipes.has(out_id):
			continue
		var shapeless: Array = r.get("shapeless", [])
		if not shapeless.has(just_got):
			continue
		var need := {}
		for id2 in shapeless:
			need[id2] = int(need.get(id2, 0)) + 1
		var ok := true
		for id3 in need.keys():
			if int(counts.get(id3, 0)) < int(need[id3]):
				ok = false
				break
		if not ok:
			continue
		_hinted_recipes[out_id] = true
		var names: Array[String] = []
		for id4 in shapeless:
			names.append(Items.name_of(str(id4)))
		var txt := L.tf("recipe_hint", [Items.name_of(out_id), " + ".join(names)])
		if r.get("table", false):
			txt += "（" + L.t("recipe_need_table") + "）"
		Audio.play_ui("confirm")
		Game.msg(txt, Color(0.72, 0.92, 0.68))

func _make_ui() -> void:
	# 优先实例化**预制场景**（可在编辑器里可视化编辑）；
	# 场景不存在就回退到"脚本 new"（老路径，保证不出事）。
	# 分两批：hud/menus/settings 主菜单就要用，立刻建；
	# inv/chat/computer/trade/writer 只在进游戏后才会碰到，
	# 延后到主菜单就绪再建——每个场景 40~215ms 的加载都在冷启动路径上。
	var pairs := {
		"hud": ["res://scenes/ui/hud.tscn", "res://scripts/ui/hud.gd"],
		"menus": ["res://scenes/ui/menus.tscn", "res://scripts/ui/menus.gd"],
		"settings": ["res://scenes/ui/settings_ui.tscn", "res://scripts/ui/settings_ui.gd"],
	}
	var later := {
		"inv": ["res://scenes/ui/inventory_ui.tscn", "res://scripts/ui/inventory_ui.gd"],
		"chat": ["res://scenes/ui/chat_console.tscn", "res://scripts/ui/chat_console.gd"],
		"computer": ["res://scenes/ui/computer.tscn", "res://scripts/ui/computer.gd"],
		"trade": ["res://scenes/ui/trade.tscn", "res://scripts/ui/trade.gd"],
		"writer": ["res://scenes/ui/writer_ui.tscn", "res://scripts/ui/writer_ui.gd"],
	}
	var __prof := OS.get_environment("SLIM_BOOT_PROFILE") == "1"
	var __t2 := Time.get_ticks_usec()
	for k in pairs.keys():
		__t2 = Time.get_ticks_usec()
		var spec: Array = pairs[k]
		var node: Node = null
		if ResourceLoader.exists(str(spec[0])):
			node = (load(str(spec[0])) as PackedScene).instantiate()
		else:
			node = (load(str(spec[1])) as GDScript).new() as Node
		# UI 层全部设为 ALWAYS：世界暂停时菜单/背包还要能点。
		# 玩家、层级、实体走默认 INHERIT，树一停它们全停。
		node.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(node)
		if __prof: print("[BOOT]   ui %s %.0fms" % [k, (Time.get_ticks_usec() - __t2) / 1000.0])
		match k:
			"hud": hud = node
			"menus": menus = node
			"settings": settings_ui = node
			"inv": inventory_ui = node
			"chat": chat_ui = node
			"computer": computer_ui = node
			"trade": trade_ui = node
			"writer": writer_ui = node

	# 后处理层：单独的 CanvasLayer(0)，压在 3D 之上、HUD(1) 之下
	__t2 = Time.get_ticks_usec()
	post_fx = (load("res://scripts/ui/post_fx.gd") as GDScript).new()
	add_child(post_fx)
	if __prof: print("[BOOT]   ui post_fx %.0fms" % ((Time.get_ticks_usec() - __t2) / 1000.0))

	# 低理智后处理：层 1，压在 post_fx 之上、HUD(10) 与菜单(100) 之下
	__t2 = Time.get_ticks_usec()
	sanity_fx = (load("res://scripts/ui/sanity_fx.gd") as GDScript).new()
	add_child(sanity_fx)
	if __prof: print("[BOOT]   ui sanity_fx %.0fms" % ((Time.get_ticks_usec() - __t2) / 1000.0))


	# 进游戏才会碰到的 5 个界面延后建：主菜单已可操作，
	# 这 ~590ms 的场景加载不挡冷启动。先让菜单渲染出第一帧再补。
	_defer_rest_ui = later
	_build_rest_ui_later.call_deferred()

## 缓一拍再建剩余 UI：call_deferred 仍在本帧尾执行，
## 再等一个 process_frame 保证主菜单先画出来。
func _build_rest_ui_later() -> void:
	await get_tree().process_frame
	_build_rest_ui()

## 延迟构建的 UI 批次（inv/chat/computer/trade/writer）
var _defer_rest_ui := {}
var _rest_ui_ready := false

## 任何要真正使用延迟 UI 的入口先调这里：--join 直连和进局头两帧
## 时 _build_rest_ui_later 可能还没跑完，直接访问 tutorial/chat 会空指针。
func _ensure_rest_ui() -> void:
	if not _rest_ui_ready:
		_build_rest_ui()

func _build_rest_ui() -> void:
	if _rest_ui_ready:
		return
	_rest_ui_ready = true
	var __prof := OS.get_environment("SLIM_BOOT_PROFILE") == "1"
	for k in _defer_rest_ui.keys():
		var __t3 := Time.get_ticks_usec()
		var spec: Array = _defer_rest_ui[k]
		var node: Node = null
		if ResourceLoader.exists(str(spec[0])):
			node = (load(str(spec[0])) as PackedScene).instantiate()
		else:
			node = (load(str(spec[1])) as GDScript).new() as Node
		node.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(node)
		if __prof: print("[BOOT]   ui(later) %s %.0fms" % [k, (Time.get_ticks_usec() - __t3) / 1000.0])
		match k:
			"inv": inventory_ui = node
			"chat": chat_ui = node
			"computer": computer_ui = node
			"trade": trade_ui = node
			"writer": writer_ui = node
	_defer_rest_ui = {}

func _make_audio() -> void:
	Settings.apply_audio_buses()

## 延迟构建的 UI 是否有打开的（未构建 = 都没开）
func _any_deferred_ui_open() -> bool:
	if level_picker != null and level_picker.is_open():
		return true
	if inventory_ui != null and inventory_ui.is_open():
		return true
	if computer_ui != null and computer_ui.is_open():
		return true
	if trade_ui != null and trade_ui.is_open():
		return true
	if writer_ui != null and writer_ui.is_open():
		return true
	return false

func _on_setting_changed(k: String) -> void:
	if k.begins_with("volume"):
		Settings.apply_audio_buses()
	if player and k == "fov":
		player.cam.fov = Settings.fov

# ------------------------------------------------------------------ 游戏流程

func start_singleplayer(diff: String, mode: String, seed: int, wname := "") -> void:
	Net.close_game()
	Game.new_world(seed, diff, mode, wname)
	_enter_game("L0")

func continue_save(wname: String) -> void:
	var data := Saves.load_game(wname)
	if data.is_empty():
		return
	Net.close_game()
	Game.new_world(int(data.get("seed", 1)), str(data.get("difficulty", "normal")), str(data.get("mode", "survival")), wname)
	Saves.apply_loaded(data)
	_enter_game(Game.level_id)
	# 已探索层从存档恢复（死亡画面的「到过的层」要跨会话保留）
	for lid in Game.explored.keys():
		run_levels[lid] = true
	# 恢复物品与位置：位置挂起，等 _load_level 尾部再摆（否则被出生点覆盖）
	# 新档是槽位字典，旧档是扁平数组，set_inventory 两种都能吃。
	player.set_inventory(Saves.saved_inventory(data))
	var pos = data.get("pos")
	if pos != null and pos.size() == 3:
		pending_restore_pos = Vector3(pos[0], pos[1], pos[2])

## 开局背包（类比 Minecraft 的奖励箱）。
##
## 双肩包本身是容器：先装到背部和胸前两个槽（各 8 格），再把东西按类别
## 往背包格子里塞。不走 give()——那样东西会先落在左右手，背包反而空着，
## 玩家一进游戏手里拎着笔记本、背上没包，不像是整理好的。
func _give_starter_kit() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	player.equip_container("back", "backpack")
	player.equip_container("chest", "backpack")

	# 顺序就是背包里的排列顺序：文具 → 饮水 → 电子 → 零碎 → 补给。
	var kit: Array = [
		["pen", 1],
		["marker", 1],
		["notebook_item", 1],
		["paper_note", 2],
		["thermos", 1],
		["water_bottle", 1],
		["phone", 1],
	]
	if rng.randf() < 0.55:
		kit.append(["laptop", 1])
	if rng.randf() < 0.45:
		kit.append(["tablet", 1])
	if rng.randf() < 0.70:
		kit.append(["wallet", 1])
	if rng.randf() < 0.70:
		kit.append(["house_keys", 1])
	if rng.randf() < 0.55:
		kit.append(["battery_aa", 2])
	# 刚切进后室的人是带着前厅的东西掉下来的：充电器、钥匙、钱包都还在。
	# 杏仁水是后室才有的东西，开局不该有。
	kit.append(["charger", 1])
	kit.append(["bandage", 2])

	for pair in kit:
		_give_into_bags(str(pair[0]), int(pair[1]))
	player.inv_updated()

## 只往背包类容器槽里塞；全部塞满才退回 give()（落到手上/口袋里）。
func _give_into_bags(id: String, n: int) -> void:
	var stack := Items.stack_of(id)
	for slot in ["back", "chest", "satchel_l", "satchel_r", "waist", "towed"]:
		var items: Array = player.slot_items(slot)
		for i in range(items.size()):
			var s: Dictionary = items[i]
			if s.is_empty():
				var take: int = mini(n, stack)
				items[i] = {"id": id, "n": take, "meta": {}}
				n -= take
				if n <= 0:
					return
			elif str(s.get("id", "")) == id and int(s.get("n", 0)) < stack:
				var take2: int = mini(n, stack - int(s["n"]))
				s["n"] = int(s["n"]) + take2
				n -= take2
				if n <= 0:
					return
	if n > 0:
		player.give(id, n)

func _enter_game(level_id: String) -> void:
	_ensure_rest_ui()
	menus.hide_all()
	menus.show_dim(false)
	_spawn_player()
	_load_level(level_id)
	Game.in_game = true
	_apply_mode_to_player()
	# 进入游戏就必须接管鼠标，否则转不了头（原来只在点鼠标时才捕获）
	capture_mouse()
	# 开一局新的"本次运行"：时长、层数、收集数都从头记
	run_time = 0.0
	run_levels = {Game.level_id: true}
	run_collected = 0
	_hinted_recipes = {}
	# 初始装备是 _spawn_player 里发的，那时 announce 还没开，不会误计。
	# 从这里开始玩家捡东西才计入统计和拾取提示。
	if player != null:
		player.announce_pickups = true

## 接管鼠标：隐藏光标并锁定到窗口中心，用于第一人称视角。
func capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## 释放鼠标：打开菜单/界面时用。
func release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func host_multiplayer(port: int) -> void:
	if not Net.host_game(port, Settings.player_name):
		menus.mp_status(L.t("mp_failed"))
		return
	menus.mp_status("")
	Game.new_world(randi(), Game.difficulty, Game.game_mode)
	_enter_game("L0")
	Game.msg(L.tf("mp_lan_opened", [port]), Color(0.7, 1, 0.8))

func join_multiplayer(addr: String, port: int) -> void:
	if addr.strip_edges() == "":
		addr = "127.0.0.1"
	menus.mp_status(L.t("mp_connecting"))
	if not Net.join_game(addr, port, Settings.player_name):
		menus.mp_status(L.t("mp_failed"))

func _on_net_ok() -> void:
	# 连上后进入主机的世界（种子已由 _world_info 写入 Game）
	_ensure_rest_ui()
	menus.mp_status("")
	menus.hide_all()
	_spawn_player()
	_load_level(Game.level_id)
	Game.in_game = true
	capture_mouse()
	run_time = 0.0
	run_levels = {Game.level_id: true}
	run_collected = 0
	if player != null:
		player.announce_pickups = true

func _on_kicked() -> void:
	quit_to_menu(false)
	Game.msg(L.t("mp_kicked"), Color(1, 0.6, 0.6))

func open_lan(port: int) -> void:
	if Net.connected:
		return
	if Net.host_game(port, Settings.player_name):
		Game.msg(L.tf("mp_lan_opened", [port]), Color(0.7, 1, 0.8))
		menus.call("show_pause", false)
		capture_mouse()

func _spawn_player() -> void:
	if player and is_instance_valid(player):
		player.queue_free()
	# 实例化预制场景，而不是从脚本 new 出来再手捏内部节点
	# （首次进入游戏时才加载，主菜单冷启动不背这个包）
	if _player_scene == null:
		_player_scene = load("res://scenes/player/player.tscn")
	player = _player_scene.instantiate()
	add_child(player)
	# 联机名
	if Net.connected:
		Net.my_name = Settings.player_name
	_give_starting_items()

## 初始装备：玩家是刚从「前厅」（现实）切进来的普通人，
## 身上恰好在带着什么纯属运气——所以这里按概率抽，而不是固定发一套。
## 只抽一次（新世界），重生/读档不重复发。
func _give_starting_items() -> void:
	if player == null or Game.starting_items_given:
		return
	Game.starting_items_given = true
	if Game.is_spectator():
		return
	# 勾了「初始背包」就不再抽随机：保证有一套整理好的前厅随身物品。
	if Settings.starter_kit:
		_give_starter_kit()
		return

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var got_drink := false

	# 手机：还有电，能开电筒、看资料库、当备忘录
	if rng.randf() < 0.35:
		player.give("phone", 1)
	# 水杯 / 瓶装水
	if rng.randf() < 0.45:
		player.give("water_bottle", rng.randi_range(1, 2))
		got_drink = true
	# 双肩包：里面还能翻出两三样东西
	if rng.randf() < 0.22:
		player.give("backpack", 1)
		var junk_pool := ["water_bottle", "ration", "bandage", "paper_pen", "chalk"]
		for k in range(rng.randi_range(2, 3)):
			var junk: String = junk_pool[rng.randi() % junk_pool.size()]
			player.give(junk, 1)
			if junk == "water_bottle":
				got_drink = true
	# 钱包、家门钥匙：一点用都没有，可你舍不得扔
	if rng.randf() < 0.18:
		player.give("wallet", 1)
	if rng.randf() < 0.20:
		player.give("house_keys", 1)

	# 保底：至少带点能喝的，否则开局太硬
	if not got_drink:
		player.give("water_bottle", 1)

func _load_level(id: String) -> void:
	# 先把"正在进入"画上去，让出两帧确认它真的渲染出来了，再开始同步生成。
	# 否则生成期间玩家看到的是上一帧的定格画面，像程序卡死。
	get_tree().call_group("hud", "show_loading", L.t("loading_level") % Levels.title_of(id))
	await get_tree().process_frame
	await get_tree().process_frame
	if level and is_instance_valid(level):
		level.queue_free()
		await get_tree().process_frame
	if _level_scene == null:
		_level_scene = load("res://scripts/world/level.gd")
	level = _level_scene.new()
	var def := Levels.get_def(id)
	level.setup(def, Game.world_seed)
	add_child(level)
	# 空气层（浮尘 + 风）跟换层一起重建：每层的风强度由 def["wind"] 决定
	if air != null and is_instance_valid(air):
		air.queue_free()
	air = (load("res://scripts/world/air.gd") as GDScript).new()
	add_child(air)
	var cam: Node3D = null
	if player != null:
		cam = player.cam
	air.setup(def, cam)
	# 出生点清障：等物理空间注册完本层碰撞体后，把压在道具里的出生点挪开
	await get_tree().physics_frame
	# 这一帧里可能已经有人又调了一次 _load_level，旧 level 被 free。
	# 后面的 grade / spawn 全都挂在 level 上，直接退出，交给新的那次收尾。
	if not is_instance_valid(level):
		return
	level.ensure_spawn_clear()
	# 后处理参数按层走：颗粒/暗角/色偏都从 level.grade 取
	if post_fx != null:
		post_fx.apply_grade(level.grade)
	hum_cfg = def.get("anim", hum_cfg)
	Audio.ambience(def)
	Game.enter_level(id)
	player.global_position = level.get_spawn()
	player.velocity = Vector3.ZERO
	# 出生朝向由生成器决定：旅馆把玩家放在大楼梯脚下，背对楼梯面朝大堂。
	# 读档恢复位置时不覆盖，朝向留给存档里的值。
	if pending_restore_pos == Vector3.INF:
		player.yaw = level.spawn_yaw
		player.rotation.y = player.yaw
	# 读档恢复：continue_save 先于本函数的异步尾部跑完，直接在它里面摆位置
	# 会被这里覆盖成出生点（续档后瞬移回出生点的根因）。跟 /tp 一样走挂起恢复。
	if pending_restore_pos != Vector3.INF:
		player.global_position = pending_restore_pos
		pending_restore_pos = Vector3.INF
	_refresh_avatars()
	# 切层/读档完成后的自动存档（单人）：此时玩家已在最终落点，存出来的才是有效状态
	if not Net.connected and Game.in_game:
		Saves.save_game(player)
		# 存档要有明确反馈，不然玩家不知道切层时进度有没有保住
		Game.msg(L.t("autosaved"), Color(0.68, 0.78, 0.66, 0.9))
	# 如果这次切层是 /tp 触发的，落点要修正到玩家指定的坐标
	_ensure_rest_ui()
	if chat_ui != null:
		chat_ui.apply_pending_tp()
	get_tree().call_group("hud", "hide_loading")

## 探测者模式的层级跳跃面板。第一次打开才建，普通模式永远不建。
func open_level_picker() -> void:
	if not Game.is_spectator():
		return
	if level_picker == null:
		level_picker = (load("res://scripts/ui/level_picker.gd") as GDScript).new()
		add_child(level_picker)
	release_mouse()
	if player != null:
		player.set_ui_locked(true)
	level_picker.open()

func close_level_picker() -> void:
	if level_picker != null and level_picker.is_open():
		level_picker.close()
	if player != null:
		player.set_ui_locked(false)
	if not paused:
		capture_mouse()

## 面板里点了某一层。method 用 spectator：它不在出口表里，
## request_travel 会原样保留目标，不会被"可能通往"的概率改写。
func travel_from_picker(id: String) -> void:
	close_level_picker()
	request_travel(id, "spectator")

func request_travel(target: String, method := "noclip") -> void:
	if travel_lock or target == "":
		return
	# 概率判定：wiki 说"可能"就有概率。算法见 Levels.roll_exit_target：
	# 本层每个同 kind 出口各自按 chance 掷骰，命中的按 w 加权抽一个；
	# 全没中才退到邻接图。command 这类没有对应出口的 method 保留原目标。
	var roll := Levels.roll_exit_target(Game.level_id, method)
	if int(roll["matched"]) > 0:
		var picked := str(roll["target"])
		if picked != "":
			target = Game.resolve_exit_target(Game.level_id, {"to": picked})
		else:
			var fb := Levels.fallback_targets(Game.level_id)
			if not fb.is_empty():
				target = fb[randi() % fb.size()]
	travel_lock = true
	var cb := func():
		# 必须 await：_load_level 内部会先让出帧再同步生成整层，
		# 不 await 的话 fade_in 会在生成开始前就启动，冻在半透明状态，
		# 玩家看到的是"淡入到一半卡死"的定格画面。
		await _load_level(target)
		if method == "door":
			Audio.play_at_player("door/close_" + str(randi_range(1, 4)))
		if player != null and is_instance_valid(player):
			SubtitleFeed.say("sub_travel", player.global_position)
		get_tree().call_group("hud", "fade_in")
		await get_tree().create_timer(0.45).timeout
		travel_lock = false
	if method == "water":
		Audio.play_at_player("glitch/phase_" + str(randi_range(1, 5)), -20.0)
		get_tree().call_group("hud", "fade_out_water", cb)
	elif method == "fall":
		Audio.play_at_player("glitch/phase_" + str(randi_range(1, 5)), -20.0)
		get_tree().call_group("hud", "fade_out", cb, 0.25)
	else:
		if method == "noclip":
			# 走进切出点要有身体反馈：一声 glitch + 一下极短白闪，
			# 跟着黑屏。之前这里什么都没有，玩家经常不知道自己是怎么切层的。
			Audio.play_at_player("glitch/glitch_" + str(randi_range(1, 4)), -8.0)
			get_tree().call_group("hud", "flash", Color(0.95, 1.0, 0.95, 0.9), 0.08)
		get_tree().call_group("hud", "fade_out", cb, 0.18 if method == "noclip" else 0.25)

func _on_level_entered(_id: String) -> void:
	if player:
		Game.entry_pos = player.global_position
	run_levels[Game.level_id] = true
	# 自动存档挪到 _load_level 尾部（位置恢复之后再存）：
	# 这里在装载中途触发，玩家还站在原点附近，会把好档覆盖成垃圾坐标。

func _on_died(cause: String) -> void:
	get_tree().call_group("hud", "fade_in")
	death_count += 1
	_save_death_stats()
	var cause_txt := "..."
	match cause:
		"starve": cause_txt = L.t("death_cause_starve")
		"pain": cause_txt = L.t("death_cause_pain")
		"sanity": cause_txt = L.t("death_cause_sanity")
		_: cause_txt = L.tf("death_cause_entity", [cause]) if cause != "entity" and cause != "" else ""
	# 死亡代价先算好、先报出来：重生那一刻只是执行
	var lost_name := ""
	if not Game.is_creative() and not Game.is_spectator():
		pending_drop = _pick_drop_item() if respawn_drop_item else {}
		if not pending_drop.is_empty():
			lost_name = Items.display_name(str(pending_drop.get("id", "")))
	# 死亡画面的统计行：时长、层数、层名、收集、累计死亡、本次损失
	var stats := {
		"time": _fmt_run_time(run_time),
		"level_n": run_levels.size(),
		"level_names": " → ".join(run_levels.keys()),
		"items": run_collected,
		"deaths": death_count,
		"lost": lost_name,
	}
	menus.show_death(cause_txt, stats)

## 从背包随机挑一个非空槽，记录要掉的整槽内容（此时还不动背包）。
func _pick_drop_item() -> Dictionary:
	if player == null:
		return {}
	var flat: Array = player.get_inventory()
	var occupied: Array[int] = []
	for i in range(flat.size()):
		if not flat[i].is_empty():
			occupied.append(i)
	if occupied.is_empty():
		return {}
	var idx: int = occupied[randi() % occupied.size()]
	return {"idx": idx, "id": str(flat[idx].get("id", "")),
		"n": int(flat[idx].get("n", 1)), "meta": flat[idx].get("meta", {})}

## 秒数 -> "12:34"。
func _fmt_run_time(sec: float) -> String:
	var s := int(sec)
	return "%d:%02d" % [s / 60, s % 60]


func respawn(at_entry := false) -> void:
	menus.hide_all()
	if Game.is_spectator() or Game.is_creative():
		player.dead = false
	# 死亡代价：理智 -25，外加死亡时预选的整槽物品掉在死亡地点（可开关）。
	# 重生点可选：玩家自设过重生点（睡过床）默认回那里；
	# 死亡画面的「回到本层入口」按钮传 at_entry=true，直接回本层入口。
	# 不再重新生成整层——旧行为会重撒 initial_loot，
	# 死一次比找水还划算，纯负反馈。
	var drop_pos: Vector3 = player.global_position
	if not at_entry and Game.spawn_point != Vector3.INF and Game.spawn_level == Game.level_id:
		player.respawn(Game.spawn_point)
	elif level and is_instance_valid(level):
		# 回本层入口要直接用层生成器的入口：level.get_spawn() 会优先返回
		# 玩家自设的重生点，选"回本层入口"就会被绕回床边。
		player.respawn(level.player_spawn if at_entry else level.get_spawn())
	else:
		player.respawn(Game.entry_pos)
	if not Game.is_creative() and not Game.is_spectator():
		Game.add_stat("sanity", -25.0)
		if respawn_drop_item and not pending_drop.is_empty():
			_drop_preselected(drop_pos)
		pending_drop = {}
	paused = false
	menus.show_pause(false)

## 把死亡时预选的整槽物品从背包扣掉、落在指定位置。
func _drop_preselected(pos: Vector3) -> void:
	if player == null or level == null or not is_instance_valid(level):
		return
	if pending_drop.is_empty() or str(pending_drop.get("id", "")) == "":
		return
	var idx: int = int(pending_drop.get("idx", -1))
	var out: Dictionary = {}
	# 死亡期间背包不会变，槽位对不上就按物品 id 兜底扣一份
	if idx >= 0 and idx < player.inv_total_capacity() \
			and str(player.flat_item(idx).get("id", "")) == str(pending_drop.get("id", "")):
		out = player.take_at(idx, int(pending_drop.get("n", 1)))
	if out.is_empty():
		if player.take_item(str(pending_drop["id"]), 1):
			out = {"id": pending_drop["id"], "n": 1, "meta": pending_drop.get("meta", {})}
	if out.is_empty():
		return
	level.spawn_pickup(str(out["id"]), int(out["n"]),
		pos + Vector3(randf_range(-0.4, 0.4), 0.4, randf_range(-0.4, 0.4)),
		out.get("meta", {}))
	Game.msg(L.t("msg_respawn_drop") + " " + Items.display_name(str(out["id"])), Color(1, 0.75, 0.55))

func quit_to_menu(save: bool) -> void:
	# 回主菜单前必须把树解停，否则主菜单的按钮动画、跑马灯全是冻住的
	paused = false
	get_tree().paused = false
	if save and player and not Net.connected:
		Saves.save_game(player)
	if Net.connected:
		Net.close_game()
	if level and is_instance_valid(level):
		level.queue_free()
		level = null
	if player and is_instance_valid(player):
		player.queue_free()
		player = null
	Game.in_game = false
	Audio.ambience({"amb": "none"})
	for a in remote_root.get_children():
		a.queue_free()
	menus.show_main_menu()
	menus.show_dim(true)

func resume() -> void:
	paused = false
	menus.show_pause(false)
	if player:
		player.set_ui_locked(false)
	capture_mouse()

func mode_applied() -> void:
	_apply_mode_to_player()

func _apply_mode_to_player() -> void:
	if player == null:
		return
	if Game.is_creative():
		player.flying = true
	if Game.is_spectator():
		player.flying = true

# ------------------------------------------------------------------ 输入路由

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_F11 and not event.echo:
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		get_viewport().set_input_as_handled()
		return
	if not Game.in_game or player == null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.physical_keycode
		if kc == KEY_ESCAPE:
			# 延迟构建的 UI 可能还没就位（启动头一两秒），null 按未打开处理
			if level_picker != null and level_picker.is_open():
				close_level_picker()
				return
			if writer_ui != null and writer_ui.is_open():
				writer_ui.close_all()
				return
			if chat_ui != null and chat_ui.is_chat_open():
				chat_ui.close()
				return
			if inventory_ui != null and inventory_ui.is_open():
				inventory_ui.close()
				return
			if computer_ui != null and computer_ui.is_open():
				computer_ui.close_all()
				return
			if trade_ui != null and trade_ui.is_open():
				trade_ui.close_trade()
				return
			paused = not paused
			menus.show_pause(paused)
			if paused:
				# 暂停时锁住玩家：否则鼠标被重新捕获，视角会在菜单后面偷偷转
				player.set_ui_locked(true)
				release_mouse()
			else:
				capture_mouse()
			return
		if paused:
			return
		if _any_deferred_ui_open():
			var inv_open_keys: PackedInt32Array = Settings.binds.get("inventory", PackedInt32Array([KEY_E]))
			if inventory_ui != null and inventory_ui.is_open() and kc in inv_open_keys:
				inventory_ui.close()
			return
		# 探测者模式：Tab 直接选层。背包已经改成 E，Tab 空出来了；
		# 普通模式下这个键什么都不做——去哪一层该靠走，不是靠列表。
		if Game.is_spectator() and kc == KEY_TAB:
			open_level_picker()
			return
		var chat_key: int = Settings.primary_bind("chat", KEY_T)
		# 聊天键（默认 T），另外 **/** 也开聊天并预填斜杠 —— 这是通用习惯，
		# 玩家按 / 就是想打指令，不该毫无反应。
		if kc == chat_key or kc == KEY_SLASH:
			_ensure_rest_ui()
			release_mouse()
			chat_ui.open()
			if kc == KEY_SLASH:
				chat_ui.prefill("/")
			return
		# 互动默认是右键（鼠标键由 player 自己处理）；玩家把互动改到键盘上时在这里兜住。
		var inter_keys: PackedInt32Array = Settings.binds.get("interact", PackedInt32Array([MOUSE_BUTTON_RIGHT]))
		if kc in inter_keys:
			player.try_interact()
			return
		var inv_keys: PackedInt32Array = Settings.binds.get("inventory", PackedInt32Array([KEY_E]))
		if kc in inv_keys:
			_ensure_rest_ui()
			release_mouse()
			inventory_ui.open(false)
			return
		var mark_keys: PackedInt32Array = Settings.binds.get("mark_symbol", PackedInt32Array([KEY_R]))
		if kc in mark_keys:
			player.cycle_mark_symbol()
			return

# ------------------------------------------------------------------ 循环

func _process(delta: float) -> void:
	# _tick_hum(delta)
	if not Game.in_game or player == null:
		return
	# ---- 真暂停 ----
	# 以前 paused 只挡输入，理智、饥饿、实体照跑，玩家会死在菜单里。
	# 现在只要任何阻塞界面开着，就把整棵树停住（get_tree().paused）：
	# 玩家/层级/实体是 INHERIT，跟着停；UI 和 Audio 是 ALWAYS，照常响应。
	# 每帧统一裁决，谁开谁关界面都不用记得配对恢复。
	# 聊天是例外：打字时世界照跑，这是联机游戏的常规风险。
	# 联机时也不暂停：服务器不会等你，客户端暂停只会造成位置漂移。
	var ui_block: bool = paused or _any_deferred_ui_open()
	get_tree().paused = ui_block and not Net.connected
	# 本次存活时长：暂停和死亡时都不走表
	if not player.dead and not get_tree().paused:
		run_time += delta
	# 互动提示
	if not paused and (chat_ui == null or not chat_ui.is_chat_open()):
		var info: Dictionary = player.interact_info()
		hud.set_interact_info(str(info.get("icon", "")), str(info.get("text", "")), str(info.get("key", "")))
	else:
		hud.set_interact_info("", "")
	# 理智归零 → 死亡
	if Game.sanity <= 0.0 and not player.dead and not Game.is_creative() and not Game.is_spectator():
		player.die("sanity", "")
	# 自动存档
	if not Net.connected and Game.in_game:
		autosave_t += delta
		if autosave_t > 60.0:
			autosave_t = 0.0
			Saves.save_game(player)
	# 头像可见性刷新
	if Net.connected and randf() < delta * 2.0:
		_refresh_avatars_visibility()

func _tick_hum(delta: float) -> void:
	if hum_pb == null:
		return
	var avail: int = hum_pb.get_frames_available()
	var freq := float(hum_cfg.get("freq", 108.0))
	if freq <= 0.0:
		freq = 40.0
	var gain := float(hum_cfg.get("gain", 0.03)) * 3.0
	var noise_amt := float(hum_cfg.get("noise", 0.012)) * 1.6
	var wave := int(hum_cfg.get("wave", 1))
	var sr := 22050.0
	for i in range(avail):
		hum_phase += freq / sr * TAU
		if hum_phase > TAU:
			hum_phase -= TAU
		var s := 0.0
		match wave:
			0: s = sin(hum_phase)
			1: s = asin(sin(hum_phase)) * 0.9
			2: s = sin(hum_phase) + 0.5 * sin(hum_phase * 2.0) + 0.25 * sin(hum_phase * 3.0)
			_: s = 1.0 if sin(hum_phase) > 0.0 else -1.0
		s = s * gain + (randf() * 2.0 - 1.0) * noise_amt
		# 缓慢呼吸
		s *= 0.85 + 0.15 * sin(Time.get_ticks_msec() / 1000.0 * 0.6)
		hum_pb.push_frame(Vector2(s, s))

# ------------------------------------------------------------------ 合成格（供 inventory_ui 取用）

# ------------------------------------------------------------------ 书写回调

func writer_done(mode: String, text: String) -> void:
	if player == null:
		return
	if text.strip_edges() == "":
		return
	match mode:
		"paper":
			if player.take_item("paper_pen", 1):
				player.give("paper_note", 1, {"text": text})
				Game.msg(L.t("msg_note_taken"), Color(0.8, 0.9, 1))
		"sticky":
			var hit: Dictionary = player.wall_hit(2.6)
			if hit.is_empty():
				Game.msg(L.t("writer_no_wall"), Color(1, 0.8, 0.6))
				return
			if player.take_item("sticky_note", 1):
				if level:
					level.add_sticky_note(text, hit["position"], hit["normal"])
				Game.msg(L.t("msg_note_taken"), Color(0.8, 0.9, 1))

func get_craft_grid(in_table: bool) -> Array:
	return craft_grids["table" if in_table else "small"]

func set_craft_slot(in_table: bool, idx: int, val: Dictionary) -> void:
	var g: Array = craft_grids["table" if in_table else "small"]
	if idx >= 0 and idx < g.size():
		g[idx] = val

# ------------------------------------------------------------------ 联机 / 物品移除 / 形象

func loot_taken(uid: int) -> void:
	if Net.connected:
		Net.rpc("_loot_gone", uid)
	remove_loot(uid)

func remove_loot(uid: int) -> void:
	if level == null:
		return
	# 具体查找交给 level：分块层的掉落埋在 ChunkStreamer 子树里，
	# 在 main 这层只扫直接子节点会永远找不到。
	level.remove_loot(uid)

func _refresh_avatars() -> void:
	if level == null:
		return
	# 移除离线者
	for id in Net.remote_avatars.keys():
		if not Net.peers.has(id):
			var av = Net.remote_avatars[id]
			if is_instance_valid(av):
				av.queue_free()
			Net.remote_avatars.erase(id)
	# 新进者
	for id in Net.peers.keys():
		if not Net.remote_avatars.has(id):
			var av2 = load("res://scripts/player/remote_avatar.gd").create(Net.peers[id]["name"])
			remote_root.add_child(av2)
			Net.remote_avatars[id] = av2
	_refresh_avatars_visibility()

func _refresh_avatars_visibility() -> void:
	if Net.connected and not Net.is_server:
		# 客户端的可见性由远端 set_target 按层控制
		return
	for id in Net.remote_avatars.keys():
		var av = Net.remote_avatars[id]
		if is_instance_valid(av):
			av.visible = Net.peers.get(id, {}).get("level", "") == Game.level_id

func ensure_avatar(id: int):
	if not Net.remote_avatars.has(id) or not is_instance_valid(Net.remote_avatars.get(id)):
		var av = load("res://scripts/player/remote_avatar.gd").create(str(Net.peers.get(id, {}).get("name", ("玩家%d" if Settings.language == "zh" else "Wanderer%d") % id)))
		remote_root.add_child(av)
		Net.remote_avatars[id] = av
	return Net.remote_avatars[id]

# ------------------------------------------------------------------ 拾取回调（Pickups 用 call_group("game","loot_taken")）

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if Game.in_game and player and not Net.connected:
			Saves.save_game(player)
		get_tree().quit()
