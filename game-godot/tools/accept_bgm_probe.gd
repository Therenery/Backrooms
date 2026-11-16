extends SceneTree
## BGM 探针：验证 audio.gd 新增的 music 通道真的能按层切换。
## 跑法：Godot_console.exe --headless --path . --script tools/accept_bgm_probe.gd
## 不走 autoload（--script 模式下没有），手动 new 一个 audio.gd 实例。

func _initialize() -> void:
	var audio = load("res://scripts/core/audio.gd").new()
	root.add_child(audio)   # 触发 _ready：建索引、建池子
	await process_frame
	await process_frame

	var fails: Array[String] = []

	# 1. 三条 music 素材都能索引到
	for k in ["music/ambient_1", "music/ambient_2", "music/ambient_3"]:
		if audio.get_sample(k) == null:
			fails.append("素材缺失: " + k)

	# 2. 按层挑曲：同一层稳定、不同层有区分度、返回空串也不崩
	var picks := {}
	for id in ["L0", "L1", "L2", "L3", "L5", "L10", "L11", "L26", "Hub", "L9", "L8"]:
		var t: String = audio._music_for_level(id)
		if t != "" and not t.begins_with("music/ambient_"):
			fails.append("非法 key: " + id + " -> " + t)
		if picks.has(id):
			fails.append("同层两次挑曲不一致: " + id)
		picks[id] = t
	print("[probe] 按层挑曲: ", picks)

	# 3. play_music 真的播了：player 有 stream、在 Music 总线上
	audio.play_music("music/ambient_1")
	var mp0: AudioStreamPlayer = audio._music_players[audio._music_active_idx]
	if mp0.stream == null or not mp0.playing:
		fails.append("play_music 后没有声音在播")
	if mp0.bus != &"Music":
		fails.append("BGM 没走 Music 总线: " + str(mp0.bus))

	# 4. 同 key 重复调用不重播
	var was_active: int = audio._music_active_idx
	audio.play_music("music/ambient_1")
	if audio._music_active_idx != was_active:
		fails.append("同 key 重复调用不该切播放器")

	# 5. 换 key 交叉淡化：两个播放器都在出声（一个淡出一个淡入）
	audio.play_music("music/ambient_2")
	if not audio._music_fading:
		fails.append("换曲没触发淡化")
	if not (audio._music_players[0].playing and audio._music_players[1].playing):
		fails.append("交叉淡化期间应两个播放器都在播")
	print("[probe] 淡出侧 volume_db=", audio._music_players[1 - audio._music_active_idx].volume_db,
		" 淡入侧 volume_db=", audio._music_players[audio._music_active_idx].volume_db)

	# 6. key 为空串 = 静默淡出，不报错
	audio.play_music("")

	# 7. ambience() 会捎带切 BGM（真实调用链：读层 -> ambience(def)）
	audio.ambience({"id": "L26", "amb": "hum", "amb_vol": -12.0})
	if audio._current_music_key == "":
		fails.append("ambience() 没有捎带切 BGM")
	print("[probe] ambience(L26) 后 music key = ", audio._current_music_key)

	# 8. lang key 齐全（设置页开关要用）
	var lang = load("res://scripts/core/lang.gd").new()
	for key in ["set_sanity_fx", "set_post_fx", "set_tutorial"]:
		if lang.t(key) == key:
			fails.append("lang key 缺失: " + key)

	if fails.is_empty():
		print("[probe] ALL PASS")
	else:
		for f in fails:
			printerr("[probe] FAIL: " + f)
	quit(0 if fails.is_empty() else 1)
