extends SceneTree
## 音频字幕探针：
##   1. 字幕关闭时 say() 不产生任何节点
##   2. 开启后产生节点，文本等于 lang 里的值
##   3. 八方向计算（固定朝向 + 固定声源坐标）
##   4. 2 秒内同一事件去重、最多 3 行、语言切换、设置持久化
##   godot --headless --path . --script res://tools/probe_subtitles.gd
## 退出码 0 = 全部通过。

var started := false
var done := false
var fails: Array[String] = []
var checks := 0
var feed: Node
var st: Node
var lobby: Node
var player: Node3D

class FakePlayer extends Node3D:
	func get_camera_forward() -> Vector3:
		return -global_transform.basis.z

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return done

func _expect(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		fails.append(label)
		print("  FAIL: ", label)

func _frame() -> void:
	await process_frame

func _run() -> void:
	feed = root.get_node_or_null("SubtitleFeed")
	st = root.get_node_or_null("Settings")
	lobby = root.get_node_or_null("L")
	if feed == null or st == null or lobby == null:
		print("autoload 缺失: feed=%s settings=%s lang=%s" % [str(feed), str(st), str(lobby)])
		quit(1)
		return

	var old_lang: String = str(st.get("language"))
	var old_subs: bool = bool(st.get("subtitles"))
	st.set_val("language", "zh")
	lobby.set_language("zh")

	# ---- 1. 关闭时零节点 ----
	st.set_val("subtitles", false)
	await _frame()
	_expect(feed.get("hud") == null, "关闭时 hud 为 null")
	_expect(feed.get_child_count() == 0, "关闭时 SubtitleFeed 无子节点")
	feed.say("amb_scream", Vector3(0, 0, -10))
	await _frame()
	_expect(feed.get_child_count() == 0, "关闭时 say() 不产生节点")
	print("PASS: 关闭时零节点")

	# ---- 2. 八方向纯函数 ----
	player = FakePlayer.new()
	player.name = "ProbePlayer"
	player.add_to_group("player")
	root.add_child(player)
	player.global_position = Vector3.ZERO
	player.rotation = Vector3.ZERO

	var fwd := Vector3(0, 0, -1)
	var dirs := [
		[Vector3(0, 0, -10), "▲"],
		[Vector3(10, 0, -10), "↗"],
		[Vector3(10, 0, 0), "▶"],
		[Vector3(10, 0, 10), "↘"],
		[Vector3(0, 0, 10), "▼"],
		[Vector3(-10, 0, 10), "↙"],
		[Vector3(-10, 0, 0), "◀"],
		[Vector3(-10, 0, -10), "↖"],
	]
	for c in dirs:
		var got: String = feed.arrow_for(Vector3.ZERO, fwd, c[0])
		_expect(got == str(c[1]), "朝向正前 声源 %s -> %s（实际 %s）" % [str(c[0]), str(c[1]), got])
	# 转 90°：面向 +X（东）时，-Z（北）在左手边
	var got_r: String = feed.arrow_for(Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 0, -10))
	_expect(got_r == "◀", "面向 +X，-Z 声源应为 ◀（实际 %s）" % got_r)
	var got_b: String = feed.arrow_for(Vector3.ZERO, Vector3(0, 0, 1), Vector3(0, 0, -10))
	_expect(got_b == "▼", "面向 +Z，-Z 声源应为 ▼（实际 %s）" % got_b)
	print("PASS: 八方向 + 两个旋转朝向")

	# ---- 3. 开启后节点与文案 ----
	st.set_val("subtitles", true)
	await _frame()
	var hud = feed.get("hud")
	_expect(hud != null and is_instance_valid(hud), "开启后 hud 已创建")
	if hud == null:
		_finish(old_lang, old_subs)
		return
	_expect(str(hud.name) == "SubtitleHud", "hud 节点名 SubtitleHud")
	feed.say("amb_scream", Vector3(0, 0, -10))
	await _frame()
	_expect(hud.count() == 1, "第一条字幕产生 1 行（实际 %d）" % hud.count())
	var want: String = "▲ " + str(lobby.t("amb_scream"))
	_expect(hud.last_text() == want, "文本等于 lang 值：期望「%s」实际「%s」" % [want, hud.last_text()])
	print("PASS: 开启后节点 + 文案「%s」" % hud.last_text())

	# ---- 4. 2 秒内去重：刷新方向与时间，不叠行 ----
	feed.say("amb_scream", Vector3(10, 0, 0))
	await _frame()
	_expect(hud.count() == 1, "同事件 2 秒内重复不叠行（实际 %d）" % hud.count())
	var want2: String = "▶ " + str(lobby.t("amb_scream"))
	_expect(hud.last_text() == want2, "去重时刷新方向：期望「%s」实际「%s」" % [want2, hud.last_text()])
	print("PASS: 2 秒内去重（行数 1，方向已刷新）")

	# ---- 5. 最多 3 行 ----
	var extra := ["amb_drag", "amb_thump", "amb_cry", "amb_phone"]
	for k in extra:
		feed.say(str(k), Vector3(0, 0, -10))
		await _frame()
	_expect(hud.count() == 3, "最多同时 3 行（实际 %d）" % hud.count())
	var want3: String = "▲ " + str(lobby.t("amb_phone"))
	_expect(hud.last_text() == want3, "最新一行是电话铃：期望「%s」实际「%s」" % [want3, hud.last_text()])
	print("PASS: 最多 3 行，旧行被顶掉")

	# ---- 5b. 布局：HUD 撑满视口，最新一行在右下角且文字没被压成 1px ----
	await _frame()
	await _frame()
	var vp: Vector2 = hud.get_viewport_rect().size
	_expect(hud.size.x > 100.0 and hud.size.y > 100.0,
		"HUD 尺寸非零（实际 %s）" % str(hud.size))
	var newest: Control = hud.rows[hud.rows.size() - 1]["panel"]
	_expect(newest.size.x > 20.0 and newest.size.y > 10.0,
		"字幕行有可见尺寸（实际 %s）" % str(newest.size))
	_expect(newest.global_position.x + newest.size.x > vp.x * 0.5 and newest.global_position.y > vp.y * 0.5,
		"最新一行在右下角（位置 %s，视口 %s）" % [str(newest.global_position), str(vp)])
	print("PASS: HUD 布局在右下角")

	# ---- 6. 语言切换：开关不丢，已显示的行改语言 ----
	st.set_val("language", "en")
	lobby.set_language("en")
	await _frame()
	_expect(bool(st.get("subtitles")), "切语言后字幕开关仍为开")
	var want_en: String = "▲ " + str(lobby.t("amb_phone"))
	_expect(hud.last_text() == want_en, "英文文案：期望「%s」实际「%s」" % [want_en, hud.last_text()])
	st.set_val("language", "zh")
	lobby.set_language("zh")
	print("PASS: 语言切换保留开关并刷新文案")

	# ---- 7. 设置持久化 ----
	st.set_val("subtitles", true)
	st.save_cfg()
	var cfg := ConfigFile.new()
	var load_ok := cfg.load("user://settings.cfg") == OK
	_expect(load_ok and bool(cfg.get_value("general", "subtitles", false)), "settings.cfg 写入了 subtitles=true")
	print("PASS: 字幕开关持久化")

	# ---- 8. 再关闭：节点完全消失 ----
	st.set_val("subtitles", false)
	await _frame()
	_expect(feed.get("hud") == null, "再次关闭后 hud 为 null")
	_expect(feed.get_child_count() == 0, "再次关闭后无子节点（实际 %d）" % feed.get_child_count())
	feed.say("amb_scream", Vector3(0, 0, -10))
	await _frame()
	_expect(feed.get_child_count() == 0, "再次关闭后 say() 仍不产生节点")
	print("PASS: 关闭后节点完全消失")

	_finish(old_lang, old_subs)

func _finish(old_lang: String, old_subs: bool) -> void:
	# 还原玩家原有设置，别把探针状态留在 user://settings.cfg
	st.set_val("language", old_lang)
	lobby.set_language(old_lang)
	st.set_val("subtitles", old_subs)
	if player != null and is_instance_valid(player):
		player.queue_free()
	print("checks: ", checks)
	print("errors: ", fails.size())
	print("PROBE OK" if fails.is_empty() else "PROBE FAILED")
	done = true
	quit(0 if fails.is_empty() else 1)
