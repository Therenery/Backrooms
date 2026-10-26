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
## CRT 模型实测 2.17 米，真实的桌面 CRT 约 0.9 米宽 -> 缩到 0.42
const CRT_SCALE := 0.42

func _ready() -> void:
	if not ModelsDB.has("user_crt"):
		return
	var r: Dictionary = ModelsDB.spawn("user_crt")
	var nd = r.get("node")
	if nd == null:
		return
	var n := nd as Node3D
	n.scale = Vector3.ONE * CRT_SCALE
	# 把程序化外观收起来（保留碰撞体 —— 它在场景里是独立的 CollisionShape3D）
	for c in get_children():
		if c is MeshInstance3D:
			(c as Node).visible = false
	add_child(n)
	# 记一下来源，方便自检
	set_meta("visual_source", "user:user_crt")

func ilabel(_p) -> String:
	return L.t("interact_terminal") if os_name == "freedos" else L.t("interact_computer")

func interact(_p) -> void:
	get_tree().call_group("ui", "open_computer", os_name, "desktop")
