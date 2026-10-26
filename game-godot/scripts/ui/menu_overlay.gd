extends CanvasLayer
class_name MenuOverlay
## 全屏叠加层（只挂主菜单）：扫描线、平移噪点、径向暗角。
## 纯视觉装饰，所有输入穿透（mouse_filter = MOUSE_FILTER_IGNORE）。
const SCANLINE_SHADER_CODE := """shader_type canvas_item;
render_mode unshaded;
uniform float viewport_height = 720.0;
void fragment() {
	float vh = (SCREEN_PIXEL_SIZE.y > 0.0) ? (1.0 / SCREEN_PIXEL_SIZE.y) : viewport_height;
	float line_pos = fract(SCREEN_UV.y * vh / 4.0);
	if (line_pos < (1.0 / 4.0)) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.07);
	} else {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	}
}
"""
var _noise_rect: TextureRect
var _timer: Timer
func _init() -> void:
	layer = 101
	name = "MenuOverlay"
func _ready() -> void:
	# 1. 噪点层：NoiseTexture2D (FastNoiseLite freq 0.85) + 每 0.15 秒随机平移 3%
	var fnl := FastNoiseLite.new()
	fnl.frequency = 0.85
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var noise_tex := NoiseTexture2D.new()
	noise_tex.width = 160
	noise_tex.height = 160
	noise_tex.seamless = true
	noise_tex.noise = fnl
	_noise_rect = TextureRect.new()
	_noise_rect.name = "NoiseLayer"
	_noise_rect.texture = noise_tex
	_noise_rect.stretch_mode = TextureRect.STRETCH_TILE
	_noise_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_noise_rect.offset_left = -80
	_noise_rect.offset_right = 80
	_noise_rect.offset_top = -80
	_noise_rect.offset_bottom = 80
	_noise_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_noise_rect.modulate = Color(1, 1, 1, 0.05)
	add_child(_noise_rect)
	# 2. 扫描线层：ColorRect + ShaderMaterial (fract(SCREEN_UV.y * viewport_height / 3.0))
	var scanline_mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = SCANLINE_SHADER_CODE
	scanline_mat.shader = shader
	var scanline_rect := ColorRect.new()
	scanline_rect.name = "ScanlineLayer"
	scanline_rect.material = scanline_mat
	scanline_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	scanline_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scanline_rect)
	# 3. 暗角层：GradientTexture2D (radial, 中心透明 34%, 边缘黑 88%)
	var grad := Gradient.new()
	# 暗角原来是 0.88，而主菜单整列都排在左边——正好落进最黑的那一圈，
	# 标题、按钮、遥测全被压到快看不见。现在压到 0.42，中心也往左挪，
	# 让内容区落在透明带里，只保留画面边缘的收束感。
	grad.offsets = PackedFloat32Array([0.0, 0.46, 1.0])
	grad.colors = PackedColorArray([
		Color(0, 0, 0, 0),
		Color(0, 0, 0, 0),
		Color(0, 0, 0, 0.42),
	])
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill = GradientTexture2D.FILL_RADIAL
	grad_tex.fill_from = Vector2(0.38, 0.46)
	grad_tex.fill_to = Vector2(0.95, 0.95)
	var vig_rect := TextureRect.new()
	vig_rect.name = "VignetteLayer"
	vig_rect.texture = grad_tex
	vig_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vig_rect.stretch_mode = TextureRect.STRETCH_SCALE
	vig_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vig_rect)
	# 噪点平移定时器 (每 0.15 秒随机平移 3%)
	_timer = Timer.new()
	_timer.name = "NoiseShiftTimer"
	_timer.wait_time = 0.15
	_timer.autostart = true
	_timer.one_shot = false
	_timer.timeout.connect(_on_noise_shift)
	add_child(_timer)
func _on_noise_shift() -> void:
	if not visible or _noise_rect == null:
		return
	var vp_size := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280, 720)
	var ox := randf_range(-0.03, 0.03) * vp_size.x
	var oy := randf_range(-0.03, 0.03) * vp_size.y
	_noise_rect.position = Vector2(-80.0 + ox, -80.0 + oy)
