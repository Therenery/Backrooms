extends Node
## 虚拟网络状态与 Wiki 抓取接口。
## 依据当前层级配置模拟网络连通性与网络延迟。

var last_fetch_failed := false

## 当前层级是否有网络连接
func net_available() -> bool:
	var cur_level := "L0"
	var gm = get_node_or_null("/root/Game")
	if gm:
		cur_level = str(gm.get("level_id"))
	var def: Dictionary = {}
	var lm = get_node_or_null("/root/Levels")
	if lm and lm.has_method("get_def"):
		def = lm.get_def(cur_level)
	return def.get("net", false)

## 当前层级延迟（秒）
func net_latency() -> float:
	return float(net_latency_ms()) / 1000.0

## 当前层级延迟（毫秒）
func net_latency_ms() -> int:
	var cur_level := "L0"
	var gm = get_node_or_null("/root/Game")
	if gm:
		cur_level = str(gm.get("level_id"))
	var def: Dictionary = {}
	var lm = get_node_or_null("/root/Levels")
	if lm and lm.has_method("get_def"):
		def = lm.get_def(cur_level)
	return int(def.get("net_ms", 0))

## 抓取 Wiki 页面正文：在线时等待延迟后返回正文，离线时返回空并标记失败
func fetch_wiki(page: String) -> String:
	last_fetch_failed = false
	if not net_available():
		last_fetch_failed = true
		return ""
	var wm = get_node_or_null("/root/WikiDB")
	if not wm or not wm.has_method("get_page"):
		last_fetch_failed = true
		return ""
	var p: Dictionary = wm.get_page(page)
	if p.is_empty():
		last_fetch_failed = true
		return ""
	var lat := net_latency()
	if lat > 0.0 and is_inside_tree():
		await get_tree().create_timer(lat).timeout
	var lines: Array[String] = []
	lines.append(wm.title_of(page))
	lines.append("")
	for b in wm.body_of(page):
		lines.append("  " + str(b))
		lines.append("")
	lines.append("— " + wm.url_of(page))
	return "\n".join(lines)
