extends CanvasLayer
## 全屏后处理：胶片颗粒 + 暗角 + 很淡的分级。
##
## 单独一层，压在 3D 之上、HUD（CanvasLayer 1）之下，所以不会盖住界面。
## 参数按层从 level.grade 传进来，强度都很低；设置里可以整个关掉。

const SHADER_PATH := "res://scripts/ui/post_fx.gdshader"

var rect: ColorRect
var mat: ShaderMaterial

func _ready() -> void:
	layer = 0
	var sh: Shader = load(SHADER_PATH)
	mat = ShaderMaterial.new()
	mat.shader = sh
	rect = ColorRect.new()
	rect.name = "PostFXRect"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = mat
	add_child(rect)
	visible = Settings.post_fx
	Settings.changed.connect(_on_setting)

func _on_setting(k: String) -> void:
	if k == "post_fx":
		visible = Settings.post_fx

## 用当前层的分级参数刷新。grade 为空（比如菜单里）就保持默认值。
func apply_grade(g: Dictionary) -> void:
	if g.is_empty() or mat == null:
		return
	var tint: Color = g.get("tint", Color.WHITE)
	mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	mat.set_shader_parameter("lift", float(g.get("lift", 0.01)))
	mat.set_shader_parameter("saturation", float(g.get("sat", 0.95)))
	mat.set_shader_parameter("contrast", float(g.get("contrast", 1.04)))
	# 颗粒 / 暗角 / 色差是一整套"低画质录像"的观感，跟"相机要清晰"是反的。
	# 统一压到原来的三成以下：分级（色偏 / 对比 / 饱和）保留——那是调色，
	# 不会把墙面纹理和地上的纸团糊掉。
	mat.set_shader_parameter("grain", float(g.get("grain", 0.018)) * 0.30)
	mat.set_shader_parameter("vignette", float(g.get("vig", 0.14)) * 0.35)
	mat.set_shader_parameter("ca", float(g.get("ca", 0.0)) * 0.20)
