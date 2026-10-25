extends SceneTree

var n := 0

func _process(_d: float) -> bool:
	n += 1
	print("frame ", n, " physics=", PhysicsServer3D.get_process_info(PhysicsServer3D.INFO_ACTIVE_OBJECTS))
	if n >= 5:
		quit(0)
		return true
	return false
