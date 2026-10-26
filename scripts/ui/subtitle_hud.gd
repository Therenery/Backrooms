extends Control
## 字幕渲染层：只在 SubtitleFeed 开启时实例化。
## 逻辑（开关、方向、语言）在 SubtitleFeed；这里只负责右下角三行与淡出。

const LIFE := 3.0          ## 一条字幕停留多久开始淡出
const FADE := 0.45
const DEDUPE_MS := 2000    ## 同一事件这个窗口内重复触发只刷新，不叠行
const MAX_ROWS := 3
const FONT_SIZE := 15

var rows: Array[Dictionary] = []
var _box: VBoxContainer

func _ready() -> void:
	name = "SubtitleHud"
	# CanvasLayer 不是 Control，根节点没有可继承的矩形：直接按视口尺寸摆。
	# （用全屏 anchors 会在 _ready 里和手动 size 打架，Godot 会警告并覆盖。）
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)
	_box = VBoxContainer.new()
	_box.alignment = BoxContainer.ALIGNMENT_END
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override("separation", 4)
	margin.add_child(_box)

func _fit_viewport() -> void:
	size = get_viewport_rect().size

## 推入一条字幕。key 用于 2 秒内去重，text 是当前语言的事件名。
func push(key: String, text: String, arrow: String) -> void:
	var now := Time.get_ticks_msec()
	for i in range(rows.size()):
		var r: Dictionary = rows[i]
		if str(r["key"]) == key and now - int(r["last_ms"]) <= DEDUPE_MS:
			_refresh(r, text, arrow)
			return
	while rows.size() >= MAX_ROWS:
		_drop(rows[0])
	var row := _make_row(key, text, arrow)
	row["last_ms"] = now
	rows.append(row)
	_start_life(row)

## 语言切换后把已经显示的行改成新语言，方向不动。
func refresh_language() -> void:
	for r in rows:
		var lab: Label = r["label"]
		if is_instance_valid(lab):
			lab.text = str(r["arrow"]) + " " + L.t(str(r["key"]))

func count() -> int:
	return rows.size()

func last_text() -> String:
	if rows.is_empty():
		return ""
	var lab: Label = rows[rows.size() - 1]["label"]
	return lab.text if is_instance_valid(lab) else ""

func _make_row(key: String, text: String, arrow: String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.02, 0.025, 0.62)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	panel.add_theme_stylebox_override("panel", sb)
	var lab := Label.new()
	lab.text = arrow + " " + text
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.add_theme_font_size_override("font_size", FONT_SIZE)
	lab.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	lab.add_theme_constant_override("outline_size", 3)
	lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	lab.autowrap_mode = TextServer.AUTOWRAP_OFF
	panel.add_child(lab)
	_box.add_child(panel)
	return {"key": key, "panel": panel, "label": lab, "arrow": arrow,
		"last_ms": 0, "tween": null}

func _refresh(r: Dictionary, text: String, arrow: String) -> void:
	r["arrow"] = arrow
	r["last_ms"] = Time.get_ticks_msec()
	var lab: Label = r["label"]
	if is_instance_valid(lab):
		lab.text = arrow + " " + text
	var panel: Control = r["panel"]
	if is_instance_valid(panel):
		panel.modulate.a = 1.0
		_kill_tween(r)
		_start_life(r)

func _start_life(r: Dictionary) -> void:
	var panel: Control = r["panel"]
	if not is_instance_valid(panel):
		return
	var tw := create_tween()
	tw.tween_interval(LIFE)
	tw.tween_property(panel, "modulate:a", 0.0, FADE)
	tw.tween_callback(_drop.bind(r))
	r["tween"] = tw

func _kill_tween(r: Dictionary) -> void:
	var tw = r.get("tween")
	if tw is Tween and (tw as Tween).is_valid():
		(tw as Tween).kill()
	r["tween"] = null

func _drop(r: Dictionary) -> void:
	_kill_tween(r)
	var panel: Control = r["panel"]
	var idx := rows.find(r)
	if idx >= 0:
		rows.remove_at(idx)
	if is_instance_valid(panel):
		panel.queue_free()
