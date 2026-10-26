extends SceneTree
## 诊断：确认道具工厂用的是**预制场景**，不是静默回退到代码生成。
## godot --headless --path . --script res://tools/diag_props.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var PropsDB = load("res://scripts/world/props.gd")
	print("== 道具来源自检 ==")
	var cases := [
		["crafting_table", "res://scenes/props/crafting_table.tscn"],
		["shelf", "res://scenes/props/shelf.tscn"],
		["bed", "res://scenes/props/bed.tscn"],
		["vending", "res://scenes/props/vending.tscn"],
		["computer", "res://scenes/props/computer.tscn"],
		["ext_mount", "res://scenes/props/ext_mount.tscn"],
		["sewer_ladder", "res://scenes/props/sewer_ladder.tscn"],
		["carousel", "res://scenes/props/carousel.tscn"],
		["exit_door", "res://scenes/props/exit_door.tscn"],
		["sign", "res://scenes/props/sign.tscn"],
		["wall_mark", "res://scenes/props/wall_mark.tscn"],
		["sticky_note", "res://scenes/props/sticky_note.tscn"],
		["sewer_grate", "res://scenes/props/sewer_grate.tscn"],
	]
	var bad := 0
	for c in cases:
		var key := str(c[0])
		var want := str(c[1])
		var n: Node = null
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		match key:
			"crafting_table": n = PropsDB.crafting_table()
			"shelf": n = PropsDB.shelf()
			"bed": n = PropsDB.bed()
			"vending": n = PropsDB.vending()
			"computer": n = PropsDB.computer("free95")
			"ext_mount": n = PropsDB.ext_mount()
			"sewer_ladder": n = PropsDB.sewer_ladder()
			"carousel": n = PropsDB.carousel()
			"exit_door": n = PropsDB.exit_door("metal", "L1", rng)
			"sign": n = PropsDB.sign("→ 城区", "→ City", 2.3)
			"wall_mark": n = PropsDB.wall_mark("arrow_r", Color(1, 1, 1), "marker")
			"sticky_note": n = PropsDB.sticky_note_prop("测试便签")
			"sewer_grate": n = PropsDB.sewer_grate(3)
		if n == null:
			print("  【工厂返回 null】", key)
			bad += 1
			continue
		var scene := str(n.scene_file_path)
		var ok: bool = scene == want
		if not ok:
			bad += 1
		# 数一下内部节点，确认几何真的在
		var meshes := 0
		var stack: Array = [n]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				meshes += 1
			for cc in cur.get_children():
				stack.append(cc)
		print("  %s %-15s scene=%s  网格=%d  根类=%s%s" % [
			"OK  " if ok else "【回退】", key,
			scene if scene != "" else "（空=代码生成）", meshes, n.get_class(),
			"  os_name=" + str(n.get("os_name")) if key == "computer" else ""])
		n.free()
	print("== 结果：", "全部来自场景" if bad == 0 else "%d 个回退了" % bad, "==")

	# 门的变体模式：几何同一个场景，风格只换门板颜色/标签
	print("== 门：13 种风格变体（几何来自同一场景）==")
	var styles := ["metal", "wood", "staff", "house", "glyph", "stall", "iron", "cave",
		"train", "glass", "gate", "poolslide", "library", "wish"]
	var vbad := 0
	var seen_colors := {}
	var seen_src := {}
	for st in styles:
		var r2 := RandomNumberGenerator.new()
		r2.seed = 7
		var d: Node = PropsDB.exit_door(str(st), "L1", r2)
		var leaf := d.get_node_or_null("Leaf") as MeshInstance3D
		var col := Color.BLACK
		if leaf != null and leaf.material_override is StandardMaterial3D:
			col = (leaf.material_override as StandardMaterial3D).albedo_color
		var src: String = str(d.scene_file_path)
		seen_colors[str(col)] = true
		seen_src[src] = true
		var lbl := 0
		for c2 in d.get_children():
			if c2 is Label3D:
				lbl += 1
		if src != "res://scenes/props/exit_door.tscn" or leaf == null:
			vbad += 1
			print("  【错】", st, " 来自场景=", src, " leaf=", str(leaf != null))
		else:
			print("  OK  %-10s 门板色=%s 标签数=%d" % [st, str(col), lbl])
		d.free()
	print("  用到的不同场景数 = ", seen_src.size(), "（应为 1，说明几何是复用的）")
	print("  不同门板颜色数 = ", seen_colors.size(), "（应 > 1，说明风格真的生效）")
	quit(0 if bad == 0 and vbad == 0 else 1)
	return true
