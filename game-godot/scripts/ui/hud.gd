extends CanvasLayer
## HUD：准星、状态条、快捷栏、互动提示、消息、层级标题卡、
## 黑屏过渡、理智视觉（低理智时的暗角与抖动）、94 的胶片颗粒。

var bars := {}
var hotbar_nodes := []
var cross: Control
var interact_lbl: Label
var msg_box: VBoxContainer
var title_lbl: Label
var sub_lbl: Label
var fade: ColorRect
var sanity_fx: ColorRect
var dmg_fx: ColorRect
var grain: TextureRect
var travel_lbl: Label
var press_lbl: Label
var level_def := {}

var _msg_count := 0

func _ready() -> void:
	add_to_group("hud")
	add_to_group("ui")
	layer = 10
	_build()
	Game.stat_changed.connect(refresh_bars)
	Game.message.connect(push_msg)
	Game.level_entered.connect(show_level_title)
	Game.mode_changed.connect(func(): pass)

func _build() -> void:
	# 准星
	cross = Control.new()
	cross.set_anchors_preset(Control.PRESET_CENTER)
	add_child(cross)
	var dot := ColorRect.new()
	dot.color = Color(1, 1, 1, 0.75)
	dot.size = Vector2(3, 3)
	dot.position = Vector2(-1.5, -1.5)
	cross.add_child(dot)

	# 状态条
	var bl := VBoxContainer.new()
	bl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl.position = Vector2(16, -120)
	bl.custom_minimum_size = Vector2(230, 100)
	add_child(bl)
	for k in [["hp", "hud_hp", Color(0.85, 0.25, 0.25)],
			["hunger", "hud_hunger", Color(0.9, 0.65, 0.25)],
			["sanity", "hud_sanity", Color(0.45, 0.6, 1.0)],
			["stamina", "hud_stamina", Color(0.35, 0.85, 0.45)]]:
		var row := HBoxContainer.new()
		var lb := Label.new()
		lb.text = L.t(k[1])
		lb.custom_minimum_size = Vector2(46, 0)
		lb.add_theme_font_size_override("font_size", 12)
		row.add_child(lb)
		var bg := ColorRect.new()
		bg.color = Color(0, 0, 0, 0.5)
		bg.custom_minimum_size = Vector2(160, 10)
		row.add_child(bg)
		var fg := ColorRect.new()
		fg.color = k[2]
		fg.set_anchors_preset(Control.PRESET_FULL_RECT)
		fg.anchor_right = 1.0
		bg.add_child(fg)
		bl.add_child(row)
		bars[k[0]] = fg

	press_lbl = Label.new()
	bl.add_child(press_lbl)

	# 快捷栏
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_BOTTOM_CENTER)
	hb.position = Vector2(0, -14)
	hb.add_theme_constant_override("separation", 6)
	add_child(hb)
	for i in range(9):
		var cell := PanelContainer.new()
		cell.custom_minimum_size = Vector2(52, 52)
		var inner := VBoxContainer.new()
		cell.add_child(inner)
		var nm := Label.new()
		nm.add_theme_font_size_override("font_size", 9)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.clip_text = true
		nm.custom_minimum_size = Vector2(50, 26)
		inner.add_child(nm)
		var cnt := Label.new()
		cnt.add_theme_font_size_override("font_size", 10)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inner.add_child(cnt)
		hb.add_child(cell)
		hotbar_nodes.append({"cell": cell, "nm": nm, "cnt": cnt})

	# 互动提示
	interact_lbl = Label.new()
	interact_lbl.set_anchors_preset(Control.PRESET_CENTER)
	interact_lbl.position = Vector2(0, 60)
	interact_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	interact_lbl.add_theme_font_size_override("font_size", 15)
	add_child(interact_lbl)

	# 行进提示
	travel_lbl = Label.new()
	travel_lbl.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	travel_lbl.position = Vector2(0, -170)
	add_child(travel_lbl)

	# 消息
	msg_box = VBoxContainer.new()
	msg_box.set_anchors_preset(Control.PRESET_CENTER)
	msg_box.position = Vector2(0, 140)
	add_child(msg_box)

	# 层级标题
	title_lbl = Label.new()
	title_lbl.set_anchors_preset(Control.PRESET_CENTER)
	title_lbl.position = Vector2(0, -60)
	title_lbl.add_theme_font_size_override("font_size", 42)
	title_lbl.modulate.a = 0
	add_child(title_lbl)
	sub_lbl = Label.new()
	sub_lbl.set_anchors_preset(Control.PRESET_CENTER)
	sub_lbl.position = Vector2(0, 0)
	sub_lbl.add_theme_font_size_override("font_size", 16)
	sub_lbl.modulate.a = 0
	add_child(sub_lbl)

	# 理智特效层
	sanity_fx = ColorRect.new()
	sanity_fx.color = Color(0.1, 0, 0.15, 0)
	sanity_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	sanity_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sanity_fx)

	dmg_fx = ColorRect.new()
	dmg_fx.color = Color(0.8, 0, 0, 0)
	dmg_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	dmg_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dmg_fx)

	# 胶片颗粒（94）
	grain = TextureRect.new()
	grain.set_anchors_preset(Control.PRESET_FULL_RECT)
	grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grain.stretch_mode = TextureRect.STRETCH_TILE
	grain.visible = false
	grain.modulate.a = 0.07
	add_child(grain)
	var img := Image.create(128, 128, false, Image.FORMAT_L8)
	var nz := FastNoiseLite.new()
	nz.seed = 11
	for y in range(128):
		for x in range(128):
			img.set_pixel(x, y, Color(nz.get_noise_2d(x*4, y*4), nz.get_noise_2d(x*4, y*4), nz.get_noise_2d(x*4, y*4)))
	grain.texture = ImageTexture.create_from_image(img)

	# 黑屏过渡（切出：一般无特效、单纯黑一下）
	fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 1)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.modulate.a = 0
	add_child(fade)

func refresh_bars() -> void:
	bars["hp"].anchor_right = clampf(Game.hp / 100.0, 0, 1)
	bars["hunger"].anchor_right = clampf(Game.hunger / 100.0, 0, 1)
	bars["sanity"].anchor_right = clampf(Game.sanity / 100.0, 0, 1)
	bars["stamina"].anchor_right = clampf(Game.stamina / 100.0, 0, 1)
	var p = get_tree().get_first_node_in_group("player")
	if p:
		var pr = p.count_item("presses")
		press_lbl.text = ("⬤ " + L.t("hud_presses") + ": " + str(pr)) if pr > 0 else ""
		refresh_hotbar_if_needed(p)

var _hot_sig := ""
func refresh_hotbar_if_needed(p) -> void:
	var sig := str(p.hot)
	for i in range(9):
		var s: Dictionary = p.inv[27 + i] if p.inv.size() > 27 + i else {}
		sig += "|" + str(s.get("id", "")) + ":" + str(s.get("n", 0))
	if sig == _hot_sig:
		return
	_hot_sig = sig
	refresh_hotbar(p)

func refresh_hotbar(p) -> void:
	for i in range(9):
		var slot: Dictionary = p.inv[27 + i] if p.inv.size() > 27 + i else {}
		var n := hotbar_nodes[i]
		if slot.is_empty():
			n["nm"].text = ""
			n["cnt"].text = ""
		else:
			n["nm"].text = Items.name_of(slot["id"])
			n["cnt"].text = str(slot["n"]) if slot["n"] > 1 else ""
		# 选中高亮
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.12, 0.12, 0.13, 0.8) if i != p.hot else Color(0.35, 0.33, 0.22, 0.9)
		sb.border_width_bottom = 2
		sb.border_width_top = 2
		sb.border_width_left = 2
		sb.border_width_right = 2
		sb.border_color = Color(1, 1, 1, 0.85) if i == p.hot else Color(1, 1, 1, 0.15)
		(n["cell"] as PanelContainer).add_theme_stylebox_override("panel", sb)

func set_interact(text: String) -> void:
	interact_lbl.text = text

func push_msg(text2: String, col := Color(1, 1, 1)) -> void:
	if text2 == "":
		return
	var l := Label.new()
	l.text = text2
	l.modulate = col
	l.add_theme_font_size_override("font_size", 14)
	msg_box.add_child(l)
	_msg_count += 1
	if _msg_count > 5:
		msg_box.get_child(0).queue_free()
		_msg_count -= 1
	var tw := create_tween()
	tw.tween_interval(3.2)
	tw.tween_property(l, "modulate:a", 0.0, 1.2)
	tw.tween_callback(func():
		if is_instance_valid(l):
			l.queue_free()
			_msg_count -= 1)

func show_level_title(id: String) -> void:
	level_def = Levels.get_def(id)
	title_lbl.text = Levels.title_of(id)
	sub_lbl.text = Levels.class_of(id)
	grain.visible = level_def.get("toon", false)
	var tw := create_tween()
	tw.tween_property(title_lbl, "modulate:a", 1.0, 0.7)
	tw.parallel().tween_property(sub_lbl, "modulate:a", 1.0, 0.7)
	tw.tween_interval(2.6)
	tw.tween_property(title_lbl, "modulate:a", 0.0, 1.4)
	tw.parallel().tween_property(sub_lbl, "modulate:a", 0.0, 1.4)

func travel_hint(prog: float, cue: String) -> void:
	var pct := int(prog * 100)
	var hint := ""
	match cue:
		"waves": hint = "🌊 …" if Settings.language == "en" else "🌊 海浪声越来越近了…"
		"signs": hint = "→ " + str(pct) + "%"
		"road": hint = "👣 " + str(pct) + "%"
	travel_lbl.text = hint

var _t := 0.0
func _process(delta: float) -> void:
	_t += delta
	refresh_bars()
	# 理智视觉
	var s := Game.sanity / 100.0
	var target := clampf((0.55 - s) * 0.9, 0.0, 0.45)
	var c := sanity_fx.color
	c.a = lerpf(c.a, target + (0.06 * sin(_t * 2.2) if s < 0.3 else 0.0), delta * 2.0)
	sanity_fx.color = c
	if s < 0.25 and randf() < delta * 0.4:
		push_msg(L.t("sanity_verylow") if s < 0.12 else L.t("sanity_low"), Color(0.6, 0.5, 1.0, 0.8))
	# 94 颗粒闪
	if grain.visible:
		grain.modulate.a = 0.05 + 0.05 * randf()

func damage_flash() -> void:
	var tw := create_tween()
	dmg_fx.color = Color(0.8, 0.05, 0.05, 0.32)
	tw.tween_property(dmg_fx, "color:a", 0.0, 0.6)

func fade_out(cb: Callable, hold := 0.2) -> void:
	# 切出：黑屏一下（默认无任何音效或粒子）
	var tw := create_tween()
	tw.tween_property(fade, "modulate:a", 1.0, 0.22)
	tw.tween_interval(hold)
	tw.tween_callback(cb)

func fade_in() -> void:
	var tw := create_tween()
	tw.tween_property(fade, "modulate:a", 0.0, 0.4)

func fade_out_water(cb: Callable) -> void:
	# 特殊：入水切出允许一点视觉（深蓝过场）
	fade.color = Color(0.01, 0.05, 0.09, 1)
	var tw := create_tween()
	tw.tween_property(fade, "modulate:a", 1.0, 0.35)
	tw.tween_interval(0.25)
	tw.tween_callback(func():
		fade.color = Color(0, 0, 0, 1)
		cb.call())

func cross_visible(v: bool) -> void:
	cross.visible = v
