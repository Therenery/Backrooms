extends Area3D
## 掉落物：世界里可捡的物品实体；走近自动吸入（参考 Minecraft）。
##
## 重构说明：原来这是 pickups.gd 里的内部类 `Pickup`，节点全由代码 new 出来。
## 抽成独立脚本后，**碰撞体、自转挂点这些固定结构**（见
## scenes/pickups/pickup.tscn 与其中的 PickupScene）可以在编辑器里编辑。
##
## 为什么**外观不烘进场景**：物品网格的形状（flat/bottle/can/... 8 种）
## 和颜色都由 `Items.get_def(item_id)` 决定，属于**数据驱动的每实例外观**，
## 烘一个场景装不下。所以这里保留 `configure()` 按物品定义配形状。

var item_id := ""
var count := 1
var meta := {}
var t := 0.0
var spin: Node3D
var magnet_r := 1.7
var armed := false

func _ready() -> void:
	collision_layer = 0
	collision_mask = Geom.LAYER_PLAYER
	monitoring = true
	if not armed:
		_arm_later()

## 按当前 item_id / count / meta 配好外观。由 spawn() 调用，
## 也可以在编辑器里手动调（item_id 设好之后）。
func configure() -> void:
	# 清掉上一次配的内容，允许重复调用
	if spin != null and is_instance_valid(spin):
		for c in spin.get_children():
			c.free()
	if spin == null or not is_instance_valid(spin):
		spin = Node3D.new()
		spin.name = "Spin"
		add_child(spin)
	spin.position.y = 0.35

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
		"bottle":
			var m := CylinderMesh.new()
			m.top_radius = 0.06; m.bottom_radius = 0.07; m.height = 0.3
			mi.mesh = m
		"can":
			var m := CylinderMesh.new()
			m.top_radius = 0.08; m.bottom_radius = 0.08; m.height = 0.12
			mi.mesh = m
		"key":
			var m := BoxMesh.new()
			m.size = Vector3(0.04, 0.22, 0.02)
			mi.mesh = m
		"device":
			var m := BoxMesh.new()
			m.size = Vector3(0.18, 0.28, 0.02)
			mi.mesh = m
		"coin":
			var m := CylinderMesh.new()
			m.top_radius = 0.09; m.bottom_radius = 0.09; m.height = 0.02
			mi.mesh = m
		"tool":
			var m := BoxMesh.new()
			m.size = Vector3(0.07, 0.24, 0.05)
			mi.mesh = m
		_:
			var m := BoxMesh.new()
			m.size = Vector3(0.2, 0.14, 0.2)
			mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if Items.is_backrooms(item_id):
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 0.35
	mi.material_override = mat
	spin.add_child(mi)

	var l := Props.make_label3d(
		Items.display_name(item_id) + (" ×" + str(count) if count > 1 else ""),
		20, Color(1, 1, 1, 0.85))
	l.name = "NameLabel"
	l.position.y = 0.55
	spin.add_child(l)

	# 发光掉落物（扔出去的打火机/荧光棒）：照亮点，笑魇会被它引走
	if meta.get("lit", false):
		var glow := OmniLight3D.new()
		glow.name = "Glow"
		glow.light_color = Color(1.0, 0.85, 0.6)
		glow.light_energy = 1.1
		glow.omni_range = 5.5
		glow.position = Vector3(0, 0.45, 0)
		spin.add_child(glow)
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
	if spin == null or not is_instance_valid(spin):
		spin = get_node_or_null("Spin") as Node3D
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

func _process(delta: float) -> void:
	t += delta
	if spin != null and is_instance_valid(spin):
		spin.rotation.y += delta * 1.6
		spin.position.y = 0.35 + sin(t * 2.2) * 0.06
	# 磁吸
	if not armed:
		return
	var p = get_tree().get_first_node_in_group("player")
	if p and global_position.distance_to(p.global_position) < magnet_r and not p.dead:
		global_position = global_position.move_toward(p.global_position + Vector3(0, 0.6, 0), delta * 4.0)

func _on_body(body) -> void:
	if not armed:
		return
	if not body.is_in_group("player"):
		return
	var left: int = body.give(item_id, count, meta)
	if left <= 0:
		if has_meta("loot_uid"):
			get_tree().call_group("game", "loot_taken", int(get_meta("loot_uid")))
		queue_free()
	else:
		count = left
		Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))
