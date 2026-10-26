extends Node
## 电脑功能门面，autoload 名 ComputerAPI。
##
## 界面只跟这一个对象打交道，不再直接摸 VFS / NetState / WikiDB。
## 七个正式接口：fs_list / fs_read / fs_write / fs_delete / run_command /
## net_available / fetch_wiki。
##
## backend 为空时走内置实现（VFS + NetState）。res://mods/ 下有声明
## implements: computer 的模组时，backend 指向模组脚本的实例，七个接口
## 全部转给它。后端缺方法、或整个后端没挂上时，接口返回空数组 / 空串 /
## false，不会抛错。
##
## 契约之外还有几件界面要用的小工具：磁盘占用、网络延迟、资料库只读转发。
## 它们没有进七个接口，因为换后端时这些数还是要从游戏自己的数据里取。

## 终端命令要清屏 / 关机时发这两个信号。命令本身仍然只返回字符串，
## 界面自己决定清哪块文本、关哪个窗口。
signal command_clear
signal command_exit

const MODS_DIR := "res://mods"
const BUILTIN := "builtin"

## 当前后端。null 表示内置实现。
var backend: Node = null
## 日志和设置页里显示的名字。
var backend_name := BUILTIN
## 模组目录，出问题时方便定位。
var backend_source := ""

func _ready() -> void:
	_load_mods()

# ---------------- 七个接口 ----------------

## 列目录：Array[Dictionary]，每项 {name, dir, size}。
func fs_list(path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw = _call_backend("fs_list", [path])
	if raw is Array:
		for it in raw:
			if it is Dictionary:
				out.append(it)
		return out
	var v := _vfs()
	if v == null:
		return out
	raw = v.fs_list(path)
	if raw is Array:
		for it in raw:
			if it is Dictionary:
				out.append(it)
	return out

## 读文件。文件不存在或路径是目录时返回空串。
func fs_read(path: String) -> String:
	var raw = _call_backend("fs_read", [path])
	if raw != null:
		return str(raw)
	var v := _vfs()
	if v == null:
		return ""
	return str(v.fs_read(path))

## 写文件。返回是否写成功。
func fs_write(path: String, data: String) -> bool:
	var raw = _call_backend("fs_write", [path, data])
	if raw != null:
		return bool(raw)
	var v := _vfs()
	if v == null:
		return false
	return bool(v.fs_write(path, data))

## 删文件或目录。返回是否删成功。
func fs_delete(path: String) -> bool:
	var raw = _call_backend("fs_delete", [path])
	if raw != null:
		return bool(raw)
	var v := _vfs()
	if v == null:
		return false
	return bool(v.fs_delete(path))

## 建目录，中间层一起建。七个接口之外，文件管理器的新建文件夹要用。
func fs_mkdir(path: String) -> bool:
	var raw = _call_backend("fs_mkdir", [path])
	if raw != null:
		return bool(raw)
	var v := _vfs()
	if v == null:
		return false
	return bool(v.mkdir(path))

## 这台机器现在有没有网。
func net_available() -> bool:
	var raw = _call_backend("net_available", [])
	if raw != null:
		return bool(raw)
	var ns := _net_state()
	if ns != null and ns.has_method("net_available"):
		return bool(ns.net_available())
	var v := _vfs()
	if v != null and v.has_method("net_available"):
		return bool(v.net_available())
	return false

## 取一个 Wiki 页面。在线时按层级带宽等一会儿，离线返回空串。
## progress 是可选的进度回调，参数 0.0~1.0。
func fetch_wiki(page: String, progress: Callable = Callable()) -> String:
	if backend != null and backend.has_method("fetch_wiki"):
		return await backend.fetch_wiki(page, progress)
	var ns := _net_state()
	if ns != null and ns.has_method("fetch_wiki"):
		return await ns.fetch_wiki(page, progress)
	return ""

## 执行一条终端命令，返回要显示的文本。
## cls / exit 没有可显示的东西，返回空串，同时发信号让界面去清屏 / 关机。
func run_command(cmd: String) -> String:
	if backend != null and backend.has_method("run_command"):
		return str(backend.run_command(cmd))
	var parts := cmd.strip_edges().split(" ", false)
	if parts.is_empty():
		return ""
	var c := str(parts[0]).to_lower()
	match c:
		"help":
			return L.t("ui_pc_cli_help")
		"pages", "dir":
			return " ".join(_wiki().all_ids())
		"levels", "entities", "objects", "groups":
			return ", ".join(_wiki().pages_in(c.trim_suffix("s")))
		"read":
			if parts.size() < 2:
				return "?"
			return _page_text(str(parts[1]))
		"open":
			if parts.size() < 2:
				return "?"
			OS.shell_open(_wiki().url_of(str(parts[1])))
			return "…"
		"cat", "type":
			if parts.size() < 2:
				return "?"
			return fs_read(str(parts[1]))
		"ver":
			return "FreeDOS 1.3 / B-NET terminal client 2.1"
		"cls":
			command_clear.emit()
			return ""
		"exit":
			command_exit.emit()
			return ""
		"sudo", "su":
			return "nice try =)"
		_:
			return L.t("ui_pc_bad_cmd") + c

# ---------------- 契约外的辅助 ----------------

## 切换设备容量（手机 / 平板 / 笔记本 / 台式机 / Object 93）。
func set_device(dev: String) -> void:
	if backend != null and backend.has_method("set_device"):
		backend.set_device(dev)
		return
	var v := _vfs()
	if v != null:
		v.set_device(dev)

## 磁盘占用：{used, quota, free}，单位字节。没有 VFS 时全是 0。
func disk_info() -> Dictionary:
	if backend != null and backend.has_method("disk_info"):
		var raw = backend.disk_info()
		if raw is Dictionary:
			return raw
	var v := _vfs()
	if v == null:
		return {"used": 0, "quota": 0, "free": 0}
	return {
		"used": int(v.used_bytes()),
		"quota": int(v.quota_bytes),
		"free": int(v.free_bytes()),
	}

## 再写 incoming 字节会不会撑爆。覆盖同名文件时只看增量。
func has_space_for(incoming: int, path := "") -> bool:
	if backend != null and backend.has_method("has_space_for"):
		return bool(backend.has_space_for(incoming, path))
	var v := _vfs()
	if v == null:
		return false
	return bool(v.has_space_for(incoming, path))

## 当前层级延迟（毫秒）。没有网络模块时返回 0。
func net_latency_ms() -> int:
	if backend != null and backend.has_method("net_latency_ms"):
		return int(backend.net_latency_ms())
	var ns := _net_state()
	if ns != null and ns.has_method("net_latency_ms"):
		return int(ns.net_latency_ms())
	return 0

## 一页 Wiki 存成纯文本后有多大、下载要多久。
func wiki_payload(page: String) -> String:
	if backend != null and backend.has_method("wiki_payload"):
		return str(backend.wiki_payload(page))
	var ns := _net_state()
	if ns != null and ns.has_method("wiki_payload"):
		return str(ns.wiki_payload(page))
	return ""

func transfer_seconds(size_bytes: int) -> float:
	if backend != null and backend.has_method("transfer_seconds"):
		return float(backend.transfer_seconds(size_bytes))
	var ns := _net_state()
	if ns != null and ns.has_method("transfer_seconds"):
		return float(ns.transfer_seconds(size_bytes))
	return 0.0

# 资料库只读转发。内容永远是游戏自带的，不随后端变。
func page_ids() -> Array:
	return _wiki().all_ids()

func pages_in(cat: String) -> Array:
	return _wiki().pages_in(cat)

func title_of(id: String) -> String:
	return _wiki().title_of(id)

func body_of(id: String) -> Array:
	return _wiki().body_of(id)

func url_of(id: String) -> String:
	return _wiki().url_of(id)

func search(q: String) -> Array:
	return _wiki().search(q)

func difficulty_of(id: String) -> String:
	return _wiki().difficulty_of(id)

func exits_of(id: String) -> Array:
	return _wiki().exits_of(id)

func entrances_of(id: String) -> Array:
	return _wiki().entrances_of(id)

# ---------------- 内部 ----------------

## 转给后端。后端没这个方法时返回 null，调用方回落内置实现。
func _call_backend(method: String, args: Array):
	if backend == null or not backend.has_method(method):
		return null
	return backend.callv(method, args)

func _vfs() -> Node:
	return get_node_or_null("/root/VFS")

func _net_state() -> Node:
	return get_node_or_null("/root/NetState")

func _wiki() -> Node:
	return get_node_or_null("/root/WikiDB")

## 一页的纯文本：标题 + 段落 + 原页链接。页面不存在给 404。
func _page_text(id: String) -> String:
	var w := _wiki()
	if w == null:
		return "404: " + id
	if w.get_page(id).is_empty():
		return "404: " + id
	return w.title_of(id) + "\n" + "\n".join(w.body_of(id))

# ---------------- 模组 ----------------

## 扫 res://mods/ 的每个子目录，读 mod.json，校验 implements 是 computer
## 就 load 脚本、new 出实例挂成后端。只认第一个能用的，其余跳过并打日志。
func _load_mods() -> void:
	var dir := DirAccess.open(MODS_DIR)
	if dir == null:
		print("[ComputerAPI] 没有 mods 目录，用内置实现")
		return
	var loaded := false
	for sub in dir.get_directories():
		if loaded:
			print("[ComputerAPI] mod「%s」跳过：已经有一个后端在用" % sub)
			continue
		var base := MODS_DIR + "/" + sub
		var man := _read_manifest(base + "/mod.json")
		if man.is_empty():
			print("[ComputerAPI] mod「%s」跳过：mod.json 缺失或解析失败" % sub)
			continue
		# enabled 缺省为 true；示例模组这类不打算默认启用的写 false
		if man.has("enabled") and not bool(man.get("enabled")):
			print("[ComputerAPI] mod「%s」跳过：mod.json 里 enabled 是 false" % sub)
			continue
		var impl := str(man.get("implements", ""))
		if impl != "computer":
			print("[ComputerAPI] mod「%s」跳过：implements 是「%s」，不是 computer" % [sub, impl])
			continue
		var script_rel := str(man.get("script", ""))
		if script_rel == "":
			print("[ComputerAPI] mod「%s」跳过：mod.json 没写 script" % sub)
			continue
		var script_path := base + "/" + script_rel
		if not ResourceLoader.exists(script_path):
			print("[ComputerAPI] mod「%s」跳过：找不到脚本 %s" % [sub, script_path])
			continue
		var scr = load(script_path)
		if scr == null or not (scr is GDScript):
			print("[ComputerAPI] mod「%s」跳过：%s 不是 GDScript" % [sub, script_path])
			continue
		var inst = scr.new()
		if not (inst is Node):
			print("[ComputerAPI] mod「%s」跳过：脚本 new 出来不是 Node" % sub)
			continue
		add_child(inst)
		backend = inst
		backend_name = str(man.get("name", sub))
		backend_source = base
		loaded = true
		print("[ComputerAPI] backend 已换成 mod「%s」(%s)" % [backend_name, base])
	if not loaded:
		print("[ComputerAPI] mods 目录里没有可用模组，用内置实现")

func _read_manifest(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed
	return {}
