extends CanvasLayer
## 主菜单 / 暂停菜单 / 死亡界面。通过 call_group("game", ...) 通知 main。

var root: Control
var main_panel: Control
var sub_panel: Control
var pause_panel: Control
var death_panel: Control
var mp_status_lbl: Label
var dim: ColorRect

func _ready() -> void:
	add_to_group("ui")
	layer = 100
	_build()

func _build() -> void:
	dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 1)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	_build_main()
	_build_pause()
	_build_death()
	show_main_menu()

func _clear(node: Control) -> Control:
	for c in node.get_children():
		c.queue_free()
	return node

func _btn(text: String, cb: Callable, w := 260) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 36)
	b.pressed.connect(cb)
	return b

func _title(text: String, size := 40) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

# ---------------- 主菜单 ----------------

func _build_main() -> void:
	main_panel = Control.new()
	main_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(main_panel)
	sub_panel = Control.new()
	sub_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	sub_panel.visible = false
	root.add_child(sub_panel)

func show_main_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-150, -220)
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 10)
	_clear(main_panel).add_child(box)

	var bg_title := _title(L.t("game_title"), 44)
	box.add_child(bg_title)
	var sub := _title(L.t("game_sub"), 15)
	sub.modulate = Color(0.75, 0.72, 0.6)
	box.add_child(sub)
	box.add_child(Control.new())

	# 继续（存档列表）
	var saves := Saves.list_saves()
	if not saves.is_empty():
		var cont := OptionButton.new()
		for s in saves:
			cont.add_item(s)
		cont.custom_minimum_size = Vector2(260, 36)
		box.add_child(cont)
		box.add_child(_btn(L.t("menu_continue"), func():
			get_tree().call_group("game", "continue_save", cont.get_item_text(cont.selected))))
	box.add_child(_btn(L.t("menu_single"), _show_new_game))
	box.add_child(_btn(L.t("menu_multi"), _show_multiplayer))
	box.add_child(_btn(L.t("menu_settings"), func(): _show_settings_from("menu")))
	box.add_child(_btn(L.t("menu_quit"), func(): get_tree().quit()))

	var ver := _title("Wikidot English canon · Godot 4", 11)
	ver.modulate = Color(0.4, 0.4, 0.4)
	box.add_child(ver)
	main_panel.visible = true
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false

func _show_new_game() -> void:
	main_panel.visible = false
	sub_panel.visible = true
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-190, -260)
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 8)
	_clear(sub_panel).add_child(box)
	box.add_child(_title(L.t("new_world"), 26))

	var name_edit := _line(L.t("world_name"), "world-" + str(randi() % 10000))
	box.add_child(name_edit)

	box.add_child(_sec(L.t("difficulty")))
	var diff := OptionButton.new()
	for d in ["peaceful", "easy", "normal", "hard"]:
		diff.add_item(L.t("diff_" + d))
	diff.selected = 2
	var diff_desc := _small(L.t("diff_normal_desc"))
	diff.item_selected.connect(func(i):
		diff_desc.text = L.t("diff_" + ["peaceful", "easy", "normal", "hard"][i] + "_desc"))
	box.add_child(diff)
	box.add_child(diff_desc)

	box.add_child(_sec(L.t("game_mode")))
	var mode := OptionButton.new()
	for m in ["survival", "creative", "spectator"]:
		mode.add_item(L.t("mode_" + m))
	var mode_desc := _small(L.t("mode_survival_desc"))
	mode.item_selected.connect(func(i):
		mode_desc.text = L.t("mode_" + ["survival", "creative", "spectator"][i] + "_desc"))
	box.add_child(mode)
	box.add_child(mode_desc)

	var seed_edit := _line(L.t("seed_label"), "")
	box.add_child(seed_edit)

	var start := _btn(L.t("start") + "  →", func():
		var sd := seed_edit.text.hash() if seed_edit.text != "" else randi()
		get_tree().call_group("game", "start_singleplayer",
			["peaceful", "easy", "normal", "hard"][diff.selected],
			["survival", "creative", "spectator"][mode.selected],
			sd, name_edit.text))
	start.custom_minimum_size.y = 44
	box.add_child(start)
	box.add_child(_btn(L.t("back"), show_main_menu))

func _show_multiplayer() -> void:
	main_panel.visible = false
	sub_panel.visible = true
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-190, -200)
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 8)
	_clear(sub_panel).add_child(box)
	box.add_child(_title(L.t("mp_title"), 26))
	box.add_child(_small(L.t("mp_host_note")))

	var name_edit := _line(L.t("mp_player_name"), Settings.player_name)
	box.add_child(name_edit)

	box.add_child(_sec(L.t("mp_host")))
	var port_edit := _line(L.t("port"), str(Settings.last_port))
	box.add_child(port_edit)
	box.add_child(_btn(L.t("mp_host"), func():
		Settings.player_name = name_edit.text
		Settings.save_cfg()
		get_tree().call_group("game", "host_multiplayer", int(port_edit.text))))

	box.add_child(_sec(L.t("mp_join")))
	box.add_child(_small(L.t("mp_join_hint")))
	var addr_edit := _line(L.t("mp_join_addr"), "127.0.0.1")
	box.add_child(addr_edit)
	box.add_child(_btn(L.t("mp_connect"), func():
		Settings.player_name = name_edit.text
		Settings.save_cfg()
		get_tree().call_group("game", "join_multiplayer", addr_edit.text, int(port_edit.text))))
	mp_status_lbl = _small("")
	box.add_child(mp_status_lbl)
	box.add_child(_btn(L.t("back"), show_main_menu))

func mp_status(t: String) -> void:
	if mp_status_lbl and is_instance_valid(mp_status_lbl):
		mp_status_lbl.text = t

func _line(placeholder: String, val: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = val
	e.custom_minimum_size = Vector2(260, 34)
	return e

func _sec(t: String) -> Label:
	var l := Label.new()
	l.text = "— " + t + " —"
	l.add_theme_font_size_override("font_size", 14)
	return l

func _small(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.add_theme_font_size_override("font_size", 12)
	l.modulate = Color(0.75, 0.75, 0.75)
	return l

# ---------------- 暂停 ----------------

func _build_pause() -> void:
	pause_panel = Control.new()
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.62)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-150, -180)
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 10)
	pause_panel.add_child(box)
	box.add_child(_title(L.t("pause_title"), 30))
	box.add_child(_btn(L.t("pause_resume"), func(): get_tree().call_group("game", "resume")))
	box.add_child(_btn(L.t("menu_settings"), func(): _show_settings_from("pause")))
	box.add_child(_btn(L.t("mp_open_lan"), _show_open_lan))
	box.add_child(_btn(L.t("pause_save_quit"), func(): get_tree().call_group("game", "quit_to_menu", true)))

func show_pause(v: bool) -> void:
	pause_panel.visible = v
	if v:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _show_open_lan() -> void:
	var p2 := _clear(sub_panel)
	sub_panel.visible = true
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-160, -100)
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 8)
	p2.add_child(box)
	box.add_child(_title(L.t("mp_open_lan"), 24))
	var port_edit := _line(L.t("port"), str(Settings.last_port))
	box.add_child(port_edit)
	box.add_child(_btn(L.t("confirm"), func():
		Settings.last_port = int(port_edit.text)
		Settings.save_cfg()
		sub_panel.visible = false
		get_tree().call_group("game", "open_lan", int(port_edit.text))))
	box.add_child(_btn(L.t("cancel"), func(): sub_panel.visible = false))

func _show_settings_from(from2: String) -> void:
	get_tree().call_group("ui_settings", "open_settings", from2)

# ---------------- 死亡 ----------------

func _build_death() -> void:
	death_panel = Control.new()
	death_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_panel.visible = false
	root.add_child(death_panel)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0, 0, 0.88)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_panel.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-150, -80)
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 12)
	death_panel.add_child(box)
	death_panel.set_meta("box", box)

func show_death(cause: String) -> void:
	var box: VBoxContainer = death_panel.get_meta("box")
	for c in box.get_children():
		c.queue_free()
	var t := _title(L.t("you_died"), 44)
	t.modulate = Color(0.9, 0.2, 0.2)
	box.add_child(t)
	if cause != "":
		box.add_child(_title(cause, 14))
	box.add_child(_btn(L.t("respawn"), func():
		death_panel.visible = false
		get_tree().call_group("game", "respawn")))
	box.add_child(_btn(L.t("pause_save_quit"), func(): get_tree().call_group("game", "quit_to_menu", true)))
	death_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ---------------- 通用开关 ----------------

func hide_all() -> void:
	main_panel.visible = false
	sub_panel.visible = false
	pause_panel.visible = false
	death_panel.visible = false
	dim.visible = false

func show_dim(v: bool) -> void:
	dim.visible = v
