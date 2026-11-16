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
	_add_card(pause_panel, 366.0, 252.0, "Card")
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
	Icons.apply_button_icon(b, "cross", 16, MenuStyle.GOLD_DIM)
	b.pressed.connect(func(): get_tree().call_group("game", "resume"))
	pause_panel.add_child(b)
	# 注意：Control.position 是相对父节点左上角的绝对坐标，设了锚点也会被反算，
	# 所以这里用 anchors + offsets 定位（锚在屏幕中心，再往右上偏）。
	b.set_anchors_preset(Control.PRESET_CENTER)
	b.offset_left = 298
	b.offset_top = -206
	b.offset_right = 328
	b.offset_bottom = -176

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

	# ---------- 背景：一条真的一定点透视走廊（3D，跑在 SubViewport 里）----------
	# 鼠标一动相机就横移/俯仰：近处墙面位移大、远处几乎不动，纵深感来自透视本身；
	# 灯是真的 OmniLight，所以"光和影跟着动"也是真的，没有叠动画。
	# 冷启动优化：延后一帧再建。菜单文字先画出来，走廊在下一帧补上——
	# 肉眼是"先见菜单再亮背景"，可操作性提前了一帧的构建时间（~几十 ms）。
	if backdrop == null or not is_instance_valid(backdrop):
		_make_backdrop.call_deferred()

	var ml := clampf(float(get_viewport().get_visible_rect().size.x) * 0.058, 40.0, 130.0)
	# 宽度不能写死。1028x738 这种窄窗口下（ml≈59.6）：
	#   · 底栏 left 的右边缘 = ml + 780 = 839.6
	#   · 遥测栏 tel 的左边缘 = W - ml - 300 = 668.4
	# 两栏横向叠了 171px，而 KeyHint 是 VBox 的子节点、rect 铺满整列 780 宽，
	# 它的 bounding box（y 644..676）就会和右下 EyeHint（y 661..676, x 668 起）
	# 相交 —— 探针报的那 1 对文本重叠就是它。
	# 同理标题盒 ml + 660 = 719.6 会顶到右上版本号的 608。
	# 所以两处宽度都按"给邻居留一条 gutter"反算，1280 以上仍是原来的 660 / 780。
	var vw := float(get_viewport().get_visible_rect().size.x)
	var vh := float(get_viewport().get_visible_rect().size.y)
	var title_w := maxf(240.0, minf(660.0, vw - ml - 440.0))   # 版本号 420 宽 + 20 的缝
	var left_w := maxf(360.0, minf(780.0, vw - ml * 2.0 - 324.0))  # 遥测栏 300 宽 + 24 的缝

	# ---------- 冷色压光 ----------
	# 走廊本身是暖黄墙纸，菜单文字压上去会发灰。先盖一层低饱和冷色，
	# 把背景压到"监视器里的旧录像"那个色温，再让档案卡浮在上面。
	var shade := ColorRect.new()
	shade.name = "CoolShade"
	shade.color = Color(0.030, 0.050, 0.055, 0.46)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_panel.add_child(shade)

	# ---------- 左上：标题 ----------
	var title_box := VBoxContainer.new()
	title_box.name = "TitleBox"
	title_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	title_box.offset_left = ml
	title_box.offset_right = ml + title_w
	title_box.offset_top = 40.0
	title_box.offset_bottom = 330.0
	title_box.add_theme_constant_override("separation", 6)
	main_panel.add_child(title_box)
	var eyebrow := MenuStyle.make_eyebrow("NOCLIP PROTOCOL")
	eyebrow.name = "Eyebrow"
	title_box.add_child(eyebrow)
	var title_base := 152
	var big := MenuStyle.make_big_title(L.t("game_title"), title_base)
	# BigTitle 的最小宽度是按字号现量的：vw<1280 时它会超过 title_w，
	# 把 title_box 顶到右上版本号底下（探针实测 Eyebrow×Version 重叠 71.6x16 px）。
	# 这里按“版本号左缘 - 8px 缝”反算可用宽度，超了就逐步降字号重建；
	# 宽窗口（vw>=1280）可用宽度更大，循环不触发，观感不变。
	var title_avail := (vw - 420.0) - ml - 8.0
	while big.custom_minimum_size.x > title_avail and title_base > 88:
		title_base -= 8
		big.free()
		big = MenuStyle.make_big_title(L.t("game_title"), title_base)
	big.name = "BigTitle"
	title_box.add_child(big)
	# 副标题用接近纸白的中性色：暗金压在黄墙上对比太低，几乎看不见。
	var sub := MenuStyle.make_body(L.t("game_sub"), 15, Color(0.74, 0.80, 0.76))
	sub.name = "SubTitle"
	title_box.add_child(sub)
	# 标题卡按标题实际宽度撑开：字号会随窗口缩放，卡不能写死
	var title_card_w := maxf(big.custom_minimum_size.x, 380.0) + 54.0
	_menu_card("TitleCard", ml - 26.0, ml + title_card_w, 22.0, 358.0, title_box)

	# ---------- 左下：主操作 ----------
	var left := VBoxContainer.new()
	left.name = "BottomLeft"
	left.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	left.offset_left = ml
	# 宽度见上面的 left_w：窄窗口下收到遥测栏左边，保证 KeyHint 的 rect
	# 永远够不到 Telemetry 那一列（PrimaryRow 至少要 190+160+150+20=520，
	# 1028 宽时可用 584.8，仍然放得下）。
	left.offset_right = ml + left_w
	left.offset_top = -248.0
	left.offset_bottom = -62.0
	left.alignment = BoxContainer.ALIGNMENT_END
	left.add_theme_constant_override("separation", 10)
	main_panel.add_child(left)

	var primary := HBoxContainer.new()
	primary.name = "PrimaryRow"
	primary.add_theme_constant_override("separation", 10)
	left.add_child(primary)
	var b1 := _btn(L.t("menu_single"), _show_new_game, 190)
	b1.name = "SingleBtn"
	b1.custom_minimum_size = Vector2(190, 54)
	MenuStyle.apply_button(b1, true)
	primary.add_child(b1)
	# 继续游戏：直接接着最近那一局。多存档的选择在"单人游戏"里。
	var latest := Saves.latest_save()
	if latest != "":
		var cb := _btn(L.t("menu_continue"), func():
			get_tree().call_group("game", "continue_save", latest), 160)
		cb.name = "ContinueBtn"
		cb.custom_minimum_size = Vector2(160, 54)
		MenuStyle.apply_button(cb)
		primary.add_child(cb)
	var b2 := _btn(L.t("menu_multi"), _show_multiplayer, 150)
	b2.name = "MultiBtn"
	b2.custom_minimum_size = Vector2(150, 54)
	MenuStyle.apply_button(b2)
	primary.add_child(b2)

	var second := HBoxContainer.new()
	second.name = "SecondaryRow"
	second.add_theme_constant_override("separation", 10)
	left.add_child(second)
	var b3 := _btn(L.t("menu_settings"), func(): _show_settings_from("menu"), 110)
	b3.name = "SettingsBtn"
	b3.custom_minimum_size = Vector2(110, 34)
	MenuStyle.apply_button(b3)
	Icons.apply_button_icon(b3, "gear", 14)
	second.add_child(b3)
	# 鸣谢：CC-BY 素材必须在游戏内可见署名
	var bc := _btn(L.t("menu_credits"), _show_credits, 110, "information")
	bc.name = "CreditsBtn"
	bc.custom_minimum_size = Vector2(110, 34)
	MenuStyle.apply_button(bc)
	second.add_child(bc)
	var b4 := _btn(L.t("menu_quit"), func(): get_tree().quit(), 100)
	b4.name = "QuitBtn"
	b4.custom_minimum_size = Vector2(100, 34)
	MenuStyle.apply_button(b4)
	second.add_child(b4)

	var hint_text := "WASD %s · SHIFT %s · SPACE %s\nT %s · E %s · TAB %s" % [
		L.t("key_move"), L.t("key_sprint"), L.t("key_jump"),
		L.t("key_torch"), L.t("key_interact"), L.t("key_inventory")]
	var hint := MenuStyle.make_body(hint_text, 11, Color(0.54, 0.61, 0.57))
	hint.name = "KeyHint"
	left.add_child(hint)
	# 操作区单独一张卡：按钮、按键说明贴在同一块底板上，和标题区分开
	_menu_card("ActionsCard", ml - 26.0, ml + 596.0, vh - 300.0, vh - 26.0, left)

	# ---------- 右下：读数（网页原型那种细条比例尺）----------
	var tel := VBoxContainer.new()
	tel.name = "Telemetry"
	tel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tel.offset_left = -ml - 300.0
	tel.offset_right = -ml
	tel.offset_top = -248.0
	tel.offset_bottom = -62.0
	tel.alignment = BoxContainer.ALIGNMENT_END
	tel.add_theme_constant_override("separation", 11)
	main_panel.add_child(tel)
	var tel_rule := ColorRect.new()
	tel_rule.color = Color(0.30, 0.37, 0.34, 0.55)
	tel_rule.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tel_rule.offset_left = -ml - 314.0
	tel_rule.offset_right = -ml - 313.0
	tel_rule.offset_top = -246.0
	tel_rule.offset_bottom = -70.0
	main_panel.add_child(tel_rule)
	tel.add_child(MenuStyle.make_stat_bar("hum", "60.0 Hz", 0.62))
	tel.add_child(MenuStyle.make_stat_bar("soft walls", "6", 0.75))
	tel.add_child(MenuStyle.make_stat_bar("lamps lit", "7/9", 0.78))
	tel.add_child(MenuStyle.make_stat_bar("depth", "L0 — L3", 0.45))
	var eye := MenuStyle.make_body(L.t("menu_eye_hint"), 10, Color(0.47, 0.54, 0.50))
	eye.name = "EyeHint"
	tel.add_child(eye)

	# ---------- 底部：层级跑马灯 ----------
	var strip_names: Array = []
	for lid in ["L0", "L1", "L2", "L3", "L4", "L5", "L6"]:
		var d: Dictionary = Levels.get_def(lid) if Levels != null else {}
		if d.is_empty():
			continue
		strip_names.append("LEVEL %s  %s" % [str(d.get("num", "")), str(d.get("title_zh" if L.current == "zh" else "title_en", lid))])
	if not strip_names.is_empty():
		var mq := MenuStyle.make_marquee(strip_names)
		mq.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		mq.offset_left = 150.0
		mq.offset_right = -150.0
		mq.offset_top = -30.0
		mq.offset_bottom = -8.0
		main_panel.add_child(mq)
		var mq_rule := ColorRect.new()
		mq_rule.color = Color(0.26, 0.32, 0.29, 0.55)
		mq_rule.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		mq_rule.offset_left = 150.0
		mq_rule.offset_right = -150.0
		mq_rule.offset_top = -31.0
		mq_rule.offset_bottom = -30.0
		main_panel.add_child(mq_rule)
		MenuStyle.start_marquee(mq)

	# ---------- 右上：版本号 ----------
	var ver := MenuStyle.make_eyebrow("WIKIDOT ENGLISH CANON  ·  GODOT 4")
	ver.name = "Version"
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	ver.offset_left = -420.0
	ver.offset_top = 40.0
	ver.offset_right = -ml
	ver.offset_bottom = 60.0
	main_panel.add_child(ver)

	main_panel.visible = true
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false
	if credits_panel != null and is_instance_valid(credits_panel):
		credits_panel.visible = false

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
	_add_card(pause_panel, 366.0, 252.0, "Card")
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
	box.add_child(eyebrow)

	# --- 大标题：暖金大号（参考图的 BACKROOMS）---
	var t := MenuStyle.make_big_title(L.t("game_title"), 96)
	t.name = "Title"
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
		[["T", "key_torch"], ["TAB", "key_inventory"], [L.t("menu_key_hotbar"), "key_hotbar"]],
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
	var b1 := _btn(L.t("pause_resume"), func(): get_tree().call_group("game", "resume"), 150)
	b1.name = "ResumeBtn"
	MenuStyle.apply_button(b1, true)
	Icons.apply_button_icon(b1, "checkmark", 16)
	btns.add_child(b1)
	var b2 := _btn(L.t("menu_settings"), func(): _show_settings_from("pause"), 110)
	b2.name = "SettingsBtn"
	MenuStyle.apply_button(b2)
	Icons.apply_button_icon(b2, "gear", 16)
	btns.add_child(b2)
	var b3 := _btn(L.t("mp_open_lan"), _show_open_lan, 110)
	b3.name = "LanBtn"
	MenuStyle.apply_button(b3)
	btns.add_child(b3)
	var b4 := _btn(L.t("pause_save_quit"), func(): get_tree().call_group("game", "quit_to_menu", true), 200)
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
		[["T", "key_torch"], ["TAB", "key_inventory"], [L.t("menu_key_hotbar"), "key_hotbar"]],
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
