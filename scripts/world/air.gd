extends Node3D
## 空气层：浮尘 + 风 + 风力场。
##
## 风本身由 ForceField3D 负责——那是通用力场，风只是它的一种配置。
## 这个节点只做三件事：按层级的风力等级配好力场、把尘的密度和速度
## 跟风力联动、合成风声。
##
## 风力等级：levels_db 里每层一个 "wind"（0~1），对应蒲福风级 0~6：
##   0.00  无风  <0.1 m/s      L6 这类密闭层，尘几乎悬停
##   0.05  软风  0.7 m/s       L0/L1 室内，只有通风口的微弱气流
##   0.10  软风  1.4 m/s       普通室内
##   0.24  轻风  3.3 m/s       L2/L3 这类半通风层
##   0.40  微风  5.5 m/s       半开放空间
##   0.58  和风  8.0 m/s       L9 郊区
##   0.78  清风  10.7 m/s      L11 城市、草原
##   1.00  强风  13.8 m/s      L404、海边，能把保温杯吹得滚
##
## 尘粒的 local_coords 关掉：粒子留在世界里，玩家往前走会"穿过"一片尘，
## 而不是带着一团灰一起平移。

const DUST_AMOUNT_MAX := 900
const DUST_AMOUNT_MIN := 90
const DUST_BOX := Vector3(9.0, 2.8, 9.0)
const WIND_MIX := 22050.0
## 风力 1.0 对应的平均风速 m/s。阵风峰值还会再高约四成。
const WIND_MAX_MPS := 12.0

var _dust: CPUParticles3D
var _field: ForceField3D
var _wind: AudioStreamPlayer
var _play: AudioStreamGeneratorPlayback
var _rng := RandomNumberGenerator.new()
var _cam: Node3D
var _t := 0.0
var _gust := 0.5
var _lp1 := 0.0
var _lp2 := 0.0
var _phase := 0.0
var _strength := 0.10
var _wind_db := -50.0

## 由 main 在换层后调用。def 是本层定义，cam 是玩家相机。
func setup(def: Dictionary, cam: Node3D) -> void:
	_cam = cam
	_strength = clampf(float(def.get("wind", 0.10)), 0.0, 1.0)
	_wind_db = lerpf(-58.0, -22.0, _strength)
	_build_field()
	_build_dust(cam)
	_build_wind()
	# 阵风初值随机，别每层都从同一个相位开始
	_rng.randomize()
	_t = _rng.randf() * 100.0

## 风力场：介质是空气，按迎风面积给刚体施加阻力。
## 力场跟着相机走，形状是无限的，位置只用于距离剔除。
func _build_field() -> void:
	_field = ForceField3D.new()
	_field.name = "WindField"
	_field.mode = ForceField3D.Mode.DRAG
	_field.shape = ForceField3D.Shape.INFINITE
	_field.medium_density = 1.225
	_field.drag_coefficient = 1.15
	# 两条周期互质的正弦叠成阵风，听不出循环
	_field.gust_amp = 0.30
	_field.gust_period = 7.3
	_field.gust_amp2 = 0.12
	_field.gust_period2 = 2.9
	_field.affect_group = &"wind_bodies"
	_field.max_distance = 16.0
	add_child(_field)

## 无风层留一百来颗在灯柱下慢慢沉，风大的层加到九百颗满屋飞。
func _dust_amount() -> int:
	return int(round(lerpf(float(DUST_AMOUNT_MIN), float(DUST_AMOUNT_MAX),
		pow(_strength, 0.75))))

## 尘的飘速。用 1.8 次方：弱风段几乎不动，强风段才真的"跟着风跑"。
func _dust_speed() -> float:
	return 0.015 + WIND_MAX_MPS * pow(_strength, 1.8) * 0.55

func _build_dust(cam: Node3D) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.80, 0.77, 0.70, 0.36)
	mat.disable_receive_shadows = true
	# 软圆点：纯色 quad 的四个硬角在近处就是一片"纸屑"，飘在空中的灰
	# 看起来像孤立的雾片。用径向渐变把边缘羽化掉，单个粒子才像雾点。
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 32
	tex.height = 32
	mat.albedo_texture = tex
	var quad := QuadMesh.new()
	quad.size = Vector2(0.020, 0.020)
	quad.material = mat

	var sp := _dust_speed()
	_dust = CPUParticles3D.new()
	_dust.name = "Dust"
	_dust.amount = _dust_amount()
	_dust.lifetime = 16.0
	_dust.preprocess = 10.0
	_dust.local_coords = false
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_dust.emission_box_extents = DUST_BOX
	_dust.direction = Vector3(1.0, 0.06, 0.32)
	_dust.spread = 26.0
	_dust.initial_velocity_min = sp * 0.55
	_dust.initial_velocity_max = sp
	_dust.gravity = Vector3(0.012, -0.010, 0.004)
	_dust.scale_amount_min = 0.5
	_dust.scale_amount_max = 1.7
	_dust.mesh = quad
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.emitting = true
	add_child(_dust)
	_dust.global_position = cam.global_position if cam != null else global_position

func _build_wind() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = WIND_MIX
	gen.buffer_length = 0.12
	_wind = AudioStreamPlayer.new()
	_wind.name = "Wind"
	_wind.stream = gen
	_wind.bus = &"Ambience"
	_wind.volume_db = -80.0
	add_child(_wind)
	_wind.play()
	_play = _wind.get_stream_playback() as AudioStreamGeneratorPlayback

func _process(delta: float) -> void:
	_t += delta
	_update_gust()
	_update_field()
	if _dust != null and is_instance_valid(_dust):
		# 盒子中心压到相机下方：真实的浮尘贴地更浓，飘在视线正中的
		# 那几片最显眼。中心不低于 1 米，蹲下时盒子才不会整个埋进地板。
		var c := _cam_pos()
		_dust.global_position = Vector3(c.x, maxf(c.y - 0.55, 1.0), c.z)
		# 风向跟着阵风摆一点，尘才会一会儿往左、一会儿往右
		var sway := sin(_t * 0.13) * 0.35 + sin(_t * 0.047) * 0.25
		_dust.direction = Vector3(cos(sway), 0.05, sin(sway) * 0.55 + 0.20).normalized()
		# 尘速也跟着阵风走：风"呼"起来的时候，满屋的灰明显跑得快
		var sp := _dust_speed() * lerpf(0.45, 1.35, _gust)
		_dust.initial_velocity_min = sp * 0.55
		_dust.initial_velocity_max = sp
	_fill_wind()

## 把风力等级翻译成力场参数。阵风由力场自己调，这里只给基础流速与风向。
func _update_field() -> void:
	if _field == null or not is_instance_valid(_field):
		return
	# 力场跟着相机走：形状无限，位置只影响距离剔除
	_field.global_position = _cam_pos()
	if _strength <= 0.001:
		_field.flow = Vector3.ZERO
		_field.turbulence = 0.0
		return
	var sway := sin(_t * 0.13) * 0.35 + sin(_t * 0.047) * 0.25
	var dir := Vector3(cos(sway), 0.04, sin(sway) * 0.55 + 0.20).normalized()
	_field.flow = dir * (WIND_MAX_MPS * _strength)
	_field.turbulence = 0.05 + 0.70 * _strength

## 阵风：两条不同周期的正弦叠出一个不重复的强弱曲线，再压一点随机抖动。
func _update_gust() -> void:
	var g := 0.5 + 0.34 * sin(_t * 0.21) + 0.16 * sin(_t * 0.071 + 1.7)
	_gust = clampf(g, 0.0, 1.0)
	if _wind != null:
		var db := _wind_db + lerpf(-7.0, 3.0, _gust)
		# 无风层不出声：只留极轻的环境底噪
		if _strength < 0.06:
			db = -80.0
		_wind.volume_db = lerpf(_wind.volume_db, db, 0.08)

func _cam_pos() -> Vector3:
	var p = get_tree().get_first_node_in_group("player")
	if p is Node3D:
		return (p as Node3D).global_position + Vector3(0, 1.2, 0)
	return global_position

func _fill_wind() -> void:
	if _play == null:
		return
	var n := _play.get_frames_available()
	if n <= 0:
		return
	# 阵风越强，低通的截止越开：风"呼"起来的时候高频也多一点
	var k1 := lerpf(0.020, 0.060, _gust)
	var k2 := lerpf(0.010, 0.026, _gust)
	var amp := lerpf(0.18, 1.0, _gust) * _strength
	var buf := PackedVector2Array()
	buf.resize(n)
	var sr := WIND_MIX
	for i in range(n):
		var w := _rng.randf() * 2.0 - 1.0
		_lp1 += (w - _lp1) * k1
		_lp2 += (_lp1 - _lp2) * k2
		# 低频主体 + 一点点随阵风移动的"口哨"
		var body := _lp2 * 4.2
		_phase += TAU * (180.0 + 120.0 * _gust) / sr
		if _phase > TAU:
			_phase -= TAU
		var whistle := sin(_phase) * 0.020 * _gust
		var s := (body + whistle) * amp
		buf[i] = Vector2(s, s)
	_play.push_buffer(buf)
