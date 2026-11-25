extends Node
## 存档：单人世界状态存 user://saves/<名>.json。

const DIR := "user://saves"

func save_dir_exists() -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	return true

func list_saves() -> Array:
	save_dir_exists()
	var out := []
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".json"):
			out.append(f.get_basename())
	return out

## 最近修改过的存档名；没有存档返回空串。
## 主菜单的"继续游戏"只留一个按钮，点下去就是接着上次玩的那一局。
func latest_save() -> String:
	var best := ""
	var best_t := -1.0
	for n in list_saves():
		var t := FileAccess.get_modified_time("%s/%s.json" % [DIR, n])
		if t > best_t:
			best_t = t
			best = str(n)
	return best

func save_game(player: Node3D) -> bool:
	save_dir_exists()
	var inv_state := {}
	if player and player.has_method("get_inv_state"):
		inv_state = player.get_inv_state()
	var data := {
		"world_name": Game.world_name,
		"seed": Game.world_seed,
		"difficulty": Game.difficulty,
		"mode": Game.game_mode,
		"level": Game.level_id,
		"explored": Game.explored.keys(),
		# 分块层的动态状态。uid 是 44 位整数，写进 JSON 时用字符串，
		# 避免别的语言/版本解析成大浮点后丢精度。
		"chunk_loot_taken": _uid_state_to_json(Game.chunk_loot_taken),
		"chunk_fixtures_used": _uid_state_to_json(Game.chunk_fixtures_used),
		"hp": Game.hp, "hunger": Game.hunger, "sanity": Game.sanity,
		"stamina": Game.stamina, "infection": Game.infection,
		# 皇家口粮的增益还在倒计时，读档后要继续生效，不能白吃
		"buff_time": Game.buff_time,
		"pos": null, "spawn": null,
		# 槽位字典：{槽位: {container: 容器id 或 "", items: [...]}}
		"inv": inv_state,
		"time": Time.get_unix_time_from_system(),
		"vfs": VFS.to_dict() if get_node_or_null("/root/VFS") else {},
	}
	if player:
		# 兜底：玩家还没被摆到出生点/恢复位（仍在原点附近）时不落盘，
		# 防止把未初始化的坐标写进存档
		if player.global_position.length() < 0.001:
			return false
		data["pos"] = [player.global_position.x, player.global_position.y, player.global_position.z]
	if Game.spawn_point != Vector3.INF:
		data["spawn"] = [Game.spawn_point.x, Game.spawn_point.y, Game.spawn_point.z]
		data["spawn_level"] = Game.spawn_level
	var f := FileAccess.open(DIR + "/" + Game.world_name + ".json", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true

func load_game(wname: String) -> Dictionary:
	var f := FileAccess.open(DIR + "/" + wname + ".json", FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var v = JSON.parse_string(txt)
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return v

## 读档兼容：新档的 inv 是槽位字典，旧档的 inventory 是扁平数组。
## 旧档里的 pack_worn 已经废弃，直接忽略。
func saved_inventory(data: Dictionary):
	if typeof(data.get("inv", null)) == TYPE_DICTIONARY:
		return data["inv"]
	return data.get("inventory", [])

func delete_save(wname: String) -> void:
	var p := DIR + "/" + wname + ".json"
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)

## 层 id -> { uid: true } 转成层 id -> [条目]，按 uid 排序保证存档稳定。
##
## 条目有两种：
##   - 字符串 uid：只表示"这条处理过了"（补给捡过、柜子搜过）。
##   - 字典 {"uid","used","items"}：柜子里存了东西，内容要一起存。
## 以前只存 uid，读档后柜子会变成一个空壳——玩家放进去的货全没了。
func _uid_state_to_json(table: Dictionary) -> Dictionary:
	var out := {}
	for lid in table.keys():
		var arr: Array = []
		var inner = table[lid]
		if typeof(inner) == TYPE_DICTIONARY:
			for uid in inner.keys():
				var v = inner[uid]
				if v is Dictionary:
					arr.append({
						"uid": str(uid),
						"used": bool(v.get("used", true)),
						"items": _shelf_items_to_json(v.get("items", [])),
					})
				else:
					arr.append(str(uid))
		arr.sort_custom(func(a, b): return _uid_entry_key(a) < _uid_entry_key(b))
		out[str(lid)] = arr
	return out

## 排序用的键。条目有字符串也有字典，不能直接比大小。
func _uid_entry_key(entry) -> String:
	if entry is Dictionary:
		return str(entry.get("uid", ""))
	return str(entry)

## 柜内清单：每一格是 {"id","n"} 或 null（空位）。原样存、原样读回。
func _shelf_items_to_json(items) -> Array:
	var out: Array = []
	if typeof(items) != TYPE_ARRAY:
		return out
	for it in items:
		if it is Dictionary:
			out.append({"id": str(it.get("id", "")), "n": int(it.get("n", 1))})
		else:
			out.append(null)
	return out

## 旧存档没有这两个字段，读出来就是空表；有一层坏了也不影响其他层。
## 条目是字符串 = 老格式（只表示"处理过"）；是字典 = 带着柜内清单的新格式。
func _uid_state_from_json(raw) -> Dictionary:
	var out := {}
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	for lid in raw.keys():
		var inner := {}
		var arr = raw[lid]
		if typeof(arr) == TYPE_ARRAY:
			for s in arr:
				if s is Dictionary:
					inner[int(str(s.get("uid", "0")))] = {
						"used": bool(s.get("used", true)),
						"items": _shelf_items_from_json(s.get("items", [])),
					}
				else:
					inner[int(str(s))] = true
		out[str(lid)] = inner
	return out

func _shelf_items_from_json(raw) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for it in raw:
		if it is Dictionary:
			out.append({"id": str(it.get("id", "")), "n": int(it.get("n", 1))})
		else:
			out.append(null)
	return out

func apply_loaded(data: Dictionary) -> void:
	Game.world_name = str(data.get("world_name", "world"))
	Game.world_seed = int(data.get("seed", 0))
	Game.difficulty = str(data.get("difficulty", "normal"))
	Game.game_mode = str(data.get("mode", "survival"))
	Game.level_id = str(data.get("level", "L0"))
	Game.hp = float(data.get("hp", 100.0))
	Game.hunger = float(data.get("hunger", 100.0))
	Game.sanity = float(data.get("sanity", 100.0))
	Game.stamina = float(data.get("stamina", 100.0))
	Game.infection = float(data.get("infection", 0.0))
	# 旧存档没有 buff_time，按 0 处理（没有增益）
	Game.buff_time = float(data.get("buff_time", 0.0))
	Game.explored = {}
	var ex = data.get("explored", [])
	if typeof(ex) == TYPE_ARRAY:
		for lid in ex:
			Game.explored[str(lid)] = true
	Game.explored[Game.level_id] = true
	Game.chunk_loot_taken = _uid_state_from_json(data.get("chunk_loot_taken", {}))
	Game.chunk_fixtures_used = _uid_state_from_json(data.get("chunk_fixtures_used", {}))
	var sp = data.get("spawn")
	if sp != null and sp.size() == 3:
		Game.spawn_point = Vector3(sp[0], sp[1], sp[2])
		# 旧存档没有 spawn_level：把床位归到存档所在层，读档后本层仍可用；
		# 跨层时会因层级不符而被忽略，避免刷进旧层坐标
		Game.spawn_level = str(data.get("spawn_level", Game.level_id))
	else:
		Game.spawn_point = Vector3.INF
		Game.spawn_level = ""
	if get_node_or_null("/root/VFS"):
		if data.has("vfs") and typeof(data["vfs"]) == TYPE_DICTIONARY:
			VFS.from_dict(data["vfs"])
		else:
			VFS.reset_to_initial()
	Game.in_game = true
