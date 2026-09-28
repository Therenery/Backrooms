extends CanvasLayer
## 聊天与命令终端（参考 Minecraft 聊天框）。
## 按 chat 键打开；/ 开头为命令；联机时消息走 RPC。

var box: VBoxContainer
var log: RichTextLabel
var input: LineEdit
var open_state := false
var history := []
var hist_idx := -1

func _ready() -> void:
	add_to_group("ui")
	layer = 96
	_build()
	Net.chat_line.connect(_on_chat)

func _build() -> void:
	box = VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	box.position = Vector2(16, -240)
	box.custom_minimum_size = Vector2(480, 230)
	add_child(box)
	log = RichTextLabel.new()
	log.bbcode_enabled = true
	log.custom_minimum_size = Vector2(480, 190)
	log.scroll_following = true
	box.add_child(log)
	input = LineEdit.new()
	input.placeholder_text = L.t("chat_hint")
	input.visible = false
	input.custom_minimum_size.y = 32
	box.add_child(input)
	input.text_submitted.connect(_on_submit)

func open() -> void:
	open_state = true
	input.visible = true
	input.grab_focus()
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set_ui_locked(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func close() -> void:
	open_state = false
	input.visible = false
	input.text = ""
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set_ui_locked(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func is_chat_open() -> bool:
	return open_state

func _on_chat(from_name: String, text: String) -> void:
	add_line("[color=#8fd0ff]<" + from_name + ">[/color] " + text)

func add_line(t: String) -> void:
	log.append_text(t + "\n")

func sys(t: String, col := "#cccccc") -> void:
	add_line("[color=" + col + "]" + t + "[/color]")

func _on_submit(text: String) -> void:
	if text.strip_edges() == "":
		close()
		return
	history.append(text)
	hist_idx = -1
	if text.begins_with("/"):
		exec_command(text.substr(1))
	elif Net.connected:
		sys("<" + Net.my_name + "> " + text, "#8fd0ff")
		Net.rpc("_chat", text)
	else:
		sys("<" + Net.my_name + "> " + text, "#8fd0ff")
	close()

func _unhandled_key_input(event: InputEvent) -> void:
	if not open_state:
		return
	if event is InputEventKey and event.pressed:
		if event.physical_keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_UP and not history.is_empty():
			hist_idx = min(hist_idx + 1, history.size() - 1) if hist_idx >= 0 else history.size() - 1
			input.text = history[history.size() - 1 - hist_idx]
			input.caret_column = input.text.length()

# ---------------- 命令 ----------------

func exec_command(cmd: String) -> void:
	var parts := cmd.strip_edges().split(" ", false)
	if parts.is_empty():
		return
	var c := parts[0].to_lower()
	var args := parts.slice(1)
	match c:
		"help": sys(L.t("cmd_help"), "#a0d0a0")
		"gamemode", "mode":
			if args.is_empty():
				_usage("/gamemode survival|creative|spectator")
				return
			var m := str(args[0])
			var map := {"survival": "survival", "s": "survival", "生存": "survival",
				"creative": "creative", "c": "creative", "创造": "creative",
				"spectator": "spectator", "sp": "spectator", "观察者": "spectator"}
			if not map.has(m):
				_usage("/gamemode survival|creative|spectator")
				return
			if Net.connected and not Net.is_server:
				sys(L.t("cmd_no_perm"), "#d09090")
				return
			Game.game_mode = map[m]
			Game.mode_changed.emit()
			get_tree().call_group("game", "mode_applied")
			sys(L.t("cmd_set") + ": " + L.t("mode_" + map[m]), "#a0d0a0")
		"difficulty":
			if args.is_empty():
				_usage("/difficulty peaceful|easy|normal|hard")
				return
			var d := str(args[0])
			var map2 := {"p": "peaceful", "peaceful": "peaceful", "和平": "peaceful",
				"e": "easy", "easy": "easy", "简单": "easy",
				"n": "normal", "normal": "normal", "普通": "normal",
				"h": "hard", "hard": "hard", "困难": "hard"}
			if not map2.has(d):
				_usage("/difficulty peaceful|easy|normal|hard")
				return
			if Net.connected and not Net.is_server:
				sys(L.t("cmd_no_perm"), "#d09090")
				return
			Game.difficulty = map2[d]
			sys(L.t("cmd_set") + ": " + L.t("diff_" + map2[d]), "#a0d0a0")
		"give":
			if args.is_empty():
				_usage("/give <item> [n]")
				return
			var id := str(args[0])
			if id == "all":
				for it in Items.all_ids():
					_give(it, Items.stack_of(it))
				return
			if not Items.has(id):
				sys(L.tf("cmd_no_item", [id]), "#d09090")
				return
			_give(id, int(args[1]) if args.size() > 1 else 1)
		"level":
			if args.is_empty():
				_usage("/level <id>  (" + ", ".join(Levels.all_ids()) + ")")
				return
			var lid := str(args[0]).to_upper()
			if lid == "!" or lid == "LEX" or lid == "RUN":
				lid = "LEX"
			elif not lid.begins_with("L") and lid != "HUB":
				lid = "L" + lid
			if Levels.get_def(lid).is_empty():
				sys(L.tf("cmd_no_level", [lid]), "#d09090")
				return
			sys(L.tf("cmd_level_ok", [lid]))
			get_tree().call_group("game", "request_travel", lid, "command")
		"tp":
			if args.size() < 3:
				_usage("/tp <x> <y> <z>")
				return
			var p = get_tree().get_first_node_in_group("player")
			if p:
				p.global_position = Vector3(float(args[0]), float(args[1]), float(args[2]))
		"heal":
			Game.hp = 100.0
			Game.stat_changed.emit()
			sys(L.t("cmd_set"), "#a0d0a0")
		"feed":
			Game.hunger = 100.0
			Game.stat_changed.emit()
			sys(L.t("cmd_set"), "#a0d0a0")
		"sanity":
			Game.sanity = 100.0 if args.is_empty() else clampf(float(args[0]), 0, 100)
			Game.stat_changed.emit()
			sys(L.t("cmd_set"), "#a0d0a0")
		"kill":
			var p2 = get_tree().get_first_node_in_group("player")
			if p2:
				p2.hurt(10000.0, "")
		"seed":
			sys("seed: " + str(Game.world_seed), "#a0d0a0")
		"list":
			sys(L.t("mp_players") + ": " + ", ".join(Net.peer_names()) + " (+" + Net.my_name + ")", "#a0d0a0")
		"kick":
			if not Net.is_server:
				sys(L.t("cmd_no_perm"), "#d09090")
				return
			if args.is_empty():
				_usage("/kick <name>")
				return
			for pid in Net.peers.keys():
				if Net.peers[pid]["name"] == str(args[0]):
					Net.kick(pid)
					sys("kicked " + str(args[0]), "#a0d0a0")
					return
		"time":
			if args.is_empty():
				return
			get_tree().call_group("level", "_time_set", args[0])
		"levels":
			var names := []
			for id in Levels.all_ids():
				names.append(Levels.title_of(id))
			sys(L.t("cmd_levels_head"), "#a0d0a0")
			sys(" · ".join(names), "#c8c8c8")
		"clear":
			log.clear()
		"lang":
			if args.is_empty():
				return
			Settings.set_val("language", "zh" if str(args[0]).begins_with("z") or str(args[0]) == "中文" else "en")
			L.set_language(Settings.language)
		_:
			sys(L.tf("cmd_unknown", [c]), "#d09090")

func _give(id: String, n: int) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.give(id, n)
		sys(L.tf("cmd_give_ok", [Items.display_name(id), n]), "#a0d0a0")

func _usage(u: String) -> void:
	sys(L.tf("cmd_usage", [u]), "#e0c080")
