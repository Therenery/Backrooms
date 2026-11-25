extends Node
## 设置：语言、亮度(伽马)、灵敏度、FOV、音量、阴影、键位绑定。
## 存到 user://settings.cfg。键位在代码里重建 InputMap。

signal changed(key)

const CFG_PATH := "user://settings.cfg"

var language := "zh"
var gamma := 0.93       # 0.6 - 1.7，映射到 Environment.adjustment_brightness
## 默认 0.93：比中位稍暗，黄墙不会发白、暗部细节反而更清楚，实测观感最好。
var sensitivity := 1.0    # 0.2 - 3.0
var fov := 75.0
var volume := 0.8
var volume_music := 0.8
var volume_sfx := 0.8
var volume_ambience := 0.8
var volume_ui := 0.8
var shadows := true
## 画质档位：0=低 1=中 2=高 3=极高。默认值 2（高），和改造前的画面一致。
## 只调渲染开销与后处理强度，不改存档格式/联机协议。
## 每档同时作用于两处：
##   · Settings.apply_render_quality() —— 分辨率缩放 / MSAA / 阴影过滤（引擎级）
##   · look_env.gd make_env() —— SSAO/SSIL/SSR/体积雾/Glow/色调映射（每层级）
##   · post_fx.gdshader —— 色差 / 颗粒倍率（全屏后处理）
var quality := 2
var post_fx := true      # 胶片颗粒 + 暗角；关掉画面更"干净"，帧率基本不变
## 走路摇晃：相机随步伐上下起伏、左右轻摆。默认开，容易晕的人可以关掉。
## 关掉后相机回到固定高度，手持物也不再跟着步伐晃。
var view_bob := true
## 瞄准目标时的线框。默认开：没有它，玩家分不清准星到底对着哪件东西。
var item_highlight := true
## 瞄准物品时在它上方浮出的名字。默认关：地上撒着上百件零碎，
## 全挂名字会把走廊变成一张清单，准星旁的交互提示已经够看。
var item_names := false
var tutorial := true     # 新手引导；关掉就不再弹（也会把"已看过"标记写上）
## 开局背包（类比 Minecraft 的"奖励箱"）：新世界第一次进人时，身上背一个双肩包，
## 里面按类别装好常见的前厅随身物品。只在**新世界**生效，读档不会重复发放。
var starter_kit := false
var subtitles := false   # 可选音频字幕（无障碍）；默认关，关闭时不建任何字幕节点
## 显示坐标：只在探测器（观察者）模式下生效，普通游玩不显示
var show_coords := false
## 界面配色主题：win95 / slate / amber / green。改完要重启才生效，
## 控件颜色是逐节点 override 的，运行中换色得整棵 UI 重建。
var ui_theme := "win95"
## 启动后自动全屏。默认开：后室是沉浸向的，窗口边框很出戏。
var fullscreen := true
var player_name := ""
var last_port := 25565

# 可绑定动作 -> 默认绑定值数组（物理键码或 MOUSE_BUTTON_*）
const ACTIONS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"jump": [KEY_SPACE],
	"crouch": [KEY_CTRL],
	"interact": [MOUSE_BUTTON_RIGHT],
	# F 让给切手；使用物品已经绑在鼠标左键上（player._input 里直接监听），
	# 这里留空是为了不和老配置里的 F 抢同一个键。
	"use_item": [],
	"swap_hand": [KEY_F],
	"throw_item": [KEY_G],
	"inventory": [KEY_E],
	"chat": [KEY_T],
	"flashlight": [KEY_Z],
	"drop": [KEY_Q],
	"mark_symbol": [KEY_R],
	"fly": [KEY_V],
	"plist": [KEY_P],
}

var binds := {}  # action -> PackedInt32Array(keycodes)
## 键位方案版本。v2 起：互动默认右键、背包固定 E；v4 清掉 use_item 上的 F。
## 老配置只在版本落后时迁移一次，玩家之后自己改的键不会被反复覆盖。
const BINDS_VERSION := 4
var binds_version := BINDS_VERSION
var _cfg_loaded := false  # 配置文件是否存在且读取成功（区分"故意空绑定"与"配置损坏"）

func _ready() -> void:
	load_cfg()
	apply_input_map()
	apply_audio_buses()
	apply_render_quality()
	# 启动自检：只有"没有配置文件/读取失败"时才整体回退默认键位。
	# 单个动作为空是玩家的合法选择（把键挪去别的动作后原动作不剩键），
	# 这里不能擅自回填，否则 set_bind 的"一键一动作"重启后会被打回原形。
	if not _cfg_loaded:
		print("[Settings] 没有可用的 settings.cfg，键位全部用默认值")
	elif binds.is_empty():
		print("[Settings] settings.cfg 损坏（binds 全空），使用默认键位")
		for a in ACTIONS.keys():
			binds[a] = PackedInt32Array(ACTIONS[a])
	if player_name == "":
		player_name = ("流浪者" if language == "zh" else "Wanderer") + str(randi() % 1000)

func load_cfg() -> void:
	_cfg_loaded = false
	var c := ConfigFile.new()
	if c.load(CFG_PATH) != OK:
		for a in ACTIONS.keys():
			binds[a] = PackedInt32Array(ACTIONS[a])
		binds_version = BINDS_VERSION
		return
	_cfg_loaded = true
	language = c.get_value("general", "language", "zh")
	gamma = c.get_value("general", "gamma", 0.93)
	sensitivity = c.get_value("general", "sensitivity", 1.0)
	fov = c.get_value("general", "fov", 75.0)
	volume = c.get_value("general", "volume", 0.8)
	volume_music = c.get_value("general", "volume_music", 0.8)
	volume_sfx = c.get_value("general", "volume_sfx", 0.8)
	volume_ambience = c.get_value("general", "volume_ambience", 0.8)
	volume_ui = c.get_value("general", "volume_ui", 0.8)
	shadows = c.get_value("general", "shadows", true)
	quality = clampi(int(c.get_value("general", "quality", 2)), 0, 3)
	post_fx = c.get_value("general", "post_fx", true)
	view_bob = c.get_value("general", "view_bob", true)
	item_highlight = c.get_value("general", "item_highlight", true)
	item_names = c.get_value("general", "item_names", false)
	tutorial = c.get_value("general", "tutorial", true)
	starter_kit = c.get_value("general", "starter_kit", false)
	subtitles = c.get_value("general", "subtitles", false)
	show_coords = c.get_value("general", "show_coords", false)
	ui_theme = str(c.get_value("general", "ui_theme", "win95"))
	fullscreen = c.get_value("general", "fullscreen", true)
	player_name = c.get_value("general", "player_name", "")
	last_port = c.get_value("general", "last_port", 25565)
	binds_version = int(c.get_value("general", "binds_version", 0))
	binds.clear()
	for a in ACTIONS.keys():
		# 键存在但为空 = 玩家故意把键全挪走了，保留空；
		# 键不存在 = 老存档/新动作，补默认值
		if not c.has_section_key("binds", a):
			binds[a] = PackedInt32Array(ACTIONS[a])
			continue
		var v = c.get_value("binds", a, ACTIONS[a])
		var arr := PackedInt32Array()
		if v != null:
			for k in v:
				arr.append(int(k))
		binds[a] = arr
	# 先把存档里的无效键码洗掉，再做方案迁移：迁移逻辑按"数组里有什么键"
	# 判断，混进无效码会让判断落空。
	_sanitize_binds()
	# 键位方案 v4：互动固定右键、背包固定 E。
	# 旧版互动默认就是 E，配置里还留着 E 的视为旧方案，一并换成新默认；
	# 只在版本落后时做一次，玩家之后自己改的键不会被反复覆盖。
	# 注意：判断条件是"数组里还有 E"，不是版本号等于某个值——v3 时代码
	# 已经发过一版但用户配置可能停在 3，只比版本号会漏掉这批人。
	if binds_version < BINDS_VERSION:
		var inter_arr: PackedInt32Array = binds.get("interact", PackedInt32Array())
		if inter_arr.has(KEY_E):
			binds["interact"] = PackedInt32Array([MOUSE_BUTTON_RIGHT])
		var inv_arr: PackedInt32Array = binds.get("inventory", PackedInt32Array())
		if inv_arr.is_empty() or (inv_arr.size() == 1 and inv_arr[0] == KEY_TAB) \
				or (inv_arr.size() == 2 and inv_arr[0] == KEY_E and inv_arr[1] == KEY_TAB):
			binds["inventory"] = PackedInt32Array([KEY_E])
		# 使用物品由鼠标左键直接监听，不占可绑定键。老配置里 use_item 上的
		# F 和切手撞键，清掉；玩家自己绑到别的键就不动。
		var use_arr: PackedInt32Array = binds.get("use_item", PackedInt32Array())
		if use_arr.size() == 1 and use_arr[0] == KEY_F:
			binds["use_item"] = PackedInt32Array()
		binds_version = BINDS_VERSION
	L.set_language(language)
	apply_window()

## 应用窗口模式。探针/无头运行不碰窗口，否则截图尺寸会被全屏打乱。
func apply_window() -> void:
	var args := OS.get_cmdline_args()
	if "--script" in args or "--headless" in args:
		return
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)

## 清洗存档里的键位。旧版本/异常写入会留下 OS 里根本不存在的键码，
## 这种码永远按不出来，提示行还会显示成空的 "[]"。无效码一律丢掉；
## 整条只剩无效码就回退默认键。空数组是玩家主动解绑，保留不动。
func _sanitize_binds() -> void:
	for a in binds.keys():
		var arr: PackedInt32Array = binds[a]
		if arr.is_empty():
			continue
		var keep := PackedInt32Array()
		var dropped := false
		for kc in arr:
			# 1~9 是鼠标按钮，合法；32 以上是可打印字符与特殊键。
			# 中间 10~31 是控制字符——OS.get_keycode_string 对它们返回的
			# 是一枚看不见的控制符而不是空串，只判 != "" 会把垃圾码当有效键。
			var is_mouse := kc >= MOUSE_BUTTON_LEFT and kc <= MOUSE_BUTTON_XBUTTON2
			if is_mouse or kc >= 32:
				keep.append(kc)
			else:
				dropped = true
		if keep.is_empty() and dropped and ACTIONS.has(a):
			keep = PackedInt32Array(ACTIONS[a])
		binds[a] = keep

func save_cfg() -> void:
	var c := ConfigFile.new()
	c.set_value("general", "language", language)
	c.set_value("general", "gamma", gamma)
	c.set_value("general", "sensitivity", sensitivity)
	c.set_value("general", "fov", fov)
	c.set_value("general", "volume", volume)
	c.set_value("general", "volume_music", volume_music)
	c.set_value("general", "volume_sfx", volume_sfx)
	c.set_value("general", "volume_ambience", volume_ambience)
	c.set_value("general", "volume_ui", volume_ui)
	c.set_value("general", "shadows", shadows)
	c.set_value("general", "quality", quality)
	c.set_value("general", "post_fx", post_fx)
	c.set_value("general", "view_bob", view_bob)
	c.set_value("general", "item_highlight", item_highlight)
	c.set_value("general", "item_names", item_names)
	c.set_value("general", "tutorial", tutorial)
	c.set_value("general", "starter_kit", starter_kit)
	c.set_value("general", "subtitles", subtitles)
	c.set_value("general", "show_coords", show_coords)
	c.set_value("general", "ui_theme", ui_theme)
	c.set_value("general", "fullscreen", fullscreen)
	c.set_value("general", "player_name", player_name)
	c.set_value("general", "last_port", last_port)
	c.set_value("general", "binds_version", binds_version)
	for a in binds.keys():
		c.set_value("binds", a, Array(binds[a]))
	c.save(CFG_PATH)

func reset_binds() -> void:
	binds.clear()
	for a in ACTIONS.keys():
		binds[a] = PackedInt32Array(ACTIONS[a])
	binds_version = BINDS_VERSION
	apply_input_map()
	apply_audio_buses()
	changed.emit("binds")

func set_bind(action: String, keycode: int) -> void:
	# 一个键同时只绑一个动作：先从别的动作上移除
	for a in binds.keys():
		var arr: PackedInt32Array = binds[a]
		var idx := arr.find(keycode)
		while idx != -1:
			arr.remove_at(idx)
			idx = arr.find(keycode)
		binds[a] = arr
	var arr2: PackedInt32Array = binds.get(action, PackedInt32Array())
	arr2.append(keycode)
	binds[action] = arr2
	apply_input_map()
	apply_audio_buses()
	save_cfg()
	changed.emit("binds")

func apply_input_map() -> void:
	# 兜底：如果 binds 是空的（配置损坏 / 加载顺序问题），先用默认值填上，
	# 否则会把 InputMap 清空，游戏里所有按键都会失效。
	# 注意：只兜"binds 整体为空"（配置损坏）；单个动作为空是玩家的合法选择
	# （键被挪去别的动作），回填会让"一键一动作"重启后失效。
	if binds.is_empty():
		print("[Settings] binds 为空，使用默认键位")
		for a in ACTIONS.keys():
			binds[a] = PackedInt32Array(ACTIONS[a])
	for a in binds.keys():
		if InputMap.has_action(a):
			InputMap.erase_action(a)
		InputMap.add_action(a)
		for kc in binds[a]:
			# 1..9 是鼠标按钮（MOUSE_BUTTON_*），其余按物理键码处理。
			if kc >= MOUSE_BUTTON_LEFT and kc <= MOUSE_BUTTON_XBUTTON2:
				var mev := InputEventMouseButton.new()
				mev.button_index = kc
				InputMap.action_add_event(a, mev)
			else:
				var ev := InputEventKey.new()
				ev.physical_keycode = kc
				InputMap.action_add_event(a, ev)

func bind_text(action: String) -> String:
	var arr: PackedInt32Array = binds.get(action, PackedInt32Array())
	if arr.is_empty():
		return "-"
	var parts := PackedStringArray()
	for kc in arr:
		parts.append(_bind_name(kc))
	return " / ".join(parts)

## 单个绑定值的显示名。1..9 是鼠标按钮，其余是物理键码。
func _bind_name(kc: int) -> String:
	if kc < MOUSE_BUTTON_LEFT or kc > MOUSE_BUTTON_XBUTTON2:
		return OS.get_keycode_string(kc)
	var zh := L.current == "zh"
	match kc:
		MOUSE_BUTTON_LEFT: return "左键" if zh else "LMB"
		MOUSE_BUTTON_RIGHT: return "右键" if zh else "RMB"
		MOUSE_BUTTON_MIDDLE: return "中键" if zh else "MMB"
		MOUSE_BUTTON_WHEEL_UP: return "滚轮上" if zh else "Wheel Up"
		MOUSE_BUTTON_WHEEL_DOWN: return "滚轮下" if zh else "Wheel Down"
		MOUSE_BUTTON_WHEEL_LEFT: return "滚轮左" if zh else "Wheel Left"
		MOUSE_BUTTON_WHEEL_RIGHT: return "滚轮右" if zh else "Wheel Right"
		_: return ("侧键" if zh else "MB") + str(kc)

## 动作的主键（第一个绑定）。动作被玩家解绑光了就回退到 fallback，
## 调用方拿到的值保证可用，不会踩空数组。
func primary_bind(action: String, fallback: int) -> int:
	var arr: PackedInt32Array = binds.get(action, PackedInt32Array())
	if arr.is_empty():
		return fallback
	return arr[0]

func set_val(key: String, v) -> void:
	set(key, v)
	if key.begins_with("volume"):
		apply_audio_buses()
	elif key == "quality":
		apply_render_quality()
	save_cfg()
	changed.emit(key)

## 把画质档位落到引擎级的渲染参数。
## 这些是全局 ProjectSettings，运行时改会立刻影响后续新建的视口/环境；
## 3D 分辨率缩放走 RenderingServer 的 scaling_3d，不必重启。
## 只动 anti_aliasing / positional_shadow / scaling_3d 三组，绝不碰存档与联机。
func apply_render_quality() -> void:
	var q := clampi(quality, 0, 3)
	# 分辨率缩放：低档 0.75、中档 0.9，高/极高满分辨率。
	# 缩放档用 FSR1 放大，低分辨率下比双线性清晰得多。
	var scales: Array = [0.75, 0.90, 1.0, 1.0]
	var scale: float = float(scales[q])
	ProjectSettings.set_setting("rendering/scaling_3d/scale", scale)
	ProjectSettings.set_setting("rendering/scaling_3d/mode", 1 if scale < 1.0 else 0)
	# MSAA：低/中关掉（靠 FSR + FXAA），高 4×，极高 8×。
	var msaas: Array = [0, 0, 2, 3]
	var msaa: int = int(msaas[q])
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/msaa_3d", msaa)
	# 阴影过滤质量：低档关软阴影，极高档用最高过滤。
	var shadow_qs: Array = [0, 1, 2, 3]
	var shadow_q: int = int(shadow_qs[q])
	ProjectSettings.set_setting("rendering/lights_and_shadows/positional_shadow/soft_shadow_filter_quality", shadow_q)

func apply_audio_buses() -> void:
	if get_node_or_null("/root/Audio") != null:
		Audio.set_bus_db("Master", linear_to_db(maxf(volume, 0.0001)))
		Audio.set_bus_db("Music", linear_to_db(maxf(volume_music, 0.0001)))
		Audio.set_bus_db("SFX", linear_to_db(maxf(volume_sfx, 0.0001)))
		Audio.set_bus_db("Ambience", linear_to_db(maxf(volume_ambience, 0.0001)))
		Audio.set_bus_db("UI", linear_to_db(maxf(volume_ui, 0.0001)))

func gamma_to_brightness() -> float:
	# gamma 0.6..1.7 -> brightness 0.75..1.5 左右
	return lerp(0.72, 1.55, inverse_lerp(0.6, 1.7, gamma))
