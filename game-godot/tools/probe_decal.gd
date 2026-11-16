extends SceneTree
## 检查贴花贴图能否加载
func _initialize() -> void:
	var ids := ["Leaking001", "Leaking003", "Leaking005", "Leaking007", "Leaking009",
		"Leaking011A", "Leaking012B", "Leaking014A", "Leaking016B", "Leaking018C"]
	var ok := 0
	for id in ids:
		var p := "res://assets/textures/decals/" + str(id) + "/color.png"
		var ex := ResourceLoader.exists(p)
		var t = load(p) if ex else null
		var sz := "-"
		if t != null:
			sz = str(t.get_size())
			ok += 1
		print(id, " exists=", ex, " tex=", sz)
	print("LOADED ", ok, "/", ids.size())
	quit()
