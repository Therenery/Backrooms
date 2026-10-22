extends SceneTree
## 诊断：报告每一层实际绑定的"真实贴图文件"，确认新下载的材质有没有生效。
## godot --headless --path . --script res://tools/diag_surfaces.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var GeomDB = load("res://scripts/world/geom.gd")
	var lv_db = root.get_node_or_null("Levels")
	print("== 表面贴图绑定 ==")
	var kinds := ["wallpaper", "carpet", "ceiling", "tile", "concrete", "asphalt",
		"wood", "brick", "plaster", "painted_concrete", "brick_patch",
		"concrete_floor", "sand", "grass"]
	for k in kinds:
		var a: String = str(GeomDB._real_files(str(k), "albedo"))
		var n: String = str(GeomDB._real_files(str(k), "normal"))
		var r: String = str(GeomDB._real_files(str(k), "roughness"))
		var ok := "OK  " if a != "" else "【缺】"
		print("  %s %-17s uv=%.1fm  albedo=%s  normal=%s  rough=%s" % [
			ok, str(k), GeomDB.kind_uv_meters(str(k)),
			("有" if a != "" else "无"), ("有" if n != "" else "无"), ("有" if r != "" else "无")])

	print("== 各层实际用到的表面 ==")
	for lid in lv_db.all_ids():
		var id := str(lid)
		var d: Dictionary = lv_db.get_def(id)
		if d.is_empty():
			continue
		# 复刻 level.gd 里的选择逻辑（只看 id 和 builder）
		var b := str(d.get("builder", "maze"))
		var wk := "concrete"
		match id:
			"L0", "L4", "LEX": wk = "wallpaper"
			"L5": wk = "plaster"
			"L2", "L3": wk = "brick_patch"
			"L6": wk = "painted_concrete"
			"L8": wk = "sand"
			"L9", "L11", "L94": wk = "plaster"
			"L37": wk = "tile"
		var fk := "concrete_floor"
		match id:
			"L0", "L4", "L5", "LFUN": fk = "carpet"
			"L37": fk = "tile"
			"L2", "L3", "L6": fk = "concrete_floor"
			"L8": fk = "sand"
			_: 
				if b == "city" or b == "suburb": fk = "asphalt"
				elif b == "field": fk = "grass"
		var has_wall: bool = str(GeomDB._real_files(wk, "albedo")) != ""
		print("  %-6s %-12s 墙=%-17s%s 地=%-15s" % [
			id, b, wk, ("（有贴图）" if has_wall else "【回退程序化】"), fk])
	quit(0)
	return true
