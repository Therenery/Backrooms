extends SceneTree
## 测量 Backrooms 模块套件的实际尺寸（米），用来决定怎么摆。
##   godot --headless --path . --script res://tools/diag_kit.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var models = load("res://scripts/world/models.gd")
	print("== Backrooms 模块套件尺寸 ==")
	var names: Array = []
	for n in ["kit_wall_2x2", "kit_wall_2x3", "kit_wall_4x4",
			"kit_corner_2x2", "kit_corner_2x3", "kit_corner_4x4",
			"kit_t_2x2", "kit_t_2x3", "kit_t_4x4",
			"kit_floor_2x2", "kit_floor_4x4",
			"kit_ceiling_2x2", "kit_ceiling_4x4",
			"kit_ceiling_rect_2x2", "kit_ceiling_rect_4x4",
			"kit_trim_wall_2x2", "kit_trim_wall_4x4",
			"kit_trim_corner_2x2", "kit_trim_corner_4x4",
			"kit_trim_t_2x2", "kit_trim_t_4x4",
			"kit_stairs_2x2", "kit_stairs_4x2",
			"kit_light_square", "kit_light_circle", "kit_light_rect"]:
		names.append(str(n))
	var missing: Array = []
	for nm in names:
		if not models.has(nm):
			missing.append(nm)
	if not missing.is_empty():
		print("【没注册上/加载不到】", missing)
	print("%-22s %-26s %-26s %s" % ["逻辑名", "尺寸(米)", "中心", "比例"])
	for nm in names:
		if not models.has(nm):
			continue
		var b: AABB = models.get_aabb(nm)
		print("%-22s %-26s %-26s %.3f" % [
			nm, str(b.size).pad_decimals(3), str(b.get_center()).pad_decimals(3), models.get_scale(nm)])
	# 生成一个真实实例看看能不能用
	print("== 实例化测试 ==")
	var bad := 0
	for nm in names:
		var r: Dictionary = models.spawn(nm)
		var nd = r.get("node")
		if nd == null:
			bad += 1
			print("  【实例化失败】", nm)
		else:
			nd.free()
	print("实例化失败 ", bad, " / ", names.size())
	quit(0 if (missing.is_empty() and bad == 0) else 1)
	return true
