extends Node
## 启动冒烟测试：**真正加载主场景**（main.tscn）并跑若干帧，
## 捕捉"游戏一启动就报错"的问题。
##
## 为什么需要它：`smoke_levels.gd` / `smoke_play.gd` 是 SceneTree 脚本，
## 它们直接 new 层级和玩家，**不加载 main.tscn**，所以 main.gd -> _make_ui() ->
## 各个 UI 场景实例化这条**真实启动路径从来没被覆盖**。
## 结果是 UI 在启动时报错（比如 menus 拿到 null）却一路漏到用户手上。
##
## 用法：
##   godot --path . scenes/_startup_test.tscn
## 退出码 0 = 启动无报错；stderr 里任何 SCRIPT ERROR 都算失败。

const RUN_FRAMES := 90

var _frames := 0

func _ready() -> void:
	print("[startup] 加载主场景并跑 ", RUN_FRAMES, " 帧")

func _process(_delta: float) -> void:
	_frames += 1
	if _frames < RUN_FRAMES:
		return
	# 跑到这里说明启动流程没崩。再做几项检查。
	# Main 是本测试节点的子节点（场景里 instance 进来的）
	var main := get_node_or_null("Main")
	if main == null:
		main = get_tree().current_scene
	var problems: Array = []
	if main == null:
		problems.append("找不到 Main 节点")
	else:
		# 关键 UI 是否都装配上了
		for key in ["hud", "menus", "settings_ui", "inventory_ui", "chat_ui", "computer_ui", "trade_ui", "writer_ui"]:
			if main.get(key) == null:
				problems.append("UI 没装配: " + str(key))
		# 菜单的三个面板
		var mn = main.get("menus")
		if mn != null:
			for k2 in ["main_panel", "sub_panel", "pause_panel", "death_panel"]:
				if mn.get(k2) == null:
					problems.append("menus 缺面板: " + str(k2))
			var mp = mn.get("main_panel")
			if mp != null and (mp as Node).get_child_count() == 0:
				problems.append("主菜单是空的（没有按钮）")
		# 玩家：**只有进入游戏后**才该存在。主菜单状态下没有玩家是正确的，
		# 所以按 Game.in_game 判断，别把它当成错误。
		var gs := get_node_or_null("/root/Game")
		var in_game: bool = gs != null and bool(gs.get("in_game"))
		if in_game and main.get("player") == null:
			problems.append("已进入游戏但 player 没装配")
		print("[startup] in_game = ", in_game)
	# 也顺便从 UI 组里数一下
	var uis := get_tree().get_nodes_in_group("ui")
	print("[startup] ui 组节点数 = ", uis.size())
	if problems.is_empty():
		print("[startup] STARTUP OK（", _frames, " 帧无异常）")
		get_tree().quit(0)
	else:
		for p in problems:
			print("[startup] 【问题】", p)
		print("[startup] STARTUP FAILED")
		get_tree().quit(1)
