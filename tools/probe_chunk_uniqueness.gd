extends SceneTree
## 重复度探针：连抽 10000 块，统计结构指纹的分布。
##
## 指纹只看空间本身（地板 / 墙 / 门洞 / 柱 / 拱 / 破洞），
## 不含坐标、种子、灯、道具、补给、地标。
##
## 用法：godot --headless --path . --script res://tools/probe_chunk_uniqueness.gd
## 可选用户参数：-- --level L3 --side 45（默认 L0、100）

const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")

var done := false

func _process(_delta: float) -> bool:
	if done:
		return true
	done = true
	# 支持指定层与采样边长（默认 L0 / 100，保持原有行为）。
	var uargs := OS.get_cmdline_user_args()
	var level_id := "L0"
	var side := 100
	var ui := uargs.find("--level")
	if ui >= 0 and ui + 1 < uargs.size():
		level_id = str(uargs[ui + 1])
	ui = uargs.find("--side")
	if ui >= 0 and ui + 1 < uargs.size():
		side = maxi(1, int(uargs[ui + 1]))
	var def: Dictionary = root.get_node("Levels").get_def(level_id)
	var seed := 20261026
	var n := side * side
	var counts := {}
	var t0 := Time.get_ticks_usec()
	var walls_total := 0
	var doors_total := 0
	var gates_total := 0
	var dup_example := ""
	var max_sig := ""
	var max_multi := 0
	for cz in range(side):
		for cx in range(side):
			var d = Gen.build(def, seed, cx, cz)
			var sig: String = d.layout_signature()
			var c := int(counts.get(sig, 0)) + 1
			counts[sig] = c
			if c > max_multi:
				max_multi = c
				max_sig = sig
			walls_total += d.wall_count()
			doors_total += d.door_count()
			gates_total += d.gate_count()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var distinct := counts.size()
	var dup := n - distinct
	# 找出第一个重复指纹的样本
	if dup > 0:
		for k in counts.keys():
			if int(counts[k]) > 1:
				dup_example = str(k)
				break
	print("[uniqueness] level=%s chunks=%d distinct=%d duplicates=%d dup_ratio=%.4f%%" %
		[level_id, n, distinct, dup, 100.0 * float(dup) / float(n)])
	print("[uniqueness] max_multiplicity=%d sig=%s" % [max_multi, max_sig])
	print("[uniqueness] avg_walls=%.1f avg_doors=%.2f avg_gates=%.2f" %
		[float(walls_total) / float(n), float(doors_total) / float(n),
		float(gates_total) / float(n)])
	print("[uniqueness] build_total=%.0fms avg=%.3fms/chunk" % [ms, ms / float(n)])
	if dup > 0:
		print("[uniqueness] first duplicate sig=%s" % dup_example)
	var ok := dup == 0
	print("PROBE uniqueness %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true
