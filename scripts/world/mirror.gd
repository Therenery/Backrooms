extends Node3D
## 平面镜。
##
## 做法：在 SubViewport 里放一台镜像相机，位置和朝向都按镜面平面对称。
## 镜面上的点在主相机和镜像相机里的屏幕坐标相同，所以镜面材质直接拿
## 主相机的 SCREEN_UV 采样镜像纹理，不需要额外的投影矩阵。
##
## 成本：一面镜子一次完整场景渲染。所以只在玩家靠近且看向镜子时更新，
## 其余时间关掉 SubViewport；分辨率跟着画质档位走。
## 同一层最多放两面真镜子，其余镜子仍走普通模型。

const MDB := preload("res://scripts/world/models.gd")
const SHADER := preload("res://scripts/world/mirror.gdshader")

## 镜面单独占一个渲染层，镜像相机把它排除掉，避免镜子里照镜子。
const SURFACE_LAYER := 19

## 超过这个距离就不再更新，保留最后一帧。
@export var max_distance := 16.0
## 相机朝向与"指向镜子"的夹角余弦低于这个值就不更新。
@export var facing_min := 0.25

var _vp: SubViewport
var _cam: Camera3D
var _surface: MeshInstance3D
var _mat: ShaderMaterial
var _on := false
var _quad_w := 0.0
var _quad_h := 0.0

## 建一面镜子。name 是 ModelsDB 里的逻辑名（目前只有 prop_mirror），
## pos/yaw 和普通模型一致；返回的节点直接 add_child 到层级里。
static func create(name: String, pos: Vector3, yaw := NAN) -> Node3D:
	var info: Dictionary = MDB.spawn(name)
	if info["node"] == null:
		return null
	var holder := Node3D.new()
	holder.name = "Mirror"
	holder.set_script(load("res://scripts/world/mirror.gd"))
	holder.set_meta("mirror_aabb", info["aabb"])
	holder.position = pos
	holder.rotation.y = yaw if not is_nan(yaw) else 0.0
	holder.add_child(info["node"])
	return holder

func _ready() -> void:
	var box: AABB = get_meta("mirror_aabb", AABB())
	if box.size == Vector3.ZERO:
		return
	# 镜子自身的网格挪到单独渲染层，镜像相机不拍它。
	# 否则镜面里会映出镜子自己的背板，变成一条黑带。
	for c in get_children():
		_set_layer_recursive(c)
	_build_surface(box)
	_build_viewport()
	set_process(true)

func _set_layer_recursive(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).layers = 1 << SURFACE_LAYER
	for c in n.get_children():
		_set_layer_recursive(c)

func _build_surface(box: AABB) -> void:
	# 镜面只覆盖中间一块，四周留给模型自带的边框。
	var quad := QuadMesh.new()
	quad.size = Vector2(box.size.x * 0.84, box.size.y * 0.80)
	_quad_w = quad.size.x
	_quad_h = quad.size.y
	_surface = MeshInstance3D.new()
	_surface.name = "Reflection"
	_surface.mesh = quad
	_surface.position = Vector3(box.get_center().x, box.get_center().y, box.end.z + 0.0015)
	_surface.layers = 1 << SURFACE_LAYER
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_surface.material_override = _mat
	add_child(_surface)

func _build_viewport() -> void:
	_vp = SubViewport.new()
	_vp.name = "MirrorViewport"
	# 分辨率跟着画质档位走：低 256、中 384、高 512、极高 768。
	var res: int = [256, 384, 512, 768][clampi(Settings.quality, 0, 3)]
	_vp.size = Vector2i(res, res)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.transparent_bg = false
	_vp.disable_3d = false
	# 显式共享主视口的世界：SubViewport 默认会自己建一个空世界，
	# 镜像相机就什么都拍不到。
	_vp.world_3d = get_viewport().world_3d
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.name = "MirrorCam"
	_cam.cull_mask = 0xFFFFF & ~(1 << SURFACE_LAYER)
	_vp.add_child(_cam)
	_cam.current = true
	_mat.set_shader_parameter("mirror_tex", _vp.get_texture())

func _process(_delta: float) -> void:
	if _vp == null or _cam == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var n := global_transform.basis.z.normalized()
	var mp := global_position
	var cp := cam.global_position
	# 玩家必须在镜子正面（法线一侧），否则看到的是镜子背面。
	var side := n.dot(cp - mp)
	var to_mirror := (mp - cp)
	var dist := to_mirror.length()
	var facing := (-cam.global_transform.basis.z).dot(to_mirror / maxf(dist, 0.001))
	var want := side > 0.0 and dist <= max_distance and facing >= facing_min
	_set_active(want)
	if want:
		_update_camera(cam, n, mp, side)

func _set_active(on: bool) -> void:
	if on == _on:
		return
	_on = on
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

## 镜像相机：位置沿法线翻到镜子另一侧，朝向按法线反射。
## near 推到镜面平面，把镜子背后的墙裁掉。
func _update_camera(cam: Camera3D, n: Vector3, mp: Vector3, side: float) -> void:
	var cp := cam.global_transform.origin
	var mirror_pos := cp - 2.0 * side * n
	var f := -cam.global_transform.basis.z
	var u := cam.global_transform.basis.y
	var mf := (f - 2.0 * n.dot(f) * n).normalized()
	var mu := (u - 2.0 * n.dot(u) * n).normalized()
	_cam.global_position = mirror_pos
	if absf(mf.dot(mu)) > 0.99:
		mu = n
	_cam.look_at(mirror_pos + mf, mu)
	_cam.fov = cam.fov
	_cam.near = maxf(side + 0.03, 0.05)
	_update_uvs()

## 把镜面四个角投影到镜像相机的裁剪空间，换算成纹理 UV 传给材质。
## 顶点着色器拿不到可靠的世界矩阵，就在 CPU 上算好，片元里按 Quad UV 插值。
func _update_uvs() -> void:
	if _surface == null or _quad_w <= 0.0:
		return
	var vp := _cam.get_camera_projection() * Projection(_cam.get_camera_transform().affine_inverse())
	var xf := _surface.global_transform
	var hw := _quad_w * 0.5
	var hh := _quad_h * 0.5
	var corners := [
		xf * Vector3(-hw, hh, 0.0),   # 左上
		xf * Vector3(hw, hh, 0.0),    # 右上
		xf * Vector3(-hw, -hh, 0.0),  # 左下
		xf * Vector3(hw, -hh, 0.0),   # 右下
	]
	var keys := ["uv_tl", "uv_tr", "uv_bl", "uv_br"]
	for i in range(4):
		var p: Vector3 = corners[i]
		var clip: Vector4 = vp * Vector4(p.x, p.y, p.z, 1.0)
		var w := maxf(absf(clip.w), 0.0001)
		var uv := Vector2(clip.x / w * 0.5 + 0.5, 0.5 - clip.y / w * 0.5)
		_mat.set_shader_parameter(keys[i], uv)
