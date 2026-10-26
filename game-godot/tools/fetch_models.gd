extends SceneTree
## 下载 CC0 3D 模型并整理进 assets/models/。
##
## 来源（都是 CC0 1.0：可商用、免署名、允许再分发）：
##   Poly Haven  https://polyhaven.com/license   —— 写实 PBR 单体模型（家具/道具/管道/卷帘门）
##   Kenney      https://kenney.nl/assets/car-kit —— 低模套件（车辆）
##
## 用法（在 game-godot 目录）：
##   & $GODOT --headless --path . --script res://tools/fetch_models.gd
##   & $GODOT --headless --path . --script res://tools/fetch_models.gd -- --only furniture,props
##   & $GODOT --headless --path . --script res://tools/fetch_models.gd -- --size 1k
##   & $GODOT --headless --path . --script res://tools/fetch_models.gd -- --kenney car-kit,modular-buildings
##
## 下完重启编辑器导入。之后跑 tools/scan_models.gd 看尺寸，用来和层级网格对齐。
##
## 实现说明：不用 await，走逐帧状态机（原因见 fetch_textures.gd 顶部注释）。

const PH_FILES := "https://api.polyhaven.com/files/"
const OUT_DIR := "res://assets/models"

## Poly Haven 模型清单。按用途分组，方便 --only 单独下。
## 选材原则：室内办公楼/机构/工业，别用中世纪或古典家具。
const PH_MODELS := {
	"furniture": [
		"steel_frame_shelves_01", "steel_frame_shelves_02", "worn_metal_rack",
		"wooden_display_shelves_01", "vintage_wooden_drawer_01",
		"SchoolDesk_01", "SchoolChair_01", "plastic_monobloc_chair_01",
		"side_table_01", "sofa_02", "Ottoman_01",
	],
	"props": [
		"metal_trash_can", "cardboard_box_01", "WetFloorSign_01",
		"korean_fire_extinguisher_01", "fire_hydrant", "fire_alarm",
		"Television_01", "classic_laptop", "desk_lamp_arm_01",
		"korean_public_payphone_01", "security_camera_01",
		"power_box_01", "utility_box_01", "water_manhole_cover",
		"concrete_road_barrier", "trashbag",
	],
	"industrial": [
		"modular_airduct_rectangular_01", "modular_airduct_circular_01",
		"modular_industrial_pipes_01", "modular_pipes",
		"rollershutter_door", "rollershutter_window_01",
		"mounted_fluorescent_lights", "exterior_aircon_unit",
	],
	"nature": [
		"potted_plant_01", "potted_plant_02", "potted_plant_04",
		"planter_box_01", "planter_pot_clay",
	],
	# 手工器具 / 工具（后室里随处可见的"有人来过"痕迹）
	"tools": [
		"adjustable_wrench", "combination_wrench", "cross_pein_hammer",
		"pliers", "tongue_groove_pliers", "screwdriver", "screwdrivers_02",
		"metal_toolbox", "wooden_ladder", "wooden_axe_03", "fish_knife",
	],
	# 室内陈设（挂画、钟、床、灯）
	"interior": [
		"fancy_picture_frame_01", "hanging_picture_frame_02",
		"vintage_telephone_wall_clock", "wall_clock",
		"old_bed_frame", "vintage_day_bed", "throw_pillows_01",
		"industrial_caged_sconce", "metal_office_desk", "office_notepads",
		"small_plastic_torch", "football",
	],
	# 车与零件
	"vehicle_parts": [
		"covered_car", "old_tyre", "rusted_wheel_rim_02",
	],
	# 第二批家具（2026-10-25 补）：餐区、阅览区、储物区。
	# 之前这些位置全是方块或者拿别的模型凑，这一批都是 Poly Haven CC0，
	# 面数都在 3 万以内（modern_wooden_cabinet 2.5 万最高）。
	"furniture2": [
		"dining_table", "dining_chair_02", "painted_wooden_bench",
		"Shelf_01", "wooden_bookshelf_worn", "modern_wooden_cabinet",
		"plastic_crate_01", "wooden_picnic_table",
	],
}

## Kenney 套件（slug -> 目标子目录）。下载地址是页面里的一个 media 链接，动态抓取。
const KENNEY := {
	"car-kit": "vehicles",
	"modular-buildings": "buildings",
}

var _size := "1k"
var _only: Array = []
var _kenney: Array = []
var _phase := "start"
var _queue: Array = []          # 待下载文件 [{url, rel, base}]
var _qi := 0
var _sources: Array = []        # 待处理的模型 id 列表
var _si := 0
var _src_kind := "polyhaven"
var _ok: Array = []
var _fail: Array = []
var _http: HTTPRequest
var _meta: Dictionary = {}

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in range(a.size()):
		if a[i] == "--size" and i + 1 < a.size():
			_size = a[i + 1].to_lower()
		elif a[i] == "--only" and i + 1 < a.size():
			_only = a[i + 1].split(",")
		elif a[i] == "--kenney" and i + 1 < a.size():
			_kenney = a[i + 1].split(",")

func _process(_delta: float) -> bool:
	if _phase == "done":
		return true
	if _http != null:
		return false
	match _phase:
		"start":
			print("== 下载 CC0 模型  size=", _size, " ==")
			DirAccess.make_dir_recursive_absolute(OUT_DIR)
			for group in PH_MODELS.keys():
				if not _only.is_empty() and not (group in _only):
					continue
				for id in PH_MODELS[group]:
					_sources.append({"kind": "polyhaven", "id": id, "group": group})
			var ken := _kenney if not _kenney.is_empty() else KENNEY.keys()
			for slug in ken:
				if not KENNEY.has(slug):
					continue
				_sources.append({"kind": "kenney", "id": slug, "group": KENNEY[slug]})
			print("   待处理 ", _sources.size(), " 个模型")
			_phase = "resolve"
		"resolve":
			_resolve_next()
		"download":
			_download_next()
	return false

# ------------------------------------------------------------------ 逐个解析出文件清单

func _resolve_next() -> void:
	if _si >= _sources.size():
		print("-> 共 ", _queue.size(), " 个文件待下载")
		_phase = "download"
		_qi = 0
		return
	var s: Dictionary = _sources[_si]
	if s["kind"] == "polyhaven":
		_start(PH_FILES + str(s["id"]), "ph_api", s)
	else:
		# Kenney：抓资产页里的 zip 直链
		_start("https://kenney.nl/assets/" + str(s["id"]), "kn_page", s)

func _next_source() -> void:
	_si += 1

# ------------------------------------------------------------------ 下载

func _download_next() -> void:
	if _qi >= _queue.size():
		_finish()
		return
	var f: Dictionary = _queue[_qi]
	_start(str(f["url"]), "file", f)

func _start(url: String, kind: String, meta: Dictionary) -> void:
	var h := HTTPRequest.new()
	h.timeout = 180.0
	root.add_child(h)
	if not h.request_completed.is_connected(_on_done):
		h.request_completed.connect(_on_done)
	if h.request(url) != OK:
		h.queue_free()
		print("   发起失败: ", url)
		_next_source()
		return
	_http = h
	_meta = meta
	if kind == "file":
		_meta = meta.duplicate()
		_meta["kind"] = "file"
	else:
		_meta = {"kind": kind, "src": meta}

func _on_done(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	var kind := str(_meta.get("kind", ""))
	var meta: Dictionary = _meta.get("src", {}) if _meta.has("src") else _meta
	if _http:
		_http.queue_free()
	_http = null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		print("   HTTP/结果失败: ", code, " / ", result, "  (", kind, ")")
		if kind == "file":
			_fail_one(str(meta.get("rel", "?")))
			_qi += 1
		else:
			_next_source()
		return
	match kind:
		"ph_api":
			_build_ph_queue(meta, body.get_string_from_utf8())
		"kn_page":
			_build_kn_queue(meta, body.get_string_from_utf8())
		"file":
			_write_file(meta, body)

# ------------------------------------------------------------------ Poly Haven 文件清单

func _build_ph_queue(meta: Dictionary, text: String) -> void:
	var j = JSON.parse_string(text)
	if typeof(j) != TYPE_DICTIONARY:
		_fail.append(str(meta["id"]))
		_next_source()
		return
	var gltf = j.get("gltf", {})
	if typeof(gltf) != TYPE_DICTIONARY:
		print("   ", meta["id"], " 没有 gltf 版本，跳过")
		_fail.append(str(meta["id"]))
		_next_source()
		return
	# 取指定分辨率，没有就回退
	var size_key := _size
	if not gltf.has(size_key):
		for k in ["1k", "2k", "4k", "8k"]:
			if gltf.has(k):
				size_key = k
				break
	if not gltf.has(size_key):
		_fail.append(str(meta["id"]))
		_next_source()
		return
	# 注意：API 多包了一层——gltf["1k"] 里的内容形如
	#   { "gltf": { "url": ...主文件, "include": { "textures/x.jpg": {url...}, "y.bin": {...} } } }
	var entry = gltf[size_key]
	if typeof(entry) == TYPE_DICTIONARY and entry.has("gltf"):
		entry = entry["gltf"]
	if typeof(entry) != TYPE_DICTIONARY:
		_fail.append(str(meta["id"]))
		_next_source()
		return
	var base := OUT_DIR + "/" + str(meta["group"]) + "/" + str(meta["id"])
	DirAccess.make_dir_recursive_absolute(base)
	# 主文件
	var main_url := str(entry.get("url", ""))
	var main_name := main_url.get_file()
	if main_url != "":
		_queue.append({"url": main_url, "rel": str(meta["group"]) + "/" + str(meta["id"]) + "/" + main_name,
			"base": base})
	# 依赖（贴图 + bin），相对路径要原样保留，否则 gltf 找不到它们
	var inc = entry.get("include", {})
	var inc_n := 0
	if typeof(inc) == TYPE_DICTIONARY:
		for rel in inc.keys():
			var d = inc[rel]
			if typeof(d) != TYPE_DICTIONARY or not d.has("url"):
				continue
			var r := str(rel).replace("\\", "/")
			_queue.append({"url": str(d["url"]),
				"rel": str(meta["group"]) + "/" + str(meta["id"]) + "/" + r, "base": base})
			inc_n += 1
	print("   ", meta["id"], " -> ", 1 + inc_n, " 个文件")
	_next_source()

# ------------------------------------------------------------------ Kenney 页面抓链接

func _build_kn_queue(meta: Dictionary, html: String) -> void:
	# 页面里有个 "Continue without donating..." 链接指向 zip
	var re := RegEx.new()
	re.compile("href=\"(https://kenney\\.nl/media/pages/assets/[^\"]+\\.zip)\"")
	var m := re.search(html)
	if m == null:
		print("   ", meta["id"], " 没找到 zip 链接")
		_fail.append(str(meta["id"]))
		_next_source()
		return
	var url := m.get_string(1)
	print("   ", meta["id"], " -> ", url.get_file())
	_queue.append({"url": url, "rel": str(meta["group"]) + "/" + "kenney_" + str(meta["id"]) + ".zip",
		"base": OUT_DIR + "/" + str(meta["group"]), "zip": true, "id": meta["id"], "group": meta["group"]})
	_next_source()

# ------------------------------------------------------------------ 落盘

func _write_file(meta: Dictionary, body: PackedByteArray) -> void:
	var rel := str(meta.get("rel", ""))
	var path := OUT_DIR + "/" + rel
	var dir := path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	if meta.get("zip", false):
		var zr := ZIPReader.new()
		if zr.open_buffer(body) != OK:
			_fail.append(str(meta.get("id", rel)))
			_qi += 1
			return
		var extract_root := OUT_DIR + "/" + str(meta["group"]) + "/kenney_" + str(meta["id"])
		var n := 0
		for name in zr.get_files():
			# 只要模型和贴图，跳过文档
			var low := name.to_lower()
			if not (low.ends_with(".glb") or low.ends_with(".gltf") or low.ends_with(".obj")
					or low.ends_with(".fbx") or low.ends_with(".png") or low.ends_with(".jpg")
					or low.ends_with(".bin") or low.ends_with(".mtl")):
				continue
			var target := extract_root + "/" + name
			DirAccess.make_dir_recursive_absolute(target.get_base_dir())
			var f := FileAccess.open(target, FileAccess.WRITE)
			if f:
				f.store_buffer(zr.read_file(name))
				f.close()
				n += 1
		zr.close()
		print("   解压 ", n, " 个文件 -> ", extract_root)
		_ok.append(str(meta.get("id", rel)))
		_qi += 1
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_fail_one(rel)
	else:
		f.store_buffer(body)
		f.close()
		_ok.append(rel)
		print("   ", rel, "  ", body.size() / 1024, " KB")
	_qi += 1

func _fail_one(rel: String) -> void:
	print("   写入失败: ", rel)
	_fail.append(rel)

func _finish() -> void:
	print("")
	print("== 完成：成功 ", _ok.size(), " 项，失败 ", _fail.size(), " 项 ==")
	if not _fail.is_empty():
		print("失败: ", _fail)
	print("目录: ", ProjectSettings.globalize_path(OUT_DIR))
	print("下一步：重启编辑器导入，然后跑 tools/scan_models.gd 量尺寸。")
	print("许可：Poly Haven 与 Kenney 均为 CC0 1.0，可商用、免署名、允许再分发。")
	_phase = "done"
	quit(0)
