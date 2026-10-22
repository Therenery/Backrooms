extends Area3D
## 挂在墙上的灭火器（预制场景 scenes/props/ext_mount.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 ExtMount（内部类没法作为独立脚本存进 .tscn）。
## 逻辑与原来完全一致：按使用键取下得到灭火器，背包满则提示。

func ilabel(_p) -> String:
	return L.t("interact_ext")

func interact(p) -> void:
	if p == null:
		return
	var left: int = p.give("fire_ext", 1)
	if left <= 0:
		Game.msg(L.t("ext_wall_take"), Color(1, 0.8, 0.6))
		queue_free()
	else:
		Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))
