extends SceneTree
## 引用盘点：从 main_scene 出发建引用图，找出未被引用的模型与贴图。
##
## 用法：godot --headless --path . --script res://tools/audit_refs.gd
## 输出：docs/ASSET_AUDIT.md（含每项体积）+ 控制台汇总。
##
## 引用图的构建方式（保守策略，宁可漏判不误删）：
##   1. 运行时文本池：scripts/、scenes/、autoload/、mods/、project.godot、
##      default_bus_layout.tres 里所有带引号的字符串字面量（tscn 的 ext_resource、
##      load/preload 路径、传给 ModelsDB.spawn 的逻辑名、动态拼路径的 tex_id 全在里面）。
##   2. models.gd 的 CATALOG：值命中模型文件 + 键出现在运行时字面量 -> 已引用。
##   3. 扁平目录 imported/kenney、imported/user：文件 stem 出现在字面量 -> 已引用。
##   4. 贴图三种命中：完整路径字面量 / stem 字面量 / 「词干_类型_分辨率」规则
##      （geom.gd 的 _tex_path 用 "<tex_id>_diff_1k.jpg" 动态拼路径）。
##   5. 已引用 gltf 的 JSON 里 images[].uri 指到的贴图 -> 已引用。
##   6. tools/、docs/ 单独扫一遍做「仅工具引用」标注（不删，只留档）。
##
## 误判风险已知点：
##   - 运行时如果存在完全由数据驱动的名字拼接（字面量里查不到），会漏标为未引用；
##     所以 CATALOG 键、贴图词干都要求在字面量池里能找到才算已引用，方向是保守的。

const RUNTIME_DIRS := ["res://scripts", "res://scenes", "res://autoload", "res://mods"]
const TOOL_DIRS := ["res://tools"]
const RUNTIME_FILES := [
	"res://project.godot", "res://default_bus_layout.tres",
	"res://scenes/main.tscn",
]
const MODELS_ROOT := "res://assets/models"
const TEXTURES_ROOT := "res://assets/textures"
const OUT_PATH := "res://docs/ASSET_AUDIT.md"

var _runtime_lits := {}
var _tool_lits := {}
var _catalog := {}        # key -> 相对路径（不带扩展名）
var _model_files := []    # [path, size]
var _tex_files := []      # [path, size]
var _used_gltf := {}      # 已引用 gltf 的目录 -> true（用于解析其贴图 uri）

func _process(_d: float) -> bool:
	_collect_literals()
	_parse_catalog()
	_walk_assets(MODELS_ROOT, _model_files, ["gltf", "glb"])
	_walk_assets(TEXTURES_ROOT, _tex_files, ["jpg", "jpeg", "png", "webp"])
	# 模型目录里的贴图也要盘（imported/*/textures/*.jpg、user 旁边的散装 Image_*）
	var model_dir_tex := []
	_walk_assets(MODELS_ROOT, model_dir_tex, ["jpg", "jpeg", "png", "webp"])
	_tex_files += model_dir_tex
	# gltf 还会引用同目录/相对路径的贴图，单独收一遍
	var gltf_uris := {}
	for mf in _model_files:
		if not _is_used_model(mf[0]):
			continue
		if mf[0].ends_with(".gltf"):
			_used_gltf[mf[0]] = true
			_collect_gltf_uris(mf[0], gltf_uris)
		elif mf[0].ends_with(".glb"):
			# glb 也允许外挂贴图（backrooms_kit 就是 glb + 旁边 jpg）
			_used_gltf[mf[0]] = true
			_collect_glb_uris(mf[0], gltf_uris)
	var lines := []
	lines.append("# 资源引用盘点（ASSET AUDIT）")
	lines.append("")
	lines.append("生成方式：`tools/audit_refs.gd`（headless 跑），从 `project.godot` 的 main_scene 出发，")
	lines.append("沿 tscn/ext_resource、load/preload、CATALOG 逻辑名、动态拼路径的 tex_id 建引用图。")
	lines.append("策略保守：只有运行时字面量池里完全找不到的才算未引用。")
	lines.append("")
	var unused_models := _filter_unused(_model_files, func(p: String) -> bool: return _is_used_model(p))
	var unused_tex := _filter_unused(_tex_files, func(p: String) -> bool: return _is_used_tex(p, gltf_uris))
	var tool_only_models := _filter_tool_only(unused_models)
	var tool_only_tex := _filter_tool_only(unused_tex)
	_emit_section(lines, "未被引用的模型", unused_models, tool_only_models)
	_emit_section(lines, "未被引用的贴图", unused_tex, tool_only_tex)
	_emit_catalog_unused(lines)
	_emit_summary(lines, unused_models, unused_tex)
	var f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	print("已写入 ", OUT_PATH)
	print("未引用模型 %d 个 / 未引用贴图 %d 个，详见文档" % [unused_models.size(), unused_tex.size()])
	quit(0)
	return true

# ------------------------------------------------------------------ 字面量收集

func _collect_literals() -> void:
	for d in RUNTIME_DIRS:
		_scan_text_files(d, _runtime_lits)
	for p in RUNTIME_FILES:
		_eat_text(p, _runtime_lits)
	for d in TOOL_DIRS:
		_scan_text_files(d, _tool_lits)

func _scan_text_files(dir_path: String, pool: Dictionary) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		var full := dir_path.path_join(fn)
		if d.current_is_dir():
			if not fn.begins_with("."):
				_scan_text_files(full, pool)
		elif fn.ends_with(".gd") or fn.ends_with(".tscn") or fn.ends_with(".tres") \
				or fn.ends_with(".json") or fn.ends_with(".cfg"):
			# 注意：不扫 *.import —— .import 里带 source_file=自身路径，会把所有资源自引用成"已引用"
			_eat_text(full, pool)
		fn = d.get_next()
	d.list_dir_end()

func _eat_text(path: String, pool: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile("\"([^\"]{2,300})\"")
	for m in re.search_all(txt):
		pool[m.get_string(1)] = true
	re.compile("'([^']{2,300})'")
	for m in re.search_all(txt):
		pool[m.get_string(1)] = true

func _parse_catalog() -> void:
	var f := FileAccess.open("res://scripts/world/models.gd", FileAccess.READ)
	if f == null:
		push_error("读不到 models.gd")
		return
	var inside := false
	while not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("const CATALOG"):
			inside = true
			continue
		if inside:
			if line.begins_with("}"):
				break
			var m := RegEx.new()
			m.compile("\"([A-Za-z0-9_]+)\":\\s*\"([^\"]+)\"")
			var r := m.search(line)
			if r != null:
				_catalog[r.get_string(1)] = r.get_string(2)

# ------------------------------------------------------------------ 资源枚举

func _walk_assets(dir_path: String, out: Array, exts: Array) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		var full := dir_path.path_join(fn)
		if d.current_is_dir():
			if not fn.begins_with("."):
				_walk_assets(full, out, exts)
		else:
			var ext := fn.get_extension().to_lower()
			if ext in exts and not fn.ends_with(".import"):
				out.append([full, _file_size(full)])
		fn = d.get_next()
	d.list_dir_end()

func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return int(n)

# ------------------------------------------------------------------ 引用判定

func _lit_has(pool: Dictionary, token: String) -> bool:
	return pool.has(token)

func _is_used_model(path: String) -> bool:
	if _lit_has(_runtime_lits, path):
		return true
	var stem := path.get_basename().get_file()
	# ① stem 直接命中（扁平目录 kenney/user、tscn ext_resource 等）
	if _lit_has(_runtime_lits, stem):
		return true
	# ② CATALOG：值命中 -> 键必须出现在运行时字面量里
	for k in _catalog.keys():
		var rel := str(_catalog[k])
		if path.begins_with(MODELS_ROOT + "/" + rel + "."):
			return _lit_has(_runtime_lits, str(k))
	return false

## 贴图词干规则：yellow_wallpaper_diff_1k -> yellow_wallpaper
const TEX_KIND_RE := "^(.+)_(diff|albedo|nor_gl|normal|arm|ao|rough|roughness|metal|emissive|displacement|height)(_1k|_2k|_4k|_512|_0512)?$"

func _is_used_tex(path: String, gltf_uris: Dictionary) -> bool:
	if _lit_has(_runtime_lits, path):
		return true
	var stem := path.get_basename().get_file()
	if _lit_has(_runtime_lits, stem):
		return true
	# 已引用 gltf 的外挂贴图（uri 相对解析已在收集阶段对齐到 res:// 路径）
	if gltf_uris.has(path):
		return true
	var m := RegEx.new()
	m.compile(TEX_KIND_RE)
	var r := m.search(stem)
	if r != null and _lit_has(_runtime_lits, r.get_string(1)):
		return true
	return false

func _collect_gltf_uris(gltf_path: String, out: Dictionary) -> void:
	var f := FileAccess.open(gltf_path, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	_eat_gltf_images(gltf_path, data, out)

## glb：12 字节文件头 + JSON chunk（4 字节长度 + 4 字节类型 + 数据）
func _collect_glb_uris(glb_path: String, out: Dictionary) -> void:
	var f := FileAccess.open(glb_path, FileAccess.READ)
	if f == null:
		return
	f.seek(12)
	var chunk_len := f.get_32()
	var chunk_type := f.get_32()
	if chunk_type != 0x4E4F534A: # "JSON"
		f.close()
		return
	var json_txt := f.get_buffer(chunk_len).get_string_from_utf8()
	f.close()
	var data = JSON.parse_string(json_txt)
	_eat_gltf_images(glb_path, data, out)

func _eat_gltf_images(model_path: String, data, out: Dictionary) -> void:
	if data == null or not (data is Dictionary) or not data.has("images"):
		return
	var base := model_path.get_base_dir()
	for img in data["images"]:
		if not (img is Dictionary) or not img.has("uri"):
			continue
		var uri := str(img["uri"])
		if uri.begins_with("data:"):
			continue
		# uri 可能带 URL 编码与子目录
		var p := base.path_join(uri.replace("%20", " ")).simplify_path()
		if not p.begins_with("res://"):
			p = "res://" + p
		out[p] = true

# ------------------------------------------------------------------ 输出

func _filter_unused(files: Array, used_fn: Callable) -> Array:
	var out := []
	for f in files:
		if not used_fn.call(f[0]):
			out.append(f)
	return out

## 在未引用集合里再标注「tools/ 还在引用」的（保.delete 手、只留档）
func _filter_tool_only(unused: Array) -> Dictionary:
	var out := {}
	for f in unused:
		var p := str(f[0])
		var stem := p.get_basename().get_file()
		if _lit_has(_tool_lits, p) or _lit_has(_tool_lits, stem):
			out[p] = true
	return out

func _emit_section(lines: Array, title: String, items: Array, tool_only: Dictionary) -> void:
	lines.append("## " + title)
	lines.append("")
	var total := 0
	var tool_total := 0
	for it in items:
		var sz := int(it[1])
		total += sz
		if tool_only.has(str(it[0])):
			tool_total += sz
	lines.append("共 %d 项，合计 %s（其中 tools/ 引用 %s，建议保留或先改工具）" % [
		items.size(), _human(total), _human(tool_total)])
	lines.append("")
	lines.append("| 文件 | 体积 | 备注 |")
	lines.append("|------|------|------|")
	for it in items:
		var p := str(it[0])
		var note := ""
		if tool_only.has(p):
			note = "tools/ 引用"
		lines.append("| %s | %s | %s |" % [p.trim_prefix("res://"), _human(int(it[1])), note])
	lines.append("")

func _emit_catalog_unused(lines: Array) -> void:
	var unused_keys := []
	for k in _catalog.keys():
		if not _lit_has(_runtime_lits, str(k)):
			unused_keys.append(str(k))
	lines.append("## CATALOG 里运行时无人调用的逻辑名")
	lines.append("")
	lines.append("这些键对应的模型文件若同时未出现在上表，说明文件还有 stem 级引用，先不动；")
	lines.append("键本身可以择机清理。")
	lines.append("")
	if unused_keys.is_empty():
		lines.append("（无）")
	else:
		for k in unused_keys:
			lines.append("- " + k)
	lines.append("")

func _emit_summary(lines: Array, unused_models: Array, unused_tex: Array) -> void:
	var tm := 0
	for it in unused_models:
		tm += int(it[1])
	var tt := 0
	for it in unused_tex:
		tt += int(it[1])
	lines.append("## 汇总")
	lines.append("")
	lines.append("| 类别 | 项数 | 体积 |")
	lines.append("|------|------|------|")
	lines.append("| 未引用模型 | %d | %s |" % [unused_models.size(), _human(tm)])
	lines.append("| 未引用贴图 | %d | %s |" % [unused_tex.size(), _human(tt)])
	lines.append("| 合计 | - | %s |" % _human(tm + tt))
	lines.append("")
	lines.append("删除前先在本文件留档；tools/ 引用的项移到仓库外备份目录。")

func _human(n: int) -> String:
	if n >= 1024 * 1024:
		return "%.1f MB" % (n / 1048576.0)
	return "%.1f KB" % (n / 1024.0)
