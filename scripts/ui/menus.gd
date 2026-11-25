extends CanvasLayer
## 主菜单 / 暂停菜单 / 死亡界面。通过 call_group("game", ...) 通知 main。

## 菜单视觉风格（M.E.G. 档案终端 / VHS 取景器）
const MenuStyle := preload("res://scripts/ui/menu_style.gd")
## VHS 取景层（四角框、REC、时间码、扫描线）
const VhsOverlay := preload("res://scripts/ui/vhs_overlay.gd")
## 图标总表
const Icons := preload("res://scripts/ui/ui_icons.gd")

var root: Control
var main_panel: Control
var sub_panel: Control
var pause_panel: Control
var death_panel: Control
var credits_panel: Control
var mp_status_lbl: Label
var _lan_box: VBoxContainer = null
var _lan_addr_edit: LineEdit = null
var _lan_port_edit: LineEdit = null
var dim: ColorRect
var backdrop: Control          # 主菜单的 3D 走廊背景（SubViewport）
var menu_overlay: CanvasLayer
var vhs: Control               # 全菜单共用的 VHS 取景层

func _ready() -> void:
	add_to_group("ui")
	layer = 100
	var __t := Time.get_ticks_usec()
	var __prof := OS.get_environment("SLIM_BOOT_PROFILE") == "1"
	# PausePanel 是固定骨架（bg + 标题 + 4 个按钮），所以做成了场景（可视化编辑）；
	# 主菜单/死亡界面是每次重建的数据驱动界面，保持代码生成。
	# 用 PausePanel 当探针判断场景是否烘焙过。
	if get_node_or_null("Root/PausePanel") != null:
		_bind_scene()
	else:
		_build()
	# main_panel / sub_panel / death_panel 是**运行时容器**，场景里没有它们，
	# 所以必须无条件建出来（_build_main 是幂等的：已存在就不重建）。
	# 之前漏了这步，导致 show_main_menu() 拿到 null 直接崩。
	_build_main()
	if __prof: print("[BOOT] menus build_main %.0fms" % ((Time.get_ticks_usec() - __t) / 1000.0)); __t = Time.get_ticks_usec()
	_build_death()
	_build_credits()
	_make_vhs()
	Audio.hook_buttons(self)
	if __prof: print("[BOOT] menus build_death+credits %.0fms" % ((Time.get_ticks_usec() - __t) / 1000.0)); __t = Time.get_ticks_usec()
	# 低理智特效开关延迟一拍再挂：main._make_ui 里 menus 比 sanity_fx
	# 先创建，_ready 当下组里还查不到它
	_add_sanity_fx_toggle.call_deferred()
	if menu_overlay == null or not is_instance_valid(menu_overlay):
		var overlay_script := load("res://scripts/ui/menu_overlay.gd")
		if overlay_script != null:
			menu_overlay = overlay_script.new()
			add_child(menu_overlay)
	if __prof: print("[BOOT] menus overlay %.0fms" % ((Time.get_ticks_usec() - __t) / 1000.0)); __t = Time.get_ticks_usec()
	show_main_menu()
	if __prof: print("[BOOT] menus show_main_menu %.0fms" % ((Time.get_ticks_usec() - __t) / 1000.0))

## 建一次取景层，挂在整个菜单的最上面。
## 它是纯视觉（输入穿透），主菜单/暂停/死亡/鸣谢共用同一套四角框与时间码，
## 切界面时只换页脚文字和 REC 状态，观感才像同一盘带子。
func _make_vhs() -> void:
	if vhs != null and is_instance_valid(vhs):
		return
	vhs = VhsOverlay.new()
	vhs.name = "VhsOverlay"
	# 参考图的主菜单带扫描线和色差。游戏内 HUD 那份仍然关着——
	# 用户要求过游戏画面要清晰，低保真只留在菜单这一层。
	vhs.enabled = true
	vhs.show_rec = true
	vhs.show_meta = true
	vhs.show_footer = false
	vhs.show_roll = false
	vhs.scanline_alpha = 0.10
	root.add_child(vhs)
	root.move_child(vhs, root.get_child_count() - 1)
	_vhs_state("menu")

func _vhs_state(mode: String) -> void:
	if vhs == null or not is_instance_valid(vhs):
		return
	vhs.visible = true
	match mode:
		"menu":
			vhs.call("set_recording", true)
			vhs.call("set_meta_text", "M.E.G. FIELD CAM 01")
			# 主菜单底部是层级跑马灯，取景层页脚让位，避免两行字压在一起
			vhs.call("set_footer", "")
		"pause":
			vhs.call("set_recording", false)
			vhs.call("set_meta_text", "M.E.G. FIELD CAM 01")
			vhs.call("set_footer", "PLAYBACK PAUSED  ·  TAPE 01")
		"death":
			vhs.call("set_recording", false, "EJECT")
			vhs.call("set_meta_text", "TAPE DAMAGED")
			vhs.call("set_footer", "SIGNAL LOST  ·  RECOVERING")
		"credits":
			vhs.call("set_recording", false, "ARCHIVE")
			# 鸣谢页右上角有独立的关闭按钮，机型行让位，避免两行字压在一起
			vhs.call("set_meta_text", "")
			vhs.call("set_footer", "ARCHIVE RECORDS  ·  CC BY 3.0")

## 在面板中央垫一块磨砂档案底板。放在 Bg 之后、内容之前，纯背景不接鼠标。
func _add_card(host: Control, half_w: float, half_h: float, card_name := "Card") -> void:
	if host == null or host.get_node_or_null(card_name) != null:
		return
	var card := PanelContainer.new()
	card.name = card_name
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -half_w
	card.offset_right = half_w
	card.offset_top = -half_h
	card.offset_bottom = half_h
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuStyle.apply_panel(card)
	var sb := card.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.bg_color = Color(0.030, 0.038, 0.037, 0.78)
		sb.border_color = Color(MenuStyle.LINE.r, MenuStyle.LINE.g, MenuStyle.LINE.b, 0.42)
		sb.shadow_size = 24
		sb.shadow_color = Color(0, 0, 0, 0.6)
	host.add_child(card)
	# 放在 Bg（索引 0）之后，内容节点之下
	host.move_child(card, mini(1, host.get_child_count() - 1))
	MenuStyle.add_frost(card, 0.6)

## 主菜单的档案卡：左上角定位，插到内容节点之前当底板。
func _menu_card(nm: String, x0: float, x1: float, y0: float, y1: float,
		above: Control) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = nm
	card.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	card.offset_left = x0
	card.offset_right = x1
	card.offset_top = y0
	card.offset_bottom = y1
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuStyle.apply_panel(card)
	var sb := card.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.bg_color = Color(0.028, 0.036, 0.035, 0.66)
		sb.border_color = Color(MenuStyle.LINE.r, MenuStyle.LINE.g, MenuStyle.LINE.b, 0.38)
		sb.shadow_size = 20
		sb.shadow_color = Color(0, 0, 0, 0.55)
	main_panel.add_child(card)
	if above != null and is_instance_valid(above):
		main_panel.move_child(card, above.get_index())
	MenuStyle.add_frost(card, 0.6)
	return card

## 引用 scenes/ui/menus.tscn 里已有的固定节点
func _bind_scene() -> void:
	dim = $Dim
	root = $Root
	pause_panel = $Root/PausePanel
	# 烘焙进场景的 Dim/Root 可能带着旧的 offset（老版本 _build 用了
	# set_anchors_preset，只设锚点会反算出偏移），这里统一纠正成满屏。
	for c in [dim, root, pause_panel]:
		if c != null:
			(c as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 满屏的 Root 只是菜单面板的容器，自己不能吃鼠标：它在 layer 100，
	# 只要 STOP 就会把下面所有界面（背包 95、聊天 96、电脑 98）的点击和
	# tooltip 全挡掉。IGNORE 只影响 Root 自己，里面的按钮照常能点。
	if root != null:
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 按钮逻辑在场景里是**节点**，所以回调要在这里接回去。
	# （放在 _build_pause() 里接不行：场景路径不会执行那个函数，
	#  结果就是按钮看得见、按下去没反应。）
	var box := pause_panel.get_node_or_null("Box")
	if box == null:
		return
	# 按钮现在在 Box/Buttons 下面（新版布局），旧场景里直接挂在 Box 下 —— 两种都找
	var btns := box.get_node_or_null("Buttons")
	if btns == null:
		btns = box
	_connect_btn(btns.get_node_or_null("ResumeBtn"),
		func(): get_tree().call_group("game", "resume"))
	_connect_btn(btns.get_node_or_null("SettingsBtn"),
		func(): _show_settings_from("pause"))
	_connect_btn(btns.get_node_or_null("LanBtn"), _show_open_lan)
	_connect_btn(btns.get_node_or_null("QuitBtn"),
		func(): get_tree().call_group("game", "quit_to_menu", true))
	# 语义明确的按钮才挂图标：继续=确认、设置=齿轮、保存并退出=存档
	_icon_btn(btns.get_node_or_null("ResumeBtn"), "checkmark")
	_icon_btn(btns.get_node_or_null("SettingsBtn"), "gear")
	_icon_btn(btns.get_node_or_null("QuitBtn"), "save")
	# 场景里烘焙的是旧暖金样式，运行时统一换成冷色取景器风格。
	for nm in ["ResumeBtn", "SettingsBtn", "LanBtn", "QuitBtn"]:
		var b := btns.get_node_or_null(nm)
		if b is Button:
			MenuStyle.apply_button(b as Button, nm == "ResumeBtn")
	# 暂停页大标题也换成主菜单那套展示字体：同一个标题在两页里字形不一样，
	# 会显得像两个游戏拼起来的。
	var pt := pause_panel.get_node_or_null("Box/Title") as Label
	if pt != null:
		var pf := MenuStyle.display_font(600)
		if pf != null:
			pt.add_theme_font_override("font", pf)
			pt.add_theme_font_size_override("font_size", 46)
	# 暂停面板：Win95 窗口替代原来的磨砂卡
	var pwin := W95Panel.new()
	pwin.name = "Card"
	pwin.set_anchors_preset(Control.PRESET_CENTER)
	pwin.position = Vector2(-366.0, -252.0)
	pwin.size = Vector2(732.0, 504.0)
	pause_panel.add_child(pwin)
	# 插到 Bg 之后、内容之前，否则浅灰底会盖住标题和按键表
	pause_panel.move_child(pwin, 1)

	var pbar := ColorRect.new()
	pbar.name = "TitleBar"
	pbar.color = MenuStyle.W95_TITLE_A
	pbar.position = Vector2(3.0, 3.0)
	pbar.size = Vector2(726.0, 20.0)
	pwin.add_child(pbar)

	var pttl := Label.new()
	pttl.name = "WinTitle"
	pttl.text = L.t("pause_title")
	pttl.add_theme_font_size_override("font_size", 12)
	pttl.add_theme_color_override("font_color", MenuStyle.W95_WHITE)
	var ptf := MenuStyle.display_font(400)
	if ptf != null:
		pttl.add_theme_font_override("font", ptf)
	pttl.position = Vector2(7.0, 5.0)
	pttl.size = Vector2(600.0, 16.0)
	pwin.add_child(pttl)

	# 场景里烘焙的文字是浅色（暗色玻璃卡那套），放到浅灰面板上要改成黑字。
	# 只改说明文字，不碰按键帽：帽底是深色，黑字会看不见。
	var pbox := pause_panel.get_node_or_null("Box")
	if pbox != null:
		for nm in ["Eyebrow", "Title", "SeedLbl"]:
			var l0 := pbox.get_node_or_null(nm)
			if l0 is Label:
				(l0 as Label).add_theme_color_override("font_color", MenuStyle.W95_BLACK)
		var keys0 := pbox.get_node_or_null("Keys")
		if keys0 != null:
			for col in keys0.get_children():
				for row in col.get_children():
					var tx := row.get_node_or_null("Text")
					if tx is Label:
						(tx as Label).add_theme_color_override("font_color", MenuStyle.W95_BLACK)
	_add_pause_close()

func _icon_btn(b: Node, key: String, px := 16) -> void:
	if b is Button:
		Icons.apply_button_icon(b as Button, key, px)

## 暂停菜单右上角的关闭（×）：语义等同"回到游戏"。
func _add_pause_close() -> void:
	if pause_panel == null or pause_panel.get_node_or_null("CloseBtn") != null:
		return
	var b := Button.new()
	b.name = "CloseBtn"
	b.flat = true
	b.text = ""
	b.custom_minimum_size = Vector2(30, 30)
	b.size = Vector2(30, 30)
	b.tooltip_text = L.t("close")
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# 与主菜单同一个 9px 像素叉：标题栏是深蓝，叉用白色。
	b.icon = MenuStyle.w95_cross_tex(9, MenuStyle.W95_WHITE)
	b.expand_icon = false
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	b.pressed.connect(func(): get_tree().call_group("game", "resume"))
	pause_panel.add_child(b)
	# 注意：Control.position 是相对父节点左上角的绝对坐标，设了锚点也会被反算，
	# 所以这里用 anchors + offsets 定位（锚在屏幕中心，再往右上偏）。
	b.set_anchors_preset(Control.PRESET_CENTER)
	b.offset_left = 338
	b.offset_top = -248
	b.offset_right = 360
	b.offset_bottom = -226

func _connect_btn(b: Node, cb: Callable) -> void:
	if b == null or not (b is Button):
		return
	var btn := b as Button
	if not btn.pressed.is_connected(cb):
		btn.pressed.connect(cb)

func _build() -> void:
	dim = ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 1)
	# 用 set_anchors_**and_offsets**_preset：只设 anchors 的话，新建节点当时的
	# rect 还是 0x0，set_anchors_preset 会按"保持当前 rect"去反算 offset，
	# 结果遮罩只盖住一小块（截图里能看到右下角漏出游戏画面）。
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	root = Control.new()
	root.name = "Root"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 同上：Root 只当容器，不参与命中测试，否则会挡住下层所有 UI。
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_pause()

func _clear(node: Control) -> Control:
	for c in node.get_children():
		c.queue_free()
	return node

## 竖直占位（VBox 里当间距用，不参与点击）
func _spacer(h: float) -> Control:
		var c := Control.new()
		c.custom_minimum_size = Vector2(0, h)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return c

func _btn(text: String, cb: Callable, w := 260, icon := "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 38)
	var t_lower := text.to_lower()
	if "back" in t_lower or "返回" in text or "cancel" in t_lower or "取消" in text:
		b.set_meta("sfx_click", "back")
	elif "start" in t_lower or "开始" in text or "confirm" in t_lower or "确定" in text or "确认" in text or "进入" in text or "resume" in t_lower:
		b.set_meta("sfx_click", "confirm")
	MenuStyle.apply_button(b)
	if icon != "":
		Icons.apply_button_icon(b, icon, 16)
	Audio.hook_button(b)
	b.pressed.connect(cb)
	return b

func _title(text: String, size := 40) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", MenuStyle.BONE)
	var f := MenuStyle.display_font(600)
	if f != null and not MenuStyle._has_non_ascii(text):
		l.add_theme_font_override("font", f)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

# ---------------- 主菜单 ----------------

func _build_main() -> void:
	# 幂等：场景路径下这俩还不存在，要建；_build() 路径下已建好，跳过。
	if main_panel == null or not is_instance_valid(main_panel):
		main_panel = Control.new()
		main_panel.name = "MainPanel"
		main_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		main_panel.visibility_changed.connect(func():
			if menu_overlay != null and is_instance_valid(menu_overlay):
				menu_overlay.visible = main_panel.visible
			# 走廊背景不在屏幕上时停掉 SubViewport 渲染，别在游戏里白烧 GPU
			if backdrop != null and is_instance_valid(backdrop):
				backdrop.set_active(main_panel.visible)
		)
		root.add_child(main_panel)
	if sub_panel == null or not is_instance_valid(sub_panel):
		sub_panel = Control.new()
		sub_panel.name = "SubPanel"
		sub_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		sub_panel.visible = false
		root.add_child(sub_panel)

## 主菜单 3D 走廊背景（延后一帧构建，见 show_main_menu 里的说明）
func _make_backdrop() -> void:
	if backdrop != null and is_instance_valid(backdrop):
		return
	if main_panel == null or not is_instance_valid(main_panel):
		return
	backdrop = load("res://scripts/ui/menu_backdrop.gd").new()
	backdrop.name = "CorridorBackdrop"
	# 走廊是暖黄墙纸，整块往冷里压一档，和菜单的冷磷光读数同一色温
	backdrop.modulate = Color(0.74, 0.86, 0.90)
	main_panel.add_child(backdrop)
	# 必须压到最底层。这个函数是 call_deferred 调的，执行时标题/按钮/遥测栏
	# 已经全加进 main_panel 了；直接 add_child 会变成最后一个兄弟节点，
	# 铺满全屏的走廊背景就把整个菜单盖住——实测整屏只剩走廊，一个字都看不见。
	main_panel.move_child(backdrop, 0)
	# 已在界面上的话，把当前可见性同步给它（show_main_menu 建完面板后才补的）
	backdrop.set_active(main_panel.visible)

func show_main_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if menu_overlay != null and is_instance_valid(menu_overlay):
		menu_overlay.visible = true
	_clear(main_panel)
	_vhs_state("menu")

	# 背景：一条真的一定点透视走廊（3D，跑在 SubViewport 里）
	if backdrop == null or not is_instance_valid(backdrop):
		_make_backdrop.call_deferred()

	var vw := float(get_viewport().get_visible_rect().size.x)
	var vh := float(get_viewport().get_visible_rect().size.y)
	var ml := clampf(vw * 0.060, 40.0, 104.0)
	var tf := MenuStyle.display_font(900)

	# ---------- 左上：标题（两行）+ 横线 + 副标题 ----------
	# 参考图的比例：标题占屏高约 18%，横线在标题下方一小段，副标题紧随其后。
	var title := Label.new()
	title.name = "BigTitle"
	# 参考图的标题是两行：把第一个空格换成换行，中英都一样。
	var tt := L.t("game_title")
	var sp := tt.find(" ")
	if sp > 0:
		tt = tt.substr(0, sp) + "\n" + tt.substr(sp + 1)
	title.text = tt
	title.add_theme_font_size_override("font_size", 60)
	title.add_theme_color_override("font_color", MenuStyle.W95_WHITE)
	title.add_theme_constant_override("line_spacing", -8)
	if tf != null:
		title.add_theme_font_override("font", tf)
	title.position = Vector2(ml, 30.0)
	title.size = Vector2(minf(vw * 0.64, 760.0), 190.0)
	main_panel.add_child(title)

	var rule := ColorRect.new()
	rule.name = "TitleRule"
	rule.color = MenuStyle.W95_WHITE
	rule.position = Vector2(ml, 222.0)
	rule.size = Vector2(minf(vw * 0.44, 580.0), 2.0)
	main_panel.add_child(rule)

	var sub := Label.new()
	sub.name = "SubTitle"
	sub.text = L.t("game_sub")
	sub.add_theme_font_size_override("font_size", 24)
	sub.add_theme_color_override("font_color", MenuStyle.W95_WHITE)
	if tf != null:
		sub.add_theme_font_override("font", tf)
	sub.position = Vector2(ml, 232.0)
	sub.size = Vector2(minf(vw * 0.60, 700.0), 32.0)
	main_panel.add_child(sub)

	# ---------- 右上：PLAY ----------
	var play := Button.new()
	play.name = "PlayBtn"
	play.text = L.t("menu_play") + "  ▶"
	play.focus_mode = Control.FOCUS_NONE
	play.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	play.add_theme_font_size_override("font_size", 24)
	play.add_theme_color_override("font_color", MenuStyle.W95_WHITE)
	play.add_theme_color_override("font_hover_color", MenuStyle.W95_MID_LIGHT)
	play.add_theme_color_override("font_pressed_color", MenuStyle.W95_MID_LIGHT)
	if tf != null:
		play.add_theme_font_override("font", tf)
	for st in ["normal", "hover", "pressed", "focus"]:
		play.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	play.pressed.connect(_show_new_game)
	play.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	play.offset_left = -ml - 260.0
	play.offset_right = -ml
	play.offset_top = 34.0
	play.offset_bottom = 70.0
	main_panel.add_child(play)

	# ---------- 左侧：Win95 窗口 ----------
	# 宽度 392 是 12px 网格的整数倍附近：368 的项宽 + 两侧 12 的边距。
	var win := W95Panel.new()
	win.name = "MainMenuWindow"
	win.position = Vector2(ml, vh * 0.42)
	win.size = Vector2(392.0, 200.0)
	main_panel.add_child(win)

	var bar := ColorRect.new()
	bar.name = "TitleBar"
	bar.color = MenuStyle.W95_TITLE_A
	bar.position = Vector2(3.0, 3.0)
	bar.size = Vector2(386.0, 20.0)
	win.add_child(bar)

	var ttl := Label.new()
	ttl.text = "Main Menu"
	ttl.add_theme_font_size_override("font_size", 12)
	ttl.add_theme_color_override("font_color", MenuStyle.W95_WHITE)
	if tf != null:
		ttl.add_theme_font_override("font", tf)
	ttl.position = Vector2(7.0, 5.0)
	ttl.size = Vector2(300.0, 16.0)
	win.add_child(ttl)

	# 叉号用 ×（U+00D7）而不是 ✕（U+2715）：方舟像素字体没有后者的字形，
	# 回退到 NotoSansSymbols 之后字形比按钮还大，会顶出边框。
	var xb := MenuStyle.w95_square_btn("×", func(): get_tree().quit(), 16)
	xb.position = Vector2(392.0 - 3.0 - 16.0, 4.0)
	win.add_child(xb)

	var list := VBoxContainer.new()
	list.name = "Items"
	list.position = Vector2(12.0, 30.0)
	list.size = Vector2(368.0, 160.0)
	list.add_theme_constant_override("separation", 2)
	win.add_child(list)

	var latest := Saves.latest_save()
	var first: Button = null
	if latest != "":
		var cb := MenuStyle.w95_menu_item(L.t("menu_continue"), func():
			get_tree().call_group("game", "continue_save", latest), 368)
		cb.name = "ContinueBtn"
		list.add_child(cb)
		first = cb
	var bn := MenuStyle.w95_menu_item(L.t("menu_single"), _show_new_game, 368)
	bn.name = "SingleBtn"
	list.add_child(bn)
	if first == null:
		first = bn
	var bm := MenuStyle.w95_menu_item(L.t("menu_multi"), _show_multiplayer, 368)
	bm.name = "MultiBtn"
	list.add_child(bm)
	var bs := MenuStyle.w95_menu_item(L.t("menu_settings"), func(): _show_settings_from("menu"), 368)
	bs.name = "SettingsBtn"
	list.add_child(bs)
	var bc := MenuStyle.w95_menu_item(L.t("menu_credits"), _show_credits, 368)
	bc.name = "CreditsBtn"
	list.add_child(bc)
	var bq := MenuStyle.w95_menu_item(L.t("menu_quit"), func(): get_tree().quit(), 368)
	bq.name = "QuitBtn"
	list.add_child(bq)

	# 窗口高度按实际项数收：VBox 的最小尺寸是引擎算的，比手数 24 更准
	var lh := list.get_combined_minimum_size().y
	list.size = Vector2(368.0, lh)
	win.size = Vector2(392.0, 30.0 + lh + 10.0)
	bar.size = Vector2(386.0, 20.0)

	# ---------- 左下：版本 ----------
	var ver := Label.new()
	ver.name = "Version"
	ver.text = "The Backrooms v0.1.0\n© 1996-2026 Dreamscape Interactive"
	ver.add_theme_font_size_override("font_size", 12)
	ver.add_theme_color_override("font_color", MenuStyle.W95_WHITE)
	if tf != null:
		ver.add_theme_font_override("font", tf)
	ver.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	ver.offset_left = ml
	ver.offset_right = ml + 520.0
	ver.offset_top = -54.0
	ver.offset_bottom = -16.0
	main_panel.add_child(ver)

	main_panel.visible = true
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false
	if credits_panel != null and is_instance_valid(credits_panel):
		credits_panel.visible = false

	if first != null:
		first.grab_focus()

func _show_new_game() -> void:
	main_panel.visible = false
	sub_panel.visible = true
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-190, -260)
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 8)
	_clear(sub_panel).add_child(box)
	box.add_child(_title(L.t("new_world"), 26))

	var name_edit := _line(L.t("world_name"), "world-" + str(randi() % 10000))
	box.add_child(name_edit)

	box.add_child(_sec(L.t("difficulty")))
	var diff := OptionButton.new()
	for d in ["peaceful", "easy", "normal", "hard"]:
		diff.add_item(L.t("diff_" + d))
	diff.selected = 2
	var diff_desc := _small(L.t("diff_normal_desc"))
	diff.item_selected.connect(func(i):
		diff_desc.text = L.t("diff_" + ["peaceful", "easy", "normal", "hard"][i] + "_desc"))
	box.add_child(diff)
	box.add_child(diff_desc)

	box.add_child(_sec(L.t("game_mode")))
	var mode := OptionButton.new()
	for m in ["survival", "creative", "spectator"]:
		mode.add_item(L.t("mode_" + m))
	var mode_desc := _small(L.t("mode_survival_desc"))
	mode.item_selected.connect(func(i):
		mode_desc.text = L.t("mode_" + ["survival", "creative", "spectator"][i] + "_desc"))
	box.add_child(mode)
	box.add_child(mode_desc)

	var seed_edit := _line(L.t("seed_label"), "")
	box.add_child(seed_edit)

	# 开局背包：类比 Minecraft 的奖励箱。只在新世界发放，读档不补。
	var kit := CheckBox.new()
	kit.name = "StarterKit"
	kit.text = L.t("starter_kit")
	kit.button_pressed = Settings.starter_kit
	MenuStyle.apply_check(kit)
	kit.toggled.connect(func(on: bool):
		Settings.starter_kit = on
		Settings.save_cfg())
	box.add_child(kit)
	box.add_child(_small(L.t("starter_kit_desc")))

	var start := _btn(L.t("start") + "  →", func():
		var sd := seed_edit.text.hash() if seed_edit.text != "" else randi()
		get_tree().call_group("game", "start_singleplayer",
			["peaceful", "easy", "normal", "hard"][diff.selected],
			["survival", "creative", "spectator"][mode.selected],
			sd, name_edit.text))
	start.custom_minimum_size.y = 44
	Icons.apply_button_icon(start, "checkmark", 16)
	box.add_child(start)
	box.add_child(_btn(L.t("back"), show_main_menu, 260, "arrow_left"))

func _show_multiplayer() -> void:
	main_panel.visible = false
	sub_panel.visible = true
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-190, -200)
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 8)
	_clear(sub_panel).add_child(box)
	box.add_child(_title(L.t("mp_title"), 26))
	box.add_child(_small(L.t("mp_host_note")))

	var name_edit := _line(L.t("mp_player_name"), Settings.player_name)
	box.add_child(name_edit)

	# 先建好这两个输入框，局域网列表点一下要能把地址填进去；加入顺序决定显示顺序
	var port_edit := _line(L.t("port"), str(Settings.last_port))
	var addr_edit := _line(L.t("mp_join_addr"), "127.0.0.1")
	_lan_port_edit = port_edit
	_lan_addr_edit = addr_edit

	# ---- 局域网自动发现 ----
	box.add_child(_sec(L.t("mp_lan_sec")))
	_lan_box = VBoxContainer.new()
	_lan_box.add_theme_constant_override("separation", 4)
	box.add_child(_lan_box)
	if not Net.lan_found.is_connected(_on_lan_found):
		Net.lan_found.connect(_on_lan_found)
	Net.start_lan_scan()
	_on_lan_found(Net.lan_servers)

	# ---- 开房 ----
	box.add_child(_sec(L.t("mp_host")))
	box.add_child(port_edit)
	box.add_child(_btn(L.t("mp_host"), func():
		Settings.player_name = name_edit.text
		Settings.save_cfg()
		get_tree().call_group("game", "host_multiplayer", int(port_edit.text))))
	var my_addr := _small("")
	my_addr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	my_addr.custom_minimum_size = Vector2(360, 0)
	my_addr.text = L.t("mp_my_addrs") + "\n" + _fmt_local(int(port_edit.text))
	box.add_child(my_addr)

	# ---- 直连 ----
	box.add_child(_sec(L.t("mp_join")))
	box.add_child(_small(L.t("mp_join_hint")))
	box.add_child(_small(L.t("mp_addr_hint")))
	box.add_child(addr_edit)
	box.add_child(_btn(L.t("mp_connect"), func():
		Settings.player_name = name_edit.text
		Settings.save_cfg()
		get_tree().call_group("game", "join_multiplayer", addr_edit.text, int(port_edit.text))))
	mp_status_lbl = _small("")
	box.add_child(mp_status_lbl)
	box.add_child(_btn(L.t("back"), show_main_menu, 260, "arrow_left"))

func _on_lan_found(list: Array) -> void:
	if _lan_box == null or not is_instance_valid(_lan_box):
		return
	for c in _lan_box.get_children():
		c.queue_free()
	if list.is_empty():
		var e := _small(L.t("mp_lan_empty"))
		e.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		e.custom_minimum_size = Vector2(360, 0)
		_lan_box.add_child(e)
		return
	for s in list:
		var host := str(s.get("addr", ""))
		var prt := int(s.get("port", 0))
		var label := "%s   %s" % [str(s.get("name", "?")), Net.fmt_addr(host, prt)]
		var b := _btn(label, func():
			if _lan_addr_edit != null and is_instance_valid(_lan_addr_edit):
				_lan_addr_edit.text = Net.fmt_addr(host, prt)
			if _lan_port_edit != null and is_instance_valid(_lan_port_edit):
				_lan_port_edit.text = str(prt))
		_lan_box.add_child(b)

## 本机可以被连到的地址，开房时显示出来让对方照抄
func _fmt_local(port: int) -> String:
	var parts := []
	for a in Net.local_addresses():
		parts.append(Net.fmt_addr(str(a["addr"]), port))
	if parts.is_empty():
		return "-"
	return "
".join(parts)

func mp_status(t: String) -> void:
	if mp_status_lbl and is_instance_valid(mp_status_lbl):
		mp_status_lbl.text = t

func _line(placeholder: String, val: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = val
	e.custom_minimum_size = Vector2(260, 34)
	MenuStyle.apply_line_edit(e)
	return e

## 分节：编号 + 标题 + 一条发丝线，像档案页里的字段分隔。
func _sec(t: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.add_child(MenuStyle.make_eyebrow("§  " + t))
	var r := MenuStyle.make_rule(0.0, MenuStyle.SIGNAL_DIM)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(r)
	return v

func _small(t: String) -> Label:
	var l := MenuStyle.make_body(t, 12, MenuStyle.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	return l

# ---------------- 暂停 ----------------

func _build_pause() -> void:
	pause_panel = Control.new()
	pause_panel.name = "PausePanel"
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0, 0, 0, 0.62)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.add_child(bg)
	# Win95 窗口替代原来的磨砂卡：浅灰面板 + 深蓝标题栏
	var win := W95Panel.new()
	win.name = "Card"
	win.set_anchors_preset(Control.PRESET_CENTER)
	win.position = Vector2(-366.0, -252.0)
	win.size = Vector2(732.0, 504.0)
	pause_panel.add_child(win)

	var wbar := ColorRect.new()
	wbar.name = "TitleBar"
	wbar.color = MenuStyle.W95_TITLE_A
	wbar.position = Vector2(3.0, 3.0)
	wbar.size = Vector2(726.0, 20.0)
	win.add_child(wbar)

	var wttl := Label.new()
	wttl.name = "WinTitle"
	wttl.text = L.t("pause_title")
	wttl.add_theme_font_size_override("font_size", 12)
	wttl.add_theme_color_override("font_color", MenuStyle.W95_WHITE)
	var wtf := MenuStyle.display_font(400)
	if wtf != null:
		wttl.add_theme_font_override("font", wtf)
	wttl.position = Vector2(7.0, 5.0)
	wttl.size = Vector2(600.0, 16.0)
	win.add_child(wttl)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.set_anchors_preset(Control.PRESET_CENTER)
	# 参考图：标题在左、三栏按键表在中、按钮排在下，整体偏左居中的一块
	box.position = Vector2(-330, -210)
	box.custom_minimum_size = Vector2(660, 0)
	box.add_theme_constant_override("separation", 14)
	pause_panel.add_child(box)

	# --- 眉标：小号大写、字距拉开（参考图的 "PAUSED · 暂停"）---
	var eyebrow := MenuStyle.make_eyebrow(L.t("pause_eyebrow") + "  ·  " + L.t("pause_title"))
	eyebrow.name = "Eyebrow"
	eyebrow.add_theme_color_override("font_color", MenuStyle.W95_BLACK)
	box.add_child(eyebrow)

	# --- 大标题：暖金大号（参考图的 BACKROOMS）---
	var t := MenuStyle.make_big_title(L.t("game_title"), 48)
	t.name = "Title"
	t.add_theme_color_override("font_color", MenuStyle.W95_BLACK)
	box.add_child(t)

	# --- 三栏按键表 ---
	var keys := HBoxContainer.new()
	keys.name = "Keys"
	keys.add_theme_constant_override("separation", 40)
	box.add_child(keys)
	# 每栏是"按键 + 说明"的行堆
	var cols := [
		[["WASD", "key_move"], ["MOUSE", "key_mouse"], ["SHIFT", "key_sprint"]],
		[["C", "key_crouch"], ["SPACE", "key_jump"], [L.t("menu_key_interact"), "key_interact"]],
		[["Z", "key_torch"], [Settings.bind_text("inventory"), "key_inventory"], [L.t("menu_key_hotbar"), "key_hotbar"]],
	]
	var ci := 0
	for col in cols:
		ci += 1
		var v := VBoxContainer.new()
		v.name = "Col%d" % ci
		v.add_theme_constant_override("separation", 5)
		v.custom_minimum_size = Vector2(196, 0)
		var ri := 0
		for row in col:
			ri += 1
			var h := HBoxContainer.new()
			h.name = "Row%d" % ri
			h.add_theme_constant_override("separation", 8)
			var k := MenuStyle.make_key(str(row[0]))
			k.name = "Key"
			h.add_child(k)
			var lbl := MenuStyle.make_body(L.t(str(row[1])), 12)
			lbl.name = "Text"
			h.add_child(lbl)
			v.add_child(h)
		keys.add_child(v)

	# --- 按钮排（细描边，参考图样式）---
	var btns := HBoxContainer.new()
	btns.name = "Buttons"
	btns.add_theme_constant_override("separation", 10)
	box.add_child(btns)

	# 注意：回调必须写成**常量 lambda**（只捕获 self），这样场景烘焙时
	# 才能把信号连接序列化进 .tscn。如果捕获了局部变量，连接会丢。
	var b1 := MenuStyle.w95_button(L.t("pause_resume"), func(): get_tree().call_group("game", "resume"), 150)
	b1.name = "ResumeBtn"
	MenuStyle.apply_button(b1, true)
	Icons.apply_button_icon(b1, "checkmark", 16)
	btns.add_child(b1)
	var b2 := MenuStyle.w95_button(L.t("menu_settings"), func(): _show_settings_from("pause"), 110)
	b2.name = "SettingsBtn"
	MenuStyle.apply_button(b2)
	Icons.apply_button_icon(b2, "gear", 16)
	btns.add_child(b2)
	var b3 := MenuStyle.w95_button(L.t("mp_open_lan"), _show_open_lan, 110)
	b3.name = "LanBtn"
	MenuStyle.apply_button(b3)
	btns.add_child(b3)
	var b4 := MenuStyle.w95_button(L.t("pause_save_quit"), func(): get_tree().call_group("game", "quit_to_menu", true), 200)
	b4.name = "QuitBtn"
	MenuStyle.apply_button(b4)
	Icons.apply_button_icon(b4, "save", 16)
	btns.add_child(b4)
	# 底部右侧的种子提示（参考图的 "SEED: RANDOM"）
	var seed_lbl := MenuStyle.make_eyebrow("SEED  ·  " + L.t("pause_seed_random"))
	seed_lbl.name = "SeedLbl"
	box.add_child(seed_lbl)
	_add_pause_close()

## 低理智特效开关，挂在暂停面板底部（按钮排之下）。
## 延迟调用：创建时 sanity_fx 可能还没进树。设置页里也有同一个开关
##（settings_ui.gd），两处读写同一份 user://fx.cfg；持久化由 sanity_fx 自己管。
func _add_sanity_fx_toggle() -> void:
	var fx := get_tree().get_first_node_in_group("sanity_fx")
	if fx == null or pause_panel == null:
		return
	var box := pause_panel.get_node_or_null("Box") as VBoxContainer
	if box == null or box.get_node_or_null("SanityFxToggle") != null:
		return
	var cb := CheckBox.new()
	cb.name = "SanityFxToggle"
	cb.text = L.t("set_sanity_fx")
	cb.button_pressed = bool(fx.get("enabled"))
	cb.toggled.connect(func(on: bool):
		if fx != null and is_instance_valid(fx):
			fx.call("set_enabled", on))
	box.add_child(cb)

func _refresh_pause_texts() -> void:
	if pause_panel == null:
		return
	var box := pause_panel.get_node_or_null("Box")
	if box == null:
		return
	var eyebrow := box.get_node_or_null("Eyebrow") as Label
	if eyebrow != null:
		eyebrow.text = MenuStyle._spaced((L.t("pause_eyebrow") + "  ·  " + L.t("pause_title")).to_upper())
	var cols := [
		[["WASD", "key_move"], ["MOUSE", "key_mouse"], ["SHIFT", "key_sprint"]],
		[["C", "key_crouch"], ["SPACE", "key_jump"], [L.t("menu_key_interact"), "key_interact"]],
		[["Z", "key_torch"], [Settings.bind_text("inventory"), "key_inventory"], [L.t("menu_key_hotbar"), "key_hotbar"]],
	]
	for ci in range(cols.size()):
		var col: Array = cols[ci]
		for ri in range(col.size()):
			var row: Array = col[ri]
			var h := box.get_node_or_null("Keys/Col%d/Row%d" % [ci + 1, ri + 1])
			if h != null:
				var k := h.get_node_or_null("Key") as Label
				if k != null:
					k.text = str(row[0])
				var lbl := h.get_node_or_null("Text") as Label
				if lbl != null:
					lbl.text = L.t(str(row[1]))
	var btns := box.get_node_or_null("Buttons")
	if btns == null:
		btns = box
	var rb := btns.get_node_or_null("ResumeBtn") as Button
	if rb != null:
		rb.text = L.t("pause_resume")
	var sb := btns.get_node_or_null("SettingsBtn") as Button
	if sb != null:
		sb.text = L.t("menu_settings")
	var lb := btns.get_node_or_null("LanBtn") as Button
	if lb != null:
		lb.text = L.t("mp_open_lan")
	var qb := btns.get_node_or_null("QuitBtn") as Button
	if qb != null:
		qb.text = L.t("pause_save_quit")
	var seed_lbl := box.get_node_or_null("SeedLbl") as Label
	if seed_lbl != null:
		seed_lbl.text = MenuStyle._spaced(("SEED  ·  " + L.t("pause_seed_random")).to_upper())
	var sft := box.get_node_or_null("SanityFxToggle") as CheckBox
	if sft != null:
		sft.text = L.t("set_sanity_fx")

func show_pause(v: bool) -> void:
	if pause_panel:
		if v:
			_refresh_pause_texts()
		pause_panel.visible = v
		_vhs_state("pause" if v else "menu")
		if v:
			Audio.play_ui("open")
			Audio.hook_buttons(pause_panel)
		else:
			Audio.play_ui("close")
	if v:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 暂停时把 HUD 收起来（参考图里暂停界面不叠 HUD，否则仪表和暗色遮罩
	# 叠在一起很乱）。恢复游戏时再显示回来。
	get_tree().call_group("hud", "set_hud_visible", not v)

func _show_open_lan() -> void:
	var p2 := _clear(sub_panel)
	sub_panel.visible = true
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-160, -100)
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 8)
	p2.add_child(box)
	box.add_child(_title(L.t("mp_open_lan"), 24))
	var port_edit := _line(L.t("port"), str(Settings.last_port))
	box.add_child(port_edit)
	var ok_btn := _btn(L.t("confirm"), func(): _confirm_open_lan(port_edit))
	Icons.apply_button_icon(ok_btn, "checkmark", 16)
	box.add_child(ok_btn)
	var cancel_btn := _btn(L.t("cancel"), func(): sub_panel.visible = false)
	Icons.apply_button_icon(cancel_btn, "cross", 16)
	box.add_child(cancel_btn)

func _confirm_open_lan(port_edit: LineEdit) -> void:
	Settings.last_port = int(port_edit.text)
	Settings.save_cfg()
	sub_panel.visible = false
	get_tree().call_group("game", "open_lan", int(port_edit.text))

func _show_settings_from(from2: String) -> void:
	get_tree().call_group("ui_settings", "open_settings", from2)

# ---------------- 死亡 ----------------

func _build_death() -> void:
	# 幂等：已经建过就跳过（_ready 里每条路径都会调一次）
	if death_panel != null and is_instance_valid(death_panel):
		return
	death_panel = Control.new()
	death_panel.name = "DeathPanel"
	death_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_panel.visible = false
	root.add_child(death_panel)
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0.035, 0.018, 0.018, 0.90)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_panel.add_child(bg)
	_add_card(death_panel, 232.0, 252.0, "Card")
	var box := VBoxContainer.new()
	box.name = "Box"
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-150, -80)
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 12)
	death_panel.add_child(box)
	death_panel.set_meta("box", box)

func show_death(cause: String, stats := {}) -> void:
	Audio.play_ui("error")
	# 死亡必须独占画面：设置页如果还开着，会把死亡界面整个盖住
	get_tree().call_group("ui_settings", "dismiss")
	_vhs_state("death")
	var box: VBoxContainer = death_panel.get_meta("box")
	for c in box.get_children():
		c.queue_free()
	var t: Control = MenuStyle.make_big_title(L.t("you_died"), 72, false)
	t.name = "Title"
	t.modulate = Color(0.80, 0.23, 0.19)
	box.add_child(t)
	if cause != "":
		box.add_child(_title(cause, 14))
	# 统计区：让死亡有点"账单"的感觉——这次跑了多久、走了哪些层、
	# 捡了多少东西，以及你到底死了几回（累计，跨会话记在 user://）。
	if not stats.is_empty():
		box.add_child(_spacer(6))
		var line := Label.new()
		var lines: Array[String] = []
		lines.append(L.tf("death_stat_time", [str(stats.get("time", "0:00"))]))
		var lv_n := int(stats.get("level_n", 0))
		var names := str(stats.get("level_names", ""))
		lines.append(L.tf("death_stat_levels", [lv_n, names]))
		lines.append(L.tf("death_stat_items", [int(stats.get("items", 0))]))
		lines.append(L.tf("death_stat_deaths", [int(stats.get("deaths", 0))]))
		line.text = "\n".join(lines)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_font_size_override("font_size", 13)
		line.add_theme_color_override("font_color", Color(0.73, 0.78, 0.74))
		box.add_child(line)
	# 损失提示：死的时候就把"你掉了什么、掉在哪"讲清楚，不留悬念
	var lost := str(stats.get("lost", ""))
	if lost != "":
		var lost_lbl := Label.new()
		lost_lbl.text = L.tf("death_lost", [lost])
		lost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lost_lbl.add_theme_font_size_override("font_size", 13)
		lost_lbl.add_theme_color_override("font_color", Color(0.80, 0.23, 0.19))
		box.add_child(lost_lbl)
	box.add_child(_spacer(6))
	# 重生点选择：自设过重生点（睡过床）给两个去向，否则只有"回本层入口"
	if Game.spawn_point != Vector3.INF:
		box.add_child(_btn(L.t("respawn_spawn"), func():
			death_panel.visible = false
			get_tree().call_group("game", "respawn", false)))
	box.add_child(_btn(L.t("respawn_entry"), func():
		death_panel.visible = false
		get_tree().call_group("game", "respawn", true)))
	box.add_child(_btn(L.t("pause_save_quit"), func(): get_tree().call_group("game", "quit_to_menu", true)))
	death_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ---------------- 鸣谢 / Credits ----------------

## CC-BY 素材的可见署名页（商业发行的硬性要求）。
## 面板骨架建一次，内容每次打开重建（换语言要跟着变）。
func _build_credits() -> void:
	if credits_panel != null and is_instance_valid(credits_panel):
		return
	credits_panel = Control.new()
	credits_panel.name = "CreditsPanel"
	credits_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	credits_panel.visible = false
	root.add_child(credits_panel)
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0.02, 0.02, 0.03, 0.94)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	credits_panel.add_child(bg)
	_add_card(credits_panel, 452.0, 330.0, "Card")
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.set_anchors_preset(Control.PRESET_CENTER)
	scroll.position = Vector2(-420, -300)
	scroll.size = Vector2(840, 580)
	credits_panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.custom_minimum_size = Vector2(800, 0)
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)
	var close := Button.new()
	close.name = "CloseBtn"
	close.text = ""
	close.flat = true
	close.custom_minimum_size = Vector2(30, 30)
	close.size = Vector2(30, 30)
	close.tooltip_text = L.t("close")
	Icons.apply_button_icon(close, "cross", 16, MenuStyle.GOLD_DIM)
	close.pressed.connect(func():
		credits_panel.visible = false
		show_main_menu())
	credits_panel.add_child(close)
	# 右上角：锚在父节点右上，用负 offset 往内收
	close.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	close.offset_left = -46
	close.offset_top = 16
	close.offset_right = -16
	close.offset_bottom = 46

func _show_credits() -> void:
	if credits_panel == null or not is_instance_valid(credits_panel):
		_build_credits()
	get_tree().call_group("ui_settings", "dismiss")
	main_panel.visible = false
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false
	credits_panel.visible = true
	_vhs_state("credits")
	var box := credits_panel.get_node("Scroll/Box") as VBoxContainer
	for c in box.get_children():
		c.queue_free()
	box.add_child(MenuStyle.make_eyebrow("CC BY 3.0"))
	box.add_child(MenuStyle.make_title(L.t("credits_title"), 40))
	box.add_child(MenuStyle.make_body(L.t("credits_note"), 12, MenuStyle.MUTED, true))
	box.add_child(MenuStyle.make_rule(780))

	box.add_child(MenuStyle.make_eyebrow(L.t("credits_icons")))
	box.add_child(MenuStyle.make_body(
		"Icons by game-icons.net (Lorc, Delapouite, Skoll, Sbed, Zeromancer) — CC BY 3.0", 13, MenuStyle.BODY, true))
	box.add_child(MenuStyle.make_body(
		"https://game-icons.net/about.html#license", 12, MenuStyle.GOLD_DIM))
	box.add_child(MenuStyle.make_body(L.t("credits_icons_detail"), 12, MenuStyle.MUTED, true))

	box.add_child(MenuStyle.make_rule(780))
	box.add_child(MenuStyle.make_eyebrow(L.t("credits_models")))
	box.add_child(MenuStyle.make_body(
		"Animated Base Character — Quaternius — CC BY 3.0 — https://poly.pizza/m/cwYvO5UauX", 13, MenuStyle.BODY, true))
	box.add_child(MenuStyle.make_body(
		"Animated Zombie — Quaternius — CC BY 3.0 — https://poly.pizza/m/jkrEvQZb8J", 13, MenuStyle.BODY, true))
	box.add_child(MenuStyle.make_body(
		"Wolf — Quaternius — CC BY 3.0 — https://poly.pizza/m/P1gU3Qkr9r", 13, MenuStyle.BODY, true))
	box.add_child(MenuStyle.make_body(
		"Giant — Quaternius — CC BY 3.0 — https://poly.pizza/m/BldaiPtyJa", 13, MenuStyle.BODY, true))

	box.add_child(MenuStyle.make_rule(780))
	# 设定文本的 CC BY-SA 署名：商业发行的硬性要求（见 NOTICE.md / ATTRIBUTION.md）
	box.add_child(MenuStyle.make_eyebrow("SETTING TEXT · The Backrooms Wiki"))
	box.add_child(MenuStyle.make_body(L.t("credits_wiki"), 12, MenuStyle.MUTED, true))
	box.add_child(MenuStyle.make_body(
		"https://backrooms-wiki.wikidot.com/ — CC BY-SA 3.0 — https://creativecommons.org/licenses/by-sa/3.0/", 12, MenuStyle.GOLD_DIM, true))

	box.add_child(MenuStyle.make_rule(780))
	box.add_child(MenuStyle.make_eyebrow("PRIVACY"))
	box.add_child(MenuStyle.make_body(L.t("credits_privacy"), 12, MenuStyle.MUTED, true))

	box.add_child(MenuStyle.make_rule(780))
	box.add_child(MenuStyle.make_body(L.t("credits_cc0"), 12, MenuStyle.MUTED, true))
	box.add_child(_btn(L.t("back"), _close_credits, 240, "arrow_left"))

func _close_credits() -> void:
	credits_panel.visible = false
	show_main_menu()

# ---------------- 通用开关 ----------------

func hide_all() -> void:
	# 设置页是独立的 CanvasLayer，不在这个节点树里，必须显式收掉；
	# 否则进游戏后它还压在最上面，鼠标和键盘全被它吃掉。
	get_tree().call_group("ui_settings", "dismiss")
	main_panel.visible = false
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false
	if credits_panel != null and is_instance_valid(credits_panel):
		credits_panel.visible = false
	dim.visible = false
	if vhs != null and is_instance_valid(vhs):
		vhs.visible = false
	if menu_overlay != null and is_instance_valid(menu_overlay):
		menu_overlay.visible = false

func show_dim(v: bool) -> void:
	dim.visible = v
