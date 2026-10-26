extends Area3D
## 台式电脑 / 终端（预制场景 scenes/props/computer.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 Computer。
## `os_name` 是**运行时参数**（决定开哪套桌面系统），所以由调用方在
## 实例化场景之后设置；几何在场景里，无需重建。
##
## 外观：有**用户的 CRT 显示器模型**（user_crt）就换上，把场景里那 5 个
## 程序化网格（机箱/屏/键盘…）收起来。真模型 > 手搓方块。

const ModelsDB := preload("res://scripts/world/models.gd")

var os_name := "reactos"   # reactos / free95 / haiku / kolibri / classic / freedos

func _ready() -> void:
	# duplicate() 会复制 metadata（脚本变量不会），所以用 visual_source 判断
	# 是否已经装配过。不判断的话，前哨每 duplicate 一次就多叠一层同位置的模型。
	if str(get_meta("visual_source", "")) != "":
		return
	# 缩放由 ModelsDB 的 SCALE_FIX 统一给出。这里再乘一次会把 17.454 覆盖成
	# 0.42，屏幕只剩 9 毫米宽；模型缺失时才留在场景里的程序化外观。
	var r: Dictionary = ModelsDB.spawn_grounded("user_crt", false)
	var n = r.get("node")
	if n == null:
		_keep_procedural_model()
		return
	# 把程序化外观收起来（保留碰撞体 —— 它在场景里是独立的 CollisionShape3D）
	for c in get_children():
		if c is MeshInstance3D:
			(c as Node).visible = false
	add_child(n)
	# 记一下来源，方便自检
	set_meta("visual_source", "user:user_crt")

## 模型库缺失时的回退：场景里的方块外观原样保留，不再套任何缩放。
## 两套缩放混用正是 9 毫米电脑的根因，所以回退分支独立出来、什么都不改。
func _keep_procedural_model() -> void:
	set_meta("visual_source", "procedural")

func ilabel(_p) -> String:
	return L.t("interact_terminal") if os_name == "freedos" else L.t("interact_computer")

func interact(_p) -> void:
	get_tree().call_group("ui", "open_computer", os_name, "desktop")
