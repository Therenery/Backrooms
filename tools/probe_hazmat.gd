extends SceneTree
## 用 MeshInstance3D.get_aabb()（世界空间、含蒙皮结果）重新量 user_hazmat。
## 用法（在 game-godot 目录）：
##   godot --headless --path . --script res://tools/probe_hazmat.gd

var f := 0
var done := false

func _aabb_of(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var mm: MeshInstance3D = mi
		if not mm.visible or mm.mesh == null:
			continue
		var b: AABB = mm.get_aabb()
		if first:
			box = b
			first = false
		else:
			box = box.merge(b)
	return box

func _process(_d: float) -> bool:
	f += 1
	if f < 3 or done:
		return false
	done = true
	var ps = load("res://assets/models/imported/user/user_hazmat.glb")
	if ps == null:
		print("LOAD FAILED")
		quit(1)
		return true
	var n: Node3D = ps.instantiate()
	root.add_child(n)
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var mm: MeshInstance3D = mi
		if mm.skin == null:
			mm.visible = false
	var box := _aabb_of(n)
	print("BIND pos=", box.position, " size=", box.size)
	print("scale_for_1.80m = ", 1.80 / maxf(box.size.y, 0.0001))
	var ap: AnimationPlayer = null
	for c in n.find_children("*", "AnimationPlayer", true, false):
		ap = c
	if ap != null:
		var anim_name := ""
		for a in ap.get_animation_list():
			if str(a).contains("Death"):
				anim_name = str(a)
		if anim_name != "":
			ap.play(anim_name)
			ap.advance(0.0)
			var anim: Animation = ap.get_animation(anim_name)
			ap.seek(anim.length - 0.01, true)
			var box2 := _aabb_of(n)
			print("DEATH len=", anim.length, " pos=", box2.position, " size=", box2.size)
	quit(0)
	return true
