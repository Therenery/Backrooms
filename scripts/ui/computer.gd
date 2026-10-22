extends CanvasLayer
## 电脑与手持设备系统：ReactOS 风 / Win95 风 / Haiku 风 / Kolibri 风 /
## 经典 Mac 风 / FreeDOS 命令行 / B.u.R.S(Object 93) / 手机平板(Pocket)。
## 内置资料库（游戏内 Wiki 摘要 + 原文链接）、终端、记事本。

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
	"backrom": {"name": "B.u.R.S", "bg": Color(0.05, 0.03, 0.0), "taskbar": Color(0.16, 0.10, 0.02),
		"win": Color(0.10, 0.07, 0.02), "win_title": Color(0.30, 0.20, 0.05), "text": Color(0.95, 0.72, 0.25)},
	"pocket": {"name": "PocketOS", "bg": Color(0.10, 0.12, 0.16), "taskbar": Color(0.16, 0.18, 0.22),
		"win": Color(0.14, 0.16, 0.20), "win_title": Color(0.20, 0.24, 0.32), "text": Color(0.9, 0.9, 0.92)},
}

var os_name := "reactos"
var device := "desktop"   # desktop / phone / tablet / laptop / obj93 / item id
var layer_root: Control
var desktop: Control
var taskbar: HBoxContainer
var windows := []
var boot_overlay: Control
var cli_log: RichTextLabel
var cli_input: LineEdit
var is_cli := false
var battery_lbl: Label

func _ready() -> void:
	add_to_group("ui")
	layer = 98
	visible = false

func open_computer(os2: String, device2: String) -> void:
	open_ui(os2, device2)

func open_device(os2: String, id2: String) -> void:
	open_ui(os2, id2)

func open_ui(os2: String, device2: String) -> void:
	os_name = os2
	device = device2
	is_cli = THEMES.get(os_name, {}).get("cli", false)
	visible = true
	_lock_player(true)
	get_tree().call_group("hud", "cross_visible", false)
	_boot()

func close_all() -> void:
	visible = false
	for c in get_children():
		if c != null:
			c.queue_free()
	windows.clear()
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
	for c in get_children():
		c.queue_free()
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
		l.modulate = Color(0.7, 0.7, 0.7) if os_name != "backrom" else Color(0.95, 0.72, 0.25)
		lines.add_child(l)
	await get_tree().create_timer(0.9).timeout
	if not visible:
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
			seq.append_array(["B.u.R.S v2.13 — M.E.G. field issue", "OBJECT 93 // PORTABLE", "LOAD WIKIDB… OK"])
		"pocket":
			seq.append_array(["PocketOS 13", "NO SERVICE"] if Settings.language == "en" else ["PocketOS 13", "无信号"])
		_:
			seq.append_array(["boot"])

## 按"屏幕矩形"摆放一个控件：rect 是设备屏幕在视口里的位置和尺寸。
## 之前的代码用 size.y - 34 这种写死的屏幕坐标，但手机屏幕只有 400x640、
## 真实视口是 1280x720 —— 结果任务栏、窗口全都跑到屏幕外，看着像坏的。
func _fill_screen(c: Control, r: Rect2) -> void:
	c.position = r.position
	c.size = r.size

func _build_screen() -> void:
	var t: Dictionary = _theme()
	var size := _screen_size()
	layer_root = Control.new()
	layer_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(layer_root)
	# 半透明背景，让设备从 3D 画面里"浮"出来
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
	var handheld := device in ["phone", "tablet"]

	if handheld:
		_build_handheld(t, rect)
		return

	# ---- 桌面系统：原来的观感，但坐标全部改成相对 rect ----
	var scr := ColorRect.new()
	scr.color = t["bg"]
	_fill_screen(scr, rect)
	layer_root.add_child(scr)
	var screen := Control.new()
	_fill_screen(screen, Rect2(Vector2.ZERO, size))
	scr.add_child(screen)
	screen.set_meta("screen", true)

	if is_cli:
		_build_cli(scr, t)
		return

	desktop = screen
	var icons := [
		["pc_wiki", "📚", _open_wiki],
		["pc_terminal", "⌨", _open_terminal_app],
		["pc_notepad", "📝", _open_notepad],
		["pc_about", "ℹ", _open_about],
	]
	var ix := 30
	var iy := 30
	for ic in icons:
		var b := Button.new()
		b.text = ic[1] + "\n" + L.t(ic[0])
		b.custom_minimum_size = Vector2(86, 70)
		b.position = Vector2(ix, iy)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.08)
		b.add_theme_stylebox_override("normal", sb)
		b.pressed.connect(ic[2])
		screen.add_child(b)
		iy += 84
		if iy > size.y - 120:
			iy = 30
			ix += 100

	# 任务栏（贴在屏幕底部内侧）
	var bar_h := 34.0
	var tb := ColorRect.new()
	tb.color = t["taskbar"]
	tb.position = Vector2(0, size.y - bar_h)
	tb.size = Vector2(size.x, bar_h)
	scr.add_child(tb)
	taskbar = HBoxContainer.new()
	taskbar.position = Vector2(6, size.y - bar_h + 2)
	taskbar.size = Vector2(size.x - 12, bar_h - 4)
	scr.add_child(taskbar)
	var os_lbl := Label.new()
	os_lbl.text = t["name"]
	os_lbl.add_theme_color_override("font_color", t["text"])
	taskbar.add_child(os_lbl)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	taskbar.add_child(spacer)
	if handheld:
		battery_lbl = Label.new()
		battery_lbl.add_theme_color_override("font_color", t["text"])
		taskbar.add_child(battery_lbl)
		_update_battery()
	var shut := Button.new()
	shut.text = "⏻ " + L.t("pc_shutdown")
	shut.pressed.connect(close_all)
	taskbar.add_child(shut)

## 手机 / 平板的类安卓界面：外壳 + 状态栏 + 应用网格 + 底部返回条
func _build_handheld(t: Dictionary, rect: Rect2) -> void:
	var size := rect.size
	# 外壳（比屏幕大一圈，像握在手里的机器）
	var shell := PanelContainer.new()
	var bezel := 10.0 if device == "phone" else 14.0
	shell.position = rect.position - Vector2(bezel, bezel * 2.2)
	shell.size = size + Vector2(bezel * 2, bezel * 4.2)
	var sbs := StyleBoxFlat.new()
	sbs.bg_color = Color(0.05, 0.05, 0.06)
	sbs.border_color = Color(0.22, 0.22, 0.25)
	sbs.border_width_bottom = 2
	sbs.border_width_top = 2
	sbs.border_width_left = 2
	sbs.border_width_right = 2
	sbs.corner_radius_top_left = 22
	sbs.corner_radius_top_right = 22
	sbs.corner_radius_bottom_left = 22
	sbs.corner_radius_bottom_right = 22
	shell.add_theme_stylebox_override("panel", sbs)
	layer_root.add_child(shell)

	# 屏幕
	var scr := PanelContainer.new()
	scr.position = rect.position
	scr.size = size
	var scrsb := StyleBoxFlat.new()
	scrsb.bg_color = t["bg"]
	scrsb.corner_radius_top_left = 12
	scrsb.corner_radius_top_right = 12
	scrsb.corner_radius_bottom_left = 12
	scrsb.corner_radius_bottom_right = 12
	scr.add_theme_stylebox_override("panel", scrsb)
	layer_root.add_child(scr)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	if root.size == Vector2.ZERO:
		root.size = size
	scr.add_child(root)

	# 状态栏
	var sb_h := 26.0
	var status := ColorRect.new()
	status.color = Color(t["taskbar"].r, t["taskbar"].g, t["taskbar"].b, 0.9)
	status.position = Vector2.ZERO
	status.size = Vector2(size.x, sb_h)
	root.add_child(status)
	var carrier := Label.new()
	carrier.text = "  PocketOS   ·   " + L.t("os_no_service")
	carrier.add_theme_font_size_override("font_size", 11)
	carrier.add_theme_color_override("font_color", t["text"])
	carrier.position = Vector2(4, 5)
	status.add_child(carrier)
	battery_lbl = Label.new()
	battery_lbl.add_theme_font_size_override("font_size", 11)
	battery_lbl.add_theme_color_override("font_color", t["text"])
	battery_lbl.position = Vector2(size.x - 64, 5)
	status.add_child(battery_lbl)
	_update_battery()

	# 应用区（窗口挂在这里，坐标相对它）
	var apps := Control.new()
	apps.position = Vector2(0, sb_h)
	apps.size = Vector2(size.x, size.y - sb_h - 30.0)
	root.add_child(apps)
	desktop = apps
	apps.set_meta("screen", true)

	# 应用网格
	var cell := Vector2(84, 84)
	var cols := maxi(2, int(apps.size.x / (cell.x + 8.0)))
	var icons := [
		["app_wiki", "📖", _open_wiki],
		["app_terminal", ">_", _open_terminal_app],
		["app_notepad", "📝", _open_notepad],
		["app_flashlight", "🔦", _toggle_phone_light],
		["app_about", "ℹ", _open_about],
	]
	for i in range(icons.size()):
		var ic: Array = icons[i]
		var col := i % cols
		var row := i / cols
		var b := Button.new()
		b.text = ic[1] + "\n" + L.t(str(ic[0]))
		b.position = Vector2(10 + col * (cell.x + 8), 10 + row * (cell.y + 8))
		b.size = cell
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(1, 1, 1, 0.10)
		bs.corner_radius_top_left = 14
		bs.corner_radius_top_right = 14
		bs.corner_radius_bottom_left = 14
		bs.corner_radius_bottom_right = 14
		b.add_theme_stylebox_override("normal", bs)
		var bh := StyleBoxFlat.new()
		bh.bg_color = Color(1, 1, 1, 0.20)
		bh.corner_radius_top_left = 14
		bh.corner_radius_top_right = 14
		bh.corner_radius_bottom_left = 14
		bh.corner_radius_bottom_right = 14
		b.add_theme_stylebox_override("hover", bh)
		b.add_theme_stylebox_override("pressed", bh)
		b.pressed.connect(ic[2])
		apps.add_child(b)

	# 底部导航条
	var nav := ColorRect.new()
	nav.color = Color(0, 0, 0, 0.35)
	nav.position = Vector2(0, size.y - 30.0)
	nav.size = Vector2(size.x, 30.0)
	root.add_child(nav)
	var back := Button.new()
	back.text = "◀  " + L.t("pc_shutdown")
	back.position = Vector2(6, size.y - 28.0)
	back.size = Vector2(120, 26)
	back.pressed.connect(close_all)
	root.add_child(back)
	var home := Button.new()
	home.text = "●"
	home.position = Vector2(size.x * 0.5 - 18, size.y - 27.0)
	home.size = Vector2(36, 24)
	home.pressed.connect(close_all)
	root.add_child(home)

func _update_battery() -> void:
	if battery_lbl == null:
		return
	var p = get_tree().get_first_node_in_group("player")
	if p:
		battery_lbl.text = " " + L.tf("device_battery", [int(p.battery)]) + " "

func _build_cli(scr: ColorRect, t: Dictionary) -> void:
	cli_log = RichTextLabel.new()
	cli_log.bbcode_enabled = false
	cli_log.add_theme_color_override("default_color", t["text"])
	cli_log.set_anchors_preset(Control.PRESET_FULL_RECT)
	cli_log.size -= Vector2(30, 60)
	cli_log.position = Vector2(15, 10)
	scr.add_child(cli_log)
	cli_log.add_text("FreeDOS [Version 1.3]\n" + ("输入 HELP 查看命令。键入 EXIT 关机。" if Settings.language == "zh" else "Type HELP for commands. EXIT to power off.") + "\n\nC:\\>")
	cli_log.scroll_following = true
	cli_input = LineEdit.new()
	cli_input.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cli_input.position = Vector2(15, scr.size.y - 40)
	cli_input.custom_minimum_size.y = 28
	cli_input.text_submitted.connect(_cli_cmd)
	scr.add_child(cli_input)
	cli_input.grab_focus()
	var note := Button.new()
	note.text = "⏻"
	note.position = Vector2(scr.size.x - 46, 6)
	note.custom_minimum_size = Vector2(40, 32)
	note.pressed.connect(close_all)
	scr.add_child(note)

func _cli_cmd(text: String) -> void:
	cli_input.text = ""
	var out := _terminal_run(text)
	cli_log.append_text(" " + text + "\n" + out + "\nC:\\>")

func _terminal_run(cmd: String) -> String:
	var parts := cmd.strip_edges().split(" ", false)
	if parts.is_empty():
		return ""
	var c := parts[0].to_lower()
	match c:
		"help":
			return ("HELP  PAGES  READ <页>  LEVELS  ENTITIES  OBJECTS  GROUPS  OPEN <页>  DIR  VER  CLS  EXIT" if Settings.language == "zh"
				else "HELP PAGES READ <page> LEVELS ENTITIES OBJECTS GROUPS OPEN <page> DIR VER CLS EXIT")
		"pages", "dir":
			var out := []
			for id in WikiDB.PAGE_ORDER:
				out.append(id)
			return " ".join(out)
		"levels", "entities", "objects", "groups":
			var cat := c.trim_suffix("s")
			var out2 := []
			for id in WikiDB.pages_in(cat):
				out2.append(id)
			return ", ".join(out2)
		"read":
			if parts.size() < 2:
				return "?"
			return _page_text(parts[1])
		"open":
			if parts.size() < 2:
				return "?"
			OS.shell_open(WikiDB.url_of(parts[1]))
			return "…"
		"ver":
			return "FreeDOS 1.3 / B-NET terminal client 2.1"
		"cls":
			cli_log.clear()
			return ""
		"exit":
			close_all()
			return ""
		"sudo", "su":
			return "nice try =)"
		_:
			return ("未知命令：" if Settings.language == "zh" else "Bad command: ") + c

func _page_text(id: String) -> String:
	var p := WikiDB.get_page(id)
	if p.is_empty():
		return "404: " + id
	return WikiDB.title_of(id) + "\n" + "\n".join(WikiDB.body_of(id)).replace("\n", "\n")

# ---------------- 窗口框架 ----------------

func _make_window(title: String, size2: Vector2) -> PanelContainer:
	var t: Dictionary = _theme()
	# 窗口尺寸不能超过所在屏幕（手机上原来会溢出到屏幕外）
	if desktop:
		size2.x = minf(size2.x, desktop.size.x - 12.0)
		size2.y = minf(size2.y, desktop.size.y - 12.0)
	var win := PanelContainer.new()
	win.position = (desktop.size / 2 - size2 / 2) if desktop else Vector2(80, 60)
	win.custom_minimum_size = size2
	win.size = size2
	var sb := StyleBoxFlat.new()
	sb.bg_color = t["win"]
	sb.border_color = Color(0.1, 0.1, 0.1, 0.8)
	sb.border_width_bottom = 1
	sb.border_width_top = 1
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 2
	sb.content_margin_bottom = 4
	win.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	win.add_child(v)
	var bar := HBoxContainer.new()
	bar.custom_minimum_size.y = 24
	v.add_child(bar)
	var barbg := ColorRect.new()
	barbg.color = t["win_title"]
	barbg.custom_minimum_size.y = 22
	var bt := Label.new()
	bt.text = "  " + title
	bt.add_theme_color_override("font_color", Color(1, 1, 1) if t["text"].get_luminance() < 0.5 else Color(0, 0, 0))
	var bx := Button.new()
	bx.text = "✕"
	bx.custom_minimum_size = Vector2(26, 20)
	bx.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	bx.position = Vector2(size2.x - 40, 0)
	bx.pressed.connect(func():
		windows.erase(win)
		win.queue_free())
	# 拖动
	barbg.gui_input.connect(func(ev):
		if ev is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			win.position += ev.relative)
	barbg.add_child(bt)
	barbg.add_child(bx)
	bar.add_child(barbg)
	barbg.custom_minimum_size.x = size2.x - 8
	var body := PanelContainer.new()
	body.custom_minimum_size = size2 - Vector2(10, 34)
	v.add_child(body)
	# 窗口的正确父节点是 desktop。原来写成 (desktop if desktop else self)，
	# desktop 为 null 时会挂到 CanvasLayer 上，坐标系统完全不同、窗口会乱飞。
	(desktop if desktop else layer_root).add_child(win)
	windows.append(win)
	# 给窗口内容返回 body
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	pad.add_child(inner)
	body.add_child(pad)
	body.set_meta("inner", inner)
	return body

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
	inner.add_child(top)
	var search := LineEdit.new()
	search.placeholder_text = L.t("pc_search")
	search.custom_minimum_size = Vector2(220, 30)
	top.add_child(search)
	var cat := OptionButton.new()
	for ck in [["pc_pages_levels", "level"], ["pc_pages_entities", "entity"], ["pc_pages_objects", "object"], ["pc_pages_groups", "group"]]:
		cat.add_item(L.t(ck[0]))
	top.add_child(cat)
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
	right.add_meta("btn", open_btn)
	inner.add_child(open_btn)

	var current := {"id": ""}
	var show_page := func(id: String):
		current["id"] = id
		right.clear()
		right.add_text(WikiDB.title_of(id) + "\n\n")
		for line in WikiDB.body_of(id):
			right.add_text("  " + line + "\n\n")
		right.add_text("— " + WikiDB.url_of(id))
		open_btn.visible = true
		open_btn.text = L.t("pc_open_wiki") + " ↗  " + id
	var fill := func(filter: String):
		for c in listbox.get_children():
			c.queue_free()
		var ids := WikiDB.pages_in([["level", 0], ["entity", 1], ["object", 2], ["group", 3]][cat.selected][0]) if filter == "" else WikiDB.search(filter)
		for id in ids:
			var b := Button.new()
			b.text = WikiDB.title_of(id).split("—")[0].split("|")[0].strip_edges()
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var id2: String = str(id)
			b.pressed.connect(func(): show_page.call(id2))
			listbox.add_child(b)
	open_btn.pressed.connect(func():
		if current["id"] != "":
			OS.shell_open(WikiDB.url_of(current["id"])))
	cat.item_selected.connect(func(_i): fill.call(""))
	search.text_submitted.connect(func(q): fill.call(q))
	search.text_changed.connect(func(q):
		if q == "":
			fill.call(""))
	fill.call("")
	if WikiDB.PAGE_ORDER.size() > 0:
		show_page.call("level-0")

func _open_terminal_app() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_terminal"), Vector2(560, 380))
	var inner := _win_inner(body)
	var log2 := RichTextLabel.new()
	log2.custom_minimum_size = Vector2(520, 280)
	log2.scroll_following = true
	log2.add_theme_color_override("default_color", Color(0.2, 0.9, 0.3) if t["text"].get_luminance() < 0.3 else t["text"])
	log2.add_theme_font_size_override("normal_font_size", 12)
	log2.add_text("B-NET terminal — " + ("输入 PAGES 查看页面列表。" if Settings.language == "zh" else "PAGES to list pages.") + "\n> ")
	inner.add_child(log2)
	var line := LineEdit.new()
	line.custom_minimum_size.y = 28
	inner.add_child(line)
	line.text_submitted.connect(func(txt):
		line.text = ""
		var save := cli_log
		cli_log = log2
		var out := _terminal_run(txt)
		cli_log = save
		log2.append_text(txt + "\n" + out + "\n> ")
		line.grab_focus())
	line.grab_focus()

func _open_notepad() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_notepad"), Vector2(480, 360))
	var inner := _win_inner(body)
	var edit := TextEdit.new()
	edit.custom_minimum_size = Vector2(440, 270)
	edit.add_theme_color_override("font_color", t["text"])
	var bg := StyleBoxFlat.new()
	bg.bg_color = t["win"].darkened(0.12)
	edit.add_theme_stylebox_override("normal", bg)
	if FileAccess.file_exists("user://backrooms_notes.txt"):
		var f := FileAccess.open("user://backrooms_notes.txt", FileAccess.READ)
		edit.text = f.get_as_text()
		f.close()
	inner.add_child(edit)
	var save := Button.new()
	save.text = L.t("save")
	save.pressed.connect(func():
		var f2 := FileAccess.open("user://backrooms_notes.txt", FileAccess.WRITE)
		f2.store_string(edit.text)
		f2.close())
	inner.add_child(save)

func _open_about() -> void:
	var t: Dictionary = _theme()
	var body := _make_window(L.t("pc_about"), Vector2(420, 260))
	var inner := _win_inner(body)
	inner.add_child(_mk_label(t["name"] + " — " + L.t("pc_backrom"), t["text"], 14))
	inner.add_child(_mk_label(
		"后室通用计算系统。本机资料库来自英文 Backrooms Wiki (Wikidot) 摘要；点击“打开原页面”可在外部浏览器查看原文。"
		if Settings.language == "zh" else
		"Backrooms Universal Computing System. Onboard database summarizes the English Wikidot wiki; use 'Open source page' to view originals.", t["text"], 12))
	inner.add_child(_mk_label("M.E.G. Standard Issue / object-13, object-93", Color(0.6, 0.6, 0.6), 10))

func _toggle_phone_light() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.phone_light = not p.phone_light
		p.hand_light_node.light_energy = 1.1 if p.phone_light and not Levels.get_def(Game.level_id).get("no_flash", false) else 0.0
		p.hand_light_node.light_color = Color(0.9, 0.95, 1.0)

func _process(_delta: float) -> void:
	if visible and battery_lbl:
		_update_battery()
