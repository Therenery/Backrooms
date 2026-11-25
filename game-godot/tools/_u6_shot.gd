extends Node
## 临时：进游戏后不动相机，截一张真实第一人称。跑完即删。

const OUT := "/tmp/u1-backrooms/fp.png"
var t := 0.0
var stage := 0
var _main: Node

func _ready() -> void:
	_main = get_node_or_null("Main")

func _process(delta: float) -> void:
	t += delta
	match stage:
		0:
			if t > 1.0:
				_main.start_singleplayer("normal", "creative", 424242, "probe")
				stage = 1
		1:
			if t > 8.0:
				var p := get_tree().get_first_node_in_group("player")
				if p != null:
					print("FP 手持槽0=", p.current_slot())
				get_viewport().get_texture().get_image().save_png(OUT)
				print("SHOT ", OUT)
				stage = 2
