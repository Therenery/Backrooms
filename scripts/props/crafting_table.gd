extends Area3D
## 工作台（预制场景 scenes/props/crafting_table.tscn 的根脚本）。
##
## 造型：一张木桌 + 台面上一块绿色橡胶切割垫 + 台钳、螺丝刀、锤子、零件盘。
## 原来是 0.9 米的实心方块，用户指出「有抄袭嫌疑（Minecraft 工作台）」，
## 所以改成现实里的手工桌——没有方块，也没有「合成台」这个名字。
##
## 几何在场景里（可视化编辑），这里只留交互逻辑。

var placed := false

func ilabel(_p) -> String:
	return L.t("interact_craft")

func interact(_p) -> void:
	get_tree().call_group("ui", "open_crafting", true)
