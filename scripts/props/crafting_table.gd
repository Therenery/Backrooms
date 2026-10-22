extends Area3D
## 合成台（预制场景 scenes/props/crafting_table.tscn 的根脚本）。
##
## 重构说明：原来它是 props.gd 里的内部类 CraftingTable，几何全由代码 new。
## 内部类无法作为独立脚本存进 .tscn（会被序列化成空的子资源），所以抽成这个文件。
## 几何现在在场景里（可视化编辑），这里只留交互逻辑。

var placed := false

func ilabel(_p) -> String:
	return L.t("interact_craft")

func interact(_p) -> void:
	get_tree().call_group("ui", "open_crafting", true)
