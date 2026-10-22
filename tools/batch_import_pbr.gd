extends SceneTree
## 批量配置 assets/textures/ 下 11 套（33 张）PBR 贴图的导入设置。
##
## 设置规范：
##   - diff 图：sRGB (channel_pack=0)、开 mipmap、VRAM 压缩
##   - nor 图：Linear (normal_map=1 RGTC)、开 mipmap、VRAM 压缩
##   - arm 图：Linear (channel_pack=1)、开 mipmap、VRAM 压缩

const TEX_DIR := "res://assets/textures"

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run()
	return true

func _run() -> void:
	var global_dir := ProjectSettings.globalize_path(TEX_DIR)
	var dir := DirAccess.open(global_dir)
	if dir == null:
		push_error("[batch_import_pbr] 无法打开目录: " + global_dir)
		quit(1)
		return

	var files: Array = []
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if not dir.current_is_dir() and fn.ends_with(".import"):
			var base_name := fn.trim_suffix(".import")
			if base_name.ends_with(".jpg") or base_name.ends_with(".png"):
				files.append(global_dir + "/" + fn)
		fn = dir.get_next()
	dir.list_dir_end()
	files.sort()

	print("[batch_import_pbr] 找到 %d 个 .import 文件" % files.size())
	var updated_count := 0

	for imp_path: String in files:
		var cfg := ConfigFile.new()
		var err := cfg.load(imp_path)
		if err != OK:
			push_error("无法读取: " + imp_path)
			continue

		var fname := imp_path.get_file().to_lower()
		var is_diff := fname.contains("_diff_") or fname.contains("_albedo_")
		var is_nor := fname.contains("_nor_") or fname.contains("normal")
		var is_arm := fname.contains("_arm_") or fname.contains("_orm_")

		# 统一开 mipmap 与 VRAM 压缩
		cfg.set_value("params", "mipmaps/generate", true)
		cfg.set_value("params", "detect_3d/compress_to", 0)
		cfg.set_value("params", "compress/mode", 2) # VRAM 压缩

		if is_diff:
			# 漫反射：sRGB (channel_pack=0)，非法线
			cfg.set_value("params", "compress/normal_map", 0)
			cfg.set_value("params", "compress/channel_pack", 0)
		elif is_nor:
			# 法线贴图：必须 Linear (normal_map=1)，RGTC 专用压缩
			cfg.set_value("params", "compress/normal_map", 1)
			cfg.set_value("params", "compress/channel_pack", 0)
		elif is_arm:
			# ARM 复合贴图：非色彩数据，Linear (channel_pack=1)，非法线
			cfg.set_value("params", "compress/normal_map", 0)
			cfg.set_value("params", "compress/channel_pack", 1)
		else:
			continue

		var save_err := cfg.save(imp_path)
		if save_err == OK:
			updated_count += 1
			print("  [OK] %-36s (diff:%s, nor:%s, arm:%s)" % [
				fname.trim_suffix(".import"), is_diff, is_nor, is_arm
			])
		else:
			push_error("保存失败: " + imp_path)

	print("[batch_import_pbr] 成功更新 %d 个 .import 配置文件。" % updated_count)
	quit(0)
