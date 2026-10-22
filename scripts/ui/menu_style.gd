extends RefCounted
## 菜单视觉风格（参考「参考/」文件夹里三张网页设计截图）。
##
## 设计令牌（从截图里量出来的）：
##   · 底色：近黑 #0B0B0C，叠一层 0.92 的不透明度
##   · 主色：暖金 / 旧纸黄 #E8C56A（标题、按钮描边、选中态）
##   · 次色：暗金 #8A7845（次级文字、分隔线）
##   · 正文：灰白 #C9C6BC
##   · 字体：标题用大号字 + 负字距模拟衬线观感；小标用字距拉开的大写
##   · 按钮：**透明底 + 1px 暖金描边**（参考图里就是细描边，不是实心块）
##   · 面板：极暗底 + 1px 暗金描边 + 圆角 2
##
## 用法：
##   const MenuStyle := preload("res://scripts/ui/menu_style.gd")
##   MenuStyle.apply_button(b)
##   MenuStyle.apply_panel(p)

const GOLD := Color(0.910, 0.773, 0.416)          # 主色 暖金
const GOLD_DIM := Color(0.541, 0.471, 0.271)      # 暗金
const GOLD_FAINT := Color(0.910, 0.773, 0.416, 0.18)
const INK := Color(0.043, 0.043, 0.047)           # 近黑
const INK_SOFT := Color(0.075, 0.075, 0.082, 0.94)
const BODY := Color(0.788, 0.776, 0.737)          # 灰白正文
const MUTED := Color(0.55, 0.53, 0.49)

## 一个"细描边"按钮样式（参考图里的主按钮/次按钮）
static func _btn_box(bg: Color, border: Color, border_w := 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(2)
	sb.set_border_width_all(border_w)
	sb.border_color = border
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	return sb

## 给按钮套上整套风格：常态细描边、悬停时暖金填充、按下时更亮
static func apply_button(b: Button, big := false) -> void:
	b.add_theme_stylebox_override("normal", _btn_box(Color(0, 0, 0, 0), GOLD_DIM))
	b.add_theme_stylebox_override("hover", _btn_box(Color(GOLD.r, GOLD.g, GOLD.b, 0.14), GOLD))
	b.add_theme_stylebox_override("pressed", _btn_box(Color(GOLD.r, GOLD.g, GOLD.b, 0.24), GOLD))
	b.add_theme_stylebox_override("focus", _btn_box(Color(0, 0, 0, 0), GOLD_FAINT))
	b.add_theme_stylebox_override("disabled",
		_btn_box(Color(0, 0, 0, 0), Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.35)))
	b.add_theme_color_override("font_color", GOLD)
	b.add_theme_color_override("font_hover_color", Color(1, 0.94, 0.78))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	b.add_theme_color_override("font_disabled_color", Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.45))
	b.add_theme_font_size_override("font_size", 16 if big else 14)
	b.add_theme_constant_override("outline_size", 0)
	if b.is_inside_tree():
		_hook_audio(b)
	else:
		_hook_audio.call_deferred(b)

## 按钮进树后再挂音频：创建时还不在场景树里，直接 get_node(绝对路径) 会报错。
## 用 call_deferred 而不是 tree_entered 信号，避免重复 connect 报错；meta 保证只挂一次。
static func _hook_audio(b: Button) -> void:
	if not is_instance_valid(b) or b.has_meta("_audio_hooked"):
		return
	var a: Node = b.get_node_or_null("/root/Audio")
	if a != null and a.has_method("hook_button"):
		b.set_meta("_audio_hooked", true)
		a.call("hook_button", b)

## 面板：极暗底 + 暗金细边
static func apply_panel(p: PanelContainer) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = INK_SOFT
	sb.set_corner_radius_all(2)
	sb.set_border_width_all(1)
	sb.border_color = Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.55)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	p.add_theme_stylebox_override("panel", sb)

## 大标题：字要大、字距收紧（模拟截图里那种压扁的衬线大标题）
static func make_title(text: String, size := 46) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", GOLD)
	l.add_theme_constant_override("outline_size", 0)
	# 字距收紧，模仿衬线大标题的紧凑感
	l.add_theme_constant_override("line_spacing", 0)
	return l

## 眉标：小号、大写、字距拉开（参考图里的 "PAUSED · 暂停"）
static func make_eyebrow(text: String) -> Label:
	var l := Label.new()
	l.text = _spaced(text.to_upper())
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.9))
	return l

## 正文小块
static func make_body(text: String, size := 13, col: Color = BODY) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

## 按键名：暖金小字（三栏按键表里的 "WASD"）
static func make_key(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", GOLD)
	l.custom_minimum_size = Vector2(64, 0)
	return l

## 把 "PAUSED" 变成 "P A U S E D"（拉字距；Godot 没有 letter-spacing 属性）
static func _spaced(s: String, gap := " ") -> String:
	var out := ""
	for i in range(s.length()):
		if i > 0:
			out += gap
		out += s[i]
	return out

## 主菜单的底：参考图一那片暖黄旧纸色，带极细的经纬网格。
## 用一张小图平铺（ImageTexture + TextureRect stretch=tile），比画线便宜。
static func make_grid_backdrop(warm := Color(0.239, 0.216, 0.145)) -> TextureRect:
	var tr := TextureRect.new()
	tr.name = "GridBackdrop"
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.stretch_mode = TextureRect.STRETCH_TILE
	tr.texture = _grid_tex(warm)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr

static func _grid_tex(warm: Color) -> ImageTexture:
	# 16x16 的小图：底色 + 一条更亮的横线/竖线，平铺后就是细网格
	var n := 16
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	img.fill(warm)
	var line := Color(warm.r + 0.045, warm.g + 0.045, warm.b + 0.040)
	for i in range(n):
		img.set_pixel(i, 0, line)
		img.set_pixel(0, i, line)
	# 中间再来一条更淡的，让网格看起来是"四格一单位"
	var faint := Color(warm.r + 0.022, warm.g + 0.022, warm.b + 0.020)
	for i in range(n):
		img.set_pixel(i, n / 2, faint)
		img.set_pixel(n / 2, i, faint)
	return ImageTexture.create_from_image(img)

## 底部层级导航条：把已解锁的层级名平铺成一排小字（参考图一的
## "LEVEL 0 黄色的房间  LEVEL 1 可居区 ..."）
static func make_level_strip(names: Array, cur := 0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.name = "LevelStrip"
	h.add_theme_constant_override("separation", 26)
	for i in range(names.size()):
		var l := Label.new()
		l.name = "Lv%d" % i
		l.text = str(names[i])
		l.add_theme_font_size_override("font_size", 11)
		var on := i == cur
		l.add_theme_color_override("font_color",
			GOLD if on else Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.55))
		h.add_child(l)
	return h

## 遥测行：左标签 + 右侧数值（参考图一的 OS/NODE WALLS/CAMERAS/DEPTH 面板）
static func make_stat_row(label: String, value: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var a := Label.new()
	a.name = "Key"
	a.text = _spaced(label.to_upper(), "")
	a.add_theme_font_size_override("font_size", 10)
	a.add_theme_color_override("font_color", Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.75))
	a.custom_minimum_size = Vector2(150, 0)
	h.add_child(a)
	var b := Label.new()
	b.name = "Value"
	b.text = value
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(0.93, 0.91, 0.85))
	h.add_child(b)
	return h

## 一条极细的分隔线（参考图里遥测面板下那道短横线）
static func make_rule(w := 180.0, col := GOLD_DIM) -> ColorRect:
	var r := ColorRect.new()
	r.name = "Rule"
	r.color = Color(col.r, col.g, col.b, 0.5)
	r.custom_minimum_size = Vector2(w, 1)
	r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return r
