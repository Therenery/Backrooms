extends RefCounted
## 界面视觉系统：VHS 摄像机取景器 + M.E.G. 档案终端。
##
## 设计原则（写实、克制、可读）：
##   · 底色：冲洗过的近黑 #090B0B，带一点冷绿灰，不用纯黑
##   · 主信号色：冷磷光灰绿 #C2D8CC（取景器读数、按钮描边、选中态）
##   · 次信号色：暗灰绿 #6E7F76（次级文字、分隔线、未激活图标）
##   · 正文：旧纸白 #C9CDC6，弱化文字 #8A918C
##   · 警示：磁带红 #CC3B31，只给 REC 点、死亡、锁定这类真正的警告
##   · 描边一律 1px 发丝线，面板用 2px 圆角与阴影分层，杜绝塑料色块
##   · 悬停/按下只做 1~2px 的位移与亮度变化，动作轻，不弹跳
##
## 字体：标题 Big Shoulders Display（静态字重），读数 JetBrains Mono，
## 中文 Noto Sans SC（随包，避免不同机器排版漂移）。
##
## 用法：
##   const MenuStyle := preload("res://scripts/ui/menu_style.gd")
##   MenuStyle.apply_button(b)
##   MenuStyle.apply_panel(p)

## ---- 基础色 ----
## 四套配色跟 w95_kit 的主题共用同一个 key，主菜单、HUD、电脑终端一起换。
## 默认这套是原来的 VHS 冷磷光，另外三套是深色钢板 / 琥珀显像管 / 绿磷光。
const THEME_PALETTES := {
	"win95": {
		"ink": Color(0.035, 0.043, 0.043),
		"ink_soft": Color(0.052, 0.062, 0.061, 0.90),
		"bone": Color(0.788, 0.804, 0.776),
		"muted": Color(0.502, 0.541, 0.522),
		"signal": Color(0.760, 0.870, 0.804),
		"signal_dim": Color(0.451, 0.549, 0.502),
		"alert": Color(0.800, 0.231, 0.192),
		"title_main": Color(0.902, 0.918, 0.890),
		"title_tail": Color(0.596, 0.663, 0.627),
		"ghost": Color(0.560, 0.780, 0.850),
	},
	"slate": {
		"ink": Color(0.043, 0.051, 0.062),
		"ink_soft": Color(0.067, 0.078, 0.090, 0.90),
		"bone": Color(0.847, 0.871, 0.894),
		"muted": Color(0.541, 0.592, 0.647),
		"signal": Color(0.498, 0.702, 0.878),
		"signal_dim": Color(0.318, 0.451, 0.573),
		"alert": Color(0.878, 0.376, 0.318),
		"title_main": Color(0.929, 0.949, 0.965),
		"title_tail": Color(0.616, 0.678, 0.733),
		"ghost": Color(0.639, 0.812, 0.925),
	},
	"amber": {
		"ink": Color(0.031, 0.024, 0.0),
		"ink_soft": Color(0.055, 0.043, 0.0, 0.92),
		"bone": Color(1.0, 0.690, 0.0),
		"muted": Color(0.620, 0.443, 0.078),
		"signal": Color(1.0, 0.800, 0.302),
		"signal_dim": Color(0.647, 0.494, 0.125),
		"alert": Color(1.0, 0.353, 0.157),
		"title_main": Color(1.0, 0.831, 0.400),
		"title_tail": Color(0.729, 0.573, 0.235),
		"ghost": Color(1.0, 0.890, 0.600),
	},
	"green": {
		"ink": Color(0.008, 0.031, 0.008),
		"ink_soft": Color(0.016, 0.055, 0.016, 0.92),
		"bone": Color(0.200, 1.0, 0.400),
		"muted": Color(0.180, 0.541, 0.278),
		"signal": Color(0.478, 1.0, 0.612),
		"signal_dim": Color(0.235, 0.647, 0.353),
		"alert": Color(1.0, 0.412, 0.235),
		"title_main": Color(0.600, 1.0, 0.700),
		"title_tail": Color(0.302, 0.702, 0.412),
		"ghost": Color(0.700, 1.0, 0.800),
	},
}

static var INK := Color(0.035, 0.043, 0.043)            # 近黑底
static var INK_SOFT := Color(0.052, 0.062, 0.061, 0.90) # 半透明磨砂底板
static var BONE := Color(0.788, 0.804, 0.776)           # 旧纸白正文
static var BODY := BONE
static var MUTED := Color(0.502, 0.541, 0.522)          # 弱化文字
static var SIGNAL := Color(0.760, 0.870, 0.804)         # 冷磷光主色
static var SIGNAL_DIM := Color(0.451, 0.549, 0.502)     # 暗信号色
static var REC_RED := Color(0.800, 0.231, 0.192)        # 磁带红
static var LINE := Color(0.620, 0.690, 0.647, 0.30)     # 1px 发丝线
static var LINE_FAINT := Color(0.620, 0.690, 0.647, 0.13)

## ---- 兼容别名：老代码里到处在用 GOLD / GOLD_DIM ----
static var GOLD := SIGNAL
static var GOLD_DIM := SIGNAL_DIM
static var GOLD_FAINT := Color(0.760, 0.870, 0.804, 0.16)
static var TITLE_MAIN := Color(0.902, 0.918, 0.890)
static var TITLE_TAIL := Color(0.596, 0.663, 0.627)
static var EYEBROW_GOLD := Color(0.612, 0.702, 0.647)
static var GHOST_CYAN := Color(0.560, 0.780, 0.850)
static var GHOST_RUST := REC_RED

static var _theme_key := "win95"

## 换配色。和 w95_kit.apply_theme 用同一个 key，main 启动时两处一起调。
static func apply_theme(key: String) -> void:
	if not THEME_PALETTES.has(key):
		key = "win95"
	if key == _theme_key:
		return
	_theme_key = key
	var t: Dictionary = THEME_PALETTES[key]
	INK = t["ink"]
	INK_SOFT = t["ink_soft"]
	BONE = t["bone"]
	BODY = BONE
	MUTED = t["muted"]
	SIGNAL = t["signal"]
	SIGNAL_DIM = t["signal_dim"]
	REC_RED = t["alert"]
	LINE = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.30)
	LINE_FAINT = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.13)
	GOLD = SIGNAL
	GOLD_DIM = SIGNAL_DIM
	GOLD_FAINT = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.16)
	TITLE_MAIN = t["title_main"]
	TITLE_TAIL = t["title_tail"]
	EYEBROW_GOLD = t["signal_dim"]
	GHOST_CYAN = t["ghost"]
	GHOST_RUST = REC_RED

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
## 用静态两个字重，避开可变字体：可变字体的默认实例是 Thin(100)，
## 一旦 variation 没生效，整个界面都会变成细体，风险太大。
const _CJK_REG_PATH := "res://assets/fonts/NotoSansSC-Regular.otf"
const _CJK_BOLD_PATH := "res://assets/fonts/NotoSansSC-Bold.otf"
## 像素点阵字体（方舟像素 12px 等宽，OFL）。全局主字体。
## 只能按 12 的倍数取字号，否则点阵轮廓会被重采样糊掉。
const _UI_FONT_PATH := "res://assets/fonts/ui_font.tres"

static var _display_files: Dictionary = {}
static var _mono_font_file: FontFile = null
static var _display_font_cache: Dictionary = {}
static var _mono_font_cache: Dictionary = {}
static var _system_font_cache: Dictionary = {}
static var _cjk_reg: FontFile = null
static var _cjk_bold: FontFile = null
static var _ui_font: Font = null
static var _text_font: Font = null
static var _frost_tex: ImageTexture = null
static var _scan_tex: ImageTexture = null

## 全局像素字体。符号和 emoji 的兜底配在 ui_font.tres 里。
static func pixel_font() -> Font:
	if _ui_font == null and ResourceLoader.exists(_UI_FONT_PATH):
		_ui_font = load(_UI_FONT_PATH) as Font
	return _ui_font

## 游戏内文字（HUD、提示、字幕、拾取浮动字）用的混合字体：等宽拉丁 + 中文黑体。
##
## 像素字体只在整数倍放大下干净。HUD 字号 9~15px，画布又被拉伸 1.25~2.25 倍，
## 一个点阵像素要摊到 1~3 个屏幕像素上，中文的密集笔画会糊成一团噪点
## （"翻找储物柜"这种五字连排最明显）。矢量字体任何缩放下都是平滑的，
## 拉丁仍走等宽保留终端感，中文由 Noto 兜底。
##
## 菜单不换：那里是 Win95 的整块面板，像素字是风格的一部分。
static func text_font() -> Font:
	if _text_font != null:
		return _text_font
	var mono: FontFile = null
	if ResourceLoader.exists(_MONO_FONT_PATH):
		mono = load(_MONO_FONT_PATH) as FontFile
	var cjk: FontFile = null
	if ResourceLoader.exists(_CJK_REG_PATH):
		cjk = load(_CJK_REG_PATH) as FontFile
	if mono == null:
		_text_font = cjk
		return _text_font
	var fv := FontVariation.new()
	fv.base_font = mono
	if cjk != null:
		fv.fallbacks = [cjk]
	_text_font = fv
	return _text_font

static func display_font(w: int) -> Font:
	var pf := pixel_font()
	if pf != null:
		return pf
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
	var pf := pixel_font()
	if pf != null:
		return pf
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
	var pf := pixel_font()
	if pf != null:
		return pf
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

## 1px 发丝线按钮：透明冷黑底 + 细描边；悬停时整块提亮、左侧信号条点亮。
static func _btn_box(bg: Color, border: Color, border_w := 1, pressed := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(2)
	sb.set_border_width_all(border_w)
	sb.border_color = border
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	# 按下时文字下沉 1px，手感来自位移，不靠放大
	sb.content_margin_top = 10 if pressed else 9
	sb.content_margin_bottom = 8 if pressed else 9
	sb.anti_aliasing = true
	return sb

## 给按钮套上整套风格，并挂左侧信号条与悬停微动效。
static func apply_button(b: Button, big := false) -> void:
	b.add_theme_stylebox_override("normal",
		_btn_box(Color(0.055, 0.066, 0.064, 0.55), Color(LINE.r, LINE.g, LINE.b, 0.75)))
	b.add_theme_stylebox_override("hover",
		_btn_box(Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.10), Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.95)))
	b.add_theme_stylebox_override("pressed",
		_btn_box(Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.18), SIGNAL, 1, true))
	b.add_theme_stylebox_override("focus",
		_btn_box(Color(0, 0, 0, 0), Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.35)))
	b.add_theme_stylebox_override("disabled",
		_btn_box(Color(0, 0, 0, 0), Color(LINE.r, LINE.g, LINE.b, 0.35)))
	b.add_theme_color_override("font_color", BONE)
	b.add_theme_color_override("font_hover_color", Color(0.94, 0.98, 0.95))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	b.add_theme_color_override("font_disabled_color", Color(MUTED.r, MUTED.g, MUTED.b, 0.55))
	b.add_theme_font_size_override("font_size", 16 if big else 14)
	b.add_theme_constant_override("outline_size", 0)
	if big:
		b.add_theme_constant_override("h_separation", 10)
	_decorate_button(b)
	if b.is_inside_tree():
		_hook_audio(b)
	else:
		_hook_audio.call_deferred(b)

## 按钮左缘的 2px 信号条：常态 22% 亮度，悬停拉到 100% 并加长。
## 用子节点实现，因为 StyleBox 画不出“只亮一小段”的边。
static func _decorate_button(b: Button) -> void:
	if b.has_meta("_styled"):
		return
	b.set_meta("_styled", true)
	var bar := ColorRect.new()
	bar.name = "SignalBar"
	bar.color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.22)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	bar.offset_left = 0
	bar.offset_right = 2
	bar.offset_top = 9
	bar.offset_bottom = -9
	b.add_child(bar)
	b.mouse_entered.connect(func():
		if is_instance_valid(bar):
			var tw := bar.create_tween()
			tw.set_parallel(true)
			tw.tween_property(bar, "color", SIGNAL, 0.12)
			tw.tween_property(bar, "offset_right", 3.0, 0.12)
			tw.tween_property(bar, "offset_top", 5.0, 0.12)
			tw.tween_property(bar, "offset_bottom", -5.0, 0.12))
	b.mouse_exited.connect(func():
		if is_instance_valid(bar):
			var tw := bar.create_tween()
			tw.set_parallel(true)
			tw.tween_property(bar, "color", Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.22), 0.16)
			tw.tween_property(bar, "offset_right", 2.0, 0.16)
			tw.tween_property(bar, "offset_top", 9.0, 0.16)
			tw.tween_property(bar, "offset_bottom", -9.0, 0.16))

## 按钮进树后再挂音频：创建时还不在场景树里，直接 get_node(绝对路径) 会报错。
static func _hook_audio(b: Button) -> void:
	if not is_instance_valid(b) or b.has_meta("_audio_hooked"):
		return
	var a: Node = b.get_node_or_null("/root/Audio")
	if a != null and a.has_method("hook_button"):
		b.set_meta("_audio_hooked", true)
		a.call("hook_button", b)

## 面板：半透明磨砂冷黑底 + 1px 发丝边 + 大范围软阴影，和游戏画面分层。
static func apply_panel(p: PanelContainer) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.043, 0.052, 0.051, 0.90)
	sb.set_corner_radius_all(2)
	sb.set_border_width_all(1)
	sb.border_color = Color(LINE.r, LINE.g, LINE.b, 0.55)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 16
	sb.anti_aliasing = true
	p.add_theme_stylebox_override("panel", sb)

## 键帽：暗底 + 1px 信号色描边 + 等宽字，HUD 与设置页共用。
static func make_keycap(text: String, px := 11) -> PanelContainer:
	var cap := PanelContainer.new()
	cap.name = "KeyCap"
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.068, 0.066, 0.88)
	sb.border_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.62)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	cap.add_theme_stylebox_override("panel", sb)
	var kl := Label.new()
	kl.name = "Key"
	kl.text = text
	kl.add_theme_font_size_override("font_size", px)
	kl.add_theme_color_override("font_color", SIGNAL)
	var mono := mono_font(500)
	if mono != null:
		kl.add_theme_font_override("font", mono)
	cap.add_child(kl)
	return cap

## 输入框：冷黑底 + 1px 发丝线，聚焦时整圈换成信号色。
static func apply_line_edit(e: LineEdit) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.040, 0.050, 0.049, 0.92)
	normal.set_corner_radius_all(2)
	normal.set_border_width_all(1)
	normal.border_color = Color(LINE.r, LINE.g, LINE.b, 0.55)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.85)
	e.add_theme_stylebox_override("normal", normal)
	e.add_theme_stylebox_override("focus", focus)
	e.add_theme_stylebox_override("read_only", normal)
	e.add_theme_color_override("font_color", BONE)
	e.add_theme_color_override("font_placeholder_color", Color(MUTED.r, MUTED.g, MUTED.b, 0.75))
	e.add_theme_color_override("caret_color", SIGNAL)
	e.add_theme_color_override("selection_color", Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.25))
	e.add_theme_font_size_override("font_size", 14)

## 下拉框：与输入框同一套底与描边，右侧箭头换成等宽字符。
static func apply_option(o: OptionButton) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.040, 0.050, 0.049, 0.92)
	normal.set_corner_radius_all(2)
	normal.set_border_width_all(1)
	normal.border_color = Color(LINE.r, LINE.g, LINE.b, 0.55)
	normal.content_margin_left = 10
	normal.content_margin_right = 8
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.08)
	hover.border_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.8)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.14)
	pressed.border_color = SIGNAL
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb: StyleBoxFlat = normal
		if st == "hover":
			sb = hover
		elif st == "pressed" or st == "focus":
			sb = pressed
		o.add_theme_stylebox_override(st, sb)
	o.add_theme_color_override("font_color", BONE)
	o.add_theme_color_override("font_hover_color", Color(0.95, 0.99, 0.96))
	o.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	o.add_theme_font_size_override("font_size", 14)
	var pop := o.get_popup()
	if pop != null:
		var psb := StyleBoxFlat.new()
		psb.bg_color = Color(0.038, 0.047, 0.046, 0.98)
		psb.set_corner_radius_all(2)
		psb.set_border_width_all(1)
		psb.border_color = Color(LINE.r, LINE.g, LINE.b, 0.55)
		psb.content_margin_left = 6
		psb.content_margin_right = 6
		psb.content_margin_top = 6
		psb.content_margin_bottom = 6
		pop.add_theme_stylebox_override("panel", psb)
		pop.add_theme_color_override("font_color", BONE)
		pop.add_theme_color_override("font_hover_color", Color(0.96, 1.0, 0.97))
		pop.add_theme_color_override("font_separator_color", MUTED)
		pop.add_theme_font_size_override("font_size", 14)

## 复选框：自绘 14x14 方框图标，勾选时填信号色。
static func apply_check(cb: CheckBox) -> void:
	var off := _check_icon(false)
	var on := _check_icon(true)
	cb.add_theme_icon_override("unchecked", off)
	cb.add_theme_icon_override("checked", on)
	cb.add_theme_icon_override("radio_unchecked", off)
	cb.add_theme_icon_override("radio_checked", on)
	cb.add_theme_color_override("font_color", BODY)
	cb.add_theme_color_override("font_hover_color", Color(0.95, 0.99, 0.96))
	cb.add_theme_color_override("font_pressed_color", SIGNAL)
	cb.add_theme_font_size_override("font_size", 14)

static func _check_icon(on: bool) -> ImageTexture:
	var n := 14
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for x in range(n):
		img.set_pixel(x, 0, Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.55))
		img.set_pixel(x, n - 1, Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.55))
		img.set_pixel(0, x, Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.55))
		img.set_pixel(n - 1, x, Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.55))
	if on:
		for y in range(3, n - 3):
			for x in range(3, n - 3):
				img.set_pixel(x, y, SIGNAL)
	return ImageTexture.create_from_image(img)

## 滚动条：细轨 + 发丝滑块，不抢内容。
static func apply_scroll(s: ScrollContainer) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.05, 0.06, 0.059, 0.55)
	track.set_corner_radius_all(2)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.28)
	grab.set_corner_radius_all(2)
	var grab_hi := grab.duplicate() as StyleBoxFlat
	grab_hi.bg_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.55)
	var bar := s.get_v_scroll_bar()
	if bar != null:
		bar.custom_minimum_size = Vector2(6, 0)
		bar.add_theme_stylebox_override("scroll", track)
		bar.add_theme_stylebox_override("grabber", grab)
		bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
		bar.add_theme_stylebox_override("grabber_pressed", grab_hi)

## 滑条：6px 细槽 + 2px 信号色已选段，与设置页一致。
static func apply_slider(s: HSlider) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.55, 0.62, 0.58, 0.16)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.80)
	fill.set_corner_radius_all(3)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)

## 档案标签：方角小牌，左缘一道 2px 信号条，用于 REC / LEVEL / 分类。
static func make_tag(text: String, col := SIGNAL) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "Tag"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r, col.g, col.b, 0.10)
	sb.border_color = Color(col.r, col.g, col.b, 0.45)
	sb.set_border_width_all(1)
	sb.border_width_left = 2
	sb.set_corner_radius_all(1)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = _spaced(text.to_upper(), " ")
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", col)
	var mono := mono_font(500)
	if mono != null:
		l.add_theme_font_override("font", mono)
	p.add_child(l)
	return p

## 给任意 Control 铺一层扫描线（不挡输入）。菜单与终端共用。
static func add_scanlines(parent: Control, alpha := 0.35) -> TextureRect:
	var tr := TextureRect.new()
	tr.name = "Scanlines"
	tr.texture = scanline_texture()
	tr.stretch_mode = TextureRect.STRETCH_TILE
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.modulate.a = alpha
	parent.add_child(tr)
	return tr

## 磨砂颗粒：64x64 的细噪声，铺在面板上让暗底不再是死板的纯色。
static func frost_texture() -> Texture2D:
	if _frost_tex != null:
		return _frost_tex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260914
	for y in range(n):
		for x in range(n):
			var v := rng.randf()
			# 大部分像素几乎透明，少量亮点形成玻璃颗粒
			var a := 0.0
			if v > 0.86:
				a = 0.055 * (v - 0.86) / 0.14
			img.set_pixel(x, y, Color(0.85, 0.92, 0.88, a))
	_frost_tex = ImageTexture.create_from_image(img)
	return _frost_tex

## 扫描线贴图：1x4，黑线占 1 行。铺满屏幕后就是 VHS 的横向条纹。
static func scanline_texture() -> Texture2D:
	if _scan_tex != null:
		return _scan_tex
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for x in range(4):
		img.set_pixel(x, 3, Color(0, 0, 0, 0.20))
	_scan_tex = ImageTexture.create_from_image(img)
	return _scan_tex

## 给任意 Control 铺一层磨砂颗粒（不挡输入）。
static func add_frost(parent: Control, alpha := 0.9) -> TextureRect:
	var tr := TextureRect.new()
	tr.name = "Frost"
	tr.texture = frost_texture()
	tr.stretch_mode = TextureRect.STRETCH_TILE
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.modulate.a = alpha
	parent.add_child(tr)
	return tr

## 原始标题函数（保留供其他地方使用）
static func make_title(text: String, size := 46) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", BONE)
	l.add_theme_constant_override("outline_size", 0)
	l.add_theme_constant_override("line_spacing", 0)
	return l

## 左侧 2px 竖线，高 64px，信号色 70% 渐变到透明（档案页左侧装订线）
static func make_title_decor_line() -> TextureRect:
	var tr := TextureRect.new()
	tr.name = "TitleDecorLine"
	tr.custom_minimum_size = Vector2(2, 64)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.7),
		Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.0)])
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

## 大标题（展示字体、左右两段不同色调、入场动画与 VHS 闪烁）。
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

	# 入场动画（x - 14px, alpha 0 -> 原位，1.4s）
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

## 眉标：小号等宽、大写、字距拉开（终端里的字段名）
static func make_eyebrow(text: String) -> Label:
	var l := Label.new()
	l.text = _spaced(text.to_upper())
	l.add_theme_font_size_override("font_size", 11)
	var mono := mono_font(400)
	if mono != null:
		l.add_theme_font_override("font", mono)
	l.add_theme_color_override("font_color", EYEBROW_GOLD)
	l.add_theme_constant_override("outline_size", 0)
	return l

## 正文小块。wrap=true 时按容器宽度折行，给鸣谢页那种长署名行用。
static func make_body(text: String, size := 13, col: Color = BODY, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

## 按键名：信号色等宽小字（三栏按键表里的 "WASD"）
static func make_key(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", SIGNAL)
	var mono := mono_font(400)
	if mono != null:
		l.add_theme_font_override("font", mono)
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

## 主菜单的底：冷黑胶片底 + 极细经纬网格。
static func make_grid_backdrop(warm := Color(0.043, 0.052, 0.051)) -> TextureRect:
	var tr := TextureRect.new()
	tr.name = "GridBackdrop"
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.stretch_mode = TextureRect.STRETCH_TILE
	tr.texture = _grid_tex(warm)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr

static func _grid_tex(warm: Color) -> ImageTexture:
	# 32x32 的小图：底色 + 一条更亮的横线/竖线，平铺后就是细网格
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	img.fill(warm)
	var line := Color(warm.r + 0.014, warm.g + 0.017, warm.b + 0.016)
	for i in range(n):
		img.set_pixel(i, 0, line)
		img.set_pixel(0, i, line)
	return ImageTexture.create_from_image(img)

## 底部层级导航条：把已解锁的层级名平铺成一排小字
static func make_level_strip(names: Array, cur := 0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.name = "LevelStrip"
	h.add_theme_constant_override("separation", 26)
	var mono := mono_font(400)
	for i in range(names.size()):
		var l := Label.new()
		l.name = "Lv%d" % i
		l.text = str(names[i])
		l.add_theme_font_size_override("font_size", 12)
		if mono != null:
			l.add_theme_font_override("font", mono)
		var on := i == cur
		l.add_theme_color_override("font_color",
			SIGNAL if on else Color(SIGNAL_DIM.r, SIGNAL_DIM.g, SIGNAL_DIM.b, 0.82))
		h.add_child(l)
	return h

## 遥测行：左标签 + 右侧数值
static func make_stat_row(label: String, value: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var a := Label.new()
	a.name = "Key"
	a.text = _spaced(label.to_upper(), "")
	a.add_theme_font_size_override("font_size", 11)
	a.add_theme_color_override("font_color", SIGNAL_DIM)
	var mono := mono_font(400)
	if mono != null:
		a.add_theme_font_override("font", mono)
	a.custom_minimum_size = Vector2(150, 0)
	h.add_child(a)
	var b := Label.new()
	b.name = "Value"
	b.text = value
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", Color(0.88, 0.91, 0.88))
	if mono != null:
		b.add_theme_font_override("font", mono)
	h.add_child(b)
	return h

## 读数条：小标签 + 等宽数值 + 2px 信号条，宽度自适应。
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
	a.add_theme_color_override("font_color", Color(0.58, 0.65, 0.61))
	var mono := mono_font(400)
	if mono != null:
		a.add_theme_font_override("font", mono)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(a)
	var b := Label.new()
	b.name = "Value"
	b.text = value
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", Color(0.82, 0.89, 0.85))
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
	f.color = Color(SIGNAL.r, SIGNAL.g, SIGNAL.b, 0.72)
	f.custom_minimum_size = Vector2(0, 2)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.size_flags_stretch_ratio = r
	bar.add_child(f)
	var rest := ColorRect.new()
	rest.name = "Rest"
	rest.color = Color(0.16, 0.19, 0.18, 0.9)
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
			l.add_theme_color_override("font_color", Color(0.56, 0.62, 0.58))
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
	var tree := holder.get_tree()
	if tree == null:
		return
	# 重复启动（切语言 / 重开主菜单）时先把上一轮的 tween 掐掉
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

## 一条极细的分隔线
static func make_rule(w := 180.0, col := SIGNAL_DIM) -> ColorRect:
	var r := ColorRect.new()
	r.name = "Rule"
	r.color = Color(col.r, col.g, col.b, 0.55)
	r.custom_minimum_size = Vector2(w, 1)
	r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

## 档案条目：编号 + 标题 + 右侧状态，用于主菜单/设置页的分节。
static func make_index_row(index: String, title: String, state := "") -> HBoxContainer:
	var h := HBoxContainer.new()
	h.name = "IndexRow"
	h.add_theme_constant_override("separation", 10)
	var mono := mono_font(400)
	var n := Label.new()
	n.name = "Index"
	n.text = index
	n.add_theme_font_size_override("font_size", 11)
	n.add_theme_color_override("font_color", SIGNAL_DIM)
	if mono != null:
		n.add_theme_font_override("font", mono)
	n.custom_minimum_size = Vector2(30, 0)
	h.add_child(n)
	var t := Label.new()
	t.name = "Title"
	t.text = title
	t.add_theme_font_size_override("font_size", 13)
	t.add_theme_color_override("font_color", BONE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	if state != "":
		var s := Label.new()
		s.name = "State"
		s.text = state
		s.add_theme_font_size_override("font_size", 11)
		s.add_theme_color_override("font_color", SIGNAL_DIM)
		if mono != null:
			s.add_theme_font_override("font", mono)
		h.add_child(s)
	return h

## ---------------- Win95 / 参考图配色 ----------------
## 主菜单按参考图复刻：浅灰面板、深蓝标题栏、深蓝选中条。
## 这套只给主菜单和暂停菜单用，游戏内 HUD 仍走上面那套冷磷光色。
## 主菜单那扇 Win95 窗口的配色。数据源在 w95_kit 的 THEMES，
## 由 W95Kit.apply_theme 反过来写进这里（w95_kit preload 本文件，不能反向依赖）。
static var W95_FACE := Color(0.753, 0.753, 0.753)
static var W95_WHITE := Color(1.0, 1.0, 1.0)
static var W95_MID_LIGHT := Color(0.871, 0.871, 0.871)
static var W95_MID_DARK := Color(0.502, 0.502, 0.502)
static var W95_BLACK := Color(0.0, 0.0, 0.0)
static var W95_TITLE_A := Color(0.0, 0.0, 0.502)
static var W95_TITLE_B := Color(0.063, 0.239, 0.565)
static var W95_SEL := Color(0.0, 0.0, 0.502)
## 选中项上的文字色。不能复用 W95_WHITE：暗色/单色主题里 WHITE 是"凹陷底色"，
## 拿它当悬停文字会糊在选中条上看不见。
static var W95_HILITE := Color(1.0, 1.0, 1.0)

static func set_w95_palette(face: Color, white: Color, mid_light: Color,
		mid_dark: Color, ink: Color, title_a: Color, sel: Color, hilite: Color) -> void:
	W95_FACE = face
	W95_WHITE = white
	W95_MID_LIGHT = mid_light
	W95_MID_DARK = mid_dark
	W95_BLACK = ink
	W95_TITLE_A = title_a
	W95_TITLE_B = title_a.lightened(0.18)
	W95_SEL = sel
	W95_HILITE = hilite

## Win95 菜单项：无边框，悬停或获得焦点时深蓝底白字，左侧露一个 ▶。
## 文本前缀在两个状态间切换，宽字符会让文字跳一点——Win95 原版也这样。
static func w95_menu_item(text: String, cb: Callable, w := 300) -> Button:
	var b := Button.new()
	b.text = "   " + text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(w, 24)
	b.focus_mode = Control.FOCUS_ALL
	var f := display_font(400)
	if f != null:
		b.add_theme_font_override("font", f)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", W95_BLACK)
	b.add_theme_color_override("font_hover_color", W95_HILITE)
	b.add_theme_color_override("font_focus_color", W95_HILITE)
	b.add_theme_color_override("font_pressed_color", W95_HILITE)
	b.add_theme_color_override("font_hover_pressed_color", W95_HILITE)
	var flat := StyleBoxEmpty.new()
	var sel := StyleBoxFlat.new()
	sel.bg_color = W95_SEL
	sel.content_margin_left = 4.0
	sel.content_margin_right = 4.0
	b.add_theme_stylebox_override("normal", flat)
	b.add_theme_stylebox_override("disabled", flat)
	b.add_theme_stylebox_override("hover", sel)
	b.add_theme_stylebox_override("pressed", sel)
	b.add_theme_stylebox_override("focus", sel)
	b.mouse_entered.connect(func(): b.text = "▶ " + text)
	b.mouse_exited.connect(func(): b.text = "   " + text)
	b.focus_entered.connect(func(): b.text = "▶ " + text)
	b.focus_exited.connect(func(): b.text = "   " + text)
	b.pressed.connect(cb)
	return b

## Win95 标题栏的关闭叉：程序化生成的 px×px 像素图标（透明底，1px 对角十字）。
## 不走字体字形：像素字体缺 × 时会回退到系统符号字体，字形尺寸不受控，
## 12px 字号也能画到 16px 按钮之外。
static func w95_cross_tex(px := 9, col := W95_BLACK) -> ImageTexture:
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in range(px):
		img.set_pixel(i, i, col)
		img.set_pixel(px - 1 - i, i, col)
	return ImageTexture.create_from_image(img)

## Win95 小方块按钮（标题栏的 X、对话框的确定/取消）。
## text == "×" 时清空文字，改用 w95_cross_tex() 的像素叉。
static func w95_square_btn(text: String, cb: Callable, side := 16) -> Button:
	var is_cross := text == "×"
	var b := Button.new()
	b.text = "" if is_cross else text
	b.custom_minimum_size = Vector2(side, side)
	b.focus_mode = Control.FOCUS_NONE
	var f := display_font(400)
	if f != null:
		b.add_theme_font_override("font", f)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", W95_BLACK)
	b.add_theme_color_override("font_hover_color", W95_BLACK)
	b.add_theme_color_override("font_pressed_color", W95_BLACK)
	for st in ["normal", "hover", "pressed"]:
		# _btn_box 的 20px 左右边距是给宽按钮留的，方块按钮必须清零，
		# 否则最小宽度会被撑到 49px，叉就顶出 16px 的边框。
		var sb := _btn_box(W95_FACE, W95_BLACK, 1, st == "pressed")
		sb.content_margin_left = 0
		sb.content_margin_right = 0
		sb.content_margin_top = 0
		sb.content_margin_bottom = 0
		b.add_theme_stylebox_override(st, sb)
	if is_cross:
		b.icon = w95_cross_tex()
		b.expand_icon = false
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# 画布按 1.25 倍拉伸时线性过滤会把 1px 线糊成 2px，像素叉用最近邻。
		b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	b.pressed.connect(cb)
	return b

## Win95 按钮：浅灰底、深灰边、黑字。按下时反过来。
static func w95_button(text: String, cb: Callable, w := 120, h := 26) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, h)
	var f := display_font(400)
	if f != null:
		b.add_theme_font_override("font", f)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", W95_BLACK)
	b.add_theme_color_override("font_hover_color", W95_BLACK)
	b.add_theme_color_override("font_pressed_color", W95_BLACK)
	b.add_theme_color_override("font_focus_color", W95_BLACK)
	b.add_theme_stylebox_override("normal", _btn_box(W95_FACE, W95_MID_DARK, 1, false))
	b.add_theme_stylebox_override("hover", _btn_box(W95_MID_LIGHT, W95_MID_DARK, 1, false))
	b.add_theme_stylebox_override("pressed", _btn_box(W95_MID_LIGHT, W95_BLACK, 1, true))
	b.add_theme_stylebox_override("focus", _btn_box(W95_FACE, W95_MID_DARK, 1, false))
	b.pressed.connect(cb)
	return b
