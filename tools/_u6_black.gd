extends Node
## 临时探针：把屏幕空间所有可见 CanvasItem 的矩形打出来，找黑块。
## 屏幕 2880x1800，黑块约 x 600~880, y 1020~1410。跑完即删。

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
			if t > 7.0:
				_scan()
				stage = 2
		2:
			if t > 7.3:
				get_tree().quit()

func _scan() -> void:
	var vp := get_viewport().get_visible_rect().size
	print("视口 ", vp)
	var st: Array = [get_tree().root]
	var n := 0
	while not st.is_empty():
		var nd = st.pop_back()
		if nd == null:
			continue
		for c in nd.get_children():
			st.append(c)
		if not (nd is CanvasItem):
			continue
		var ci := nd as CanvasItem
		if not ci.is_visible_in_tree():
			continue
		if ci is Control:
			var c2 := ci as Control
			var r := c2.get_global_rect()
			# 找和黑块区域重叠、且不是全屏的
			var hit := r.intersects(Rect2(Vector2(vp.x * 0.18, vp.y * 0.52), Vector2(vp.x * 0.16, vp.y * 0.30)))
			if not hit:
				continue
			if r.size.x > vp.x * 0.9 and r.size.y > vp.y * 0.9:
				continue
			n += 1
			print("  %s (%s) rect=%s 颜色=%s 路径=%s" % [
				c2.name, c2.get_class(), str(r), str(c2.modulate),
				str(c2.get_path()).replace("/root/", "")])
		elif ci is Node2D:
			var n2 := ci as Node2D
			var p := n2.get_global_transform_with_canvas().origin
			if p.x < vp.x * 0.18 or p.x > vp.x * 0.34 or p.y < vp.y * 0.52 or p.y > vp.y * 0.82:
				continue
			n += 1
			print("  %s (%s) pos=%s 路径=%s" % [n2.name, n2.get_class(), str(p),
				str(n2.get_path()).replace("/root/", "")])
	print("=== 命中 ", n, " ===")
