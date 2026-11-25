extends RefCounted
class_name W95Kit
## Win95 控件工厂：窗口、标题栏、分组框、标签页、下拉框、滑条、勾选框。
##
## 参考图里这套界面的特征是**四色斜角**（左上白、右下深灰、1px 黑外框），
## StyleBoxFlat 只能给一种 border_color，所以窗口和按钮的斜角都靠叠加边距模拟：
## 外 1px 黑 → 内 1px 白（左上）/ 深灰（右下）→ 面板色。
## 所有控件都显式给字体和字号，避免继承到旧的暗色主题。

const MenuStyle := preload("res://scripts/ui/menu_style.gd")

## 四套配色。控件结构不变，只换调色板与强调色。
## BLACK 是"前景色"（文字/描边），深色主题下它是浅灰而不是纯黑。
## WHITE 是"凹陷底色/左上高光"，MID_LIGHT/MID_DARK 是两道斜角边。
const THEMES := {
	"win95": {
		"name_zh": "Windows 95", "name_en": "Windows 95",
		"face": Color(0.753, 0.753, 0.753),
		"white": Color(1.0, 1.0, 1.0),
		"mid_light": Color(0.871, 0.871, 0.871),
		"mid_dark": Color(0.502, 0.502, 0.502),
		"black": Color(0.0, 0.0, 0.0),
		"title_bg": Color(0.0, 0.0, 0.502),
		"sel_bg": Color(0.0, 0.0, 0.502),
		"title_fg": Color(1.0, 1.0, 1.0),
	},
	"slate": {
		"name_zh": "深色钢板", "name_en": "Slate",
		"face": Color(0.227, 0.247, 0.267),
		"white": Color(0.310, 0.337, 0.365),
		"mid_light": Color(0.322, 0.349, 0.376),
		"mid_dark": Color(0.420, 0.450, 0.480),
		"black": Color(0.902, 0.914, 0.925),
		"title_bg": Color(0.122, 0.227, 0.373),
		"sel_bg": Color(0.180, 0.353, 0.541),
		"title_fg": Color(0.949, 0.961, 0.973),
	},
	"amber": {
		"name_zh": "琥珀显像管", "name_en": "Amber CRT",
		"face": Color(0.039, 0.031, 0.0),
		"white": Color(0.110, 0.086, 0.0),
		"mid_light": Color(0.180, 0.141, 0.0),
		"mid_dark": Color(0.450, 0.320, 0.0),
		"black": Color(1.0, 0.690, 0.0),
		"title_bg": Color(0.290, 0.200, 0.0),
		"sel_bg": Color(0.420, 0.290, 0.0),
		"title_fg": Color(1.0, 0.847, 0.353),
	},
	"green": {
		"name_zh": "绿磷光", "name_en": "Green Phosphor",
		"face": Color(0.008, 0.039, 0.008),
		"white": Color(0.039, 0.110, 0.039),
		"mid_light": Color(0.078, 0.188, 0.078),
		"mid_dark": Color(0.150, 0.400, 0.150),
		"black": Color(0.200, 1.0, 0.400),
		"title_bg": Color(0.059, 0.165, 0.059),
		"sel_bg": Color(0.118, 0.353, 0.118),
		"title_fg": Color(0.600, 1.0, 0.700),
	},
}

static var _theme_key := "win95"

static var FACE := Color(0.753, 0.753, 0.753)
static var WHITE := Color(1.0, 1.0, 1.0)
static var MID_LIGHT := Color(0.871, 0.871, 0.871)
static var MID_DARK := Color(0.502, 0.502, 0.502)
static var BLACK := Color(0.0, 0.0, 0.0)
static var TITLE_BG := Color(0.0, 0.0, 0.502)
static var SEL_BG := Color(0.0, 0.0, 0.502)
static var TITLE_FG := Color(1.0, 1.0, 1.0)

static var _grabber: ImageTexture = null
static var _arrow: ImageTexture = null

## 把调色板换成指定主题。设置里选了新主题要重启才生效：
## 已经建好的控件颜色是逐节点 override 上去的，运行中换色要整棵 UI 重建。
static func apply_theme(key: String) -> void:
	if not THEMES.has(key):
		key = "win95"
	if key == _theme_key:
		return
	_theme_key = key
	var t: Dictionary = THEMES[key]
	FACE = t["face"]
	WHITE = t["white"]
	MID_LIGHT = t["mid_light"]
	MID_DARK = t["mid_dark"]
	BLACK = t["black"]
	TITLE_BG = t["title_bg"]
	SEL_BG = t["sel_bg"]
	TITLE_FG = t["title_fg"]
	# 勾选框、滑条把手、下拉箭头是按旧配色画的贴图，换主题要重画
	_grabber = null
	_arrow = null
	# 主菜单那扇 Win95 窗口在 MenuStyle 里，配色从这边推过去
	MenuStyle.set_w95_palette(FACE, WHITE, MID_LIGHT, MID_DARK, BLACK, TITLE_BG, SEL_BG, TITLE_FG)

static func theme_key() -> String:
	return _theme_key

## ---------------- 基础 ----------------


## 颜色默认值传 Color(-1,-1,-1) 表示"用当前主题的前景色"：
## static var 不能出现在默认参数里（GDScript 要求默认值是常量）。
const _AUTO := Color(-1, -1, -1)


static func label(text: String, px := 12, col := _AUTO) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", BLACK if col == _AUTO else col)
	var f := MenuStyle.display_font(400)
	if f != null:
		l.add_theme_font_override("font", f)
	return l


## 凸起（raised）盒：外 1px 黑，内圈左上白 / 右下深灰。
static func raised(bg := _AUTO) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = FACE if bg == _AUTO else bg
	sb.set_border_width_all(1)
	sb.border_color = BLACK
	sb.anti_aliasing = false
	return sb


## 凹陷（sunken）盒：白底，外 1px 黑，内圈左上深灰 / 右下白。
## Godot 的 StyleBoxFlat 画不了双色内圈，这里用 2px 单色近似：
## 外黑 + 内深灰，视觉上已经能读成"凹进去"。
static func sunken(bg := _AUTO) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = WHITE if bg == _AUTO else bg
	sb.set_border_width_all(2)
	sb.border_color = BLACK
	sb.anti_aliasing = false
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	return sb


## ---------------- 窗口 ----------------


## 建一个 Win95 窗口，返回 {win, body}。body 是标题栏下方的空白容器，
## 调用方按绝对坐标往里摆东西（参考图本身就是固定像素布局）。
static func window(w: float, h: float, title: String, on_close := Callable()) -> Dictionary:
	var win := W95Panel.new()
	win.name = "Win"
	win.face = FACE
	win.hi = WHITE
	win.mid_light = MID_LIGHT
	win.mid_dark = MID_DARK
	win.line = BLACK
	win.custom_minimum_size = Vector2(w, h)
	win.size = Vector2(w, h)

	var bar := ColorRect.new()
	bar.name = "TitleBar"
	bar.color = TITLE_BG
	bar.position = Vector2(3, 3)
	bar.size = Vector2(w - 6, 20)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win.add_child(bar)

	var icon := TextureRect.new()
	icon.name = "WinIcon"
	icon.texture = _pc_icon_tex()
	icon.position = Vector2(6, 4)
	icon.size = Vector2(16, 16)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win.add_child(icon)

	var t := label(title, 12, TITLE_FG)
	t.name = "WinTitle"
	t.position = Vector2(27, 5)
	t.size = Vector2(w - 40, 16)
	win.add_child(t)

	if on_close.is_valid():
		var x := Button.new()
		x.name = "CloseBtn"
		x.text = ""
		# 像素叉：与主菜单、暂停菜单同一个 9px 图标，不吃字体字形。
		x.icon = MenuStyle.w95_cross_tex()
		x.expand_icon = false
		x.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		x.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		x.focus_mode = Control.FOCUS_NONE
		x.position = Vector2(w - 22, 5)
		x.size = Vector2(16, 16)
		x.add_theme_font_size_override("font_size", 12)
		x.add_theme_color_override("font_color", BLACK)
		x.add_theme_color_override("font_hover_color", BLACK)
		x.add_theme_color_override("font_pressed_color", BLACK)
		for st in ["normal", "hover", "pressed"]:
			x.add_theme_stylebox_override(st, raised())
		x.pressed.connect(on_close)
		win.add_child(x)

	var body := Control.new()
	body.name = "Body"
	body.position = Vector2(3, 24)
	body.size = Vector2(w - 6, h - 27)
	win.add_child(body)
	return {"win": win, "body": body}


## ---------------- 分组框 ----------------


## 蚀刻分组框：1px 深灰上左 + 1px 白下右，标题压在顶边上。
## 返回的 Group 有 body 子节点（相对 Group 左上角，y 从 14 开始）。
class Group extends Control:
	var title := ""
	var body: Control
	var face_col := Color(0.753, 0.753, 0.753)
	var ink_col := Color(0, 0, 0)
	var md_col := Color(0.502, 0.502, 0.502)
	var wh_col := Color(1, 1, 1)

	## 颜色从外面传进来：内部类读不到外部脚本的 static var（GDScript 作用域限制）。
	func _init(t: String, face: Color, ink: Color, md: Color, wh: Color) -> void:
		title = t
		face_col = face
		ink_col = ink
		md_col = md
		wh_col = wh
		mouse_filter = Control.MOUSE_FILTER_PASS
		var bg := ColorRect.new()
		bg.name = "TitleBg"
		bg.color = face_col
		bg.position = Vector2(7, -1)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
		var l := Label.new()
		l.name = "Title"
		l.text = t
		l.position = Vector2(9, -8)
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", ink_col)
		var f := MenuStyle.display_font(400)
		if f != null:
			l.add_theme_font_override("font", f)
		add_child(l)
		bg.size = Vector2(l.get_minimum_size().x + 4, 15)
		body = Control.new()
		body.name = "Body"
		body.position = Vector2(8, 14)
		add_child(body)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 8.0:
			return
		draw_rect(Rect2(0, 0, w, 1), md_col, true)
		draw_rect(Rect2(0, 0, 1, h), md_col, true)
		draw_rect(Rect2(0, h - 1, w, 1), wh_col, true)
		draw_rect(Rect2(w - 1, 0, 1, h), wh_col, true)


static func group(t: String, w: float, h: float) -> Group:
	var g := Group.new(t, FACE, BLACK, MID_DARK, WHITE)
	g.custom_minimum_size = Vector2(w, h)
	g.size = Vector2(w, h)
	return g


## ---------------- 标签页 ----------------


## Win95 标签条。返回的 Control 有 set_active(i) 和 tab_pressed 回调。
class Tabs extends Control:
	var titles: Array = []
	var active := 0
	var on_pick := Callable()
	var _btns: Array = []
	var face_col := Color(0.753, 0.753, 0.753)
	var ink_col := Color(0, 0, 0)

	func _init(list: Array, face: Color, ink: Color) -> void:
		titles = list
		face_col = face
		ink_col = ink
		# 先量出最宽的一个，所有标签统一宽度——中文/英文混排时
		# 按各自文字宽度排会参差不齐，看着像没对齐。
		var cell := 0.0
		var pf := MenuStyle.display_font(400)
		for i in range(list.size()):
			var tw := 0.0
			if pf != null:
				tw = pf.get_string_size(str(list[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			else:
				tw = str(list[i]).length() * 12.0
			cell = maxf(cell, tw + 20.0)
		var x := 0.0
		for i in range(list.size()):
			var b := Button.new()
			b.text = str(list[i])
			b.focus_mode = Control.FOCUS_NONE
			b.add_theme_font_size_override("font_size", 12)
			b.add_theme_color_override("font_color", ink_col)
			b.add_theme_color_override("font_hover_color", ink_col)
			b.add_theme_color_override("font_pressed_color", ink_col)
			var f := MenuStyle.display_font(400)
			if f != null:
				b.add_theme_font_override("font", f)
			b.position = Vector2(x, 0)
			b.size = Vector2(cell, 22)
			b.pressed.connect(func(): pick(i))
			add_child(b)
			_btns.append(b)
			x += cell + 2
		size = Vector2(x, 22)
		custom_minimum_size = Vector2(x, 22)
		_style()

	func pick(i: int) -> void:
		active = i
		_style()
		if on_pick.is_valid():
			on_pick.call(i)

	## 只改高亮，不触发回调（外部同步状态时用）
	func set_active(i: int) -> void:
		if active == i:
			return
		active = i
		_style()

	## 换语言后重设标签文字
	func set_titles(list: Array) -> void:
		for i in range(mini(list.size(), _btns.size())):
			(_btns[i] as Button).text = str(list[i])

	func _style() -> void:
		for i in range(_btns.size()):
			var b: Button = _btns[i]
			var on: bool = i == active
			for st in ["normal", "hover", "pressed", "focus"]:
				var sb := StyleBoxFlat.new()
				sb.bg_color = face_col
				sb.border_color = ink_col
				sb.border_width_left = 1
				sb.border_width_top = 1
				sb.border_width_right = 1
				sb.border_width_bottom = 0
				sb.content_margin_left = 8
				sb.content_margin_right = 8
				sb.content_margin_top = 4 if on else 5
				sb.content_margin_bottom = 2 if on else 3
				sb.anti_aliasing = false
				b.add_theme_stylebox_override(st, sb)
			b.add_theme_color_override("font_color", ink_col)


static func tabs(list: Array) -> Tabs:
	return Tabs.new(list, FACE, BLACK)


## ---------------- 控件 ----------------


static func button(text: String, w := 96, h := 26) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, h)
	b.size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, BLACK)
	var f := MenuStyle.display_font(400)
	if f != null:
		b.add_theme_font_override("font", f)
	b.add_theme_stylebox_override("normal", raised())
	b.add_theme_stylebox_override("hover", raised(MID_LIGHT))
	b.add_theme_stylebox_override("pressed", raised(MID_DARK))
	b.add_theme_stylebox_override("focus", raised())
	return b


## 下拉框：白底凹框 + 右侧凸起箭头块。
static func option(items: Array, selected := 0) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.add_theme_font_size_override("font_size", 12)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		o.add_theme_color_override(c, BLACK)
	var f := MenuStyle.display_font(400)
	if f != null:
		o.add_theme_font_override("font", f)
	o.add_theme_stylebox_override("normal", sunken())
	o.add_theme_stylebox_override("hover", sunken())
	o.add_theme_stylebox_override("pressed", sunken())
	o.add_theme_stylebox_override("focus", sunken())
	o.add_theme_icon_override("arrow", _arrow_tex())
	for i in range(items.size()):
		o.add_item(str(items[i]))
	o.selected = clampi(selected, 0, maxi(items.size() - 1, 0))
	return o


## 勾选框：12px 凹方块 + 勾选时中间一个 ×。
static func check(text: String, on := false) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_NONE
	c.add_theme_font_size_override("font_size", 12)
	for col in ["font_color", "font_hover_color", "font_pressed_color"]:
		c.add_theme_color_override(col, BLACK)
	var f := MenuStyle.display_font(400)
	if f != null:
		c.add_theme_font_override("font", f)
	c.add_theme_constant_override("h_separation", 8)
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = 22
	c.add_theme_stylebox_override("normal", empty)
	c.add_theme_stylebox_override("hover", empty)
	c.add_theme_stylebox_override("pressed", empty)
	c.add_theme_stylebox_override("focus", empty)
	c.add_theme_icon_override("checked", _check_tex(true))
	c.add_theme_icon_override("unchecked", _check_tex(false))
	return c


## 滑条：2px 凹槽 + 凸起方块把手。
static func slider(vmin: float, vmax: float, val: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = vmin
	s.max_value = vmax
	s.step = 0.01
	s.value = val
	s.custom_minimum_size = Vector2(0, 20)
	s.focus_mode = Control.FOCUS_NONE
	var groove := StyleBoxFlat.new()
	groove.bg_color = FACE
	groove.set_border_width_all(1)
	groove.border_color = MID_DARK
	groove.content_margin_top = 1
	groove.content_margin_bottom = 1
	groove.anti_aliasing = false
	var empty := StyleBoxEmpty.new()
	empty.content_margin_top = 1
	empty.content_margin_bottom = 1
	s.add_theme_stylebox_override("slider", groove)
	s.add_theme_stylebox_override("grabber_area", empty)
	s.add_theme_stylebox_override("grabber_area_highlight", empty)
	s.add_theme_icon_override("grabber", _grabber_tex())
	s.add_theme_icon_override("grabber_highlight", _grabber_tex())
	return s


## ---------------- 生成的贴图 ----------------


static func _grabber_tex() -> ImageTexture:
	if _grabber != null:
		return _grabber
	var img := Image.create(11, 18, false, Image.FORMAT_RGBA8)
	img.fill(BLACK)
	for y in range(1, 17):
		for x in range(1, 10):
			var c := FACE
			if x == 1 or y == 1:
				c = WHITE
			elif x == 9 or y == 16:
				c = MID_DARK
			img.set_pixel(x, y, c)
	_grabber = ImageTexture.create_from_image(img)
	return _grabber


## 标题栏图标：16x16 的米色 CRT 小电脑，屏幕是深蓝。
static func _pc_icon_tex() -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var beige := Color(0.87, 0.85, 0.76)
	var dark := Color(0.18, 0.18, 0.18)
	var screen := Color(0.06, 0.10, 0.35)
	# 显示器外壳
	for y in range(1, 11):
		for x in range(1, 15):
			img.set_pixel(x, y, beige)
	for x in range(1, 15):
		img.set_pixel(x, 1, Color(1, 1, 1))
		img.set_pixel(x, 10, dark)
	for y in range(1, 11):
		img.set_pixel(1, y, Color(1, 1, 1))
		img.set_pixel(14, y, dark)
	# 屏幕
	for y in range(3, 9):
		for x in range(3, 13):
			img.set_pixel(x, y, screen)
	# 底座
	for x in range(6, 10):
		img.set_pixel(x, 11, beige)
		img.set_pixel(x, 12, beige)
	for x in range(4, 12):
		img.set_pixel(x, 13, beige)
		img.set_pixel(x, 14, dark)
	return ImageTexture.create_from_image(img)


static func _arrow_tex() -> ImageTexture:
	if _arrow != null:
		return _arrow
	var img := Image.create(7, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(4):
		for x in range(y, 7 - y):
			img.set_pixel(x, y, BLACK)
	_arrow = ImageTexture.create_from_image(img)
	return _arrow


## 勾选方块：12×12 凹框，选中时画一个 ×。
static func _check_tex(on: bool) -> ImageTexture:
	var img := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	img.fill(WHITE)
	for i in range(12):
		img.set_pixel(i, 0, BLACK)
		img.set_pixel(i, 11, BLACK)
		img.set_pixel(0, i, BLACK)
		img.set_pixel(11, i, BLACK)
	for i in range(1, 11):
		img.set_pixel(i, 1, MID_DARK)
		img.set_pixel(1, i, MID_DARK)
		img.set_pixel(i, 10, WHITE)
		img.set_pixel(10, i, WHITE)
	if on:
		for i in range(2, 10):
			img.set_pixel(i, i, BLACK)
			img.set_pixel(11 - i, i, BLACK)
	return ImageTexture.create_from_image(img)
