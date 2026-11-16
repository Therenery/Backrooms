extends CanvasLayer
## 三段式新手引导（首次进入 Level 0 时出现，整个游戏只此一次）。
##   1. 移动与环顾：走几步 + 转视角
##   2. 拾取与查看：对准物品按交互键拾取，再打开背包看一眼
##   3. 寻找切出点：找到墙上明灭闪烁的暗块并走进去
## 每段淡入文字，段落切换有提示音。F1 随时跳过；
## 设置里可整体关闭（Settings.tutorial，关掉也算看过）。
## 完成或跳过都写 user://tutorial_seen.flag，之后不再出现。

const TUTO_PATH := "user://tutorial_seen.flag"

## 走动距离（米）与视角累积幅度（像素）的过关阈值
const WALK_NEED := 6.0
const LOOK_NEED := 500.0
## 靠近切出点多少米给"就在附近"的加强提示
const NEAR_TEAR_M := 8.0

var main: Node = null
var active := false
var stage := 0

var box: VBoxContainer
var lbl: Label
var skip_lbl: Label
## 第 3 段的方位读数：只在切出点 16m 内出现，随视角实时更新。
## 光有"找闪动暗块"不够——后室走廊四面一样，玩家需要知道往哪转。
var dir_lbl: Label

var _walked := 0.0
var _looked := 0.0
var _last_pos := Vector3.INF
var _inv_base := 0        # 阶段 2 开始时的物品总数
var _picked := false
var _near_hinted := false
var _dir_tick := 0.0
var _dir_text := ""

func _ready() -> void:
	layer = 12
	var root := Control.new()
	root.name = "TutorialRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	box = VBoxContainer.new()
	box.name = "Box"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	lbl = Label.new()
	lbl.name = "Text"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 19)
	lbl.add_theme_color_override("font_color", Color(0.95, 0.92, 0.82, 0.96))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 6)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lbl)
	skip_lbl = Label.new()
	skip_lbl.name = "Skip"
	skip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	skip_lbl.add_theme_font_size_override("font_size", 12)
	skip_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.45))
	skip_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	skip_lbl.add_theme_constant_override("outline_size", 4)
	skip_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(skip_lbl)
	dir_lbl = Label.new()
	dir_lbl.name = "Dir"
	dir_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dir_lbl.add_theme_font_size_override("font_size", 12)
	dir_lbl.add_theme_color_override("font_color", Color(0.78, 0.92, 0.84, 0.88))
	dir_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	dir_lbl.add_theme_constant_override("outline_size", 4)
	dir_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dir_lbl.visible = false
	box.add_child(dir_lbl)
	# 挂在底部中央：快捷栏上方、拾取提示之下（拾取提示在 -116，行进提示在 -170）
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.offset_left = -420.0
	box.offset_right = 420.0
	box.offset_top = -84.0
	box.offset_bottom = -196.0
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.modulate.a = 0.0
	visible = false

## 尝试开始引导。main 用来查 inventory_ui 的开合状态。
func try_start(game_main: Node) -> void:
	main = game_main
	if FileAccess.file_exists(TUTO_PATH):
		return
	# 设置里关了引导：视为已看过，不再出现
	if not Settings.tutorial:
		_mark_seen()
		return
	active = true
	stage = 0
	visible = true
	_show_stage(_stage_text())
	# 第 3 段的完成判定：走进切出点 = 换层。Game.level_entered 在
	# _load_level 里触发，这里只需要等。
	if not _lvl_sig_connected:
		Game.level_entered.connect(_on_level_entered)
		_lvl_sig_connected = true

var _lvl_sig_connected := false

func _on_level_entered(_id: String) -> void:
	if active and stage == 2:
		_advance()

func _mark_seen() -> void:
	var f := FileAccess.open(TUTO_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string("seen")

func _stage_text() -> String:
	match stage:
		0: return L.t("tuto_stage1")
		1: return L.tf("tuto_stage2", [Settings.bind_text("interact")])
		2: return L.t("tuto_stage3")
		_: return ""

func _show_stage(text: String) -> void:
	lbl.text = text
	skip_lbl.text = L.t("tuto_skip")
	var tw := create_tween()
	tw.tween_property(box, "modulate:a", 1.0, 0.7)
	Audio.play_ui("click")

func _swap_text(text: String) -> void:
	# 同一段内的文字补充：先淡出再淡入，不响段落音
	var tw := create_tween()
	tw.tween_property(box, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func(): lbl.text = text)
	tw.tween_property(box, "modulate:a", 1.0, 0.4)

func _advance() -> void:
	Audio.play_ui("confirm")
	stage += 1
	if stage >= 3:
		_finish()
		return
	_picked = false
	_near_hinted = false
	_dir_text = ""
	if dir_lbl != null:
		dir_lbl.visible = false
		dir_lbl.text = ""
	if stage == 1:
		_inv_base = _inv_total()
	_show_stage(_stage_text())

func _finish() -> void:
	if not active:
		return
	active = false
	Audio.play_ui("confirm")
	_mark_seen()
	if dir_lbl != null:
		dir_lbl.visible = false
	var tw := create_tween()
	if L.t("tuto_done") != "tuto_done":
		lbl.text = L.t("tuto_done")
		tw.tween_property(box, "modulate:a", 1.0, 0.4)
		tw.tween_interval(2.6)
	tw.tween_property(box, "modulate:a", 0.0, 0.8)
	tw.tween_callback(func(): visible = false)

func _inv_total() -> int:
	var p = get_tree().get_first_node_in_group("player")
	if p == null or not "inv" in p:
		return 0
	var n := 0
	for s in p.get_inventory():
		n += int(s.get("n", 0))
	return n

func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_F1:
		get_viewport().set_input_as_handled()
		_finish()
		return
	if stage == 0 and event is InputEventMouseMotion:
		_looked += absf(event.relative.x) + absf(event.relative.y)

func _process(delta: float) -> void:
	if not active:
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	# 走动距离
	if _last_pos != Vector3.INF:
		var d: Vector3 = p.global_position - _last_pos
		d.y = 0.0
		_walked += d.length()
	_last_pos = p.global_position

	match stage:
		0:
			# 移动与环顾：既走又看才算过关
			if _walked >= WALK_NEED and _looked >= LOOK_NEED:
				_advance()
		1:
			# 拾取与查看：先捡到东西，再开一次背包
			if not _picked and _inv_total() > _inv_base:
				_picked = true
				var inv_open := false
				if main != null and main.get("inventory_ui") != null:
					inv_open = main.inventory_ui.is_open()
				if inv_open:
					_advance()
				else:
					_swap_text(L.tf("tuto_stage2b", [Settings.bind_text("inventory")]))
			elif _picked and main != null and main.get("inventory_ui") != null \
					and main.inventory_ui.is_open():
				_advance()
		2:
			# 寻找切出点：靠近给加强提示，走进去（换层）即完成
			var lvl = get_tree().get_first_node_in_group("level")
			if lvl != null and lvl.has_method("nearest_tear"):
				var t = lvl.nearest_tear(p.global_position)
				var td := 1e9
				if t != null and is_instance_valid(t):
					td = p.global_position.distance_to(t.global_position)
				if t != null and is_instance_valid(t) \
						and td < NEAR_TEAR_M and not _near_hinted:
					_near_hinted = true
					_swap_text(L.t("tuto_stage3b"))
				_tick_dir_hint(p, t, td)

## 方位读数每 0.25 秒刷一次，只在 16m 内显示。
## 用"前方/左前/…"这种文字方位，不用一个箭头：后室的走廊没有可参照的方向标，
## 文字方位配合 noclip 的定位音，足够把人带到暗块前。
func _tick_dir_hint(p, t, dist: float) -> void:
	if dir_lbl == null:
		return
	_dir_tick -= get_process_delta_time()
	if _dir_tick > 0.0:
		return
	_dir_tick = 0.25
	if t == null or not is_instance_valid(t) or dist > 16.0:
		dir_lbl.visible = false
		_dir_text = ""
		return
	var key := _dir_word(p, t.global_position)
	var txt := L.tf("tuto_dir_fmt", [L.t(key), int(round(dist))])
	if txt != _dir_text:
		_dir_text = txt
		dir_lbl.text = txt
	dir_lbl.visible = true

func _dir_word(p, pos: Vector3) -> String:
	var fwd: Vector3 = p.get_camera_forward()
	fwd.y = 0.0
	var to: Vector3 = pos - p.global_position
	to.y = 0.0
	if fwd.length() < 0.01 or to.length() < 0.01:
		return "tuto_dir_f"
	# signed_angle_to 绕 UP：正值是逆时针，也就是左手边
	var ang := rad_to_deg(fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP))
	var a := absf(ang)
	if a < 22.5:
		return "tuto_dir_f"
	if a < 67.5:
		return "tuto_dir_fl" if ang > 0.0 else "tuto_dir_fr"
	if a < 112.5:
		return "tuto_dir_l" if ang > 0.0 else "tuto_dir_r"
	if a < 157.5:
		return "tuto_dir_bl" if ang > 0.0 else "tuto_dir_br"
	return "tuto_dir_b"
