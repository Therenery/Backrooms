extends Area3D
## 下水道口（预制场景 scenes/props/sewer_grate.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 SewerGrate。
## 几何（井圈 + 黑井 + 半开的盖子）完全固定，烘进场景；
## `sewer_idx` 是运行时参数（决定跳到哪个下水道），由调用方设。

var sewer_idx := -1

func ilabel(_p) -> String:
	return L.t("interact_sewer")

func interact(p) -> void:
	get_tree().call_group("level", "sewer_enter", sewer_idx)
	if p:
		p.close_all_ui()
