extends CanvasLayer
## 槽位背包：左侧人形 + 穿戴槽，右侧口袋与当前容器格子，下方随身合成与配方书。
## 数据全部走 player 的槽位字典接口（slot_items / slot_capacity / equip_container …）。
## 格子与按钮一律运行时生成，场景文件里只有根节点。

const MenuStyle := preload("res://scripts/ui/menu_style.gd")
const Icons := preload("res://scripts/ui/ui_icons.gd")
const Kit := preload("res://scripts/ui/w95_kit.gd")

## 窗口按 1280x720 基准设计，超出会被拉伸裁掉
const WIN_W := 900.0
const WIN_H := 640.0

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
## 穿戴槽在 240x344 人形画布上的位置（40x40）。
## 手持槽压在手背上，胸挂/腰包压在躯干中轴，挎包与背包落在身侧，脚下留给拖挂容器。
const WEAR_POS := {
	"hand_l": Vector2(58, 196),
	"hand_r": Vector2(150, 196),
	"satchel_l": Vector2(62, 132),
	"satchel_r": Vector2(146, 132),
	"back": Vector2(104, 66),
	"chest": Vector2(104, 98),
	"waist": Vector2(104, 130),
	"towed": Vector2(104, 300),
}
const CELL_PX := 72.0
const CRAFT_PX := 64.0
const WEAR_PX := 32.0
const FIG_SIZE := Vector2(240, 344)
## 配方书：宽 160（物品名放大到 15px 后需要更宽），最多列 5 条，超出折成「还有 N 项」
const BOOK_W := 160.0
const BOOK_ROWS := 5

var panel: Control
var wrap_ref: Control
var win_ref: Control
var body_ref: Control
var tabs_ref: Control
var status_lbl: Label
var tab := 0
var page_inv: Control
var page_craft: Control
var page_trade: Control
var page_mp: Control
var frame_ref: Control
var close_btn: Button
var title_ref: Label
var pocket_title: Label
var sel_title: Label
var pocket_grid: GridContainer
var inv_grid: GridContainer
var craft_grid: GridContainer
var craft_title: Label
var craft_book_title: Label
var result_title: Label
var craft_book_list: VBoxContainer
var empty_box: Control
var empty_main: Label
var empty_sub: Label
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
	bg.color = Color(0, 0, 0, 0.72)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	var center := Control.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_CENTER)
	center.offset_left = -WIN_W * 0.5
	center.offset_top = -WIN_H * 0.5
	center.offset_right = WIN_W * 0.5
	center.offset_bottom = WIN_H * 0.5
	panel.add_child(center)
	wrap_ref = center

	# Win95 窗口：深蓝标题栏 + 浅灰面板，关闭按钮由 Kit 一起建好
	var w := Kit.window(WIN_W, WIN_H, "M.E.G. FIELD TERMINAL v1.4", close)
	win_ref = w["win"]
	body_ref = w["body"]
	center.add_child(win_ref)
	close_btn = win_ref.get_node_or_null("CloseBtn")
	title_ref = win_ref.get_node_or_null("WinTitle")

	tabs_ref = Kit.tabs([
		L.t("inv_tab_items"), L.t("inv_tab_craft"),
		L.t("inv_tab_trade"), L.t("inv_tab_mp"),
	])
	tabs_ref.name = "Tabs"
	tabs_ref.position = Vector2(10, 6)
	tabs_ref.on_pick = func(i):
		tab = i
		Audio.play_ui("switch")
		_show_page()
	body_ref.add_child(tabs_ref)

	page_inv = _page("PageInv")
	page_craft = _page("PageCraft")
	page_trade = _page("PageTrade")
	page_mp = _page("PageMp")
	_build_inventory_page()
	_build_craft_page()
	_build_trade_page()
	_build_mp_page()

	# 底部状态条：凹槽 + 一行读数
	var status := Panel.new()
	status.name = "Status"
	status.position = Vector2(10, WIN_H - 55)
	status.size = Vector2(WIN_W - 20, 22)
	status.add_theme_stylebox_override("panel", Kit.sunken(Kit.FACE))
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_ref.add_child(status)
	status_lbl = Kit.label("", 12, Kit.BLACK)
	status_lbl.name = "StatusText"
	status_lbl.position = Vector2(6, 2)
	status.add_child(status_lbl)

	cursor_lbl = Label.new()
	cursor_lbl.name = "Cursor"
	cursor_lbl.add_theme_font_size_override("font_size", 12)
	cursor_lbl.add_theme_color_override("font_color", Kit.BLACK)
	cursor_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cursor_lbl)
	_show_page()

func _page(n: String) -> Control:
	var c := Control.new()
	c.name = n
	c.position = Vector2(10, 40)
	c.size = Vector2(WIN_W - 22, WIN_H - 102)
	c.visible = false
	body_ref.add_child(c)
	return c

func _show_page() -> void:
	if page_inv == null:
		return
	page_inv.visible = tab == 0
	page_craft.visible = tab == 1
	page_trade.visible = tab == 2
	page_mp.visible = tab == 3
	if tabs_ref != null:
		tabs_ref.set_active(tab)
	if is_open():
		refresh()

func _build_inventory_page() -> void:
	# 左：个人物品（当前容器）
	var left := Kit.group("PERSONAL INVENTORY", 486, 536)
	left.position = Vector2(0, 0)
	page_inv.add_child(left)

	sel_title = Kit.label("", 12, Kit.BLACK)
	sel_title.name = "SelTitle"
	sel_title.position = Vector2(10, 18)
	left.add_child(sel_title)

	inv_grid = GridContainer.new()
	inv_grid.name = "InvGrid"
	inv_grid.columns = 6
	inv_grid.position = Vector2(10, 42)
	inv_grid.add_theme_constant_override("h_separation", 4)
	inv_grid.add_theme_constant_override("v_separation", 4)
	left.add_child(inv_grid)

	empty_box = EmptyBox.new()
	empty_box.name = "EmptyBox"
	empty_box.position = Vector2(10, 42)
	empty_box.size = Vector2(452, 376)
	left.add_child(empty_box)
	var empty_col := VBoxContainer.new()
	empty_col.name = "EmptyCol"
	empty_col.set_anchors_preset(Control.PRESET_FULL_RECT)
	empty_col.alignment = BoxContainer.ALIGNMENT_CENTER
	empty_col.add_theme_constant_override("separation", 4)
	empty_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_box.add_child(empty_col)
	empty_main = _make_label("", 12, Kit.MID_DARK)
	empty_main.name = "EmptyMain"
	empty_main.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_col.add_child(empty_main)
	empty_sub = _make_label("", 12, Kit.MID_DARK)
	empty_sub.name = "EmptySub"
	empty_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_col.add_child(empty_sub)

	capacity_prefix = _make_label("", 12, Kit.BLACK)
	capacity_prefix.position = Vector2(10, 508)
	left.add_child(capacity_prefix)
	capacity_nums = _make_label("", 12, Kit.BLACK)
	capacity_nums.position = Vector2(110, 508)
	left.add_child(capacity_nums)

	# 右：装备（人形 + 穿戴槽 + 口袋）
	var right := Kit.group("EQUIPMENT", 372, 536)
	right.position = Vector2(494, 0)
	page_inv.add_child(right)

	var figure := BodyFigure.new()
	figure.name = "Body"
	figure.position = Vector2(66, 22)
	figure.size = FIG_SIZE
	right.add_child(figure)
	for slot_name in WEAR_SLOTS:
		var ws := WearSlot.new()
		ws.name = "Wear_" + slot_name
		ws.slot_key = slot_name
		ws.size = Vector2(WEAR_PX, WEAR_PX)
		ws.position = WEAR_POS[slot_name]
		ws.gui_input.connect(_on_wear_input.bind(slot_name))
		figure.add_child(ws)
		wear_slots[slot_name] = ws

	pocket_title = Kit.label("", 12, Kit.BLACK)
	pocket_title.name = "PocketTitle"
	pocket_title.position = Vector2(36, 428)
	right.add_child(pocket_title)

	pocket_grid = GridContainer.new()
	pocket_grid.name = "PocketGrid"
	pocket_grid.columns = 4
	# 4 格 × 72 + 3 条 4px 缝 = 300，在 372 宽的面板里居中，左右各留 36。
	# 之前固定在 x=8，右边空出一大块，看着像没排完。
	pocket_grid.position = Vector2(36, 456)
	pocket_grid.add_theme_constant_override("h_separation", 4)
	pocket_grid.add_theme_constant_override("v_separation", 4)
	# 格子宽度由 GridContainer 按内容算，构建时拿不到最终尺寸；
	# 等它排完再按面板宽度居中一次，左右留白才一样。
	pocket_grid.resized.connect(func():
		pocket_grid.position.x = (right.size.x - pocket_grid.size.x) * 0.5
		if pocket_title != null:
			pocket_title.position.x = pocket_grid.position.x)
	right.add_child(pocket_grid)

func _build_craft_page() -> void:
	var g := Kit.group("CRAFTING", 540, 536)
	g.position = Vector2(0, 0)
	page_craft.add_child(g)

	craft_title = Kit.label("", 12, Kit.BLACK)
	craft_title.name = "CraftTitle"
	craft_title.position = Vector2(10, 18)
	g.add_child(craft_title)

	var row := HBoxContainer.new()
	row.name = "CraftRow"
	row.position = Vector2(10, 44)
	row.add_theme_constant_override("separation", 10)
	g.add_child(row)

	craft_grid = GridContainer.new()
	craft_grid.name = "CraftGrid"
	craft_grid.columns = 2
	craft_grid.add_theme_constant_override("h_separation", 4)
	craft_grid.add_theme_constant_override("v_separation", 4)
	row.add_child(craft_grid)

	var arrow := Kit.label("→", 12, Kit.BLACK)
	arrow.name = "Arrow"
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow)

	var res := CellView.new()
	res.name = "ResultBtn"
	res.size_px = CRAFT_PX
	res.custom_minimum_size = Vector2(CRAFT_PX, CRAFT_PX)
	res.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	res.pressed.connect(_craft_click)
	row.add_child(res)
	result_ui = {"btn": res}

	result_title = Kit.label("", 12, Kit.BLACK)
	result_title.name = "ResultTitle"
	result_title.position = Vector2(10, 330)
	g.add_child(result_title)

	var book := Kit.group("RECIPES", 326, 536)
	book.position = Vector2(548, 0)
	page_craft.add_child(book)
	craft_book_title = Kit.label("", 12, Kit.BLACK)
	craft_book_title.name = "BookTitle"
	craft_book_title.position = Vector2(10, 18)
	book.add_child(craft_book_title)
	craft_book_list = VBoxContainer.new()
	craft_book_list.name = "BookList"
	craft_book_list.position = Vector2(10, 42)
	craft_book_list.size = Vector2(300, 460)
	craft_book_list.add_theme_constant_override("separation", 2)
	book.add_child(craft_book_list)

func _build_trade_page() -> void:
	var g := Kit.group("TRADE / BARTER", 874, 536)
	g.position = Vector2(0, 0)
	page_trade.add_child(g)
	var l := Kit.label(L.t("inv_trade_soon"), 12, Kit.MID_DARK)
	l.position = Vector2(10, 24)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(840, 0)
	g.add_child(l)

func _build_mp_page() -> void:
	var g := Kit.group("MULTIPLAYER", 874, 536)
	g.position = Vector2(0, 0)
	page_mp.add_child(g)
	var l := Kit.label(L.t("inv_mp_soon"), 12, Kit.MID_DARK)
	l.position = Vector2(10, 24)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(840, 0)
	g.add_child(l)

func _make_label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	# 旧的暗色主题靠亮金/冷白区分层级；Win95 面板上只有黑与深灰两级
	l.add_theme_color_override("font_color", Kit.MID_DARK if col == MenuStyle.MUTED else Kit.BLACK)
	var f := MenuStyle.display_font(400)
	if f != null:
		l.add_theme_font_override("font", f)
	# 字号整体放大后行高 +3px，避免多行文本和格子互相挤压
	l.add_theme_constant_override("line_spacing", 3)
	return l

## 分区标题：14px、字距 +2、眉标金；Label 没有字距属性，用 FontVariation.spacing_glyph
func _make_section_label(text: String) -> Label:
	return _make_label(text, 12, Kit.BLACK)

## 分区之间的 1px 分隔线
func _make_divider() -> ColorRect:
	var r := ColorRect.new()
	r.name = "Divider"
	r.color = MenuStyle.GOLD_FAINT
	r.custom_minimum_size = Vector2(0, 1)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

## 右上角关闭按钮（×）
func _add_close_button() -> void:
	if close_btn != null and is_instance_valid(close_btn):
		return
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
	# 关闭按钮由 Kit.window 直接摆在标题栏里，不再需要跟面板位置同步
	pass

## 面板高度随合成格模式变化：3x3 工作台比 2x2 多一行 64px 格
func _fit_panel() -> void:
	# 窗口固定尺寸；3x3 工作台的合成格也放得下，不再按模式改高度
	pass

# ---------------------------------------------------------------- 开关

func open_crafting(table_mode: bool) -> void:
	open(table_mode)

func open(table_mode: bool) -> void:
	in_table = table_mode
	_fit_panel()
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
	_rebuild_book(p)
	_refresh_capacity(p)
	_refresh_result()
	_cursor_text()

func _apply_lang() -> void:
	if title_ref != null:
		title_ref.text = "M.E.G. FIELD TERMINAL v1.4"
	if tabs_ref != null:
		tabs_ref.set_titles([
			L.t("inv_tab_items"), L.t("inv_tab_craft"),
			L.t("inv_tab_trade"), L.t("inv_tab_mp"),
		])
	if pocket_title != null:
		pocket_title.text = L.t("inv_pockets")
	if capacity_prefix != null:
		capacity_prefix.text = L.t("inv_capacity") + " " + L.t("inv_used_short")
	if craft_title != null:
		craft_title.text = L.t("inv_craft_table") if in_table else L.t("inv_craft")
	if craft_book_title != null:
		craft_book_title.text = L.t("inv_recipes")
	if result_title != null:
		result_title.text = L.t("inv_result")
	if empty_main != null:
		empty_main.text = L.t("inv_no_container")
	if empty_sub != null:
		empty_sub.text = L.t("inv_equip_hint")
	if close_btn != null:
		close_btn.tooltip_text = L.t("close")
	if status_lbl != null:
		status_lbl.text = "STATUS: NOMINAL  //  " + L.t("inv_title")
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
		empty_box.visible = true
	elif cap <= 0:
		sel_title.text = _slot_label(sel_slot) + " · " + L.t("inv_slot_empty")
		inv_grid.visible = false
		empty_box.visible = true
	else:
		sel_title.text = _slot_label(sel_slot) + " · " + Items.display_name(cid)
		inv_grid.visible = true
		empty_box.visible = false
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

## 配方书：用背包 + 合成格里的现有材料匹配配方表，最多列 5 条。
## 同一产物有多条配方（杏仁水炸弹三种做法）只列一次，避免重复占行。
func _rebuild_book(p) -> void:
	if craft_book_list == null:
		return
	_clear(craft_book_list)
	var have := {}
	if p != null:
		for i in range(p.inv_total_capacity()):
			var s: Dictionary = p.flat_item(i)
			if s.is_empty():
				continue
			var id := str(s.get("id", ""))
			have[id] = int(have.get(id, 0)) + int(s.get("n", 1))
	for gs in _get_craft_grid():
		if gs is Dictionary and not (gs as Dictionary).is_empty():
			var gid := str(gs.get("id", ""))
			have[gid] = int(have.get(gid, 0)) + int(gs.get("n", 1))
	var seen := {}
	var outs: Array = []
	for r in Recipes.craftable_now(have, in_table):
		var oid := str(r.get("out", ""))
		if oid == "" or seen.has(oid):
			continue
		seen[oid] = true
		outs.append(oid)
	if outs.is_empty():
		var none := _make_label(L.t("inv_no_recipes"), 12, MenuStyle.MUTED)
		none.name = "NoRecipes"
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		craft_book_list.add_child(none)
		return
	var shown: int = mini(outs.size(), BOOK_ROWS)
	for i in range(shown):
		craft_book_list.add_child(_book_row(str(outs[i])))
	if outs.size() > BOOK_ROWS:
		var more := _make_label(L.tf("inv_more_recipes", [outs.size() - BOOK_ROWS]), 12, MenuStyle.MUTED)
		more.name = "More"
		craft_book_list.add_child(more)

## 配方书的一条：物品图标 + 名称（超宽省略）
func _book_row(id: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var t := Icons.item_tex(id)
	if t == null:
		t = Icons.white_tex()
	var ic := Icons.make_icon(t, 20.0, Icons.item_color(id))
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var l := _make_label(Items.name_of(id), 15, MenuStyle.BODY)
	l.name = "Name"
	l.clip_text = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	return row

func _refresh_capacity(p) -> void:
	var total: int = p.inv_total_capacity()
	var used: int = p.inv_used()
	capacity_nums.text = "%d / %d" % [used, total]
	var over := total > 0 and used > total
	capacity_nums.add_theme_color_override("font_color", Color(0.55, 0.10, 0.10) if over else Kit.BLACK)
	if status_lbl != null:
		status_lbl.text = "STATUS: %s  //  %d / %d" % ["OVERWEIGHT" if over else "NOMINAL", used, total]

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
	# 内容物跟着容器一起回到手里，不散落。
	# 这样"空包单手拎、装满只能双手抱或背回去"才成立。
	var packed: Array = []
	for it in items:
		if it is Dictionary and not (it as Dictionary).is_empty():
			packed.append(it)
	var meta := {}
	if not packed.is_empty():
		meta["items"] = packed
	_return_to_player(p, cid, 1, meta)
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
	var carried: Array = data.get("meta", {}).get("items", [])
	if not p.equip_container(target, id, carried):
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

## 人形剪影：躯干（头颈、斜方肌、肩胸、腰胯、双腿与脚）一条闭合轮廓，
## 双臂各一条独立轮廓，在腋下留出自然缝隙；顶点色按高度做柔和渐变，
## 外圈 1px 发丝线。不再有圆头关节和火柴棍。
class BodyFigure:
	extends Control
	const MS := preload("res://scripts/ui/menu_style.gd")
	const W := 240.0
	## 躯干：头顶 → 右侧头颈 → 斜方肌 → 肩峰 → 腋窝 → 右腰胯 → 右腿 → 右脚 →
	## 左脚 → 左腿 → 左腋窝 → 左肩 → 颈部 → 头顶。
	## 坐标按 240x344 画布，肩宽 96、腰宽 56、头顶 y=15、脚底 y=300。
	const TORSO := [
	Vector2(120, 15), Vector2(125, 16), Vector2(130, 20), Vector2(133, 26),
	Vector2(134, 33), Vector2(132, 41), Vector2(129, 47), Vector2(125, 51),
	Vector2(125, 53), Vector2(126, 57), Vector2(128, 61), Vector2(134, 64),
	Vector2(141, 67), Vector2(147, 70), Vector2(154, 73), Vector2(153, 81),
	Vector2(149, 89), Vector2(147, 97), Vector2(150, 107), Vector2(148, 119),
	Vector2(146, 131), Vector2(143, 142), Vector2(142, 152), Vector2(147, 162),
	Vector2(150, 172), Vector2(149, 182), Vector2(147, 196), Vector2(145, 210),
	Vector2(144, 225), Vector2(143, 238), Vector2(144, 250), Vector2(142, 262),
	Vector2(140, 273), Vector2(139, 283), Vector2(142, 291), Vector2(143, 298),
	Vector2(142, 300), Vector2(135, 300), Vector2(133, 297), Vector2(132, 291),
	Vector2(131, 283), Vector2(130, 273), Vector2(129, 262), Vector2(128, 250),
	Vector2(127, 238), Vector2(126, 225), Vector2(126, 210), Vector2(126, 196),
	Vector2(120, 192), Vector2(114, 196), Vector2(114, 210), Vector2(114, 225),
	Vector2(113, 238), Vector2(112, 250), Vector2(111, 262), Vector2(110, 273),
	Vector2(109, 283), Vector2(108, 291), Vector2(107, 297), Vector2(105, 300),
	Vector2(98, 300), Vector2(97, 298), Vector2(98, 291), Vector2(101, 283),
	Vector2(100, 273), Vector2(98, 262), Vector2(96, 250), Vector2(97, 238),
	Vector2(96, 225), Vector2(95, 210), Vector2(93, 196), Vector2(91, 182),
	Vector2(90, 172), Vector2(93, 162), Vector2(98, 152), Vector2(97, 142),
	Vector2(94, 131), Vector2(92, 119), Vector2(90, 107), Vector2(93, 97),
	Vector2(91, 89), Vector2(87, 81), Vector2(86, 73), Vector2(93, 70),
	Vector2(99, 67), Vector2(106, 64), Vector2(112, 61), Vector2(114, 57),
	Vector2(115, 53), Vector2(115, 51), Vector2(111, 47), Vector2(108, 41),
	Vector2(106, 33), Vector2(107, 26), Vector2(110, 20), Vector2(115, 16),
	]
	## 右臂：肩峰 → 三角肌 → 上臂 → 肘 → 前臂 → 手 → 内侧回到腋窝。
	## 腋窝到肩峰那条接缝由躯干轮廓负责，这里只描外侧和内侧。
	const ARM_R := [
	Vector2(154, 73), Vector2(158, 77), Vector2(160, 86), Vector2(161, 97),
	Vector2(162, 109), Vector2(163, 121), Vector2(164, 133), Vector2(165, 145),
	Vector2(166, 157), Vector2(167, 169), Vector2(168, 181), Vector2(169, 191),
	Vector2(170, 199), Vector2(172, 207), Vector2(172, 217), Vector2(169, 225),
	Vector2(165, 228), Vector2(161, 224), Vector2(159, 215), Vector2(158, 205),
	Vector2(157, 197), Vector2(156, 189), Vector2(155, 181), Vector2(154, 169),
	Vector2(153, 157), Vector2(152, 145), Vector2(151, 133), Vector2(150, 121),
	Vector2(149, 109), Vector2(148, 97), Vector2(147, 87), Vector2(146, 79),
	]

	func _draw() -> void:
		# 脚下一层软影，让人形站在面板上
		_ellipse(Vector2(120, 301), 42.0, 7.0, Color(0, 0, 0, 0.10))
		_ellipse(Vector2(120, 301), 30.0, 5.0, Color(0, 0, 0, 0.15))
		var torso := PackedVector2Array(TORSO)
		var arm_r := _arm_r()
		var arm_l := PackedVector2Array()
		for p in arm_r:
			arm_l.append(Vector2(W - p.x, p.y))
		for shape in [torso, arm_r, arm_l]:
			draw_polygon(shape, _cols(shape))
		_stroke(torso, true)
		_stroke(arm_r, false)
		_stroke(arm_l, false)

	## 手臂越往下越向身体收一点，避免站姿张得太开。
	func _arm_r() -> PackedVector2Array:
		var pts := PackedVector2Array()
		for p in ARM_R:
			var t := clampf((p.y - 73.0) / 147.0, 0.0, 1.0)
			pts.append(Vector2(p.x - 6.0 * t, p.y))
		return pts

	## 高度渐变：肩背略亮，脚踝沉下去，让剪影有体积但不抢物品格。
	func _cols(pts: PackedVector2Array) -> PackedColorArray:
		var top := Color(0.60, 0.60, 0.60, 1.0)
		var bottom := Color(0.72, 0.72, 0.72, 1.0)
		var cols := PackedColorArray()
		for p in pts:
			var k := clampf((p.y - 15.0) / 285.0, 0.0, 1.0)
			cols.append(top.lerp(bottom, k))
		return cols

	func _stroke(pts: PackedVector2Array, closed: bool) -> void:
		var line := pts.duplicate()
		if closed:
			line.append(pts[0])
		draw_polyline(line, Color(0, 0, 0, 0.85), 1.0, true)

	func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in range(32):
			var a := TAU * float(i) / 32.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_colored_polygon(pts, col)

## 面板外框：StyleBoxFlat 的描边只支持整数像素，1.5px 由这里自绘
class PanelFrame:
	extends Control
	const MS := preload("res://scripts/ui/menu_style.gd")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size).grow(-0.75), MS.GOLD_DIM, false, 1.5)

## 一个物品格：底色 + 2px 描边 + 大图标 + 右下角数量
class CellView:
	extends Button
	const MS := preload("res://scripts/ui/menu_style.gd")
	const ICONS := preload("res://scripts/ui/ui_icons.gd")
	const Kit := preload("res://scripts/ui/w95_kit.gd")
	## 图标内缩：6px（56 格画 44、64 格画 52），比原来的固定 26/24 更饱满
	const ICON_INSET := 6.0
	## 数量角标：13px，右下角距边 4px
	const COUNT_PX := 13
	const COUNT_MARGIN := 4.0

	var cell_data: Dictionary = {}
	var size_px := 56.0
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
		_raised(r)
		if hover:
			draw_rect(r.grow(-1.0), Kit.SEL_BG, false, 1.0)
		if cell_data.is_empty():
			return
		var id := str(cell_data.get("id", ""))
		var n := int(cell_data.get("n", 1))
		var tex := ICONS.item_tex(id)
		var col := ICONS.item_color(id)
		var ic_sz := size.x - ICON_INSET * 2.0
		var ic_pos := Vector2(ICON_INSET, ICON_INSET)
		if tex != null:
			draw_texture_rect(tex, Rect2(ic_pos, Vector2(ic_sz, ic_sz)), false, col)
		else:
			# 没图标的物品：半透明色块 + 1px 描边，比一整块实色干净
			var ir := Rect2(ic_pos + Vector2(3, 3), Vector2(ic_sz - 6, ic_sz - 6))
			draw_rect(ir, Color(col.r, col.g, col.b, 0.18))
			draw_rect(ir, Color(col.r, col.g, col.b, 0.85), false, 1.0)
		if _font == null or n <= 1:
			return
		var tx := Vector2(0, size.y - COUNT_MARGIN)
		draw_string_outline(_font, tx, str(n), HORIZONTAL_ALIGNMENT_RIGHT,
			size.x - COUNT_MARGIN, COUNT_PX, 3, Color(0, 0, 0, 0.85))
		draw_string(_font, tx, str(n), HORIZONTAL_ALIGNMENT_RIGHT,
			size.x - COUNT_MARGIN, COUNT_PX, Color(1.0, 1.0, 0.25))

	## 参考图的物品格是**凸起**的：内部比面板暗一档，白左上 / 深灰右下。
	## 凹槽留给状态条和输入框，物品格凸起更像一块块贴上去的格子。
	func _raised(r: Rect2) -> void:
		draw_rect(r, Color(0.655, 0.655, 0.655), true)
		draw_rect(r, Kit.BLACK, false, 1.0)
		var a := r.position + Vector2(1, 1)
		var b := r.end - Vector2(1, 1)
		draw_line(a, Vector2(b.x, a.y), Kit.WHITE, 1.0)
		draw_line(a, Vector2(a.x, b.y), Kit.WHITE, 1.0)
		draw_line(Vector2(a.x, b.y), b, Kit.MID_DARK, 1.0)
		draw_line(Vector2(b.x, a.y), b, Kit.MID_DARK, 1.0)

## 穿戴槽：空着是虚线框；装了容器显示容器色块 + 已用/容量；手持物显示图标 + 数量
class WearSlot:
	extends Control
	const MS := preload("res://scripts/ui/menu_style.gd")
	const ICONS := preload("res://scripts/ui/ui_icons.gd")
	const Kit := preload("res://scripts/ui/w95_kit.gd")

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
		# 和物品格同一套凸起样式
		draw_rect(r, Color(0.655, 0.655, 0.655), true)
		draw_rect(r, Kit.BLACK, false, 1.0)
		var a := r.position + Vector2(1, 1)
		var b := r.end - Vector2(1, 1)
		draw_line(a, Vector2(b.x, a.y), Kit.WHITE, 1.0)
		draw_line(a, Vector2(a.x, b.y), Kit.WHITE, 1.0)
		draw_line(Vector2(a.x, b.y), b, Kit.MID_DARK, 1.0)
		draw_line(Vector2(b.x, a.y), b, Kit.MID_DARK, 1.0)
		if selected:
			draw_rect(r.grow(-1.0), Kit.SEL_BG, false, 2.0)
		elif hover:
			draw_rect(r.grow(-1.0), Kit.SEL_BG, false, 1.0)
		if container_id != "":
			_draw_block(container_id)
			if _font != null:
				_draw_count("%d/%d" % [used, cap])
		elif not item.is_empty():
			var id := str(item.get("id", ""))
			_draw_block(id)
			if _font != null and int(item.get("n", 1)) > 1:
				_draw_count(str(item.get("n", 1)))

	func _draw_block(id: String) -> void:
		var tex := ICONS.item_tex(id)
		var col := ICONS.item_color(id)
		var ir := Rect2(Vector2((size.x - 18.0) * 0.5, 2.0), Vector2(18.0, 18.0))
		if tex != null:
			draw_texture_rect(tex, ir, false, col)
		else:
			draw_rect(Rect2(ir.position + Vector2(2, 2), ir.size - Vector2(4, 4)), col)

	## 右下角小角标：10px（原来 7px 在 40 槽里几乎看不见），带 2px 暗描边
	func _draw_count(text: String) -> void:
		var tx := Vector2(0, size.y - 3.0)
		draw_string_outline(_font, tx, text, HORIZONTAL_ALIGNMENT_RIGHT,
			size.x - 4.0, 10, 2, Color(0, 0, 0, 0.8))
		draw_string(_font, tx, text, HORIZONTAL_ALIGNMENT_RIGHT,
			size.x - 4.0, 10, Kit.BLACK)

	func _dashed(r: Rect2, col: Color) -> void:
		draw_dashed_line(r.position, Vector2(r.end.x, r.position.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(r.end.x, r.position.y), r.end, col, 1.0, 3.0)
		draw_dashed_line(r.end, Vector2(r.position.x, r.end.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(r.position.x, r.end.y), r.position, col, 1.0, 3.0)

## 容器区空态占位框：1px 虚线边（GOLD_FAINT），文字由外部 Label 叠在框中央。
class EmptyBox:
	extends Control
	const MS := preload("res://scripts/ui/menu_style.gd")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size).grow(-0.5)
		var col := Color(0.502, 0.502, 0.502, 0.85)
		draw_dashed_line(r.position, Vector2(r.end.x, r.position.y), col, 1.0, 4.0)
		draw_dashed_line(Vector2(r.end.x, r.position.y), r.end, col, 1.0, 4.0)
		draw_dashed_line(r.end, Vector2(r.position.x, r.end.y), col, 1.0, 4.0)
		draw_dashed_line(Vector2(r.position.x, r.end.y), r.position, col, 1.0, 4.0)
