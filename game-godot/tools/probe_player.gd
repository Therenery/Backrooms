extends SceneTree
## 量 user_player：包围盒、有没有骨架/动画、材质名。
##   godot --headless --path . --script res://tools/probe_player.gd

var f := 0
var done := false

func _process(_d: float) -> bool:
	f += 1
	if f < 3 or done:
		return false
	done = true
	var ps = load("res://assets/models/imported/user/user_player.glb")
	if ps == null:
		print("LOAD FAILED")
		quit(1)
		return true
	var n: Node3D = ps.instantiate()
	root.add_child(n)
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var mm: MeshInstance3D = mi
		if not mm.visible or mm.mesh == null:
			continue
		var b: AABB = mm.get_aabb()
		box = b if first else box.merge(b)
		first = false
		print("MESH ", mm.name, " skinned=", mm.skin != null, " size=", mm.get_aabb().size)
	print("BIND pos=", box.position, " size=", box.size)
	var skels := n.find_children("*", "Skeleton3D", true, false)
	print("SKELETONS ", skels.size())
	var aps := n.find_children("*", "AnimationPlayer", true, false)
	print("ANIMPLAYERS ", aps.size())
	for ap in aps:
		print("ANIMS ", ap.get_animation_list())
	quit(0)
	return true
