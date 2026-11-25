extends SceneTree
## 临时：打印物品映射到真模型后的实际尺寸。跑完即删。

const IV := preload("res://scripts/world/item_visual.gd")

func _init() -> void:
	for id in ["water_bottle", "bottle_empty", "alcohol", "lucky_soy", "can_empty",
			"ration", "bandage", "almond", "thermos"]:
		var mn: String = IV.model_name(id)
		if mn == "":
			print("MODEL ", id, " -> 无模型（程序化）")
			continue
		var body: Node3D = IV.make_body(id, true)
		if body == null:
			print("MODEL ", id, " -> ", mn, " 建体失败")
			continue
		var box: AABB = IV._aabb_of(body)
		print("MODEL %-14s -> %-24s 尺寸 %s" % [id, mn, str(box.size.snapped(Vector3(0.001, 0.001, 0.001)))])
		body.free()
	quit()
