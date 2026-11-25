extends Control
class_name W95Panel
## Win95 风格面板：1px 黑外框 + 2px 凸起/凹陷边 + 浅灰面板。
##
## 自绘而不是用 StyleBoxFlat：Win95 的边框四边颜色不一样（左上是白高光、
## 右下是深灰阴影），StyleBoxFlat 只能给一个 border_color。
## sunken 为真时画成凹陷（输入框、列表区），假时画成凸起（窗口、按钮）。

@export var sunken := false
@export var face := Color(0.753, 0.753, 0.753)
## 四色斜角由主题决定：Win95 是白高光，深色/单色主题要跟着换成对应亮度。
@export var hi := Color(1, 1, 1)
@export var mid_light := Color(0.871, 0.871, 0.871)
@export var mid_dark := Color(0.502, 0.502, 0.502)
@export var line := Color(0, 0, 0)

func _ready() -> void:
	resized.connect(queue_redraw)

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 4.0 or h < 4.0:
		return
	var white := hi
	var black := line
	var tl1 := mid_dark if sunken else white
	var br1 := white if sunken else black
	var tl2 := black if sunken else mid_light
	var br2 := mid_light if sunken else mid_dark
	draw_rect(Rect2(0, 0, w, 1), tl1, true)
	draw_rect(Rect2(0, 0, 1, h), tl1, true)
	draw_rect(Rect2(0, h - 1, w, 1), br1, true)
	draw_rect(Rect2(w - 1, 0, 1, h), br1, true)
	draw_rect(Rect2(1, 1, w - 2, 1), tl2, true)
	draw_rect(Rect2(1, 1, 1, h - 2), tl2, true)
	draw_rect(Rect2(1, h - 2, w - 2, 1), br2, true)
	draw_rect(Rect2(w - 2, 1, 1, h - 2), br2, true)
	draw_rect(Rect2(2, 2, w - 4, h - 4), face, true)
