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

const TITLE_MAIN := Color('#f2e7b8')
const TITLE_TAIL := Color('#cdbd7e')
const EYEBROW_GOLD := Color('#cbb37a')
const GHOST_CYAN := Color('#7fd8ff')
const GHOST_RUST := Color('#c8503c')

## Big Shoulders Display 的可变字体默认实例是 Thin(100)，而 Godot 4.7 mono
## 不应用 variation_opentype 的 wght 轴——直接 load 可变字体，大标题永远是一根发丝。
## 所以随包放的是三个**静态**字重（用 fontTools 从可变字体实例化出来的）。
const _DISPLAY_FILES := {
	300: "res://assets/fonts/BigShouldersDisplay-Light.ttf",
	600: "res://assets/fonts/BigShouldersDisplay-SemiBold.ttf",
	900: "res://assets/fonts/BigShouldersDisplay-Black.ttf",
}
const _MONO_FONT_PATH := "res://assets/fonts/JetBrainsMono.ttf"
## 随包发布的中文黑体（Noto Sans CJK SC，OFL）。
## 为什么不用 SystemFont：系统字体在不同机器上完全不同，
## 玩家装了 Microsoft YaHei 是一种样子，Linux 上是 DejaVu，可能干脆没有中文。
## 商业版不能把排版交给玩家的系统。
## 用静态两个字重而不是可变字体：可变字体的默认实例是 Thin(100)，
## 一旦 variation 没生效，整个界面都会变成细体，风险太大。
const _CJK_REG_PATH := "res://assets/fonts/NotoSansSC-Regular.otf"
const _CJK_BOLD_PATH := "res://assets/fonts/NotoSansSC-Bold.otf"

static var _display_files: Dictionary = {}
static var _mono_font_file: FontFile = null
static var _display_font_cache: Dictionary = {}
static var _mono_font_cache: Dictionary = {}
static var _system_font_cache: Dictionary = {}
static var _cjk_reg: FontFile = null
static var _cjk_bold: FontFile = null

static func display_font(w: int) -> Font:
	if _display_font_cache.has(w):
		return _display_font_cache[w]
	# 只有三个静态字重，按最近的取。
	var key := 900
	if w <= 400:
		key = 300
	elif w <= 750:
		key = 600
	if not _display_files.has(key):
		var path: String = str(_DISPLAY_FILES[key])
		var ff: FontFile = load(path) as FontFile if ResourceLoader.exists(path) else null
		if ff == null:
			return null
		_display_files[key] = ff
	var f: Font = _display_files[key]
	_display_font_cache[w] = f
	return f

static func mono_font(w: int) -> Font:
	if _mono_font_cache.has(w):
		return _mono_font_cache[w]
	if _mono_font_file == null:
		if ResourceLoader.exists(_MONO_FONT_PATH):
			_mono_font_file = load(_MONO_FONT_PATH) as FontFile
	if _mono_font_file == null:
		return null
	var fv := FontVariation.new()
	fv.base_font = _mono_font_file
	fv.variation_opentype = {"wght": w}
	_mono_font_cache[w] = fv
	return fv

static func system_font(w: int = 900) -> Font:
	if _system_font_cache.has(w):
		return _system_font_cache[w]
	var bold := w >= 600
	if bold and _cjk_bold == null and ResourceLoader.exists(_CJK_BOLD_PATH):
		_cjk_bold = load(_CJK_BOLD_PATH) as FontFile
	if not bold and _cjk_reg == null and ResourceLoader.exists(_CJK_REG_PATH):
		_cjk_reg = load(_CJK_REG_PATH) as FontFile
	var f: Font = _cjk_bold if bold else _cjk_reg
	if f != null:
		_system_font_cache[w] = f
		return f
	# 兜底：随包字体缺失时才退回系统字体
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "WenQuanYi Micro Hei", "DejaVu Sans"])
	sf.font_weight = w
	_system_font_cache[w] = sf
	return sf

static func _has_non_ascii(s: String) -> bool:
	for i in range(s.length()):
		if s.unicode_at(i) > 127:
			return true
	return false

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
	b.add_theme_stylebox_override("normal", _btn_box(Color(0.02, 0.02, 0.015, 0.62), Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.85)))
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

## 原始标题函数（保留供其他地方使用）
static func make_title(text: String, size := 46) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", GOLD)
	l.add_theme_constant_override("outline_size", 0)
	# 字距收紧，模仿衬线大标题的紧凑感
	l.add_theme_constant_override("line_spacing", 0)
	return l

## 左侧 2px 竖线，高 64px，颜色 #e8dcae 70% 渐变到透明（网页原型左侧装饰线）
static func make_title_decor_line() -> TextureRect:
	var tr := TextureRect.new()
	tr.name = "TitleDecorLine"
	tr.custom_minimum_size = Vector2(2, 64)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color("#e8dcae", 0.7), Color("#e8dcae", 0.0)])
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill_from = Vector2(0.5, 0.0)
	gtex.fill_to = Vector2(0.5, 1.0)
	gtex.width = 2
	gtex.height = 64
	tr.texture = gtex
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr

## 大标题（展示字体、左右两段不同色调、入场动画与呼吸闪烁）。
## 原来还叠了两层红/蓝 ADD 混合的"幻影"当色差，但两段用了不同字重，
## 幻影是整串同字重画的，结果在 ROOMS 上直接和主体错位叠在一起，像渲染坏了。
static func make_big_title(text: String, base_size: int, flicker := true) -> Control:
	var root := Control.new()
	root.name = "BigTitle"

	var slide_box := Control.new()
	slide_box.name = "SlideBox"
	root.add_child(slide_box)

	var flicker_box := Control.new()
	flicker_box.name = "FlickerBox"
	slide_box.add_child(flicker_box)

	var is_chinese := _has_non_ascii(text)

	# 视口自适应字号
	var vp_w: float = 1280.0
	if root.is_inside_tree():
		vp_w = root.get_viewport_rect().size.x
	else:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.root != null:
			vp_w = float(tree.root.size.x)
		else:
			vp_w = float(ProjectSettings.get_setting("display/window/size/viewport_width", 1280))
	var s := clampi(int(vp_w * 0.13), base_size / 2, base_size)

	# 拆词
	var part1 := ""
	var part2 := ""
	if is_chinese:
		part1 = text
	else:
		var upper := text.to_upper()
		if upper == "THE BACKROOMS" or upper == "BACKROOMS":
			part1 = "BACK"
			part2 = "ROOMS"
		elif upper == "YOU DIED":
			part1 = "YOU "
			part2 = "DIED"
		elif " " in text:
			var idx := text.rfind(" ")
			part1 = text.substr(0, idx + 1).to_upper()
			part2 = text.substr(idx + 1).to_upper()
		else:
			var mid := text.length() / 2
			part1 = text.substr(0, mid).to_upper()
			part2 = text.substr(mid).to_upper()

	var full_text := part1 + part2

	# 主体
	var main_body := HBoxContainer.new()
	main_body.name = "MainBody"
	main_body.add_theme_constant_override("separation", 0)
	main_body.position = Vector2.ZERO
	flicker_box.add_child(main_body)

	if is_chinese:
		var l_cn := Label.new()
		l_cn.name = "TitleLabel"
		l_cn.text = text
		var sf := system_font(900)
		if sf != null:
			l_cn.add_theme_font_override("font", sf)
		l_cn.add_theme_font_size_override("font_size", s)
		l_cn.add_theme_color_override("font_color", TITLE_MAIN)
		l_cn.add_theme_constant_override("line_spacing", -int(s * 0.18))
		main_body.add_child(l_cn)
	else:
		var l1 := Label.new()
		l1.name = "Head"
		l1.text = part1
		var f900 := display_font(900)
		if f900 != null:
			l1.add_theme_font_override("font", f900)
		l1.add_theme_font_size_override("font_size", s)
		l1.add_theme_color_override("font_color", TITLE_MAIN)
		l1.add_theme_constant_override("line_spacing", -int(s * 0.18))
		main_body.add_child(l1)

		if part2 != "":
			var l2 := Label.new()
			l2.name = "Tail"
			l2.text = part2
			var f2 := display_font(900)
			if f2 != null:
				l2.add_theme_font_override("font", f2)
			l2.add_theme_font_size_override("font_size", s)
			l2.add_theme_color_override("font_color", TITLE_TAIL)
			l2.add_theme_constant_override("line_spacing", -int(s * 0.18))
			main_body.add_child(l2)

	# 尺寸预估与自适应
	var measure_font: Font = system_font(900) if is_chinese else display_font(900)
	var str_w := measure_font.get_string_size(full_text if not is_chinese else text, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x if measure_font != null else float(s * text.length())
	var str_h := float(s) * 0.82
	root.custom_minimum_size = Vector2(str_w + 10.0, str_h)
	slide_box.custom_minimum_size = root.custom_minimum_size
	flicker_box.custom_minimum_size = root.custom_minimum_size

	main_body.resized.connect(func():
		if is_instance_valid(root) and is_instance_valid(main_body):
			var b_size := main_body.size
			if b_size.x > 0 and b_size.y > 0:
				root.custom_minimum_size = Vector2(b_size.x + 8.0, b_size.y)
				slide_box.custom_minimum_size = root.custom_minimum_size
				flicker_box.custom_minimum_size = root.custom_minimum_size
	)

	# 入场动画（x - 14px, modulate.a = 0 -> 原位, alpha 1，1.4s，TRANS_CUBIC EASE_OUT）
	slide_box.position = Vector2(-14, 0)
	slide_box.modulate.a = 0.0

	var play_slide_in := func():
		slide_box.position = Vector2(-14, 0)
		slide_box.modulate.a = 0.0
		var tw := root.create_tween()
		if tw != null:
			tw.set_parallel(true)
			tw.tween_property(slide_box, "position", Vector2.ZERO, 1.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(slide_box, "modulate:a", 1.0, 1.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if root.is_inside_tree():
		play_slide_in.call()
	else:
		root.tree_entered.connect(play_slide_in, CONNECT_ONE_SHOT)

	# 闪烁动画（每 6.5 秒一轮，仅主菜单和暂停菜单；死亡界面不闪）
	if flicker and base_size > 72:
		var anim_player := AnimationPlayer.new()
		anim_player.name = "FlickerPlayer"
		var anim := Animation.new()
		anim.length = 6.5
		anim.loop_mode = Animation.LOOP_LINEAR
		var t_idx := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_idx, NodePath("SlideBox/FlickerBox:modulate:a"))
		var kfs := [
			[0.0, 1.0],
			[6.5 * 0.06, 0.42],
			[6.5 * 0.07, 1.0],
			[6.5 * 0.38, 0.86],
			[6.5 * 0.39, 0.20],
			[6.5 * 0.40, 0.95],
			[6.5 * 0.71, 1.0],
			[6.5 * 0.72, 0.55],
			[6.5 * 0.73, 1.0],
			[6.5, 1.0],
		]
		for k in kfs:
			anim.track_insert_key(t_idx, k[0], k[1])
		var lib := AnimationLibrary.new()
		lib.add_animation("flicker", anim)
		anim_player.add_animation_library("", lib)
		root.add_child(anim_player)
		anim_player.play("flicker")

	return root

## 眉标：小号、大写、字距拉开（参考图里的 "NOCLIP PROTOCOL" / "PAUSED · 暂停"）
static func make_eyebrow(text: String) -> Label:
	var l := Label.new()
	l.text = _spaced(text.to_upper())
	l.add_theme_font_size_override("font_size", 11)
	var mono := mono_font(400)
	if mono != null and not _has_non_ascii(text):
		l.add_theme_font_override("font", mono)
	l.add_theme_color_override("font_color", EYEBROW_GOLD)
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
## 底纹：旧纸色 + 极细网格。
## 原来底色 0.239 偏亮，整屏铺满后像一张 Excel 表格，压过了文字。
static func make_grid_backdrop(warm := Color(0.125, 0.114, 0.079)) -> TextureRect:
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
	var line := Color(warm.r + 0.028, warm.g + 0.026, warm.b + 0.020)
	for i in range(n):
		img.set_pixel(i, 0, line)
		img.set_pixel(0, i, line)
	# 中间再来一条更淡的，让网格看起来是"四格一单位"
	var faint := Color(warm.r + 0.013, warm.g + 0.012, warm.b + 0.010)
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
		l.add_theme_font_size_override("font_size", 12)
		var on := i == cur
		l.add_theme_color_override("font_color",
			GOLD if on else Color(GOLD_DIM.r, GOLD_DIM.g, GOLD_DIM.b, 0.82))
		h.add_child(l)
	return h

## 遥测行：左标签 + 右侧数值（参考图一的 OS/NODE WALLS/CAMERAS/DEPTH 面板）
static func make_stat_row(label: String, value: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var a := Label.new()
	a.name = "Key"
	a.text = _spaced(label.to_upper(), "")
	a.add_theme_font_size_override("font_size", 11)
	a.add_theme_color_override("font_color", GOLD_DIM)
	a.custom_minimum_size = Vector2(150, 0)
	h.add_child(a)
	var b := Label.new()
	b.name = "Value"
	b.text = value
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", Color(0.97, 0.95, 0.89))
	h.add_child(b)
	return h

## 遥测行（网页原型右下角那种）：小标签 + 等宽数值 + 2px 比例条。
## 用两个 stretch_ratio 不同的 ColorRect 拼，宽度自适应，不用等布局算完再改尺寸。
static func make_stat_bar(label: String, value: String, ratio: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = "StatBar"
	v.add_theme_constant_override("separation", 4)
	var h := HBoxContainer.new()
	h.name = "Top"
	h.add_theme_constant_override("separation", 6)
	var a := Label.new()
	a.name = "Key"
	a.text = _spaced(label.to_upper())
	a.add_theme_font_size_override("font_size", 10)
	a.add_theme_color_override("font_color", Color(0.80, 0.74, 0.56))
	var mono := mono_font(400)
	if mono != null:
		a.add_theme_font_override("font", mono)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(a)
	var b := Label.new()
	b.name = "Value"
	b.text = value
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(0.93, 0.88, 0.68))
	if mono != null:
		b.add_theme_font_override("font", mono)
	h.add_child(b)
	v.add_child(h)
	var bar := HBoxContainer.new()
	bar.name = "Bar"
	bar.add_theme_constant_override("separation", 0)
	bar.custom_minimum_size = Vector2(0, 2)
	var r := clampf(ratio, 0.05, 1.0)
	var f := ColorRect.new()
	f.name = "Fill"
	f.color = Color(0.66, 0.57, 0.33)
	f.custom_minimum_size = Vector2(0, 2)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.size_flags_stretch_ratio = r
	bar.add_child(f)
	var rest := ColorRect.new()
	rest.name = "Rest"
	rest.color = Color(0.13, 0.11, 0.06)
	rest.custom_minimum_size = Vector2(0, 2)
	rest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rest.size_flags_stretch_ratio = 1.0 - r
	bar.add_child(rest)
	v.add_child(bar)
	return v

## 底部层级跑马灯：内容放两份，整体左移一份的宽度后无缝回环。
static func make_marquee(names: Array, speed := 46.0) -> Control:
	var holder := Control.new()
	holder.name = "Marquee"
	holder.clip_contents = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override("separation", 42)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mono := mono_font(400)
	for dup in range(2):
		for i in range(names.size()):
			var l := Label.new()
			l.text = str(names[i])
			l.add_theme_font_size_override("font_size", 10)
			l.add_theme_color_override("font_color", Color(0.74, 0.68, 0.50))
			if mono != null:
				l.add_theme_font_override("font", mono)
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(l)
	holder.add_child(row)
	holder.set_meta("row", row)
	holder.set_meta("speed", speed)
	return holder

## 等布局算完再启动滚动（宽度要等一帧才知道）
static func start_marquee(holder: Control) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	# 先把 SceneTree 抓住：等帧的这段时间里菜单可能被 _clear() 重建，
	# holder 一被 queue_free，再去 holder.get_tree() 就会报
	# "Cannot call method 'get_tree' on a previously freed instance"。
	var tree := holder.get_tree()
	if tree == null:
		return
	# 重复启动（切语言 / 重开主菜单）时先把上一轮的 tween 掐掉：
	# 两个 tween 同时改 row.position.x 会互相拉扯，跑马灯看起来一抖一抖的。
	if holder.has_meta("tween"):
		var old: Tween = holder.get_meta("tween")
		if old != null and old.is_valid():
			old.kill()
	await tree.process_frame
	await tree.process_frame
	if not is_instance_valid(holder):
		return
	var row: HBoxContainer = holder.get_meta("row", null)
	if row == null or not is_instance_valid(row):
		return
	# 垂直居中：HBoxContainer 不会自己落在 holder 中间，
	# 按 0 摆的话字的下缘会被 clip_contents 切掉。
	row.position.y = maxf(0.0, (holder.size.y - row.size.y) * 0.5)
	var half: float = row.size.x * 0.5
	if half < 20.0:
		return
	var speed := maxf(float(holder.get_meta("speed", 46.0)), 4.0)
	row.position.x = 0.0
	var tw := holder.create_tween()
	holder.set_meta("tween", tw)
	tw.set_loops()
	tw.tween_property(row, "position:x", -half, half / speed).set_trans(Tween.TRANS_LINEAR)

## 一条极细的分隔线（参考图里遥测面板下那道短横线）
static func make_rule(w := 180.0, col := GOLD_DIM) -> ColorRect:
	var r := ColorRect.new()
	r.name = "Rule"
	r.color = Color(col.r, col.g, col.b, 0.75)
	r.custom_minimum_size = Vector2(w, 1)
	r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return r
