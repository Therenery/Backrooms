extends CanvasLayer
## 主菜单 / 暂停菜单 / 死亡界面。通过 call_group("game", ...) 通知 main。

## 菜单视觉风格（参考「参考/」里的网页设计截图）
const MenuStyle := preload("res://scripts/ui/menu_style.gd")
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
var menu_overlay: CanvasLayer

func _ready() -> void:
	add_to_group("ui")
	layer = 100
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
	_build_death()
	_build_credits()
	Audio.hook_buttons(self)
	if menu_overlay == null or not is_instance_valid(menu_overlay):
		var overlay_script := load("res://scripts/ui/menu_overlay.gd")
		if overlay_script != null:
			menu_overlay = overlay_script.new()
			add_child(menu_overlay)
	show_main_menu()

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
		)
		root.add_child(main_panel)
	if sub_panel == null or not is_instance_valid(sub_panel):
		sub_panel = Control.new()
		sub_panel.name = "SubPanel"
		sub_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		sub_panel.visible = false
		root.add_child(sub_panel)

func show_main_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if menu_overlay != null and is_instance_valid(menu_overlay):
		menu_overlay.visible = true
	_clear(main_panel)

	# 参考图一：暖黄旧纸底 + 极细经纬网格，整体像一份"设施档案"
	var backdrop := MenuStyle.make_grid_backdrop()
	main_panel.add_child(backdrop)

	# 左下角：遥测面板（参考图的 OS / NODE WALLS / CAMERAS / DEPTH）
	var stats := VBoxContainer.new()
	stats.name = "Stats"
	stats.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	stats.position = Vector2(34, -232)
	stats.add_theme_constant_override("separation", 4)
	stats.add_child(MenuStyle.make_stat_row("os", "backrooms-4.6"))
	stats.add_child(MenuStyle.make_stat_row("node", "wikidot/level-5"))
	stats.add_child(MenuStyle.make_stat_row("cams", "255"))
	stats.add_child(MenuStyle.make_stat_row("depth", "L0—L3"))
	stats.add_child(MenuStyle.make_rule(170))
	main_panel.add_child(stats)

	# 标题块（参考原型：左侧 2px 竖线 + NOCLIP PROTOCOL + BACKROOMS 巨大展示标题）
	var title_box := HBoxContainer.new()
	title_box.name = "TitleBox"
	title_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	title_box.position = Vector2(56, -190)
	title_box.add_theme_constant_override("separation", 16)

	var vline := MenuStyle.make_title_decor_line()
	title_box.add_child(vline)

	var text_box := VBoxContainer.new()
	text_box.name = "TextBox"
	text_box.add_theme_constant_override("separation", 2)
	title_box.add_child(text_box)

	var eyebrow := MenuStyle.make_eyebrow("NOCLIP PROTOCOL")
	eyebrow.name = "Eyebrow"
	text_box.add_child(eyebrow)
	var big := MenuStyle.make_big_title(L.t("game_title"), 176)
	big.name = "BigTitle"
	text_box.add_child(big)
	var sub := MenuStyle.make_body(L.t("game_sub"), 14, MenuStyle.GOLD_DIM)
	sub.name = "SubTitle"
	text_box.add_child(sub)
	main_panel.add_child(title_box)

	# 按钮排（参考图里的"切入"主按钮 + 次级按钮）
	var btns := HBoxContainer.new()
	btns.name = "MainButtons"
	btns.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	btns.position = Vector2(56, 40)
	btns.add_theme_constant_override("separation", 12)
	main_panel.add_child(btns)

	# 继续（存档列表）
	var saves := Saves.list_saves()
	if not saves.is_empty():
		var cont := OptionButton.new()
		cont.name = "SaveList"
		for s in saves:
			cont.add_item(s)
		cont.custom_minimum_size = Vector2(190, 38)
		MenuStyle.apply_button(cont)
		btns.add_child(cont)
		var cb := _btn(L.t("menu_continue"), func():
			get_tree().call_group("game", "continue_save", cont.get_item_text(cont.selected)), 150)
		cb.name = "ContinueBtn"
		MenuStyle.apply_button(cb, true)
		btns.add_child(cb)
	var b1 := _btn(L.t("menu_single"), _show_new_game, 150)
	b1.name = "SingleBtn"
	MenuStyle.apply_button(b1, true)
	btns.add_child(b1)
	var b2 := _btn(L.t("menu_multi"), _show_multiplayer, 130)
	b2.name = "MultiBtn"
	MenuStyle.apply_button(b2)
	btns.add_child(b2)
	var b3 := _btn(L.t("menu_settings"), func(): _show_settings_from("menu"), 110)
	b3.name = "SettingsBtn"
	MenuStyle.apply_button(b3)
	Icons.apply_button_icon(b3, "gear", 16)
	btns.add_child(b3)
	# 鸣谢：CC-BY 素材必须在游戏内可见署名
	var bc := _btn(L.t("menu_credits"), _show_credits, 110, "information")
	bc.name = "CreditsBtn"
	MenuStyle.apply_button(bc)
	btns.add_child(bc)
	var b4 := _btn(L.t("menu_quit"), func(): get_tree().quit(), 100)
	b4.name = "QuitBtn"
	MenuStyle.apply_button(b4)
	btns.add_child(b4)

	# 底部层级导航条（参考图一的 "LEVEL 0 黄色的房间 LEVEL 1 可居区 …"）
	var strip_names: Array = []
	for lid in ["L0", "L1", "L2", "L3", "L4", "L5", "L6"]:
		var d: Dictionary = Levels.get_def(lid) if Levels != null else {}
		if d.is_empty():
			continue
		strip_names.append("%s  %s" % ["LEVEL " + str(d.get("num", "")), str(d.get("title_zh", lid))])
	if not strip_names.is_empty():
		var strip := MenuStyle.make_level_strip(strip_names, 0)
		strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		strip.position = Vector2(34, -40)
		main_panel.add_child(strip)

	# 右下角版本号：用右对齐 + 右侧留白，避免文字超出屏幕被裁
	var ver := MenuStyle.make_eyebrow("WIKIDOT ENGLISH CANON  ·  GODOT 4")
	ver.name = "Version"
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -380.0
	ver.offset_top = -52.0
	ver.offset_right = -34.0
	ver.offset_bottom = -34.0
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
	my_addr.text = L.t("mp_my_addrs") + "
" + _fmt_local(int(port_edit.text))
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
	return e

func _sec(t: String) -> Label:
	var l := Label.new()
	l.text = "— " + t + " —"
	l.add_theme_font_size_override("font_size", 14)
	return l

func _small(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.add_theme_font_size_override("font_size", 12)
	l.modulate = Color(0.75, 0.75, 0.75)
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

func show_pause(v: bool) -> void:
	if pause_panel:
		pause_panel.visible = v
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
	bg.color = Color(0.05, 0, 0, 0.88)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_panel.add_child(bg)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-150, -80)
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 12)
	death_panel.add_child(box)
	death_panel.set_meta("box", box)

func show_death(cause: String) -> void:
	Audio.play_ui("error")
	var box: VBoxContainer = death_panel.get_meta("box")
	for c in box.get_children():
		c.queue_free()
	var t: Control = MenuStyle.make_big_title(L.t("you_died"), 72, false)
	t.name = "Title"
	t.modulate = Color(0.9, 0.2, 0.2)
	box.add_child(t)
	if cause != "":
		box.add_child(_title(cause, 14))
	box.add_child(_btn(L.t("respawn"), func():
		death_panel.visible = false
		get_tree().call_group("game", "respawn")))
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
	main_panel.visible = false
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false
	credits_panel.visible = true
	var box := credits_panel.get_node("Scroll/Box") as VBoxContainer
	for c in box.get_children():
		c.queue_free()
	box.add_child(MenuStyle.make_eyebrow("CC BY 3.0"))
	box.add_child(MenuStyle.make_title(L.t("credits_title"), 40))
	box.add_child(MenuStyle.make_body(L.t("credits_note"), 12, MenuStyle.MUTED))
	box.add_child(MenuStyle.make_rule(780))

	box.add_child(MenuStyle.make_eyebrow(L.t("credits_icons")))
	box.add_child(MenuStyle.make_body(
		"Icons by game-icons.net (Lorc, Delapouite, Skoll, Sbed, Zeromancer) — CC BY 3.0", 13))
	box.add_child(MenuStyle.make_body(
		"https://game-icons.net/about.html#license", 12, MenuStyle.GOLD_DIM))
	box.add_child(MenuStyle.make_body(L.t("credits_icons_detail"), 12, MenuStyle.MUTED))

	box.add_child(MenuStyle.make_rule(780))
	box.add_child(MenuStyle.make_eyebrow(L.t("credits_models")))
	box.add_child(MenuStyle.make_body(
		"Animated Base Character — Quaternius — CC BY 3.0 — https://poly.pizza/m/cwYvO5UauX", 13))
	box.add_child(MenuStyle.make_body(
		"Animated Zombie — Quaternius — CC BY 3.0 — https://poly.pizza/m/jkrEvQZb8J", 13))
	box.add_child(MenuStyle.make_body(
		"Wolf — Quaternius — CC BY 3.0 — https://poly.pizza/m/P1gU3Qkr9r", 13))
	box.add_child(MenuStyle.make_body(
		"Giant — Quaternius — CC BY 3.0 — https://poly.pizza/m/BldaiPtyJa", 13))

	box.add_child(MenuStyle.make_rule(780))
	box.add_child(MenuStyle.make_body(L.t("credits_cc0"), 12, MenuStyle.MUTED))
	box.add_child(_btn(L.t("back"), _close_credits, 240, "arrow_left"))

func _close_credits() -> void:
	credits_panel.visible = false
	show_main_menu()

# ---------------- 通用开关 ----------------

func hide_all() -> void:
	main_panel.visible = false
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false
	if credits_panel != null and is_instance_valid(credits_panel):
		credits_panel.visible = false
	dim.visible = false
	if menu_overlay != null and is_instance_valid(menu_overlay):
		menu_overlay.visible = false

func show_dim(v: bool) -> void:
	dim.visible = v
