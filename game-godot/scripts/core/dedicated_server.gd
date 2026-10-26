extends Node
## 专用服务器：--server 启动，无窗口长期运行，玩家用 IP/域名 + 端口加入。
## 启动：TheBackrooms.exe --headless --server
## 配置：同目录 server.cfg（缺省值见 DEFAULTS）
## 控制台：list / say <文本> / kick <id> / stop / help

const DEFAULTS := {
	"port": "25565",
	"bind": "::",
	"world": "Dedicated World",
	"seed": "0",
	"difficulty": "normal",
	"mode": "survival",
	"motd": "Backrooms Dedicated Server",
	"level": "L0",
}

var enabled := false
var cfg := {}
var _lines: Array = []
var _mtx := Mutex.new()
var _thread: Thread = null
var _started := false
var _wait := 0.0

func _ready() -> void:
	var args := OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	enabled = args.has("--server") or args.has("-server")
	if not enabled:
		set_process(false)
		return
	cfg = _load_cfg()
	print("[server] 专用服务器启动中，端口 ", cfg.get("port"))

func _process(delta: float) -> void:
	if not enabled:
		return
	if not _started:
		_wait += delta
		if _wait >= 1.0:
			_boot()
		return
	var got: Array = []
	_mtx.lock()
	got = _lines
	_lines = []
	_mtx.unlock()
	for l in got:
		_cmd(str(l).strip_edges())

func _boot() -> void:
	var m := get_tree().current_scene
	if m == null or not m.has_method("_enter_game"):
		return
	_started = true
	var sd := int(cfg.get("seed", "0"))
	if sd == 0:
		sd = randi()
	Game.dedicated = true
	Game.new_world(sd, str(cfg.get("difficulty")), str(cfg.get("mode")), str(cfg.get("world")))
	# 本地没有真正的玩家：切成旁观者，免得被理智/饥饿判定弄死
	Game.game_mode = "spectator"
	# 先把世界生成完再开始监听：生成期间主线程不 poll，这时进来的连接会握手超时
	m.call("_enter_game", str(cfg.get("level")))
	if not Net.host_game(int(cfg.get("port")), str(cfg.get("motd")), str(cfg.get("bind"))):
		print("[server] 端口 ", cfg.get("port"), " 监听失败，退出")
		get_tree().quit(1)
		return
	print("[server] 就绪：端口=%s 世界=%s 种子=%d 模式=%s 难度=%s" % [
		str(cfg.get("port")), str(cfg.get("world")), sd,
		str(cfg.get("mode")), str(cfg.get("difficulty"))])
	print("[server] 可用命令：list / say <文本> / kick <id> / stop")
	_start_stdin()

func _start_stdin() -> void:
	_thread = Thread.new()
	_thread.start(_stdin_loop)

func _stdin_loop() -> void:
	while true:
		var line := OS.read_string_from_stdin()
		if line == "":
			return
		_mtx.lock()
		_lines.append(line)
		_mtx.unlock()

func _cmd(l: String) -> void:
	if l == "":
		return
	var parts := l.split(" ", false)
	if parts.is_empty():
		return
	match parts[0].to_lower():
		"help":
			print("[server] list / say <文本> / kick <id> / stop")
		"list":
			print("[server] 在线 %d 人：%s" % [Net.peers.size(), str(Net.peer_names())])
		"say":
			var txt := l.substr(3).strip_edges()
			Net._broadcast_chat("[server]", txt)
			print("[server] say: ", txt)
		"kick":
			if parts.size() > 1:
				Net.kick(int(parts[1]))
				print("[server] 已踢出 ", parts[1])
			else:
				print("[server] 用法：kick <id>")
		"stop":
			print("[server] 关闭中…")
			Net.close_game()
			get_tree().quit()
		_:
			print("[server] 未知命令：", parts[0])

func _load_cfg() -> Dictionary:
	var out := DEFAULTS.duplicate()
	var cands := ["res://server.cfg", OS.get_executable_path().get_base_dir() + "/server.cfg"]
	for p in cands:
		if not FileAccess.file_exists(p):
			continue
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			continue
		while not f.eof_reached():
			var line := f.get_line().strip_edges()
			if line == "" or line.begins_with("#") or line.begins_with(";") or line.begins_with("["):
				continue
			var i := line.find("=")
			if i <= 0:
				continue
			out[line.substr(0, i).strip_edges().to_lower()] = line.substr(i + 1).strip_edges()
		f.close()
		print("[server] 读取配置 ", p)
		break
	return out
