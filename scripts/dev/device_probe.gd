extends Node
## 开发用：验证"手机能不能打开"。用逐帧状态机，不用 await。
## 挂在 scenes/_shot.tscn 上，用 -- --devicetest 触发。

var _t := 0.0
var _stage := 0
var _pl
var _comp
var _inv

func run() -> void:
	print("== 手机/设备自检 ==")
	_pl = get_tree().get_first_node_in_group("player")
	if _pl == null:
		print("  找不到 player")
		return
	_pl.give("phone", 1)
	for c in get_tree().get_nodes_in_group("ui"):
		if c.get("os_name") != null:
			_comp = c
		if c.has_method("open_crafting"):
			_inv = c
	print("  computer_ui=", _comp != null, "  inventory_ui=", _inv != null)
	if _comp == null:
		return
	var flat: Array = _pl.get_inventory()
	var idx := -1
	for i in range(flat.size()):
		if not flat[i].is_empty() and str(flat[i].get("id", "")) == "phone":
			idx = i
			break
	if idx >= 9:
		_pl.set_flat_item(0, flat[idx].duplicate(true))
		_pl.set_flat_item(idx, {})
		_pl.inv_updated()
		idx = 0
	if idx >= 0:
		_pl.hot = idx
	print("  选中手机并按下使用键……（等开机动画）")
	_pl.use_held(false)
	_stage = 1

func _process(delta: float) -> void:
	if _stage == 0:
		return
	_t += delta
	if _stage == 1 and _t > 1.8:
		_stage = 2
		var lr = _comp.get("layer_root")
		print("  layer_root = ", "有" if lr != null else "【null！界面没建出来】")
		if lr != null:
			print("    子节点数=", (lr as Node).get_child_count(), "  可见=", (lr as Control).visible)
			var kinds: Array = []
			for c in (lr as Node).get_children():
				kinds.append(c.get_class())
			print("    构成: ", kinds)
		print("  computer_ui.visible=", _comp.visible, "  ui_locked=", _pl.ui_locked)
		_comp.close_all()
	elif _stage == 2 and _t > 2.1:
		_stage = 3
		print("  关闭后 ui_locked=", _pl.ui_locked, "  mouse=", Input.mouse_mode)
		if _inv:
			_inv.open_crafting(true)
	elif _stage == 3 and _t > 2.4:
		_stage = 4
		var panel = _inv.get("panel")
		print("  合成表 panel.visible=", (panel as Control).visible if panel else "?",
			"  面板子节点=", (panel as Node).get_child_count() if panel else "?")
		_inv.close()
		print("== 完 ==")
