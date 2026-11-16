extends Node
## 设置：语言、亮度(伽马)、灵敏度、FOV、音量、阴影、键位绑定。
## 存到 user://settings.cfg。键位在代码里重建 InputMap。

signal changed(key)

const CFG_PATH := "user://settings.cfg"

var language := "zh"
var gamma := 1.0          # 0.6 - 1.7，映射到 Environment.adjustment_brightness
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
var tutorial := true     # 新手引导；关掉就不再弹（也会把"已看过"标记写上）
var subtitles := false   # 可选音频字幕（无障碍）；默认关，关闭时不建任何字幕节点
var player_name := ""
var last_port := 25565

# 可绑定动作 -> 默认物理键码数组
const ACTIONS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"jump": [KEY_SPACE],
	"crouch": [KEY_CTRL],
	"interact": [KEY_E],
	"use_item": [KEY_F],
	"throw_item": [KEY_G],
	"inventory": [KEY_TAB],
	"chat": [KEY_T],
	"flashlight": [KEY_Z],
	"drop": [KEY_Q],
	"mark_symbol": [KEY_R],
	"fly": [KEY_V],
	"plist": [KEY_P],
}

var binds := {}  # action -> PackedInt32Array(keycodes)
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
		return
	_cfg_loaded = true
	language = c.get_value("general", "language", "zh")
	gamma = c.get_value("general", "gamma", 1.0)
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
	tutorial = c.get_value("general", "tutorial", true)
	subtitles = c.get_value("general", "subtitles", false)
	player_name = c.get_value("general", "player_name", "")
	last_port = c.get_value("general", "last_port", 25565)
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
	L.set_language(language)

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
	c.set_value("general", "tutorial", tutorial)
	c.set_value("general", "subtitles", subtitles)
	c.set_value("general", "player_name", player_name)
	c.set_value("general", "last_port", last_port)
	for a in binds.keys():
		c.set_value("binds", a, Array(binds[a]))
	c.save(CFG_PATH)

func reset_binds() -> void:
	binds.clear()
	for a in ACTIONS.keys():
		binds[a] = PackedInt32Array(ACTIONS[a])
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
			var ev := InputEventKey.new()
			ev.physical_keycode = kc
			InputMap.action_add_event(a, ev)

func bind_text(action: String) -> String:
	var arr: PackedInt32Array = binds.get(action, PackedInt32Array())
	if arr.is_empty():
		return "-"
	var parts := PackedStringArray()
	for kc in arr:
		parts.append(OS.get_keycode_string(kc))
	return " / ".join(parts)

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
