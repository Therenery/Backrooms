extends CanvasLayer
## 交易：B.N.T.G. 用冲压币；M.E.G. / 汤姆 / 城区以物易物为主，冲压币也收。

# 每个 offer: pay [(id,n)] 给商人 -> get [(id,n)] 拿到；free 则免费领取一次。
const TRADES := {
	"bntg": {
		"note_key": "trade_bntg_note",
		"offers": [
			{"pay": [["presses", 3]], "get": [["almond", 1]]},
			{"pay": [["presses", 20]], "get": [["royal", 1]]},
			{"pay": [["presses", 30]], "get": [["super_almond", 1]]},
			{"pay": [["presses", 12]], "get": [["firesalt", 6]]},
			{"pay": [["presses", 25]], "get": [["smiler_spray", 1]]},
			{"pay": [["presses", 8]], "get": [["glowstick", 4]]},
			{"pay": [["presses", 15]], "get": [["cashew", 1]]},
			{"pay": [["presses", 60]], "get": [["level_key", 1, {"level": "random"}]]},
			{"pay": [["royal", 1]], "get": [["presses", 16]]},
			{"pay": [["almond", 2]], "get": [["presses", 5]]},
			{"pay": [["liquid_pain", 1]], "get": [["presses", 14]]},
		],
	},
	"meg": {
		"note_key": "",
		"offers": [
			{"pay": [], "get": [["almond", 1]], "free_key": "trade_free"},
			{"pay": [["ration", 2]], "get": [["almond", 1]]},
			{"pay": [["cloth", 3]], "get": [["bandage", 2]]},
			{"pay": [["plastic", 3], ["electronics", 1]], "get": [["blasting_cap", 2]]},
			{"pay": [["almond", 4]], "get": [["royal", 1]]},
			{"pay": [["glowstick", 2]], "get": [["ration", 1]]},
		],
	},
	"tom": {
		"note_key": "",
		"offers": [
			{"pay": [["almond", 1]], "get": [["ration", 2]]},
			{"pay": [["almond", 2]], "get": [["royal", 1]]},
			{"pay": [["bandage", 1]], "get": [["almond", 1]]},
		],
	},
	"city": {
		"note_key": "",
		"offers": [
			{"pay": [["presses", 5]], "get": [["ration", 2]]},
			{"pay": [["presses", 10]], "get": [["almond", 2]]},
			{"pay": [["almond", 1]], "get": [["presses", 4]]},
			{"pay": [["phone", 1]], "get": [["presses", 60]]},
			{"pay": [["laptop", 1]], "get": [["presses", 120]]},
			{"pay": [["presses", 150]], "get": [["obj93", 1]]},
		],
	},
}

var panel: Control
var trader_name := ""
var current_key := ""
var free_used := {}

func _ready() -> void:
	add_to_group("ui")
	layer = 97
	visible = false
	_build()

func _build() -> void:
	panel = Control.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	add_child(panel)

func open_trade(key: String, npc_name: String) -> void:
	current_key = key
	trader_name = npc_name
	visible = true
	panel.visible = true
	_rebuild()
	_lock(true)
	get_tree().call_group("hud", "cross_visible", false)

func close_all() -> void:
	close_trade()

func close_trade() -> void:
	visible = false
	panel.visible = false
	_lock(false)
	get_tree().call_group("hud", "cross_visible", true)

func is_open() -> bool:
	return panel.visible

func _lock(v: bool) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set_ui_locked(v)

func _rebuild() -> void:
	for c in panel.get_children():
		c.queue_free()
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			close_trade())
	panel.add_child(bg)
	var t: Dictionary = TRADES.get(current_key, {"offers": [], "note_key": ""})
	var wrap := PanelContainer.new()
	wrap.set_anchors_preset(Control.PRESET_CENTER)
	wrap.position = Vector2(-260, -280)
	wrap.custom_minimum_size = Vector2(520, 560)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.12, 0.13)
	sb.border_color = Color(0.6, 0.55, 0.3)
	sb.border_width_bottom = 2
	sb.border_width_top = 2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	wrap.add_theme_stylebox_override("panel", sb)
	panel.add_child(wrap)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	wrap.add_child(root)
	var title := Label.new()
	title.text = L.t("trade_title") + " — " + trader_name
	title.add_theme_font_size_override("font_size", 18)
	root.add_child(title)
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var bal := Label.new()
	bal.text = "⬤ " + L.t("hud_presses") + ": " + str(p.count_item("presses"))
	bal.modulate = Color(0.95, 0.75, 1.0)
	root.add_child(bal)
	if str(t.get("note_key", "")) != "":
		var note := Label.new()
		note.text = L.t(str(t["note_key"]))
		note.add_theme_font_size_override("font_size", 11)
		note.modulate = Color(0.75, 0.7, 0.55)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD
		root.add_child(note)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 380)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	for i in range(t["offers"].size()):
		var o: Dictionary = t["offers"][i]
		list.add_child(_offer_row(o, i, p))
	var close := Button.new()
	close.text = L.t("close")
	close.pressed.connect(close_trade)
	root.add_child(close)

func _offer_row(o: Dictionary, idx: int, p) -> PanelContainer:
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.18, 0.18, 0.19)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	row.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	row.add_child(h)
	var txt := VBoxContainer.new()
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(txt)
	var is_free: bool = o.get("pay", []).is_empty()
	var pay_l := Label.new()
	if is_free:
		pay_l.text = L.t(str(o.get("free_key", "trade_free")))
		pay_l.modulate = Color(0.7, 1.0, 0.7)
	else:
		var parts := PackedStringArray()
		for pay in o["pay"]:
			parts.append(Items.name_of(pay[0]) + " ×" + str(pay[1]))
		pay_l.text = L.t("trade_offer_pay") + ": " + " + ".join(parts)
	txt.add_child(pay_l)
	var get_parts := PackedStringArray()
	for g in o["get"]:
		var nm := Items.name_of(g[0])
		if g.size() > 2 and typeof(g[2]) == TYPE_DICTIONARY and str(g[2].get("level", "")) == "random":
			nm += "(?)"
		get_parts.append(nm + (" ×" + str(g[1]) if int(g[1]) > 1 else ""))
	var get_l := Label.new()
	get_l.text = "→ " + L.t("trade_offer_get") + ": " + " + ".join(get_parts)
	get_l.modulate = Color(0.85, 0.95, 0.8)
	txt.add_child(get_l)
	var btn := Button.new()
	btn.text = L.t("trade_button")
	btn.custom_minimum_size = Vector2(90, 34)
	var affordable := _can_afford(o, p)
	if is_free and free_used.get(current_key + str(idx), false):
		affordable = false
	btn.disabled = not affordable
	if not affordable:
		btn.text = L.t("trade_cant")
	var oo := o
	var i2 := idx
	btn.pressed.connect(func(): _do_trade(oo, i2))
	h.add_child(btn)
	return row

func _can_afford(o: Dictionary, p) -> bool:
	for pay in o.get("pay", []):
		if p.count_item(pay[0]) < int(pay[1]):
			return false
	return true

func _do_trade(o: Dictionary, idx: int) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if not _can_afford(o, p):
		return
	if o.get("pay", []).is_empty():
		if free_used.get(current_key + str(idx), false):
			return
		free_used[current_key + str(idx)] = true
	for pay in o.get("pay", []):
		p.take_item(pay[0], int(pay[1]))
	for g in o["get"]:
		var meta := {}
		if g.size() > 2 and typeof(g[2]) == TYPE_DICTIONARY and str(g[2].get("level", "")) == "random":
			var pool := Levels.all_ids(false)
			meta = {"level": pool[randi() % pool.size()]}
		p.give(g[0], int(g[1]), meta)
	Game.msg(L.t("trade_thanks"), Color(0.85, 1.0, 0.75))
	_rebuild()
