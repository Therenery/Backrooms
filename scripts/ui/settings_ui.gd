extends CanvasLayer
## 系统设置：SYSTEM_CONFIG.CPL
##
## 视觉按参考图复刻 Win95 属性页：深蓝标题栏 + 四个标签页 + 蚀刻分组框 +
## 底部 APPLY / RESET / CLOSE。所有控件来自 w95_kit.gd，不再走旧的暗色主题。
##
## 内容按本作实际有的设置项分组：
##   DISPLAY  —— 画质档位、伽马、FOV、阴影、后处理、低理智特效
##   AUDIO    —— 主音量 / 音乐 / 音效 / 环境 / 界面
##   CONTROLS —— 鼠标灵敏度 + 全部按键绑定
##   LANGUAGE —— 语言、教程提示、字幕

const MenuStyle := preload("res://scripts/ui/menu_style.gd")
const Kit := preload("res://scripts/ui/w95_kit.gd")
const Icons := preload("res://scripts/ui/ui_icons.gd")

const WIN_W := 900.0
const WIN_H := 620.0

var panel: Control
var win_ref: Control
var body_ref: Control
var page_ref: Control
var capture_action := ""
var capture_btn: Button
var from_where := "menu"
var tab := 0
var bind_buttons := {}

func _ready() -> void:
	add_to_group("ui_settings")
	layer = 110
	visible = false
	panel = get_node_or_null("Panel")
	if panel == null:
		panel = Control.new()
		panel.name = "Panel"
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(panel)
	# 场景里烘焙的是旧外壳，这里整块清掉重建成 Win95 窗口
	for c in panel.get_children():
		c.queue_free()
	_build_shell()

func _build_shell() -> void:
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0, 0, 0, 0.72)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(bg)

	var wrap := Control.new()
	wrap.name = "Center"
	wrap.set_anchors_preset(Control.PRESET_CENTER)
	wrap.offset_left = -WIN_W * 0.5
	wrap.offset_top = -WIN_H * 0.5
	wrap.offset_right = WIN_W * 0.5
	wrap.offset_bottom = WIN_H * 0.5
	panel.add_child(wrap)

	var w := Kit.window(WIN_W, WIN_H, "SYSTEM_CONFIG.CPL", func():
		Audio.play_ui("back")
		close_settings())
	win_ref = w["win"]
	body_ref = w["body"]
	wrap.add_child(win_ref)

	var tabs := Kit.tabs([
		L.t("cfg_tab_display"), L.t("cfg_tab_audio"),
		L.t("cfg_tab_controls"), L.t("cfg_tab_language"),
	])
	tabs.name = "Tabs"
	tabs.position = Vector2(12, 8)
	tabs.on_pick = func(i):
		tab = i
		Audio.play_ui("switch")
		_rebuild()
	body_ref.add_child(tabs)

	page_ref = Control.new()
	page_ref.name = "Page"
	page_ref.position = Vector2(8, 34)
	page_ref.size = Vector2(WIN_W - 22, WIN_H - 100)
	body_ref.add_child(page_ref)

	# 底部按钮排：右下角 APPLY / RESET / CLOSE
	var by := WIN_H - 70.0
	var close_b := Kit.button(L.t("cfg_close"), 100)
	close_b.name = "Close"
	close_b.position = Vector2(WIN_W - 26 - 100, by)
	close_b.pressed.connect(func():
		Audio.play_ui("close")
		close_settings())
	body_ref.add_child(close_b)

	var reset_b := Kit.button(L.t("cfg_reset"), 100)
	reset_b.name = "Reset"
	reset_b.position = Vector2(WIN_W - 26 - 100 - 108, by)
	reset_b.pressed.connect(func():
		Audio.play_ui("switch")
		Settings.reset_binds()
		Settings.save_cfg()
		_rebuild())
	body_ref.add_child(reset_b)

	var apply_b := Kit.button(L.t("cfg_apply"), 100)
	apply_b.name = "Apply"
	apply_b.position = Vector2(WIN_W - 26 - 100 - 216, by)
	apply_b.pressed.connect(func():
		Audio.play_ui("open")
		Settings.save_cfg())
	body_ref.add_child(apply_b)

	# 状态条：底部一条凹槽，左侧一行说明
	var status := Panel.new()
	status.name = "Status"
	status.position = Vector2(12, WIN_H - 30)
	status.size = Vector2(WIN_W - 24, 22)
	status.add_theme_stylebox_override("panel", Kit.sunken(Kit.FACE))
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_ref.add_child(status)
	var sl := Kit.label("STATUS: NOMINAL  //  M.E.G. FIELD TERMINAL v1.4", 12, Kit.BLACK)
	sl.name = "StatusText"
	sl.position = Vector2(6, 2)
	status.add_child(sl)

func _rebuild() -> void:
	if page_ref == null:
		return
	for c in page_ref.get_children():
		c.queue_free()
	bind_buttons.clear()
	match tab:
		0: _page_display()
		1: _page_audio()
		2: _page_controls()
		_: _page_language()

## ---------------- 分组与行的积木 ----------------

## 建一个分组框，返回里面可放行的 VBox。
func _group(x: float, y: float, w: float, h: float, title: String) -> VBoxContainer:
	var g := Kit.group(title, w, h)
	g.position = Vector2(x, y)
	page_ref.add_child(g)
	var v := VBoxContainer.new()
	v.name = "Rows"
	v.position = Vector2(10, 20)
	v.size = Vector2(w - 20, h - 28)
	v.add_theme_constant_override("separation", 7)
	g.add_child(v)
	return v

func _row_label(parent: Control, text: String, w := 150.0) -> Label:
	var l := Kit.label(text, 12, Kit.BLACK)
	l.custom_minimum_size = Vector2(w, 18)
	parent.add_child(l)
	return l

## 下拉行：左标签 + 右下拉框
func _row_option(parent: Control, text: String, items: Array, sel: int, cb: Callable) -> OptionButton:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	_row_label(h, text)
	var o := Kit.option(items, sel)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.custom_minimum_size = Vector2(180, 22)
	o.item_selected.connect(cb)
	h.add_child(o)
	parent.add_child(h)
	return o

## 滑条行：标题 + 右侧 [ 80% ]，下面一整条滑槽
func _row_slider(parent: Control, text: String, vmin: float, vmax: float, val: float, fmt: String, cb: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var l := Kit.label(text, 12, Kit.BLACK)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var v := Kit.label(fmt % _pct(val, vmin, vmax), 12, Kit.BLACK)
	v.custom_minimum_size = Vector2(56, 18)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(v)
	parent.add_child(h)
	var s := Kit.slider(vmin, vmax, val)
	s.custom_minimum_size = Vector2(0, 20)
	s.value_changed.connect(func(x):
		v.text = fmt % _pct(x, vmin, vmax)
		cb.call(x))
	parent.add_child(s)

func _pct(x: float, lo: float, hi: float) -> float:
	if hi - lo < 0.0001:
		return x
	return (x - lo) / (hi - lo) * 100.0

func _row_check(parent: Control, text: String, on: bool, cb: Callable) -> void:
	var c := Kit.check(text, on)
	c.toggled.connect(func(v):
		Audio.play_ui("switch")
		cb.call(v))
	parent.add_child(c)

## ---------------- 四个页面 ----------------

func _page_display() -> void:
	var left := _group(6, 6, 432, 170, "VIDEO")
	_row_option(left, L.t("set_quality"), [
		L.t("set_quality_0"), L.t("set_quality_1"), L.t("set_quality_2"), L.t("set_quality_3"),
	], clampi(Settings.quality, 0, 3), func(i):
		Audio.play_ui("switch")
		Settings.set_val("quality", i))
	_row_slider(left, L.t("set_gamma"), 0.6, 1.7, Settings.gamma, "[ %.0f%% ]", func(x):
		Settings.set_val("gamma", x))
	_row_check(left, L.t("set_fullscreen"), Settings.fullscreen, func(on):
		Settings.set_val("fullscreen", on)
		Settings.apply_window())

	var params := _group(6, 184, 432, 420, "PARAMETERS")
	_row_check(params, L.t("set_shadows"), Settings.shadows, func(on):
		Settings.set_val("shadows", on))
	_row_check(params, L.t("set_post_fx"), Settings.post_fx, func(on):
		Settings.set_val("post_fx", on))
	_row_check(params, L.t("set_view_bob"), Settings.view_bob, func(on):
		Settings.set_val("view_bob", on))
	_row_check(params, L.t("set_item_highlight"), Settings.item_highlight, func(on):
		Settings.set_val("item_highlight", on))
	_row_check(params, L.t("set_item_names"), Settings.item_names, func(on):
		Settings.set_val("item_names", on))
	_row_check(params, L.t("set_sanity_fx"), _sanity_fx_enabled(), func(on):
		_set_sanity_fx(on))

	# 界面配色：四套调色板，控件结构不变。改完重启生效，这里给一行说明。
	var theme_keys := ["win95", "slate", "amber", "green"]
	var theme_names: Array = []
	for k in theme_keys:
		theme_names.append(L.t("set_theme_" + k))
	var cur_theme := theme_keys.find(Settings.ui_theme)
	if cur_theme < 0:
		cur_theme = 0
	_row_option(params, L.t("set_theme"), theme_names, cur_theme, func(i):
		Audio.play_ui("switch")
		Settings.set_val("ui_theme", theme_keys[i])
		Settings.save_cfg())
	var th := Kit.label(L.t("set_theme_hint"), 12, Kit.MID_DARK)
	th.autowrap_mode = TextServer.AUTOWRAP_WORD
	th.custom_minimum_size = Vector2(396, 0)
	params.add_child(th)

	var right := _group(446, 6, 432, 170, "VIEW")
	_row_slider(right, L.t("set_fov"), 60.0, 110.0, Settings.fov, "[ %.0f ]", func(x):
		Settings.set_val("fov", x)
		var p = get_tree().get_first_node_in_group("player")
		if p:
			p.cam.fov = x)
	# 显示坐标：只有探测器（观察者）模式能勾，普通游玩时置灰
	var cc := Kit.check(L.t("set_coords"), Settings.show_coords)
	cc.disabled = not Game.is_spectator()
	if cc.disabled:
		cc.modulate = Color(1, 1, 1, 0.5)
	cc.toggled.connect(func(on):
		Audio.play_ui("switch")
		Settings.set_val("show_coords", on))
	right.add_child(cc)
	var ch := Kit.label(L.t("set_coords_hint"), 12, Kit.MID_DARK)
	ch.autowrap_mode = TextServer.AUTOWRAP_WORD
	ch.custom_minimum_size = Vector2(396, 0)
	right.add_child(ch)

	var sys := _group(446, 184, 432, 336, "SYSTEM")
	var qname := L.t("set_quality_" + str(clampi(Settings.quality, 0, 3)))
	var info := Kit.label(L.t("cfg_sysinfo") % qname, 12, Kit.BLACK)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD
	info.custom_minimum_size = Vector2(396, 0)
	sys.add_child(info)

func _page_audio() -> void:
	var g := _group(6, 6, 872, 514, "MIXER")
	_row_slider(g, L.t("set_volume"), 0.0, 1.0, Settings.volume, "[ %.0f%% ]", func(x):
		Settings.set_val("volume", x)
		Audio.set_bus_db("Master", linear_to_db(maxf(x, 0.0001))))
	_row_slider(g, L.t("set_vol_music"), 0.0, 1.0, Settings.volume_music, "[ %.0f%% ]", func(x):
		Settings.set_val("volume_music", x)
		Audio.set_bus_db("Music", linear_to_db(maxf(x, 0.0001))))
	_row_slider(g, L.t("set_vol_sfx"), 0.0, 1.0, Settings.volume_sfx, "[ %.0f%% ]", func(x):
		Settings.set_val("volume_sfx", x)
		Audio.set_bus_db("SFX", linear_to_db(maxf(x, 0.0001))))
	_row_slider(g, L.t("set_vol_amb"), 0.0, 1.0, Settings.volume_ambience, "[ %.0f%% ]", func(x):
		Settings.set_val("volume_ambience", x)
		Audio.set_bus_db("Ambience", linear_to_db(maxf(x, 0.0001))))
	_row_slider(g, L.t("set_vol_ui"), 0.0, 1.0, Settings.volume_ui, "[ %.0f%% ]", func(x):
		Settings.set_val("volume_ui", x)
		Audio.set_bus_db("UI", linear_to_db(maxf(x, 0.0001))))

func _page_controls() -> void:
	var g := _group(6, 6, 872, 108, "MOUSE")
	_row_slider(g, L.t("set_sens"), 0.2, 3.0, Settings.sensitivity, "[ %.1f ]", func(x):
		Settings.set_val("sensitivity", x))

	var kb := _group(6, 122, 872, 398, "KEY BINDINGS")
	var hint := Kit.label(L.t("set_binds_hint"), 12, Kit.MID_DARK)
	kb.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(832, 316)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(806, 0)
	vb.add_theme_constant_override("separation", 3)
	scroll.add_child(vb)
	kb.add_child(scroll)
	for a in Settings.ACTIONS.keys():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var l := Kit.label(L.t("act_" + a), 12, Kit.BLACK)
		l.custom_minimum_size = Vector2(300, 20)
		row.add_child(l)
		var b := Kit.button(Settings.bind_text(a), 150, 22)
		b.name = "Bind_" + str(a)
		b.pressed.connect(func():
			capture_action = str(a)
			capture_btn = b
			b.text = L.t("set_press_key"))
		row.add_child(b)
		bind_buttons[str(a)] = b
		vb.add_child(row)

func _page_language() -> void:
	var g := _group(6, 6, 432, 118, "LOCALE")
	_row_option(g, L.t("set_language"), [L.t("ui_lang_zh"), "English"],
		0 if Settings.language == "zh" else 1, func(i):
			Settings.set_val("language", "zh" if i == 0 else "en")
			L.set_language(Settings.language)
			_rebuild())

	var text := _group(6, 132, 432, 388, "TEXT")
	_row_check(text, L.t("set_tutorial"), Settings.tutorial, func(on):
		Settings.set_val("tutorial", on))
	_row_check(text, L.t("set_subtitles"), Settings.subtitles, func(on):
		Settings.set_val("subtitles", on))
	var note := Kit.label(L.t("set_subtitles_hint"), 12, Kit.MID_DARK)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.custom_minimum_size = Vector2(396, 0)
	text.add_child(note)

	var info := _group(446, 6, 432, 514, "ABOUT")
	var t := Kit.label(L.t("cfg_about"), 12, Kit.BLACK)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD
	t.custom_minimum_size = Vector2(400, 0)
	info.add_child(t)

## ---------------- 对外接口 ----------------

func open_settings(from2 := "menu") -> void:
	from_where = from2
	visible = true
	Audio.play_ui("open")
	panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_rebuild()

func close_settings() -> void:
	Audio.play_ui("close")
	visible = false
	capture_action = ""
	Settings.save_cfg()
	if from_where == "pause":
		get_tree().call_group("game", "resume")

func dismiss() -> void:
	visible = false
	capture_action = ""

## 低理智屏幕特效开关：跟 sanity_fx 节点同一份 user://fx.cfg。
func _set_sanity_fx(on: bool) -> void:
	var node = get_tree().get_first_node_in_group("sanity_fx")
	if node != null:
		node.set_enabled(on)
		return
	var c := ConfigFile.new()
	c.load("user://fx.cfg")
	c.set_value("fx", "sanity_fx", on)
	c.save("user://fx.cfg")

func _sanity_fx_enabled() -> bool:
	var c := ConfigFile.new()
	if c.load("user://fx.cfg") == OK:
		return bool(c.get_value("fx", "sanity_fx", true))
	return true

## 改键捕获用 _input：设置页的全屏遮罩会吞鼠标键，_unhandled_input 收不到右键。
func _input(event: InputEvent) -> void:
	if not visible or capture_action == "":
		return
	if event is InputEventKey and event.pressed:
		var kc: int = event.physical_keycode
		if kc == KEY_ESCAPE:
			capture_action = ""
			_refresh_binds()
			get_viewport().set_input_as_handled()
			return
		Settings.set_bind(capture_action, kc)
		capture_action = ""
		_refresh_binds()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		Settings.set_bind(capture_action, event.button_index)
		capture_action = ""
		_refresh_binds()
		get_viewport().set_input_as_handled()

func _refresh_binds() -> void:
	for a in bind_buttons.keys():
		var b = bind_buttons[a]
		if b != null and is_instance_valid(b):
			b.text = Settings.bind_text(a)
