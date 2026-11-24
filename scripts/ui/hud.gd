extends CanvasLayer
## HUD：准星、状态仪表、快捷栏、互动提示、消息、层级标题卡、
## 黑屏过渡、理智视觉（低理智时的暗角与抖动）、94 的胶片颗粒。

## 左下角状态区（图标 + 九宫格条 + 数值）
const HudStats := preload("res://scripts/ui/hud_stats.gd")
## 图标总表（路径/映射都集中在 ui_icons.gd）
const Icons := preload("res://scripts/ui/ui_icons.gd")
## 设计令牌：HUD 不再自造颜色，和背包面板共用一套冷色取景器
const MenuStyle := preload("res://scripts/ui/menu_style.gd")
## VHS 取景层（四角框 / REC / 时间码 / 扫描线）
const VhsOverlay := preload("res://scripts/ui/vhs_overlay.gd")

## 快捷槽只有两只手：0=hand_l、1=hand_r，与 player.hot 的下标一致。
const HAND_COUNT := 2
const HAND_PX := 64.0
const HAND_GAP := 10.0
## 准星下方的蓄力条
const CHARGE_PX := 72.0
const CHARGE_H := 4.0
## 右下角的负重条：一条细线，长度 = 全身质量 / CARRY_REF_KG
const WEIGHT_PX := 160.0
const WEIGHT_H := 6.0

# 状态条已经全部移除：血量/体力/饥饿/理智不再用条形和数字显示，
# 改成画面边缘的晕影、呼吸压暗、颗粒和心跳节奏（见 _build_body_fx / _update_body_fx）。
var hp_vig: TextureRect
var sta_vig: TextureRect
var hunger_fx: ColorRect
## L7：入水后的全屏青黑滤镜与屏息倒计时。
var uw_fx: ColorRect
var breath_lbl: Label
var _uw_target := 0.0
var _body_msg_cd := 0.0
var hotbar_nodes := []
## 手持槽上方的一行 12px 提示：激活手显示操作，另一只显示切换它的滚轮方向。
var hand_hint_row: HBoxContainer
var hand_hints := []
## 准星下方的蓄力条：右键蓄力投掷时显示，平时完全隐藏
var charge_bar: Control
var charge_fill: ColorRect
## 右下角负重条：只有一条 160x6 的细线，不显示数字。
var weight_bar: Control
var weight_fill: ColorRect
var weight_tag: Label
var _weight_sig := ""
## 负重条的满格参考值（kg）。45kg 差不多是背满双包再拖一个箱子的量，
## 条走到头就是"再拿一件就走不动了"。
const CARRY_REF_KG := 45.0
## 与 player.gd 的 FREE_MASS 对齐：超过这个数条子变锈色，提示开始减速。
const CARRY_FREE_KG := 8.0
var cross: Control
## 准星外圈的四个取景角：瞄到可交互物时点亮，给"现在能按"的即时反馈
var cross_hint: Control
var vhs: Control
var interact_lbl: Label
var interact_icon: TextureRect
var interact_key: Label
## 探测器模式的坐标读数（设置里打开后且是观察者才显示）
var coords_lbl: Label
var interact_row: Control
var msg_box: VBoxContainer
var title_lbl: Label
var sub_lbl: Label
var fade: ColorRect
var sanity_fx: ColorRect
var dmg_fx: ColorRect
## 受击闪红与切层白闪分开：共用一个节点时两条 tween 会互相抢 color:a，
## 结果受击闪一下就被白闪的补间覆盖掉（或者反过来）。
var flash_fx: ColorRect
var grain: TextureRect
var travel_lbl: Label
var press_lbl: Label
var level_def := {}
var debug_lbl: Label
var loading_lbl: Label

# ---- 目标行（常驻的一行小字，告诉玩家这一层该干什么）----
var goal_lbl: Label
var _goal_base := ""          # 本层的基础目标文案
var _goal_near := false       # 当前是否处于"切出点就在附近"的提示态
var _goal_tick := 0.0
const GOAL_NEAR_M := 8.0      # 进入这个距离就换成"走进去"
const GOAL_SIGNAL_M := 16.0   # 切出点定位音的可闻半径，与 noclip.gd 一致

# ---- 拾取提示（屏幕下方，可叠几行，2 秒淡出）----
var pickup_box: VBoxContainer
var _pickup_lines := 0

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
##   才能复用场景里已有的 holder，不必再包一层。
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
	# 不能只算一次（只算一次会因为当时 size=0 而算错）。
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
	var col := Color(0.92, 0.97, 0.94, 0.82)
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
	# 交互角标：四个 5px 的 L 形短线，常态透明，瞄到东西才亮
	cross_hint = Control.new()
	cross_hint.name = "TargetHint"
	cross_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross_hint.modulate.a = 0.0
	c.add_child(cross_hint)
	var hcol := Color(MenuStyle.SIGNAL.r, MenuStyle.SIGNAL.g, MenuStyle.SIGNAL.b, 0.95)
	var d := 13.0
	var ln := 5.0
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var hx := ColorRect.new()
		hx.color = hcol
		hx.size = Vector2(ln, 1)
		hx.position = Vector2(d * corner.x - (ln if corner.x > 0 else 0), d * corner.y)
		hx.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cross_hint.add_child(hx)
		var vy := ColorRect.new()
		vy.color = hcol
		vy.size = Vector2(1, ln)
		vy.position = Vector2(d * corner.x, d * corner.y - (ln if corner.y > 0 else 0))
		vy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cross_hint.add_child(vy)

## 交互提示：图标 + 键帽 + 文案。键帽显示实际绑定的按键，不用写"按 E"。
func _make_interact_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "InteractRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Icons.make_ui_icon("exclamation", 20, MenuStyle.SIGNAL)
	ic.name = "Icon"
	ic.visible = false
	row.add_child(ic)
	var cap := MenuStyle.make_keycap("E", 11)
	row.add_child(cap)
	var txt := Label.new()
	txt.name = "Text"
	txt.add_theme_font_size_override("font_size", 15)
	txt.add_theme_color_override("font_color", Color(0.94, 0.98, 0.95, 0.96))
	txt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.88))
	txt.add_theme_constant_override("outline_size", 2)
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
	# 身体反馈叠层：血量/体力/饥饿的画面表达（没有任何数值条）
	_build_body_fx()
	_build_charge_bar()
	_build_weight_bar()
	_build_hand_hints()
	_build_goal()
	_build_pickup_toasts()
	_build_breath()
	_ensure_flash_fx()
	_build_vhs()
	coords_lbl = Label.new()
	coords_lbl.name = "Coords"
	coords_lbl.visible = false
	coords_lbl.position = Vector2(18, 18)
	coords_lbl.add_theme_font_size_override("font_size", 12)
	coords_lbl.add_theme_color_override("font_color", Color(0.86, 0.92, 0.86))
	coords_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	coords_lbl.add_theme_constant_override("outline_size", 2)
	add_child(coords_lbl)
	_apply_text_font()
	Game.stat_changed.connect(refresh_status)
	Game.message.connect(push_msg)
	Game.level_entered.connect(show_level_title)
	Game.mode_changed.connect(func(): pass)
	# 手持提示的文案在 refresh_hotbar 里取 L.t；切语言时清掉签名让它下一帧重刷
	if not L.language_changed.is_connected(_on_lang_changed):
		L.language_changed.connect(_on_lang_changed)

## HUD 整体换成矢量字体（等宽拉丁 + 中文黑体）。
##
## 像素字体在 9~15px 这个区间被画布拉伸后会糊成噪点，原因见
## MenuStyle.text_font() 的注释。这里只给顶层 Control 挂一个 Theme，
## 消息、拾取浮动字、快捷栏文字顺着父链继承，不用逐个改。
func _apply_text_font() -> void:
	var f := MenuStyle.text_font()
	if f == null:
		return
	var t := Theme.new()
	t.default_font = f
	for c in get_children():
		if c is Control:
			(c as Control).theme = t

func _on_lang_changed() -> void:
	_hot_sig = ""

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
	# 场景里的坐标是按 1280x720 烘死的（Cross 就停在 640,360），
	# 换分辨率会偏。这里和 _build() 用同一套偏移重新居中，
	# holder 是全屏 Control，窗口尺寸变化时会触发 resized 重排。
	_place_center(cross, 0.5, 0.5, 0.0, 0.0, "CrossHolder")
	_place_center(travel_lbl, 0.5, 1.0, 0.0, -170.0, "TravelHolder")
	_place_center(msg_box, 0.5, 0.5, 0.0, 140.0, "MsgHolder")
	_place_center(title_lbl, 0.5, 0.5, 0.0, -60.0, "TitleHolder")
	_place_center(sub_lbl, 0.5, 0.5, 0.0, 0.0, "TitleHolder")
	var bl := get_node_or_null("Bars")
	if bl != null:
		press_lbl = bl.get_node_or_null("PressLbl")
		# 状态条整个不要了：场景里烘焙的 Stats 直接清掉，只留冲压币计数。
		# 先 visible=false 再 queue_free —— queue_free 是延迟到帧末的，
		# 不先隐藏的话重进场景会有 1 帧闪出旧的血量/体力条。
		for c in bl.get_children():
			if c != press_lbl:
				if c is CanvasItem:
					(c as CanvasItem).visible = false
				c.queue_free()
		if press_lbl != null:
			press_lbl.position = Vector2(0, 90)
			# 计数为 0 时不显示（refresh_status 里会按实际数量再打开）
			press_lbl.visible = false
		else:
			# 容器里已经没有任何要画的东西，整块隐藏，别留空底板
			bl.visible = false
	# 键帽栏整条不要了：手上拿什么直接看两只手的 3D 模型，
	# 屏幕底部不再摆图标格，视线也干净。
	var holder := get_node_or_null("HotbarHolder")
	if holder != null:
		holder.visible = false
	var hb := get_node_or_null("HotbarHolder/Hotbar")
	if hb != null:
		# 旧场景里烘焙的是 9 格快捷栏，现在只要两只手。
		# 先从容器里摘掉再 queue_free：隐藏的控件仍占布局，直接释放会晚一帧才收窄。
		for cell in hb.get_children():
			hb.remove_child(cell)
			cell.queue_free()
		_build_hand_bar(hb)
		# 场景里烘焙的是固定 offset（按 1280x720 算的），这里重新按锚点居中，
		# 换分辨率/截图工具用 1600x900 时快捷栏才不会浮在半空。
		_place_center(hb, 0.5, 1.0, 0.0, -40.0, "HotbarHolder")

## 两只手的快捷槽：64x64、间距 10，图标内缩 6px + 右下角数量。
## 格子运行时生成，场景里只留一个空的 Hotbar 容器。
func _build_hand_bar(hb: HBoxContainer) -> void:
	hb.add_theme_constant_override("separation", int(HAND_GAP))
	for i in range(HAND_COUNT):
		var cell := PanelContainer.new()
		cell.name = "Hand%d" % i
		cell.custom_minimum_size = Vector2(HAND_PX, HAND_PX)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_theme_stylebox_override("panel", _hand_style(false))
		var inner := Control.new()
		inner.name = "Inner"
		inner.custom_minimum_size = Vector2(HAND_PX, HAND_PX)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(inner)
		var ic := TextureRect.new()
		ic.name = "Icon"
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		ic.offset_left = 6.0
		ic.offset_top = 6.0
		ic.offset_right = -6.0
		ic.offset_bottom = -6.0
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(ic)
		var cnt := Label.new()
		cnt.name = "Count"
		cnt.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		cnt.offset_left = -30.0
		cnt.offset_top = -18.0
		cnt.offset_right = -3.0
		cnt.offset_bottom = -1.0
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cnt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cnt.add_theme_font_size_override("font_size", 11)
		cnt.add_theme_color_override("font_color", MenuStyle.GOLD)
		var ink := MenuStyle.INK
		ink.a = 0.85
		cnt.add_theme_color_override("font_outline_color", ink)
		cnt.add_theme_constant_override("outline_size", 2)
		cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(cnt)
		# 左上角手别标记：L / R，让两只手的关系一眼能看出来
		var tag := Label.new()
		tag.name = "HandTag"
		tag.text = "L" if i == 0 else "R"
		tag.position = Vector2(3, 1)
		tag.add_theme_font_size_override("font_size", 9)
		tag.add_theme_color_override("font_color", Color(MenuStyle.SIGNAL_DIM.r, MenuStyle.SIGNAL_DIM.g, MenuStyle.SIGNAL_DIM.b, 0.9))
		var mono := MenuStyle.text_font()
		if mono != null:
			tag.add_theme_font_override("font", mono)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(tag)
		hb.add_child(cell)
		hotbar_nodes.append({"cell": cell, "cnt": cnt, "icon": ic})

## 手持槽正上方的一行操作提示。
## 两格宽度与手持槽一致（64 + 10 间距），整行和槽同轴居中；
## 激活手显示「左键 / 右键」，另一只显示切换到它的滚轮方向。
##
## 默认整行隐藏：新手阶段看过一遍就够了，之后每次低头都看到
## "左键 / 右键 / 滚轮 ↓"只是在占画面。节点仍然建出来，
## 需要时把 hand_hint_row.visible 打开即可。
const SHOW_HAND_HINTS := false

func _build_hand_hints() -> void:
	if hand_hint_row != null and is_instance_valid(hand_hint_row):
		return
	hand_hints.clear()
	hand_hint_row = HBoxContainer.new()
	hand_hint_row.name = "HandHints"
	hand_hint_row.add_theme_constant_override("separation", int(HAND_GAP))
	hand_hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(HAND_COUNT):
		var l := Label.new()
		l.name = "Hint%d" % i
		l.custom_minimum_size = Vector2(HAND_PX, 0)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", Color(0.62, 0.60, 0.55))
		# 提示压在明亮的地面/墙面上时，靠一圈暗描边保住可读性
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("outline_size", 2)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hand_hint_row.add_child(l)
		hand_hints.append(l)
	# 手持槽中心在距底 40px、槽高 64：提示行中心放到槽顶再往上 17px
	_place_center(hand_hint_row, 0.5, 1.0, 0.0, -(40.0 + HAND_PX * 0.5 + 17.0), "HandHintHolder")
	hand_hint_row.visible = SHOW_HAND_HINTS

## 按当前激活手刷新提示文案；切语言后由 _on_lang_changed 清签名触发重刷。
func _refresh_hand_hints(p) -> void:
	var sel := _hot_index(p)
	for i in range(hand_hints.size()):
		var l: Label = hand_hints[i]
		if l == null or not is_instance_valid(l):
			continue
		if i == sel:
			l.text = L.t("hud_hand_active")
		elif i == 0:
			l.text = L.t("hud_hand_scroll_up")
		else:
			l.text = L.t("hud_hand_scroll_down")

## 手持槽底：近黑底 + 细描边；当前手用 2px 暖金，另一只压成暗金 1px。
func _hand_style(on: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(2)
	# 默认 content margin 会取边框宽度，槽子会被撑成 66/68px；清零保证就是 64x64
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	sb.bg_color = Color(MenuStyle.INK.r, MenuStyle.INK.g, MenuStyle.INK.b, 0.78 if on else 0.64)
	if on:
		# 选中的手：1px 冷色描边 + 左缘 2px 信号条，和菜单按钮同一套语言
		sb.set_border_width_all(1)
		sb.border_color = Color(MenuStyle.SIGNAL.r, MenuStyle.SIGNAL.g, MenuStyle.SIGNAL.b, 0.88)
		sb.border_width_left = 2
		sb.bg_color = Color(0.055, 0.070, 0.067, 0.90)
	else:
		sb.set_border_width_all(1)
		sb.border_color = Color(MenuStyle.LINE.r, MenuStyle.LINE.g, MenuStyle.LINE.b, 0.55)
	return sb

func _build_charge_bar() -> void:
	if charge_bar != null and is_instance_valid(charge_bar):
		return
	charge_bar = Control.new()
	charge_bar.name = "ChargeBar"
	charge_bar.custom_minimum_size = Vector2(CHARGE_PX, CHARGE_H)
	charge_bar.size = Vector2(CHARGE_PX, CHARGE_H)
	charge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	charge_bar.visible = false
	var track := ColorRect.new()
	track.name = "Track"
	var track_col := MenuStyle.INK_SOFT
	track_col.a = 0.72
	track.color = track_col
	track.set_anchors_preset(Control.PRESET_FULL_RECT)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	charge_bar.add_child(track)
	charge_fill = ColorRect.new()
	charge_fill.name = "Fill"
	charge_fill.color = MenuStyle.SIGNAL
	charge_fill.size = Vector2(0, CHARGE_H)
	charge_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	charge_bar.add_child(charge_fill)
	_place_center(charge_bar, 0.5, 0.5, 0.0, 26.0, "ChargeHolder")

## 右下角的负重条：一条 160x6 的细线 + 一行 kg 读数。
## 单独一个函数，和准星下的蓄力条互不影响。
func _build_weight_bar() -> void:
	if weight_bar != null and is_instance_valid(weight_bar):
		return
	weight_bar = Control.new()
	weight_bar.name = "WeightBar"
	weight_bar.custom_minimum_size = Vector2(WEIGHT_PX, WEIGHT_H)
	weight_bar.size = Vector2(WEIGHT_PX, WEIGHT_H)
	weight_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var track := ColorRect.new()
	track.name = "Track"
	var track_col := MenuStyle.INK_SOFT
	# 0.65 时压在黄地毯上几乎看不见，只看到一条比地面稍暗的线。
	# 0.88 保证在任何亮背景上都读得出条子的起止位置。
	track_col.a = 0.88
	track.color = track_col
	track.set_anchors_preset(Control.PRESET_FULL_RECT)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weight_bar.add_child(track)
	weight_fill = ColorRect.new()
	weight_fill.name = "Fill"
	weight_fill.color = MenuStyle.GOLD_DIM
	weight_fill.size = Vector2(0, WEIGHT_H)
	weight_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weight_bar.add_child(weight_fill)
	# 条上方一行读数，像监视器上的通道标签。
	# 必须带黑色描边：这行字直接压在场景上，浅色地毯或白墙前面
	# 无描边的 9px 红字完全读不出来。
	var tag := Label.new()
	tag.name = "Tag"
	tag.text = "LOAD"
	tag.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tag.offset_top = -15.0
	tag.offset_right = 90.0
	tag.offset_bottom = 0.0
	tag.add_theme_font_size_override("font_size", 10)
	tag.add_theme_constant_override("outline_size", 2)
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	tag.add_theme_color_override("font_color", Color(MenuStyle.SIGNAL_DIM.r, MenuStyle.SIGNAL_DIM.g, MenuStyle.SIGNAL_DIM.b, 0.95))
	var mono := MenuStyle.text_font()
	if mono != null:
		tag.add_theme_font_override("font", mono)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weight_bar.add_child(tag)
	weight_tag = tag
	# 右下角要给取景层的电量格让位：条整体上移到距底 50px
	_place_center(weight_bar, 1.0, 1.0,
		-(24.0 + WEIGHT_PX * 0.5), -(50.0 + WEIGHT_H * 0.5), "WeightHolder")
	# 压在黑屏过渡之下，切层黑幕时不会被这条细线透出来
	var holder := get_node_or_null("WeightHolder")
	if holder != null and fade != null and fade.get_parent() == self:
		move_child(holder, fade.get_index())

func _build() -> void:
	# 准星（屏幕正中）
	cross = Control.new()
	cross.name = "Cross"
	_build_crosshair(cross)
	_place_center(cross, 0.5, 0.5, 0.0, 0.0, "CrossHolder")

	# 左下角只留冲压币计数。状态条按用户要求全部去掉——
	# 血量/体力/饥饿改用画面细节表达，见 _build_body_fx()。
	var bl := Control.new()
	bl.name = "Bars"
	bl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl.position = Vector2(18, -30)
	bl.custom_minimum_size = Vector2(220, 96)
	add_child(bl)

	press_lbl = Label.new()
	press_lbl.name = "PressLbl"
	press_lbl.add_theme_font_size_override("font_size", 11)
	press_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	press_lbl.position = Vector2(0, 90)
	bl.add_child(press_lbl)

	# 双手持槽（底部正中）
	var hb := HBoxContainer.new()
	hb.name = "Hotbar"
	_place_center(hb, 0.5, 1.0, 0.0, -40.0, "HotbarHolder")
	_build_hand_bar(hb)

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
	debug_lbl.add_theme_constant_override("outline_size", 2)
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
	loading_lbl.add_theme_constant_override("outline_size", 3)
	loading_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	loading_lbl.visible = false
	add_child(loading_lbl)

## 状态变化时只刷新不显眼的东西（冲压币计数、快捷栏）。
## 血量/体力/饥饿/理智的反馈全部走画面与声音，不出现任何数值或进度条。
var _last_presses := -1

func refresh_status() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var pr: int = p.count_item("presses")
	if pr != _last_presses and press_lbl != null:
		_last_presses = pr
		# 计数为 0 时整行隐藏，不留一条空标签占位
		press_lbl.visible = pr > 0
		press_lbl.text = ("⬤ " + L.t("hud_presses") + ": " + str(pr)) if pr > 0 else ""
	refresh_hotbar_if_needed(p)
	_refresh_weight(p)

## 负重条：全身质量（kg）/ 45kg 参考上限。8kg 以内条子是金色、不减速；
## 超了变锈色，同时跑速和冲刺消耗都开始吃惩罚。空手时显示 0.0 KG。
func _refresh_weight(p) -> void:
	if weight_bar == null or not is_instance_valid(weight_bar):
		return
	if p is Dictionary or p == null or not p.has_method("carry_mass"):
		weight_bar.visible = false
		return
	var kg: float = p.carry_mass()
	var ratio := clampf(kg / CARRY_REF_KG, 0.0, 1.0)
	weight_bar.visible = true
	var sig := "%.1f" % kg
	if sig == _weight_sig:
		return
	_weight_sig = sig
	var over := kg > CARRY_FREE_KG
	weight_fill.size = Vector2(WEIGHT_PX * ratio, WEIGHT_H)
	weight_fill.color = MenuStyle.GHOST_RUST if over else MenuStyle.GOLD_DIM
	if weight_tag != null and is_instance_valid(weight_tag):
		weight_tag.text = "%.1f KG" % kg
		var dim := Color(MenuStyle.SIGNAL_DIM.r, MenuStyle.SIGNAL_DIM.g,
			MenuStyle.SIGNAL_DIM.b, 0.85)
		weight_tag.add_theme_color_override("font_color",
			Color(0.88, 0.46, 0.30, 0.95) if over else dim)

## 生成一张「边缘暗、中间透明」的径向渐变，用来当晕影。
## 只在启动时算一次 256x256，之后靠 modulate 改颜色和透明度。
func _make_vignette_tex() -> ImageTexture:
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := float(n) * 0.5
	for y in range(n):
		for x in range(n):
			var dx := (float(x) - c) / c
			var dy := (float(y) - c) / c
			var d := sqrt(dx * dx + dy * dy)
			# 0.55 之内完全透明，往外平方增长到 1
			var a := clampf((d - 0.55) / 0.62, 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)

## 建三层「身体反馈」叠层。都放在 sanity_fx 之前，保证黑屏过渡和加载提示仍然盖在最上面。
func _build_body_fx() -> void:
	var tex := _make_vignette_tex()
	hp_vig = TextureRect.new()
	hp_vig.name = "HpVignette"
	hp_vig.texture = tex
	hp_vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_vig.stretch_mode = TextureRect.STRETCH_SCALE
	hp_vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_vig.modulate = Color(0.55, 0.02, 0.02, 0.0)
	add_child(hp_vig)
	sta_vig = TextureRect.new()
	sta_vig.name = "StaminaVignette"
	sta_vig.texture = tex
	sta_vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	sta_vig.stretch_mode = TextureRect.STRETCH_SCALE
	sta_vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sta_vig.modulate = Color(0.0, 0.0, 0.0, 0.0)
	add_child(sta_vig)
	hunger_fx = ColorRect.new()
	hunger_fx.name = "HungerFx"
	hunger_fx.color = Color(0.30, 0.26, 0.14, 0.0)
	hunger_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	hunger_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hunger_fx)
	# 水下滤镜：整屏青黑色，透明度由玩家脚本按是否入水推动。
	uw_fx = ColorRect.new()
	uw_fx.name = "UnderwaterFx"
	uw_fx.color = Color(0.04, 0.20, 0.24, 0.0)
	uw_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	uw_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(uw_fx)
	var anchor_node: Node = sanity_fx
	if anchor_node != null and anchor_node.get_parent() == self:
		var at := anchor_node.get_index()
		move_child(hp_vig, at)
		move_child(sta_vig, at + 1)
		move_child(hunger_fx, at + 2)
		move_child(uw_fx, at + 3)

## 屏息倒计时：只在入水时出现，位置在准星下方、不挡交互提示。
func _build_breath() -> void:
	if breath_lbl != null and is_instance_valid(breath_lbl):
		return
	breath_lbl = Label.new()
	breath_lbl.name = "BreathLbl"
	breath_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	breath_lbl.offset_left = -90.0
	breath_lbl.offset_top = 96.0
	breath_lbl.offset_right = 90.0
	breath_lbl.offset_bottom = 122.0
	breath_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	breath_lbl.add_theme_font_size_override("font_size", 15)
	breath_lbl.add_theme_color_override("font_color", Color(0.72, 0.92, 0.96, 0.82))
	breath_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.72))
	breath_lbl.add_theme_constant_override("outline_size", 2)
	breath_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	breath_lbl.visible = false
	add_child(breath_lbl)

## 玩家脚本每帧调用：on=true 时压一层青黑；出水面自动淡出。
func set_underwater(on: bool) -> void:
	_uw_target = 0.26 if on else 0.0

## 玩家脚本每帧调用：sec 为剩余屏息秒数；active=false 隐藏。
func set_breath(sec: float, active: bool) -> void:
	if breath_lbl == null or not is_instance_valid(breath_lbl):
		return
	breath_lbl.visible = active
	if not active:
		return
	var t := maxf(sec, 0.0)
	var m := int(t) / 60
	var s := int(t) % 60
	breath_lbl.text = L.tf("hud_breath", ["%02d:%02d" % [m, s]])

## VHS 取景层：四角框、REC、时间码、电量。压在画面之上、黑屏过渡之下。
## 黑幕和加载提示必须盖住它，否则切层时还能看见取景框。
func _build_vhs() -> void:
	if vhs != null and is_instance_valid(vhs):
		return
	vhs = VhsOverlay.new()
	vhs.name = "VhsOverlay"
	add_child(vhs)
	vhs.call("set_footer", "LEVEL --")
	vhs.call("set_meta_text", "M.E.G. FIELD CAM 01")
	if fade != null and fade.get_parent() == self:
		move_child(vhs, fade.get_index())

## 目标行：左上角一行小字，说明这一层该往哪走。
##
## 只做一件事——让玩家知道该干什么。所以字号小、透明度低、不带图标，
## 不和准星、快捷栏、层级标题卡抢注意力；靠近切出点时它自己换一句话。
func _build_goal() -> void:
	if goal_lbl != null and is_instance_valid(goal_lbl):
		return
	goal_lbl = get_node_or_null("GoalLbl") as Label
	if goal_lbl == null:
		goal_lbl = Label.new()
		goal_lbl.name = "GoalLbl"
		add_child(goal_lbl)
	goal_lbl.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	goal_lbl.offset_left = 18.0
	# 让开取景层左上角的 REC + 时间码（那行占 16~34px），目标行从 40 起
	goal_lbl.offset_top = 40.0
	goal_lbl.offset_right = 18.0 + 620.0
	goal_lbl.offset_bottom = 40.0 + 20.0
	goal_lbl.add_theme_font_size_override("font_size", 14)
	goal_lbl.add_theme_color_override("font_color", Color(0.97, 0.99, 0.96, 0.92))
	goal_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	goal_lbl.add_theme_constant_override("outline_size", 2)
	goal_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	goal_lbl.text = ""
	# 调试信息原来也在 (10,10)，目标行占了这块，往下让开
	if debug_lbl != null:
		debug_lbl.position = Vector2(10, 66)

## 拾取提示容器：底部正中、快捷栏上方。新的一行接在下面，最多留 4 行。
func _build_pickup_toasts() -> void:
	if pickup_box != null and is_instance_valid(pickup_box):
		return
	pickup_box = VBoxContainer.new()
	pickup_box.name = "PickupBox"
	pickup_box.alignment = BoxContainer.ALIGNMENT_END
	pickup_box.add_theme_constant_override("separation", 2)
	pickup_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_center(pickup_box, 0.5, 1.0, 0.0, -116.0, "PickupHolder")

## 白闪层：切出时闪一下，独立于受击闪红。
func _ensure_flash_fx() -> void:
	if flash_fx != null and is_instance_valid(flash_fx):
		return
	flash_fx = ColorRect.new()
	flash_fx.name = "FlashFx"
	flash_fx.color = Color(1, 1, 1, 0)
	flash_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash_fx)
	# 压在黑屏过渡和加载提示之下，别挡住切层时的黑幕
	if fade != null and is_instance_valid(fade):
		move_child(flash_fx, fade.get_index())

## 拾取一行提示。可叠加：连捡三样东西就出现三行，各自淡出。
func pickup_toast(item_name: String, n: int) -> void:
	if pickup_box == null or item_name == "":
		return
	var l := Label.new()
	l.text = "＋ " + L.tf("toast_pickup", [item_name, n])
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.93, 0.90, 0.80, 0.92))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.modulate.a = 0.0
	pickup_box.add_child(l)
	_pickup_lines += 1
	if _pickup_lines > 4:
		var first := pickup_box.get_child(0)
		if first != null:
			first.queue_free()
		_pickup_lines -= 1
	var tw := create_tween().bind_node(l)
	tw.tween_property(l, "modulate:a", 1.0, 0.10)
	tw.tween_interval(1.45)
	tw.tween_property(l, "modulate:a", 0.0, 0.55)
	tw.tween_callback(func():
		if is_instance_valid(l):
			l.queue_free()
			_pickup_lines = maxi(0, _pickup_lines - 1))

## 换层后重新取一遍目标文案。首进某层时先亮一点，几秒后落到常驻的暗度。
func set_goal_for_level(id: String) -> void:
	_goal_base = L.t("goal_" + id)
	if _goal_base == "goal_" + id:
		# L.t 查不到 key 会原样返回 key，说明这一层没写专属目标
		_goal_base = L.t("goal_default")
	_goal_near = false
	if goal_lbl == null:
		return
	goal_lbl.text = "▸ " + _goal_base
	goal_lbl.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(goal_lbl, "modulate:a", 0.62, 2.5)

## 每帧把血量/体力/饥饿翻译成画面变化。
## 这里刻意不给任何数字：玩家只能「感觉到」状态变差。
func _update_body_fx(delta: float) -> void:
	_body_msg_cd = maxf(0.0, _body_msg_cd - delta)
	# ---- 血量：边缘暗红晕影，越低越重，并且跟着心跳一下一下地胀 ----
	var hp := clampf(Game.hp / 100.0, 0.0, 1.0)
	var hurt := clampf((0.62 - hp) / 0.62, 0.0, 1.0)
	if hp_vig != null:
		var beat := 1.0
		if hurt > 0.02:
			var b := fmod(_t * 1.05, 1.0)
			beat = 1.0 + 0.45 * exp(-b * 11.0) + 0.28 * exp(-maxf(0.0, b - 0.24) * 16.0)
		var a := (0.06 + 0.62 * hurt) * beat
		hp_vig.modulate = Color(0.55, 0.02, 0.02, clampf(a, 0.0, 0.88))
	# ---- 体力：边缘发黑 + 呼吸节奏；见底时视野明显收窄 ----
	var st := clampf(Game.stamina / 100.0, 0.0, 1.0)
	var tired := clampf((0.40 - st) / 0.40, 0.0, 1.0)
	if sta_vig != null:
		var breath := 0.5 + 0.5 * sin(_t * 5.4)
		var a2 := 0.22 * tired + 0.20 * tired * breath
		sta_vig.modulate = Color(0.0, 0.0, 0.0, clampf(a2, 0.0, 0.62))
	# ---- 饥饿：整屏压一层灰黄，越饿越闷 ----
	var hunger := clampf(Game.hunger / 100.0, 0.0, 1.0)
	var hungry := clampf((0.45 - hunger) / 0.45, 0.0, 1.0)
	if hunger_fx != null:
		var c2 := hunger_fx.color
		c2.a = lerpf(c2.a, 0.20 * hungry, delta * 1.5)
		hunger_fx.color = c2
	# ---- 偶尔给一句没有数字的提示，代替状态条 ----
	if _body_msg_cd <= 0.0:
		if hp < 0.30:
			push_msg(L.t("body_hurt"), Color(0.85, 0.35, 0.32, 0.75))
			_body_msg_cd = 26.0
		elif st < 0.12:
			push_msg(L.t("body_tired"), Color(0.75, 0.78, 0.85, 0.7))
			_body_msg_cd = 18.0
		elif hunger < 0.18:
			push_msg(L.t("body_hungry"), Color(0.82, 0.74, 0.5, 0.7))
			_body_msg_cd = 30.0

var _hot_sig := ""

## HUD 只认扁平物品数组：真玩家走 flat_item()，截图工具传的演示字典直接取 inv。
func _hotbar_slot(p, i: int) -> Dictionary:
	if p is Dictionary:
		var arr: Array = p.get("inv", [])
		if i >= 0 and i < arr.size():
			var s: Dictionary = arr[i]
			return s
		return {}
	if p != null and p.has_method("flat_item"):
		return p.flat_item(i)
	return {}

func _hot_index(p) -> int:
	if p is Dictionary:
		return int(p.get("hot", 0))
	return int(p.hot) if p != null else 0

func refresh_hotbar_if_needed(p) -> void:
	var sel := _hot_index(p)
	var sig := str(sel)
	for i in range(HAND_COUNT):
		var s := _hotbar_slot(p, i)
		sig += "|" + str(s.get("id", "")) + ":" + str(s.get("n", 0))
	if sig == _hot_sig:
		return
	_hot_sig = sig
	refresh_hotbar(p)

func refresh_hotbar(p) -> void:
	var sel := _hot_index(p)
	for i in range(HAND_COUNT):
		if i >= hotbar_nodes.size():
			break
		var slot := _hotbar_slot(p, i)
		var n: Dictionary = hotbar_nodes[i]
		var ic: TextureRect = n.get("icon")
		var cnt: Label = n.get("cnt")
		var cell: PanelContainer = n.get("cell")
		if slot.is_empty():
			if cnt != null:
				cnt.text = ""
			if ic != null:
				ic.texture = null
		else:
			if cnt != null:
				cnt.text = str(slot["n"]) if int(slot.get("n", 1)) > 1 else ""
			# 图标按物品色染色；没对应图标的物品用白色块顶替，不留空
			if ic != null:
				var t2 := Icons.item_tex(slot["id"])
				if t2 == null:
					t2 = Icons.white_tex()
				ic.texture = t2
				ic.modulate = Icons.item_color(slot["id"])
		if cell != null:
			cell.add_theme_stylebox_override("panel", _hand_style(i == sel))
	_refresh_hand_hints(p)

## 兼容旧调用：只给文案，图标按"通用可交互"处理。
func set_interact(text: String) -> void:
	set_interact_info("" if text == "" else "exclamation", text)

## 交互提示：icon_key 可以是 ui_icons 里的 UI 键或 game_icons 键。
## key 为空时用"interact"动作的绑定；地上的东西会传"右键"过来。
## 有可交互目标时准星同步点亮成暖金色。
func set_interact_info(icon_key: String, text: String, key := "") -> void:
	var has_target := text != ""
	if cross != null:
		cross.modulate = Color(0.82, 0.94, 0.87, 1.0) if has_target else Color(1, 1, 1, 1)
	if cross_hint != null and is_instance_valid(cross_hint):
		cross_hint.modulate.a = 1.0 if has_target else 0.0
	if interact_row == null:
		return
	if not has_target:
		interact_row.visible = false
		return
	interact_row.visible = true
	if interact_lbl != null:
		interact_lbl.text = text
	if interact_key != null:
		interact_key.text = key if key != "" else Settings.bind_text("interact")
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
	var tw := create_tween().bind_node(l)
	tw.tween_interval(3.2)
	tw.tween_property(l, "modulate:a", 0.0, 1.2)
	tw.tween_callback(func():
		if is_instance_valid(l):
			l.queue_free()
			_msg_count -= 1)

## 新手提示已升级为三段式引导（scripts/ui/tutorial.gd），由 main 编排。

func show_level_title(id: String) -> void:
	level_def = Levels.get_def(id)
	# 层级名不再弹在屏幕正中：切层后玩家要看的是新环境，
	# 一张 "Level 0 · 阈限 / Class 1 · 安全 · 稳定" 的标题卡挡在准星上，
	# 前四秒等于看不见路。数据仍然记进 level_def（负重、雾色、目标都要用）。
	if title_lbl != null:
		title_lbl.text = ""
		title_lbl.modulate.a = 0.0
	if sub_lbl != null:
		sub_lbl.text = ""
		sub_lbl.modulate.a = 0.0
	if vhs != null and is_instance_valid(vhs):
		vhs.call("set_footer", "LEVEL %s  ·  %s" % [str(level_def.get("num", "")), Levels.title_of(id)])
	grain.visible = level_def.get("toon", false)
	# 换层时把上一层的行进百分比清掉。原来它一直挂着，切层后还能看到旧数字。
	clear_travel_hint()
	set_goal_for_level(id)

func travel_hint(prog: float, cue: String) -> void:
	if travel_lbl == null:
		return
	var pct := int(prog * 100)
	var hint := ""
	match cue:
		"waves": hint = L.t("hud_travel_waves")
		"signs": hint = "→ " + str(pct) + "%"
		"road": hint = "👣 " + str(pct) + "%"
	travel_lbl.text = hint

func clear_travel_hint() -> void:
	if travel_lbl != null:
		travel_lbl.text = ""

## 每 0.25 秒看一次最近的切出点：8 米内把目标行换成"就在附近"。
## 用 8 / 9.5 两个距离做迟滞，站在边界上时文案不会来回闪。
func _tick_goal_hint(delta: float) -> void:
	if goal_lbl == null or _goal_base == "":
		return
	_goal_tick -= delta
	if _goal_tick > 0.0:
		return
	_goal_tick = 0.25
	var p = get_tree().get_first_node_in_group("player")
	var lvl = get_tree().get_first_node_in_group("level")
	if p == null or lvl == null or not lvl.has_method("nearest_tear"):
		return
	var t = lvl.nearest_tear(p.global_position)
	var d := 1e9
	if t != null and is_instance_valid(t):
		d = p.global_position.distance_to(t.global_position)
	# 16 米内显示信号强度，8 米内换成明确的"走进去"；两段都带迟滞。
	if d <= GOAL_NEAR_M:
		var near_text := "▸ " + L.t("goal_near_tear")
		if goal_lbl.text != near_text:
			goal_lbl.text = near_text
		goal_lbl.modulate.a = 1.0
		_goal_near = true
	elif d <= GOAL_SIGNAL_M:
		var pct := int(clampf((1.0 - d / GOAL_SIGNAL_M) * 100.0, 0.0, 100.0))
		goal_lbl.text = "▸ " + L.tf("goal_signal", [pct])
		goal_lbl.modulate.a = 0.86
		_goal_near = true
	elif _goal_near and d > GOAL_SIGNAL_M + 1.5:
		_goal_near = false
		goal_lbl.text = "▸ " + _goal_base
		goal_lbl.modulate.a = 0.62

var _t := 0.0
func _process(delta: float) -> void:
	_t += delta
	refresh_status()
	_update_body_fx(delta)
	_tick_goal_hint(delta)
	# 蓄力投掷进度条：只有玩家在蓄力时才出现
	if charge_bar != null:
		var pl = get_tree().get_first_node_in_group("player")
		var cr := -1.0
		if pl != null and pl.has_method("charge_ratio"):
			cr = float(pl.charge_ratio())
		charge_bar.visible = cr >= 0.0
		if cr >= 0.0:
			charge_fill.size.x = CHARGE_PX * clampf(cr, 0.0, 1.0)
	# 交互角标：有目标时轻微呼吸，让"现在能按"这件事一直被看见
	if cross_hint != null and is_instance_valid(cross_hint) and cross_hint.modulate.a > 0.01:
		cross_hint.modulate.a = 0.62 + 0.30 * sin(_t * 6.5)
	# 理智视觉
	var s := Game.sanity / 100.0
	var target := clampf((0.55 - s) * 0.9, 0.0, 0.45)
	var c := sanity_fx.color
	c.a = lerpf(c.a, target + (0.06 * sin(_t * 2.2) if s < 0.3 else 0.0), delta * 2.0)
	sanity_fx.color = c
	# 水下滤镜：入水时淡入，出水面淡出；有一点缓慢起伏，像水面晃动。
	if uw_fx != null:
		var uc := uw_fx.color
		var wob := 0.012 * sin(_t * 1.7) if _uw_target > 0.0 else 0.0
		uc.a = lerpf(uc.a, clampf(_uw_target + wob, 0.0, 0.4), 1.0 - exp(-3.0 * delta))
		uw_fx.color = uc
	if s < 0.25 and randf() < delta * 0.4:
		push_msg(L.t("sanity_verylow") if s < 0.12 else L.t("sanity_low"), Color(0.6, 0.5, 1.0, 0.8))
	# 94 颗粒闪
	if grain.visible:
		grain.modulate.a = 0.05 + 0.05 * randf()
	
	if coords_lbl != null:
		var show_c := Settings.show_coords and Game.is_spectator() and Game.in_game
		coords_lbl.visible = show_c
		if show_c:
			var pc = get_tree().get_first_node_in_group("player")
			if pc != null and not (pc is Dictionary):
				coords_lbl.text = "X %.1f   Y %.1f   Z %.1f" % [
					pc.global_position.x, pc.global_position.y, pc.global_position.z]
	if debug_lbl.visible:
		var fps = Engine.get_frames_per_second()
		var p = get_tree().get_first_node_in_group("player")
		var t = "DEBUG (F3) | FPS: %d\nLevel: %s  Seed: %d" % [fps, Game.level_id, Game.world_seed]
		if p:
			t += "\nPOS: %.2f, %.2f, %.2f" % [p.global_position.x, p.global_position.y, p.global_position.z]
			t += "\nFacing: %.2f, %.2f" % [p.rotation.x, p.rotation.y]
			# 手上拿的、另一只手拿的，以及蓄力进度：验证双手与投掷时最直观
			var lh: Dictionary = p.flat_item(0)
			var rh: Dictionary = p.flat_item(1)
			t += "\nHands: L=%s  R=%s" % [
				"-" if lh.is_empty() else str(lh.get("id", "")),
				"-" if rh.is_empty() else str(rh.get("id", "")),
			]
			if p.has_method("charge_ratio"):
				var cr := float(p.charge_ratio())
				if cr >= 0.0:
					t += "\nCharge: %d%%" % int(cr * 100.0)
		t += "\nHP:%.1f HUN:%.1f SAN:%.1f STA:%.1f" % [Game.hp, Game.hunger, Game.sanity, Game.stamina]
		debug_lbl.text = t

## 滚轮在两只手之间切；3..9 键直接吃掉。
##
## player.gd 的 _unhandled_input 按 9 格循环（而背包已经只剩两只手），
## 但它不允许改，所以 HUD 在 _input 阶段先把这些事件截下来：
## _input 比 _unhandled_input 先收到，set_input_as_handled 后玩家就收不到了。
## 只在真正游玩时拦截（鼠标被捕获 = 没有菜单/背包/聊天），否则会吞掉输入框里的数字。
func _input(event: InputEvent) -> void:
	if not Game.in_game:
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null or p is Dictionary:
		return
	if p.get("dead") == true or p.get("ui_locked") == true:
		return
	if get_tree().paused:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var target := -1
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			target = 0
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target = 1
		if target >= 0:
			if int(p.get("hot")) != target:
				p.set("hot", target)
				p.inv_updated()
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k >= KEY_3 and k <= KEY_9:
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_F3 and not event.echo:
		debug_lbl.visible = not debug_lbl.visible
		get_viewport().set_input_as_handled()

func damage_flash() -> void:
	if dmg_fx == null:
		return
	var tw := create_tween()
	dmg_fx.color = Color(0.8, 0.05, 0.05, 0.32)
	tw.tween_property(dmg_fx, "color:a", 0.0, 0.6)

## 白闪：切出点/切层时用。走自己的节点，不会和受击闪红互相覆盖。
func flash(col := Color(0.9, 1.0, 0.85, 0.85), dur := 3.5) -> void:
	if flash_fx == null:
		return
	var tw := create_tween()
	flash_fx.color = col
	tw.tween_property(flash_fx, "color:a", 0.0, dur)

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
