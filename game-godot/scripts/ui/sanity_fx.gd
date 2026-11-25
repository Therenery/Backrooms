extends CanvasLayer
## 低理智全屏后处理：UV 波动 + 色差 + 暗角脉动，强度随理智线性上升。
##
## 层级关系：3D 世界 < post_fx(0) < 本层(1) < HUD(10) < 菜单(100)。
## 效果要盖住 3D 画面；HUD 文字不能被扭花；菜单要在最上面照常可点。
##
## 独立成层、不碰 post_fx.gd：那边是另一个 agent 在写的胶片颗粒/暗角，
## 职责是"画面质感"，这边是"理智反馈"，强度曲线和开关也各自独立。
##
## 开关存 user://fx.cfg。不放 settings.cfg 是因为 settings.gd 的
## save_cfg 是整文件重写，自建的 key 会被它抹掉。

const SHADER := preload("res://scripts/ui/sanity_fx.gdshader")
const CFG_PATH := "user://fx.cfg"

## 强度上限。0.72 时色差约 6 屏幕千分比、UV 摆动约 8/1000——
## 明显能感觉到画面在发毛，但走路、瞄准、读字都不受影响。
const STRENGTH_MAX := 0.72

var rect: ColorRect
var mat: ShaderMaterial
var enabled := true

func _ready() -> void:
	add_to_group("sanity_fx")
	layer = 1
	# ALWAYS：开关在暂停菜单里，世界停着也要能点
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = _load_enabled()
	mat = ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("strength", 0.0)
	rect = ColorRect.new()
	rect.name = "SanityPost"
	rect.material = mat
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rect)
	Game.stat_changed.connect(_refresh)
	Game.mode_changed.connect(_refresh)
	Settings.changed.connect(func(_k: String): _refresh())
	_refresh()

func set_enabled(v: bool) -> void:
	enabled = v
	var c := ConfigFile.new()
	c.set_value("fx", "sanity_fx", v)
	c.save(CFG_PATH)
	_refresh()

func _load_enabled() -> bool:
	var c := ConfigFile.new()
	if c.load(CFG_PATH) == OK:
		return bool(c.get_value("fx", "sanity_fx", true))
	return true

## 理智 40 以下开始起效，0 时到上限，线性。
## 理智健康时整层隐藏：全屏 blit 不便宜，没效果可看就别烧 GPU。
func _refresh() -> void:
	var in_game: bool = Game.in_game
	# 创造/旁观（作弊）模式关掉整套低理智特效：探图、拍素材时画面要干净。
	var plain: bool = Game.is_creative() or Game.is_spectator()
	var on := enabled and in_game and not plain and Game.sanity < 40.0
	rect.visible = on
	if not on:
		return
	var s := clampf((40.0 - Game.sanity) / 40.0, 0.0, 1.0)
	mat.set_shader_parameter("strength", s * STRENGTH_MAX)
