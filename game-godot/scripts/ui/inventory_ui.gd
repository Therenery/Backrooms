extends CanvasLayer
## 物品栏 + 合成（随身 2x2 / 合成台 3x3，参考 Minecraft）。
## 光标堆：左键拿起/放下整组，右键放一个。
##
## 节点来源：优先用 **scenes/ui/inventory_ui.tscn** 里的现成节点（可视化编辑）；
## 找不到才回退到代码生成（保证老路径不出事）。
## 格子(cells)/配方条目/光标是**运行时数据**，永远由脚本生成，不进场景。

## 菜单视觉风格（和主菜单/暂停菜单/设置页同一套设计令牌）
const MenuStyle := preload("res://scripts/ui/menu_style.gd")
## 图标总表
const Icons := preload("res://scripts/ui/ui_icons.gd")

var panel: Control
var wrap_ref: Control
var close_btn: Button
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
	# 场景里已经有搭好的节点树 -> 直接引用，不再重新手捏一遍
	if get_node_or_null("Panel") != null:
		_bind_scene()
	else:
		_build()
	# 场景版 ResultBtn 是普通 Button，没有走 _slot_button 的 gui_input 通道，
	# 必须显式接 pressed，否则点产物格毫无反应
	var res_btn := result_ui.get("btn") as Button
	if res_btn != null and not res_btn.pressed.is_connected(_craft_click):
		res_btn.pressed.connect(_craft_click)
	_add_close_button()
	_apply_lang()
	L.language_changed.connect(_apply_lang)

## 场景里的分栏标题/提示不写死文案：绑定时从语言表刷新，
## 切换语言后也不用关掉重开界面。
func _apply_lang() -> void:
	if title_ref != null:
		title_ref.text = L.t("inv_craft_table") if in_table else L.t("inv_craft")
	var labels := {
		"Panel/Wrap/Root/Cols/Left/CraftRow/ResultWrap/ResultTitle": "inv_result",
		"Panel/Wrap/Root/Cols/Left/InvTitle": "inv_title",
		"Panel/Wrap/Root/Cols/Right/RecipesTitle": "inv_recipes",
	}
	for p in labels.keys():
		var l := get_node_or_null(p) as Label
		if l != null:
			l.text = L.t(labels[p])
	var hint := get_node_or_null("Panel/Wrap/Root/Hint") as Label
	if hint != null:
		hint.text = "Tab/Esc " + L.t("close")

## 引用场景里已有的节点（名字与 _build() 里起的名字一一对应）
func _bind_scene() -> void:
	panel = $Panel
	wrap_ref = $Panel/Wrap
	title_ref = $Panel/Wrap/Root/Title
	inv_box = $Panel/Wrap/Root/Cols/Left/InvGrid
	craft_box = $Panel/Wrap/Root/Cols/Left/CraftRow/CraftBox
	recipe_box = $Panel/Wrap/Root/Cols/Right/Scroll/Recipes
	cursor_lbl = $Cursor
	result_ui = {"btn": $Panel/Wrap/Root/Cols/Left/CraftRow/ResultWrap/ResultBtn}
	_apply_style()

## 套上 menu_style.gd 的视觉（和主菜单/暂停菜单/设置页同一套令牌）。
func _apply_style() -> void:
	if title_ref != null:
		title_ref.add_theme_font_size_override("font_size", 34)
		title_ref.add_theme_color_override("font_color", MenuStyle.GOLD)
	# 合成按钮：细描边暖金
	if result_ui.get("btn") != null:
		MenuStyle.apply_button(result_ui["btn"] as Button, true)
	# 各分栏标题（产物 / 配方 / 物品栏）：用暖金，别用 GOLD_DIM ——
	# GOLD_DIM 太暗，小字号下看着像灰白，截图里几乎区分不出来。
	for p in ["Panel/Wrap/Root/Cols/Right/RecipesTitle",
			"Panel/Wrap/Root/Cols/Left/InvTitle",
			"Panel/Wrap/Root/Cols/Left/CraftRow/ResultWrap/ResultTitle"]:
		var l := get_node_or_null(p) as Label
		if l != null:
			l.add_theme_font_size_override("font_size", 13)
			l.add_theme_color_override("font_color", MenuStyle.GOLD)
	# 底部提示
	var hint := get_node_or_null("Panel/Wrap/Root/Hint") as Label
	if hint != null:
		hint.add_theme_color_override("font_color", MenuStyle.MUTED)

func _build() -> void:
	panel = Control.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	add_child(panel)
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0, 0, 0, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)
	var wrap := PanelContainer.new()
	wrap.name = "Wrap"
	wrap_ref = wrap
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
	root.name = "Root"
	wrap.add_child(root)

	var title := Label.new()
	title.name = "Title"
	title.add_theme_font_size_override("font_size", 18)
	root.add_child(title)
	title_ref = title

	var cols := HBoxContainer.new()
	cols.name = "Cols"
	cols.add_theme_constant_override("separation", 20)
	root.add_child(cols)

	# 左：合成 + 物品栏
	var left := VBoxContainer.new()
	left.name = "Left"
	left.add_theme_constant_override("separation", 12)
	cols.add_child(left)

	var craft_row := HBoxContainer.new()
	craft_row.name = "CraftRow"
	craft_row.add_theme_constant_override("separation", 10)
	left.add_child(craft_row)
	craft_box = GridContainer.new()
	craft_box.name = "CraftBox"
	craft_box.columns = 3
	craft_row.add_child(craft_box)
	var arrow := Label.new()
	arrow.name = "Arrow"
	arrow.text = "→"
	arrow.add_theme_font_size_override("font_size", 26)
	craft_row.add_child(arrow)
	var result_wrap := VBoxContainer.new()
	result_wrap.name = "ResultWrap"
	craft_row.add_child(result_wrap)
	var res_title := Label.new()
	res_title.name = "ResultTitle"
	res_title.text = L.t("inv_result")
	res_title.add_theme_font_size_override("font_size", 11)
	result_wrap.add_child(res_title)
	result_ui = {"btn": null}
	var res_btn := _slot_button("result", -1)
	res_btn.name = "ResultBtn"
	result_wrap.add_child(res_btn)
	result_ui["btn"] = res_btn

	var inv_title := Label.new()
	inv_title.name = "InvTitle"
	inv_title.text = L.t("inv_title")
	left.add_child(inv_title)
	inv_box = GridContainer.new()
	inv_box.name = "InvGrid"
	inv_box.columns = 9
	inv_box.add_theme_constant_override("h_separation", 3)
	inv_box.add_theme_constant_override("v_separation", 3)
	left.add_child(inv_box)

	# 右：配方书
	var right := VBoxContainer.new()
	right.name = "Right"
	cols.add_child(right)
	var rt := Label.new()
	rt.name = "RecipesTitle"
	rt.text = L.t("inv_recipes")
	rt.add_theme_font_size_override("font_size", 14)
	right.add_child(rt)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size = Vector2(250, 380)
	right.add_child(scroll)
	recipe_box = VBoxContainer.new()
	recipe_box.name = "Recipes"
	recipe_box.add_theme_constant_override("separation", 4)
	scroll.add_child(recipe_box)

	var hint := Label.new()
	hint.name = "Hint"
	hint.text = "Tab/Esc " + L.t("close")
	hint.add_theme_font_size_override("font_size", 11)
	hint.modulate = Color(0.6, 0.6, 0.6)
	root.add_child(hint)

	cursor_lbl = Label.new()
	cursor_lbl.name = "Cursor"
	cursor_lbl.add_theme_font_size_override("font_size", 12)
	cursor_lbl.modulate = Color(1, 0.95, 0.7)
	cursor_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cursor_lbl)

## 右上角关闭按钮（×）。浮在面板上，位置跟着 Wrap 的尺寸走。
func _add_close_button() -> void:
	if close_btn != null or panel == null:
		return
	close_btn = Button.new()
	close_btn.name = "CloseBtn"
	close_btn.flat = true
	close_btn.text = ""
	close_btn.custom_minimum_size = Vector2(26, 26)
	close_btn.size = Vector2(26, 26)
	close_btn.tooltip_text = L.t("close")
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	Icons.apply_button_icon(close_btn, "cross", 16, MenuStyle.GOLD_DIM)
	close_btn.pressed.connect(close)
	panel.add_child(close_btn)
	if wrap_ref != null:
		wrap_ref.resized.connect(_place_close)
		wrap_ref.item_rect_changed.connect(_place_close)
	_place_close.call_deferred()

func _place_close() -> void:
	if close_btn == null or wrap_ref == null:
		return
	close_btn.position = wrap_ref.position + Vector2(wrap_ref.size.x - 38, 8)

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
	Audio.play_ui("open")
	panel.visible = true
	cursor = {}
	_lock_player(true)
	refresh()
	Audio.hook_buttons(panel)
	get_tree().call_group("hud", "cross_visible", false)

func close_all() -> void:
	close()

func close() -> void:
	Audio.play_ui("close")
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
	# 随身格。背了双肩包会多 9 格，所以按实际数组长度来铺。
	for i in range(p.inv.size()):
		var idx := i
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
	for child in b.get_children():
		child.queue_free()
	b.text = ""
	if slot.is_empty():
		b.tooltip_text = ""
		return
	var id: String = slot["id"]
	var tt := Items.display_name(id)
	var d2 := Items.desc_of(id)
	if d2 != "":
		tt += "\n" + d2
	b.tooltip_text = tt
	b.add_theme_font_size_override("font_size", 8)
	# 图标：有对应图标就用单色图染色；没有就保留原来的程序化色块
	var ic_px := 30.0
	var t := Icons.item_tex(id)
	if t != null:
		var icon := Icons.make_icon(t, ic_px, Icons.item_color(id))
		b.add_child(icon)
		# TextureRect 进树后会被贴图原尺寸（256px）撑大，必须在 add_child 之后定尺寸
		icon.position = Vector2((56.0 - ic_px) * 0.5, 3.0)
		icon.size = Vector2(ic_px, ic_px)
	else:
		var block := ColorRect.new()
		block.color = Items.get_def(id).get("color", Color(0.5, 0.5, 0.5))
		block.position = Vector2(18, 8)
		block.size = Vector2(20, 20)
		block.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(block)
	# 名字压到底部（小字号，图标优先）
	var nm := Label.new()
	nm.text = Icons.short_name(id)
	nm.position = Vector2(1, 36)
	nm.size = Vector2(54, 14)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.add_theme_font_size_override("font_size", 8)
	nm.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	nm.clip_text = true
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(nm)
	# 数量（右上角）
	if int(slot["n"]) > 1:
		var cnt := Label.new()
		cnt.text = str(slot["n"])
		cnt.position = Vector2(30, 1)
		cnt.size = Vector2(24, 14)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cnt.add_theme_font_size_override("font_size", 9)
		cnt.add_theme_color_override("font_color", Color(0.95, 0.80, 0.42))
		cnt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		cnt.add_theme_constant_override("outline_size", 3)
		cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(cnt)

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
					var put: int = 1
					var cur_n: int = cursor["n"]
					main.set_craft_slot(in_table, idx, {"id": cursor["id"], "n": g2.get("n", 0) + put, "meta": cursor.get("meta", {})})
					cur_n -= put
					cursor["n"] = cur_n
					if cur_n <= 0:
						cursor = {}
			refresh(true)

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
		_style_slot(b, {})
	else:
		_style_slot(b, {"id": r[1], "n": r[2]})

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
	var left: int = p.give(r[1], r[2])
	_drop_craft_leftover(p, r[1], left)
	Audio.play_at_player("world/craft")
	refresh(true)

## 背包放不下的合成产物落到玩家脚下：合成已经消耗了材料，产物不能凭空消失
func _drop_craft_leftover(p, id: String, left: int) -> void:
	if p == null or left <= 0:
		return
	get_tree().call_group("level", "spawn_pickup", id, left,
		p.global_position + Vector3(0, 0.4, 0), {})
	Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))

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
		var rr: Dictionary = r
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
	var left: int = p.give(r["out"], int(r["n"]))
	_drop_craft_leftover(p, r["out"], left)
	Audio.play_at_player("world/craft")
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
