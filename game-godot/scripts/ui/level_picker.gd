extends CanvasLayer
## 探测者模式的层级跳跃面板。
##
## 只有 Game.is_spectator() 才开得起来。普通模式下去哪一层是"走"出来的：
## 给一张传送列表等于把整张地图的探索全砍掉。探测者模式本来就是看地图用的，
## 要的是"这一层长什么样"，不是"我怎么活着走到"。
##
## 列表直接读 Levels.all_ids()，隐藏层不列（include_hidden 默认 false），
## 所以层表加新层不用改这里。

const MenuStyle := preload("res://scripts/ui/menu_style.gd")

const PANEL_W := 720.0
const PANEL_H := 600.0
const ROW_H := 38.0

var panel: Control
var list_box: VBoxContainer
var title_lbl: Label
var cur_lbl: Label

func _ready() -> void:
	layer = 22
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()

func is_open() -> bool:
	return visible

func open() -> void:
	_rebuild()
	visible = true
	Audio.play_ui("open")
	# 打开就把焦点交给列表，方向键能直接走
	if list_box.get_child_count() > 0:
		(list_box.get_child(0) as Control).grab_focus()

func close() -> void:
	visible = false
	Audio.play_ui("close")

func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0.008, 0.012, 0.011, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(bg)

	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var card := PanelContainer.new()
	card.name = "Card"
	card.custom_minimum_size = Vector2(PANEL_W, PANEL_H)
	card.add_theme_stylebox_override("panel", MenuStyle._btn_box(MenuStyle.INK_SOFT, MenuStyle.LINE, 1))
	center.add_child(card)

	var pad := MarginContainer.new()
	pad.name = "Pad"
	pad.add_theme_constant_override("margin_left", 26)
	pad.add_theme_constant_override("margin_right", 26)
	pad.add_theme_constant_override("margin_top", 20)
	pad.add_theme_constant_override("margin_bottom", 20)
	card.add_child(pad)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 8)
	pad.add_child(box)

	var eyebrow := MenuStyle.make_eyebrow("SPECTATOR  ·  " + L.t("lp_eyebrow"))
	eyebrow.name = "Eyebrow"
	box.add_child(eyebrow)

	title_lbl = MenuStyle.make_body(L.t("lp_title"), 26)
	title_lbl.name = "Title"
	box.add_child(title_lbl)

	cur_lbl = MenuStyle.make_body("", 12)
	cur_lbl.name = "Current"
	cur_lbl.add_theme_color_override("font_color", MenuStyle.MUTED)
	box.add_child(cur_lbl)

	var line := ColorRect.new()
	line.name = "Rule"
	line.color = MenuStyle.LINE_FAINT
	line.custom_minimum_size = Vector2(0, 1)
	box.add_child(line)

	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	list_box = VBoxContainer.new()
	list_box.name = "List"
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 2)
	scroll.add_child(list_box)

	var foot := HBoxContainer.new()
	foot.name = "Foot"
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 10)
	box.add_child(foot)

	var close_btn := Button.new()
	close_btn.name = "CloseBtn"
	close_btn.text = L.t("lp_close")
	close_btn.custom_minimum_size = Vector2(120, 34)
	MenuStyle.apply_button(close_btn)
	close_btn.pressed.connect(func(): get_tree().call_group("game", "close_level_picker"))
	foot.add_child(close_btn)

func _rebuild() -> void:
	for c in list_box.get_children():
		c.queue_free()
	cur_lbl.text = L.t("lp_current") % [Game.level_id, Levels.title_of(Game.level_id)]
	var ids: Array = Levels.all_ids()
	for raw in ids:
		var id := str(raw)
		list_box.add_child(_row(id))

func _row(id: String) -> Button:
	var d: Dictionary = Levels.get_def(id)
	var tag := L.t("lp_class") % Levels.class_short(id)
	var b := Button.new()
	b.name = "Row_" + id
	b.custom_minimum_size = Vector2(0, ROW_H)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = "  %-8s %s      %s" % [id, Levels.title_of(id), tag]
	MenuStyle.apply_button(b)
	if id == Game.level_id:
		# 当前所在的层：亮一档，点了也不跳
		b.add_theme_color_override("font_color", MenuStyle.SIGNAL)
		b.tooltip_text = L.t("lp_here")
		b.pressed.connect(func(): Audio.play_ui("click"))
	else:
		b.pressed.connect(func(): _go(id))
	return b

func _go(id: String) -> void:
	Audio.play_ui("click")
	get_tree().call_group("game", "travel_from_picker", id)
