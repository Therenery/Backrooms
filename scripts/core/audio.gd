extends Node
## 全局音频管理器（Autoload 名字 Audio）。
## 预加载 assets/audio 下全部 76 个 ogg 音效，对象池复用播放器，
## 支持 UI 2D 播放、世界 3D 定位衰减播放、贴身音效、脚步声地表判定及环境底噪 1.5 秒交叉淡化。

const POOL_3D_SIZE := 24
const POOL_2D_SIZE := 8
const AMB_FADE_DUR := 1.5

var _samples: Dictionary = {}     # 已加载的流（懒加载缓存）
var _paths: Dictionary = {}       # 别名键 -> 相对路径
var _group_paths: Dictionary = {} # 随机组名 -> Array[相对路径]
var _footsteps_paths: Dictionary = {} # 地表 -> Array[相对路径]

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

# Level 6：SFX 总线上的短混响。只在 L6 活跃，离开时移除。
var _l6_reverb: AudioEffectReverb = null

# L7：入水时给 SFX/Ambience 各挂一个低通，模拟水体把高频吃掉。
var _uw_filters: Dictionary = {}

## 导出包里的音频清单（由 tools/gen_audio_manifest.gd 生成）。
## 导出后的 PCK 里 DirAccess 能进目录、但列不出 .ogg，正式包里 _samples 会是空的，
## 一个音效都放不出来。所以正式包必须走这份显式清单，不能再依赖运行时目录扫描。
const Manifest := preload("res://scripts/core/audio_manifest.gd")

## 冷启动优化：启动时只建索引（键 -> 相对路径、分组、脚步地表表），不加载流。
## 每条 ogg 在第一次真正被播放时才 load（~几十 ms 一次，且只发生一次）。
## UI 必需的 hover/click 在启动后下一帧异步补载，避免第一次点击卡顿。
var _pending_preload: Array = ["hover", "click"]

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_index()
	_init_pools()
	_init_ambience_players()
	_init_music_players()
	_preload_ui_keys.call_deferred()

## 启动后下一帧异步补载 UI 必需音效
func _preload_ui_keys() -> void:
	for k in _pending_preload:
		get_sample(k)
	_pending_preload = []

## 只建索引不加载：读清单里的文件名，把别名键、分组、脚步表都挂好
func _build_index() -> void:
	var rels: Array = []
	if not Manifest.FILES.is_empty():
		rels = Manifest.FILES
	else:
		rels = _scan_rel_names("res://assets/audio")
	for rel in rels:
		rel = str(rel)
		var base: String = rel.get_file()
		_paths[rel] = rel
		_paths[base] = rel
		_paths["res://assets/audio/" + rel + ".ogg"] = rel
		if rel.begins_with("footstep/"):
			var surf: String = base.split("_")[0]
			if not _footsteps_paths.has(surf):
				_footsteps_paths[surf] = []
			_footsteps_paths[surf].append(rel)
		elif rel.begins_with("door/"):
			_add_group_path("door/" + base.split("_")[0], rel)
		elif rel.begins_with("entity/") or rel.begins_with("glitch/") or rel.begins_with("world/") or rel.begins_with("amb/"):
			_add_group_path(base.split("_")[0], rel)

## 编辑器里的兜底：没有清单时扫目录拿相对路径（不加载）
func _scan_rel_names(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		push_warning("[Audio] 无法打开音频目录: " + dir_path)
		return out
	d.list_dir_begin()
	var file_name := d.get_next()
	while file_name != "":
		if d.current_is_dir():
			if not file_name.begins_with("."):
				out.append_array(_scan_rel_names(dir_path.path_join(file_name)))
		elif file_name.ends_with(".ogg"):
			out.append(dir_path.trim_prefix("res://assets/audio/").path_join(file_name).trim_suffix(".ogg"))
		file_name = d.get_next()
	d.list_dir_end()
	return out

func _add_group_path(grp: String, rel: String) -> void:
	if not _group_paths.has(grp):
		_group_paths[grp] = []
	_group_paths[grp].append(rel)

## 把一个已加载的音频流登记进缓存（懒加载落点）
func _register(rel: String, stream: AudioStream) -> void:
	var base := rel.get_file()
	# 环境底噪设 loop=true
	if rel.begins_with("amb/") and stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_samples[rel] = stream
	_samples[base] = stream
	_samples["res://assets/audio/" + rel + ".ogg"] = stream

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

## 获取音效资源（懒加载：第一次取才 load，之后走缓存）
func get_sample(sname: String) -> AudioStream:
	var clean := sname.trim_prefix("res://assets/audio/").trim_suffix(".ogg")
	if _samples.has(clean):
		return _samples[clean]
	if _samples.has(sname):
		return _samples[sname]
	# 未加载：按索引路径现载
	var rel := ""
	if _paths.has(clean):
		rel = str(_paths[clean])
	elif _paths.has(sname):
		rel = str(_paths[sname])
	if rel != "":
		var stream := load("res://assets/audio/" + rel + ".ogg") as AudioStream
		if stream != null:
			_register(rel, stream)
			return stream
	# 随机组：按组名取一条，现载并缓存
	if _group_paths.has(clean):
		var arr: Array = _group_paths[clean]
		if not arr.is_empty():
			return get_sample(str(arr[randi() % arr.size()]))
	return null

## 取一条循环素材。用于 L6 的海浪导路与贴墙摩擦这类持续音。
## 同一路径的流对象是共享缓存，所以 loop 标记只影响这条素材本身。
func get_loop_sample(sname: String) -> AudioStream:
	var s := get_sample(sname)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	return s

## L6 的窄混凝土走廊混响：短预延迟、短尾巴、湿声压低。
## Wiki 说这一层像 soundproof room；这里刻意只给一步之内的反射，
## 让脚步有"贴着墙"的回响，又不至于变成大教堂。
func set_l6_room(on: bool) -> void:
	var idx := AudioServer.get_bus_index("SFX")
	if idx < 0:
		return
	if on:
		if _l6_reverb != null:
			return
		_l6_reverb = AudioEffectReverb.new()
		_l6_reverb.room_size = 0.24
		_l6_reverb.damping = 0.62
		_l6_reverb.spread = 0.55
		_l6_reverb.dry = 1.0
		_l6_reverb.wet = 0.26
		_l6_reverb.predelay_msec = 18.0
		_l6_reverb.hipass = 0.12
		AudioServer.add_bus_effect(idx, _l6_reverb)
		return
	if _l6_reverb == null:
		return
	var count := AudioServer.get_bus_effect_count(idx)
	for i in range(count):
		if AudioServer.get_bus_effect(idx, i) == _l6_reverb:
			AudioServer.remove_bus_effect(idx, i)
			break
	_l6_reverb = null

## 入水听感：SFX 与环境底噪各挂一条低通，高频被水体吸收。
## 只改总线效果，不改音量，出水面时听感能无缝恢复。
func set_underwater(on: bool) -> void:
	for bus_name in ["SFX", "Ambience"]:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx < 0:
			continue
		if on:
			if _uw_filters.has(bus_name):
				continue
			var lp := AudioEffectLowPassFilter.new()
			lp.cutoff_hz = 560.0
			lp.resonance = 0.85
			lp.set_meta("underwater_lp", true)
			AudioServer.add_bus_effect(idx, lp)
			_uw_filters[bus_name] = lp
		else:
			if not _uw_filters.has(bus_name):
				continue
			var eff: AudioEffect = _uw_filters[bus_name]
			for i in range(AudioServer.get_bus_effect_count(idx)):
				if AudioServer.get_bus_effect(idx, i) == eff:
					AudioServer.remove_bus_effect(idx, i)
					break
			_uw_filters.erase(bus_name)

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
	var paths: Array = _footsteps_paths.get(key, [])
	if paths.is_empty():
		paths = _footsteps_paths.get("concrete", [])
	if paths.is_empty():
		return
	var stream: AudioStream = get_sample(str(paths[randi() % paths.size()]))
	if stream == null:
		return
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

## ------------------------------------------------------------------ BGM
## 按层切换的底乐，走 Music 总线（settings 的音乐滑块本来就接在这条总线上，
## 之前总线上一直没有任何声源，滑块是个空壳）。素材只有 music/ambient_1..3
## 三条循环垫乐：按层 id 的 hash 稳定取一条，同一层每次进来都是同一首，
## 换层时 3 秒交叉淡化。素材缺失时 play_music 静默跳过，不报错。

const MUSIC_FADE_DUR := 3.0
## 垫乐要衬在环境底噪底下，宁可听不真切也别盖过脚步。
const MUSIC_BASE_DB := -14.0

var _music_players: Array[AudioStreamPlayer] = []
var _music_active_idx := 0
var _music_fading := false
var _music_fade_t := 0.0
var _music_out_start_amp := 0.0
var _current_music_key := ""

func _init_music_players() -> void:
	for i in range(2):
		var mp := AudioStreamPlayer.new()
		mp.name = "MusicPlayer_" + str(i)
		mp.bus = &"Music"
		mp.volume_db = -80.0
		add_child(mp)
		_music_players.append(mp)

## 按层挑曲。哪条素材都拿不到（正式包漏打/被删）就返回空串，上层静默。
func _music_for_level(level_id: String) -> String:
	var all: Array[String] = ["music/ambient_1", "music/ambient_2", "music/ambient_3"]
	var avail: Array[String] = []
	for k in all:
		if get_sample(k) != null:
			avail.append(k)
	if avail.is_empty():
		return ""
	return str(all[abs(level_id.hash()) % all.size()])

## 切 BGM，3 秒交叉淡化。key 传空串就是淡出停止。
func play_music(key: String) -> void:
	if key == _current_music_key:
		return
	_current_music_key = key
	var stream: AudioStream = get_sample(key) if key != "" else null
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	var next_idx := 1 - _music_active_idx
	var next_p := _music_players[next_idx]
	var cur_p := _music_players[_music_active_idx]
	_music_out_start_amp = db_to_linear(cur_p.volume_db) if cur_p.playing else 0.0
	if stream != null:
		next_p.stream = stream
		next_p.volume_db = -80.0
		next_p.play()
	else:
		next_p.stop()
	_music_active_idx = next_idx
	_music_fading = true
	_music_fade_t = 0.0

## 按层级切环境底噪，带 1.5 秒交叉淡入淡出
func ambience(def: Dictionary) -> void:
	var amb_type: String = str(def.get("amb", "hum")).to_lower().strip_edges()
	var target_db: float = float(def.get("amb_vol", -12.0))
	var level_id: String = str(def.get("id", "L0"))
	# 洞穴混响先挂上，再处理底噪交叉淡化；这样提前 return 也不会漏掉声学环境。
	_apply_space(def)
	# BGM 跟随换层：读层时必然走一次 ambience()，音乐就搭这趟车。
	play_music(_music_for_level(level_id))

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
	var arr: Array = _group_paths.get(prefix, [])
	if arr.is_empty():
		return null
	var idx: int = abs(level_id.hash()) % arr.size()
	return get_sample(str(arr[idx]))

## 洞穴声学。Wiki 的 Level 8 原文写 "Sounds echo louder"，
## 仅靠底噪无法表现岩壁反射；这里给 Ambience 与 SFX 总线各挂一个混响，
## 离开 L8 时移除。两条总线都走 Master，不会污染 UI 与音乐。
func _apply_space(def: Dictionary) -> void:
	# 换层时先摘掉水下低通，避免上一层的听感残留到新层。
	set_underwater(false)
	var cave := str(def.get("id", "")) == "L8"
	_set_bus_reverb("Ambience", cave)
	_set_bus_reverb("SFX", cave)

func _set_bus_reverb(bus_name: String, on: bool) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var found := -1
	for i in range(AudioServer.get_bus_effect_count(idx)):
		var eff := AudioServer.get_bus_effect(idx, i)
		if eff != null and bool(eff.get_meta("cave_reverb", false)):
			found = i
			break
	if on and found < 0:
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.86
		rev.damping = 0.34
		rev.spread = 0.75
		rev.predelay_msec = 26.0
		rev.wet = 0.34
		rev.dry = 1.0
		rev.set_meta("cave_reverb", true)
		AudioServer.add_bus_effect(idx, rev)
	elif not on and found >= 0:
		AudioServer.remove_bus_effect(idx, found)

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

	# BGM 交叉淡化，逻辑同上，目标值固定为 MUSIC_BASE_DB
	if not _music_fading:
		return
	_music_fade_t += delta
	var mt := clampf(_music_fade_t / MUSIC_FADE_DUR, 0.0, 1.0)

	var m_out_p := _music_players[1 - _music_active_idx]
	if m_out_p.playing:
		var m_out_amp := lerpf(_music_out_start_amp, 0.0, mt)
		if m_out_amp <= 0.0001 or mt >= 1.0:
			m_out_p.volume_db = -80.0
			m_out_p.stop()
		else:
			m_out_p.volume_db = linear_to_db(m_out_amp)

	var m_in_p := _music_players[_music_active_idx]
	if m_in_p.playing:
		var m_in_amp := lerpf(0.0, db_to_linear(MUSIC_BASE_DB), mt)
		if m_in_amp <= 0.0001:
			m_in_p.volume_db = -80.0
		else:
			m_in_p.volume_db = linear_to_db(m_in_amp)

	if mt >= 1.0:
		_music_fading = false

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
