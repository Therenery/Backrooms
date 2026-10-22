extends Node3D
## 场景版截图入口，挂载在 scenes/_shot_levels.tscn 上。
## 内部调用 tools/shot_levels.gd 的核心截图逻辑。

func _ready() -> void:
	call_deferred("_start")

func _start() -> void:
	await get_tree().process_frame
	var ShotScript := load("res://tools/shot_levels.gd") as GDScript
	if ShotScript:
		ShotScript.execute(get_tree(), get_tree().root, true)
	else:
		push_error("[SHOT] 无法加载 res://tools/shot_levels.gd")
		get_tree().quit(1)
