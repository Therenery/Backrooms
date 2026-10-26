extends SceneTree
## 诊断：确认 UI 场景能被实例化，并且脚本**绑定到了场景里的节点**（不是回退到代码生成）。
## godot --headless --path . --script res://tools/diag_ui.gd
##
## 判定方法：场景根的子节点数。走场景路径时，子节点就是场景里烘焙好的那些；
## 走代码回退时，节点数会不一样（而且节点名是 @Control@N 这种自动名）。

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	print("== UI 场景自检 ==")
	var cases := [
		["writer", "res://scenes/ui/writer_ui.tscn", "res://scripts/ui/writer_ui.gd"],
		["inventory", "res://scenes/ui/inventory_ui.tscn", "res://scripts/ui/inventory_ui.gd"],
		["chat", "res://scenes/ui/chat_console.tscn", "res://scripts/ui/chat_console.gd"],
		["hud", "res://scenes/ui/hud.tscn", "res://scripts/ui/hud.gd"],
		["menus", "res://scenes/ui/menus.tscn", "res://scripts/ui/menus.gd"],
		["settings", "res://scenes/ui/settings_ui.tscn", "res://scripts/ui/settings_ui.gd"],
	]
	var bad := 0
	for c in cases:
		var label := str(c[0])
		var scene_path := str(c[1])
		if not ResourceLoader.exists(scene_path):
			print("  【场景不存在】", scene_path)
			bad += 1
			continue
		var n: Node = (load(scene_path) as PackedScene).instantiate()
		if n == null:
			print("  【实例化失败】", label)
			bad += 1
			continue
		# 加载场景时脚本的 _ready() 还没跑（没进树），先加进树
		root.add_child(n)
		var kids := n.get_child_count()
		var names: Array = []
		for k in n.get_children():
			names.append(str(k.name))
		# 自动名只针对**场景文件**判定：运行时动态生成的行（设置行、交易项等）
		# 本来就该是自动名，不进场景文件，不算问题。
		var auto_named := _count_auto_in_file(scene_path)
		var ok: bool = auto_named == 0
		if not ok:
			bad += 1
		print("  %s %-10s 子节点=%d  [%s]  场景文件里自动名节点=%d" % [
			"OK  " if ok else "【场景里有自动名】", label, kids, ", ".join(names), auto_named])
		# 检查关键成员有没有绑上
		if label == "writer":
			var p = n.get("panel")
			var le = n.get("line_edit")
			var te = n.get("text_edit")
			var okt = n.get("ok_btn")
			print("       panel=%s line_edit=%s text_edit=%s ok_btn=%s" % [
				str(p != null), str(le != null), str(te != null), str(okt != null)])
			if p == null or le == null or te == null or okt == null:
				bad += 1
				print("       【有成员没绑上】")
		elif label == "inventory":
			# 验证 menu_style 真的套上了（看标题的实际字号/颜色，不靠肉眼）
			var t = n.get("title_ref")
			var rb = (n.get("result_ui") as Dictionary).get("btn") if n.get("result_ui") is Dictionary else null
			var tsize := 0
			var tcol := Color.BLACK
			if t is Label:
				tsize = (t as Label).get_theme_font_size("font_size")
				tcol = (t as Label).get_theme_color("font_color")
			var gold: Color = preload("res://scripts/ui/menu_style.gd").GOLD
			var ok_style: bool = tsize >= 30 and tcol.is_equal_approx(gold)
			var ok_btn: bool = rb is Button and (rb as Button).get_theme_stylebox("normal") is StyleBoxFlat
			print("       标题字号=%d 颜色=%s 标题套风格=%s 合成按钮套风格=%s" % [
				tsize, str(tcol), str(ok_style), str(ok_btn)])
			if not ok_style or not ok_btn:
				bad += 1
				print("       【menu_style 没套上】")
		elif label == "hud":
			var cross = n.get("cross")
			var fade = n.get("fade")
			var gauges = n.get("gauges")
			var hot = n.get("hotbar_nodes")
			var ng: int = (gauges as Dictionary).size() if gauges is Dictionary else -1
			var nh: int = (hot as Array).size() if hot is Array else -1
			# 快捷栏每格要有按键数字
			var with_key := 0
			if hot is Array:
				for e in hot:
					if (e as Dictionary).get("key") != null:
						with_key += 1
			print("       cross=%s fade=%s 状态仪表=%d 快捷栏格=%d 带按键数字=%d" % [
				str(cross != null), str(fade != null), ng, nh, with_key])
			# 关键：4 块圆形仪表 + 9 个快捷栏格（且都带按键数字）都要绑上
			if cross == null or fade == null or ng != 4 or nh != 9 or with_key != 9:
				bad += 1
				print("       【绑定不完整】")
		elif label == "menus":
			# 关键：暂停面板的 4 个按钮**信号必须接回去**，
			# 否则按钮看得见、按下去没反应（场景里保存不了 Node 回调）。
			var pp = n.get_node_or_null("Root/PausePanel")
			var connected := 0
			var found := 0
			var has_keys := false
			var has_title := false
			if pp != null:
				# 按钮现在在 Box/Buttons 下（旧版直接挂 Box 下，两种都认）
				var btns = pp.get_node_or_null("Box/Buttons")
				if btns == null:
					btns = pp.get_node_or_null("Box")
				if btns != null:
					for b in btns.get_children():
						if b is Button:
							found += 1
							if (b as Button).pressed.get_connections().size() > 0:
								connected += 1
				has_keys = pp.get_node_or_null("Box/Keys") != null
				has_title = pp.get_node_or_null("Box/Title") != null
			print("       暂停面板=%s 按钮=%d 已接信号=%d 按键表=%s 大标题=%s" % [
				str(pp != null), found, connected, str(has_keys), str(has_title)])
			if pp == null or found != 4 or connected != 4 or not has_keys or not has_title:
				bad += 1
				print("       【按钮信号没接全 / 新版布局缺件】")
		elif label == "settings":
			# 外壳要绑上，而且动态设置行应该**已经生成**（不是空壳）
			var bx = n.get("box_ref")
			var pn = n.get("panel")
			var rows: int = (bx as Node).get_child_count() if bx is Node else -1
			print("       panel=%s box_ref=%s 设置行=%d" % [
				str(pn != null), str(bx != null), rows])
			if pn == null or bx == null or rows < 3:
				bad += 1
				print("       【外壳没绑上或行没生成】")
		n.queue_free()
	print("== 结果：", "全部通过" if bad == 0 else "%d 项有问题" % bad, "==")
	quit(0 if bad == 0 else 1)
	return true

## 数 .tscn **文件里**有多少自动名节点（name="@..."）。
## 只看文件，不看运行时树 —— 运行时动态生成的行不该算进来。
func _count_auto_in_file(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n := 0
	while not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("[node name=\"@"):
			n += 1
	return n
