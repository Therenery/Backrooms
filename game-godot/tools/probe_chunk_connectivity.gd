extends SceneTree
## 连通性探针：铺开 50×50 块（160000 格），跨块做一次洪泛填充，
## 统计有多少块从出生点走不到。
##
## 用法：godot --headless --path . --script res://tools/probe_chunk_connectivity.gd
## 可选用户参数：-- --level L3（默认 L0）

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")

var done := false

func _idx(bx: int, bz: int, lx: int, lz: int, side: int, C: int) -> int:
	return (((bz * side + bx) * C + lx) * C + lz)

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
	var side := 50
	var C := Grid.CHUNK_CELLS
	var t0 := Time.get_ticks_usec()
	var chunks := {}
	for cz in range(side):
		for cx in range(side):
			chunks[Vector2i(cx, cz)] = Gen.build(def, seed, cx, cz)
	var build_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	# 跨块洪泛。墙的归属按全局格边界判定：东侧墙查本块的 walls_v[lx+1]，
	# 到了块边界就查东邻块的 walls_v[0]（也就是同一面墙）。两侧读的是
	# 同一份"谁负责建"的约定，所以不会出现一边通一边堵。
	var seen := {}
	var queue: Array = []
	var start := _idx(0, 0, 4, 4, side, C)
	seen[start] = true
	queue.append(start)
	var head := 0
	var total := side * side * C * C
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		var rest := i
		var lz := rest % C
		rest = int(rest / C)
		var lx := rest % C
		rest = int(rest / C)
		var bx := rest % side
		var bz := int(rest / side)
		var cur = chunks[Vector2i(bx, bz)]
		# 东
		if lx + 1 < C:
			if not cur.has_wall_v(lx + 1, lz):
				_push(seen, queue, _idx(bx, bz, lx + 1, lz, side, C))
		elif bx + 1 < side:
			if not cur.has_wall_v(C, lz):
				_push(seen, queue, _idx(bx + 1, bz, 0, lz, side, C))
		# 西
		if lx > 0:
			if not cur.has_wall_v(lx, lz):
				_push(seen, queue, _idx(bx, bz, lx - 1, lz, side, C))
		elif bx > 0:
			if not chunks[Vector2i(bx - 1, bz)].has_wall_v(C, lz):
				_push(seen, queue, _idx(bx - 1, bz, C - 1, lz, side, C))
		# 南
		if lz + 1 < C:
			if not cur.has_wall_h(lx, lz + 1):
				_push(seen, queue, _idx(bx, bz, lx, lz + 1, side, C))
		elif bz + 1 < side:
			if not cur.has_wall_h(lx, C):
				_push(seen, queue, _idx(bx, bz + 1, lx, 0, side, C))
		# 北
		if lz > 0:
			if not cur.has_wall_h(lx, lz):
				_push(seen, queue, _idx(bx, bz, lx, lz - 1, side, C))
		elif bz > 0:
			if not chunks[Vector2i(bx, bz - 1)].has_wall_h(lx, C):
				_push(seen, queue, _idx(bx, bz - 1, lx, C - 1, side, C))

	var reached := seen.size()
	var per_chunk := {}
	for key in seen.keys():
		var r := int(key)
		r = int(r / C)
		r = int(r / C)
		per_chunk[r] = true
	var unreachable := side * side - per_chunk.size()
	print("[connectivity] level=%s chunks=%d cells=%d reached=%d (%.2f%%) build=%.0fms" %
		[level_id, side * side, total, reached, 100.0 * float(reached) / float(total), build_ms])
	print("[connectivity] unreachable_chunks=%d" % unreachable)
	var ok := unreachable == 0
	print("PROBE connectivity %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true

func _push(seen: Dictionary, queue: Array, i: int) -> void:
	if seen.has(i):
		return
	seen[i] = true
	queue.append(i)
