extends Area3D
## 掉落物：世界里可捡的物品实体；走近自动吸入。
##
## 重构说明：原来这是 pickups.gd 里的内部类 `Pickup`，节点全由代码 new 出来。
## 抽成独立脚本后，**碰撞体、静置挂点这些固定结构**（见
## scenes/pickups/pickup.tscn 与其中的 PickupScene）可以在编辑器里编辑。
##
## 为什么**外观不烘进场景**：物品网格由 `ItemVisual.mesh_for(item_id)` 给，
## 属于**数据驱动的每实例外观**，烘一个场景装不下。外观表是共用的：
## 碎屑层（chunk_detail）批量画在地上的同一件东西，用的就是这里的网格和材质。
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
## 外部指定的静置姿态（碎屑层升格过来的东西用）。原点是地面，姿态自带高度。
var fixed_xform := Transform3D()
var use_fixed_xform := false
## 名字标签。只在玩家走近时显示，见 _process。
var label: Label3D = null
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
	# 标签和光源挂在根节点上：它们按"离地多高"定位，挂在 visual 底下会跟着
	# 物品姿态一起歪——躺着的易拉罐会让名字标签跟着翻倒。
	for n in ["NameLabel", "Glow"]:
		var old := get_node_or_null(n)
		if old != null:
			old.free()

	# 网格、材质、静置姿态全部来自 ItemVisual：和碎屑层撒在地上的那份逐位相同，
	# 所以一件东西从批量渲染升格成这个节点时，画面不会跳。
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = ItemVisual.mesh_for(item_id)
	mi.material_override = ItemVisual.mat_for(item_id)
	mi.transform.basis = ItemVisual.basis_for(item_id)
	rest_y = ItemVisual.rest_y(item_id)
	visual.add_child(mi)

	if use_fixed_xform:
		# 从碎屑层升格过来的：姿态那边已经算好了（躺着的罐子、斜着的瓶子），照抄。
		visual.transform = fixed_xform
	else:
		# 随便给个水平朝向，看着像随手放的
		visual.rotation.y = randf() * TAU
		visual.position.y = rest_y

	# 物品在本节点局部坐标里的包围盒（含姿态）。标签、光源都从这里算。
	var box: AABB = visual.transform * (mi.transform * mi.get_aabb())
	top_y = box.end.y

	var l := Props.make_label3d(
		Items.display_name(item_id) + (" ×" + str(count) if count > 1 else ""),
		20, Color(1, 1, 1, 0.85))
	l.name = "NameLabel"
	# 名字标签固定在物品顶部上方 0.2m。
	l.position.y = top_y + 0.2
	# 默认不显示：一块地上撒着上百件零碎，全都挂着名字会把走廊变成一张清单。
	l.visible = false
	label = l
	add_child(l)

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
		add_child(glow)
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
	var dist := global_position.distance_to(p.global_position)
	# 名字标签只在"走近并且正看着它"的时候出现。地上撒着上百件零碎，
	# 全都挂着名字会把走廊变成一张清单；而且不看着的东西本来也不该有字。
	if label != null and is_instance_valid(label):
		var looking: bool = not p.has_method("is_looking_at") or p.is_looking_at(global_position, 0.90)
		label.visible = dist < 3.0 and looking
	if dist >= magnet_r:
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
