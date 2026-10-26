extends SceneTree
## 英文模式 UI 文案探针：确认场景里不再残留硬编码中文，
## 且切换语言后延迟绑定的标题/占位符会刷新。
##   godot --headless --path . --script res://tools/probe_lang_ui.gd

var started := false
var done := false
var fails: Array[String] = []

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return done

func _expect(cond: bool, label: String) -> void:
	if not cond:
		fails.append(label)
		print("  FAIL: ", label)

func _has_cjk(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if c >= 0x4E00 and c <= 0x9FFF:
			return true
	return false

func _run() -> void:
	var lang = root.get_node_or_null("L")
	if lang == null:
		print("autoload L missing")
		quit(1)
		done = true
		return
	lang.set_language("en")

	var inv = load("res://scenes/ui/inventory_ui.tscn").instantiate()
	root.add_child(inv)
	await process_frame
	var en_expect := {
		"Panel/Wrap/Root/Cols/Left/CraftRow/ResultWrap/ResultTitle": "Result",
		"Panel/Wrap/Root/Cols/Left/InvTitle": "Inventory",
		"Panel/Wrap/Root/Cols/Right/RecipesTitle": "Recipes",
		"Panel/Wrap/Root/Hint": "Tab/Esc Close",
		"Panel/Wrap/Root/Title": "Crafting",
	}
	for p in en_expect.keys():
		var l := inv.get_node_or_null(p) as Label
		_expect(l != null and l.text == en_expect[p], "en inventory %s = %s (got %s)" % [p, en_expect[p], l.text if l != null else "<null>"])
		_expect(l != null and not _has_cjk(l.text), "no cjk inventory %s" % p)

	var wr = load("res://scenes/ui/writer_ui.tscn").instantiate()
	root.add_child(wr)
	await process_frame
	_expect(wr.line_edit.placeholder_text == lang.t("writer_placeholder"), "writer placeholder en")
	_expect(not _has_cjk(wr.line_edit.placeholder_text), "writer placeholder no cjk")
	_expect(wr.ok_btn.text == "OK", "writer ok en")
	var cancel := wr.get_node("Panel/VBox/Row/CancelBtn") as Button
	_expect(cancel.text == "Cancel", "writer cancel en")

	var chat = load("res://scenes/ui/chat_console.tscn").instantiate()
	root.add_child(chat)
	await process_frame
	_expect(chat.input.placeholder_text == lang.t("chat_hint_mc"), "chat hint en")
	_expect(not _has_cjk(chat.input.placeholder_text), "chat hint no cjk")

	# 语言热切换：已打开的界面要跟着刷新
	lang.set_language("zh")
	_expect(inv.get_node("Panel/Wrap/Root/Cols/Left/InvTitle").text == "物品栏", "inventory refreshes to zh")
	_expect(chat.input.placeholder_text == lang.t("chat_hint_mc"), "chat hint refreshes to zh")
	lang.set_language("en")

	var items = root.get_node_or_null("Items")
	_expect(items != null and items.desc_of("lucky_soy") == "Not catalogued on Wikidot (no object number).", "lucky_soy desc_en")

	print("checks done, fails: ", fails.size())
	print("LANG UI OK" if fails.is_empty() else "LANG UI FAILED")
	quit(0 if fails.is_empty() else 1)
	done = true
