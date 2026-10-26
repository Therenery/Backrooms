extends Area3D
## 路牌（预制场景 scenes/props/sign.tscn 的根脚本）。
##
## 变体模式：**杆高 h 会改几何**（杆长 + 牌位 + 碰撞盒），所以烘一个基准高度
## （h=2.0），其余高度在实例化后用 `apply_size()` 缩放/位移。
## 文字是运行时数据（`ilabel` 返回），不进场景。

@export var text_zh := ""
@export var text_en := ""
@export var sign_h := 2.0
## 烘焙时的基准高度：apply_size 按它算缩放比例
const BASE_H := 2.0

func ilabel(_p) -> String:
	return (text_zh if L.current == "zh" else text_en)

func interact(_p) -> void:
	pass

## 按目标高度调整杆长、牌位、碰撞盒。h<=0 时用默认值。
func apply_size(h: float = 2.0) -> void:
	sign_h = h if h > 0.0 else BASE_H
	var post := get_node_or_null("Post") as MeshInstance3D
	var plate := get_node_or_null("Plate") as MeshInstance3D
	var cs := get_node_or_null("BodyShape") as CollisionShape3D
	var k := sign_h / BASE_H
	if post != null:
		post.scale = Vector3(1.0, k, 1.0)
		post.position = Vector3(0, sign_h * 0.5, 0)
	if plate != null:
		plate.position = Vector3(0, sign_h - 0.3, 0)
	if cs != null:
		cs.position = Vector3(0, sign_h * 0.5, 0)
		if cs.shape is BoxShape3D:
			# 场景里的 SubResource 被所有路牌实例共享，直接改 size 会污染同场景其它路牌
			var box := (cs.shape as BoxShape3D).duplicate() as BoxShape3D
			box.size = Vector3(1.2, sign_h, 0.5)
			cs.shape = box
