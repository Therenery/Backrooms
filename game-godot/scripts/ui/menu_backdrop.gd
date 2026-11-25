extends Control
## 主菜单背景：一条**真的一定点透视走廊**，跑在 SubViewport 里。
##
## 为什么不用一张贴图平移：网页原型靠 CSS 透视 + 指针视差做出了"纵深"，
## 真正让画面有纵深的是**透视收敛**和**灯的远近**，视差只负责一点轻微的错位感。
## 这里直接建 3D：相机横移/俯仰一点点，近处的墙就大幅位移、远处的墙几乎不动，
## 灯光和阴影也跟着真实变化。
##
## 隐藏时把 SubViewport 的更新关掉，不白烧 GPU。

const CORRIDOR_W := 3.4
const CORRIDOR_LEN := 70.0
const WALL_H := 3.1
const LAMP_GAP := 4.6
## SubViewport 渲染边长上限。_tex_rect 是 STRETCH_SCALE，渲染小一点观感不变，
## 但 4K / 多屏拉伸时按原尺寸渲染是纯浪费填充率。
const RENDER_MAX := 1600.0

var vp: SubViewport
var cam: Camera3D
var _tex_rect: TextureRect
var _shadow: TextureRect
var _t := 0.0
var _mx := 0.0          # 平滑后的鼠标偏移 -1..1
var _mouse_seen := false   # 鼠标动过没有
var _my := 0.0
var _fig: MeshInstance3D
var _fig_mat: StandardMaterial3D
var _lamps: Array = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vp = SubViewport.new()
	vp.name = "CorridorViewport"
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.size = Vector2i(1280, 720)
	add_child(vp)
	_tex_rect = TextureRect.new()
	_tex_rect.name = "View"
	_tex_rect.texture = vp.get_texture()
	_tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	# 背景必须"退到后面去"：它是衬底，主角留给前景。
	# 不压暗的话墙纸本身很亮，菜单上的金色文字会全部糊在浅色背景里。
	_tex_rect.modulate = Color(0.56, 0.53, 0.42)
	_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tex_rect)
	# 随鼠标移动的“黑影”：一层相乘混合的径向渐变。
	# 3D 里的灯随视角变的是“亮”；这层补的是“暗”——
	# 鼠标往右，暗部往左压，两股一起动才有原型里那种“有东西在动”的感觉。
	_shadow = TextureRect.new()
	_shadow.name = "Shadow"
	_shadow.texture = _shadow_tex()
	_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shadow.stretch_mode = TextureRect.STRETCH_SCALE
	_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mul := CanvasItemMaterial.new()
	mul.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
	_shadow.material = mul
	add_child(_shadow)
	_build()
	# 两条信号都接：拖窗口走 size_changed，而首帧布局、重新挂载这类
	# "父节点尺寸刚算出来"的情况只发自己的 resized。重复连接会让 _resize
	# 跑两遍（虽然幂等，但没必要），所以先判一次。
	var v := get_viewport()
	if v != null and not v.size_changed.is_connected(_resize):
		v.size_changed.connect(_resize)
	if not resized.is_connected(_resize):
		resized.connect(_resize)
	_resize()

func _resize() -> void:
	if vp == null or not is_instance_valid(vp):
		return
	var s := _viewport_size()
	if s.x < 8.0 or s.y < 8.0:
		return
	var k := minf(1.0, RENDER_MAX / maxf(s.x, s.y))
	vp.size = Vector2i(maxi(8, int(s.x * k)), maxi(8, int(s.y * k)))
	if _shadow != null and is_instance_valid(_shadow):
		# 比视口大一圈：阴影中心要能跟着鼠标跑到画面边缘之外
		_shadow.size = s * 1.75
		# 尺寸一变就得立刻重算位置：只改 size 不挪 position 的话，
		# 改完窗口到下一帧之间会在边缘露出一条没盖住的硬边。
		_place_shadow(s)

## 视口尺寸。首帧布局前自己的 size 还是 0，这时退回视口矩形，
## 否则会把 0 塞进 vp.size / 阴影尺寸里，除零或退化成 0 尺寸贴图。
func _viewport_size() -> Vector2:
	var s := size
	if s.x < 8.0 or s.y < 8.0:
		s = get_viewport_rect().size
	return s

## 阴影层位置只由（视口尺寸, 归一化鼠标）决定，抽出来给 _resize 和 _process 共用。
## _mx/_my 这里再夹一次：平滑插值理论上不会越界，但窗口尺寸瞬间缩到很小、
## 或外部把 _mx 写坏时，夹一次能保证阴影中心永远落在 ±0.24 视口内，
## 配合 1.75 倍尺寸，任何缩放下都不会露出底边。
func _place_shadow(s: Vector2) -> void:
	if _shadow == null or not is_instance_valid(_shadow):
		return
	var ss := _shadow.size
	_shadow.position = Vector2(
		(s.x - ss.x) * 0.5 - clampf(_mx, -1.0, 1.0) * s.x * 0.24,
		(s.y - ss.y) * 0.5 - clampf(_my, -1.0, 1.0) * s.y * 0.20)

## 鼠标位置 → -1..1 的归一化值。
## 窗口失焦、鼠标拖到窗口外、多屏上跑到另一块屏时，get_mouse_position()
## 可能是负数或大于视口尺寸，直接除会得到 >1 的值把镜头顶进墙里；
## 这里先夹回矩形内，落在窗口外的再折半，避免"鼠标在屏幕外，镜头贴死一边"。
func _mouse_norm() -> Vector2:
	var vr := get_viewport().get_visible_rect()
	var s := vr.size
	if s.x < 1.0 or s.y < 1.0:
		return Vector2.ZERO
	var m := get_viewport().get_mouse_position() - vr.position
	var inside := Rect2(Vector2.ZERO, s).has_point(m)
	m = Vector2(clampf(m.x, 0.0, s.x), clampf(m.y, 0.0, s.y))
	var n := Vector2(m.x / s.x - 0.5, m.y / s.y - 0.5) * 2.0
	if not inside:
		n *= 0.5
	return n.clamp(Vector2(-1.0, -1.0), Vector2(1.0, 1.0))

func _notification(what: int) -> void:
	# 失焦后鼠标位置就不再更新了，继续拿最后一帧的值会把镜头永久卡在偏的一侧。
	# 回到"没动过鼠标"的状态，让镜头自己缓回中线。
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_mouse_seen = false

## 主菜单隐藏时停掉渲染
func set_active(on: bool) -> void:
	if vp == null or not is_instance_valid(vp):
		return
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	set_process(on)
	# 隐藏期间窗口可能被拖过大小（切全屏时 size_changed 也不一定来），
	# 重新显示前补一次同步，免得拿旧尺寸算阴影位置。
	if on:
		_resize()

func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_mouse_seen = true

func _process(delta: float) -> void:
	# 卡帧（加载/断点）时 delta 可能到几秒，直接用会让镜头瞬移，先夹住。
	var dt := clampf(delta, 0.0, 0.1)
	_t += delta
	var sz := _viewport_size()
	var tx := 0.0
	var ty := 0.0
	# 鼠标还没动过时不要按 (0,0) 算——那等于把镜头推到走廊最左边，
	# 左右墙的明暗会彻底失衡（左边贴脸、右边背光），截图里特别明显。
	if _mouse_seen:
		var n := _mouse_norm()
		tx = n.x
		ty = n.y
	# 指数平滑：和帧率无关（原来 delta*3.2 的写法在 30fps / 144fps 下手感差一截），
	# 偶尔卡一帧也不会跳。
	var k := 1.0 - exp(-3.2 * dt)
	_mx = clampf(_mx + (tx - _mx) * k, -1.0, 1.0)
	_my = clampf(_my + (ty - _my) * k, -1.0, 1.0)
	if cam != null and is_instance_valid(cam):
		# 横移 + 轻微俯仰：近处墙面位移大、远处几乎不动，这就是纵深感的来源
		# 幅度别太大：走廊只有 3.4 米宽，横移 0.6 米就等于把镜头贴到墙上了
		cam.position = Vector3(_mx * 0.40, 1.62 - _my * 0.26, 0.0)
		cam.rotation = Vector3(-_my * 0.030, -_mx * 0.032, _mx * 0.010)
	_place_shadow(sz)
	# 远处的影子：靠近就淡掉（和游戏里同一条规则）
	if _fig_mat != null:
		var near := 1.0 - clampf(Vector2(_mx, _my).length() * 0.55, 0.0, 1.0)
		var breathe := 0.72 + 0.28 * sin(_t * 0.55)
		_fig_mat.albedo_color.a = clampf(near * 0.85 * breathe, 0.0, 0.85)
	# 灯管轻微闪烁（镇流器老了）
	for i in range(_lamps.size()):
		var l: OmniLight3D = _lamps[i]
		if l == null or not is_instance_valid(l):
			continue
		var seed_v := float(i) * 3.7
		var f := 0.94 + 0.06 * sin(_t * 2.3 + seed_v) + 0.03 * sin(_t * 17.0 + seed_v * 2.0)
		if fmod(_t + seed_v, 7.5) < 0.09:
			f *= 0.35
		l.light_energy = 1.30 * f

## 径向渐变：中心最暗（相乘时压暗），边缘纯白（相乘等于不变）。
func _shadow_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(0.62, 0.58, 0.46))
	g.set_color(1, Color(1, 1, 1))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t

func _build() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	# 走廊尽头是敞开的（没有挡板），背景色会直接出现在消失点上。
	# 原来这里几乎是纯黑，所以"远处"看起来像一个黑洞，缺少被雾吃掉的走廊感。
	env.background_color = Color(0.55, 0.50, 0.34)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.80, 0.74, 0.52)
	env.ambient_light_energy = 0.40
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 1.4
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.10
	env.glow_hdr_threshold = 1.05
	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 2.0
	env.fog_enabled = true
	env.fog_light_color = Color(1.0, 0.92, 0.66)
	env.fog_light_energy = 1.0
	env.fog_density = 0.034
	we.environment = env
	vp.add_child(we)

	cam = Camera3D.new()
	cam.fov = 68.0
	cam.position = Vector3(0, 1.62, 0)
	vp.add_child(cam)
	cam.make_current()

	var wall_col := Color(0.85, 0.80, 0.54)
	var floor_col := Color(0.75, 0.68, 0.45)
	var ceil_col := Color(0.89, 0.84, 0.61)
	var mat_wall: Material = Geom.pbr_texture("yellow_wallpaper", 1.6, wall_col)
	var mat_floor: Material = Geom.pbr_texture("dirty_carpet", 1.5, floor_col)
	var mat_ceil: Material = Geom.pbr_texture("ceiling_interior", 1.2, ceil_col)

	# 地面 / 天花板
	_plane(Vector2(CORRIDOR_W, CORRIDOR_LEN), Vector3(0, 0, -CORRIDOR_LEN * 0.5), Vector3(-90, 0, 0), mat_floor)
	_plane(Vector2(CORRIDOR_W, CORRIDOR_LEN), Vector3(0, WALL_H, -CORRIDOR_LEN * 0.5), Vector3(90, 0, 0), mat_ceil)
	# 左右墙
	_plane(Vector2(CORRIDOR_LEN, WALL_H), Vector3(-CORRIDOR_W * 0.5, WALL_H * 0.5, -CORRIDOR_LEN * 0.5), Vector3(0, 90, 0), mat_wall)
	_plane(Vector2(CORRIDOR_LEN, WALL_H), Vector3(CORRIDOR_W * 0.5, WALL_H * 0.5, -CORRIDOR_LEN * 0.5), Vector3(0, -90, 0), mat_wall)
	# 踢脚线：墙与地毯的交接如果是一条纯粹的色块硬边，整面墙会显得像贴纸。
	# 一条 12cm 的深色踢脚线就能把地面和墙面分开，还顺带给近景加了一道斜线。
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.32, 0.28, 0.19)
	base_mat.roughness = 0.85
	for sx in [-1.0, 1.0]:
		var bm := MeshInstance3D.new()
		var bb := BoxMesh.new()
		bb.size = Vector3(0.07, 0.12, CORRIDOR_LEN)
		bm.mesh = bb
		bm.material_override = base_mat
		bm.position = Vector3(sx * (CORRIDOR_W * 0.5 - 0.035), 0.06, -CORRIDOR_LEN * 0.5)
		vp.add_child(bm)
	# 尽头不再放挡板：雾在 70 米外自己把走廊吃掉，
	# 硬挡板会在消失点立起一根看得见的"柱子"。

	# 吊顶灯管 + 灯
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1.0, 0.98, 0.90)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.96, 0.82)
	lamp_mat.emission_energy_multiplier = 3.2
	var z := -1.2
	var idx := 0
	while z > -CORRIDOR_LEN + 3.0:
		var panel := MeshInstance3D.new()
		var pbm := BoxMesh.new()
		pbm.size = Vector3(1.30, 0.07, 0.42)
		panel.mesh = pbm
		panel.material_override = lamp_mat
		panel.position = Vector3(0, WALL_H - 0.05, z)
		vp.add_child(panel)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.95, 0.78)
		l.light_energy = 1.30
		l.omni_range = 8.0
		l.omni_attenuation = 1.1
		l.position = Vector3(0, WALL_H - 0.22, z)
		l.shadow_enabled = false
		vp.add_child(l)
		_lamps.append(l)
		z -= LAMP_GAP
		idx += 1

	# 远处的人影（永远模糊，盯着它就会消失）
	_fig = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.62, 1.80)
	_fig.mesh = qm
	_fig_mat = StandardMaterial3D.new()
	_fig_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fig_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fig_mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	_fig_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fig_mat.albedo_color = Color(0.10, 0.10, 0.07, 0.75)
	_fig_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_fig.material_override = _fig_mat
	_fig.position = Vector3(0.25, 0.95, -17.0)
	vp.add_child(_fig)

func _plane(size: Vector2, pos: Vector3, rot_deg: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	# 关键：PlaneMesh 默认躺在 XZ 平面（FACE_Y），size 的 y 表示**进深**，高度走 x。
	# 不显式指定 FACE_Z 的话，下面所有绕轴旋转都会把地板转成竖墙——
	# 第一版"走廊"其实是一堆立起来的板子，消失点那里那根黑柱子就是其中一块的侧边。
	pm.orientation = PlaneMesh.FACE_Z
	pm.size = size
	mi.mesh = pm
	# PlaneMesh 是单面的，法线一旦朝外，整块面就被背面剔除掉——
	# 第一版天花板就是这么消失的：画面上方一片黑，中间只剩墙缝。
	# 这里复制一份材质开双面，不去动 Geom 里共享的那份。
	var m2: Material = mat
	if mat is StandardMaterial3D:
		var sm: StandardMaterial3D = (mat as StandardMaterial3D).duplicate()
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		m2 = sm
	mi.material_override = m2
	mi.position = pos
	mi.rotation_degrees = rot_deg
	vp.add_child(mi)
	return mi
