extends Node
## 全局游戏状态与事件总线。

signal stat_changed          # 数值变化（hp/hunger/sanity 等）
signal message(text, color)  # HUD 提示
signal level_entered(id)     # 进入层级（卡片标题）
signal died(cause)
signal mode_changed
signal gamerule_changed

var world_seed := 0
var world_name := ""
var difficulty := "normal"     # peaceful|easy|normal|hard
var game_mode := "survival"    # survival|creative|spectator
var level_id := "L0"
var explored := {}             # 到过的层 id -> true（跨会话随存档持久化）
## 分块层的动态状态：层 id -> { uid: true }。uid 由块坐标 + 数组下标确定，
## 所以重进同一块能认出"这瓶水已经捡过了"。
var chunk_loot_taken := {}
var chunk_fixtures_used := {}
var entry_pos := Vector3.ZERO  # 当前层的进入点（重生用）
var spawn_point := Vector3.ZERO # 玩家设定过的重生点（床位）
var spawn_level := ""           # 该重生点所在的层级（空 = 没有/未知），跨层时据此判断坐标是否仍有效

# 玩家数值（服务器/单机为准）
var hp := 100.0
var hunger := 100.0
var sanity := 100.0
var stamina := 100.0
var buff_time := 0.0           # 超级杏仁水
var infection := 0.0           # 派对客感染 0..100

var in_game := false
var is_multi := false
var world_mode := "survival"   # 世界的模式（客户端加入时同步这个，不是本机 game_mode）
var dedicated := false         # 专用服务器模式：本地没有真正的玩家
var starting_items_given := false   # 初始装备只发一次（重生/读档不重复发）
var _empty_pool_warned := false     # 随机层池为空只警告一次，避免每帧刷屏

func diff_scale_dmg() -> float:
	match difficulty:
		"peaceful": return 0.0
		"easy": return 0.6
		"normal": return 1.0
		"hard": return 1.6
	return 1.0

func diff_scale_spawn() -> float:
	match difficulty:
		"peaceful": return 0.0
		"easy": return 0.6
		"normal": return 1.0
		"hard": return 1.5
	return 1.0

func diff_scale_sanity() -> float:
	match difficulty:
		"peaceful": return 0.5
		"easy": return 0.8
		"normal": return 1.0
		"hard": return 1.3
	return 1.0

func is_creative() -> bool: return game_mode == "creative"
func is_spectator() -> bool: return game_mode == "spectator"
func is_dedicated() -> bool: return dedicated

func set_mode(m: String) -> void:
	game_mode = m
	mode_changed.emit()
	msg(tr2("cmd_set"))

func new_world(seed: int, diff: String, mode: String, wname := "") -> void:
	world_seed = seed
	difficulty = diff
	game_mode = mode
	world_mode = mode   # 世界设定的模式；专用服务器本地是旁观者，但发给客户端的是这个
	world_name = wname if wname != "" else str(seed)
	level_id = "L0"
	explored = {}
	chunk_loot_taken = {}
	chunk_fixtures_used = {}
	hp = 100.0; hunger = 100.0; sanity = 100.0; stamina = 100.0
	buff_time = 0.0; infection = 0.0
	spawn_point = Vector3.INF
	spawn_level = ""
	in_game = true
	starting_items_given = false    # 新世界重新发一次初始装备
	if get_node_or_null("/root/VFS"):
		VFS.reset_to_initial()

func respawn_stats() -> void:
	hp = 100.0; hunger = 90.0; sanity = 60.0; stamina = 100.0
	buff_time = 0.0; infection = 0.0
	stat_changed.emit()

func add_stat(k: String, v: float) -> void:
	match k:
		"hp": hp = clampf(hp + v, 0.0, 100.0)
		"hunger": hunger = clampf(hunger + v, 0.0, 100.0)
		"sanity": sanity = clampf(sanity + v, 0.0, 100.0)
		"stamina": stamina = clampf(stamina + v, 0.0, 100.0)
	stat_changed.emit()

func msg(t2: String, col := Color(1, 1, 1)) -> void:
	message.emit(t2, col)

func enter_level(id: String) -> void:
	level_id = id
	explored[id] = true
	level_entered.emit(id)

func tr2(key: String) -> String:
	return L.t(key)

func pick_weighted(exits: Array) -> Dictionary:
	var total := 0.0
	for e in exits:
		total += float(e.get("w", 1))
	if total <= 0.0:
		return {}
	var roll := randf() * total
	for e in exits:
		roll -= float(e.get("w", 1))
		if roll <= 0.0:
			return e
	return exits[exits.size() - 1]

## 从层池里随机取一层。池子被过滤空时取模会除零，
## 回退到 L0（唯一保证存在的入口层），并只警告一次。
func _pick_from_pool(pool: Array) -> String:
	if pool.is_empty():
		if not _empty_pool_warned:
			_empty_pool_warned = true
			push_warning("[Game] 随机层池为空，回退到 L0")
		return "L0"
	return str(pool[randi() % pool.size()])

func resolve_exit_target(from_id: String, ex: Dictionary) -> String:
	# ANY: Level 11 的 hub 特性；RANDOM: Level ! 的随机；DOORS: Hub 门由交互处理
	var to := str(ex.get("to", ""))
	if to == "ANY":
		var pool := Levels.all_ids(false)
		pool.erase(from_id)
		return _pick_from_pool(pool)
	if to == "RANDOM":
		var pool := Levels.all_ids(true)
		pool.erase(from_id)
		pool.erase("LEX")
		return _pick_from_pool(pool)
	if to == "SAFE":
		# Blanche 的出口只送安全层；原页写的是「任选一个安全层级」。
		var safe := []
		for lid in Levels.all_ids(false):
			if int(Levels.get_def(lid).get("cls", -1)) in [0, 1, 2]:
				safe.append(lid)
		safe.erase(from_id)
		return _pick_from_pool(safe)
	return to
