extends Node
## 全局音频管理器（Autoload 名字 Audio）。
## 预加载 assets/audio 下全部 ogg 音效，对象池复用播放器，
## 支持 UI 2D 播放、世界 3D 定位衰减播放、贴身音效、脚步声地表判定及环境底噪 1.5 秒交叉淡化。
##
## 空间声学分三层：
##   1. 总线混响：SFX / Ambience 各挂一条 AudioEffectReverb，按层级声学档位改参数
##      （露天 / 房间 / 大厅 / 窄走廊 / 死寂 / 洞穴）。
##   2. 距离低通：3D 播放器启用 attenuation_filter，远处的高频先被空气吃掉。
##   3. 遮挡低通：play_world 时从听者到声源打一条射线，被墙挡住就改走
##      SFX_Muffled 子总线（720Hz 低通），隔墙的声音闷而近。
##
## 总线结构见 default_bus_layout.tres：Master / Music / SFX(+SFX_Muffled) /
## Ambience / UI，settings.gd 的五个音量滑块分别接在这几条总线上。

const POOL_3D_SIZE := 24
const POOL_2D_SIZE := 8
const AMB_FADE_DUR := 1.5
## 3D 声源的最大距离低通：60m 处只剩 4.2kHz 以下，像隔着空气听。
const AIR_LP_CUTOFF := 4200.0
const AIR_LP_DB := -18.0
## 被墙挡住的声源：音量再压 4dB，避免"闷但一样响"。
const OCCLUDED_DB := -4.0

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
var _rev_sfx: AudioEffectReverb = null
var _rev_amb: AudioEffectReverb = null
var _current_level_id := ""
var _current_acoustic := "room"

# 耳鸣：随理智走的一条循环音，不定位，贴在耳边。
var _tinnitus: AudioStreamPlayer = null
var _tinnitus_level := 0.0
var _tinnitus_target := 0.0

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
	_init_body_players()
	_bind_bus_reverbs()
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
		# 距离越远高频越少：60m 处低通到 4.2kHz，空气吸收 + 墙的多次反射
		p3.attenuation_filter_cutoff_hz = AIR_LP_CUTOFF
		p3.attenuation_filter_db = AIR_LP_DB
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

## 贴身循环音（目前只有耳鸣）。bus 用 SFX，跟着 SFX 音量滑块。
func _init_body_players() -> void:
	_tinnitus = AudioStreamPlayer.new()
	_tinnitus.name = "Tinnitus"
	_tinnitus.bus = &"SFX"
	_tinnitus.volume_db = -80.0
	add_child(_tinnitus)

## 把总线上的混响挂到成员变量。default_bus_layout.tres 里已经建好，
## 万一被改坏（缺效果）就在运行时补一条，保证 _apply_space 永远有东西可调。
func _bind_bus_reverbs() -> void:
	_rev_sfx = _find_or_add_reverb("SFX")
	_rev_amb = _find_or_add_reverb("Ambience")

func _find_or_add_reverb(bus_name: String) -> AudioEffectReverb:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return null
	for i in range(AudioServer.get_bus_effect_count(idx)):
		var eff := AudioServer.get_bus_effect(idx, i)
		if eff is AudioEffectReverb:
			return eff as AudioEffectReverb
	var rev := AudioEffectReverb.new()
	rev.dry = 1.0
	rev.wet = 0.08
	AudioServer.add_bus_effect(idx, rev)
	return rev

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

## L6 的窄混凝土走廊：Wiki 说这一层像 soundproof room，反射极短、湿声压低。
## 现在混响常驻在总线效果里，这里只是切到 "dead" 档位，不再临时增删效果。
func set_l6_room(on: bool) -> void:
	if on or _current_level_id == "L6":
		_apply_acoustic("dead")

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

## 走 SFX，3D 定位。被墙挡住时改走 SFX_Muffled（低通子总线），
## 隔着一堵墙的声音先闷下去，再靠距离衰减收小。
func play_world(name: String, pos: Vector3, vol_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	var s := get_sample(name)
	if s == null:
		return null
	var p := _alloc_3d()
	p.global_position = pos
	p.unit_size = 8.0
	p.max_distance = 60.0
	p.stream = s
	p.pitch_scale = pitch
	if _is_occluded(pos):
		p.bus = &"SFX_Muffled"
		p.volume_db = vol_db + OCCLUDED_DB
	else:
		p.bus = &"SFX"
		p.volume_db = vol_db
	p.play()
	return p

## 听者到声源之间有没有实体墙。取相机位置（第一人称就是耳朵），
## 没有相机时退回玩家胶囊中心。只打一次射线，开销可以忽略。
func _is_occluded(pos: Vector3) -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var w := vp.world_3d
	if w == null:
		return false
	var from := _listener_pos()
	if from == Vector3.INF:
		return false
	var to := pos + Vector3(0.0, 0.15, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, [])
	q.collide_with_areas = false
	q.collide_with_bodies = true
	return not w.direct_space_state.intersect_ray(q).is_empty()

func _listener_pos() -> Vector3:
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		return cam.global_position
	var arr := get_tree().get_nodes_in_group("player")
	if not arr.is_empty() and arr[0] is Node3D:
		return (arr[0] as Node3D).global_position + Vector3(0.0, 1.5, 0.0)
	return Vector3.INF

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

## 各地表的基础音量。地毯、雪、草地吸声，金属格栅最响。
const SURFACE_DB := {
	"carpet": -3.0, "concrete": 0.0, "metal": 1.5,
	"water": 0.5, "wood": -1.0, "grass": -2.0, "snow": -4.0,
}

## 按地面材质挑 footstep/<surface>_N，随机变调 ±6%。
## speed 0..1 由 player 传（0 走 / 1 跑），跑起来更重、音调略低。
func footstep(surface: String, speed := 0.0) -> void:
	var key := surface.to_lower().strip_edges()
	var paths: Array = _footsteps_paths.get(key, [])
	if paths.is_empty():
		paths = _footsteps_paths.get("concrete", [])
	if paths.is_empty():
		return
	var stream: AudioStream = get_sample(str(paths[randi() % paths.size()]))
	if stream == null:
		return
	var run := clampf(speed, 0.0, 1.0)
	var p := _alloc_2d()
	p.bus = &"SFX"
	p.stream = stream
	p.volume_db = float(SURFACE_DB.get(key, 0.0)) + lerpf(0.0, 3.0, run)
	p.pitch_scale = randf_range(0.94, 1.06) * lerpf(1.0, 0.96, run)
	p.play()

## ------------------------------------------------------------------ 身体声音

## 心跳：hp 低时由 player 驱动。素材 3 级，越接近死亡越沉越重。
## hp>=35 不播；35 附近 1 级，20 附近 2 级，10 以下 3 级。
func heartbeat(hp: float) -> void:
	var t := clampf(hp / 35.0, 0.0, 1.0)   # 1=刚过警戒线，0=快死了
	var lvl := 1
	if t < 0.30:
		lvl = 3
	elif t < 0.62:
		lvl = 2
	var s := get_sample("heart/beat_%d" % lvl)
	if s == null:
		return
	var p := _alloc_2d()
	p.bus = &"SFX"
	p.stream = s
	p.volume_db = lerpf(-1.0, -7.0, t)
	p.pitch_scale = lerpf(0.86, 1.0, t)
	p.play()

## 喘息：体力见底时由 player 驱动。素材 3 级，越累越粗、越慢。
func breath(stamina: float) -> void:
	var t := clampf(stamina / 15.0, 0.0, 1.0)
	var lvl := 1
	if t < 0.30:
		lvl = 3
	elif t < 0.62:
		lvl = 2
	var lvl_key := "breath/in_%d" % lvl
	if randf() >= 0.5:
		lvl_key = "breath/out_%d" % lvl
	var s := get_sample(lvl_key)
	if s == null:
		return
	var p := _alloc_2d()
	p.bus = &"SFX"
	p.stream = s
	p.volume_db = lerpf(-2.0, -8.0, t)
	p.pitch_scale = lerpf(0.90, 1.04, t)
	p.play()

## 耳鸣：理智越低越明显，0 = 关，1 = 濒临崩溃。
## 循环音由 _process 平滑推音量，调用方每帧传目标值也不会爆音。
func set_tinnitus(level: float) -> void:
	_tinnitus_target = clampf(level, 0.0, 1.0)
	if _tinnitus == null:
		return
	if _tinnitus_target <= 0.0:
		return
	if _tinnitus.stream == null:
		_tinnitus.stream = get_loop_sample("body/tinnitus_1")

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
	return str(avail[abs(level_id.hash()) % avail.size()])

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
	# Level 0 是招牌日光灯层：Wiki 写 "the hum of fluorescent lights"，
	# 用专门那条（镇流器谐波 + 电流滋啦），别混进通用电器嗡鸣。
	if prefix == "hum" and level_id == "L0":
		var l0 := get_sample("amb/l0_hum")
		if l0 != null:
			return l0
	var arr: Array = _group_paths.get(prefix, [])
	if arr.is_empty():
		return null
	var idx: int = abs(level_id.hash()) % arr.size()
	return get_sample(str(arr[idx]))

## 层级声学档位。room_size 是混响时间的感觉值（0..1），wet 是湿声比例。
## Wiki 依据：L8 "Sounds echo louder"（洞穴）、L6 "akin to a soundproof room"
## （死寂）、户外层没有反射面（露天）。
const ACOUSTICS := {
	"outdoor":  {"room": 0.04, "damp": 0.92, "wet": 0.03, "amb_wet": 0.00, "predelay": 6.0, "spread": 0.9},
	"room":     {"room": 0.22, "damp": 0.55, "wet": 0.10, "amb_wet": 0.06, "predelay": 12.0, "spread": 0.6},
	"hall":     {"room": 0.46, "damp": 0.42, "wet": 0.19, "amb_wet": 0.13, "predelay": 24.0, "spread": 0.7},
	"corridor": {"room": 0.30, "damp": 0.60, "wet": 0.15, "amb_wet": 0.10, "predelay": 14.0, "spread": 0.55},
	"dead":     {"room": 0.12, "damp": 0.78, "wet": 0.07, "amb_wet": 0.03, "predelay": 9.0, "spread": 0.4},
	"cave":     {"room": 0.86, "damp": 0.30, "wet": 0.34, "amb_wet": 0.30, "predelay": 26.0, "spread": 0.75},
}

const OUTDOOR_BUILDERS := ["field", "city", "suburb", "mountain", "water", "cruise", "zenith", "ocean"]
const CORRIDOR_BUILDERS := ["maze", "corridor", "pipes", "dark", "lightsout"]
const HALL_BUILDERS := ["station", "garage", "library", "hotel", "hub", "fourdoors"]

func _acoustic_for(def: Dictionary) -> String:
	var lid := str(def.get("id", ""))
	if lid == "L6":
		return "dead"
	if lid == "L8":
		return "cave"
	var b := str(def.get("builder", "")).to_lower()
	if b in OUTDOOR_BUILDERS:
		return "outdoor"
	if b in CORRIDOR_BUILDERS:
		return "corridor"
	if b in HALL_BUILDERS:
		return "hall"
	if b == "cave":
		return "cave"
	return "room"

## 换层时重设空间声学：先摘水下低通，再按层级档位改总线混响。
func _apply_space(def: Dictionary) -> void:
	set_underwater(false)
	_current_level_id = str(def.get("id", ""))
	_apply_acoustic(_acoustic_for(def))

func _apply_acoustic(profile: String) -> void:
	var p: Dictionary = ACOUSTICS.get(profile, ACOUSTICS["room"])
	_current_acoustic = profile
	_set_reverb(_rev_sfx, p, 1.0)
	_set_reverb(_rev_amb, p, 0.85)

func _set_reverb(rev: AudioEffectReverb, p: Dictionary, scale: float) -> void:
	if rev == null:
		return
	rev.room_size = clampf(float(p["room"]) * scale, 0.0, 1.0)
	rev.damping = clampf(float(p["damp"]), 0.0, 1.0)
	rev.spread = clampf(float(p["spread"]), 0.0, 1.0)
	rev.wet = clampf(float(p["wet"]) * scale, 0.0, 1.0)
	rev.dry = 1.0
	rev.predelay_msec = float(p["predelay"])

func _process(delta: float) -> void:
	_tick_tinnitus(delta)
	if _amb_fading:
		_tick_ambience(delta)
	if _music_fading:
		_tick_music(delta)

## 耳鸣音量平滑。理智掉得越狠目标越大，恢复时缓慢退下去，不做硬切。
func _tick_tinnitus(delta: float) -> void:
	if _tinnitus == null:
		return
	_tinnitus_level = lerpf(_tinnitus_level, _tinnitus_target, 1.0 - exp(-1.6 * delta))
	if _tinnitus_level <= 0.002:
		if _tinnitus.playing:
			_tinnitus.stop()
		_tinnitus_level = 0.0
		return
	if not _tinnitus.playing and _tinnitus.stream != null:
		_tinnitus.play()
	# 0.0 -> -60dB，1.0 -> -17dB：耳鸣永远在底噪之下，不能盖过脚步
	_tinnitus.volume_db = lerpf(-60.0, -17.0, _tinnitus_level)

func _tick_ambience(delta: float) -> void:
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

## BGM 交叉淡化，逻辑同环境底噪，目标值固定为 MUSIC_BASE_DB
func _tick_music(delta: float) -> void:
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
