extends CanvasLayer
## 电脑与手持设备系统：ReactOS 风 / Win95 风 / Haiku 风 / Kolibri 风 /
## 经典 Mac 风 / FreeDOS 命令行 / B.u.R.S（经典 Windows 桌面）/ 手机平板（老安卓风）。
## 内置资料库（游戏内 Wiki 摘要 + 原文链接）、终端、记事本、文件管理器。

const MenuStyle := preload("res://scripts/ui/menu_style.gd")

## chrome：winxp = 经典 Windows 窗口框架（渐变标题栏 + 三个标题按钮 + 银白窗体）；
## android = 老安卓 / 老 iOS 的移动桌面。wallpaper：xp = 程序化蓝天草坡壁纸。
const THEMES := {
	"reactos": {"name": "ReactOS", "bg": Color(0.23, 0.43, 0.65), "taskbar": Color(0.75, 0.75, 0.78),
		"win": Color(0.90, 0.90, 0.92), "win_title": Color(0.10, 0.20, 0.55), "text": Color(0.1, 0.1, 0.1)},
	"free95": {"name": "Doors 95", "bg": Color(0.0, 0.5, 0.5), "taskbar": Color(0.75, 0.75, 0.75),
		"win": Color(0.79, 0.79, 0.79), "win_title": Color(0.0, 0.0, 0.5), "text": Color(0.05, 0.05, 0.05)},
	"haiku": {"name": "Haiku", "bg": Color(0.32, 0.42, 0.62), "taskbar": Color(0.85, 0.85, 0.85),
		"win": Color(0.93, 0.93, 0.93), "win_title": Color(0.98, 0.80, 0.10), "text": Color(0.1, 0.1, 0.1)},
	"kolibri": {"name": "KolibriOS", "bg": Color(0.20, 0.48, 0.72), "taskbar": Color(0.96, 0.72, 0.20),
		"win": Color(0.95, 0.95, 0.96), "win_title": Color(0.15, 0.45, 0.80), "text": Color(0.1, 0.1, 0.1)},
	"classic": {"name": "System 7", "bg": Color(0.42, 0.42, 0.42), "taskbar": Color(0.87, 0.87, 0.87),
		"win": Color(0.87, 0.87, 0.87), "win_title": Color(0.95, 0.95, 0.95), "text": Color(0.0, 0.0, 0.0)},
	"freedos": {"name": "FreeDOS", "bg": Color(0.0, 0.0, 0.0), "cli": true, "text": Color(0.7, 0.7, 0.7)},
	"backrom": {"name": "B.u.R.S", "bg": Color(0.13, 0.38, 0.76), "taskbar": Color(0.16, 0.36, 0.82),
		"win": Color(0.925, 0.914, 0.847), "win_title": Color(0.055, 0.31, 0.88), "text": Color(0.06, 0.06, 0.07),
		"chrome": "winxp", "wallpaper": "xp"},
	"pocket": {"name": "PocketOS", "bg": Color(0.07, 0.10, 0.15), "taskbar": Color(0.03, 0.03, 0.04),
		"win": Color(0.97, 0.97, 0.98), "win_title": Color(0.12, 0.34, 0.62), "text": Color(0.08, 0.08, 0.10),
		"chrome": "android"},
	"tablet": {"name": "SlateOS", "bg": Color(0.08, 0.11, 0.16), "taskbar": Color(0.03, 0.03, 0.04),
		"win": Color(0.97, 0.97, 0.98), "win_title": Color(0.12, 0.34, 0.62), "text": Color(0.08, 0.08, 0.10),
		"chrome": "android"},
}

var os_name := "reactos"
var device := "desktop"   # desktop / phone / tablet / laptop / obj93 / item id
var layer_root: Control
var desktop: Control
var taskbar: HBoxContainer
var window_box: HBoxContainer
var windows := []
var active_win
var start_btn: Button
var start_menu: PanelContainer
var start_blocker: Control
var start_host: Control
var boot_overlay: Control
var cli_log: RichTextLabel
var cli_input: LineEdit
var is_cli := false
var battery_lbl: Label
var net_lbl: Label
var handheld_carrier: Label
var clock_lbl: Label
var handheld_clock: Label
## 开机序号。连点两次设备、或者开机动画没放完就关掉再开，
## 旧的那次协程醒来后看到序号变了就退出，不会叠出两套桌面。
var _boot_id := 0

func _ready() -> void:
	add_to_group("ui")
	layer = 98
	visible = false
	# 命令层要清屏 / 关机时发信号，界面这边接住。
	if not ComputerAPI.command_clear.is_connected(_on_cli_clear):
		ComputerAPI.command_clear.connect(_on_cli_clear)
	if not ComputerAPI.command_exit.is_connected(_on_cli_exit):
		ComputerAPI.command_exit.connect(_on_cli_exit)

func _on_cli_clear() -> void:
	if cli_log != null and is_instance_valid(cli_log):
		cli_log.clear()

func _on_cli_exit() -> void:
	close_all()

func open_computer(os2: String, device2: String) -> void:
	open_ui(os2, device2)

func open_device(os2: String, id2: String) -> void:
	open_ui(os2, id2)

func open_ui(os2: String, device2: String) -> void:
	os_name = os2
	device = device2
	# 平板原来和手机共用 PocketOS，只靠尺寸区分。这里换成横屏的 SlateOS。
	if device == "tablet" and os_name == "pocket":
		os_name = "tablet"
	is_cli = THEMES.get(os_name, {}).get("cli", false)
	visible = true
	ComputerAPI.set_device(device)
	_lock_player(true)
	get_tree().call_group("hud", "cross_visible", false)
	_boot()

func close_all() -> void:
	_boot_id += 1
	visible = false
	for c in get_children():
		if c != null:
			c.queue_free()
	windows.clear()
	active_win = null
	taskbar = null
	window_box = null
	start_btn = null
	start_menu = null
	start_blocker = null
	start_host = null
	desktop = null
	clock_lbl = null
	net_lbl = null
	battery_lbl = null
	handheld_carrier = null
	handheld_clock = null
	_lock_player(false)
	get_tree().call_group("hud", "cross_visible", true)

func is_open() -> bool:
	return visible

func _lock_player(v: bool) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set_ui_locked(v)

func _theme() -> Dictionary:
	return THEMES.get(os_name, THEMES["reactos"])

func _screen_size() -> Vector2:
	if device in ["phone"]:
		return Vector2(400, 640)
	if device in ["tablet"]:
		return Vector2(760, 540)
	if device in ["laptop", "obj93"]:
		return Vector2(860, 560)
	return Vector2(1024, 620)

func _boot() -> void:
	_boot_id += 1
	var my_boot := _boot_id
	for c in get_children():
		c.queue_free()
	windows.clear()
	active_win = null
	taskbar = null
	window_box = null
	start_btn = null
	start_menu = null
	start_blocker = null
	start_host = null
	desktop = null
	clock_lbl = null
	net_lbl = null
	battery_lbl = null
	handheld_carrier = null
	handheld_clock = null
	boot_overlay = ColorRect.new()
	(boot_overlay as ColorRect).color = Color(0, 0, 0)
	boot_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(boot_overlay)
	var lines := VBoxContainer.new()
	lines.set_anchors_preset(Control.PRESET_CENTER)
	lines.position = Vector2(-260, -80)
	lines.custom_minimum_size = Vector2(520, 0)
	boot_overlay.add_child(lines)
	var seq: Array = []
	THEME_BOOT(seq)
	for t in seq:
		var l := Label.new()
		l.text = t
		l.add_theme_font_size_override("font_size", 13)
		l.modulate = Color(0.72, 0.72, 0.72)
		lines.add_child(l)
	await get_tree().create_timer(0.9).timeout
	if not visible or my_boot != _boot_id:
		return
	if boot_overlay and is_instance_valid(boot_overlay):
		boot_overlay.queue_free()
	_build_screen()

func THEME_BOOT(seq: Array) -> void:
	match os_name:
		"reactos":
			seq.append_array(["ReactOS Boot Manager", "Loading ntoskrnl.exe…", "Mounting \\SystemRoot", "ReactOS 0.4.15 (GPL)"])
		"free95":
			seq.append_array(["Doors 95 Setup", "HIMEM.SYS testing extended memory… OK", "C:\\> WIN", "Starting Doors 95…"])
		"haiku":
			seq.append_array(["Haiku boot loader", "rocket: icons ready", "Haiku R1/beta5"])
		"kolibri":
			seq.append_array(["KolibriOS loader v1.0", "VESA mode set: 1024x768", "Kernel: kolibri.sys"])
		"classic":
			seq.append_array(["Welcome to System 7.6", "Memory: 32 MB built-in", "Happy Mac."])
		"freedos":
			seq.append_array(["FreeDOS kernel build 2043", "C:\\>"])
		"backrom":
			seq.append_array(["B.u.R.S 2003 Professional — M.E.G. field issue",
				"Copyright (C) M.E.G. Field Systems", "OBJECT 93 // PORTABLE", "Starting desktop…"])
		"pocket":
			seq.append_array(["PocketOS 4.1", L.t("ui_pc_no_service")])
		"tablet":
			seq.append_array(["SlateOS 3.2", L.t("ui_pc_tablet_boot")])
		_:
			seq.append_array(["boot"])

func _fill_screen(c: Control, r: Rect2) -> void:
	c.position = r.position
	c.size = r.size

func _build_screen() -> void:
	var t: Dictionary = _theme()
	var size := _screen_size()
	layer_root = Control.new()
	layer_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(layer_root)
	# 半透明背景
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer_root.add_child(dim)
	# 屏幕矩形（视口正中）
	var vp := layer_root.size
	if vp.x < 1.0:
		vp = get_viewport().get_visible_rect().size
	var rect := Rect2((vp - size) * 0.5, size)
	# 平板单独走横屏桌面布局，手机保留 PocketOS 的竖屏网格
	if device == "tablet":
		_build_tablet(t, rect)
		return
	if device == "phone":
		_build_handheld(t, rect)
		return

	# ---- 桌面系统：经典 Windows 壁纸 + 桌面图标 + 任务栏 ----
	var scr: Control
	if str(t.get("wallpaper", "")) == "xp":
		var wp := XpWallpaper.new()
		_fill_screen(wp, rect)
		layer_root.add_child(wp)
		scr = wp
	else:
		var cr := ColorRect.new()
		cr.color = t["bg"]
		_fill_screen(cr, rect)
		layer_root.add_child(cr)
		scr = cr
	var screen := Control.new()
	_fill_screen(screen, Rect2(Vector2.ZERO, size))
	scr.add_child(screen)
	screen.set_meta("screen", true)
	# 窗口拖到边缘时裁掉，别飘到屏幕外的暗色背景上
	screen.clip_contents = true

	if is_cli:
		_build_cli(scr, t)
		return

	desktop = screen
	_build_desktop_icons(screen, size)
	_build_taskbar(screen, t, size, {})

## 桌面图标：字形在上、白字带深描边在下，选中时垫一块半透明蓝。
func _build_desktop_icons(host: Control, size: Vector2) -> void:
	var icons := [
		["pc_wiki", "📚", _open_wiki],
		["pc_files", "📁", _open_files_app],
		["pc_terminal", "⌨", _open_terminal_app],
		["pc_notepad", "📝", func(): _open_notepad()],
		["pc_about", "ℹ", _open_about],
	]
	var ix := 16
	var iy := 12
	for ic in icons:
		var b := IconButton.new()
		b.name = "DeskIcon"
		b.show_tile = false
		b.glyph = str(ic[1])
		b.label_text = L.t(str(ic[0]))
		b.glyph_px = 30
		b.label_px = 11
		b.label_color = Color(1, 1, 1, 0.96)
		b.custom_minimum_size = Vector2(80, 74)
		b.position = Vector2(ix, iy)
		b.size = Vector2(80, 74)
		b.pressed.connect(ic[2])
		host.add_child(b)
		iy += 84
		if iy > size.y - 140:
			iy = 12
			ix += 88

## 任务栏：开始按钮 + 已开窗口按钮 + 托盘（网络 / 电量 / 时钟）+ 关机。
## 桌面和平板共用，位置和右侧信息由 opts 决定。
func _build_taskbar(host: Control, t: Dictionary, size: Vector2, opts: Dictionary) -> void:
	var bar_h := float(opts.get("h", 34.0))
	var bar_y := float(opts.get("y", size.y - bar_h))
	var show_net := bool(opts.get("net", true))
	var show_batt := bool(opts.get("battery", false))
	var classic := _is_classic(t)
	start_host = host

	var tb := GradientRect.new()
	if classic:
		tb.top_col = Color(0.20, 0.47, 0.90)
		tb.bottom_col = Color(0.09, 0.27, 0.70)
	else:
		tb.top_col = t["taskbar"]
		tb.bottom_col = t["taskbar"]
	tb.position = Vector2(0, bar_y)
	tb.size = Vector2(size.x, bar_h)
	tb.z_index = 10
	host.add_child(tb)

	# 上沿 1px：经典任务栏的高光边
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.50) if classic else Color(0, 0, 0, 0.30)
	rule.position = Vector2(0, bar_y)
	rule.size = Vector2(size.x, 1)
	rule.z_index = 11
	host.add_child(rule)

	taskbar = HBoxContainer.new()
	taskbar.position = Vector2(3, bar_y + 3)
	taskbar.size = Vector2(size.x - 6, bar_h - 6)
	taskbar.z_index = 11
	taskbar.add_theme_constant_override("separation", 4)
	host.add_child(taskbar)

	start_btn = Button.new()
	start_btn.text = "⊞  " + L.t("pc_start")
	start_btn.custom_minimum_size = Vector2(98, bar_h - 8)
	start_btn.tooltip_text = L.t("pc_start")
	start_btn.pressed.connect(_toggle_start_menu)
	_style_start_button(start_btn, t)
	taskbar.add_child(start_btn)

	var os_lbl := Label.new()
	os_lbl.text = "  " + str(t["name"])
	os_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.88) if classic else t["text"])
	os_lbl.add_theme_font_size_override("font_size", 11)
	if classic:
		os_lbl.add_theme_font_override("font", MenuStyle.system_font(600))
	taskbar.add_child(os_lbl)

	# 已开窗口按钮都塞在这里，切窗和最小化都靠它
	window_box = HBoxContainer.new()
	window_box.add_theme_constant_override("separation", 3)
	window_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	taskbar.add_child(window_box)

	if show_net:
		net_lbl = Label.new()
		net_lbl.add_theme_font_size_override("font_size", 11)
		taskbar.add_child(net_lbl)
		_update_net_status()

	if show_batt:
		battery_lbl = Label.new()
		battery_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9) if classic else t["text"])
		battery_lbl.add_theme_font_size_override("font_size", 11)
		taskbar.add_child(battery_lbl)
		_update_battery()

	if classic:
		clock_lbl = Label.new()
		clock_lbl.add_theme_font_size_override("font_size", 11)
		clock_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
		clock_lbl.custom_minimum_size = Vector2(46, 0)
		clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		taskbar.add_child(clock_lbl)
		_update_clock()

	var shut := Button.new()
	shut.text = "⏻"
	shut.tooltip_text = L.t("pc_shutdown")
	shut.custom_minimum_size = Vector2(30, bar_h - 8)
	shut.pressed.connect(close_all)
	_style_task_button(shut, t)
	taskbar.add_child(shut)

## 经典 Windows 的开始按钮：绿色底 + 白色粗体。
func _style_start_button(b: Button, t: Dictionary) -> void:
	if not _is_classic(t):
		return
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.24, 0.55, 0.16)
	n.border_color = Color(0.13, 0.34, 0.08)
	n.set_border_width_all(1)
	n.set_corner_radius_all(4)
	n.content_margin_left = 10
	n.content_margin_right = 10
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0.33, 0.67, 0.22)
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = Color(0.18, 0.43, 0.11)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", n)
	b.add_theme_color_override("font_color", Color(1, 1, 1))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(0.92, 0.96, 0.90))
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_font_override("font", MenuStyle.system_font(600))

## 经典任务栏按钮：银蓝底 + 1px 亮边，按下时压暗。
func _style_task_button(b: Button, t: Dictionary) -> void:
	if not _is_classic(t):
		return
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.78, 0.84, 0.94)
	n.border_color = Color(0.98, 0.99, 1.0, 0.95)
	n.set_border_width_all(1)
	n.set_corner_radius_all(2)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0.88, 0.92, 0.99)
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = Color(0.62, 0.70, 0.85)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_color_override("font_color", Color(0.05, 0.09, 0.18))
	b.add_theme_color_override("font_hover_color", Color(0, 0, 0))
	b.add_theme_color_override("font_pressed_color", Color(0.05, 0.09, 0.18))
	b.add_theme_font_size_override("font_size", 11)

func _is_classic(t: Dictionary) -> bool:
	return str(t.get("chrome", "")) == "winxp"

func _flat_box(col: Color, radius := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	return sb

func _clock_text() -> String:
	var tm := Time.get_time_dict_from_system()
	return "%02d:%02d" % [int(tm.get("hour", 0)), int(tm.get("minute", 0))]

func _update_clock() -> void:
	if clock_lbl != null and is_instance_valid(clock_lbl):
		clock_lbl.text = _clock_text()
	if handheld_clock != null and is_instance_valid(handheld_clock):
		handheld_clock.text = _clock_text()

## 窗口正文的经典控件皮肤：银灰按钮、白底输入框、白底下拉、绿色进度条。
func _classic_theme(t: Dictionary) -> Theme:
	var th := Theme.new()
	var silver := Color(0.86, 0.85, 0.80)
	var edge := Color(0.42, 0.42, 0.40)
	var ink := Color(0.06, 0.06, 0.07)

	var btn := StyleBoxFlat.new()
	btn.bg_color = silver
	btn.border_color = edge
	btn.set_border_width_all(1)
	btn.set_corner_radius_all(2)
	btn.content_margin_left = 10
	btn.content_margin_right = 10
	btn.content_margin_top = 3
	btn.content_margin_bottom = 3
	var btn_h := btn.duplicate() as StyleBoxFlat
	btn_h.bg_color = Color(0.94, 0.93, 0.88)
	btn_h.border_color = Color(0.19, 0.42, 0.77)
	var btn_p := btn.duplicate() as StyleBoxFlat
	btn_p.bg_color = Color(0.74, 0.73, 0.69)
	th.set_stylebox("normal", "Button", btn)
	th.set_stylebox("hover", "Button", btn_h)
	th.set_stylebox("pressed", "Button", btn_p)
	th.set_stylebox("focus", "Button", btn_h)
	th.set_stylebox("disabled", "Button", btn)
	th.set_color("font_color", "Button", ink)
	th.set_color("font_hover_color", "Button", Color(0, 0, 0))
	th.set_color("font_pressed_color", "Button", Color(0, 0, 0))
	th.set_color("font_disabled_color", "Button", Color(0.5, 0.5, 0.5))
	th.set_font_size("font_size", "Button", 13)

	var white := StyleBoxFlat.new()
	white.bg_color = Color(1, 1, 1)
	white.border_color = Color(0.45, 0.60, 0.74)
	white.set_border_width_all(1)
	white.content_margin_left = 6
	white.content_margin_right = 6
	white.content_margin_top = 3
	white.content_margin_bottom = 3
	var focus := white.duplicate() as StyleBoxFlat
	focus.border_color = Color(0.19, 0.42, 0.77)
	for tn in ["LineEdit", "TextEdit"]:
		th.set_stylebox("normal", tn, white)
		th.set_stylebox("focus", tn, focus)
		th.set_stylebox("read_only", tn, white)
		th.set_color("font_color", tn, ink)
		th.set_color("font_placeholder_color", tn, Color(0.45, 0.45, 0.45))
		th.set_color("caret_color", tn, Color(0, 0, 0))
		th.set_color("selection_color", tn, Color(0.19, 0.42, 0.77, 0.30))
		th.set_font_size("font_size", tn, 13)

	for tn in ["OptionButton"]:
		th.set_stylebox("normal", tn, btn)
		th.set_stylebox("hover", tn, btn_h)
		th.set_stylebox("pressed", tn, btn_p)
		th.set_stylebox("focus", tn, btn_h)
		th.set_stylebox("disabled", tn, btn)
		th.set_color("font_color", tn, ink)
		th.set_color("font_hover_color", tn, Color(0, 0, 0))
		th.set_font_size("font_size", tn, 13)

	var menu := StyleBoxFlat.new()
	menu.bg_color = Color(1, 1, 1)
	menu.border_color = edge
	menu.set_border_width_all(1)
	th.set_stylebox("panel", "PopupMenu", menu)
	th.set_stylebox("hover", "PopupMenu", _flat_box(Color(0.19, 0.42, 0.77)))
	th.set_color("font_color", "PopupMenu", ink)
	th.set_color("font_hover_color", "PopupMenu", Color(1, 1, 1))
	th.set_font_size("font_size", "PopupMenu", 13)

	var trough := StyleBoxFlat.new()
	trough.bg_color = Color(1, 1, 1)
	trough.border_color = edge
	trough.set_border_width_all(1)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.20, 0.62, 0.25)
	th.set_stylebox("background", "ProgressBar", trough)
	th.set_stylebox("fill", "ProgressBar", fill)

	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.90, 0.90, 0.87)
	track.border_color = Color(0.55, 0.55, 0.52)
	track.set_border_width_all(1)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(0.78, 0.77, 0.73)
	grab.border_color = Color(0.45, 0.45, 0.42)
	grab.set_border_width_all(1)
	for tn in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", tn, track)
		th.set_stylebox("grabber", tn, grab)
		th.set_stylebox("grabber_highlight", tn, grab)
		th.set_stylebox("grabber_pressed", tn, grab)

	th.set_color("font_color", "Label", ink)
	th.set_color("font_color", "CheckBox", ink)
	th.set_color("font_color", "RichTextLabel", ink)
	th.set_font_size("font_size", "Label", 13)
	th.set_font_size("normal_font_size", "RichTextLabel", 13)
	return th

## 列表行：平底、悬停浅蓝，比一排凸起按钮更像资源管理器。
func _style_list_button(b: Button, t: Dictionary) -> void:
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var h := _flat_box(Color(0.19, 0.42, 0.77, 0.16))
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_color_override("font_color", t["text"])
	b.add_theme_color_override("font_hover_color", Color(0.04, 0.10, 0.24))
	b.add_theme_font_size_override("font_size", 12)

## 开始菜单：点开始按钮弹出，点菜单外任意位置关闭。
## 经典 Windows 下是白底 + 蓝色标题条 + 关机页脚。
func _toggle_start_menu() -> void:
	if start_menu != null and is_instance_valid(start_menu):
		_close_start_menu()
		return
	if start_host == null or not is_instance_valid(start_host) or taskbar == null:
		return
	var t: Dictionary = _theme()
	var classic := _is_classic(t)

	# 透明挡板铺满屏幕，先吃掉外部点击，再关菜单
	start_blocker = ColorRect.new()
	start_blocker.color = Color(0, 0, 0, 0.01)
	start_blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	start_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	start_blocker.z_index = 60
	start_blocker.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			_close_start_menu())
	start_host.add_child(start_blocker)

	var items := [
		["📁", "pc_files", _open_files_app],
		["📚", "pc_wiki", _open_wiki],
		["📝", "pc_notepad", func(): _open_notepad()],
		["⚙", "pc_settings", _open_settings],
	]
	var row_h := 30.0
	var head_h := 46.0 if classic else 0.0
	var foot_h := 30.0 if classic else 0.0
	var menu_w := 224.0
	var menu_h := head_h + row_h * items.size() + foot_h + 6.0
	start_menu = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	if classic:
		sb.bg_color = Color(0.99, 0.99, 1.0)
		sb.border_color = Color(0.05, 0.22, 0.62)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		sb.shadow_color = Color(0, 0, 0, 0.38)
		sb.shadow_size = 10
	else:
		sb.bg_color = t["win"]
		sb.border_color = Color(0.05, 0.05, 0.05, 0.85)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
	start_menu.add_theme_stylebox_override("panel", sb)
	start_menu.position = Vector2(3, taskbar.position.y - menu_h - 3)
	start_menu.size = Vector2(menu_w, menu_h)
	start_menu.z_index = 61
	start_host.add_child(start_menu)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	start_menu.add_child(box)

	if classic:
		var head := GradientRect.new()
		head.top_col = Color(0.06, 0.24, 0.66)
		head.bottom_col = Color(0.20, 0.50, 0.92)
		head.custom_minimum_size = Vector2(0, head_h)
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(head)
		var name_lbl := Label.new()
		name_lbl.text = "  " + str(t["name"])
		name_lbl.add_theme_color_override("font_color", Color(1, 1, 1))
		name_lbl.add_theme_font_override("font", MenuStyle.system_font(600))
		name_lbl.add_theme_font_size_override("font_size", 15)
		name_lbl.position = Vector2(6, 4)
		head.add_child(name_lbl)
		var sub := Label.new()
		sub.text = "  M.E.G. field issue"
		sub.add_theme_color_override("font_color", Color(1, 1, 1, 0.72))
		sub.add_theme_font_size_override("font_size", 10)
		sub.position = Vector2(6, 26)
		head.add_child(sub)

	for it in items:
		var b := Button.new()
		b.text = str(it[0]) + "   " + L.t(str(it[1]))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(menu_w - 10, row_h - 2)
		b.add_theme_color_override("font_color", t["text"])
		b.add_theme_font_size_override("font_size", 13)
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color(0, 0, 0, 0)
		var hot := StyleBoxFlat.new()
		if classic:
			hot.bg_color = Color(0.19, 0.42, 0.77)
			b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
			b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
		else:
			hot.bg_color = Color(t["win_title"].r, t["win_title"].g, t["win_title"].b, 0.35)
		b.add_theme_stylebox_override("normal", flat)
		b.add_theme_stylebox_override("hover", hot)
		b.add_theme_stylebox_override("pressed", hot)
		var action: Callable = it[2]
		b.pressed.connect(func():
			_close_start_menu()
			action.call())
		box.add_child(b)

	if classic:
		var foot := Button.new()
		foot.text = "⏻   " + L.t("pc_shutdown") + "  "
		foot.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		foot.custom_minimum_size = Vector2(menu_w - 10, foot_h - 2)
		foot.add_theme_color_override("font_color", t["text"])
		foot.add_theme_color_override("font_hover_color", Color(1, 1, 1))
		foot.add_theme_font_size_override("font_size", 12)
		var f_flat := StyleBoxFlat.new()
		f_flat.bg_color = Color(0.88, 0.91, 0.96)
		var f_hot := StyleBoxFlat.new()
		f_hot.bg_color = Color(0.19, 0.42, 0.77)
		foot.add_theme_stylebox_override("normal", f_flat)
		foot.add_theme_stylebox_override("hover", f_hot)
		foot.add_theme_stylebox_override("pressed", f_hot)
		foot.pressed.connect(func():
			_close_start_menu()
			close_all())
		box.add_child(foot)

func _close_start_menu() -> void:
	if start_menu != null and is_instance_valid(start_menu):
		start_menu.queue_free()
	start_menu = null
	if start_blocker != null and is_instance_valid(start_blocker):
		start_blocker.queue_free()
	start_blocker = null

## 按 windows 数组重建任务栏按钮。窗口增删、切窗、最小化都调它。
func _refresh_window_buttons() -> void:
	if window_box == null or not is_instance_valid(window_box):
		return
	for c in window_box.get_children():
		window_box.remove_child(c)
		c.queue_free()
	var t: Dictionary = _theme()
	var classic := _is_classic(t)
	for w in windows:
		if not is_instance_valid(w):
			continue
		var b := Button.new()
		b.text = str(w.get_meta("title", "?"))
		b.tooltip_text = b.text
		b.clip_text = true
		b.custom_minimum_size = Vector2(120, 24)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if classic:
			_style_task_button(b, t)
			if w == active_win and not bool(w.get_meta("minimized", false)):
				# 当前窗口：按钮压暗成"已按下"，白字
				var on := StyleBoxFlat.new()
				on.bg_color = Color(0.30, 0.48, 0.78)
				on.border_color = Color(0.10, 0.20, 0.42)
				on.set_border_width_all(1)
				on.set_corner_radius_all(2)
				b.add_theme_stylebox_override("normal", on)
				b.add_theme_color_override("font_color", Color(1, 1, 1))
		elif w == active_win and not bool(w.get_meta("minimized", false)):
			var on2 := StyleBoxFlat.new()
			on2.bg_color = Color(0.30, 0.50, 0.80, 0.65)
			on2.corner_radius_top_left = 2
			on2.corner_radius_top_right = 2
			on2.corner_radius_bottom_left = 2
			on2.corner_radius_bottom_right = 2
			b.add_theme_stylebox_override("normal", on2)
		if bool(w.get_meta("minimized", false)):
			b.modulate = Color(1, 1, 1, 0.5)
		b.pressed.connect(_on_window_button.bind(w))
		window_box.add_child(b)

## 点任务栏窗口按钮：已最小化就恢复，当前窗口再点一次就最小化，其余情况前置
func _on_window_button(w) -> void:
	if not is_instance_valid(w):
		return
	if bool(w.get_meta("minimized", false)):
		_restore_window(w)
	elif w == active_win:
		_minimize_window(w)
	else:
		_raise_window(w)

func _raise_window(w) -> void:
	if not is_instance_valid(w):
		return
	var parent: Node = w.get_parent()
	if parent != null:
		parent.move_child(w, parent.get_child_count() - 1)
	w.set_meta("minimized", false)
	w.visible = true
	active_win = w
	_refresh_window_buttons()

func _minimize_window(w) -> void:
	if not is_instance_valid(w):
		return
	w.set_meta("minimized", true)
	w.visible = false
	if active_win == w:
		active_win = null
	_refresh_window_buttons()

func _restore_window(w) -> void:
	if not is_instance_valid(w):
		return
	w.set_meta("minimized", false)
	w.visible = true
	_raise_window(w)

func _close_window(w) -> void:
	if not is_instance_valid(w):
		return
	Audio.play_ui("close")
	windows.erase(w)
	if active_win == w:
		active_win = null
	w.queue_free()
	_refresh_window_buttons()

## 平板：老安卓风横屏桌面——顶部状态栏、圆角图标网格、底部导航栏。
func _build_tablet(t: Dictionary, rect: Rect2) -> void:
	var size := rect.size
	var bezel := 16.0
	var shell := PanelContainer.new()
	shell.position = rect.position - Vector2(bezel, bezel)
	shell.size = size + Vector2(bezel * 2, bezel * 2)
	var sbs := StyleBoxFlat.new()
	sbs.bg_color = Color(0.04, 0.04, 0.05)
	sbs.border_color = Color(0.24, 0.25, 0.28)
	sbs.set_border_width_all(2)
	sbs.set_corner_radius_all(20)
	shell.add_theme_stylebox_override("panel", sbs)
	layer_root.add_child(shell)

	var scr := PanelContainer.new()
	scr.position = rect.position
	scr.size = size
	var scrsb := StyleBoxFlat.new()
	scrsb.bg_color = t["bg"]
	scrsb.set_corner_radius_all(10)
	scr.add_theme_stylebox_override("panel", scrsb)
	layer_root.add_child(scr)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	scr.add_child(root)

	# 壁纸：深蓝渐变
	var wall := GradientRect.new()
	wall.top_col = Color(0.11, 0.19, 0.31)
	wall.bottom_col = Color(0.03, 0.05, 0.09)
	_fill_screen(wall, Rect2(Vector2.ZERO, size))
	root.add_child(wall)

	# 应用区：图标与窗口都放在这一层，状态栏和导航栏压在上面
	var top_h := 26.0
	var nav_h := 40.0
	desktop = Control.new()
	desktop.position = Vector2(0, top_h)
	desktop.size = Vector2(size.x, size.y - top_h - nav_h)
	desktop.clip_contents = true
	desktop.set_meta("screen", true)
	root.add_child(desktop)

	# 顶部状态栏：黑底白字
	var status := ColorRect.new()
	status.color = Color(0.02, 0.02, 0.03, 0.96)
	status.position = Vector2.ZERO
	status.size = Vector2(size.x, top_h)
	status.z_index = 20
	root.add_child(status)
	var title := Label.new()
	title.text = "  " + str(t["name"]) + "  ·  " + L.t("device_tablet")
	title.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	title.add_theme_font_size_override("font_size", 11)
	title.position = Vector2(4, 5)
	status.add_child(title)

	net_lbl = Label.new()
	net_lbl.add_theme_font_size_override("font_size", 10)
	net_lbl.position = Vector2(size.x - 262, 6)
	status.add_child(net_lbl)
	battery_lbl = Label.new()
	battery_lbl.add_theme_font_size_override("font_size", 10)
	battery_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	battery_lbl.position = Vector2(size.x - 112, 6)
	status.add_child(battery_lbl)
	clock_lbl = Label.new()
	clock_lbl.add_theme_font_size_override("font_size", 10)
	clock_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	clock_lbl.position = Vector2(size.x - 46, 6)
	status.add_child(clock_lbl)
	_update_net_status()
	_update_battery()
	_update_clock()

	# 圆角图标网格：5 列居中
	var apps := [
		["app_wiki", "📚", Color(0.80, 0.40, 0.18), _open_wiki],
		["app_files", "📁", Color(0.24, 0.50, 0.86), _open_files_app],
		["app_terminal", ">_", Color(0.10, 0.10, 0.12), _open_terminal_app],
		["app_notepad", "📝", Color(0.94, 0.76, 0.18), func(): _open_notepad()],
		["app_settings", "⚙", Color(0.36, 0.38, 0.44), _open_settings],
		["app_about", "ℹ", Color(0.30, 0.62, 0.42), _open_about],
	]
	var cell := 104.0
	var cols := 5
	var rows := int(ceil(float(apps.size()) / float(cols)))
	var left := (size.x - cell * cols) * 0.5
	var top := maxf(18.0, (desktop.size.y - cell * rows) * 0.5 - 24.0)
	for i in range(apps.size()):
		var a: Array = apps[i]
		var b := IconButton.new()
		b.show_tile = true
		b.tile_color = a[2]
		b.glyph = str(a[1])
		b.label_text = L.t(str(a[0]))
		b.glyph_px = 28
		b.label_px = 11
		b.tile_size = 58.0
		b.position = Vector2(left + (i % cols) * cell, top + (i / cols) * cell)
		b.size = Vector2(cell, 96)
		b.pressed.connect(a[3])
		desktop.add_child(b)

	_build_nav_bar(root, size, nav_h, true)

## 移动设备的底部导航栏：返回 / 主页 / 任务，右侧可挂时钟。
func _build_nav_bar(root: Control, size: Vector2, nav_h: float, with_clock: bool) -> void:
	var nav := ColorRect.new()
	nav.color = Color(0.02, 0.02, 0.03, 0.97)
	nav.position = Vector2(0, size.y - nav_h)
	nav.size = Vector2(size.x, nav_h)
	nav.z_index = 20
	root.add_child(nav)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.12)
	line.position = Vector2(0, size.y - nav_h)
	line.size = Vector2(size.x, 1)
	line.z_index = 21
	root.add_child(line)

	var glyphs := ["◀", "●", "▢"]
	var bw := 64.0
	var gap := 8.0
	var x0 := (size.x - (bw * 3.0 + gap * 2.0)) * 0.5
	for i in range(3):
		var b := Button.new()
		b.text = glyphs[i]
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_color_override("font_color", Color(1, 1, 1, 0.86))
		b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
		b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
		var empty := StyleBoxEmpty.new()
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(st, empty)
		# 导航条本身 z=20，按键必须压在它上面，否则会被整条黑色底吞掉
		b.z_index = 21
		b.position = Vector2(x0 + i * (bw + gap), size.y - nav_h + 6)
		b.size = Vector2(bw, nav_h - 12)
		b.pressed.connect(close_all)
		root.add_child(b)
	if with_clock:
		var clk := Label.new()
		var tm := Time.get_time_dict_from_system()
		clk.text = "%02d:%02d" % [int(tm.get("hour", 0)), int(tm.get("minute", 0))]
		clk.add_theme_font_size_override("font_size", 11)
		clk.add_theme_color_override("font_color", Color(1, 1, 1, 0.82))
		clk.position = Vector2(size.x - 56, size.y - nav_h + 12)
		clk.z_index = 21
		root.add_child(clk)

## 手机：老安卓 / 老 iOS 竖屏桌面——顶部状态栏、大时钟、圆角图标网格、底部导航栏。
func _build_handheld(t: Dictionary, rect: Rect2) -> void:
	var size := rect.size
	# 外壳
	var shell := PanelContainer.new()
	var bezel := 10.0
	shell.position = rect.position - Vector2(bezel, bezel * 2.2)
	shell.size = size + Vector2(bezel * 2, bezel * 4.2)
	var sbs := StyleBoxFlat.new()
	sbs.bg_color = Color(0.05, 0.05, 0.06)
	sbs.border_color = Color(0.22, 0.22, 0.25)
	sbs.set_border_width_all(2)
	sbs.set_corner_radius_all(22)
	shell.add_theme_stylebox_override("panel", sbs)
	layer_root.add_child(shell)

	# 屏幕
	var scr := PanelContainer.new()
	scr.position = rect.position
	scr.size = size
	var scrsb := StyleBoxFlat.new()
	scrsb.bg_color = t["bg"]
	scrsb.set_corner_radius_all(12)
	scr.add_theme_stylebox_override("panel", scrsb)
	layer_root.add_child(scr)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	scr.add_child(root)

	# 壁纸：深蓝渐变
	var wall := GradientRect.new()
	wall.top_col = Color(0.13, 0.23, 0.40)
	wall.bottom_col = Color(0.03, 0.05, 0.10)
	_fill_screen(wall, Rect2(Vector2.ZERO, size))
	root.add_child(wall)

	var sb_h := 24.0
	var nav_h := 42.0

	# 应用区
	var apps_host := Control.new()
	apps_host.position = Vector2(0, sb_h)
	apps_host.size = Vector2(size.x, size.y - sb_h - nav_h)
	apps_host.clip_contents = true
	apps_host.set_meta("screen", true)
	root.add_child(apps_host)
	desktop = apps_host

	# 大时钟：老安卓桌面最醒目的那块
	var clock_big := Label.new()
	clock_big.add_theme_font_override("font", MenuStyle.system_font(600))
	clock_big.add_theme_font_size_override("font_size", 34)
	clock_big.add_theme_color_override("font_color", Color(1, 1, 1, 0.94))
	clock_big.position = Vector2(20, 12)
	clock_big.text = _clock_text()
	apps_host.add_child(clock_big)
	handheld_clock = clock_big
	var date_lbl := Label.new()
	date_lbl.text = str(t["name"]) + "  ·  " + L.t("device_phone")
	date_lbl.add_theme_font_size_override("font_size", 11)
	date_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	date_lbl.position = Vector2(22, 58)
	apps_host.add_child(date_lbl)

	# 圆角图标网格：4 列
	var apps := [
		["app_wiki", "📖", Color(0.80, 0.40, 0.18), _open_wiki],
		["app_files", "📁", Color(0.24, 0.50, 0.86), _open_files_app],
		["app_terminal", ">_", Color(0.10, 0.10, 0.12), _open_terminal_app],
		["app_notepad", "📝", Color(0.94, 0.76, 0.18), func(): _open_notepad()],
		["app_flashlight", "🔦", Color(0.36, 0.38, 0.44), _toggle_phone_light],
		["app_about", "ℹ", Color(0.30, 0.62, 0.42), _open_about],
	]
	var cell := 92.0
	var cols := 4
	var left := (size.x - cell * cols) * 0.5
	var top := 96.0
	for i in range(apps.size()):
		var a: Array = apps[i]
		var b := IconButton.new()
		b.show_tile = true
		b.tile_color = a[2]
		b.glyph = str(a[1])
		b.label_text = L.t(str(a[0]))
		b.glyph_px = 26
		b.label_px = 10
		b.tile_size = 54.0
		b.position = Vector2(left + (i % cols) * cell, top + (i / cols) * 100.0)
		b.size = Vector2(cell, 94)
		b.pressed.connect(a[3])
		apps_host.add_child(b)

	# 页点
	for i in range(2):
		var dot := PanelContainer.new()
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = Color(1, 1, 1, 0.85 if i == 0 else 0.30)
		dsb.set_corner_radius_all(3)
		dot.add_theme_stylebox_override("panel", dsb)
		dot.position = Vector2(size.x * 0.5 - 12 + i * 14, top + 212.0)
		dot.size = Vector2(6, 6)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		apps_host.add_child(dot)

	# 顶部状态栏：黑底白字
	var status := ColorRect.new()
	status.color = Color(0.02, 0.02, 0.03, 0.96)
	status.position = Vector2.ZERO
	status.size = Vector2(size.x, sb_h)
	status.z_index = 20
	root.add_child(status)
	var carrier := Label.new()
	carrier.add_theme_font_size_override("font_size", 10)
	carrier.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	carrier.position = Vector2(8, 4)
	status.add_child(carrier)
	handheld_carrier = carrier
	_update_net_status()

	battery_lbl = Label.new()
	battery_lbl.add_theme_font_size_override("font_size", 10)
	battery_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	battery_lbl.position = Vector2(size.x - 104, 4)
	status.add_child(battery_lbl)
	_update_battery()

	clock_lbl = Label.new()
	clock_lbl.add_theme_font_size_override("font_size", 10)
	clock_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	clock_lbl.position = Vector2(size.x - 44, 4)
	status.add_child(clock_lbl)
	_update_clock()

	_build_nav_bar(root, size, nav_h, false)

func _update_battery() -> void:
	if battery_lbl == null:
		return
	var p = get_tree().get_first_node_in_group("player")
	if p:
		battery_lbl.text = " " + L.tf("device_battery", [int(p.battery)]) + " "

func _update_net_status() -> void:
	var online := ComputerAPI.net_available()
	var latency_ms := ComputerAPI.net_latency_ms()

	var net_str := ""
	var col := Color.WHITE
	if online:
		net_str = "📶 " + str(latency_ms) + " ms"
		col = Color(0.2, 0.85, 0.3)
	else:
		net_str = "✖ " + L.t("pc_net_offline")
		col = Color(0.85, 0.35, 0.35)

	if net_lbl and is_instance_valid(net_lbl):
		net_lbl.text = "  " + net_str + "  "
		net_lbl.add_theme_color_override("font_color", col)

	if handheld_carrier and is_instance_valid(handheld_carrier):
		var t: Dictionary = _theme()
		handheld_carrier.text = "  " + str(t["name"]) + "   ·   " + net_str
		handheld_carrier.add_theme_color_override("font_color",
			Color(1, 1, 1, 0.9) if str(t.get("chrome", "")) == "android" else t["text"])

func _format_size(sz: int) -> String:
	if sz < 1024:
		return str(sz) + " B"
	elif sz < 1048576:
		return str(snappedf(float(sz) / 1024.0, 0.1)) + " KB"
	return str(snappedf(float(sz) / 1048576.0, 0.1)) + " MB"

## 磁盘占用：已用 / 总容量
func _disk_line() -> String:
	var d: Dictionary = ComputerAPI.disk_info()
	if int(d.get("quota", 0)) <= 0:
		return ""
	return L.tf("pc_disk_usage_short", [_format_size(int(d.get("used", 0))), _format_size(int(d.get("quota", 0)))])

func _build_cli(scr: Control, t: Dictionary) -> void:
	cli_log = RichTextLabel.new()
	cli_log.bbcode_enabled = false
	cli_log.add_theme_color_override("default_color", t["text"])
	cli_log.set_anchors_preset(Control.PRESET_FULL_RECT)
	cli_log.size -= Vector2(30, 60)
	cli_log.position = Vector2(15, 10)
	scr.add_child(cli_log)
	cli_log.add_text("FreeDOS [Version 1.3]\n" + L.t("ui_pc_dos_help") + "\n\nC:\\>")
	cli_log.scroll_following = true
	cli_input = LineEdit.new()
	cli_input.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cli_input.position = Vector2(15, scr.size.y - 40)
	cli_input.custom_minimum_size.y = 28
	cli_input.text_submitted.connect(_cli_cmd)
	MenuStyle.apply_line_edit(cli_input)
	cli_input.add_theme_color_override("font_color", t["text"])
	scr.add_child(cli_input)
	cli_input.grab_focus()
	var note := Button.new()
	note.text = "⏻"
	note.position = Vector2(scr.size.x - 46, 6)
	note.custom_minimum_size = Vector2(40, 32)
	note.pressed.connect(close_all)
	scr.add_child(note)
	MenuStyle.add_scanlines(scr, 0.22)

func _cli_cmd(text: String) -> void:
	cli_input.text = ""
	var out := ComputerAPI.run_command(text)
	if cli_log == null or not is_instance_valid(cli_log):
		return
	cli_log.append_text(" " + text + "\n" + out + "\nC:\\>")

# ---------------- 窗口框架 ----------------

func _make_window(title: String, size2: Vector2) -> PanelContainer:
	var t: Dictionary = _theme()
	var classic := _is_classic(t)
	_close_start_menu()
	if desktop:
		size2.x = minf(size2.x, desktop.size.x - 12.0)
		size2.y = minf(size2.y, desktop.size.y - 12.0)
	Audio.play_ui("open")
	var win := PanelContainer.new()
	win.set_meta("title", title)
	win.set_meta("minimized", false)
	win.set_meta("maxed", false)
	win.position = (desktop.size / 2 - size2 / 2) if desktop else Vector2(80, 60)
	win.custom_minimum_size = size2
	win.size = size2
	var sb := StyleBoxFlat.new()
	if classic:
		# 经典 Windows：深蓝外框包住标题栏与银白窗体
		sb.bg_color = Color(0.10, 0.28, 0.62)
		sb.border_color = Color(0.03, 0.13, 0.38)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(4)
		sb.shadow_color = Color(0, 0, 0, 0.32)
		sb.shadow_size = 8
		sb.content_margin_left = 3
		sb.content_margin_right = 3
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
	else:
		sb.bg_color = t["win"]
		sb.border_color = Color(0.1, 0.1, 0.1, 0.8)
		sb.set_border_width_all(1)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		sb.content_margin_top = 2
		sb.content_margin_bottom = 4
	win.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	win.add_child(v)

	var bar := TitleBar.new()
	bar.custom_minimum_size = Vector2(0, 26)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.title = title
	bar.font = MenuStyle.system_font(600)
	bar.font_px = 12
	if classic:
		bar.top_col = Color(0.03, 0.19, 0.66)
		bar.bottom_col = Color(0.20, 0.52, 0.95)
	else:
		bar.top_col = t["win_title"]
		bar.bottom_col = t["win_title"]
	v.add_child(bar)

	# 三个标题按钮：最小化 / 最大化 / 关闭
	var bm := _title_button("—", L.t("pc_minimize"), classic)
	var bmax := _title_button("□", L.t("pc_maximize"), classic)
	var bx := _title_button("✕", L.t("pc_close"), classic)
	if classic:
		bx.add_theme_color_override("font_color", Color(0.66, 0.08, 0.05))
		bx.add_theme_color_override("font_hover_color", Color(0.82, 0.10, 0.06))
	# 最小化只给有任务栏的设备。手机没有任务栏，收起来就找不回来了。
	bm.visible = taskbar != null
	bar.add_child(bm)
	bar.add_child(bmax)
	bar.add_child(bx)
	_place_title_buttons(bm, bmax, bx)

	bm.pressed.connect(func(): _minimize_window(win))
	bmax.pressed.connect(func(): _toggle_maximize(win))
	bx.pressed.connect(func(): _close_window(win))

	bar.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
			_raise_window(win)
		elif ev is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			if bool(win.get_meta("maxed", false)):
				return
			# 拖动时留 80px 在屏幕内，标题栏不会被拖到看不见的地方
			var area: Vector2 = desktop.size if desktop != null else size2
			var lo_x := 80.0 - win.size.x
			var hi_x := area.x - 80.0
			if hi_x < lo_x:
				hi_x = lo_x
			var np: Vector2 = win.position + ev.relative
			np.x = clampf(np.x, lo_x, hi_x)
			np.y = clampf(np.y, 0.0, maxf(0.0, area.y - 28.0))
			win.position = np)

	var body := PanelContainer.new()
	body.custom_minimum_size = size2 - Vector2(10, 36)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = t["win"]
	bsb.border_color = Color(0.40, 0.40, 0.38)
	bsb.set_border_width_all(1)
	bsb.content_margin_left = 0
	bsb.content_margin_right = 0
	bsb.content_margin_top = 0
	bsb.content_margin_bottom = 0
	body.add_theme_stylebox_override("panel", bsb)
	if classic:
		body.theme = _classic_theme(t)
	v.add_child(body)
	(desktop if desktop else layer_root).add_child(win)
	windows.append(win)
	_refresh_window_buttons()
	_raise_window(win)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 10)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	pad.add_child(inner)
	body.add_child(pad)
	body.set_meta("inner", inner)
	Audio.hook_buttons(win)
	return body

## 标题按钮贴右上角：最大化后标题栏变宽，锚点会带着按钮一起走。
func _place_title_buttons(bm: Button, bmax: Button, bx: Button) -> void:
	for pair in [[bx, 3], [bmax, 25], [bm, 47]]:
		var b: Button = pair[0]
		var off: int = pair[1]
		b.anchor_left = 1.0
		b.anchor_right = 1.0
		b.anchor_top = 0.0
		b.anchor_bottom = 0.0
		b.offset_left = -off - 19
		b.offset_right = -off
		b.offset_top = 3
		b.offset_bottom = 23

func _title_button(glyph: String, tip: String, classic: bool) -> Button:
	var b := Button.new()
	b.text = glyph
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if classic:
		var n := StyleBoxFlat.new()
		n.bg_color = Color(0.87, 0.86, 0.81)
		n.border_color = Color(1, 1, 1, 0.95)
		n.set_border_width_all(1)
		n.set_corner_radius_all(2)
		var h := n.duplicate() as StyleBoxFlat
		h.bg_color = Color(0.97, 0.96, 0.92)
		var p := n.duplicate() as StyleBoxFlat
		p.bg_color = Color(0.70, 0.69, 0.65)
		b.add_theme_stylebox_override("normal", n)
		b.add_theme_stylebox_override("hover", h)
		b.add_theme_stylebox_override("pressed", p)
		b.add_theme_color_override("font_color", Color(0.08, 0.08, 0.08))
		b.add_theme_color_override("font_hover_color", Color(0, 0, 0))
	return b

## 最大化 / 还原：记下原位置与最小尺寸，再铺满应用区。
func _toggle_maximize(w) -> void:
	if not is_instance_valid(w):
		return
	if bool(w.get_meta("maxed", false)):
		w.position = w.get_meta("restore_pos", Vector2.ZERO)
		w.custom_minimum_size = w.get_meta("restore_min", Vector2.ZERO)
		w.size = w.get_meta("restore_size", w.size)
		w.set_meta("maxed", false)
	else:
		w.set_meta("restore_pos", w.position)
		w.set_meta("restore_size", w.size)
		w.set_meta("restore_min", w.custom_minimum_size)
		var area: Vector2 = desktop.size if desktop != null else w.size
		w.position = Vector2.ZERO
		w.custom_minimum_size = Vector2.ZERO
		w.size = area
		w.set_meta("maxed", true)
	_raise_window(w)

func _win_inner(body: PanelContainer) -> VBoxContainer:
	return body.get_meta("inner")

func _mk_label(t2: String, color: Color, size := 13) -> Label:
	var l := Label.new()
	l.text = t2
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	return l

# ---------------- 应用 ----------------

func _open_wiki() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_wiki"), Vector2(680, 480))
	var inner := _win_inner(body)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	inner.add_child(top)
	var search := LineEdit.new()
	search.placeholder_text = L.t("pc_search")
	search.custom_minimum_size = Vector2(200, 30)
	top.add_child(search)
	var cat := OptionButton.new()
	for ck in [["pc_pages_levels", "level"], ["pc_pages_entities", "entity"], ["pc_pages_objects", "object"], ["pc_pages_groups", "group"]]:
		cat.add_item(L.t(ck[0]))
	top.add_child(cat)

	var download_btn := Button.new()
	download_btn.text = "⬇ " + L.t("pc_download_page")
	top.add_child(download_btn)

	var progress_bar := ProgressBar.new()
	progress_bar.max_value = 1.0
	progress_bar.show_percentage = false
	progress_bar.custom_minimum_size = Vector2(0, 8)
	progress_bar.visible = false
	inner.add_child(progress_bar)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 8)
	inner.add_child(cols)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(240, 380)
	cols.add_child(sc)
	var listbox := VBoxContainer.new()
	sc.add_child(listbox)
	var right := RichTextLabel.new()
	right.bbcode_enabled = false
	right.custom_minimum_size = Vector2(400, 380)
	right.fit_content = false
	right.scroll_active = true
	right.add_theme_color_override("default_color", t["text"])
	right.add_theme_font_size_override("normal_font_size", 13)
	cols.add_child(right)
	var open_btn := Button.new()
	open_btn.text = L.t("pc_open_wiki") + " ↗"
	open_btn.visible = false
	right.set_meta("btn", open_btn)
	inner.add_child(open_btn)

	var current := {"id": ""}

	var is_page_downloaded := func(pid: String) -> bool:
		return ComputerAPI.fs_read("/wiki/" + pid + ".txt") != ""

	var show_page := func(id: String):
		Audio.play_ui("page")
		current["id"] = id
		var is_cached: bool = is_page_downloaded.call(id)
		var is_online: bool = ComputerAPI.net_available()

		if is_online:
			right.clear()
			right.add_text(ComputerAPI.title_of(id) + "\n\n")
			for line in ComputerAPI.body_of(id):
				right.add_text("  " + line + "\n\n")
			right.add_text("— " + ComputerAPI.url_of(id))
			open_btn.visible = true
			open_btn.text = L.t("pc_open_wiki") + " ↗  " + id
			download_btn.visible = true
			if is_cached:
				download_btn.text = "✓ " + L.t("pc_downloaded")
				download_btn.disabled = true
			else:
				download_btn.text = "⬇ " + L.t("pc_download_page")
				download_btn.disabled = false
				var payload: String = ComputerAPI.wiki_payload(id)
				var bytes := payload.to_utf8_buffer().size()
				var secs := int(ceil(ComputerAPI.transfer_seconds(bytes)))
				if not ComputerAPI.has_space_for(bytes, "/wiki/" + id + ".txt"):
					download_btn.tooltip_text = L.t("pc_disk_full") + "  " + _disk_line()
				else:
					download_btn.tooltip_text = L.tf("pc_download_eta", [_format_size(bytes), secs])
		else:
			if is_cached:
				var local_text := ComputerAPI.fs_read("/wiki/" + id + ".txt")
				right.clear()
				right.add_text(local_text)
				open_btn.visible = false
				download_btn.visible = true
				download_btn.text = "✓ " + L.t("pc_downloaded")
				download_btn.disabled = true
			else:
				right.clear()
				right.add_text(ComputerAPI.title_of(id) + "\n\n")
				right.add_text("[ " + L.t("pc_offline_not_downloaded") + " ]\n")
				open_btn.visible = false
				download_btn.visible = false

	var fill: Array[Callable] = []
	var actual_fill := func(filter: String):
		for c in listbox.get_children():
			c.queue_free()
		var ids := ComputerAPI.pages_in([["level", 0], ["entity", 1], ["object", 2], ["group", 3]][cat.selected][0]) if filter == "" else ComputerAPI.search(filter)
		for id in ids:
			var b := Button.new()
			var has_c: bool = is_page_downloaded.call(id)
			var marker := "● " if has_c else "○ "
			b.text = marker + ComputerAPI.title_of(id).split("—")[0].split("|")[0].strip_edges()
			_style_list_button(b, t)
			var id2: String = str(id)
			b.pressed.connect(func(): show_page.call(id2))
			listbox.add_child(b)

	fill.append(actual_fill)

	download_btn.pressed.connect(func():
		var pid: String = str(current["id"])
		if pid == "":
			return
		# 先看放不放得下。等下载跑完再报磁盘满，玩家白等一趟。
		var need := ComputerAPI.wiki_payload(pid).to_utf8_buffer().size()
		if need > 0 and not ComputerAPI.has_space_for(need, "/wiki/" + pid + ".txt"):
			progress_bar.visible = false
			download_btn.text = "✖ " + L.t("pc_disk_full")
			download_btn.disabled = false
			download_btn.tooltip_text = _disk_line()
			return
		download_btn.disabled = true
		download_btn.text = "⏳ 0%"
		progress_bar.visible = true
		progress_bar.value = 0.0
		var on_progress := func(f: float):
			if not is_instance_valid(progress_bar):
				return
			progress_bar.value = f
			if is_instance_valid(download_btn):
				download_btn.text = "⏳ " + str(int(round(f * 100.0))) + "%"
		var content := await ComputerAPI.fetch_wiki(pid, on_progress)
		if not is_instance_valid(download_btn):
			return
		progress_bar.visible = false

		if content != "":
			var written := ComputerAPI.fs_write("/wiki/" + pid + ".txt", content)
			if not written:
				# 容量不够：不落盘，按钮回到可点状态，鼠标悬停能看到已用空间
				download_btn.text = "✖ " + L.t("pc_disk_full")
				download_btn.disabled = false
				download_btn.tooltip_text = _disk_line()
				return
			download_btn.text = "✓ " + L.t("pc_downloaded")
			download_btn.disabled = true
			fill[0].call(search.text)
		else:
			download_btn.text = "✖ " + L.t("pc_download_page")
			download_btn.disabled = false
	)

	open_btn.pressed.connect(func():
		if current["id"] != "":
			OS.shell_open(ComputerAPI.url_of(current["id"])))
	cat.item_selected.connect(func(_i): fill[0].call(""))
	search.text_submitted.connect(func(q): fill[0].call(q))
	search.text_changed.connect(func(q):
		if q == "":
			fill[0].call(""))
	actual_fill.call("")
	if ComputerAPI.page_ids().size() > 0:
		show_page.call("level-0")

func _open_files_app() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_files"), Vector2(640, 440))
	var inner := _win_inner(body)

	var cur_path: Array[String] = ["/home"]
	var selected_name: Array[String] = [""]
	var selected_is_dir: Array[bool] = [false]

	# 顶部工具栏
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	inner.add_child(top)

	var up_btn := Button.new()
	up_btn.text = "▲ " + L.t("pc_up_dir")
	top.add_child(up_btn)

	var path_lbl := Label.new()
	path_lbl.add_theme_color_override("font_color", t["text"])
	path_lbl.add_theme_font_size_override("font_size", 13)
	top.add_child(path_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)

	var open_btn := Button.new()
	open_btn.text = "▶ " + L.t("pc_open")
	open_btn.disabled = true
	top.add_child(open_btn)

	var new_folder_btn := Button.new()
	new_folder_btn.text = "+ " + L.t("pc_new_folder")
	top.add_child(new_folder_btn)

	var del_btn := Button.new()
	del_btn.text = "✕ " + L.t("pc_delete")
	del_btn.disabled = true
	top.add_child(del_btn)

	# 主体区域：左侧快捷目录树，右侧文件列表
	var main_box := HBoxContainer.new()
	main_box.add_theme_constant_override("separation", 8)
	main_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(main_box)

	# 左侧栏
	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(130, 320)
	main_box.add_child(left_scroll)
	var left_box := VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.add_child(left_box)

	# 右侧栏
	var right_scroll := ScrollContainer.new()
	right_scroll.custom_minimum_size = Vector2(460, 320)
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_box.add_child(right_scroll)
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(right_box)

	# 底部状态栏
	var status_bar := Label.new()
	status_bar.add_theme_color_override("font_color", t["text"])
	status_bar.add_theme_font_size_override("font_size", 11)
	inner.add_child(status_bar)

	var refresh: Array[Callable] = []

	var do_open := func(fname: String, is_d: bool):
		if fname == "":
			return
		if is_d:
			var next_p := cur_path[0]
			if next_p == "/":
				next_p = "/" + fname
			else:
				next_p = next_p + "/" + fname
			cur_path[0] = next_p
			selected_name[0] = ""
			selected_is_dir[0] = false
			refresh[0].call()
		else:
			var full_p := cur_path[0]
			if full_p == "/":
				full_p = "/" + fname
			else:
				full_p = full_p + "/" + fname
			_open_notepad(full_p)

	open_btn.pressed.connect(func():
		do_open.call(selected_name[0], selected_is_dir[0])
	)

	up_btn.pressed.connect(func():
		if cur_path[0] == "/":
			return
		var idx := cur_path[0].rfind("/")
		if idx <= 0:
			cur_path[0] = "/"
		else:
			cur_path[0] = cur_path[0].substr(0, idx)
		selected_name[0] = ""
		selected_is_dir[0] = false
		refresh[0].call()
	)

	var actual_refresh := func():
		path_lbl.text = L.t("pc_path") + ": " + cur_path[0]
		up_btn.disabled = (cur_path[0] == "/")
		selected_name[0] = ""
		selected_is_dir[0] = false
		open_btn.disabled = true
		del_btn.disabled = true

		# 填充左侧快捷目录
		for c in left_box.get_children():
			c.queue_free()
		var quick_dirs: Array[String] = ["/", "/home", "/home/notes", "/wiki", "/logs"]
		for qd in quick_dirs:
			var qb := Button.new()
			qb.text = "📁 " + qd
			_style_list_button(qb, t)
			if qd == cur_path[0]:
				var active_sb := StyleBoxFlat.new()
				active_sb.bg_color = Color(0.19, 0.42, 0.77, 0.22)
				qb.add_theme_stylebox_override("normal", active_sb)
			var target_d: String = qd
			qb.pressed.connect(func():
				cur_path[0] = target_d
				refresh[0].call()
			)
			left_box.add_child(qb)

		# 填充右侧文件列表
		for c in right_box.get_children():
			c.queue_free()

		var items: Array[Dictionary] = ComputerAPI.fs_list(cur_path[0])

		status_bar.text = L.tf("pc_items_count", [items.size()]) + "    ·    " + L.t("pc_disk") + " " + _disk_line()
		if items.is_empty():
			var empty_lbl := Label.new()
			empty_lbl.text = L.t("pc_folder_empty")
			empty_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
			right_box.add_child(empty_lbl)
			return

		for it in items:
			var fname: String = str(it.get("name", ""))
			var is_d: bool = bool(it.get("dir", false))
			var sz: int = int(it.get("size", 0))

			var row_btn := Button.new()
			var icon := "📁 " if is_d else "📄 "
			var sz_str := "<DIR>" if is_d else _format_size(sz)
			row_btn.text = icon + fname + "   (" + sz_str + ")"
			_style_list_button(row_btn, t)
			row_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

			var this_name := fname
			var this_is_dir := is_d

			row_btn.gui_input.connect(func(ev: InputEvent):
				if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
					if ev.double_click:
						do_open.call(this_name, this_is_dir)
					else:
						selected_name[0] = this_name
						selected_is_dir[0] = this_is_dir
						open_btn.disabled = false
						del_btn.disabled = false
						for b in right_box.get_children():
							if b is Button:
								b.modulate = Color(1, 1, 1, 1)
						row_btn.modulate = Color(0.7, 0.9, 1.2, 1)
			)
			right_box.add_child(row_btn)

	refresh.append(actual_refresh)
	actual_refresh.call()

	# 新建文件夹弹窗
	new_folder_btn.pressed.connect(func():
		var prompt_win := PanelContainer.new()
		prompt_win.set_anchors_preset(Control.PRESET_CENTER)
		prompt_win.custom_minimum_size = Vector2(280, 100)
		var psb := StyleBoxFlat.new()
		psb.bg_color = t["win"].darkened(0.05)
		psb.border_color = Color(0.1, 0.1, 0.1)
		psb.border_width_bottom = 2
		psb.border_width_top = 2
		psb.border_width_left = 2
		psb.border_width_right = 2
		prompt_win.add_theme_stylebox_override("panel", psb)
		inner.add_child(prompt_win)

		var pv := VBoxContainer.new()
		pv.add_theme_constant_override("separation", 6)
		prompt_win.add_child(pv)

		var pl := Label.new()
		pl.text = L.t("pc_new_folder")
		pl.add_theme_color_override("font_color", t["text"])
		pv.add_child(pl)

		var le := LineEdit.new()
		le.placeholder_text = L.t("pc_folder_name_prompt")
		pv.add_child(le)
		le.grab_focus()

		var pbtns := HBoxContainer.new()
		pv.add_child(pbtns)
		var ok_btn := Button.new()
		ok_btn.text = L.t("confirm")
		pbtns.add_child(ok_btn)
		var cancel_btn := Button.new()
		cancel_btn.text = L.t("cancel")
		pbtns.add_child(cancel_btn)

		ok_btn.pressed.connect(func():
			var n: String = le.text.strip_edges()
			if n != "":
				var target_dir := cur_path[0]
				if target_dir == "/":
					target_dir = "/" + n
				else:
					target_dir = target_dir + "/" + n
				ComputerAPI.fs_mkdir(target_dir)
				refresh[0].call()
			prompt_win.queue_free()
		)
		cancel_btn.pressed.connect(func():
			prompt_win.queue_free()
		)
	)

	# 删除确认弹窗
	del_btn.pressed.connect(func():
		if selected_name[0] == "":
			return
		var confirm_win := PanelContainer.new()
		confirm_win.set_anchors_preset(Control.PRESET_CENTER)
		confirm_win.custom_minimum_size = Vector2(300, 90)
		var csb := StyleBoxFlat.new()
		csb.bg_color = t["win"].darkened(0.05)
		csb.border_color = Color(0.1, 0.1, 0.1)
		csb.border_width_bottom = 2
		csb.border_width_top = 2
		csb.border_width_left = 2
		csb.border_width_right = 2
		confirm_win.add_theme_stylebox_override("panel", csb)
		inner.add_child(confirm_win)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 8)
		confirm_win.add_child(cv)

		var cl := Label.new()
		cl.text = L.tf("pc_confirm_delete", [selected_name[0]])
		cl.add_theme_color_override("font_color", t["text"])
		cl.autowrap_mode = TextServer.AUTOWRAP_WORD
		cv.add_child(cl)

		var cbtns := HBoxContainer.new()
		cv.add_child(cbtns)
		var yes_btn := Button.new()
		yes_btn.text = L.t("confirm")
		cbtns.add_child(yes_btn)
		var no_btn := Button.new()
		no_btn.text = L.t("cancel")
		cbtns.add_child(no_btn)

		yes_btn.pressed.connect(func():
			var target_file := cur_path[0]
			if target_file == "/":
				target_file = "/" + selected_name[0]
			else:
				target_file = target_file + "/" + selected_name[0]
			ComputerAPI.fs_delete(target_file)
			selected_name[0] = ""
			selected_is_dir[0] = false
			refresh[0].call()
			confirm_win.queue_free()
		)
		no_btn.pressed.connect(func():
			confirm_win.queue_free()
		)
	)

func _open_terminal_app() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_terminal"), Vector2(560, 380))
	var inner := _win_inner(body)
	# 终端本身是黑底控制台，和桌面外壳的经典 Windows 皮肤分开
	var log2 := RichTextLabel.new()
	log2.custom_minimum_size = Vector2(520, 280)
	log2.scroll_following = true
	log2.add_theme_color_override("default_color", Color(0.82, 0.84, 0.86))
	log2.add_theme_font_size_override("normal_font_size", 12)
	var con := StyleBoxFlat.new()
	con.bg_color = Color(0.04, 0.04, 0.05)
	con.border_color = Color(0.32, 0.32, 0.35)
	con.set_border_width_all(1)
	con.content_margin_left = 6
	con.content_margin_right = 6
	con.content_margin_top = 4
	con.content_margin_bottom = 4
	log2.add_theme_stylebox_override("normal", con)
	log2.add_text("B-NET terminal — " + L.t("ui_pc_bnet_help") + "\n> ")
	inner.add_child(log2)
	var line := LineEdit.new()
	line.custom_minimum_size.y = 28
	inner.add_child(line)
	var leb := StyleBoxFlat.new()
	leb.bg_color = Color(0.06, 0.06, 0.07)
	leb.border_color = Color(0.32, 0.32, 0.35)
	leb.set_border_width_all(1)
	line.add_theme_stylebox_override("normal", leb)
	line.add_theme_stylebox_override("focus", leb)
	line.add_theme_color_override("font_color", Color(0.85, 0.87, 0.88))
	line.add_theme_color_override("caret_color", Color(0.85, 0.87, 0.88))
	line.text_submitted.connect(func(txt):
		line.text = ""
		# 命令层只认 cli_log 这一块输出，临时指过去，跑完换回来。
		var save := cli_log
		cli_log = log2
		var out := ComputerAPI.run_command(txt)
		cli_log = save
		if not is_instance_valid(log2):
			return
		log2.append_text(txt + "\n" + out + "\n> ")
		line.grab_focus())
	line.grab_focus()

func _open_notepad(file_path: String = "") -> void:
	var t: Dictionary = _theme()
	var win_title := L.t("pc_notepad")
	if file_path != "":
		win_title += " — " + file_path.get_file()
	var body := _make_window(win_title, Vector2(500, 380))
	var inner := _win_inner(body)
	var edit := TextEdit.new()
	edit.custom_minimum_size = Vector2(460, 270)
	edit.add_theme_color_override("font_color", t["text"])
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1)
	bg.border_color = Color(0.45, 0.45, 0.45)
	bg.set_border_width_all(1)
	edit.add_theme_stylebox_override("normal", bg)

	var target_path := file_path
	if target_path != "":
		edit.text = ComputerAPI.fs_read(target_path)
	else:
		target_path = "/home/notes/untitled.txt"
		edit.text = ComputerAPI.fs_read(target_path)
	inner.add_child(edit)

	var bar := HBoxContainer.new()
	inner.add_child(bar)
	var save := Button.new()
	save.text = L.t("save")
	bar.add_child(save)
	var status_lbl := Label.new()
	status_lbl.add_theme_color_override("font_color", Color(0.2, 0.8, 0.3))
	bar.add_child(status_lbl)

	save.pressed.connect(func():
		# 笔记统一存在虚拟磁盘上。旧版另抄一份到 user://，现在不需要了。
		if not ComputerAPI.fs_write(target_path, edit.text):
			status_lbl.add_theme_color_override("font_color", Color(0.9, 0.35, 0.35))
			status_lbl.text = " ✖ " + L.t("pc_disk_full")
			return
		status_lbl.add_theme_color_override("font_color", Color(0.2, 0.8, 0.3))
		status_lbl.text = " ✓ " + L.t("pc_notepad_saved")
	)

func _open_settings() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_settings"), Vector2(460, 350))
	var inner := _win_inner(body)

	var dev_name := device
	if device in ["phone", "tablet", "laptop", "obj93", "desktop"]:
		dev_name = L.t("device_" + device)

	var net_str := L.t("pc_net_offline")
	if ComputerAPI.net_available():
		net_str = L.tf("pc_net_online", [ComputerAPI.net_latency_ms()])

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 6)
	inner.add_child(grid)
	for row in [
		[L.t("pc_sys_name"), str(t["name"])],
		[L.t("pc_device_kind"), dev_name],
		[L.t("pc_net_state"), net_str],
	]:
		grid.add_child(_mk_label(str(row[0]), Color(0.55, 0.55, 0.55), 12))
		grid.add_child(_mk_label(str(row[1]), t["text"], 12))

	inner.add_child(_mk_label(L.t("pc_disk"), t["text"], 13))
	var disk: Dictionary = ComputerAPI.disk_info()
	var used := int(disk.get("used", 0))
	var total := int(disk.get("quota", 0))
	var pct := int(round(float(used) / maxf(1.0, float(total)) * 100.0))
	inner.add_child(_mk_label(L.tf("pc_disk_usage", [_format_size(used), _format_size(total), pct]), t["text"], 12))
	var bar := ProgressBar.new()
	bar.max_value = 100.0
	bar.value = pct
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 16)
	inner.add_child(bar)
	inner.add_child(_mk_label(L.t("pc_disk_note"), Color(0.55, 0.55, 0.55), 11))

func _open_about() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_about"), Vector2(420, 260))
	var inner := _win_inner(body)
	inner.add_child(_mk_label(t["name"] + " — " + L.t("pc_backrom"), t["text"], 14))
	inner.add_child(_mk_label(L.t("ui_pc_about_desc"), t["text"], 12))
	inner.add_child(_mk_label("M.E.G. Standard Issue / object-13, object-93", Color(0.6, 0.6, 0.6), 10))

func _toggle_phone_light() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p:
		# L6 等"光源失效"层：手机灯打不开，也不触发任何耗电。
		if bool(Levels.get_def(Game.level_id).get("no_flash", false)):
			p.phone_light = false
			p.hand_light_node.light_energy = 0.0
			return
		p.phone_light = not p.phone_light
		p.hand_light_node.light_energy = 1.1 if p.phone_light else 0.0
		p.hand_light_node.light_color = Color(0.9, 0.95, 1.0)

func _process(_delta: float) -> void:
	if visible:
		if battery_lbl:
			_update_battery()
		_update_net_status()
		_update_clock()

# ---------------------------------------------------------------- 自绘控件

## 竖向渐变底：任务栏、标题栏、移动设备壁纸共用。
class GradientRect:
	extends Control
	var top_col := Color(0, 0, 0)
	var bottom_col := Color(0, 0, 0)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var h := int(maxf(2.0, ceil(size.y)))
		for i in range(h):
			var t := float(i) / float(h - 1)
			draw_rect(Rect2(0, float(i), size.x, 1.0), top_col.lerp(bottom_col, t))

## Windows XP 风格壁纸：蓝天渐变、几团云、三层草坡，纯程序化。
class XpWallpaper:
	extends Control

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var horizon := h * 0.56
		var steps := int(maxf(2.0, ceil(horizon)))
		for i in range(steps):
			var t := float(i) / float(steps - 1)
			var col := Color(0.09, 0.32, 0.72).lerp(Color(0.60, 0.81, 0.97), t)
			draw_rect(Rect2(0, horizon * float(i) / float(steps), w, horizon / float(steps) + 1.0), col)
		_cloud(Vector2(w * 0.20, h * 0.16), 46.0, 0.85)
		_cloud(Vector2(w * 0.62, h * 0.10), 62.0, 0.75)
		_cloud(Vector2(w * 0.86, h * 0.22), 38.0, 0.65)
		_cloud(Vector2(w * 0.40, h * 0.30), 30.0, 0.45)
		_hill(horizon + 34.0, 54.0, 0.0, Color(0.24, 0.45, 0.13))
		_hill(horizon + 66.0, 96.0, 1.4, Color(0.30, 0.56, 0.15))
		_hill(horizon + 130.0, 74.0, 2.6, Color(0.18, 0.36, 0.09))

	func _cloud(c: Vector2, s: float, a: float) -> void:
		_ellipse(c, s * 1.55, s * 0.52, Color(1, 1, 1, a * 0.16))
		_ellipse(c + Vector2(-s * 0.35, s * 0.05), s * 0.72, s * 0.42, Color(1, 1, 1, a * 0.30))
		_ellipse(c + Vector2(s * 0.42, s * 0.10), s * 0.62, s * 0.36, Color(1, 1, 1, a * 0.26))
		_ellipse(c + Vector2(0, -s * 0.14), s * 0.78, s * 0.44, Color(1, 1, 1, a * 0.34))

	func _hill(base_y: float, amp: float, phase: float, col: Color) -> void:
		var pts := PackedVector2Array()
		var ridge := PackedVector2Array()
		pts.append(Vector2(0, size.y))
		var n := 48
		for i in range(n + 1):
			var k := float(i) / float(n)
			var y := base_y - amp * sin(PI * k + phase)
			pts.append(Vector2(size.x * k, y))
			ridge.append(Vector2(size.x * k, y))
		pts.append(Vector2(size.x, size.y))
		draw_colored_polygon(pts, col)
		# 坡脊上一道很淡的亮边，草坡才有转折
		draw_polyline(ridge, Color(1, 1, 1, 0.10), 2.0, true)

	func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in range(36):
			var a := TAU * float(i) / 36.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_colored_polygon(pts, col)

## 窗口标题栏：渐变蓝底 + 白色粗体标题 + 1px 高光。
class TitleBar:
	extends Control
	var top_col := Color(0.05, 0.20, 0.60)
	var bottom_col := Color(0.20, 0.50, 0.92)
	var title := ""
	var font: Font = null
	var font_px := 12

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _draw() -> void:
		var h := int(maxf(2.0, ceil(size.y)))
		for i in range(h):
			var t := float(i) / float(h - 1)
			draw_rect(Rect2(0, float(i), size.x, 1.0), top_col.lerp(bottom_col, t))
		draw_rect(Rect2(0, 0, size.x, 1), Color(1, 1, 1, 0.35))
		if font == null or title == "":
			return
		var base := Vector2(9, size.y - 7)
		draw_string_outline(font, base, title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 78.0, font_px, 3, Color(0, 0, 0, 0.45))
		draw_string(font, base, title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 78.0, font_px, Color(1, 1, 1))

## 桌面 / 启动器图标：桌面只画字形与白字，手持设备画圆角彩色磁贴。
class IconButton:
	extends Button
	var glyph := ""
	var label_text := ""
	var glyph_px := 28
	var label_px := 11
	var show_tile := false
	var tile_color := Color(0.25, 0.5, 0.85)
	var tile_size := 56.0
	var label_color := Color(1, 1, 1)
	var _font: Font = null
	var _label_font: Font = null

	func _ready() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var empty := StyleBoxEmpty.new()
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(st, empty)
		_font = ThemeDB.fallback_font
		_label_font = MenuStyle.system_font(400)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _draw() -> void:
		var hot := is_hovered()
		var press := is_pressed()
		if show_tile:
			var s := tile_size
			var r := Rect2((size.x - s) * 0.5, 2.0, s, s)
			var sb := StyleBoxFlat.new()
			sb.bg_color = tile_color.lightened(0.10) if hot else tile_color
			sb.set_corner_radius_all(13)
			sb.shadow_color = Color(0, 0, 0, 0.30)
			sb.shadow_size = 4
			draw_style_box(sb, r)
			# 上半块高光，做出老 iOS 图标的玻璃感
			var gloss := StyleBoxFlat.new()
			gloss.bg_color = Color(1, 1, 1, 0.16)
			gloss.corner_radius_top_left = 13
			gloss.corner_radius_top_right = 13
			draw_style_box(gloss, Rect2(r.position + Vector2(1, 1), Vector2(r.size.x - 2, r.size.y * 0.46)))
			if _font != null:
				var gs := _font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph_px)
				draw_string(_font, Vector2(r.position.x + (s - gs.x) * 0.5, r.position.y + s * 0.5 + glyph_px * 0.36),
					glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph_px, Color(1, 1, 1, 0.96))
			if _label_font != null and label_text != "":
				var ls := _label_font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_px)
				var lx := (size.x - ls.x) * 0.5
				var ly := r.position.y + s + label_px + 3.0
				draw_string_outline(_label_font, Vector2(lx, ly), label_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, label_px, 3, Color(0, 0, 0, 0.55))
				draw_string(_label_font, Vector2(lx, ly), label_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, label_px, label_color)
		else:
			if hot or press:
				draw_rect(Rect2(2, 0, size.x - 4, size.y - 4), Color(0.15, 0.36, 0.78, 0.34))
			if _font != null:
				var gs := _font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph_px)
				draw_string(_font, Vector2((size.x - gs.x) * 0.5, glyph_px + 2.0),
					glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph_px, Color(1, 1, 1, 0.96))
			if _label_font != null and label_text != "":
				var ls := _label_font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_px)
				var lx := (size.x - ls.x) * 0.5
				var ly := glyph_px + label_px + 18.0
				draw_string_outline(_label_font, Vector2(lx, ly), label_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, label_px, 3, Color(0, 0, 0, 0.65))
				draw_string(_label_font, Vector2(lx, ly), label_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, label_px, label_color)
