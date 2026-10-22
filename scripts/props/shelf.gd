extends Area3D
## 货架（预制场景 scenes/props/shelf.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 Shelf（内部类没法作为独立脚本存进 .tscn）。
## 逻辑与原来完全一致：拿一次就空，25 秒后**在没人注视时**才补满
## （wiki：物资在无人注视时流动）。

var stocked := true
var restock := 0.0

func ilabel(_p) -> String:
	return L.t("interact_shelf")

func _process(delta: float) -> void:
	if stocked:
		return
	restock -= delta
	if restock > 0.0:
		return
	# 没人看的时候补满
	var p = get_tree().get_first_node_in_group("player")
	var seen := false
	if p:
		var to: Vector3 = global_position - p.global_position
		if to.length() < 14.0 and -p.get_camera_forward().normalized().dot(to.normalized()) > 0.3:
			seen = true
	if not seen:
		stocked = true
		Game.msg(L.t("shelf_restocked"), Color(0.7, 0.9, 1.0))

func interact(p) -> void:
	if not stocked:
		return
	stocked = false
	restock = 25.0
	var pool := ["almond", "almond", "ration", "bandage", "glowstick", "tablet", "phone", "cashew"]
	p.give(pool[randi() % pool.size()], 1)
