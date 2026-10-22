extends Control
## 左下角状态区：图标 + 九宫格血条 + 右侧数值。
##
## 布局（每行 20px，四行共 86px，占 720p 屏高约 12%）：
##   [图标 22] 6px [九宫格条 132x14] 6px [数值 34]
##
## 条的做法：
##   底  = rpg_barBack_horizontalMid（NinePatchRect，四边各切 6px）
##   填充 = 左端盖 rpg_barRed_horizontalLeft + 中段 rpg_barRed_horizontalMid
##          （NinePatchRect）+ 右端盖 rpg_barRed_horizontalRight
##   填充宽度按比例裁，短到放不下端盖时只画中段。

const Icons := preload("res://scripts/ui/ui_icons.gd")

const ROW_H := 20.0
const ROW_GAP := 2.0
const ICON_PX := 22.0
const BAR_W := 132.0
const BAR_H := 14.0
const VALUE_W := 34.0
const GAP := 6.0
const CAP_W := 7.0
const PATCH := 6

## key, 图标键, 颜色
const SPECS := [
	["hp", "status_life", Color(0.86, 0.26, 0.26)],
	["hunger", "status_hunger", Color(0.92, 0.66, 0.24)],
	["sanity", "status_sanity", Color(0.64, 0.50, 0.96)],
	["stamina", "status_stamina", Color(0.32, 0.82, 0.86)],
]

## key -> {fill, cap_l, cap_r, mid, value, color}
var rows := {}
var _tint_shader: Shader

## Kenney 的 barRed 本身是橙红色。直接把 modulate 乘上状态色会串色
## （青色乘橙色会变成橄榄绿），所以用一个小 shader 只取贴图的形状与透明度，
## 颜色完全由 tint 决定 —— 这样四条能分别是红/橙/紫/青，又仍然用 rpg_barRed_* 的切片。
func _tint_mat(col: Color) -> ShaderMaterial:
	if _tint_shader == null:
		_tint_shader = Shader.new()
		_tint_shader.code = """shader_type canvas_item;
uniform vec4 tint : source_color = vec4(1.0);
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	COLOR = vec4(tint.rgb, c.a);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _tint_shader
	m.set_shader_parameter("tint", col)
	return m

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(ICON_PX + GAP + BAR_W + GAP + VALUE_W,
		SPECS.size() * ROW_H + (SPECS.size() - 1) * ROW_GAP)
	size = custom_minimum_size
	var y := 0.0
	for spec in SPECS:
		_build_row(str(spec[0]), str(spec[1]), spec[2], y)
		y += ROW_H + ROW_GAP

func _build_row(key: String, icon_key: String, col: Color, y: float) -> void:
	var ic := Icons.make_game_icon(icon_key, ICON_PX, col)
	ic.position = Vector2(0, y + (ROW_H - ICON_PX) * 0.5)
	add_child(ic)
	# TextureRect 进树后会被贴图原始尺寸（256px）撑大，必须在 add_child 之后再定尺寸
	ic.size = Vector2(ICON_PX, ICON_PX)

	# 底条
	var back := NinePatchRect.new()
	back.name = "Back_" + key
	back.texture = Icons.tex(Icons.BAR_BACK)
	back.patch_margin_left = PATCH
	back.patch_margin_right = PATCH
	back.patch_margin_top = PATCH
	back.patch_margin_bottom = PATCH
	back.position = Vector2(ICON_PX + GAP, y + (ROW_H - BAR_H) * 0.5)
	back.size = Vector2(BAR_W, BAR_H)
	back.modulate = Color(1, 1, 1, 0.55)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)

	# 填充层（自己裁宽度，子节点按像素摆）
	var fill := Control.new()
	fill.name = "Fill_" + key
	fill.position = back.position
	fill.size = Vector2(BAR_W, BAR_H)
	fill.clip_contents = true
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fill)

	var cap_l := TextureRect.new()
	cap_l.name = "CapL"
	cap_l.texture = Icons.tex(Icons.BAR_RED_LEFT)
	cap_l.position = Vector2.ZERO
	cap_l.material = _tint_mat(col)
	cap_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_child(cap_l)
	cap_l.size = Vector2(CAP_W, BAR_H)

	var mid := NinePatchRect.new()
	mid.name = "Mid"
	mid.texture = Icons.tex(Icons.BAR_RED_MID)
	mid.patch_margin_left = 4
	mid.patch_margin_right = 4
	mid.patch_margin_top = 6
	mid.patch_margin_bottom = 6
	mid.position = Vector2(CAP_W, 0)
	mid.size = Vector2(BAR_W - CAP_W * 2.0, BAR_H)
	mid.material = _tint_mat(col)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_child(mid)

	var cap_r := TextureRect.new()
	cap_r.name = "CapR"
	cap_r.texture = Icons.tex(Icons.BAR_RED_RIGHT)
	cap_r.position = Vector2(BAR_W - CAP_W, 0)
	cap_r.material = _tint_mat(col)
	cap_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_child(cap_r)
	cap_r.size = Vector2(CAP_W, BAR_H)

	# 数值（小字号，条右侧）
	var v := Label.new()
	v.name = "Value_" + key
	v.text = "100"
	v.position = Vector2(ICON_PX + GAP + BAR_W + GAP, y)
	v.size = Vector2(VALUE_W, ROW_H)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	v.add_theme_font_size_override("font_size", 10)
	v.add_theme_color_override("font_color", Color(1, 1, 1, 0.82))
	v.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	v.add_theme_constant_override("outline_size", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)

	rows[key] = {"fill": fill, "cap_l": cap_l, "cap_r": cap_r, "mid": mid,
		"value": v, "color": col}

## ratio 0..1；text 是显示在右侧的数值文本。
func set_values(key: String, ratio: float, text: String) -> void:
	var r: Dictionary = rows.get(key, {})
	if r.is_empty():
		return
	var w: float = clampf(ratio, 0.0, 1.0) * BAR_W
	var fill: Control = r["fill"]
	fill.size = Vector2(w, BAR_H)
	var caps: bool = w >= CAP_W * 2.0 + 2.0
	(r["cap_l"] as Control).visible = caps
	(r["cap_r"] as Control).visible = caps
	(r["cap_r"] as Control).position.x = w - CAP_W
	var mid: NinePatchRect = r["mid"]
	mid.position.x = CAP_W if caps else 0.0
	mid.size.x = maxf(w - (CAP_W * 2.0 if caps else 0.0), 2.0)
	mid.visible = w >= 2.0
	(r["value"] as Label).text = text
