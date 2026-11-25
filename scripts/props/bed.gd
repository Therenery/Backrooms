extends Area3D
## 床（预制场景 scenes/props/bed.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 Bed。逻辑与原来完全一致：
## 交互后把当前床的位置设为重生点，并回一点状态。

func ilabel(_p) -> String:
	return L.t("interact_bed")

func interact(p) -> void:
	Game.spawn_point = global_position + Vector3(0, 0.6, 0)
	# 记下床位所在层：跨层后旧坐标在新层会把人刷进墙里
	Game.spawn_level = Game.level_id
	# 回状态交给睡觉：理智够高才睡得着，低理智只会干躺。
	if p != null and p.has_method("try_sleep"):
		p.call("try_sleep")
		return
	Game.add_stat("hp", 25)
	Game.add_stat("sanity", 10)
	Game.add_stat("stamina", 100)
	Game.msg(L.t("spawn_set"), Color(0.7, 1.0, 0.8))
	if p:
		p.close_all_ui()
