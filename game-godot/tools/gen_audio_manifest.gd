extends SceneTree

## 生成音频清单：把 assets/audio 下所有 ogg 的相对路径写成一份 GDScript 常量。
##
## 为什么需要它：导出后的 PCK 里 DirAccess 扫不到 .ogg（目录能进、文件列不出来），
## 结果正式包里 Audio 的索引是空的，一个音效都放不出来。
## 改成编译期生成的显式清单，运行时逐个 load()，不依赖目录遍历。
##
##   godot --headless --path . --script res://tools/gen_audio_manifest.gd

const OUT := "res://scripts/core/audio_manifest.gd"

var done := false

func _process(_delta: float) -> bool:
	if done:
		return true
	done = true
	var files: Array = []
	_scan("res://assets/audio", "", files)
	files.sort()
	var lines: Array = []
	lines.append("extends RefCounted")
	lines.append("## 自动生成，勿手改。由 tools/gen_audio_manifest.gd 产出。")
	lines.append("## 导出包里 DirAccess 扫不到 .ogg，所以这里把清单写死。")
	lines.append("const FILES := [")
	for f in files:
		lines.append("\t\"%s\"," % f)
	lines.append("]")
	lines.append("")
	var fa := FileAccess.open(OUT, FileAccess.WRITE)
	if fa == null:
		print("cannot write ", OUT)
		quit(1)
		return true
	fa.store_string("\n".join(lines))
	fa.close()
	print("wrote ", files.size(), " entries -> ", OUT)
	quit(0)
	return true

func _scan(dir_path: String, prefix: String, out: Array) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if d.current_is_dir():
			if not f.begins_with("."):
				_scan(dir_path.path_join(f), prefix + f + "/", out)
		elif f.ends_with(".ogg"):
			out.append(prefix + f.trim_suffix(".ogg"))
		f = d.get_next()
	d.list_dir_end()
