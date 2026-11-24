extends Node3D
class_name ForceField3D
## 通用力场。
##
## 一个力场只回答两件事：这片空间里的介质往哪个方向、多快地流
## （velocity_at），以及穿过这里的物体该受多大的力（force_on）。
## 风是它的一种用法；水流、爆炸冲击波、引力井、传送带都是同一套参数换个配置。
##
## 三种作用方式：
##   DRAG   介质速度场 + 阻力。物体相对介质运动才受力，跟着介质跑起来后
##          相对速度变小、受力自然衰减。风和水最写实的模型，也是唯一
##          需要"迎风面积"的模式。
##   ACCEL  直接给加速度，与质量无关。重力、浮力、传送带。
##   RADIAL 沿径向推或拉，强度随距离衰减。radial_power 选指数：
##          1 是 1/r（爆炸超压的经验衰减），2 是 1/r²（引力井、静电场）。
##
## 力场自己不碰物理引擎，只算数；_physics_process 统一施加给组内刚体。
## 非刚体（玩家、粒子、碎屑）可以自己调 velocity_at() 采样介质流速。
##
## 施力阈值：算出来连摩擦都克服不了的力直接跳过，刚体才能保持休眠。
## 风大的层里几十件东西同时受力是正常的，但风小的层不该把整块地的刚体
## 全都叫醒——那样光是物理求解就能吃掉一帧。

enum Shape { BOX, SPHERE, CYLINDER, INFINITE }
enum Mode { DRAG, ACCEL, RADIAL }

## 标准重力加速度 m/s²。引擎自己会给刚体施加重力（ProjectSettings 的
## physics/3d/default_gravity），这里只用它算静摩擦阈值：
## 推力小于 μ·m·g 时物体根本不会动，不该把它唤醒。
## ACCEL 模式想做"抵消重力"的上升气流，配 accel = Vector3(0, GRAVITY, 0)。
const GRAVITY := 9.81

@export var shape: Shape = Shape.BOX
## BOX 用半长；SPHERE 用 x 当半径；CYLINDER 用 x 当半径、y 当半高。
@export var extents := Vector3(10.0, 4.0, 10.0)
@export var mode: Mode = Mode.DRAG

## DRAG：介质密度 kg/m³。空气 1.225，水 1000。
@export var medium_density := 1.225
## DRAG：阻力系数。平板约 1.2，圆柱约 1.0，球约 0.47。
@export var drag_coefficient := 1.15
## DRAG：介质流速 m/s。
@export var flow := Vector3(3.0, 0.0, 0.0)
## ACCEL：加速度 m/s²。
@export var accel := Vector3.ZERO
## RADIAL：正数往外推，负数往里吸。
@export var radial_strength := 0.0
## RADIAL 的距离衰减指数：1 是 1/r（爆炸超压的经验衰减），2 是 1/r²（引力、静电场）。
## 近处截断到 0.5 米，免得贴脸时除出天文数字。
@export var radial_power := 1.0

## 阵风：在基础流速上叠两条慢正弦，周期错开才不会听出循环。
## 幅度是 flow 长度的比例，0 表示恒定流。
@export var gust_amp := 0.0
@export var gust_period := 7.0
@export var gust_amp2 := 0.0
@export var gust_period2 := 2.7
## 湍流：方向的随机抖动，单位 m/s。三个不同频率叠起来，看不出周期。
@export var turbulence := 0.0
## 距离衰减：0 不衰减；1 到边界线性归零；2 平方衰减。
@export var falloff := 0.0
## 只作用于这个组里的刚体。
@export var affect_group := &"wind_bodies"
## 超过这个距离直接跳过，省得遍历整张图。
@export var max_distance := 18.0
## 静摩擦系数的兜底下限。实际阈值用刚体自己的 friction：
## 推力小于 μ·m·g 就跳过，不唤醒。刚体 friction 为 0 时用这个下限兜住，
## 否则一点点风就能把整块地的东西全叫醒。
@export var min_friction := 0.15

var _t := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	# 初值随机：同一层重进两次，阵风不该从同一个相位开始
	_t = _rng.randf() * 1000.0

func _physics_process(delta: float) -> void:
	_t += delta
	if mode == Mode.ACCEL and accel == Vector3.ZERO:
		return
	if mode == Mode.RADIAL and is_zero_approx(radial_strength):
		return
	if mode == Mode.DRAG and flow == Vector3.ZERO and turbulence <= 0.0:
		return
	var bodies := get_tree().get_nodes_in_group(affect_group)
	if bodies.is_empty():
		return
	var origin := global_position
	var far := max_distance * max_distance
	for b in bodies:
		if not (b is RigidBody3D) or not is_instance_valid(b):
			continue
		var rb := b as RigidBody3D
		if rb.global_position.distance_squared_to(origin) > far:
			continue
		# 迎风面积按相对风向算：平铺的报纸和立着受的风力差一个量级
		var v_rel := velocity_at(rb.global_position) - rb.linear_velocity
		var area := _drag_area(rb, v_rel)
		var f := force_on(rb.global_position, rb.mass, area, rb.linear_velocity)
		var mag := f.length()
		if mag < 0.000001:
			continue
		# 静摩擦：推不过 μmg 的力不施加。apply_central_force 会把刚体唤醒，
		# 几十件东西被一阵不足半牛顿的风反复叫醒，物理求解白烧。
		var mu := min_friction
		var mu_v = rb.get("static_friction")
		if mu_v != null:
			mu = maxf(float(mu_v), min_friction)
		var thresh := rb.mass * GRAVITY * mu
		if mag < thresh:
			continue
		rb.sleeping = false
		rb.apply_central_force(f)
		# 风压中心不在重心上就产生力矩：薄板打旋、立着的瓶子被吹倒都靠这个。
		# 力矩同样要过阈值，否则一根羽毛也会被转醒。
		if mode == Mode.DRAG and rb.has_method("wind_arm"):
			var arm: Vector3 = rb.call("wind_arm")
			if arm.length_squared() > 0.000001:
				var tq := arm.cross(f)
				if tq.length() > thresh * 0.02:
					rb.apply_torque(tq)

## 一次性冲击波。爆炸用这个：持续力会把东西一路吹到墙上贴住，
## 冲击波只该推一下，之后交给摩擦和阻尼。
##
## impulse_time 是等效作用时长（秒）。真实冲击波是毫秒级，但按几毫秒
## 折算出来的初速度根本看不见，取几十毫秒才像样。
func pulse(impulse_time := 0.06) -> void:
	if not is_inside_tree():
		return
	var bodies := get_tree().get_nodes_in_group(affect_group)
	if bodies.is_empty():
		return
	var origin := global_position
	var far := max_distance * max_distance
	for b in bodies:
		if not (b is RigidBody3D) or not is_instance_valid(b):
			continue
		var rb := b as RigidBody3D
		if rb.global_position.distance_squared_to(origin) > far:
			continue
		var v_rel := velocity_at(rb.global_position) - rb.linear_velocity
		var area := _drag_area(rb, v_rel)
		var f := force_on(rb.global_position, rb.mass, area, rb.linear_velocity)
		if f.length_squared() < 0.000001:
			continue
		# 冲量打在几何中心而不是重心上：立着的东西会被掀翻，平放的只滑。
		var arm := Vector3.ZERO
		if rb.has_method("wind_arm"):
			arm = rb.call("wind_arm")
		rb.sleeping = false
		rb.apply_impulse(f * impulse_time, arm)

## 介质在某个世界坐标处的流速。玩家、粒子、碎屑想被风吹，调这个。
func velocity_at(pos: Vector3) -> Vector3:
	var w := _weight(pos)
	if w <= 0.0:
		return Vector3.ZERO
	var g := 1.0
	if gust_amp > 0.0:
		g += gust_amp * sin(_t * TAU / maxf(gust_period, 0.1))
	if gust_amp2 > 0.0:
		g += gust_amp2 * sin(_t * TAU / maxf(gust_period2, 0.1) + 1.7)
	g = maxf(g, 0.0)
	var v := flow * g
	if turbulence > 0.0:
		# 三个互质的角频率，叠加后肉眼找不出周期
		var tb := Vector3(
			sin(_t * 1.31 + pos.z * 0.7) + sin(_t * 0.43 + pos.x * 0.3) * 0.6,
			sin(_t * 0.87 + pos.x * 0.5) * 0.35,
			sin(_t * 1.07 + pos.x * 0.6) + sin(_t * 0.37 + pos.z * 0.4) * 0.6)
		v += tb * turbulence
	return v * w

## 一个质量 mass、迎风面积 area、速度 body_vel 的物体在这里受多大的力。
func force_on(pos: Vector3, mass: float, area: float, body_vel := Vector3.ZERO) -> Vector3:
	var w := _weight(pos)
	if w <= 0.0:
		return Vector3.ZERO
	match mode:
		Mode.DRAG:
			var v_rel := velocity_at(pos) - body_vel
			var sp := v_rel.length()
			if sp < 0.0001:
				return Vector3.ZERO
			# F = ½·ρ·Cd·A·|v|·v，方向沿相对速度
			return v_rel * (0.5 * medium_density * drag_coefficient * maxf(area, 0.00005) * sp)
		Mode.ACCEL:
			return accel * mass * w
		Mode.RADIAL:
			var d := pos - global_position
			var dist := d.length()
			if dist < 0.001:
				return Vector3.ZERO
			# 衰减指数可选：爆炸用 1/r，引力井用 1/r²
			var atten := 1.0 / pow(maxf(dist, 0.5), maxf(radial_power, 0.0))
			return d / dist * radial_strength * mass * w * atten
	return Vector3.ZERO

## 刚体的迎风面积。优先按包围盒和相对风向算投影，没有 wind_area() 才退回固定值。
func _drag_area(b: RigidBody3D, dir := Vector3.ZERO) -> float:
	if dir.length_squared() > 0.000001 and b.has_method("wind_area"):
		return float(b.call("wind_area", dir))
	var v = b.get("drag_area")
	if v != null:
		return float(v)
	return 0.02

## 这个点在力场里的强度权重。形状之外返回 0。
func _weight(pos: Vector3) -> float:
	var p := to_local(pos)
	var d := 0.0
	match shape:
		Shape.BOX:
			var e := extents
			if absf(p.x) > e.x or absf(p.y) > e.y or absf(p.z) > e.z:
				return 0.0
			d = maxf(absf(p.x) / maxf(e.x, 0.001),
				maxf(absf(p.y) / maxf(e.y, 0.001), absf(p.z) / maxf(e.z, 0.001)))
		Shape.SPHERE:
			var r := extents.x
			var l := p.length()
			if l > r:
				return 0.0
			d = l / maxf(r, 0.001)
		Shape.CYLINDER:
			if absf(p.y) > extents.y:
				return 0.0
			var rr := Vector2(p.x, p.z).length()
			if rr > extents.x:
				return 0.0
			d = maxf(rr / maxf(extents.x, 0.001), absf(p.y) / maxf(extents.y, 0.001))
		Shape.INFINITE:
			d = 0.0
	if falloff <= 0.0:
		return 1.0
	return pow(clampf(1.0 - d, 0.0, 1.0), falloff)
