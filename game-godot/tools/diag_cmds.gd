extends SceneTree
## 聊天命令解析自检（无头模式，不依赖主场景）。
## godot --headless --path . --script res://tools/diag_cmds.gd
##
## 只测纯函数：层级名规范化、坐标解析（含 ~ 相对坐标）、命令表完整性。
## 这些是最容易出错、也最该被测的部分。

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true

	# 把 chat_console 当普通脚本加载，只调它的静态/纯函数部分
	var ChatScript = load("res://scripts/ui/chat_console.gd")
	var chat = ChatScript.new()

	print("== 层级名规范化 ==")
	var cases := {"0": "L0", "4": "L4", "L4": "L4", "l4": "L4",
		"hub": "HUB", "!": "LEX", "run": "LEX", "999": "", "L99": ""}
	var bad := 0
	for raw in cases.keys():
		var want: String = str(cases[raw])
		var got: String = str(chat._norm_level(str(raw)))
		var mark := "OK " if got == want else "【错】"
		if got != want:
			bad += 1
		print("  %s %-6s -> %-4s (期望 %s)" % [mark, str(raw), got if got != "" else "无效", want if want != "" else "无效"])

	print("== 坐标解析（基准 10, 2, 30）==")
	var base := Vector3(10, 2, 30)
	var ccases := [
		{"in": ["12", "3", "40"], "want": Vector3(12, 3, 40)},
		{"in": ["~", "~", "~"], "want": Vector3(10, 2, 30)},
		{"in": ["~5", "~2", "~-3"], "want": Vector3(15, 4, 27)},
		{"in": ["1", "2"], "want": null},
		{"in": ["abc", "1", "2"], "want": null},
	]
	for c in ccases:
		var arr: Array = c["in"]
		var v = chat._parse_coords(arr, base)
		var want = c["want"]
		var good := false
		if want == null:
			good = v == null
		elif v != null:
			good = (v as Vector3).distance_to(want as Vector3) < 0.01
		if not good:
			bad += 1
		print("  %s %-22s -> %s" % ["OK " if good else "【错】", str(arr),
			"拒绝" if v == null else str((v as Vector3).round())])

	print("== /tp 参数判定（已先剥离选择器，模拟 _cmd_tp 的真实流程）==")
	# _cmd_tp 会先把开头的 @s/@p/@a/@r 剥掉，所以这里也剥
	var probes := [
		{"in": ["@s", "L4"], "want_level": "L4", "want_coords": []},
		{"in": ["L4"], "want_level": "L4", "want_coords": []},
		{"in": ["@s", "L4", "12", "3", "40"], "want_level": "L4", "want_coords": ["12", "3", "40"]},
		{"in": ["@s", "12", "3", "40"], "want_level": "", "want_coords": ["12", "3", "40"]},
		{"in": ["12", "3", "40"], "want_level": "", "want_coords": ["12", "3", "40"]},
		{"in": ["@a", "L5"], "want_level": "L5", "want_coords": []},
		{"in": ["@s", "4"], "want_level": "L4", "want_coords": []},
		{"in": ["@s", "L4", "~", "~5", "~"], "want_level": "L4", "want_coords": ["~", "~5", "~"]},
	]
	for p in probes:
		var a: Array = (p["in"] as Array).duplicate()
		# 剥选择器
		if not a.is_empty() and str(a[0]).begins_with("@"):
			a.remove_at(0)
		var lid := ""
		if not a.is_empty():
			var maybe := str(chat._norm_level(str(a[0])))
			var tok := str(a[0])
			var is_lv := tok.begins_with("L") or tok.to_upper() == "HUB" \
				or (tok.is_valid_int() and int(tok) >= 0 and int(tok) <= 9999 and a.size() <= 1)
			if maybe != "" and is_lv:
				lid = maybe
				a.remove_at(0)
		var coords: Array = a
		var wl: String = str(p["want_level"])
		var wc: Array = p["want_coords"]
		var good := lid == wl and str(coords) == str(wc)
		if not good:
			bad += 1
		print("  %s %-34s -> 层级=%-4s 坐标=%s" % ["OK " if good else "【错】",
			str(p["in"]), lid if lid != "" else "（不变）", coords if not coords.is_empty() else "（不变）"])

	print("== 选择器解析 ==")
	var sels := {"@s": 1, "@p": 1, "@a": 1, "@r": 1, "": 1}
	for s in sels.keys():
		var r: Array = chat._resolve(str(s))
		var n := r.size()
		print("  %-4s -> %d 个目标%s" % [str(s) if str(s) != "" else "(空)", n,
			"（无玩家时正常）" if n == 0 else ""])

	print("== 命令表 ==")
	var cmds = chat.CMDS
	var required := ["help", "tp", "gamemode", "difficulty", "give", "level",
		"summon", "heal", "feed", "sanity", "clear", "kill", "pos", "spawn",
		"seed", "time", "levels", "list", "kick", "lang"]
	var missing: Array = []
	for r in required:
		if not cmds.has(r):
			missing.append(r)
	if not missing.is_empty():
		bad += missing.size()
		print("  【缺少命令】", missing)
	else:
		print("  OK  %d 个命令齐全" % cmds.size())

	chat.free()
	print("== 结果：", "全部通过" if bad == 0 else "%d 项出错" % bad, "==")
	quit(0 if bad == 0 else 1)
	return true
