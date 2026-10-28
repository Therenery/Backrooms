extends Node
## 菜单诊断：为什么 MainPanel 有子节点却看不见

const OUT := "F:/__AI__/tmp/ui_menu2.png"

func _ready() -> void:
	add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(3.0).timeout
	var mp: Control = _find(get_tree().root, "MainPanel") as Control
	print("MainPanel vis=", mp.visible, " mod=", mp.modulate, " rect=", mp.get_global_rect(), " layer=", _layer_of(mp))
	for c in mp.get_children():
		var ci := c as CanvasItem
		var r := (c as Control).get_global_rect() if c is Control else Rect2()
		print("  CHILD ", c.name, " <", c.get_class(), "> vis=", ci.visible, " mod=", ci.modulate, " rect=", r)
	await RenderingServer.frame_post_draw
	( get_viewport().get_texture().get_image() ).save_png(OUT)
	print("SHOT_SAVED")
	get_tree().quit()

func _layer_of(n: Node) -> int:
	var p := n.get_parent()
	while p != null:
		if p is CanvasLayer:
			return (p as CanvasLayer).layer
		p = p.get_parent()
	return -999

func _find(n: Node, nm: String) -> Node:
	if n.name == nm:
		return n
	for c in n.get_children():
		var r := _find(c, nm)
		if r != null:
			return r
	return null
