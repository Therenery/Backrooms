extends Area3D
## 下水道爬梯（预制场景 scenes/props/sewer_ladder.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 SewerLadder。逻辑与原来一致。

func ilabel(_p) -> String:
	return L.t("interact_ladder")

func interact(p) -> void:
	get_tree().call_group("level", "sewer_exit")
	if p:
		p.close_all_ui()
