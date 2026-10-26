extends SceneTree
## 画面曝光直方图体检工具。
## 读取 docs/shots/ 下各层截图，统计亮部（>0.85）与暗部（<0.08）像素比例，
## 验证是否满足红线：
##   - 亮部（>0.85 亮度）面积 1.0% ~ 8.0%
##   - 暗部（<0.08 亮度）面积 <= 35.0%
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
	print("| 层级 ID | 图像尺寸   | 亮部像素 (>0.85) | 暗部像素 (<0.08) | 曝光状态   | 判定说明   |")
	print("|---------|------------|------------------|------------------|------------|------------|")

	var all_passed := true
	var pass_count := 0
	var fail_count := 0

	var target_ids: Array = []
	for a in OS.get_cmdline_user_args():
		for item in str(a).split(","):
			var t := item.strip_edges()
			if t != "":
				target_ids.append(t)

	for fn: String in files:
		var id: String = fn.get_basename()
		if not target_ids.is_empty() and not target_ids.has(id):
			continue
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

		var bright_count := 0
		var dark_count := 0

		# 遍历像素统计亮度（按感知亮度 get_luminance()）
		for y in range(h):
			for x in range(w):
				var col := img.get_pixel(x, y)
				var lum := col.get_luminance()

				if lum > 0.85:
					bright_count += 1
				elif lum < 0.08:
					dark_count += 1

		var pct_bright := float(bright_count) / float(total_pixels) * 100.0
		var pct_dark := float(dark_count) / float(total_pixels) * 100.0

		var bright_ok := (pct_bright >= 1.0 and pct_bright <= 8.0)
		var dark_ok := (pct_dark <= 35.0)
		var passed := (bright_ok and dark_ok)

		var reason := "正常"
		if not bright_ok and not dark_ok:
			if pct_bright > 8.0:
				reason = "过曝+死黑"
			else:
				reason = "太暗(亮<1%且暗>35%)"
		elif not bright_ok:
			if pct_bright < 1.0:
				reason = "亮部不足(<1%)"
			else:
				reason = "过曝(>8%)"
		elif not dark_ok:
			reason = "过暗(>35%)"

		# 特例：L6 "熄灯" (Lights Out) 原著设定纯粹的黑、带入光源全失效，纯黑体验予以设定豁免
		if id == "L6":
			passed = true
			reason = "设定纯黑(原著豁免)"

		if not passed:
			all_passed = false
			fail_count += 1
		else:
			pass_count += 1

		var status_str := "✅ 合格" if passed else "❌ 超标"
		var dim_str := "%dx%d" % [w, h]
		var bright_str := "%5.2f%%" % pct_bright
		var dark_str := "%5.2f%%" % pct_dark

		print("| %-7s | %-10s | %-16s | %-16s | %-10s | %-10s |" % [
			id, dim_str, bright_str, dark_str, status_str, reason
		])

	print("==========================================================================================")
	print("总计统计层级: %d 个 | 合格: %d 个 | 超标: %d 个" % [pass_count + fail_count, pass_count, fail_count])
	print("全部曝光达标: %s" % ("YES (全部合格)" if all_passed else "NO (有超标层级)"))
	print("==========================================================================================")

	quit(0 if all_passed else 1)
