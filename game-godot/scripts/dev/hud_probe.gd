extends Node
## 开发用：量 HUD 关键控件在屏幕上的实际矩形，用来验证"有没有居中"。
## 挂在 scenes/_shot.tscn 上，截图时顺便打印。
## 用法：-- --hud  （配合 _shot.tscn）

func report() -> void:
	var hud = get_tree().get_first_node_in_group("hud")
	if hud == null:
		print("HUDTEST 找不到 hud")
		return
	var vp := get_viewport().get_visible_rect().size
	print("HUDTEST 视口 ", vp)
	for name in ["cross", "hotbar", "interact_lbl", "msg_box", "title_lbl"]:
		var n = hud.get(name)
		if n == null:
			print("   ", name, " = 【不存在】")
			continue
		if n is Control:
			var c := n as Control
			print("   ", name, " rect=", c.get_global_rect(),
				" 中心x=", "%.0f" % c.get_global_rect().get_center().x,
				"（视口中心应=", "%.0f" % (vp.x * 0.5), "）")
		else:
			print("   ", name, " 不是 Control: ", n)
	# 快捷栏的节点名可能是自动生成的，单独扫一遍
	for c in hud.get_children():
		if c is Control:
			for cc in c.get_children():
				if cc is HBoxContainer:
					var r := (cc as Control).get_global_rect()
					print("   [快捷栏] rect=", r, " 中心x=", "%.0f" % r.get_center().x,
						"（应=", "%.0f" % (vp.x * 0.5), "）  下边缘y=", "%.0f" % r.end.y,
						"（视口高=", "%.0f" % vp.y, "）")
