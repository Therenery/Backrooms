extends Area3D
## 掉落物：世界里可捡的物品实体；走近自动吸入。
##
## 重构说明：原来这是 pickups.gd 里的内部类 `Pickup`，节点全由代码 new 出来。
## 抽成独立脚本后，**碰撞体、静置挂点这些固定结构**（见
## scenes/pickups/pickup.tscn 与其中的 PickupScene）可以在编辑器里编辑。
##
## 为什么**外观不烘进场景**：物品网格的形状（flat/bottle/can/... 8 种）
## 和颜色都由 `Items.get_def(item_id)` 决定，属于**数据驱动的每实例外观**，
## 烘一个场景装不下。所以这里保留 `configure()` 按物品定义配形状。
##
## 物品不再自转、不再上下浮动，而是正常放在地面或桌面上，像被人随手搁下的。

var item_id := ""
var count := 1
var meta := {}
var visual: Node3D
## 磁吸半径。原来是 1.7m，走过桌边整桌东西一起飞过来，太夸张；
## 现在 0.9m 大约是一步的距离，配合"要看着它"才算靠近。
var magnet_r := 0.9
## 视线夹角余弦阈值。1.0 是正对着，0.75 大约是左右各 41° 的锥形。
## 只在这个锥子里才吸，玩家背过身或低头看别处时东西不会被抽走。
var magnet_dot := 0.75
var armed := false
## 物品静置时中心离自身原点的高度，由形状决定，用于把标签/光源抬到合适位置。
var rest_y := 0.07
## 物品自身包围盒的最高点（visual 局部坐标），configure() 里按网格算出来。
var top_y := 0.07

func _ready() -> void:
	# 碰撞层用 LAYER_PICKUP：玩家的交互射线（E / 右键）能打到它，
	# 但它不参与世界碰撞，不会挡路。原来这里是 0，射线永远打不中，
	# 所以玩家瞄着地上的东西按什么键都没反应。
	collision_layer = Geom.LAYER_PICKUP
	collision_mask = Geom.LAYER_PLAYER
	monitoring = true
	add_to_group("pickups")
	if not armed:
		_arm_later()

## 按当前 item_id / count / meta 配好外观。由 spawn() 调用，
## 也可以在编辑器里手动调（item_id 设好之后）。
func configure() -> void:
	# 清掉上一次配的内容，允许重复调用
	if visual != null and is_instance_valid(visual):
		for c in visual.get_children():
			c.free()
	if visual == null or not is_instance_valid(visual):
		visual = Node3D.new()
		visual.name = "Spin"
		add_child(visual)

	var d := Items.get_def(item_id)
	var col: Color = d.get("color", Color(0.8, 0.8, 0.8))
	var shape := str(d.get("shape", "box"))
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	match shape:
		"flat":
			var m := BoxMesh.new()
			m.size = Vector3(0.22, 0.015, 0.3)
			mi.mesh = m
			rest_y = 0.01
		"bottle":
			var m := CylinderMesh.new()
			m.top_radius = 0.06; m.bottom_radius = 0.07; m.height = 0.3
			mi.mesh = m
			rest_y = 0.15
		"can":
			var m := CylinderMesh.new()
			m.top_radius = 0.08; m.bottom_radius = 0.08; m.height = 0.12
			mi.mesh = m
			rest_y = 0.06
		"key":
			var m := BoxMesh.new()
			m.size = Vector3(0.04, 0.22, 0.02)
			mi.mesh = m
			rest_y = 0.02
			# 平躺：绕 Z 轴倒下
			mi.rotation.z = PI * 0.5
		"device":
			var m := BoxMesh.new()
			m.size = Vector3(0.18, 0.28, 0.02)
			mi.mesh = m
			rest_y = 0.01
			# 屏幕朝上：绕 X 轴翻过来
			mi.rotation.x = PI * 0.5
		"coin":
			var m := CylinderMesh.new()
			m.top_radius = 0.09; m.bottom_radius = 0.09; m.height = 0.02
			mi.mesh = m
			rest_y = 0.01
		"tool":
			var m := BoxMesh.new()
			m.size = Vector3(0.07, 0.24, 0.05)
			mi.mesh = m
			rest_y = 0.12
		_:
			var m := BoxMesh.new()
			m.size = Vector3(0.2, 0.14, 0.2)
			mi.mesh = m
			rest_y = 0.07
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if Items.is_backrooms(item_id):
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 0.35
	if shape == "flat":
		# LOOK5：纸片类掉落物（便签、纸笔、笔记本）改走纸张 PBR。
		# 原来是一块纯色盒子，白纸在灯光下没有任何纹理，远看就是一张白纸。
		# 纸张贴图自带纤维、边缘泛黄和几处水渍，tint 沿用物品定义色。
		mi.material_override = Geom.paper_material(col, 0.4)
	else:
		mi.material_override = mat
	visual.add_child(mi)

	# 随便给个水平朝向，看着像随手放的
	visual.rotation.y = randf() * TAU
	visual.position.y = rest_y

	# 量一下物品自己的包围盒（把网格的旋转也算进去，钥匙、手机是躺着的）。
	# 标签和光源的位置都从这里算，别再拿 rest_y 二次相加。
	var box: AABB = mi.transform * mi.get_aabb()
	top_y = box.end.y

	var l := Props.make_label3d(
		Items.display_name(item_id) + (" ×" + str(count) if count > 1 else ""),
		20, Color(1, 1, 1, 0.85))
	l.name = "NameLabel"
	# 名字标签固定在物品顶部上方 0.2m。物品本身已经抬高 rest_y，标签是
	# visual 的子节点，所以这里只加包围盒顶部的相对高度，不再加 rest_y。
	l.position.y = top_y + 0.2
	visual.add_child(l)

	# 发光掉落物（扔出去的打火机/荧光棒）：照亮点，笑魇会被它引走。
	# L6 等"光源失效"层不建这个 OmniLight3D —— Wiki 说带入的光源没有功能。
	var light_works := not bool(Levels.get_def(Game.level_id).get("no_flash", false))
	if meta.get("lit", false) and light_works:
		var glow := OmniLight3D.new()
		glow.name = "Glow"
		glow.light_color = Color(1.0, 0.85, 0.6)
		glow.light_energy = 1.1
		glow.omni_range = 5.5
		# 光源放在物品中心，跟着物体实际高度走
		glow.position = Vector3(0, (box.position.y + box.end.y) * 0.5, 0)
		visual.add_child(glow)
		if not is_in_group("light_drops"):
			add_to_group("light_drops")

## 建好碰撞体与信号。场景里已经有 CollisionShape3D / Spin 时不会重复建。
func build() -> void:
	if get_node_or_null("BodyShape") == null:
		var cs := CollisionShape3D.new()
		cs.name = "BodyShape"
		var s := SphereShape3D.new()
		s.radius = 0.55
		cs.shape = s
		add_child(cs)
	if visual == null or not is_instance_valid(visual):
		visual = get_node_or_null("Spin") as Node3D
	if not body_entered.is_connected(_on_body):
		body_entered.connect(_on_body)
	configure()
	# 注意：这里**不能**用 await get_tree().create_timer()。
	# build() 可能在层级还没进场景树时被调用（setup() 阶段撒补给），
	# 那时 get_tree() 是 null，会直接报错。
	if is_inside_tree():
		_arm_later()

func _arm_later() -> void:
	await get_tree().create_timer(0.6).timeout
	armed = true
	# 等进树之后往下探一下表面，把物品放到地面/桌面上
	_snap_to_surface()
	# 物品如果在 armed 之前就压在玩家身上（脚边掉落、出生点撒补给），
	# body_entered 早已发过一次、被 armed=false 挡掉，之后不会再发。
	# 这里主动补一次重叠检查，否则脚边的东西永远捡不起来。
	for b in get_overlapping_bodies():
		_on_body(b)

## 往下打一条射线，命中就把物品放到那个高度；打不到就原地不动。
## 射线从物品上方 1 米打到下方 3.5 米：桌面上撒的补给（固定 +0.9 落点）
## 和从高处掉下来的东西都能接到最近的实体表面，不许悬浮。
func _snap_to_surface() -> void:
	if not is_inside_tree():
		return
	var from := global_position + Vector3(0, 1.0, 0)
	var to := global_position + Vector3(0, -3.5, 0)
	var q := PhysicsRayQueryParameters3D.create(from, to, Geom.LAYER_WORLD, [get_rid()])
	var ss := get_world_3d().direct_space_state
	if ss == null:
		return
	var hit := ss.intersect_ray(q)
	if hit.is_empty():
		return
	global_position.y = hit.position.y

var _scan_cd := 0.0

func _process(delta: float) -> void:
	# 磁吸：既要够近，也要玩家正看着它。不然走过桌边，桌上桌下的东西
	# 会自己飞进兜里，看着像被吸尘器吸了。
	if not armed:
		return
	# 玩家查找限频 5Hz：场上可同时有几十个待捡物，每帧扫 group 是纯浪费
	_scan_cd -= delta
	if _scan_cd > 0.0:
		return
	_scan_cd = 0.2
	var p = get_tree().get_first_node_in_group("player")
	if p == null or p.dead:
		return
	if global_position.distance_to(p.global_position) >= magnet_r:
		return
	if p.has_method("is_looking_at") and not p.is_looking_at(global_position, magnet_dot):
		return
	global_position = global_position.move_toward(p.global_position + Vector3(0, 0.6, 0), delta * 4.0)

func _on_body(body) -> void:
	if not armed:
		return
	if not body.is_in_group("player"):
		return
	_collect(body)

## 主动拾取：瞄准后按 E 或右键。和走过去自动吸走走同一条逻辑。
func interact(p) -> void:
	if p == null or not p.has_method("give"):
		return
	_collect(p)

## HUD 提示文案（"拾取 杏仁水"）
func ilabel(_p = null) -> String:
	return L.t("pickup_take") % Items.display_name(item_id)

func _collect(body) -> void:
	var left: int = body.give(item_id, count, meta)
	if left <= 0:
		Audio.play_at_player("world/pickup_" + str(randi_range(1, 2)))
		if has_meta("loot_uid"):
			get_tree().call_group("game", "loot_taken", int(get_meta("loot_uid")))
		queue_free()
	else:
		count = left
		Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))
