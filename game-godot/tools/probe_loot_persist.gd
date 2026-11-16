extends SceneTree
## 分块层补给/容器持久化探针：
##   1) 块内每个掉落的 loot_uid 由块坐标 + 数组下标确定
##   2) 模拟拾取后 uid 记进 Game.chunk_loot_taken
##   3) 强制卸载并重建同一块：已拾取的不再出现，没拾取的还在
##   4) 搜刮过的固定容器重建后保持空壳（拿走整件的保持消失）
## 用法：godot --headless --path . --script res://tools/probe_loot_persist.gd

## 与 chunk_streamer.CHUNK_UID_BASE 一致。这里不 preload 那个脚本：
## --script 加载期编译依赖脚本时还看不到 autoload 全局名，会连累 pickup.gd。
const UID_BASE := 1 << 44
## 地上散落物用另一段 uid（chunk_streamer.CLUTTER_UID_BASE）。
## 它们不算"块里的补给"：升格成节点要看玩家离得多近，卸载重建的那一刻
## 还没轮到升格，数量天然对不上。散落物的持久化由 probe_clutter.gd 单独验。
const CLUTTER_UID_BASE := 1 << 45

var _lv: Node3D = null
var _cm = null
var _player: Node3D = null
var _def := {}
var _fails := 0
var _stage := 0
var _frames := 0
var _rows: Array = []
var _total_pre := 0
var _total_picked := 0
var _total_reload := 0
var _uid_ok := true

func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		_fails += 1

func _loot_map(holder: Node) -> Dictionary:
	var out := {}
	_walk_loot(holder, out)
	return out

func _walk_loot(node: Node, out: Dictionary) -> void:
	for c in node.get_children():
		if c.has_meta("loot_uid"):
			var uid := int(c.get_meta("loot_uid"))
			if uid >= UID_BASE and uid < CLUTTER_UID_BASE:
				out[uid] = c
		_walk_loot(c, out)

func _count_fixtures(holder: Node) -> int:
	var n := 0
	for c in holder.get_children():
		if c.get("used") != null:
			n += 1
	return n

func _find_fixture_at(holder: Node, pos: Vector3) -> Node:
	for c in holder.get_children():
		if c.get("used") == null:
			continue
		if (c as Node3D).position.distance_to(pos) < 0.01:
			return c
	return null

func _test_chunk(c: Vector2i) -> void:
	var info: Dictionary = _cm.active.get(c, {})
	var holder: Node3D = info.get("node")
	if holder == null:
		_ok(false, "chunk %s active" % str(c))
		return
	var before := _loot_map(holder)
	var ids: Array = before.keys()
	ids.sort()
	var picks: Array = ids.slice(0, mini(2, ids.size()))
	for uid in ids:
		if int(uid) < UID_BASE or int(uid) >= (1 << 53):
			_uid_ok = false
	# 联机校验走的是 net.gd 的递归查找，确认它能钻进 ChunkStreamer 子树。
	if not ids.is_empty():
		var net = root.get_node_or_null("Net")
		if net != null:
			_ok(net._find_loot_uid(_lv, int(ids[0])) != null,
				"net finder reaches chunk loot @%s" % str(c))

	# 固定容器：真实调一次 interact，验证 searched 信号把 uid 记进状态。
	var fx_uid := -1
	var fx_pos := Vector3.ZERO
	var fx_remove := false
	var fx_before := _count_fixtures(holder)
	for child in holder.get_children():
		if child.has_meta("fixture_uid"):
			fx_uid = int(child.get_meta("fixture_uid"))
			fx_pos = (child as Node3D).position
			fx_remove = bool(child.get("remove_on_take"))
			child.interact(_player)
			break
	if fx_uid >= 0:
		_ok(_cm._fixture_state().has(fx_uid), "fixture uid=%d searched recorded" % fx_uid)

	for uid in picks:
		_lv.remove_loot(int(uid))
	var post := before.size() - picks.size()

	_cm._unload_chunk(c)
	# 卸载后 holder 会回对象池（节点仍然有效），从 active 里消失才算卸载。
	var freed: bool = not _cm.active.has(c) and (not is_instance_valid(holder) or not holder.visible)
	_cm._build_chunk(c)
	var holder2: Node3D = _cm.active[c]["node"]
	var after := _loot_map(holder2)

	var picked_back := 0
	for uid in picks:
		if after.has(int(uid)):
			picked_back += 1
	var lost := 0
	for uid in ids:
		if picks.has(int(uid)):
			continue
		if not after.has(int(uid)):
			lost += 1

	_ok(freed, "chunk %s unloaded" % str(c))
	_ok(picked_back == 0, "chunk %s picked stay gone (%d)" % [str(c), picked_back])
	_ok(after.size() == post, "chunk %s reload %d == %d" % [str(c), after.size(), post])
	_ok(lost == 0, "chunk %s unpicked rebuilt (%d lost)" % [str(c), lost])

	if fx_uid >= 0:
		var found := _find_fixture_at(holder2, fx_pos)
		if fx_remove:
			_ok(found == null, "chunk %s extinguisher stays taken" % str(c))
			_ok(_count_fixtures(holder2) == fx_before - 1,
				"chunk %s fixture count %d -> %d" % [str(c), fx_before, _count_fixtures(holder2)])
		else:
			_ok(found != null, "chunk %s fixture rebuilt" % str(c))
			if found != null:
				_ok(bool(found.get("used")) and not bool(found.get("enabled")),
					"chunk %s fixture stays searched" % str(c))

	_rows.append([
		"(%d,%d)" % [c.x, c.y], before.size(), post, after.size(),
		fx_uid >= 0,
	])
	_total_pre += before.size()
	_total_picked += picks.size()
	_total_reload += after.size()

func _process(_delta: float) -> bool:
	if _stage == 0:
		_stage = 1
		var lv_db = root.get_node_or_null("Levels")
		_def = lv_db.get_def("L0")
		_lv = Node3D.new()
		_lv.set_script(load("res://scripts/world/level.gd"))
		_lv.setup(_def, 20261026)
		root.add_child(_lv)
		_cm = _lv.chunk_mgr
		_ok(_cm != null, "chunk_mgr created")
		if _cm == null:
			quit(1)
			return true
		_player = Node3D.new()
		_player.name = "ProbePlayer"
		var ps := GDScript.new()
		ps.source_code = """extends Node3D
var dead := false
func get_camera_pos() -> Vector3:
	return global_position + Vector3(0, 1.6, 0)
func get_camera_forward() -> Vector3:
	return Vector3(0, 0, -1)
func get_speed2d() -> float:
	return 0.0
func is_looking_at(_p: Vector3, _dot := 0.0) -> bool:
	return true
func give(_id: String, _n: int, _meta := {}) -> int:
	return 0
"""
		ps.reload()
		_player.set_script(ps)
		_player.add_to_group("player")
		root.add_child(_player)
		_player.global_position = _lv.get_spawn()
		return false

	if _stage == 1:
		# 等 20 帧把 5×5 窗口填满，9 块与 25 块都测。
		_frames += 1
		if _frames < 20:
			return false
		_stage = 2
		return false

	if _stage == 2:
		_stage = 3
		var coords: Array = _cm.active.keys()
		coords.sort_custom(func(a, b): return a.x * 10000 + a.y < b.x * 10000 + b.y)
		_ok(coords.size() == 25, "window filled = %d" % coords.size())
		for c in coords:
			_test_chunk(c)
		print("")
		print("  块坐标      拾取前   拾取后   重载后   容器")
		for r in _rows:
			print("  %-10s  %5d   %5d   %5d   %s" %
				[r[0], int(r[1]), int(r[2]), int(r[3]), "有" if bool(r[4]) else "-"])
		print("")
		print("  totals: pre=%d picked=%d reload=%d (pre-picked=%d)" %
			[_total_pre, _total_picked, _total_reload, _total_pre - _total_picked])
		_ok(_uid_ok, "chunk uids inside [2^44, 2^53)")
		_ok(_total_reload == _total_pre - _total_picked, "totals match")
		_ok(_total_picked > 0, "picked something (%d)" % _total_picked)
		print("PROBE loot_persist %s" % ("PASS" if _fails == 0 else "FAIL"))
		_lv.free()
		quit(0 if _fails == 0 else 1)
		return true
	return true
