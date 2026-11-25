extends CanvasLayer
## 聊天框 + 命令终端（绿色显像管 CRT 风格）。
##
## 外观：墨绿黑玻璃底、磷光绿细边框与读数、横向扫描线、四角暗角，
## 顶部一条 M.E.G. 电台状态栏，输入行带 > 提示符。
## 系统提示走暗绿/琥珀，玩家消息走亮磷光绿。
##
## 按键：T 打开（键位可在设置里改）。打开后：
##   Enter    发送
##   Esc      关闭
##   Tab      补全当前词（命令名/层级名/物品名/坐标关键字）
##   ↑ / ↓    翻历史
##   /        开头是命令，Tab 会弹出候选
##
## 命令语法参考 Minecraft：
##   选择器   @s(自己，默认) @p(最近玩家) @a(所有人) @r(随机一个)
##   相对坐标 ~ ~ ~   （~省略偏移，等价 ~0）
## 传送两种写法都支持：
##   /tp @s L4 12 3 40        → 传送到 L4 的 (12,3,40)
##   /tp @s L4                → 传送到 L4 的出生点
##   /tp @s 12 3 40           → 传送到**当前层级**的 (12,3,40)
##   /tp 12 3 40              → 同上（选择器可省）
##   /tp @s L4 ~ ~5 ~         → 相对坐标
##   /tp @a L5                → 所有人传到 L5

const MenuStyle := preload("res://scripts/ui/menu_style.gd")

const MAX_LOG := 400

## ---- CRT 显像管配色 ----
## 玻璃底 #040B06（90% 不透明），主文字/细边框 #4AF626 / #2E9E2E，
## 系统提示暗绿或琥珀，玩家消息用亮磷光绿。
const GLASS := Color(0.016, 0.043, 0.024, 0.90)
const GLASS_SOFT := Color(0.010, 0.030, 0.016, 0.94)
const PHOSPHOR := Color(0.290, 0.965, 0.149)       # #4AF626
const PHOSPHOR_DIM := Color(0.180, 0.620, 0.180)   # #2E9E2E

const SYS_COL := "#2E9E2E"
const SYS_SOFT := "#43B843"
const OK_COL := "#6BFF4A"
const ERR_COL := "#E0703A"
const WARN_COL := "#D9A03A"
const PLAYER_COL := "#4AF626"

const STATUS_TEXT := "M.E.G. RADIO / TTY0 · LINK OK"

## 命令定义：名字 -> {usage, desc, args(补全类型)}
var CMDS: Dictionary:
	get:
		return {
			"help": {"usage": L.t("chat_usage_help"), "args": "cmd"},
			"tp": {"usage": L.t("chat_usage_tp"), "args": "selector"},
			"gamemode": {"usage": "/gamemode <survival|creative|spectator>", "args": "mode"},
			"difficulty": {"usage": "/difficulty <peaceful|easy|normal|hard>", "args": "diff"},
			"give": {"usage": L.t("chat_usage_give"), "args": "item"},
			"level": {"usage": L.t("chat_usage_level"), "args": "level"},
			"summon": {"usage": L.t("chat_usage_summon"), "args": "entity"},
			"heal": {"usage": "/heal", "args": ""},
			"feed": {"usage": "/feed", "args": ""},
			"sanity": {"usage": "/sanity [0-100]", "args": ""},
			"clear": {"usage": "/clear", "args": ""},
			"kill": {"usage": L.t("chat_usage_kill"), "args": "selector"},
			"pos": {"usage": "/pos", "args": ""},
			"spawn": {"usage": "/spawn", "args": ""},
			"seed": {"usage": "/seed", "args": ""},
			"time": {"usage": "/time <day|night|0-24>", "args": "time"},
			"levels": {"usage": "/levels", "args": ""},
			"list": {"usage": "/list", "args": ""},
			"kick": {"usage": L.t("chat_usage_kick"), "args": "player"},
			"lang": {"usage": "/lang <zh|en>", "args": "lang"},
		}

const ROWS := 9          # 提示最多显示几行
const PANEL_W := 640.0
const LINE_H := 24.0
const LOG_LINES := 12    # 打开时日志显示多少行

var box: VBoxContainer
var panel: PanelContainer
var log: RichTextLabel
var status: Label
var input_row: HBoxContainer
var prompt: Label
var input: LineEdit
var sug_panel: PanelContainer
var sug_box: VBoxContainer

var open_state := false
var history: Array = []
var hist_idx := -1
var _sug_items: Array = []
var _sug_sel := 0
var _crt_font: Font = null

static var _vig_tex: Texture2D = null

func _ready() -> void:
	add_to_group("ui")
	layer = 96
	# 场景里已有搭好的节点树 -> 直接引用（可视化编辑）；否则代码生成
	if get_node_or_null("Root/Box") != null:
		_bind_scene()
	else:
		_build()
	Net.chat_line.connect(_on_chat)
	_apply_lang()
	L.language_changed.connect(_apply_lang)
	# **必须归位到"关闭态"**。
	# _build()/_bind_scene() 会把日志区撑成 640×288 的深色底（LOG_LINES 行），
	# 只有 close() 会把它压成 0 —— 之前 _ready() 没调 close()，结果一开局就有
	# 一大块半透明黑板挡在屏幕前面，永远不消失。这是玩家看到的"聊天框一直在"。
	close()

## 输入框提示也走语言表；场景文件里不再写死中文。
func _apply_lang() -> void:
	if input != null:
		input.placeholder_text = L.t("chat_hint_mc")

## 引用 scenes/ui/chat_console.tscn 里已有的节点
func _bind_scene() -> void:
	box = $Root/Box
	panel = $Root/Box/Panel
	log = $Root/Box/Panel/Log
	status = $Root/Box/StatusBar/Status
	input_row = $Root/Box/InputRow
	prompt = $Root/Box/InputRow/Prompt
	input = $Root/Box/InputRow/Input
	sug_panel = $Root/SugPanel
	sug_box = $Root/SugPanel/SugBox
	input.text_submitted.connect(_on_submit)
	input.text_changed.connect(_on_text_changed)
	_apply_crt()
	_layout()
	get_viewport().size_changed.connect(_layout)

# ---------------------------------------------------------------- 构建界面

func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	box = VBoxContainer.new()
	box.name = "Box"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	root.add_child(box)

	# 顶部终端状态栏
	var sb := PanelContainer.new()
	sb.name = "StatusBar"
	sb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stb := StyleBoxFlat.new()
	stb.bg_color = GLASS_SOFT
	stb.border_color = Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.55)
	stb.border_width_bottom = 1
	stb.content_margin_left = 10
	stb.content_margin_right = 10
	stb.content_margin_top = 4
	stb.content_margin_bottom = 3
	sb.add_theme_stylebox_override("panel", stb)
	box.add_child(sb)
	status = Label.new()
	status.name = "Status"
	status.text = STATUS_TEXT
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb.add_child(status)

	# 日志：墨绿黑显像管玻璃，靠左下
	panel = PanelContainer.new()
	panel.name = "Panel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var psb := StyleBoxFlat.new()
	psb.bg_color = GLASS
	psb.border_color = Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.45)
	psb.set_border_width_all(1)
	psb.content_margin_left = 12
	psb.content_margin_right = 12
	psb.content_margin_top = 8
	psb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", psb)
	box.add_child(panel)

	log = RichTextLabel.new()
	log.name = "Log"
	log.bbcode_enabled = true
	log.scroll_following = true
	log.fit_content = false
	log.custom_minimum_size = Vector2(PANEL_W, LOG_LINES * LINE_H)
	log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log.focus_mode = Control.FOCUS_NONE
	panel.add_child(log)

	# 输入行：> 提示符 + 等宽输入框
	input_row = HBoxContainer.new()
	input_row.name = "InputRow"
	input_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	input_row.add_theme_constant_override("separation", 6)
	box.add_child(input_row)

	prompt = Label.new()
	prompt.name = "Prompt"
	prompt.text = ">"
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	input_row.add_child(prompt)

	input = LineEdit.new()
	input.name = "Input"
	input.placeholder_text = L.t("chat_hint_mc")
	input.custom_minimum_size = Vector2(0, 28)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.mouse_filter = Control.MOUSE_FILTER_STOP
	input.visible = false
	input.add_theme_stylebox_override("normal", _input_style(GLASS_SOFT,
		Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.45)))
	input.add_theme_stylebox_override("focus", _input_style(GLASS_SOFT,
		Color(PHOSPHOR.r, PHOSPHOR.g, PHOSPHOR.b, 0.85)))
	input_row.add_child(input)
	input.text_submitted.connect(_on_submit)
	input.text_changed.connect(_on_text_changed)

	# 补全提示面板（桌面上不显示，压着输入框上方）
	sug_panel = PanelContainer.new()
	sug_panel.name = "SugPanel"
	sug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.010, 0.030, 0.016, 0.96)
	ssb.border_color = Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.55)
	ssb.set_border_width_all(1)
	ssb.content_margin_left = 8
	ssb.content_margin_right = 8
	ssb.content_margin_top = 5
	ssb.content_margin_bottom = 5
	sug_panel.add_theme_stylebox_override("panel", ssb)
	sug_panel.visible = false
	# 提示面板单独挂在一个容器上，显示时摆到输入框**上方**，
	# 不然会盖住聊天记录。
	root.add_child(sug_panel)
	sug_box = VBoxContainer.new()
	sug_box.name = "SugBox"
	sug_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sug_panel.add_child(sug_box)

	_apply_crt()
	_layout()
	get_viewport().size_changed.connect(_layout)

func _input_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	return s

## 终端等宽字体：JetBrains Mono 打底，CJK 走 Noto 回退。
## 聊天正文有中文，只用等宽字体不挂回退会缺字。
func _terminal_font() -> Font:
	if _crt_font != null:
		return _crt_font
	var mono := MenuStyle.mono_font(400)
	if mono == null:
		return null
	var fv := FontVariation.new()
	fv.base_font = mono
	var cjk := MenuStyle.system_font(400)
	if cjk != null:
		var fb: Array[Font] = [cjk]
		fv.fallbacks = fb
	_crt_font = fv
	return _crt_font

## 扫描线与内发光暗角：复用 menu_style 的扫描线贴图，
## 暗角用径向渐变把四角压暗，让玻璃底有显像管的曲面感。
func _apply_crt() -> void:
	var f := _terminal_font()
	if f != null:
		log.add_theme_font_override("normal_font", f)
		log.add_theme_font_override("bold_font", f)
		log.add_theme_font_override("italics_font", f)
		log.add_theme_font_override("bold_italics_font", f)
		log.add_theme_font_override("mono_font", f)
		input.add_theme_font_override("font", f)
		status.add_theme_font_override("font", f)
		prompt.add_theme_font_override("font", f)
	log.add_theme_font_size_override("normal_font_size", 14)
	log.add_theme_constant_override("line_separation", 3)
	log.add_theme_color_override("default_color", PHOSPHOR)
	input.add_theme_font_size_override("font_size", 14)
	input.add_theme_color_override("font_color", PHOSPHOR)
	input.add_theme_color_override("font_placeholder_color",
		Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.70))
	input.add_theme_color_override("caret_color", PHOSPHOR)
	input.add_theme_color_override("selection_color",
		Color(PHOSPHOR.r, PHOSPHOR.g, PHOSPHOR.b, 0.22))
	status.add_theme_font_size_override("font_size", 10)
	status.add_theme_color_override("font_color",
		Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.90))
	prompt.add_theme_font_size_override("font_size", 15)
	prompt.add_theme_color_override("font_color", PHOSPHOR)
	# 日志滚动条：细轨 + 磷光绿滑块，别让默认灰块破坏显像管质感
	var vb := log.get_v_scroll_bar()
	if vb != null:
		var track := StyleBoxFlat.new()
		track.bg_color = Color(0.010, 0.030, 0.016, 0.55)
		var grab := StyleBoxFlat.new()
		grab.bg_color = Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.45)
		var grab_hi := grab.duplicate() as StyleBoxFlat
		grab_hi.bg_color = Color(PHOSPHOR.r, PHOSPHOR.g, PHOSPHOR.b, 0.75)
		vb.custom_minimum_size = Vector2(5, 0)
		vb.add_theme_stylebox_override("scroll", track)
		vb.add_theme_stylebox_override("grabber", grab)
		vb.add_theme_stylebox_override("grabber_highlight", grab_hi)
		vb.add_theme_stylebox_override("grabber_pressed", grab_hi)
	if not panel.has_node("Scanlines"):
		MenuStyle.add_scanlines(panel, 0.55)
	if not panel.has_node("Vignette"):
		var vig := TextureRect.new()
		vig.name = "Vignette"
		vig.texture = _vignette_texture()
		vig.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		vig.stretch_mode = TextureRect.STRETCH_SCALE
		vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(vig)

static func _vignette_texture() -> Texture2D:
	if _vig_tex != null:
		return _vig_tex
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	g.colors = PackedColorArray([
		Color(0, 0, 0, 0),
		Color(0.010, 0.050, 0.024, 0.08),
		Color(0.0, 0.015, 0.006, 0.55),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	_vig_tex = t
	return _vig_tex

func _layout() -> void:
	var vp := get_viewport().get_visible_rect().size
	# 高度必须用"最小尺寸"，不能用 box.size：
	# 关闭聊天后容器不会自动缩回去，box.size.y 仍停在展开时的 320，
	# 面板就会被摆在屏幕半空 —— 玩家看到的那条 660×12 的黑色横条就是它。
	var bh: float = box.get_combined_minimum_size().y
	box.size = Vector2(PANEL_W, bh)
	box.position = Vector2(14, vp.y - bh - 14)
	# 提示面板摆在输入框上方（vbox 底部对齐）
	if sug_panel.visible:
		sug_panel.size.x = PANEL_W
		sug_panel.position = Vector2(box.position.x, box.position.y - sug_panel.size.y - 4)

## 立刻拿不到真实高度（容器布局还没跑），要延后一帧再排一次，
## 否则聊天框会沉到屏幕下面去。
func _relayout() -> void:
	_layout()
	_layout.call_deferred()

# ---------------------------------------------------------------- 开关

func open() -> void:
	open_state = true
	# 打字时把玩家输入接管掉：不接管的话空格会跳、WASD 会走、
	# 鼠标右键还会去互动。世界照常运行，人站着不动。
	_lock_player(true)
	# 关闭态整块根容器是隐藏的（见 close()），打开时要先放出来
	box.visible = true
	input.placeholder_text = L.t("chat_hint_mc")
	input_row.visible = true
	input.visible = true
	log.custom_minimum_size.y = LOG_LINES * LINE_H
	_relayout()
	input.grab_focus()
	# 注意：不要动 Input.mouse_mode。main.gd 在打开前已经 release_mouse()，
	# 这里再设一次反而会在关掉时抢回鼠标、导致打字时鼠标被锁进窗口中央。
	input.text = ""
	_sug_hide()

func close() -> void:
	open_state = false
	_lock_player(false)
	input_row.visible = false
	input.visible = false
	input.text = ""
	sug_panel.visible = false
	_sug_items.clear()
	log.custom_minimum_size.y = 0
	# 关键：关闭后把整块根容器隐藏。
	# 只把日志压成 0 高度不够 —— PanelContainer 的 6px 上下内边距还在，
	# 会留下一条 660×12 的半透明黑条浮在屏幕左下（截图里那条黑横杠）。
	box.visible = false
	_relayout()

## 聊天打开时锁住玩家输入。其他阻塞界面（背包、电脑）也走同一个开关，
## 所以这里只负责聊天自己的开关，不去抢鼠标。
func _lock_player(v: bool) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("set_ui_locked"):
		p.call("set_ui_locked", v)

func is_chat_open() -> bool:
	return open_state

## 开聊天并预填一段文本（按 / 开指令行时用）
func prefill(text: String) -> void:
	if input == null:
		return
	input.text = text
	input.caret_column = text.length()
	input.grab_focus()

func close_all() -> void:
	close()

# ---------------------------------------------------------------- 消息

func _on_chat(from_name: String, text: String) -> void:
	player_line(from_name, text)

## 玩家消息：名字压暗一档，正文用亮磷光绿，和系统提示分开。
func player_line(from_name: String, text: String) -> void:
	# 玩家名同样是用户输入，不转义的话 [b] 之类会吃掉后面的消息
	add_line("[color=" + SYS_COL + "]<" + _esc(from_name) + ">[/color] [color=" + PLAYER_COL + "]" + _esc(text) + "[/color]")

static func _esc(t: String) -> String:
	return t.replace("[", "[lb]")

func add_line(t: String) -> void:
	log.append_text(t + "\n")
	while log.get_paragraph_count() > MAX_LOG:
		log.remove_paragraph(0)

func sys(t: String, col := SYS_COL) -> void:
	add_line("[color=" + col + "]" + _esc(t) + "[/color]")

func ok(t: String) -> void:
	sys(t, OK_COL)

func err(t: String) -> void:
	sys(t, ERR_COL)

func warn(t: String) -> void:
	sys(t, WARN_COL)

func _usage(u: String) -> void:
	warn(L.tf("cmd_usage", [u]))

# ---------------------------------------------------------------- 输入

func _on_submit(text: String) -> void:
	# 提交时如果有候选且是命令补全，先接受补全再执行
	if text.strip_edges() == "":
		close()
		return
	history.append(text)
	if history.size() > 100:
		history.pop_front()
	hist_idx = -1
	if text.begins_with("/"):
		exec_command(text.substr(1))
	elif Net.connected:
		player_line(Net.my_name, text)
		Net.rpc("_chat", text)
	else:
		player_line(Net.my_name, text)
	close()

func _on_text_changed(_t: String) -> void:
	_refresh_suggestions()

# ---------------------------------------------------------------- 补全

## 返回当前输入里"正在编辑的那个词"和它前面的内容
func _current_word() -> Dictionary:
	var t := input.text
	var pos := input.caret_column
	var before := t.substr(0, pos)
	var last_space := before.rfind(" ")
	var word := before.substr(last_space + 1)
	var prefix := before.substr(0, last_space + 1)
	return {"word": word, "prefix": prefix, "start": last_space + 1, "pos": pos}

## 根据当前输入位置判断该补全什么
func _suggest_kind(word: String, prefix: String) -> String:
	if not input.text.begins_with("/"):
		return ""      # 普通聊天不提示
	var body := input.text.substr(1)
	var sp := body.find(" ")
	if sp < 0:
		return "cmd"   # 还在打命令名
	var cmd := body.substr(0, sp)
	if not CMDS.has(cmd):
		return ""
	# 已经打了几个参数？决定补全类型
	var after := body.substr(sp + 1)
	var argc := 0
	var probe := after.strip_edges()
	if probe != "":
		argc = probe.split(" ", false).size()
		# 如果当前词是空的（刚打完空格），argc 已经算上了
		if word != "" and probe.ends_with(word):
			argc -= 1
	var kind := str(CMDS[cmd]["args"])

	# /tp 的参数类型随位置变化：第 0 个可能是选择器，之后是层级，再之后是坐标
	if cmd == "tp":
		if argc == 0:
			return "tp_first"
		elif argc == 1:
			return "level" if word.begins_with("@") else "level_or_xyz"
		else:
			return "xyz"
	if cmd == "help":
		return "cmd"
	if cmd == "summon":
		return "entity"
	return kind

func _refresh_suggestions() -> void:
	var cw := _current_word()
	var word := str(cw["word"])
	var prefix := str(cw["prefix"])
	var kind := _suggest_kind(word, prefix)
	if kind == "":
		_sug_hide()
		return
	var items: Array = _candidates(kind, word)
	if items.is_empty():
		_sug_hide()
		return
	_sug_items = items
	_sug_sel = clampi(_sug_sel, 0, items.size() - 1)
	# 显示（最多 ROWS 行）
	for c in sug_box.get_children():
		c.queue_free()
	var shown: int = mini(items.size(), ROWS)
	var start: int = clampi(_sug_sel - ROWS / 2, 0, maxi(0, items.size() - shown))
	for i in range(start, start + shown):
		var lbl := Label.new()
		var it: Dictionary = items[i]
		var mark := "▸ " if i == _sug_sel else "  "
		lbl.text = mark + str(it["text"])
		lbl.add_theme_font_size_override("font_size", 12)
		if _crt_font != null:
			lbl.add_theme_font_override("font", _crt_font)
		lbl.add_theme_color_override("font_color",
			PHOSPHOR if i == _sug_sel else Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.85))
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sug_box.add_child(lbl)
	if items.size() > shown:
		var more := Label.new()
		more.text = L.t("chat_more_items") % items.size()
		more.add_theme_font_size_override("font_size", 11)
		if _crt_font != null:
			more.add_theme_font_override("font", _crt_font)
		more.add_theme_color_override("font_color",
			Color(PHOSPHOR_DIM.r, PHOSPHOR_DIM.g, PHOSPHOR_DIM.b, 0.70))
		sug_box.add_child(more)
	sug_panel.visible = true
	_relayout()

func _sug_hide() -> void:
	sug_panel.visible = false
	_sug_items.clear()
	_sug_sel = 0

func _candidates(kind: String, word: String) -> Array:
	var out: Array = []
	var w := word.to_lower()
	match kind:
		"cmd":
			for c in CMDS.keys():
				var cs := str(c)
				if w == "" or cs.begins_with(w.trim_prefix("/")):
					out.append({"text": "/" + cs + "  " + str(CMDS[cs]["usage"]), "value": cs})
		"tp_first":
			for s in ["@s", "@p", "@a", "@r"]:
				if w == "" or s.begins_with(w):
					out.append({"text": s + "  " + L.t("chat_sug_selector"), "value": s})
			# 也可以直接开始打层级
			for lid in Levels.all_ids():
				var l := str(lid)
				if w != "" and l.to_lower().begins_with(w):
					out.append({"text": l + "  " + Levels.title_of(l), "value": l})
			if w != "" and "~".begins_with(w):
				out.append({"text": "~  " + L.t("chat_sug_rel_coord"), "value": "~"})
		"level", "level_or_xyz":
			for lid in Levels.all_ids():
				var l2 := str(lid)
				if w == "" or l2.to_lower().begins_with(w):
					out.append({"text": l2 + "  " + Levels.title_of(l2), "value": l2})
			if kind == "level_or_xyz" and (w == "" or "~".begins_with(w)):
				out.append({"text": "~  " + L.t("chat_sug_rel_coord"), "value": "~"})
		"item":
			for id in Items.all_ids():
				var it := str(id)
				if w == "" or it.to_lower().begins_with(w):
					out.append({"text": it + "  " + Items.display_name(it), "value": it})
			if "all".begins_with(w):
				out.append({"text": "all  " + L.t("chat_sug_all_items"), "value": "all"})
		"entity":
			for k in _entity_kinds():
				if w == "" or k.to_lower().begins_with(w):
					out.append({"text": k, "value": k})
		"mode":
			for m in ["survival", "creative", "spectator"]:
				if w == "" or m.begins_with(w):
					out.append({"text": m + "  " + L.t("mode_" + m), "value": m})
		"diff":
			for d in ["peaceful", "easy", "normal", "hard"]:
				if w == "" or d.begins_with(w):
					out.append({"text": d + "  " + L.t("diff_" + d), "value": d})
		"time":
			for tt in ["day", "night", "morning", "evening"]:
				if w == "" or tt.begins_with(w):
					out.append({"text": tt, "value": tt})
		"lang":
			for g in ["zh", "en"]:
				if w == "" or g.begins_with(w):
					out.append({"text": g, "value": g})
		"selector":
			for s2 in ["@s", "@p", "@a", "@r"]:
				if w == "" or s2.begins_with(w):
					out.append({"text": s2 + "  " + L.t("chat_sug_selector"), "value": s2})
			for lid2 in Levels.all_ids():
				var l3 := str(lid2)
				if w != "" and l3.to_lower().begins_with(w):
					out.append({"text": l3 + "  " + Levels.title_of(l3), "value": l3})
		"player":
			for n in Net.peer_names():
				var ns := str(n)
				if w == "" or ns.to_lower().begins_with(w):
					out.append({"text": ns, "value": ns})
		"xyz":
			if w == "" or "~".begins_with(w):
				out.append({"text": "~  " + L.t("chat_sug_rel_coord"), "value": "~"})
			out.append({"text": "~ ~ ~  " + L.t("chat_sug_cur_pos"), "value": "~ ~ ~"})
	return out

func _entity_kinds() -> Array:
	# 实体表在 entity.gd 里；用它的静态方法拿不到就退回一个常用列表
	var sc = load("res://scripts/entities/entity.gd")
	if sc != null and sc.has_method("all_kinds"):
		return sc.all_kinds()
	return ["entity", "hound", "smiler", "partygoer", "faceling", "clump", "deathmoth"]

## 把候选里选中的那个填进输入框
func _accept_suggestion() -> bool:
	if _sug_items.is_empty():
		return false
	var cw := _current_word()
	var it: Dictionary = _sug_items[_sug_sel]
	var val: String = str(it["value"])
	var cut: int = int(cw["start"])
	var before: String = input.text.substr(0, cut)
	var after: String = input.text.substr(int(cw["pos"]))
	input.text = before + val + after
	input.caret_column = before.length() + val.length()
	_refresh_suggestions()
	return true

# ---------------------------------------------------------------- 按键

func _unhandled_key_input(event: InputEvent) -> void:
	if not open_state:
		return
	if not (event is InputEventKey) or not event.pressed:
		return
	var kc: int = event.physical_keycode
	match kc:
		KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		KEY_TAB:
			if not _accept_suggestion():
				# 没候选时：把命令名补全到最长公共前缀
				_autocomplete_command()
			get_viewport().set_input_as_handled()
		KEY_UP:
			if sug_panel.visible and not _sug_items.is_empty():
				_sug_sel = maxi(0, _sug_sel - 1)
				_refresh_suggestions()
			elif not history.is_empty():
				hist_idx = mini(hist_idx + 1, history.size() - 1) if hist_idx >= 0 else 0
				input.text = str(history[history.size() - 1 - hist_idx])
				input.caret_column = input.text.length()
				_refresh_suggestions()
			get_viewport().set_input_as_handled()
		KEY_DOWN:
			if sug_panel.visible and not _sug_items.is_empty():
				_sug_sel = mini(_sug_items.size() - 1, _sug_sel + 1)
				_refresh_suggestions()
			elif hist_idx > 0:
				hist_idx -= 1
				input.text = str(history[history.size() - 1 - hist_idx])
				input.caret_column = input.text.length()
			elif hist_idx == 0:
				hist_idx = -1
				input.text = ""
			get_viewport().set_input_as_handled()

func _autocomplete_command() -> void:
	var t := input.text
	if not t.begins_with("/") or t.contains(" "):
		return
	var body := t.substr(1).to_lower()
	var hits: Array = []
	for c in CMDS.keys():
		if str(c).begins_with(body):
			hits.append(str(c))
	if hits.is_empty():
		return
	if hits.size() == 1:
		input.text = "/" + str(hits[0]) + " "
		input.caret_column = input.text.length()
		_refresh_suggestions()
		return
	# 最长公共前缀
	var pre := str(hits[0])
	for h in hits:
		while not str(h).begins_with(pre):
			pre = pre.substr(0, pre.length() - 1)
			if pre == "":
				break
	if pre.length() > body.length():
		input.text = "/" + pre
		input.caret_column = input.text.length()

# ---------------------------------------------------------------- 目标选择器

## 解析 @s/@p/@a/@r，返回玩家节点数组
func _resolve(sel: String) -> Array:
	if not is_inside_tree():
		return []
	var all := get_tree().get_nodes_in_group("player")
	var me = get_tree().get_first_node_in_group("player")
	match sel:
		"", "@s", "@p":
			return [me] if me else []
		"@a":
			return all
		"@r":
			if all.is_empty():
				return []
			return [all[randi() % all.size()]]
	return []

func _sel_label(sel: String) -> String:
	match sel:
		"@s", "":
			return L.t("cmd_sel_self")
		"@a":
			return L.t("cmd_sel_all")
		_:
			return sel

# ---------------------------------------------------------------- 命令

## 权限分级：联机时，改世界状态或发物品的命令只允许主机执行。
## 单机（Net.connected 为 false）照常可用，不弹提示。
func _need_host() -> bool:
	if Net.connected and not Net.is_server:
		err(L.t("cmd_no_perm"))
		return false
	return true

func exec_command(cmd: String) -> void:
	var parts := cmd.strip_edges().split(" ", false)
	if parts.is_empty():
		return
	var c := str(parts[0]).to_lower()
	var args: Array = parts.slice(1)
	match c:
		"help":
			if args.is_empty():
				sys(L.t("cmd_help_head"), OK_COL)
				var names := CMDS.keys()
				names.sort()
				for k in names:
					sys("  " + str(CMDS[k]["usage"]), SYS_SOFT)
				sys(L.t("cmd_help_tip"), WARN_COL)
			else:
				var q := str(args[0]).trim_prefix("/").to_lower()
				if CMDS.has(q):
					sys(str(CMDS[q]["usage"]), OK_COL)
				else:
					err(L.tf("cmd_unknown", [q]))
		"gamemode", "mode":
			_cmd_gamemode(args)
		"difficulty":
			_cmd_difficulty(args)
		"give":
			_cmd_give(args)
		"level":
			_cmd_level(args)
		"tp", "teleport":
			_cmd_tp(args)
		"summon":
			_cmd_summon(args)
		"heal":
			if not _need_host():
				return
			Game.hp = 100.0
			Game.stat_changed.emit()
			ok(L.t("cmd_set"))
		"feed":
			if not _need_host():
				return
			Game.hunger = 100.0
			Game.stat_changed.emit()
			ok(L.t("cmd_set"))
		"sanity":
			if not _need_host():
				return
			Game.sanity = 100.0 if args.is_empty() else clampf(float(args[0]), 0.0, 100.0)
			Game.stat_changed.emit()
			ok(L.t("cmd_set"))
		"clear":
			if not _need_host():
				return
			var p = _me()
			if p:
				# 只清格子里的物品，穿在身上的容器保留。
				for i in range(p.inv_total_capacity()):
					p.set_flat_item(i, {})
				p.inv_updated()
			ok(L.t("cmd_clear_ok"))
		"kill":
			if not _need_host():
				return
			var sel := str(args[0]) if not args.is_empty() else "@s"
			var tg := _resolve(sel)
			if tg.is_empty():
				err(L.tf("cmd_tp_no_target", [sel]))
				return
			for pl in tg:
				pl.hurt(10000.0, "")
			ok(L.t("cmd_set"))
		"pos", "whereami":
			_cmd_pos()
		"spawn":
			var p3 = _me()
			if p3:
				p3.global_position = Game.entry_pos
				ok(L.tf("cmd_tp_here", [L.t("cmd_sel_self"), str(Game.entry_pos)]))
		"seed":
			if args.is_empty():
				ok("seed: " + str(Game.world_seed))
			else:
				if not _need_host():
					return
				Game.world_seed = int(args[0])
				ok(L.tf("cmd_seed_set", [Game.world_seed]))
		"time":
			if not _need_host():
				return
			if args.is_empty():
				_usage(str(CMDS["time"]["usage"]))
				return
			var tv := str(args[0]).to_lower()
			if tv == "day":
				tv = "12"
			elif tv == "night":
				tv = "0"
			elif tv == "morning":
				tv = "7"
			elif tv == "evening":
				tv = "19"
			get_tree().call_group("level", "_time_set", tv)
			ok(L.t("cmd_set"))
		"levels":
			sys(L.t("cmd_levels_head"), OK_COL)
			var lines: Array = []
			for id in Levels.all_ids():
				lines.append(str(id) + " " + Levels.title_of(str(id)))
			sys("  " + " · ".join(lines), SYS_SOFT)
		"list":
			var names: Array = [Net.my_name]
			for n in Net.peer_names():
				names.append(str(n))
			sys(L.t("mp_players") + ": " + ", ".join(names), OK_COL)
		"kick":
			if not Net.is_server:
				err(L.t("cmd_no_perm"))
				return
			if args.is_empty():
				_usage(str(CMDS["kick"]["usage"]))
				return
			for pid in Net.peers.keys():
				if Net.peers[pid]["name"] == str(args[0]):
					Net.kick(pid)
					ok("kicked " + str(args[0]))
					return
		"lang":
			if args.is_empty():
				_usage(str(CMDS["lang"]["usage"]))
				return
			var a0 := str(args[0]).to_lower()
			if not (a0.begins_with("z") or a0.begins_with("e") or a0 == "中文"):
				_usage(str(CMDS["lang"]["usage"]))
				return
			Settings.set_val("language", "zh" if (a0.begins_with("z") or a0 == "中文") else "en")
			L.set_language(Settings.language)
			ok("language: " + Settings.language)
		_:
			err(L.tf("cmd_unknown", [c]))

func _me():
	return get_tree().get_first_node_in_group("player")

func _cmd_gamemode(args: Array) -> void:
	if args.is_empty():
		_usage(str(CMDS["gamemode"]["usage"]))
		return
	var m := str(args[0]).to_lower()
	var map := {"survival": "survival", "s": "survival", "生存": "survival",
		"creative": "creative", "c": "creative", "创造": "creative",
		"spectator": "spectator", "sp": "spectator", "观察": "spectator", "观察者": "spectator"}
	if not map.has(m):
		_usage(str(CMDS["gamemode"]["usage"]))
		return
	if not _need_host():
		return
	Game.game_mode = map[m]
	Game.mode_changed.emit()
	get_tree().call_group("game", "mode_applied")
	ok(L.t("cmd_set") + ": " + L.t("mode_" + str(map[m])))

func _cmd_difficulty(args: Array) -> void:
	if args.is_empty():
		_usage(str(CMDS["difficulty"]["usage"]))
		return
	var d := str(args[0]).to_lower()
	var map := {"p": "peaceful", "peaceful": "peaceful", "和平": "peaceful",
		"e": "easy", "easy": "easy", "简单": "easy",
		"n": "normal", "normal": "normal", "普通": "normal",
		"h": "hard", "hard": "hard", "困难": "hard"}
	if not map.has(d):
		_usage(str(CMDS["difficulty"]["usage"]))
		return
	if not _need_host():
		return
	Game.difficulty = map[d]
	ok(L.t("cmd_set") + ": " + L.t("diff_" + str(map[d])))

func _cmd_give(args: Array) -> void:
	if not _need_host():
		return
	if args.is_empty():
		_usage(str(CMDS["give"]["usage"]))
		return
	var id := str(args[0])
	if id == "all":
		for it in Items.all_ids():
			_give(str(it), Items.stack_of(str(it)))
		ok(L.t("cmd_give_all"))
		return
	if not Items.has(id):
		err(L.tf("cmd_no_item", [id]))
		return
	_give(id, int(args[1]) if args.size() > 1 else 1)

func _cmd_level(args: Array) -> void:
	if not _need_host():
		return
	if args.is_empty():
		_usage(str(CMDS["level"]["usage"]))
		return
	var lid := _norm_level(str(args[0]))
	if lid == "":
		err(L.tf("cmd_no_level", [str(args[0])]))
		return
	ok(L.tf("cmd_level_ok", [lid + " " + Levels.title_of(lid)]))
	get_tree().call_group("game", "request_travel", lid, "command")

## 把用户输入规范化成层级 id："4" -> "L4"，"hub" -> "HUB"，"!"/"run" -> "LEX"
func _norm_level(raw: String) -> String:
	var s := raw.strip_edges().to_upper()
	if s == "":
		return ""
	if s in ["!", "LEX", "RUN"]:
		return "LEX"
	if s == "HUB":
		return "HUB"
	if s.begins_with("L"):
		if not Levels.get_def(s).is_empty():
			return s
		if not Levels.get_def(s.substr(1)).is_empty():
			return s.substr(1)
		return ""
	# 纯数字或 "0"
	var cand := "L" + s
	if not Levels.get_def(cand).is_empty():
		return cand
	if not Levels.get_def(s).is_empty():
		return s
	return ""

## /tp [目标] <层级> [x y z]  或  /tp [目标] x y z
func _cmd_tp(args: Array) -> void:
	if not _need_host():
		return
	if args.is_empty():
		_usage(L.t("cmd_tp_usage"))
		return
	var a: Array = args.duplicate()
	var sel := "@s"
	if not a.is_empty() and str(a[0]).begins_with("@"):
		sel = str(a[0])
		a.remove_at(0)
	# 玩家名（联机时）
	elif not a.is_empty() and str(a[0]) in Net.peer_names():
		sel = str(a[0])
		a.remove_at(0)

	var tg := _resolve(sel)
	if tg.is_empty():
		err(L.tf("cmd_tp_no_target", [sel]))
		return

	var lid := ""
	var coords: Array = []
	if not a.is_empty():
		# 第一个参数如果是层级，就吃掉它
		var maybe := _norm_level(str(a[0]))
		# 只有纯层级写法才当层级；"~" 或数字一律当坐标
		var is_level_token := str(a[0]).begins_with("L") or str(a[0]).to_upper() == "HUB" \
			or (str(a[0]).is_valid_int() and int(str(a[0])) >= 0 and int(str(a[0])) <= 9999 \
				and a.size() <= 1)
		if maybe != "" and is_level_token:
			lid = maybe
			a.remove_at(0)
	if not a.is_empty():
		coords = a

	if lid == "" and coords.is_empty():
		_usage(L.t("cmd_tp_usage"))
		return

	var base_pos: Vector3 = tg[0].global_position if not tg.is_empty() else Vector3.ZERO
	var dest := base_pos

	if lid != "":
		if lid != Game.level_id:
			# 换层：交给游戏层走正常的切层流程，切完再落坐标
			if not coords.is_empty():
				_pending_tp = {"targets": tg, "coords": coords, "level": lid}
			else:
				_pending_tp = {"targets": tg, "coords": [], "level": lid}
			ok(L.tf("cmd_level_ok", [lid + " " + Levels.title_of(lid)]))
			get_tree().call_group("game", "request_travel", lid, "command")
			return
		# 同层：只挪坐标
		if coords.is_empty():
			ok(L.tf("cmd_tp_here", [_sel_label(sel), lid]))
			return

	if coords.is_empty():
		ok(L.tf("cmd_tp_here", [_sel_label(sel), lid if lid != "" else Game.level_id]))
		return

	var v := _parse_coords(coords, base_pos)
	if v == null:
		_usage(L.t("cmd_tp_usage"))
		return
	for pl in tg:
		pl.global_position = v
	ok(L.tf("cmd_tp_ok", [_sel_label(sel), lid if lid != "" else Game.level_id, str(v.round())]))

var _pending_tp: Dictionary = {}

## 解析坐标，支持 ~ 相对值。返回 null 表示格式错
func _parse_coords(coords: Array, base: Vector3) -> Variant:
	if coords.size() != 3:
		return null
	var b := [base.x, base.y, base.z]
	var out: Array = []
	for i in range(3):
		var s := str(coords[i])
		if s.begins_with("~"):
			var rest := s.substr(1)
			var off := 0.0 if rest == "" else float(rest)
			out.append(float(b[i]) + off)
		else:
			if not s.is_valid_float():
				return null
			out.append(float(s))
	return Vector3(float(out[0]), float(out[1]), float(out[2]))

## 切层完成后由 main.gd 调用，把玩家落到指定坐标
func apply_pending_tp() -> void:
	if _pending_tp.is_empty():
		return
	var info := _pending_tp
	_pending_tp = {}
	var coords: Array = info.get("coords", [])
	if coords.is_empty():
		return
	var me = _me()
	if me == null:
		return
	var v = _parse_coords(coords, me.global_position)
	if v == null:
		return
	for pl in info.get("targets", []):
		if is_instance_valid(pl):
			pl.global_position = v
	ok(L.tf("cmd_tp_ok", [_sel_label("@s"), str(info.get("level", Game.level_id)), str((v as Vector3).round())]))

func _cmd_pos() -> void:
	var p = _me()
	if p == null:
		return
	var pos: Vector3 = p.global_position
	var yaw := rad_to_deg(p.rotation.y)
	warn(L.tf("cmd_pos", ["%.1f %.1f %.1f" % [pos.x, pos.y, pos.z], "%.0f" % yaw, Game.level_id]))

func _cmd_summon(args: Array) -> void:
	if not _need_host():
		return
	var kinds := _entity_kinds()
	if args.is_empty():
		_usage(L.tf("cmd_summon_usage", [", ".join(kinds)]))
		return
	var k := str(args[0])
	if not k in kinds:
		err(L.tf("cmd_summon_usage", [", ".join(kinds)]))
		return
	var p = _me()
	if p == null:
		return
	var fwd: Vector3 = -p.global_transform.basis.z
	var pos: Vector3 = p.global_position + fwd * 3.0
	get_tree().call_group("level", "summon_entity", k, pos)
	ok(L.tf("cmd_summon_ok", [k]))

func _give(id: String, n: int) -> void:
	var p = _me()
	if p:
		p.give(id, n)
		ok(L.tf("cmd_give_ok", [Items.display_name(id), n]))
