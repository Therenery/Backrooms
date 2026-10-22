extends Node3D
## 旋转木马（预制场景 scenes/props/carousel.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 CarouselParts。
## 几何在场景里（可视化编辑）；这里只保留"平台缓慢自转"的动画。
##
## 注意：原来那段"5 匹木马随机配色"用的是**固定种子** `rand.seed = 1234`，
## 所以配色是确定性的（每次一样），烘成场景不会改变外观。

var platform: Node3D

func _ready() -> void:
	platform = get_node_or_null("Platform") as Node3D

func _process(delta: float) -> void:
	if platform != null and is_instance_valid(platform):
		platform.rotation.y += delta * 0.25
