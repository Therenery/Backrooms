extends Area3D
## 售货机（预制场景 scenes/props/vending.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 Vending（内部类没法作为独立脚本存进 .tscn）。
## 几何在场景里，这里只留交互逻辑。逻辑与原来完全一致，只改了取文案的方式。

var cooldown := 0.0

func _process(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)

func ilabel(_p) -> String:
	if cooldown > 0.0:
		return L.t("interact_vending") + " (" + str(int(cooldown)) + "s)"
	return L.t("interact_vending")

func interact(p) -> void:
	if cooldown > 0.0:
		return
	cooldown = 90.0
	p.give("almond", 1)
	Game.msg(Items.display_name("almond") + " +1", Color(0.8, 1.0, 0.8))
