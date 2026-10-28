extends SceneTree
## 真正进一局，再数 Decal / MultiMesh
var _t := 0
var _main: Node = null

func _process(_d: float) -> bool:
	_t += 1
	if _t == 2:
		_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		root.add_child(_main)
	if _t == 30:
		get_tree().call_group("game", "start_singleplayer", "peaceful", "survival", 20261027, "Tester")
	if _t == 260:
		var decals: Array = []
		var mm: int = 0
		var stack: Array = [root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is Decal:
				decals.append(n)
			elif n is MultiMeshInstance3D:
				mm += 1
			for c in n.get_children():
				stack.append(c)
		print("DECALS=", decals.size(), " MULTIMESH=", mm)
		for i in range(mini(3, decals.size())):
			var d: Decal = decals[i]
			print("  d", i, " pos=", d.global_position, " size=", d.size,
				" tex=", (d.texture_albedo != null), " vis=", d.visible)
		quit()
	return false
