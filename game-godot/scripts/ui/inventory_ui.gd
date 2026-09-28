extends CanvasLayer
## 物品栏 + 合成（随身 2x2 / 合成台 3x3，参考 Minecraft）。
## 光标堆：左键拿起/放下整组，右键放一个。

var panel: Control
var grid_ui := {}
var result_ui := {}
var cursor := {}           # 光标堆 {id,n,meta}
var cursor_lbl: Label
var in_table := false
var recipe_box: VBoxContainer
var inv_box: GridContainer
var craft_box: GridContainer
var title_ref: Label

func _ready() -> void:
	add_to_group("ui")
	layer = 95
	visible = false
	_build()

func _build() -> void:
	panel = Control.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	add_child(panel)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)
	var wrap := PanelContainer.new()
	wrap.set_anchors_preset(Control.PRESET_CENTER)
	wrap.position = Vector2(-360, -260)
	wrap.custom_minimum_size = Vector2(720, 520)
	panel.add_child(wrap)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.13, 0.13, 0.14)
	style.border_color = Color(0.45, 0.43, 0.38)
	style.border_width_bottom = 2
	style.border_width_top = 2
	style.border_width_left = 2
	style.border_width_right = 2
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	wrap.add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	wrap.add_child(root)

	var title := Label.new()
	title.add_theme_font_size_override("font_size", 18)
	root.add_child(title)
	title_ref = title

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 20)
	root.add_child(cols)

	# 左：合成 + 物品栏
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	cols.add_child(left)

	var craft_row := HBoxContainer.new()
	craft_row.add_theme_constant_override("separation", 10)
	left.add_child(craft_row)
	craft_box = GridContainer.new()
	craft_box.columns = 3
	craft_row.add_child(craft_box)
	var arrow := Label.new()
	arrow.text = "→"
	arrow.add_theme_font_size_override("font_size", 26)
	craft_row.add_child(arrow)
	var result_wrap := VBoxContainer.new()
	craft_row.add_child(result_wrap)
	var res_title := Label.new()
	res_title.text = L.t("inv_result")
	res_title.add_theme_font_size_override("font_size", 11)
	result_wrap.add_child(res_title)
	result_ui = {"btn": null}
	var res_btn := _slot_button("result", -1)
	result_wrap.add_child(res_btn)
	result_ui["btn"] = res_btn

	var inv_title := Label.new()
	inv_title.text = L.t("inv_title")
	left.add_child(inv_title)
	inv_box = GridContainer.new()
	inv_box.columns = 9
	inv_box.add_theme_constant_override("h_separation", 3)
	inv_box.add_theme_constant_override("v_separation", 3)
	left.add_child(inv_box)

	# 右：配方书
	var right := VBoxContainer.new()
	cols.add_child(right)
	var rt := Label.new()
	rt.text = L.t("inv_recipes")
	rt.add_theme_font_size_override("font_size", 14)
	right.add_child(rt)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(250, 380)
	right.add_child(scroll)
	recipe_box = VBoxContainer.new()
	recipe_box.add_theme_constant_override("separation", 4)
	scroll.add_child(recipe_box)

	var hint := Label.new()
	hint.text = "Tab/Esc " + L.t("close")
	hint.add_theme_font_size_override("font_size", 11)
	hint.modulate = Color(0.6, 0.6, 0.6)
	root.add_child(hint)

	cursor_lbl = Label.new()
	cursor_lbl.add_theme_font_size_override("font_size", 12)
	cursor_lbl.modulate = Color(1, 0.95, 0.7)
	cursor_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cursor_lbl)

func _slot_button(zone: String, idx: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(56, 56)
	b.set_meta("zone", zone)
	b.set_meta("idx", idx)
	b.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			_on_slot_click(zone, idx, ev.button_index))
	return b

func open_crafting(table_mode: bool) -> void:
	open(table_mode)

func open(table_mode: bool) -> void:
	in_table = table_mode
	visible = true
	panel.visible = true
	cursor = {}
	_lock_player(true)
	refresh()
	get_tree().call_group("hud", "cross_visible", false)

func close_all() -> void:
	close()

func close() -> void:
	visible = false
	panel.visible = false
	if not cursor.is_empty():
		# 关闭时把光标堆放回
		var p = get_tree().get_first_node_in_group("player")
		if p:
			p.give(cursor["id"], cursor["n"], cursor.get("meta", {}))
	cursor = {}
	_lock_player(false)
	get_tree().call_group("hud", "cross_visible", true)

func is_open() -> bool:
	return panel.visible

func _lock_player(v: bool) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set_ui_locked(v)

func refresh(inv_only := false) -> void:
	if title_ref:
		title_ref.text = L.t("inv_craft_table") if in_table else L.t("inv_craft")
	# 清空重建
	for c in inv_box.get_children():
		c.queue_free()
	for c in craft_box.get_children():
		c.queue_free()
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	# 随身格
	for i in range(27 + 9):
		var idx := i if i < 27 else i
		var b := _slot_button("inv", idx)
		_style_slot(b, p.inv[idx])
		inv_box.add_child(b)
	# 合成格：2x2 或 3x3
	var n := 3 if in_table else 2
	craft_box.columns = n
	var grid: Array = _get_craft_grid()
	for gi in range(n * n):
		var b2 := _slot_button("craft", gi)
		_style_slot(b2, grid[gi])
		craft_box.add_child(b2)
	# 结果
	_refresh_result()
	# 配方书（不重复构建）
	if not inv_only:
		_recipe_ui(p)
	# 光标文本
	_cursor_text()

func _style_slot(b: Button, slot: Dictionary) -> void:
	var txt := ""
	var tt := ""
	if not slot.is_empty():
		txt = Items.name_of(slot["id"]) + ("\n×" + str(slot["n"]) if slot["n"] > 1 else "")
		tt = Items.display_name(slot["id"])
		var badge := Items.badge_text(slot["id"])
		if badge != "":
			tt = "[" + badge + "] " + tt
		var d2 := Items.desc_of(slot["id"])
		if d2 != "":
			tt += "\n" + d2
	b.text = txt
	b.tooltip_text = tt
	if b.label_settings == null:
		b.label_settings = LabelSettings.new()
	b.label_settings.font_size = 10

func _get_craft_grid() -> Array:
	var main = get_tree().get_first_node_in_group("game")
	if main and main.has_method("get_craft_grid"):
		return main.get_craft_grid(in_table)
	return []

func _on_slot_click(zone: String, idx: int, btn: int) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	match zone:
		"inv":
			var slot: Dictionary = p.inv[idx]
			if btn == MOUSE_BUTTON_LEFT:
				if cursor.is_empty() and not slot.is_empty():
					cursor = {"id": slot["id"], "n": slot["n"], "meta": slot.get("meta", {})}
					p.inv[idx] = {}
				elif not cursor.is_empty():
					if slot.is_empty():
						p.inv[idx] = cursor.duplicate()
						cursor = {}
					elif slot["id"] == cursor["id"] and slot.get("meta", {}) == cursor.get("meta", {}):
						var st := Items.stack_of(slot["id"])
						var can: int = min(cursor["n"], st - slot["n"])
						slot["n"] += can
						cursor["n"] -= can
						if cursor["n"] <= 0:
							cursor = {}
					else:
						var tmp := cursor.duplicate()
						cursor = {"id": slot["id"], "n": slot["n"], "meta": slot.get("meta", {})}
						p.inv[idx] = tmp
			elif btn == MOUSE_BUTTON_RIGHT and not cursor.is_empty():
				if slot.is_empty():
					p.inv[idx] = {"id": cursor["id"], "n": 1, "meta": cursor.get("meta", {})}
					cursor["n"] -= 1
					if cursor["n"] <= 0:
						cursor = {}
			p.inv_updated()
			refresh(true)
		"craft":
			var main = get_tree().get_first_node_in_group("game")
			if btn == MOUSE_BUTTON_LEFT:
				var gslot: Dictionary = _get_craft_grid()[idx]
				if cursor.is_empty() and not gslot.is_empty():
					cursor = gslot.duplicate()
					main.set_craft_slot(in_table, idx, {})
				elif not cursor.is_empty():
					if gslot.is_empty():
						main.set_craft_slot(in_table, idx, cursor.duplicate())
						cursor = {}
					elif gslot["id"] == cursor["id"]:
						gslot["n"] += cursor["n"]
						cursor = {}
			elif btn == MOUSE_BUTTON_RIGHT and not cursor.is_empty():
				var g2: Dictionary = _get_craft_grid()[idx]
				if g2.is_empty() or g2["id"] == cursor["id"]:
					var put := 1
					var cur_n: int = cursor["n"]
					main.set_craft_slot(in_table, idx, {"id": cursor["id"], "n": g2.get("n", 0) + put, "meta": cursor.get("meta", {})})
					cur_n -= put
					cursor["n"] = cur_n
					if cur_n <= 0:
						cursor = {}
			refresh(true)
		"result":
			_craft_click()

func _craft() -> Array:
	# 无序配方按放入的种类匹配（同类多份需占多格，与 Minecraft 一致）
	var kinds := []
	for s in _get_craft_grid():
		if not s.is_empty():
			kinds.append(s["id"])
	var r := Recipes.match_recipe(kinds, in_table)
	if r.is_empty():
		return []
	return [r, r["out"], int(r.get("n", 1))]

func _refresh_result() -> void:
	var r := _craft()
	var b: Button = result_ui["btn"]
	if r.is_empty():
		b.text = ""
		b.tooltip_text = ""
	else:
		b.text = Items.name_of(r[1]) + ("\n×" + str(r[2]) if r[2] > 1 else "")
		b.tooltip_text = Items.display_name(r[1])

func _craft_click() -> void:
	var r := _craft()
	if r.is_empty():
		return
	var grid := _get_craft_grid()
	var main = get_tree().get_first_node_in_group("game")
	# 每格消耗 1
	for gi in range(grid.size()):
		var s: Dictionary = grid[gi]
		if not s.is_empty():
			s["n"] -= 1
			if s["n"] <= 0:
				main.set_craft_slot(in_table, gi, {})
			else:
				main.set_craft_slot(in_table, gi, s)
	var p = get_tree().get_first_node_in_group("player")
	p.give(r[1], r[2])
	refresh(true)

func _recipe_ui(p) -> void:
	for c in recipe_box.get_children():
		c.queue_free()
	var have := {}
	for s in p.inv:
		if not s.is_empty():
			have[s["id"]] = have.get(s["id"], 0) + int(s["n"])
	var rows := Recipes.craftable_now(have, in_table)
	if rows.is_empty():
		var none := Label.new()
		none.text = L.t("inv_missing") if not in_table else L.t("inv_need_table")
		none.modulate = Color(0.6, 0.6, 0.6)
		recipe_box.add_child(none)
	for r in rows:
		var b := Button.new()
		var parts := PackedStringArray()
		var need := {}
		for id in r["shapeless"]:
			need[id] = need.get(id, 0) + 1
		for id in need.keys():
			parts.append(Items.name_of(id) + "×" + str(need[id]))
		b.text = Items.name_of(r["out"]) + (" ×" + str(r["n"]) if int(r["n"]) > 1 else "") + "  |  " + " + ".join(parts)
		b.tooltip_text = Items.display_name(r["out"]) + "\n" + Items.desc_of(r["out"])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var rr := r
		b.pressed.connect(func(): _craft_from_book(rr))
		recipe_box.add_child(b)

func _craft_from_book(r: Dictionary) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var need := {}
	for id in r["shapeless"]:
		need[id] = need.get(id, 0) + 1
	for id in need.keys():
		if p.count_item(id) < need[id]:
			return
	for id in need.keys():
		p.take_item(id, need[id])
	p.give(r["out"], int(r["n"]))
	refresh()

func refresh_inventory() -> void:
	if is_open():
		refresh(true)

func _cursor_text() -> void:
	if cursor.is_empty():
		cursor_lbl.text = ""
	else:
		cursor_lbl.text = Items.name_of(cursor["id"]) + (" ×" + str(cursor["n"]) if cursor["n"] > 1 else "")

func _process(_delta: float) -> void:
	if panel.visible:
		cursor_lbl.position = get_viewport().get_mouse_position() + Vector2(14, 8)
