extends Node3D
## 随机切出点：在较暗处随机生成、随机消失的可切出墙。
## 穿过即黑屏一下切换到目标层级（一般无音效特效；入水切出除外）。
## 生成倾向暗处；生命周期随机；玩家移开视线后可能提前消失上限。

class Tear:
	var id: int
	var node: Node3D
	var mat: ShaderMaterial
	var mats: Array = []
	var target: String
	var surface: String
	var born: float
	var life: float
	var seed: float
	var next: Node3D = null
	var snd_cd := 0.0     # 下一次发定位音的倒计时
	## 联机编号：主机给每个切出点一个号，客户端按这个号认人。
	## 单机时是 -1，表示这件事跟联机无关。
	var net_uid: int = -1

var _tears: Array[Tear] = []
var _uid := 1
var _rng := RandomNumberGenerator.new()

# =====================================================================================
# 切出点形态：不要永远是两块一样的矩形贴片。
# 每种形态都是程序化生成的 ArrayMesh，UV 归一化到 0..1，顶点绕序保证法线朝 +Z。
# 形状自带随机旋转（在形状内部烘焙），不影响之后按墙面朝上的定向。
# =====================================================================================

const TEAR_SHAPES := ["rect", "shard", "jagged", "slit", "hole", "crack", "blocks"]

## 给切出点挑一个形态。def 里可以用 tear_shapes 指定允许的形态列表。
func _pick_shape() -> String:
	var allowed: Array = _def.get("tear_shapes", TEAR_SHAPES)
	if allowed.is_empty():
		allowed = TEAR_SHAPES
	# 一部分层偏固定形态（比如裂缝层不出碎片）
	if _def.get("tear_only_slit", false):
		return "slit"
	return str(allowed[_rng.randi() % allowed.size()])

## 生成指定形态的网格。w/h 是外形半宽/半高。
func _shape_faces(shape: String, hw: float, hh: float) -> Array:
	var seed := _rng.randf() * 1000.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed)
	var verts: Array = []      # Vector3
	var faces: Array = []      # [[a,b,c], ...]
	var uvs: Array = []        # Vector2

	# 把归一化坐标 (-1..1) 映射到实际尺寸，并归一化 UV
	var place := func(x: float, y: float) -> Array:
		return [Vector3(x * hw, y * hh, 0.0), Vector2(x * 0.5 + 0.5, y * 0.5 + 0.5)]

	# 在形状内部做一次随机旋转，避免所有切出点都是正着的
	var rot := rng.randf() * TAU
	var cr := cos(rot)
	var sr := sin(rot)
	var spin := func(x: float, y: float) -> Vector2:
		return Vector2(x * cr - y * sr, x * sr + y * cr)

	match shape:
		"shard":
			# 参差碎片：一圈噪声轮廓，从第 0 个点扇形三角化。
			# 注意：verts 是从空数组开始的，**轮廓第一个点就是索引 0**，
			# 所以扇形索引是 [0, i, i+1]，不能再 +1（那是越界）。
			var n := 16 + rng.randi() % 10
			for i in range(n):
				var a := float(i) / float(n) * TAU
				var r := 0.72 + 0.30 * sin(a * 3.0 + seed) * cos(a * 2.0 - seed)
				r += (rng.randf() - 0.5) * 0.22
				if rng.randf() < 0.12:
					r -= 0.32                       # 豁口
				r = clampf(r, 0.34, 1.05)
				var o: Vector2 = spin.call(cos(a) * r, sin(a) * r)
				var pd: Array = place.call(o.x, o.y)
				verts.append(pd[0]); uvs.append(pd[1])
			for i in range(n):
				faces.append([0, i, (i + 1) % n])
		"jagged":
			# 锯齿块：把矩形四条边走一圈，每个点都朝外抖动一下。
			# 注意必须是**单一闭合环**：四个角只能各出现一次。
			# 之前写成"每条边都含两个端点"，四个角被算了两次、环不闭合，
			# 收尾时 ((i+1)%m)+1 会算出 m+1，直接数组越界。
			var steps := 7
			var outline: Array = []
			# 上边（左->右），跳过右端点
			for i in range(steps):
				outline.append(Vector2(lerpf(-1.0, 1.0, float(i) / float(steps)), 1.0))
			# 右边（上->下）
			for i in range(steps):
				outline.append(Vector2(1.0, lerpf(1.0, -1.0, float(i) / float(steps))))
			# 下边（右->左）
			for i in range(steps):
				outline.append(Vector2(lerpf(1.0, -1.0, float(i) / float(steps)), -1.0))
			# 左边（下->上），跳过起始的角点
			for i in range(steps):
				outline.append(Vector2(-1.0, lerpf(-1.0, 1.0, float(i) / float(steps))))
			# 抖动：朝外推一点，形成锯齿
			for i in range(outline.size()):
				var p: Vector2 = outline[i]
				var dir := p.normalized()
				outline[i] = p + dir * (rng.randf() - 0.35) * 0.28
			for p in outline:
				var o: Vector2 = spin.call(p.x, p.y)
				var pd: Array = place.call(o.x, o.y)
				verts.append(pd[0]); uvs.append(pd[1])
			var m := outline.size()
			for i in range(m):
				faces.append([0, i, (i + 1) % m])
		"slit":
			# 细长竖缝：两边轻微起伏
			var steps := 12
			var left: Array = []
			var right: Array = []
			for i in range(steps + 1):
				var t := float(i) / float(steps)
				var wob := (rng.randf() - 0.5) * 0.10
				left.append(Vector2(-0.16 + wob, lerpf(1.0, -1.0, t)))
				right.append(Vector2(0.16 + wob, lerpf(1.0, -1.0, t)))
			for p in left + right:
				var o: Vector2 = spin.call(p.x, p.y)
				var pd: Array = place.call(o.x, o.y)
				verts.append(pd[0]); uvs.append(pd[1])
			for i in range(steps):
				faces.append([i, i + 1, steps + 1 + i + 1])
				faces.append([i, steps + 1 + i + 1, steps + 1 + i])
		"hole":
			# 不规则圆洞：低频轮廓 + 毛边
			var n := 20
			for i in range(n):
				var a := float(i) / float(n) * TAU
				var r := 0.85 + 0.18 * sin(a * 2.0 + seed * 1.3)
				r += (rng.randf() - 0.5) * 0.16
				r = clampf(r, 0.5, 1.05)
				var o: Vector2 = spin.call(cos(a) * r, sin(a) * r)
				var pd: Array = place.call(o.x, o.y)
				verts.append(pd[0]); uvs.append(pd[1])
			for i in range(n):
				faces.append([0, i, (i + 1) % n])
		"crack":
			# 横向裂缝：上下两条锯齿边
			var steps := 14
			var top: Array = []
			var bot: Array = []
			for i in range(steps + 1):
				var t := float(i) / float(steps)
				var x := lerpf(-1.0, 1.0, t)
				top.append(Vector2(x, 0.32 + (rng.randf() - 0.5) * 0.45))
				bot.append(Vector2(x, -0.32 + (rng.randf() - 0.5) * 0.45))
			for p in top + bot:
				var o: Vector2 = spin.call(p.x, p.y)
				var pd: Array = place.call(o.x, o.y)
				verts.append(pd[0]); uvs.append(pd[1])
			for i in range(steps):
				faces.append([i, i + 1, steps + 1 + i + 1])
				faces.append([i, steps + 1 + i + 1, steps + 1 + i])
		"blocks":
			# 碎块网格：几块错位的方块（像显存坏了）
			var cols := 2 + rng.randi() % 3
			var rows := 2 + rng.randi() % 3
			for cy in range(rows):
				for cx in range(cols):
					if rng.randf() < 0.25:
						continue                        # 缺块
					var x0 := -1.0 + 2.0 * float(cx) / float(cols)
					var y0 := -1.0 + 2.0 * float(cy) / float(rows)
					var x1 := -1.0 + 2.0 * float(cx + 1) / float(cols)
					var y1 := -1.0 + 2.0 * float(cy + 1) / float(rows)
					var ox := (rng.randf() - 0.5) * 0.12
					var oy := (rng.randf() - 0.5) * 0.12
					var base := verts.size()
					for c in [Vector2(x0 + ox, y1 + oy), Vector2(x1 + ox, y1 + oy),
							Vector2(x1 + ox, y0 + oy), Vector2(x0 + ox, y0 + oy)]:
						var o: Vector2 = spin.call(c.x, c.y)
						var pd: Array = place.call(o.x, o.y)
						verts.append(pd[0]); uvs.append(pd[1])
					faces.append([base, base + 1, base + 2])
					faces.append([base, base + 2, base + 3])
		_:
			# rect：基础矩形（保留原来的观感）
			var corners := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
			for c in corners:
				var o: Vector2 = spin.call(c.x, c.y)
				var pd: Array = place.call(o.x, o.y)
				verts.append(pd[0]); uvs.append(pd[1])
			faces.append([0, 1, 2])
			faces.append([0, 2, 3])
	return [verts, faces, uvs]

## 把形状转成 ArrayMesh。带索引防御：形状生成万一写出越界索引，
## 宁愿少画一个面也不要让整个游戏崩掉。
func _shape_mesh(shape: String, hw: float, hh: float) -> ArrayMesh:
	var data: Array = _shape_faces(shape, hw, hh)
	var verts: Array = data[0]
	var faces: Array = data[1]
	var uvs: Array = data[2]
	var n := verts.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bad := 0
	for f in faces:
		var ok := true
		for idx in f:
			var i: int = idx
			if i < 0 or i >= n:
				ok = false
				break
		if not ok:
			bad += 1
			continue
		for idx in f:
			var i: int = idx
			st.set_normal(Vector3.BACK)
			st.set_uv(uvs[i])
			st.add_vertex(verts[i])
	if bad > 0:
		push_warning("noclip: 形状 %s 有 %d 个面索引越界，已跳过" % [shape, bad])
	return st.commit()
var _level: Node3D
var _def: Dictionary = {}
var _player: Node3D
var _shader: Shader = preload("res://assets/shaders/zfight.gdshader")

func setup(level: Node3D, def: Dictionary, rng: RandomNumberGenerator) -> void:
	_level = level
	_def = def
	_rng = rng

func _process(delta: float) -> void:
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
		if _player == null:
			return
	var campos: Vector3 = _player.get_camera_pos()
	var camdir: Vector3 = _player.get_camera_forward()
	var speed: float = _player.get_speed2d()
	for t in _tears:
		for m in t.mats:
			(m as ShaderMaterial).set_shader_parameter("cam_pos", campos)
			(m as ShaderMaterial).set_shader_parameter("cam_dir", camdir)
			(m as ShaderMaterial).set_shader_parameter("cam_speed", speed)
		_tick_tear_sense(t, delta, campos, camdir, speed)

## 切出点的"可感知性"：一层几乎看不见的自发光 + 一个 3D 定位音。
##
## 自发光必须极弱。切出点的外观是"两块贴图打架的坏点"，靠明灭闪烁被认出来；
## 这里加的亮度只是让它在全黑的走廊尽头不至于完全隐形，亮度和观察者正对程度、
## 移动速度同步变化，和 shader 里的闪烁节奏是同一条曲线。
##
## 声音只负责"方向感"：15 米内可闻，越近间隔越短。素材不在时 Audio 返回 null，
## 这里什么都不做，不报错。
func _tick_tear_sense(t: Tear, delta: float, campos: Vector3, camdir: Vector3, speed: float) -> void:
	if t.node == null or not is_instance_valid(t.node):
		return
	var to: Vector3 = t.node.global_position - campos
	var dist := to.length()
	if dist > 16.0:
		return
	var facing := 0.0
	if dist > 0.05:
		facing = clampf(camdir.dot(to / dist), 0.0, 1.0)
	var strength := 1.0
	var first: ShaderMaterial = t.mats[0] if not t.mats.is_empty() else null
	if first != null:
		# 材质没显式设过 strength 时 get_shader_parameter 返回 null，
		# 直接 float(null) 会每帧报脚本错误，这里按默认 1.0 处理
		var sv = first.get_shader_parameter("strength")
		if sv != null:
			strength = float(sv)
	# 观察者正对时最亮，侧对几乎不亮；走动时亮一点，站着不动更暗
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * (2.4 + 4.0 * facing + speed * 0.5) + t.seed)
	var glow := (0.030 + 0.055 * facing + 0.020 * clampf(speed / 5.0, 0.0, 1.0)) * pulse * strength
	for m in t.mats:
		(m as ShaderMaterial).set_shader_parameter("emission", glow)
	# 定位音：越近越密
	if dist > 15.0:
		return
	t.snd_cd -= delta
	if t.snd_cd > 0.0:
		return
	t.snd_cd = lerpf(0.65, 2.6, clampf((dist - 2.0) / 13.0, 0.0, 1.0)) * randf_range(0.85, 1.15)
	Audio.play_world("glitch/phase_" + str(randi_range(1, 5)), t.node.global_position,
		lerpf(-12.0, -26.0, clampf(dist / 15.0, 0.0, 1.0)), randf_range(0.88, 1.06))

func active_count() -> int:
	return _tears.size()

func max_tears() -> int:
	return int(_def.get("tear_max", 0))

func tear_disabled() -> bool:
	return _def.get("tear_disabled", false) or max_tears() <= 0

## 服务器周期性尝试生成
func tick_spawn() -> void:
	if tear_disabled():
		return
	if Net.connected and not Net.is_server:
		return
	if active_count() >= max_tears():
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var spot := _find_dark_spot(p.global_position)
	if spot["pos"] == Vector3.INF:
		return
	var target := _pick_target(spot["surface"])
	spawn_tear(spot["pos"], spot["normal"], target, spot["surface"])

func _pick_target(surface: String) -> String:
	var exits: Array = _def.get("exits", [])
	var pool := []
	for e in exits:
		if e.get("kind", "") != "noclip":
			continue
		var es := str(e.get("surface", "any"))
		if es == "any" or es == surface:
			pool.append(e)
	if pool.is_empty():
		# 兜底：用主群邻接图
		var fb := Levels.fallback_targets(str(_def.get("id", "")))
		if fb.is_empty():
			return ""
		return fb[_rng.randi() % fb.size()]
	var pick := Game.pick_weighted(pool)
	return Game.resolve_exit_target(str(_def.get("id", "")), pick)

## 暗处采样：离所有灯至少一定距离、离玩家 8~38m
func _find_dark_spot(around: Vector3) -> Dictionary:
	# 第一阶段按 Wiki 的"倾向生成在较暗的地方"带暗偏置找；
	# 24 次全被拒（车库/酒店这类灯密的明亮层，实测成功率 <10%，出现过
	# 整整 90 秒刷不出一个切出点）就退到无偏置的第二阶段——
	# 暗处是偏好，不能变成"这层永远出不了口"。
	var res := _find_spot_with_bias(around, true)
	if res.is_empty():
		res = _find_spot_with_bias(around, false)
	return res

func _find_spot_with_bias(around: Vector3, bias_dark: bool) -> Dictionary:
	var light_pts: Array = _level.get_meta("light_points", []) if _level.has_meta("light_points") else []
	var walkable: Array = _level.get_meta("walk_points", []) if _level.has_meta("walk_points") else []
	if walkable.is_empty():
		return {"pos": Vector3.INF}
	# 距离窗口：**比原来收近很多**（原 7~40 米，实测常落在 40 米外）。
	# 玩家反馈"看不见切出点"——4 个切出点散在 92×92 米的一块无限迷宫里，
	# 40 米外基本碰不到。收到 5~18 米，走几步就该遇到一个。
	# 注意这个值要和 TILE 尺寸协调：太近会贴着玩家脸上冒出来。
	const NEAR := 5.0
	const FAR := 18.0
	for i in range(24):
		var cell = walkable[_rng.randi() % walkable.size()]
		var pos: Vector3 = cell
		pos.y = 1.15
		var dp := pos.distance_to(around)
		if dp < NEAR or dp > FAR:
			continue
		if bias_dark:
			var mind := 999.0
			for lp in light_pts:
				mind = minf(mind, pos.distance_to(lp))
			if mind < 5.0 and _rng.randf() < 0.8:
				continue  # 亮处大概率不生成
		# 表面：墙面为主；也支持地板/天花板/空中
		var surface := _pick_surface()
		# **用真实射线找附着点**。
		# 原来这里是把格子中心加上一个凭空假设的法线偏移（pos + normal*-0.02），
		# 结果切出点经常浮在空气里、或者插进墙里，完全不依附几何。
		# 现在朝各个方向打射线，打到哪个面就贴在哪个面上。
		var att := _find_attachment(pos, surface)
		if att.is_empty() and surface != "floor":
			# 大开间（车库格宽 8 米）里 6 米墙射线大多落空，天花板也常够不到。
			# 退而求其次贴地板：Wiki 允许切出点出现在任何位置。
			att = _find_attachment(pos, "floor")
		if att.is_empty():
			continue
		return att
	return {"pos": Vector3.INF}

## 朝指定类型的表面打射线，返回真实的附着点与法线。
## surface: "wall" / "floor" / "ceiling" / "air"
func _find_attachment(pos: Vector3, surface: String) -> Dictionary:
	var space := _level.get_world_3d().direct_space_state
	if space == null:
		return {}
	var probe := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, Geom.LAYER_WORLD)
	probe.collide_with_areas = false
	# 地板：从上往下打
	if surface == "floor":
		probe.from = pos + Vector3(0, 1.6, 0)
		probe.to = pos + Vector3(0, -1.2, 0)
		var h := space.intersect_ray(probe)
		if h.is_empty():
			return {}
		var n: Vector3 = h.get("normal", Vector3.UP)
		if n.y < 0.5:
			return {}          # 打到的是墙不是地板
		return {"pos": (h["position"] as Vector3) + n * 0.012, "normal": n, "surface": "floor"}
	# 天花板：从下往上打
	if surface == "ceiling":
		var up := float(_def.get("wall_h", 2.8))
		probe.from = pos + Vector3(0, 1.0, 0)
		probe.to = pos + Vector3(0, up + 0.8, 0)
		var h2 := space.intersect_ray(probe)
		if h2.is_empty():
			return {}
		var n2: Vector3 = h2.get("normal", Vector3.DOWN)
		if n2.y > -0.5:
			return {}
		return {"pos": (h2["position"] as Vector3) + n2 * 0.012, "normal": n2, "surface": "ceiling"}
	# 墙面：水平四个方向各试一次，取最近的
	var dirs := [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]
	dirs.shuffle()
	var best := {}
	var bd := 1e9
	for d: Vector3 in dirs:
		probe.from = pos + Vector3(0, 0.35, 0) if surface == "wall" else pos
		# 3.2 米够不到大房间（如停车场格宽 8 米）的墙，放宽到 6 米
		probe.to = probe.from + d * 6.0
		var h3 := space.intersect_ray(probe)
		if h3.is_empty():
			continue
		var n3: Vector3 = h3.get("normal", Vector3.ZERO)
		# 竖直墙面：法线的 y 分量要小
		if absf(n3.y) > 0.35:
			continue
		var dist: float = (probe.from as Vector3).distance_to(h3["position"])
		if dist < bd:
			bd = dist
			best = {"pos": (h3["position"] as Vector3) + n3 * 0.012, "normal": n3, "surface": surface}
	if not best.is_empty():
		return best
	# 空中（Level 11 这种）：不打射线，就在半空生成
	if surface == "air":
		return {"pos": pos + Vector3(0, 0.35, 0), "normal": Vector3.FORWARD, "surface": "air"}
	return {}

func _pick_surface() -> String:
	if _def.get("tear_wall_only", false):
		return "wall"
	if _def.get("tear_floor_bias", false):
		return "floor" if _rng.randf() < 0.7 else "wall"
	var r := _rng.randf()
	if _def.get("tear_anywhere", false):
		# Level 11：任何位置都可能有
		if r < 0.5: return "wall"
		if r < 0.72: return "floor"
		if r < 0.9: return "air"
		return "ceiling"
	if r < 0.8: return "wall"
	if r < 0.95: return "floor"
	return "ceiling"

## 生成一个切出点。
## net_uid >= 0：客户端按主机给的号建点，寿命也照主机给的算（life_sec > 0 时）。
## net_uid < 0：主机自己生成点，这时现编一个号，之后消失时通知客户端。
func spawn_tear(pos: Vector3, normal: Vector3, target: String, surface: String,
		net_uid := -1, life_sec := -1.0) -> void:
	if target == "":
		return
	var t := Tear.new()
	t.id = _uid
	_uid += 1
	t.target = target
	t.surface = surface
	t.born = Time.get_ticks_msec() / 1000.0
	# 寿命：Level 4 的出口在移开视线时消失 → 更短命
	if life_sec > 0.0:
		# 客户端用主机给的寿命，两边同一时刻消失
		t.life = life_sec
	else:
		t.life = _rng.randf_range(7.0, 22.0) if _def.get("tear_ephemeral", false) else _rng.randf_range(14.0, 45.0)
	t.seed = _rng.randf() * 100.0
	t.net_uid = net_uid
	if t.net_uid < 0 and Net.connected and Net.is_server:
		# 编号由主机统一发：按层各发各的会撞号，客户端就分不清谁是谁
		t.net_uid = Net.next_tear_uid()

	var root := Node3D.new()
	root.position = pos
	# 朝向：墙面让贴片与法线正交
	if surface == "wall" or surface == "air":
		var yaw := -atan2(normal.x, normal.z)
		root.rotation.y = yaw
	else:
		root.rotation.x = -PI / 2.0 if surface == "floor" else PI / 2.0
		root.rotation.z = _rng.randf() * PI * 2.0

	# 两张**错位**贴片 -> 视觉上的"贴图重合"冲突。形状按形态生成，不再永远是矩形。
	var shape := _pick_shape()
	t.set_meta("shape", shape)
	var base_w := 1.5 if (surface == "wall" or surface == "air") else 1.7
	var base_h := 2.0 if (surface == "wall" or surface == "air") else 1.7
	var size_mul := _rng.randf_range(0.75, 1.30)
	var hw := base_w * 0.5 * size_mul
	var hh := base_h * 0.5 * size_mul
	for i in range(2):
		var mi := MeshInstance3D.new()
		mi.mesh = _shape_mesh(shape, hw, hh)
		# 第二张错位一点点，配合 shader 的切片错位形成"两张图打架"
		mi.position = Vector3(0, 0, 0.0016 * float(i)) + Vector3(0.02 * float(i), -0.015 * float(i), 0)
		var sm := ShaderMaterial.new()
		sm.shader = _shader
		sm.set_shader_parameter("seed", t.seed + float(i) * 0.618)
		# 切出点**不该继承墙面色调** —— 用户要求"要黑的、与周围环境融合"。
		# 原来这里注入 col_wall，浅色墙上的切出点会变成一块亮斑，很出戏。
		sm.set_shader_parameter("tint", Color(0.02, 0.02, 0.025))
		mi.material_override = sm
		root.add_child(mi)
		t.mats.append(sm)

	# 稍微扩出的触发区（按形状大小走，别让细缝也有个大触发盒）
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = Geom.LAYER_PLAYER
	area.monitoring = true
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	if shape == "slit":
		b.size = Vector3(hw * 2.0 + 0.35, hh * 2.0, 0.8)
	elif shape == "crack":
		b.size = Vector3(hw * 2.0, hh * 1.1, 0.8)
	else:
		b.size = Vector3(hw * 1.9, hh * 1.5, 0.8)
	cs.shape = b
	area.add_child(cs)
	root.add_child(area)
	t.node = root
	root.set_meta("tear_id", t.id)
	root.set_meta("tear_target", target)
	area.body_entered.connect(func(body):
		if body.is_in_group("player"):
			_on_player_enter(t))
	add_child(root)
	_tears.append(t)
	_appear_anim(t)
	if Net.connected and Net.is_server and _level and _level.has_signal("tear_spawned"):
		_level.tear_spawned.emit(pos, normal, target, t.life, surface, t.net_uid)

func _appear_anim(t: Tear) -> void:
	var tw := create_tween()
	tw.tween_method(func(v):
		for m in t.mats:
			(m as ShaderMaterial).set_shader_parameter("strength", v),
		0.0, 1.0, 0.28)

func _vanish_anim(t: Tear) -> void:
	var tw := create_tween()
	tw.tween_method(func(v):
		for m in t.mats:
			(m as ShaderMaterial).set_shader_parameter("strength", v),
		1.0, 0.0, 0.22)
	tw.tween_callback(func(): _free_tear(t))

func _free_tear(t: Tear) -> void:
	if t.node and is_instance_valid(t.node):
		t.node.queue_free()
		t.node = null
	_tears.erase(t)
	# 主机这边这个点没了，要告诉客户端把它也收掉。
	# 不然客户端会一直留着它，玩家能走进一个主机那边已经不存在的出口。
	if t.net_uid >= 0 and Net.connected and Net.is_server:
		Net.rpc("_tear_despawn", t.net_uid)

## 客户端收到"这个切出点没了"：把本地那一份也收掉。
func despawn_tear(nuid: int) -> void:
	if not is_inside_tree():
		return
	for t in _tears:
		if t.net_uid == nuid:
			_vanish_anim(t)
			return

func _on_player_enter(t: Tear) -> void:
	# 概率检定统一放在 main.request_travel 里：本层每个 noclip 出口各自按
	# chance 掷骰，命中的按 w 加权抽一个，全没中才退到邻接图兜底。
	# 这里只上报"玩家进了切出点"。之前这里也掷一次，选出的 target 马上被
	# main 的第二次判定覆盖，白白多消耗一次随机数。
	get_tree().call_group("game", "request_travel", t.target, "noclip")
	_vanish_anim(t)

func _physics_process(delta: float) -> void:
	if _tears.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var p = get_tree().get_first_node_in_group("player")
	var camf := Vector3.FORWARD
	if p:
		camf = p.get_camera_forward()
	var dead: Array[Tear] = []
	for t in _tears:
		var age := now - t.born
		if age > t.life:
			dead.append(t)
			continue
		# 玩家背对它时加速老化（移开视线时消失——wiki 的"出口易逝"）。
		# 按秒扣，不能按帧扣：原来每帧 -0.35 秒，60fps 下背对两秒就烧掉
		# 40 多秒寿命，切出点会毫无征兆地当场消失。
		if p:
			var to: Vector3 = (t.node.global_position - p.global_position)
			if to.length() > 6.0 and camf.dot(to.normalized()) < -0.2:
				t.life -= 0.35 * delta
			# 玩家已经走远的切出点 1.5 秒内消散：远处旧坑占着 tear_max，
			# 附近的切出点就一个都刷不出来。
			if to.length() > 55.0:
				t.life = minf(t.life, age + 1.5)
	for t in dead:
		_vanish_anim(t)

func clear_all() -> void:
	for t in _tears:
		_free_tear(t)
	_tears.clear()
