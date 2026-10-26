extends SceneTree
## 上线验收探针：窗口/分辨率/全屏切换（清单项 16）。
##   godot --path . --script res://tools/accept_display.gd
## 带窗口运行（非 headless）：依次切 1080p 窗口 / 1440p 窗口 / 独占全屏 / 边界全屏，
## 每步记录窗口尺寸与内容视口尺寸，验证 UI 缩放配置生效。
## 退出码 0 = 全部达到期望。

var started := false

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return false

func _fmt() -> String:
	var vs := root.get_visible_rect().size
	var ws := DisplayServer.window_get_size()
	return "win=%dx%d viewport=%dx%d scale=%.3f" % [ws.x, ws.y, vs.x, vs.y, vs.x / maxf(vs.x, 1.0) * 0.0 + float(ws.x) / float(vs.x)]

func _step(mode: int, w: int, h: int, label: String, expect_full: bool) -> bool:
	DisplayServer.window_set_mode(mode)
	if mode == DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_size(Vector2i(w, h))
		DisplayServer.window_set_position(Vector2i(50, 50))
	var dl := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < dl:
		await process_frame
		await process_frame
		var ws := DisplayServer.window_get_size()
		var ok := true
		if expect_full:
			ok = ws.x >= w - 40 and ws.y >= h - 40
		else:
			ok = absi(ws.x - w) <= 8 and absi(ws.y - h) <= 8
		if ok:
			break
	var vs := root.get_visible_rect().size
	var ws := DisplayServer.window_get_size()
	# UI 缩放：canvas_items 拉伸下 viewport 逻辑尺寸应保持 1280x720 基准（expand 允许按比例放大）
	var ui_scale := float(ws.x) / float(vs.x)
	var ok2 := vs.x >= 1280 and vs.y >= 720 and ui_scale >= 0.99
	print("%s: %s ui_scale=%.2f -> %s" % [label, _fmt(), ui_scale, "PASS" if ok2 else "FAIL"])
	return ok2

func _run() -> void:
	print("ACCEPT_DISPLAY begin stretch=", ProjectSettings.get_setting("display/window/stretch/mode"))
	var fails := 0
	if not await _step(DisplayServer.WINDOW_MODE_WINDOWED, 1920, 1080, "1080p窗口", false):
		fails += 1
	if not await _step(DisplayServer.WINDOW_MODE_WINDOWED, 2560, 1440, "1440p窗口", false):
		fails += 1
	if not await _step(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN, 2560, 1440, "独占全屏1440p", true):
		fails += 1
	if not await _step(DisplayServer.WINDOW_MODE_FULLSCREEN, 1920, 1080, "边界全屏1080p", true):
		fails += 1
	if not await _step(DisplayServer.WINDOW_MODE_WINDOWED, 1600, 900, "回窗口化", false):
		fails += 1
	print("ACCEPT_DISPLAY_DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
