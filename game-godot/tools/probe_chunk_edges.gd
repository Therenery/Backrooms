extends SceneTree
## 边界一致性探针：随机抽 200 条块与块之间的接缝，验证两侧算出的
## 门洞位置、墙体开合、可达性完全一致。
##
## 用法：godot --headless --path . --script res://tools/probe_chunk_edges.gd
## 可选用户参数：-- --level L3（默认 L0）
## 退出码 0 = 全部通过。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")

var done := false
var fails := 0

func _ok(cond: bool, msg: String) -> void:
	if not cond:
		print("  FAIL ", msg)
		fails += 1

func _same_gates(a, b) -> bool:
	var pa: PackedInt32Array = a
	var pb: PackedInt32Array = b
	if pa.size() != pb.size():
		return false
	for i in range(pa.size()):
		if pa[i] != pb[i]:
			return false
	return true

func _process(_delta: float) -> bool:
	if done:
		return true
	done = true
	# 支持指定层（默认 L0，保持原有行为）。
	var uargs := OS.get_cmdline_user_args()
	var level_id := "L0"
	var ui := uargs.find("--level")
	if ui >= 0 and ui + 1 < uargs.size():
		level_id = str(uargs[ui + 1])
	var def: Dictionary = root.get_node("Levels").get_def(level_id)
	var seed := 20261026
	# 固定随机序列，保证每次跑的是同一批接缝（探针自己也要可复现）。
	var h := 0x1234567
	var cases := 200
	var checked := 0
	var bad := 0
	var total_gates := 0
	var terrain_checks := 0
	var max_h_diff := 0.0
	var axis_count := [0, 0]
	for i in range(cases):
		h = (h * 1103515245 + 12345) & 0x7FFFFFFF
		var axis := (h >> 8) & 1
		h = (h * 1103515245 + 12345) & 0x7FFFFFFF
		var ex := ((h >> 8) % 400) - 200
		h = (h * 1103515245 + 12345) & 0x7FFFFFFF
		var ez := ((h >> 8) % 400) - 200
		axis_count[axis] += 1
		var a: Vector2i
		var b: Vector2i
		var side_a: int
		var side_b: int
		if axis == 1:
			# 南北接缝：A 在 (ex, ez)，B 在 (ex, ez+1)
			a = Vector2i(ex, ez)
			b = Vector2i(ex, ez + 1)
			side_a = Grid.SIDE_S
			side_b = Grid.SIDE_N
		else:
			# 东西接缝：A 在 (ex, ez)，B 在 (ex+1, ez)
			a = Vector2i(ex, ez)
			b = Vector2i(ex + 1, ez)
			side_a = Grid.SIDE_E
			side_b = Grid.SIDE_W
		var da = Gen.build(def, seed, a.x, a.y)
		var db = Gen.build(def, seed, b.x, b.y)
		var ga: PackedInt32Array = da.boundary_gates[side_a]
		var gb: PackedInt32Array = db.boundary_gates[side_b]
		checked += 1
		total_gates += ga.size()
		# 室外层额外核对共享边上的高度场、洞顶与地表类型。
		# 两块在同一条边上必须采到同一批世界点，任何一个厘米级差异都会露缝。
		if da.has_terrain() and db.has_terrain():
			terrain_checks += 1
			var n: int = Data.TERRAIN_N
			for k in range(n):
				var ha: float = 0.0
				var hb: float = 0.0
				var ca: float = 0.0
				var cb: float = 0.0
				var sa: int = 0
				var sb: int = 0
				if axis == 1:
					# A 的南边界（j=17）与 B 的北边界（j=1）
					ha = da.terrain[17 * n + k]
					hb = db.terrain[1 * n + k]
					sa = da.surface[17 * n + k]
					sb = db.surface[1 * n + k]
					if not da.ceil_terrain.is_empty() and not db.ceil_terrain.is_empty():
						ca = da.ceil_terrain[17 * n + k]
						cb = db.ceil_terrain[1 * n + k]
				else:
					# A 的东边界（i=17）与 B 的西边界（i=1）
					ha = da.terrain[k * n + 17]
					hb = db.terrain[k * n + 1]
					sa = da.surface[k * n + 17]
					sb = db.surface[k * n + 1]
					if not da.ceil_terrain.is_empty() and not db.ceil_terrain.is_empty():
						ca = da.ceil_terrain[k * n + 17]
						cb = db.ceil_terrain[k * n + 1]
				var dh := absf(ha - hb)
				var dc := absf(ca - cb)
				max_h_diff = maxf(max_h_diff, maxf(dh, dc))
				if dh > 0.0001 or dc > 0.0001:
					bad += 1
					print("  FAIL terrain seam axis=%d (%d,%d) k=%d dh=%.6f dc=%.6f" %
						[axis, ex, ez, k, dh, dc])
					break
				if sa != sb:
					bad += 1
					print("  FAIL surface seam axis=%d (%d,%d) k=%d %d vs %d" %
						[axis, ex, ez, k, sa, sb])
					break
		if not _same_gates(ga, gb):
			bad += 1
			print("  FAIL gates differ at axis=%d (%d,%d): %s vs %s" %
				[axis, ex, ez, str(ga), str(gb)])
			continue
		if ga.size() < 2:
			bad += 1
			print("  FAIL too few gates at axis=%d (%d,%d): %d" % [axis, ex, ez, ga.size()])
			continue
		for idx in ga:
			# 两侧的墙都必须真的开在这一格上
			var wall_a: bool
			var wall_b: bool
			if axis == 1:
				wall_a = da.has_wall_h(idx, Grid.CHUNK_CELLS)
				wall_b = db.has_wall_h(idx, 0)
			else:
				wall_a = da.has_wall_v(Grid.CHUNK_CELLS, idx)
				wall_b = db.has_wall_v(0, idx)
			if wall_a or wall_b:
				bad += 1
				print("  FAIL wall still solid at axis=%d (%d,%d) idx=%d a=%s b=%s" %
					[axis, ex, ez, idx, str(wall_a), str(wall_b)])
			# 门洞必须能从块内部走到中心，否则就是死洞
			if not da.gate_reaches_center(side_a, idx):
				bad += 1
				print("  FAIL gate %d unreachable in A axis=%d (%d,%d)" % [idx, axis, ex, ez])
			if not db.gate_reaches_center(side_b, idx):
				bad += 1
				print("  FAIL gate %d unreachable in B axis=%d (%d,%d)" % [idx, axis, ex, ez])
		# 反过来的两个方向：A 的北门 = (ex, ez-1) 的南门
		var c := Vector2i(ex, ez - 1) if axis == 1 else Vector2i(ex - 1, ez)
		var dc = Gen.build(def, seed, c.x, c.y)
		var gc: PackedInt32Array = dc.boundary_gates[Grid.SIDE_S if axis == 1 else Grid.SIDE_E]
		if not _same_gates(da.boundary_gates[Grid.SIDE_N if axis == 1 else Grid.SIDE_W], gc):
			bad += 1
			print("  FAIL reverse edge mismatch at axis=%d (%d,%d)" % [axis, ex, ez])

	_ok(bad == 0, "%d edges, %d bad" % [checked, bad])
	print("[edges] level=%s edges=%d axis_ns=%d axis_ew=%d gates=%d avg_gates=%.2f terrain=%d max_h_diff=%.6f bad=%d" %
		[level_id, checked, axis_count[1], axis_count[0], total_gates,
		float(total_gates) / float(maxi(checked, 1)), terrain_checks, max_h_diff, bad])
	print("PROBE edges %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)
	return true
