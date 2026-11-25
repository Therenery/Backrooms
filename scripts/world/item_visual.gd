extends RefCounted
## 世界里"能捡的东西"共用的外观表。
##
## 碎屑层（chunk_detail 用 MultiMesh 批量画）和掉落物（pickup.gd 的独立节点）
## 都从这里取网格、材质和静置姿态。同一件东西在远处和近处长得完全一样，
## 玩家走近、它从批量渲染升格成实体节点时，画面不会跳。
##
## 尺寸按真实物件给：易拉罐半径 33mm、玻璃瓶 240mm 高、烟蒂 75mm 长。
## 网格一律是程序化的，没有贴图依赖，随便撒多少都不吃显存。

class_name ItemVisual

const MDB := preload("res://scripts/world/models.gd")
const PP := preload("res://scripts/core/phys_props.gd")

## 握持判定。按现实量级分三档，不按物品 id 硬编码——
## 以后加新物品只要在 PhysProps 里填了质量，这里自动跟着走。
enum Grip { ONE, TWO, NONE }

## 单手能稳拿的长度上限：45 cm。再长就转不开身，得两只手。
const GRIP_ONE_LEN := 0.45
## 左右手各自的力量上限（kg）。惯用手比非惯用手强一档。
## 13kg 大约是满满一桶 12L 水；9kg 是一整箱罐头。
## 同一件东西可能右手能单手提、左手只能双手抱——差的是手，不是东西。
const HAND_ONE_MASS_L := 9.0
const HAND_ONE_MASS_R := 13.0
## 双手抱的上限：两只手一起发力，按单手力量之和再打九折——
## 抱在胸前腰背吃不上力，比两手各拎一件要弱一点。约 19.8kg。
## 超过这个重量就只能背着、拖着，或者绕开。
const GRIP_TWO_MASS := (HAND_ONE_MASS_L + HAND_ONE_MASS_R) * 0.9
const GRIP_TWO_LEN := 0.90

## 这件东西用某只手拿要几只手。side：-1 左手、1 右手、0 取较强的那只手。
## extra_mass 是容器里内容物的重量：装满东西的背包会从单手升到双手，
## 再重就只能背在身上。
##
## 质量取 Items.mass_of，和负重减速用同一份数据。PhysProps 里的质量是
## 刚体物理参数（掉落、堆叠手感），和"这件东西多重"不是一回事。
##
## 尺寸用**程序化网格**的 AABB，不用真模型：真模型里有"一整摞便签本"
## （notepads 1.10m）、"摊开的活页本"这类不是单件尺寸的东西，按它们算
## 会把一张便签判成搬不动。程序化网格本来就是按单件真实尺寸设计的。
static func grip_for_hand(id: String, side: int, extra_mass := 0.0) -> int:
	var m := Items.mass_of(id) + extra_mass
	var s: Vector3 = mesh_for(id).get_aabb().size
	var l := maxf(s.x, maxf(s.y, s.z))
	if m > GRIP_TWO_MASS or l > GRIP_TWO_LEN:
		return Grip.NONE
	var one := HAND_ONE_MASS_L if side < 0 else HAND_ONE_MASS_R
	if m > one or l > GRIP_ONE_LEN:
		return Grip.TWO
	return Grip.ONE

## 物品 id -> ModelsDB 逻辑名。
##
## 程序化图元拼出来的网格远看没问题，拿到手里放大三倍就露馅：
## 棱数不够、倒角没有、材质是纯色。这些物件在 assets/models 下有现成的
## CC0 写实模型，手持和地上的实体掉落物优先用真模型，找不到才退回程序化网格。
##
## 碎屑层（chunk_detail 的 MultiMesh）仍然只用 mesh_for —— MultiMesh 吃不了
## 节点树，而且远处几厘米大的杂物本来也看不出精度差别。
const MODEL_MAP := {
	"knife": "knife",                  # 鱼刀 21.6cm
	"fire_axe": "axe",                 # 木斧 63.2cm
	"lighter": "blend_lighter",        # 复古打火机 8.2cm
	"fire_ext": "extinguisher",        # 灭火器 65.9cm
	"notebook_item": "blend_notebook", # 活页本 58.4cm（手持时再缩）
	"alarm_clock": "wall_clock2",      # 圆钟 32cm
	"alarm_clock_battery": "wall_clock2",
	"laptop": "laptop",                # 打开的笔记本 65cm（缩到 35cm）
	"suitcase": "prop_suitcase",       # 复古行李箱
	"crafting_kit": "toolbox",         # 金属工具箱 40cm
	"tool": "wrench",                  # 兜底：其余 tool 形状当扳手
	# 保温瓶系列共用一只复古钢瓶模型：杏仁水、超级杏仁水、空瓶、装水后的瓶
	"almond": "prop_thermos",
	"super_almond": "prop_thermos",
	"thermos": "prop_thermos",
	"thermos_almond": "prop_thermos",
	# 瓶罐类：拿在手里是透明 PET 瓶 / 玻璃酒瓶 / 易拉罐，不再是纯色圆柱。
	# 2026-11-24 换成 Sketchfab 的透明塑料水瓶，不再借用保温杯。
	"water_bottle": "sf_water_bottle",
	"bottle_empty": "sf_water_bottle",
	"alcohol": "wine_bottles_01",
	"lucky_soy": "wine_bottles_01",
	"can_empty": "sf_soda_can",
	"ration": "russian_food_cans_01",
	"bandage": "sf_bandage",
	# ---- 2026-11-24 接入的 Sketchfab 道具（CC-BY 4.0，署名见 CREDITS.md）----
	"house_keys": "sf_keys",
	"level_key": "sf_keys",
	"radio": "sf_walkie",
	"glowstick": "sf_glowstick",
	"tablet": "sf_tablet",
	"backpack": "sf_backpack",
}

## 真模型的原始朝向和程序化网格不一定一致，这里把它们的长轴掰到同一套约定上：
## 刀、笔、斧这类"握在手里"的长条，长轴走 Z；打火机、本子这类平放的走 X/Z 平躺。
## 不修正的话鱼刀会竖在手里像一根钉子。
const MODEL_ROT := {
	# 鱼刀原始就是竖着的、宽面朝 Z，正好对着镜头，不用转。
	# 斧头的宽面法线朝 X，绕 Y 转 90 度才看得到斧刃。
	"axe": Vector3(0.0, 90.0, 0.0),
	# 活页本合上那本平躺、封面朝 +Y，绕 X 转 90 度把封面立起来对着镜头。
	"blend_notebook": Vector3(90.0, 0.0, 0.0),
	# 钥匙串原始平摊在 XZ 平面（面朝 +Y），立起来让钥匙面朝镜头。
	"sf_keys": Vector3(90.0, 0.0, 0.0),
	# 平板原始平放、屏幕朝 +Y，同样立起来正对镜头。
	"sf_tablet": Vector3(90.0, 0.0, 0.0),
}

## 有些 glTF 把好几个变体摆在一起：行李箱是两只并排（x 差 0.9 米），
## 活页本是一本摊开 + 一本合上。手持只该拿一只，否则画面上凭空多出一个。
## 值是要保留的那一层子节点的名字前缀。
const MODEL_VARIANT := {
	"prop_suitcase": "vintage_suitcase_01",
	"blend_notebook": "binder_notebook_closed",
	# 酒瓶一格里摆了四支，罐头一格里摆了两罐加一盒盐：手持只能拿一支。
	"wine_bottles_01": "wine_bottles_01_bordeaux",
	"russian_food_cans_01": "russian_food_cans_01_can_fish",
}

## 有真模型的名字；没有返回空串。
static func model_name(id: String) -> String:
	var n := str(MODEL_MAP.get(id, ""))
	if n == "":
		return ""
	if not MDB.has(n):
		return ""
	return n

## 手持 / 掉落物实体用：优先返回真模型节点，没有则返回套好手持材质的 MeshInstance3D。
##
## 真模型自带贴图，不能再套 held_item.gdshader（unshaded 会把贴图全丢掉）。
## for_held 为真时把材质复制一份、轻微压暗、关掉投影；地上的掉落物保持原样，
## 让它正常吃场景光和投影。
static func make_body(id: String, for_held := true) -> Node3D:
	var mn := model_name(id)
	if mn != "":
		var info: Dictionary = MDB.spawn(mn)
		var m: Node3D = info.get("node", null)
		if m != null:
			var holder := Node3D.new()
			holder.name = "Model"
			var box: AABB = info["aabb"]
			# 多变体模型先剪掉多余的，再按剩下的重算包围盒。
			var variant := str(MODEL_VARIANT.get(mn, ""))
			if variant != "":
				_keep_variant(m, variant)
				box = _aabb_of(m)
			# 把模型包围盒的中心挪到原点，调用方只管整体缩放和摆放。
			# 朝向修正放在中间一层 pivot 上：holder 自己的 rotation 留给
			# player._update_held 按形状覆盖（刀要露刀身、纸片要翻向镜头），
			# 直接写在 holder 上会被那边一句 rotation_degrees = ... 冲掉。
			m.position = -box.get_center()
			var rot: Vector3 = MODEL_ROT.get(mn, Vector3.ZERO)
			if rot != Vector3.ZERO:
				var pivot := Node3D.new()
				pivot.name = "Pivot"
				pivot.rotation_degrees = rot
				pivot.add_child(m)
				holder.add_child(pivot)
				box = _rot_box(box, Basis.from_euler(rot * (PI / 180.0)))
			else:
				holder.add_child(m)
			if for_held:
				# 只压一点点。压多了在暖黄的走廊里整件东西会糊成黑影。
				_dim_materials(m, 0.92)
				_no_shadow(m)
			holder.set_meta("aabb", box)
			holder.set_meta("real_model", true)
			return holder
	# 瓶装水是透明塑料瓶：奶白瓶身 + 淡蓝标签 + 蓝盖，三块颜色靠三个 MeshInstance 拼，
	# 一个网格套一个材质画不出标签和瓶盖。
	# 杏仁水按 Wiki 设定走不锈钢保温瓶（thermos 形状），不在这里。
	if id == "water_bottle":
		return _plastic_bottle_body(for_held)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh_for(id)
	mi.material_override = held_material(id)
	mi.set_meta("aabb", mi.mesh.get_aabb())
	return mi

## 只保留名字以 prefix 开头的直接子节点，其余摘掉。
## 用于一个 glTF 里并排放着好几个变体的情况（行李箱两只、活页本摊开+合上）。
static func _keep_variant(root: Node3D, prefix: String) -> void:
	for c in root.get_children():
		if not str(c.name).begins_with(prefix):
			root.remove_child(c)
			c.queue_free()

## 递归求一组网格在 root 本地空间的合并包围盒。
static func _aabb_of(root: Node3D) -> AABB:
	var res := AABB()
	var first := true
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != root:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var a: AABB = xf * mi.mesh.get_aabb()
		if first:
			res = a
			first = false
		else:
			res = res.merge(a)
	return res

## 轴对齐盒绕原点转 90° 整数倍后重新求轴对齐盒
static func _rot_box(box: AABB, b: Basis) -> AABB:
	var c := box.get_center()
	var h := box.size * 0.5
	var res := AABB()
	var first := true
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var p: Vector3 = b * (c + Vector3(h.x * sx, h.y * sy, h.z * sz))
				if first:
					res = AABB(p, Vector3.ZERO)
					first = false
				else:
					res = res.expand(p)
	return res

## 真模型的材质在场景灯下会过曝（L0 环境光 0.7 + 顶灯），
## 复制一份把 albedo 压暗、自发光关掉。贴图、法线、粗糙度全部保留。
static func _dim_materials(n: Node, k: float) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			for i in range(mesh.get_surface_count()):
				var src: Material = mi.get_active_material(i)
				if src == null:
					continue
				var dup = src.duplicate()
				if dup is BaseMaterial3D:
					var b := dup as BaseMaterial3D
					var c := b.albedo_color
					b.albedo_color = Color(c.r * k, c.g * k, c.b * k, c.a)
					b.emission_enabled = false
				mi.set_surface_override_material(i, dup)
	for c in n.get_children():
		_dim_materials(c, k)

## 手持物不投影：投影会落在玩家自己身上，看着像东西悬在半空。
static func _no_shadow(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_no_shadow(c)

## 散落杂物：物品 id -> 形状种类。
## 这些 id 在 items_db 里同样有定义（能捡、能堆叠、能丢），外观尺寸以这里为准，
## 保证碎屑层画出来的和玩家捡到手里的是同一个东西。
const JUNK := {
	"paper_ball": "paper",
	"can_empty": "can",
	"bottle_empty": "bottle",
	"news_old": "news",
	"cig_butt": "butt",
}

static var _meshes := {}
static var _mats := {}

static func mesh_for(id: String) -> Mesh:
	if _meshes.has(id):
		return _meshes[id]
	var m := _build_mesh(id)
	_meshes[id] = m
	return m

static func mat_for(id: String) -> Material:
	if _mats.has(id):
		return _mats[id]
	var m := _build_mat(id)
	_mats[id] = m
	return m

## 手持物专用材质：走 held_item.gdshader，自己算明暗，不吃场景灯。
## 场景灯没法逐层排除（cull_mask 默认全开），所以不能靠"给它单独一层"解决过曝。
static var _held_shader: Shader

static func held_material(id: String) -> ShaderMaterial:
	var base := mat_for(id) as StandardMaterial3D
	var col := Color(0.8, 0.8, 0.8)
	var rough := 0.70
	var metal := 0.10
	if base != null:
		col = base.albedo_color
		rough = base.roughness
		metal = base.metallic
	return held_material_raw(col, rough, metal)

## 指定颜色的手持材质。杏仁水这种多色拼装件每块单独给色。
static func held_material_raw(col: Color, rough: float, metal: float) -> ShaderMaterial:
	if _held_shader == null:
		_held_shader = load("res://assets/shaders/held_item.gdshader") as Shader
	var m := ShaderMaterial.new()
	m.shader = _held_shader
	m.set_shader_parameter("albedo", col)
	m.set_shader_parameter("roughness", clampf(rough, 0.0, 1.0))
	m.set_shader_parameter("metallic", clampf(metal, 0.0, 1.0))
	return m

## 静置姿态。钥匙、手机这类扁东西要躺下，其余直立。
static func basis_for(id: String) -> Basis:
	if JUNK.has(id):
		return Basis.IDENTITY
	match str(Items.get_def(id).get("shape", "box")):
		"key":
			return Basis(Vector3.BACK, PI * 0.5)
		"device":
			return Basis(Vector3.RIGHT, PI * 0.5)
	return Basis.IDENTITY

## 静置时原点该抬多高（让包围盒底面正好贴地）。标签、光源的位置都从这里算。
static func rest_y(id: String) -> float:
	var box: AABB = Transform3D(basis_for(id), Vector3.ZERO) * mesh_for(id).get_aabb()
	return box.end.y

## 姿态的不稳定度权重。物品落到地上最终会停在"重心最低、支撑面最大"的那个面上，
## 但落地时的撞击会把一部分姿态顶到不那么稳的面上。用 E = 重心高 / 支撑半宽
## 当作不稳定度（也就是倾覆角的余切），按 exp(-K·E) 抽一个朝上轴：
##   · 细高的保温杯 E(立)=3.0、E(躺)=0.33，几乎总是躺倒，偶尔立着；
##   · 扁平的报纸 E(平铺)=0.04、E(立)=37，永远平铺；
##   · 球状的纸团三轴一样，各方向均等。
## 这比按物品种类拍脑袋准得多，而且加新物品不用再改表。
const POSE_K := 0.9
## 主姿态定好之后再歪一点，像是被丢下的而不是摆上去的（弧度，约 5.7°）。
const POSE_TILT := 0.10

## 随机静置姿态。按包围盒三个轴的尺寸算出各朝上轴的稳定程度，抽一个主姿态，
## 再随机水平朝向、叠一点小倾斜。
##
## 碎屑层（chunk_detail._pose）和掉落物（pickup.configure）共用这一份：
## 同一件东西在远处批量渲染和近处实体化时，姿态算法完全一致，画面不会跳。
static func settle_basis(id: String, rng: RandomNumberGenerator = null) -> Basis:
	var mesh: Mesh = mesh_for(id)
	var base_b: Basis = basis_for(id)
	var s: Vector3 = (Transform3D(base_b, Vector3.ZERO) * mesh.get_aabb()).size
	# 三个候选：把局部 +X / +Y / +Z 转到世界朝上
	var cands := [
		Basis(Vector3.BACK, PI * 0.5),
		Basis.IDENTITY,
		Basis(Vector3.RIGHT, -PI * 0.5),
	]
	var w := PackedFloat32Array()
	var total := 0.0
	for i in range(3):
		var h := s[i]
		var a := s[(i + 1) % 3]
		var b := s[(i + 2) % 3]
		# 重心高 / 支撑半宽。支撑面取另外两轴里窄的那条边——绕着它才容易翻。
		var e := h / maxf(minf(a, b), 0.002)
		var wi := exp(-POSE_K * e)
		w.append(wi)
		total += wi
	var pick := (rng.randf() if rng != null else randf()) * total
	var basis := Basis.IDENTITY
	for i in range(3):
		pick -= w[i]
		if pick <= 0.0:
			basis = cands[i]
			break
	# 水平朝向随机，再绕一条随机水平轴歪一点点
	var yaw := (rng.randf() if rng != null else randf()) * TAU
	var ang := (rng.randf() if rng != null else randf()) * TAU
	var tilt := (rng.randf_range(-POSE_TILT, POSE_TILT) if rng != null
		else randf_range(-POSE_TILT, POSE_TILT))
	basis = Basis(Vector3.UP, yaw) * basis
	basis = Basis(Vector3(cos(ang), 0.0, sin(ang)), tilt) * basis
	# 返回的是"刚体姿态"，不含 basis_for。调用方自己叠静置朝向：
	# 碎屑层直接乘上去（MultiMesh 没有额外变换层），掉落物留给 mesh 自己乘。
	return basis

## 静置姿态下，包围盒最低点到原点的距离（正数）。摆到地面上时把这个值当 y。
## 用最低点而不是最高点：拉杆箱、口粮盒这类包围盒不对称的物件，
## 按最高点摆会悬空两三厘米。
static func ground_offset(id: String, basis: Basis) -> float:
	var box: AABB = Transform3D(basis, Vector3.ZERO) * mesh_for(id).get_aabb()
	return -box.position.y

## 这件东西撞到地上该是什么声。碰倒、扔出去落地、砸碎都走这一张表。
##
## 只有三套采样（玻璃 / 金属 / 软物），所以关键是**归对材质**：
## 杏仁水的容器是不锈钢保温杯，不是玻璃瓶——掉在地上是"当"的一声，
## 按外形猜成玻璃就会叮一下，一听就假。
static func impact_sound(id: String) -> String:
	# 散落杂物先按种类判：空的玻璃瓶、铝罐、纸团
	var junk := str(JUNK.get(id, ""))
	if junk == "bottle":
		return "impact/glass_1"
	if junk == "can":
		return "impact/metal_1"
	if junk != "":
		return "impact/soft_1"
	match str(Items.get_def(id).get("shape", "box")):
		"thermos", "can", "spray", "battery", "coin", "tool", "knife", "clock", "key":
			# 保温杯、易拉罐、喷雾罐、电池、硬币、扳手、刀、闹钟、钥匙：全是金属
			return "impact/metal_1"
		"bottle":
			# 玻璃瓶
			return "impact/glass_1"
	# 纸盒、塑料、布料、纸片：闷响
	return "impact/soft_1"

## 撞击时该出多响（dB）。保温杯是空心的薄壁钢，比一把刀响得多；
## 纸团几乎没有声音。全是负值——走过踢到是背景音，不该盖过脚步。
static func impact_db(id: String) -> float:
	match impact_sound(id):
		"impact/metal_1":
			return -4.0
		"impact/glass_1":
			return -3.0
	return -9.0

static func _build_mesh(id: String) -> Mesh:
	var special := _special_mesh(id)
	if special != null:
		return special
	var junk := str(JUNK.get(id, ""))
	if junk != "":
		return _junk_mesh(junk)
	match str(Items.get_def(id).get("shape", "box")):
		"flat":
			return _flat_mesh(id)
		"bottle":
			return _bottle_mesh()
		"thermos":
			return _thermos_mesh()
		"spray":
			return _spray_mesh()
		"knife":
			return _knife_mesh()
		"pen":
			return _pen_mesh()
		"clock":
			return _clock_mesh()
		"battery":
			return _battery_mesh()
		"can":
			return _can_mesh(id)
		"key":
			return _key_mesh()
		"device":
			return _phone_mesh()
		"coin":
			var o := CylinderMesh.new()
			o.top_radius = 0.090
			o.bottom_radius = 0.090
			o.height = 0.02
			return o
		"tool":
			return _tool_mesh(id)
	var box := BoxMesh.new()
	box.size = Vector3(0.20, 0.14, 0.20)
	return box

## flat 形状原本五件全是同一张 22×31cm 的薄板——纸鹤、笔记本、便签拿在手里
## 都是同一块白卡片。这里按 id 分开；没列到的才是"一张纸条"。
static func _flat_mesh(id: String) -> Mesh:
	match id:
		"paper_crane":
			return _crane_mesh()
		"paper_pen":
			return _note_pen_mesh()
		"notebook_item":
			return _notebook_mesh()
		"sticky_note":
			return _sticky_mesh()
	return _note_mesh()

## 纸条：主片 + 一条翘起的折边。一整块薄板在暗处就是一张白卡片，
## 折一下才有"被揉过又摊平"的感觉。
static func _note_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := BoxMesh.new()
	a.size = Vector3(0.120, 0.003, 0.260)
	st.append_from(a, 0, Transform3D.IDENTITY)
	var b := BoxMesh.new()
	b.size = Vector3(0.120, 0.003, 0.048)
	st.append_from(b, 0, Transform3D(Basis(Vector3.RIGHT, 0.30), Vector3(0, 0.012, -0.116)))
	return st.commit()

## 幸运纸鹤：身体 + 两只外张的翼 + 斜伸的颈 + 上翘的尾。
## 五块薄板拼折痕，比一整片平板强得多——折纸的关键就是那几条棱。
static func _crane_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.055, 0.006, 0.105)
	st.append_from(body, 0, Transform3D(Basis(Vector3.RIGHT, 0.16), Vector3(0, 0.030, 0)))
	for sx in [-1.0, 1.0]:
		var wing := BoxMesh.new()
		wing.size = Vector3(0.085, 0.005, 0.070)
		var b := Basis(Vector3.BACK, sx * 0.42) * Basis(Vector3.RIGHT, -0.10)
		st.append_from(wing, 0, Transform3D(b, Vector3(sx * 0.052, 0.052, 0.004)))
	var neck := BoxMesh.new()
	neck.size = Vector3(0.020, 0.005, 0.070)
	st.append_from(neck, 0, Transform3D(Basis(Vector3.RIGHT, -0.55), Vector3(0, 0.058, -0.070)))
	var tail := BoxMesh.new()
	tail.size = Vector3(0.026, 0.005, 0.062)
	st.append_from(tail, 0, Transform3D(Basis(Vector3.RIGHT, 0.62), Vector3(0, 0.046, 0.062)))
	return st.commit()

## 纸和笔：15×21cm 的纸 + 斜压在上面的一支笔。
static func _note_pen_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sheet := BoxMesh.new()
	sheet.size = Vector3(0.150, 0.003, 0.210)
	st.append_from(sheet, 0, Transform3D.IDENTITY)
	st.append_from(_cyl(0.0055, 0.0055, 0.130, 8), 0,
		Transform3D(Basis(Vector3.BACK, 0.55), Vector3(0.020, 0.008, 0.010)))
	return st.commit()

## 笔记本：13×18cm、1.4cm 厚的本子 + 稍大的封面 + 书脊。
static func _notebook_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.130, 0.014, 0.180)
	st.append_from(body, 0, Transform3D.IDENTITY)
	var cover := BoxMesh.new()
	cover.size = Vector3(0.134, 0.004, 0.184)
	st.append_from(cover, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.009, 0)))
	var spine := BoxMesh.new()
	spine.size = Vector3(0.008, 0.018, 0.184)
	st.append_from(spine, 0, Transform3D(Basis.IDENTITY, Vector3(-0.067, 0, 0)))
	return st.commit()

## 便签纸：7.6cm 见方 + 一角翘起。粘性便签撕下来不会完全平整。
static func _sticky_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := BoxMesh.new()
	a.size = Vector3(0.076, 0.002, 0.076)
	st.append_from(a, 0, Transform3D.IDENTITY)
	var b := BoxMesh.new()
	b.size = Vector3(0.030, 0.002, 0.030)
	st.append_from(b, 0, Transform3D(Basis(Vector3.BACK, 0.28), Vector3(0.026, 0.006, -0.026)))
	return st.commit()

## 手机：机身 + 屏幕 + 听筒槽。纯方块拿在手里分不出正反面。
static func _phone_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.180, 0.280, 0.020)
	st.append_from(body, 0, Transform3D.IDENTITY)
	var screen := BoxMesh.new()
	screen.size = Vector3(0.160, 0.230, 0.002)
	st.append_from(screen, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.012, 0.011)))
	var ear := BoxMesh.new()
	ear.size = Vector3(0.048, 0.006, 0.002)
	st.append_from(ear, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.126, 0.011)))
	return st.commit()

## 钥匙：圆环头 + 杆 + 两段齿。一根方条分不出钥匙和铁片。
static func _key_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 环头：圆柱的轴从 Y 掰到 Z，立在 XZ 平面上
	var ring := _cyl(0.021, 0.021, 0.006, 12)
	st.append_from(ring, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.088, 0)))
	var shaft := BoxMesh.new()
	shaft.size = Vector3(0.010, 0.140, 0.006)
	st.append_from(shaft, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.008, 0)))
	for o in [Vector3(0.013, -0.040, 0), Vector3(0.013, -0.058, 0)]:
		var tooth := BoxMesh.new()
		tooth.size = Vector3(0.016, 0.008, 0.006)
		st.append_from(tooth, 0, Transform3D(Basis.IDENTITY, o))
	return st.commit()

## 扳手：手柄 + 一端的开口头。三块拼出 U 形开口，比整块方条好认。
static func _wrench_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var handle := BoxMesh.new()
	handle.size = Vector3(0.026, 0.190, 0.012)
	st.append_from(handle, 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.020, 0)))
	for sx in [-1.0, 1.0]:
		var jaw := BoxMesh.new()
		jaw.size = Vector3(0.014, 0.055, 0.012)
		st.append_from(jaw, 0, Transform3D(Basis.IDENTITY, Vector3(sx * 0.020, 0.098, 0)))
	var bridge := BoxMesh.new()
	bridge.size = Vector3(0.054, 0.014, 0.012)
	st.append_from(bridge, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.062, 0)))
	return st.commit()

## tool 形状的十件东西原本全走扳手网格——打火机、荧光棒、粉笔、灭火器、
## 对讲机、水枪、消防斧拿在手里长得一模一样，全是"一根带 U 形口的扁条"。
## 这里按 id 分到各自的轮廓；没列到的（真正的扳手类）才落回 _wrench_mesh。
static func _tool_mesh(id: String) -> Mesh:
	match id:
		"smiler_spray", "sprayer":
			# 驱笑剂、喷雾器：都是按压式罐子
			return _spray_mesh()
		"lighter":
			return _lighter_mesh()
		"glowstick":
			return _glow_mesh()
		"chalk":
			return _chalk_mesh()
		"marker":
			return _marker_mesh()
		"fire_ext":
			return _ext_mesh()
		"radio":
			return _radio_mesh()
		"squirt":
			return _squirt_mesh()
		"fire_axe":
			return _axe_mesh()
	return _wrench_mesh()

## 一次性打火机：扁机身 + 顶部护盖 + 侧面火轮。总高 8.6cm。
static func _lighter_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.026, 0.070, 0.014)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.006, 0)))
	var cap := BoxMesh.new()
	cap.size = Vector3(0.028, 0.014, 0.016)
	st.append_from(cap, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.036, 0)))
	var wheel := _cyl(0.006, 0.006, 0.012, 8)
	st.append_from(wheel, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.040, 0.010)))
	return st.commit()

## 荧光棒：一根 15cm 的细管，两头各一道端帽。
static func _glow_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(_cyl(0.009, 0.009, 0.150, 8), 0, Transform3D.IDENTITY)
	for sy in [-1.0, 1.0]:
		st.append_from(_cyl(0.0095, 0.0095, 0.008, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0, sy * 0.077, 0)))
	return st.commit()

## 多色粉笔：三根短六棱柱斜着并排。单根 7cm，看着像一截白棍。
static func _chalk_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spots := [
		[Vector3(-0.014, 0, 0.004), 0.10],
		[Vector3(0.002, 0, -0.006), -0.06],
		[Vector3(0.016, 0, 0.005), 0.16],
	]
	for s in spots:
		st.append_from(_cyl(0.010, 0.011, 0.068, 6), 0,
			Transform3D(Basis(Vector3.BACK, s[1]), s[0]))
	return st.commit()

## 马克笔：粗笔杆 + 笔帽 + 露出的笔头。比圆珠笔粗一倍，拿手里一眼能分开。
static func _marker_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(_cyl(0.0095, 0.0095, 0.115, 10), 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.008, 0)))
	st.append_from(_cyl(0.0105, 0.0105, 0.030, 10), 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.065, 0)))
	st.append_from(_cyl(0.0040, 0.0070, 0.010, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.070, 0)))
	return st.commit()

## 灭火器：30cm 的圆柱罐 + 收口肩部 + 阀门压把 + 一段垂下来的软管。
static func _ext_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.300
	var r := 0.052
	var body_h := h * 0.80
	var y0 := -h * 0.5
	st.append_from(_cyl(r, r, body_h, 14), 0, Transform3D(Basis.IDENTITY, Vector3(0, y0 + body_h * 0.5, 0)))
	st.append_from(_cyl(r * 0.45, r, h - body_h, 14), 0,
		Transform3D(Basis.IDENTITY, Vector3(0, y0 + body_h + (h - body_h) * 0.5, 0)))
	st.append_from(_cyl(0.016, 0.016, 0.030, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.5 + 0.010, 0)))
	var lever := BoxMesh.new()
	lever.size = Vector3(0.075, 0.010, 0.014)
	st.append_from(lever, 0, Transform3D(Basis.IDENTITY, Vector3(0.026, h * 0.5 + 0.026, 0)))
	var hose := _cyl(0.007, 0.007, 0.115, 6)
	st.append_from(hose, 0, Transform3D(Basis(Vector3.RIGHT, 0.24), Vector3(-0.050, y0 + body_h * 0.60, 0.030)))
	return st.commit()

## 对讲机：立式机身 + 一根天线 + 顶部旋钮 + 正面喇叭格。
static func _radio_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.056, 0.132, 0.030)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.006, 0)))
	st.append_from(_cyl(0.0035, 0.0035, 0.085, 6), 0, Transform3D(Basis.IDENTITY, Vector3(0.016, 0.090, 0)))
	st.append_from(_cyl(0.008, 0.008, 0.012, 8), 0, Transform3D(Basis.IDENTITY, Vector3(-0.014, 0.070, 0)))
	var grill := BoxMesh.new()
	grill.size = Vector3(0.042, 0.050, 0.004)
	st.append_from(grill, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.030, 0.016)))
	return st.commit()

## 超级水枪：横置枪管 + 枪身 + 下斜握把 + 顶部储水罐。
static func _squirt_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(_cyl(0.014, 0.016, 0.120, 10), 0,
		Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.028, -0.045)))
	var body := BoxMesh.new()
	body.size = Vector3(0.046, 0.048, 0.100)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.020, 0.010)))
	var grip := BoxMesh.new()
	grip.size = Vector3(0.036, 0.085, 0.032)
	st.append_from(grip, 0, Transform3D(Basis(Vector3.RIGHT, -0.28), Vector3(0, -0.045, 0.040)))
	st.append_from(_cyl(0.022, 0.022, 0.075, 10), 0,
		Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.062, 0.005)))
	return st.commit()

## 消防斧：34cm 木柄 + 斧头主体 + 薄斧刃 + 钝斧背。
static func _axe_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shaft := BoxMesh.new()
	shaft.size = Vector3(0.030, 0.340, 0.026)
	st.append_from(shaft, 0, Transform3D.IDENTITY)
	var head := BoxMesh.new()
	head.size = Vector3(0.075, 0.090, 0.026)
	st.append_from(head, 0, Transform3D(Basis.IDENTITY, Vector3(0.030, 0.140, 0)))
	var edge := BoxMesh.new()
	edge.size = Vector3(0.045, 0.110, 0.006)
	st.append_from(edge, 0, Transform3D(Basis.IDENTITY, Vector3(0.078, 0.140, 0)))
	var poll := BoxMesh.new()
	poll.size = Vector3(0.024, 0.060, 0.034)
	st.append_from(poll, 0, Transform3D(Basis.IDENTITY, Vector3(-0.014, 0.140, 0)))
	return st.commit()

## can 形状原本七件全是一个 16cm 粗、12cm 高的罐头——雷管和汽油桶一样粗。
## 这里按 id 分开；真正的易拉罐（can_empty）走 JUNK 表，不经过这里。
static func _can_mesh(id: String) -> Mesh:
	match id:
		"blasting_cap":
			return _blasting_cap_mesh()
		"dynamite":
			return _dynamite_mesh()
		"nails":
			return _nails_mesh()
		"paint_can":
			return _paint_can_mesh()
		"ink":
			return _ink_mesh()
		"gasoline":
			return _jerry_mesh()
		"almond_bomb":
			return _bomb_can_mesh()
	var c := CylinderMesh.new()
	c.top_radius = 0.080
	c.bottom_radius = 0.080
	c.height = 0.12
	return c

## 雷管：7cm 细管 + 端帽 + 两段弯出去的引线。
static func _blasting_cap_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(_cyl(0.0095, 0.0095, 0.068, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.010, 0)))
	st.append_from(_cyl(0.0105, 0.0105, 0.008, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.028, 0)))
	st.append_from(_cyl(0.0018, 0.0018, 0.045, 5), 0,
		Transform3D(Basis(Vector3.RIGHT, 0.55), Vector3(0.012, 0.048, 0.010)))
	st.append_from(_cyl(0.0018, 0.0018, 0.038, 5), 0,
		Transform3D(Basis(Vector3.BACK, -0.60), Vector3(0.030, 0.070, 0.018)))
	return st.commit()

## 炸药：三根 17cm 药卷捆在一起 + 两道箍。
static func _dynamite_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.019
	var h := 0.170
	for o in [Vector3(-0.020, 0, 0.012), Vector3(0.020, 0, 0.012), Vector3(0, 0, -0.022)]:
		st.append_from(_cyl(r, r, h, 10), 0, Transform3D(Basis.IDENTITY, o))
	for sy in [-0.045, 0.045]:
		st.append_from(_cyl(0.048, 0.048, 0.012, 12), 0, Transform3D(Basis.IDENTITY, Vector3(0, sy, 0)))
	return st.commit()

## 钉子：五根 6cm 铁钉散开平躺，各带一个钉帽。
static func _nails_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spots := [
		[Vector3(-0.020, 0, 0.008), 0.15],
		[Vector3(0.004, 0, -0.012), -0.22],
		[Vector3(0.022, 0, 0.014), 0.34],
		[Vector3(-0.006, 0, 0.024), -0.08],
		[Vector3(0.014, 0, -0.026), 0.26],
	]
	for s in spots:
		var b := Basis(Vector3.UP, s[1])
		var p: Vector3 = s[0]
		st.append_from(_cyl(0.0022, 0.0022, 0.060, 5), 0, Transform3D(b, p))
		st.append_from(_cyl(0.0045, 0.0045, 0.004, 6), 0, Transform3D(b, p + Vector3(0, 0.032, 0)))
	return st.commit()

## 油漆罐：13.5cm 圆柱 + 盖沿 + 两根斜撑起的提手。
static func _paint_can_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.135
	var r := 0.055
	st.append_from(_cyl(r, r, h, 14), 0, Transform3D.IDENTITY)
	st.append_from(_cyl(r * 0.94, r * 0.94, 0.010, 14), 0,
		Transform3D(Basis.IDENTITY, Vector3(0, h * 0.5 + 0.004, 0)))
	for sx in [-1.0, 1.0]:
		st.append_from(_cyl(0.0035, 0.0035, 0.100, 5), 0,
			Transform3D(Basis(Vector3.BACK, sx * 0.62), Vector3(sx * 0.024, h * 0.5 + 0.040, 0)))
	return st.commit()

## 墨水瓶：方瓶身 + 收颈 + 瓶盖。总高约 9cm。
static func _ink_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.048, 0.056, 0.048)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.010, 0)))
	st.append_from(_cyl(0.012, 0.014, 0.020, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.026, 0)))
	st.append_from(_cyl(0.013, 0.013, 0.016, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.044, 0)))
	return st.commit()

## 汽油桶：13×18×8cm 的扁桶 + 顶部注油口 + 一道横提手。
static func _jerry_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.130, 0.180, 0.082)
	st.append_from(body, 0, Transform3D.IDENTITY)
	st.append_from(_cyl(0.016, 0.016, 0.020, 8), 0, Transform3D(Basis.IDENTITY, Vector3(0.038, 0.098, 0)))
	var grip := BoxMesh.new()
	grip.size = Vector3(0.070, 0.014, 0.016)
	st.append_from(grip, 0, Transform3D(Basis.IDENTITY, Vector3(-0.016, 0.100, 0)))
	return st.commit()

## 杏仁水炸弹：12.5cm 易拉罐 + 顶盖 + 一根斜出去的引信。
static func _bomb_can_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.125
	var r := 0.040
	st.append_from(_cyl(r, r, h, 12), 0, Transform3D.IDENTITY)
	st.append_from(_cyl(r * 0.96, r * 0.96, 0.008, 12), 0,
		Transform3D(Basis.IDENTITY, Vector3(0, h * 0.5 + 0.003, 0)))
	st.append_from(_cyl(0.0030, 0.0030, 0.052, 5), 0,
		Transform3D(Basis(Vector3.BACK, 0.35), Vector3(0.014, h * 0.5 + 0.030, 0)))
	return st.commit()

## 圆柱的一个面（多段拼接用）
static func _cyl(top_r: float, bot_r: float, h: float, seg: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bot_r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c

## 瓶子：瓶身 + 肩 + 颈 + 盖四段拼起来。
## 一整根圆柱在暗处就是一个奶油色胶囊，收个口才认得出是瓶子。
## 原点在几何中心（Godot 图元都是这样），总高 0.30m，瓶身半径 7cm。
static func _bottle_mesh() -> ArrayMesh:
	var h := 0.30
	var r := 0.070
	var body_h := h * 0.62
	var sh_h := h * 0.20
	var neck_h := h * 0.11
	var cap_h := h - body_h - sh_h - neck_h
	var y0 := -h * 0.5
	var parts := [
		[_cyl(r, r * 1.02, body_h, 12), y0 + body_h * 0.5],
		[_cyl(r * 0.42, r, sh_h, 12), y0 + body_h + sh_h * 0.5],
		[_cyl(r * 0.40, r * 0.42, neck_h, 10), y0 + body_h + sh_h + neck_h * 0.5],
		[_cyl(r * 0.46, r * 0.46, cap_h, 10), y0 + h - cap_h * 0.5],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, Transform3D(Basis.IDENTITY, Vector3(0, p[1], 0)))
	return st.commit()

## 圆珠笔：一根 14cm 的细杆，笔尖收细一点。
static func _pen_mesh() -> ArrayMesh:
	var body := CylinderMesh.new()
	body.top_radius = 0.0055
	body.bottom_radius = 0.0055
	body.height = 0.125
	body.radial_segments = 8
	body.rings = 1
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0015
	tip.bottom_radius = 0.0055
	tip.height = 0.015
	tip.radial_segments = 8
	tip.rings = 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)))
	st.append_from(tip, 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.070, 0)))
	return st.commit()

## 手机充电头：白色方块 + 两根插脚 + 一截绕成两圈的线。
static func _charger_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.042, 0.032, 0.050)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.016, 0)))
	for sx in [-0.011, 0.011]:
		var pin := BoxMesh.new()
		pin.size = Vector3(0.004, 0.004, 0.020)
		st.append_from(pin, 0, Transform3D(Basis.IDENTITY, Vector3(sx, 0.016, -0.033)))
	for k in range(2):
		var ring := TorusMesh.new()
		ring.inner_radius = 0.030
		ring.outer_radius = 0.038
		st.append_from(ring, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5),
			Vector3(0, 0.004, 0.058 + float(k) * 0.013)))
	return st.commit()

## 小刀：刀身 + 刀柄，两段盒子拼起来，总长 0.21m。
static func _knife_mesh() -> ArrayMesh:
	var blade := BoxMesh.new()
	blade.size = Vector3(0.012, 0.026, 0.130)
	var grip := BoxMesh.new()
	grip.size = Vector3(0.018, 0.030, 0.080)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(blade, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.002, -0.040)))
	st.append_from(grip, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.062)))
	return st.commit()

## 喷漆罐：细长罐身 + 顶部一小截喷头。
static func _spray_mesh() -> ArrayMesh:
	var h := 0.19
	var r := 0.032
	var body_h := h * 0.86
	var y0 := -h * 0.5
	var parts := [
		[_cyl(r, r, body_h, 12), y0 + body_h * 0.5],
		[_cyl(r * 0.55, r * 0.9, h - body_h, 10), y0 + h - (h - body_h) * 0.5],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, Transform3D(Basis.IDENTITY, Vector3(0, p[1], 0)))
	return st.commit()

## 瓶装水：24cm 塑料瓶。瓶身淡蓝、腰上一圈标签、收肩、蓝盖。
## 拼成 Node3D 而不是单网格，是因为一块网格只能套一个材质，标签和瓶盖会跟着瓶身一起白掉。
static func _plastic_bottle_body(for_held: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "PlasticBottle"
	var parts := [
		[_cyl(0.036, 0.037, 0.185, 14), Vector3(0, -0.020, 0), Color(0.82, 0.90, 0.96), 0.26, 0.0],
		[_cyl(0.0385, 0.0385, 0.072, 14), Vector3(0, -0.018, 0), Color(0.90, 0.95, 1.0), 0.62, 0.0],
		[_cyl(0.020, 0.036, 0.030, 14), Vector3(0, 0.088, 0), Color(0.82, 0.90, 0.96), 0.32, 0.0],
		[_cyl(0.019, 0.020, 0.014, 12), Vector3(0, 0.110, 0), Color(0.90, 0.89, 0.85), 0.40, 0.0],
		[_cyl(0.021, 0.021, 0.024, 12), Vector3(0, 0.129, 0), Color(0.16, 0.36, 0.66), 0.38, 0.0],
	]
	for p in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = p[0]
		mi.position = p[1]
		if for_held:
			mi.material_override = held_material_raw(p[2], p[3], p[4])
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			var sm := StandardMaterial3D.new()
			sm.albedo_color = p[2]
			sm.roughness = p[3]
			sm.metallic = p[4]
			mi.material_override = sm
		root.add_child(mi)
	var box := AABB(Vector3(-0.0385, -0.1125, -0.0385), Vector3(0.077, 0.2535, 0.077))
	root.set_meta("aabb", box)
	return root

## 不锈钢真空保温杯：底座 + 直筒杯身 + 收肩 + 短颈 + 杯盖，总高约 26cm。
## 段数用 20：12 段在近处能看出棱面，钢面上会碎成一片片，不像拉丝钢。
## 底座和杯盖各留一道台阶，屏幕上才不是一根光溜溜的圆柱。
static func _thermos_mesh() -> ArrayMesh:
	var r := 0.042
	var base_h := 0.012
	var body_h := 0.194
	var shoulder_h := 0.020
	var neck_h := 0.010
	var cap_h := 0.026
	var h := base_h + body_h + shoulder_h + neck_h + cap_h
	var y0 := -h * 0.5
	var parts := [
		[_cyl(r * 1.03, r * 1.03, base_h, 20), y0 + base_h * 0.5],
		[_cyl(r, r, body_h, 20), y0 + base_h + body_h * 0.5],
		[_cyl(r * 0.74, r, shoulder_h, 20), y0 + base_h + body_h + shoulder_h * 0.5],
		[_cyl(r * 0.70, r * 0.70, neck_h, 20), y0 + base_h + body_h + shoulder_h + neck_h * 0.5],
		[_cyl(r * 0.76, r * 0.74, cap_h, 20), y0 + h - cap_h * 0.5],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, Transform3D(Basis.IDENTITY, Vector3(0, p[1], 0)))
	return st.commit()

## 闹钟：竖立的圆盘表身 + 顶上两只铃 + 底下一小块底座，总高约 0.20m。
## 表盘朝 +Z——捡起来看正面就是表，放地上也是正面朝外。
static func _clock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 表身：圆柱的轴从 Y 掰到 Z，立起来当表盘
	var body := _cyl(0.072, 0.072, 0.055, 14)
	st.append_from(body, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.086, 0)))
	# 两只铃：左右各一，压在表身上沿
	for sx in [-1.0, 1.0]:
		var bell := _cyl(0.024, 0.030, 0.030, 10)
		st.append_from(bell, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(sx * 0.046, 0.170, 0)))
	# 底座：让它在平面上能站住，别悬着
	var base := BoxMesh.new()
	base.size = Vector3(0.096, 0.016, 0.070)
	st.append_from(base, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.008, 0)))
	return st.commit()

## 五号电池：直径 14.5mm、长 50.5mm 的圆柱，正极那头收一个小凸台。
## 竖着放，和易拉罐一样一眼能分出来。
static func _battery_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := _cyl(0.0072, 0.0072, 0.048, 10)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.0255, 0)))
	var nub := _cyl(0.0034, 0.0034, 0.0025, 8)
	st.append_from(nub, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.0508, 0)))
	return st.commit()

static func _junk_mesh(kind: String) -> Mesh:
	match kind:
		"paper":
			return _paper_ball_mesh()
		"can":
			var c := CylinderMesh.new()
			c.top_radius = 0.033
			c.bottom_radius = 0.033
			c.height = 0.12
			c.radial_segments = 10
			c.rings = 1
			return c
		"bottle":
			return _junk_bottle_mesh()
		"news":
			var n := BoxMesh.new()
			n.size = Vector3(0.30, 0.008, 0.22)
			return n
		"butt":
			var t := CylinderMesh.new()
			t.top_radius = 0.004
			t.bottom_radius = 0.004
			t.height = 0.075
			t.radial_segments = 5
			t.rings = 1
			return t
	var box := BoxMesh.new()
	return box

## 纸团：一个被揉皱的球。
##
## 几何用 Sketchfab 的 crumpled_paper.glb（2048 面，作者 osamamon，CC BY 4.0），
## 褶皱比程序化球细一层。原始包围盒约 0.70m，缩到直径 9.2cm。
## 加载失败就退回程序化版本，不会因为资源缺失变回方块。
static var _paper_glb: ArrayMesh = null

static func _paper_ball_mesh() -> ArrayMesh:
	if _paper_glb != null:
		return _paper_glb
	var ps := load("res://assets/models/imported/crumpled_paper/crumpled_paper.glb") as PackedScene
	if ps != null:
		var inst := ps.instantiate()
		var mi := _find_mesh_instance(inst)
		if mi != null and mi.mesh != null:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.append_from(mi.mesh, 0, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.129), Vector3.ZERO))
			_paper_glb = st.commit()
		inst.free()
		if _paper_glb != null:
			return _paper_glb
	return _paper_ball_proc()

static func _find_mesh_instance(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r := _find_mesh_instance(c)
		if r != null:
			return r
	return null

## 程序化纸团：24×12 球 + 三层确定性噪声推顶点。
## 噪声按物体局部坐标算，同一份 mesh 每次启动完全一样
## （MultiMesh 逐实例只能共享一份网格，所以褶皱靠几何，不靠每件单独变形）。
static func _paper_ball_proc() -> ArrayMesh:
	var src := SphereMesh.new()
	src.radius = 0.046
	src.height = 0.092
	src.radial_segments = 24
	src.rings = 12
	var arr := src.get_mesh_arrays()
	var verts: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var big := FastNoiseLite.new()
	big.seed = 17
	big.frequency = 5.0
	var small := FastNoiseLite.new()
	small.seed = 29
	small.frequency = 14.0
	var crease := FastNoiseLite.new()
	crease.seed = 41
	crease.frequency = 9.0
	for i in range(verts.size()):
		var dir := verts[i].normalized()
		# 噪声输入用方向而不是位置：球面上不会因为顶点疏密产生采样差
		var k := 1.0
		k += 0.15 * big.get_noise_3dv(dir)
		k += 0.06 * small.get_noise_3dv(dir)
		# 折痕：噪声等值面附近压出一道沟，模拟纸被折叠后的硬棱
		var c := absf(crease.get_noise_3dv(dir))
		k -= 0.13 * pow(maxf(0.0, 1.0 - c * 2.2), 2.0)
		verts[i] = dir * (0.046 * clampf(k, 0.70, 1.32))
	# 位移之后原法线全错，用 SurfaceTool 重建。顶点会被复制展开，面数不变。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in idx:
		st.set_uv(uvs[i])
		st.add_vertex(verts[i])
	st.generate_normals()
	return st.commit()

## 地上的空玻璃瓶：24cm 高的旧瓶子，瓶身、肩、颈、口四段。
##
## 原来是一根 10 段圆柱，躺在地上就是一个深色胶囊。16 段圆周 + 收肩收口之后，
## 轮廓在暗处也能看出是瓶子；材质换成半透明脏玻璃（见 _junk_mat）。
static func _junk_bottle_mesh() -> ArrayMesh:
	var h := 0.24
	var r := 0.037
	var y0 := -h * 0.5
	var body_h := h * 0.60
	var sh_h := h * 0.20
	var neck_h := h * 0.14
	var lip_h := h - body_h - sh_h - neck_h
	var parts := [
		[_cyl(r, r * 1.02, body_h, 16), y0 + body_h * 0.5],
		[_cyl(r * 0.40, r, sh_h, 16), y0 + body_h + sh_h * 0.5],
		[_cyl(r * 0.36, r * 0.40, neck_h, 14), y0 + body_h + sh_h + neck_h * 0.5],
		[_cyl(r * 0.42, r * 0.40, lip_h, 14), y0 + h - lip_h * 0.5],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, Transform3D(Basis.IDENTITY, Vector3(0, p[1], 0)))
	return st.commit()

## 一部分杂物原本全退回同一个 0.20×0.14×0.20 的方块，十八件东西拿在手里
## 长得一模一样，玩家只看得见"一坨方块"。这里按 id 给几种常见轮廓：
## 粉末袋、布卷、箱包、果子、木板、薄片、铁皮盒、电路板。
## 尺寸仍按真实物件的量级，AABB 变了 rest_y 会自动跟着贴地。
static func _special_mesh(id: String) -> Mesh:
	match id:
		"firesalt", "gunpowder", "royal":
			return _pouch_mesh(0.17, 0.21, 0.10)
		"cloth", "bandage":
			return _roll_mesh(0.052, 0.17)
		"toilet_paper":
			return _roll_mesh(0.058, 0.12)
		"suitcase":
			return _case_mesh(0.34, 0.24, 0.12, true)
		"backpack", "satchel", "waist_bag":
			return _case_mesh(0.24, 0.28, 0.13, false)
		"charger":
			return _charger_mesh()
		"wallet":
			return _wallet_mesh()
		"fruit":
			return _fruit_mesh(0.072)
		"warpberries":
			return _berry_cluster()
		"wood":
			return _plank_mesh()
		"plastic":
			return _sheet_mesh()
		"ration":
			return _tin_mesh()
		"electronics":
			return _board_mesh()
		"crafting_kit":
			# 折叠工作台套件：带提手的木箱。之前没覆盖，退回 0.20×0.14×0.20
			# 的默认方块，拿在手里就是一块木头色方砖。
			return _case_mesh(0.28, 0.18, 0.22, true)
	return null

## 粉末袋：方底 + 收窄的袋口 + 一道封口折边。火盐、火药、皇家口粮共用。
static func _pouch_mesh(w: float, h: float, d: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(w, h * 0.80, d)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, -h * 0.10, 0)))
	var neck := BoxMesh.new()
	neck.size = Vector3(w * 0.60, h * 0.22, d * 0.70)
	st.append_from(neck, 0, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.38, 0)))
	var seam := BoxMesh.new()
	seam.size = Vector3(w * 0.72, h * 0.07, d * 0.82)
	st.append_from(seam, 0, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.50, 0)))
	return st.commit()

## 布卷：横放的圆柱 + 一小段松开的布头。布料、绷带、厕纸共用。
static func _roll_mesh(r: float, length: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := _cyl(r, r, length, 12)
	st.append_from(body, 0, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO))
	var flap := BoxMesh.new()
	flap.size = Vector3(length * 0.50, 0.006, r * 1.6)
	st.append_from(flap, 0, Transform3D(Basis.IDENTITY, Vector3(length * 0.06, -r * 0.92, r * 0.75)))
	return st.commit()

## 箱包：主体 + 上盖缝；拉杆箱加提手，背包/挎包/腰包加两条竖带。
static func _case_mesh(w: float, h: float, d: float, handle: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(w, h * 0.88, d)
	st.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0, -h * 0.06, 0)))
	var lid := BoxMesh.new()
	lid.size = Vector3(w * 1.02, h * 0.10, d * 1.02)
	st.append_from(lid, 0, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.44, 0)))
	if handle:
		for sx in [-1.0, 1.0]:
			var post := BoxMesh.new()
			post.size = Vector3(0.012, h * 0.10, 0.012)
			st.append_from(post, 0, Transform3D(Basis.IDENTITY, Vector3(sx * w * 0.16, h * 0.52, 0)))
		var bar := BoxMesh.new()
		bar.size = Vector3(w * 0.34, 0.012, 0.012)
		st.append_from(bar, 0, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.57, 0)))
	else:
		for sx in [-1.0, 1.0]:
			var strap := BoxMesh.new()
			strap.size = Vector3(w * 0.10, h * 0.86, d * 1.03)
			st.append_from(strap, 0, Transform3D(Basis.IDENTITY, Vector3(sx * w * 0.22, -h * 0.06, 0)))
	return st.commit()

## 钱包：薄片本体 + 一张露出来的卡。
static func _wallet_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.125, 0.092, 0.020)
	st.append_from(body, 0, Transform3D.IDENTITY)
	var card := BoxMesh.new()
	card.size = Vector3(0.100, 0.055, 0.002)
	st.append_from(card, 0, Transform3D(Basis(Vector3.RIGHT, -0.10), Vector3(0.0, 0.020, 0.012)))
	return st.commit()

static func _fruit_mesh(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := SphereMesh.new()
	body.radius = r
	body.height = r * 2.0
	body.radial_segments = 12
	body.rings = 6
	st.append_from(body, 0, Transform3D.IDENTITY)
	return st.commit()

## 扭曲莓：三颗挤成一小簇，单颗球看着像颗弹珠。
static func _berry_cluster() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for o in [Vector3(-0.030, 0.018, 0.010), Vector3(0.030, 0.014, -0.008), Vector3(0.002, 0.050, -0.020)]:
		var b := SphereMesh.new()
		b.radius = 0.030
		b.height = 0.060
		b.radial_segments = 10
		b.rings = 5
		st.append_from(b, 0, Transform3D(Basis.IDENTITY, o))
	return st.commit()

## 木料：两块错开的板子，别做成一整块方砖。
static func _plank_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := BoxMesh.new()
	a.size = Vector3(0.34, 0.026, 0.095)
	st.append_from(a, 0, Transform3D.IDENTITY)
	var b := BoxMesh.new()
	b.size = Vector3(0.30, 0.024, 0.085)
	st.append_from(b, 0, Transform3D(Basis(Vector3.UP, 0.18), Vector3(0.01, 0.026, 0.012)))
	return st.commit()

## 塑件：两片翘起来的薄板。
static func _sheet_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := BoxMesh.new()
	a.size = Vector3(0.18, 0.006, 0.14)
	st.append_from(a, 0, Transform3D(Basis(Vector3.RIGHT, 0.16), Vector3.ZERO))
	var b := BoxMesh.new()
	b.size = Vector3(0.14, 0.005, 0.11)
	st.append_from(b, 0, Transform3D(Basis(Vector3.RIGHT, -0.22) * Basis(Vector3.UP, 0.5), Vector3(0.02, 0.010, -0.01)))
	return st.commit()

## 压缩口粮：铁皮盒 + 一圈凸起的盖沿。
static func _tin_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.16, 0.048, 0.10)
	st.append_from(body, 0, Transform3D.IDENTITY)
	var rim := BoxMesh.new()
	rim.size = Vector3(0.165, 0.010, 0.105)
	st.append_from(rim, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.026, 0)))
	return st.commit()

## 电子元件：一块底板 + 三颗焊上去的元件。
static func _board_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var board := BoxMesh.new()
	board.size = Vector3(0.16, 0.010, 0.11)
	st.append_from(board, 0, Transform3D.IDENTITY)
	for o in [Vector3(-0.040, 0.012, 0.020), Vector3(0.030, 0.010, -0.020), Vector3(0.055, 0.008, 0.025)]:
		var chip := BoxMesh.new()
		chip.size = Vector3(0.028, 0.014, 0.022)
		st.append_from(chip, 0, Transform3D(Basis.IDENTITY, o))
	return st.commit()

static func _build_mat(id: String) -> StandardMaterial3D:
	var d := Items.get_def(id)
	var col: Color = d.get("color", Color(0.8, 0.8, 0.8))
	var junk := str(JUNK.get(id, ""))
	if junk != "":
		return _junk_mat(junk, col)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	match str(d.get("shape", "box")):
		"flat":
			# 纸片走纸张 PBR：自带纤维和泛黄，tint 沿用物品色。
			return Geom.paper_material(col, 0.4)
		"can":
			m.metallic = 0.55
			m.roughness = 0.45
		"thermos":
			# 不锈钢保温杯：外壳是拉丝钢。颜色必须写死成冷灰——almond 的定义
			# 是奶黄色（那是内容物的颜色），跟着它走会变成一只奶黄色的塑料瓶。
			# 室内没有反射探针：金属度过高只会反射纯色背景而发白，压到 0.55 并调暗底色
			m.albedo_color = Color(0.50, 0.52, 0.55)
			m.metallic = 0.55
			m.roughness = 0.34
			m.metallic_specular = 0.55
			return m
		"spray":
			m.metallic = 0.50
			m.roughness = 0.40
		"knife":
			m.metallic = 0.70
			m.roughness = 0.30
		"key":
			m.metallic = 0.65
			m.roughness = 0.38
		"coin":
			m.metallic = 0.75
			m.roughness = 0.32
		"bottle":
			# 矿泉水瓶是透明 PET：瓶身几乎无色，只有水折射出一点冷调。
			# 原来跟着物品色走（水被定义成白色）就成了不透明的白塑料瓶，
			# 拿在手里像一瓶农药。空瓶同理，透过去能看见后面的走廊。
			if id == "water_bottle" or id == "bottle_empty":
				m.albedo_color = Color(0.88, 0.94, 0.97, 0.28)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.roughness = 0.05
				m.metallic = 0.0
				m.metallic_specular = 0.85
			else:
				m.roughness = 0.25
		"clock":
			# 黄铜壳子：一点金属感，暗处还能看出是金属不是塑料
			m.metallic = 0.42
			m.roughness = 0.48
		"battery":
			m.metallic = 0.55
			m.roughness = 0.42
		"tool":
			m.metallic = 0.45
			m.roughness = 0.55
		_:
			m.roughness = 0.80
	_emissive_if_backrooms(m, id, col)
	return m

## 地面杂物的材质。反照率按"落在这层地上的垃圾"调，不按新纸调：
## 第一版用了近白色，L1 那种几乎全黑的仓库里每一件都亮成一个白点，像贴上去的贴纸。
static func _junk_mat(kind: String, col: Color) -> StandardMaterial3D:
	# 纸团走真纸张材质：l0_paper 自带纤维和泛黄，tile 压到 12cm
	# （纸团直径 9cm），暗处是一团有纹理的灰白，不再是一颗黑球。
	if kind == "paper":
		var pm := Geom.paper_material(Color(0.72, 0.69, 0.62), 0.12)
		# glb 纸团是开口薄壳，单面渲染能从褶皱缝里看穿到内壁。开双面后缝隙里也是纸。
		pm.cull_mode = BaseMaterial3D.CULL_DISABLED
		return pm
	var m := StandardMaterial3D.new()
	# 地上的东西都是旧的、脏的。反照率统一压两成：定义色是"这东西本来什么颜色"，
	# 撒在暗走廊里还按原色算，纸团会亮成一块白点，像有人往地上丢了个灯泡。
	m.albedo_color = Color(col.r * 0.78, col.g * 0.78, col.b * 0.78)
	match kind:
		"can":
			m.metallic = 0.55
			m.roughness = 0.58
		"bottle":
			# 脏玻璃：瓶身半透明，能透出后面的地面；粗糙度压到 0.10 才有玻璃高光。
			# 原来的深绿纯色（约 0.09,0.17,0.09）在暗处就是一根黑棒子。
			m.albedo_color = Color(0.44, 0.54, 0.46, 0.62)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.roughness = 0.10
			m.metallic = 0.0
			m.metallic_specular = 0.95
		"news":
			m.roughness = 0.96
		"butt":
			m.roughness = 0.92
		_:
			m.roughness = 0.95
	return m

## 后室物品（有 Wikidot 编号的）带一点点自发光，暗处也能认出轮廓。
## 原来是 0.35，暗房间里会烧成一根发白的光棒，和旁边的空罐子完全不像一类东西；
## 现在压到 0.12——够在黑影里挑出来，又还是个瓶子。
static func _emissive_if_backrooms(m: StandardMaterial3D, id: String, col: Color) -> void:
	if not Items.is_backrooms(id):
		return
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 0.12
