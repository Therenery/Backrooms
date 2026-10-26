extends SceneTree
## 临时工具：把每层的光照/曝光参数导成表，配平用。用完即删。

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var db = root.get_node_or_null("Levels")
	var ids: Array = db.all_ids(true, true)
	print("id,builder,ambient,floor,exposure,light_chance,light_e,light_mult,fog_r,fog_g,fog_b,fog_d,flags")
	for id in ids:
		var d: Dictionary = db.get_def(str(id))
		if d.is_empty():
			continue
		var fog: Color = d.get("fog", Color(0, 0, 0))
		var flags: Array = []
		for k in ["outdoor", "no_volfog", "no_ceil", "toon", "bias_floor"]:
			if d.has(k):
				flags.append(k)
		print("%s,%s,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.3f,%s" % [
			str(id), str(d.get("builder", "?")),
			float(d.get("ambient", -1.0)), float(d.get("ambient_floor", -1.0)),
			float(d.get("exposure", -1.0)), float(d.get("light_chance", -1.0)),
			float(d.get("light_e", -1.0)), float(d.get("light_mult", 1.0)),
			fog.r, fog.g, fog.b, float(d.get("fog_d", -1.0)), "+".join(flags)])
	quit(0)
	return true
