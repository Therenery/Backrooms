extends SceneTree
## 确定性探针：同种子同坐标两次必须逐字节一致；换种子必须不一致。
## 用法：
##   godot --headless --path . --script res://tools/probe_chunk_determinism.gd

const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")

var done := false

func _process(_delta: float) -> bool:
	if done:
		return true
	done = true
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("PROBE determinism FAIL: Levels autoload missing")
		quit(1)
		return true
	# 支持指定层（默认 L0，保持原有行为）。
	var uargs := OS.get_cmdline_user_args()
	var level_id := "L0"
	var ui := uargs.find("--level")
	if ui >= 0 and ui + 1 < uargs.size():
		level_id = str(uargs[ui + 1])
	var def: Dictionary = lv_db.get_def(level_id)
	if def.is_empty():
		print("PROBE determinism FAIL: %s def missing" % level_id)
		quit(1)
		return true
	print("[determinism] level=%s" % level_id)
	var ok := true
	var coords: Array = [Vector2i(0, 0), Vector2i(3, -2), Vector2i(-17, 41)]
	for c: Vector2i in coords:
		var a = Gen.build(def, 123456, c.x, c.y)
		var b = Gen.build(def, 123456, c.x, c.y)
		var d = Gen.build(def, 123457, c.x, c.y)
		var same: bool = a.to_bytes() == b.to_bytes()
		var diff: bool = a.to_bytes() != d.to_bytes()
		var flood: int = a.flood_cells()
		var gates_ok := true
		for side in range(4):
			var gates: PackedInt32Array = a.boundary_gates[side]
			if gates.size() < 2:
				gates_ok = false
			for g in gates:
				if not a.gate_reaches_center(side, g):
					gates_ok = false
		print("[determinism] %s same_bytes=%s seed_diff=%s flood=%d/64 gates_ok=%s sig=%s" % [
			str(c), str(same), str(diff), flood, str(gates_ok), a.layout_signature()])
		if not same or not diff or flood != 64 or not gates_ok:
			ok = false
	print("PROBE determinism %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true
