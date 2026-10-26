extends Node
## 虚拟网络状态与 Wiki 抓取接口。
## 依据当前层级配置模拟网络连通性与网络延迟。

var last_fetch_failed := false

## 下载耗时的两个常数：握手固定开销、理论带宽（字节/秒）。
const DOWNLOAD_BASE_S := 0.35
const DOWNLOAD_BYTES_PER_S := 9000.0
const DOWNLOAD_STEPS := 12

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

## 一次下载要多久：建连开销 + 层级延迟 + 正文大小 / 有效带宽。
## 延迟越高有效带宽越低，信号差的层级明显更慢。
func transfer_seconds(size_bytes: int) -> float:
	var ms := float(net_latency_ms())
	var quality := clampf(1.0 - ms / 1600.0, 0.12, 1.0)
	var bps := DOWNLOAD_BYTES_PER_S * quality
	return DOWNLOAD_BASE_S + ms / 1000.0 + float(size_bytes) / bps

## 把 Wiki 页面拼成可保存的纯文本。页面不存在时返回空字符串。
func wiki_payload(page: String) -> String:
	var wm = get_node_or_null("/root/WikiDB")
	if not wm or not wm.has_method("get_page"):
		return ""
	var p: Dictionary = wm.get_page(page)
	if p.is_empty():
		return ""
	var lines: Array[String] = []
	lines.append(wm.title_of(page))
	lines.append("")
	for b in wm.body_of(page):
		lines.append("  " + str(b))
		lines.append("")
	lines.append("— " + wm.url_of(page))
	return "\n".join(lines)

## 抓取 Wiki 页面正文：在线时按大小和带宽等待，离线时返回空并标记失败。
## progress 是可选的进度回调，参数为 0.0~1.0。
func fetch_wiki(page: String, progress: Callable = Callable()) -> String:
	last_fetch_failed = false
	if not net_available():
		last_fetch_failed = true
		return ""
	var text := wiki_payload(page)
	if text == "":
		last_fetch_failed = true
		return ""
	var total := transfer_seconds(text.to_utf8_buffer().size())
	if is_inside_tree():
		for i in range(1, DOWNLOAD_STEPS + 1):
			await get_tree().create_timer(total / float(DOWNLOAD_STEPS)).timeout
			if progress.is_valid():
				progress.call(float(i) / float(DOWNLOAD_STEPS))
	elif progress.is_valid():
		progress.call(1.0)
	return text
