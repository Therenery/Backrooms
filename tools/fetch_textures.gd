extends SceneTree
## 从 CC0 素材站下载写实 PBR 贴图，整理进 assets/textures/<surface>/。
##
## 支持的来源（全部 CC0 1.0：可商用、免署名、允许把原始文件放进游戏）：
##   ambientCG  https://docs.ambientcg.com/license/
##   Poly Haven https://polyhaven.com/license
##
## 用法（在 game-godot 目录）：
##   & $GODOT --headless --path . --script res://tools/fetch_textures.gd
##   & $GODOT --headless --path . --script res://tools/fetch_textures.gd -- --size 4K
##   & $GODOT --headless --path . --script res://tools/fetch_textures.gd -- --only wallpaper,ceiling
##   & $GODOT --headless --path . --script res://tools/fetch_textures.gd -- --source polyhaven
##
## 下完重启编辑器（Project > Reload Current Project）让它导入；
## Geom 会自动优先使用真实贴图，没有的继续用程序化生成。
##
## 实现说明：这里刻意**不用 await**，改成逐帧状态机。
## 原因：SceneTree 脚本在 _initialize() 阶段自己还没进场景树，发请求会报
## ERR_UNCONFIGURED；而在 _process() 里 await 又会因为提前 return 而中断。
## 状态机每帧推进一步，最稳。

const AMBIENT_API := "https://ambientCG.com/api/v2/downloads_csv"
const PH_API := "https://api.polyhaven.com/files/"
const OUT_DIR := "res://assets/textures"

## 游戏里的表面 -> 候选素材（自上而下取第一个拿得到的）
## 选材原则：**室内办公楼/机构**题材优先，别用室外石材那类（会一眼出戏）。
## 都核对过有 Diffuse / nor_gl / Rough 三张图。
const CATALOG := {
	"wallpaper": {
		# 破旧壁纸：掉皮、变色、刮痕——后室的标志
		"ambientcg": ["Wallpaper001A", "Wallpaper002A"],
		"polyhaven": ["decrepit_wallpaper", "beige_wall_002"],
	},
	"carpet": {
		# 办公室短绒地毯
		"ambientcg": ["Carpet004", "Carpet001"],
		"polyhaven": ["dirty_carpet"],
	},
	"ceiling": {
		# 室内吊顶（矿棉板纹理用程序化那套其实更准，这里给个室内的兜底）
		"ambientcg": ["OfficeCeiling001", "OfficeCeiling005"],
		"polyhaven": ["ceiling_interior"],
	},
	"tile": {
		# 湿滑/发霉的白瓷砖：厕所层、泳池层用
		"ambientcg": ["Tiles074", "Tiles134C"],
		"polyhaven": ["long_white_tiles", "interior_tiles"],
	},
	"concrete": {
		# 磨损的室内混凝土地面：办公层、仓库层
		"ambientcg": ["Concrete034", "Concrete001"],
		"polyhaven": ["worn_concrete_floor", "garage_floor"],
	},
	"asphalt": {
		"ambientcg": ["Asphalt033", "Road007"],
		"polyhaven": ["worn_asphalt"],
	},
	"wood": {
		# 深色旧木板：酒店层护墙板、木地板
		"ambientcg": ["WoodSiding008", "Planks021"],
		"polyhaven": ["dark_wooden_planks", "wooden_panels"],
	},
	"brick": {
		"ambientcg": ["PaintedBricks001", "Bricks059"],
		"polyhaven": ["painted_plaster_wall", "plastered_wall_04"],
	},
	# ---- 追加：用户本地下载的 Poly Haven 材质（见 素材/*.blend.zip）----
	# 这些原来只有 .blend 包（贴图是 4K 的 EXR/JPG），EXR 在 Godot 里**没法缩放**
	# （Image.scale() 不支持浮点格式），所以统一改用这个管线拉 PNG 版本。
	"plaster": {
		# 破损灰泥：掉皮、开裂——旅馆/办公室墙面
		"ambientcg": ["Plaster001", "Plaster003"],
		"polyhaven": ["damaged_plaster"],
	},
	"painted_concrete": {
		# 刷漆混凝土：机房、地下室、停车场
		"ambientcg": ["Concrete016", "Concrete018"],
		"polyhaven": ["painted_concrete"],
	},
	"brick_patch": {
		# 红砖补丁（灰泥掉光露出砖）：破败感
		"ambientcg": ["Bricks075A", "Bricks066"],
		"polyhaven": ["red_brick_plaster_patch_02"],
	},
	"concrete_floor": {
		# 混凝土地面：车库/电站/管道层
		"ambientcg": ["Concrete027", "Concrete028"],
		"polyhaven": ["concrete_floor_02"],
	},
	"sand": {
		# 砂石地面：洞穴层
		"ambientcg": ["Ground037", "Ground054"],
		"polyhaven": ["sand_rocks_small_01"],
	},
	"grass": {
		# 草地：室外层（郊区/麦田边缘）
		"ambientcg": ["Grass004", "Grass001"],
		"polyhaven": ["grass_medium_01"],
	},
}

var _size := "2K"
var _only: Array = []
var _source := "both"
var _surfaces: Array = []
var _si := 0
var _cand_i := 0
var _phase := "start"       # start -> resolve -> download -> done
var _jobs: Array = []
var _ji := 0
var _ok: Array = []
var _fail: Array = []
var _job: Dictionary = {}
var _slot_i := 0
var _got := 0

# 当前在飞的请求
var _http: HTTPRequest
var _http_kind := ""        # api | file
var _http_meta: Dictionary = {}

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in range(a.size()):
		if a[i] == "--size" and i + 1 < a.size():
			_size = a[i + 1].to_upper()
		elif a[i] == "--only" and i + 1 < a.size():
			_only = a[i + 1].split(",")
		elif a[i] == "--source" and i + 1 < a.size():
			_source = a[i + 1].to_lower()
	for k in CATALOG.keys():
		if _only.is_empty() or (k in _only):
			_surfaces.append(k)

func _process(_delta: float) -> bool:
	if _phase == "done":
		return true
	# 有请求在飞就等它
	if _http != null:
		return false
	match _phase:
		"start":
			print("== 下载 CC0 PBR 贴图  size=", _size, "  source=", _source, " ==")
			print("   表面: ", _surfaces)
			DirAccess.make_dir_recursive_absolute(OUT_DIR)
			_phase = "resolve"
		"resolve":
			_step_resolve()
		"download":
			_step_download()
	return false

# ------------------------------------------------------------------ 第一步：找出每个表面能下什么

func _start_request(url: String, kind: String, meta := {}) -> void:
	var h := HTTPRequest.new()
	h.timeout = 120.0
	root.add_child(h)
	if not h.request_completed.is_connected(_on_http_done):
		h.request_completed.connect(_on_http_done)
	if h.request(url) != OK:
		h.queue_free()
		print("   请求发起失败: ", url)
		return
	_http = h
	_http_kind = kind
	_http_meta = meta

## 每帧调用：没在飞就发下一个候选；候选试完就换下一个表面
func _step_resolve() -> void:
	if _si >= _surfaces.size():
		print("-> 共 ", _jobs.size(), " 个表面找到可下载素材")
		_phase = "download"
		_ji = 0
		return
	var surface: String = _surfaces[_si]
	var entry: Dictionary = CATALOG[surface]
	var cands: Array = []
	if _source in ["both", "polyhaven"]:
		for id in entry.get("polyhaven", []):
			cands.append({"src": "polyhaven", "id": id})
	if _source in ["both", "ambientcg"]:
		for id in entry.get("ambientcg", []):
			cands.append({"src": "ambientcg", "id": id})
	if _cand_i >= cands.size():
		print("  !! ", surface, " 没有可用候选")
		_fail.append(surface)
		_si += 1
		_cand_i = 0
		return
	var c: Dictionary = cands[_cand_i]
	_cand_i += 1
	if c["src"] == "polyhaven":
		_start_request(PH_API + str(c["id"]), "api", {"surface": surface, "src": "polyhaven", "id": c["id"]})
	else:
		_start_request(AMBIENT_API + "?q=" + str(c["id"]) + "&type=Material", "api",
			{"surface": surface, "src": "ambientcg", "id": c["id"]})

# ------------------------------------------------------------------ 第二步：逐个下载并入盘

func _step_download() -> void:
	if _ji >= _jobs.size():
		_finish()
		return
	if _slot_i == 0:
		_job = _jobs[_ji]
		_got = 0
		DirAccess.make_dir_recursive_absolute(OUT_DIR + "/" + str(_job["surface"]))
		print("-> ", _job["surface"], " <= ", _job["name"], " (", _job["src"], ")")
	if _job["src"] == "ambientcg":
		_start_request(str(_job["url"]), "zip", {})
		_slot_i = 99
		return
	# polyhaven：依次下 Diffuse / nor_gl / Rough
	var slots: Array = ["Diffuse", "nor_gl", "Rough"]
	if _slot_i >= slots.size():
		_finish_surface()
		return
	var slot: String = slots[_slot_i]
	_start_request(str(_job["urls"][slot]), "img", {"slot": slot})
	_slot_i += 1

func _finish_surface() -> void:
	if _got >= 2:
		_ok.append(_job["surface"])
		print("   写入 ", _got, " 张")
	else:
		print("   只拿到 ", _got, " 张，跳过")
		_fail.append(_job["surface"])
	_ji += 1
	_slot_i = 0
	_job = {}

func _finish() -> void:
	print("")
	print("== 完成：成功 ", _ok.size(), " / ", _surfaces.size(), " ==")
	print("成功: ", _ok)
	if not _fail.is_empty():
		print("失败/跳过: ", _fail)
	print("目录: ", ProjectSettings.globalize_path(OUT_DIR))
	print("把它在编辑器里重新导入即可生效。许可：ambientCG / Poly Haven 均为 CC0 1.0。")
	_phase = "done"
	quit(0)

# ------------------------------------------------------------------ 请求返回处理

## request_completed 回调：每次请求结束都会走到这里
func _on_http_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var kind := _http_kind
	var meta := _http_meta.duplicate()
	if _http:
		_http.queue_free()
	_http = null
	_http_kind = ""
	_http_meta = {}
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty():
		print("   HTTP ", code, " / result ", result, " 失败")
		if kind == "img":
			# 这一张失败就跳过，继续下一张
			_step_download()
		elif kind == "api":
			pass        # 交给状态机试下一个候选
		return
	match kind:
		"api":
			_handle_api(meta, body.get_string_from_utf8())
		"zip":
			_handle_zip(meta, body)
		"img":
			_handle_img(meta, body)

func _handle_api(meta: Dictionary, text: String) -> void:
	if meta["src"] == "polyhaven":
		var json = JSON.parse_string(text)
		if typeof(json) != TYPE_DICTIONARY:
			return
		var pick := {}
		for slot in ["Diffuse", "nor_gl", "Rough"]:
			var u := _ph_pick(json.get(slot, {}), _size.to_lower())
			if u == "":
				return
			pick[slot] = u
		_jobs.append({"surface": meta["surface"], "name": meta["id"], "src": "polyhaven", "urls": pick})
		_si += 1
		_cand_i = 0
		return
	# ambientCG 的 CSV
	var url := ""
	for line in text.split("\n"):
		var parts := line.split(",")
		if parts.size() < 5:
			continue
		if parts[0].strip_edges() != str(meta["id"]):
			continue
		if parts[1].strip_edges() != _size + "-JPG":
			continue
		var link := parts[4].strip_edges().trim_prefix("\"").trim_suffix("\"")
		if link.begins_with("http"):
			url = link
			break
	if url == "":
		return      # 换下一个候选
	_jobs.append({"surface": meta["surface"], "name": meta["id"], "src": "ambientcg", "url": url})
	_si += 1
	_cand_i = 0

func _ph_pick(slot, size_key: String) -> String:
	if typeof(slot) != TYPE_DICTIONARY:
		return ""
	var sizes: Dictionary = slot
	var key := size_key
	if not sizes.has(key):
		for k in ["2k", "1k", "4k", "8k"]:
			if sizes.has(k):
				key = k
				break
	if not sizes.has(key):
		return ""
	var fmts: Dictionary = sizes[key]
	for f in ["jpg", "png"]:
		if fmts.has(f):
			var d = fmts[f]
			if typeof(d) == TYPE_DICTIONARY and d.has("url"):
				return str(d["url"])
	return ""

func _handle_zip(_meta: Dictionary, body: PackedByteArray) -> void:
	var zr := ZIPReader.new()
	if zr.open_buffer(body) != OK:
		print("   解压失败")
		_fail.append(_job["surface"])
		_ji += 1
		_job = {}
		_slot_i = 0
		return
	var want := {"_Color": "albedo", "_NormalGL": "normal", "_Roughness": "roughness"}
	var dir := OUT_DIR + "/" + str(_job["surface"])
	for name in zr.get_files():
		var base := name.get_file()
		for key in want.keys():
			if not base.contains(key):
				continue
			if not (base.ends_with(".jpg") or base.ends_with(".png")):
				continue
			var img := _decode(base, zr.read_file(name))
			if img != null and img.save_png(dir + "/" + str(want[key]) + ".png") == OK:
				_got += 1
	zr.close()
	_finish_surface()

func _handle_img(meta: Dictionary, body: PackedByteArray) -> void:
	var name := str(_job["urls"][meta["slot"]])
	var img := _decode(name, body)
	if img != null:
		var slot_name := {"Diffuse": "albedo", "nor_gl": "normal", "Rough": "roughness"}
		var dir := OUT_DIR + "/" + str(_job["surface"])
		if img.save_png(dir + "/" + str(slot_name[meta["slot"]]) + ".png") == OK:
			_got += 1
	# 继续下一张（_slot_i 已经在 _step_download 里前进过了）
	_step_download()

func _decode(name: String, bytes: PackedByteArray) -> Image:
	var img := Image.new()
	var e := OK
	if name.to_lower().ends_with(".png"):
		e = img.load_png_from_buffer(bytes)
	else:
		e = img.load_jpg_from_buffer(bytes)
	return img if e == OK else null
