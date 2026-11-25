extends SceneTree
## 分块状态表存档往返探针。
##
## 查的是两件事：
##   1) 柜子里存了东西（uid -> {used, items}）时，读档后东西还在不在。
##      以前存档只写 uid 字符串，内容整个丢掉：读档后柜子变成空壳，
##      玩家放进去的货全没了。
##   2) 老存档（只有 uid 字符串）还能不能读出来。
##
## 用法：godot --headless --path . --script res://tools/probe_save_state.gd

var _fails := 0


func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		_fails += 1


func _process(_d: float) -> bool:
	var saves = root.get_node_or_null("Saves")
	if saves == null:
		print("NO_SAVES")
		quit(1)
		return true

	# 1) 柜子存了东西：往返后内容要一字不差
	var table := {
		"L0": {
			17592186044416: {"used": true, "items": [{"id": "almond", "n": 2}, null, {"id": "cloth", "n": 1}]},
			17592186044417: true,
			17592186044418: {"used": false, "items": []},
		},
		"L1": {12345: true},
	}
	var blob: Dictionary = saves._uid_state_to_json(table)
	# 真的走一遍 JSON：存档里就是文本，精度问题会在这里露出来
	var text := JSON.stringify(blob)
	var parsed = JSON.parse_string(text)
	var back: Dictionary = saves._uid_state_from_json(parsed)
	_ok(back == table, "新格式往返一致")
	if back != table:
		print("   期望 ", table)
		print("   实得 ", back)

	# 2) 老存档：只有 uid 字符串，读出来还是"处理过"
	var legacy := {"L0": ["17592186044416", "17592186044417"], "L1": ["12345"]}
	var lback: Dictionary = saves._uid_state_from_json(legacy)
	var expect := {"L0": {17592186044416: true, 17592186044417: true}, "L1": {12345: true}}
	_ok(lback == expect, "老存档仍读得出")

	# 3) 大 uid 不能丢精度（分块 uid 在 2^44 以上）
	var big := (1 << 44) | (12345 << 28) | (678 << 12) | 7
	var b2: Dictionary = saves._uid_state_from_json(
		saves._uid_state_to_json({"L0": {big: true}}))
	var keys: Array = b2.get("L0", {}).keys()
	_ok(keys.size() == 1 and int(keys[0]) == big, "大 uid 不丢精度")

	# 4) 排序键：条目有字符串也有字典，排序不能报错
	var sorted_ok := true
	for lid in blob.keys():
		var arr: Array = blob[lid]
		for i in range(arr.size() - 1):
			var k1 := str(arr[i].get("uid", "")) if arr[i] is Dictionary else str(arr[i])
			var k2 := str(arr[i + 1].get("uid", "")) if arr[i + 1] is Dictionary else str(arr[i + 1])
			if k1 > k2:
				sorted_ok = false
	_ok(sorted_ok, "条目按 uid 排好序")

	print("")
	print("PROBE save_state %s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
	return true
