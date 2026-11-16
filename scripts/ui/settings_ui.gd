extends CanvasLayer
## 设置：通用（语言/亮度-伽马/灵敏度/FOV/音量/阴影）+ 按键绑定。
## 视觉走 menu_style.gd（和主菜单/暂停菜单同一套设计令牌）。

const MenuStyle := preload("res://scripts/ui/menu_style.gd")
## 图标总表
const Icons := preload("res://scripts/ui/ui_icons.gd")

var panel: Control
var capture_action := ""
var capture_btn: Button
var from_where := "menu"
var binds_box: VBoxContainer
var box_ref: VBoxContainer

func _ready() -> void:
	add_to_group("ui_settings")
	layer = 110
	visible = false
	# 外壳（遮罩/滚动区/内容容器）在 scenes/ui/settings_ui.tscn 里（可视化编辑）；
	# 里面的设置行是 SETTINGS 表驱动的**动态内容**，仍由 _rebuild() 生成。
	if get_node_or_null("Panel/Scroll") != null:
		_bind_scene()
	else:
		_build()
	_add_close_button()
	_rebuild(box_ref)

## 引用 scenes/ui/settings_ui.tscn 里已有的外壳节点
func _bind_scene() -> void:
	panel = $Panel
	box_ref = $Panel/Scroll/Box
	# 磨砂档案底板：设置内容直接压在菜单画面上会花，垫一层冷黑玻璃
	var card := PanelContainer.new()
	card.name = "Card"
	card.position = Vector2(280, 44)
	card.size = Vector2(720, 632)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuStyle.apply_panel(card)
	var sb := card.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.bg_color = Color(0.030, 0.038, 0.037, 0.86)
		sb.border_color = Color(MenuStyle.LINE.r, MenuStyle.LINE.g, MenuStyle.LINE.b, 0.40)
		sb.shadow_size = 22
		sb.shadow_color = Color(0, 0, 0, 0.55)
	panel.add_child(card)
	panel.move_child(card, 1)
	MenuStyle.add_frost(card, 0.6)
	MenuStyle.apply_scroll($Panel/Scroll)
	# 扫描线压在最上面，像终端屏幕；不挡输入
	MenuStyle.add_scanlines(panel, 0.16)

func _build() -> void:
	panel = Control.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0, 0, 0, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.position = Vector2(310, 80)
	scroll.size = Vector2(660, 560)
	panel.add_child(scroll)
	box_ref = VBoxContainer.new()
	box_ref.name = "Box"
	box_ref.custom_minimum_size = Vector2(620, 0)
	box_ref.add_theme_constant_override("separation", 10)
	scroll.add_child(box_ref)

func open_settings(from2 := "menu") -> void:
	from_where = from2
	visible = true
	Audio.play_ui("open")
	panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_rebuild(box_ref)

## 右上角关闭（×）。设置页是固定坐标布局，所以按钮位置也固定。
func _add_close_button() -> void:
	if panel == null or panel.get_node_or_null("CloseBtn") != null:
		return
	var b := Button.new()
	b.name = "CloseBtn"
	b.flat = true
	b.text = ""
	b.custom_minimum_size = Vector2(30, 30)
	b.size = Vector2(30, 30)
	b.position = Vector2(932, 42)
	b.tooltip_text = L.t("close")
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	Icons.apply_button_icon(b, "cross", 16, MenuStyle.GOLD_DIM)
	b.pressed.connect(func():
		Audio.play_ui("back")
		close_settings())
	panel.add_child(b)

func _sec(t: String) -> Label:
	# 与暂停菜单的分节标一致：小号大写、字距拉开、暗金
	var l := MenuStyle.make_eyebrow(t)
	return l

func _slider_row(label: String, vmin: float, vmax: float, val: float, cb: Callable, fmt := "%.2f") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(200, 0)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", MenuStyle.BODY)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = vmin
	s.max_value = vmax
	s.step = 0.01
	s.value = val
	s.custom_minimum_size = Vector2(280, 18)
	# 滑条三件套：slider=整条槽、grabber_area=已选段、grabber_area_highlight=拖动时。
	# 关键点是 content_margin：StyleBoxFlat 的最小高度由内容边距决定，
	# 不设边距时槽高度是 0，界面上只剩一个孤零零的白色把手（旧版就是这样，
	# 八行滑条看起来像八个悬空的点）。这里上下各 3px，槽高 6px，把手 14px 压在上面。
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.10)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(MenuStyle.GOLD.r, MenuStyle.GOLD.g, MenuStyle.GOLD.b, 0.85)
	fill.set_corner_radius_all(3)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	row.add_child(s)
	var v := Label.new()
	v.text = fmt % val
	v.custom_minimum_size = Vector2(70, 0)
	v.add_theme_font_size_override("font_size", 13)
	v.add_theme_color_override("font_color", Color(0.93, 0.91, 0.85))
	row.add_child(v)
	s.value_changed.connect(func(x):
		v.text = fmt % x
		cb.call(x))
	return row

func _rebuild(box: VBoxContainer) -> void:
	for c in box.get_children():
		c.queue_free()
	# 页眉：终端编号 + 大标题 + 发丝线
	box.add_child(MenuStyle.make_eyebrow("M.E.G. FIELD TERMINAL  ·  CONFIG"))
	var head := MenuStyle.make_title(L.t("menu_settings"), 32)
	head.name = "Head"
	box.add_child(head)
	box.add_child(MenuStyle.make_rule(600))
	box.add_child(_sec(L.t("set_general")))

	# 语言
	var lang_row := HBoxContainer.new()
	var ll := Label.new()
	ll.text = L.t("set_language")
	ll.custom_minimum_size = Vector2(200, 0)
	lang_row.add_child(ll)
	var lang := OptionButton.new()
	MenuStyle.apply_option(lang)
	lang.add_item(L.t("ui_lang_zh"))
	lang.add_item("English")
	lang.selected = 0 if Settings.language == "zh" else 1
	lang.item_selected.connect(func(i):
		Settings.set_val("language", "zh" if i == 0 else "en")
		L.set_language(Settings.language)
		_rebuild(box))
	lang_row.add_child(lang)
	box.add_child(lang_row)

	# 画质档位：低/中/高/极高。改的是渲染缩放、MSAA、SSAO/SSIL/SSR、
	# 体积雾、Glow 与色调映射；低档专门给集显/笔记本保 60fps。
	var q_row := HBoxContainer.new()
	var ql := Label.new()
	ql.text = L.t("set_quality")
	ql.custom_minimum_size = Vector2(200, 0)
	q_row.add_child(ql)
	var q := OptionButton.new()
	for i in range(4):
		q.add_item(L.t("set_quality_" + str(i)))
	q.selected = clampi(Settings.quality, 0, 3)
	q.item_selected.connect(func(i):
		Audio.play_ui("switch")
		Settings.set_val("quality", i))
	q_row.add_child(q)
	box.add_child(q_row)

	# 伽马
	box.add_child(_slider_row(L.t("set_gamma"), 0.6, 1.7, Settings.gamma, func(x):
		Settings.set_val("gamma", x)))
	# 灵敏度
	box.add_child(_slider_row(L.t("set_sens"), 0.2, 3.0, Settings.sensitivity, func(x):
		Settings.set_val("sensitivity", x), "%.1f"))
	# FOV
	var fov_row := _slider_row(L.t("set_fov"), 60.0, 110.0, Settings.fov, func(x):
		Settings.set_val("fov", x)
		var p = get_tree().get_first_node_in_group("player")
		if p:
			p.cam.fov = x, "%.0f")
	box.add_child(fov_row)
	# 主音量 / 音乐 / 音效 / 环境 / 界面
	box.add_child(_slider_row(L.t("set_volume"), 0.0, 1.0, Settings.volume, func(x):
		Settings.set_val("volume", x)
		Audio.set_bus_db("Master", linear_to_db(maxf(x, 0.0001)))))
	box.add_child(_slider_row(L.t("set_vol_music"), 0.0, 1.0, Settings.volume_music, func(x):
		Settings.set_val("volume_music", x)
		Audio.set_bus_db("Music", linear_to_db(maxf(x, 0.0001)))))
	box.add_child(_slider_row(L.t("set_vol_sfx"), 0.0, 1.0, Settings.volume_sfx, func(x):
		Settings.set_val("volume_sfx", x)
		Audio.set_bus_db("SFX", linear_to_db(maxf(x, 0.0001)))))
	box.add_child(_slider_row(L.t("set_vol_amb"), 0.0, 1.0, Settings.volume_ambience, func(x):
		Settings.set_val("volume_ambience", x)
		Audio.set_bus_db("Ambience", linear_to_db(maxf(x, 0.0001)))))
	box.add_child(_slider_row(L.t("set_vol_ui"), 0.0, 1.0, Settings.volume_ui, func(x):
		Settings.set_val("volume_ui", x)
		Audio.set_bus_db("UI", linear_to_db(maxf(x, 0.0001)))))
	# 阴影
	var sh := CheckBox.new()
	MenuStyle.apply_check(sh)
	sh.text = L.t("set_shadows")
	sh.button_pressed = Settings.shadows
	sh.toggled.connect(func(on):
		Audio.play_ui("switch")
		Settings.set_val("shadows", on))
	box.add_child(sh)
	# 后处理（颗粒 + 暗角）。默认开，关掉只是画面更干净，帧率几乎不变。
	var pf := CheckBox.new()
	MenuStyle.apply_check(pf)
	pf.text = L.t("set_post_fx")
	pf.button_pressed = Settings.post_fx
	pf.toggled.connect(func(on):
		Audio.play_ui("switch")
		Settings.set_val("post_fx", on))
	box.add_child(pf)
	# 低理智屏幕特效（UV 波动/色差/暗角脉动）。跟 post_fx 分开两个开关：
	# post_fx 管画面质感（颗粒/暗角），这个管理智反馈，怕晕的人单独关它。
	# 持久化在 user://fx.cfg，由 sanity_fx 节点自己管——settings.gd 的
	# save_cfg 是整文件重写，这里不往 settings.cfg 里塞自建 key。
	var sf := CheckBox.new()
	MenuStyle.apply_check(sf)
	sf.text = L.t("set_sanity_fx")
	sf.button_pressed = _sanity_fx_enabled()
	sf.toggled.connect(func(on):
		Audio.play_ui("switch")
		var node = get_tree().get_first_node_in_group("sanity_fx")
		if node != null:
			node.set_enabled(on)
			return
		# 主菜单里还没有 sanity_fx 节点：直接落盘，进游戏后 _ready 会读到。
		var c := ConfigFile.new()
		c.load("user://fx.cfg")
		c.set_value("fx", "sanity_fx", on)
		c.save("user://fx.cfg"))
	box.add_child(sf)
	# 新手引导：关掉以后不再弹三段式引导
	var tu := CheckBox.new()
	MenuStyle.apply_check(tu)
	tu.text = L.t("set_tutorial")
	tu.button_pressed = Settings.tutorial
	tu.toggled.connect(func(on):
		Audio.play_ui("switch")
		Settings.set_val("tutorial", on))
	box.add_child(tu)
	# 字幕（无障碍）：默认关；关闭时 SubtitleFeed 不建任何节点
	var sub := CheckBox.new()
	MenuStyle.apply_check(sub)
	sub.text = L.t("set_subtitles")
	sub.button_pressed = Settings.subtitles
	sub.tooltip_text = L.t("set_subtitles_hint")
	sub.toggled.connect(func(on):
		Audio.play_ui("switch")
		Settings.set_val("subtitles", on))
	box.add_child(sub)

	# 键位
	box.add_child(_sec(L.t("set_controls")))
	box.add_child(_small(L.t("set_binds_hint")))
	binds_box = VBoxContainer.new()
	box.add_child(binds_box)
	for a in Settings.ACTIONS.keys():
		var row := HBoxContainer.new()
		var l2 := Label.new()
		l2.text = L.t("act_" + a)
		l2.custom_minimum_size = Vector2(280, 0)
		l2.add_theme_font_size_override("font_size", 13)
		l2.add_theme_color_override("font_color", MenuStyle.BODY)
		row.add_child(l2)
		var b := Button.new()
		b.text = Settings.bind_text(a)
		b.custom_minimum_size = Vector2(200, 30)
		MenuStyle.apply_button(b)
		b.pressed.connect(func():
			capture_action = a
			capture_btn = b
			b.text = L.t("set_press_key"))
		row.add_child(b)
		binds_box.add_child(row)
	var reset := Button.new()
	reset.text = L.t("set_binds_reset")
	reset.custom_minimum_size = Vector2(150, 34)
	MenuStyle.apply_button(reset)
	Icons.apply_button_icon(reset, "warning", 16)
	reset.pressed.connect(func():
		Settings.reset_binds()
		_rebuild(box))
	box.add_child(reset)
	box.add_child(_small(L.t("ui_binds_default_hint")))

	var back := Button.new()
	back.text = L.t("back")
	back.custom_minimum_size = Vector2(220, 38)
	MenuStyle.apply_button(back, true)
	Icons.apply_button_icon(back, "arrow_left", 16)
	back.pressed.connect(func():
		Audio.play_ui("back")
		close_settings())
	box.add_child(back)
	Audio.hook_buttons(box)

func _small(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", MenuStyle.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	return l

## 读 user://fx.cfg 里 sanity_fx 的开关状态。跟 sanity_fx.gd 的
## _load_enabled 同一份文件，主菜单（还没有 sanity_fx 节点）靠它显示初值。
func _sanity_fx_enabled() -> bool:
	var c := ConfigFile.new()
	if c.load("user://fx.cfg") == OK:
		return bool(c.get_value("fx", "sanity_fx", true))
	return true

func _unhandled_input(event: InputEvent) -> void:
	if capture_action == "":
		return
	if event is InputEventKey and event.pressed:
		var kc: int = event.physical_keycode
		if kc == KEY_ESCAPE:
			capture_action = ""
			if capture_btn:
				capture_btn.text = "-"
			_rebuild(_find_box())
			return
		Settings.set_bind(capture_action, kc)
		capture_action = ""
		_rebuild(_find_box())
		get_viewport().set_input_as_handled()

func _find_box() -> VBoxContainer:
	return box_ref

func close_settings() -> void:
	Audio.play_ui("close")
	visible = false
	capture_action = ""
	Settings.save_cfg()
	if from_where == "pause":
		get_tree().call_group("game", "resume")

## 强制收起，不触发"回游戏"也不存档。
## 给 menus.hide_all() / 死亡 / 鸣谢用：这几处要把所有面板一起关掉，
## 如果这里还留着一层设置，死亡界面就会被整块盖住，按键全落在设置页上。
func dismiss() -> void:
	visible = false
	capture_action = ""
