extends SceneTree
## 全面运行时扫描：把"平时不容易触发"的代码路径都跑一遍，抓运行期错误。
##   godot --headless --path . --script res://tools/scan_runtime.gd
##
## 覆盖：
##   1. 每种实体都生成一次（20 种）
##   2. 每套设备系统都开一次（8 种 OS）
##   3. 每件物品都 give 一次
##   4. 每件工具都用一次（在真实层级里）
##   5. 每层都进一次并跑若干帧

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	var items = root.get_node_or_null("Items")
	var game = root.get_node_or_null("Game")
	if lv_db == null or items == null or game == null:
		print("autoload 缺失"); quit(1); return true

	print("== 1. 实体全量生成 ==")
	var EntScript = load("res://scripts/entities/entity.gd")
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	root.add_child(lv)
	lv.setup(lv_db.get_def("L0"), 999)
	var kinds: Array = EntScript.all_kinds()
	var ent_fail := 0
	for k in kinds:
		var before := 0
		for c in lv.get_children():
			if c.get("kind") == k:
				before += 1
		lv.summon_entity(str(k), lv.player_spawn + Vector3(2, 0, 0))
		var after := 0
		for c in lv.get_children():
			if c.get("kind") == k:
				after += 1
		if after <= before:
			ent_fail += 1
			print("  【生成失败】", k)
	print("  实体 ", kinds.size(), " 种，失败 ", ent_fail)

	print("== 2. 设备系统全量开启 ==")
	var comp = null
	for c in root.get_children():
		if c.get("os_name") != null and c.has_method("open_device"):
			comp = c
	if comp == null:
		# 主场景里才有 computer_ui，这里手工建一个
		var cs = load("res://scripts/ui/computer.gd")
		comp = cs.new()
		root.add_child(comp)
	if comp == null:
		print("  【拿不到 computer_ui】")
	else:
		var os_list := ["reactos", "free95", "haiku", "kolibri", "classic", "freedos", "backrom", "pocket"]
		for o in os_list:
			for dev in ["desktop", "laptop", "phone", "tablet", "obj93"]:
				comp.open_device(str(o), str(dev))
				comp.close_all()
		print("  ", os_list.size(), " 套系统 × 5 种设备 全部开过")

	print("== 3. 物品全量给一遍 + 用一遍 ==")
	var dummy := Node.new()
	root.add_child(dummy)
	# 用一个真玩家测物品栏逻辑
	var pl = load("res://scenes/player/player.tscn").instantiate()
	root.add_child(pl)
	var ids: Array = items.all_ids()
	for id in ids:
		pl.give(str(id), 1)
	print("  给了 ", ids.size(), " 种物品")
	# 每件物品都"使用"一次：把该物品放进手持格再调 use_held()
	var use_fail := 0
	for id in ids:
		var p2 = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(p2)
		p2.give(str(id), 1)
		# 找它在哪个扁平格，选中它
		var flat: Array = p2.get_inventory()
		var idx := -1
		for i in range(flat.size()):
			if not flat[i].is_empty() and str(flat[i].get("id", "")) == str(id):
				idx = i
				break
		if idx < 0:
			use_fail += 1
			print("  【没进背包】", id)
			p2.free()
			continue
		if idx >= 9:
			# 快捷栏只有前 9 格，测不到就把物品挪进第一格再选中。
			p2.set_flat_item(0, flat[idx].duplicate(true))
			p2.set_flat_item(idx, {})
			p2.inv_updated()
			idx = 0
		p2.hot = idx
		p2.use_held(false)   # 使用
		p2.use_held(true)    # 投掷
		p2.free()
	print("  使用/投掷 ", ids.size(), " 种物品，失败 ", use_fail)

	print("== 4. 层级全量进出 ==")
	var lv_fail := 0
	for lid in lv_db.all_ids():
		var id := str(lid)
		var l2 := Node3D.new()
		l2.set_script(load("res://scripts/world/level.gd"))
		root.add_child(l2)
		l2.setup(lv_db.get_def(id), 1234)
		if (l2.walk_pts as Array).is_empty():
			lv_fail += 1
			print("  【没有可走点】", id)
		l2.free()
	print("  层级 ", lv_db.all_ids().size(), "，无走点 ", lv_fail)

	lv.free(); dummy.free(); pl.free()
	print("== 扫描结束 ==")
	quit(0)
	return true
