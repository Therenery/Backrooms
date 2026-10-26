extends RefCounted
## 场景细节构建器（Geom 扩展模块）。
## 负责自动为各层级生成写实建筑构造细节、墙面挂件、地面杂物、专属家具与实体灯具。
## 严格遵守性能红线：同类小物件使用 Geom.Builder 几何合并或 MultiMeshInstance3D 批处理，
## 严禁每件 new MeshInstance3D。细节小构件不挂碰撞体。

const ModelsDB := preload("res://scripts/world/models.gd")
const PropsScript := preload("res://scripts/world/props.gd")

## 材质缓存，避免重复创建
static var _mats := {}

static func _get_mat(key: String, col: Color, rough := 0.7, metal := 0.0, emit := Color.BLACK, emit_e := 0.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m

## 主入口：为指定层级生成所有构造细节与陈设
static func build_all_details(level: Node3D, def: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var stats := {
		"skirting": 0,
		"corner_guards": 0,
		"door_frames": 0,
		"sockets_switches": 0,
		"vents": 0,
		"fire_facilities": 0,
		"conduits_pipes": 0,
		"cracks_stains": 0,
		"signs": 0,
		"wall_hangings": 0,
		"floor_clutter": 0,
		"furniture": 0,
		"light_fixtures": 0,
		"ceiling_t_grid": 0,
		"total_instances": 0,
	}

	var builder: String = str(def.get("builder", "maze"))
	var id: String = str(def.get("id", ""))
	var wall_h: float = float(def.get("wall_h", 2.8))
	var cell: float = float(def.get("cell", 4.0))
	var walk_pts: Array = level.walk_pts
	var spawn: Vector3 = level.player_spawn

	# 1. 提取层级墙面走向与转角段
	var wall_segments := _extract_wall_segments(level, def)

	# 2. 建筑构造细节（踢脚线、护角条、门框、插座开关、通风口、消防设施、线槽管道、裂缝水渍、告示牌）
	_build_construction(level, wall_segments, builder, id, wall_h, spawn, rng, stats)

	# 3. 墙面挂件（挂画、海报、时钟、镜子、布告栏、涂鸦刻字）
	_build_hangings(level, wall_segments, builder, id, wall_h, spawn, rng, stats)

	# 4. 地面杂物（纸箱、纸团、报纸、易拉罐、塑料瓶、烟头、散落文件、碎石、破布等 MultiMesh 批处理）
	_build_clutter(level, wall_segments, walk_pts, builder, id, spawn, rng, stats)

	# 4.5 程序化污渍（LOOK2）：地面水渍/污渍、墙脚蹭痕，MultiMesh 批处理
	_build_stains(level, wall_segments, walk_pts, builder, id, spawn, rng, stats)

	# 5. 各层专属家具与大型陈设（office, hotel, garage, station, library, bathroom, city 等）
	_build_furniture(level, walk_pts, wall_segments, builder, id, wall_h, cell, spawn, rng, stats)

	# 6. 实体灯具（每盏灯配备金属灯盘/灯具外壳与自发光面罩，光源置于灯具内）
	_build_light_fixtures(level, def, wall_h, rng, stats)

	# 7. 吊顶轻钢 T 型龙骨分缝（室内吸音板/方格吊顶几何构件）
	_build_ceiling_t_grid(level, def, wall_h, stats)

	var total := 0
	for k in stats.keys():
		if k != "total_instances":
			total += int(stats[k])
	stats["total_instances"] = total
	level.set_meta("detail_stats", stats)
	return stats

## -------------------------------------------------------------------------------------------------
## 墙段提取：分析 grid 迷宫或开放大厅/平层的边界与隔墙
## -------------------------------------------------------------------------------------------------
static func _extract_wall_segments(level: Node3D, def: Dictionary) -> Array:
	var segments: Array = []
	var W: int = int(def.get("size", [20, 20])[0])
	var H: int = int(def.get("size", [20, 20])[1])
	var cell: float = float(def.get("cell", 4.0))
	var builder: String = str(def.get("builder", "maze"))
	var grid: Array = level.grid

	if grid.size() == W and W > 0 and H > 0:
		# 网格型层级：遍历每个网格，与相邻网格比对生成边界墙段
		for i in range(W):
			var col: Array = grid[i]
			if col.size() < H:
				continue
			for j in range(H):
				var walkable: bool = bool(col[j])
				if not walkable:
					continue
				var cx := float(i) * cell + cell * 0.5
				var cz := float(j) * cell + cell * 0.5
				var hcell := cell * 0.5

				var inf_lv := bool(def.get("infinite", false))
				var has_wb := level.has_method("_wall_between")
				var d_info: Dictionary = level.get("door_info") if level.get("door_info") != null else {}
				# -X 侧真实隔墙（排除无限层外边界与已开门的墙段）
				var w_nx: bool = (level._wall_between(i, j, i - 1, j) if has_wb else (i == 0 or not bool(grid[i - 1][j])))
				if (not inf_lv or i > 0) and w_nx and not (level.has_method("_wk") and d_info.has(level._wk(i, j, i - 1, j))):
					segments.append({
						"start": Vector3(cx - hcell, 0, cz - hcell),
						"end": Vector3(cx - hcell, 0, cz + hcell),
						"normal": Vector3(1, 0, 0),
						"center": Vector3(cx - hcell, 0, cz),
						"length": cell,
						"is_corner": false,
						"door": false
					})
				# +X 侧
				var w_px: bool = (level._wall_between(i, j, i + 1, j) if has_wb else (i == W - 1 or not bool(grid[i + 1][j])))
				if (not inf_lv or i < W - 1) and w_px and not (level.has_method("_wk") and d_info.has(level._wk(i, j, i + 1, j))):
					segments.append({
						"start": Vector3(cx + hcell, 0, cz + hcell),
						"end": Vector3(cx + hcell, 0, cz - hcell),
						"normal": Vector3(-1, 0, 0),
						"center": Vector3(cx + hcell, 0, cz),
						"length": cell,
						"is_corner": false,
						"door": false
					})
				# -Z 侧
				var w_nz: bool = (level._wall_between(i, j, i, j - 1) if has_wb else (j == 0 or not bool(grid[i][j - 1])))
				if (not inf_lv or j > 0) and w_nz and not (level.has_method("_wk") and d_info.has(level._wk(i, j, i, j - 1))):
					segments.append({
						"start": Vector3(cx + hcell, 0, cz - hcell),
						"end": Vector3(cx - hcell, 0, cz - hcell),
						"normal": Vector3(0, 0, 1),
						"center": Vector3(cx, 0, cz - hcell),
						"length": cell,
						"is_corner": false,
						"door": false
					})
				# +Z 侧
				var w_pz: bool = (level._wall_between(i, j, i, j + 1) if has_wb else (j == H - 1 or not bool(grid[i][j + 1])))
				if (not inf_lv or j < H - 1) and w_pz and not (level.has_method("_wk") and d_info.has(level._wk(i, j, i, j + 1))):
					segments.append({
						"start": Vector3(cx - hcell, 0, cz + hcell),
						"end": Vector3(cx + hcell, 0, cz + hcell),
						"normal": Vector3(0, 0, -1),
						"center": Vector3(cx, 0, cz + hcell),
						"length": cell,
						"is_corner": false,
						"door": false
					})
	else:
		# 开放平层（如 office / garage）外围墙段与内隔墙
		var tw := float(W) * cell
		var th := float(H) * cell
		# 四周外墙内表面
		segments.append({"start": Vector3(0, 0, 0), "end": Vector3(tw, 0, 0), "normal": Vector3(0, 0, 1), "center": Vector3(tw * 0.5, 0, 0), "length": tw, "door": false})
		segments.append({"start": Vector3(tw, 0, 0), "end": Vector3(tw, 0, th), "normal": Vector3(-1, 0, 0), "center": Vector3(tw, 0, th * 0.5), "length": th, "door": false})
		segments.append({"start": Vector3(tw, 0, th), "end": Vector3(0, 0, th), "normal": Vector3(0, 0, -1), "center": Vector3(tw * 0.5, 0, th), "length": tw, "door": false})
		segments.append({"start": Vector3(0, 0, th), "end": Vector3(0, 0, 0), "normal": Vector3(1, 0, 0), "center": Vector3(0, 0, th * 0.5), "length": th, "door": false})

		if builder == "office":
			for k in range(1, 4):
				var z := th * float(k) / 4.0
				segments.append({"start": Vector3(0, 0, z), "end": Vector3(tw * 0.45, 0, z), "normal": Vector3(0, 0, 1), "center": Vector3(tw * 0.225, 0, z), "length": tw * 0.45, "door": true})
				segments.append({"start": Vector3(tw * 0.55, 0, z), "end": Vector3(tw, 0, z), "normal": Vector3(0, 0, 1), "center": Vector3(tw * 0.775, 0, z), "length": tw * 0.45, "door": true})

	var grid_based: bool = grid.size() == W and W > 0 and H > 0
	# LOOK4：网格层的墙段原先记在墙体**中心面**上（cx±hcell），而迷宫墙厚 0.3m——
	# 踢脚线/插座/挂件按「中心面 + 2.5cm」摆放全部埋死在墙里，从来没显示过。
	# 这里统一把网格层墙段推到真实内表面（半墙厚 0.15m），开放层段本来就在表面上。
	var wall_half: float = float(def.get("wall_t", 0.3)) * 0.5
	if grid_based:
		for seg0 in segments:
			var n0: Vector3 = seg0["normal"]
			seg0["start"] = seg0["start"] + n0 * wall_half
			seg0["end"] = seg0["end"] + n0 * wall_half
			seg0["center"] = seg0["center"] + n0 * wall_half
	return segments

## -------------------------------------------------------------------------------------------------
## 一、建筑构造细节生成
## -------------------------------------------------------------------------------------------------
static func _build_construction(level: Node3D, segments: Array, builder: String, id: String, wall_h: float, spawn: Vector3, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	if segments.is_empty():
		return

	# 1. 踢脚线与门套线 (合并为一个深色木质/橡胶材质 Builder)
	var trim_mat: Material
	if builder in ["office", "hotel"]:
		trim_mat = _get_mat("trim_office", Color(0.18, 0.18, 0.20), 0.55)
	elif builder in ["garage", "station", "pipes"]:
		trim_mat = _get_mat("trim_ind", Color(0.24, 0.24, 0.25), 0.85)
	else:
		trim_mat = _get_mat("trim_wood", Color(0.35, 0.32, 0.28), 0.85)

	var trim_b := Geom.Builder.new()
	trim_b.mat = trim_mat

	# 2. 金属件（护角条、插座面板框、通风百叶栅格、喷淋头管箍）
	var metal_mat := _get_mat("metal_detail", Color(0.72, 0.73, 0.75), 0.35, 0.65)
	var metal_b := Geom.Builder.new()
	metal_b.mat = metal_mat

	# 3. 告示牌与开关（绝缘白/荧光绿/指示红）
	var sign_mat := _get_mat("sign_emissive", Color(0.15, 0.85, 0.35), 0.4, 0.0, Color(0.12, 0.82, 0.30), 1.6)
	var sign_b := Geom.Builder.new()
	sign_b.mat = sign_mat

	# 4. 线槽与管道 (沿墙顶走：办公室使用微灰PVC线槽，酒店使用深色胡桃木顶角线，工业层使用镀锌管)
	var conduit_mat: Material
	if builder == "office":
		conduit_mat = _get_mat("conduit_pvc", Color(0.72, 0.72, 0.70), 0.65)
	elif builder == "hotel":
		conduit_mat = _get_mat("trim_hotel_molding", Color(0.24, 0.16, 0.12), 0.75)
	else:
		conduit_mat = _get_mat("conduit_galv", Color(0.48, 0.50, 0.52), 0.45, 0.7)
	var conduit_b := Geom.Builder.new()
	conduit_b.mat = conduit_mat

	# 5. 墙面细微裂纹与地面油污渍 (贴近表面的扁平几何)
	var crack_mat := _get_mat("crack_stain", Color(0.16, 0.14, 0.12), 0.95)
	var crack_b := Geom.Builder.new()
	crack_b.mat = crack_mat

	var skirting_count := 0
	var corner_count := 0
	var door_count := 0
	var socket_count := 0
	var vent_count := 0
	var fire_count := 0
	var conduit_count := 0
	var crack_count := 0
	var sign_count := 0

	var seg_step := maxi(1, segments.size() / 120)
	for s_idx in range(0, segments.size(), seg_step):
		var seg: Dictionary = segments[s_idx]
		var s: Vector3 = seg["start"]
		var e: Vector3 = seg["end"]
		var n: Vector3 = seg["normal"]
		var seg_len: float = float(seg["length"])
		var dir := (e - s).normalized()

		# --- 1.1 踢脚线：墙脚 12cm 高，厚 2.5cm，随墙面走向 ---
		# LOOK4：底面下沉 2cm 埋进地板（底边与地板共面会 z-fight 出亮缝，
		# 看起来像踢脚线悬空），高度 10→12cm 更接近真实构造比例。
		var sk_thick := 0.025
		var sk_h := 0.12
		var sk_p0 := s + n * sk_thick
		var sk_p1 := e + n * sk_thick
		var min_b := Vector3(minf(s.x, sk_p1.x), -0.02, minf(s.z, sk_p1.z))
		var max_b := Vector3(maxf(s.x, sk_p1.x), sk_h, maxf(s.z, sk_p1.z))
		trim_b.box(min_b, max_b)
		skirting_count += 1

		# --- 1.2 护角条：在墙端点转角处生成 1.2m 高金属护角 L 铝条 ---
		if rng.randf() < 0.28:
			var cp := s + n * 0.015
			var c_size := 0.045
			metal_b.box(cp - Vector3(c_size, 0, c_size), cp + Vector3(c_size, 1.20, c_size))
			corner_count += 1

		# --- 1.3 线槽与管道：沿墙顶走（y = wall_h - 0.14）---
		var c_thick := 0.04 if builder in ["office", "hotel"] else 0.07
		var c_y0 := wall_h - 0.16
		var c_y1 := wall_h - 0.06
		conduit_b.box(Vector3(minf(s.x, e.x) - c_thick, c_y0, minf(s.z, e.z) - c_thick),
					  Vector3(maxf(s.x, e.x) + c_thick, c_y1, maxf(s.z, e.z) + c_thick))
		conduit_count += 1

		# --- 1.4 插座与开关：墙面 30cm 高插座，1.25m 开关，每隔 6~10 米一个 ---
		if seg_len >= 3.0:
			var n_pts := clampi(int(seg_len / 7.0), 1, 3)
			for p_i in range(n_pts):
				var t_val := float(p_i + 1) / float(n_pts + 1)
				var wp := s.lerp(e, t_val) + n * 0.012

				# 墙面 30cm 高五孔插座面板 (86x86mm)
				var sock_pos := wp + Vector3(0, 0.30, 0)
				metal_b.box(sock_pos - Vector3(0.043, 0.043, 0.043), sock_pos + Vector3(0.043, 0.043, 0.043))
				socket_count += 1

				# 门旁/中段 1.25m 高开关
				if p_i == 0 and rng.randf() < 0.65:
					var sw_pos := wp + Vector3(0, 1.25, 0)
					metal_b.box(sw_pos - Vector3(0.043, 0.043, 0.043), sw_pos + Vector3(0.043, 0.043, 0.043))
					socket_count += 1

		# --- 1.5 通风口：墙面高处 40x20cm 百叶格栅 ---
		if seg_len >= 4.0 and rng.randf() < 0.35:
			var vp := s.lerp(e, 0.5) + n * 0.015 + Vector3(0, wall_h - 0.45, 0)
			# 格栅外框
			metal_b.box(vp - Vector3(0.20, 0.10, 0.02), vp + Vector3(0.20, 0.10, 0.02))
			vent_count += 1

		# --- 1.6 告示牌：出口指示(绿)/禁止吸烟/楼层号 ---
		# LOOK4：L0 不放。Wikidot 原文 L0 是 barren 的空黄迷宫，没有任何标牌；
		# 且绿色自发光指示牌的 glow 会把整片天花板染成淡绿（实测踩坑）。
		if id != "L0" and seg_len >= 3.5 and rng.randf() < 0.22:
			var sign_pos := s.lerp(e, rng.randf_range(0.3, 0.7)) + n * 0.018
			var sign_type := rng.randi() % 3
			if sign_type == 0:
				# 绿色安全出口指示牌 (置于门头或高墙 2.2m)
				var sp := sign_pos + Vector3(0, minf(2.2, wall_h - 0.35), 0)
				sign_b.box(sp - Vector3(0.18, 0.07, 0.02), sp + Vector3(0.18, 0.07, 0.02))
				sign_count += 1
			elif sign_type == 1:
				# 禁止吸烟标牌 (1.55m)
				var sp := sign_pos + Vector3(0, 1.55, 0)
				var nsm := _get_mat("nosmoke_red", Color(0.78, 0.22, 0.20), 0.6)
				trim_b.box(sp - Vector3(0.10, 0.10, 0.015), sp + Vector3(0.10, 0.10, 0.015))
				sign_count += 1
			else:
				# 楼层号标牌 (LEVEL 1 / LEVEL 4)
				var sp := sign_pos + Vector3(0, 1.60, 0)
				metal_b.box(sp - Vector3(0.15, 0.12, 0.015), sp + Vector3(0.15, 0.12, 0.015))
				sign_count += 1

		# --- 1.7 墙面细裂痕与墙角渗渍 ---
		if rng.randf() < 0.18:
			var crack_pos := s.lerp(e, rng.randf_range(0.2, 0.8)) + n * 0.008
			var crack_len := rng.randf_range(0.6, 1.4)
			var crack_y := rng.randf_range(0.4, wall_h - 0.6)
			crack_b.box(crack_pos + Vector3(-0.01, crack_y, -0.01),
						crack_pos + Vector3(0.01, crack_y + crack_len, 0.01))
			crack_count += 1

	# --- 1.8 天花消防喷淋头（网格状规则分布，每隔 5~6 米一个镀铬下垂喷头）---
	var walk_sample: Array = level.walk_pts
	var sp_step := maxi(1, walk_sample.size() / 45)
	for k in range(0, walk_sample.size(), sp_step):
		var p: Vector3 = walk_sample[k]
		if p.distance_to(spawn) < 2.0:
			continue
		var head_pos := Vector3(p.x, wall_h - 0.04, p.z)
		# 喷淋短管与镀铬溅水盘
		metal_b.box(head_pos - Vector3(0.03, 0.05, 0.03), head_pos + Vector3(0.03, 0.0, 0.03))
		fire_count += 1

	# 提交所有构造细节网格
	if not trim_b.is_empty():
		var tmi := trim_b.build(trim_mat)
		tmi.name = "DetailTrim"
		level.add_child(tmi)
	if not metal_b.is_empty():
		var mmi := metal_b.build(metal_mat)
		mmi.name = "DetailMetal"
		level.add_child(mmi)
	if not sign_b.is_empty():
		var smi := sign_b.build(sign_mat)
		smi.name = "DetailSigns"
		level.add_child(smi)
	if not conduit_b.is_empty():
		var cmi := conduit_b.build(conduit_mat)
		cmi.name = "DetailConduits"
		level.add_child(cmi)
	if not crack_b.is_empty():
		var kmi := crack_b.build(crack_mat)
		kmi.name = "DetailCracks"
		level.add_child(kmi)

	stats["skirting"] = skirting_count
	stats["corner_guards"] = corner_count
	stats["door_frames"] = door_count
	stats["sockets_switches"] = socket_count
	stats["vents"] = vent_count
	stats["fire_facilities"] = fire_count
	stats["conduits_pipes"] = conduit_count
	stats["cracks_stains"] = crack_count
	stats["signs"] = sign_count

## -------------------------------------------------------------------------------------------------
## 二、墙面挂件（挂画、时钟、镜子、布告栏、涂鸦）
## 规则：贴墙、离地 1.4~1.7 米、不重叠、不挡门洞
## -------------------------------------------------------------------------------------------------
static func _build_hangings(level: Node3D, segments: Array, builder: String, id: String, wall_h: float, spawn: Vector3, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	if segments.is_empty():
		return

	var hang_b := Geom.Builder.new()
	var frame_mat := _get_mat("hang_frame", Color(0.28, 0.22, 0.16), 0.6)
	hang_b.mat = frame_mat

	var canvas_b := Geom.Builder.new()
	var canvas_mat := _get_mat("hang_canvas", Color(0.82, 0.80, 0.75), 0.85)
	canvas_b.mat = canvas_mat

	var hanging_count := 0
	var seg_step := maxi(1, segments.size() / 35)

	for s_idx in range(0, segments.size(), seg_step):
		var seg: Dictionary = segments[s_idx]
		var s: Vector3 = seg["start"]
		var e: Vector3 = seg["end"]
		var n: Vector3 = seg["normal"]
		var seg_len: float = float(seg["length"])
		if seg_len < 2.5:
			continue

		var mount_p := s.lerp(e, 0.5) + n * 0.02
		if mount_p.distance_to(spawn) < 2.5:
			continue

		var h_y := rng.randf_range(1.45, 1.68)
		var center := Vector3(mount_p.x, h_y, mount_p.z)

		match builder:
			"office", "hotel":
				# 挂画 / 企业海报
				var pw := rng.randf_range(0.65, 1.1)
				var ph := rng.randf_range(0.5, 0.8)
				hang_b.box(center - Vector3(pw * 0.52, ph * 0.52, 0.025), center + Vector3(pw * 0.52, ph * 0.52, 0.025))
				canvas_b.box(center - Vector3(pw * 0.48, ph * 0.48, 0.028), center + Vector3(pw * 0.48, ph * 0.48, 0.028))
				hanging_count += 1
			"station", "hub":
				# 时钟 / 布告栏
				if rng.randf() < 0.5:
					# 圆形时钟框
					hang_b.box(center - Vector3(0.24, 0.24, 0.04), center + Vector3(0.24, 0.24, 0.04))
					canvas_b.box(center - Vector3(0.20, 0.20, 0.045), center + Vector3(0.20, 0.20, 0.045))
				else:
					# 软木布告栏 (1.2m x 0.8m)
					hang_b.box(center - Vector3(0.62, 0.42, 0.02), center + Vector3(0.62, 0.42, 0.02))
					canvas_b.box(center - Vector3(0.58, 0.38, 0.025), center + Vector3(0.58, 0.38, 0.025))
				hanging_count += 1
			"bathroom":
				# 银色大镜面
				var mw := 1.2; var mh := 0.9
				hang_b.box(center - Vector3(mw * 0.52, mh * 0.52, 0.015), center + Vector3(mw * 0.52, mh * 0.52, 0.015))
				canvas_b.box(center - Vector3(mw * 0.48, mh * 0.48, 0.02), center + Vector3(mw * 0.48, mh * 0.48, 0.02))
				hanging_count += 1
			_:
				# 废弃层涂鸦刻字或应急铭牌
				if rng.randf() < 0.35:
					var gw := rng.randf_range(0.5, 0.9)
					var gh := rng.randf_range(0.3, 0.5)
					canvas_b.box(center - Vector3(gw * 0.5, gh * 0.5, 0.008), center + Vector3(gw * 0.5, gh * 0.5, 0.008))
					hanging_count += 1

	if not hang_b.is_empty():
		var hmi := hang_b.build(frame_mat)
		hmi.name = "DetailHangFrames"
		level.add_child(hmi)
	if not canvas_b.is_empty():
		var cmi := canvas_b.build(canvas_mat)
		cmi.name = "DetailHangCanvases"
		level.add_child(cmi)

	stats["wall_hangings"] = hanging_count

## -------------------------------------------------------------------------------------------------
## 三、地面杂物（MultiMesh 批处理：纸箱、纸团、报纸、易拉罐、塑料瓶、烟头、散落文件等）
## 密度：每 100 平米 8~15 件，靠墙和角落权重更高
## -------------------------------------------------------------------------------------------------
static func _build_clutter(level: Node3D, segments: Array, walk_pts: Array, builder: String, id: String, spawn: Vector3, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	if walk_pts.is_empty():
		return

	# 计算大致建筑面积
	var area_sqm := float(walk_pts.size()) * 16.0
	var target_count := clampi(int(area_sqm * 0.10), 30, 220)

	# 1. 易拉罐与塑料瓶 (CylinderMesh MultiMesh)
	var can_mesh := CylinderMesh.new()
	can_mesh.top_radius = 0.035
	can_mesh.bottom_radius = 0.035
	can_mesh.height = 0.12
	var can_mat := _get_mat("clutter_can", Color(0.65, 0.22, 0.20), 0.35, 0.7)
	can_mesh.material = can_mat
	var can_mm := MultiMeshInstance3D.new()
	can_mm.multimesh = MultiMesh.new()
	can_mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	can_mm.multimesh.mesh = can_mesh
	can_mm.name = "ClutterCans"

	# 2. 纸团与散落文件 (BoxMesh MultiMesh)
	var paper_mesh := BoxMesh.new()
	paper_mesh.size = Vector3(0.24, 0.004, 0.32) # A4 纸张尺寸
	var paper_mat := _get_mat("clutter_paper", Color(0.88, 0.86, 0.82), 0.9)
	paper_mesh.material = paper_mat
	var paper_mm := MultiMeshInstance3D.new()
	paper_mm.multimesh = MultiMesh.new()
	paper_mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	paper_mm.multimesh.mesh = paper_mesh
	paper_mm.name = "ClutterPapers"

	# 3. 烟头与微碎屑 (Micro Mesh MultiMesh)
	var butt_mesh := CylinderMesh.new()
	butt_mesh.top_radius = 0.008
	butt_mesh.bottom_radius = 0.008
	butt_mesh.height = 0.035
	var butt_mat := _get_mat("clutter_butt", Color(0.85, 0.78, 0.65), 0.85)
	butt_mesh.material = butt_mat
	var butt_mm := MultiMeshInstance3D.new()
	butt_mm.multimesh = MultiMesh.new()
	butt_mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	butt_mm.multimesh.mesh = butt_mesh
	butt_mm.name = "ClutterButts"

	# 4. 纸箱与木板破布 (BoxMesh MultiMesh)
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(0.38, 0.32, 0.45)
	var box_mat := _get_mat("clutter_box", Color(0.55, 0.45, 0.32), 0.85)
	box_mesh.material = box_mat
	var box_mm := MultiMeshInstance3D.new()
	box_mm.multimesh = MultiMesh.new()
	box_mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	box_mm.multimesh.mesh = box_mesh
	box_mm.name = "ClutterBoxes"

	var can_xforms: Array = []
	var paper_xforms: Array = []
	var butt_xforms: Array = []
	var box_xforms: Array = []

	for _i in range(target_count):
		var p: Vector3
		# 80% 权重偏向靠墙与角落
		if not segments.is_empty() and rng.randf() < 0.80:
			var seg: Dictionary = segments[rng.randi() % segments.size()]
			var s: Vector3 = seg["start"]
			var e: Vector3 = seg["end"]
			var n: Vector3 = seg["normal"]
			p = s.lerp(e, rng.randf()) + n * rng.randf_range(0.12, 0.65)
		else:
			p = walk_pts[rng.randi() % walk_pts.size()] + Vector3(rng.randf_range(-1.2, 1.2), 0, rng.randf_range(-1.2, 1.2))

		# 避开出生点 2 米范围
		if p.distance_to(spawn) < 2.0:
			continue

		var xf := Transform3D()
		var rot_y := rng.randf() * TAU
		var kind_pick := rng.randf()

		if kind_pick < 0.35:
			# 散落文件/纸团
			xf = xf.rotated(Vector3.UP, rot_y)
			xf.origin = Vector3(p.x, 0.005, p.z)
			paper_xforms.append(xf)
		elif kind_pick < 0.60:
			# 易拉罐 (倒在地上横放)
			xf = xf.rotated(Vector3.FORWARD, PI * 0.5)
			xf = xf.rotated(Vector3.UP, rot_y)
			xf.origin = Vector3(p.x, 0.035, p.z)
			can_xforms.append(xf)
		elif kind_pick < 0.80:
			# 烟头
			xf = xf.rotated(Vector3.FORWARD, PI * 0.5)
			xf = xf.rotated(Vector3.UP, rot_y)
			xf.origin = Vector3(p.x, 0.008, p.z)
			butt_xforms.append(xf)
		else:
			# 纸箱
			xf = xf.rotated(Vector3.UP, rot_y)
			xf.origin = Vector3(p.x, 0.16, p.z)
			box_xforms.append(xf)

	# 批量赋值 MultiMesh
	_apply_multimesh(can_mm, can_xforms)
	_apply_multimesh(paper_mm, paper_xforms)
	_apply_multimesh(butt_mm, butt_xforms)
	_apply_multimesh(box_mm, box_xforms)

	level.add_child(can_mm)
	level.add_child(paper_mm)
	level.add_child(butt_mm)
	level.add_child(box_mm)

	var clutter_total := can_xforms.size() + paper_xforms.size() + butt_xforms.size() + box_xforms.size()
	stats["floor_clutter"] = clutter_total

static func _apply_multimesh(mm: MultiMeshInstance3D, xforms: Array) -> void:
	var count := xforms.size()
	mm.multimesh.instance_count = count
	for idx in range(count):
		mm.multimesh.set_instance_transform(idx, xforms[idx])

## -------------------------------------------------------------------------------------------------
## 四·五、程序化污渍（LOOK2）
## 地面水渍/污渍 + 墙脚蹭痕。全部走 MultiMesh（各 1 个 draw call），密度克制：
## 地面约每 65 平米一处、墙脚每 3~4 段墙一处。靠墙角权重更高——真实建筑里
## 污渍就集中在墙根、门边和常走路径上。
## 潮湿地表（车库/瓷砖/沥青）用低粗糙度暗斑，灯光下有一层湿膜高光；
## 地毯层（迷宫/旅馆/办公）用哑光深斑；L0/L26 的潮湿地毯用介于两者之间的湿斑。
## -------------------------------------------------------------------------------------------------
static func _build_stains(level: Node3D, segments: Array, walk_pts: Array, builder: String, id: String, spawn: Vector3, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	if walk_pts.is_empty():
		return
	var wet: bool = builder in ["garage", "bathroom", "station", "pipes", "city", "suburb"] \
		or id in ["L37", "L268", "L61", "L3", "L11"]
	var damp_carpet: bool = id in ["L0", "L26"]
	# LOOK4：污渍改用软边 blob 贴图——原来纯色 PlaneMesh 边缘是硬切线，
	# 实测截图里「地面一块边缘生硬的暗影」。alpha 曲线由贴图承担。
	var stain_tex: Texture2D = load("res://assets/textures/stain_soft.png")
	var floor_mat: StandardMaterial3D
	if wet:
		floor_mat = _get_mat("stain_wet", Color(0.05, 0.05, 0.06), 0.14)
	elif damp_carpet:
		# LOOK3：水渍更明显——粗糙度压到 0.22（湿面反光）。
		# LOOK4 iter3：0.06 的近黑水渍把地板带拖到 0.273（原拍 0.404），
		# 提亮到只比地毯深一档，湿斑的存在感靠低粗糙度反光撑。
		floor_mat = _get_mat("stain_damp", Color(0.10, 0.095, 0.085), 0.22)
	else:
		floor_mat = _get_mat("stain_dry", Color(0.09, 0.08, 0.07), 0.95)
	if stain_tex != null:
		floor_mat.albedo_texture = stain_tex
		floor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		floor_mat.metallic = 0.0
		# 湿斑中心的反光靠 roughness，贴图 alpha 只管形状
	else:
		floor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var scuff_mat := _get_mat("stain_scuff", Color(0.10, 0.10, 0.10), 0.90)
	scuff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# --- 地面污渍 ---
	var area_sqm := float(walk_pts.size()) * 16.0
	var floor_n := clampi(int(area_sqm / 48.0), 14, 110)
	var floor_mm := MultiMeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.0, 1.0)
	pm.material = floor_mat
	floor_mm.multimesh = MultiMesh.new()
	floor_mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	floor_mm.multimesh.mesh = pm
	floor_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_mm.name = "StainFloor"
	var floor_xforms: Array = []
	for i in range(floor_n):
		var p: Vector3
		if not segments.is_empty() and rng.randf() < 0.6:
			var seg: Dictionary = segments[rng.randi() % segments.size()]
			p = seg["start"].lerp(seg["end"], rng.randf()) + seg["normal"] * rng.randf_range(0.1, 1.1)
		else:
			p = walk_pts[rng.randi() % walk_pts.size()] + Vector3(rng.randf_range(-1.2, 1.2), 0, rng.randf_range(-1.2, 1.2))
		if p.distance_to(spawn) < 2.0:
			continue
		var s := rng.randf_range(0.7, 2.2)
		var basis := Basis.from_scale(Vector3(s, 1.0, s * rng.randf_range(0.6, 1.0))).rotated(Vector3.UP, rng.randf() * TAU)
		floor_xforms.append(Transform3D(basis, Vector3(p.x, 0.02, p.z)))
	_apply_multimesh(floor_mm, floor_xforms)
	level.add_child(floor_mm)

	# --- 墙脚蹭痕（竖直小面片，贴墙） ---
	if segments.is_empty():
		stats["stains"] = floor_xforms.size()
		return
	var scuff_n := clampi(segments.size() / 3, 8, 60)
	var scuff_mm := MultiMeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	qm.material = scuff_mat
	scuff_mm.multimesh = MultiMesh.new()
	scuff_mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	scuff_mm.multimesh.mesh = qm
	scuff_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scuff_mm.name = "StainScuffs"
	var scuff_xforms: Array = []
	for i in range(scuff_n):
		var seg2: Dictionary = segments[rng.randi() % segments.size()]
		var n: Vector3 = seg2["normal"]
		var wp: Vector3 = seg2["start"].lerp(seg2["end"], rng.randf()) + n * 0.03 + Vector3(0, rng.randf_range(0.12, 0.7), 0)
		if wp.distance_to(spawn) < 1.5:
			continue
		var s2 := rng.randf_range(0.25, 0.7)
		var basis2 := Basis.from_scale(Vector3(s2, s2 * rng.randf_range(0.6, 1.6), 1.0)).rotated(Vector3.UP, atan2(n.x, n.z))
		scuff_xforms.append(Transform3D(basis2, wp))
	_apply_multimesh(scuff_mm, scuff_xforms)
	level.add_child(scuff_mm)

	stats["stains"] = floor_xforms.size() + scuff_xforms.size()

## -------------------------------------------------------------------------------------------------
## 四、家具与大型陈设（按 builder：office, hotel, garage, station, library, bathroom, city）
## -------------------------------------------------------------------------------------------------
static func _build_furniture(level: Node3D, walk_pts: Array, segments: Array, builder: String, id: String, wall_h: float, cell: float, spawn: Vector3, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	if walk_pts.is_empty():
		return

	var furn_count := 0

	match builder:
		"office":
			# office：办公桌在 _gen_office() 批量工位中生成，此处补充文件柜 + 饮水机 + 白板 + 垃圾桶
			# 文件柜 (靠墙布置 3~4 个)
			for s_idx in range(mini(4, segments.size())):
				var seg: Dictionary = segments[s_idx]
				var wp: Vector3 = seg["center"] + seg["normal"] * 0.45
				if wp.distance_to(spawn) < 2.5:
					continue
				if ModelsDB.has("filing_cabinet"):
					var cab: Node3D = ModelsDB.spawn_with_collision("filing_cabinet")["node"]
					if cab:
						cab.position = wp
						level.add_child(cab)
						furn_count += 1

			# 饮水机 (2台)
			for k in range(2):
				var fp: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if fp.distance_to(spawn) < 2.5:
					continue
				var cooler := _build_water_cooler()
				cooler.position = fp
				level.add_child(cooler)
				furn_count += 1

			# 墙面白板 (2块)
			for k in range(2):
				var seg: Dictionary = segments[rng.randi() % segments.size()]
				var bp: Vector3 = seg["center"] + seg["normal"] * 0.03 + Vector3(0, 1.45, 0)
				var wb := _build_whiteboard(seg["normal"])
				wb.position = bp
				level.add_child(wb)
				furn_count += 1

			# 垃圾桶 (2个)
			for k in range(2):
				var tp: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if tp.distance_to(spawn) < 2.5:
					continue
				if ModelsDB.has("trashcan"):
					var tc: Node3D = ModelsDB.spawn("trashcan")["node"]
					if tc:
						tc.position = tp
						level.add_child(tc)
						furn_count += 1

		"hotel":
			# hotel：行李车 + 沙发 + 茶几 + 落地灯 + 盆栽
			for k in range(4):
				var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if p.distance_to(spawn) < 2.5:
					continue
				if ModelsDB.has("sofa"):
					var sofa: Node3D = ModelsDB.spawn_with_collision("sofa")["node"]
					if sofa:
						sofa.position = p
						level.add_child(sofa)
						furn_count += 1
				if ModelsDB.has("side_table"):
					var tab: Node3D = ModelsDB.spawn_with_collision("side_table")["node"]
					if tab:
						tab.position = p + Vector3(1.0, 0, 0)
						level.add_child(tab)
						furn_count += 1
				if ModelsDB.has("plant"):
					var plt: Node3D = ModelsDB.spawn("plant")["node"]
					if plt:
						plt.position = p + Vector3(-1.0, 0, 0)
						level.add_child(plt)
						furn_count += 1

		"garage":
			# garage：锥桶 + 油渍 + 轮胎 + 工具车
			for k in range(6):
				var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if p.distance_to(spawn) < 2.5:
					continue
				if ModelsDB.has("traffic_cone"):
					var cone: Node3D = ModelsDB.spawn("traffic_cone")["node"]
					if cone:
						cone.position = p
						level.add_child(cone)
						furn_count += 1
				if ModelsDB.has("tyre"):
					var tyre: Node3D = ModelsDB.spawn("tyre")["node"]
					if tyre:
						tyre.position = p + Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5))
						level.add_child(tyre)
						furn_count += 1
				if ModelsDB.has("toolbox"):
					var tb: Node3D = ModelsDB.spawn("toolbox")["node"]
					if tb:
						tb.position = p + Vector3(0.4, 0, 0.4)
						level.add_child(tb)
						furn_count += 1

		"station":
			# station：长椅 + 售票机 + 时刻表 + 垃圾桶
			for k in range(5):
				var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if p.distance_to(spawn) < 2.5:
					continue
				var bench: Node3D = PropsScript.furniture("bench", rng)
				bench.position = p
				level.add_child(bench)
				furn_count += 1
				if ModelsDB.has("trashcan"):
					var tc: Node3D = ModelsDB.spawn("trashcan")["node"]
					if tc:
						tc.position = p + Vector3(1.2, 0, 0)
						level.add_child(tc)
						furn_count += 1

		"library":
			# library：书架 + 阅览桌 + 台灯 + 书堆
			for k in range(8):
				var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if p.distance_to(spawn) < 2.5:
					continue
				if ModelsDB.has("shelf"):
					var sh: Node3D = ModelsDB.spawn_with_collision("shelf")["node"]
					if sh:
						sh.position = p
						level.add_child(sh)
						furn_count += 1
				if ModelsDB.has("desk"):
					var dk: Node3D = ModelsDB.spawn_with_collision("desk")["node"]
					if dk:
						dk.position = p + Vector3(1.4, 0, 0)
						level.add_child(dk)
						furn_count += 1

		"bathroom":
			# bathroom：洗手台 + 镜子 + 隔间门 + 烘手机
			for k in range(3):
				var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if p.distance_to(spawn) < 2.5:
					continue
				var sink: Node3D = _build_sink_counter()
				sink.position = p
				level.add_child(sink)
				furn_count += 1

		"city", "suburb":
			# city：长椅 + 垃圾桶 + 路灯
			for k in range(6):
				var p: Vector3 = walk_pts[rng.randi() % walk_pts.size()]
				if p.distance_to(spawn) < 2.5:
					continue
				var bench: Node3D = PropsScript.furniture("bench", rng)
				bench.position = p
				level.add_child(bench)
				furn_count += 1
				if ModelsDB.has("trashcan"):
					var tc: Node3D = ModelsDB.spawn("trashcan")["node"]
					if tc:
						tc.position = p + Vector3(1.2, 0, 0)
						level.add_child(tc)
						furn_count += 1

	stats["furniture"] = furn_count

static func _build_water_cooler() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
	# 优先用 poly.pizza 的桶装饮水机（实测 0.255x1.106x0.299 米，缩放系数见 models.gd）。
	# spawn_grounded 会把模型脚底挪到 y=0、水平居中，碰撞体照旧按包围盒建。
	if ModelsDB.has("prop_water_cooler"):
		var r: Dictionary = ModelsDB.spawn_grounded("prop_water_cooler")
		if r.get("node") != null:
			body.add_child(r["node"])
			var mbox: AABB = r["aabb"]
			var mcs := CollisionShape3D.new()
			var msh := BoxShape3D.new()
			msh.size = Vector3(maxf(mbox.size.x, 0.2), maxf(mbox.size.y, 0.2), maxf(mbox.size.z, 0.2))
			mcs.shape = msh
			mcs.position = Vector3(0, msh.size.y * 0.5, 0)
			body.add_child(mcs)
			return body

	# 没有模型时的方块版：机身底座 (0.4x1.0x0.4m 白色) + 蓝色水桶
	var base_mi := PropsScript.box_mesh(Vector3(0.38, 0.95, 0.38), _get_mat("cooler_body", Color(0.92, 0.92, 0.94), 0.4), Vector3(0, 0.475, 0))
	body.add_child(base_mi)
	var bottle_mi := PropsScript.box_mesh(Vector3(0.28, 0.42, 0.28), _get_mat("cooler_water", Color(0.30, 0.65, 0.85), 0.2), Vector3(0, 1.16, 0))
	body.add_child(bottle_mi)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.4, 1.4, 0.4)
	cs.shape = bs
	cs.position = Vector3(0, 0.7, 0)
	body.add_child(cs)
	return body

static func _build_whiteboard(normal: Vector3) -> Node3D:
	var n := Node3D.new()
	# 优先用 poly.pizza 的白板（实测 9.958x6.731x0.297 米，缩到 1.77x1.20 米）。
	# 调用方给的点是"板面中心"，模型原点在左下角，这里按包围盒中心把它挪正，
	# 再按墙面法线转向（模型正面朝 +Z）。
	if ModelsDB.has("prop_whiteboard"):
		var r: Dictionary = ModelsDB.spawn("prop_whiteboard")
		if r.get("node") != null:
			var m: Node3D = r["node"]
			var mbox: AABB = r["aabb"]
			m.position = -mbox.get_center()
			m.rotation.y = atan2(normal.x, normal.z)
			n.add_child(m)
			return n
	var wb_mat := _get_mat("wb_white", Color(0.96, 0.96, 0.95), 0.25)
	var frame_mat := _get_mat("wb_frame", Color(0.70, 0.72, 0.75), 0.4, 0.5)
	# 边框与白板面
	var mi := PropsScript.box_mesh(Vector3(1.8, 1.0, 0.03), frame_mat, Vector3.ZERO)
	var face := PropsScript.box_mesh(Vector3(1.72, 0.92, 0.035), wb_mat, Vector3(0, 0, 0.005))
	n.add_child(mi)
	n.add_child(face)
	return n

static func _build_sink_counter() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
	# 优先用 poly.pizza 的洗手盆（实测 0.709x0.479x0.447 米）。
	# 它本身是挂墙盆，底下垫 0.36 米高的立柱当洗手台，盆沿落在 0.84 米，
	# 正好是站着洗手的高度（和 level_indoor 浴室里 0.55 米挂装的做法不同，
	# 那边贴墙，这里摆在空地上，必须有立柱才站得住）。
	if ModelsDB.has("prop_sink"):
		var r: Dictionary = ModelsDB.spawn_grounded("prop_sink")
		if r.get("node") != null:
			var ped_h := 0.36
			var ped := PropsScript.box_mesh(Vector3(0.52, ped_h, 0.40),
				_get_mat("sink_white", Color(0.94, 0.94, 0.96), 0.3), Vector3(0, ped_h * 0.5, 0))
			body.add_child(ped)
			var basin: Node3D = r["node"]
			basin.position = Vector3(0, ped_h, 0)
			body.add_child(basin)
			var mbox: AABB = r["aabb"]
			var mcs := CollisionShape3D.new()
			var msh := BoxShape3D.new()
			msh.size = Vector3(0.60, ped_h + mbox.size.y, 0.48)
			mcs.shape = msh
			mcs.position = Vector3(0, msh.size.y * 0.5, 0)
			body.add_child(mcs)
			return body

	var counter_mi := PropsScript.box_mesh(Vector3(0.9, 0.85, 0.6), _get_mat("sink_white", Color(0.94, 0.94, 0.96), 0.3), Vector3(0, 0.425, 0))
	body.add_child(counter_mi)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.9, 0.85, 0.6)
	cs.shape = bs
	cs.position = Vector3(0, 0.425, 0)
	body.add_child(cs)
	return body

## -------------------------------------------------------------------------------------------------
## 五、实体灯具生成（合并网格，避免每盏灯 new MeshInstance3D）
## -------------------------------------------------------------------------------------------------
static func _build_light_fixtures(level: Node3D, def: Dictionary, wall_h: float, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	# 灯位来源有两个：真实光源，以及超过上限、只剩自发光灯罩的那些灯位。
	# 两批走同一套几何，玩家看到的灯具不会因为有没有真实光源而长得不一样。
	var positions: Array = []
	for l_node in level.lights_all:
		if is_instance_valid(l_node) and l_node is Light3D:
			positions.append((l_node as Light3D).position)
	for p in level.capped_pts:
		positions.append(p)
	if positions.is_empty():
		return

	var light_col: Color = def.get("light_col", Color(1, 0.95, 0.8))
	# 灯罩颜色跟灯泡一致：室内荧光灯统一 4000K，彩色灯的层保持原色。
	if str(def.get("lamp", "")) != "keep" and not bool(def.get("outdoor", false)):
		light_col = level.FLUOR_COLOR
	var builder: String = str(def.get("builder", "maze"))

	# LOOK4：灯具金属壳材质（工矿灯/筒灯继续用深色金属）。
	# 浅色壳体带一点微弱自发光——掠射角看灯盘时漫射罩几乎侧立看不见，
	# 壳体不发亮的话整盏灯就是一块暗色方块（实测截图踩坑）。
	var fixture_mat := _get_mat("fixture_metal", Color(0.25, 0.25, 0.26), 0.55, 0.6)
	var fixture_b := Geom.Builder.new()
	fixture_b.mat = fixture_mat

	# LOOK3：荧光灯盘的浅色烤漆壳（0.6×1.2m 吸顶灯盘）。
	# 上一轮用深色金属壳，从下面看是一块黑板上嵌白条，很假。
	# _get_mat 是全局缓存，发光版用独立 key，免得污染其他 builder 的壳体。
	var shell_mat: StandardMaterial3D
	if builder in ["office", "corridor", "maze"]:
		shell_mat = _get_mat("fixture_shell_lit", Color(0.82, 0.81, 0.77), 0.45, 0.0,
			Color(1.0, 0.96, 0.88), 0.55)
	else:
		shell_mat = _get_mat("fixture_shell", Color(0.82, 0.81, 0.77), 0.45, 0.0)
	var shell_b := Geom.Builder.new()
	shell_b.mat = shell_mat

	# 自发光面罩材质 (反照率压到 0.75 以下，自发光强度 3.2，稳过 glow 阈值 1.0)
	var emit_col := light_col
	var emit_e := 1.9
	if builder in ["office", "corridor", "maze"]:
		# LOOK4 iter6 实测：全图最亮像素只有 0.757——灯盘在 ACES 下根本到不了
		# 白点，看起来就是一块淡色板（问题 4 的根因）。原拍灯芯是过曝的
		# （ref 0.4% 像素 = 1.0）。自发光 5.0：HDR 冲过 glow 阈值 1.0 出光晕，
		# 面罩本体直接贴白点，跟胶片过曝一致。
		emit_e = 4.2
	var emit_mat := _get_mat("fixture_emissive:" + light_col.to_html(false), emit_col, 0.20, 0.0, emit_col, emit_e)
	var emit_b := Geom.Builder.new()
	emit_b.mat = emit_mat

	var fixture_count := 0

	for pos: Vector3 in positions:
		if builder in ["office", "corridor", "maze"]:
			# LOOK3 荧光灯盘：0.6×1.2m 浅色吸顶灯罩。
			# 灯位 pos.y = 天花板下 0.12m：壳体上沿顶到天花板，不留悬浮缝。
			# LOOK4：两根细灯管从下面看只剩两条线，画面主体是 0.82 灰白的
			# 壳底——灯盘看起来是块不发光的淡色方块。改成整面漫射罩：
			# 1.14×0.54 的发光面板凸出壳体下沿 8mm，仰视整块都是亮的，
			# 壳底只剩一圈浅色边框，跟真实荧光灯盘一致。
			var hx := 0.60   # 沿 X 半长（1.2m 灯盘）
			var hz := 0.30   # 沿 Z 半宽（0.6m 灯盘）
			var top_y := pos.y + 0.10
			var bot_y := pos.y - 0.02
			# 浅色灯罩壳体（底面抬高，给漫射罩让位）
			shell_b.box(Vector3(pos.x - hx, bot_y + 0.012, pos.z - hz),
						Vector3(pos.x + hx, top_y, pos.z + hz))
			# 整面漫射罩（外沿几乎贴壳体边，凸出 15mm，掠射角也能看到亮面）
			emit_b.box(Vector3(pos.x - hx + 0.015, bot_y - 0.015, pos.z - hz + 0.015),
					   Vector3(pos.x + hx - 0.015, bot_y + 0.008, pos.z + hz - 0.015))
			fixture_count += 1
		elif builder in ["garage", "pipes", "station"]:
			# 工矿灯 / 工业罩灯 (八角圆罩)
			var r := 0.25
			fixture_b.box(Vector3(pos.x - r, pos.y, pos.z - r), Vector3(pos.x + r, pos.y + 0.18, pos.z + r))
			emit_b.box(Vector3(pos.x - r * 0.75, pos.y - 0.02, pos.z - r * 0.75), Vector3(pos.x + r * 0.75, pos.y, pos.z + r * 0.75))
			fixture_count += 1
		else:
			# 圆吸顶灯 / 筒灯
			var r := 0.18
			fixture_b.box(Vector3(pos.x - r, pos.y, pos.z - r), Vector3(pos.x + r, pos.y + 0.08, pos.z + r))
			emit_b.box(Vector3(pos.x - r * 0.8, pos.y - 0.02, pos.z - r * 0.8), Vector3(pos.x + r * 0.8, pos.y, pos.z + r * 0.8))
			fixture_count += 1

	if not fixture_b.is_empty():
		var fmi := fixture_b.build(fixture_mat)
		fmi.name = "DetailLightFixtures"
		level.add_child(fmi)
	if not shell_b.is_empty():
		var smi := shell_b.build(shell_mat)
		smi.name = "DetailLightShells"
		level.add_child(smi)
	if not emit_b.is_empty():
		var emi := emit_b.build(emit_mat)
		emi.name = "DetailLightDiffusers"
		level.add_child(emi)

	stats["light_fixtures"] = fixture_count

## -------------------------------------------------------------------------------------------------
## 吊顶 T 型轻钢龙骨（几何构件实体画分缝，配合 ceiling_interior 高清贴图）
## -------------------------------------------------------------------------------------------------
static func _build_ceiling_t_grid(level: Node3D, def: Dictionary, wall_h: float, stats: Dictionary) -> void:
	if bool(def.get("no_ceil", false)):
		return
	var builder: String = str(def.get("builder", "maze"))
	var id: String = str(def.get("id", ""))
	# 排除室外层、洞穴、车库与酒店（车库是混凝土井字梁，酒店是石膏天花）
	if builder in ["garage", "city", "suburb", "field", "cave", "hotel"]:
		return

	var size: Array = def.get("size", [20, 20])
	var W := int(size[0])
	var H := int(size[1])
	var cell: float = float(def.get("cell", 4.0))
	if W <= 0 or H <= 0 or cell <= 0.0:
		return

	var tw := float(W) * cell
	var th := float(H) * cell

	var grid_x := 1.2
	var grid_z := 0.6
	# LOOK3：L0 的矿棉板是标准 2×2 英尺（0.6×0.6m）网格，两个方向都按 0.6 排。
	if builder == "office" or id == "L4" or (builder == "maze" and id == "L0"):
		grid_x = 0.6
		grid_z = 0.6

	var grid_b := Geom.Builder.new()
	# 轻钢龙骨是喷白漆的钢带，不是黑铁条。以前给 0.28 深灰，
	# 抬头看是一张黑格子网，比吊顶本身还抢眼。
	var grid_mat := _get_mat("ceiling_t_grid_metal", Color(0.62, 0.61, 0.58), 0.55, 0.15)
	grid_b.mat = grid_mat

	var bar_w := 0.024 # 24mm 龙骨面宽
	var bar_d := 0.015 # 吊顶突出高度 15mm

	# 主龙骨 (沿 X 轴方向延伸，沿 Z 轴间隔分布)
	var z := 0.0
	while z <= th + 0.01:
		grid_b.box(Vector3(-1.0, wall_h - bar_d, z - bar_w * 0.5),
				   Vector3(tw + 1.0, wall_h + 0.005, z + bar_w * 0.5))
		z += grid_z

	# 次龙骨 (沿 Z 轴方向延伸，沿 X 轴间隔分布)
	var x := 0.0
	while x <= tw + 0.01:
		grid_b.box(Vector3(x - bar_w * 0.5, wall_h - bar_d, -1.0),
				   Vector3(x + bar_w * 0.5, wall_h + 0.005, th + 1.0))
		x += grid_x

	if not grid_b.is_empty():
		var gmi := grid_b.build(grid_mat)
		gmi.name = "CeilingTGrid"
		level.add_child(gmi)
		stats["ceiling_t_grid"] = 1

