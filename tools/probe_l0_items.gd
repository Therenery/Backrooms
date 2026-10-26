extends SceneTree
## 6 件原本“捡起来没反应”的物品验收探针：
##   crafting_kit / wood / nails / backos / backpack / wallet
## 用法（在项目根目录）：
##   godot --headless --path . --script res://tools/probe_l0_items.gd
## 退出码 0 = 全部通过。

var frame := 0
var done := false
var lv: Node3D
var pl
var game
var items
var levels
var recipes
var lang
var fails: Array[String] = []

func _process(_delta: float) -> bool:
	frame += 1
	if frame == 1:
		game = root.get_node_or_null("Game")
		items = root.get_node_or_null("Items")
		levels = root.get_node_or_null("Levels")
		recipes = root.get_node_or_null("Recipes")
		lang = root.get_node_or_null("L")
		if game == null or items == null or levels == null \
				or recipes == null or lang == null:
			print("autoload 缺失")
			quit(1)
			return true
		game.new_world(424242, "normal", "survival", "item_probe")
		lv = Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		# 先 setup 再入树：_ready() 才会建分块流式加载器和出生点。
		lv.setup(levels.get_def("L0"), 424242)
		root.add_child(lv)
		pl = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(pl)
		pl.global_position = lv.get_spawn()
		game.enter_level("L0")
		return false
	# 等物理空间和玩家相机就绪
	if frame == 30 and not done:
		done = true
		_run()
		print("---- result: %s ----" % ("PASS" if fails.is_empty() else "FAIL %d" % fails.size()))
		quit(0 if fails.is_empty() else 1)
		return true
	return false

func _check(ok: bool, what: String) -> void:
	if ok:
		print("  OK   ", what)
	else:
		print("  FAIL ", what)
		fails.append(what)

func _hold(id: String, meta := {}) -> void:
	pl.hot = 0
	pl.inv[27] = {"id": id, "n": 1, "meta": meta.duplicate(true)}

func _count_crafting(n: Node) -> int:
	var c := 0
	if n.has_method("ilabel") and n.has_method("interact"):
		if str(n.ilabel(pl)) == str(lang.t("interact_craft")):
			c += 1
	for ch in n.get_children():
		c += _count_crafting(ch)
	return c

func _run() -> void:
	print("---- L0 six-item probe ----")
	var need := ["crafting_kit", "wood", "nails", "backos", "backpack", "wallet"]
	for id in need:
		var d: Dictionary = items.get_def(id)
		_check(not d.is_empty(), "item exists: " + id)
		_check(str(d.get("desc_zh", "")) != "", "desc: " + id)

	# 木料 + 钉子 -> 工作台套件（随身 2×2 配方）
	var r1: Dictionary = recipes.match_recipe(["wood", "wood", "nails", "nails"], false)
	_check(str(r1.get("out", "")) == "crafting_kit", "recipe: wood x2 + nails x2 -> crafting_kit")
	# BackOS + 笔记本 -> Object 93（需要合成台）
	var r2: Dictionary = recipes.match_recipe(["laptop", "backos"], true)
	_check(str(r2.get("out", "")) == "obj93", "recipe: laptop + backos -> obj93")

	# 三件材料/系统盘：使用后给提示，不消耗
	for id in ["wood", "nails", "backos"]:
		_hold(id)
		var n0: int = pl.has_item(id)
		pl.use_held(false)
		_check(pl.has_item(id) == n0, "use leaves item in pack: " + id)
		_check(str(items.get_def(id).get("use_msg_key", "")) != "", "use text: " + id)

	# 双肩包：背上后 +9 格，物品消耗
	_hold("backpack")
	pl.use_held(false)
	_check(bool(game.pack_worn), "backpack worn")
	_check(pl.inv.size() == 45 and pl.inv_capacity() == 45, "inventory capacity 45")
	_check(pl.has_item("backpack") == 0, "backpack consumed")

	# 工作台套件：朝地面放置，消耗 1 件
	pl.get_node("Head").rotation.x = -1.15
	var c0 := _count_crafting(lv)
	_hold("crafting_kit")
	pl.use_held(false)
	var c1 := _count_crafting(lv)
	_check(c1 == c0 + 1, "crafting_kit places a workbench (%d -> %d)" % [c0, c1])
	_check(pl.has_item("crafting_kit") == 0, "crafting_kit consumed")
	pl.get_node("Head").rotation.x = 0.0

	# 钱包：第一次翻出一枚冲压币，之后不再产出
	_hold("wallet")
	var p0: int = pl.has_item("presses")
	pl.use_held(false)
	_check(pl.has_item("presses") == p0 + 1, "wallet yields 1 press")
	_check(bool(pl.inv[27].get("meta", {}).get("searched", false)), "wallet marked searched")
	pl.use_held(false)
	_check(pl.has_item("presses") == p0 + 1, "wallet yields only once")
	_check(pl.has_item("wallet") == 1, "wallet stays in inventory")
