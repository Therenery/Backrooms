extends SceneTree
## 物品图标离线渲染器：用引擎里的 PBR 光照把程序化 3D 小模型渲染成透明底 PNG。
##
## 用法（Windows 侧 Godot，非 headless——headless 没有渲染上下文）：
##   Godot_v4.7.2-stable_mono_win64_console.exe --path <项目> \
##       --script res://tools/render_item_icons.gd
##
## 输出：assets/ui/icons/realistic/item_<key>.png（512 渲染 → 256 输出）
## 说明：模型全部用 Godot 图元拼装，不依赖外部模型；贴图只用项目里已有的
##       纸张 / 金属 PBR，保证和游戏本体的写实材质一致。

const OUT_DIR := "res://assets/ui/icons/realistic"
const PAPER_TEX := "res://assets/textures/paper/l0_paper_diff_1k.jpg"
const RUST_TEX := "res://assets/textures/green_metal_rust_diff_1k.jpg"
const WOOD_TEX := "res://assets/textures/wood/albedo.png"
const WOOL_TEX := "res://assets/textures/poly_wool_herringbone_diff_1k.jpg"

const ICONS := [
	"water", "food", "bandage", "pills", "flashlight", "battery", "key",
	"gas_mask", "rope", "crowbar", "extinguisher", "paper", "camera",
	"walkie_talkie", "toxic_gas", "steel_door", "skull",
	"materials", "cloth", "knife", "clock", "backpack", "coin", "almond",
]

var _t := 0.0
var _stage := 0
var _idx := 0
var _busy := false
var _vp: SubViewport
var _cam: Camera3D
var _holder: Node3D
var _cur := ""
var _aabb := AABB()
var _mats := {}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_vp = SubViewport.new()
	_vp.size = Vector2i(512, 512)
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	_cam = Camera3D.new()
	_cam.fov = 30.0
	_cam.near = 0.05
	_cam.far = 40.0
	_vp.add_child(_cam)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.52, 0.56, 0.62)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.4
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-46, -34, 0)
	key.light_color = Color(1.0, 0.96, 0.90)
	key.light_energy = 2.4
	key.shadow_enabled = true
	key.shadow_bias = 0.02
	_vp.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-12, 128, 0)
	fill.light_color = Color(0.62, 0.74, 1.0)
	fill.light_energy = 0.55
	_vp.add_child(fill)

	var rim := OmniLight3D.new()
	rim.position = Vector3(-1.3, 0.9, -1.4)
	rim.light_color = Color(1.0, 0.82, 0.60)
	rim.light_energy = 2.6
	rim.omni_range = 6.0
	_vp.add_child(rim)

	_holder = Node3D.new()
	_vp.add_child(_holder)
	print("ICON_RENDER start, out=", ProjectSettings.globalize_path(OUT_DIR))

func _process(d: float) -> bool:
	_t += d
	if _busy:
		return false
	match _stage:
		0:
			if _idx >= ICONS.size():
				print("ICON_RENDER done")
				return true
			_cur = ICONS[_idx]
			for c in _holder.get_children():
				_holder.remove_child(c)
				c.queue_free()
			_holder.position = Vector3.ZERO
			_holder.rotation = Vector3.ZERO
			_holder.add_child(_build_icon(_cur))
			_aabb = _local_aabb(_holder)
			var center := _aabb.get_center()
			_holder.position = -center
			var radius: float = maxf(_aabb.size.length() * 0.5, 0.05)
			var dist: float = radius / sin(deg_to_rad(_cam.fov * 0.5)) * 0.92
			var dir := Vector3(0.82, 0.52, 1.55).normalized()
			_cam.look_at_from_position(dir * dist, Vector3.ZERO, Vector3.UP)
			_stage = 1
		1:
			_stage = 2
		2:
			_stage = 3
		3:
			_busy = true
			_render_one()
	return false

func _render_one() -> void:
	await RenderingServer.frame_post_draw
	_save()
	_idx += 1
	_stage = 0
	_busy = false

func _save() -> void:
	var img: Image = _vp.get_texture().get_image()
	if img == null:
		print("  FAIL no image: ", _cur)
		return
	# 接触阴影：按模型屏幕包围盒底边画一枚软椭圆
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	var box := _aabb
	box.position -= _aabb.get_center()
	for i in range(8):
		var p: Vector2 = _cam.unproject_position(box.get_endpoint(i))
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	var sw: float = clampf((mx.x - mn.x) * 0.92, 48.0, 260.0)
	var sh: float = maxf(sw * 0.22, 12.0)
	var cx: float = (mn.x + mx.x) * 0.5
	var cy: float = mx.y - sh * 0.15
	_stamp_shadow(img, cx, cy, sw, sh)
	img = _trim_square(img, 0.10)
	img.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	var path := ProjectSettings.globalize_path(OUT_DIR + "/item_" + _cur + ".png")
	var err := img.save_png(path)
	print("  ", _cur, " -> ", path.get_file(), " ", img.get_size(), " err=", err)

## 按不透明内容裁成正方形，四周留 pad 比例的呼吸空间。
## 不做这一步的话，每张图的透明边距不一样，格子里大小会参差。
func _trim_square(img: Image, pad := 0.10) -> Image:
	var w := img.get_width()
	var h := img.get_height()
	var mn := Vector2i(w, h)
	var mx := Vector2i(-1, -1)
	for y in range(h):
		for x in range(w):
			# 阈值取 0.5：排除接触阴影，只框住实体
			if img.get_pixel(x, y).a > 0.5:
				mn.x = mini(mn.x, x)
				mn.y = mini(mn.y, y)
				mx.x = maxi(mx.x, x)
				mx.y = maxi(mx.y, y)
	if mx.x < mn.x:
		return img
	var cw := mx.x - mn.x + 1
	var ch := mx.y - mn.y + 1
	var side := mini(int(maxf(float(cw), float(ch)) * (1.0 + pad * 2.0)), mini(w, h))
	var cx := (mn.x + mx.x) / 2
	var cy := (mn.y + mx.y) / 2
	var x0 := clampi(cx - side / 2, 0, maxi(0, w - side))
	var y0 := clampi(cy - side / 2, 0, maxi(0, h - side))
	return img.get_region(Rect2i(x0, y0, side, side))

func _stamp_shadow(img: Image, cx: float, cy: float, w: float, h: float) -> void:
	var g := 48
	var soft := Image.create(g, g, false, Image.FORMAT_RGBA8)
	for y in range(g):
		for x in range(g):
			var u := (float(x) + 0.5) / float(g) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(g) * 2.0 - 1.0
			var d := sqrt(u * u + v * v)
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			a = a * a * 0.42
			soft.set_pixel(x, y, Color(0, 0, 0, a))
	soft.resize(int(w), int(h), Image.INTERPOLATE_CUBIC)
	var dst := Vector2i(int(cx - w * 0.5), int(cy - h * 0.5))
	img.blend_rect(soft, Rect2i(Vector2i.ZERO, soft.get_size()), dst)

# ---------------------------------------------------------------- AABB

func _local_aabb(n: Node) -> AABB:
	var acc := []
	_collect_aabb(n, Transform3D.IDENTITY, acc)
	if acc.is_empty():
		return AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	var out: AABB = acc[0]
	for i in range(1, acc.size()):
		out = out.merge(acc[i])
	return out

func _collect_aabb(n: Node, xf: Transform3D, acc: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			var a: AABB = mi.mesh.get_aabb()
			var mn := Vector3(1e9, 1e9, 1e9)
			var mx := Vector3(-1e9, -1e9, -1e9)
			for i in range(8):
				var p: Vector3 = t * a.get_endpoint(i)
				mn = Vector3(minf(mn.x, p.x), minf(mn.y, p.y), minf(mn.z, p.z))
				mx = Vector3(maxf(mx.x, p.x), maxf(mx.y, p.y), maxf(mx.z, p.z))
			acc.append(AABB(mn, mx - mn))
	for c in n.get_children():
		_collect_aabb(c, t, acc)

# ---------------------------------------------------------------- 材质

func _mat(col: Color, rough := 0.6, metal := 0.0, alpha := 1.0) -> StandardMaterial3D:
	var k := "m:%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f" % [col.r, col.g, col.b, col.a, rough, metal, alpha]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.roughness = rough
	m.metallic = metal
	if alpha < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_BACK
		m.rim_enabled = true
		m.rim = 0.35
		m.rim_tint = 0.6
	_mats[k] = m
	return m

func _tex_mat(path: String, tint: Color, rough := 0.85, metal := 0.0,
		uv := Vector3.ONE) -> StandardMaterial3D:
	var k := "t:" + path + "%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f" % [
		tint.r, tint.g, tint.b, tint.a, rough, metal, uv.x, uv.y, uv.z]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = load(path)
	m.roughness = rough
	m.metallic = metal
	m.uv1_scale = uv
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[k] = m
	return m

func _emit_mat(col: Color, energy := 2.0) -> StandardMaterial3D:
	var k := "e:%.2f,%.2f,%.2f,%.2f" % [col.r, col.g, col.b, energy]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	_mats[k] = m
	return m

# ---------------------------------------------------------------- 图元

func _add(parent: Node3D, mesh: Mesh, mat: Material, pos := Vector3.ZERO,
		rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi

func _box(parent: Node3D, size: Vector3, pos := Vector3.ZERO, rot := Vector3.ZERO,
		mat: Material = null) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _add(parent, m, mat, pos, rot)

func _cyl(parent: Node3D, rt: float, rb: float, h: float, pos := Vector3.ZERO,
		rot := Vector3.ZERO, mat: Material = null, seg := 24) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = rt
	m.bottom_radius = rb
	m.height = h
	m.radial_segments = seg
	m.rings = 1
	return _add(parent, m, mat, pos, rot)

func _sphere(parent: Node3D, r: float, pos := Vector3.ZERO, scl := Vector3.ONE,
		mat: Material = null) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 32
	m.rings = 16
	return _add(parent, m, mat, pos, Vector3.ZERO, scl)

func _torus(parent: Node3D, inner: float, outer: float, pos := Vector3.ZERO,
		rot := Vector3.ZERO, mat: Material = null) -> MeshInstance3D:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 32
	m.ring_segments = 10
	return _add(parent, m, mat, pos, rot)

func _capsule(parent: Node3D, r: float, h: float, pos := Vector3.ZERO,
		rot := Vector3.ZERO, mat: Material = null) -> MeshInstance3D:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 20
	m.rings = 8
	return _add(parent, m, mat, pos, rot)

## 两点之间的一节圆柱（用于绳子、软管、撬棍这类弯折物体）
func _seg(parent: Node3D, a: Vector3, b: Vector3, radius: float,
		mat: Material, seg := 12) -> MeshInstance3D:
	var d := b - a
	var mi := _cyl(parent, radius, radius, d.length(), (a + b) * 0.5,
		Vector3.ZERO, mat, seg)
	if d.length() > 0.0001:
		mi.quaternion = Quaternion(Vector3.UP, d.normalized())
	return mi

# ---------------------------------------------------------------- 图标总表

func _build_icon(key: String) -> Node3D:
	var r := Node3D.new()
	match key:
		"water": _icon_water(r)
		"almond": _icon_almond(r)
		"food": _icon_food(r)
		"bandage": _icon_bandage(r)
		"pills": _icon_pills(r)
		"flashlight": _icon_flashlight(r)
		"battery": _icon_battery(r)
		"key": _icon_key(r)
		"gas_mask": _icon_gas_mask(r)
		"rope": _icon_rope(r)
		"crowbar": _icon_crowbar(r)
		"extinguisher": _icon_extinguisher(r)
		"paper": _icon_paper(r)
		"camera": _icon_camera(r)
		"walkie_talkie": _icon_walkie(r)
		"toxic_gas": _icon_toxic_gas(r)
		"steel_door": _icon_steel_door(r)
		"skull": _icon_skull(r)
		"materials": _icon_materials(r)
		"cloth": _icon_cloth(r)
		"knife": _icon_knife(r)
		"clock": _icon_clock(r)
		"backpack": _icon_backpack(r)
		"coin": _icon_coin(r)
		_:
			_box(r, Vector3(0.4, 0.4, 0.4), Vector3.ZERO, Vector3.ZERO,
				_mat(Color(0.7, 0.2, 0.2)))
	return r

# ---- 杏仁水（Object 1）：不锈钢保温杯 + 纸质标签。
# 本体里杏仁水的容器是保温杯，图标再画成透明塑料瓶就对不上了。
func _icon_almond(r: Node3D) -> void:
	# 不锈钢：图标环境没有反射探针，metallic 拉满只会反射纯环境色、
	# 出来是一坨暗灰。留一半漫反射撑亮度，靠低粗糙度的高光做出钢的质感。
	var steel := _mat(Color(0.84, 0.86, 0.88), 0.28, 0.62)
	steel.metallic_specular = 0.62
	var steel_dark := _mat(Color(0.58, 0.61, 0.64), 0.34, 0.55)
	steel_dark.metallic_specular = 0.55
	var label := _tex_mat(PAPER_TEX, Color(0.95, 0.91, 0.78), 0.88, 0.0,
		Vector3(2.0, 1.0, 1.0))
	var blue := _mat(Color(0.20, 0.42, 0.62), 0.5, 0.0)
	# 杯身：下粗上细一点，像冲压出来的钢壳
	_cyl(r, 0.295, 0.315, 0.86, Vector3(0, 0.0, 0), Vector3.ZERO, steel, 32)
	# 肩 + 颈
	_cyl(r, 0.235, 0.295, 0.10, Vector3(0, 0.48, 0), Vector3.ZERO, steel, 32)
	_cyl(r, 0.232, 0.232, 0.05, Vector3(0, 0.555, 0), Vector3.ZERO, steel_dark, 28)
	# 杯盖：略宽一圈，带两道防滑棱
	_cyl(r, 0.258, 0.252, 0.20, Vector3(0, 0.68, 0), Vector3.ZERO, steel_dark, 28)
	_torus(r, 0.252, 0.266, Vector3(0, 0.615, 0), Vector3.ZERO, steel_dark)
	_torus(r, 0.252, 0.266, Vector3(0, 0.735, 0), Vector3.ZERO, steel_dark)
	# 杯底收边
	_torus(r, 0.300, 0.322, Vector3(0, -0.425, 0), Vector3.ZERO, steel_dark)
	# 纸质标签：一圈米色纸 + 上下两道蓝边
	_cyl(r, 0.318, 0.322, 0.34, Vector3(0, -0.08, 0), Vector3.ZERO, label, 32)
	_cyl(r, 0.323, 0.323, 0.030, Vector3(0, 0.075, 0), Vector3.ZERO, blue, 32)
	_cyl(r, 0.323, 0.323, 0.030, Vector3(0, -0.235, 0), Vector3.ZERO, blue, 32)

# ---- 杏仁水：透明瓶身 + 奶白液体 + 纸质标签
func _icon_water(r: Node3D) -> void:
	var glass := _mat(Color(0.72, 0.84, 0.88, 0.30), 0.06, 0.0, 0.30)
	var liquid := _mat(Color(0.94, 0.89, 0.70), 0.18, 0.0)
	var cap := _mat(Color(0.44, 0.62, 0.76), 0.42, 0.0)
	var label := _tex_mat(PAPER_TEX, Color(0.96, 0.92, 0.80), 0.85, 0.0,
		Vector3(2.0, 1.0, 1.0))
	var blue := _mat(Color(0.20, 0.42, 0.62), 0.5, 0.0)
	_cyl(r, 0.265, 0.265, 0.74, Vector3(0, -0.07, 0), Vector3.ZERO, liquid, 28)
	_cyl(r, 0.30, 0.30, 0.98, Vector3(0, 0.0, 0), Vector3.ZERO, glass, 28)
	_cyl(r, 0.17, 0.30, 0.16, Vector3(0, 0.57, 0), Vector3.ZERO, glass, 28)
	_cyl(r, 0.16, 0.16, 0.10, Vector3(0, 0.70, 0), Vector3.ZERO, glass, 24)
	_cyl(r, 0.175, 0.175, 0.14, Vector3(0, 0.815, 0), Vector3.ZERO, cap, 24)
	_torus(r, 0.168, 0.186, Vector3(0, 0.80, 0), Vector3.ZERO, cap)
	_torus(r, 0.168, 0.186, Vector3(0, 0.835, 0), Vector3.ZERO, cap)
	_cyl(r, 0.303, 0.303, 0.36, Vector3(0, -0.10, 0), Vector3.ZERO, label, 28)
	_cyl(r, 0.306, 0.306, 0.055, Vector3(0, -0.02, 0), Vector3.ZERO, blue, 28)
	_cyl(r, 0.306, 0.306, 0.035, Vector3(0, -0.22, 0), Vector3.ZERO, blue, 28)
	for y in [-0.42, -0.30, 0.28]:
		_torus(r, 0.294, 0.310, Vector3(0, y, 0), Vector3.ZERO, glass)

# ---- 罐头：钢罐 + 纸质标签 + 拉环
func _icon_food(r: Node3D) -> void:
	var steel := _mat(Color(0.66, 0.68, 0.70), 0.28, 0.88)
	var label := _tex_mat(PAPER_TEX, Color(0.88, 0.80, 0.58), 0.85, 0.0,
		Vector3(2.0, 1.0, 1.0))
	var red := _mat(Color(0.62, 0.14, 0.11), 0.55, 0.0)
	_cyl(r, 0.36, 0.36, 0.64, Vector3(0, 0, 0), Vector3.ZERO, steel, 32)
	_cyl(r, 0.365, 0.365, 0.46, Vector3(0, -0.01, 0), Vector3.ZERO, label, 32)
	_cyl(r, 0.368, 0.368, 0.055, Vector3(0, 0.19, 0), Vector3.ZERO, red, 32)
	_cyl(r, 0.368, 0.368, 0.045, Vector3(0, -0.20, 0), Vector3.ZERO, red, 32)
	_torus(r, 0.345, 0.368, Vector3(0, 0.315, 0), Vector3.ZERO, steel)
	_torus(r, 0.345, 0.368, Vector3(0, -0.315, 0), Vector3.ZERO, steel)
	_torus(r, 0.035, 0.075, Vector3(0, 0.33, 0.10), Vector3.ZERO, steel)
	_box(r, Vector3(0.05, 0.012, 0.14), Vector3(0, 0.335, 0.13), Vector3.ZERO, steel)

# ---- 绷带卷：纱布卷 + 红十字符 + 拉出的带子
func _icon_bandage(r: Node3D) -> void:
	var gauze := _mat(Color(0.90, 0.88, 0.82), 0.98, 0.0)
	var gauze2 := _mat(Color(0.82, 0.80, 0.74), 0.98, 0.0)
	var core := _mat(Color(0.45, 0.38, 0.30), 0.9, 0.0)
	var red := _mat(Color(0.62, 0.10, 0.09), 0.55, 0.0)
	_cyl(r, 0.30, 0.30, 0.30, Vector3(0, 0.04, 0), Vector3(90, 0, 0), gauze, 32)
	_cyl(r, 0.10, 0.10, 0.315, Vector3(0, 0.04, 0), Vector3(90, 0, 0), core, 20)
	for i in range(3):
		_torus(r, 0.225 + 0.02 * i, 0.245 + 0.02 * i, Vector3(0, 0.04, -0.10 + 0.10 * i),
			Vector3(90, 0, 0), gauze2)
	_box(r, Vector3(0.20, 0.055, 0.012), Vector3(0, 0.04, 0.158), Vector3.ZERO, red)
	_box(r, Vector3(0.055, 0.20, 0.012), Vector3(0, 0.04, 0.158), Vector3.ZERO, red)
	# 拉出的纱布：两段折带
	_box(r, Vector3(0.42, 0.012, 0.16), Vector3(0.36, -0.20, 0.10), Vector3(0, -12, -18), gauze)
	_box(r, Vector3(0.16, 0.012, 0.28), Vector3(0.54, -0.30, 0.16), Vector3(0, 24, -8), gauze)

# ---- 药瓶：琥珀色瓶 + 白盖 + 散落胶囊
func _icon_pills(r: Node3D) -> void:
	var amber := _mat(Color(0.62, 0.32, 0.08, 0.78), 0.12, 0.0, 0.78)
	var cap := _mat(Color(0.93, 0.93, 0.90), 0.42, 0.0)
	var label := _tex_mat(PAPER_TEX, Color(0.97, 0.96, 0.92), 0.9, 0.0,
		Vector3(1.5, 1.0, 1.0))
	var red := _mat(Color(0.55, 0.12, 0.10), 0.55, 0.0)
	var pill := _mat(Color(0.95, 0.95, 0.93), 0.35, 0.0)
	var pill_blue := _mat(Color(0.20, 0.35, 0.62), 0.35, 0.0)
	_cyl(r, 0.26, 0.26, 0.62, Vector3(0, 0.08, 0), Vector3.ZERO, amber, 28)
	_cyl(r, 0.268, 0.268, 0.30, Vector3(0, 0.06, 0), Vector3.ZERO, label, 28)
	_cyl(r, 0.271, 0.271, 0.05, Vector3(0, 0.16, 0), Vector3.ZERO, red, 28)
	_cyl(r, 0.272, 0.272, 0.13, Vector3(0, 0.455, 0), Vector3.ZERO, cap, 28)
	_torus(r, 0.265, 0.282, Vector3(0, 0.455, 0), Vector3.ZERO, cap)
	_torus(r, 0.265, 0.282, Vector3(0, 0.49, 0), Vector3.ZERO, cap)
	var spots := [
		[Vector3(0.02, -0.38, 0.26), Vector3(0, 20, 88)],
		[Vector3(0.22, -0.40, 0.12), Vector3(0, -30, 92)],
		[Vector3(-0.16, -0.41, 0.16), Vector3(0, 40, 78)],
		[Vector3(0.10, -0.36, 0.40), Vector3(0, 10, 70)],
	]
	for s in spots:
		_capsule(r, 0.062, 0.17, s[0], s[1], pill)
		_capsule(r, 0.064, 0.075, s[0], s[1], pill_blue)

# ---- 手电：铝筒 + 滚花 + 发光灯头
func _icon_flashlight(r: Node3D) -> void:
	var body := _mat(Color(0.10, 0.11, 0.12), 0.34, 0.72)
	var grip := _mat(Color(0.16, 0.17, 0.18), 0.55, 0.45)
	var steel := _mat(Color(0.62, 0.64, 0.66), 0.26, 0.9)
	var lens := _emit_mat(Color(1.0, 0.90, 0.66), 2.6)
	_cyl(r, 0.15, 0.15, 0.72, Vector3(0, 0, 0), Vector3.ZERO, body, 24)
	for i in range(7):
		_torus(r, 0.148, 0.166, Vector3(0, -0.30 + 0.055 * i, 0), Vector3.ZERO, grip)
	_cyl(r, 0.235, 0.155, 0.22, Vector3(0, 0.45, 0), Vector3.ZERO, body, 28)
	_torus(r, 0.228, 0.250, Vector3(0, 0.555, 0), Vector3.ZERO, steel)
	_cyl(r, 0.205, 0.205, 0.018, Vector3(0, 0.566, 0), Vector3.ZERO, lens, 28)
	_cyl(r, 0.135, 0.135, 0.010, Vector3(0, 0.578, 0), Vector3.ZERO,
		_emit_mat(Color(1.0, 0.97, 0.86), 5.0), 24)
	_cyl(r, 0.165, 0.165, 0.08, Vector3(0, -0.40, 0), Vector3.ZERO, body, 24)
	_cyl(r, 0.05, 0.05, 0.03, Vector3(0, -0.45, 0), Vector3.ZERO, grip, 16)
	_box(r, Vector3(0.06, 0.10, 0.05), Vector3(0, 0.10, 0.15), Vector3.ZERO, grip)
	r.rotation_degrees = Vector3(0, 0, -22)

# ---- 电池：黑色筒身 + 铜正极 + 黄标
func _icon_battery(r: Node3D) -> void:
	var body := _mat(Color(0.10, 0.11, 0.12), 0.5, 0.25)
	var copper := _mat(Color(0.86, 0.56, 0.28), 0.22, 0.95)
	var steel := _mat(Color(0.70, 0.72, 0.74), 0.3, 0.9)
	var label := _tex_mat(PAPER_TEX, Color(0.92, 0.88, 0.62), 0.85, 0.0,
		Vector3(1.5, 1.0, 1.0))
	var white := _mat(Color(0.95, 0.94, 0.88), 0.6, 0.0)
	_cyl(r, 0.17, 0.17, 0.78, Vector3.ZERO, Vector3.ZERO, body, 24)
	_cyl(r, 0.172, 0.172, 0.40, Vector3(0, 0.02, 0), Vector3.ZERO, label, 24)
	_cyl(r, 0.174, 0.174, 0.10, Vector3(0, 0.08, 0), Vector3.ZERO, _mat(Color(0.12, 0.12, 0.10), 0.5), 24)
	_cyl(r, 0.17, 0.17, 0.05, Vector3(0, 0.415, 0), Vector3.ZERO, copper, 24)
	_cyl(r, 0.065, 0.065, 0.045, Vector3(0, 0.462, 0), Vector3.ZERO, copper, 16)
	_cyl(r, 0.17, 0.17, 0.05, Vector3(0, -0.415, 0), Vector3.ZERO, steel, 24)
	_box(r, Vector3(0.12, 0.022, 0.006), Vector3(0, 0.08, 0.176), Vector3.ZERO, white)
	_box(r, Vector3(0.022, 0.12, 0.006), Vector3(0, 0.08, 0.176), Vector3.ZERO, white)
	r.rotation_degrees = Vector3(0, 0, -16)

# ---- 黄铜钥匙：环 + 杆 + 齿
func _icon_key(r: Node3D) -> void:
	var brass := _mat(Color(0.78, 0.60, 0.24), 0.26, 0.92)
	var dark := _mat(Color(0.48, 0.35, 0.12), 0.45, 0.8)
	_torus(r, 0.13, 0.235, Vector3(0, 0.34, 0), Vector3(90, 0, 0), brass)
	_cyl(r, 0.038, 0.038, 0.58, Vector3(0, -0.02, 0), Vector3.ZERO, brass, 16)
	_cyl(r, 0.055, 0.055, 0.045, Vector3(0, 0.10, 0), Vector3.ZERO, dark, 16)
	_box(r, Vector3(0.14, 0.055, 0.038), Vector3(0.075, -0.24, 0), Vector3.ZERO, brass)
	_box(r, Vector3(0.10, 0.05, 0.038), Vector3(0.095, -0.32, 0), Vector3.ZERO, brass)
	_box(r, Vector3(0.06, 0.05, 0.038), Vector3(0.075, -0.39, 0), Vector3.ZERO, brass)
	r.rotation_degrees = Vector3(0, 0, 18)

# ---- 防毒面具：橡胶面罩 + 双滤罐 + 护目镜
func _icon_gas_mask(r: Node3D) -> void:
	var rubber := _mat(Color(0.26, 0.29, 0.21), 0.84, 0.0)
	var rubber2 := _mat(Color(0.13, 0.15, 0.11), 0.9, 0.0)
	var metal := _mat(Color(0.36, 0.38, 0.35), 0.4, 0.65)
	var glass := _mat(Color(0.08, 0.14, 0.13, 0.90), 0.05, 0.15, 0.90)
	var strap := _mat(Color(0.08, 0.08, 0.07), 0.95, 0.0)
	# 面罩主体：略拉长，下颌往下收
	_sphere(r, 0.46, Vector3(0, 0.04, 0), Vector3(1.0, 1.02, 0.80), rubber)
	_torus(r, 0.40, 0.468, Vector3(0, 0.04, 0.08), Vector3(90, 0, 0), rubber2)
	# 护目镜
	for sx in [-1.0, 1.0]:
		var x: float = 0.155 * sx
		_cyl(r, 0.165, 0.165, 0.05, Vector3(x, 0.13, 0.355), Vector3(90, 0, 0), metal, 24)
		_cyl(r, 0.132, 0.132, 0.03, Vector3(x, 0.13, 0.385), Vector3(90, 0, 0), glass, 24)
		_torus(r, 0.138, 0.172, Vector3(x, 0.13, 0.378), Vector3(90, 0, 0), metal)
	# 鼻梁
	_box(r, Vector3(0.09, 0.09, 0.10), Vector3(0, 0.00, 0.37), Vector3.ZERO, rubber2)
	# 单个下置滤罐：这是"防毒面具"最强的识别特征
	_box(r, Vector3(0.16, 0.12, 0.14), Vector3(0, -0.24, 0.28), Vector3.ZERO, rubber2)
	_cyl(r, 0.17, 0.17, 0.24, Vector3(0, -0.36, 0.22), Vector3(90, 0, 0), metal, 24)
	_torus(r, 0.140, 0.176, Vector3(0, -0.36, 0.345), Vector3(90, 0, 0), rubber2)
	_torus(r, 0.080, 0.112, Vector3(0, -0.36, 0.352), Vector3(90, 0, 0), rubber2)
	_cyl(r, 0.115, 0.115, 0.03, Vector3(0, -0.36, 0.356), Vector3(90, 0, 0), rubber2, 20)
	# 头带：两侧往后拉，顶部一条
	for sx in [-1.0, 1.0]:
		_box(r, Vector3(0.05, 0.065, 0.34), Vector3(0.43 * sx, 0.06, -0.02),
			Vector3(0, 18 * sx, 0), strap)
	_box(r, Vector3(0.05, 0.03, 0.56), Vector3(0, 0.46, -0.10), Vector3.ZERO, strap)
	r.rotation_degrees = Vector3(0, -6, 0)

# ---- 绳：盘绕的麻绳 + 一段绳头
func _icon_rope(r: Node3D) -> void:
	var rope := _mat(Color(0.60, 0.50, 0.33), 0.98, 0.0)
	var rope2 := _mat(Color(0.48, 0.39, 0.25), 0.98, 0.0)
	for i in range(3):
		_torus(r, 0.26, 0.42, Vector3(0, -0.12 + 0.11 * i, 0),
			Vector3(4.0 * i, 3.0 * i, 0), rope)
	for i in range(3):
		_torus(r, 0.30, 0.40, Vector3(0, -0.12 + 0.11 * i, 0),
			Vector3(4.0 * i, 3.0 * i, 0), rope2)
	# 绳头：三节圆柱 + 球关节
	var pts := [Vector3(0.34, 0.06, 0.10), Vector3(0.48, -0.10, 0.16),
		Vector3(0.52, -0.30, 0.20), Vector3(0.42, -0.44, 0.22)]
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var mid := (a + b) * 0.5
		var d := b - a
		var mi := _cyl(r, 0.045, 0.045, d.length(), mid, Vector3.ZERO, rope, 12)
		mi.quaternion = Quaternion(Vector3.UP, d.normalized())
		_sphere(r, 0.048, b, Vector3.ONE, rope)

# ---- 撬棍：红漆弯杆 + 扁头
func _icon_crowbar(r: Node3D) -> void:
	var red := _mat(Color(0.52, 0.11, 0.09), 0.52, 0.55)
	var bare := _mat(Color(0.55, 0.56, 0.58), 0.35, 0.85)
	# 主杆 + 顶部弯钩 + 底部扁凿，全部用相连的圆柱段
	var a := Vector3(0.0, -0.40, 0.0)
	var b := Vector3(0.0, 0.26, 0.0)
	var c := Vector3(0.11, 0.40, 0.0)
	var d := Vector3(0.22, 0.46, 0.0)
	var e := Vector3(0.24, 0.58, 0.0)
	_seg(r, a, b, 0.052, red, 14)
	_seg(r, b, c, 0.052, red, 14)
	_seg(r, c, d, 0.052, red, 14)
	_seg(r, d, e, 0.052, red, 14)
	for p in [b, c, d]:
		_sphere(r, 0.054, p, Vector3.ONE, red)
	# 顶部扁头
	_box(r, Vector3(0.11, 0.16, 0.055), Vector3(0.26, 0.62, 0), Vector3(0, 0, 18), bare)
	# 底部扁凿
	_seg(r, a, Vector3(-0.07, -0.50, 0), 0.052, red, 14)
	_sphere(r, 0.054, a, Vector3.ONE, red)
	_box(r, Vector3(0.13, 0.16, 0.055), Vector3(-0.10, -0.55, 0), Vector3(0, 0, 38), bare)
	r.rotation_degrees = Vector3(0, 0, -6)

# ---- 灭火器：红罐 + 黑软管 + 压力表
func _icon_extinguisher(r: Node3D) -> void:
	var red := _mat(Color(0.58, 0.09, 0.08), 0.38, 0.25)
	var red2 := _mat(Color(0.46, 0.07, 0.06), 0.45, 0.2)
	var metal := _mat(Color(0.55, 0.56, 0.58), 0.3, 0.85)
	var black := _mat(Color(0.08, 0.08, 0.08), 0.72, 0.1)
	var label := _tex_mat(PAPER_TEX, Color(0.95, 0.94, 0.88), 0.85, 0.0,
		Vector3(1.5, 1.0, 1.0))
	var white := _mat(Color(0.92, 0.92, 0.88), 0.5, 0.0)
	_cyl(r, 0.28, 0.28, 0.90, Vector3(0, 0, 0), Vector3.ZERO, red, 28)
	_cyl(r, 0.16, 0.28, 0.15, Vector3(0, 0.525, 0), Vector3.ZERO, red, 28)
	_cyl(r, 0.10, 0.10, 0.10, Vector3(0, 0.63, 0), Vector3.ZERO, red2, 20)
	_cyl(r, 0.085, 0.085, 0.13, Vector3(0, 0.735, 0), Vector3.ZERO, metal, 20)
	_box(r, Vector3(0.24, 0.035, 0.06), Vector3(0.08, 0.80, 0), Vector3(0, 0, -8), black)
	_box(r, Vector3(0.20, 0.03, 0.05), Vector3(0.07, 0.735, 0), Vector3(0, 0, -8), black)
	_cyl(r, 0.045, 0.045, 0.03, Vector3(-0.09, 0.755, 0.055), Vector3(90, 0, 0), white, 16)
	_cyl(r, 0.285, 0.285, 0.30, Vector3(0, -0.04, 0), Vector3.ZERO, label, 28)
	_cyl(r, 0.288, 0.288, 0.045, Vector3(0, 0.08, 0), Vector3.ZERO,
		_mat(Color(0.55, 0.10, 0.09), 0.55), 28)
	_torus(r, 0.255, 0.285, Vector3(0, -0.44, 0), Vector3.ZERO, red2)
	# 软管：三节
	var pts := [Vector3(0.12, 0.72, 0.0), Vector3(0.36, 0.38, 0.04),
		Vector3(0.40, -0.10, 0.10), Vector3(0.32, -0.30, 0.14)]
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var mid := (a + b) * 0.5
		var mi := _cyl(r, 0.035, 0.035, (b - a).length(), mid, Vector3.ZERO, black, 12)
		mi.quaternion = Quaternion(Vector3.UP, (b - a).normalized())
		_sphere(r, 0.037, b, Vector3.ONE, black)
	_cyl(r, 0.055, 0.032, 0.14, Vector3(0.30, -0.36, 0.15), Vector3(0, 0, 18), black, 14)
	r.rotation_degrees = Vector3(0, 0, 3)

# ---- 纸张：一叠泛黄纸 + 横线 + 红色页边线
func _icon_paper(r: Node3D) -> void:
	var paper := _tex_mat(PAPER_TEX, Color(0.93, 0.89, 0.77), 0.95, 0.0,
		Vector3(1.2, 1.2, 1.0))
	var paper2 := _tex_mat(PAPER_TEX, Color(0.86, 0.82, 0.70), 0.95, 0.0,
		Vector3(1.2, 1.2, 1.0))
	var ink := _mat(Color(0.26, 0.25, 0.22), 0.9, 0.0)
	var red := _mat(Color(0.58, 0.14, 0.12), 0.8, 0.0)
	for i in range(4):
		_box(r, Vector3(0.72, 0.012, 0.92), Vector3(0.012 * i, 0.014 * i, 0.010 * i),
			Vector3(0, 2.5 * i - 2.0, 0), paper2 if i < 3 else paper)
	for i in range(7):
		var z: float = -0.30 + 0.10 * i
		_box(r, Vector3(0.54, 0.006, 0.016), Vector3(0.02, 0.066, z), Vector3.ZERO, ink)
	_box(r, Vector3(0.014, 0.006, 0.78), Vector3(-0.23, 0.066, 0), Vector3.ZERO, red)
	# 右上角折角
	_box(r, Vector3(0.16, 0.008, 0.16), Vector3(0.30, 0.070, -0.38), Vector3(0, 0, 45), paper)
	r.rotation_degrees = Vector3(-6, 10, 0)

# ---- 便携设备：深色机身 + 绿色屏幕 + 镜头
func _icon_camera(r: Node3D) -> void:
	var shell := _mat(Color(0.10, 0.11, 0.12), 0.48, 0.15)
	var shell2 := _mat(Color(0.16, 0.17, 0.18), 0.55, 0.1)
	var screen := _emit_mat(Color(0.10, 0.42, 0.22), 0.9)
	var green := _emit_mat(Color(0.45, 1.0, 0.60), 1.6)
	var glass := _mat(Color(0.04, 0.06, 0.07), 0.06, 0.4)
	var rubber := _mat(Color(0.06, 0.06, 0.06), 0.9, 0.0)
	_box(r, Vector3(0.60, 0.92, 0.11), Vector3.ZERO, Vector3.ZERO, shell)
	_box(r, Vector3(0.54, 0.84, 0.02), Vector3(0, 0, 0.062), Vector3.ZERO, shell2)
	_box(r, Vector3(0.45, 0.50, 0.008), Vector3(0, 0.10, 0.078), Vector3.ZERO, screen)
	for i in range(4):
		_box(r, Vector3(0.30, 0.008, 0.003), Vector3(-0.03, 0.24 - 0.09 * i, 0.084),
			Vector3.ZERO, green)
	_box(r, Vector3(0.06, 0.008, 0.003), Vector3(-0.15, 0.24, 0.084), Vector3.ZERO, green)
	_cyl(r, 0.075, 0.075, 0.05, Vector3(-0.16, 0.33, 0.085), Vector3(90, 0, 0), rubber, 20)
	_cyl(r, 0.055, 0.055, 0.02, Vector3(-0.16, 0.33, 0.112), Vector3(90, 0, 0), glass, 20)
	_torus(r, 0.055, 0.078, Vector3(-0.16, 0.33, 0.108), Vector3(90, 0, 0), shell2)
	for i in range(3):
		_cyl(r, 0.022, 0.022, 0.012, Vector3(-0.10 + 0.10 * i, -0.36, 0.075),
			Vector3(90, 0, 0), rubber, 12)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_box(r, Vector3(0.07, 0.09, 0.12), Vector3(0.30 * sx, 0.45 * sy, 0),
				Vector3.ZERO, rubber)
	r.rotation_degrees = Vector3(-4, -16, -3)

# ---- 对讲机：机身 + 天线 + 扬声器格栅 + 绿色小屏
func _icon_walkie(r: Node3D) -> void:
	var body := _mat(Color(0.09, 0.10, 0.10), 0.62, 0.1)
	var face := _mat(Color(0.17, 0.18, 0.18), 0.7, 0.05)
	var dark := _mat(Color(0.03, 0.03, 0.03), 0.85, 0.0)
	var screen := _emit_mat(Color(0.22, 0.55, 0.30), 1.2)
	var metal := _mat(Color(0.45, 0.46, 0.48), 0.35, 0.8)
	_box(r, Vector3(0.40, 0.74, 0.20), Vector3.ZERO, Vector3.ZERO, body)
	_box(r, Vector3(0.34, 0.56, 0.02), Vector3(0, 0.02, 0.11), Vector3.ZERO, face)
	for i in range(5):
		_box(r, Vector3(0.24, 0.014, 0.006), Vector3(0, 0.18 - 0.05 * i, 0.125), Vector3.ZERO, dark)
	_box(r, Vector3(0.24, 0.13, 0.008), Vector3(0, 0.30, 0.126), Vector3.ZERO, screen)
	_cyl(r, 0.026, 0.026, 0.40, Vector3(0.12, 0.56, 0), Vector3.ZERO, dark, 12)
	_sphere(r, 0.032, Vector3(0.12, 0.76, 0), Vector3.ONE, dark)
	_cyl(r, 0.052, 0.052, 0.05, Vector3(-0.11, 0.41, 0), Vector3.ZERO, dark, 16)
	_box(r, Vector3(0.06, 0.18, 0.05), Vector3(0.22, 0.02, 0.01), Vector3.ZERO, metal)
	_box(r, Vector3(0.10, 0.30, 0.02), Vector3(-0.16, -0.05, -0.12), Vector3.ZERO, metal)
	r.rotation_degrees = Vector3(0, 18, -2)

# ---- 危险品桶：军绿油桶 + 危险标签
func _icon_toxic_gas(r: Node3D) -> void:
	var can := _mat(Color(0.42, 0.40, 0.18), 0.52, 0.45)
	var can2 := _mat(Color(0.32, 0.31, 0.14), 0.58, 0.4)
	var dark := _mat(Color(0.12, 0.12, 0.10), 0.6, 0.4)
	var yellow := _mat(Color(0.88, 0.72, 0.12), 0.6, 0.0)
	var black := _mat(Color(0.06, 0.06, 0.05), 0.7, 0.0)
	_box(r, Vector3(0.56, 0.72, 0.24), Vector3.ZERO, Vector3.ZERO, can)
	_box(r, Vector3(0.02, 0.56, 0.25), Vector3(-0.13, 0, 0), Vector3.ZERO, can2)
	_box(r, Vector3(0.02, 0.56, 0.25), Vector3(0.13, 0, 0), Vector3.ZERO, can2)
	_box(r, Vector3(0.30, 0.035, 0.035), Vector3(0, 0.50, 0), Vector3.ZERO, can2)
	for sx in [-1.0, 1.0]:
		_box(r, Vector3(0.035, 0.10, 0.035), Vector3(0.14 * sx, 0.45, 0), Vector3.ZERO, can2)
	_cyl(r, 0.07, 0.07, 0.08, Vector3(0.18, 0.42, 0), Vector3.ZERO, dark, 16)
	_cyl(r, 0.05, 0.05, 0.10, Vector3(-0.18, 0.41, 0), Vector3(0, 0, 16), dark, 16)
	# 危险标签
	_box(r, Vector3(0.30, 0.30, 0.006), Vector3(0, -0.03, 0.123), Vector3(0, 0, 45), black)
	_box(r, Vector3(0.25, 0.25, 0.008), Vector3(0, -0.03, 0.127), Vector3(0, 0, 45), yellow)
	_box(r, Vector3(0.035, 0.11, 0.010), Vector3(0, -0.01, 0.133), Vector3.ZERO, black)
	_box(r, Vector3(0.045, 0.045, 0.010), Vector3(0, -0.09, 0.133), Vector3.ZERO, black)
	r.rotation_degrees = Vector3(0, -18, 0)

# ---- 钢门：钢制门板 + 铆钉 + 把手
func _icon_steel_door(r: Node3D) -> void:
	var steel := _tex_mat(RUST_TEX, Color(0.62, 0.65, 0.66), 0.48, 0.85,
		Vector3(1.4, 1.4, 1.0))
	var frame := _mat(Color(0.26, 0.28, 0.29), 0.55, 0.75)
	var rivet := _mat(Color(0.40, 0.41, 0.42), 0.4, 0.85)
	_box(r, Vector3(0.64, 1.02, 0.10), Vector3.ZERO, Vector3.ZERO, steel)
	_box(r, Vector3(0.72, 0.06, 0.14), Vector3(0, 0.54, 0), Vector3.ZERO, frame)
	_box(r, Vector3(0.72, 0.06, 0.14), Vector3(0, -0.54, 0), Vector3.ZERO, frame)
	_box(r, Vector3(0.06, 1.02, 0.14), Vector3(-0.35, 0, 0), Vector3.ZERO, frame)
	_box(r, Vector3(0.06, 1.02, 0.14), Vector3(0.35, 0, 0), Vector3.ZERO, frame)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_sphere(r, 0.026, Vector3(0.27 * sx, 0.43 * sy, 0.056), Vector3.ONE, rivet)
			_sphere(r, 0.026, Vector3(0.27 * sx, 0.20 * sy, 0.056), Vector3.ONE, rivet)
	_cyl(r, 0.032, 0.032, 0.18, Vector3(0.22, -0.02, 0.09), Vector3(90, 0, 0), rivet, 12)
	_box(r, Vector3(0.17, 0.045, 0.045), Vector3(0.13, -0.02, 0.11), Vector3(0, 0, -18), rivet)
	_box(r, Vector3(0.05, 0.16, 0.035), Vector3(-0.30, 0.26, 0.06), Vector3.ZERO, frame)
	_box(r, Vector3(0.05, 0.16, 0.035), Vector3(-0.30, -0.26, 0.06), Vector3.ZERO, frame)
	r.rotation_degrees = Vector3(0, 20, 0)

# ---- 头骨：颅骨 + 眼窝 + 牙
func _icon_skull(r: Node3D) -> void:
	var bone := _mat(Color(0.82, 0.78, 0.65), 0.62, 0.0)
	var bone2 := _mat(Color(0.72, 0.68, 0.55), 0.7, 0.0)
	var dark := _mat(Color(0.025, 0.02, 0.015), 1.0, 0.0)
	var tooth := _mat(Color(0.90, 0.87, 0.76), 0.5, 0.0)
	_sphere(r, 0.42, Vector3(0, 0.08, 0), Vector3(1.0, 0.95, 1.05), bone)
	_sphere(r, 0.30, Vector3(0, -0.16, 0.16), Vector3(0.88, 0.78, 0.92), bone2)
	_box(r, Vector3(0.34, 0.15, 0.24), Vector3(0, -0.35, 0.16), Vector3.ZERO, bone2)
	for sx in [-1.0, 1.0]:
		_sphere(r, 0.135, Vector3(0.15 * sx, 0.02, 0.34), Vector3(1.0, 1.05, 0.55), dark)
		_sphere(r, 0.10, Vector3(0.24 * sx, -0.10, 0.25), Vector3(1.0, 0.8, 0.8), bone)
	_sphere(r, 0.075, Vector3(0, -0.11, 0.37), Vector3(0.75, 1.3, 0.55), dark)
	for i in range(6):
		var x: float = -0.125 + 0.05 * i
		_box(r, Vector3(0.042, 0.075, 0.05), Vector3(x, -0.32, 0.34), Vector3.ZERO, tooth)
		_box(r, Vector3(0.008, 0.070, 0.045), Vector3(x + 0.025, -0.32, 0.345), Vector3.ZERO, dark)
	r.rotation_degrees = Vector3(3, -10, 0)

# ---- 材料：木板上的钢板、螺栓与螺母
func _icon_materials(r: Node3D) -> void:
	var wood := _tex_mat(WOOD_TEX, Color(0.85, 0.78, 0.66), 0.82, 0.0,
		Vector3(1.4, 1.4, 1.0))
	var steel := _mat(Color(0.56, 0.58, 0.60), 0.34, 0.86)
	var steel2 := _mat(Color(0.44, 0.46, 0.48), 0.42, 0.8)
	var dark := _mat(Color(0.22, 0.23, 0.24), 0.5, 0.7)
	_box(r, Vector3(0.78, 0.06, 0.58), Vector3(0, -0.28, 0), Vector3.ZERO, wood)
	_box(r, Vector3(0.48, 0.035, 0.32), Vector3(-0.04, -0.21, 0.02), Vector3(0, 12, 3), steel)
	_box(r, Vector3(0.42, 0.030, 0.28), Vector3(0.05, -0.15, -0.02), Vector3(0, -15, -4), steel2)
	# 螺栓：横躺
	var bolts := [Vector3(-0.22, -0.06, 0.16), Vector3(0.12, -0.08, 0.20),
		Vector3(0.24, -0.04, -0.12)]
	for p in bolts:
		_cyl(r, 0.048, 0.048, 0.22, p, Vector3(0, 0, 90), steel, 12)
		_cyl(r, 0.075, 0.075, 0.05, p + Vector3(0.12, 0, 0), Vector3(0, 0, 90), dark, 6)
	# 螺母
	for p in [Vector3(-0.30, -0.10, -0.10), Vector3(0.02, -0.10, -0.18)]:
		_cyl(r, 0.095, 0.095, 0.06, p, Vector3(0, 0, 90), dark, 6)
		_cyl(r, 0.042, 0.042, 0.065, p, Vector3(0, 0, 90), steel, 12)
	r.rotation_degrees = Vector3(-4, 8, 0)

# ---- 布料：两叠毛巾 + 一卷布
func _icon_cloth(r: Node3D) -> void:
	var cream := _tex_mat(WOOL_TEX, Color(0.92, 0.86, 0.72), 0.95, 0.0,
		Vector3(1.6, 1.6, 1.0))
	var olive := _tex_mat(WOOL_TEX, Color(0.52, 0.55, 0.40), 0.95, 0.0,
		Vector3(1.6, 1.6, 1.0))
	var gray := _tex_mat(WOOL_TEX, Color(0.62, 0.62, 0.60), 0.95, 0.0,
		Vector3(1.6, 1.6, 1.0))
	_box(r, Vector3(0.68, 0.12, 0.48), Vector3(0, -0.28, 0), Vector3(0, 0, 0), olive)
	_box(r, Vector3(0.64, 0.11, 0.46), Vector3(0.02, -0.17, 0.02), Vector3(0, 8, 0), gray)
	_box(r, Vector3(0.58, 0.10, 0.42), Vector3(-0.02, -0.07, -0.01), Vector3(0, -6, 0), cream)
	# 最上面一卷：横放的圆柱
	_cyl(r, 0.12, 0.12, 0.60, Vector3(0, 0.12, 0), Vector3(0, 0, 90), cream, 24)
	_torus(r, 0.085, 0.122, Vector3(0.30, 0.12, 0), Vector3(0, 0, 90), gray)
	_torus(r, 0.085, 0.122, Vector3(-0.30, 0.12, 0), Vector3(0, 0, 90), gray)
	# 垂下来的一角
	_box(r, Vector3(0.16, 0.30, 0.02), Vector3(0.34, -0.12, 0.22), Vector3(0, 10, 12), cream)
	r.rotation_degrees = Vector3(-5, 12, 0)

# ---- 小刀：钢刃 + 黑柄 + 护手
func _icon_knife(r: Node3D) -> void:
	var blade := _mat(Color(0.72, 0.74, 0.77), 0.18, 0.92)
	var edge := _mat(Color(0.88, 0.90, 0.93), 0.10, 0.95)
	var grip := _mat(Color(0.08, 0.08, 0.09), 0.72, 0.05)
	var steel := _mat(Color(0.50, 0.52, 0.55), 0.3, 0.9)
	_box(r, Vector3(0.065, 0.40, 0.014), Vector3(0, 0.22, 0), Vector3.ZERO, blade)
	_box(r, Vector3(0.020, 0.36, 0.016), Vector3(0.028, 0.22, 0), Vector3.ZERO, edge)
	# 刀尖：转 45° 的小块
	_box(r, Vector3(0.046, 0.10, 0.014), Vector3(0, 0.44, 0), Vector3(0, 0, 45), blade)
	_box(r, Vector3(0.15, 0.035, 0.06), Vector3(0, 0.005, 0), Vector3.ZERO, steel)
	_box(r, Vector3(0.08, 0.22, 0.05), Vector3(0, -0.13, 0), Vector3.ZERO, grip)
	for i in range(3):
		_cyl(r, 0.018, 0.018, 0.06, Vector3(0, -0.06 - 0.055 * i, 0),
			Vector3(90, 0, 0), steel, 10)
	r.rotation_degrees = Vector3(0, 0, 24)

# ---- 闹钟：双铃 + 表盘 + 指针
func _icon_clock(r: Node3D) -> void:
	var brass := _mat(Color(0.62, 0.48, 0.22), 0.32, 0.8)
	var face := _mat(Color(0.94, 0.92, 0.84), 0.6, 0.0)
	var dark := _mat(Color(0.10, 0.10, 0.09), 0.7, 0.2)
	var hand := _mat(Color(0.08, 0.08, 0.07), 0.6, 0.1)
	_cyl(r, 0.34, 0.34, 0.14, Vector3.ZERO, Vector3(90, 0, 0), brass, 32)
	_cyl(r, 0.285, 0.285, 0.025, Vector3(0, 0, 0.082), Vector3(90, 0, 0), face, 32)
	_torus(r, 0.275, 0.300, Vector3(0, 0, 0.088), Vector3(90, 0, 0), brass)
	for i in range(12):
		var a := TAU * float(i) / 12.0
		var p := Vector3(sin(a) * 0.225, cos(a) * 0.225, 0.098)
		var tick_h: float = 0.055 if i % 3 == 0 else 0.035
		_box(r, Vector3(0.018, tick_h, 0.006), p, Vector3(0, 0, -rad_to_deg(a)), hand)
	_box(r, Vector3(0.018, 0.17, 0.008), Vector3(0, 0.06, 0.105), Vector3(0, 0, 28), hand)
	_box(r, Vector3(0.014, 0.13, 0.008), Vector3(0.04, -0.02, 0.107), Vector3(0, 0, -55), hand)
	_cyl(r, 0.020, 0.020, 0.02, Vector3(0, 0, 0.11), Vector3(90, 0, 0), brass, 12)
	for sx in [-1.0, 1.0]:
		_sphere(r, 0.105, Vector3(0.22 * sx, 0.36, 0), Vector3(1.0, 0.9, 0.9), brass)
		_cyl(r, 0.025, 0.025, 0.10, Vector3(0.22 * sx, 0.27, 0), Vector3.ZERO, brass, 10)
		_cyl(r, 0.030, 0.030, 0.10, Vector3(0.22 * sx, -0.38, 0), Vector3.ZERO, dark, 10)
	_torus(r, 0.06, 0.10, Vector3(0, 0.43, 0), Vector3(90, 0, 0), brass)
	r.rotation_degrees = Vector3(-4, 14, 0)

# ---- 背包：帆布包体 + 前袋 + 扣具
func _icon_backpack(r: Node3D) -> void:
	var canvas := _tex_mat(WOOL_TEX, Color(0.58, 0.55, 0.38), 0.95, 0.0,
		Vector3(1.8, 1.8, 1.0))
	var canvas2 := _tex_mat(WOOL_TEX, Color(0.44, 0.42, 0.29), 0.95, 0.0,
		Vector3(1.8, 1.8, 1.0))
	var dark := _mat(Color(0.10, 0.10, 0.09), 0.85, 0.0)
	var metal := _mat(Color(0.55, 0.56, 0.55), 0.35, 0.8)
	_box(r, Vector3(0.56, 0.68, 0.30), Vector3.ZERO, Vector3.ZERO, canvas)
	_box(r, Vector3(0.38, 0.30, 0.12), Vector3(0, -0.14, 0.19), Vector3.ZERO, canvas2)
	_box(r, Vector3(0.58, 0.20, 0.32), Vector3(0, 0.31, 0), Vector3(-6, 0, 0), canvas2)
	_box(r, Vector3(0.40, 0.02, 0.02), Vector3(0, 0.40, 0.17), Vector3.ZERO, dark)
	for sx in [-1.0, 1.0]:
		_box(r, Vector3(0.05, 0.03, 0.34), Vector3(0.29 * sx, 0.06, 0), Vector3.ZERO, dark)
		_box(r, Vector3(0.06, 0.09, 0.035), Vector3(0.14 * sx, 0.21, 0.20), Vector3.ZERO, metal)
		_box(r, Vector3(0.05, 0.36, 0.03), Vector3(0.20 * sx, -0.06, -0.17), Vector3.ZERO, dark)
	_torus(r, 0.06, 0.10, Vector3(0, 0.44, 0), Vector3(90, 0, 0), dark)
	_box(r, Vector3(0.30, 0.02, 0.02), Vector3(0, 0.02, 0.255), Vector3.ZERO, dark)
	r.rotation_degrees = Vector3(-3, -14, 0)

# ---- 冲压币：一摞铜币 + 一枚立起来
func _icon_coin(r: Node3D) -> void:
	var gold := _mat(Color(0.78, 0.62, 0.24), 0.24, 0.95)
	var gold2 := _mat(Color(0.60, 0.46, 0.16), 0.35, 0.9)
	var dark := _mat(Color(0.36, 0.27, 0.10), 0.5, 0.8)
	for i in range(6):
		var off := Vector3(0.012 * (i % 3) - 0.012, -0.30 + 0.032 * i, 0.01 * (i % 2))
		_cyl(r, 0.235, 0.235, 0.028, off, Vector3(0, 0, 6 * i - 12), gold if i % 2 == 0 else gold2, 32)
	# 立起来的一枚
	_cyl(r, 0.235, 0.235, 0.028, Vector3(0.02, 0.12, -0.16), Vector3(90, 0, 0), gold, 32)
	_torus(r, 0.165, 0.205, Vector3(0.02, 0.12, -0.142), Vector3(90, 0, 0), gold2)
	_box(r, Vector3(0.05, 0.16, 0.010), Vector3(0.02, 0.12, -0.138), Vector3(0, 0, 20), dark)
	_box(r, Vector3(0.13, 0.05, 0.010), Vector3(0.02, 0.12, -0.138), Vector3(0, 0, 20), dark)
	r.rotation_degrees = Vector3(-8, 16, 0)
