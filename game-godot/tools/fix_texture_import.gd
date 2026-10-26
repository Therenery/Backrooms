@tool
extends EditorScript
## 修正 assets/textures/ 下所有贴图的导入设置。**必须在编辑器里运行**
## （编辑器里打开本脚本 → 菜单 File > Run，或 Ctrl+Shift+X）。
##
## 为什么必须做这一步：
## 下载回来的 PNG 默认 `mipmaps/generate=false`。没有 mipmap 的贴图在斜视角下
## 会严重拉丝、闪烁，各向异性过滤也救不了——这正是"某些角度贴图变成一条条"的原因。
##
## 这个脚本做四件事：
##   1. 开启 mipmap 生成
##   2. 识别 3D 用途（正确压缩）
##   3. 压缩模式设成 VRAM 压缩（显存里更省、采样更快）
##   4. 法线贴图开启 normal_map 标志（*normal*.png）

const TEX_DIR := "res://assets/textures"

func _run() -> void:
	var files: Array = []
	_collect(TEX_DIR, files)
	if files.is_empty():
		print("[import_fix] ", TEX_DIR, " 下没有贴图")
		return
	print("[import_fix] 共 ", files.size(), " 张贴图")
	var changed := 0
	for f in files:
		if not (f.ends_with(".png") or f.ends_with(".jpg")):
			continue
		var is_normal: bool = str(f).get_file().to_lower().contains("normal")
		# 1) 开启 mipmap（关键）
		var need := false
		if not ResourceLoader.exists(f, "CompressedTexture2D"):
			# 还没导入过：直接改源文件的默认设置也没用，交给下面 set_initialization
			pass
		if EditorInterface.get_resource_filesystem().get_file_type(f) != "":
			pass
		# 直接改 .import 文件最稳
		var imp: String = str(f) + ".import"
		if not FileAccess.file_exists(imp):
			print("  跳过（还没有 .import，先让编辑器导入一次）: ", f)
			continue
		var cfg := ConfigFile.new()
		if cfg.load(imp) != OK:
			continue
		var before := str(cfg.get_value("params", "mipmaps/generate", false))
		cfg.set_value("params", "mipmaps/generate", true)
		cfg.set_value("params", "detect_3d/compress_to", 1)
		cfg.set_value("params", "compress/mode", 2)          # VRAM 压缩
		cfg.set_value("params", "compress/normal_map", 1 if is_normal else 0)
		cfg.set_value("params", "process/fix_alpha_border", true)
		if cfg.save(imp) == OK:
			changed += 1
			if before != "true":
				print("  开启 mipmap: ", f, ("（法线贴图）" if is_normal else ""))
	print("[import_fix] 修改了 ", changed, " 个 .import 文件，现在重新导入……")
	EditorInterface.get_resource_filesystem().scan()
	await Engine.get_main_loop().create_timer(0.5).timeout
	print("[import_fix] 完成。若画面仍异常，重启一次编辑器。")

func _collect(dir_path: String, out: Array) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		var full := dir_path.path_join(n)
		if d.current_is_dir():
			if not n.begins_with("."):
				_collect(full, out)
		elif n.ends_with(".png") or n.ends_with(".jpg"):
			out.append(full)
		n = d.get_next()
	d.list_dir_end()
