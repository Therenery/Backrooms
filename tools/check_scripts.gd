extends SceneTree
## 开发用自检（辅助）：把 scripts/ 下所有 .gd 都 load 一遍，报出纯语法错误。
##
## 用法（在 game-godot 目录）：
##   godot --headless --path . --script res://tools/check_scripts.gd
##
## 注意：在 --script 模式下，Godot 不注册 autoload（L/Game/Items/Net…）也不注册
## class_name（Geom/Props/Pickups），所以引用它们的脚本会误报
## "Identifier not found"。这个脚本只用来抓纯语法错误。
## 判定工程是否完好请用：tools/smoke_levels.gd 与 tools/smoke_play.gd
## （它们会真正加载全部运行时脚本），或者直接开一次编辑器/游戏。

var _done := false

func _collect(dir_path: String, out: Array) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if d.current_is_dir():
			if not n.begins_with("."):
				_collect(dir_path.path_join(n), out)
		elif n.ends_with(".gd"):
			out.append(dir_path.path_join(n))
		n = d.get_next()
	d.list_dir_end()

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var files: Array = []
	_collect("res://scripts", files)
	files.sort()
	var failed: Array = []
	for f in files:
		var res := load(f)
		if res == null or not (res is GDScript):
			failed.append(f)
			continue
		# load() 对"被别的脚本 preload 过、但自己编译失败"的文件会返回一个
		# 非 null 的 GDScript 缓存对象，光判 null 会漏报（实测 vhs_overlay.gd
		# 解析失败时这里仍然 total 98 failed 0）。can_instantiate() 才是
		# "这份源码到底能不能编译"的可靠判据：能编译为 true，语法错为 false。
		# 注意不能用 reload()：--script 模式下 autoload 全局名未注册，
		# core/*.gd 会全部误报。
		if not (res as GDScript).can_instantiate():
			failed.append(f)
	print("---- syntax-only check ----")
	print("total: ", files.size(), "  failed: ", failed.size())
	for f in failed:
		print("  FAILED: ", f)
	if failed.is_empty():
		print("NO SYNTAX ERROR")
	quit(1 if not failed.is_empty() else 0)
	return true
