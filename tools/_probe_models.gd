extends SceneTree
## 临时探针：确认 ModelsDB 里能当"手持物品"用的真模型是否可加载、多大。

const MDB := preload("res://scripts/world/models.gd")

var t := 0.0
var done := false

func _initialize() -> void:
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _process(d: float) -> bool:
	t += d
	if done or t < 1.5:
		return false
	done = true
	var names := [
		"knife", "axe", "wrench", "wrench2", "hammer", "pliers", "pliers2",
		"screwdriver", "screwdrivers", "toolbox", "ladder",
		"extinguisher", "torch", "notepads", "wall_clock", "wall_clock2",
		"blend_lighter", "blend_notebook", "blend_stationery", "blend_tape",
		"blend_gasmask", "blend_container", "blend_food",
		"prop_drill", "prop_blowtorch", "prop_binoculars", "prop_bolt_cutters",
		"prop_ammo_box", "prop_can_rusted", "prop_bleach",
		"laptop", "tv", "box", "trashcan",
	]
	for n in names:
		if not MDB.has(str(n)):
			print("MODEL %-20s MISSING" % n)
			continue
		var box: AABB = MDB.get_aabb(str(n))
		var s: Vector3 = box.size
		print("MODEL %-20s size=(%.3f, %.3f, %.3f)  max=%.3f  tris_ok" % [n, s.x, s.y, s.z, maxf(s.x, maxf(s.y, s.z))])
	return true
