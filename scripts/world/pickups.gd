extends Node3D
## 掉落物管理 + 掉落物实体。
##
## 重构说明（原来这里是纯代码手捏节点）：
##   - 掉落物实体已抽成**独立脚本** `scripts/world/pickup.gd`
##     （原来是本文件里的内部类 `Pickup`，内部类没法作为独立脚本存进 .tscn）
##   - 固定骨架（碰撞体 + 自转挂点）做成了场景 `scenes/pickups/pickup.tscn`
##   - 物品网格形状/颜色**仍然由数据决定**（Items.get_def(id)["shape"]），
##     所以那部分留在 configure() 里按实例配 —— 一个场景装不下 8 种形状
class_name Pickups

const PickupScene := preload("res://scenes/pickups/pickup.tscn")
const PickupScript := preload("res://scripts/world/pickup.gd")

## 兼容旧引用：`Pickups.Pickup` 仍然可用（指向独立脚本）
const Pickup := PickupScript

## uid >= 0 时写进 loot_uid，拾取后靠它把「已经捡过」写进存档并同步给联机端。
static func spawn(parent: Node3D, id: String, n: int, pos: Vector3, meta := {}, uid := -1) -> Node:
	# 用预制场景实例化，而不是从脚本 new 再手捏内部节点
	var p: Node = PickupScene.instantiate()
	p.set("item_id", id)
	p.set("count", n)
	p.set("meta", meta)
	if uid >= 0:
		p.set_meta("loot_uid", uid)
	p.position = pos
	parent.add_child(p)
	p.call("build")
	return p
