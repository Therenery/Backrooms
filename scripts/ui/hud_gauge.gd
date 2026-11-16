extends Control
## HUD 的圆形弧形仪表（取景器读数盘）。
##
## 外观：一圈开口的**背景弧** + 一段按百分比填充的**前景弧**（粗线，圆头），
## 中间放图标/数值，弧的右侧接一条**细长条**（次要数值，比如体力）。
## 外圈补 12 道刻度与一层极淡的底盘，读数更像设备，少一点塑料圆环味。
##
## 为什么不烘焙成场景：这是**纯绘制**控件，没有子节点可编辑。
## 它的"内容"是 _draw() 里的弧线参数，做成 @export 变量就能在编辑器里调。
##
## 用法：
##   var g := HudGauge.new()
##   g.setup(Color(0.9,0.3,0.3), "❤")     # 主色 + 图标
##   g.value = 0.72                        # 0..1
##   g.bar_value = 0.4                     # 细长条（<0 表示不显示）

const MS := preload("res://scripts/ui/menu_style.gd")

@export var main_color := Color(0.85, 0.3, 0.3)
@export var icon := ""
@export var ring_w := 5.0          # 弧线粗细
@export var radius := 21.0         # 弧半径
@export var show_bar := true       # 是否画右侧细长条
@export var bar_len := 54.0
@export var bar_w := 5.0

var _value := 1.0
var _bar_value := -1.0
var _icon_lbl: Label
var _text_lbl: Label

## 0..1 的主数值
var value: float:
	get:
		return _value
	set(v):
		_value = clampf(v, 0.0, 1.0)
		queue_redraw()

## 0..1 的次数值（细长条）；设成负数就不画
var bar_value: float:
	get:
		return _bar_value
	set(v):
		_bar_value = v
		queue_redraw()

func setup(col: Color, ic: String) -> void:
	main_color = col
	icon = ic
	queue_redraw()

func _ready() -> void:
	# 图标（弧中心）
	_icon_lbl = Label.new()
	_icon_lbl.name = "Icon"
	_icon_lbl.text = icon
	_icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_icon_lbl.add_theme_font_size_override("font_size", 16)
	_icon_lbl.add_theme_color_override("font_color", Color(0.94, 0.98, 0.95, 0.92))
	var sf := MS.system_font(600)
	if sf != null:
		_icon_lbl.add_theme_font_override("font", sf)
	_icon_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon_lbl)
	# 数值（弧下方，小号等宽感觉）
	_text_lbl = Label.new()
	_text_lbl.name = "Value"
	_text_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text_lbl.add_theme_font_size_override("font_size", 10)
	_text_lbl.add_theme_color_override("font_color", Color(0.80, 0.88, 0.83, 0.75))
	var mono := MS.mono_font(500)
	if mono != null:
		_text_lbl.add_theme_font_override("font", mono)
	_text_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_text_lbl)
	_text_lbl.position = Vector2(0, radius * 2.0 + 1.0)
	_text_lbl.size = Vector2(radius * 2.0, 14)
	_icon_lbl.position = Vector2(0, 0)
	_icon_lbl.size = Vector2(radius * 2.0, radius * 2.0)
	custom_minimum_size = Vector2(radius * 2.0 + (bar_len + 10.0 if show_bar else 0.0), radius * 2.0 + 16.0)

func _draw() -> void:
	var c := Vector2(radius, radius)
	# 弧从 135° 起、扫 270°（开口在右下，和参考图一致）
	var a0 := deg_to_rad(135.0)
	var sweep := deg_to_rad(270.0)
	# 底盘：极淡的一层冷黑，让仪表从亮墙面上分离出来
	draw_circle(c, radius + 5.0, Color(0.02, 0.03, 0.03, 0.34))
	# 外圈刻度：12 道 1px 短线，像镜头上的光圈刻度
	for i in range(12):
		var ang := a0 + sweep * (float(i) / 11.0)
		var d0 := radius + 5.0
		var d1 := radius + (8.0 if i % 3 == 0 else 6.5)
		var tc := Color(0.72, 0.80, 0.75, 0.42 if i % 3 == 0 else 0.22)
		draw_line(c + Vector2(cos(ang), sin(ang)) * d0,
			c + Vector2(cos(ang), sin(ang)) * d1, tc, 1.0, true)
	# 背景弧（暗淡）
	draw_arc(c, radius, a0, a0 + sweep, 48, Color(0.70, 0.78, 0.73, 0.14), ring_w, true)
	# 前景弧（按数值）；先铺一层更宽的低透明度弧当柔光
	if _value > 0.001:
		draw_arc(c, radius, a0, a0 + sweep * _value, 48,
			Color(main_color.r, main_color.g, main_color.b, 0.18), ring_w + 5.0, true)
		draw_arc(c, radius, a0, a0 + sweep * _value, 48, main_color, ring_w, true)
		# 弧端的小亮点，读数像有个游标停在上面
		var ea := a0 + sweep * _value
		draw_circle(c + Vector2(cos(ea), sin(ea)) * radius, 2.2, main_color.lightened(0.35))
	# 细长条：弧右侧一条水平线
	if show_bar and _bar_value >= 0.0:
		var x0 := radius * 2.0 + 8.0
		var y := radius
		draw_line(Vector2(x0, y), Vector2(x0 + bar_len, y), Color(0.70, 0.78, 0.73, 0.14), bar_w, true)
		# 中点刻度
		draw_line(Vector2(x0 + bar_len * 0.5, y - 3.0), Vector2(x0 + bar_len * 0.5, y + 3.0),
			Color(0.70, 0.78, 0.73, 0.28), 1.0, true)
		if _bar_value > 0.001:
			# 条的颜色用主色的亮版，和弧呼应
			var bc := main_color.lightened(0.35)
			draw_line(Vector2(x0, y), Vector2(x0 + bar_len * _bar_value, y), bc, bar_w, true)

## 同时更新弧和条，并刷新数值文本
func set_values(main: float, bar: float = -1.0, label := "") -> void:
	_value = clampf(main, 0.0, 1.0)
	_bar_value = bar
	if _text_lbl != null:
		_text_lbl.text = label
	queue_redraw()
