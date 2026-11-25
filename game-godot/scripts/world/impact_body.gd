extends RigidBody3D
class_name ImpactBody
## 可被撞、被踢、被炸飞的刚体基类。
##
## 掉落物、可破坏道具、被掀翻的家具、实体尸体都继承这个：
## 质量 / 迎风面积 / 摩擦 / 重心来自 PhysProps，冲量与力矩来自 PhysProps.impact，
## 感知玩家走近的 Touch 区按自身包围盒自动配。
##
## 子类只需要做三件事：
##   1. 建好 mesh 后调 setup_body(包围盒)；
##   2. 重写 impact_sound() / impact_db() 决定撞出什么声；
##   3. 想额外响应（碎玻璃、掉血、喊叫）就重写 on_hit(strength)。
##
## 碰撞层默认 LAYER_PICKUP：玩家的交互射线能打到它，玩家自己的 collision_mask
## 不含这一层，所以它不会挡路。碰撞掩码只要 LAYER_WORLD：地板托住它，
## 它不跟别的刚体互撞——一堆刚体互相挤会抖，视觉上得不偿失。
##
## 超过 HEAVY_MASS 的大件例外：额外占 LAYER_PICKUP_HEAVY，掩码也加上这一层，
## 于是大件之间能互撞——箱子能叠、拉杆箱能并排靠住。小件仍然只碰世界。

## 超过这个质量算大件，参与掉落物之间的碰撞。
const HEAVY_MASS := 2.0
## 接触冲量换算成速度增量，超过这个值才出声（m/s）。
## 静置支撑冲量只有 g·dt ≈ 0.16，滑动的摩擦冲量不到 0.1，都在这条线下面。
const IMPACT_MIN := 0.75
## 撞击声冷却（秒）。落地弹跳、被推着蹭墙，一秒里能撞五六下，全放出来像卡带。
const IMPACT_CD := 0.12

## PhysProps 的查表键。掉落物用物品 id，家具用 shape 名。
@export var prop_id := ""
## 迎风面积 m²。力场直接按这个属性名读；wind_area() 拿不到包围盒时才用它。
var drag_area := 0.02
## 静摩擦系数，力场用它算"推不推得动"的阈值。
var static_friction := 0.6
## 被撞过。碎屑层靠这个判断能不能降回批量渲染。
var knocked := false
## 被风或别的力推动过。同上。
var moved := false
## 静置时的高度（底面到顶面）。
var rest_y := 0.07
## 原点以上到顶面的距离（刚体原点在几何中心，所以是半高）。
var top_y := 0.035

## mesh 在刚体局部、**以原点为中心**的包围盒。刚体旋转后按它重算 top_y。
var _local_box := AABB()
var _home := Vector3.ZERO
var _has_home := false
## 撞击声冷却计时，play_impact 里扣。
var _impact_cd := 0.0

func _ready() -> void:
	collision_layer = Geom.LAYER_PICKUP
	collision_mask = Geom.LAYER_WORLD
	can_sleep = true
	# 接触监视：撞地、撞墙、砸在别的箱子上都要出声。求解器给的接触冲量
	# 换算成速度增量，就是这一下的实际撞击强度，比在 body_entered 里读
	# velocity 准——信号发出时速度已经被这次碰撞改过了。
	contact_monitor = true
	max_contacts_reported = 2
	add_to_group("wind_bodies")
	var t := get_node_or_null("Touch") as Area3D
	if t != null:
		t.collision_layer = 0
		t.collision_mask = Geom.LAYER_PLAYER
		t.monitoring = true
		t.monitorable = false
		if not t.body_entered.is_connected(_on_touch):
			t.body_entered.connect(_on_touch)

## 子类钩子：有身体走进感知区。默认什么都不做。
func _on_touch(_body: Node3D) -> void:
	pass

## 按包围盒配质量、重心、碰撞盒、感知区。子类建好 mesh 后调一次。
## box 是 mesh 在刚体局部空间的 AABB，**原点在几何中心**。
##
## 原点必须在中心，不能放在底面：刚体绕原点转，原点在底面时碰撞盒整体
## 偏在原点上方，物品一被碰歪，盒子的一角就沉进地板，求解器每帧把它顶
## 出来，东西就在原地无规则地转、跳。原点居中之后，盒子怎么转都是绕
## 自己的中心，接触面稳定。
func setup_body(box: AABB) -> void:
	_local_box = box
	rest_y = box.size.y
	top_y = box.size.y * 0.5
	var props := PhysProps.of(prop_id)
	mass = maxf(float(props[0]), 0.002)
	drag_area = float(props[1])
	static_friction = float(props[2])
	# 大件之间互撞：箱子叠箱子、拉杆箱并排靠住都靠这一层。
	# 小件不加：一堆纸团易拉罐互相挤只会抖，堆叠收益远小于视觉代价。
	if mass >= HEAVY_MASS:
		collision_layer = Geom.LAYER_PICKUP | Geom.LAYER_PICKUP_HEAVY
		collision_mask = Geom.LAYER_WORLD | Geom.LAYER_PICKUP_HEAVY
	var pm := PhysicsMaterial.new()
	pm.friction = float(props[2])
	pm.bounce = float(props[3])
	physics_material_override = pm
	# 阻尼压得比较重：风一停就很快稳住，不会在地上滑出十几米
	linear_damp = 1.5
	angular_damp = 2.2
	# 重心放在几何中心。以前按 com_ratio 往下偏一点，想让装液的容器
	# 立着不容易倒；但重心偏移是**局部**的，跟着物体一起转——瓶子躺倒后
	# 那个偏移变成水平方向，重力就一直给它一个力矩，东西在地上自己打转，
	# 永远睡不着。真实液体会流到最低处，不会这么偏。
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_AUTO
	# 碰撞盒贴合实际尺寸。场景里那颗固定大球是 Area 的感知范围，
	# 拿来做刚体碰撞会让东西浮在地面上方半米，风一吹就飘。
	var cs := get_node_or_null("BodyShape") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "BodyShape"
		add_child(cs)
	# 碰撞盒最小 2 cm。纸片、烟头、硬币按真实厚度（1~3 mm）建盒，求解器
	# 在毫米级的接触面上算不准，会原地抖。
	var hs := Vector3(maxf(box.size.x, 0.02), maxf(box.size.y, 0.02), maxf(box.size.z, 0.02))
	var bs := BoxShape3D.new()
	bs.size = hs
	cs.shape = bs
	cs.position = box.get_center()
	# 感知区也按自身尺寸给：走过一张便签时脚离它还有半米，不该触发"碰倒"。
	var ts := get_node_or_null("Touch/TouchShape") as CollisionShape3D
	if ts != null:
		var touch := SphereShape3D.new()
		touch.radius = maxf(box.size.length() * 0.5 + 0.05, 0.10)
		ts.shape = touch

## 被撞。dir 是撞击方向（只取水平分量），v 是撞击面的速度 m/s，
## hit_h 是接触点离地高度。返回这一下的速度增量；返回 0 表示静摩擦吃掉了。
func take_hit(dir: Vector3, v: float, hit_h := 0.14) -> float:
	var m := maxf(mass, 0.002)
	var h := _local_box.size.y
	var com_h := h * PhysProps.com_ratio(prop_id)
	var r := PhysProps.impact(m, static_friction, h, com_h, hit_h, v, dir)
	if r.is_empty():
		return 0.0
	knocked = true
	apply_central_impulse(r["impulse"])
	var tq: Vector3 = r["torque"]
	if tq.length_squared() > 0.0:
		apply_torque_impulse(tq)
	sleeping = false
	var s := float(r["strength"])
	on_hit(s)
	return s

## 子类钩子：被撞之后的额外反应（碎玻璃、掉血、喊叫）。默认什么都不做。
func on_hit(_strength: float) -> void:
	pass

## 沿世界方向 dir 看过去，这件东西的迎风投影面积 m²。
##
## 固定 drag_area 算出来的力跟朝向无关：一张报纸平铺和立着受的风力一样大，
## 风一吹连躺在桌上的都飞。按包围盒三个面的投影加权才是对的：
## 正对风向的那一面贡献全部面积，侧着的贡献接近零。
func wind_area(dir: Vector3) -> float:
	if _local_box.size.length_squared() < 0.000001:
		return drag_area
	var d := dir.normalized()
	if d.length_squared() < 0.5:
		return drag_area
	var ld := (global_transform.basis.inverse() * d).normalized()
	var s := _local_box.size
	var area := absf(ld.x) * s.y * s.z + absf(ld.y) * s.x * s.z + absf(ld.z) * s.x * s.y
	# 薄片贴地时风只能带走贴着地表的那层气流，面积压一截。
	# 判据用厚度，不用重心高度：立着的保温杯重心也低，但它该吃满面积。
	var ground_k := 1.0
	if s.y < 0.06:
		ground_k = lerpf(0.35, 1.0, s.y / 0.06)
	return maxf(area * ground_k, 0.00002)

## 风压中心相对重心的力臂（世界坐标）。几何中心和重心不重合时，
## 风吹在几何中心上就会产生绕重心的力矩：薄板、立着的瓶子会自己转。
func wind_arm() -> Vector3:
	if _local_box.size.length_squared() < 0.000001:
		return Vector3.ZERO
	var geo := _local_box.get_center()
	var arm := geo - center_of_mass
	if arm.length_squared() < 0.000001:
		return Vector3.ZERO
	return global_transform.basis * arm

## 撞出什么声。默认软物；金属、玻璃各自重写。
func impact_sound() -> String:
	return "impact/soft_1"

func impact_db() -> float:
	return -9.0

## 按强度播放撞击声：轻碰几乎没声，一脚踢飞才按满音量。
## 冷却在函数内部：所有出声路径（玩家踢、落地、撞墙、砸在别的箱子上）共用。
func play_impact(strength: float) -> void:
	var att := clampf(inverse_lerp(0.18, 1.10, strength), 0.0, 1.0)
	if att <= 0.02:
		return
	if _impact_cd > 0.0:
		return
	_impact_cd = IMPACT_CD
	Audio.play_world(impact_sound(), global_position,
		impact_db() + linear_to_db(att), randf_range(0.92, 1.12))

## 读求解器这一帧的接触冲量。冲量除以质量就是速度增量，也就是"这一下撞得多重"。
## 只有醒着的刚体会被积分，睡着的东西不花这笔开销。
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var n := state.get_contact_count()
	if n <= 0:
		return
	var m := maxf(mass, 0.002)
	var best := 0.0
	for i in n:
		var s := state.get_contact_impulse(i).length() / m
		if s > best:
			best = s
	if best < IMPACT_MIN:
		return
	play_impact(best)

func _physics_process(delta: float) -> void:
	if _impact_cd > 0.0:
		_impact_cd -= delta
	if not _has_home:
		return
	# 掉出世界（生成在没地板的空块里）：放回原处。直接 queue_free 会被
	# 碎屑层当成"被捡走"，那件东西就永远从地上消失了。
	if global_position.y < -30.0:
		global_position = _home + Vector3(0, 0.15, 0)
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		return
	# 被风、被玩家、被爆炸挪过位置：标记下来，碎屑层不再把它塞回批量渲染
	if not moved and global_position.distance_squared_to(_home) > 0.09:
		moved = true
