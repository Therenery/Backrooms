extends Node
## 示例后端：七个接口全部原样转给内置的 VFS / NetState。
## 它只证明「后端可以被换掉」，不改变任何行为。
## 想写真后端，照这个文件的方法名和参数改就行。

func fs_list(path: String) -> Array:
	var v := get_node_or_null("/root/VFS")
	if v == null:
		return []
	return v.fs_list(path)

func fs_read(path: String) -> String:
	var v := get_node_or_null("/root/VFS")
	if v == null:
		return ""
	return v.fs_read(path)

func fs_write(path: String, data: String) -> bool:
	var v := get_node_or_null("/root/VFS")
	if v == null:
		return false
	return v.fs_write(path, data)

func fs_delete(path: String) -> bool:
	var v := get_node_or_null("/root/VFS")
	if v == null:
		return false
	return v.fs_delete(path)

## 命令没在这里实现，ComputerAPI 会自动回落内置的命令表。
## 换真后端时再补 run_command，写法和上面几个一样。

func net_available() -> bool:
	var ns := get_node_or_null("/root/NetState")
	if ns == null:
		return false
	return bool(ns.net_available())

func fetch_wiki(page: String, progress: Callable = Callable()) -> String:
	var ns := get_node_or_null("/root/NetState")
	if ns == null:
		return ""
	return await ns.fetch_wiki(page, progress)

## 契约外的方法也照转，界面要磁盘数字时用得上。
func set_device(dev: String) -> void:
	var v := get_node_or_null("/root/VFS")
	if v != null:
		v.set_device(dev)

func disk_info() -> Dictionary:
	var v := get_node_or_null("/root/VFS")
	if v == null:
		return {"used": 0, "quota": 0, "free": 0}
	return {"used": v.used_bytes(), "quota": v.quota_bytes, "free": v.free_bytes()}

func has_space_for(incoming: int, path := "") -> bool:
	var v := get_node_or_null("/root/VFS")
	if v == null:
		return false
	return bool(v.has_space_for(incoming, path))
