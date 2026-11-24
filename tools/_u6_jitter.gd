extends Node
## 临时探针：进游戏后读地上所有掉落物的物理状态，看谁在抖。
## 跑完即删。

var t := 0.0
var stage := 0
var _main: Node
var _snap: Array = []

func _ready() -> void:
	_main = get_node_or_null("Main")

func _process(delta: float) -> void:
	t += delta
	match stage:
		0:
			if t > 1.0:
				_main.start_singleplayer("normal", "creative", 424242, "probe")
				stage = 1
		1:
			if t > 6.0:
				_collect()
				stage = 2
		2:
			if t > 9.0:
				_report()
				stage = 3
		3:
			if t > 9.2:
				get_tree().quit()

func _collect() -> void:
	var ps := get_tree().get_nodes_in_group("pickups")
	print("=== 场上掉落物 ", ps.size(), " 件 ===")
	for p in ps:
		if not (p is RigidBody3D):
			continue
		var rb := p as RigidBody3D
		_snap.append({
			"id": str(rb.get("item_id")),
			"y0": rb.global_position.y,
			"v0": rb.linear_velocity.length(),
			"w0": rb.angular_velocity.length(),
			"slp0": rb.sleeping,
			"pos0": rb.global_position,
		})

func _report() -> void:
	var ps := get_tree().get_nodes_in_group("pickups")
	print("=== 3 秒后 ===")
	var bad := 0
	var i := 0
	for p in ps:
		if not (p is RigidBody3D) or i >= _snap.size():
			continue
		var rb := p as RigidBody3D
		var s: Dictionary = _snap[i]
		i += 1
		var v := rb.linear_velocity.length()
		var w := rb.angular_velocity.length()
		var dy := absf(rb.global_position.y - float(s["y0"]))
		var moved := rb.global_position.distance_to(s["pos0"])
		# 判定"抖"：没睡着 + 速度大于 3cm/s 或 3 秒里挪了 1cm 以上
		var shaky := (not rb.sleeping) and (v > 0.03 or w > 0.3 or moved > 0.01)
		if shaky:
			bad += 1
		if shaky or moved > 0.005:
			var cs := rb.get_node_or_null("BodyShape") as CollisionShape3D
			var low := 0.0
			var cpos := Vector3.ZERO
			var bsz := Vector3.ZERO
			if cs != null and cs.shape is BoxShape3D:
				var hs: Vector3 = (cs.shape as BoxShape3D).size
				var aabb := AABB(-hs * 0.5, hs)
				low = (cs.global_transform * aabb).position.y
				cpos = cs.position
				bsz = hs
			print("  [%s] v=%.3f w=%.3f dy=%.4f moved=%.4f slp=%s 盒下沿=%.4f 原点y=%.4f L=%d M=%d 接触=%d cs.pos=%s size=%s" % [
				s["id"], v, w, dy, moved, str(rb.sleeping), low, rb.global_position.y,
				rb.collision_layer, rb.collision_mask, rb.get_contact_count(), str(cpos), str(bsz)])
	print("抖动件数 = ", bad, " / ", _snap.size())
