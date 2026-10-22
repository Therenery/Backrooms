extends Node3D
## 墙上记号（预制场景 scenes/props/wall_mark.tscn 的根脚本）。
##
## 变体模式：**几何固定**（一块 0.9×0.9 的薄片），只有**贴图内容**变
## ——符号（arrow_r/x/o/...）和颜色是画进 128×128 图片的。
## 所以薄片烘进场景，贴图由 `apply_symbol()` 在实例化后生成。
##
## 调用方负责贴墙朝向（把本节点的 -Z 对准房间内）。

var symbol := "arrow_r"
var mark_color := Color(1, 1, 1)
var is_chalk := false

func apply_symbol(sym: String, col: Color, kind2: String) -> void:
	symbol = sym
	mark_color = col
	is_chalk = kind2 == "chalk"
	var mi := get_node_or_null("Quad") as MeshInstance3D
	if mi == null:
		return
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# 复用 Props 里的画符号逻辑（_draw_symbol 是 static，可以直接调）
	Props._draw_symbol(img, sym, col, is_chalk)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mi.material_override = mat
