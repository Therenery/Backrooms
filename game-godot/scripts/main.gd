extends Node3D
## 主编排：菜单/游戏切换、层级切换（黑屏切出）、输入路由、
## 合成格状态、联机托管、远处玩家形象、环境低鸣。

const PlayerScene := preload("res://scripts/player/player.gd")
const LevelScene := preload("res://scripts/world/level.gd")

var player = null
var level = null
var hud
var menus
var settings_ui
var inventory_ui
var chat_ui
var computer_ui
var trade_ui
var writer_ui

var craft_grids := {"small": [{}, {}, {}, {}], "table": [{}, {}, {}, {}, {}, {}, {}, {}, {}]}
var paused := false
var autosave_t := 0.0
var travel_lock := false
var remote_root: Node3D

# 低鸣
var hum_player: AudioStreamPlayer
var hum_gen: AudioStreamGenerator
var hum_pb
var hum_phase := 0.0
var hum_cfg := {"freq": 108.0, "wave": 1, "gain": 0.03, "noise": 0.012}

func _ready() -> void:
	add_to_group("game")
	randomize()
	_make_ui()
	_make_audio()
	remote_root = Node3D.new()
	add_child(remote_root)
	# 菜单
	menus.show_main_menu()
	Game.died.connect(_on_died)
	Game.level_entered.connect(_on_level_entered)
	Game.mode_changed.connect(mode_applied)
	Settings.changed.connect(_on_setting_changed)
	Net.connect_ok.connect(_on_net_ok)
	Net.connect_fail.connect(func(): menus.mp_status(L.t("mp_failed")))
	Net.kicked.connect(_on_kicked)
	Net.peer_list_changed.connect(_refresh_avatars)
	_on_setting_changed("volume")

func _make_ui() -> void:
	var paths := {
		"hud": "res://scripts/ui/hud.gd",
		"menus": "res://scripts/ui/menus.gd",
		"settings": "res://scripts/ui/settings_ui.gd",
		"inv": "res://scripts/ui/inventory_ui.gd",
		"chat": "res://scripts/ui/chat_console.gd",
		"computer": "res://scripts/ui/computer.gd",
		"trade": "res://scripts/ui/trade.gd",
		"writer": "res://scripts/ui/writer_ui.gd",
	}
	for k in paths.keys():
		var l := CanvasLayer.new()
		l.set_script(load(paths[k]))
		add_child(l)
		match k:
			"hud": hud = l
			"menus": menus = l
			"settings": settings_ui = l
			"inv": inventory_ui = l
			"chat": chat_ui = l
			"computer": computer_ui = l
			"trade": trade_ui = l
			"writer": writer_ui = l

func _make_audio() -> void:
	hum_player = AudioStreamPlayer.new()
	hum_gen = AudioStreamGenerator.new()
	hum_gen.mix_rate = 22050.0
	hum_gen.buffer_length = 0.4
	hum_player.stream = hum_gen
	hum_player.volume_db = -6
	add_child(hum_player)
	hum_player.play()
	hum_pb = hum_player.get_stream_playback()

func _on_setting_changed(k: String) -> void:
	if k == "volume":
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(Settings.volume, 0.001)))
	if player and k == "fov":
		player.cam.fov = Settings.fov

# ------------------------------------------------------------------ 游戏流程

func start_singleplayer(diff: String, mode: String, seed: int, wname := "") -> void:
	Net.close_game()
	Game.new_world(seed, diff, mode, wname)
	_enter_game("L0")
	Game.msg(L.t("intro_1"), Color(0.8, 0.78, 0.7))
	await get_tree().create_timer(2.8).timeout
	if Game.in_game:
		Game.msg(L.t("intro_2"), Color(0.8, 0.78, 0.7))
	await get_tree().create_timer(2.8).timeout
	if Game.in_game:
		Game.msg(L.t("intro_3"), Color(0.8, 0.78, 0.7))
	await get_tree().create_timer(3.4).timeout
	if Game.in_game:
		Game.msg(L.t("tip_noclip"), Color(0.85, 0.85, 0.6))

func continue_save(wname: String) -> void:
	var data := Saves.load_game(wname)
	if data.is_empty():
		return
	Net.close_game()
	Game.new_world(int(data.get("seed", 1)), str(data.get("difficulty", "normal")), str(data.get("mode", "survival")), wname)
	Saves.apply_loaded(data)
	_enter_game(Game.level_id)
	# 恢复物品与位置
	var inv = data.get("inventory", [])
	player.set_inventory(inv)
	var pos = data.get("pos")
	if pos != null and pos.size() == 3:
		player.global_position = Vector3(pos[0], pos[1], pos[2])

func _enter_game(level_id: String) -> void:
	menus.hide_all()
	menus.show_dim(false)
	_spawn_player()
	_load_level(level_id)
	Game.in_game = true
	_apply_mode_to_player()

func host_multiplayer(port: int) -> void:
	if not Net.host_game(port, Settings.player_name):
		menus.mp_status(L.t("mp_failed"))
		return
	menus.mp_status("")
	Game.new_world(randi(), Game.difficulty, Game.game_mode)
	_enter_game("L0")
	Game.msg(L.tf("mp_lan_opened", [port]), Color(0.7, 1, 0.8))

func join_multiplayer(addr: String, port: int) -> void:
	if addr.strip_edges() == "":
		addr = "127.0.0.1"
	menus.mp_status(L.t("mp_connecting"))
	if not Net.join_game(addr, port, Settings.player_name):
		menus.mp_status(L.t("mp_failed"))

func _on_net_ok() -> void:
	# 连上后进入主机的世界（种子已由 _world_info 写入 Game）
	menus.mp_status("")
	menus.hide_all()
	_spawn_player()
	_load_level(Game.level_id)
	Game.in_game = true

func _on_kicked() -> void:
	quit_to_menu(false)
	Game.msg(L.t("mp_kicked"), Color(1, 0.6, 0.6))

func open_lan(port: int) -> void:
	if Net.connected:
		return
	if Net.host_game(port, Settings.player_name):
		Game.msg(L.tf("mp_lan_opened", [port]), Color(0.7, 1, 0.8))
		show_pause(false)

func _spawn_player() -> void:
	if player and is_instance_valid(player):
		player.queue_free()
	player = PlayerScene.new()
	player.name = "Player"
	add_child(player)
	# 联机名
	if Net.connected:
		Net.my_name = Settings.player_name

func _load_level(id: String) -> void:
	if level and is_instance_valid(level):
		level.queue_free()
		await get_tree().process_frame
	level = LevelScene.new()
	var def := Levels.get_def(id)
	level.setup(def, Game.world_seed)
	add_child(level)
	hum_cfg = def.get("anim", hum_cfg)
	Game.enter_level(id)
	player.global_position = level.get_spawn()
	player.velocity = Vector3.ZERO
	_refresh_avatars()

func request_travel(target: String, method := "noclip") -> void:
	if travel_lock or target == "":
		return
	var def := Levels.get_def(Game.level_id)
	# 概率判定：wiki 说"可能"就有概率
	for e in def.get("exits", []):
		if str(e.get("kind", "")) == method or (method == "noclip" and str(e.get("kind", "")) == "noclip"):
			if e.has("chance") and randf() > float(e.get("chance", 1.0)):
				var fb := Levels.fallback_targets(Game.level_id)
				if not fb.is_empty():
					target = fb[randi() % fb.size()]
			break
	travel_lock = true
	var cb := func():
		_load_level(target)
		get_tree().call_group("hud", "fade_in")
		await get_tree().create_timer(0.45).timeout
		travel_lock = false
	if method == "water":
		get_tree().call_group("hud", "fade_out_water", cb)
	else:
		get_tree().call_group("hud", "fade_out", cb, 0.18 if method == "noclip" else 0.25)

func _on_level_entered(_id: String) -> void:
	if player:
		Game.entry_pos = player.global_position
	# 进新层自动存档（单人）
	if not Net.connected:
		Saves.save_game(player)

func _on_died(cause: String) -> void:
	get_tree().call_group("hud", "fade_in")
	var cause_txt := "..."
	match cause:
		"starve": cause_txt = L.t("death_cause_starve")
		"pain": cause_txt = L.t("death_cause_pain")
		"sanity": cause_txt = L.t("death_cause_sanity")
		_: cause_txt = L.tf("death_cause_entity", [cause]) if cause != "entity" and cause != "" else ""
	menus.show_death(cause_txt)

func respawn() -> void:
	menus.hide_all()
	if Game.is_spectator() or Game.is_creative():
		player.dead = false
	if Game.spawn_point != Vector3.INF:
		player.respawn(Game.spawn_point)
	else:
		_load_level(Game.level_id)
		player.respawn(level.get_spawn())
	menus.show_pause(false)

func quit_to_menu(save: bool) -> void:
	if save and player and not Net.connected:
		Saves.save_game(player)
	if Net.connected:
		Net.close_game()
	if level and is_instance_valid(level):
		level.queue_free()
		level = null
	if player and is_instance_valid(player):
		player.queue_free()
		player = null
	Game.in_game = false
	for a in remote_root.get_children():
		a.queue_free()
	menus.show_main_menu()
	menus.show_dim(true)

func resume() -> void:
	paused = false
	menus.show_pause(false)
	if player:
		player.set_ui_locked(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func mode_applied() -> void:
	_apply_mode_to_player()

func _apply_mode_to_player() -> void:
	if player == null:
		return
	if Game.is_creative():
		player.flying = true
	if Game.is_spectator():
		player.flying = true

# ------------------------------------------------------------------ 输入路由

func _unhandled_input(event: InputEvent) -> void:
	if not Game.in_game or player == null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := event.physical_keycode
		if kc == KEY_ESCAPE:
			if writer_ui.is_open():
				writer_ui.close_all()
				return
			if chat_ui.is_chat_open():
				chat_ui.close()
				return
			if inventory_ui.is_open():
				inventory_ui.close()
				return
			if computer_ui.is_open():
				computer_ui.close_all()
				return
			if trade_ui.is_open():
				trade_ui.close_trade()
				return
			paused = not paused
			menus.show_pause(paused)
			if paused:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if paused:
			return
		if chat_ui.is_chat_open() or inventory_ui.is_open() or computer_ui.is_open() or trade_ui.is_open() or writer_ui.is_open():
			var inv_open_keys: PackedInt32Array = Settings.binds.get("inventory", PackedInt32Array([KEY_TAB]))
			if inventory_ui.is_open() and kc in inv_open_keys:
				inventory_ui.close()
			return
		var chat_key: int = Settings.binds.get("chat", PackedInt32Array([KEY_T]))[0]
		if kc == chat_key:
			chat_ui.open()
			return
		var inv_keys: PackedInt32Array = Settings.binds.get("inventory", PackedInt32Array([KEY_TAB]))
		if kc in inv_keys:
			inventory_ui.open(false)
			return
		var inter_keys: PackedInt32Array = Settings.binds.get("interact", PackedInt32Array([KEY_E]))
		if kc in inter_keys:
			player.try_interact()
			return
		var mark_keys: PackedInt32Array = Settings.binds.get("mark_symbol", PackedInt32Array([KEY_R]))
		if kc in mark_keys:
			player.cycle_mark_symbol()
			return

# ------------------------------------------------------------------ 循环

func _process(delta: float) -> void:
	_tick_hum(delta)
	if not Game.in_game or player == null:
		return
	# 互动提示
	if not paused and not chat_ui.is_chat_open():
		hud.set_interact(player.interact_label())
	else:
		hud.set_interact("")
	# 理智归零 → 死亡
	if Game.sanity <= 0.0 and not player.dead and not Game.is_creative() and not Game.is_spectator():
		player.die("sanity", "")
	# 自动存档
	if not Net.connected and Game.in_game:
		autosave_t += delta
		if autosave_t > 60.0:
			autosave_t = 0.0
			Saves.save_game(player)
	# 头像可见性刷新
	if Net.connected and randf() < delta * 2.0:
		_refresh_avatars_visibility()

func _tick_hum(delta: float) -> void:
	if hum_pb == null:
		return
	var avail: int = hum_pb.get_frames_available()
	var freq := float(hum_cfg.get("freq", 108.0))
	if freq <= 0.0:
		freq = 40.0
	var gain := float(hum_cfg.get("gain", 0.03)) * 3.0
	var noise_amt := float(hum_cfg.get("noise", 0.012)) * 1.6
	var wave := int(hum_cfg.get("wave", 1))
	var sr := 22050.0
	for i in range(avail):
		hum_phase += freq / sr * TAU
		if hum_phase > TAU:
			hum_phase -= TAU
		var s := 0.0
		match wave:
			0: s = sin(hum_phase)
			1: s = asin(sin(hum_phase)) * 0.9
			2: s = sin(hum_phase) + 0.5 * sin(hum_phase * 2.0) + 0.25 * sin(hum_phase * 3.0)
			_: s = 1.0 if sin(hum_phase) > 0.0 else -1.0
		s = s * gain + (randf() * 2.0 - 1.0) * noise_amt
		# 缓慢呼吸
		s *= 0.85 + 0.15 * sin(Time.get_ticks_msec() / 1000.0 * 0.6)
		hum_pb.push_frame(Vector2(s, s))

# ------------------------------------------------------------------ 合成格（供 inventory_ui 取用）

# ------------------------------------------------------------------ 书写回调

func writer_done(mode: String, text: String) -> void:
	if player == null:
		return
	if text.strip_edges() == "":
		return
	match mode:
		"paper":
			if player.take_item("paper_pen", 1):
				player.give("paper_note", 1, {"text": text})
				Game.msg(L.t("msg_note_taken"), Color(0.8, 0.9, 1))
		"sticky":
			var hit: Dictionary = player.wall_hit(2.6)
			if hit.is_empty():
				Game.msg(L.t("writer_no_wall"), Color(1, 0.8, 0.6))
				return
			if player.take_item("sticky_note", 1):
				if level:
					level.add_sticky_note(text, hit["position"], hit["normal"])
				Game.msg(L.t("msg_note_taken"), Color(0.8, 0.9, 1))

func get_craft_grid(in_table: bool) -> Array:
	return craft_grids["table" if in_table else "small"]

func set_craft_slot(in_table: bool, idx: int, val: Dictionary) -> void:
	var g: Array = craft_grids["table" if in_table else "small"]
	if idx >= 0 and idx < g.size():
		g[idx] = val

# ------------------------------------------------------------------ 联机 / 物品移除 / 形象

func loot_taken(uid: int) -> void:
	if Net.connected:
		Net.rpc("_loot_gone", uid)
	remove_loot(uid)

func remove_loot(uid: int) -> void:
	if level == null:
		return
	for c in level.get_children():
		if c.has_meta("loot_uid") and int(c.get_meta("loot_uid")) == uid:
			c.queue_free()

func _refresh_avatars() -> void:
	if level == null:
		return
	# 移除离线者
	for id in Net.remote_avatars.keys():
		if not Net.peers.has(id):
			var av = Net.remote_avatars[id]
			if is_instance_valid(av):
				av.queue_free()
			Net.remote_avatars.erase(id)
	# 新进者
	for id in Net.peers.keys():
		if not Net.remote_avatars.has(id):
			var av2 = load("res://scripts/player/remote_avatar.gd").create(Net.peers[id]["name"])
			remote_root.add_child(av2)
			Net.remote_avatars[id] = av2
	_refresh_avatars_visibility()

func _refresh_avatars_visibility() -> void:
	if Net.connected and not Net.is_server:
		# 客户端的可见性由远端 set_target 按层控制
		return
	for id in Net.remote_avatars.keys():
		var av = Net.remote_avatars[id]
		if is_instance_valid(av):
			av.visible = Net.peers.get(id, {}).get("level", "") == Game.level_id

func ensure_avatar(id: int):
	if not Net.remote_avatars.has(id) or not is_instance_valid(Net.remote_avatars.get(id)):
		var av = load("res://scripts/player/remote_avatar.gd").create(str(Net.peers.get(id, {}).get("name", "玩家%d" % id)))
		remote_root.add_child(av)
		Net.remote_avatars[id] = av
	return Net.remote_avatars[id]

# ------------------------------------------------------------------ 拾取回调（Pickups 用 call_group("game","loot_taken")）

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if Game.in_game and player and not Net.connected:
			Saves.save_game(player)
		get_tree().quit()
