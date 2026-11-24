# 每帧逻辑：_process 与全部 _tick_* 状态机。
# 由 level.gd 抽出；不持有状态，所有关卡状态通过第一个参数 lv（Level 节点）访问。
# 入口由 level.gd 里同名的转发函数调用。
extends RefCounted

# ---- 与 level.gd 同源的常量 ----
const EntityScene := preload("res://scripts/entities/entity.gd")
const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")

static func _process(lv, delta: float) -> void:
	# **拼贴副本只提供几何，绝不能跑游戏逻辑。**
	#
	# _setup_infinite() 会造 24 个本层的副本（5×5 拼贴）。它们和本层是同一个脚本，
	# 所以 _process 也会被调用 —— 于是每个副本都跑一遍 _tick_sanity()，
	# 而它用 `get_first_node_in_group("player")` 找玩家，找到的是同一个真人玩家。
	# 结果玩家承受 **25 倍**的理智流失（实测 18.2/秒，5 秒归零），
	# 而单个层本该只有 0.18/秒。闪烁/实体/切出点等 tick 同样被跑了 25 遍。
	if bool(lv.get_meta("is_tile", false)):
		return
	# 无限延伸：玩家跨过一整块时，把拼贴网格重新对位
	lv._process_infinite()
	_tick_flicker(lv, delta)
	# 接触阴影跟着玩家走：每 0.5 秒把最近两盏灯的阴影挪到脚下。
	lv._tick_shadows(delta)
	_tick_sanity(lv, delta)
	_tick_water_state(lv)
	_tick_tar_pits(lv, delta)
	# L6 的幻觉由 l6_audio.gd 每帧自己调度（声音 + 3D 定位）。
	_tick_hotel_halluc(lv, delta)
	_tick_travel(lv, delta)
	_tick_dnight(lv, delta)
	_tick_horde(lv, delta)
	_tick_hub_hole(lv, delta)
	_tick_projectiles(lv, delta)
	_tick_blackout(lv, delta)
	_tick_warehouse_flicker(lv, delta)
	_tick_wood_creak(lv, delta)
	_tick_ambient_event(lv, delta)
	var authoritative = (not Net.connected) or Net.is_server
	if authoritative:
		lv.entity_timer -= delta
		lv.loot_timer -= delta
		lv.tear_timer -= delta
		if lv.entity_timer <= 0.0:
			lv.entity_timer = 7.0
			_tick_entities(lv)
		if lv.loot_timer <= 0.0:
			lv.loot_timer = 9.0
			_tick_loot(lv)
		if lv.tear_timer <= 0.0:
			lv.tear_timer = lv.rng.randf_range(6.0, 14.0)
			if lv.noclip_mgr:
				lv.noclip_mgr.tick_spawn()
	if Net.connected and Net.is_server:
		lv.net_timer -= delta
		if lv.net_timer <= 0.0:
			lv.net_timer = 0.12
			lv._net_broadcast()

## ---- Level 0 停电事件（维基：荧光灯会忽然全灭）----
##
## 节奏约束（2026-10 审计）：
##   - 首次停电推到进层 90 秒后（level.gd 初值 35 秒对新手层太狠）
##   - 玩家离开出生点 60 米内时停电计时挂起：出生区是安全区
##   - 每次停电最多刷 1 只笑魇（原来无条件 2 只、绕过 7 只上限，
##     10 分钟能攒十几只，和层定义 Class 1 无实体直接矛盾）
##   - 事件型实体预算：全层同时活跃最多 2 只
static func _tick_blackout(lv, delta: float) -> void:
	if str(lv.def.get("id", "")) != "L0":
		return
	if Game.difficulty == "peaceful":
		return
	# 首次进本函数时把首次停电推迟到 90 秒。只做一次（meta 标记），
	# 后续 blackout_t 同时承担"黑暗持续时长"（9~16 秒），不能再压。
	if not lv.has_meta("blackout_tuned"):
		lv.set_meta("blackout_tuned", true)
		if lv.blackout_t < 90.0:
			lv.blackout_t = 90.0
	# 出生点安全区：60 米内挂起停电倒计时，走远才恢复
	var p_pre = lv.get_tree().get_first_node_in_group("player")
	if p_pre != null and lv.get("player_spawn") != null:
		if p_pre.global_position.distance_to(lv.player_spawn) < 60.0:
			lv.blackout_t = maxf(lv.blackout_t, 4.0)
			return
	lv.blackout_t -= delta
	if lv.blackout_t > 0.0:
		return
	if not lv.blackout:
		lv.blackout = true
		lv.blackout_t = lv.rng.randf_range(9.0, 16.0)
		for l in lv.lights_all:
			if is_instance_valid(l):
				l.visible = false
		# 黑暗中会有东西趁乱出来——但只来一只，且要过总数与事件预算两道闸
		var p = lv.get_tree().get_first_node_in_group("player")
		if p:
			var alive := _count_alive(lv, false)
			var event_alive := _count_alive(lv, true)
			if alive < 7 and event_alive < EVENT_BUDGET:
				var pos = lv._random_spawn_out_of_sight(p)
				if pos != Vector3.INF:
					var e: CharacterBody3D = EntityScene.new()
					e.setup("smiler", lv.def)
					e.position = pos
					e.set_meta("event_spawn", true)
					lv.add_child(e)
					lv.entities.append(e)
	else:
		lv.blackout = false
		lv.blackout_t = lv.rng.randf_range(45.0, 90.0)
		for l in lv.lights_all:
			if is_instance_valid(l):
				l.visible = true

## 事件型实体的并发预算：停电笑魇、Level ! 潮怪这类"事件刷的"加起来
## 全层同时最多 2 只。普通 chance 刷怪不受此限（仍受 7 只总上限管）。
const EVENT_BUDGET := 2

## 数活跃实体。event_only=true 时只数带 event_spawn 标记的。
static func _count_alive(lv, event_only: bool) -> int:
	var n := 0
	for e in lv.entities:
		if is_instance_valid(e) and not e.dead:
			if not event_only or e.has_meta("event_spawn"):
				n += 1
	return n

## ---- Level 1 仓库工业灯接触不良与频闪断电（40~90秒间隔，持续 0.6~1.5秒）----

static func _tick_warehouse_flicker(lv, delta: float) -> void:
	if str(lv.def.get("id", "")) != "L1":
		return
	if lv._wh_flickering:
		lv._wh_flicker_dur -= delta
		var dip: float = 0.0 if lv.rng.randf() < 0.45 else lv.rng.randf_range(0.1, 0.4)
		for l in lv.lights_all:
			if is_instance_valid(l) and l is OmniLight3D:
				l.visible = (dip > 0.05)
				l.light_energy = float(lv.def.get("light_e", 3.2)) * dip
		if lv._wh_flicker_dur <= 0.0:
			lv._wh_flickering = false
			lv._wh_blackout_timer = lv.rng.randf_range(40.0, 90.0)
			for l in lv.lights_all:
				if is_instance_valid(l) and l is OmniLight3D:
					l.visible = true
					l.light_energy = float(lv.def.get("light_e", 3.2))
	else:
		lv._wh_blackout_timer -= delta
		if lv._wh_blackout_timer <= 0.0:
			lv._wh_flickering = true
			lv._wh_flicker_dur = lv.rng.randf_range(0.6, 1.5)

## ---- 灯光闪烁 ----

static func _tick_flicker(lv, _delta: float) -> void:
	var t: float = Time.get_ticks_msec() / 1000.0
	var fk = float(lv.def.get("flicker", 0.0))
	for f in lv.flickers:
		var l: OmniLight3D = f["l"]
		# LOOK5：频闪从"两个高频正弦（9 / 47 rad/s）"改成两段低频（0.7Hz / 1.9Hz）。
		# 47 rad/s 是 7.5 次每秒的持续抖动，正好落在光敏性癫痫最敏感的 3~60Hz 区间，
		# 而且幅度到 ±16%。现在常态只有 ±5%，相位逐灯随机；
		# 偶发暗闪从 12 秒一次降到平均三十几秒一次、只掉到 82%。
		var n = sin(t * 4.4 + f["seed"]) * 0.7 + sin(t * 11.7 + f["seed"] * 2.3) * 0.3
		var dip = 1.0
		# 偶发暗闪改为无状态哈希，不再消耗全局 randf()（docs/CHUNK.md §10）。
		# 全局 RNG 被 audio/entity/game 等共用；原来每帧对每盏灯取一次，
		# 帧率不同则一秒内消耗次数不同，联机两端后续随机序列就此分叉。
		# 这里用「灯的固定 seed + 时间片」做哈希，同种子同时间片结果恒定，
		# 且不占用任何共享 RNG 流。时间片取 0.5 秒，维持原来约三十几秒一次的
		# 暗闪频率（0.0015/帧 × 60 帧 × 0.5 秒 = 0.045）。
		if fk > 0.0:
			var slot := int(t / 0.5)
			var roll := Grid.hash01(int(f["seed"] * 1000.0), slot, 0x5EEDF10C, 0)
			if roll < fk * 0.045:
				dip = 0.82
		var e = f["base"] * (1.0 + 0.05 * n * (0.4 + fk)) * dip
		l.light_energy = e
		var fx = f.get("fx")
		if fx != null and is_instance_valid(fx):
			fx.visible = l.visible and e > 0.05
			# 灯罩和光池同步：漫射罩的自发光按同一个比例缩放。
			# 分块层把材质当 surface material 挂在网格上（不建 material_override，
			# 省一次资源分配），所以优先取 f["mat"]。
			var fmat = f.get("mat")
			if fmat == null:
				fmat = (fx as MeshInstance3D).material_override
			if fmat is StandardMaterial3D:
				(fmat as StandardMaterial3D).emission_energy_multiplier = \
					float(f.get("fx_base", 2.2)) * (e / maxf(f["base"], 0.01))
	# Level 3 紫化
	if lv.def.get("purple", false):
		var ph = sin(t * 0.2) * 0.5 + 0.5
		lv.env.ambient_light_color = lv.def.get("fog", Color(0.15, 0.15, 0.2)).lerp(Color(0.45, 0.3, 0.6), ph * 0.55)

static func _tick_sanity(lv, delta: float) -> void:
	lv._sanity_cd -= delta
	if lv._sanity_cd > 0.0:
		return
	lv._sanity_cd = 0.5
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null or Game.is_creative():
		return
	var drain = float(lv.def.get("sanity_drain", 1.0))
	# 黑暗加成：离最近的灯距离
	var mind = 99.0
	for lp in lv.light_pts:
		mind = minf(mind, p.global_position.distance_to(lp))
	var dark_factor = 1.35 if mind > 6.0 else 0.85
	if lv.def.get("no_flash", false):
		dark_factor = 1.5
		# L6 的"风声导路"是生存机制：朝声源方向走时理智流失降到 15%。
		# 不跟声音走会明显掉理智，但跟着海浪声走 2 km 仍然活着到出口。
		var l6a = lv.get("l6_audio")
		if l6a != null and bool(l6a.get("on_route")):
			dark_factor *= float(lv.def.get("wind_relief", 0.15))
	# 基地/Hub 恢复
	if drain < 0.0:
		Game.add_stat("sanity", -drain * 0.75)
		return
	Game.add_stat("sanity", -drain * dark_factor * 0.5 * 0.55 * Game.diff_scale_sanity())

static func _tick_water_state(lv) -> void:
	if not lv.has_meta("water_y"):
		return
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var wy: float = lv.get_meta("water_y")
	var in_water: bool = p.global_position.y < wy + 0.4
	p.set_meta("in_water", in_water)
	if in_water:
		if lv.def.get("calm", false):
			Game.add_stat("sanity", 1.6 * lv.get_process_delta_time())
		elif str(lv.def.get("id", "")) == "L7":
			Game.add_stat("sanity", -0.5 * lv.get_process_delta_time())

static func _create_tar_pit(lv, pos: Vector3, radius: float) -> void:
	var tar_mesh = MeshInstance3D.new()
	var pm = PlaneMesh.new()
	pm.size = Vector2(radius * 2.0, radius * 2.0)
	tar_mesh.mesh = pm
	tar_mesh.position = Vector3(pos.x, 0.04, pos.z)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.02, 0.02, 0.02, 1.0)
	mat.roughness = 0.22
	mat.metallic = 0.06
	tar_mesh.material_override = mat
	lv.add_child(tar_mesh)
	lv._tar_pits.append({"pos": pos, "radius": radius})

static func _tick_tar_pits(lv, delta: float) -> void:
	if lv._tar_pits.is_empty():
		return
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null or not (p is CharacterBody3D):
		return
	var p_pos: Vector3 = p.global_position
	var in_any_tar = false
	for tp in lv._tar_pits:
		var pos: Vector3 = tp.get("pos", Vector3.ZERO)
		var rad: float = float(tp.get("radius", 2.2))
		if Vector2(p_pos.x - pos.x, p_pos.z - pos.z).length() <= rad and p_pos.y < pos.y + 0.8:
			in_any_tar = true
			break
	if in_any_tar:
		p.velocity.x *= 0.55
		p.velocity.z *= 0.55
		Game.add_stat("hp", -22.0 * delta)
		Game.add_stat("sanity", -4.0 * delta)
		if not lv._in_tar_notified:
			lv._in_tar_notified = true
			Game.msg(L.t("tar_pit"), Color(1.0, 0.25, 0.15))
	else:
		lv._in_tar_notified = false

static func _tick_hotel_halluc(lv, delta: float) -> void:
	if str(lv.def.get("id", "")) != "L5":
		return
	lv._l5_halluc_timer += delta
	if lv._l5_halluc_timer >= lv._l5_halluc_interval:
		lv._l5_halluc_timer = 0.0
		lv._l5_halluc_interval = lv.rng.randf_range(25.0, 70.0)
		var p = lv.get_tree().get_first_node_in_group("player")
		if p != null:
			Game.add_stat("sanity", -2.5)
			lv.get_tree().call_group("ui", "flash", Color(0.92, 0.92, 0.95, 0.32), 0.45)
			var cam = p.get("cam")
			if cam != null:
				var tw = lv.create_tween()
				var tilt = lv.rng.randf_range(-0.035, 0.035)
				tw.tween_property(cam, "rotation:z", tilt, 0.12)
				tw.tween_property(cam, "rotation:z", 0.0, 0.25)
			var audio_cues = [
				"res://assets/audio/amb/low_1.ogg",
				"res://assets/audio/amb/low_2.ogg",
				"res://assets/audio/world/creak_1.ogg",
				"res://assets/audio/glitch/glitch_1.ogg"
			]
			var snd_path: String = audio_cues[lv.rng.randi() % audio_cues.size()]
			if ResourceLoader.exists(snd_path):
				var stream = load(snd_path)
				var ap = AudioStreamPlayer.new()
				ap.stream = stream
				ap.volume_db = -12.0
				ap.bus = &"SFX"
				lv.add_child(ap)
				ap.play()
				ap.finished.connect(func(): ap.queue_free())

static func _tick_travel(lv, delta: float) -> void:
	if lv.travel_done or not lv.def.has("travel"):
		return
	var tv: Dictionary = lv.def["travel"]
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if lv.travel_last_pos == Vector3.INF:
		lv.travel_last_pos = p.global_position
	var moved: Vector3 = p.global_position - lv.travel_last_pos
	lv.travel_last_pos = p.global_position
	# 朝主轴方向行进才计数（Level 9 沿牌/Level 10 沿路）。
	# L6 有声源指路，travel.axis/sign 明确给出出口方向（+X），
	# 只计朝声源方向的位移，玩家走反了不会悄悄“走够”距离。
	var toward := 0.0
	match str(tv.get("axis", "")):
		"x":
			toward = moved.x * float(tv.get("sign", 1))
		"z":
			toward = moved.z * float(tv.get("sign", 1))
		_:
			toward = absf(moved.dot(lv.main_axis))
	if toward > 0.0001 and not p.crouched:
		lv.travel_progress += toward
	var need = float(tv.get("meters", 200))
	if lv.travel_progress >= need:
		lv.travel_done = true
		lv.get_tree().call_group("game", "request_travel", str(tv.get("to", "")), "travel")
	elif fmod(lv.travel_progress, 40.0) < 0.2:
		lv.get_tree().call_group("ui", "travel_hint", lv.travel_progress / need, str(tv.get("cue", "")))

static func _tick_dnight(lv, delta: float) -> void:
	if not lv.def.get("dnight", false):
		return
	lv.day_timer += delta
	var day_len = 240.0
	var night_len = 120.0
	var cycle = day_len + night_len
	var t2 = fmod(lv.day_timer, cycle)
	var night_now = t2 > day_len
	if night_now != lv.is_night:
		lv.is_night = night_now
		lv.set_meta("is_night", lv.is_night)
		# 环境渐变
		var sun = lv.get_node_or_null("SunLight")
		if sun:
			var tw = lv.create_tween()
			tw.tween_property(sun, "light_energy", 0.02 if lv.is_night else 0.9, 6.0)
		var tw2 = lv.create_tween()
		tw2.tween_property(lv.env, "ambient_light_energy", 0.05 if lv.is_night else 0.85, 6.0)
		if lv.is_night:
			Game.msg(L.t("time_night"), Color(0.9, 0.7, 0.5))
		else:
			Game.msg(L.t("time_day"), Color(1, 0.95, 0.7))

static func _tick_horde(lv, delta: float) -> void:
	if str(lv.def.get("id", "")) != "LEX":
		return
	if Net.connected and not Net.is_server:
		return
	lv.horde_cd -= delta
	if lv.horde_cd > 0.0:
		return
	lv.horde_cd = 5.0
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null:
		return
	# 保持 2 只潮怪在身后
	var hordes = 0
	for e in lv.entities:
		if is_instance_valid(e) and e.kind == "horde":
			hordes += 1
	if hordes >= 2:
		return
	# 潮怪也吃事件预算：和停电笑魇共用全层 2 只的并发上限
	if _count_alive(lv, true) >= EVENT_BUDGET:
		return
	var behind: Vector3 = p.global_position - lv.main_axis * lv.rng.randf_range(14.0, 22.0)
	var e: CharacterBody3D = EntityScene.new()
	e.setup("horde", lv.def)
	e.position = behind
	e.set_meta("event_spawn", true)
	lv.add_child(e)
	e.set_meta("net_id", Net.entity_net_id(e) if Net.connected else -1)
	lv.entities.append(e)
	lv._net_spawn_rpc(e, "horde")

static func _tick_hub_hole(lv, delta: float) -> void:
	if str(lv.def.get("id", "")) != "HUB":
		return
	lv.hole_cd -= delta
	if lv.hole_cd > 0.0:
		return
	# 地洞存在 25s，之后合拢
	if lv.hub_hole and is_instance_valid(lv.hub_hole):
		Game.msg(L.t("hole_closing"), Color(0.9, 0.8, 0.6))
		lv.hub_hole.queue_free()
		lv.hub_hole = null
		lv.hole_cd = lv.rng.randf_range(40.0, 90.0)
	else:
		var p = lv._random_walk_far(6.0)
		lv.hub_hole = Props.passage("hole", "L94", {"w": 1.5, "h": 0.4})
		lv.hub_hole.position = Vector3(p.x, 0.02, p.z)
		lv.add_child(lv.hub_hole)
		lv.hole_cd = 25.0
		Game.msg(L.t("interact_hole") + "…", Color(0.8, 0.85, 1.0))

static func _tick_wood_creak(lv, delta: float) -> void:
	var bld: String = str(lv.def.get("builder", ""))
	var lid: String = str(lv.def.get("id", ""))
	var floor_type = lv._floor_surface_kind()
	if bld != "hotel" and bld != "library" and lid != "L5" and floor_type != "wood":
		return
	lv._creak_timer -= delta
	if lv._creak_timer <= 0.0:
		lv._creak_timer = randf_range(18.0, 42.0)
		var p = lv.get_tree().get_first_node_in_group("player")
		if p != null:
			var offset = Vector3(randf_range(-10.0, 10.0), randf_range(0.0, 2.5), randf_range(-10.0, 10.0))
			var cpos: Vector3 = p.global_position + offset
			var sound = "world/creak_" + str(randi_range(1, 3))
			Audio.play_world(sound, cpos, -18.0, randf_range(0.92, 1.08))
			SubtitleFeed.say("sub_creak", cpos)

## ---- 环境事件音：惨叫 / 拖行 / 敲击 / 哭声 / 电话铃 ----
##
## 旧版把这些事件当文字消息弹出来（amb_bark），重构后整段丢了。
## 现在由 event/ 下的一次性音效在玩家周围 8~26m 随机位置播放，
## 字幕开启时 SubtitleFeed 再按声源方位显示一行。间隔 30~65 秒，
## 不抢主线声音，也不至于每走两步就响一次。
const AMB_EVENTS := {
	"L2": ["amb_drag", "amb_scream", "amb_thump"],
	"L3": ["amb_thump", "amb_drag"],
	"L5": ["amb_drag", "amb_cry"],
	"L6": ["amb_scream", "amb_cry"],
	"L7": ["amb_cry"],
	"L8": ["amb_thump", "amb_drag"],
	"L9": ["amb_phone"],
	"L11": ["amb_phone", "amb_thump"],
	"L93": ["amb_cry", "amb_drag"],
	"L666": ["amb_scream", "amb_thump"],
	"L404": ["amb_cry", "amb_thump"],
	"L601": ["amb_drag"],
}

const AMB_SOUNDS := {
	"amb_scream": "event/scream_1",
	"amb_drag": "event/drag_1",
	"amb_thump": "event/thump_1",
	"amb_cry": "event/cry_1",
	"amb_phone": "event/phone_1",
}

static func _tick_ambient_event(lv, delta: float) -> void:
	var keys: Array = AMB_EVENTS.get(str(lv.def.get("id", "")), [])
	if keys.is_empty():
		return
	if not lv.has_meta("amb_event_t"):
		lv.set_meta("amb_event_t", lv.rng.randf_range(18.0, 40.0))
	var t := float(lv.get_meta("amb_event_t")) - delta
	if t > 0.0:
		lv.set_meta("amb_event_t", t)
		return
	lv.set_meta("amb_event_t", lv.rng.randf_range(30.0, 65.0))
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var key: String = keys[lv.rng.randi() % keys.size()]
	var ang: float = float(lv.rng.randf()) * TAU
	var dist: float = float(lv.rng.randf_range(8.0, 26.0))
	var pos: Vector3 = p.global_position + Vector3(cos(ang) * dist, lv.rng.randf_range(0.0, 2.5), sin(ang) * dist)
	Audio.play_world(str(AMB_SOUNDS.get(key, "")), pos, -14.0, lv.rng.randf_range(0.92, 1.06))
	SubtitleFeed.say(key, pos)

static func _tick_projectiles(lv, delta: float) -> void:
	var done = []
	for pr in lv._projectiles:
		pr["vel"].y -= 9.8 * delta
		pr["node"].position += pr["vel"] * delta
		pr["t"] += delta
		var hit: bool = false
		var space = lv.get_world_3d().direct_space_state
		var q = PhysicsRayQueryParameters3D.create(pr["node"].position, pr["node"].position + pr["vel"] * delta * 2.0,
			Geom.LAYER_WORLD, [])
		if not space.intersect_ray(q).is_empty():
			hit = true
		if pr["node"].position.y < 0.05 or pr["t"] > 4.0:
			hit = true
		if hit:
			lv._explode(pr)
			done.append(pr)
	for pr in done:
		if is_instance_valid(pr["node"]):
			pr["node"].queue_free()
		lv._projectiles.erase(pr)

static func _tick_entities(lv) -> void:
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if Game.difficulty == "peaceful":
		return
	var cap = 7
	var alive = 0
	var clean = []
	for e in lv.entities:
		if is_instance_valid(e) and not e.dead:
			# 离玩家太远就回收。派对之主是钉在原地的摆件，走远也不回收，
			# 免得玩家绕回来时它凭空消失。
			# 回收距离 90 -> 60：90 米时实体还在雾里追不着也打不着，
			# 白白占着 7 只上限的名额，还让"绕路甩怪"完全无效。
			if e.global_position.distance_to(p.global_position) > 60.0 \
					and not e.def.get("trader", false) and str(e.get("kind")) != "party_host":
				e.queue_free()
			else:
				alive += 1
				clean.append(e)
	lv.entities = clean
	# 数量满了就不再刷普通实体，但派对之主每局那一只仍然要放出来
	var cap_hit: bool = alive >= cap
	for ed in lv.def.get("entities", []):
		var kind2 := str(ed.get("kind", ""))
		if cap_hit and kind2 != "party_host":
			continue
		var ch = float(ed.get("chance", 0.0)) * Game.diff_scale_spawn()
		# 派对之主每局 0~1 只：进层时先掷一次，掷中才刷，刷过就记下来
		if kind2 == "party_host":
			if lv.get_meta("party_host_done", false):
				continue
			if not lv.has_meta("party_host_roll"):
				lv.set_meta("party_host_roll", lv.rng.randf() < 0.5)
			if not bool(lv.get_meta("party_host_roll")):
				lv.set_meta("party_host_done", true)
				continue
			ch = 1.0
		if lv.rng.randf() > ch:
			continue
		# 检查玩家视线：必须在玩家看不到的地方生成
		var pos = _party_host_spawn(lv, p) if kind2 == "party_host" else lv._random_spawn_out_of_sight(p)
		if pos == Vector3.INF:
			continue
		var e2: CharacterBody3D = EntityScene.new()
		e2.setup(kind2, lv.def)
		e2.position = pos
		lv.add_child(e2)
		if kind2 == "thing7":
			e2.position.y = -0.8
		if kind2 == "party_host":
			lv.set_meta("party_host_done", true)
		if Net.connected:
			e2.set_meta("net_id", Net.entity_net_id(e2))
		lv.entities.append(e2)
		lv._net_spawn_rpc(e2, kind2)
		break

## 派对之主的落点：宴会厅或走廊尽头这类开阔处。
## 不用射线量净空，改成数六米内的漫步点——大厅点数密，客舱只有两个点。
static func _party_host_spawn(lv, p: Node3D) -> Vector3:
	var best := Vector3.INF
	var best_score := -1.0
	for i in range(24):
		var pos: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
		var d: float = pos.distance_to(p.global_position)
		if d < 14.0 or d > 48.0:
			continue
		var to: Vector3 = (pos - p.get_camera_pos()).normalized()
		if p.get_camera_forward().dot(to) >= 0.6:
			continue
		var score := 0
		for q in lv.walk_pts:
			if pos.distance_to(q) < 6.0:
				score += 1
		if float(score) > best_score:
			best_score = float(score)
			best = pos
	return best

static func _tick_loot(lv) -> void:
	var p = lv.get_tree().get_first_node_in_group("player")
	if p == null or lv.walk_pts.is_empty():
		return
	var cap = 14
	if lv.walk_pts.size() > 60:
		cap = 26                       # 大层（比如 Level 0）允许更多掉落物同时存在
	var count = 0
	for c in lv.get_children():
		if c.get_class() == "Area3D" and c.has_meta("loot_uid"):
			count += 1
	if count >= cap:
		return
	var loot: Dictionary = lv.def.get("loot", {})
	if loot.is_empty():
		return
	# 权重抽取
	var total = 0.0
	for k in loot.keys():
		total += float(loot[k])
	var roll = lv.rng.randf() * total * 3.0
	if roll > total:
		return
	var pick = ""
	for k in loot.keys():
		roll -= float(loot[k])
		if roll <= 0.0:
			pick = k
			break
	if pick == "":
		return
	var pos: Vector3 = lv.walk_pts[lv.rng.randi() % lv.walk_pts.size()]
	if pos.distance_to(p.global_position) * 1.0 < 6.0:
		return
	var meta = {}
	if pick == "level_key":
		var pool = Levels.all_ids(false)
		meta = {"level": pool[lv.rng.randi() % pool.size()]}
	lv.spawn_pickup(pick, 1, pos, meta)
