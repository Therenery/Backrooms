extends SceneTree
## 迷宫四层验收探针：L0B / L2 / L21 / L6。
##
## 每个层跑五项：
##   1. 确定性：同种子同坐标逐字节一致，换种子不同，门洞可达中心；
##   2. 重复率：2000 块布局签名去重；
##   3. 接缝：200 条随机接缝，两侧门洞/墙体/可达性/反向边一致；
##   4. 连通性：50×50 块（最多 160000 格）从 (0,0) 中心洪泛；
##   5. L6 额外：no_flash、纯黑环境（曝光/背景/雾/环境光）、灯数。
##
## 用法：
##   godot --headless --path . --script res://tools/probe_maze_all.gd
##   godot --headless --path . --script res://tools/probe_maze_all.gd -- --level L6

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")

const SEED := 20261026
const UNIQ_N := 2000
const SEAM_N := 200
const SIDE := 50

var done := false

func _process(_delta: float) -> bool:
	if done:
		return true
	done = true
	var db = root.get_node_or_null("Levels")
	if db == null:
		print("Levels autoload missing")
		quit(1)
		return true
	var only := ""
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if str(args[i]) == "--level" and i + 1 < args.size():
			only = str(args[i + 1])
	var ids := ["L0B", "L2", "L21", "L6"]
	if only != "":
		ids = [only]
	var all_ok := true
	for id in ids:
		var def: Dictionary = db.get_def(id)
		if def.is_empty():
			print("[maze] MISSING DEF %s" % id)
			all_ok = false
			continue
		if not _run_level(id, def):
			all_ok = false
	print("PROBE maze %s" % ("PASS" if all_ok else "FAIL"))
	quit(0 if all_ok else 1)
	return true

func _run_level(id: String, def: Dictionary) -> bool:
	print("------------------------------------------------------------")
	print("[maze] %s kit=%s" % [id, str(def.get("maze_kit", ""))])
	var ok := true

	# 1) 确定性
	var coords := [Vector2i(0, 0), Vector2i(3, -2), Vector2i(-17, 41)]
	for c in coords:
		var a = Gen.build(def, SEED, c.x, c.y)
		var b = Gen.build(def, SEED, c.x, c.y)
		var same: bool = a.to_bytes() == b.to_bytes()
		var d = Gen.build(def, SEED + 1, c.x, c.y)
		var diff: bool = a.to_bytes() != d.to_bytes()
		var open_n: int = _open_count(a)
		var flood: int = int(a.flood_cells())
		var flood_ok: bool = flood == open_n
		var gates_ok := true
		for side in range(4):
			for g in a.boundary_gates[side]:
				if not a.gate_reaches_center(side, int(g)):
					gates_ok = false
		print("  det (%d,%d) same=%s seed_diff=%s open=%d flood=%d/%d gates_ok=%s" % [
			c.x, c.y, str(same), str(diff), open_n, flood, open_n, str(gates_ok)])
		if not same or not diff or not flood_ok or not gates_ok:
			ok = false

	# 2) 重复率 + 数据构建耗时
	var seen := {}
	var dup := 0
	var times: Array = []
	var wall_sum := 0
	var door_sum := 0
	var gate_sum := 0
	var open_sum := 0
	var t_all := Time.get_ticks_usec()
	for cz in range(40):
		for cx in range(50):
			var t0 := Time.get_ticks_usec()
			var ch = Gen.build(def, SEED, cx, cz)
			times.append(float(Time.get_ticks_usec() - t0) / 1000.0)
			var sig: String = ch.layout_signature()
			if seen.has(sig):
				dup += 1
			else:
				seen[sig] = true
			wall_sum += ch.wall_count()
			door_sum += ch.door_count()
			gate_sum += ch.gate_count()
			open_sum += _open_count(ch)
	var total_ms := float(Time.get_ticks_usec() - t_all) / 1000.0
	times.sort()
	var p99_i := clampi(int(ceil(float(times.size()) * 0.99)) - 1, 0, times.size() - 1)
	var avg_ms := total_ms / float(times.size())
	print("  uniq n=%d distinct=%d dup=%d avg_walls=%.1f avg_doors=%.2f avg_gates=%.2f avg_open=%.1f data_avg=%.3fms p99=%.3fms" % [
		UNIQ_N, seen.size(), dup,
		float(wall_sum) / float(UNIQ_N), float(door_sum) / float(UNIQ_N),
		float(gate_sum) / float(UNIQ_N), float(open_sum) / float(UNIQ_N),
		avg_ms, float(times[p99_i])])
	if dup != 0:
		ok = false

	# 3) 接缝
	var seam_bad := 0
	var seam_gates := 0
	var h := 0x1234567
	for i in range(SEAM_N):
		h = (h * 1103515245 + 12345) & 0x7FFFFFFF
		var axis := (h >> 8) & 1
		h = (h * 1103515245 + 12345) & 0x7FFFFFFF
		var ex := ((h >> 8) % 400) - 200
		h = (h * 1103515245 + 12345) & 0x7FFFFFFF
		var ez := ((h >> 8) % 400) - 200
		var a: Vector2i
		var b: Vector2i
		var side_a: int
		var side_b: int
		if axis == 1:
			a = Vector2i(ex, ez)
			b = Vector2i(ex, ez + 1)
			side_a = Grid.SIDE_S
			side_b = Grid.SIDE_N
		else:
			a = Vector2i(ex, ez)
			b = Vector2i(ex + 1, ez)
			side_a = Grid.SIDE_E
			side_b = Grid.SIDE_W
		var da = Gen.build(def, SEED, a.x, a.y)
		var db = Gen.build(def, SEED, b.x, b.y)
		var ga: PackedInt32Array = da.boundary_gates[side_a]
		var gb: PackedInt32Array = db.boundary_gates[side_b]
		seam_gates += ga.size()
		if not _same_gates(ga, gb):
			seam_bad += 1
			continue
		if ga.size() < 2:
			seam_bad += 1
			continue
		for idx in ga:
			var wall_a: bool
			var wall_b: bool
			if axis == 1:
				wall_a = da.has_wall_h(int(idx), Grid.CHUNK_CELLS)
				wall_b = db.has_wall_h(int(idx), 0)
			else:
				wall_a = da.has_wall_v(Grid.CHUNK_CELLS, int(idx))
				wall_b = db.has_wall_v(0, int(idx))
			if wall_a or wall_b:
				seam_bad += 1
			if not da.gate_reaches_center(side_a, int(idx)):
				seam_bad += 1
			if not db.gate_reaches_center(side_b, int(idx)):
				seam_bad += 1
		var c := Vector2i(ex, ez - 1) if axis == 1 else Vector2i(ex - 1, ez)
		var dc = Gen.build(def, SEED, c.x, c.y)
		var gc: PackedInt32Array = dc.boundary_gates[Grid.SIDE_S if axis == 1 else Grid.SIDE_E]
		if not _same_gates(da.boundary_gates[Grid.SIDE_N if axis == 1 else Grid.SIDE_W], gc):
			seam_bad += 1
	print("  seams n=%d gates=%d bad=%d" % [SEAM_N, seam_gates, seam_bad])
	if seam_bad != 0:
		ok = false

	# 4) 连通性
	var chunks := {}
	var t_c := Time.get_ticks_usec()
	for cz in range(SIDE):
		for cx in range(SIDE):
			chunks[Vector2i(cx, cz)] = Gen.build(def, SEED, cx, cz)
	var build_ms := float(Time.get_ticks_usec() - t_c) / 1000.0
	var total_open := 0
	for c in chunks.keys():
		total_open += _open_count(chunks[c])
	var seen_cells := {}
	var queue: Array = []
	var start := _idx(0, 0, 4, 4, SIDE, Grid.CHUNK_CELLS)
	seen_cells[start] = true
	queue.append(start)
	var head := 0
	while head < queue.size():
		var ii: int = queue[head]
		head += 1
		var rest := ii
		var lz := rest % Grid.CHUNK_CELLS
		rest = int(rest / Grid.CHUNK_CELLS)
		var lx := rest % Grid.CHUNK_CELLS
		rest = int(rest / Grid.CHUNK_CELLS)
		var bx := rest % SIDE
		var bz := int(rest / SIDE)
		var cur = chunks[Vector2i(bx, bz)]
		# 东
		if lx + 1 < Grid.CHUNK_CELLS:
			if not cur.has_wall_v(lx + 1, lz):
				_try_push(chunks, seen_cells, queue, bx, bz, lx + 1, lz, SIDE)
		elif bx + 1 < SIDE:
			if not cur.has_wall_v(Grid.CHUNK_CELLS, lz):
				_try_push(chunks, seen_cells, queue, bx + 1, bz, 0, lz, SIDE)
		# 西
		if lx > 0:
			if not cur.has_wall_v(lx, lz):
				_try_push(chunks, seen_cells, queue, bx, bz, lx - 1, lz, SIDE)
		elif bx > 0:
			var wc = chunks[Vector2i(bx - 1, bz)]
			if not wc.has_wall_v(Grid.CHUNK_CELLS, lz):
				_try_push(chunks, seen_cells, queue, bx - 1, bz, Grid.CHUNK_CELLS - 1, lz, SIDE)
		# 南
		if lz + 1 < Grid.CHUNK_CELLS:
			if not cur.has_wall_h(lx, lz + 1):
				_try_push(chunks, seen_cells, queue, bx, bz, lx, lz + 1, SIDE)
		elif bz + 1 < SIDE:
			if not cur.has_wall_h(lx, Grid.CHUNK_CELLS):
				_try_push(chunks, seen_cells, queue, bx, bz + 1, lx, 0, SIDE)
		# 北
		if lz > 0:
			if not cur.has_wall_h(lx, lz):
				_try_push(chunks, seen_cells, queue, bx, bz, lx, lz - 1, SIDE)
		elif bz > 0:
			var nc = chunks[Vector2i(bx, bz - 1)]
			if not nc.has_wall_h(lx, Grid.CHUNK_CELLS):
				_try_push(chunks, seen_cells, queue, bx, bz - 1, lx, Grid.CHUNK_CELLS - 1, SIDE)
	var reached := seen_cells.size()
	var reached_chunks := {}
	for key in seen_cells.keys():
		var r := int(key)
		r = int(r / Grid.CHUNK_CELLS)
		r = int(r / Grid.CHUNK_CELLS)
		reached_chunks[r] = true
	var open_chunks := 0
	for c in chunks.keys():
		if _open_count(chunks[c]) > 0:
			open_chunks += 1
	var unreachable_chunks := open_chunks - reached_chunks.size()
	var pct := 100.0 * float(reached) / float(maxi(total_open, 1))
	print("  conn chunks=%d open=%d reached=%d (%.2f%%) unreachable_chunks=%d build=%.0fms" % [
		SIDE * SIDE, total_open, reached, pct, unreachable_chunks, build_ms])
	if unreachable_chunks != 0 or reached != total_open:
		ok = false

	# 5) L6 黑暗
	if id == "L6":
		ok = _check_l6_dark(def) and ok

	return ok

func _check_l6_dark(def: Dictionary) -> bool:
	var no_flash := bool(def.get("no_flash", false))
	var amb := float(def.get("ambient", 0.3))
	var floor_amb := float(def.get("ambient_floor", 0.48))
	var mult := float(def.get("amb_mult", 0.55))
	var energy := maxf(amb, floor_amb) * mult
	print("  dark no_flash=%s ambient=%.4f (amb=%.3f floor=%.3f mult=%.2f)" % [
		str(no_flash), energy, amb, floor_amb, mult])
	# Wiki："No light permeates the level, and light sources brought into the
	# level have no function." no_flash 必须为 true，环境光必须为 0。
	var ok := no_flash and energy <= 0.0001

	# 真建一次 L6，读环境与出生 3×3 的灯数。
	var lv: Node3D = null
	var script := load("res://scripts/world/level.gd")
	if script != null:
		lv = Node3D.new()
		lv.set_script(script)
		lv.setup(def, SEED)
		root.add_child(lv)
		if lv.get("env") != null:
			var env: Environment = lv.env
			print("  dark env ambient_energy=%.5f exposure=%.2f bg=%s glow=%s fog=%s ssao=%s" % [
				env.ambient_light_energy, env.tonemap_exposure,
				env.background_color.to_html(false), str(env.glow_enabled),
				str(env.fog_enabled), str(env.ssao_enabled)])
			if env.ambient_light_energy > 0.0001:
				ok = false
			if env.tonemap_exposure > 0.001:
				ok = false
			if env.background_color.r > 0.0 or env.background_color.g > 0.0 or env.background_color.b > 0.0:
				ok = false
			if env.glow_enabled or env.fog_enabled or env.volumetric_fog_enabled or env.ssao_enabled:
				ok = false
		if lv.get("l6_audio") != null:
			var l6a = lv.l6_audio
			var guide_ok: bool = l6a.guide != null and l6a.guide.stream != null
			var fric_ok: bool = l6a.friction != null and l6a.friction.stream != null
			print("  dark l6_audio guide=%s friction=%s" % [str(guide_ok), str(fric_ok)])
			if not guide_ok or not fric_ok:
				ok = false
		else:
			print("  dark l6_audio missing")
			ok = false
		if lv.get("chunk_mgr") != null:
			var mgr = lv.chunk_mgr
			mgr.prewarm(Vector2i.ZERO, 3)
			var n := 0
			for c in mgr.active.keys():
				var info: Dictionary = mgr.active[c]
				n += (info.get("lights", []) as Array).size()
			print("  dark active_7x7_lights=%d active_chunks=%d" % [n, mgr.active.size()])
			if n != 0:
				ok = false
		lv.queue_free()
	return ok

func _open_count(ch) -> int:
	var n := 0
	for b in ch.cell_open:
		if b != 0:
			n += 1
	return n

func _same_gates(a, b) -> bool:
	var pa: PackedInt32Array = a
	var pb: PackedInt32Array = b
	if pa.size() != pb.size():
		return false
	for i in range(pa.size()):
		if pa[i] != pb[i]:
			return false
	return true

func _idx(bx: int, bz: int, lx: int, lz: int, side: int, C: int) -> int:
	return (((bz * side + bx) * C + lx) * C + lz)

func _try_push(chunks: Dictionary, seen: Dictionary, queue: Array,
		bx: int, bz: int, lx: int, lz: int, side: int) -> void:
	var key := _idx(bx, bz, lx, lz, side, Grid.CHUNK_CELLS)
	if seen.has(key):
		return
	var ch = chunks[Vector2i(bx, bz)]
	if ch.cell_open[lz * Grid.CHUNK_CELLS + lx] == 0:
		return
	seen[key] = true
	queue.append(key)
