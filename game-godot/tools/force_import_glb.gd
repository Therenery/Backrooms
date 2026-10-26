extends SceneTree
## 强制导入 assets/models/imported/ 下所有还没有 .import 元数据的 .glb。
##
## 背景：新增的 glb 不会自动进 Godot 的导入库，而本项目不允许用 shell 直接跑
## `godot --import`（沙箱会拦 user:// 写入导致段错误）。
## 办法：在脚本里对每个 glb 掉一次 load()，资源加载器会顺便把它导入掉。
##
##   godot --headless --path . --script res://tools/force_import_glb.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var dirs := ["res://assets/models/imported", "res://assets/models"]
	var found := 0
	var ok := 0
	var failed: Array = []
	for d in dirs:
		found += _scan_dir(str(d), ok, failed)
	print("== 强制导入 .glb ==")
	print("找到 ", found, " 个 glb")
	print("成功加载 ", ok)
	if not failed.is_empty():
		print("失败 ", failed.size(), ": ", failed.slice(0, 20))
	print("== 结束 ==")
	quit(0 if failed.is_empty() else 1)
	return true

func _scan_dir(path: String, ok: int, failed: Array) -> int:
	var d := DirAccess.open(path)
	if d == null:
		return 0
	var n := 0
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		var full := path.path_join(f)
		if d.current_is_dir():
			n += _scan_dir(full, ok, failed)
		elif f.to_lower().ends_with(".glb") or f.to_lower().ends_with(".gltf"):
			n += 1
			var res = load(full)
			if res != null:
				ok += 1
			else:
				failed.append(full)
		f = d.get_next()
	d.list_dir_end()
	return n
