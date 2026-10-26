extends SceneTree
## 复现 --join/首帧进局的竞态：主场景刚 _ready、延迟 UI 还没建时直接进游戏。
##   godot --headless --path . --script res://tools/probe_deferred_ui.gd

var stage := 0
var main: Node
var frames := 0

func _process(_d: float) -> bool:
	frames += 1
	if stage == 0:
		stage = 1
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		# 同一帧内进局：_build_rest_ui_later 还排在 deferred 队列里
		main._enter_game("L0")
		return false
	if stage == 1 and frames > 30:
		stage = 2
		var ok := true
		for name in ["tutorial", "chat_ui", "inventory_ui", "writer_ui", "computer_ui", "trade_ui"]:
			var v = main.get(name)
			if v == null:
				print("  FAIL: ", name, " is null")
				ok = false
		print("tutorial nodes: ", main.tutorial != null)
		print("DEFERRED UI OK" if ok else "DEFERRED UI FAILED")
		quit(0 if ok else 1)
		return true
	return false
