extends SceneTree
## 上线验收探针：设置持久化（清单项 8）。
##   godot --headless --path . --script res://tools/accept_settings.gd -- --mode=write
##   godot --headless --path . --script res://tools/accept_settings.gd -- --mode=read
## write：把每项设置改成非默认值并存盘；read：重开进程读回来逐项核对。
## 理智后处理开关存在独立 ConfigFile（user://fx.cfg），一并覆盖。
## 退出码 0 = 通过。

var mode := "write"
var started := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--mode="):
			mode = a.substr(7)

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return false

func _run() -> void:
	var st = root.get_node("Settings")
	if mode == "write":
		st.language = "en"
		st.gamma = 1.42
		st.sensitivity = 1.85
		st.fov = 95.0
		st.volume = 0.35
		st.volume_music = 0.5
		st.volume_sfx = 0.6
		st.volume_ambience = 0.45
		st.volume_ui = 0.55
		st.shadows = false
		st.post_fx = false
		st.player_name = "accept_probe"
		st.set_bind("interact", KEY_F)   # E 改 F（set_bind 会移除旧键并存盘）
		st.save_cfg()
		# 理智后处理开关（独立文件）
		var c := ConfigFile.new()
		c.set_value("fx", "sanity_fx", false)
		c.save("user://fx.cfg")
		print("SETTINGS_WRITE_DONE")
		quit(0)
		return

	# ---- read：逐项核对 ----
	var fails := 0
	# 键位：interact 追加了 F（set_bind 是追加语义，原 E 保留），且 F 被独占
	var inter: PackedInt32Array = st.binds.get("interact", PackedInt32Array())
	if not inter.has(KEY_F):
		print("  FAIL: interact 键位 = ", st.bind_text("interact"), " 期望包含 F")
		fails += 1
	else:
		print("  PASS: interact 键位含 F（", st.bind_text("interact"), "）")
	if (st.binds.get("use_item", PackedInt32Array()) as PackedInt32Array).has(KEY_F):
		print("  FAIL: F 键同时残留在 use_item 上")
		fails += 1
	else:
		print("  PASS: 键位独占（F 不再绑 use_item）")
	if (st.binds.get("move_forward", PackedInt32Array()) as PackedInt32Array).has(KEY_W):
		print("  PASS: move_forward 保留 W")
	else:
		print("  FAIL: move_forward 键位丢失")
		fails += 1
	fails += _chk(0, st.language, "en", "语言")
	fails += _chk(0, st.gamma, 1.42, "伽马")
	fails += _chk(0, st.sensitivity, 1.85, "灵敏度")
	fails += _chk(0, st.fov, 95.0, "FOV")
	fails += _chk(0, st.volume, 0.35, "主音量")
	fails += _chk(0, st.volume_music, 0.5, "音乐音量")
	fails += _chk(0, st.volume_sfx, 0.6, "音效音量")
	fails += _chk(0, st.volume_ambience, 0.45, "环境音音量")
	fails += _chk(0, st.volume_ui, 0.55, "UI 音量")
	fails += _chk(0, st.shadows, false, "阴影开关")
	fails += _chk(0, st.post_fx, false, "胶片颗粒开关")
	fails += _chk(0, st.player_name, "accept_probe", "玩家名")
	var c2 := ConfigFile.new()
	var sf := true
	if c2.load("user://fx.cfg") == OK:
		sf = bool(c2.get_value("fx", "sanity_fx", true))
	fails += _chk(0, sf, false, "理智后处理开关")
	print("SETTINGS_READ_DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)

func _chk(_f: int, got, want, label: String) -> int:
	var ok := false
	if typeof(got) == TYPE_FLOAT or typeof(want) == TYPE_FLOAT:
		ok = absf(float(got) - float(want)) < 0.001
	else:
		ok = str(got) == str(want)
	if ok:
		print("  PASS: ", label, " = ", got)
		return 0
	print("  FAIL: ", label, " = ", got, " 期望 ", want)
	return 1
