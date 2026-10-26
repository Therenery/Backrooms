extends Node
## 开发用：统计鼠标事件走到了哪一层（_input vs _unhandled_input）。
## 只在 shot_helper 的鼠标自检里临时挂上。

var in_count := 0
var unhandled_count := 0
var gui_count := 0

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		in_count += 1

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		unhandled_count += 1

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		pass

func report() -> String:
	return "_input=%d _unhandled=%d" % [in_count, unhandled_count]
