extends CanvasLayer
## HUD：准星、状态仪表、快捷栏、互动提示、消息、层级标题卡、
## 黑屏过渡、理智视觉（低理智时的暗角与抖动）、94 的胶片颗粒。

## 左下角状态区（图标 + 九宫格条 + 数值）
const HudStats := preload("res://scripts/ui/hud_stats.gd")
## 图标总表（路径/映射都集中在 ui_icons.gd）
const Icons := preload("res://scripts/ui/ui_icons.gd")

var bars := {}
## key -> 状态行（hp/hunger/sanity/stamina），由 HudStats.rows 提供
var gauges := {}
var stats
var hotbar_nodes := []
var cross: Control
var interact_lbl: Label
var interact_icon: TextureRect
var interact_key: Label
var interact_row: Control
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
var debug_lbl: Label
var loading_lbl: Label

## 按"屏幕相对位置"摆放一个控件。
##
## 为什么不用 set_anchors_preset / CenterContainer：
##   - `set_anchors_preset` 只改锚点、不归零 offset，控件会从锚点往右下长；
##   - `CenterContainer` 的 rect 中心并不落在锚点原点上，用它包一层仍会偏。
## 实测（hud_probe.gd）确认过这两点：标题中心跑到 x=832（应为 640）、准星停在 (0,0)。
## 所以这里用最笨但最可靠的办法：全屏锚点 + 按控件自身尺寸算居中点。
##   ax/ay 是 0..1 的屏幕比例（0.5=正中，1.0=右/下边）
##   ox/oy 是相对该点的像素偏移
##   holder_name 给外层容器起名，**场景烘焙要用**：有了名字，重进 _build 时
##   才能复用场景里已有的 holder，而不是再包一层。
func _place_center(child: Control, ax: float, ay: float, ox := 0.0, oy := 0.0,
		holder_name := "") -> void:
	var holder: Control = null
	if holder_name != "":
		holder = get_node_or_null(holder_name) as Control
	if holder == null:
		holder = Control.new()
		holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if holder_name != "":
			holder.name = holder_name
		add_child(holder)
	# child 可能已经在场景里（烘焙过），这时不用再 add_child
	if child.get_parent() == null:
		holder.add_child(child)
	# 尺寸可能在布局/字体加载后才确定，所以监听 resized 持续重新居中，
	# 而不是只算一次（只算一次会因为当时 size=0 而算错）。
	child.resized.connect(func():
		_recenter(child, holder, ax, ay, ox, oy))
	holder.resized.connect(func():
		_recenter(child, holder, ax, ay, ox, oy))
	_recenter.call_deferred(child, holder, ax, ay, ox, oy)

func _recenter(child: Control, holder: Control, ax: float, ay: float, ox: float, oy: float) -> void:
	if not is_instance_valid(child) or not is_instance_valid(holder):
		return
	var vp := holder.size
	var sz: Vector2 = child.size
	child.position = Vector2(vp.x * ax - sz.x * 0.5 + ox, vp.y * ay - sz.y * 0.5 + oy)

var _msg_count := 0

## 细准星：四根 1px 短线 + 中心 1px 点，中间留 4px 空隙。
## 比原来的粗十字更不挡视线（准星不该盖住你要看的东西）。
func _build_crosshair(c: Control) -> void:
	if c == null:
		return
	for ch in c.get_children():
		ch.queue_free()
	var col := Color(1, 1, 1, 0.82)
	var arm := 7.0
	var gap := 4.0
	var parts := [
		[Vector2(-gap - arm, -0.5), Vector2(arm, 1.0)],
		[Vector2(gap, -0.5), Vector2(arm, 1.0)],
		[Vector2(-0.5, -gap - arm), Vector2(1.0, arm)],
		[Vector2(-0.5, gap), Vector2(1.0, arm)],
		[Vector2(-0.5, -0.5), Vector2(1.0, 1.0)],
	]
	var i := 0
	for p in parts:
		i += 1
		var r := ColorRect.new()
		r.name = "Line%d" % i
		r.color = col
		r.position = p[0]
		r.size = p[1]
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(r)

## 交互提示：图标 + 键帽 + 文案。键帽显示实际绑定的按键，不用写"按 E"。
func _make_interact_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "InteractRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Icons.make_ui_icon("exclamation", 20, Color(1, 1, 1, 0.9))
	ic.name = "Icon"
	ic.visible = false
	row.add_child(ic)
	var cap := PanelContainer.new()
	cap.name = "KeyCap"
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.08, 0.09, 0.85)
	sb.border_color = Color(0.91, 0.77, 0.42, 0.75)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	cap.add_theme_stylebox_override("panel", sb)
	var kl := Label.new()
	kl.name = "Key"
	kl.text = "E"
	kl.add_theme_font_size_override("font_size", 11)
	kl.add_theme_color_override("font_color", Color(0.95, 0.82, 0.48))
	cap.add_child(kl)
	row.add_child(cap)
	var txt := Label.new()
	txt.name = "Text"
	txt.add_theme_font_size_override("font_size", 14)
	txt.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	txt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	txt.add_theme_constant_override("outline_size", 4)
	txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(txt)
	return row

## 绑定场景里的交互提示；旧场景只有单个 Label 时，就地换成图标行。
func _bind_interact() -> void:
	var holder := get_node_or_null("InteractHolder")
	if holder == null:
		return
	var row := holder.get_node_or_null("InteractRow") as HBoxContainer
	if row == null:
		var old := holder.get_node_or_null("Interact")
		if old != null:
			old.queue_free()
		row = _make_interact_row()
		holder.add_child(row)
	interact_row = row
	interact_icon = row.get_node_or_null("Icon") as TextureRect
	interact_key = row.get_node_or_null("KeyCap/Key") as Label
	interact_lbl = row.get_node_or_null("Text") as Label
	_place_center(row, 0.5, 0.5, 0.0, 60.0, "InteractHolder")

func _ready() -> void:
	add_to_group("hud")
	add_to_group("ui")
	layer = 10
	# 场景里已有搭好的节点树 -> 直接引用（可视化编辑）；否则代码生成。
	# 用"准星 holder"当探针：有它就说明整棵树是烘焙好的。
	if get_node_or_null("CrossHolder") != null:
		_bind_scene()
	else:
		_build()
	Game.stat_changed.connect(refresh_bars)
	Game.message.connect(push_msg)
	Game.level_entered.connect(show_level_title)
	Game.mode_changed.connect(func(): pass)

## 引用 scenes/ui/hud.tscn 里已有的节点
func _bind_scene() -> void:
	cross = $CrossHolder/Cross
	_build_crosshair(cross)
	_bind_interact()
	travel_lbl = $TravelHolder/Travel
	msg_box = $MsgHolder/MsgBox
	title_lbl = $TitleHolder/Title
	sub_lbl = $TitleHolder/Sub
	sanity_fx = $SanityFx
	dmg_fx = $DmgFx
	grain = $Grain
	debug_lbl = $DebugLbl
	fade = $Fade
	var bl := get_node_or_null("Bars")
	if bl != null:
		press_lbl = bl.get_node_or_null("PressLbl")
		# 状态区统一用 HudStats（图标 + 九宫格条）。
		# 场景里如果还烘焙着旧的圆形仪表，就地清掉换成新的，不用重新烘焙场景。
		stats = bl.get_node_or_null("Stats")
		if stats == null:
			for c in bl.get_children():
				if c != press_lbl:
					if c is CanvasItem:
						(c as CanvasItem).visible = false
					(c as Node).queue_free()
			stats = HudStats.new()
			stats.name = "Stats"
			bl.add_child(stats)
		gauges = stats.rows
		bars = gauges
		if press_lbl != null:
			press_lbl.position = Vector2(0, 90)
	var hb := get_node_or_null("HotbarHolder/Hotbar")
	if hb != null:
		var idx := 0
		for cell in hb.get_children():
			idx += 1
			var inner := cell.get_node_or_null("Inner")
			var nm := cell.get_node_or_null("Inner/Name")
			var cnt := cell.get_node_or_null("Inner/Count")
			var kn := cell.get_node_or_null("Inner/KeyNum")
			# 场景里可能没有 KeyNum（旧版烘焙的），就地补一个
			if kn == null and nm != null:
				kn = Label.new()
				kn.name = "KeyNum"
				kn.text = str(idx)
				kn.add_theme_font_size_override("font_size", 9)
				kn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				(cell.get_node_or_null("Inner") if cell.get_node_or_null("Inner") != null else cell).add_child(kn)
			if nm != null and cnt != null:
				# 旧场景的格子没有图标位，就地补一个（不改场景文件也能生效）
				var ic: TextureRect = null
				if inner != null:
					ic = inner.get_node_or_null("Icon") as TextureRect
				if ic == null and inner != null:
					ic = TextureRect.new()
					ic.name = "Icon"
					ic.custom_minimum_size = Vector2(48, 24)
					ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
					ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
					inner.add_child(ic)
					inner.move_child(ic, 0)
					nm.custom_minimum_size = Vector2(48, 16)
					nm.add_theme_font_size_override("font_size", 8)
					cnt.add_theme_font_size_override("font_size", 9)
					(cell as Control).custom_minimum_size = Vector2(54, 72)
				# 场景里的 KeyNum 没有文本（烘焙时是空的），这里补上 1..9
				if kn != null:
					kn.text = str(idx)
					kn.add_theme_font_size_override("font_size", 8)
				hotbar_nodes.append({"cell": cell, "nm": nm, "cnt": cnt, "key": kn, "icon": ic})
		# 场景里烘焙的是固定 offset（按 1280x720 算的），这里重新按锚点居中，
		# 换分辨率/截图工具用 1600x900 时快捷栏才不会浮在半空。
		_place_center(hb, 0.5, 1.0, 0.0, -40.0, "HotbarHolder")

func _build() -> void:
	# 准星（屏幕正中）
	cross = Control.new()
	cross.name = "Cross"
	_build_crosshair(cross)
	_place_center(cross, 0.5, 0.5, 0.0, 0.0, "CrossHolder")

	# 状态区（左下）：图标 + 九宫格条 + 数值。
	# 总高 86px、底边留 30px，720p 下 HUD 总高度约 100px（14%），不挡视野。
	var bl := Control.new()
	bl.name = "Bars"
	bl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl.position = Vector2(18, -30)
	bl.custom_minimum_size = Vector2(220, 96)
	add_child(bl)
	stats = HudStats.new()
	stats.name = "Stats"
	bl.add_child(stats)
	gauges = stats.rows
	bars = gauges

	press_lbl = Label.new()
	press_lbl.name = "PressLbl"
	press_lbl.add_theme_font_size_override("font_size", 11)
	press_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	press_lbl.position = Vector2(0, 90)
	bl.add_child(press_lbl)

	# 快捷栏（底部正中）
	var hb := HBoxContainer.new()
	hb.name = "Hotbar"
	hb.add_theme_constant_override("separation", 6)
	_place_center(hb, 0.5, 1.0, 0.0, -40.0, "HotbarHolder")
	for i in range(9):
		var cell := PanelContainer.new()
		cell.name = "Cell%d" % (i + 1)
		cell.custom_minimum_size = Vector2(54, 72)
		# 四角圆角（参考图：圆角暗底格）
		var sb0 := StyleBoxFlat.new()
		sb0.set_corner_radius_all(4)
		sb0.bg_color = Color(0.09, 0.09, 0.10, 0.72)
		sb0.content_margin_left = 2
		sb0.content_margin_right = 2
		sb0.content_margin_top = 2
		sb0.content_margin_bottom = 1
		cell.add_theme_stylebox_override("panel", sb0)
		var inner := VBoxContainer.new()
		inner.name = "Inner"
		inner.add_theme_constant_override("separation", 0)
		cell.add_child(inner)
		# 物品图标（白色单色图，按物品色染色；没图标的物品留空）
		var ic := TextureRect.new()
		ic.name = "Icon"
		ic.custom_minimum_size = Vector2(48, 24)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(ic)
		var nm := Label.new()
		nm.name = "Name"
		nm.add_theme_font_size_override("font_size", 8)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nm.clip_text = true
		nm.custom_minimum_size = Vector2(48, 16)
		inner.add_child(nm)
		var cnt := Label.new()
		cnt.name = "Count"
		cnt.add_theme_font_size_override("font_size", 9)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cnt.add_theme_color_override("font_color", Color(0.95, 0.80, 0.42, 0.9))
		inner.add_child(cnt)
		# 按键数字（1..9），参考图里每格底部都有
		var kn := Label.new()
		kn.name = "KeyNum"
		kn.text = str(i + 1)
		kn.add_theme_font_size_override("font_size", 8)
		kn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kn.add_theme_color_override("font_color", Color(1, 1, 1, 0.35))
		inner.add_child(kn)
		hb.add_child(cell)
		hotbar_nodes.append({"cell": cell, "nm": nm, "cnt": cnt, "key": kn, "icon": ic})

	# 互动提示（准星下方）：图标 + 键帽 + 文案
	interact_row = _make_interact_row()
	interact_icon = interact_row.get_node("Icon") as TextureRect
	interact_key = interact_row.get_node("KeyCap/Key") as Label
	interact_lbl = interact_row.get_node("Text") as Label
	interact_row.visible = false
	_place_center(interact_row, 0.5, 0.5, 0.0, 60.0, "InteractHolder")

	# 行进提示（屏幕下方）
	travel_lbl = Label.new()
	travel_lbl.name = "Travel"
	travel_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place_center(travel_lbl, 0.5, 1.0, 0.0, -170.0, "TravelHolder")

	# 消息（中心略下）
	msg_box = VBoxContainer.new()
	msg_box.name = "MsgBox"
	_place_center(msg_box, 0.5, 0.5, 0.0, 140.0, "MsgHolder")

	# 层级标题
	title_lbl = Label.new()
	title_lbl.name = "Title"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 42)
	title_lbl.modulate.a = 0
	_place_center(title_lbl, 0.5, 0.5, 0.0, -60.0, "TitleHolder")
	sub_lbl = Label.new()
	sub_lbl.name = "Sub"
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override("font_size", 16)
	sub_lbl.modulate.a = 0
	_place_center(sub_lbl, 0.5, 0.5, 0.0, 0.0, "TitleHolder")

	# 理智特效层
	sanity_fx = ColorRect.new()
	sanity_fx.name = "SanityFx"
	sanity_fx.color = Color(0.1, 0, 0.15, 0)
	sanity_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	sanity_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sanity_fx)

	dmg_fx = ColorRect.new()
	dmg_fx.name = "DmgFx"
	dmg_fx.color = Color(0.8, 0, 0, 0)
	dmg_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	dmg_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dmg_fx)

	# 胶片颗粒（94）
	grain = TextureRect.new()
	grain.name = "Grain"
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

	# 调试模式 (F3)
	debug_lbl = Label.new()
	debug_lbl.name = "DebugLbl"
	debug_lbl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	debug_lbl.position = Vector2(10, 10)
	debug_lbl.add_theme_font_size_override("font_size", 12)
	debug_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	debug_lbl.add_theme_constant_override("outline_size", 4)
	debug_lbl.visible = false
	add_child(debug_lbl)

	# 黑屏过渡（切出：一般无特效、单纯黑一下）
	fade = ColorRect.new()
	fade.name = "Fade"
	fade.color = Color(0, 0, 0, 1)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.modulate.a = 0
	add_child(fade)

	# 层级生成提示。生成是同步的，最重的层要 3 秒以上，主线程整个卡住，
	# 黑屏上什么都不显示的话玩家会以为程序死了。这里只放一行静止的文字。
	loading_lbl = Label.new()
	loading_lbl.name = "Loading"
	loading_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	loading_lbl.add_theme_font_size_override("font_size", 26)
	loading_lbl.add_theme_color_override("font_color", Color(0.80, 0.83, 0.86, 1.0))
	loading_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	loading_lbl.add_theme_constant_override("outline_size", 6)
	loading_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	loading_lbl.visible = false
	add_child(loading_lbl)

func refresh_bars() -> void:
	# 四条状态条：图标 + 九宫格填充 + 右侧数值
	var hp := clampf(Game.hp / 100.0, 0.0, 1.0)
	var hunger := clampf(Game.hunger / 100.0, 0.0, 1.0)
	var sanity := clampf(Game.sanity / 100.0, 0.0, 1.0)
	var stamina := clampf(Game.stamina / 100.0, 0.0, 1.0)
	_set_gauge("hp", hp, "%d" % roundi(Game.hp))
	_set_gauge("hunger", hunger, "%d" % roundi(Game.hunger))
	_set_gauge("sanity", sanity, "%d" % roundi(Game.sanity))
	_set_gauge("stamina", stamina, "%d" % roundi(Game.stamina))
	var p = get_tree().get_first_node_in_group("player")
	if p:
		var pr = p.count_item("presses")
		press_lbl.text = ("⬤ " + L.t("hud_presses") + ": " + str(pr)) if pr > 0 else ""
		refresh_hotbar_if_needed(p)

func _set_gauge(key: String, ratio: float, label: String) -> void:
	if stats != null and stats.has_method("set_values"):
		stats.set_values(key, ratio, label)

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
		var n: Dictionary = hotbar_nodes[i]
		var ic: TextureRect = n.get("icon")
		if slot.is_empty():
			n["nm"].text = ""
			n["cnt"].text = ""
			if ic != null:
				ic.texture = null
		else:
			n["nm"].text = Icons.short_name(slot["id"])
			n["cnt"].text = str(slot["n"]) if slot["n"] > 1 else ""
			# 图标按物品色染色；没对应图标的物品用白色块顶替，不留空
			if ic != null:
				var t2 := Icons.item_tex(slot["id"])
				if t2 == null:
					t2 = Icons.white_tex()
				ic.texture = t2
				ic.modulate = Icons.item_color(slot["id"])
		# 选中高亮：参考网页原型 —— 圆角暗底 + 选中格暖金描边
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(4)
		if i == p.hot:
			sb.bg_color = Color(0.16, 0.14, 0.09, 0.92)
			sb.border_width_bottom = 2
			sb.border_width_top = 2
			sb.border_width_left = 2
			sb.border_width_right = 2
			sb.border_color = Color(0.95, 0.80, 0.42, 0.95)      # 暖金
			sb.shadow_color = Color(0.95, 0.80, 0.42, 0.20)
			sb.shadow_size = 6
		else:
			sb.bg_color = Color(0.09, 0.09, 0.10, 0.72)
			sb.border_width_bottom = 1
			sb.border_width_top = 1
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_color = Color(1, 1, 1, 0.10)
		(n["cell"] as PanelContainer).add_theme_stylebox_override("panel", sb)
		# 格子底部的按键数字（参考图里每格下面有 1..9）
		var kn = n.get("key")
		if kn != null:
			kn.add_theme_color_override("font_color",
				Color(0.95, 0.80, 0.42, 0.95) if i == p.hot else Color(1, 1, 1, 0.35))
		# 选中格的物品名高亮
		if n.get("nm") != null:
			(n["nm"] as Label).add_theme_color_override("font_color",
				Color(1, 1, 1, 0.95) if i == p.hot else Color(1, 1, 1, 0.72))

## 兼容旧调用：只给文案，图标按"通用可交互"处理。
func set_interact(text: String) -> void:
	set_interact_info("" if text == "" else "exclamation", text)

## 交互提示：icon_key 可以是 ui_icons 里的 UI 键或 game_icons 键。
func set_interact_info(icon_key: String, text: String) -> void:
	if interact_row == null:
		return
	if text == "":
		interact_row.visible = false
		return
	interact_row.visible = true
	if interact_lbl != null:
		interact_lbl.text = text
	if interact_key != null:
		interact_key.text = Settings.bind_text("interact")
	if interact_icon != null:
		var t := Icons.ui_tex(icon_key)
		if t == null:
			t = Icons.game_tex(icon_key)
		interact_icon.texture = t
		interact_icon.visible = t != null
		interact_icon.modulate = Color(1, 1, 1, 0.92)

## 暂停/切到菜单时隐藏整个 HUD（参考图里暂停界面是不叠 HUD 的）。
## 只隐藏这一层 CanvasLayer，不影响别的 UI。
func set_hud_visible(v: bool) -> void:
	visible = v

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
		"waves": hint = L.t("hud_travel_waves")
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
	
	if debug_lbl.visible:
		var fps = Engine.get_frames_per_second()
		var p = get_tree().get_first_node_in_group("player")
		var t = "DEBUG (F3) | FPS: %d\nLevel: %s" % [fps, Game.level_id]
		if p:
			t += "\nPOS: %.2f, %.2f, %.2f" % [p.global_position.x, p.global_position.y, p.global_position.z]
			t += "\nFacing: %.2f, %.2f" % [p.rotation.x, p.rotation.y]
		t += "\nHP:%.1f HUN:%.1f SAN:%.1f STA:%.1f" % [Game.hp, Game.hunger, Game.sanity, Game.stamina]
		debug_lbl.text = t

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_F3 and not event.echo:
		debug_lbl.visible = not debug_lbl.visible
		get_viewport().set_input_as_handled()

func damage_flash() -> void:
	var tw := create_tween()
	dmg_fx.color = Color(0.8, 0.05, 0.05, 0.32)
	tw.tween_property(dmg_fx, "color:a", 0.0, 0.6)

func flash(col := Color(0.9, 1.0, 0.85, 0.85), dur := 3.5) -> void:
	if dmg_fx == null:
		return
	var tw := create_tween()
	dmg_fx.color = col
	tw.tween_property(dmg_fx, "color:a", 0.0, dur)

## 生成层级期间显示一行提示（画在黑屏之上）。
func show_loading(text: String) -> void:
	if loading_lbl == null:
		return
	loading_lbl.text = text
	loading_lbl.visible = true

func hide_loading() -> void:
	if loading_lbl == null:
		return
	loading_lbl.visible = false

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
