extends CanvasLayer
## 书写/阅读界面：纸条、便签、笔记本。
## call_group("ui", "open_writer", {mode, text?}) 打开。
## mode: paper（写完得到物品）/ sticky（贴墙）/ notebook（存档笔记本）/ read（只读）

var panel: PanelContainer
var title_lbl: Label
var line_edit: LineEdit
var text_edit: TextEdit
var hint_lbl: Label
var ok_btn: Button
var cur_mode := ""
var cur_payload := {}

## 笔记本按存档隔离：不同世界的笔记互不覆盖
func _notebook_path() -> String:
	var wname := Game.world_name.strip_edges()
	if wname == "":
		wname = "world"
	return "user://notebook_" + wname.validate_filename() + ".txt"

func _ready() -> void:
	add_to_group("ui")
	layer = 97
	visible = false
	# 场景里已经有搭好的节点树 -> 直接引用（可视化编辑）；否则代码生成
	if get_node_or_null("Panel") != null:
		_bind_scene()
	else:
		_build()
	# 信号统一在两条路径汇合后连接：场景已有的按钮不走动态创建分支
	_wire_buttons()
	_apply_lang()
	L.language_changed.connect(_apply_lang)

## 占位符与按钮文案统一走语言表；场景文件里不写死中文。
func _apply_lang() -> void:
	if line_edit != null:
		line_edit.placeholder_text = L.t("writer_placeholder")
	if ok_btn != null:
		ok_btn.text = L.t("confirm")
	var cancel := panel.get_node_or_null("VBox/Row/CancelBtn") as Button if panel != null else null
	if cancel != null:
		cancel.text = L.t("cancel")

## 场景版与代码生成版共用：按钮存在就连，避免某一分支漏接
func _wire_buttons() -> void:
	if ok_btn != null and not ok_btn.pressed.is_connected(_on_ok):
		ok_btn.pressed.connect(_on_ok)
	var cancel := panel.get_node_or_null("VBox/Row/CancelBtn") as Button
	if cancel != null and not cancel.pressed.is_connected(_on_cancel):
		cancel.pressed.connect(_on_cancel)

## 引用 scenes/ui/writer_ui.tscn 里已有的节点
func _bind_scene() -> void:
	panel = $Panel
	title_lbl = $Panel/VBox/Title
	hint_lbl = $Panel/VBox/Hint
	line_edit = $Panel/VBox/LineEdit
	text_edit = $Panel/VBox/TextEdit
	ok_btn = $Panel/VBox/Row/OkBtn

func _build() -> void:
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	panel = PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-260, -170)
	panel.custom_minimum_size = Vector2(520, 340)
	add_child(panel)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.12, 0.13)
	sb.border_color = Color(0.5, 0.47, 0.4)
	sb.border_width_bottom = 2
	sb.border_width_top = 2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.name = "VBox"
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	title_lbl = Label.new()
	title_lbl.name = "Title"
	title_lbl.add_theme_font_size_override("font_size", 18)
	vb.add_child(title_lbl)
	hint_lbl = Label.new()
	hint_lbl.name = "Hint"
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.modulate = Color(0.7, 0.7, 0.7)
	vb.add_child(hint_lbl)
	line_edit = LineEdit.new()
	line_edit.name = "LineEdit"
	line_edit.placeholder_text = L.t("writer_placeholder")
	line_edit.max_length = 60
	line_edit.custom_minimum_size.y = 34
	vb.add_child(line_edit)
	text_edit = TextEdit.new()
	text_edit.name = "TextEdit"
	text_edit.custom_minimum_size = Vector2(480, 170)
	vb.add_child(text_edit)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(row)
	ok_btn = Button.new()
	ok_btn.name = "OkBtn"
	ok_btn.text = L.t("confirm")
	ok_btn.custom_minimum_size = Vector2(90, 34)
	row.add_child(ok_btn)
	var cancel := Button.new()
	cancel.name = "CancelBtn"
	cancel.text = L.t("cancel")
	cancel.custom_minimum_size = Vector2(90, 34)
	row.add_child(cancel)
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			_on_cancel())

func open_writer(payload: Dictionary) -> void:
	Audio.play_ui("page")
	Audio.hook_buttons(self)
	cur_payload = payload
	cur_mode = str(payload.get("mode", "paper"))
	var readonly := cur_mode == "read"
	match cur_mode:
		"paper": title_lbl.text = L.t("writer_paper")
		"sticky": title_lbl.text = L.t("writer_sticky")
		"notebook": title_lbl.text = L.t("writer_notebook")
		"read": title_lbl.text = L.t("writer_read")
	hint_lbl.text = L.t("writer_sticky_hint") if cur_mode == "sticky" else ""
	var multi := cur_mode in ["notebook", "read"]
	line_edit.visible = not multi
	text_edit.visible = multi
	if cur_mode == "notebook":
		text_edit.text = _load_notebook()
		text_edit.editable = true
	elif cur_mode == "read":
		var t := str(payload.get("text", ""))
		if t == "":
			# 单行纸条拿 LineEdit 不合适，这里统一用 TextEdit
			t = str(cur_payload.get("text", ""))
		text_edit.text = t if t != "" else L.t("msg_note_read_empty")
		text_edit.editable = false
	line_edit.text = ""
	visible = true
	ok_btn.visible = not readonly
	_lock_player(true)
	if line_edit.visible:
		line_edit.grab_focus()
	else:
		text_edit.grab_focus()

func _load_notebook() -> String:
	var path := _notebook_path()
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			return f.get_as_text()
	return ""

func _on_ok() -> void:
	Audio.play_ui("confirm")
	match cur_mode:
		"paper":
			get_tree().call_group("game", "writer_done", "paper", line_edit.text)
		"sticky":
			get_tree().call_group("game", "writer_done", "sticky", line_edit.text)
		"notebook":
			var path := _notebook_path()
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f:
				f.store_string(text_edit.text)
			Game.msg(L.t("msg_note_taken"), Color(0.8, 0.9, 1))
	close_all()

func _on_cancel() -> void:
	Audio.play_ui("back")
	close_all()

func close_all() -> void:
	if visible:
		Audio.play_ui("close")
	visible = false
	_lock_player(false)

func is_open() -> bool:
	return visible

func _lock_player(v: bool) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set_ui_locked(v)

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		close_all()
		get_viewport().set_input_as_handled()
