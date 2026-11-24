extends Control
## VHS 摄像机取景器叠加层：四角取景框、REC 指示、时间码、磁带信息、扫描线。
##
## 为什么单独一个脚本：
##   主菜单、暂停、HUD 三处都要这一层，样式必须一致；
##   取景框是纯绘制，文字用子节点，两者混在一个类里最好维护。
##
## 用法：
##   const VhsOverlay := preload("res://scripts/ui/vhs_overlay.gd")
##   var vhs := VhsOverlay.new()
##   parent.add_child(vhs)          # 自动铺满父节点
##   vhs.set_footer("LEVEL 0 · ARCHIVE FEED")
##
## 所有输入穿透；不参与布局，父节点尺寸变化时自动重绘。

const MS := preload("res://scripts/ui/menu_style.gd")

## 总开关。默认关：扫描线 + REC + 时间码 + 滚动亮带是一整套"低画质录像"的观感，
## 画面被它糊了一层之后，墙面的裂纹、地上的纸团都看不清。
## 想要老录像的味道时把它打开，其余字段一起生效。
@export var enabled := false
## 取景框内缩与臂长（像素）
@export var inset := 16.0
@export var arm := 26.0
## 是否显示 REC 与时间码
@export var show_rec := false
## 是否显示右上角的机型信息
@export var show_meta := false
## 是否显示底部左右两角的页脚
@export var show_footer := false
## 扫描线强度（0 关闭）
@export var scanline_alpha := 0.0
## 缓慢下移的磁头亮带
@export var show_roll := false
## 右下角的电池格与 AUTO 标记。参考图的主菜单没有，默认关掉。
@export var show_batt := false

var _rec_dot: ColorRect
var _rec_lbl: Label
var _tc_lbl: Label
var _meta_lbl: Label
var _foot_lbl: Label
var _batt: Control
var _roll: TextureRect
var _t := 0.0
var _blink := 0.0
var _rec_on := true

func _ready() -> void:
	name = "VhsOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not enabled:
		visible = false
		set_process(false)
		return
	# 扫描线铺满
	var scan := TextureRect.new()
	scan.name = "Scanlines"
	scan.texture = MS.scanline_texture()
	scan.stretch_mode = TextureRect.STRETCH_TILE
	scan.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scan.modulate.a = scanline_alpha
	add_child(scan)
	# 缓慢下移的亮带：录像带磁头切换的那一道
	_roll = TextureRect.new()
	_roll.name = "Roll"
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([
		Color(0.82, 0.90, 0.86, 0.0),
		Color(0.82, 0.90, 0.86, 0.055),
		Color(0.82, 0.90, 0.86, 0.0),
	])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.0, 0.0)
	gt.fill_to = Vector2(0.0, 1.0)
	gt.width = 8
	gt.height = 96
	_roll.texture = gt
	_roll.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_roll.stretch_mode = TextureRect.STRETCH_SCALE
	_roll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_roll.size = Vector2(1280, 96)
	_roll.position = Vector2(0, -120)
	_roll.visible = show_roll
	add_child(_roll)
	# REC 点 + 时间码（左上）
	_rec_dot = ColorRect.new()
	_rec_dot.name = "RecDot"
	_rec_dot.color = MS.REC_RED
	_rec_dot.size = Vector2(7, 7)
	_rec_dot.position = Vector2(inset + 4, inset + 8)
	_rec_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rec_dot)
	_rec_lbl = _mk_label("REC", 10, MS.REC_RED, inset + 17, inset + 3)
	_rec_lbl.name = "RecLabel"
	_tc_lbl = _mk_label("00:00:00", 10, Color(0.86, 0.90, 0.87, 0.82), inset + 50, inset + 3)
	_tc_lbl.name = "Timecode"
	_rec_dot.visible = show_rec
	_rec_lbl.visible = show_rec
	_tc_lbl.visible = show_rec
	_layout_top_row()
	# 右上：机型信息
	_meta_lbl = _mk_label("M.E.G. FIELD CAM 01", 9, Color(0.72, 0.80, 0.75, 0.72), 0, inset + 3)
	_meta_lbl.name = "Meta"
	_meta_lbl.visible = show_meta
	_meta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_meta_lbl.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_meta_lbl.offset_left = -260
	_meta_lbl.offset_right = -inset
	_meta_lbl.offset_top = inset + 3
	_meta_lbl.offset_bottom = inset + 18
	# 左下：层级 / 频道
	_foot_lbl = _mk_label("", 9, Color(0.72, 0.80, 0.75, 0.66), inset + 2, 0)
	_foot_lbl.name = "Footer"
	_foot_lbl.visible = show_footer
	_foot_lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_foot_lbl.offset_left = inset + 2
	_foot_lbl.offset_top = -inset - 38
	_foot_lbl.offset_right = inset + 420
	_foot_lbl.offset_bottom = -inset - 23
	# 右下：电量格 + AUTO
	_batt = Control.new()
	_batt.name = "Battery"
	_batt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_batt.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_batt.offset_left = -inset - 96
	_batt.offset_top = -inset - 16
	_batt.offset_right = -inset - 2
	_batt.offset_bottom = -inset - 4
	add_child(_batt)
	var auto_lbl := _mk_label("AUTO", 9, Color(0.72, 0.80, 0.75, 0.66), 0, 0)
	auto_lbl.name = "Auto"
	auto_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	auto_lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	auto_lbl.offset_left = -inset - 44
	auto_lbl.offset_top = -inset - 32
	auto_lbl.offset_right = -inset - 2
	auto_lbl.offset_bottom = -inset - 20
	auto_lbl.visible = show_batt
	_batt.visible = show_batt
	resized.connect(queue_redraw)
	_layout_battery()

func _mk_label(text: String, size: int, col: Color, x: float, y: float) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	var mono := MS.mono_font(400)
	if mono != null:
		l.add_theme_font_override("font", mono)
	l.position = Vector2(x, y)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l

## 时间码紧跟状态字之后：REC / PAUSE / EJECT / ARCHIVE 宽度差很多，
## 固定 x 会让长状态字压到时间码上（"ARCHIVB 00:00:07" 那种）。
func _layout_top_row() -> void:
	if _rec_lbl == null or _tc_lbl == null:
		return
	var w := maxf(28.0, _rec_lbl.get_minimum_size().x + 10.0)
	_tc_lbl.position.x = _rec_lbl.position.x + w

func _layout_battery() -> void:
	if _batt == null:
		return
	for c in _batt.get_children():
		c.queue_free()
	# 四格电量：三格实心、一格空
	for i in range(4):
		var r := ColorRect.new()
		r.name = "Cell%d" % i
		r.color = Color(0.78, 0.85, 0.81, 0.72) if i < 3 else Color(0.78, 0.85, 0.81, 0.18)
		r.size = Vector2(16, 8)
		r.position = Vector2(float(i) * 19.0, 0)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_batt.add_child(r)
	var cap := ColorRect.new()
	cap.color = Color(0.78, 0.85, 0.81, 0.5)
	cap.size = Vector2(2, 4)
	cap.position = Vector2(77, 2)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_batt.add_child(cap)

## 页脚文字：HUD 里放当前层级，菜单里放档案编号。
func set_footer(text: String) -> void:
	if _foot_lbl != null:
		_foot_lbl.text = text

func set_meta_text(text: String) -> void:
	if _meta_lbl != null:
		_meta_lbl.text = text

## 菜单里暂停时把 REC 熄灭（磁带停了），HUD 里保持常亮。
## label_text 为空时按开关自动取 REC / PAUSE；死亡、鸣谢这类状态
## 需要"EJECT / ARCHIVE"这种更贴切的字样，由调用方传进来。
func set_recording(on: bool, label_text := "") -> void:
	_rec_on = on
	if _rec_lbl != null:
		if label_text != "":
			_rec_lbl.text = label_text
		else:
			_rec_lbl.text = "REC" if on else "PAUSE"
		_rec_lbl.add_theme_color_override("font_color", MS.REC_RED if on else MS.SIGNAL_DIM)
	if _rec_dot != null:
		_rec_dot.color = MS.REC_RED if on else Color(MS.SIGNAL_DIM.r, MS.SIGNAL_DIM.g, MS.SIGNAL_DIM.b, 0.4)
	_layout_top_row()

func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	_blink += delta
	# 时间码按秒走，REC 点每 0.9 秒灭 0.35 秒
	if _tc_lbl != null:
		var total := int(_t)
		_tc_lbl.text = "%02d:%02d:%02d" % [total / 3600, (total / 60) % 60, total % 60]
	if _rec_dot != null:
		var on := _rec_on and fmod(_blink, 0.9) < 0.55
		_rec_dot.color.a = 1.0 if on else 0.18
	# 亮带：每 7 秒从画面上方滚到下方
	if show_roll and _roll != null:
		var vh := size.y
		if vh > 0.0:
			var ph := fmod(_t, 7.0) / 7.0
			_roll.position = Vector2(0, -96.0 + ph * (vh + 192.0))
			_roll.size = Vector2(size.x, 96.0)

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var col := Color(0.80, 0.88, 0.83, 0.42)
	var thin := Color(0.80, 0.88, 0.83, 0.16)
	var i := inset
	var a := arm
	# 四角取景框
	draw_line(Vector2(i, i), Vector2(i + a, i), col, 1.0)
	draw_line(Vector2(i, i), Vector2(i, i + a), col, 1.0)
	draw_line(Vector2(w - i, i), Vector2(w - i - a, i), col, 1.0)
	draw_line(Vector2(w - i, i), Vector2(w - i, i + a), col, 1.0)
	draw_line(Vector2(i, h - i), Vector2(i + a, h - i), col, 1.0)
	draw_line(Vector2(i, h - i), Vector2(i, h - i - a), col, 1.0)
	draw_line(Vector2(w - i, h - i), Vector2(w - i - a, h - i), col, 1.0)
	draw_line(Vector2(w - i, h - i), Vector2(w - i, h - i - a), col, 1.0)
	# 四边中点刻度：取景器用来对中心的那四道短线
	var c := Vector2(w * 0.5, h * 0.5)
	draw_line(Vector2(c.x, i), Vector2(c.x, i + 7.0), thin, 1.0)
	draw_line(Vector2(c.x, h - i), Vector2(c.x, h - i - 7.0), thin, 1.0)
	draw_line(Vector2(i, c.y), Vector2(i + 7.0, c.y), thin, 1.0)
	draw_line(Vector2(w - i, c.y), Vector2(w - i - 7.0, c.y), thin, 1.0)
	# 顶部信息条：一条极淡的底，让白字在亮画面上也能读
	draw_rect(Rect2(Vector2(i, i + 14), Vector2(w - i * 2.0, 1)), thin)
	draw_rect(Rect2(Vector2(i, h - i - 18), Vector2(w - i * 2.0, 1)), thin)
	# 上下各压一层很薄的暗带：后室全是亮黄墙，白字直接压上去会消失。
	# 56px 内从 16% 渐隐到 3%，像取景器的遮光罩，不会变成两条黑杠。
	for k in range(7):
		var al := 0.16 - 0.021 * float(k)
		draw_rect(Rect2(0, float(k) * 8.0, w, 8.0), Color(0, 0, 0, al))
		draw_rect(Rect2(0, h - 8.0 - float(k) * 8.0, w, 8.0), Color(0, 0, 0, al))
