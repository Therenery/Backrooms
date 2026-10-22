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
const EYEBROW_GOLD := Color('#a89254')
const GHOST_CYAN := Color('#7fd8ff')
const GHOST_RUST := Color('#c8503c')

const _DISPLAY_FONT_PATH := "res://assets/fonts/BigShouldersDisplay.ttf"
const _MONO_FONT_PATH := "res://assets/fonts/JetBrainsMono.ttf"

static var _display_font_file: FontFile = null
static var _mono_font_file: FontFile = null
static var _display_font_cache: Dictionary = {}
static var _mono_font_cache: Dictionary = {}
static var _system_font_cache: Dictionary = {}

static func display_font(w: int) -> Font:
	if _display_font_cache.has(w):
		return _display_font_cache[w]
	if _display_font_file == null:
		if ResourceLoader.exists(_DISPLAY_FONT_PATH):
			_display_font_file = load(_DISPLAY_FONT_PATH) as FontFile
	if _display_font_file == null:
		return null
	var fv := FontVariation.new()
	fv.base_font = _display_font_file
	fv.variation_opentype = {"wght": w}
	_display_font_cache[w] = fv
	return fv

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

## 大标题（网页原型风格：展示字体、双字重对比、红蓝双色幻影、入场动画与呼吸闪烁）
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

	# 幻影层（仅英文）
	if not is_chinese:
		var font_black := display_font(900)

		# 幻影 1: +3px, GHOST_CYAN@25%, blend_mode = ADD
		var g_cyan := Label.new()
		g_cyan.name = "GhostCyan"
		g_cyan.text = full_text
		if font_black != null:
			g_cyan.add_theme_font_override("font", font_black)
		g_cyan.add_theme_font_size_override("font_size", s)
		g_cyan.add_theme_color_override("font_color", Color(GHOST_CYAN.r, GHOST_CYAN.g, GHOST_CYAN.b, 0.25))
		g_cyan.add_theme_constant_override("line_spacing", -int(s * 0.18))
		var mat_c := CanvasItemMaterial.new()
		mat_c.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		g_cyan.material = mat_c
		g_cyan.position = Vector2(3, 0)
		flicker_box.add_child(g_cyan)

		# 幻影 2: -3px, GHOST_RUST@25%, blend_mode = ADD
		var g_rust := Label.new()
		g_rust.name = "GhostRust"
		g_rust.text = full_text
		if font_black != null:
			g_rust.add_theme_font_override("font", font_black)
		g_rust.add_theme_font_size_override("font_size", s)
		g_rust.add_theme_color_override("font_color", Color(GHOST_RUST.r, GHOST_RUST.g, GHOST_RUST.b, 0.25))
		g_rust.add_theme_constant_override("line_spacing", -int(s * 0.18))
		var mat_r := CanvasItemMaterial.new()
		mat_r.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		g_rust.material = mat_r
		g_rust.position = Vector2(-3, 0)
		flicker_box.add_child(g_rust)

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
			var f300 := display_font(300)
			if f300 != null:
				l2.add_theme_font_override("font", f300)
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
	l.add_theme_font_size_override("font_size", 10)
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
