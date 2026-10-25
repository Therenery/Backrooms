extends Node
## 全局音频管理器（Autoload 名字 Audio）。
## 预加载 assets/audio 下全部 76 个 ogg 音效，对象池复用播放器，
## 支持 UI 2D 播放、世界 3D 定位衰减播放、贴身音效、脚步声地表判定及环境底噪 1.5 秒交叉淡化。

const POOL_3D_SIZE := 24
const POOL_2D_SIZE := 8
const AMB_FADE_DUR := 1.5

var _samples: Dictionary = {}
var _footsteps: Dictionary = {} # surface -> Array[AudioStream]
var _random_groups: Dictionary = {} # group_name -> Array[AudioStream]

var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_3d_idx := 0

var _pool_2d: Array[AudioStreamPlayer2D] = []
var _pool_2d_idx := 0

# 环境底噪双播放器交替淡化
var _amb_players: Array[AudioStreamPlayer] = []
var _amb_active_idx := 0
var _amb_fading := false
var _amb_fade_t := 0.0
var _amb_in_start_amp := 0.0
var _amb_in_target_amp := 0.0
var _amb_out_start_amp := 0.0
var _current_amb_key := ""

## 导出包里的音频清单（由 tools/gen_audio_manifest.gd 生成）。
## 导出后的 PCK 里 DirAccess 能进目录、但列不出 .ogg，正式包里 _samples 会是空的，
## 一个音效都放不出来。所以正式包必须走这份显式清单，不能再依赖运行时目录扫描。
const Manifest := preload("res://scripts/core/audio_manifest.gd")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not _load_from_manifest():
		_scan_and_load_samples("res://assets/audio")
	print("[Audio] 音频素材预加载完成，共 ", _samples.size(), " 个索引键")
	_init_pools()
	_init_ambience_players()

func _load_from_manifest() -> bool:
	for rel in Manifest.FILES:
		var key := str(rel)
		var stream := load("res://assets/audio/" + key + ".ogg") as AudioStream
		if stream == null:
			continue
		_register(key, stream)
	return not _samples.is_empty()

## 把一个音频流登记进索引，并按目录前缀分好组
func _register(rel: String, stream: AudioStream) -> void:
	var base := rel.get_file()
	# 环境底噪设 loop=true
	if rel.begins_with("amb/") and stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_samples[rel] = stream
	_samples[base] = stream
	_samples["res://assets/audio/" + rel + ".ogg"] = stream
	if rel.begins_with("footstep/"):
		var surf: String = base.split("_")[0]
		if not _footsteps.has(surf):
			_footsteps[surf] = []
		_footsteps[surf].append(stream)
	elif rel.begins_with("door/"):
		_add_group("door/" + base.split("_")[0], stream)
	elif rel.begins_with("entity/") or rel.begins_with("glitch/") or rel.begins_with("world/") or rel.begins_with("amb/"):
		_add_group(base.split("_")[0], stream)

func _add_group(grp: String, stream: AudioStream) -> void:
	if not _random_groups.has(grp):
		_random_groups[grp] = []
	_random_groups[grp].append(stream)

## 编辑器里的兜底：没有清单时直接扫目录
func _scan_and_load_samples(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		push_warning("[Audio] 无法打开音频目录: " + dir_path)
		return
	d.list_dir_begin()
	var file_name := d.get_next()
	while file_name != "":
		if d.current_is_dir():
			if not file_name.begins_with("."):
				_scan_and_load_samples(dir_path.path_join(file_name))
		elif file_name.ends_with(".ogg"):
			var full_path := dir_path.path_join(file_name)
			var stream := load(full_path) as AudioStream
			if stream != null:
				_register(full_path.trim_prefix("res://assets/audio/").trim_suffix(".ogg"), stream)
		file_name = d.get_next()
	d.list_dir_end()

## 初始化 24 个 3D 播放器 + 8 个 2D 播放器
func _init_pools() -> void:
	for i in range(POOL_3D_SIZE):
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "Pool3D_" + str(i)
		p3.bus = &"SFX"
		p3.unit_size = 8.0
		p3.max_distance = 60.0
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p3)
		_pool_3d.append(p3)
	
	for i in range(POOL_2D_SIZE):
		var p2 := AudioStreamPlayer2D.new()
		p2.name = "Pool2D_" + str(i)
		p2.bus = &"UI"
		p2.panning_strength = 0.0
		p2.max_distance = 1000000.0
		add_child(p2)
		_pool_2d.append(p2)

## 初始化环境音交替播放器
func _init_ambience_players() -> void:
	for i in range(2):
		var ap := AudioStreamPlayer.new()
		ap.name = "AmbPlayer_" + str(i)
		ap.bus = &"Ambience"
		ap.volume_db = -80.0
		add_child(ap)
		_amb_players.append(ap)

## 获取音效资源
func get_sample(sname: String) -> AudioStream:
	var clean := sname.trim_prefix("res://assets/audio/").trim_suffix(".ogg")
	if _samples.has(clean):
		return _samples[clean]
	if _samples.has(sname):
		return _samples[sname]
	# 检查随机组
	if _random_groups.has(clean):
		var arr: Array = _random_groups[clean]
		if not arr.is_empty():
			return arr[randi() % arr.size()]
	return null

## ------------------------------------------------------------------ 对外接口

## 走 UI 总线，2D 播放
func play_ui(name: String, pitch := 1.0) -> AudioStreamPlayer2D:
	var s := get_sample(name)
	if s == null:
		return null
	var p := _alloc_2d()
	p.bus = &"UI"
	p.stream = s
	p.volume_db = 0.0
	p.pitch_scale = pitch
	p.play()
	return p

## 走 SFX，3D 定位
func play_world(name: String, pos: Vector3, vol_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	var s := get_sample(name)
	if s == null:
		return null
	var p := _alloc_3d()
	p.bus = &"SFX"
	p.global_position = pos
	p.unit_size = 8.0
	p.max_distance = 60.0
	p.stream = s
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()
	return p

## 贴身音（脚步、喝水、拾取），走 SFX
func play_at_player(name: String, vol_db := 0.0, pitch := 1.0) -> AudioStreamPlayer2D:
	var s := get_sample(name)
	if s == null:
		return null
	var p := _alloc_2d()
	p.bus = &"SFX"
	p.stream = s
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()
	return p

## 按地面材质挑 footstep/<surface>_N，随机变调 ±8%
func footstep(surface: String) -> void:
	var key := surface.to_lower().strip_edges()
	var arr: Array = _footsteps.get(key, [])
	if arr.is_empty():
		arr = _footsteps.get("concrete", [])
	if arr.is_empty():
		return
	var stream: AudioStream = arr[randi() % arr.size()]
	var pitch := randf_range(0.92, 1.08)
	var p := _alloc_2d()
	p.bus = &"SFX"
	p.stream = stream
	p.volume_db = 0.0
	p.pitch_scale = pitch
	p.play()

## ------------------------------------------------------------------ 身体声音

## 心跳：hp 低时由 player 驱动。key 约定 heart/beat_1、heart/beat_2，
## 素材由另一个 agent 按清单补；现在没素材就静默返回，不报错。
## 血量越低：音量越大、音调越沉（0.78 倍速时像闷鼓）。
func heartbeat(hp: float) -> void:
	var s := get_sample("heart/beat_1" if randf() < 0.6 else "heart/beat_2")
	if s == null:
		return
	var t := clampf(hp / 35.0, 0.0, 1.0)   # 1=刚过警戒线，0=快死了
	var p := _alloc_2d()
	p.bus = &"SFX"
	p.stream = s
	p.volume_db = lerpf(-2.0, -8.0, t)
	p.pitch_scale = lerpf(0.78, 1.0, t)
	p.play()

## 喘息：体力见底时由 player 驱动。key 约定 breath/in_1、breath/out_1。
func breath(stamina: float) -> void:
	var s := get_sample("breath/in_1" if randf() < 0.5 else "breath/out_1")
	if s == null:
		return
	var t := clampf(stamina / 15.0, 0.0, 1.0)
	var p := _alloc_2d()
	p.bus = &"SFX"
	p.stream = s
	p.volume_db = lerpf(-3.0, -9.0, t)
	p.pitch_scale = lerpf(0.85, 1.05, t)
	p.play()

## 兼容旧调用。level_indoor 等生成模块用 has_method("play_sfx") 探测后调用，
## 这个方法以前根本不存在，调用被静默吞掉。有坐标走 3D 定位，没有就贴身放。
func play_sfx(sname: String, pos = null, vol_db := 0.0) -> void:
	if pos != null and pos is Vector3:
		play_world(sname, pos, vol_db)
	else:
		play_at_player(sname, vol_db)

## 按层级切环境底噪，带 1.5 秒交叉淡入淡出
func ambience(def: Dictionary) -> void:
	var amb_type: String = str(def.get("amb", "hum")).to_lower().strip_edges()
	var target_db: float = float(def.get("amb_vol", -12.0))
	var level_id: String = str(def.get("id", "L0"))
	
	var stream: AudioStream = null
	var new_key: String = level_id + ":" + amb_type + ":" + str(target_db)
	if amb_type == "none" or amb_type == "":
		stream = null
		new_key = "none"
	elif amb_type == "hum":
		stream = _pick_amb_stream("hum", level_id)
	elif amb_type == "drone":
		stream = _pick_amb_stream("drone", level_id)
	elif amb_type == "low":
		stream = _pick_amb_stream("low", level_id)
	elif "hum" in amb_type and "drone" in amb_type:
		var s_hum := _pick_amb_stream("hum", level_id)
		var s_drone := _pick_amb_stream("drone", level_id)
		var sync_s := AudioStreamSynchronized.new()
		sync_s.stream_count = 2
		sync_s.set_sync_stream(0, s_hum)
		sync_s.set_sync_stream(1, s_drone)
		stream = sync_s
	else:
		stream = _pick_amb_stream("hum", level_id)
	
	if new_key == _current_amb_key and not _amb_fading:
		return
	_current_amb_key = new_key
	
	var next_idx := 1 - _amb_active_idx
	var next_p := _amb_players[next_idx]
	var cur_p := _amb_players[_amb_active_idx]
	
	_amb_out_start_amp = db_to_linear(cur_p.volume_db) if cur_p.playing else 0.0
	_amb_in_target_amp = db_to_linear(target_db) if stream != null else 0.0
	_amb_in_start_amp = 0.0
	
	if stream != null:
		next_p.stream = stream
		next_p.volume_db = -80.0
		next_p.play()
	else:
		next_p.stop()
	
	_amb_active_idx = next_idx
	_amb_fading = true
	_amb_fade_t = 0.0

func _pick_amb_stream(prefix: String, level_id: String) -> AudioStream:
	var arr: Array = _random_groups.get(prefix, [])
	if arr.is_empty():
		return null
	var idx: int = abs(level_id.hash()) % arr.size()
	return arr[idx]

func _process(delta: float) -> void:
	if not _amb_fading:
		return
	_amb_fade_t += delta
	var t := clampf(_amb_fade_t / AMB_FADE_DUR, 0.0, 1.0)
	
	# 淡出上一个播放器
	var out_p := _amb_players[1 - _amb_active_idx]
	if out_p.playing:
		var out_amp := lerpf(_amb_out_start_amp, 0.0, t)
		if out_amp <= 0.0001 or t >= 1.0:
			out_p.volume_db = -80.0
			out_p.stop()
		else:
			out_p.volume_db = linear_to_db(out_amp)
	
	# 淡入当前播放器
	var in_p := _amb_players[_amb_active_idx]
	if in_p.playing:
		var in_amp := lerpf(_amb_in_start_amp, _amb_in_target_amp, t)
		if in_amp <= 0.0001:
			in_p.volume_db = -80.0
		else:
			in_p.volume_db = linear_to_db(in_amp)
	
	if t >= 1.0:
		_amb_fading = false

## ------------------------------------------------------------------ 总线音量

func set_bus_db(bus: String, db: float) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, db)

func get_bus_db(bus: String) -> float:
	var idx := AudioServer.get_bus_index(bus)
	if idx >= 0:
		return AudioServer.get_bus_volume_db(idx)
	return 0.0

## ------------------------------------------------------------------ UI 统一挂载

## 给单个按钮挂上悬停与点击音效。
## 键盘/手柄导航也要有声：focus_entered 在方向键移动焦点时触发，
## 只连 mouse_entered 的话，纯键盘玩家全程静音。
func hook_button(btn: BaseButton) -> void:
	if btn == null or btn.has_meta("audio_hooked"):
		return
	btn.set_meta("audio_hooked", true)
	btn.mouse_entered.connect(func():
		if not btn.disabled:
			play_ui("hover")
	)
	btn.focus_entered.connect(func():
		if not btn.disabled:
			play_ui("hover")
	)
	btn.pressed.connect(func():
		var sfx := str(btn.get_meta("sfx_click", "click"))
		play_ui(sfx)
	)

## 递归为指定节点树下的所有按钮挂载音效，并监听动态增加的子按钮
func hook_buttons(root: Node) -> void:
	if root == null:
		return
	if root is BaseButton:
		hook_button(root as BaseButton)
	for child in root.get_children():
		hook_buttons(child)
	if not root.child_entered_tree.is_connected(_on_child_entered):
		root.child_entered_tree.connect(_on_child_entered)

func _on_child_entered(node: Node) -> void:
	hook_buttons(node)

## ------------------------------------------------------------------ 内部池分配

func _alloc_3d() -> AudioStreamPlayer3D:
	for p in _pool_3d:
		if not p.playing:
			return p
	_pool_3d_idx = (_pool_3d_idx + 1) % _pool_3d.size()
	return _pool_3d[_pool_3d_idx]

func _alloc_2d() -> AudioStreamPlayer2D:
	for p in _pool_2d:
		if not p.playing:
			return p
	_pool_2d_idx = (_pool_2d_idx + 1) % _pool_2d.size()
	return _pool_2d[_pool_2d_idx]
