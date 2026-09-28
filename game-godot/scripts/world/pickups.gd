extends Node3D
## 掉落物：世界里可捡的物品实体；走近自动吸入（参考 Minecraft）。
class_name Pickups

class Pickup extends Area3D:
	var item_id := ""
	var count := 1
	var meta := {}
	var t := 0.0
	var spin: Node3D
	var magnet_r := 1.7
	var armed := false

	func build() -> void:
		collision_layer = 0
		collision_mask = Geom.LAYER_PLAYER
		monitoring = true
		var cs := CollisionShape3D.new()
		var s := SphereShape3D.new()
		s.radius = 0.55
		cs.shape = s
		add_child(cs)
		spin = Node3D.new()
		add_child(spin)
		spin.position.y = 0.35
		var d := Items.get_def(item_id)
		var col: Color = d.get("color", Color(0.8, 0.8, 0.8))
		var shape := str(d.get("shape", "box"))
		var mi := MeshInstance3D.new()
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
		var l := Props.make_label3d(Items.display_name(item_id) + (" ×" + str(count) if count > 1 else ""), 20, Color(1, 1, 1, 0.85))
		l.position.y = 0.55
		spin.add_child(l)
		# 发光掉落物（扔出去的打火机/荧光棒）：照亮点，笑魇会被它引走
		if meta.get("lit", false):
			var glow := OmniLight3D.new()
			glow.light_color = Color(1.0, 0.85, 0.6)
			glow.light_energy = 1.1
			glow.omni_range = 5.5
			glow.position = Vector3(0, 0.45, 0)
			spin.add_child(glow)
			add_to_group("light_drops")
		body_entered.connect(_on_body)
		await get_tree().create_timer(0.6).timeout
		armed = true

	func _process(delta: float) -> void:
		t += delta
		if spin:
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

static func spawn(parent: Node3D, id: String, n: int, pos: Vector3, meta := {}) -> void:
	var p := Pickup.new()
	p.item_id = id
	p.count = n
	p.meta = meta
	p.position = pos
	parent.add_child(p)
	p.build()
