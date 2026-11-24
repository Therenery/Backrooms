extends ImpactBody
## 掉落物：世界里可捡的物品实体。瞄着按右键拾取（默认键位），不自动吸。
##
## 物理全在 ImpactBody：质量、迎风面积、重心、碰撞盒、被撞时的冲量与力矩。
## 这里只管物品特有的东西——外观、名字标签、拾取、发光。
##
## 交互仍走 Area：刚体自己的 body_entered 要开 contact_monitor，而且只有
## 真撞上才触发；玩家走过时不该被一件易拉罐挡住，所以另挂一个只感知玩家层
## 的子 Area3D（Touch），负责"走近就碰倒"。

var item_id := ""
var count := 1
var meta := {}
var visual: Node3D
## 外部指定的静置姿态（碎屑层升格过来的东西用）。
var fixed_xform := Transform3D()
var use_fixed_xform := false
## 名字标签。只在玩家走近时显示，见 _process。
var label: Label3D = null
var _configured := false
var _scan_cd := 0.0

func _ready() -> void:
	super()
	add_to_group("pickups")

## 按当前 item_id / count / meta 配好外观与物理。由 spawn() 调用，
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

	# 网格、材质全部来自 ItemVisual：和碎屑层撒在地上的那份逐位相同，
	# 所以一件东西从批量渲染升格成这个节点时，画面不会跳。
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = ItemVisual.mesh_for(item_id)
	mi.material_override = ItemVisual.mat_for(item_id)
	mi.transform.basis = ItemVisual.basis_for(item_id)
	# 把 mesh 原点挪到包围盒底面中心。刚体绕质心转，原点在底面看起来才像
	# "搁在地上"；原点留在 mesh 自己的中心会让物品一半陷进地板。
	var mb: AABB = mi.transform * mi.get_aabb()
	mi.position = Vector3(-mb.get_center().x, -mb.position.y, -mb.get_center().z)
	mb = mi.transform * mi.get_aabb()
	visual.add_child(mi)

	# 物理参数：质量、迎风面积、摩擦、重心、碰撞盒、感知区，全在基类。
	prop_id = item_id
	setup_body(mb)

	# 姿态只在第一次配：重复调用时重新随机会让物品原地跳一下
	if not _configured:
		_configured = true
		if use_fixed_xform:
			# 从碎屑层升格过来的：姿态那边已经算好了（躺着的罐子、斜着的瓶子），照抄。
			# xf 是"mesh 的世界姿态"，含 basis_for；刚体这边要的是不含它的版本，
			# 因为 mesh 子节点还会再乘一次 basis_for。
			basis = fixed_xform.basis * ItemVisual.basis_for(item_id).inverse()
		else:
			# 随机撒出来的：走同一套稳定姿态，细高的瓶子躺倒、扁的平铺，
			# 不再一律直立。丢出去的东西物理会接管，这里只是起点。
			basis = ItemVisual.settle_basis(item_id)

	var l := Props.make_label3d(
		Items.display_name(item_id) + (" ×" + str(count) if count > 1 else ""),
		20, Color(1, 1, 1, 0.85))
	l.name = "NameLabel"
	# 刚体会转，标签跟着歪就废了：脱离父节点变换，每帧按世界坐标摆回去
	l.top_level = true
	l.position = global_position + Vector3(0, top_y + 0.2, 0)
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
		glow.position = mb.get_center()
		add_child(glow)
		if not is_in_group("light_drops"):
			add_to_group("light_drops")

## 建好碰撞体与信号。场景里已经有 CollisionShape3D / Spin 时不会重复建。
func build() -> void:
	configure()
	# 注意：这里**不能**用 await get_tree().create_timer()。
	# build() 可能在层级还没进场景树时被调用（setup() 阶段撒补给），
	# 那时 get_tree() 是 null，会直接报错。
	if is_inside_tree():
		_settle_later()

## 延迟落位：分块的地板和桌面是这一帧才建出来的，等半秒再往下打射线。
## 有物理之后刚体自己会掉，这里只在偏差明显时纠正（生成在墙里、悬空）。
func _settle_later() -> void:
	await get_tree().create_timer(0.6).timeout
	if not is_inside_tree():
		return
	_snap_to_surface()
	_home = global_position
	_has_home = true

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
	# 偏差小的时候交给物理：每帧把刚体拉回射线高度会跟求解器打架
	if absf(global_position.y - hit.position.y) <= 0.25:
		return
	global_position.y = hit.position.y
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO

func _process(delta: float) -> void:
	# 标签每帧按世界坐标摆回物品正上方：刚体会转，跟着转就变成歪着的一行字。
	if label != null and is_instance_valid(label):
		var b: AABB = Transform3D(basis, Vector3.ZERO) * _local_box
		top_y = b.end.y
		label.global_position = global_position + Vector3(0, top_y + 0.2, 0)

	# 玩家查找限频 5Hz：场上可同时有上百个待捡物，每帧扫 group 是纯浪费。
	_scan_cd -= delta
	if _scan_cd > 0.0:
		return
	_scan_cd = 0.2
	var p = get_tree().get_first_node_in_group("player")
	if p == null or p.dead:
		if label != null and is_instance_valid(label):
			label.visible = false
		return
	var dist := global_position.distance_to(p.global_position)
	# 名字标签只在"走近并且正看着它"的时候出现。地上撒着上百件零碎，
	# 全都挂着名字会把走廊变成一张清单；而且不看着的东西本来也不该有字。
	if label != null and is_instance_valid(label):
		var looking: bool = not p.has_method("is_looking_at") or p.is_looking_at(global_position, 0.90)
		label.visible = dist < 3.0 and looking

## 玩家走过：把贴地的东西碰倒、顺脚踢开一点，出一声。
##
## 只在"东西就在脚边"时生效。摆在桌面上的补给不参与——桌子底下的球体感知范围
## 一样会罩到玩家，不挡一下的话人从桌边走过，桌上的水会自己掉下来。
func _on_touch(body: Node3D) -> void:
	if knocked or not (body is CharacterBody3D):
		return
	# 蹲着走不碰倒：潜行就是从这些一碰就响的瓶瓶罐罐旁边溜过去的手段。
	# 脚下那圈感知区照样罩得到东西，不挡一下等于蹲了也白蹲。
	if bool(body.get("crouched")):
		return
	# 探测者模式在飞，不该踢翻地上的东西。
	if Game.is_spectator():
		return
	var feet := body.global_position.y
	var base_y := global_position.y
	if base_y - feet > 0.85 or feet - base_y > 0.6:
		return
	var dir := global_position - body.global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	# 走多快就传多少动量：慢慢挪过去只是把东西蹭歪一点，跑过去才会踢飞。
	var cb := body as CharacterBody3D
	var hv := Vector2(cb.velocity.x, cb.velocity.z).length()
	knock_down(dir.normalized(), hv)

## 被撞倒。冲量和力矩全部交给 ImpactBody.take_hit：它按质量、静摩擦、
## 重心高度和接触点高度算，这里只负责出声。
## dir 是"玩家 -> 物品"的水平方向；v_push 是玩家当时的水平速度。
func knock_down(dir: Vector3, v_push := 2.0) -> void:
	if knocked:
		return
	# 接触点取小腿下部 14cm：走路时脚背只有 9cm，踢一个立着的保温杯（重心 9.4cm）
	# 力臂几乎为零，它会贴着地滑走不倒，看着很假。平放的东西会被 height 截断到顶面，
	# lever 接近 0，只滑不翻——走过一张便签不会把它掀起来。
	var s := take_hit(dir, v_push, 0.14)
	if s > 0.0:
		play_impact(s)

## 撞击声按材质走 ItemVisual 那张表：保温杯哐、玻璃瓶叮、纸团闷。
func impact_sound() -> String:
	return ItemVisual.impact_sound(item_id)

func impact_db() -> float:
	return ItemVisual.impact_db(item_id)

## 主动拾取：瞄着按右键。quiet 为真时不放拾取音——横扫一次收一堆，
## 十几声叠在一起像卡带，由调用方统一出一声。
func interact(p, quiet := false) -> void:
	if p == null or not p.has_method("give"):
		return
	_collect(p, quiet)

## HUD 提示文案（"拾取 杏仁水"）
func ilabel(_p = null) -> String:
	return L.t("pickup_take") % Items.display_name(item_id)

func _collect(body, quiet := false) -> void:
	var left: int = body.give(item_id, count, meta)
	if left <= 0:
		if not quiet:
			Audio.play_at_player("world/pickup_" + str(randi_range(1, 2)))
		if has_meta("loot_uid"):
			get_tree().call_group("game", "loot_taken", int(get_meta("loot_uid")))
		queue_free()
	else:
		count = left
		Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))
