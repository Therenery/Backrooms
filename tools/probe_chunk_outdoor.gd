extends SceneTree
## 室外数据层探针：只建 ChunkData，不建节点，量生成耗时与接缝。
##
## 用法：
##   godot --headless --path . --script res://tools/probe_chunk_outdoor.gd -- --level L8 --n 400
## 可选：--level L8|L93|L404|L0，--n 采样块数（默认 400）。
##
## 检查项：
##   1) 数据构建 p50 / p99 / max
##   2) layout_signature 耗时（重复度探针会用到）
##   3) 相邻块共享边的高度、洞顶、地表类型逐位一致
##   4) 同坐标重复构建字节一致
## 退出码 0 = 通过。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")

var _done := false

func _pct(arr: Array, p: float) -> float:
	if arr.is_empty():
		return 0.0
	var a := arr.duplicate()
	a.sort()
	var idx := clampi(int(ceil(float(a.size()) * p)) - 1, 0, a.size() - 1)
	return float(a[idx])

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var uargs := OS.get_cmdline_user_args()
	var level_id := "L8"
	var n := 400
	var seed := 20261026
	var ui := uargs.find("--level")
	if ui >= 0 and ui + 1 < uargs.size():
		level_id = str(uargs[ui + 1])
	ui = uargs.find("--n")
	if ui >= 0 and ui + 1 < uargs.size():
		n = maxi(16, int(uargs[ui + 1]))
	ui = uargs.find("--seed")
	if ui >= 0 and ui + 1 < uargs.size():
		seed = int(uargs[ui + 1])
	var def: Dictionary = root.get_node("Levels").get_def(level_id)
	if def.is_empty():
		print("PROBE outdoor FAIL: no def for ", level_id)
		quit(1)
		return true
	var side := int(ceil(sqrt(float(n))))

	var build_ms: Array = []
	var sig_ms: Array = []
	var chunks := {}
	var slow: Array = []
	var t_all := Time.get_ticks_usec()
	for cz in range(side):
		for cx in range(side):
			var t0 := Time.get_ticks_usec()
			var d = Gen.build(def, seed, cx, cz)
			var bms := float(Time.get_ticks_usec() - t0) / 1000.0
			build_ms.append(bms)
			if bms > 4.0:
				slow.append("(%d,%d)=%.1f" % [cx, cz, bms])
			var t1 := Time.get_ticks_usec()
			var sig: String = d.layout_signature()
			sig_ms.append(float(Time.get_ticks_usec() - t1) / 1000.0)
			chunks[Vector2i(cx, cz)] = d
	var total_ms := float(Time.get_ticks_usec() - t_all) / 1000.0

	# 接缝：逐块检查东邻与南邻。
	var seam_bad := 0
	var max_diff := 0.0
	var terrain_chunks := 0
	for cz in range(side):
		for cx in range(side):
			var a = chunks[Vector2i(cx, cz)]
			if not a.has_terrain():
				continue
			terrain_chunks += 1
			if cx + 1 < side:
				var b = chunks[Vector2i(cx + 1, cz)]
				for k in range(Data.TERRAIN_N):
					var ha: float = a.terrain[k * Data.TERRAIN_N + 17]
					var hb: float = b.terrain[k * Data.TERRAIN_N + 1]
					var d1 := absf(ha - hb)
					max_diff = maxf(max_diff, d1)
					if d1 > 0.0001:
						seam_bad += 1
						break
					if a.surface[k * Data.TERRAIN_N + 17] != b.surface[k * Data.TERRAIN_N + 1]:
						seam_bad += 1
						break
					if not a.ceil_terrain.is_empty() and not b.ceil_terrain.is_empty():
						var ca: float = a.ceil_terrain[k * Data.TERRAIN_N + 17]
						var cb: float = b.ceil_terrain[k * Data.TERRAIN_N + 1]
						var d2 := absf(ca - cb)
						max_diff = maxf(max_diff, d2)
						if d2 > 0.0001:
							seam_bad += 1
							break
			if cz + 1 < side:
				var c = chunks[Vector2i(cx, cz + 1)]
				for k in range(Data.TERRAIN_N):
					var ha2: float = a.terrain[17 * Data.TERRAIN_N + k]
					var hb2: float = c.terrain[1 * Data.TERRAIN_N + k]
					var d3 := absf(ha2 - hb2)
					max_diff = maxf(max_diff, d3)
					if d3 > 0.0001:
						seam_bad += 1
						break
					if a.surface[17 * Data.TERRAIN_N + k] != c.surface[1 * Data.TERRAIN_N + k]:
						seam_bad += 1
						break
					if not a.ceil_terrain.is_empty() and not c.ceil_terrain.is_empty():
						var ca2: float = a.ceil_terrain[17 * Data.TERRAIN_N + k]
						var cb2: float = c.ceil_terrain[1 * Data.TERRAIN_N + k]
						var d4 := absf(ca2 - cb2)
						max_diff = maxf(max_diff, d4)
						if d4 > 0.0001:
							seam_bad += 1
							break

	# 实体来源核对：L93 只允许帐篷里的 hound / Wretch。
	# 原页写「All discovered entities ... perish in Level 93」，雪坡上不该刷怪。
	var entity_kinds := {}
	var entity_count := 0
	for key in chunks.keys():
		var de = chunks[key]
		if bool(de.entity):
			entity_count += 1
			var ek := str(de.entity_kind)
			entity_kinds[ek] = int(entity_kinds.get(ek, 0)) + 1
	var entity_ok := true
	if level_id == "L93":
		for ek in entity_kinds.keys():
			if str(ek) != "dog" and str(ek) != "wretch":
				entity_ok = false
				print("[outdoor] FAIL L93 entity kind outside tents: %s" % str(ek))

	var det_ok := true
	for c2 in [Vector2i(0, 0), Vector2i(3, -2), Vector2i(-17, 41)]:
		var a2 = Gen.build(def, seed, c2.x, c2.y)
		var b2 = Gen.build(def, seed, c2.x, c2.y)
		var sd = Gen.build(def, seed + 1, c2.x, c2.y)
		if a2.to_bytes() != b2.to_bytes() or a2.to_bytes() == sd.to_bytes():
			det_ok = false

	# 可走性粗检：地形坡度不超过 45°，洞顶净高 ≥ 2m 的格点比例。
	var walkable := 0
	var sampled := 0
	for cz in range(mini(side, 8)):
		for cx in range(mini(side, 8)):
			var d5 = chunks[Vector2i(cx, cz)]
			if not d5.has_terrain():
				continue
			for z in range(Grid.CHUNK_CELLS):
				for x in range(Grid.CHUNK_CELLS):
					var lx: float = (float(x) + 0.5) * float(d5.cell)
					var lz: float = (float(z) + 0.5) * float(d5.cell)
					var step: float = float(d5.cell) / float(Data.TERRAIN_SUB)
					var fx: float = lx / step + 1.0
					var fz: float = lz / step + 1.0
					var i0 := clampi(floori(fx), 0, Data.TERRAIN_N - 2)
					var j0 := clampi(floori(fz), 0, Data.TERRAIN_N - 2)
					var tx := clampf(fx - float(i0), 0.0, 1.0)
					var tz2 := clampf(fz - float(j0), 0.0, 1.0)
					var n2 := Data.TERRAIN_N
					var h := lerpf(
						lerpf(d5.terrain[j0 * n2 + i0], d5.terrain[j0 * n2 + i0 + 1], tx),
						lerpf(d5.terrain[(j0 + 1) * n2 + i0], d5.terrain[(j0 + 1) * n2 + i0 + 1], tx), tz2)
					var dxh: float = float(d5.terrain[j0 * n2 + mini(i0 + 1, n2 - 1)]) - float(d5.terrain[j0 * n2 + i0])
					var dzh: float = float(d5.terrain[mini(j0 + 1, n2 - 1) * n2 + i0]) - float(d5.terrain[j0 * n2 + i0])
					var slope := sqrt(dxh * dxh + dzh * dzh) / step
					sampled += 1
					if slope <= 1.0:
						if d5.ceil_terrain.is_empty():
							walkable += 1
						else:
							var cy: float = float(d5.ceil_terrain[j0 * n2 + i0])
							if cy - h >= 2.0:
								walkable += 1

	var avg := 0.0
	for v in build_ms:
		avg += float(v)
	avg /= float(maxi(build_ms.size(), 1))
	var sig_avg := 0.0
	for v in sig_ms:
		sig_avg += float(v)
	sig_avg /= float(maxi(sig_ms.size(), 1))
	print("[outdoor] level=%s chunks=%d terrain_chunks=%d wall=%dms" %
		[level_id, side * side, terrain_chunks, int(total_ms)])
	print("[outdoor] build avg=%.2fms p50=%.2fms p99=%.2fms max=%.2fms" %
		[avg, _pct(build_ms, 0.50), _pct(build_ms, 0.99), _pct(build_ms, 1.0)])
	print("[outdoor] signature avg=%.2fms p99=%.2fms" % [sig_avg, _pct(sig_ms, 0.99)])
	if not slow.is_empty():
		print("[outdoor] slow>4ms: %s" % " ".join(slow.slice(0, 12)))
	print("[outdoor] seams checked=%d bad=%d max_h_diff=%.6f det=%s walkable=%.1f%%" %
		[terrain_chunks * 2, seam_bad, max_diff, str(det_ok),
		100.0 * float(walkable) / float(maxi(sampled, 1))])
	print("[outdoor] entities=%d kinds=%s ok=%s" %
		[entity_count, str(entity_kinds), str(entity_ok)])
	var ok := seam_bad == 0 and det_ok and entity_ok and _pct(build_ms, 0.99) <= 6.0
	print("PROBE outdoor %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true
