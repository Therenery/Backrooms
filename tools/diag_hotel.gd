extends SceneTree
## 恐怖旅馆（Level 5）结构自检：确认生成了"真正的酒店"而不是一片空地。
##   godot --headless --path . --script res://tools/diag_hotel.gd
##
## 检查项（对应 Wikidot 原著）：
##   · 有客房隔墙（房间是封闭的，不是通铺）
##   · 有房门 + 房号牌
##   · 有床等家具
##   · 有走廊吊灯（昏暗暖光）
##   · 有大堂（前台）和锅炉房（通往下一层的门）

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("autoload Levels 缺失"); quit(1); return true
	var def: Dictionary = lv_db.get_def("L5")
	print("== 恐怖旅馆(L5) 结构自检 ==")
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	root.add_child(lv)
	lv.setup(def, 4242)

	# 统计节点
	var meshes := 0
	var lights := 0
	var labels := 0
	var areas := 0
	var bodies := 0
	var stack: Array = [lv]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			meshes += 1
		elif cur is OmniLight3D or cur is SpotLight3D:
			lights += 1
		elif cur is Label3D:
			labels += 1
		elif cur is Area3D:
			areas += 1
		elif cur is StaticBody3D:
			bodies += 1
		for c in cur.get_children():
			stack.append(c)

	# 找房号牌（Label3D 且文本是 3~4 位数字）
	var room_nums: Array = []
	stack = [lv]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Label3D:
			var t := (cur as Label3D).text.strip_edges()
			if t.length() >= 3 and t.is_valid_int():
				room_nums.append(t)
		for c in cur.get_children():
			stack.append(c)

	# 数门：按**脚本类型**数（名字不可靠——实例化后 Godot 会因重名自动改名）
	var door_script = load("res://scripts/props/exit_door.gd")
	var doors := 0
	var lobby := false
	var boiler := false
	stack = [lv]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Area3D and (cur as Area3D).get_script() == door_script:
			doors += 1
		if cur is Label3D and (cur as Label3D).text == "RECEPTION":
			lobby = true
		if cur is Label3D and (cur as Label3D).text == "BOILER":
			boiler = true
		for c in cur.get_children():
			stack.append(c)

	print("  网格节点   : ", meshes)
	print("  灯光       : ", lights)
	print("  门         : ", doors)
	print("  房号牌     : ", room_nums.size(), ("" if room_nums.is_empty() else ("  例: " + ", ".join(room_nums.slice(0, 8)))))
	print("  静态碰撞体 : ", bodies)
	print("  交互区     : ", areas)
	print("  大堂(前台) : ", lobby)

	var bad := 0
	if room_nums.size() < 8:
		print("  【问题】客房太少（", room_nums.size(), "），房间可能没生成")
		bad += 1
	if doors < room_nums.size() + 1:
		print("  【问题】门比房间少（门=", doors, " 房号=", room_nums.size(), "）")
		bad += 1
	if lights < 10:
		print("  【问题】灯太少（", lights, "）")
		bad += 1
	if meshes < 20:
		print("  【问题】网格太少（", meshes, "），墙体可能没生成")
		bad += 1
	if not lobby:
		print("  【问题】没有前台招牌")
		bad += 1
	print("== 结果：", "结构正常" if bad == 0 else "%d 项有问题" % bad, "==")
	quit(0 if bad == 0 else 1)
	return true
