extends Node
## 虚拟文件系统 (VFS)：内存字典树 + 随存档持久化。
## 提供统一抽象接口：fs_list / fs_read / fs_write / fs_delete / mkdir。
## 路径统一以 / 开头，不带结尾斜杠。

var root: Dictionary = {
	"type": "dir",
	"children": {}
}

## 每台设备的磁盘容量（字节）。同一份虚拟磁盘挂在不同机器上，容量按机型算。
const DEVICE_QUOTA := {
	"phone": 8 * 1024 * 1024,
	"tablet": 16 * 1024 * 1024,
	"laptop": 32 * 1024 * 1024,
	"desktop": 64 * 1024 * 1024,
	"obj93": 4 * 1024 * 1024,
}
const DEFAULT_QUOTA := 64 * 1024 * 1024

var quota_bytes := DEFAULT_QUOTA
var active_device := "desktop"

func _ready() -> void:
	if root.get("children", {}).is_empty():
		reset_to_initial()

## 切换到某台设备：容量按机型重算。已经写进去的文件不跟着变。
func set_device(dev: String) -> void:
	active_device = dev
	quota_bytes = int(DEVICE_QUOTA.get(dev, DEFAULT_QUOTA))

## 文本按 UTF-8 实际字节算。中文一个字三字节，用字符数当容量会少算。
func _text_bytes(s: String) -> int:
	return s.to_utf8_buffer().size()

func _node_bytes(node: Dictionary) -> int:
	if node.get("type") == "file":
		return _text_bytes(str(node.get("content", "")))
	var total := 0
	var children: Dictionary = node.get("children", {})
	for k in children.keys():
		total += _node_bytes(children[k])
	return total

## 已用空间（字节）
func used_bytes() -> int:
	return _node_bytes(root)

## 剩余空间（字节），不会小于 0
func free_bytes() -> int:
	return maxi(0, quota_bytes - used_bytes())

## 再写 incoming 字节会不会撑爆。覆盖同名文件时只看增量。
func has_space_for(incoming: int, path := "") -> bool:
	var old_size := 0
	if path != "":
		var old_node := _get_node(normalize_path(path))
		if not old_node.is_empty() and old_node.get("type") == "file":
			old_size = _text_bytes(str(old_node.get("content", "")))
	var delta := incoming - old_size
	if delta <= 0:
		return true
	return used_bytes() + delta <= quota_bytes

## 路径规格化：去除多余斜杠、首部补 /、尾部去 /、解析相对路径
func normalize_path(path: String) -> String:
	path = path.strip_edges().replace("\\", "/")
	if not path.begins_with("/"):
		path = "/" + path
	var raw_parts := path.split("/", false)
	var parts: Array[String] = []
	for p in raw_parts:
		if p == "" or p == ".":
			continue
		elif p == "..":
			if parts.size() > 0:
				parts.pop_back()
		else:
			parts.append(p)
	if parts.is_empty():
		return "/"
	return "/" + "/".join(parts)

func _get_node(norm_path: String) -> Dictionary:
	if norm_path == "/":
		return root
	var parts := norm_path.substr(1).split("/")
	var curr: Dictionary = root
	for part in parts:
		if curr.get("type") != "dir":
			return {}
		var children: Dictionary = curr.get("children", {})
		if not children.has(part):
			return {}
		curr = children[part]
	return curr

func _split_parent(norm_path: String) -> Array:
	if norm_path == "/":
		return ["/", ""]
	var idx := norm_path.rfind("/")
	if idx == 0:
		return ["/", norm_path.substr(1)]
	return [norm_path.substr(0, idx), norm_path.substr(idx + 1)]

## 列目录：返回 Array[Dictionary]，每项含 name(String)、dir(bool)、size(int)
func fs_list(path: String) -> Array[Dictionary]:
	var norm := normalize_path(path)
	var node := _get_node(norm)
	var out: Array[Dictionary] = []
	if node.is_empty() or node.get("type") != "dir":
		return out
	var children: Dictionary = node.get("children", {})
	for k in children.keys():
		var child: Dictionary = children[k]
		var is_directory: bool = child.get("type") == "dir"
		var sz: int = 0
		if not is_directory:
			sz = _text_bytes(str(child.get("content", "")))
		out.append({
			"name": str(k),
			"dir": is_directory,
			"size": sz
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["dir"] != b["dir"]:
			return a["dir"]
		return a["name"].naturalnocasecmp_to(b["name"]) < 0
	)
	return out

## 读文件：返回字符串，不存在或为目录返回空字符串
func fs_read(path: String) -> String:
	var norm := normalize_path(path)
	var node := _get_node(norm)
	if node.is_empty() or node.get("type") != "file":
		return ""
	return str(node.get("content", ""))

## 写文件：写入字符串数据，父目录自动创建；成功返回 true，失败返回 false。
## 磁盘写满时拒绝写入，已有文件不会被截断。
func fs_write(path: String, data: String) -> bool:
	var norm := normalize_path(path)
	if norm == "/":
		return false
	if not has_space_for(_text_bytes(data), norm):
		return false
	var sp := _split_parent(norm)
	var parent_path: String = sp[0]
	var fname: String = sp[1]
	if fname == "":
		return false
	if not mkdir(parent_path):
		return false
	var parent_node := _get_node(parent_path)
	if parent_node.is_empty() or parent_node.get("type") != "dir":
		return false
	var children: Dictionary = parent_node.get("children", {})
	if children.has(fname) and children[fname].get("type") == "dir":
		return false
	children[fname] = {
		"type": "file",
		"content": data
	}
	return true

## 删除文件或空/非空目录：成功返回 true，不存在或删除根目录返回 false
func fs_delete(path: String) -> bool:
	var norm := normalize_path(path)
	if norm == "/":
		return false
	var sp := _split_parent(norm)
	var parent_path: String = sp[0]
	var fname: String = sp[1]
	var parent_node := _get_node(parent_path)
	if parent_node.is_empty() or parent_node.get("type") != "dir":
		return false
	var children: Dictionary = parent_node.get("children", {})
	if not children.has(fname):
		return false
	children.erase(fname)
	return true

## 创建目录：递归创建路径中的各级目录
func mkdir(path: String) -> bool:
	var norm := normalize_path(path)
	if norm == "/":
		return true
	var parts := norm.substr(1).split("/")
	var curr: Dictionary = root
	for part in parts:
		if curr.get("type") != "dir":
			return false
		var children: Dictionary = curr.get("children", {})
		if not children.has(part):
			children[part] = {
				"type": "dir",
				"children": {}
			}
		else:
			var node: Dictionary = children[part]
			if node.get("type") != "dir":
				return false
		curr = children[part]
	return true

## 判断路径是否存在
func fs_exists(path: String) -> bool:
	var norm := normalize_path(path)
	var node := _get_node(norm)
	return not node.is_empty()

## 重置为初始磁盘内容
func reset_to_initial() -> void:
	root = {
		"type": "dir",
		"children": {}
	}
	mkdir("/home/notes")
	mkdir("/wiki")
	mkdir("/logs")

	var zh := Settings.language == "zh"
	fs_write("/home/readme.txt", "本机由 M.E.G.（主要探险者集团）配发。\n双击打开文件，进入各层前请在有网区域将重要资料下载至 /wiki/ 目录以备离线查阅。\n离开时请随身带好设备与杏仁水。" if zh else
		"Issued by the M.E.G. (Major Explorer Group).\nDouble-click a file to open it. Before entering new levels, download important material from /wiki/ while in a wired zone for offline reading.\nCarry the device and your Almond Water at all times.")
	fs_write("/home/meg_handbook.txt", "【M.E.G. 流浪者生存手册 - 简明版】\n1. 听到声响别慌，先关手电趴下。大部分实体眼神不好，你乱跑它反而追得来劲。\n2. 杏仁水是命根子。不仅解渴，脑子发昏、看东西重影时赶紧喝两口，能稳住理智。\n3. 墙面明灭闪烁、看着像贴图重叠的地方是切出点。别犹豫，直接撞过去。\n4. 遇到无面灵别主动动手，它们大部分不咬人；遇到身上穿人皮、咧大嘴笑的，掉头就跑。\n5. 记得在 Level 1 或 Level 11 这种有网的地方下载 Wiki 资料库，掉进 Level 0 或 Level 8 这种地方就全靠离线缓存了。\n—— M.E.G. 救援与勘探部" if zh else
		"【M.E.G. Wanderer's Survival Handbook - Brief Edition】\n1. Hear something? Don't panic: kill your flashlight and get down. Most entities see poorly, and running only excites them.\n2. Almond Water is your lifeline. It quenches thirst, and two quick swigs steady the mind when things start doubling.\n3. Walls that flicker like overlapping textures are no-clipping spots. Don't hesitate — walk straight through.\n4. Don't attack Facelings; most won't hurt you. If it wears human skin and grins wide, run.\n5. Download the Wiki database in wired levels like Level 1 or Level 11 — fall into Level 0 or Level 8 and offline cache is all you'll have.\n— M.E.G. Rescue & Expedition Division")
	fs_write("/logs/boot.log", "[开机记录]\n系统初始化完成。\n虚拟文件系统挂载于根目录 (/)。\n磁盘状态：正常。" if zh else
		"[Boot log]\nSystem initialized.\nVirtual filesystem mounted at root (/).\nDisk status: OK.")

## 存档序列化
func to_dict() -> Dictionary:
	return root.duplicate(true)

## 读档反序列化（老存档兜底）
func from_dict(data: Dictionary) -> void:
	if data.is_empty() or data.get("type") != "dir" or not data.has("children"):
		reset_to_initial()
		return
	root = data.duplicate(true)

## 网络接口代理（转调 NetState）
func net_available() -> bool:
	var ns = get_node_or_null("/root/NetState")
	if ns and ns.has_method("net_available"):
		return ns.net_available()
	return false

func net_latency() -> float:
	var ns = get_node_or_null("/root/NetState")
	if ns and ns.has_method("net_latency"):
		return ns.net_latency()
	return 0.0

func fetch_wiki(page: String, progress: Callable = Callable()) -> String:
	var ns = get_node_or_null("/root/NetState")
	if ns and ns.has_method("fetch_wiki"):
		return await ns.fetch_wiki(page, progress)
	return ""

