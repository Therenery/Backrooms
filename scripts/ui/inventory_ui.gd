extends CanvasLayer
## 槽位背包：左侧人形 + 穿戴槽，右侧口袋与当前容器格子，下方随身合成。
## 数据全部走 player 的槽位字典接口（slot_items / slot_capacity / equip_container …）。
## 格子与按钮一律运行时生成，场景文件里只有根节点。

const MenuStyle := preload("res://scripts/ui/menu_style.gd")
const Icons := preload("res://scripts/ui/ui_icons.gd")

## 容器物品的 slot 字段 -> 可穿戴的槽位（与 player.gd 的 CONTAINER_TARGETS 一致）
const CONTAINER_SLOTS := {
	"satchel": ["satchel_l", "satchel_r"],
	"waist": ["waist"],
	"back": ["back", "chest"],
	"towed": ["towed"],
}
const WEAR_SLOTS := [
	"hand_l", "hand_r",
	"satchel_l", "satchel_r",
	"back", "chest", "waist", "towed",
]
const POCKETS := ["pocket_0", "pocket_1", "pocket_2", "pocket_3"]
## 穿戴槽在 200x286 人形画布上的位置（34x34）
const WEAR_POS := {
	"hand_l": Vector2(37, 136),
	"hand_r": Vector2(129, 136),
	"satchel_l": Vector2(26, 54),
	"satchel_r": Vector2(140, 54),
	"back": Vector2(38, 98),
	"chest": Vector2(83, 86),
	"waist": Vector2(83, 130),
	"towed": Vector2(83, 250),
}
const CELL_PX := 48.0
const CRAFT_PX := 44.0
const WEAR_PX := 34.0

var panel: Control
var wrap_ref: Control
var close_btn: Button
var title_ref: Label
var pocket_title: Label
var sel_title: Label
var grid_hint: Label
var pocket_grid: GridContainer
var inv_grid: GridContainer
var craft_grid: GridContainer
var craft_title: Label
var capacity_prefix: Label
var capacity_nums: Label
var close_hint: Label
var result_ui := {}
var cursor := {}
var cursor_lbl: Label
var in_table := false
var sel_slot := ""
var wear_slots := {}

## 左键在按下时记账、松开时才执行：这样开始拖放时不会误触"拿起整组"。
var _press := {}
var _drag_active := false

func _ready() -> void:
	add_to_group("ui")
	layer = 95
	visible = false
	# 旧版场景里是烘焙的节点树；新布局全部运行时生成，进树时先清掉。
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()
	_add_close_button()
	_apply_lang()
	L.language_changed.connect(_on_lang_changed)

func _on_lang_changed() -> void:
	_apply_lang()
	if is_open():
		refresh(true)

# ---------------------------------------------------------------- 构建

func _build() -> void:
	panel = Control.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	add_child(panel)
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(MenuStyle.INK.r, MenuStyle.INK.g, MenuStyle.INK.b, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	var wrap := PanelContainer.new()
	wrap.name = "Wrap"
	wrap_ref = wrap
	wrap.set_anchors_preset(Control.PRESET_CENTER)
	wrap.position = Vector2(-340, -260)
	wrap.custom_minimum_size = Vector2(680, 520)
	MenuStyle.apply_panel(wrap)
	panel.add_child(wrap)

	var root := VBoxContainer.new()
	root.name = "Root"
	root.add_theme_constant_override("separation", 6)
	wrap.add_child(root)

	title_ref = _make_label("", 22, MenuStyle.GOLD)
	title_ref.name = "Title"
	root.add_child(title_ref)

	var cols := HBoxContainer.new()
	cols.name = "Cols"
	cols.add_theme_constant_override("separation", 16)
	root.add_child(cols)

	# ---- 左：人形 + 穿戴槽 ----
	var figure := BodyFigure.new()
	figure.name = "Body"
	figure.custom_minimum_size = Vector2(200, 286)
	figure.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cols.add_child(figure)
	for slot_name in WEAR_SLOTS:
		var w := WearSlot.new()
		w.name = "Wear_" + slot_name
		w.slot_key = slot_name
		w.size = Vector2(WEAR_PX, WEAR_PX)
		w.position = WEAR_POS[slot_name]
		w.gui_input.connect(_on_wear_input.bind(slot_name))
		figure.add_child(w)
		wear_slots[slot_name] = w

	# ---- 右：口袋 / 当前容器 / 容量 / 合成 ----
	var right := VBoxContainer.new()
	right.name = "Right"
	right.add_theme_constant_override("separation", 4)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)

	pocket_title = _make_label("", 12, MenuStyle.GOLD)
	pocket_title.name = "PocketTitle"
	right.add_child(pocket_title)

	pocket_grid = GridContainer.new()
	pocket_grid.name = "PocketGrid"
	pocket_grid.columns = 2
	pocket_grid.add_theme_constant_override("h_separation", 6)
	pocket_grid.add_theme_constant_override("v_separation", 6)
	right.add_child(pocket_grid)

	sel_title = _make_label("", 12, MenuStyle.GOLD)
	sel_title.name = "SelTitle"
	right.add_child(sel_title)

	var grid_area := VBoxContainer.new()
	grid_area.name = "GridArea"
	grid_area.custom_minimum_size = Vector2(0, 156)
	grid_area.add_theme_constant_override("separation", 0)
	right.add_child(grid_area)

	inv_grid = GridContainer.new()
	inv_grid.name = "InvGrid"
	inv_grid.columns = 4
	inv_grid.add_theme_constant_override("h_separation", 6)
	inv_grid.add_theme_constant_override("v_separation", 6)
	grid_area.add_child(inv_grid)

	grid_hint = _make_label("", 12, MenuStyle.MUTED)
	grid_hint.name = "GridHint"
	grid_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	grid_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grid_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	grid_hint.custom_minimum_size = Vector2(0, 148)
	grid_area.add_child(grid_hint)

	var cap_row := HBoxContainer.new()
	cap_row.name = "CapacityRow"
	cap_row.add_theme_constant_override("separation", 6)
	right.add_child(cap_row)
	capacity_prefix = _make_label("", 11, MenuStyle.GOLD_DIM)
	cap_row.add_child(capacity_prefix)
	capacity_nums = _make_label("", 12, MenuStyle.GOLD)
	cap_row.add_child(capacity_nums)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cap_row.add_child(spacer)
	close_hint = _make_label("", 10, MenuStyle.MUTED)
	close_hint.name = "CloseHint"
	cap_row.add_child(close_hint)

	craft_title = _make_label("", 12, MenuStyle.GOLD_DIM)
	craft_title.name = "CraftTitle"
	right.add_child(craft_title)

	var craft_row := HBoxContainer.new()
	craft_row.name = "CraftRow"
	craft_row.add_theme_constant_override("separation", 8)
	right.add_child(craft_row)
	craft_grid = GridContainer.new()
	craft_grid.name = "CraftGrid"
	craft_grid.columns = 2
	craft_grid.add_theme_constant_override("h_separation", 6)
	craft_grid.add_theme_constant_override("v_separation", 6)
	craft_row.add_child(craft_grid)
	var arrow := _make_label("→", 18, MenuStyle.GOLD_DIM)
	arrow.name = "Arrow"
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	craft_row.add_child(arrow)
	var res := CellView.new()
	res.name = "ResultBtn"
	res.size_px = CRAFT_PX
	res.custom_minimum_size = Vector2(CRAFT_PX, CRAFT_PX)
	res.pressed.connect(_craft_click)
	craft_row.add_child(res)
	result_ui = {"btn": res}

	cursor_lbl = Label.new()
	cursor_lbl.name = "Cursor"
	cursor_lbl.add_theme_font_size_override("font_size", 12)
	cursor_lbl.add_theme_color_override("font_color", MenuStyle.GOLD)
	cursor_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cursor_lbl)

func _make_label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

## 右上角关闭按钮（×）
func _add_close_button() -> void:
	close_btn = Button.new()
	close_btn.name = "CloseBtn"
	close_btn.flat = true
	close_btn.text = ""
	close_btn.custom_minimum_size = Vector2(26, 26)
	close_btn.size = Vector2(26, 26)
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	Icons.apply_button_icon(close_btn, "cross", 16, MenuStyle.GOLD_DIM)
	close_btn.pressed.connect(close)
	panel.add_child(close_btn)
	wrap_ref.resized.connect(_place_close)
	wrap_ref.item_rect_changed.connect(_place_close)
	_place_close.call_deferred()

func _place_close() -> void:
	if close_btn == null or wrap_ref == null:
		return
	close_btn.position = wrap_ref.position + Vector2(wrap_ref.size.x - 38, 8)

# ---------------------------------------------------------------- 开关

func open_crafting(table_mode: bool) -> void:
	open(table_mode)

func open(table_mode: bool) -> void:
	in_table = table_mode
	if not is_open():
		var p = _player()
		sel_slot = _default_sel(p) if p != null else ""
		cursor = {}
	_press = {}
	_drag_active = false
	visible = true
	panel.visible = true
	_lock_player(true)
	refresh()
	Audio.play_ui("open")
	Audio.hook_buttons(panel)
	get_tree().call_group("hud", "cross_visible", false)

func close_all() -> void:
	close()

func close() -> void:
	Audio.play_ui("close")
	visible = false
	panel.visible = false
	var p = _player()
	if not cursor.is_empty() and p != null:
		_return_to_player(p, str(cursor["id"]), int(cursor["n"]), cursor.get("meta", {}))
	cursor = {}
	_press = {}
	_drag_active = false
	_lock_player(false)
	get_tree().call_group("hud", "cross_visible", true)

func is_open() -> bool:
	return panel != null and panel.visible

func _lock_player(v: bool) -> void:
	var p = _player()
	if p != null:
		p.set_ui_locked(v)

func refresh_inventory() -> void:
	if is_open():
		refresh(true)

func _process(_delta: float) -> void:
	if panel != null and panel.visible:
		cursor_lbl.position = get_viewport().get_mouse_position() + Vector2(14, 8)

# ---------------------------------------------------------------- 刷新

func refresh(_inv_only := false) -> void:
	_apply_lang()
	var p = _player()
	if p == null:
		return
	if sel_slot != "" and not p.inv.has(sel_slot):
		sel_slot = ""
	_rebuild_pockets(p)
	_rebuild_wear(p)
	_rebuild_container(p)
	_rebuild_craft()
	_refresh_capacity(p)
	_refresh_result()
	_cursor_text()

func _apply_lang() -> void:
	if title_ref != null:
		title_ref.text = L.t("inv_craft_table") if in_table else L.t("inv_title")
	if pocket_title != null:
		pocket_title.text = L.t("inv_pockets")
	if capacity_prefix != null:
		capacity_prefix.text = L.t("inv_capacity") + " " + L.t("inv_used_short")
	if craft_title != null:
		craft_title.text = L.t("inv_craft_table") if in_table else L.t("inv_craft")
	if close_hint != null:
		close_hint.text = "Tab/Esc " + L.t("close")
	if close_btn != null:
		close_btn.tooltip_text = L.t("close")
	if result_ui.get("btn") != null:
		(result_ui["btn"] as Control).tooltip_text = L.t("inv_result")

func _rebuild_pockets(p) -> void:
	_clear(pocket_grid)
	for slot_name in POCKETS:
		var b := _make_inv_cell(slot_name, 0, CELL_PX)
		_apply_cell(b, _cell(p, slot_name, 0))
		pocket_grid.add_child(b)

func _rebuild_wear(p) -> void:
	for slot_name in WEAR_SLOTS:
		var w = wear_slots.get(slot_name)
		if w == null:
			continue
		var s: Dictionary = p.inv.get(slot_name, {})
		var cid := str(s.get("container", ""))
		var items: Array = p.slot_items(slot_name)
		var used := 0
		var first: Dictionary = {}
		for it in items:
			if it is Dictionary and not (it as Dictionary).is_empty():
				used += 1
				if first.is_empty():
					first = it
		var cap: int = p.slot_capacity(slot_name)
		w.set_state(cid, first, used, cap, slot_name == sel_slot)
		w.tooltip_text = _wear_tooltip(slot_name, cid, first, used, cap)

func _rebuild_container(p) -> void:
	var cap := 0
	var cid := ""
	if sel_slot != "":
		cap = p.slot_capacity(sel_slot)
		cid = str(p.inv.get(sel_slot, {}).get("container", ""))
	_clear(inv_grid)
	if sel_slot == "":
		sel_title.text = L.t("inv_container")
		inv_grid.visible = false
		grid_hint.visible = true
		grid_hint.text = L.t("inv_select_hint")
	elif cap <= 0:
		sel_title.text = _slot_label(sel_slot) + " · " + L.t("inv_slot_empty")
		inv_grid.visible = false
		grid_hint.visible = true
		grid_hint.text = L.t("inv_slot_empty")
	else:
		sel_title.text = _slot_label(sel_slot) + " · " + Items.display_name(cid)
		inv_grid.visible = true
		grid_hint.visible = false
		for i in range(cap):
			var b := _make_inv_cell(sel_slot, i, CELL_PX)
			_apply_cell(b, _cell(p, sel_slot, i))
			inv_grid.add_child(b)

func _rebuild_craft() -> void:
	_clear(craft_grid)
	var n := 3 if in_table else 2
	craft_grid.columns = n
	var grid: Array = _get_craft_grid()
	for i in range(n * n):
		var b := _make_craft_cell(i, CRAFT_PX)
		var data: Dictionary = grid[i] if i < grid.size() and grid[i] is Dictionary else {}
		b.set_cell_data(data)
		b.tooltip_text = _cell_tooltip(data)
		craft_grid.add_child(b)

func _refresh_capacity(p) -> void:
	var total: int = p.inv_total_capacity()
	var used: int = p.inv_used()
	capacity_nums.text = "%d / %d" % [used, total]
	var over := total > 0 and float(used) / float(total) > 0.8
	capacity_nums.add_theme_color_override("font_color", MenuStyle.GHOST_RUST if over else MenuStyle.GOLD)

func _refresh_result() -> void:
	var b = result_ui.get("btn")
	if b == null:
		return
	var r := _craft()
	if r.is_empty():
		b.set_cell_data({})
		b.tooltip_text = L.t("inv_result")
	else:
		b.set_cell_data({"id": r[1], "n": r[2]})
		var tt := Items.display_name(r[1])
		var desc := Items.desc_of(r[1])
		if desc != "":
			tt += "\n" + desc
		b.tooltip_text = tt

func _refresh_selection() -> void:
	for slot_name in WEAR_SLOTS:
		var w = wear_slots.get(slot_name)
		if w != null:
			w.selected = slot_name == sel_slot
			w.queue_redraw()

func _cursor_text() -> void:
	if cursor_lbl == null:
		return
	if cursor.is_empty():
		cursor_lbl.text = ""
	else:
		cursor_lbl.text = Items.name_of(str(cursor["id"])) \
			+ (" ×" + str(cursor["n"]) if int(cursor["n"]) > 1 else "")

# ---------------------------------------------------------------- 格子

func _make_inv_cell(slot_name: String, local: int, px: float) -> CellView:
	var b := CellView.new()
	b.size_px = px
	b.custom_minimum_size = Vector2(px, px)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.set_drag_forwarding(
		_drag_get.bind(b, slot_name, local),
		_drag_can.bind(b, slot_name, local),
		_drag_drop.bind(b, slot_name, local))
	b.gui_input.connect(_on_cell_gui_input.bind(b, slot_name, local))
	return b

func _make_craft_cell(idx: int, px: float) -> CellView:
	var b := CellView.new()
	b.size_px = px
	b.custom_minimum_size = Vector2(px, px)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.gui_input.connect(_on_craft_gui_input.bind(idx))
	return b

func _apply_cell(b: CellView, data: Dictionary) -> void:
	b.set_cell_data(data)
	b.tooltip_text = _cell_tooltip(data)

func _cell_tooltip(data: Dictionary) -> String:
	if data.is_empty():
		return ""
	var id := str(data.get("id", ""))
	var tt := Items.display_name(id)
	var desc := Items.desc_of(id)
	if desc != "":
		tt += "\n" + desc
	if int(data.get("n", 1)) > 1:
		tt += " ×" + str(data["n"])
	return tt

func _cell(p, slot_name: String, local: int) -> Dictionary:
	if p == null:
		return {}
	var items: Array = p.slot_items(slot_name)
	if local >= 0 and local < items.size() and items[local] is Dictionary:
		return items[local]
	return {}

func _set_cell(p, slot_name: String, local: int, val: Dictionary) -> void:
	var items: Array = p.slot_items(slot_name)
	if local >= 0 and local < items.size():
		items[local] = val

func _clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()

# ---------------------------------------------------------------- 穿戴槽

func _on_wear_input(ev: InputEvent, slot_name: String) -> void:
	if not (ev is InputEventMouseButton) or not ev.pressed:
		return
	if ev.button_index == MOUSE_BUTTON_LEFT:
		_select_slot(slot_name)
	elif ev.button_index == MOUSE_BUTTON_RIGHT:
		_unequip(slot_name)

func _select_slot(slot_name: String) -> void:
	sel_slot = slot_name
	_refresh_selection()
	var p = _player()
	if p != null:
		_rebuild_container(p)
		_cursor_text()

func _unequip(slot_name: String) -> void:
	var p = _player()
	if p == null:
		return
	var got: Dictionary = p.unequip_container(slot_name)
	if got.is_empty():
		return
	var cid := str(got.get("container", ""))
	var items: Array = got.get("items", [])
	for it in items:
		if it is Dictionary and not (it as Dictionary).is_empty():
			_return_to_player(p, str(it["id"]), int(it.get("n", 1)), it.get("meta", {}))
	_return_to_player(p, cid, 1, {})
	if sel_slot == slot_name:
		sel_slot = _default_sel(p)
	Game.msg(L.tf("inv_unequipped", [Items.display_name(cid)]), MenuStyle.BODY)
	Audio.play_at_player("world/drop")
	p.inv_updated()

func _default_sel(p) -> String:
	if p == null:
		return ""
	for slot_name in ["back", "chest", "satchel_l", "satchel_r", "waist", "towed"]:
		if str(p.inv.get(slot_name, {}).get("container", "")) != "":
			return slot_name
	return ""

func _slot_label(slot_name: String) -> String:
	var key := "slot_" + slot_name
	var text := L.t(key)
	return text if text != key else slot_name

func _wear_tooltip(slot_name: String, cid: String, first: Dictionary, used: int, cap: int) -> String:
	var slot_text := _slot_label(slot_name)
	if cid != "":
		return L.tf("inv_wear_tip", [Items.display_name(cid), used, cap])
	if not first.is_empty():
		var tt := slot_text + " · " + Items.display_name(str(first["id"]))
		if int(first.get("n", 1)) > 1:
			tt += " ×" + str(first["n"])
		return tt
	return slot_text + " · " + L.t("inv_slot_empty")

## 第一个能装下这个容器、且还空着的穿戴槽
func _free_wear_target(p, id: String) -> String:
	var targets: Array = CONTAINER_SLOTS.get(str(Items.get_def(id).get("slot", "")), [])
	for s in targets:
		if str(p.inv.get(str(s), {}).get("container", "")) == "":
			return str(s)
	return ""

func _equip_cursor() -> bool:
	var p = _player()
	if p == null or cursor.is_empty():
		return false
	var id := str(cursor.get("id", ""))
	var d := Items.get_def(id)
	if str(d.get("kind", "")) != "container":
		return false
	var target := _free_wear_target(p, id)
	if target == "":
		Game.msg(L.t("pack_already"), MenuStyle.GOLD_DIM)
		return false
	var data: Dictionary = cursor.duplicate(true)
	cursor = {}
	sel_slot = target
	if not p.equip_container(target, id):
		cursor = data
		return false
	Audio.play_at_player("world/pickup_1")
	Game.msg(L.tf("container_equipped", [Items.display_name(id), int(d.get("capacity", 0))]),
		MenuStyle.BODY)
	return true

# ---------------------------------------------------------------- 点击 / 拖放

func _on_cell_gui_input(ev: InputEvent, _b: Control, slot_name: String, local: int) -> void:
	if not (ev is InputEventMouseButton):
		return
	if ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_press = {"slot": slot_name, "local": local, "double": ev.double_click}
			_drag_active = false
		elif str(_press.get("slot", "")) == slot_name \
				and int(_press.get("local", -1)) == local and not _drag_active:
			var dbl: bool = bool(_press.get("double", false))
			_press = {}
			_click_cell(slot_name, local, dbl)
		else:
			_press = {}
	elif ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed:
		_click_cell_right(slot_name, local)

func _click_cell(slot_name: String, local: int, double: bool) -> void:
	var p = _player()
	if p == null:
		return
	if double and not cursor.is_empty():
		if str(Items.get_def(str(cursor.get("id", ""))).get("kind", "")) == "container":
			_equip_cursor()
			return
	var cell := _cell(p, slot_name, local)
	if cursor.is_empty():
		if not cell.is_empty():
			cursor = {"id": cell["id"], "n": cell["n"], "meta": cell.get("meta", {})}
			_set_cell(p, slot_name, local, {})
			p.inv_updated()
	elif cell.is_empty():
		_set_cell(p, slot_name, local, cursor.duplicate(true))
		cursor = {}
		p.inv_updated()
	elif str(cell["id"]) == str(cursor["id"]) and cell.get("meta", {}) == cursor.get("meta", {}):
		var st := Items.stack_of(str(cell["id"]))
		var can: int = mini(int(cursor["n"]), st - int(cell["n"]))
		if can > 0:
			cell["n"] = int(cell["n"]) + can
			cursor["n"] = int(cursor["n"]) - can
			if int(cursor["n"]) <= 0:
				cursor = {}
			p.inv_updated()
	else:
		var tmp: Dictionary = cursor.duplicate(true)
		cursor = {"id": cell["id"], "n": cell["n"], "meta": cell.get("meta", {})}
		_set_cell(p, slot_name, local, tmp)
		p.inv_updated()

func _click_cell_right(slot_name: String, local: int) -> void:
	var p = _player()
	if p == null or cursor.is_empty():
		return
	var cell := _cell(p, slot_name, local)
	if cell.is_empty():
		_set_cell(p, slot_name, local,
			{"id": cursor["id"], "n": 1, "meta": (cursor.get("meta", {}) as Dictionary).duplicate(true)})
		cursor["n"] = int(cursor["n"]) - 1
		if int(cursor["n"]) <= 0:
			cursor = {}
		p.inv_updated()
	elif str(cell["id"]) == str(cursor["id"]) and cell.get("meta", {}) == cursor.get("meta", {}):
		var st := Items.stack_of(str(cell["id"]))
		if int(cell["n"]) < st:
			cell["n"] = int(cell["n"]) + 1
			cursor["n"] = int(cursor["n"]) - 1
			if int(cursor["n"]) <= 0:
				cursor = {}
			p.inv_updated()

# ---- 拖放：只在背包格之间交换/合并 ----

func _drag_get(_at: Vector2, b: Control, slot_name: String, local: int) -> Variant:
	if not cursor.is_empty() or _drag_active:
		return null
	var p = _player()
	if p == null:
		return null
	var cell := _cell(p, slot_name, local)
	if cell.is_empty():
		return null
	_press = {}
	_drag_active = true
	b.set_drag_preview(_drag_preview(cell))
	return {"slot": slot_name, "local": local}

func _drag_can(_at: Vector2, data: Variant, _b: Control, slot_name: String, local: int) -> bool:
	if typeof(data) != TYPE_DICTIONARY:
		return false
	return not (str(data.get("slot", "")) == slot_name and int(data.get("local", -1)) == local)

func _drag_drop(_at: Vector2, data: Variant, _b: Control, slot_name: String, local: int) -> void:
	_drag_active = false
	if typeof(data) != TYPE_DICTIONARY:
		return
	var p = _player()
	if p == null:
		return
	var from_slot := str(data.get("slot", ""))
	var from_local := int(data.get("local", -1))
	if from_slot == slot_name and from_local == local:
		return
	var src := _cell(p, from_slot, from_local)
	if src.is_empty():
		return
	var dst := _cell(p, slot_name, local)
	if dst.is_empty():
		_set_cell(p, slot_name, local, src)
		_set_cell(p, from_slot, from_local, {})
	elif str(dst["id"]) == str(src["id"]) and dst.get("meta", {}) == src.get("meta", {}):
		var st := Items.stack_of(str(dst["id"]))
		var can: int = mini(int(src["n"]), st - int(dst["n"]))
		if can <= 0:
			return
		dst["n"] = int(dst["n"]) + can
		src["n"] = int(src["n"]) - can
		if int(src["n"]) <= 0:
			_set_cell(p, from_slot, from_local, {})
	else:
		_set_cell(p, from_slot, from_local, dst)
		_set_cell(p, slot_name, local, src)
	p.inv_updated()

func _drag_preview(cell: Dictionary) -> Control:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(40, 40)
	var sb := StyleBoxFlat.new()
	sb.bg_color = MenuStyle.INK_SOFT
	sb.border_color = MenuStyle.GOLD_DIM
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", sb)
	var id := str(cell.get("id", ""))
	var t := Icons.item_tex(id)
	if t == null:
		t = Icons.white_tex()
	pc.add_child(Icons.make_icon(t, 30.0, Icons.item_color(id)))
	return pc

# ---------------------------------------------------------------- 合成

func _get_craft_grid() -> Array:
	var main = get_tree().get_first_node_in_group("game")
	if main and main.has_method("get_craft_grid"):
		return main.get_craft_grid(in_table)
	return []

func _set_craft_slot(idx: int, val: Dictionary) -> void:
	var main = get_tree().get_first_node_in_group("game")
	if main and main.has_method("set_craft_slot"):
		main.set_craft_slot(in_table, idx, val)

func _on_craft_gui_input(ev: InputEvent, idx: int) -> void:
	if not (ev is InputEventMouseButton) or not ev.pressed:
		return
	var grid := _get_craft_grid()
	if idx < 0 or idx >= grid.size():
		return
	var gslot: Dictionary = grid[idx]
	if ev.button_index == MOUSE_BUTTON_LEFT:
		if cursor.is_empty() and not gslot.is_empty():
			cursor = gslot.duplicate(true)
			_set_craft_slot(idx, {})
		elif not cursor.is_empty():
			if gslot.is_empty():
				_set_craft_slot(idx, cursor.duplicate(true))
				cursor = {}
			elif str(gslot["id"]) == str(cursor["id"]):
				gslot["n"] = int(gslot["n"]) + int(cursor["n"])
				cursor = {}
		refresh(true)
	elif ev.button_index == MOUSE_BUTTON_RIGHT and not cursor.is_empty():
		if gslot.is_empty() or str(gslot["id"]) == str(cursor["id"]):
			_set_craft_slot(idx, {
				"id": cursor["id"],
				"n": int(gslot.get("n", 0)) + 1,
				"meta": (cursor.get("meta", {}) as Dictionary).duplicate(true),
			})
			cursor["n"] = int(cursor["n"]) - 1
			if int(cursor["n"]) <= 0:
				cursor = {}
		refresh(true)

func _craft() -> Array:
	var kinds := []
	for s in _get_craft_grid():
		if not s.is_empty():
			kinds.append(s["id"])
	var r := Recipes.match_recipe(kinds, in_table)
	if r.is_empty():
		return []
	return [r, r["out"], int(r.get("n", 1))]

func _craft_click() -> void:
	var r := _craft()
	if r.is_empty():
		return
	var grid := _get_craft_grid()
	for gi in range(grid.size()):
		var s: Dictionary = grid[gi]
		if not s.is_empty():
			s["n"] = int(s["n"]) - 1
			if int(s["n"]) <= 0:
				_set_craft_slot(gi, {})
			else:
				_set_craft_slot(gi, s)
	var p = _player()
	if p == null:
		return
	var left: int = p.give(r[1], int(r[2]))
	_drop_leftover(p, str(r[1]), left, {})
	Audio.play_at_player("world/craft")
	refresh(true)

## 背包放不下的东西落到脚下：合成/卸下已经动了物品，不能凭空消失
func _drop_leftover(p, id: String, left: int, meta: Dictionary) -> void:
	if p == null or left <= 0:
		return
	get_tree().call_group("level", "spawn_pickup", id, left,
		p.global_position + Vector3(0, 0.4, 0), meta)
	Game.msg(L.t("inv_full"), MenuStyle.GHOST_RUST)

func _return_to_player(p, id: String, n: int, meta) -> void:
	var left: int = p.give(id, n, meta)
	_drop_leftover(p, id, left, meta)

# ---------------------------------------------------------------- 工具

func _player():
	return get_tree().get_first_node_in_group("player")

# ---------------------------------------------------------------- 自绘控件

## 人形轮廓：头/躯干/双臂/双腿，全部用 MenuStyle 令牌。
class BodyFigure:
	extends Control
	const MS := preload("res://scripts/ui/menu_style.gd")

	func _draw() -> void:
		var torso := StyleBoxFlat.new()
		torso.bg_color = MS.INK_SOFT
		torso.border_color = MS.GOLD_DIM
		torso.set_border_width_all(1)
		torso.set_corner_radius_all(10)
		draw_style_box(torso, Rect2(76, 62, 48, 96))
		draw_circle(Vector2(100, 32), 19.0, MS.INK_SOFT)
		draw_arc(Vector2(100, 32), 19.0, 0.0, TAU, 40, MS.GOLD_DIM, 1.2, true)
		draw_line(Vector2(100, 50), Vector2(100, 63), MS.GOLD_DIM, 1.0, true)
		var arm_l := PackedVector2Array([Vector2(80, 70), Vector2(60, 110), Vector2(54, 148)])
		var arm_r := PackedVector2Array([Vector2(120, 70), Vector2(140, 110), Vector2(146, 148)])
		draw_polyline(arm_l, MS.GOLD_DIM, 5.0, true)
		draw_polyline(arm_r, MS.GOLD_DIM, 5.0, true)
		var leg_l := PackedVector2Array([Vector2(90, 158), Vector2(86, 196), Vector2(82, 242)])
		var leg_r := PackedVector2Array([Vector2(110, 158), Vector2(114, 196), Vector2(118, 242)])
		draw_polyline(leg_l, MS.GOLD_DIM, 6.0, true)
		draw_polyline(leg_r, MS.GOLD_DIM, 6.0, true)
		draw_line(Vector2(58, 248), Vector2(142, 248),
			Color(MS.GOLD_DIM.r, MS.GOLD_DIM.g, MS.GOLD_DIM.b, 0.35), 1.0, true)

## 一个物品格：底色 + 细描边 + 图标 + 短名 + 数量
class CellView:
	extends Button
	const MS := preload("res://scripts/ui/menu_style.gd")
	const ICONS := preload("res://scripts/ui/ui_icons.gd")

	var cell_data: Dictionary = {}
	var size_px := 48.0
	var hover := false
	var _font: Font = null

	func _ready() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var empty := StyleBoxEmpty.new()
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(st, empty)
		_font = MS.system_font(400)
		mouse_entered.connect(_hover_in)
		mouse_exited.connect(_hover_out)

	func _hover_in() -> void:
		hover = true
		queue_redraw()

	func _hover_out() -> void:
		hover = false
		queue_redraw()

	func set_cell_data(d: Dictionary) -> void:
		cell_data = d
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(MS.INK_SOFT.r, MS.INK_SOFT.g, MS.INK_SOFT.b, 0.55))
		if hover:
			draw_rect(r, MS.GOLD, false, 1.0)
		else:
			draw_rect(r, Color(MS.GOLD_DIM.r, MS.GOLD_DIM.g, MS.GOLD_DIM.b, 0.6), false, 1.0)
		if cell_data.is_empty():
			return
		var id := str(cell_data.get("id", ""))
		var n := int(cell_data.get("n", 1))
		var tex := ICONS.item_tex(id)
		var col := ICONS.item_color(id)
		var ic_sz := 26.0 if size.x >= 46.0 else 24.0
		var ic_pos := Vector2((size.x - ic_sz) * 0.5, 2.0)
		if tex != null:
			draw_texture_rect(tex, Rect2(ic_pos, Vector2(ic_sz, ic_sz)), false, col)
		else:
			draw_rect(Rect2(ic_pos + Vector2(3, 3), Vector2(ic_sz - 6, ic_sz - 6)), col)
		if _font == null:
			return
		draw_string(_font, Vector2(0, size.y - 3.0), ICONS.short_name(id, 5),
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 8, MS.BODY)
		if n > 1:
			draw_string_outline(_font, Vector2(0, 12.0), str(n),
				HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3.0, 9, 3, Color(0, 0, 0, 0.8))
			draw_string(_font, Vector2(0, 12.0), str(n),
				HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3.0, 9, MS.GOLD)

## 穿戴槽：空着是虚线框；装了容器显示容器色块 + 已用/容量；手持物显示图标 + 数量
class WearSlot:
	extends Control
	const MS := preload("res://scripts/ui/menu_style.gd")
	const ICONS := preload("res://scripts/ui/ui_icons.gd")

	var slot_key := ""
	var container_id := ""
	var item: Dictionary = {}
	var used := 0
	var cap := 0
	var selected := false
	var hover := false
	var _font: Font = null

	func _ready() -> void:
		_font = MS.system_font(400)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(_hover_in)
		mouse_exited.connect(_hover_out)

	func _hover_in() -> void:
		hover = true
		queue_redraw()

	func _hover_out() -> void:
		hover = false
		queue_redraw()

	func set_state(cid: String, first: Dictionary, u: int, c: int, sel: bool) -> void:
		container_id = cid
		item = first
		used = u
		cap = c
		selected = sel
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var empty := container_id == "" and item.is_empty()
		var bg_a := 0.35 if empty else 0.72
		draw_rect(r, Color(MS.INK_SOFT.r, MS.INK_SOFT.g, MS.INK_SOFT.b, bg_a))
		if selected:
			draw_rect(r, MS.GOLD, false, 2.0)
		elif hover:
			draw_rect(r, MS.GOLD, false, 1.0)
		elif empty:
			_dashed(r.grow(-0.5), Color(MS.GOLD_DIM.r, MS.GOLD_DIM.g, MS.GOLD_DIM.b, 0.55))
		else:
			draw_rect(r, Color(MS.GOLD_DIM.r, MS.GOLD_DIM.g, MS.GOLD_DIM.b, 0.9), false, 1.0)
		if container_id != "":
			_draw_block(container_id)
			if _font != null:
				draw_string(_font, Vector2(0, size.y - 2.0), "%d/%d" % [used, cap],
					HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3.0, 7, MS.GOLD)
		elif not item.is_empty():
			var id := str(item.get("id", ""))
			_draw_block(id)
			if _font != null and int(item.get("n", 1)) > 1:
				draw_string(_font, Vector2(0, size.y - 2.0), str(item.get("n", 1)),
					HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3.0, 7, MS.GOLD)

	func _draw_block(id: String) -> void:
		var tex := ICONS.item_tex(id)
		var col := ICONS.item_color(id)
		var ir := Rect2(Vector2((size.x - 18.0) * 0.5, 2.0), Vector2(18.0, 18.0))
		if tex != null:
			draw_texture_rect(tex, ir, false, col)
		else:
			draw_rect(Rect2(ir.position + Vector2(2, 2), ir.size - Vector2(4, 4)), col)

	func _dashed(r: Rect2, col: Color) -> void:
		draw_dashed_line(r.position, Vector2(r.end.x, r.position.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(r.end.x, r.position.y), r.end, col, 1.0, 3.0)
		draw_dashed_line(r.end, Vector2(r.position.x, r.end.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(r.position.x, r.end.y), r.position, col, 1.0, 3.0)
