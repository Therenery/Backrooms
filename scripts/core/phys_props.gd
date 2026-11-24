extends RefCounted
class_name PhysProps
## 物品物理属性表：质量、迎风面积、摩擦、弹性。
##
## 外观归 ItemVisual（网格、材质、撞击声），物理归这里。分开的理由：
## 力场是通用的，它只关心"这东西多重、迎风面多大、多滑"，不关心它长什么样。
## 以后加水、爆炸冲击波、引力井，读的都是同一张表。
##
## 数值按真实量级估：装满的保温杯 0.55 kg，拉杆箱 4 kg，一张报纸 30 g。
## 没有精确值的按同类取中位数。迎风面积用"侧投影"的量级，不追求精确——
## 力场分档看的是数量级，风能把纸吹飞、吹不动保险箱，这就够了。

## 按 shape 兜底。每项：[质量 kg, 迎风面积 m², 摩擦, 弹性]
const BY_SHAPE := {
	"box": [0.35, 0.030, 0.62, 0.06],
	"bottle": [0.50, 0.022, 0.35, 0.18],
	"thermos": [0.55, 0.026, 0.40, 0.14],
	"can": [0.35, 0.016, 0.30, 0.22],
	"tool": [0.40, 0.020, 0.55, 0.08],
	"knife": [0.15, 0.008, 0.45, 0.10],
	"key": [0.03, 0.002, 0.30, 0.25],
	"coin": [0.01, 0.001, 0.25, 0.30],
	"device": [0.30, 0.014, 0.50, 0.10],
	"flat": [0.006, 0.018, 0.55, 0.04],
	"pen": [0.015, 0.002, 0.40, 0.10],
	"spray": [0.40, 0.020, 0.42, 0.14],
	"clock": [0.30, 0.020, 0.50, 0.10],
	"battery": [0.023, 0.002, 0.40, 0.20],
	"paper": [0.005, 0.012, 0.60, 0.02],
	"news": [0.030, 0.085, 0.55, 0.02],
	"butt": [0.002, 0.0008, 0.50, 0.05],
}

## 逐个覆盖：只列跟形状默认值差得多的。碎屑的五个 id 也在这里，
## 免得 PhysProps 反过来依赖 ItemVisual 的 JUNK 表。
const BY_ID := {
	# ---- 饮品：容器自重 + 内容物 ----
	"almond": [0.55, 0.026, 0.40, 0.14],
	"super_almond": [0.55, 0.026, 0.40, 0.14],
	"thermos_almond": [0.55, 0.026, 0.40, 0.14],
	"thermos": [0.55, 0.026, 0.40, 0.14],
	"cashew": [0.20, 0.012, 0.34, 0.18],
	"liquid_pain": [0.30, 0.014, 0.34, 0.18],
	"lucky_soy": [0.35, 0.016, 0.34, 0.18],
	"alcohol": [0.50, 0.020, 0.34, 0.18],
	"water_bottle": [0.50, 0.020, 0.34, 0.18],
	"huoxiang": [0.30, 0.014, 0.34, 0.18],
	"gasoline": [2.50, 0.050, 0.32, 0.16],
	# ---- 容器与箱包 ----
	"suitcase": [4.00, 0.200, 0.58, 0.05],
	"backpack": [1.20, 0.120, 0.66, 0.04],
	"satchel": [0.90, 0.100, 0.66, 0.04],
	"waist_bag": [0.50, 0.060, 0.66, 0.04],
	"wallet": [0.12, 0.010, 0.58, 0.06],
	"crafting_kit": [1.20, 0.060, 0.62, 0.06],
	"paint_can": [0.80, 0.030, 0.30, 0.22],
	"fire_ext": [5.00, 0.060, 0.48, 0.10],
	# ---- 工具与器材 ----
	"fire_axe": [2.00, 0.035, 0.52, 0.08],
	"laptop": [1.80, 0.060, 0.52, 0.08],
	"radio": [1.00, 0.040, 0.50, 0.10],
	"smiler_spray": [0.35, 0.018, 0.42, 0.14],
	"squirt": [0.40, 0.020, 0.42, 0.14],
	"spray_red": [0.40, 0.020, 0.42, 0.14],
	"spray_blue": [0.40, 0.020, 0.42, 0.14],
	"lighter": [0.02, 0.0015, 0.45, 0.16],
	"glowstick": [0.03, 0.002, 0.40, 0.18],
	"chalk": [0.01, 0.001, 0.55, 0.06],
	"marker": [0.02, 0.0015, 0.45, 0.10],
	"pen": [0.015, 0.002, 0.40, 0.10],
	"ink": [0.30, 0.014, 0.38, 0.14],
	# ---- 耗材与杂料 ----
	"firesalt": [0.25, 0.015, 0.60, 0.04],
	"royal": [0.40, 0.018, 0.60, 0.04],
	"gunpowder": [0.50, 0.020, 0.58, 0.05],
	"dynamite": [0.60, 0.020, 0.50, 0.08],
	"almond_bomb": [0.40, 0.016, 0.30, 0.22],
	"blasting_cap": [0.01, 0.001, 0.40, 0.20],
	"nails": [0.40, 0.010, 0.32, 0.18],
	"bandage": [0.06, 0.008, 0.60, 0.04],
	"cloth": [0.30, 0.028, 0.62, 0.04],
	"toilet_paper": [0.15, 0.030, 0.62, 0.04],
	"plastic": [0.05, 0.020, 0.48, 0.12],
	"electronics": [0.15, 0.012, 0.50, 0.10],
	"wood": [0.80, 0.045, 0.58, 0.10],
	"ration": [0.20, 0.012, 0.42, 0.14],
	# ---- 电子设备 ----
	"phone": [0.20, 0.006, 0.48, 0.12],
	"tablet": [0.50, 0.030, 0.48, 0.10],
	"backos": [0.30, 0.014, 0.50, 0.10],
	"obj93": [0.40, 0.018, 0.50, 0.10],
	"alarm_clock": [0.30, 0.016, 0.48, 0.12],
	"alarm_clock_battery": [0.023, 0.002, 0.40, 0.20],
	"battery_aa": [0.023, 0.002, 0.40, 0.20],
	# ---- 钥匙与零碎 ----
	"level_key": [0.03, 0.002, 0.30, 0.25],
	"house_keys": [0.05, 0.003, 0.30, 0.25],
	"presses": [0.01, 0.001, 0.25, 0.30],
	"paper_crane": [0.003, 0.010, 0.60, 0.02],
	"notebook_item": [0.30, 0.020, 0.58, 0.04],
	"paper_pen": [0.006, 0.018, 0.55, 0.04],
	"paper_note": [0.005, 0.015, 0.58, 0.04],
	"sticky_note": [0.003, 0.008, 0.60, 0.03],
	# ---- 果实 ----
	"fruit": [0.15, 0.008, 0.55, 0.12],
	"warpberries": [0.06, 0.004, 0.55, 0.10],
	# ---- 碎屑层五件 ----
	"paper_ball": [0.005, 0.012, 0.60, 0.02],
	"news_old": [0.030, 0.085, 0.55, 0.02],
	"can_empty": [0.015, 0.010, 0.28, 0.28],
	"bottle_empty": [0.030, 0.012, 0.32, 0.22],
	"cig_butt": [0.002, 0.0008, 0.50, 0.05],
}

## 查一件物品的四项属性。id 没登记就按 shape 兜底，shape 也没登记按 box。
static func of(id: String) -> Array:
	if BY_ID.has(id):
		return BY_ID[id]
	var sh := str(Items.get_def(id).get("shape", "box"))
	return BY_SHAPE.get(sh, BY_SHAPE["box"])

static func mass(id: String) -> float:
	return float(of(id)[0])

static func drag_area(id: String) -> float:
	return float(of(id)[1])

static func friction(id: String) -> float:
	return float(of(id)[2])

static func bounce(id: String) -> float:
	return float(of(id)[3])

## 重力加速度。力场算静摩擦阈值、冲量模块算"推不推得动"，用的都是这个。
const GRAVITY := 9.81

## 重心高度比：重心离地高度 / 物品高度。0.5 就是几何中心。
## 只列跟 0.5 差得多的——装液的容器重心被内容物拉到下半截，
## 箱包因为轮子和底部配重也偏下；纸片、薄板这类不用列。
const COM_RATIO := {
	"almond": 0.36, "super_almond": 0.36, "thermos_almond": 0.36,
	"water": 0.42, "juice": 0.42, "milk": 0.42, "soda": 0.40,
	"bottle_empty": 0.46, "can_empty": 0.46,
	"suitcase": 0.34, "backpack": 0.40, "satchel": 0.42, "waist_bag": 0.45,
	"tool": 0.40, "spray": 0.38,
}

static func com_ratio(id: String) -> float:
	return float(COM_RATIO.get(id, 0.5))

## 擦过时的动量传递效率。脚不是正面撞上去的，大部分动量被腿吸收，
## 只有一小部分进了物品。
const PUSH_K := 0.30
## 静摩擦判据的时间窗（秒）。冲量推不过这么长一段时间里的摩擦力，
## 东西就纹丝不动——走过一张便签不该把它掀起来。
const PUSH_DT := 0.04

## 一次侧向撞击给刚体的冲量与力矩。
##
## 玩家走过踢到、怪物撞到、爆炸的推力都走这一个函数，不再各写一套
## "给个固定速度"。模型就三行：
##   1. 冲量 J = m·v·k，v 是撞击面（脚、身体、冲击波）的水平速度；
##   2. J 小于 μmg·dt 时返回空——静摩擦吃掉了，东西不动；
##   3. 力矩 τ = r × J，r 是"接触点 - 重心"的高度差。踢在重心上方才翻得动，
##      踢在重心下方只会把东西往地上压、贴着地面滑。
##
## 返回 {impulse: Vector3, torque: Vector3, strength: float}。
## strength 是速度增量 m/s，调用方拿它决定音量和特效强度。
static func impact(m: float, mu: float, height: float, com_h: float,
		hit_h: float, v: float, dir: Vector3) -> Dictionary:
	# 平放的东西脚是踩上去、不是撞上去的，水平动量传得少得多：
	# 走路蹭过一张便签和正面踢到一个易拉罐不是一回事。
	var k := PUSH_K * (0.35 if height < 0.05 else 1.0)
	var j := maxf(m, 0.001) * maxf(v, 0.0) * k
	if j < mu * maxf(m, 0.001) * GRAVITY * PUSH_DT:
		return {}
	var d := Vector3(dir.x, 0.0, dir.z)
	if d.length_squared() < 0.0001:
		d = Vector3.FORWARD
	d = d.normalized()
	# 接触点不会高过物品本身：脚背 9cm 高，踩一张 2mm 的便签就是踩在顶面上
	var lever := clampf(hit_h, 0.0, maxf(height, 0.0)) - com_h
	var torque := Vector3.ZERO
	if absf(lever) > 0.004:
		torque = Vector3(d.z, 0.0, -d.x) * (j * lever)
	return {"impulse": d * j, "torque": torque, "strength": j / maxf(m, 0.001)}
