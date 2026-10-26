extends Control
## HUD 的圆形弧形仪表（参考网页原型的左下角样式）。
##
## 外观：一圈开口的**背景弧** + 一段按百分比填充的**前景弧**（粗线，圆头），
## 中间放图标/数值，弧的右侧接一条**细长条**（次要数值，比如体力）。
##
## 为什么不烘焙成场景：这是**纯绘制**控件，没有子节点可编辑。
## 它的"内容"是 _draw() 里的弧线参数，做成 @export 变量就能在编辑器里调。
##
## 用法：
##   var g := HudGauge.new()
##   g.setup(Color(0.9,0.3,0.3), "❤")     # 主色 + 图标
##   g.value = 0.72                        # 0..1
##   g.bar_value = 0.4                     # 细长条（<0 表示不显示）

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
	_icon_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	_icon_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon_lbl)
	# 数值（弧下方，小号等宽感觉）
	_text_lbl = Label.new()
	_text_lbl.name = "Value"
	_text_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text_lbl.add_theme_font_size_override("font_size", 11)
	_text_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.62))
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
	# 背景弧（暗淡）
	draw_arc(c, radius, a0, a0 + sweep, 48, Color(1, 1, 1, 0.13), ring_w, true)
	# 前景弧（按数值）
	if _value > 0.001:
		draw_arc(c, radius, a0, a0 + sweep * _value, 48, main_color, ring_w, true)
	# 细长条：弧右侧一条水平线
	if show_bar and _bar_value >= 0.0:
		var x0 := radius * 2.0 + 8.0
		var y := radius
		draw_line(Vector2(x0, y), Vector2(x0 + bar_len, y), Color(1, 1, 1, 0.13), bar_w, true)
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
