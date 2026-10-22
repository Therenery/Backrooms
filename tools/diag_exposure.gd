extends SceneTree
## 画面曝光直方图体检工具。
## 读取 docs/shots/ 下各层截图，统计纯白（>=254）与纯黑（<=10）像素比例，
## 验证是否满足红线：
##   - 最亮处纯白（255,255,255）面积 <= 3.0%
##   - 最暗处纯黑（<=10）面积 <= 40.0%
##
## 用法：
##   godot --headless -s tools/diag_exposure.gd

var _started := false

func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false

func _run() -> void:
	var shots_dir := "docs/shots"
	var global_dir := ProjectSettings.globalize_path("res://" + shots_dir)
	var da := DirAccess.open(global_dir)
	if da == null:
		push_error("[DIAG_EXP] 找不到截图目录: " + global_dir)
		quit(1)
		return

	var files: Array = []
	da.list_dir_begin()
	var fname := da.get_next()
	while fname != "":
		if not da.current_is_dir() and fname.ends_with(".png"):
			files.append(fname)
		fname = da.get_next()
	da.list_dir_end()
	files.sort()

	if files.is_empty():
		push_error("[DIAG_EXP] 截图目录下无 PNG 图像文件！")
		quit(1)
		return

	print("==========================================================================================")
	print("                              全层级画面曝光直方图体检报告                                  ")
	print("==========================================================================================")
	print("| 层级 ID | 图像尺寸   | 纯白像素 (>=254) | 纯黑像素 (<=10)  | 曝光状态   | 判定说明   |")
	print("|---------|------------|------------------|------------------|------------|------------|")

	var all_passed := true
	var pass_count := 0
	var fail_count := 0

	for fn: String in files:
		var id: String = fn.get_basename()
		var img_path: String = global_dir + "/" + fn
		var img := Image.new()
		var err := img.load(img_path)
		if err != OK:
			print("| %-7s | %-10s | %-16s | %-16s | ❌ 载入失败 | 无法解析   |" % [id, "ERROR", "-", "-"])
			all_passed = false
			fail_count += 1
			continue

		var w := img.get_width()
		var h := img.get_height()
		var total_pixels := w * h
		if total_pixels <= 0:
			continue

		var white_count := 0
		var black_count := 0

		# 遍历像素统计亮暗极端值
		for y in range(h):
			for x in range(w):
				var col := img.get_pixel(x, y)
				var r := int(round(col.r * 255.0))
				var g := int(round(col.g * 255.0))
				var b := int(round(col.b * 255.0))

				if r >= 254 and g >= 254 and b >= 254:
					white_count += 1
				elif r <= 10 and g <= 10 and b <= 10:
					black_count += 1

		var pct_white := float(white_count) / float(total_pixels) * 100.0
		var pct_black := float(black_count) / float(total_pixels) * 100.0

		var white_ok := (pct_white <= 3.0)
		var black_ok := (pct_black <= 40.0)
		var passed := (white_ok and black_ok)

		var reason := "正常"
		if not white_ok and not black_ok:
			reason = "过曝+死黑"
		elif not white_ok:
			reason = "过曝(>3%)"
		elif not black_ok:
			reason = "过暗(>40%)"

		if not passed:
			all_passed = false
			fail_count += 1
		else:
			pass_count += 1

		var status_str := "✅ 合格" if passed else "❌ 超标"
		var dim_str := "%dx%d" % [w, h]
		var white_str := "%5.2f%%" % pct_white
		var black_str := "%5.2f%%" % pct_black

		print("| %-7s | %-10s | %-16s | %-16s | %-10s | %-10s |" % [
			id, dim_str, white_str, black_str, status_str, reason
		])

	print("==========================================================================================")
	print("总计统计层级: %d 个 | 合格: %d 个 | 超标: %d 个" % [files.size(), pass_count, fail_count])
	print("全部曝光达标: %s" % ("YES (全部合格)" if all_passed else "NO (有超标层级)"))
	print("==========================================================================================")

	quit(0 if all_passed else 1)
